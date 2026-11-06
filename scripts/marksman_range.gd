class_name MarksmanRange
extends Node3D
## MARKSMAN MODE: a long open valley for long-range shooting.
## Grey practice plates stand from 100 m to 700 m. There are no distance signs: use the
## rangefinder next to your scope and the bullet drop lines in the scope to hit them.
## Press START for a 90-second round: red plates pop up one at a time at random distances.
## Hit each one before it drops (6 seconds). Points: 10 + 1 per 10 m. Best score is saved.
## Everything is built in code when the game starts.

const SAVE_PATH := "user://marksman_mode.cfg"
const LOADOUT := [
	"res://scenes/items/sniper.tscn",
	"res://scenes/items/dmr.tscn",
	"res://scenes/items/sniper_magazine.tscn",
	"res://scenes/items/sniper_magazine.tscn",
	"res://scenes/items/battle_magazine.tscn",
	"res://scenes/items/ammo_box_762.tscn",
	"res://scenes/items/rangefinder.tscn",
]
const DECK_HEIGHT := 3.0

@export var round_time := 90.0
@export var target_time := 6.0

var player: XRPlayer = null
var active := false
var state := "idle"
var score := 0
var hits := 0
var longest := 0.0
var best := 0
var time_left := 0.0

var _items: Array = []
var _sandbox_spawn: Transform3D
var _popup: SteelPlate = null
var _popup_time := 0.0
var _popup_distance := 0.0
var _message := ""
var _message_time := 0.0
var _board_timer := 0.0
var _rng := RandomNumberGenerator.new()
var _board: Label3D
var _deliveries: Array[Vector3] = []


func _ready() -> void:
	add_to_group("marksman_range")
	visible = false
	_rng.randomize()
	_build()
	_load_best()
	_update_board()


func enter_from_pad() -> void:
	var found := get_tree().get_first_node_in_group("player") as XRPlayer
	if found:
		enter(found)


func enter(who: XRPlayer) -> void:
	if active:
		return
	player = who
	active = true
	visible = true
	state = "ready"
	_sandbox_spawn = player.get_spawn()
	var spawn := Transform3D(Basis.IDENTITY, to_global(Vector3(0, DECK_HEIGHT, 1.2)))
	player.set_spawn(spawn)
	player.full_heal()
	player.teleport(spawn)
	deliver_loadout()
	_show("Practice plates: 100 to 700 m. Use the rangefinder\nand the drop lines in the scope. START for a timed round.", 8.0)


func exit_to_sandbox() -> void:
	if not active:
		return
	active = false
	visible = false
	state = "idle"
	_remove_popup()
	for item: Variant in _items:
		if is_instance_valid(item) and not (item as Grabbable).is_held() and (item as Grabbable).holstered_in == null:
			(item as Node).queue_free()
	_items.clear()
	player.set_spawn(_sandbox_spawn)
	player.teleport(_sandbox_spawn)
	player.set_status("")


func deliver_loadout() -> void:
	for i in LOADOUT.size():
		var spot := to_global(_deliveries[i % _deliveries.size()])
		var where := LevelBuilder.long_gun(spot) if i < 2 else LevelBuilder.on_side(spot)
		_items.append(LevelBuilder.spawn_item(self, LOADOUT[i], where))


func deliver_ammo() -> void:
	if not active:
		return
	for i in 3:
		var path := "res://scenes/items/ammo_box_762.tscn" if i == 2 else "res://scenes/items/sniper_magazine.tscn"
		_items.append(LevelBuilder.spawn_item(self, path, LevelBuilder.on_side(to_global(_deliveries[i + 2]))))


func start_round() -> void:
	if not active or state == "running":
		return
	score = 0
	hits = 0
	longest = 0.0
	time_left = round_time
	state = "running"
	_spawn_popup()
	Sfx.play_at(_board, Sfx.ding(), 0.0)
	_show("GO!", 1.5)


func _physics_process(delta: float) -> void:
	if not active:
		return
	_message_time -= delta
	if state == "running":
		time_left -= delta
		_popup_time -= delta
		if _popup_time <= 0.0:
			_show("Too slow!", 1.0)
			_spawn_popup()
		if time_left <= 0.0:
			_finish()
	_board_timer -= delta
	if _board_timer <= 0.0:
		_board_timer = 0.2
		_update_board()


func _spawn_popup() -> void:
	_remove_popup()
	var distance := _rng.randf_range(80.0, 650.0)
	var spread := 5.0 + distance * 0.08
	var plate := SteelPlate.new()
	plate.size = 0.6 + distance / 900.0
	plate.color = Color(0.85, 0.15, 0.1)
	plate.position = Vector3(_rng.randf_range(-spread, spread), 0.0, -distance)
	plate.hit.connect(_on_popup_hit)
	add_child(plate)
	_popup = plate
	_popup_distance = distance
	_popup_time = target_time


func _remove_popup() -> void:
	if _popup and is_instance_valid(_popup):
		_popup.queue_free()
	_popup = null


func _on_popup_hit(plate: SteelPlate, _hit_position: Vector3) -> void:
	if state != "running" or plate != _popup:
		return
	var distance := player.camera.global_position.distance_to(plate.global_position) if player else _popup_distance
	var points := 10 + int(distance / 10.0)
	score += points
	hits += 1
	longest = maxf(longest, distance)
	_show("HIT! +%d  (%d m)" % [points, int(distance)], 2.0)
	# Let it ring for a moment, then the next one.
	_popup = null
	plate.hit.disconnect(_on_popup_hit)
	get_tree().create_timer(0.6).timeout.connect(plate.queue_free)
	_spawn_popup()


func _finish() -> void:
	state = "done"
	_remove_popup()
	var record := score > best
	if record:
		best = score
		_save_best()
	_show("TIME! Score %d%s\nPress START to play again." % [score, "  NEW BEST!" if record else ""], 30.0)
	Sfx.play_at(_board, Sfx.ding(), 2.0)


func _show(text: String, seconds: float) -> void:
	_message = text
	_message_time = seconds
	_update_board()


func _update_board() -> void:
	var lines := "MARKSMAN MODE   Best: %d\n" % best
	match state:
		"idle":
			lines += "Stand on the MARKSMAN pad in the sandbox."
		"ready":
			lines += "Press START. %d seconds, red plates pop up." % int(round_time)
		"running":
			lines += "Time %d   Score %d   Hits %d" % [ceili(time_left), score, hits]
		"done":
			lines += "Score %d   Hits %d   Longest %d m" % [score, hits, int(longest)]
	if _message_time > 0.0:
		lines += "\n" + _message
	_board.text = lines
	if active and player:
		player.set_status("MARKSMAN  %s\nScore %d   Hits %d" % ["%ds" % ceili(time_left) if state == "running" else state.to_upper(), score, hits])


func _load_best() -> void:
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) == OK:
		best = int(config.get_value("marksman", "best", 0))


func _save_best() -> void:
	var config := ConfigFile.new()
	config.set_value("marksman", "best", best)
	config.save(SAVE_PATH)


# --- Building ---

func _build() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var grass := LevelBuilder.grid_material(Color(0.3, 0.38, 0.22), Color(0.34, 0.43, 0.25), 10.0, 1.0)
	var dirt := LevelBuilder.grid_material(Color(0.45, 0.38, 0.28), Color(0.5, 0.43, 0.32), 4.0, 1.0)
	var rock := LevelBuilder.color_material(Color(0.42, 0.4, 0.38), 0.95)
	var concrete := LevelBuilder.color_material(Color(0.5, 0.5, 0.52), 0.9)
	var rail := LevelBuilder.color_material(Color(0.2, 0.22, 0.25), 0.5)
	LevelBuilder.block(self, Vector3(700, 1, 1200), Vector3(0, -0.5, -450), grass)
	# Berm at the far end and hills along the sides.
	LevelBuilder.block(self, Vector3(700, 40, 30), Vector3(0, 20, -1000), dirt)
	for i in 14:
		var z := -60.0 - i * 65.0
		for side in [-1.0, 1.0]:
			var h := rng.randf_range(10.0, 35.0)
			var w := rng.randf_range(30.0, 60.0)
			LevelBuilder.block(self, Vector3(w, h, rng.randf_range(40, 70)), Vector3(side * rng.randf_range(170, 230), h * 0.5, z), dirt, rng.randf_range(-20, 20))
	# Rocks and bushes in the field for scenery (and to judge distance by).
	for i in 40:
		var z := rng.randf_range(-40.0, -850.0)
		var x := rng.randf_range(-120.0, 120.0)
		if absf(x) < 30.0 + absf(z) * 0.09:
			x += signf(x) * 40.0 if x != 0.0 else 40.0
		var s := rng.randf_range(1.0, 4.0)
		LevelBuilder.block(self, Vector3(s * 1.4, s, s), Vector3(x, s * 0.4, z), rock, rng.randf_range(0, 90))

	# Shooting deck.
	LevelBuilder.block(self, Vector3(8, DECK_HEIGHT, 6), Vector3(0, DECK_HEIGHT * 0.5, 1.0), concrete)
	LevelBuilder.block(self, Vector3(8, 1.05, 0.15), Vector3(0, DECK_HEIGHT + 0.525, -2.0), rail)
	LevelBuilder.block(self, Vector3(0.15, 1.05, 6), Vector3(-4, DECK_HEIGHT + 0.525, 1.0), rail)
	LevelBuilder.block(self, Vector3(0.15, 1.05, 6), Vector3(4, DECK_HEIGHT + 0.525, 1.0), rail)
	LevelBuilder.table(self, Vector3(-2.2, DECK_HEIGHT, 2.6))
	LevelBuilder.table(self, Vector3(-2.2, DECK_HEIGHT, -1.2))
	for x in [-2.6, -2.2, -1.8]:
		for z in [2.45, 2.75]:
			_deliveries.append(Vector3(x, DECK_HEIGHT + 1.0, z))
	_deliveries.append(Vector3(-2.2, DECK_HEIGHT + 1.0, -1.2))
	_board = LevelBuilder.label(self, "MARKSMAN MODE", Vector3(0, DECK_HEIGHT + 3.4, -2.3), 0.004, true, 56)
	LevelBuilder.button(self, Vector3(2.6, DECK_HEIGHT, 2.8), "START\nROUND").connect("pressed", start_round)
	LevelBuilder.button(self, Vector3(1.4, DECK_HEIGHT, 3.2), "MORE\nAMMO").connect("pressed", deliver_ammo)
	LevelBuilder.stand_pad(self, Vector3(2.6, DECK_HEIGHT, 0.0), "EXIT TO SANDBOX", 3.0).activated.connect(exit_to_sandbox)

	# Practice plates, one every 100 m.
	for i in 7:
		var distance := 100.0 * (i + 1)
		var plate := SteelPlate.new()
		plate.size = 0.5 + distance / 700.0
		plate.position = Vector3(-12.0 if i % 2 == 0 else 12.0, 0.0, -distance)
		add_child(plate)
