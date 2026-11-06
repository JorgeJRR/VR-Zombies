extends Node3D
## Spawns one of each scene in `items`, each at the matching child Marker3D (in order).
## Connect a button's "pressed" signal to spawn().

@export var items: Array[PackedScene] = []
## Oldest spawned items (not in a hand or holster) are removed past this count.
@export var max_spawned := 16

var _spawned: Array = []


func spawn() -> void:
	var spots: Array[Node3D] = []
	for child in get_children():
		if child is Marker3D:
			spots.append(child)
	for i in mini(items.size(), spots.size()):
		_add(items[i].instantiate(), spots[i].global_transform)


func _add(item: Grabbable, where: Transform3D) -> void:
	Grabbable.add_to_world(item, where, Vector3.ZERO, self)
	_spawned.append(item)
	var i := 0
	while _spawned.size() > max_spawned and i < _spawned.size():
		var old: Variant = _spawned[i]
		if not is_instance_valid(old):
			_spawned.remove_at(i)
		elif not (old as Grabbable).is_held() and (old as Grabbable).holstered_in == null:
			(old as Grabbable).queue_free()
			_spawned.remove_at(i)
		else:
			i += 1
