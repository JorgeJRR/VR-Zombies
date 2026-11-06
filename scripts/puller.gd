class_name PullerTool
extends Grabbable
## Puller: point it at any loose item (a gun, a magazine, a prop, a ragdoll...) and hold the trigger.
## A beam grabs it and pulls it to a spot just in front of the tool, where it floats until you
## grab it with your other hand or let go of the trigger.
## The model is built in code, so the scene only needs this script on a RigidBody3D.

## How far it reaches (m).
@export var max_range := 45.0
## How fast pulled items fly towards you (m/s).
@export var pull_speed := 14.0
## Where the item floats, in front of the muzzle (m).
@export var hold_distance := 0.45
@export var body_color := Color(0.25, 0.75, 0.95)

var target: RigidBody3D = null

var _muzzle: Marker3D
var _beam: Node3D
var _coil_material: StandardMaterial3D
var _hum: AudioStreamPlayer3D
var _pulse_timer := 0.0

static var _beam_material: StandardMaterial3D


func _ready() -> void:
	_build_model()
	super._ready()
	released.connect(func(_hand: Node3D) -> void: _let_go())


func on_trigger_pressed(hand: VRHand) -> void:
	var from := _muzzle.global_position
	var direction := -_muzzle.global_basis.z.normalized()
	var query := PhysicsRayQueryParameters3D.create(from, from + direction * max_range, 1 | 4 | 8 | 16)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var body := hit.get("collider") as RigidBody3D if not hit.is_empty() else null
	if body == null or not _can_pull(body):
		Sfx.play_at(self, Sfx.dry_click(), -6.0)
		if hand:
			hand.pulse(0.1, 0.02)
		return
	target = body
	if target.freeze:
		target.freeze = false
	target.sleeping = false
	Sfx.play_at(self, Sfx.pin_pull(), -2.0, 0.1)
	if hand:
		hand.pulse(0.5, 0.06)


func on_trigger_released(_hand: VRHand) -> void:
	_let_go()


func _can_pull(body: RigidBody3D) -> bool:
	if body is Grabbable:
		var item := body as Grabbable
		# Not something someone is holding or wearing.
		if item.is_held() or item.holstered_in != null:
			return false
	return true


func _let_go() -> void:
	if is_instance_valid(target):
		target.gravity_scale = 1.0
	target = null


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if target != null and (not is_instance_valid(target) or not is_held() or _taken(target)):
		_let_go()
	_beam.visible = target != null
	_coil_material.emission_energy_multiplier = 2.5 if target != null else 0.4
	if target == null:
		if _hum.playing:
			_hum.stop()
		return
	if not _hum.playing:
		_hum.play()
	var spot := _muzzle.global_position - _muzzle.global_basis.z.normalized() * hold_distance
	var offset := spot - target.global_position
	var distance := offset.length()
	# Fast when far, gently settling when close.
	var speed := minf(pull_speed, distance * 6.0)
	target.linear_velocity = target.linear_velocity.lerp(offset.normalized() * speed if distance > 0.01 else Vector3.ZERO, 0.25)
	target.angular_velocity *= 0.9
	target.gravity_scale = 0.0 if distance < 1.5 else 1.0
	_update_beam(target.global_position)
	_pulse_timer -= delta
	if _pulse_timer <= 0.0 and held_by:
		_pulse_timer = 0.12
		held_by.pulse(0.08 + clampf(distance / max_range, 0.0, 0.2), 0.04)


## The other hand grabbed it: job done.
func _taken(body: RigidBody3D) -> bool:
	return body is Grabbable and ((body as Grabbable).is_held() or (body as Grabbable).holstered_in != null)


func _update_beam(to: Vector3) -> void:
	var from := _muzzle.global_position
	var length := from.distance_to(to)
	if length < 0.01:
		_beam.visible = false
		return
	var forward := (to - from) / length
	var up := Vector3.UP if absf(forward.y) < 0.95 else Vector3.RIGHT
	_beam.global_transform = Transform3D(Basis.looking_at(forward, up), (from + to) * 0.5)
	_beam.scale = Vector3(1, 1, length)


func _build_model() -> void:
	if _beam_material == null:
		_beam_material = StandardMaterial3D.new()
		_beam_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_beam_material.albedo_color = Color(0.4, 0.9, 1.0, 0.55)
		_beam_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var paint := StandardMaterial3D.new()
	paint.albedo_color = body_color
	paint.roughness = 0.45
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.1, 0.1, 0.12)
	dark.metallic = 0.6
	dark.roughness = 0.4
	_coil_material = StandardMaterial3D.new()
	_coil_material.albedo_color = Color(0.3, 0.9, 1.0)
	_coil_material.emission_enabled = true
	_coil_material.emission = Color(0.3, 0.9, 1.0)
	_coil_material.emission_energy_multiplier = 0.4

	var model := Node3D.new()
	model.name = "Model"
	add_child(model)
	_box(model, Vector3(0.05, 0.06, 0.18), Vector3(0, 0.01, -0.02), paint)
	_box(model, Vector3(0.032, 0.1, 0.04), Vector3(0, -0.055, 0.05), dark, Vector3(-15, 0, 0))
	_box(model, Vector3(0.012, 0.03, 0.03), Vector3(0, -0.03, 0.005), dark)
	# Emitter: three glowing rings around a short barrel, with a dish at the front.
	_cylinder(model, 0.014, 0.12, Vector3(0, 0.012, -0.16), dark)
	for i in 3:
		_cylinder(model, 0.024, 0.012, Vector3(0, 0.012, -0.12 - i * 0.03), _coil_material)
	_cylinder(model, 0.04, 0.01, Vector3(0, 0.012, -0.225), dark)

	_muzzle = Marker3D.new()
	_muzzle.name = "Muzzle"
	_muzzle.position = Vector3(0, 0.012, -0.235)
	add_child(_muzzle)
	var grip := Marker3D.new()
	grip.name = "GripPoint"
	grip.position = Vector3(0, -0.05, 0.05)
	add_child(grip)
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.06, 0.14, 0.3)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = Vector3(0, -0.01, -0.07)
	add_child(collision)

	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 0.006
	beam_mesh.bottom_radius = 0.006
	beam_mesh.height = 1.0
	beam_mesh.radial_segments = 6
	beam_mesh.rings = 1
	beam_mesh.material = _beam_material
	# A node pointing along -Z holding a one metre cylinder; its Z scale sets the length.
	_beam = Node3D.new()
	_beam.top_level = true
	_beam.visible = false
	var beam_visual := MeshInstance3D.new()
	beam_visual.mesh = beam_mesh
	beam_visual.rotation_degrees.x = 90.0
	beam_visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.add_child(beam_visual)
	add_child(_beam)

	_hum = AudioStreamPlayer3D.new()
	_hum.stream = Sfx.pull_hum()
	_hum.bus = "SFX"
	_hum.volume_db = -14.0
	_hum.unit_size = 4.0
	add_child(_hum)


func _box(parent: Node3D, size: Vector3, where: Vector3, material: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = where
	visual.rotation_degrees = rot
	parent.add_child(visual)
	return visual


func _cylinder(parent: Node3D, radius: float, length: float, where: Vector3, material: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mesh.radial_segments = 14
	mesh.rings = 1
	mesh.material = material
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = where
	visual.rotation_degrees.x = 90.0
	parent.add_child(visual)
	return visual
