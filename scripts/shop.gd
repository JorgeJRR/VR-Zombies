extends Node3D
## Survival shop: a counter with a button for each thing you can buy.
## Bought items appear on the delivery table (the Marker3D children of "Deliveries").

const BUTTON_SCENE := preload("res://scenes/props/shop_button.tscn")
const I := "res://scenes/items/"
## "w" = weapons counter, "g" = gear counter.
const CATALOG := [
	{"id": "pistol", "cat": "w", "name": "Pistol", "price": 120, "scene": I + "pistol.tscn"},
	{"id": "compact", "cat": "w", "name": "Compact", "price": 110, "scene": I + "compact_pistol.tscn"},
	{"id": "machine_pistol", "cat": "w", "name": "Auto pistol", "price": 220, "scene": I + "machine_pistol.tscn"},
	{"id": "revolver", "cat": "w", "name": "Revolver", "price": 160, "scene": I + "revolver.tscn"},
	{"id": "snub", "cat": "w", "name": "Snub", "price": 130, "scene": I + "snub_revolver.tscn"},
	{"id": "magnum", "cat": "w", "name": "Magnum", "price": 260, "scene": I + "magnum_revolver.tscn"},
	{"id": "western", "cat": "w", "name": "Western", "price": 160, "scene": I + "western_revolver.tscn"},
	{"id": "smg", "cat": "w", "name": "SMG", "price": 380, "scene": I + "smg.tscn"},
	{"id": "rifle", "cat": "w", "name": "Rifle", "price": 500, "scene": I + "rifle.tscn"},
	{"id": "battle_rifle", "cat": "w", "name": "Battle R.", "price": 520, "scene": I + "battle_rifle.tscn"},
	{"id": "dmr", "cat": "w", "name": "DMR", "price": 600, "scene": I + "dmr.tscn"},
	{"id": "sniper", "cat": "w", "name": "Sniper", "price": 650, "scene": I + "sniper.tscn"},
	{"id": "scout_bolt", "cat": "w", "name": "Scout Bolt", "price": 580, "scene": I + "scout_bolt_rifle.tscn"},
	{"id": "hunting_rifle", "cat": "w", "name": "Hunting Rifle", "price": 560, "scene": I + "hunting_rifle.tscn"},
	{"id": "lever_repeater", "cat": "w", "name": "Lever Repeater", "price": 520, "scene": I + "lever_repeater.tscn"},
	{"id": "flintlock", "cat": "w", "name": "Flintlock", "price": 160, "scene": I + "flintlock.tscn"},
	{"id": "lmg", "cat": "w", "name": "LMG", "price": 800, "scene": I + "lmg.tscn"},
	{"id": "sawed_off", "cat": "w", "name": "Sawed-off", "price": 260, "scene": I + "sawed_off.tscn"},
	{"id": "double_barrel", "cat": "w", "name": "Dbl barrel", "price": 300, "scene": I + "double_barrel.tscn"},
	{"id": "shotgun", "cat": "w", "name": "Shotgun", "price": 350, "scene": I + "shotgun.tscn"},
	{"id": "riot", "cat": "w", "name": "Riot SG", "price": 330, "scene": I + "riot_shotgun.tscn"},
	{"id": "auto_shotgun", "cat": "w", "name": "Auto SG", "price": 600, "scene": I + "auto_shotgun.tscn"},
	{"id": "bat", "cat": "w", "name": "Bat", "price": 40, "scene": I + "bat.tscn"},
	{"id": "knife", "cat": "w", "name": "Knife", "price": 40, "scene": I + "knife.tscn"},
	{"id": "machete", "cat": "w", "name": "Machete", "price": 60, "scene": I + "machete.tscn"},
	{"id": "sledge", "cat": "w", "name": "Sledge", "price": 90, "scene": I + "sledgehammer.tscn"},
	{"id": "grenade", "cat": "w", "name": "Grenade", "price": 80, "scene": I + "grenade.tscn"},
	{"id": "magazine", "cat": "g", "name": "Pistol mag", "price": 30, "scene": I + "magazine.tscn"},
	{"id": "smg_magazine", "cat": "g", "name": "SMG mag", "price": 40, "scene": I + "smg_magazine.tscn"},
	{"id": "rifle_magazine", "cat": "g", "name": "Rifle mag", "price": 50, "scene": I + "rifle_magazine.tscn"},
	{"id": "battle_magazine", "cat": "g", "name": "7.62 mag", "price": 50, "scene": I + "battle_magazine.tscn"},
	{"id": "sniper_magazine", "cat": "g", "name": "Sniper mag", "price": 40, "scene": I + "sniper_magazine.tscn"},
	{"id": "lmg_magazine", "cat": "g", "name": "LMG box", "price": 120, "scene": I + "lmg_magazine.tscn"},
	{"id": "shotgun_magazine", "cat": "g", "name": "SG mag", "price": 50, "scene": I + "shotgun_magazine.tscn"},
	{"id": "ammo_box", "cat": "g", "name": "9mm box", "price": 40, "scene": I + "ammo_box.tscn"},
	{"id": "rifle_ammo_box", "cat": "g", "name": "5.56 box", "price": 60, "scene": I + "rifle_ammo_box.tscn"},
	{"id": "ammo_box_762", "cat": "g", "name": "7.62 box", "price": 70, "scene": I + "ammo_box_762.tscn"},
	{"id": "shell_box", "cat": "g", "name": "Shells", "price": 50, "scene": I + "shell_box.tscn"},
	{"id": "musket_ball", "cat": "g", "name": "Musket ball", "price": 5, "scene": I + "musket_ball.tscn"},
	{"id": "bandolier", "cat": "g", "name": "Bandolier", "price": 120, "scene": I + "bandolier.tscn"},
	{"id": "suppressor", "cat": "g", "name": "Suppressor", "price": 150, "scene": I + "suppressor.tscn"},
	{"id": "silencer", "cat": "g", "name": "Silencer", "price": 120, "scene": I + "silencer.tscn"},
	{"id": "laser", "cat": "g", "name": "Laser", "price": 80, "scene": I + "laser.tscn"},
	{"id": "flashlight", "cat": "g", "name": "Flashlight", "price": 60, "scene": I + "flashlight.tscn"},
	{"id": "laser_light", "cat": "g", "name": "Laser+light", "price": 130, "scene": I + "laser_light.tscn"},
	{"id": "red_dot", "cat": "g", "name": "Red dot", "price": 100, "scene": I + "red_dot.tscn"},
	{"id": "scope_4x", "cat": "g", "name": "Scope 4x", "price": 180, "scene": I + "scope_4x.tscn"},
	{"id": "scope_8x", "cat": "g", "name": "Scope 8x", "price": 250, "scene": I + "scope_8x.tscn"},
	{"id": "rangefinder", "cat": "g", "name": "Rangefinder", "price": 90, "scene": I + "rangefinder.tscn"},
	{"id": "medkit", "cat": "g", "name": "Medkit", "price": 60, "scene": I + "medkit.tscn"},
	{"id": "riot_shield", "cat": "g", "name": "Riot shield", "price": 200, "scene": I + "riot_shield.tscn"},
	{"id": "grapple", "cat": "g", "name": "Grapple", "price": 150, "scene": I + "grapple_gun.tscn"},
	{"id": "heal", "cat": "g", "name": "Heal", "price": 75},
	{"id": "helper", "cat": "g", "name": "Helper", "price": 400},
]

## Which part of the catalog this counter sells: "w" (weapons) or "g" (gear).
@export_enum("w", "g") var category := "w"
@export var columns := 7
@export var spacing := Vector2(0.42, 0.24)

@onready var survival: Survival = get_parent()
@onready var deliveries: Node3D = $Deliveries

var _next_spot := 0
var _items: Array = []


func _ready() -> void:
	add_to_group("shop")
	var entries: Array = CATALOG.filter(func(e: Dictionary) -> bool: return e.cat == category)
	var rows := ceili(entries.size() / float(columns))
	for i in entries.size():
		var entry: Dictionary = entries[i]
		var button := BUTTON_SCENE.instantiate()
		button.label_text = "%s\n$%d" % [entry.name, entry.price]
		var column := i % columns
		var row := i / columns
		button.position = Vector3((column - (columns - 1) * 0.5) * spacing.x, 0.95, (row - (rows - 1) * 0.5) * spacing.y - 0.06)
		add_child(button)
		button.pressed.connect(buy.bind(String(entry.id)))


func buy(id: String) -> void:
	if not survival.active:
		return
	var entry := _find(id)
	if entry.is_empty():
		return
	if survival.money < int(entry.price):
		survival._show_message("Not enough money for %s ($%d)" % [entry.name, entry.price], 2.0)
		Sfx.play_at(self, Sfx.dry_click(), 0.0)
		return
	match id:
		"heal":
			if survival.player.health >= survival.player.max_health:
				survival._show_message("You already have full health.", 2.0)
				return
			survival.player.full_heal()
		"helper":
			if not survival.spawn_helper():
				return
		_:
			_deliver(String(entry.scene))
	survival.add_money(-int(entry.price))
	survival._show_message("Bought %s" % entry.name, 1.5)
	Sfx.play_at(self, Sfx.mag_in(), 0.0)


func deliver_free(ids: Array) -> void:
	for id: String in ids:
		var entry := _find(id)
		if entry.has("scene"):
			_deliver(String(entry.scene))


## Removes delivered items that aren't in a hand or holster.
func clear_items() -> void:
	for item: Variant in _items:
		if is_instance_valid(item) and not (item as Grabbable).is_held() and (item as Grabbable).holstered_in == null:
			(item as Node).queue_free()
	_items.clear()


func _deliver(scene_path: String) -> void:
	var spots := deliveries.get_children()
	var spot := spots[_next_spot % spots.size()] as Node3D
	_next_spot += 1
	var item := (load(scene_path) as PackedScene).instantiate() as Grabbable
	Grabbable.add_to_world(item, spot.global_transform, Vector3.ZERO, self)
	_items.append(item)


func _find(id: String) -> Dictionary:
	for entry: Dictionary in CATALOG:
		if entry.id == id:
			return entry
	return {}
