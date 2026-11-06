class_name CityMode
extends Node3D
## CITY MODE: you get one gun (a rifle) and two grappling guns. Sling yourself between the
## skyscrapers to the yellow waypoint beam. Land on that roof and a fight starts 3 seconds later.
## Clear the roof (ammo waits on every fight roof), then head for the next beam.
## Five fight towers in a row; your best time is saved.
##
## - Lost a gun (dropped it in the street)? Press BOTH thumbsticks in (PC: Z) to get your
##   rifle and grappling guns back.
## - Fall into the street and you go back to the last roof you cleared.
## The whole city is built in code when the game starts.

const RAGDOLL_SCENE := preload("res://scenes/props/ragdoll.tscn")
const SAVE_PATH := "user://city_mode.cfg"
const RIFLE := "res://scenes/items/rifle.tscn"
const GRAPPLE := "res://scenes/items/grapple_gun.tscn"
const RIFLE_MAG := "res://scenes/items/rifle_magazine.tscn"
const RIFLE_BOX := "res://scenes/items/rifle_ammo_box.tscn"
const MEDKIT := "res://scenes/items/medkit.tscn"
## The towers of the route: roof centre (x, roof height, z) and roof size. The first one is the start.
const ROUTE := [
	{"pos": Vector3(0, 40, 0), "size": 14.0},
	{"pos": Vector3(20, 46, -75), "size": 22.0},
	{"pos": Vector3(-24, 52, -150), "size": 22.0},
	{"pos": Vector3(26, 44, -225), "size": 24.0},
	{"pos": Vector3(-14, 58, -300), "size": 22.0},
	{"pos": Vector3(4, 66, -378), "size": 26.0},
]

var player: XRPlayer = null
var active := false
## "idle", "travel", "countdown", "fight", "won"
var state := "idle"
## Index in ROUTE of the tower you are heading for.
var target := 1
## Index in ROUTE of the last tower you cleared (where you respawn).
var checkpoint := 0
var run_time := 0.0
var best_time := 0.0

var _items: Array = []
var _loadout: Array = []
var _sandbox_spawn: Transform3D
var _countdown := 0.0
var _last_count := -1
var _message := ""
var _message_time := 0.0
var _board_timer := 0.0
var _sticks_were_down := false
var _rng := RandomNumberGenerator.new()

var _city: Node3D
var _fighters: Node3D
var _corpses: Node3D
var _board: Label3D
var _beacon: MeshInstance3D
var _beacon_label: Label3D
var _countdown_label: Label3D
## Per tower: {"covers": Array[Marker3D], "spawns": Array[Vector3], "ammo": Vector3}
var _towers: Array = []


func _ready() -> void:
	add_to_group("city_mode")
	# Hidden while nobody plays it, so it doesn't show over the sandbox walls.
	visible = false
	_rng.seed = 4242
	_city = Node3D.new()
	_city.name = "City"
	add_child(_city)
	_fighters = Node3D.new()
	_fighters.name = "Fighters"
	add_child(_fighters)
	_corpses = Node3D.new()
	_corpses.name = "Corpses"
	add_child(_corpses)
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
	visible = true
	_sandbox_spawn = player.get_spawn()
	if not player.died.is_connected(_on_player_died):
		player.died.connect(_on_player_died)
	player.full_heal()
	_start_run()
	_give_loadout(true)
	_show("CITY MODE! Grapple guns in your hands, rifle on your chest.\nAim at a building, hold the trigger to reel in. Fly to the yellow beam!", 8.0)


func exit_to_sandbox() -> void:
	if not active:
		return
	active = false
	visible = false
	state = "idle"
	_clear_fighters()
	_set_covers_active(-1)
	for item: Variant in _items:
		if is_instance_valid(item) and not (item as Grabbable).is_held() and (item as Grabbable).holstered_in == null:
			(item as Node).queue_free()
	_items.clear()
	_loadout.clear()
	if player.died.is_connected(_on_player_died):
		player.died.disconnect(_on_player_died)
	player.set_spawn(_sandbox_spawn)
	player.full_heal()
	player.teleport(_sandbox_spawn)
	player.set_status("")
	_beacon.visible = false
	_beacon_label.visible = false
	_update_board()


## RESTART button on the start roof.
func restart() -> void:
	if not active:
		return
	_start_run()
	_show("Run restarted. Go!", 3.0)


func _start_run() -> void:
	_clear_fighters()
	target = 1
	checkpoint = 0
	run_time = 0.0
	state = "travel"
	player.set_spawn(_roof_spawn(0))
	player.teleport(_roof_spawn(0))
	_point_beacon()


## Gives the rifle and both grappling guns, or brings back any that got lost.
func _give_loadout(fresh: bool) -> void:
	if fresh or _loadout.size() != 3:
		for item: Variant in _loadout:
			if is_instance_valid(item):
				(item as Node).queue_free()
		_loadout.clear()
		var spot := _roof_spawn(checkpoint)
		for path: String in [GRAPPLE, GRAPPLE, RIFLE]:
			var item := LevelBuilder.spawn_item(self, path, spot)
			_loadout.append(item)
			_items.append(item)
	for i in _loadout.size():
		if not is_instance_valid(_loadout[i]):
			var path := RIFLE if i == 2 else GRAPPLE
			_loadout[i] = LevelBuilder.spawn_item(self, path, _roof_spawn(checkpoint))
			_items.append(_loadout[i])
	var hands := [player.left_hand, player.right_hand]
	for i in 2:
		var grapple := _loadout[i] as Grabbable
		if grapple.is_held() or grapple.holstered_in != null:
			continue
		var hand: VRHand = hands[i]
		# Don't knock the rifle out of your hand to make room.
		var hand_free: VRHand = hand if hand.held == null or not _loadout.has(hand.held) else null
		LevelBuilder.give(player, grapple, hand_free)
	var rifle := _loadout[2] as Grabbable
	if not rifle.is_held() and rifle.holstered_in == null:
		LevelBuilder.holster(player, rifle, "Chest")


# --- Interface used by Combatant ---

func shot_is_blocked(_source: Node3D) -> bool:
	return false


func in_spawn_zone(_world_position: Vector3) -> bool:
	return false


func is_player_protected() -> bool:
	return false


func get_player_target() -> Node3D:
	if not active or player == null or player.health <= 0.0 or state != "fight":
		return null
	return player


func clamp_enemy_target(world_position: Vector3) -> Vector3:
	return world_position


func spawn_corpse(where: Transform3D, color: Color, hit_position: Vector3, direction: Vector3, force: float) -> void:
	var ragdoll := RAGDOLL_SCENE.instantiate() as Ragdoll
	ragdoll.body_color = color
	ragdoll.start_limp = true
	ragdoll.in_reset_group = false
	ragdoll.transform = _corpses.global_transform.affine_inverse() * Transform3D(where.basis.orthonormalized() * Basis(Vector3.UP, PI), where.origin)
	_corpses.add_child(ragdoll)
	if direction != Vector3.ZERO:
		ragdoll.hit_nearest(hit_position, direction, force)
	while _corpses.get_child_count() > 12:
		var old := _corpses.get_child(0)
		_corpses.remove_child(old)
		old.queue_free()


# --- Game loop ---

func _physics_process(delta: float) -> void:
	if not active or player == null:
		return
	_message_time -= delta
	_check_loadout_buttons()
	if state in ["travel", "countdown", "fight"]:
		run_time += delta
	# Fell into the street: back to the last cleared roof.
	if to_local(player.global_position).y < 2.0 and player.health > 0.0:
		_reset_fight()
		player.respawn()
		_show("You fell! Back to the last roof.\nBoth thumbsticks (PC: Z) bring back lost guns.", 4.0)
	match state:
		"travel":
			if _player_on_roof(target):
				_arrive()
		"countdown":
			_countdown -= delta
			var count := ceili(_countdown)
			if count != _last_count:
				_last_count = count
				_countdown_label.text = str(count) if count > 0 else "FIGHT!"
				Sfx.play_at(_countdown_label, Sfx.cylinder_tick() if count > 0 else Sfx.ding(), 6.0)
			if _countdown <= 0.0:
				_start_fight()
		"fight":
			if _fighters.get_child_count() == 0:
				_tower_cleared()
	_board_timer -= delta
	if _board_timer <= 0.0:
		_board_timer = 0.2
		_update_board()


## Both thumbsticks pressed in (or Z on PC): get the guns back.
func _check_loadout_buttons() -> void:
	var down := Input.is_physical_key_pressed(KEY_Z)
	if not player.desktop_mode:
		down = player.left_hand.is_button_pressed("primary_click") and player.right_hand.is_button_pressed("primary_click")
	if down and not _sticks_were_down:
		_give_loadout(false)
		Sfx.play_at(player.camera, Sfx.holster(), 0.0)
		_show("Guns returned.", 1.5)
	_sticks_were_down = down


func _player_on_roof(index: int) -> bool:
	var roof: Dictionary = ROUTE[index]
	var p := to_local(player.global_position) - (roof.pos as Vector3)
	var half: float = roof.size * 0.5 + 0.3
	return absf(p.x) < half and absf(p.z) < half and p.y > -1.0 and p.y < 5.0


func _arrive() -> void:
	state = "countdown"
	_countdown = 3.0
	_last_count = -1
	_countdown_label.visible = true
	_countdown_label.position = (ROUTE[target].pos as Vector3) + Vector3(0, 4.5, 0)
	_beacon.visible = false
	_spawn_ammo(target)
	_show("Get ready! Ammo is on the crate.", 3.0)


func _start_fight() -> void:
	state = "fight"
	get_tree().create_timer(1.0).timeout.connect(func() -> void:
		if state != "countdown":
			_countdown_label.visible = false)
	_set_covers_active(target)
	var info: Dictionary = _towers[target]
	var spawns: Array = info.spawns.duplicate()
	spawns.shuffle()
	var count := 2 + target
	var rushers := target / 2
	for i in count:
		var enemy := Combatant.new()
		enemy.team = Combatant.Team.ENEMY
		enemy.survival = self
		if i < rushers:
			enemy.role = Combatant.Role.RUSHER
			enemy.max_health = 70.0 + 8.0 * target
			enemy.move_speed = 4.0
			enemy.melee_damage = 14.0
			enemy.body_color = Color(0.75, 0.15, 0.12)
		else:
			enemy.role = Combatant.Role.PEEKER
			enemy.max_health = 80.0 + 8.0 * target
			enemy.move_speed = 3.0
			enemy.bullet_damage = 5.0 + target
			enemy.spread_deg = 3.2 - 0.2 * target
			enemy.body_color = Color(0.36, 0.42, 0.2)
		_fighters.add_child(enemy)
		enemy.global_position = to_global(spawns[i % spawns.size()] as Vector3) + Vector3(_rng.randf_range(-0.5, 0.5), 0.1, _rng.randf_range(-0.5, 0.5))


func _tower_cleared() -> void:
	_set_covers_active(-1)
	checkpoint = target
	player.set_spawn(_roof_spawn(checkpoint))
	player.heal(40.0)
	_countdown_label.visible = false
	Sfx.play_at(player.camera, Sfx.ding(), 2.0)
	target += 1
	if target >= ROUTE.size():
		state = "won"
		var record := best_time <= 0.0 or run_time < best_time
		if record:
			best_time = run_time
			_save_best()
		_show("CITY CLEARED in %s!%s\nPress RESTART on the start roof, or stand on an EXIT pad." % [_time_text(run_time), "  NEW BEST!" if record else ""], 30.0)
		return
	state = "travel"
	_point_beacon()
	_show("ROOF CLEARED! Next: the yellow beam.", 4.0)


## Dying or falling during a fight resets that fight.
func _reset_fight() -> void:
	if state == "countdown" or state == "fight":
		state = "travel"
		_clear_fighters()
		_set_covers_active(-1)
		_countdown_label.visible = false
		_point_beacon()


func _on_player_died() -> void:
	if not active:
		return
	_reset_fight()
	_show("You died! Back to the last roof...", 3.0)


func _clear_fighters() -> void:
	for child in _fighters.get_children():
		child.queue_free()


func _point_beacon() -> void:
	var roof: Dictionary = ROUTE[target]
	_beacon.visible = true
	_beacon.position = (roof.pos as Vector3) + Vector3(0, 150.0, 0)
	_beacon_label.visible = true
	_beacon_label.position = (roof.pos as Vector3) + Vector3(0, 8.0, 0)
	_beacon_label.text = "FIGHT %d / %d" % [target, ROUTE.size() - 1]


## Only the cover points on the roof being fought over are used.
func _set_covers_active(index: int) -> void:
	for i in _towers.size():
		for cover: Marker3D in _towers[i].covers:
			if i == index:
				cover.add_to_group("cover_point")
			elif cover.is_in_group("cover_point"):
				cover.remove_from_group("cover_point")


func _spawn_ammo(index: int) -> void:
	var at: Vector3 = _towers[index].ammo
	var paths := [RIFLE_MAG, RIFLE_MAG, RIFLE_BOX]
	if index >= 3:
		paths.append(MEDKIT)
	for i in paths.size():
		var spot := to_global(at + Vector3(-0.3 + 0.2 * i, 0.15, 0))
		_items.append(LevelBuilder.spawn_item(self, paths[i], LevelBuilder.on_side(spot)))


func _roof_spawn(index: int) -> Transform3D:
	var roof: Dictionary = ROUTE[index]
	var pos: Vector3 = roof.pos
	var next: Vector3 = ROUTE[mini(index + 1, ROUTE.size() - 1)].pos
	# Stand near the edge facing the next tower.
	var facing := Vector3(next.x - pos.x, 0, next.z - pos.z)
	if facing.length() < 1.0:
		facing = Vector3.FORWARD
	facing = facing.normalized()
	var origin := to_global(pos + facing * (float(roof.size) * 0.5 - 2.5))
	return Transform3D(Basis.looking_at(facing, Vector3.UP), origin)


# --- Board ---

func _show(text: String, seconds: float) -> void:
	_message = text
	_message_time = seconds
	_update_board()


func _update_board() -> void:
	var lines := "CITY MODE   Best: %s\n" % (_time_text(best_time) if best_time > 0.0 else "--")
	match state:
		"idle":
			lines += "Stand on the CITY pad in the sandbox to play."
		"travel":
			lines += "Fly to the yellow beam (%d / %d)   %s" % [target, ROUTE.size() - 1, _time_text(run_time)]
		"countdown":
			lines += "Fight starts in %d..." % ceili(_countdown)
		"fight":
			lines += "Enemies left: %d   %s" % [_fighters.get_child_count(), _time_text(run_time)]
		"won":
			lines += "Cleared in %s" % _time_text(run_time)
	if _message_time > 0.0:
		lines += "\n" + _message
	_board.text = lines
	if active and player:
		var status := "CITY  %s\nRoof %d/%d" % [_time_text(run_time), mini(target, ROUTE.size() - 1), ROUTE.size() - 1]
		if state == "fight":
			status += "   Enemies %d" % _fighters.get_child_count()
		if _message_time > 0.0:
			status += "\n" + _message
		player.set_status(status)


func _time_text(seconds: float) -> String:
	return "%d:%02d" % [int(seconds) / 60, int(seconds) % 60]


func _load_best() -> void:
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) == OK:
		best_time = float(config.get_value("city", "best_time", 0.0))


func _save_best() -> void:
	var config := ConfigFile.new()
	config.set_value("city", "best_time", best_time)
	config.save(SAVE_PATH)


# --- Building the city ---

func _build_city() -> void:
	var ground := LevelBuilder.grid_material(Color(0.19, 0.19, 0.21), Color(0.27, 0.27, 0.29), 4.0)
	var walls: Array[ShaderMaterial] = [
		LevelBuilder.grid_material(Color(0.45, 0.47, 0.52), Color(0.3, 0.33, 0.4), 3.0, 2.0),
		LevelBuilder.grid_material(Color(0.55, 0.5, 0.44), Color(0.38, 0.34, 0.3), 3.0, 2.0),
		LevelBuilder.grid_material(Color(0.3, 0.36, 0.44), Color(0.55, 0.65, 0.75), 2.5, 2.5),
		LevelBuilder.grid_material(Color(0.42, 0.3, 0.26), Color(0.3, 0.2, 0.17), 3.0, 2.0),
	]
	var roof_material := LevelBuilder.grid_material(Color(0.32, 0.33, 0.35), Color(0.4, 0.41, 0.43), 1.0)
	var fight_wall := LevelBuilder.grid_material(Color(0.2, 0.22, 0.27), Color(0.95, 0.75, 0.2), 4.0, 1.5)
	LevelBuilder.block(_city, Vector3(420, 1, 640), Vector3(0, -0.5, -190), ground)

	# Route towers.
	var avoid: Array[Vector3] = []
	for i in ROUTE.size():
		var roof: Dictionary = ROUTE[i]
		var pos: Vector3 = roof.pos
		var size: float = roof.size
		avoid.append(pos)
		LevelBuilder.block(_city, Vector3(size, pos.y, size), Vector3(pos.x, pos.y * 0.5, pos.z), fight_wall if i > 0 else walls[2])
		LevelBuilder.visual_box(_city, Vector3(size - 0.1, 0.02, size - 0.1), Vector3(pos.x, pos.y + 0.01, pos.z), roof_material)
		_towers.append(_build_roof(i, pos, size))

	# Taller swing towers between the route towers, so there is always something above you to hook.
	for i in ROUTE.size() - 1:
		var a: Vector3 = ROUTE[i].pos
		var b: Vector3 = ROUTE[i + 1].pos
		var mid := (a + b) * 0.5
		var side := 1.0 if i % 2 == 0 else -1.0
		for offset in [Vector3(18.0 * side, 0, 0), Vector3(-26.0 * side, 0, 8.0)]:
			var p: Vector3 = mid + offset
			var h := maxf(a.y, b.y) + _rng.randf_range(12.0, 24.0)
			var w := _rng.randf_range(8.0, 11.0)
			LevelBuilder.block(_city, Vector3(w, h, w), Vector3(p.x, h * 0.5, p.z), walls[_rng.randi() % walls.size()])
			avoid.append(Vector3(p.x, 0, p.z))

	# Filler city all around.
	for gx in range(-180, 181, 36):
		for gz in range(60, -470, -36):
			var p := Vector3(gx + _rng.randf_range(-5, 5), 0, gz + _rng.randf_range(-5, 5))
			var blocked := false
			for other in avoid:
				if Vector2(p.x - other.x, p.z - other.z).length() < 24.0:
					blocked = true
					break
			if blocked:
				continue
			var near_route := absf(p.x) < 60.0
			var h := _rng.randf_range(10.0, 38.0) if near_route else _rng.randf_range(15.0, 70.0)
			var w := _rng.randf_range(12.0, 22.0)
			var d := _rng.randf_range(12.0, 22.0)
			LevelBuilder.block(_city, Vector3(w, h, d), Vector3(p.x, h * 0.5, p.z), walls[_rng.randi() % walls.size()])
			LevelBuilder.visual_box(_city, Vector3(w - 0.1, 0.02, d - 0.1), Vector3(p.x, h + 0.01, p.z), roof_material)

	# Waypoint beam and countdown.
	var beam_material := StandardMaterial3D.new()
	beam_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_material.albedo_color = Color(1.0, 0.85, 0.2, 0.28)
	beam_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 1.6
	beam_mesh.bottom_radius = 1.6
	beam_mesh.height = 300.0
	beam_mesh.radial_segments = 16
	beam_mesh.cap_top = false
	beam_mesh.cap_bottom = false
	_beacon = MeshInstance3D.new()
	_beacon.mesh = beam_mesh
	_beacon.material_override = beam_material
	_beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon.visible = false
	add_child(_beacon)
	_beacon_label = LevelBuilder.label(self, "FIGHT", Vector3.ZERO, 0.004, true, 64)
	_beacon_label.fixed_size = true
	_beacon_label.no_depth_test = true
	_beacon_label.modulate = Color(1.0, 0.85, 0.2)
	_beacon_label.visible = false
	_countdown_label = LevelBuilder.label(self, "3", Vector3.ZERO, 0.03, true, 96)
	_countdown_label.modulate = Color(1.0, 0.3, 0.2)
	_countdown_label.no_depth_test = true
	_countdown_label.visible = false

	# Start roof: board, restart button and supplies.
	var start: Vector3 = ROUTE[0].pos
	_board = LevelBuilder.label(self, "CITY MODE", start + Vector3(0, 3.6, -4.0), 0.004, true, 56)
	var restart_button := LevelBuilder.button(self, start + Vector3(3.5, 0, 3.0), "RESTART\nRUN")
	restart_button.connect("pressed", restart)
	LevelBuilder.table(self, start + Vector3(-3.5, 0, 3.0))
	var hint := LevelBuilder.label(self, "Lost a gun? Press BOTH thumbsticks in\n(PC: Z) to get it back.\nGrapple: aim, hold trigger to reel in,\nlet go to fly. B / Y lets go too.", start + Vector3(-3.5, 1.6, 3.4), 0.0025, false, 40)
	hint.rotation_degrees.y = 180.0


## Parapet walls, cover boxes, enemy spawns, ammo crate, exit pad and navigation on a roof.
func _build_roof(index: int, pos: Vector3, size: float) -> Dictionary:
	var info := {"covers": [], "spawns": [], "ammo": pos + Vector3(0, 0, size * 0.3)}
	var concrete := LevelBuilder.color_material(Color(0.5, 0.5, 0.52), 0.9)
	var metal := LevelBuilder.color_material(Color(0.4, 0.43, 0.45), 0.5)
	var region := NavigationRegion3D.new()
	var nav := NavigationMesh.new()
	nav.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav.geometry_collision_mask = 1
	nav.agent_height = 2.0
	nav.agent_radius = 0.5
	nav.agent_max_climb = 0.25
	region.navigation_mesh = nav
	add_child(region)
	# Walkable roof slab for the navigation (the tower itself is in the city node).
	LevelBuilder.block(region, Vector3(size, 0.4, size), pos + Vector3(0, -0.2, 0), concrete).visible = false
	var half := size * 0.5
	var wall := 0.7
	for side in [-1.0, 1.0]:
		LevelBuilder.block(region, Vector3(size, wall, 0.3), pos + Vector3(0, wall * 0.5, side * (half - 0.15)), concrete)
		LevelBuilder.block(region, Vector3(0.3, wall, size), pos + Vector3(side * (half - 0.15), wall * 0.5, 0), concrete)
	LevelBuilder.stand_pad(self, pos + Vector3(-half + 2.0, 0.0, half - 2.0), "EXIT TO SANDBOX", 3.0).activated.connect(exit_to_sandbox)
	if index == 0:
		return info
	# Ammo crate near the side you arrive from (+Z).
	var ammo: Vector3 = info.ammo
	LevelBuilder.block(region, Vector3(1.2, 0.8, 0.8), ammo + Vector3(0, 0.4, 0), LevelBuilder.color_material(Color(0.25, 0.35, 0.2), 0.8))
	info.ammo = ammo + Vector3(0, 0.8, 0)
	LevelBuilder.label(self, "AMMO", ammo + Vector3(0, 1.5, 0), 0.004)
	# Cover: AC units and crates in the far half, cover points behind them (away from you).
	var spots := [Vector3(-0.3, 0, -0.05), Vector3(0.3, 0, -0.1), Vector3(0.0, 0, -0.3), Vector3(-0.32, 0, -0.34), Vector3(0.32, 0, -0.36), Vector3(-0.1, 0, 0.12)]
	for spot: Vector3 in spots:
		var c := pos + spot * size
		LevelBuilder.block(region, Vector3(2.0, 1.3, 1.0), c + Vector3(0, 0.65, 0), metal)
		var cover := Marker3D.new()
		cover.position = c + Vector3(0, 0, -1.1)
		cover.set_meta("peek", Vector3(1.4 if spot.x <= 0.0 else -1.4, 0, 0))
		add_child(cover)
		info.covers.append(cover)
	# A water tank for looks (and cover).
	LevelBuilder.cylinder(region, 1.6, 3.0, pos + Vector3(size * 0.32, 1.5, -size * 0.18), metal)
	for spawn in [Vector3(-0.38, 0, -0.42), Vector3(0.38, 0, -0.42), Vector3(0.0, 0, -0.42), Vector3(-0.4, 0, -0.15), Vector3(0.4, 0, -0.2)]:
		info.spawns.append(pos + (spawn as Vector3) * size)
	region.bake_navigation_mesh(true)
	return info
