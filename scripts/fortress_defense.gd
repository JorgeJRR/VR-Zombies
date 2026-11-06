class_name FortressDefense
extends Node3D
## Fortress defense: hold the gate against waves of zombies.
##
## You stand on the wall-walk above the gate with a mounted machine gun and can see the whole
## field. Zombies come from the glowing beacons at the far end (the active ones light up and
## say INCOMING) and walk to the gate. If the gate breaks, the fortress is lost.
## - Aim: point with either hand in VR (pull its trigger to fire), or the mouse on PC.
##   A laser and a dot show where the gun is pointing.
## - The console next to you: START WAVE, the four upgrades, RELOAD, RESTART and EXIT.
##   Poke a button in VR, or look at it and press E on PC.
## - PC keys still work too: Enter starts a wave, R reloads, 1-4 buy, Escape leaves.

signal mode_exited

const ZOMBIE_SCRIPT := preload("res://scripts/fortress_zombie.gd")
const MAX_HELPERS := 3
## Where the fortress is built (away from the sandbox and the other modes).
const WORLD_POSITION := Vector3(1500.0, 0.0, -1500.0)
const MAX_WAVE_SIZE := 60
## Seconds between waves before the next one starts on its own.
const BREAK_TIME := 25.0
## Height of the wall-walk, and where the gate wall stands (the field is towards -Z).
const RAMPART_Y := 2.6
const GATE_Z := -7.0
const WALL_HEIGHT := 3.6
const SPAWN_POINTS := [Vector3(0.0, 0.0, -62.0), Vector3(-24.0, 0.0, -56.0), Vector3(24.0, 0.0, -56.0)]

var player: XRPlayer
var active := false
var wave := 0
var money := 0
var fortress_health := 500.0
var fortress_max_health := 500.0
var kills := 0
var damage_level := 0
var rate_level := 0
var ammo_level := 0
var ammo := 120
var reserve_ammo := 480

var _saved_spawn := Transform3D.IDENTITY
var _wave_state := "ready"
var _spawn_queue := 0
var _spawn_clock := 0.0
var _wave_clock := 0.0
var _fire_clock := 0.0
var _reload_clock := 0.0
var _reload_duration := 2.6
var _break_clock := 0.0
var _ui_clock := 0.0
var _banner := ""
var _banner_clock := 0.0
var _turret: Node3D
var _barrel: Node3D
var _muzzle: Node3D
var _flash: OmniLight3D
var _board: Label3D
var _gate_material: StandardMaterial3D
var _aim: TurretAim
var _beacons: Array[Dictionary] = []
var _helpers: Array[Dictionary] = []
var _zombies: Array[Node3D] = []
var _effects: Array[Dictionary] = []
var _last_reload_button := false
var _last_menu_button := false


func _ready() -> void:
	add_to_group("fortress_defense")
	visible = false


func enter_from_pad() -> void:
	var found := get_tree().get_first_node_in_group("player") as XRPlayer
	if found:
		attach(found)


func attach(who: XRPlayer) -> void:
	if active or who == null:
		return
	player = who
	if not is_inside_tree():
		var scene := who.get_tree().current_scene
		if scene == null:
			push_error("FortressDefense.attach() needs a current scene.")
			return
		scene.add_child(self)
	active = true
	visible = true
	_saved_spawn = player.get_spawn()
	global_transform = Transform3D(Basis.IDENTITY, WORLD_POSITION)
	_build_arena()
	var start := global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, RAMPART_Y, -4.3))
	player.set_spawn(start)
	player.teleport(start)
	_reset_game()


func _reset_game() -> void:
	_clear_enemies()
	money = 100
	fortress_max_health = 400.0
	fortress_health = fortress_max_health
	damage_level = 0
	rate_level = 0
	ammo_level = 0
	ammo = _belt_capacity()
	reserve_ammo = 300
	wave = 0
	kills = 0
	_reload_clock = 0.0
	_wave_state = "ready"
	if is_instance_valid(player):
		player.full_heal()
	_update_gate_visual()
	_update_beacons()
	_show_banner("Press START WAVE on the console when you're ready.", 6.0)
	_update_board()


func _exit_tree() -> void:
	active = false


func exit_mode() -> void:
	if not active:
		return
	active = false
	if is_instance_valid(player):
		player.set_spawn(_saved_spawn)
		player.full_heal()
		# Back to the sandbox spawn (not the FORTRESS pad, which would start the mode again).
		player.teleport(_saved_spawn)
		player.set_status("")
	player = null
	for child in get_children():
		child.queue_free()
	_helpers.clear()
	_zombies.clear()
	_beacons.clear()
	_effects.clear()
	_board = null
	_turret = null
	_barrel = null
	_muzzle = null
	_aim = null
	_gate_material = null
	visible = false
	emit_signal("mode_exited")


func cleanup() -> void:
	exit_mode()


func is_player_protected() -> bool:
	return false


## Where zombies walk to (just in front of the gate).
func gate_target() -> Vector3:
	return to_global(Vector3(0.0, 0.0, GATE_Z - 0.9))


func start_next_wave() -> bool:
	if not active:
		return false
	if _wave_state == "lost":
		_show_banner("The fortress is lost. Press RESTART.", 3.0)
		return false
	if _wave_state != "ready":
		return false
	wave += 1
	_spawn_queue = mini(8 + (wave - 1) * 4, MAX_WAVE_SIZE)
	_wave_clock = 4.0
	_spawn_clock = 0.0
	_wave_state = "countdown"
	_update_beacons()
	_show_banner("Wave %d incoming! Watch the red beacons." % wave, 4.0)
	_update_board()
	return true


func purchase_damage() -> bool:
	var cost := _cost_damage()
	if not _can_buy(cost):
		return false
	money -= cost
	damage_level += 1
	_show_banner("Machine-gun damage upgraded.", 2.5)
	_update_board()
	return true


func purchase_fire_rate() -> bool:
	var cost := _cost_rate()
	if not _can_buy(cost):
		return false
	money -= cost
	rate_level += 1
	_show_banner("Machine-gun fire rate upgraded.", 2.5)
	_update_board()
	return true


func purchase_ammo() -> bool:
	var cost := _cost_ammo()
	if not _can_buy(cost):
		return false
	money -= cost
	ammo_level += 1
	ammo += 40
	reserve_ammo += 90
	_show_banner("Belt capacity upgraded and ammunition supplied.", 3.0)
	_update_board()
	return true


func purchase_helper() -> bool:
	if _helpers.size() >= MAX_HELPERS:
		_show_banner("Maximum of %d rifle shooters reached." % MAX_HELPERS, 2.5)
		return false
	var cost := _cost_helper()
	if not _can_buy(cost):
		return false
	money -= cost
	var helper := _make_helper(_helpers.size())
	_helpers.append({"node": helper, "cooldown": 0.2})
	_show_banner("Rifle shooter hired. They cover the field from the wall.", 3.0)
	_update_board()
	return true


func buy_upgrade(upgrade: String) -> bool:
	match upgrade.to_lower():
		"damage":
			return purchase_damage()
		"rate", "fire_rate":
			return purchase_fire_rate()
		"ammo", "capacity":
			return purchase_ammo()
		"helper", "rifle_shooter":
			return purchase_helper()
	return false


func _can_buy(cost: int) -> bool:
	if not active:
		return false
	if money < cost:
		_show_banner("Not enough money (need $%d)." % cost, 2.0)
		Sfx.play_at(_turret, Sfx.dry_click(), -4.0)
		return false
	Sfx.play_at(_turret, Sfx.ding(), -8.0)
	return true


func _process(delta: float) -> void:
	if not active or not is_instance_valid(_turret):
		return
	if not player.desktop_mode:
		var menu_button := player.left_hand.is_button_pressed("menu_button")
		if menu_button and not _last_menu_button:
			exit_mode()
			return
		_last_menu_button = menu_button
		var reload_button := player.right_hand.is_button_pressed("by_button") or player.left_hand.is_button_pressed("by_button")
		if reload_button and not _last_reload_button:
			reload_weapon()
		_last_reload_button = reload_button
	_update_aim()
	_fire_clock -= delta
	if _aim.fire_held(player) and _wave_state != "lost":
		if _fire_clock <= 0.0 and _reload_clock <= 0.0:
			_fire_machine_gun()
	if _reload_clock > 0.0:
		_reload_clock -= delta
		if _reload_clock <= 0.0:
			_finish_reload()
	_flash.light_energy = move_toward(_flash.light_energy, 0.0, delta * 50.0)
	_update_effects(delta)
	_banner_clock -= delta
	_ui_clock -= delta
	if _ui_clock <= 0.0:
		_ui_clock = 0.2
		_update_board()
		_update_beacons()


func _physics_process(delta: float) -> void:
	if not active:
		return
	if _wave_state == "countdown":
		_wave_clock -= delta
		if _wave_clock <= 0.0:
			_wave_state = "fighting"
			_spawn_clock = 0.0
	elif _wave_state == "fighting":
		_spawn_clock -= delta
		if _spawn_queue > 0 and _spawn_clock <= 0.0 and _zombies.size() < _max_alive():
			_spawn_zombie()
			_spawn_queue -= 1
			_spawn_clock = maxf(0.25, 1.1 - wave * 0.07)
		if _spawn_queue == 0 and _zombies.is_empty():
			_wave_cleared()
	elif _wave_state == "ready" and wave > 0:
		# The next wave comes whether you're ready or not.
		_break_clock -= delta
		if _break_clock <= 0.0:
			start_next_wave()
	_update_helpers(delta)


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	var key := event as InputEventKey
	if key and key.pressed and not key.echo:
		match key.physical_keycode:
			KEY_ESCAPE:
				exit_mode()
			KEY_ENTER, KEY_KP_ENTER:
				start_next_wave()
			KEY_R:
				reload_weapon()
			KEY_1:
				purchase_damage()
			KEY_2:
				purchase_fire_rate()
			KEY_3:
				purchase_ammo()
			KEY_4:
				purchase_helper()


func reload_weapon() -> bool:
	if not active or _reload_clock > 0.0 or ammo >= _belt_capacity() or reserve_ammo <= 0:
		return false
	_reload_clock = _reload_duration
	_show_banner("Reloading...", _reload_duration)
	Sfx.play_at(_turret, Sfx.mag_out(), -2.0)
	return true


func _finish_reload() -> void:
	var loaded := mini(_belt_capacity() - ammo, reserve_ammo)
	ammo += loaded
	reserve_ammo -= loaded
	Sfx.play_at(_turret, Sfx.mag_in(), -2.0)
	_show_banner("Reloaded.", 1.2)


# --- Aiming and shooting ---

func _update_aim() -> void:
	var ray := _aim.aim_ray(player)
	var origin: Vector3 = ray[0]
	var direction: Vector3 = (ray[1] as Vector3).normalized()
	var target := _aim_point(origin, direction)
	var local := global_basis.inverse() * (target - _turret.global_position)
	var yaw := clampf(atan2(-local.x, -local.z), deg_to_rad(-80.0), deg_to_rad(80.0))
	var pitch := clampf(atan2(local.y, Vector2(local.x, local.z).length()), deg_to_rad(-40.0), deg_to_rad(25.0))
	_turret.rotation = Vector3(0.0, yaw, 0.0)
	_barrel.rotation = Vector3(pitch, 0.0, 0.0)
	# The dot shows where the barrel really points (it can't turn past its limits).
	var muzzle := _muzzle.global_position
	_aim.show_aim(muzzle, _aim_point(muzzle, -_barrel.global_basis.z), player.camera.global_position)


## What a ray hits: a zombie, or the ground of the field.
func _aim_point(origin: Vector3, direction: Vector3) -> Vector3:
	var hit := _find_zombie_hit(origin, direction, 140.0)
	if not hit.is_empty():
		return hit["point"]
	var ground_y := global_position.y
	if direction.y < -0.001:
		var t := (ground_y - origin.y) / direction.y
		if t < 140.0:
			return origin + direction * t
	return origin + direction * 140.0


func _fire_machine_gun() -> void:
	if ammo <= 0:
		if reserve_ammo > 0:
			reload_weapon()
		else:
			_show_banner("Out of ammunition! Buy AMMO.", 2.0)
			Sfx.play_at(_turret, Sfx.dry_click(), -2.0)
		_fire_clock = 0.35
		return
	ammo -= 1
	_fire_clock = maxf(0.06, 0.15 - rate_level * 0.015)
	var direction := -_barrel.global_basis.z
	var spread := deg_to_rad(maxf(0.3, 1.2 - damage_level * 0.1))
	direction = direction.rotated(Vector3.UP, randf_range(-spread, spread))
	direction = direction.rotated(_barrel.global_basis.x, randf_range(-spread, spread)).normalized()
	var origin := _muzzle.global_position
	var hit := _find_zombie_hit(origin, direction, 140.0)
	var end: Vector3 = hit["point"] if not hit.is_empty() else _aim_point(origin, direction)
	_spawn_tracer(origin, end, Color(1.0, 0.75, 0.25))
	if not hit.is_empty():
		var zombie := hit["zombie"] as Node3D
		var damage := 30.0 + damage_level * 14.0
		var headshot := bool(hit["headshot"])
		_puff(end, Color(0.55, 0.05, 0.03), 0.18)
		if randf() < 0.4:
			Sfx.play_at(zombie, Sfx.impact_flesh(), -6.0, 0.1)
		zombie.call("take_damage", damage, headshot)
	else:
		_puff(end, Color(0.45, 0.38, 0.28), 0.25)
	Sfx.play_at(_muzzle, Sfx.gunshot("rifle"), -6.0, 0.06)
	_flash.light_energy = 5.0
	var hand := _aim.aiming_hand(player)
	if hand:
		hand.pulse(0.3, 0.035)


func _find_zombie_hit(origin: Vector3, direction: Vector3, max_distance: float) -> Dictionary:
	var nearest := max_distance
	var result := {}
	for zombie in _zombies:
		if not is_instance_valid(zombie) or bool(zombie.get("is_dead")):
			continue
		var size := float(zombie.get("body_scale"))
		var body_center := zombie.global_position + Vector3.UP * 0.95 * size
		var along := (body_center - origin).dot(direction)
		if along <= 0.0 or along >= nearest:
			continue
		var closest := origin + direction * along
		if closest.distance_to(body_center) <= 0.55 * size:
			nearest = along
			var head_center := zombie.global_position + Vector3.UP * 1.66 * size
			result = {"zombie": zombie, "point": closest, "headshot": closest.distance_to(head_center) <= 0.2 * size}
	return result


# --- Waves ---

## How many of the spawn beacons zombies use this wave (more as the waves go on).
func _active_spawns() -> int:
	return clampi(1 + (wave - 1) / 2, 1, SPAWN_POINTS.size())


func _spawn_zombie() -> void:
	var zombie := ZOMBIE_SCRIPT.new() as Node3D
	zombie.set("mode", self)
	# Health grows every wave and a little faster than linearly.
	var health := (85.0 + wave * 18.0) * pow(1.08, wave)
	var speed := minf(2.3 + wave * 0.12, 4.5)
	var gate_damage := 12.0 + wave * 2.0
	var reward := 12 + wave
	var tint := Color(0.36, 0.56, 0.3) if randf() < 0.5 else Color(0.52, 0.38, 0.3)
	var size := 1.0
	var roll := randf()
	if wave >= 3 and roll < minf(0.08 + wave * 0.015, 0.25):
		# Brute: slow, huge, soaks up bullets and smashes the gate.
		health *= 3.5
		speed *= 0.6
		gate_damage *= 3.0
		reward *= 4
		tint = Color(0.45, 0.2, 0.2)
		size = 1.4
	elif wave >= 2 and roll > 1.0 - minf(0.2 + wave * 0.02, 0.4):
		# Runner: fast and fragile.
		health *= 0.5
		speed *= 1.9
		reward += 4
		tint = Color(0.65, 0.62, 0.35)
		size = 0.9
	zombie.set("health", health)
	zombie.set("move_speed", speed)
	zombie.set("gate_damage", gate_damage)
	zombie.set("reward", reward)
	zombie.set("tint", tint)
	zombie.set("body_scale", size)
	add_child(zombie)
	var spawn: Vector3 = SPAWN_POINTS[randi_range(0, _active_spawns() - 1)]
	zombie.global_position = to_global(spawn + Vector3(randf_range(-3.0, 3.0), 0.1, randf_range(-2.0, 2.0)))
	_zombies.append(zombie)


func zombie_reached_gate(zombie: Node3D) -> void:
	if not active or _wave_state == "lost":
		return
	fortress_health = maxf(0.0, fortress_health - float(zombie.get("gate_damage")))
	Sfx.play_at(zombie, Sfx.thud(), -2.0, 0.1)
	if _banner_clock <= 0.0:
		_show_banner("The gate is under attack!", 1.0)
	_update_gate_visual()
	if fortress_health <= 0.0:
		_lose_fortress()
	_update_board()


func zombie_killed(zombie: Node3D, headshot: bool) -> void:
	if not _zombies.has(zombie):
		return
	_zombies.erase(zombie)
	kills += 1
	var reward := int(zombie.get("reward")) + (6 if headshot else 0)
	money += reward
	_show_banner(("+$%d HEADSHOT" if headshot else "+$%d") % reward, 1.3)
	_update_board()


func zombie_escaped(zombie: Node3D) -> void:
	_zombies.erase(zombie)


func _update_helpers(delta: float) -> void:
	for helper_data in _helpers:
		var helper := helper_data["node"] as Node3D
		if not is_instance_valid(helper):
			continue
		helper_data["cooldown"] = float(helper_data["cooldown"]) - delta
		if float(helper_data["cooldown"]) > 0.0:
			continue
		var target := _nearest_zombie(helper.global_position, 70.0)
		if target == null:
			continue
		helper_data["cooldown"] = maxf(0.8, 1.4 - wave * 0.02)
		helper.look_at(Vector3(target.global_position.x, helper.global_position.y, target.global_position.z), Vector3.UP)
		var muzzle_pos := helper.global_position + Vector3(0.0, 1.35, 0.0) - helper.global_basis.z * 0.7
		var target_pos := target.global_position + Vector3.UP * 0.95
		_spawn_tracer(muzzle_pos, target_pos, Color(0.45, 0.8, 1.0))
		Sfx.play_at(helper, Sfx.gunshot("rifle"), -12.0, 0.08)
		if randf() < 0.6:
			target.call("take_damage", 12.0 + wave * 1.0, false)


func _nearest_zombie(from: Vector3, max_distance: float) -> Node3D:
	var best: Node3D
	var best_distance := max_distance
	for zombie in _zombies:
		if not is_instance_valid(zombie) or bool(zombie.get("is_dead")):
			continue
		var distance := from.distance_to(zombie.global_position + Vector3.UP)
		if distance < best_distance:
			best = zombie
			best_distance = distance
	return best


func _wave_cleared() -> void:
	_wave_state = "ready"
	var reward := 50 + wave * 20
	money += reward
	fortress_health = minf(fortress_max_health, fortress_health + 25.0)
	_break_clock = BREAK_TIME
	# A small ammo resupply between waves; buy AMMO for more.
	reserve_ammo += 80 + wave * 10
	if is_instance_valid(player):
		player.heal(25.0)
	Sfx.play_at(_turret, Sfx.ding(), 0.0)
	_show_banner("Wave %d cleared! +$%d and ammo. Next wave in %d s." % [wave, reward, int(BREAK_TIME)], 5.0)
	_update_gate_visual()
	_update_beacons()
	_update_board()


func _lose_fortress() -> void:
	_wave_state = "lost"
	_spawn_queue = 0
	_clear_enemies()
	Sfx.play_at(_turret, Sfx.explosion(), -4.0)
	_show_banner("THE GATE HAS FALLEN", 999.0)
	_update_beacons()
	_update_board()


func _max_alive() -> int:
	return mini(6 + wave * 2, 28)


func _cost_damage() -> int:
	return 120 + damage_level * 150


func _cost_rate() -> int:
	return 150 + rate_level * 175


func _cost_ammo() -> int:
	return 90 + ammo_level * 80


func _cost_helper() -> int:
	return 300 + _helpers.size() * 250


func _belt_capacity() -> int:
	return 100 + ammo_level * 40


func _show_banner(text: String, seconds: float) -> void:
	_banner = text
	_banner_clock = seconds


## Lights up the spawn beacons zombies will come from this wave.
func _update_beacons() -> void:
	var incoming := _wave_state == "countdown" or _wave_state == "fighting"
	var count := _active_spawns() if wave > 0 else 1
	var blink := fmod(Time.get_ticks_msec() / 1000.0, 0.8) < 0.5
	for i in _beacons.size():
		var beacon := _beacons[i]
		var used := i < count
		var material := beacon["material"] as StandardMaterial3D
		material.emission_energy_multiplier = (4.0 if blink else 2.0) if incoming and used else (0.8 if used else 0.15)
		(beacon["light"] as OmniLight3D).light_energy = 3.0 if incoming and used else 0.0
		(beacon["label"] as Label3D).visible = used and _wave_state != "lost"
		(beacon["label"] as Label3D).text = "INCOMING\nv" if incoming else "ZOMBIES\nCOME FROM HERE"


func _update_board() -> void:
	if not is_instance_valid(_board):
		return
	var living := 0
	for zombie in _zombies:
		if is_instance_valid(zombie) and not bool(zombie.get("is_dead")):
			living += 1
	var phase := ""
	match _wave_state:
		"ready":
			phase = "READY - press START WAVE" if wave == 0 else "NEXT WAVE IN %d - or press START WAVE" % ceili(_break_clock)
		"countdown":
			phase = "WAVE %d STARTS IN %d" % [wave, ceili(_wave_clock)]
		"fighting":
			phase = "ZOMBIES LEFT: %d" % (living + _spawn_queue)
		"lost":
			phase = "FORTRESS LOST - press RESTART"
	var text := _banner if _banner_clock > 0.0 else phase
	_board.text = "WAVE %d     $%d     KILLS %d\nGATE %d / %d\nAMMO %d / %d%s\n%s\n\nDAMAGE $%d   FIRE RATE $%d\nAMMO $%d   SHOOTER $%d%s" % [
		wave, money, kills, ceili(fortress_health), ceili(fortress_max_health),
		ammo, reserve_ammo, "  RELOADING" if _reload_clock > 0.0 else "", text,
		_cost_damage(), _cost_rate(), _cost_ammo(), _cost_helper(), " (%d/%d)" % [_helpers.size(), MAX_HELPERS]]
	if player:
		player.set_status("FORTRESS  %d/%d\nWAVE %d   $%d\nAMMO %d/%d" % [
			ceili(fortress_health), ceili(fortress_max_health), wave, money, ammo, reserve_ammo])


# --- Building the fortress ---

func _build_arena() -> void:
	var grass := _material(Color(0.26, 0.34, 0.2), 0.0, 0.95)
	var dirt := _material(Color(0.36, 0.28, 0.2), 0.0, 0.95)
	var stone := _material(Color(0.42, 0.4, 0.36), 0.0, 0.85)
	var stone_dark := _material(Color(0.33, 0.31, 0.28), 0.0, 0.85)
	var wood := _material(Color(0.36, 0.24, 0.14), 0.0, 0.8)
	# The field the zombies cross, and the courtyard behind the wall.
	_add_box("Field", Vector3(110.0, 0.3, 120.0), Vector3(0.0, -0.15, -40.0), grass, true)
	for spawn: Vector3 in SPAWN_POINTS:
		var path := spawn - Vector3(0.0, 0.0, GATE_Z - 1.0)
		var length := path.length()
		var strip := _add_box("Path", Vector3(3.0, 0.02, length), Vector3.ZERO, dirt, false)
		strip.position = (spawn + Vector3(0.0, 0.0, GATE_Z - 1.0)) * 0.5 + Vector3(0.0, 0.01, 0.0)
		strip.rotation.y = atan2(path.x, path.z)
	# Distance posts along the middle path.
	for distance in [10, 20, 30, 40, 50]:
		var z := GATE_Z - float(distance)
		_add_box("Post", Vector3(0.15, 0.8, 0.15), Vector3(2.4, 0.4, z), wood, false)
		var label := Label3D.new()
		label.text = "%d m" % distance
		label.pixel_size = 0.012
		label.font_size = 48
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position = Vector3(2.4, 1.3, z)
		label.modulate = Color(0.95, 0.9, 0.7)
		add_child(label)
	# Gate wall with a wooden gate in the middle, and side walls around the courtyard.
	_add_box("Gate Wall Left", Vector3(13.0, WALL_HEIGHT, 0.8), Vector3(-8.5, WALL_HEIGHT * 0.5, GATE_Z), stone, true)
	_add_box("Gate Wall Right", Vector3(13.0, WALL_HEIGHT, 0.8), Vector3(8.5, WALL_HEIGHT * 0.5, GATE_Z), stone, true)
	_add_box("Above Gate", Vector3(4.0, WALL_HEIGHT - 2.8, 0.8), Vector3(0.0, 2.8 + (WALL_HEIGHT - 2.8) * 0.5, GATE_Z), stone, true)
	_add_box("Gate", Vector3(4.0, 2.8, 0.4), Vector3(0.0, 1.4, GATE_Z), wood, true)
	for x in [-1.0, 0.0, 1.0]:
		_add_box("Gate Plank", Vector3(0.08, 2.7, 0.45), Vector3(x, 1.4, GATE_Z), stone_dark, false)
	_gate_material = StandardMaterial3D.new()
	_gate_material.albedo_color = Color(0.1, 0.72, 0.28)
	_gate_material.emission_enabled = true
	_gate_material.emission = Color(0.05, 0.4, 0.1)
	var gate_bar := _add_box("Gate Health", Vector3(3.8, 0.18, 0.1), Vector3(0.0, 3.0, GATE_Z - 0.45), null, false)
	gate_bar.material_override = _gate_material
	# Battlements along the top of the wall.
	for i in 16:
		var x := -14.0 + i * 1.87
		if absf(x) < 0.9:
			continue
		_add_box("Merlon", Vector3(0.9, 0.35, 0.8), Vector3(x, WALL_HEIGHT + 0.17, GATE_Z), stone_dark, true)
	for side in [-1.0, 1.0]:
		_add_box("Side Wall", Vector3(0.8, WALL_HEIGHT, 20.0), Vector3(side * 15.4, WALL_HEIGHT * 0.5, GATE_Z + 10.0), stone, true)
	_add_box("Back Wall", Vector3(31.6, WALL_HEIGHT, 0.8), Vector3(0.0, WALL_HEIGHT * 0.5, GATE_Z + 20.0), stone, true)
	# The wall-walk you stand on, with posts under it and stairs down at the end.
	_add_box("Wall Walk", Vector3(29.0, 0.3, 2.8), Vector3(0.0, RAMPART_Y - 0.15, GATE_Z + 1.8), stone_dark, true)
	_add_box("Walk Rail", Vector3(29.0, 0.08, 0.08), Vector3(0.0, RAMPART_Y + 1.0, GATE_Z + 3.15), wood, false)
	for x in [-13.0, -6.5, 0.0, 6.5, 13.0]:
		_add_box("Walk Post", Vector3(0.3, RAMPART_Y, 0.3), Vector3(x, RAMPART_Y * 0.5, GATE_Z + 3.0), wood, false)
		_add_box("Rail Post", Vector3(0.08, 1.0, 0.08), Vector3(x, RAMPART_Y + 0.5, GATE_Z + 3.15), wood, false)
	var step_height := RAMPART_Y / 8.0
	for step in 8:
		var y := RAMPART_Y - step_height * (step + 1)
		_add_box("Stair", Vector3(1.6, step_height, 0.45), Vector3(13.2, y + step_height * 0.5, GATE_Z + 3.4 + step * 0.45), stone_dark, true)
	_build_beacons()
	_build_turret()
	_build_console()
	_aim = TurretAim.new()
	_aim.name = "Aim"
	add_child(_aim)


func _build_beacons() -> void:
	_beacons.clear()
	for spawn: Vector3 in SPAWN_POINTS:
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.9, 0.1, 0.05)
		material.emission_enabled = true
		material.emission = Color(1.0, 0.15, 0.05)
		material.emission_energy_multiplier = 0.8
		var pillar := _add_box("Beacon", Vector3(0.6, 5.0, 0.6), spawn + Vector3(0.0, 2.5, -3.0), null, false)
		pillar.material_override = material
		var base := _add_box("Beacon Base", Vector3(6.0, 0.1, 6.0), spawn + Vector3(0.0, 0.05, 0.0), null, false)
		base.material_override = material
		var light := OmniLight3D.new()
		light.position = spawn + Vector3(0.0, 3.0, -2.0)
		light.light_color = Color(1.0, 0.2, 0.1)
		light.omni_range = 14.0
		light.light_energy = 0.0
		add_child(light)
		var label := Label3D.new()
		label.text = "ZOMBIES\nCOME FROM HERE"
		label.pixel_size = 0.05
		label.font_size = 48
		label.outline_size = 12
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.modulate = Color(1.0, 0.35, 0.25)
		label.position = spawn + Vector3(0.0, 9.5, -3.0)
		add_child(label)
		_beacons.append({"material": material, "light": light, "label": label})


func _build_turret() -> void:
	var metal := _material(Color(0.18, 0.2, 0.22), 0.65, 0.45)
	var pivot := Vector3(0.0, WALL_HEIGHT + 0.2, GATE_Z + 0.55)
	_add_box("Gun Post", Vector3(0.18, pivot.y - RAMPART_Y, 0.18), Vector3(0.0, (pivot.y + RAMPART_Y) * 0.5, pivot.z), metal, false)
	_turret = Node3D.new()
	_turret.name = "MountedMachineGun"
	_turret.position = pivot
	add_child(_turret)
	_barrel = Node3D.new()
	_turret.add_child(_barrel)
	var body := MeshInstance3D.new()
	var receiver := BoxMesh.new()
	receiver.size = Vector3(0.15, 0.16, 0.45)
	body.mesh = receiver
	body.position.z = 0.1
	body.material_override = _material(Color(0.13, 0.15, 0.17), 0.8, 0.35)
	_barrel.add_child(body)
	for x in [-0.13, 0.13]:
		var grip := MeshInstance3D.new()
		var grip_mesh := BoxMesh.new()
		grip_mesh.size = Vector3(0.03, 0.12, 0.03)
		grip.mesh = grip_mesh
		grip.position = Vector3(x * 0.8, -0.03, 0.34)
		grip.material_override = metal
		_barrel.add_child(grip)
	var barrel_mesh := CylinderMesh.new()
	barrel_mesh.top_radius = 0.04
	barrel_mesh.bottom_radius = 0.06
	barrel_mesh.height = 1.1
	var barrel_model := MeshInstance3D.new()
	barrel_model.mesh = barrel_mesh
	barrel_model.rotation.x = PI / 2.0
	barrel_model.position.z = -0.7
	barrel_model.material_override = _material(Color(0.08, 0.09, 0.1), 0.9, 0.3)
	_barrel.add_child(barrel_model)
	_muzzle = Node3D.new()
	_muzzle.position = Vector3(0.0, 0.0, -1.3)
	_barrel.add_child(_muzzle)
	_flash = OmniLight3D.new()
	_flash.light_color = Color(1.0, 0.7, 0.3)
	_flash.omni_range = 7.0
	_flash.light_energy = 0.0
	_muzzle.add_child(_flash)


## The shop console on the wall-walk, to your right, with a status board above it.
func _build_console() -> void:
	var at := Vector3(1.25, RAMPART_Y, GATE_Z + 2.7)
	# The desk top faces the gunner (towards -X) and tilts up.
	var face := Basis.looking_at(-Vector3(-0.87, 0.5, 0.0), Vector3.UP)
	_add_box("Console Stand", Vector3(0.35, 0.95, 0.9), at + Vector3(0.1, 0.47, 0.0), _material(Color(0.2, 0.22, 0.24), 0.4, 0.5), true)
	var top_center := at + Vector3(0.0, 1.05, 0.0)
	var desk := _add_box("Console Top", Vector3(0.8, 0.03, 0.4), Vector3.ZERO, _material(Color(0.1, 0.11, 0.12), 0.3, 0.5), false)
	desk.global_transform = Transform3D(face * Basis(Vector3.RIGHT, -PI * 0.5), to_global(top_center - face.z * 0.016))
	var buttons := [
		["START\nWAVE", Vector2(-0.24, 0.1), Color(0.12, 0.35, 0.16), Color(0.3, 1.0, 0.4), start_next_wave],
		["RELOAD", Vector2(-0.24, -0.1), Color(0.2, 0.22, 0.26), Color(0.5, 0.8, 1.0), reload_weapon],
		["DAMAGE", Vector2(-0.06, 0.1), Color(0.2, 0.22, 0.26), Color(1.0, 0.8, 0.3), purchase_damage],
		["FIRE\nRATE", Vector2(-0.06, -0.1), Color(0.2, 0.22, 0.26), Color(1.0, 0.8, 0.3), purchase_fire_rate],
		["AMMO", Vector2(0.12, 0.1), Color(0.2, 0.22, 0.26), Color(1.0, 0.8, 0.3), purchase_ammo],
		["SHOOTER", Vector2(0.12, -0.1), Color(0.2, 0.22, 0.26), Color(1.0, 0.8, 0.3), purchase_helper],
		["RESTART", Vector2(0.3, 0.1), Color(0.3, 0.25, 0.12), Color(1.0, 0.7, 0.2), _reset_game],
		["EXIT", Vector2(0.3, -0.1), Color(0.3, 0.14, 0.12), Color(1.0, 0.3, 0.2), exit_mode],
	]
	for entry: Array in buttons:
		var offset: Vector2 = entry[1]
		var where := top_center + face.x * offset.x + face.y * offset.y
		var button := CarButton.make(self, String(entry[0]), where, face, 0.15, entry[2], entry[3], 0.00045)
		var action: Callable = entry[4]
		button.pressed.connect(func() -> void: action.call_deferred())
	_board = Label3D.new()
	_board.name = "FortressStatusBoard"
	_board.position = at + Vector3(0.25, 2.05, 0.0)
	_board.rotation.y = deg_to_rad(-90.0)
	_board.font_size = 32
	_board.pixel_size = 0.0022
	_board.modulate = Color(0.86, 0.95, 0.84)
	_board.outline_size = 8
	add_child(_board)
	_add_box("Board Back", Vector3(0.05, 0.95, 1.65), at + Vector3(0.3, 2.05, 0.0), _material(Color(0.08, 0.09, 0.1), 0.2, 0.5), false)


func _add_box(label: String, size: Vector3, at: Vector3, material: Material, solid: bool) -> MeshInstance3D:
	var box := MeshInstance3D.new()
	box.name = label
	var mesh := BoxMesh.new()
	mesh.size = size
	box.mesh = mesh
	box.material_override = material
	box.position = at
	add_child(box)
	if solid:
		var body := StaticBody3D.new()
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		collision.shape = shape
		body.position = at
		body.add_child(collision)
		add_child(body)
	return box


func _material(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	return material


func _make_helper(index: int) -> Node3D:
	var helper := Node3D.new()
	helper.name = "RifleShooter%d" % (index + 1)
	var spots := [Vector3(-3.5, RAMPART_Y, GATE_Z + 1.3), Vector3(4.5, RAMPART_Y, GATE_Z + 1.3), Vector3(-8.0, RAMPART_Y, GATE_Z + 1.3)]
	helper.position = spots[index % spots.size()]
	add_child(helper)
	var body := MeshInstance3D.new()
	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = 0.27
	body_mesh.height = 1.55
	body.mesh = body_mesh
	body.position.y = 0.8
	body.material_override = _material(Color(0.22, 0.36, 0.58), 0.1, 0.8)
	helper.add_child(body)
	var rifle := MeshInstance3D.new()
	var rifle_mesh := BoxMesh.new()
	rifle_mesh.size = Vector3(0.08, 0.1, 0.9)
	rifle.mesh = rifle_mesh
	rifle.position = Vector3(0.15, 1.3, -0.4)
	rifle.material_override = _material(Color(0.12, 0.13, 0.14), 0.5, 0.4)
	helper.add_child(rifle)
	return helper


# --- Effects ---

func _spawn_tracer(from: Vector3, to: Vector3, color: Color) -> void:
	var distance := from.distance_to(to)
	if distance < 0.05:
		return
	var tracer := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.025, 0.025, 1.0)
	tracer.mesh = mesh
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	tracer.material_override = material
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(tracer)
	tracer.global_transform = Transform3D(Basis.looking_at(to - from, Vector3.UP).scaled_local(Vector3(1.0, 1.0, distance)), (from + to) * 0.5)
	_effects.append({"node": tracer, "time": 0.06})


## A small puff where a bullet lands (dark red on zombies, dust on the ground).
func _puff(at: Vector3, color: Color, size: float) -> void:
	var puff := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = size
	mesh.height = size * 2.0
	mesh.radial_segments = 8
	mesh.rings = 4
	puff.mesh = mesh
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	puff.material_override = material
	puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(puff)
	puff.global_position = at
	_effects.append({"node": puff, "time": 0.12})


func _update_effects(delta: float) -> void:
	var i := _effects.size() - 1
	while i >= 0:
		var effect := _effects[i]
		effect["time"] = float(effect["time"]) - delta
		if float(effect["time"]) <= 0.0:
			if is_instance_valid(effect["node"]):
				(effect["node"] as Node3D).queue_free()
			_effects.remove_at(i)
		i -= 1


func _update_gate_visual() -> void:
	if not is_instance_valid(_gate_material):
		return
	var health_fraction := clampf(fortress_health / maxf(fortress_max_health, 1.0), 0.0, 1.0)
	_gate_material.albedo_color = Color(1.0 - health_fraction, health_fraction, 0.12)
	_gate_material.emission = Color(0.5 * (1.0 - health_fraction), 0.4 * health_fraction, 0.05)


func _clear_enemies() -> void:
	for zombie in _zombies:
		if is_instance_valid(zombie):
			zombie.queue_free()
	_zombies.clear()
	for data in _helpers:
		var helper := data["node"] as Node3D
		if is_instance_valid(helper):
			helper.queue_free()
	_helpers.clear()
