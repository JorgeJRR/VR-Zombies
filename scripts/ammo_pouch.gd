class_name AmmoPouch
extends Node3D
## One pouch of a worn bandolier. Created by holsters.gd.
## Let go of a round or magazine near it to store it, grip near it to take one out.
## Holds either a stack of loose rounds of one caliber, or a single magazine.

const CAPACITY := {"9mm": 15, "556": 10, "762": 8, "12ga": 8, "musket": 8}
const ROUND_SCENES := {
	"9mm": "res://scenes/items/cartridge.tscn",
	"556": "res://scenes/items/rifle_round.tscn",
	"762": "res://scenes/items/round_762.tscn",
	"12ga": "res://scenes/items/shell.tscn",
	"musket": "res://scenes/items/musket_ball.tscn",
}
const STORE_DISTANCE := 0.13
const TAKE_DISTANCE := 0.11

var index := 0
var bandolier: Bandolier = null

var _label: Label3D
var _fill: MeshInstance3D
var _fill_material: StandardMaterial3D


func _ready() -> void:
	add_to_group("ammo_pouch")
	var leather := StandardMaterial3D.new()
	leather.albedo_color = Color(0.32, 0.2, 0.1)
	leather.roughness = 0.9
	var box := BoxMesh.new()
	box.size = Vector3(0.06, 0.085, 0.04)
	box.material = leather
	var pouch := MeshInstance3D.new()
	pouch.mesh = box
	add_child(pouch)

	_fill_material = StandardMaterial3D.new()
	_fill_material.roughness = 0.4
	var fill_mesh := BoxMesh.new()
	fill_mesh.size = Vector3(0.05, 0.02, 0.03)
	_fill = MeshInstance3D.new()
	_fill.mesh = fill_mesh
	_fill.material_override = _fill_material
	_fill.position = Vector3(0, 0.05, 0)
	add_child(_fill)

	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.pixel_size = 0.0007
	_label.font_size = 32
	_label.outline_size = 8
	_label.position = Vector3(0, 0.085, 0)
	add_child(_label)
	_refresh()


func is_active() -> bool:
	return bandolier != null and is_instance_valid(bandolier) and is_visible_in_tree()


func has_content() -> bool:
	return is_active() and bandolier.contents[index] != null


## Stores a round or magazine. With check_distance off (PC mode) it doesn't need to be close.
func try_store(item: Grabbable, check_distance := true) -> bool:
	if not is_active():
		return false
	if check_distance and item.global_position.distance_to(global_position) > STORE_DISTANCE:
		return false
	var entry: Variant = bandolier.contents[index]
	if item is Cartridge:
		var round_item := item as Cartridge
		if round_item.spent:
			return false
		if entry == null:
			entry = {"type": "rounds", "caliber": round_item.caliber, "count": 0}
		elif entry.type != "rounds" or entry.caliber != round_item.caliber \
				or entry.count >= int(CAPACITY.get(round_item.caliber, 10)):
			return false
		entry.count += 1
	elif item is Magazine:
		if entry != null:
			return false
		var mag := item as Magazine
		entry = {"type": "mag", "scene": mag.scene_file_path, "rounds": mag.rounds, "capacity": mag.capacity}
	else:
		return false
	bandolier.contents[index] = entry
	item.consume()
	Sfx.play_at(self, Sfx.holster(), -8.0, 0.1)
	_refresh()
	return true


## Takes one round (or the magazine) out. Returns the new item, or null when empty.
func take() -> Grabbable:
	if not has_content():
		return null
	var entry: Dictionary = bandolier.contents[index]
	var item: Grabbable
	if entry.type == "rounds":
		item = (load(ROUND_SCENES.get(entry.caliber, ROUND_SCENES["9mm"])) as PackedScene).instantiate()
		entry.count -= 1
		if entry.count <= 0:
			bandolier.contents[index] = null
	else:
		var mag := (load(entry.scene) as PackedScene).instantiate() as Magazine
		mag.capacity = entry.capacity
		mag.rounds = entry.rounds
		item = mag
		bandolier.contents[index] = null
	Grabbable.add_to_world(item, global_transform, Vector3.ZERO, self)
	Sfx.play_at(self, Sfx.holster(), -8.0, 0.1)
	_refresh()
	return item


func _process(_delta: float) -> void:
	if is_active():
		_refresh()


func _refresh() -> void:
	if _label == null:
		return
	var entry: Variant = bandolier.contents[index] if is_active() else null
	if entry == null:
		_label.text = ""
		_fill.visible = false
		return
	_fill.visible = true
	if entry.type == "rounds":
		var names := {"9mm": "9mm", "556": "5.56", "762": "7.62", "12ga": "12ga", "musket": "BALL"}
		_label.text = "%s x%d" % [names.get(entry.caliber, entry.caliber), entry.count]
		_fill_material.albedo_color = Color(0.75, 0.12, 0.1) if entry.caliber == "12ga" else Color(0.85, 0.65, 0.25)
	else:
		_label.text = "MAG %d" % entry.rounds
		_fill_material.albedo_color = Color(0.1, 0.1, 0.11)
