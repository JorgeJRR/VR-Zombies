class_name XRPlayer
extends CharacterBody3D
## The VR player.
## - Your body follows your real head, so you can also walk around your play space.
## - Swing your arms up and down (one up while the other goes down) to walk.
## - Move both hands up quickly at the same time to jump.
## - Left thumbstick also moves, right thumbstick snap-turns.

@export_group("Arm-swing walking")
## Only swings where both hands move in opposite directions count, so moving one hand
## (reloading, aiming) never walks you. Bigger and faster swings = faster movement.
## Swing speed (m/s, both hands) where you start moving. Raise it if you move by accident.
@export var swing_deadzone := 0.6
## Swing speed (m/s) that gives full running speed.
@export var swing_full_speed := 2.6
## Slowest walking speed once you're past the deadzone (m/s).
@export var min_walk_speed := 0.8
## Top running speed (m/s).
@export var max_walk_speed := 6.0
## How quickly speed follows your swinging. Lower = smoother, higher = snappier.
@export var swing_response := 3.5
## Walk where you look (on) or where your controllers point (off).
@export var walk_toward_head := true

@export_group("Jump gesture")
## Both hands must move up at least this fast (m/s) to jump.
## Raise it if you jump by accident, lower it if jumping is hard.
@export var jump_hand_speed := 1.8
@export var jump_velocity := 4.5
@export var jump_cooldown := 0.5

@export_group("Thumbsticks")
@export var stick_move_enabled := true
@export var stick_move_speed := 2.5
@export var snap_turn_degrees := 30.0

@export_group("Physics")
@export var gravity := 9.8
@export var ground_accel := 10.0
@export var air_accel := 2.0
@export var respawn_below_y := -20.0
## Fastest falling speed (m/s), like air resistance on a long fall.
@export var max_fall_speed := 50.0

@export_group("Grappling")
## How much walking input steers you while flying after a grapple swing.
@export var fling_steer := 1.5
## How quickly you slow down while flying after a grapple swing (per second).
@export var fling_air_drag := 0.08

@export_group("Health")
@export var max_health := 100.0
## Seconds without taking damage before health starts coming back.
@export var regen_delay := 5.0
@export var regen_per_second := 4.0

signal died
signal damaged(amount: float)

@onready var origin: XROrigin3D = $XROrigin3D
@onready var camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left_hand: VRHand = $XROrigin3D/LeftHand
@onready var right_hand: VRHand = $XROrigin3D/RightHand
@onready var body_shape: CollisionShape3D = $CollisionShape3D
@onready var holsters: Holsters = $Holsters

var desktop_mode := false
var desktop_controls: DesktopControls
## Grappling hooks attached right now (counted by GrappleGun).
var grapples := 0

var _flinging := false
## Extra acceleration from a worn jetpack (set by Jetpack every physics frame).
var jet_accel := Vector3.ZERO
var _fling_grace := 0.0

## The seat you're sitting in (cars). While seated you ride along with it and don't walk.
var seat: Node3D = null
var _seat_offset := Transform3D.IDENTITY
var _desktop_yaw := 0.0

var _spawn: Transform3D
var _capsule: CapsuleShape3D
var _have_prev := false
var _prev_left := Vector3.ZERO
var _prev_right := Vector3.ZERO
var _prev_head := Vector3.ZERO
var _vel_left := 0.0
var _vel_right := 0.0
var _swing := 0.0
var _jump_cooldown_left := 0.0
var _jump_buffer := 0.0
var _snap_ready := true
var _desktop_pitch := 0.0
var _step_distance := 0.0
var _was_on_floor := true
var _fall_speed := 0.0

var health := 100.0
var _since_damage := 0.0
var _hurt_flash := 0.0
var _overlay_material: ShaderMaterial
var _wrist_label: Label3D

var _heartbeat_timer := 0.0

## Blood around the edges of your view. The more health you've lost, the further it creeps in.
## Uses SCREEN_UV so it lines up with the edges of each eye in VR and the screen on PC.
const OVERLAY_SHADER := "
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, blend_mul, shadows_disabled;
uniform float missing = 0.0;
uniform float hurt = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * noise(p); p *= 2.1; a *= 0.5; }
	return v;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = (uv - 0.5) * 2.0;
	float edge = max(abs(c.x), abs(c.y)) * 0.6 + length(c) * 0.4;
	float splat = fbm(uv * 5.0);
	// Drips running down from the top edge.
	float drips = smoothstep(0.55, 0.9, noise(vec2(uv.x * 22.0, 0.0))) * smoothstep(0.35, 0.0, uv.y) * 0.5;
	// Slow pulse when badly hurt.
	float pulse = missing > 0.6 ? (0.5 + 0.5 * sin(TIME * 7.0)) * 0.12 * missing : 0.0;
	float reach = mix(1.25, 0.55, missing) - pulse - hurt * 0.15;
	float blood = smoothstep(reach, reach + 0.18, edge + (splat - 0.5) * 0.55 + drips);
	float amount = clamp(missing * 1.6, 0.0, 1.0);
	vec3 dark = vec3(0.25, 0.0, 0.0);
	vec3 bright = vec3(0.75, 0.04, 0.03);
	// Multiply blending: 1 = no change, the blood colour darkens and reddens what is behind it.
	float a = clamp(blood * (0.35 + 0.55 * amount) * step(0.02, missing + hurt) + hurt * 0.25 * smoothstep(0.3, 1.2, edge), 0.0, 0.95);
	ALBEDO = mix(vec3(1.0), mix(dark, bright, splat), a);
}
"


func _ready() -> void:
	add_to_group("player")
	_spawn = global_transform
	health = max_health
	_capsule = (body_shape.shape as CapsuleShape3D).duplicate()
	body_shape.shape = _capsule
	_build_damage_overlay()
	_wrist_label = left_hand.get_node_or_null("WristDisplay") as Label3D
	set_status("")


# --- Health ---

## Called by enemies (and anything else that hurts the player).
func take_damage(amount: float, _hit_position := Vector3.ZERO, _direction := Vector3.ZERO, _force := 0.0, _source: Node3D = null) -> void:
	if health <= 0.0:
		return
	var survival := get_tree().get_first_node_in_group("survival")
	if survival and survival.call("is_player_protected"):
		return
	# A worn military vest stops most of a hit to the torso.
	var vest := holsters.worn_vest() if holsters else null
	if vest:
		amount = vest.reduce(amount, _hit_position, holsters.global_position.y, camera.global_position.y - 0.18)
	health = maxf(health - amount, 0.0)
	_since_damage = 0.0
	_hurt_flash = minf(_hurt_flash + 0.5 + amount / 40.0, 1.0)
	damaged.emit(amount)
	left_hand.pulse(0.6, 0.12)
	right_hand.pulse(0.6, 0.12)
	Sfx.play_at(self, Sfx.impact_flesh(), 2.0, 0.1)
	if health <= 0.0:
		died.emit()


func heal(amount: float) -> void:
	health = minf(health + amount, max_health)


func full_heal() -> void:
	health = max_health
	_hurt_flash = 0.0


## Text on your left wrist (VR) and at the top right of the screen (PC mode).
func set_status(text: String) -> void:
	if _wrist_label:
		_wrist_label.text = text
		_wrist_label.visible = not text.is_empty()
	if desktop_controls:
		desktop_controls.set_status(text)


# --- Moving the player ---

func get_spawn() -> Transform3D:
	return _spawn


## Where you respawn if you fall out of the world.
func set_spawn(where: Transform3D) -> void:
	_spawn = where


## Moves the player to a spot, facing that spot's -Z direction.
func teleport(where: Transform3D) -> void:
	velocity = Vector3.ZERO
	_flinging = false
	global_position = where.origin
	var wanted := -where.basis.z
	wanted.y = 0.0
	var current := -camera.global_basis.z
	current.y = 0.0
	if wanted.length_squared() > 0.001 and current.length_squared() > 0.001:
		_turn_around_head(current.normalized().signed_angle_to(wanted.normalized(), Vector3.UP))
	var cam := camera.global_position
	origin.global_position -= Vector3(cam.x - global_position.x, 0, cam.z - global_position.z)


func _update_health(delta: float) -> void:
	_since_damage += delta
	if health > 0.0 and health < max_health and _since_damage > regen_delay:
		health = minf(health + regen_per_second * delta, max_health)
	_hurt_flash = move_toward(_hurt_flash, 0.0, delta * 1.5)
	var missing := 1.0 - health / max_health
	_overlay_material.set_shader_parameter("hurt", _hurt_flash)
	_overlay_material.set_shader_parameter("missing", missing)
	# Heartbeat when health is low.
	if health > 0.0 and health < max_health * 0.35:
		_heartbeat_timer -= delta
		if _heartbeat_timer <= 0.0:
			_heartbeat_timer = lerpf(0.55, 0.9, health / (max_health * 0.35))
			Sfx.play_at(camera, Sfx.heartbeat(), -2.0)
			left_hand.pulse(0.15, 0.05)
	else:
		_heartbeat_timer = 0.0


## A red vignette in front of the eyes when you get hurt.
func _build_damage_overlay() -> void:
	var shader := Shader.new()
	shader.code = OVERLAY_SHADER
	_overlay_material = ShaderMaterial.new()
	_overlay_material.shader = shader
	_overlay_material.render_priority = 100
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var overlay := MeshInstance3D.new()
	overlay.name = "DamageOverlay"
	overlay.mesh = quad
	overlay.material_override = _overlay_material
	overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	overlay.position = Vector3(0, 0, -0.08)
	camera.add_child(overlay)


## PC mode: keyboard and mouse instead of a headset.
func enable_desktop_mode() -> void:
	desktop_mode = true
	camera.position = Vector3(0, 1.7, 0)
	for hand in [left_hand, right_hand]:
		hand.desktop_mode = true
		hand.visible = true
		if "show_when_tracked" in hand:
			hand.show_when_tracked = false
	desktop_controls = DesktopControls.new()
	desktop_controls.name = "DesktopControls"
	desktop_controls.player = self
	add_child(desktop_controls)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# --- Sitting in a seat (cars) ---

## Sits down: your head goes to the seat node's position, facing its -Z.
## You then move with the seat until stand_up() is called.
func sit_in(new_seat: Node3D) -> void:
	seat = new_seat
	velocity = Vector3.ZERO
	_flinging = false
	body_shape.set_deferred("disabled", true)
	_desktop_yaw = 0.0
	if desktop_mode:
		camera.rotation.y = 0.0
	var seat_transform := seat.global_transform
	var wanted := -seat_transform.basis.z
	wanted.y = 0.0
	var current := -camera.global_basis.z
	current.y = 0.0
	if wanted.length_squared() > 0.001 and current.length_squared() > 0.001:
		_turn_around_head(current.normalized().signed_angle_to(wanted.normalized(), Vector3.UP))
	origin.global_position += seat_transform.origin - camera.global_position
	_seat_offset = seat_transform.affine_inverse() * origin.global_transform
	_sync_seat()


## Sets your head back at the seat (re-centre after leaning around).
func recenter_in_seat() -> void:
	if seat:
		sit_in(seat)


## Gets up and moves to `where` (facing its -Z).
func stand_up(where: Transform3D) -> void:
	seat = null
	body_shape.set_deferred("disabled", false)
	_desktop_yaw = 0.0
	if desktop_mode:
		camera.rotation.y = 0.0
	# Level the play space again (the car may have been tilted).
	var forward := -origin.global_basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.001:
		forward = Vector3.FORWARD
	origin.global_basis = Basis.looking_at(forward.normalized(), Vector3.UP)
	origin.position.y = 0.0
	teleport(where)


func _process(_delta: float) -> void:
	# Again right before drawing, so you sit still in a fast car (the car moved during physics).
	if seat and is_instance_valid(seat):
		_sync_seat()


func _sync_seat() -> void:
	var t := seat.global_transform * _seat_offset
	global_position = t.origin
	origin.global_transform = t
	velocity = Vector3.ZERO


## Throws the player through the air (jump pads). Speed is kept until you land.
func launch(new_velocity: Vector3) -> void:
	velocity = new_velocity
	_flinging = true
	_fling_grace = 0.25


func respawn() -> void:
	if seat:
		stand_up(_spawn)
		return
	global_transform = _spawn
	velocity = Vector3.ZERO
	_flinging = false
	var cam := camera.global_position
	origin.global_position -= Vector3(cam.x - global_position.x, 0, cam.z - global_position.z)


func _physics_process(delta: float) -> void:
	_update_health(delta)
	if seat:
		if is_instance_valid(seat):
			_sync_seat()
			return
		stand_up(global_transform)
	_update_body_height()
	_follow_head(delta)

	var target := _arm_swing_velocity(delta) + _stick_velocity()
	if desktop_mode:
		target += _desktop_velocity()
	target = target.limit_length(_update_max_speed())
	_handle_snap_turn()

	var on_floor := is_on_floor()
	_fling_grace -= delta
	if grapples > 0:
		_flinging = true
	elif _flinging and on_floor and _fling_grace <= 0.0:
		_flinging = false
	var horizontal: Vector3
	if _flinging:
		# Swinging on a grapple or flying after letting go: keep your speed, steer only a little.
		horizontal = Vector3(velocity.x, 0, velocity.z) + target * fling_steer * delta
		horizontal *= 1.0 - fling_air_drag * delta
	else:
		var accel := ground_accel if on_floor else air_accel
		horizontal = Vector3(velocity.x, 0, velocity.z).lerp(target, clampf(accel * delta, 0.0, 1.0))
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	velocity.y = maxf(velocity.y - gravity * delta, -max_fall_speed)
	velocity += jet_accel * delta

	_jump_cooldown_left -= delta
	_jump_buffer -= delta
	if _jump_buffer > 0.0 and on_floor:
		velocity.y = jump_velocity
		_jump_buffer = 0.0

	_fall_speed = minf(velocity.y, 0.0)
	move_and_slide()
	_play_movement_sounds(delta)

	if global_position.y < respawn_below_y:
		respawn()


func _update_max_speed() -> float:
	return 5.5 if desktop_mode else max_walk_speed


## Footsteps while moving on the ground, and a thud when landing.
func _play_movement_sounds(delta: float) -> void:
	var on_floor := is_on_floor()
	if on_floor and not _was_on_floor and _fall_speed < -2.5:
		Sfx.play_at(self, Sfx.land(), -4.0, 0.08, "Footsteps")
		_step_distance = 0.0
	_was_on_floor = on_floor
	if not on_floor:
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	if speed < 0.3:
		_step_distance = 0.0
		return
	_step_distance += speed * delta
	var stride := 0.7 if speed < 3.0 else 1.0
	if _step_distance >= stride:
		_step_distance = 0.0
		Sfx.play_at(self, Sfx.footstep(), -14.0 + minf(speed, 6.0), 0.15, "Footsteps")


## Make the body capsule as tall as the player's real head height.
func _update_body_height() -> void:
	var height := clampf(camera.position.y, _capsule.radius * 2.0 + 0.01, 2.2)
	if absf(height - _capsule.height) > 0.01:
		_capsule.height = height
		body_shape.position.y = height * 0.5


## Move the body under the real head position (room-scale walking), without
## letting the player walk through walls.
func _follow_head(delta: float) -> void:
	var cam := camera.global_position
	var offset := Vector3(cam.x - global_position.x, 0, cam.z - global_position.z)
	if offset.length_squared() < 0.0001:
		return
	var saved_velocity := velocity
	var start := global_position
	velocity = offset / delta
	move_and_slide()
	var moved := global_position - start
	moved.y = 0
	# The origin moved together with the body; move it back so the view does not jump.
	origin.global_position -= moved
	velocity = saved_velocity


## Walking by swinging your arms, and the two-hands-up jump gesture.
func _arm_swing_velocity(delta: float) -> Vector3:
	if desktop_mode or not _hands_tracked():
		_have_prev = false
		_swing = 0.0
		return Vector3.ZERO

	# Positions inside the play space, so moving the player does not count as swinging.
	var l := left_hand.position
	var r := right_hand.position
	var h := camera.position
	if not _have_prev:
		_prev_left = l
		_prev_right = r
		_prev_head = h
		_have_prev = true
		return Vector3.ZERO

	# Vertical hand speed relative to the head, so crouching or standing up does not count.
	var head_vy := (h.y - _prev_head.y) / delta
	var raw_left := (l.y - _prev_left.y) / delta - head_vy
	var raw_right := (r.y - _prev_right.y) / delta - head_vy
	_prev_left = l
	_prev_right = r
	_prev_head = h

	var smooth := 1.0 - exp(-25.0 * delta)
	_vel_left = lerpf(_vel_left, raw_left, smooth)
	_vel_right = lerpf(_vel_right, raw_right, smooth)

	# Jump: both hands going up fast at the same time.
	if minf(_vel_left, _vel_right) > jump_hand_speed and _jump_cooldown_left <= 0.0:
		_jump_buffer = 0.2
		_jump_cooldown_left = jump_cooldown

	# Walk: both hands moving, in opposite directions (one up, one down).
	# Using the slower hand means a single moving hand never counts.
	var alternating := 0.0
	if signf(_vel_left) != signf(_vel_right):
		alternating = minf(absf(_vel_left), absf(_vel_right))
	_swing = lerpf(_swing, alternating, 1.0 - exp(-swing_response * delta))
	if _swing <= swing_deadzone:
		return Vector3.ZERO
	# Faster / bigger swings move you faster, up to the top speed.
	var amount := clampf((_swing - swing_deadzone) / maxf(swing_full_speed - swing_deadzone, 0.01), 0.0, 1.0)
	var speed := lerpf(min_walk_speed, max_walk_speed, amount)

	var direction: Vector3
	if walk_toward_head:
		direction = -camera.global_basis.z
	else:
		direction = -(left_hand.global_basis.z + right_hand.global_basis.z)
	direction.y = 0
	if direction.length_squared() < 0.0001:
		return Vector3.ZERO
	return direction.normalized() * speed


func _stick_velocity() -> Vector3:
	if not stick_move_enabled or desktop_mode:
		return Vector3.ZERO
	var stick := left_hand.get_vector2("primary")
	if stick.length() < 0.2:
		return Vector3.ZERO
	return _flat_direction(stick) * stick_move_speed


func _handle_snap_turn() -> void:
	if desktop_mode:
		return
	var x := right_hand.get_vector2("primary").x
	if _snap_ready and absf(x) > 0.7:
		_snap_ready = false
		_turn_around_head(-signf(x) * deg_to_rad(snap_turn_degrees))
	elif absf(x) < 0.3:
		_snap_ready = true


func _turn_around_head(angle: float) -> void:
	var pivot := camera.global_position
	var t := origin.global_transform
	t.origin -= pivot
	t = t.rotated(Vector3.UP, angle)
	t.origin += pivot
	origin.global_transform = t


## Converts a 2D input (x = right, y = forward) to a flat world direction based on where you look.
func _flat_direction(input: Vector2) -> Vector3:
	var forward := -camera.global_basis.z
	forward.y = 0
	var right := camera.global_basis.x
	right.y = 0
	return (forward.normalized() * input.y + right.normalized() * input.x).limit_length(1.0)


# --- Desktop fallback (no headset) ---

func _desktop_velocity() -> Vector3:
	var input := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S)))
	# Crouch with Ctrl.
	var crouching := Input.is_physical_key_pressed(KEY_CTRL)
	camera.position.y = move_toward(camera.position.y, 1.1 if crouching else 1.7, get_physics_process_delta_time() * 3.0)
	if input == Vector2.ZERO:
		return Vector3.ZERO
	var speed := 5.5 if Input.is_physical_key_pressed(KEY_SHIFT) and not crouching else 3.0
	if crouching:
		speed = 1.5
	return _flat_direction(input.normalized()) * speed


func _unhandled_input(event: InputEvent) -> void:
	if not desktop_mode:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		# Slower look when zoomed in through a scope.
		var zoom := camera.fov / 75.0
		if seat:
			# Seated: turn your head, not the seat.
			_desktop_yaw = clampf(_desktop_yaw - motion.relative.x * 0.003 * zoom, -2.3, 2.3)
			camera.rotation.y = _desktop_yaw
		else:
			_turn_around_head(-motion.relative.x * 0.003 * zoom)
		_desktop_pitch = clampf(_desktop_pitch - motion.relative.y * 0.003 * zoom, -1.4, 1.4)
		camera.rotation.x = _desktop_pitch
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if key.physical_keycode == KEY_SPACE:
			_jump_buffer = 0.2
		elif key.physical_keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _hands_tracked() -> bool:
	return left_hand.get_has_tracking_data() and right_hand.get_has_tracking_data()
