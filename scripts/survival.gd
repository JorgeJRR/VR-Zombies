class_name Survival
extends Node3D
## Survival mode: fight levels of enemies in the alley, earn money, buy gear and helpers.
## Lives on the root of the survival arena scene.
##
## - Inside the spawn yard (spawn_zone_min..max) you can't be hurt, but shots fired from inside
##   don't hurt enemies either, so you have to leave it to fight.
## - Press START LEVEL to begin the next level. Clear it for a money bonus.
## - Kills pay money, headshots pay extra. Dying sends you back to the sandbox.

const RAGDOLL_SCENE := preload("res://scenes/props/ragdoll.tscn")
const MAX_CORPSES := 12
const MAX_HELPERS := 3

## The spawn yard, in this node's local coordinates.
@export var spawn_zone_min := Vector3(-5.5, -1.0, -9.6)
@export var spawn_zone_max := Vector3(5.5, 6.0, 1.0)
@export var start_money := 150
@export var spawn_interval := 1.6

@onready var nav_region: NavigationRegion3D = $Navigation
@onready var board: Label3D = $Board
@onready var player_spawn: Marker3D = $PlayerSpawn
@onready var enemy_spawns: Node3D = $EnemySpawns
@onready var fighters: Node3D = $Fighters
@onready var corpses: Node3D = $Corpses
@onready var shop: Node3D = $WeaponShop

var player: XRPlayer = null
var active := false
var state := "idle"
var level := 0
var money := 0
var kills := 0

var _queue: Array = []
var _spawn_timer := 0.0
var _countdown := 0.0
var _message := ""
var _message_time := 0.0
var _board_timer := 0.0
var _sandbox_spawn: Transform3D


func _ready() -> void:
	add_to_group("survival")
	nav_region.bake_navigation_mesh(false)
	_update_board()


# --- Entering and leaving ---

## Connected to the survival pad in the sandbox.
func enter_from_pad() -> void:
	var found := get_tree().get_first_node_in_group("player") as XRPlayer
	if found:
		enter(found)


func enter(who: XRPlayer) -> void:
	if active:
		return
	_clear_arena()
	player = who
	active = true
	level = 0
	kills = 0
	money = start_money
	state = "prep"
	_sandbox_spawn = player.get_spawn()
	player.set_spawn(player_spawn.global_transform)
	player.full_heal()
	player.teleport(player_spawn.global_transform)
	if not player.died.is_connected(_on_player_died):
		player.died.connect(_on_player_died)
	shop.deliver_free(["pistol", "magazine", "magazine"])
	_show_message("Welcome! Grab the pistol from the delivery table.\nShop, then press START LEVEL.", 8.0)
	_update_board()


## Connected to the exit pad. Also used after dying.
func exit_to_sandbox() -> void:
	if not active:
		return
	active = false
	state = "idle"
	if player.died.is_connected(_on_player_died):
		player.died.disconnect(_on_player_died)
	player.set_spawn(_sandbox_spawn)
	player.full_heal()
	player.teleport(_sandbox_spawn)
	player.set_status("")
	_clear_arena()
	_update_board()


## Connected to the START LEVEL button.
func start_level() -> void:
	if not active or state != "prep":
		return
	level += 1
	_queue = _level_plan(level)
	_countdown = 3.0
	state = "countdown"
	Sfx.play_at(board, Sfx.ding(), 0.0)
	_update_board()


# --- Rules used by combatants and guns ---

func in_spawn_zone(world_position: Vector3) -> bool:
	if not active:
		return false
	var p := to_local(world_position)
	return p.x > spawn_zone_min.x and p.x < spawn_zone_max.x and p.y > spawn_zone_min.y and p.y < spawn_zone_max.y \
		and p.z > spawn_zone_min.z and p.z < spawn_zone_max.z


## Shots fired from inside the spawn yard don't do damage.
func shot_is_blocked(source: Node3D) -> bool:
	return source != null and in_spawn_zone(source.global_position)


func is_player_protected() -> bool:
	return player != null and in_spawn_zone(player.global_position)


## The player, unless they are dead, gone or inside the spawn yard.
func get_player_target() -> Node3D:
	if not active or player == null or player.health <= 0.0 or is_player_protected():
		return null
	return player


## Enemies never walk into the spawn yard: aim them at its edge instead.
func clamp_enemy_target(world_position: Vector3) -> Vector3:
	if not in_spawn_zone(world_position):
		return world_position
	var p := to_local(world_position)
	p.z = spawn_zone_min.z - 1.0
	return to_global(p)


func add_money(amount: int) -> void:
	money += amount
	_update_board()


func spawn_helper() -> bool:
	if get_tree().get_nodes_in_group("ally").size() >= MAX_HELPERS:
		_show_message("You already have %d helpers." % MAX_HELPERS, 3.0)
		return false
	var helper := Combatant.new()
	helper.team = Combatant.Team.ALLY
	helper.role = Combatant.Role.HELPER
	helper.survival = self
	helper.max_health = 150.0
	helper.move_speed = 4.0
	helper.bullet_damage = 22.0
	helper.fire_interval = 0.3
	helper.burst_size = 2
	helper.spread_deg = 2.0
	helper.body_color = Color(0.2, 0.4, 0.85)
	fighters.add_child(helper)
	helper.global_position = player_spawn.global_position + Vector3(randf_range(-1.5, 1.5), 0.1, -1.5)
	return true


func spawn_corpse(where: Transform3D, color: Color, hit_position: Vector3, direction: Vector3, force: float) -> void:
	var ragdoll := RAGDOLL_SCENE.instantiate() as Ragdoll
	ragdoll.body_color = color
	ragdoll.start_limp = true
	ragdoll.in_reset_group = false
	# Ragdolls face +Z, fighters face -Z.
	var turned := Transform3D(where.basis.orthonormalized() * Basis(Vector3.UP, PI), where.origin)
	ragdoll.transform = corpses.global_transform.affine_inverse() * turned
	corpses.add_child(ragdoll)
	if direction != Vector3.ZERO:
		ragdoll.hit_nearest(hit_position, direction, force)
	while corpses.get_child_count() > MAX_CORPSES:
		corpses.get_child(0).queue_free()
		corpses.remove_child(corpses.get_child(0))
	get_tree().create_timer(25.0).timeout.connect(func() -> void:
		if is_instance_valid(ragdoll):
			ragdoll.queue_free())


# --- Level flow ---

func _physics_process(delta: float) -> void:
	if not active:
		return
	_message_time -= delta
	match state:
		"countdown":
			_countdown -= delta
			if _countdown <= 0.0:
				state = "fighting"
				_spawn_timer = 0.0
		"fighting":
			_spawn_timer -= delta
			var alive := _enemies_alive()
			if not _queue.is_empty() and _spawn_timer <= 0.0 and alive < _max_alive():
				_spawn_timer = spawn_interval
				_spawn_enemy(_queue.pop_front())
			elif _queue.is_empty() and alive == 0:
				_level_cleared()
	_board_timer -= delta
	if _board_timer <= 0.0:
		_board_timer = 0.2
		_update_board()


func _level_plan(number: int) -> Array:
	var total := mini(4 + 2 * (number - 1), 30)
	var plan: Array = []
	for i in total:
		plan.append(Combatant.Role.RUSHER if randf() < 0.4 else Combatant.Role.PEEKER)
	if not plan.has(Combatant.Role.RUSHER):
		plan[0] = Combatant.Role.RUSHER
	if not plan.has(Combatant.Role.PEEKER):
		plan[-1] = Combatant.Role.PEEKER
	plan.shuffle()
	return plan


func _max_alive() -> int:
	return mini(3 + level, 10)


func _enemies_alive() -> int:
	return get_tree().get_nodes_in_group("enemy").size()


func _spawn_enemy(role: int) -> void:
	var enemy := Combatant.new()
	enemy.team = Combatant.Team.ENEMY
	enemy.role = role
	enemy.survival = self
	if role == Combatant.Role.RUSHER:
		enemy.max_health = 70.0 + 10.0 * level
		enemy.move_speed = minf(3.6 + 0.2 * level, 5.8)
		enemy.melee_damage = 12.0 + 2.0 * level
		enemy.bounty = 30
		enemy.body_color = Color(0.75, 0.15, 0.12)
	else:
		enemy.max_health = 90.0 + 10.0 * level
		enemy.move_speed = 3.0
		enemy.bullet_damage = 6.0 + level
		enemy.spread_deg = maxf(3.5 - 0.15 * level, 1.5)
		enemy.bounty = 25
		enemy.body_color = Color(0.36, 0.42, 0.2)
	enemy.died.connect(_on_enemy_died)
	fighters.add_child(enemy)
	enemy.global_position = _pick_spawn_point() + Vector3(randf_range(-0.6, 0.6), 0.1, randf_range(-0.6, 0.6))


## Prefers spawn points the player can't see.
func _pick_spawn_point() -> Vector3:
	var points := enemy_spawns.get_children()
	points.shuffle()
	for point: Node3D in points:
		var eye := player.camera.global_position
		var query := PhysicsRayQueryParameters3D.create(eye, point.global_position + Vector3(0, 1.5, 0), 1)
		if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			return point.global_position
	return (points[0] as Node3D).global_position


func _on_enemy_died(enemy: Combatant, headshot: bool) -> void:
	kills += 1
	var reward := enemy.bounty + (15 if headshot else 0)
	money += reward
	_show_message(("HEADSHOT! +$%d" if headshot else "+$%d") % reward, 1.2)
	_update_board()


func _level_cleared() -> void:
	var bonus := 100 + 50 * level
	money += bonus
	state = "prep"
	player.heal(40.0)
	_show_message("LEVEL %d CLEARED!  +$%d\nShop, then press START LEVEL." % [level, bonus], 6.0)
	Sfx.play_at(board, Sfx.ding(), 2.0)
	_update_board()


func _on_player_died() -> void:
	if state == "dead":
		return
	state = "dead"
	_show_message("YOU DIED on level %d  (%d kills)\nReturning to the sandbox..." % [level, kills], 5.0)
	_update_board()
	get_tree().create_timer(4.0).timeout.connect(exit_to_sandbox)


func _clear_arena() -> void:
	for child in fighters.get_children():
		child.queue_free()
	for child in corpses.get_children():
		child.queue_free()
	_queue.clear()
	for counter in get_tree().get_nodes_in_group("shop"):
		counter.call("clear_items")


func _show_message(text: String, seconds: float) -> void:
	_message = text
	_message_time = seconds


func _update_board() -> void:
	var status := ""
	match state:
		"idle":
			status = "Stand on the survival pad in the sandbox to play."
		"prep":
			status = "Shop, then press START LEVEL." if level == 0 else "Next: level %d. Press START LEVEL." % (level + 1)
		"countdown":
			status = "Level %d starts in %d..." % [level, ceili(_countdown)]
		"fighting":
			status = "Enemies left: %d" % (_queue.size() + _enemies_alive())
		"dead":
			status = "YOU DIED"
	if _message_time > 0.0:
		status = _message
	board.text = "SURVIVAL\nLevel %d   $%d   Kills %d\n%s" % [level, money, kills, status]
	if active and player:
		var left := _queue.size() + _enemies_alive() if state == "fighting" else 0
		var protected_text := "\nSPAWN PROTECTION" if is_player_protected() else ""
		player.set_status("HP %d   $%d\nLevel %d   Enemies %d%s" % [ceili(player.health), money, level, left, protected_text])
