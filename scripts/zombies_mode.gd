class_name ZombiesMode
extends Node3D
## Round-based zombies: survive as many rounds as you can in a boarded-up room.
## Lives on the root of a zombies map scene (scenes/nacht.tscn).
##
## - Zombies spawn outside, break the window boards and climb in. Every round has more of them,
##   with more health, and later rounds bring runners and sprinters.
## - Points: 10 per hit, 50 per kill, 100 for a headshot kill, 130 for a melee kill and
##   10 per board you put back (stand next to a broken window, inside).
## - Spend points on the wall weapons and on debris (PaidDoor) that opens more of the map.
##   You carry at most MAX_GUNS guns: buying another swaps out the one in your hand.
## - Dying ends the game and sends you back to the sandbox.
##
## Map scene layout (all built in the editor):
##   Navigation (NavigationRegion3D): floor, walls and PaidDoors, baked when the game starts and
##   again when a door opens.
##   PlayerSpawn (Marker3D), Windows (BarricadeWindow children), WallBuys (WallBuy children),
##   Zombies, Corpses, Items (empty Node3Ds), RoundLabel (Label3D).

const RAGDOLL_SCENE := preload("res://scenes/props/ragdoll.tscn")
const START_WEAPON := "res://scenes/items/pistol.tscn"
const START_AMMO := "res://scenes/items/magazine.tscn"
const MAX_GUNS := 2
const MAX_CORPSES := 6
const CORPSE_TIME := 12.0
## Zombies per round for a single player, rounds 1 to 9 (later rounds use a formula).
const EARLY_ROUND_COUNTS := [6, 8, 13, 18, 24, 27, 28, 28, 29]
const POINTS_HIT := 10
const POINTS_KILL := 50
const POINTS_HEADSHOT := 100
const POINTS_MELEE := 130
const POINTS_REPAIR := 10
## Repair points stop after this many boards in one round.
const MAX_PAID_REPAIRS := 50
const REPAIR_DISTANCE := 1.3
const REPAIR_INTERVAL := 0.9
## Loose items closer than this to the map are cleared away when a game ends.
const MAP_RADIUS := 60.0

@export var start_points := 500
## Most zombies alive at once. Lower it if the headset drops frames.
@export var max_alive := 14
## Seconds between rounds.
@export var round_break := 10.0

@onready var nav_region: NavigationRegion3D = $Navigation
@onready var player_spawn: Marker3D = $PlayerSpawn
@onready var windows_root: Node3D = $Windows
@onready var wall_buys_root: Node3D = $WallBuys
@onready var zombies_root: Node3D = $Zombies
@onready var corpses_root: Node3D = $Corpses
@onready var items_root: Node3D = $Items
@onready var round_label: Label3D = $RoundLabel

var player: XRPlayer = null
var active := false
## "idle", "break", "round", "dead"
var state := "idle"
var round_number := 0
var points := 0
var kills := 0
## The guns you own, oldest first (see give_weapon).
var owned_guns: Array[Grabbable] = []

var _open_zones := {0: true}

var _to_spawn := 0
var _spawn_timer := 0.0
var _break_timer := 0.0
var _repair_timer := 0.0
var _paid_repairs := 0
var _message := ""
var _message_time := 0.0
var _hud_timer := 0.0
var _sandbox_spawn: Transform3D


func _ready() -> void:
	add_to_group("zombies_mode")
	nav_region.bake_navigation_mesh(false)
	round_label.text = ""


# --- Entering and leaving ---

## Connected to the zombies pad in the GAME MODES hall.
func enter_from_pad() -> void:
	var found := get_tree().get_first_node_in_group("player") as XRPlayer
	if found:
		enter(found)


func enter(who: XRPlayer) -> void:
	if active:
		return
	player = who
	_clear_map()
	active = true
	round_number = 0
	kills = 0
	points = start_points
	_paid_repairs = 0
	_sandbox_spawn = player.get_spawn()
	_drop_carried_items()
	player.set_spawn(player_spawn.global_transform)
	player.full_heal()
	player.teleport(player_spawn.global_transform)
	if not player.died.is_connected(_on_player_died):
		player.died.connect(_on_player_died)
	_give_start_loadout()
	_rebake_navigation()
	_start_break(5.0)
	show_message("Hold them off as long as you can.", 5.0)


## Connected to the exit pad. Also used after dying.
func exit_to_sandbox() -> void:
	if not active:
		return
	active = false
	state = "idle"
	if player.died.is_connected(_on_player_died):
		player.died.disconnect(_on_player_died)
	_drop_carried_items()
	player.set_spawn(_sandbox_spawn)
	player.full_heal()
	player.teleport(_sandbox_spawn)
	player.set_status("")
	_clear_map()
	# Puts back the sandbox items you had with you when you came in.
	get_tree().call_group("sandbox_reset", "reset_sandbox")


func _give_start_loadout() -> void:
	var pistol := (load(START_WEAPON) as PackedScene).instantiate() as Grabbable
	pistol.set("start_chambered", true)
	give_weapon(pistol, player.right_hand.global_transform)
	LevelBuilder.give(player, pistol, player.right_hand)
	for slot in ["LeftHip", "Chest"]:
		var magazine := (load(START_AMMO) as PackedScene).instantiate() as Grabbable
		add_item(magazine, player.global_transform)
		LevelBuilder.holster(player, magazine, slot)


## Things you carry don't come in or go out with you: it's a fresh start each game.
func _drop_carried_items() -> void:
	for hand: VRHand in [player.left_hand, player.right_hand]:
		if hand.held:
			hand.held.consume()
	for slot: HolsterSlot in player.holsters.slots:
		if slot.item:
			slot.item.consume()


# --- Used by zombies and wall buys ---

## The player, unless they are dead or gone.
func get_player_target() -> Node3D:
	if not active or player == null or player.health <= 0.0:
		return null
	return player


func spend_points(amount: int) -> bool:
	if points < amount:
		return false
	points -= amount
	_update_hud()
	return true


## Puts an item into the map. It's cleared away when the game ends.
func add_item(item: Grabbable, where: Transform3D) -> void:
	Grabbable.add_to_world(item, where, Vector3.ZERO, items_root)
	if item.get_parent() != items_root:
		item.reparent(items_root)


## Adds a gun you now own at `where`. If you already have MAX_GUNS, the gun in your hand
## (or else the oldest one) is taken away and the new one goes into that hand.
func give_weapon(gun: Grabbable, where: Transform3D) -> void:
	owned_guns = owned_guns.filter(owns)
	var hand: VRHand = null
	if owned_guns.size() >= MAX_GUNS:
		var replaced := owned_guns[0]
		for held_hand: VRHand in [player.right_hand, player.left_hand]:
			if held_hand.held in owned_guns:
				replaced = held_hand.held
				hand = held_hand
				break
		owned_guns.erase(replaced)
		replaced.consume()
	add_item(gun, where)
	owned_guns.append(gun)
	if hand:
		LevelBuilder.give(player, gun, hand)
	get_tree().call_group("wall_buy", "refresh")
	_update_hud()


## Untyped on purpose: it's asked about guns that may already be freed.
func owns(item: Variant) -> bool:
	return is_instance_valid(item) and not (item as Node).is_queued_for_deletion() and item in owned_guns


## Called by a PaidDoor once it's cleared.
func open_zone(zone: int) -> void:
	_open_zones[zone] = true
	_rebake_navigation()


func is_zone_open(zone: int) -> bool:
	return _open_zones.has(zone)


func show_message(text: String, seconds: float) -> void:
	_message = text
	_message_time = seconds
	_update_hud()


func zombie_hurt(_zombie: Zombie) -> void:
	points += POINTS_HIT
	_update_hud()


func spawn_corpse(where: Transform3D, color: Color, hit_position: Vector3, direction: Vector3, force: float) -> void:
	var ragdoll := RAGDOLL_SCENE.instantiate() as Ragdoll
	ragdoll.body_color = color
	ragdoll.start_limp = true
	ragdoll.in_reset_group = false
	# Ragdolls face +Z, zombies face -Z.
	var turned := Transform3D(where.basis.orthonormalized() * Basis(Vector3.UP, PI), where.origin)
	ragdoll.transform = corpses_root.global_transform.affine_inverse() * turned
	corpses_root.add_child(ragdoll)
	if direction != Vector3.ZERO:
		ragdoll.hit_nearest(hit_position, direction, force)
	while corpses_root.get_child_count() > MAX_CORPSES:
		var oldest := corpses_root.get_child(0)
		corpses_root.remove_child(oldest)
		oldest.queue_free()
	# A bound method (not a lambda) so the connection goes away if the corpse is cleared first.
	get_tree().create_timer(CORPSE_TIME).timeout.connect(ragdoll.queue_free)


# --- Rounds ---

static func zombies_in_round(number: int) -> int:
	if number <= EARLY_ROUND_COUNTS.size():
		return EARLY_ROUND_COUNTS[number - 1]
	var n := float(number)
	return int(0.000058 * n * n * n + 0.074032 * n * n + 0.718119 * n + 14.738699)


static func zombie_health(number: int) -> float:
	# +100 per round up to round 9, then +10% per round.
	if number < 10:
		return 150.0 + 100.0 * (number - 1)
	return 950.0 * pow(1.1, number - 9)


static func spawn_delay(number: int) -> float:
	return maxf(2.0 * pow(0.95, number - 1), 0.3)


func _start_break(seconds: float) -> void:
	state = "break"
	_break_timer = seconds
	_update_hud()


func _start_round() -> void:
	round_number += 1
	state = "round"
	_to_spawn = zombies_in_round(round_number)
	_spawn_timer = 1.0
	_paid_repairs = 0
	round_label.text = str(round_number)
	Sfx.play_at(round_label, Sfx.ding(), 2.0)
	show_message("ROUND %d" % round_number, 3.0)


func _physics_process(delta: float) -> void:
	if not active:
		return
	_message_time -= delta
	match state:
		"break":
			_break_timer -= delta
			if _break_timer <= 0.0:
				_start_round()
		"round":
			_spawn_timer -= delta
			var alive := _zombies_alive()
			if _to_spawn > 0 and _spawn_timer <= 0.0 and alive < max_alive:
				_spawn_timer = spawn_delay(round_number)
				_spawn_zombie()
			elif _to_spawn == 0 and alive == 0:
				Sfx.play_at(round_label, Sfx.ding(), 4.0)
				_start_break(round_break)
	if state != "dead":
		_update_repair(delta)
	_hud_timer -= delta
	if _hud_timer <= 0.0:
		_hud_timer = 0.2
		_update_hud()


func _zombies_alive() -> int:
	return zombies_root.get_child_count()


func _spawn_zombie() -> void:
	var windows := windows_root.get_children().filter(func(window: BarricadeWindow) -> bool: return is_zone_open(window.zone))
	if windows.is_empty():
		return
	var window := windows.pick_random() as BarricadeWindow
	var zombie := Zombie.new()
	zombie.mode = self
	zombie.window = window
	zombie.max_health = zombie_health(round_number)
	# More runners and sprinters as the rounds go up.
	var roll := randf()
	var run_chance := clampf((round_number - 2) * 0.15, 0.0, 0.9)
	var sprint_chance := clampf((round_number - 6) * 0.1, 0.0, 0.6)
	if roll < sprint_chance:
		zombie.move_speed = 3.3
	elif roll < run_chance:
		zombie.move_speed = 2.2
	else:
		zombie.move_speed = randf_range(0.9, 1.3)
	zombie.tear_interval = maxf(1.2 - round_number * 0.04, 0.5)
	zombie.died.connect(_on_zombie_died)
	zombies_root.add_child(zombie)
	zombie.global_position = window.spawn_point() + Vector3(randf_range(-0.8, 0.8), 0.1, randf_range(-0.8, 0.8))
	_to_spawn -= 1


func _on_zombie_died(_zombie: Zombie, headshot: bool, melee: bool) -> void:
	kills += 1
	if melee:
		points += POINTS_MELEE
	elif headshot:
		points += POINTS_HEADSHOT
	else:
		points += POINTS_KILL
	_update_hud()


# --- Player ---

## Stand next to a broken window, inside, to put its boards back one at a time.
func _update_repair(delta: float) -> void:
	_repair_timer -= delta
	if _repair_timer > 0.0 or player == null:
		return
	for window: BarricadeWindow in windows_root.get_children():
		if window.boards >= window.max_boards:
			continue
		var offset := window.inside_point() - player.global_position
		offset.y = 0.0
		if offset.length() > REPAIR_DISTANCE:
			continue
		if window.occupant and is_instance_valid(window.occupant) and window.occupant.is_climbing():
			continue
		if window.repair_board():
			_repair_timer = REPAIR_INTERVAL
			if _paid_repairs < MAX_PAID_REPAIRS:
				_paid_repairs += 1
				points += POINTS_REPAIR
			_update_hud()
		return


## Rebakes the zombie navigation on the next frame, once removed debris is gone.
func _rebake_navigation() -> void:
	await get_tree().process_frame
	while nav_region.is_baking():
		await nav_region.bake_finished
	nav_region.bake_navigation_mesh(true)


func _on_player_died() -> void:
	if state == "dead":
		return
	state = "dead"
	show_message("GAME OVER\nYou survived %d rounds (%d kills)" % [maxi(round_number - 1, 0), kills], 6.0)
	get_tree().create_timer(5.0).timeout.connect(exit_to_sandbox)


func _clear_map() -> void:
	for child in zombies_root.get_children():
		child.queue_free()
	for child in corpses_root.get_children():
		child.queue_free()
	for child in items_root.get_children():
		if child.is_queued_for_deletion():
			continue
		if child is Grabbable:
			(child as Grabbable).consume()
		else:
			child.queue_free()
	# Casings, dropped magazines and loose rounds land on the scene root.
	var scene := get_tree().current_scene
	if scene:
		for child in scene.get_children():
			if child is Grabbable and (child as Grabbable).free_when_fallen \
					and to_local((child as Node3D).global_position).length() < MAP_RADIUS:
				(child as Grabbable).consume()
	for window: BarricadeWindow in windows_root.get_children():
		window.reset()
	owned_guns.clear()
	_open_zones = {0: true}
	get_tree().call_group("wall_buy", "reset")
	get_tree().call_group("paid_door", "reset")
	round_label.text = ""
	_to_spawn = 0


func _update_hud() -> void:
	if not active or player == null:
		return
	var line := ""
	match state:
		"break":
			line = "Round %d in %d..." % [round_number + 1, ceili(_break_timer)]
		"round":
			line = "Round %d   Zombies %d" % [round_number, _to_spawn + _zombies_alive()]
		"dead":
			line = "GAME OVER"
	if _message_time > 0.0:
		line = _message
	var guns := owned_guns.filter(owns).size()
	player.set_status("HP %d   Points %d   Guns %d/%d\n%s" % [ceili(player.health), points, guns, MAX_GUNS, line])
