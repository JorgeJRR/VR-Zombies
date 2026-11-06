class_name Rangefinder
extends Attachment
## Laser rangefinder for the side rail. While the gun is held it measures how far away
## whatever the scope (or the gun) points at is, and shows it right beside the scope's eyepiece.
## Without a scope the number floats just above the rangefinder.
## The model is built in code, so the scene only needs this script on a RigidBody3D.

const MAX_DISTANCE := 1500.0
const UPDATE_TIME := 0.08

## Last measured distance in meters, or -1 when nothing was hit.
var distance := -1.0

var _readout: Label3D
var _timer := 0.0


func _ready() -> void:
	kind = Kind.RANGEFINDER
	slot = "side"
	_build_model()
	super._ready()
	_readout = Label3D.new()
	_readout.top_level = true
	_readout.font_size = 32
	_readout.outline_size = 8
	_readout.pixel_size = 0.00012
	_readout.modulate = Color(1.0, 0.35, 0.2)
	_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_readout.double_sided = false
	_readout.visible = false
	add_child(_readout)


func _process(delta: float) -> void:
	super._process(delta)
	var on := is_in_use()
	_readout.visible = on
	if not on:
		distance = -1.0
		return
	var scope := mounted_gun.get_scope()
	var from: Transform3D = scope.global_transform if scope else ($Emitter as Node3D).global_transform
	_timer -= delta
	if _timer <= 0.0:
		_timer = UPDATE_TIME
		distance = measure(from)
		_readout.text = "%d m" % int(round(distance)) if distance >= 0.0 else "--- m"
	# Right beside the eyepiece, facing your eye.
	if scope:
		var size := scope.lens_size
		_readout.global_transform = from * Transform3D(Basis.IDENTITY, Vector3(size * 0.5 + 0.004, size * 0.18, 0.0))
	else:
		_readout.global_transform = global_transform * Transform3D(Basis.IDENTITY, Vector3(0.015, 0.03, 0.0))


## Distance (m) to whatever is straight ahead of `from` (-Z), or -1 if nothing is in range.
func measure(from: Transform3D) -> float:
	var start := from.origin
	var direction := -from.basis.z.normalized()
	var exclude: Array[RID] = [get_rid(), mounted_gun.get_rid()]
	for attachment: Variant in mounted_gun.attachments.values():
		if is_instance_valid(attachment):
			exclude.append((attachment as CollisionObject3D).get_rid())
	var query := PhysicsRayQueryParameters3D.create(start, start + direction * MAX_DISTANCE, 1 | 4 | 8 | 16, exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return -1.0
	return start.distance_to(hit.position)


func _build_model() -> void:
	var body := StandardMaterial3D.new()
	body.albedo_color = Color(0.1, 0.11, 0.1)
	body.roughness = 0.6
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.15, 0.05, 0.05)
	glass.metallic = 0.8
	glass.roughness = 0.1
	var model := Node3D.new()
	model.name = "Model"
	add_child(model)
	_add_box(model, Vector3(0.006, 0.016, 0.04), Vector3(0.003, 0, -0.02), body)
	_add_box(model, Vector3(0.026, 0.03, 0.06), Vector3(0.019, 0, -0.025), body)
	for y in [-0.007, 0.007]:
		var lens := MeshInstance3D.new()
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.0055
		cylinder.bottom_radius = 0.0055
		cylinder.height = 0.004
		cylinder.radial_segments = 12
		cylinder.material = glass
		lens.mesh = cylinder
		lens.rotation_degrees.x = 90.0
		lens.position = Vector3(0.019, y, -0.056)
		model.add_child(lens)
	var emitter := Marker3D.new()
	emitter.name = "Emitter"
	emitter.position = Vector3(0.019, 0.007, -0.058)
	add_child(emitter)
	var grip := Marker3D.new()
	grip.name = "GripPoint"
	grip.position = Vector3(0.019, 0, -0.025)
	add_child(grip)
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.032, 0.032, 0.065)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = Vector3(0.016, 0, -0.025)
	add_child(collision)


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	parent.add_child(instance)
