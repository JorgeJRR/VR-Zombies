class_name ToolModel
extends RefCounted
## Helpers for building the hand tools (gravity gun, remover, item gun) out of plain shapes.


static func paint(color: Color, roughness := 0.45, metallic := 0.0, glow := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	if glow > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = glow
	return material


static func box(parent: Node3D, size: Vector3, where: Vector3, material: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = where
	visual.rotation_degrees = rot
	parent.add_child(visual)
	return visual


## A cylinder lying along -Z (the way tools point).
static func cylinder(parent: Node3D, radius: float, length: float, where: Vector3, material: Material) -> MeshInstance3D:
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


static func collision_box(parent: Node3D, size: Vector3, where: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = where
	parent.add_child(collision)


## A thin see-through beam, top level so it can run from the tool to somewhere else.
static func make_beam(material: Material) -> Node3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.006
	mesh.bottom_radius = 0.006
	mesh.height = 1.0
	mesh.radial_segments = 6
	mesh.rings = 1
	mesh.material = material
	var beam := Node3D.new()
	beam.top_level = true
	beam.visible = false
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.rotation_degrees.x = 90.0
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.add_child(visual)
	return beam


static func aim_beam(beam: Node3D, from: Vector3, to: Vector3) -> void:
	var length := from.distance_to(to)
	if length < 0.01:
		beam.visible = false
		return
	var forward := (to - from) / length
	var up := Vector3.UP if absf(forward.y) < 0.95 else Vector3.RIGHT
	beam.global_transform = Transform3D(Basis.looking_at(forward, up), (from + to) * 0.5)
	beam.scale = Vector3(1, 1, length)
	beam.visible = true
