class_name GrappleGun
extends Grabbable
## Grappling gun. Point it at a wall or building: a green dot shows where the hook will catch.
## Trigger: fire the hook. Keep holding the trigger to reel yourself in. The rope swings you
## around, and when you let go of the trigger you fly on with the speed you had.
## Hold one in each hand to sling yourself from tower to tower.
## The model is built in code, so the scene only needs this script on a RigidBody3D.

## How far the hook reaches (m).
@export var max_range := 90.0
## How fast the rope gets shorter while you hold the trigger (m/s).
@export var reel_speed := 13.0
## Extra pull towards the hook (m/s²).
@export var pull_accel := 14.0
## Top speed you can reach on the rope (m/s).
@export var max_speed := 32.0
## How fast the hook flies (m/s).
@export var hook_speed := 220.0
## When you're reeled in this close to the hook you get popped up over the edge (m).
@export var pop_distance := 1.7
## Upward speed of that pop (m/s). 6.5 lifts you about 2 m.
@export var pop_speed := 6.5
@export var body_color := Color(0.95, 0.55, 0.1)

enum State { READY, FLYING, ATTACHED, RETURNING }

var state := State.READY
var anchor := Vector3.ZERO
var rope_length := 0.0

var _player: XRPlayer = null
var _counted := false
var _hook_pos := Vector3.ZERO
var _hook_target := Vector3.ZERO
var _hook_hit := false
var _trigger_down := false
var _haptic_timer := 0.0

var _muzzle: Marker3D
var _hook_rest: MeshInstance3D
var _rope: MeshInstance3D
var _hook: MeshInstance3D
var _aim_dot: MeshInstance3D

static var _rope_material: StandardMaterial3D
static var _dot_material: StandardMaterial3D


func _ready() -> void:
	_build_model()
	super._ready()
	add_to_group("grapple_gun")
	released.connect(func(_hand: Node3D) -> void: _detach(true))


func _exit_tree() -> void:
	_set_counted(false)


func on_trigger_pressed(hand: VRHand) -> void:
	_trigger_down = true
	if state != State.READY:
		return
	var from := _muzzle.global_position
	var direction := -_muzzle.global_basis.z.normalized()
	var hit := _cast(from, direction)
	_hook_hit = not hit.is_empty()
	_hook_target = hit.position if _hook_hit else from + direction * max_range
	_hook_pos = from
	state = State.FLYING
	Sfx.play_at(self, Sfx.slide_forward(), 0.0, 0.1)
	if hand:
		hand.pulse(0.5, 0.05)


func on_trigger_released(_hand: VRHand) -> void:
	_trigger_down = false
	if state == State.ATTACHED or state == State.FLYING:
		_detach(false)


## B / Y: let go of the rope (same as letting go of the trigger).
func on_button_by(_hand: VRHand) -> void:
	_detach(false)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	match state:
		State.FLYING:
			_hook_pos = _hook_pos.move_toward(_hook_target, hook_speed * delta)
			if _hook_pos.distance_to(_hook_target) < 0.01:
				if _hook_hit and _trigger_down and is_held():
					_attach()
				else:
					state = State.RETURNING
		State.RETURNING:
			var home := _muzzle.global_position
			_hook_pos = _hook_pos.move_toward(home, hook_speed * 1.5 * delta)
			if _hook_pos.distance_to(home) < 0.05:
				state = State.READY
		State.ATTACHED:
			if not is_held() or _player == null or not is_instance_valid(_player):
				_detach(false)
			else:
				_pull(delta)


func _process(_delta: float) -> void:
	_update_aim_dot()
	var hook_out := state != State.READY
	_hook_rest.visible = not hook_out
	_rope.visible = hook_out
	_hook.visible = hook_out
	if hook_out:
		var from := _muzzle.global_position
		var to := anchor if state == State.ATTACHED else _hook_pos
		_hook.global_position = to
		var length := from.distance_to(to)
		if length > 0.02:
			var direction := (to - from) / length
			var up := Vector3.UP if absf(direction.y) < 0.99 else Vector3.RIGHT
			_rope.global_transform = Transform3D(Basis.looking_at(direction, up), (from + to) * 0.5)
			_rope.scale = Vector3(1, 1, length)


# --- Rope physics ---

func _attach() -> void:
	_player = get_tree().get_first_node_in_group("player") as XRPlayer
	if _player == null:
		state = State.RETURNING
		return
	anchor = _hook_target
	rope_length = _body_center().distance_to(anchor)
	state = State.ATTACHED
	_set_counted(true)
	Sfx.play_at_position(self, anchor, Sfx.impact_hard(), 0.0, 0.1)
	if held_by:
		held_by.pulse(0.8, 0.08)


func _detach(instant: bool) -> void:
	_set_counted(false)
	if state == State.ATTACHED:
		_hook_pos = anchor
	if state != State.READY:
		state = State.READY if instant else State.RETURNING


func _set_counted(on: bool) -> void:
	if on == _counted:
		return
	_counted = on
	if _player and is_instance_valid(_player):
		_player.grapples = maxi(_player.grapples + (1 if on else -1), 0)


func _body_center() -> Vector3:
	return _player.global_position + Vector3(0, 1.0, 0)


func _pull(delta: float) -> void:
	var to := anchor - _body_center()
	var distance := to.length()
	if distance < 0.01:
		return
	var direction := to / distance
	rope_length = minf(rope_length, distance)
	# Reeled all the way in: pop up and over the ledge, then let go.
	if _trigger_down and distance < pop_distance:
		var flat := Vector3(direction.x, 0, direction.z)
		_player.launch(flat.normalized() * 3.0 + Vector3.UP * pop_speed if flat.length() > 0.05 else Vector3.UP * pop_speed)
		if held_by:
			held_by.pulse(0.6, 0.06)
		_detach(false)
		return
	if _trigger_down:
		rope_length = maxf(rope_length - reel_speed * delta, 1.0)
		if distance > 1.5:
			_player.velocity += direction * pull_accel * delta
	# The rope can't stretch: cancel speed away from the hook and pull back to the rope length.
	var toward := _player.velocity.dot(direction)
	var needed := maxf(distance - rope_length, 0.0) * 6.0
	if toward < needed:
		_player.velocity += direction * (needed - toward)
	_player.velocity = _player.velocity.limit_length(max_speed)
	_haptic_timer -= delta
	if _haptic_timer <= 0.0 and held_by:
		_haptic_timer = 0.1
		held_by.pulse(clampf(_player.velocity.length() / max_speed, 0.05, 0.35), 0.03)


func _cast(from: Vector3, direction: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, from + direction * max_range, 1, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query)


func _update_aim_dot() -> void:
	if not is_held() or state != State.READY:
		_aim_dot.visible = false
		return
	var from := _muzzle.global_position
	var hit := _cast(from, -_muzzle.global_basis.z.normalized())
	_aim_dot.visible = not hit.is_empty()
	if _aim_dot.visible:
		var point: Vector3 = hit.position
		_aim_dot.global_position = point
		_aim_dot.scale = Vector3.ONE * clampf(from.distance_to(point) * 0.025, 0.4, 3.0)


# --- Model ---

func _build_model() -> void:
	if _rope_material == null:
		_rope_material = StandardMaterial3D.new()
		_rope_material.albedo_color = Color(0.85, 0.8, 0.65)
		_rope_material.roughness = 0.9
		_dot_material = StandardMaterial3D.new()
		_dot_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_dot_material.albedo_color = Color(0.2, 1.0, 0.3)
		_dot_material.no_depth_test = true
	var paint := StandardMaterial3D.new()
	paint.albedo_color = body_color
	paint.roughness = 0.5
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.12, 0.12, 0.13)
	dark.metallic = 0.6
	dark.roughness = 0.4

	var model := Node3D.new()
	model.name = "Model"
	add_child(model)
	_box(model, Vector3(0.05, 0.065, 0.2), Vector3(0, 0.01, -0.03), paint)
	_box(model, Vector3(0.032, 0.1, 0.04), Vector3(0, -0.055, 0.05), dark, Vector3(-15, 0, 0))
	_box(model, Vector3(0.012, 0.03, 0.03), Vector3(0, -0.03, 0.005), dark)
	var barrel := MeshInstance3D.new()
	var tube := CylinderMesh.new()
	tube.top_radius = 0.018
	tube.bottom_radius = 0.018
	tube.height = 0.08
	tube.radial_segments = 12
	tube.material = dark
	barrel.mesh = tube
	barrel.rotation_degrees.x = 90.0
	barrel.position = Vector3(0, 0.015, -0.17)
	model.add_child(barrel)
	# Hook at rest in the barrel.
	_hook_rest = _box(model, Vector3(0.045, 0.012, 0.02), Vector3(0, 0.015, -0.215), dark)
	_box(_hook_rest, Vector3(0.012, 0.045, 0.02), Vector3.ZERO, dark)

	_muzzle = Marker3D.new()
	_muzzle.name = "Muzzle"
	_muzzle.position = Vector3(0, 0.015, -0.22)
	add_child(_muzzle)
	var grip := Marker3D.new()
	grip.name = "GripPoint"
	grip.position = Vector3(0, -0.05, 0.05)
	add_child(grip)
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.055, 0.12, 0.26)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = Vector3(0, -0.01, -0.05)
	add_child(collision)

	var rope_mesh := BoxMesh.new()
	rope_mesh.size = Vector3(0.008, 0.008, 1.0)
	rope_mesh.material = _rope_material
	_rope = MeshInstance3D.new()
	_rope.mesh = rope_mesh
	_rope.top_level = true
	_rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rope.visible = false
	add_child(_rope)
	var hook_mesh := BoxMesh.new()
	hook_mesh.size = Vector3(0.12, 0.12, 0.12)
	hook_mesh.material = dark
	_hook = MeshInstance3D.new()
	_hook.mesh = hook_mesh
	_hook.top_level = true
	_hook.visible = false
	add_child(_hook)
	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.06
	dot_mesh.height = 0.12
	dot_mesh.radial_segments = 8
	dot_mesh.rings = 4
	dot_mesh.material = _dot_material
	_aim_dot = MeshInstance3D.new()
	_aim_dot.mesh = dot_mesh
	_aim_dot.top_level = true
	_aim_dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_aim_dot.visible = false
	add_child(_aim_dot)


func _box(parent: Node3D, size: Vector3, pos: Vector3, material: Material, rotation_deg := Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	instance.rotation_degrees = rotation_deg
	parent.add_child(instance)
	return instance
