class_name SniperRange
extends Node3D
## SECRET sniper mode: you stand on a tower above a city and pick off people walking the streets.
## Rounds last two minutes. Points: 100 per kill, +150 for a headshot, +1 per meter beyond 100 m.
## The city is built in code when the game starts (see _build_city).

const RAGDOLL_SCENE := preload("res://scenes/props/ragdoll.tscn")
const GRID_X := [-90.0, -45.0, 0.0, 45.0, 90.0]
const GRID_Z := [-70.0, -110.0, -150.0, -190.0, -230.0]
const SAVE_PATH := "user://sniper_mode.cfg"
const LOADOUT := [
	"res://scenes/items/sniper.tscn",
	"res://scenes/items/dmr.tscn",
	"res://scenes/items/sniper_magazine.tscn",
	"res://scenes/items/sniper_magazine.tscn",
	"res://scenes/items/battle_magazine.tscn",
	"res://scenes/items/ammo_box_762.tscn",
	"res://scenes/items/suppressor.tscn",
]

@export var round_time := 120.0
@export var targets_alive := 10

@onready var board: Label3D = $Board
@onready var player_spawn: Marker3D = $PlayerSpawn
@onready var city: Node3D = $City
@onready var fighters: Node3D = $Fighters
@onready var corpses: Node3D = $Corpses
@onready var deliveries: Node3D = $Deliveries

var player: XRPlayer = null
var active := false
var state := "idle"
var score := 0
var kills := 0
var headshots := 0
var longest := 0.0
var best := 0
var time_left := 0.0

var _items: Array = []
var _sandbox_spawn: Transform3D
var _spawn_timer := 0.0
var _message := ""
var _message_time := 0.0
var _board_timer := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("sniper_range")
	_build_city()
	_load_best()
	_update_board()


# --- Entering and leaving ---

func enter_from_pad() -> void:
	var found := get_tree().get_first_node_in_group("player") as XRPlayer
	if found:
		enter(found)


func enter(who: XRPlayer) -> void:
	if active:
		return
	player = who
	active = true
	state = "ready"
	_sandbox_spawn = player.get_spawn()
	player.set_spawn(player_spawn.global_transform)
	player.full_heal()
	player.teleport(player_spawn.global_transform)
	deliver_loadout()
	_show("You found the secret SNIPER MODE!\nGrab the rifle, press START.", 6.0)


func exit_to_sandbox() -> void:
	if not active:
		return
	active = false
	state = "idle"
	_clear_fighters()
	for item: Variant in _items:
		if is_instance_valid(item) and not (item as Grabbable).is_held() and (item as Grabbable).holstered_in == null:
			(item as Node).queue_free()
	_items.clear()
	player.set_spawn(_sandbox_spawn)
	player.teleport(_sandbox_spawn)
	player.set_status("")
	_update_board()


## Puts the sniper rifle, DMR and ammo on the table (also used by the AMMO button).
func deliver_loadout() -> void:
	var spots := deliveries.get_children()
	for i in LOADOUT.size():
		var item := (load(LOADOUT[i]) as PackedScene).instantiate() as Grabbable
		Grabbable.add_to_world(item, (spots[i % spots.size()] as Node3D).global_transform, Vector3.ZERO, self)
		_items.append(item)


## AMMO button: two sniper magazines and a box of 7.62.
func deliver_ammo() -> void:
	if not active:
		return
	var spots := deliveries.get_children()
	for i in 3:
		var path := "res://scenes/items/ammo_box_762.tscn" if i == 2 else "res://scenes/items/sniper_magazine.tscn"
		var item := (load(path) as PackedScene).instantiate() as Grabbable
		Grabbable.add_to_world(item, (spots[i] as Node3D).global_transform, Vector3.ZERO, self)
		_items.append(item)


func start_round() -> void:
	if not active or state == "running":
		return
	_clear_fighters()
	score = 0
	kills = 0
	headshots = 0
	longest = 0.0
	time_left = round_time
	state = "running"
	for i in targets_alive:
		_spawn_target()
	Sfx.play_at(board, Sfx.ding(), 0.0)
	_show("GO!", 1.5)


# --- Interface used by Combatant (same as the survival mode) ---

func shot_is_blocked(_source: Node3D) -> bool:
	return false


func in_spawn_zone(_world_position: Vector3) -> bool:
	return false


func get_player_target() -> Node3D:
	return null


func clamp_enemy_target(world_position: Vector3) -> Vector3:
	return world_position


## Next street corner for a wanderer. Fleeing ones head away from the tower.
func next_waypoint(from: Vector3, fleeing: bool) -> Vector3:
	var local := to_local(from)
	var i := _nearest_index(GRID_X, local.x)
	var j := _nearest_index(GRID_Z, local.z)
	var options: Array[Vector2i] = []
	for step: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n := Vector2i(i, j) + step
		if n.x >= 0 and n.x < GRID_X.size() and n.y >= 0 and n.y < GRID_Z.size():
			options.append(n)
	var pick: Vector2i = options[_rng.randi() % options.size()]
	if fleeing:
		for option in options:
			if GRID_Z[option.y] < GRID_Z[pick.y]:
				pick = option
	var jitter := Vector3(_rng.randf_range(-2.5, 2.5), 0, _rng.randf_range(-2.5, 2.5))
	return to_global(Vector3(GRID_X[pick.x], 0, GRID_Z[pick.y]) + jitter)


func spawn_corpse(where: Transform3D, color: Color, hit_position: Vector3, direction: Vector3, force: float) -> void:
	var ragdoll := RAGDOLL_SCENE.instantiate() as Ragdoll
	ragdoll.body_color = color
	ragdoll.start_limp = true
	ragdoll.in_reset_group = false
	ragdoll.transform = corpses.global_transform.affine_inverse() * Transform3D(where.basis.orthonormalized() * Basis(Vector3.UP, PI), where.origin)
	corpses.add_child(ragdoll)
	if direction != Vector3.ZERO:
		ragdoll.hit_nearest(hit_position, direction, force)
	while corpses.get_child_count() > 15:
		var old := corpses.get_child(0)
		corpses.remove_child(old)
		old.queue_free()


# --- Round ---

func _physics_process(delta: float) -> void:
	if not active:
		return
	_message_time -= delta
	if state == "running":
		time_left -= delta
		_spawn_timer -= delta
		if fighters.get_child_count() < targets_alive and _spawn_timer <= 0.0:
			_spawn_timer = 1.5
			_spawn_target()
		if time_left <= 0.0:
			_finish()
	_board_timer -= delta
	if _board_timer <= 0.0:
		_board_timer = 0.2
		_update_board()


func _spawn_target() -> void:
	var target := Combatant.new()
	target.team = Combatant.Team.ENEMY
	target.role = Combatant.Role.WANDERER
	target.survival = self
	target.max_health = 100.0
	target.move_speed = _rng.randf_range(1.2, 2.0)
	var colors := [Color(0.7, 0.2, 0.15), Color(0.25, 0.3, 0.6), Color(0.5, 0.45, 0.2), Color(0.3, 0.5, 0.3), Color(0.55, 0.3, 0.5)]
	target.body_color = colors[_rng.randi() % colors.size()]
	target.died.connect(_on_target_died)
	fighters.add_child(target)
	var corner := to_global(Vector3(GRID_X[_rng.randi() % GRID_X.size()], 0.2, GRID_Z[_rng.randi() % GRID_Z.size()]))
	target.global_position = corner + Vector3(_rng.randf_range(-3, 3), 0, _rng.randf_range(-3, 3))


func _on_target_died(target: Combatant, headshot: bool) -> void:
	if state != "running":
		return
	var distance := target.global_position.distance_to(player.camera.global_position)
	var points := 100 + (150 if headshot else 0) + maxi(0, int(distance - 100.0))
	score += points
	kills += 1
	if headshot:
		headshots += 1
	longest = maxf(longest, distance)
	_show("%s+%d  (%d m)" % ["HEADSHOT! " if headshot else "", points, int(distance)], 2.0)
	# Everyone close by panics and runs.
	for other in fighters.get_children():
		if other != target and other is Combatant and other.global_position.distance_to(target.global_position) < 35.0:
			(other as Combatant).alert()


func _finish() -> void:
	state = "done"
	_clear_fighters()
	var record := score > best
	if record:
		best = score
		_save_best()
	_show("TIME! Score %d%s\nPress START to play again." % [score, "  NEW BEST!" if record else ""], 30.0)
	Sfx.play_at(board, Sfx.ding(), 2.0)


func _clear_fighters() -> void:
	for child in fighters.get_children():
		child.queue_free()


func _show(text: String, seconds: float) -> void:
	_message = text
	_message_time = seconds
	_update_board()


func _update_board() -> void:
	var lines := "SNIPER MODE   Best: %d\n" % best
	match state:
		"idle":
			lines += "Find the secret target in the sandbox to play."
		"ready":
			lines += "Press START. You have %d seconds." % int(round_time)
		"running":
			lines += "Time %d   Score %d   Kills %d (%d headshots)" % [ceili(time_left), score, kills, headshots]
		"done":
			lines += "Score %d   Kills %d   Longest %d m" % [score, kills, int(longest)]
	if _message_time > 0.0:
		lines += "\n" + _message
	board.text = lines
	if active and player:
		player.set_status("SNIPER  %s\nScore %d   Kills %d" % ["%ds" % ceili(time_left) if state == "running" else state.to_upper(), score, kills])


func _nearest_index(values: Array, value: float) -> int:
	var best_index := 0
	for k in values.size():
		if absf(float(values[k]) - value) < absf(float(values[best_index]) - value):
			best_index = k
	return best_index


func _load_best() -> void:
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) == OK:
		best = int(config.get_value("sniper", "best", 0))


func _save_best() -> void:
	var config := ConfigFile.new()
	config.set_value("sniper", "best", best)
	config.save(SAVE_PATH)


# --- City ---

## Builds the city below the tower: a street grid with buildings in between.
func _build_city() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var grid := load("res://materials/grid.gdshader") as Shader
	var ground := _grid_material(grid, Color(0.2, 0.2, 0.22), Color(0.27, 0.27, 0.29), 4.0)
	var palette: Array[ShaderMaterial] = [
		_grid_material(grid, Color(0.45, 0.3, 0.24), Color(0.33, 0.21, 0.17), 1.5),
		_grid_material(grid, Color(0.52, 0.5, 0.46), Color(0.4, 0.38, 0.35), 2.0),
		_grid_material(grid, Color(0.32, 0.36, 0.42), Color(0.24, 0.27, 0.32), 1.5),
		_grid_material(grid, Color(0.58, 0.52, 0.4), Color(0.45, 0.4, 0.3), 2.0),
	]
	_block(Vector3(320, 1, 300), Vector3(0, -0.5, -140), ground)
	# Buildings inside each block of the street grid.
	for i in GRID_X.size() - 1:
		for j in GRID_Z.size() - 1:
			var x0: float = GRID_X[i] + 8.0
			var x1: float = GRID_X[i + 1] - 8.0
			var z_near: float = GRID_Z[j] - 8.0
			var z_far: float = GRID_Z[j + 1] + 8.0
			var count := rng.randi_range(1, 3)
			var width := (x1 - x0) / count
			for k in count:
				var w := width - rng.randf_range(1.0, 4.0)
				var d := (z_near - z_far) * rng.randf_range(0.55, 1.0)
				var h := rng.randf_range(4.0, 24.0)
				var cx := x0 + width * (k + 0.5)
				var cz := z_near - d * 0.5 - rng.randf_range(0.0, (z_near - z_far) - d)
				_block(Vector3(w, h, d), Vector3(cx, h * 0.5, cz), palette[rng.randi() % palette.size()])
	# Tall buildings around the edges.
	for z in range(-60, -260, -22):
		for side in [-1.0, 1.0]:
			var h := rng.randf_range(15.0, 40.0)
			_block(Vector3(18, h, 18), Vector3(side * 110.0, h * 0.5, z), palette[rng.randi() % palette.size()])
	for x in range(-100, 110, 22):
		var h := rng.randf_range(20.0, 45.0)
		_block(Vector3(18, h, 18), Vector3(x, h * 0.5, -255.0), palette[rng.randi() % palette.size()])
	# Parked cars along the streets (cover).
	var car := StandardMaterial3D.new()
	car.albedo_color = Color(0.15, 0.25, 0.45)
	car.metallic = 0.5
	car.roughness = 0.4
	for n in 24:
		var along_x := rng.randf() < 0.5
		var lane := 5.0 * (1.0 if rng.randf() < 0.5 else -1.0)
		var pos: Vector3
		if along_x:
			pos = Vector3(rng.randf_range(-85, 85), 0.7, float(GRID_Z[rng.randi() % GRID_Z.size()]) + lane)
			_block(Vector3(4.2, 1.4, 1.8), pos, car)
		else:
			pos = Vector3(float(GRID_X[rng.randi() % GRID_X.size()]) + lane, 0.7, rng.randf_range(-225, -75))
			_block(Vector3(1.8, 1.4, 4.2), pos, car)


func _block(size: Vector3, pos: Vector3, material: Material) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = material
	body.add_child(visual)
	city.add_child(body)


func _grid_material(shader: Shader, base: Color, line: Color, cell: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("base_color", base)
	material.set_shader_parameter("line_color", line)
	material.set_shader_parameter("cell_size", cell)
	material.set_shader_parameter("line_width", 1.2)
	material.set_shader_parameter("roughness_value", 0.9)
	return material
