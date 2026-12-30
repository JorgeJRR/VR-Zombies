extends SceneTree
## Plays a short zombies game headless and prints what happened (lines start with ZOMBIES).
## Run from the project folder:
##   godot --headless --path . -s res://tools/zombies_smoke_test.gd -- --pc

var _failures := 0
var _hits := 0


func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	_run.call_deferred()


func _run() -> void:
	Engine.time_scale = 3.0
	await _seconds(1.0)
	var mode := get_first_node_in_group("zombies_mode") as ZombiesMode
	var player := get_first_node_in_group("player") as XRPlayer
	player.damaged.connect(func(_amount: float) -> void: _hits += 1)
	mode.enter_from_pad()
	await _seconds(0.2)
	_check("starts with a pistol in the right hand", player.right_hand.held is Gun)
	_check("starts with 500 points", mode.points == 500)
	var holstered := player.holsters.slots.filter(func(slot: HolsterSlot) -> bool: return slot.item is Magazine)
	_check("starts with two magazines holstered", holstered.size() == 2)
	await _seconds(3.0)
	holstered = player.holsters.slots.filter(func(slot: HolsterSlot) -> bool: return slot.item is Magazine)
	_check("the magazines stay holstered", holstered.size() == 2)

	await _seconds(6.0)
	_check("round 1 started", mode.state == "round" and mode.round_number == 1)

	# Window openings stop the player but not bullets.
	var north1 := mode.get_node("Windows/North1") as BarricadeWindow
	var at_window := Transform3D(Basis.IDENTITY, north1.inside_point() + Vector3(0, 0.05, 0))
	_check("the player can't climb out of a window", player.test_move(at_window, -north1.inward() * 2.0))
	var eye := north1.inside_point() + Vector3(0, 1.6, 0)
	var ray := PhysicsRayQueryParameters3D.create(eye, eye - north1.inward() * 3.0, 1 | 4 | 8 | 16)
	_check("bullets fly through a window", player.get_world_3d().direct_space_state.intersect_ray(ray).is_empty())
	_check("only the starting room's windows are open", not mode.is_zone_open(1))

	# Keep the player safe in the middle while the zombies break in.
	var torn := false
	var climbed := false
	for i in 120:
		player.full_heal()
		await _seconds(0.5)
		for window: BarricadeWindow in mode.windows_root.get_children():
			torn = torn or window.boards < window.max_boards
		for zombie: Zombie in mode.zombies_root.get_children():
			climbed = climbed or zombie._state in ["chase", "attack"]
		if torn and climbed and _hits > 0:
			break
	_check("zombies tear boards off", torn)
	_check("a zombie climbed in", climbed)
	_check("a zombie reached the player and hit them", _hits > 0)
	_check("no more zombies alive than allowed", mode.zombies_root.get_child_count() <= mode.max_alive)

	# Headshot everything that is alive.
	var before := mode.points
	var shot := 0
	for zombie: Zombie in mode.zombies_root.get_children():
		var head := zombie.global_position + Vector3(0, Zombie.HEAD_HEIGHT, 0)
		zombie.take_damage(1000.0, head, Vector3.FORWARD, 1.0, player)
		shot += 1
	await _seconds(0.2)
	_check("headshot kills pay 100 each (%d kills)" % shot, mode.points - before == 100 * shot)

	# Buy the shotgun, then ammo for it.
	mode.points = 2000
	var shotgun := mode.get_node("WallBuys/Shotgun") as WallBuy
	var items_before := mode.items_root.get_child_count()
	shotgun._on_pressed()
	await _seconds(0.2)
	_check("wall buy costs 500", mode.points == 1500)
	_check("wall buy puts the weapon and ammo on the shelf", mode.items_root.get_child_count() == items_before + 2)
	shotgun._on_pressed()
	await _seconds(0.2)
	_check("buying again sells ammo for 250", mode.points == 1250)

	# Two guns at most: a third one replaces the gun in your hand.
	mode.points = 5000
	var smg := mode.get_node("WallBuys/Smg") as WallBuy
	var pistol := player.right_hand.held
	_check("two guns owned (pistol and shotgun)", mode.owned_guns.size() == 2 and mode.owns(pistol))
	smg._on_pressed()
	await _seconds(0.2)
	_check("buying a third gun replaces the pistol in your hand", not mode.owns(pistol) and mode.owned_guns.size() == 2)
	_check("the new gun is in your hand", player.right_hand.held == smg._weapon)
	_check("the shotgun is still yours", shotgun._owns_weapon())

	# Clear the debris to open the second room.
	var door := mode.get_node("Navigation/Debris") as PaidDoor
	var from_b := mode.to_global(Vector3(9.0, 0.0, 0.0))
	var to_a := mode.to_global(Vector3(0.0, 0.0, 1.5))
	var map := mode.nav_region.get_navigation_map()
	var path_before := NavigationServer3D.map_get_path(map, from_b, to_a, true)
	var reaches_before := not path_before.is_empty() and path_before[-1].distance_to(to_a) < 0.6
	var door_points := mode.points
	door._on_pressed()
	await _seconds(0.5)
	while mode.nav_region.is_baking():
		await physics_frame
	await _seconds(0.2)
	var path_after := NavigationServer3D.map_get_path(map, from_b, to_a, true)
	var reaches_after := not path_after.is_empty() and path_after[-1].distance_to(to_a) < 0.6
	_check("clearing the debris costs 750", door_points - mode.points == 750)
	_check("clearing the debris opens zone 1", door.is_open and mode.is_zone_open(1))
	_check("zombies can't walk between the rooms before, can after", not reaches_before and reaches_after)

	# Stand at a broken window and rebuild it.
	var window := mode.get_node("Windows/North1") as BarricadeWindow
	for i in 3:
		window.tear_board()
	var boards := window.boards
	var points := mode.points
	player.teleport(Transform3D(Basis.IDENTITY, window.inside_point()))
	await _seconds(2.5)
	_check("standing at a window puts boards back", window.boards > boards)
	_check("repairs pay 10 per board", mode.points - points == 10 * (window.boards - boards))
	player.teleport(mode.player_spawn.global_transform)

	print("ZOMBIES round %d, points %d, kills %d, alive %d" % [mode.round_number, mode.points, mode.kills, mode.zombies_root.get_child_count()])
	print("ZOMBIES round counts 1..12: ", range(1, 13).map(func(n: int) -> int: return ZombiesMode.zombies_in_round(n)))
	print("ZOMBIES health r1, r5, r10, r20: ", [1, 5, 10, 20].map(func(n: int) -> int: return int(ZombiesMode.zombie_health(n))))

	# Dying ends the game and sends you back to the sandbox.
	player.take_damage(1000.0)
	await _seconds(0.5)
	_check("dying shows game over", mode.state == "dead")
	await _seconds(6.0)
	_check("after dying you're back in the sandbox", not mode.active and player.global_position.length() < 30.0)
	_check("the map is cleared", mode.zombies_root.get_child_count() == 0 and mode.items_root.get_child_count() == 0)
	_check("the debris is back", not door.is_open and not mode.is_zone_open(1))

	print("ZOMBIES done, %d failures" % _failures)
	quit(1 if _failures > 0 else 0)


func _check(what: String, ok: bool) -> void:
	print("ZOMBIES %s: %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failures += 1


func _seconds(game_seconds: float) -> void:
	var left := game_seconds
	while left > 0.0:
		await physics_frame
		left -= 1.0 / Engine.physics_ticks_per_second * Engine.time_scale
