class_name Zombie
extends CharacterBody3D
## A round-based zombie (ZombiesMode). It spawns outside, walks to its window, tears the boards
## off one by one, climbs in and then chases the player through the room.
##
## States: "approach" (walk to the window, or wait behind the zombie already there), "tear",
## "climb" (scripted, no physics), "chase" and "attack" (close enough to swing).
## Headshots do HEADSHOT_MULTIPLIER times the damage. The mode pays the points.

signal died(zombie: Zombie, headshot: bool, melee: bool)

const GRAVITY := 9.8
const HEAD_HEIGHT := 1.62
const HEAD_RADIUS := 0.17
const HEADSHOT_MULTIPLIER := 3.0
const ATTACK_RANGE := 1.1
const CLIMB_TIME := 1.1
## Waiting zombies stand this far behind the one at the window.
const QUEUE_SPACING := 1.1
## If a zombie makes no progress for this long outside, it's put at its window.
const STUCK_TIME := 25.0

var mode: ZombiesMode = null
var window: BarricadeWindow = null
var max_health := 150.0
var health := 150.0
var move_speed := 1.1
var attack_damage := 40.0
var attack_interval := 1.1
var tear_interval := 1.2
var tint := Color(0.42, 0.47, 0.36)
var dead := false

var _state := "approach"
var _state_time := 0.0
var _attack_clock := 0.0
var _tear_clock := 0.0
var _climb_from := Vector3.ZERO
var _climb_to := Vector3.ZERO
var _queue_offset := 0.0
var _agent: NavigationAgent3D
var _last_nav_target := Vector3(INF, INF, INF)

var _model: Node3D
var _arms: Array[Node3D] = []
var _legs: Array[Node3D] = []
var _walk_phase := 0.0
var _swipe := 0.0
var _flinch := 0.0


func _ready() -> void:
	health = max_health
	add_to_group("zombie")
	collision_layer = 16
	collision_mask = 1 | 2 | 16
	floor_snap_length = 0.3
	# Body and head are separate shapes, so shots that hit the head land on the head.
	var body := CapsuleShape3D.new()
	body.radius = 0.28
	body.height = 1.5
	var body_collision := CollisionShape3D.new()
	body_collision.shape = body
	body_collision.position.y = 0.75
	add_child(body_collision)
	var head := SphereShape3D.new()
	head.radius = HEAD_RADIUS
	var head_collision := CollisionShape3D.new()
	head_collision.shape = head
	head_collision.position.y = HEAD_HEIGHT
	add_child(head_collision)
	_agent = NavigationAgent3D.new()
	_agent.radius = 0.35
	_agent.height = 1.8
	_agent.path_desired_distance = 0.6
	_agent.target_desired_distance = 0.5
	add_child(_agent)
	_queue_offset = randf_range(-0.35, 0.35)
	_build_model()


func _physics_process(delta: float) -> void:
	if dead or mode == null or not mode.active:
		return
	_state_time += delta
	_attack_clock -= delta
	_flinch = move_toward(_flinch, 0.0, delta * 4.0)
	_swipe = move_toward(_swipe, 0.0, delta * 3.0)
	if _state == "climb":
		_update_climb()
		_animate(delta, true)
		return
	var move := Vector3.ZERO
	match _state:
		"approach":
			move = _approach_update()
		"tear":
			_tear_update(delta)
		"chase", "attack":
			move = _chase_update()
	var blend := 1.0 - exp(-10.0 * delta)
	velocity.x = lerpf(velocity.x, move.x, blend)
	velocity.z = lerpf(velocity.z, move.z, blend)
	velocity.y = -0.5 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	_animate(delta, move.length_squared() > 0.01)
	if global_position.y < -10.0:
		_die(false, false, global_position, Vector3.ZERO, 0.0, false)


## Called by guns, melee weapons and explosions.
func take_damage(amount: float, hit_position: Vector3, direction: Vector3, force: float, source: Node3D = null) -> void:
	if dead:
		return
	var head := global_position + Vector3(0, HEAD_HEIGHT, 0)
	var headshot := hit_position.distance_to(head) < HEAD_RADIUS + 0.04
	var melee := source is MeleeWeapon
	health -= amount * (HEADSHOT_MULTIPLIER if headshot else 1.0)
	_flinch = 1.0
	if health <= 0.0:
		if headshot:
			Sfx.play_at_position(self, head, Sfx.ding(), -2.0, 0.05)
		_die(headshot, melee, hit_position, direction, force, true)
	elif mode:
		mode.zombie_hurt(self)


func is_climbing() -> bool:
	return _state == "climb"


func _die(headshot: bool, melee: bool, hit_position: Vector3, direction: Vector3, force: float, pays: bool) -> void:
	if dead:
		return
	dead = true
	if window and window.occupant == self:
		window.occupant = null
	if pays:
		died.emit(self, headshot, melee)
	if mode:
		mode.spawn_corpse(global_transform, tint, hit_position, direction, force * 3.0 + 6.0)
	queue_free()


# --- Outside: walk to the window, wait in line, tear the boards off ---

func _approach_update() -> Vector3:
	if window == null:
		_set_state("chase")
		return Vector3.ZERO
	if window.occupant == null or not is_instance_valid(window.occupant):
		window.occupant = self
	var goal := window.outside_point()
	if window.occupant != self:
		goal += -window.inward() * QUEUE_SPACING + window.global_basis.x * _queue_offset
	var to := goal - global_position
	to.y = 0.0
	if _state_time > STUCK_TIME and window.occupant == self:
		global_position = window.outside_point()
		to = Vector3.ZERO
	if to.length() < 0.25:
		if window.occupant == self:
			_face(global_position + window.inward())
			_set_state("tear")
			_tear_clock = tear_interval * 0.5
		else:
			_face(window.outside_point())
		return Vector3.ZERO
	_face(global_position + to)
	return to.normalized() * move_speed


func _tear_update(delta: float) -> void:
	_face(global_position + window.inward())
	if window.boards == 0:
		_start_climb()
		return
	_tear_clock -= delta
	if _tear_clock <= 0.0:
		_tear_clock = tear_interval
		_swipe = 1.0
		window.tear_board()


func _start_climb() -> void:
	_set_state("climb")
	_climb_from = global_position
	_climb_to = window.inside_point()
	velocity = Vector3.ZERO


func _update_climb() -> void:
	var t := clampf(_state_time / CLIMB_TIME, 0.0, 1.0)
	var lift := sin(t * PI) * (window.sill_height + 0.15)
	global_position = _climb_from.lerp(_climb_to, t) + Vector3(0, lift, 0)
	if t >= 1.0:
		if window.occupant == self:
			window.occupant = null
		_set_state("chase")


# --- Inside: chase and swing ---

func _chase_update() -> Vector3:
	var target := mode.get_player_target()
	if target == null:
		return Vector3.ZERO
	var to := target.global_position - global_position
	to.y = 0.0
	if to.length() < ATTACK_RANGE:
		_face(target.global_position)
		if _state != "attack":
			_set_state("attack")
			_attack_clock = attack_interval * 0.5
		if _attack_clock <= 0.0:
			_attack_clock = attack_interval
			_swipe = 1.0
			var aim := target.global_position + Vector3(0, 1.3, 0)
			target.call("take_damage", attack_damage, aim, to.normalized(), 4.0, self)
			Sfx.play_at_position(self, aim, Sfx.impact_flesh(), 0.0, 0.1)
		return Vector3.ZERO
	if _state == "attack":
		_set_state("chase")
	return _nav_velocity(target.global_position, move_speed)


func _nav_velocity(goal: Vector3, speed: float) -> Vector3:
	if goal.distance_to(_last_nav_target) > 0.5:
		_last_nav_target = goal
		_agent.target_position = goal
	var next := _agent.get_next_path_position()
	var direction := next - global_position
	direction.y = 0.0
	if _agent.is_navigation_finished() or direction.length() < 0.05:
		# No navigation path (or already there): head straight for the goal.
		direction = goal - global_position
		direction.y = 0.0
		if direction.length() < 0.4:
			return Vector3.ZERO
	_face(global_position + direction)
	return direction.normalized() * speed


func _face(point: Vector3) -> void:
	var to := point - global_position
	to.y = 0.0
	if to.length_squared() < 0.0001:
		return
	var yaw := atan2(-to.x, -to.z)
	rotation.y = lerp_angle(rotation.y, yaw, 1.0 - exp(-10.0 * get_physics_process_delta_time()))


func _set_state(state: String) -> void:
	_state = state
	_state_time = 0.0


# --- Model ---

func _animate(delta: float, moving: bool) -> void:
	if moving:
		_walk_phase += delta * (5.0 + move_speed * 2.5)
	var swing := sin(_walk_phase) * (0.5 if moving else 0.0)
	for i in _legs.size():
		_legs[i].rotation.x = swing * (1.0 if i == 0 else -1.0)
	# Arms reach forward, sway while walking and swipe down to attack or tear.
	for i in _arms.size():
		var sway := sin(_walk_phase * 0.5 + i * 1.7) * 0.12
		_arms[i].rotation.x = deg_to_rad(-80.0) + sway + _swipe * (1.1 if i == 0 else 0.7)
	_model.rotation.x = -_flinch * 0.2


func _build_model() -> void:
	_model = Node3D.new()
	_model.name = "ZombieModel"
	add_child(_model)
	var skin := StandardMaterial3D.new()
	skin.albedo_color = tint.lerp(Color(randf(), randf(), randf()), 0.08)
	skin.roughness = 0.95
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(0.22, 0.2, 0.17).lerp(Color(0.3, 0.27, 0.22), randf())
	cloth.roughness = 1.0
	_box(_model, Vector3(0.44, 0.6, 0.26), Vector3(0, 1.18, 0), cloth)
	_box(_model, Vector3(0.12, 0.12, 0.12), Vector3(0, 1.5, 0), skin)
	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = HEAD_RADIUS
	head_mesh.height = HEAD_RADIUS * 2.2
	head.mesh = head_mesh
	head.material_override = skin
	head.position = Vector3(0, HEAD_HEIGHT, 0)
	_model.add_child(head)
	var eyes := StandardMaterial3D.new()
	eyes.albedo_color = Color(1.0, 0.55, 0.1)
	eyes.emission_enabled = true
	eyes.emission = Color(1.0, 0.45, 0.05)
	eyes.emission_energy_multiplier = 2.0
	for side in [-1.0, 1.0]:
		_box(head, Vector3(0.04, 0.025, 0.02), Vector3(side * 0.055, 0.03, -0.15), eyes)
	for side in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.position = Vector3(side * 0.12, 0.88, 0)
		_model.add_child(leg)
		_box(leg, Vector3(0.15, 0.86, 0.17), Vector3(0, -0.43, 0), cloth)
		_legs.append(leg)
		var arm := Node3D.new()
		arm.position = Vector3(side * 0.28, 1.42, 0)
		_model.add_child(arm)
		_box(arm, Vector3(0.11, 0.62, 0.11), Vector3(0, -0.31, 0), skin)
		_arms.append(arm)


func _box(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = pos
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
