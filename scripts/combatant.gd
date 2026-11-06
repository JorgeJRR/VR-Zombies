class_name Combatant
extends CharacterBody3D
## An AI fighter for survival mode. One script for all of them:
## - RUSHER (enemy): runs straight at its target and punches.
## - PEEKER (enemy): picks a corner that hides it, waits, steps out to fire a burst, ducks back.
## - HELPER (ally): follows the player and shoots enemies it can see.
## - WANDERER (sniper mode): walks the streets between waypoints, runs when alerted.
## Every combatant has health. A headshot always kills.

signal died(combatant: Combatant, headshot: bool)

enum Team { ENEMY, ALLY }
enum Role { RUSHER, PEEKER, HELPER, WANDERER }

const HEAD_HEIGHT := 1.66
const HEAD_RADIUS := 0.15
const CHEST_HEIGHT := 1.3
const EYE_HEIGHT := 1.6
const GRAVITY := 9.8

@export var team := Team.ENEMY
@export var role := Role.RUSHER
@export var max_health := 100.0
@export var move_speed := 3.5
@export var bullet_damage := 8.0
@export var melee_damage := 15.0
## Seconds between shots in a burst.
@export var fire_interval := 0.22
@export var burst_size := 3
## Aim error in degrees.
@export var spread_deg := 2.5
@export var sight_range := 35.0
## Money for killing it.
@export var bounty := 25
@export var body_color := Color(0.7, 0.15, 0.12)

## The Survival node that runs the fight.
var survival: Node = null
var target: Node3D = null
var health := 100.0
var dead := false

var _agent: NavigationAgent3D
var _state := ""
var _state_time := 0.0
var _think := 0.0
var _cover: Node3D = null
var _cover_pos := Vector3.ZERO
var _peek_pos := Vector3.ZERO
var _hide_time := 1.5
var _shots_left := 0
var _fired_this_peek := false
var _shot_cooldown := 0.0
var _burst_pause := 0.0
var _melee_cooldown := 0.0
var _empty_peeks := 0
var _walk_phase := 0.0
var _flinch := 0.0
var _punch := 0.0
var _last_nav_target := Vector3(INF, INF, INF)
var alerted := false
var _wander_target := Vector3.ZERO
var _has_wander_target := false

var _model: Node3D
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _arms_rig: Node3D
var _muzzle: Node3D
var _health_bar: MeshInstance3D
var _health_material: StandardMaterial3D

static var _reserved: Dictionary = {}
static var _tracer_materials: Dictionary = {}


func _ready() -> void:
	health = max_health
	add_to_group("combatant")
	add_to_group("enemy" if team == Team.ENEMY else "ally")
	if team == Team.ENEMY:
		collision_layer = 16
		collision_mask = 1 | 2 | 16 | 128 | 256
	else:
		collision_layer = 128
		collision_mask = 1 | 16 | 128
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
	_build_model()
	_agent = NavigationAgent3D.new()
	_agent.radius = 0.35
	_agent.height = 1.8
	_agent.path_desired_distance = 0.6
	_agent.target_desired_distance = 0.5
	add_child(_agent)


func _physics_process(delta: float) -> void:
	if dead:
		return
	_state_time += delta
	_think -= delta
	_shot_cooldown -= delta
	_burst_pause -= delta
	_melee_cooldown -= delta
	_flinch = move_toward(_flinch, 0.0, delta * 4.0)
	_punch = move_toward(_punch, 0.0, delta * 3.0)
	if _think <= 0.0 and role != Role.WANDERER:
		_think = 0.25
		target = _pick_target()

	var move := Vector3.ZERO
	match role:
		Role.RUSHER:
			move = _rusher_update()
		Role.PEEKER:
			move = _peeker_update()
		Role.HELPER:
			move = _helper_update()
		Role.WANDERER:
			move = _wander_update()
	var blend := 1.0 - exp(-10.0 * delta)
	velocity.x = lerpf(velocity.x, move.x, blend)
	velocity.z = lerpf(velocity.z, move.z, blend)
	if is_on_floor():
		velocity.y = -0.5
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	_animate(delta)
	if global_position.y < -10.0:
		_die(false, global_position, Vector3.ZERO, 0.0)


## Called by guns, melee weapons and other combatants.
func take_damage(amount: float, hit_position: Vector3, direction: Vector3, force: float, source: Node3D = null) -> void:
	if dead:
		return
	if survival and source and survival.shot_is_blocked(source):
		return
	var head := global_position + Vector3(0, HEAD_HEIGHT, 0)
	var headshot := hit_position.distance_to(head) < HEAD_RADIUS + 0.04
	health -= INF if headshot else amount
	_flinch = 1.0
	_update_health_bar()
	if health <= 0.0:
		if headshot:
			Sfx.play_at_position(self, head, Sfx.ding(), -2.0, 0.05)
		_die(headshot, hit_position, direction, force)
	elif role == Role.PEEKER and _state == "peek":
		_set_state("return")


func _die(headshot: bool, hit_position: Vector3, direction: Vector3, force: float) -> void:
	if dead:
		return
	dead = true
	_release_cover()
	died.emit(self, headshot)
	if survival:
		survival.spawn_corpse(global_transform, body_color, hit_position, direction, force * 3.0 + 6.0)
	queue_free()


# --- Rusher ---

func _rusher_update() -> Vector3:
	if target == null:
		return Vector3.ZERO
	var to := target.global_position - global_position
	to.y = 0.0
	if to.length() < 1.5:
		_face(target.global_position)
		if _melee_cooldown <= 0.0:
			_melee_cooldown = 1.0
			_punch = 1.0
			var aim := _aim_point(target)
			target.call("take_damage", melee_damage, aim, to.normalized(), 4.0, self)
			Sfx.play_at_position(self, aim, Sfx.impact_flesh(), 0.0, 0.1)
		return Vector3.ZERO
	var goal: Vector3 = target.global_position
	if survival:
		goal = survival.clamp_enemy_target(goal)
	return _nav_velocity(goal, move_speed)


# --- Peeker ---

func _peeker_update() -> Vector3:
	match _state:
		"", "find_cover":
			_cover = _choose_cover()
			if _cover:
				_cover_pos = _cover.global_position
				_peek_pos = _cover.global_transform * (_cover.get_meta("peek", Vector3.RIGHT) as Vector3)
				_set_state("to_cover")
			else:
				_set_state("stand")
		"to_cover":
			if _flat_distance(global_position, _cover_pos) < 0.4:
				_hide_time = randf_range(1.2, 2.6)
				_set_state("hide")
			else:
				return _nav_velocity(_cover_pos, move_speed)
		"hide":
			if target:
				_face(target.global_position)
				if _flat_distance(global_position, target.global_position) < 5.0:
					_release_cover()
					_set_state("stand")
				elif _state_time > _hide_time:
					_fired_this_peek = false
					_shots_left = 0
					_set_state("peek")
		"peek":
			var to := _peek_pos - global_position
			to.y = 0.0
			if target:
				_face(target.global_position)
			if to.length() > 0.08 and _state_time < 1.0:
				return to.normalized() * 2.8
			if target and not _fired_this_peek and _state_time > 0.45:
				if _can_see(target):
					_fired_this_peek = true
					_shots_left = burst_size
				else:
					_empty_peeks += 1
					_set_state("return")
			if _shots_left > 0 and _shot_cooldown <= 0.0 and target:
				_shot_cooldown = fire_interval
				_shots_left -= 1
				_fire_at(target)
				if _shots_left == 0:
					_set_state("return")
			if _state_time > 2.5:
				_set_state("return")
		"return":
			var back := _cover_pos - global_position
			back.y = 0.0
			if back.length() > 0.08 and _state_time < 1.0:
				return back.normalized() * 2.8
			# Find better cover if this one stopped working (flanked, or nothing to shoot at).
			if _empty_peeks >= 2 or (target and _point_sees(target, _cover_pos)):
				_empty_peeks = 0
				_release_cover()
				_set_state("find_cover")
			else:
				_hide_time = randf_range(1.0, 2.4)
				_set_state("hide")
		"stand":
			return _stand_and_shoot(12.0)
	return Vector3.ZERO


## No cover: walk closer until in sight, then shoot in bursts.
func _stand_and_shoot(stop_distance: float) -> Vector3:
	if target == null:
		return Vector3.ZERO
	var visible_target := _can_see(target)
	var distance := _flat_distance(global_position, target.global_position)
	if not visible_target or distance > stop_distance:
		var goal: Vector3 = target.global_position
		if survival and team == Team.ENEMY:
			goal = survival.clamp_enemy_target(goal)
		return _nav_velocity(goal, move_speed)
	_face(target.global_position)
	if _burst_pause <= 0.0 and _shots_left == 0:
		_shots_left = burst_size
	if _shots_left > 0 and _shot_cooldown <= 0.0:
		_shot_cooldown = fire_interval
		_shots_left -= 1
		_fire_at(target)
		if _shots_left == 0:
			_burst_pause = randf_range(0.8, 1.6)
	return Vector3.ZERO


# --- Helper (ally) ---

func _helper_update() -> Vector3:
	if target and _can_see(target) and _flat_distance(global_position, target.global_position) < sight_range:
		return _stand_and_shoot(sight_range)
	var player: Node3D = survival.player if survival else null
	if player == null:
		return Vector3.ZERO
	var camera: Node3D = player.get("camera")
	var back := camera.global_basis.z if camera else Vector3.BACK
	back.y = 0.0
	var spot: Vector3 = player.global_position + back.normalized() * 2.0 + back.cross(Vector3.UP).normalized() * (1.2 if get_index() % 2 == 0 else -1.2)
	if _flat_distance(global_position, spot) > 1.5:
		return _nav_velocity(spot, move_speed)
	return Vector3.ZERO


# --- Wanderer (sniper mode) ---

## Makes a wanderer run for it (somebody near it got shot).
func alert() -> void:
	if not alerted:
		alerted = true
		_has_wander_target = false


func _wander_update() -> Vector3:
	if survival == null:
		return Vector3.ZERO
	if not _has_wander_target or _flat_distance(global_position, _wander_target) < 1.5:
		_wander_target = survival.call("next_waypoint", global_position, alerted)
		_has_wander_target = true
	var to := _wander_target - global_position
	to.y = 0.0
	if to.length() < 0.1:
		return Vector3.ZERO
	_face(global_position + to)
	return to.normalized() * move_speed * (2.2 if alerted else 1.0)


# --- Targets and sight ---

func _pick_target() -> Node3D:
	var candidates: Array = []
	if team == Team.ENEMY:
		if survival:
			var player: Node3D = survival.get_player_target()
			if player:
				candidates.append(player)
		candidates.append_array(get_tree().get_nodes_in_group("ally"))
	else:
		candidates.append_array(get_tree().get_nodes_in_group("enemy"))
	var best: Node3D = null
	var best_score := INF
	for candidate: Node3D in candidates:
		if candidate is Combatant and ((candidate as Combatant).dead or (survival and survival.in_spawn_zone(candidate.global_position) and team == Team.ENEMY)):
			continue
		var score := global_position.distance_to(candidate.global_position)
		if score > sight_range * 1.5:
			continue
		if role != Role.RUSHER and not _can_see(candidate):
			score += 20.0
		if score < best_score:
			best_score = score
			best = candidate
	return best


func _aim_point(who: Node3D) -> Vector3:
	if who is XRPlayer:
		return (who as XRPlayer).camera.global_position - Vector3(0, 0.3, 0)
	return who.global_position + Vector3(0, CHEST_HEIGHT, 0)


func _can_see(who: Node3D) -> bool:
	return _point_sees(who, global_position)


## Can someone standing at `feet` see `who`? Only walls and other level geometry block sight.
func _point_sees(who: Node3D, feet: Vector3) -> bool:
	var eye := feet + Vector3(0, EYE_HEIGHT, 0)
	var aim := _aim_point(who)
	if eye.distance_to(aim) > sight_range:
		return false
	var query := PhysicsRayQueryParameters3D.create(eye, aim, 1, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


# --- Cover ---

func _choose_cover() -> Node3D:
	var best: Node3D = null
	var best_score := INF
	for node in get_tree().get_nodes_in_group("cover_point"):
		var cover := node as Node3D
		var owner_node: Variant = _reserved.get(cover)
		if owner_node != null and owner_node != self and is_instance_valid(owner_node) and not (owner_node as Combatant).dead:
			continue
		var cover_pos := cover.global_position
		var score := cover_pos.distance_to(global_position) * 0.4
		if target:
			var distance := cover_pos.distance_to(target.global_position)
			if distance < 7.0:
				continue
			score += absf(distance - 15.0)
			if _point_sees(target, cover_pos):
				score += 25.0
			var peek := cover.global_transform * (cover.get_meta("peek", Vector3.RIGHT) as Vector3)
			if not _point_sees(target, peek):
				score += 10.0
		if score < best_score:
			best_score = score
			best = cover
	if best:
		_reserved[best] = self
	return best


func _release_cover() -> void:
	if _cover and _reserved.get(_cover) == self:
		_reserved.erase(_cover)
	_cover = null


# --- Movement ---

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
	rotation.y = lerp_angle(rotation.y, yaw, 1.0 - exp(-12.0 * get_physics_process_delta_time()))


func _set_state(state: String) -> void:
	_state = state
	_state_time = 0.0


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# --- Shooting ---

func _fire_at(who: Node3D) -> void:
	if _muzzle == null:
		return
	var from := _muzzle.global_position
	var aim := _aim_point(who)
	var direction := (aim - from).normalized()
	var side := direction.cross(Vector3.UP).normalized()
	var up := side.cross(direction).normalized()
	var spread := deg_to_rad(spread_deg) * sqrt(randf())
	var around := randf() * TAU
	direction = (direction + side * tan(spread) * cos(around) + up * tan(spread) * sin(around)).normalized()
	var mask := (1 | 2 | 4 | 8 | 128) if team == Team.ENEMY else (1 | 4 | 8 | 16)
	var color := Color(1.0, 0.35, 0.2) if team == Team.ENEMY else Color(0.4, 0.75, 1.0)
	# Aim a little high for the drop over the distance.
	var distance := from.distance_to(aim)
	direction = direction.rotated(direction.cross(Vector3.UP).normalized(), -Ballistics.zero_angle(400.0, 0.0025, distance))
	var exclude: Array[RID] = [get_rid()]
	Ballistics.fire(self, from, direction, {"speed": 400.0, "drag": 0.0025, "damage": bullet_damage, "force": 3.0,
		"mask": mask, "exclude": exclude, "source": self, "color": color, "sound": false})
	_spawn_flash(from)
	Sfx.play_at_position(self, from, Sfx.gunshot("rifle"), -3.0 if team == Team.ENEMY else -6.0, 0.06)



func _spawn_flash(at: Vector3) -> void:
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.75, 0.35)
	light.light_energy = 3.0
	light.omni_range = 3.0
	get_parent().add_child(light)
	light.global_position = at
	get_tree().create_timer(0.05).timeout.connect(light.queue_free)


# --- Looks ---

func _build_model() -> void:
	_model = Node3D.new()
	add_child(_model)
	var cloth := _material(body_color)
	var pants := _material(Color(0.15, 0.15, 0.17))
	var skin := _material(Color(0.85, 0.66, 0.52))
	var dark := _material(Color(0.05, 0.05, 0.05))
	_box(_model, Vector3(0.32, 0.16, 0.2), Vector3(0, 0.98, 0), pants)
	_box(_model, Vector3(0.38, 0.48, 0.24), Vector3(0, 1.3, 0), cloth)
	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.12
	head_mesh.height = 0.24
	head.mesh = head_mesh
	head.material_override = skin
	head.position = Vector3(0, HEAD_HEIGHT, 0)
	_model.add_child(head)
	_box(_model, Vector3(0.17, 0.045, 0.03), Vector3(0, HEAD_HEIGHT + 0.02, -0.105), dark)
	if team == Team.ENEMY:
		# Bandana so enemies are easy to tell apart from helpers.
		_box(_model, Vector3(0.25, 0.05, 0.25), Vector3(0, HEAD_HEIGHT + 0.08, 0), cloth)
	else:
		_box(_model, Vector3(0.27, 0.07, 0.27), Vector3(0, HEAD_HEIGHT + 0.1, 0), cloth)

	for side in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.position = Vector3(0.1 * side, 0.92, 0)
		_model.add_child(leg)
		_capsule(leg, 0.075, 0.9, Vector3(0, -0.45, 0), pants)
		_legs.append(leg)

	if role == Role.RUSHER or role == Role.WANDERER:
		for side in [-1.0, 1.0]:
			var arm := Node3D.new()
			arm.position = Vector3(0.25 * side, 1.5, 0)
			_model.add_child(arm)
			_capsule(arm, 0.06, 0.62, Vector3(0, -0.3, 0), cloth)
			_arms.append(arm)
	else:
		_arms_rig = Node3D.new()
		_arms_rig.position = Vector3(0, 1.45, 0)
		_model.add_child(_arms_rig)
		_box(_arms_rig, Vector3(0.08, 0.08, 0.42), Vector3(-0.13, -0.02, -0.18), cloth)
		_box(_arms_rig, Vector3(0.08, 0.08, 0.42), Vector3(0.13, -0.02, -0.18), cloth)
		_box(_arms_rig, Vector3(0.05, 0.09, 0.55), Vector3(0.05, 0.03, -0.42), dark)
		_muzzle = Node3D.new()
		_muzzle.position = Vector3(0.05, 0.05, -0.72)
		_arms_rig.add_child(_muzzle)

	_health_bar = MeshInstance3D.new()
	var bar := QuadMesh.new()
	bar.size = Vector2(0.5, 0.05)
	_health_bar.mesh = bar
	_health_material = StandardMaterial3D.new()
	_health_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_health_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_health_material.albedo_color = Color(0.3, 0.6, 1.0) if team == Team.ALLY else Color(1, 0.25, 0.2)
	_health_bar.material_override = _health_material
	_health_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_health_bar.position = Vector3(0, 2.05, 0)
	_health_bar.visible = team == Team.ALLY
	add_child(_health_bar)


func _update_health_bar() -> void:
	_health_bar.visible = true
	_health_bar.scale.x = clampf(health / max_health, 0.02, 1.0)


func _animate(delta: float) -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	_walk_phase += delta * speed * 3.2
	var swing := sin(_walk_phase) * clampf(speed / 3.0, 0.0, 1.0) * 0.6
	_legs[0].rotation.x = swing
	_legs[1].rotation.x = -swing
	if role == Role.RUSHER or role == Role.WANDERER:
		var punch := -1.5 * _punch
		_arms[0].rotation.x = minf(-swing, 0.0) + punch if _punch > 0.0 else -swing
		_arms[1].rotation.x = swing + punch
	elif _arms_rig and target:
		var aim := _aim_point(target) - _arms_rig.global_position
		var pitch := atan2(aim.y, Vector2(aim.x, aim.z).length())
		_arms_rig.rotation.x = lerpf(_arms_rig.rotation.x, pitch, 1.0 - exp(-10.0 * delta))
	_model.rotation.x = -_flinch * 0.25


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.8
	return material


func _box(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = pos
	parent.add_child(instance)


func _capsule(parent: Node3D, radius: float, height: float, pos: Vector3, material: Material) -> void:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = pos
	parent.add_child(instance)
