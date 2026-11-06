class_name Blood
extends RefCounted
## Shared blood effects: sprays from a hit, drips from a wound, and splats where blood lands.
## Used by SWAT mode people and arterial jets (ragdolls have their own wounds, see ragdoll.gd).
## Splats are capped so a long fight doesn't slow the game down.

const MAX_SPLATS := 160

static var material: StandardMaterial3D
static var wound_material: StandardMaterial3D
static var drop_mesh: SphereMesh
static var wound_mesh: SphereMesh
static var splat_mesh: CylinderMesh
static var _splats: Array = []


static func ensure() -> void:
	if material:
		return
	material = StandardMaterial3D.new()
	material.albedo_color = Color(0.38, 0.0, 0.01)
	material.roughness = 0.25
	material.metallic_specular = 0.7
	wound_material = StandardMaterial3D.new()
	wound_material.albedo_color = Color(0.2, 0.0, 0.0)
	wound_material.roughness = 0.3
	drop_mesh = SphereMesh.new()
	drop_mesh.radius = 0.006
	drop_mesh.height = 0.012
	drop_mesh.radial_segments = 6
	drop_mesh.rings = 3
	drop_mesh.material = material
	wound_mesh = SphereMesh.new()
	wound_mesh.radius = 0.016
	wound_mesh.height = 0.032
	wound_mesh.radial_segments = 8
	wound_mesh.rings = 4
	splat_mesh = CylinderMesh.new()
	splat_mesh.top_radius = 1.0
	splat_mesh.bottom_radius = 1.0
	splat_mesh.height = 0.002
	splat_mesh.radial_segments = 12
	splat_mesh.rings = 1


static func _scene_root(context: Node) -> Node:
	var tree := context.get_tree()
	return tree.current_scene if tree.current_scene else tree.root


## A burst of blood from a fresh hit, back along `direction` and out the far side.
static func spray(context: Node3D, at: Vector3, direction: Vector3, amount: float) -> void:
	ensure()
	var parent := _scene_root(context)
	var tree := context.get_tree()
	for side: float in [-1.0, 1.0]:
		var burst := CPUParticles3D.new()
		burst.one_shot = true
		burst.amount = int(clampf(6.0 + amount * 0.12, 6.0, 24.0))
		burst.lifetime = 0.7
		burst.explosiveness = 1.0
		burst.local_coords = false
		burst.mesh = drop_mesh
		burst.direction = (direction * side).normalized() if direction != Vector3.ZERO else Vector3.UP
		burst.spread = 28.0
		burst.initial_velocity_min = 0.8
		burst.initial_velocity_max = clampf(1.5 + amount * 0.02, 1.5, 4.0)
		burst.scale_amount_min = 0.7
		burst.scale_amount_max = 1.8
		parent.add_child(burst)
		burst.global_position = at
		burst.emitting = true
		tree.create_timer(1.2).timeout.connect(burst.queue_free)
	splat_below(context, at, clampf(0.05 + amount * 0.0015, 0.05, 0.16))


static var _mist_material: StandardMaterial3D
static var _mist_mesh: SphereMesh
static var _fine_mesh: SphereMesh


## A shot through an artery: a fine spray of tiny droplets plus a red mist that hangs in the
## air for a moment and fades.
static func mist(context: Node3D, at: Vector3, direction: Vector3, strength := 1.0) -> void:
	ensure()
	if _mist_material == null:
		_mist_material = StandardMaterial3D.new()
		_mist_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mist_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mist_material.vertex_color_use_as_albedo = true
		_mist_material.albedo_color = Color(1, 1, 1)
		_mist_mesh = SphereMesh.new()
		_mist_mesh.radius = 0.05
		_mist_mesh.height = 0.1
		_mist_mesh.radial_segments = 8
		_mist_mesh.rings = 4
		_mist_mesh.material = _mist_material
		_fine_mesh = SphereMesh.new()
		_fine_mesh.radius = 0.0025
		_fine_mesh.height = 0.005
		_fine_mesh.radial_segments = 4
		_fine_mesh.rings = 2
		_fine_mesh.material = material
	var parent := _scene_root(context)
	var tree := context.get_tree()
	var out := direction.normalized() if direction != Vector3.ZERO else Vector3.UP
	# Fine droplets, mostly out the far side of the shot.
	var fine := CPUParticles3D.new()
	fine.one_shot = true
	fine.explosiveness = 0.95
	fine.amount = int(60 * strength)
	fine.lifetime = 0.7
	fine.local_coords = false
	fine.mesh = _fine_mesh
	fine.direction = out
	fine.spread = 35.0
	fine.initial_velocity_min = 2.0
	fine.initial_velocity_max = 6.0
	fine.damping_min = 4.0
	fine.damping_max = 8.0
	fine.gravity = Vector3(0, -4.0, 0)
	fine.scale_amount_min = 0.6
	fine.scale_amount_max = 1.6
	parent.add_child(fine)
	fine.global_position = at
	fine.emitting = true
	tree.create_timer(1.2).timeout.connect(fine.queue_free)
	# The mist cloud: soft puffs that drift, grow and fade.
	var cloud := CPUParticles3D.new()
	cloud.one_shot = true
	cloud.explosiveness = 0.9
	cloud.amount = int(10 * strength) + 2
	cloud.lifetime = 1.4
	cloud.local_coords = false
	cloud.mesh = _mist_mesh
	cloud.direction = out
	cloud.spread = 50.0
	cloud.initial_velocity_min = 0.4
	cloud.initial_velocity_max = 1.6
	cloud.damping_min = 2.0
	cloud.damping_max = 3.0
	cloud.gravity = Vector3(0, -0.3, 0)
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.4))
	grow.add_point(Vector2(1.0, 2.2))
	cloud.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(0.55, 0.02, 0.03, 0.45))
	fade.set_color(1, Color(0.35, 0.0, 0.0, 0.0))
	cloud.color_ramp = fade
	parent.add_child(cloud)
	cloud.global_position = at
	cloud.emitting = true
	tree.create_timer(1.8).timeout.connect(cloud.queue_free)


## Slow drops falling from a wound (child of `parent`, at its local `pos`).
static func drip(parent: Node3D, pos: Vector3) -> CPUParticles3D:
	ensure()
	var mark := MeshInstance3D.new()
	mark.mesh = wound_mesh
	mark.material_override = wound_material
	mark.position = pos
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mark)
	var drops := CPUParticles3D.new()
	drops.amount = 8
	drops.lifetime = 0.9
	drops.local_coords = false
	drops.mesh = drop_mesh
	drops.direction = Vector3(0, -1, 0)
	drops.spread = 35.0
	drops.initial_velocity_min = 0.1
	drops.initial_velocity_max = 0.5
	drops.position = pos
	parent.add_child(drops)
	return drops


## A pool / drop of blood on the floor below `from`.
static func splat_below(context: Node3D, from: Vector3, radius: float) -> void:
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 3.0, 1)
	var hit := context.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		splat_at(context, hit.position, hit.normal, radius)


static func splat_at(context: Node, point: Vector3, normal: Vector3, radius: float) -> void:
	ensure()
	var splat := MeshInstance3D.new()
	splat.mesh = splat_mesh
	splat.material_override = material
	splat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scene_root(context).add_child(splat)
	var up := normal.normalized()
	var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	var turn := Basis(side, up, side.cross(up)).rotated(up, randf() * TAU)
	var stretch := randf_range(0.7, 1.4)
	splat.global_transform = Transform3D(turn * Basis.from_scale(Vector3(radius * stretch, 1.0, radius / stretch)),
			point + up * (0.002 + randf() * 0.003))
	_splats.append(splat)
	while _splats.size() > MAX_SPLATS:
		var old: Variant = _splats.pop_front()
		if is_instance_valid(old):
			(old as Node).queue_free()


## Where something thrown from `from` with `velocity` lands (follows the arc, stops at walls).
static func landing(context: Node3D, from: Vector3, velocity: Vector3) -> Dictionary:
	var space := context.get_world_3d().direct_space_state
	var pos := from
	var vel := velocity
	for i in 24:
		var next := pos + vel * 0.04
		vel.y -= 9.8 * 0.04
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pos, next, 1))
		if not hit.is_empty():
			return hit
		pos = next
	return {}
