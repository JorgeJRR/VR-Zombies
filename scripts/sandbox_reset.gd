extends Node3D
## RESET SANDBOX button: puts the whole sandbox back the way it was when the game started.
## Every gun, magazine, ammo box, attachment, prop and gadget goes back to its table, fresh and
## full. Spent casings, dropped rounds and spawned ammo are cleared away. Ragdolls stand up,
## barrels come back, the shooting range, bowling pins and basket counter reset, and you're
## healed. What you hold or carry in a holster goes back too.

## Half the size of the sandbox floor (it's 40 x 40 m).
const HALF_SIZE := 21.0

## What to rebuild: scene path, parent, transform and the item's exported settings at start.
var _records: Array[Dictionary] = []


func _ready() -> void:
	add_to_group("sandbox_reset")
	var button := LevelBuilder.button(self, Vector3.ZERO, "RESET\nSANDBOX")
	button.connect("pressed", reset_sandbox)
	# Wait for the items made in code (gadgets, sandbox extras) before taking stock.
	await get_tree().process_frame
	await get_tree().process_frame
	_take_stock()


func _take_stock() -> void:
	_records.clear()
	for item in _all_grabbables():
		if item.scene_file_path.is_empty() or not _in_sandbox(item.global_position):
			continue
		if _inside_ragdoll(item) or item.free_when_fallen:
			# Ragdolls reset themselves; free_when_fallen items were made during play
			# (like the scopes a gun mounts on itself, which the gun makes again).
			continue
		var settings := {}
		for property in item.get_property_list():
			var usage: int = property.usage
			if usage & PROPERTY_USAGE_SCRIPT_VARIABLE and usage & PROPERTY_USAGE_STORAGE:
				var value: Variant = item.get(property.name)
				settings[property.name] = value.duplicate() if value is Array or value is Dictionary else value
		_records.append({
			"path": item.scene_file_path,
			"parent": item.get_parent(),
			"transform": item.get("_spawn_transform"),
			"settings": settings,
		})


func reset_sandbox() -> void:
	var player := get_tree().get_first_node_in_group("player") as XRPlayer
	# Clear every loose item in the sandbox, in your hands and in your holsters.
	for item in _all_grabbables():
		if item is CarControl or _inside_ragdoll(item):
			continue
		var carried := item.is_held() or item.holstered_in != null
		if not carried and not _in_sandbox(item.global_position):
			continue
		if item.scene_file_path.is_empty():
			# Built in code (bowling pins and balls, basketballs): put it back.
			_put_back(item)
			continue
		item.consume()
	# Put the starting items back.
	for record in _records:
		var parent: Node = record.parent
		if not is_instance_valid(parent):
			parent = get_tree().current_scene
		var scene := load(record.path) as PackedScene
		if scene == null:
			continue
		var item := scene.instantiate() as Grabbable
		for key: String in record.settings:
			var value: Variant = record.settings[key]
			item.set(key, value.duplicate() if value is Array or value is Dictionary else value)
		var where: Transform3D = record.transform
		var parent_3d := parent as Node3D
		item.transform = parent_3d.global_transform.affine_inverse() * where if parent_3d else where
		item.free_when_fallen = false
		parent.add_child(item)
		item.set("_spawn_transform", where)
	# Everything else in the sandbox.
	get_tree().call_group("ragdoll", "reset")
	var scene_root := get_tree().current_scene
	for node in _all_nodes(scene_root):
		if node is ExplosiveBarrel and _in_sandbox((node as Node3D).global_position):
			node.call("_respawn")
	var shooting_range := scene_root.get_node_or_null("ShootingRange")
	if shooting_range:
		shooting_range.call("reset")
	var extras := scene_root.get_node_or_null("SandboxExtras")
	if extras and extras.has_method("reset"):
		extras.call("reset")
	if player:
		player.full_heal()
	Sfx.play_at(self, Sfx.ding(), 0.0)


func _put_back(item: Grabbable) -> void:
	if item.is_held() and is_instance_valid(item.held_by):
		item.held_by.force_release()
	item.held_by = null
	if item.holstered_in != null:
		if is_instance_valid(item.holstered_in) and item.holstered_in.item == item:
			item.holstered_in.item = null
		item.holstered_in = null
	item.freeze = false
	item.global_transform = item.get("_spawn_transform")
	item.linear_velocity = Vector3.ZERO
	item.angular_velocity = Vector3.ZERO
	item.sleeping = false


func _in_sandbox(pos: Vector3) -> bool:
	return absf(pos.x) < HALF_SIZE and absf(pos.z) < HALF_SIZE and pos.y > -25.0 and pos.y < 40.0


func _inside_ragdoll(node: Node) -> bool:
	var walker := node.get_parent()
	while walker:
		if walker is Ragdoll:
			return true
		walker = walker.get_parent()
	return false


func _all_grabbables() -> Array[Grabbable]:
	var found: Array[Grabbable] = []
	for node in _all_nodes(get_tree().current_scene):
		if node is Grabbable and not node.is_queued_for_deletion():
			found.append(node)
	return found


func _all_nodes(from: Node) -> Array[Node]:
	var out: Array[Node] = []
	var stack: Array[Node] = [from]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		out.append(node)
		stack.append_array(node.get_children())
	return out
