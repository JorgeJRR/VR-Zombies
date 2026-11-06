class_name StaticMerge
extends RefCounted
## Performance: joins many small meshes that never move (walls, furniture, trim, crowds) into a
## few big meshes, one per material. Hundreds of draw calls become a few dozen, which matters a
## lot in VR (the headset has to draw everything twice, 90 times a second).
##
## Only merges a MeshInstance3D when it and every parent up to `root` has no script, isn't
## hidden, and isn't a moving body (RigidBody, CharacterBody, AnimatableBody). Collision shapes
## are left alone, so walls stay solid. Call it once after building something static.


## Returns how many meshes were merged away.
static func merge(root: Node3D) -> int:
	var groups := {}
	var merged: Array[MeshInstance3D] = []
	var root_inverse := root.global_transform.affine_inverse()
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if not _can_merge(instance, root):
			continue
		var material := instance.material_override
		if material == null:
			material = instance.get_surface_override_material(0)
		if material == null:
			material = instance.mesh.surface_get_material(0)
		if material == null:
			continue
		var key := "%d %d %d" % [material.get_instance_id(), instance.cast_shadow, instance.layers]
		if not groups.has(key):
			groups[key] = {"material": material, "shadow": instance.cast_shadow, "layers": instance.layers, "items": []}
		(groups[key].items as Array).append(instance)
	var removed := 0
	for key: String in groups:
		var group: Dictionary = groups[key]
		var items: Array = group.items
		if items.size() < 2:
			continue
		var tool := SurfaceTool.new()
		for instance: MeshInstance3D in items:
			var xform := root_inverse * instance.global_transform
			var mesh := instance.mesh
			for surface in mesh.get_surface_count():
				tool.append_from(mesh, surface, xform)
			merged.append(instance)
		var combined := MeshInstance3D.new()
		combined.name = "Merged"
		combined.mesh = tool.commit()
		combined.material_override = group.material
		combined.cast_shadow = group.shadow
		combined.layers = group.layers
		root.add_child(combined)
		removed += items.size() - 1
	for instance in merged:
		instance.get_parent().remove_child(instance)
		instance.queue_free()
	return removed


static func _can_merge(instance: MeshInstance3D, root: Node3D) -> bool:
	if instance.mesh == null or instance.get_script() != null or not instance.visible:
		return false
	if instance.get_child_count() > 0 or instance.mesh.get_surface_count() != 1:
		return false
	var node: Node = instance.get_parent()
	while node != null and node != root:
		if node.get_script() != null:
			return false
		if node is RigidBody3D or node is CharacterBody3D or node is AnimatableBody3D or node is VehicleBody3D:
			return false
		if node is Node3D and not (node as Node3D).visible:
			return false
		node = node.get_parent()
	return node == root
