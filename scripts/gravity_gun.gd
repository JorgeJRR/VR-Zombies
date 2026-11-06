class_name GravityGun
extends Grabbable
## Gravity gun: hold the trigger on a loose item and it floats in front of the gun. Move your hand
## to move it. A or X pushes it further away, B or Y pulls it closer (PC: R and F). Let go of the
## trigger to shove it forward. Gravity comes back the moment it leaves the beam.
## The model is built in code, so the scene only needs this script on a RigidBody3D.

## How far it reaches (m).
@export var max_range := 30.0
## Closest and furthest the held item floats from the muzzle (m).
@export var min_hold := 1.2
@export var max_hold := 14.0
## How far each A/X or B/Y press moves the held item (m).
@export var step := 1.5
## How fast a shoved item flies (m/s).
@export var shove_speed := 18.0
@export var body_color := Color(0.6, 0.3, 0.95)

var target: RigidBody3D = null

var _hold_distance := 3.0
var _muzzle: Marker3D
var _beam: Node3D
var _glow: StandardMaterial3D
var _pulse_timer := 0.0

static var _beam_material: StandardMaterial3D


func _ready() -> void:
	_build_model()
	super._ready()
	released.connect(func(_hand: Node3D) -> void: _drop_target(false))


func on_trigger_pressed(hand: VRHand) -> void:
	var from := _muzzle.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from + _forward() * max_range, 4 | 8)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var body := hit.get("collider") as RigidBody3D if not hit.is_empty() else null
	if body == null or not _can_hold(body):
		Sfx.play_at(self, Sfx.dry_click(), -6.0)
		if hand:
			hand.pulse(0.1, 0.02)
		return
	target = body
	_hold_distance = clampf(from.distance_to(body.global_position), min_hold, max_hold)
	if target.freeze:
		target.freeze = false
	target.sleeping = false
	Sfx.play_at(self, Sfx.pin_pull(), -4.0, 0.1)
	if hand:
		hand.pulse(0.5, 0.06)


func on_trigger_released(_hand: VRHand) -> void:
	_drop_target(true)


## A or X: push the held item further away.
func on_button_ax(hand: VRHand) -> void:
	if target == null:
		return
	_hold_distance = minf(_hold_distance + step, max_hold)
	hand.pulse(0.2, 0.03)


## B or Y: pull the held item closer.
func on_button_by(hand: VRHand) -> void:
	if target == null:
		return
	_hold_distance = maxf(_hold_distance - step, min_hold)
	hand.pulse(0.2, 0.03)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if target != null and (not is_instance_valid(target) or _busy(target)):
		_drop_target(false)
	_beam.visible = target != null
	_glow.emission_energy_multiplier = 2.5 if target != null else 0.4
	if target == null:
		return
	var spot := _muzzle.global_position + _forward() * _hold_distance
	var offset := spot - target.global_position
	var distance := offset.length()
	# Fast when far, gently settling when close. No gravity while it floats.
	var speed := minf(12.0, distance * 8.0)
	target.gravity_scale = 0.0
	target.linear_velocity = target.linear_velocity.lerp(offset.normalized() * speed if distance > 0.01 else Vector3.ZERO, 0.3)
	target.angular_velocity *= 0.92
	ToolModel.aim_beam(_beam, _muzzle.global_position, target.global_position)
	_pulse_timer -= delta
	if _pulse_timer <= 0.0 and held_by:
		_pulse_timer = 0.12
		held_by.pulse(0.06, 0.04)


func _can_hold(body: RigidBody3D) -> bool:
	return body is Grabbable and not _busy(body)


## Someone is holding or wearing it.
func _busy(body: RigidBody3D) -> bool:
	var item := body as Grabbable
	return item != null and (item.is_held() or item.holstered_in != null)


func _drop_target(shove: bool) -> void:
	if is_instance_valid(target):
		target.gravity_scale = 1.0
		if shove and not _busy(target):
			target.linear_velocity = _forward() * shove_speed
	target = null


func _forward() -> Vector3:
	return -_muzzle.global_basis.z.normalized()


func _build_model() -> void:
	if _beam_material == null:
		_beam_material = StandardMaterial3D.new()
		_beam_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_beam_material.albedo_color = Color(0.8, 0.6, 1.0, 0.55)
		_beam_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var paint := ToolModel.paint(body_color, 0.45)
	var dark := ToolModel.paint(Color(0.1, 0.1, 0.12), 0.4, 0.6)
	_glow = ToolModel.paint(Color(0.8, 0.6, 1.0), 0.3, 0.0, 0.4)

	var model := Node3D.new()
	model.name = "Model"
	add_child(model)
	ToolModel.box(model, Vector3(0.07, 0.07, 0.2), Vector3(0, 0.01, -0.02), paint)
	ToolModel.box(model, Vector3(0.035, 0.1, 0.045), Vector3(0, -0.06, 0.05), dark, Vector3(-15, 0, 0))
	# Two open claws at the front, with a glowing core between them.
	for side: float in [-1.0, 1.0]:
		ToolModel.box(model, Vector3(0.018, 0.05, 0.1), Vector3(side * 0.04, 0.01, -0.2), dark)
	ToolModel.cylinder(model, 0.02, 0.05, Vector3(0, 0.01, -0.2), _glow)

	_muzzle = Marker3D.new()
	_muzzle.name = "Muzzle"
	_muzzle.position = Vector3(0, 0.01, -0.26)
	add_child(_muzzle)
	var grip := Marker3D.new()
	grip.name = "GripPoint"
	grip.position = Vector3(0, -0.05, 0.05)
	add_child(grip)
	ToolModel.collision_box(self, Vector3(0.07, 0.14, 0.3), Vector3(0, -0.01, -0.07))

	_beam = ToolModel.make_beam(_beam_material)
	add_child(_beam)
