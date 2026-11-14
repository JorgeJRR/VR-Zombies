extends SceneTree
## Headless check of the Tiger tank crew mode. Run:
## godot --headless --path . --script res://tools/tank_smoke_test.gd
## Loads, fires and reloads a few times at the nearest enemy and prints what each hit did.

var _frame := 0
var _tank: TankCrew
var _target: EnemyTank


func _initialize() -> void:
	change_scene_to_file("res://scenes/main.tscn")


func _physics_process(_delta: float) -> bool:
	_frame += 1
	if _frame == 30:
		_tank = current_scene.get_node("TankCrew") as TankCrew
		_tank.enter_from_pad()
		print("entered: ", _tank.active, " rack slots: ", _tank._slots.size(), " cover points: ", _tank._cover.size())
		for check: Array in [[45.0, 60.0, "pzgr39", 773.0], [45.0, 0.0, "pzgr39", 690.0], [120.0, 60.0, "pzgr40", 930.0],
				[75.0, 20.0, "gr39hl", 600.0], [90.0, 75.0, "pzgr39", 700.0], [20.0, 80.0, "pzgr39", 700.0]]:
			print("armor %d mm @ %d° vs %s: %s" % [check[0], check[1], check[2],
					TankCrew.armor_check(check[0], check[1], TankRound.AMMO[check[2]], check[3])])
		print("superelevation PzGr39 1000 m: %.3f°  HL 1000 m: %.3f°" % [
				rad_to_deg(_tank._superelevation("pzgr39", 1000.0)), rad_to_deg(_tank._superelevation("gr39hl", 1000.0))])
	if _tank == null or not _tank.active:
		return false
	# Every 12 s: open, load, close, safety off, lay on the nearest live enemy, fire.
	var t := _frame - 30
	if t > 0 and t % 1080 == 900 and _tank._wave > 0:
		_target = _nearest()
		if _target:
			_tank._set_breech(true)
			var kind := "pzgr39" if t < 4000 else "pzgr40"
			var shell: TankRound = null
			for wanted: String in [kind, "pzgr39"]:
				for slot in _tank._slots:
					if shell == null and slot.ammo == wanted and slot.round != null:
						shell = slot.round
			if shell:
				_tank.on_round_taken(shell)
				_tank._ram(shell)
	if t > 0 and t % 1080 == 960 and _target and is_instance_valid(_target):
		_tank._toggle_safety()
		if _tank._chamber != "":
			_tank._scale = _tank._chamber
		_lay(_target)
		print("t=%.0fs firing %s at %s, %.0f m, breech %s, safe %s" % [t / 90.0, _tank._chamber, _target.display_name,
				_target.global_position.distance_to(_tank._hull.global_position), _tank._breech_open, _tank._safe])
		_tank.fire()
	if t > 0 and t % 90 == 0 and _tank._message_clock > 0.0:
		print("t=%.0fs  msg: %s" % [t / 90.0, _tank._message_text.replace("\n", " | ")])
	if t == 16000:
		print("shots %d hits %d kills %d tiger %.0f wave %d" % [_tank._shots, _tank._hits, _tank._kills, _tank._tiger_hp, _tank._wave])
		_tank.exit_mode()
		print("exited: ", not _tank.active, " children left: ", _tank.get_child_count())
		quit()
	return false


func _nearest() -> EnemyTank:
	var best: EnemyTank = null
	for tank in _tank._enemies:
		if is_instance_valid(tank) and not tank.dead:
			if best == null or tank.position.length() < best.position.length():
				best = tank
	return best


## Turns the turret at the target and sets the range drum to its true range.
func _lay(target: EnemyTank) -> void:
	var aim := target.global_position + Vector3.UP * 1.6
	var local := _tank._hull.to_local(aim) - _tank._turret.position
	_tank._turret.rotation.y = atan2(-local.x, -local.z)
	_tank._range = local.length()
	var pitch := atan2(local.y - TankCrew.TRUNNION.y, Vector2(local.x, local.z).length())
	_tank._elevation = pitch + _tank._superelevation(_tank._scale, _tank._range)
	_tank._gun.rotation.x = _tank._elevation
