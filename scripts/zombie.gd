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
## How long a dead zombie lies there before it's removed.
const BODY_TIME := 4.0
## Quaternius zombies (see CREDITS.md) and how high their head bone is at scale 1.
const MODELS := [
	{"scene": preload("res://models/zombies/zombie_basic.glb"), "head_bone_height": 0.917},
	{"scene": preload("res://models/zombies/zombie_chubby.glb"), "head_bone_height": 1.408},
	{"scene": preload("res://models/zombies/zombie_arm.glb"), "head_bone_height": 1.127},
]
const ANIM_WALK := ["CharacterArmature|Walk"]
const ANIM_RUN := ["CharacterArmature|Run", "CharacterArmature|Walk"]
const ANIM_IDLE := ["CharacterArmature|Idle"]
const ANIM_ATTACK := ["CharacterArmature|Punch", "CharacterArmature|Run_Attack", "CharacterArmature|Idle_Attack"]
const ANIM_HIT := ["CharacterArmature|HitReact"]
const ANIM_DEATH := ["CharacterArmature|Death"]
const ANIM_CLIMB := ["CharacterArmature|Jump_Idle", "CharacterArmature|Walk"]
## Ground speed (m/s) the walk and run animations look right at.
const WALK_ANIM_SPEED := 1.1
const RUN_ANIM_SPEED := 3.0
## audio/zombies/zombie-1.ogg ... zombie-24.ogg
const SOUND_COUNT := 24

static var _sound_cache: Array[AudioStream] = []

var mode: ZombiesMode = null
var window: BarricadeWindow = null
var max_health := 150.0
var health := 150.0
var move_speed := 1.1
var attack_damage := 40.0
var attack_interval := 1.1
var tear_interval := 1.2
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
var _anim: AnimationPlayer
var _swipe := 0.0
var _swipe_started := false
var _flinch := 0.0
var _groan_clock := randf_range(0.5, 4.0)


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
		_die(false, false, false)


## Called by guns, melee weapons and explosions.
func take_damage(amount: float, hit_position: Vector3, _direction: Vector3, _force: float, source: Node3D = null) -> void:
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
		_die(headshot, melee, true)
	elif mode:
		mode.zombie_hurt(self)


func is_climbing() -> bool:
	return _state == "climb"


func _die(headshot: bool, melee: bool, pays: bool) -> void:
	if dead:
		return
	dead = true
	if window and window.occupant == self:
		window.occupant = null
	if pays:
		died.emit(self, headshot, melee)
	# Bullets pass through the body while it falls; the mode stops counting it as alive.
	collision_layer = 0
	collision_mask = 1
	_play_sound(2.0)
	if mode:
		mode.add_body(self)
	if _anim and not _anim_name(ANIM_DEATH).is_empty():
		_play(ANIM_DEATH, 1.2, true)
		get_tree().create_timer(BODY_TIME).timeout.connect(queue_free)
	else:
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
		_start_swipe()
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
			_start_swipe()
			_play_sound(0.0)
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


func _start_swipe() -> void:
	_swipe = 1.0
	_swipe_started = true


func _set_state(state: String) -> void:
	_state = state
	_state_time = 0.0


# --- Model, animation and sound ---

func _animate(delta: float, moving: bool) -> void:
	_groan_clock -= delta
	if _groan_clock <= 0.0:
		_groan_clock = randf_range(3.0, 8.0)
		_play_sound(randf_range(-6.0, -2.0))
	if _anim == null:
		return
	if _swipe > 0.0 and _swipe_started:
		_swipe_started = false
		_play(ANIM_ATTACK, 1.4, true)
		return
	if _anim.current_animation == _anim_name(ANIM_ATTACK) and _anim.is_playing():
		return
	if _flinch > 0.8 and _anim.current_animation != _anim_name(ANIM_HIT):
		_play(ANIM_HIT, 1.5, true)
		return
	if _anim.current_animation == _anim_name(ANIM_HIT) and _anim.is_playing():
		return
	if _state == "climb":
		_play(ANIM_CLIMB, 1.2)
	elif moving:
		# Match the leg speed to how fast it really moves.
		if move_speed > 1.8:
			_play(ANIM_RUN, move_speed / RUN_ANIM_SPEED)
		else:
			_play(ANIM_WALK, move_speed / WALK_ANIM_SPEED)
	else:
		_play(ANIM_IDLE, 1.0)


func _play(names: Array, speed := 1.0, restart := false) -> void:
	var animation := _anim_name(names)
	if animation.is_empty():
		return
	if restart or _anim.current_animation != animation:
		_anim.play(animation, 0.15)
		if restart:
			_anim.seek(0.0, true)
	_anim.speed_scale = speed


## The first of `names` this model has (not every zombie has every animation).
func _anim_name(names: Array) -> String:
	for animation: String in names:
		if _anim.has_animation(animation):
			return animation
	return ""


func _build_model() -> void:
	var pick: Dictionary = MODELS.pick_random()
	_model = (pick.scene as PackedScene).instantiate() as Node3D
	_model.name = "ZombieModel"
	# Scale so the head lands where the head hit box is. The models face +Z, zombies face -Z.
	_model.scale = Vector3.ONE * (HEAD_HEIGHT - 0.14) / float(pick.head_bone_height)
	_model.rotation.y = PI
	add_child(_model)
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	_anim = players[0] as AnimationPlayer
	for names in [ANIM_WALK, ANIM_RUN, ANIM_IDLE]:
		var animation := _anim_name(names)
		if not animation.is_empty():
			_anim.get_animation(animation).loop_mode = Animation.LOOP_LINEAR
	_play(ANIM_IDLE)
	_anim.seek(randf() * 0.5, true)


static func _sounds() -> Array[AudioStream]:
	if _sound_cache.is_empty():
		for i in range(1, SOUND_COUNT + 1):
			_sound_cache.append(load("res://audio/zombies/zombie-%d.ogg" % i) as AudioStream)
	return _sound_cache


func _play_sound(volume_db: float) -> void:
	Sfx.play_at(self, _sounds().pick_random(), volume_db, 0.12)
