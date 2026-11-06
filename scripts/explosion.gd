class_name Explosion
extends RefCounted
## Shared explosion code for barrels and grenades: fireball, flash, sound, damage and push.


## Blows up at `center`. Damage and push fade out towards the edge of `radius`.
static func detonate(context: Node3D, center: Vector3, radius: float, force: float, damage: float, source: Node3D = null) -> void:
	_spawn_effect(context, center, radius)
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = sphere
	params.transform = Transform3D(Basis.IDENTITY, center)
	params.collision_mask = 2 | 4 | 8 | 16 | 128
	if source is CollisionObject3D:
		params.exclude = [(source as CollisionObject3D).get_rid()]
	var seen := {}
	for result in context.get_world_3d().direct_space_state.intersect_shape(params, 128):
		var body: Object = result.collider
		if body == null or seen.has(body) or not body is Node3D:
			continue
		seen[body] = true
		var node := body as Node3D
		var middle := node.global_position + (Vector3(0, 1.0, 0) if body is CharacterBody3D else Vector3.ZERO)
		var offset := middle - center
		var falloff := clampf(1.0 - offset.length() / radius, 0.0, 1.0)
		var direction := (offset.normalized() + Vector3.UP * 0.5).normalized()
		var push := force * falloff
		if body is RigidBody3D:
			push *= clampf((body as RigidBody3D).mass / 6.0, 0.08, 1.5)
		if body.has_method("take_damage"):
			body.call("take_damage", damage * falloff, middle, direction, push, source)
		elif body.has_method("on_bullet_hit"):
			body.call("on_bullet_hit", middle - direction * 0.05, direction, push)
		elif body is RigidBody3D:
			(body as RigidBody3D).apply_impulse(direction * push)


static func _spawn_effect(context: Node3D, center: Vector3, radius: float) -> void:
	var tree := context.get_tree()
	var parent: Node = tree.current_scene if tree.current_scene else tree.root
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 0.6, 0.15, 0.9)
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	var fireball := MeshInstance3D.new()
	fireball.mesh = mesh
	fireball.material_override = material
	fireball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(fireball)
	fireball.global_position = center
	fireball.scale = Vector3.ONE * 0.4

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.65, 0.3)
	light.light_energy = 8.0
	light.omni_range = radius * 2.0
	parent.add_child(light)
	light.global_position = center + Vector3.UP * 0.5

	var size := radius * 0.75
	var tween := fireball.create_tween().set_parallel()
	tween.tween_property(fireball, "scale", Vector3.ONE * size, 0.35).set_ease(Tween.EASE_OUT)
	tween.tween_property(material, "albedo_color:a", 0.0, 0.35)
	tween.tween_property(light, "light_energy", 0.0, 0.4)
	tween.chain().tween_callback(fireball.queue_free)
	tween.chain().tween_callback(light.queue_free)
	Sfx.play_at(fireball, Sfx.explosion(), 6.0, 0.08)
