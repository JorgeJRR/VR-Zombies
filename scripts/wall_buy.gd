class_name WallBuy
extends Node3D
## A weapon bought off the wall (ZombiesMode): a chalk outline with the price, a BUY button and a
## shelf where the weapon and its ammo appear.
##
## Place it on the wall surface with local +Z pointing into the room. The first purchase gives
## the weapon and `ammo_count` ammo items. While you still own that weapon, the button sells
## ammo instead (for `ammo_price`, half the weapon price when left at 0). Buying a weapon when
## you already carry the most you can swaps out the one in your hand (ZombiesMode.give_weapon).

@export var title := "Weapon"
@export_file("*.tscn") var weapon_scene := "res://scenes/items/pistol.tscn"
@export var price := 500
@export_file("*.tscn") var ammo_scene := "res://scenes/items/magazine.tscn"
@export var ammo_count := 2
@export var ammo_price := 0
## Rifles and shotguns lie with the barrel along the shelf; pistols lie on their side.
@export var long_gun := true

var _weapon: Grabbable = null
var _label: Label3D


func _ready() -> void:
	add_to_group("wall_buy")
	if ammo_price <= 0:
		ammo_price = int(price / 2.0)
	_build()
	_update_label()


## Forget the bought weapon (new game).
func reset() -> void:
	_weapon = null
	_update_label()


## The owned guns changed (one may have been swapped out).
func refresh() -> void:
	_update_label()


func _owns_weapon() -> bool:
	var mode := _find_mode()
	return mode != null and mode.owns(_weapon)


func _on_pressed() -> void:
	var mode := _find_mode()
	if mode == null or not mode.active:
		return
	var buying_ammo := _owns_weapon()
	var cost := ammo_price if buying_ammo else price
	if not mode.spend_points(cost):
		mode.show_message("Not enough points (%d)" % cost, 1.5)
		return
	if not buying_ammo:
		var where := global_transform * LevelBuilder.long_gun(Vector3(0, 1.05, 0.12))
		if not long_gun:
			where = global_transform * LevelBuilder.on_side(Vector3(0, 1.02, 0.14))
		_weapon = _instantiate(weapon_scene)
		mode.give_weapon(_weapon, where)
	for i in ammo_count:
		mode.add_item(_instantiate(ammo_scene), global_transform * LevelBuilder.on_side(Vector3(-0.35 + i * 0.12, 1.02, 0.1)))
	Sfx.play_at(self, Sfx.ding(), -4.0)
	_update_label()


func _instantiate(path: String) -> Grabbable:
	var item := (load(path) as PackedScene).instantiate() as Grabbable
	# Wall guns come ready to fire, like the ones you start with.
	if "start_chambered" in item:
		item.set("start_chambered", true)
	return item


func _find_mode() -> ZombiesMode:
	var node := get_parent()
	while node:
		if node is ZombiesMode:
			return node
		node = node.get_parent()
	return null


func _update_label() -> void:
	if _label:
		_label.text = "%s\n%s %d" % [title, "AMMO" if _owns_weapon() else "BUY", ammo_price if _owns_weapon() else price]


func _build() -> void:
	# Chalk outline of the weapon on the wall.
	var chalk := LevelBuilder.color_material(Color(0.85, 0.85, 0.8), 0.9, 0.3)
	var outline := [
		[Vector3(0.9, 0.025, 0.01), Vector3(0, 1.55, 0.005)],
		[Vector3(0.9, 0.025, 0.01), Vector3(0, 1.43, 0.005)],
		[Vector3(0.025, 0.14, 0.01), Vector3(-0.45, 1.49, 0.005)],
		[Vector3(0.025, 0.14, 0.01), Vector3(0.45, 1.49, 0.005)],
		[Vector3(0.08, 0.2, 0.01), Vector3(0.18, 1.33, 0.005)],
	]
	for piece in outline:
		LevelBuilder.visual_box(self, piece[0], piece[1], chalk)
	_label = LevelBuilder.label(self, "", Vector3(0, 1.85, 0.02), 0.005, false, 48)
	_label.modulate = Color(0.95, 0.9, 0.75)
	# The shelf the weapon and ammo appear on.
	var shelf := LevelBuilder.color_material(Color(0.32, 0.24, 0.16), 0.9)
	LevelBuilder.block(self, Vector3(1.1, 0.05, 0.3), Vector3(0, 0.975, 0.15), shelf)
	var button := CarButton.make(self, "BUY", Vector3(0.62, 1.3, 0.0), Basis.IDENTITY, 0.14,
			Color(0.45, 0.12, 0.08), Color(1.0, 0.5, 0.2), 0.0012)
	button.pressed.connect(_on_pressed)
