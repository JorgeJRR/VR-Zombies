class_name TankCrew
extends Node3D
## Tiger tank crew: you are both the gunner and the loader of a Tiger I, holding a ridge while
## waves of enemy tanks come at you.
##
## LOADER (standing right of the gun): take a round from the ready rack: armour piercing PzGr 39,
## tungsten core PzGr 40, hollow charge Gr 39 HL or high explosive SprGr 18. Pull the breech lever
## back to open the breech (the empty case flies out), push the round's nose into the chamber (the
## breech closes by itself), then flip the safety from SICHER (safe) to FEUER (fire).
## GUNNER (seated left of the gun): look through the sight. Turn the turret with the hydraulic
## traverse (stick / A D) or the traverse handwheel, raise the gun with the elevation handwheel
## (stick / W S), turn the range drum to the target's range and set the drum's scale to the loaded
## round. Fire with the trigger on the elevation handwheel.
## Enemy tanks have real armour: thick and sloped at the front, thinner at the sides and rear. The
## sight reports every hit: which plate, how thick, at what angle and whether it went through.

const WORLD_POSITION := Vector3(6000.0, 0.0, -6000.0)
## Hydraulic traverse at full pedal (degrees per second) and the manual handwheel (degrees per turn).
const TRAVERSE_SPEED := 7.0
const TRAVERSE_PER_TURN := 2.0
const ELEVATE_SPEED := 3.0
const ELEVATE_PER_TURN := 1.5
const ELEVATION_MIN := -8.0
const ELEVATION_MAX := 15.0
const RECOIL_LENGTH := 0.55
## Sight field of view at 2.5x and 5x.
const SIGHT_FOVS: Array[float] = [24.0, 12.0]
const RANGE_MAX := 4000.0
## Seconds for the crew below to hand up a new round into an empty rack slot.
const REFILL_TIME := 6.0
const TIGER_HP := 100.0
## Turret space: the gun's trunnion and the gunner's and loader's heads.
const TRUNNION := Vector3(0.0, 0.42, -0.95)
const GUNNER_HEAD := Vector3(-0.55, 0.32, -0.62)
const LOADER_HEAD := Vector3(0.3, 0.36, 0.5)
## Gun space: the open end of the chamber, where the round's nose goes in.
const CHAMBER_MOUTH := Vector3(0.0, 0.0, 1.03)
const MUZZLE_Z := -5.4
const PC_HELP := """GUNNER'S SIGHT
A / D   traverse turret (Ctrl = slow)
W / S   elevate gun
Mouse   aim (the turret follows)
Wheel, R / F   range drum
C   drum scale (match the round)
Z   zoom 2.5x / 5x
Left click   fire
Right click   look around
Tab   go to loader
X   leave the tank"""
const VR_GUNNER_HELP := """GUNNER
Eye to the sight
Left stick: traverse / elevate
Or grip the handwheels
Right stick up/down: range drum
Right B: drum scale   Right A: zoom
Trigger on elevation wheel: FIRE
Left X: go to loader"""
const VR_LOADER_HELP := """LOADER
1. Pull breech lever back: opens
2. Take a round from the rack
3. Push its nose into the chamber
4. Flip safety to FEUER
Left X: go to gunner"""

var player: XRPlayer
var active := false

var _saved_spawn := Transform3D.IDENTITY
var _saved_far := 2000.0
var _station := "gunner"
var _pc_sight := true
# Gun
var _elevation := 0.0
var _traverse_rate := 0.0
var _traverse_input := 0.0
var _elevate_input := 0.0
var _range_input := 0.0
var _mouse_aim := Vector2.ZERO
var _range := 800.0
var _scale := "pzgr39"
var _zoom := 0
var _breech_open := false
var _chamber := ""
var _chamber_spent := false
var _safe := true
var _ramming := false
var _recoil_clock := 0.0
var _super_cache := {}
# Ammunition: rack slots {ammo, pos, round, refill} and rounds left in the hull per kind.
var _slots: Array[Dictionary] = []
var _stock := {}
# Battle
var _wave := 0
var _wave_clock := 0.0
var _enemies: Array[EnemyTank] = []
var _cover: Array[Dictionary] = []
var _tiger_hp := TIGER_HP
var _lost_clock := 0.0
var _kills := 0
var _shots := 0
var _hits := 0
var _shells: Array[Dictionary] = []
var _message_text := ""
var _message_clock := 0.0
var _ui_clock := 0.0
var _buttons := {}
var _triggers := {}
var _wheel_angles := {}
var _lever_start := Vector3.ZERO
# Nodes
var _hull: Node3D
var _turret: Node3D
var _gun: Node3D
var _recoil: Node3D
var _block: Node3D
var _lever: Node3D
var _safety: Node3D
var _safety_lamp: MeshInstance3D
var _safety_label: Label3D
var _muzzle: Node3D
var _flash: OmniLight3D
var _objective: Node3D
var _sight: TankSight
var _gunner_seat: Node3D
var _loader_seat: Node3D
var _traverse_wheel: Node3D
var _elevation_wheel: Node3D
var _traverse_control: CarControl
var _elevation_control: CarControl
var _lever_control: CarControl
var _safety_control: CarControl
var _chamber_control: CarControl
var _controls: Array[CarControl] = []
var _board: Label3D
var _clock_label: Label3D
var _rack_labels: Array[Label3D] = []
var _interior_light: OmniLight3D
var _paint: StandardMaterial3D
var _steel_material: StandardMaterial3D
var _dark_material: StandardMaterial3D
var _ivory: StandardMaterial3D
var _brass: StandardMaterial3D
var _lamp_safe: StandardMaterial3D
var _lamp_fire: StandardMaterial3D
var _puff_mesh: SphereMesh
var _streak_mesh: BoxMesh
var _tracer_materials := {}


func _ready() -> void:
	add_to_group("tank_crew")
	visible = false


func enter_from_pad() -> void:
	var found := get_tree().get_first_node_in_group("player") as XRPlayer
	if found:
		enter(found)


func enter(who: XRPlayer) -> void:
	if active or who == null:
		return
	player = who
	active = true
	visible = true
	_saved_spawn = player.get_spawn()
	_saved_far = player.camera.far
	global_transform = Transform3D(Basis.IDENTITY, WORLD_POSITION)
	player.full_heal()
	_stow_hand_items()
	_reset_state()
	_build_world()
	player.camera.far = maxf(player.camera.far, 3000.0)
	_set_station("gunner")
	_message("Tiger in position. Commander: enemy tanks expected from the front. Load AP!", 8.0)


func exit_mode() -> void:
	if not active:
		return
	active = false
	for control in _controls:
		if is_instance_valid(control):
			control.release_all()
	if is_instance_valid(player):
		for hand: VRHand in [player.left_hand, player.right_hand]:
			if hand.held != null and is_ancestor_of(hand.held):
				hand.force_release()
		player.set_spawn(_saved_spawn)
		if player.seat != null and (player.seat == _gunner_seat or player.seat == _loader_seat):
			player.stand_up(_saved_spawn)
		else:
			player.teleport(_saved_spawn)
		player.camera.far = _saved_far
		player.full_heal()
		player.set_status("")
	player = null
	for child in get_children():
		child.queue_free()
	_reset_state()
	_hull = null
	_turret = null
	_gun = null
	_recoil = null
	_block = null
	_lever = null
	_safety = null
	_safety_lamp = null
	_safety_label = null
	_muzzle = null
	_flash = null
	_objective = null
	_sight = null
	_gunner_seat = null
	_loader_seat = null
	_traverse_wheel = null
	_elevation_wheel = null
	_traverse_control = null
	_elevation_control = null
	_lever_control = null
	_safety_control = null
	_chamber_control = null
	_board = null
	_clock_label = null
	_interior_light = null
	visible = false


func cleanup() -> void:
	exit_mode()


## Holsters (or drops) whatever the player carries, so both hands are free to load.
func _stow_hand_items() -> void:
	for hand: VRHand in [player.left_hand, player.right_hand]:
		var item := hand.held
		if item == null or item is CarControl:
			continue
		for slot: HolsterSlot in player.holsters.slots:
			if slot.item == null and item.can_use_slot(slot):
				item.holster_into(slot)
				break
		if hand.held == item:
			hand.drop()


func _reset_state() -> void:
	_station = "gunner"
	_pc_sight = true
	_elevation = 0.0
	_traverse_rate = 0.0
	_traverse_input = 0.0
	_elevate_input = 0.0
	_range_input = 0.0
	_mouse_aim = Vector2.ZERO
	_range = 800.0
	_scale = "pzgr39"
	_zoom = 0
	_breech_open = false
	_chamber = ""
	_chamber_spent = false
	_safe = true
	_ramming = false
	_recoil_clock = 0.0
	_slots.clear()
	_stock.clear()
	for kind in TankRound.ORDER:
		_stock[kind] = int(TankRound.AMMO[kind].stock)
	_wave = 0
	_wave_clock = 6.0
	_enemies.clear()
	_cover.clear()
	_tiger_hp = TIGER_HP
	_lost_clock = 0.0
	_kills = 0
	_shots = 0
	_hits = 0
	_shells.clear()
	_message_text = ""
	_message_clock = 0.0
	_buttons.clear()
	_triggers.clear()
	_wheel_angles.clear()
	_controls.clear()
	_rack_labels.clear()


# --- Stations ---

func _set_station(station: String) -> void:
	_station = station
	if not is_instance_valid(player):
		return
	if station == "gunner":
		player.sit_in(_gunner_seat)
		_pc_sight = true
	else:
		player.sit_in(_loader_seat)
	Sfx.play_at(_turret, Sfx.footstep(), -6.0)


func _other_station() -> void:
	_set_station("loader" if _station == "gunner" else "gunner")


# --- Frame update ---

func _process(delta: float) -> void:
	if not active or not is_instance_valid(player):
		return
	_message_clock -= delta
	_flash.light_energy = move_toward(_flash.light_energy, 0.0, delta * 40.0)
	_recoil_clock = maxf(0.0, _recoil_clock - delta)
	_sight.zoom_fov = SIGHT_FOVS[_zoom]
	_sight.range_m = _range
	var gunner := _station == "gunner" and _lost_clock <= 0.0
	_sight.vr_view = gunner and not player.desktop_mode
	_sight.pc_view = gunner and player.desktop_mode and _pc_sight
	_update_prompts()
	_ui_clock -= delta
	if _ui_clock <= 0.0:
		_ui_clock = 0.15
		_update_texts()


func _physics_process(delta: float) -> void:
	if not active or not is_instance_valid(player):
		return
	if player.desktop_mode:
		_pc_input()
	else:
		_vr_input()
	if not active:
		return
	_update_handwheels()
	_update_lever()
	_check_vr_loading()
	_update_gun(delta)
	_update_rack(delta)
	_update_shells(delta)
	_update_battle(delta)


# --- Input ---

func _vr_input() -> void:
	var left := player.left_hand
	var right := player.right_hand
	if _pressed(left, "menu_button"):
		exit_mode()
		return
	if _pressed(left, "ax_button") and _free(left):
		_other_station()
	if _station != "gunner":
		_traverse_input = 0.0
		_elevate_input = 0.0
		_range_input = 0.0
		return
	var stick := left.get_vector2("primary")
	_traverse_input = _deadzone(stick.x)
	_elevate_input = _deadzone(stick.y)
	_range_input = _deadzone(right.get_vector2("primary").y)
	if _pressed(right, "ax_button") and _free(right):
		_toggle_zoom()
	if _pressed(right, "by_button") and _free(right):
		_cycle_scale()
	# Fire: the trigger on the elevation handwheel, or the right trigger with an empty hand.
	for hand: VRHand in [left, right]:
		var pulled := hand.get_float("trigger") > 0.6
		var was: bool = _triggers.get(hand, false)
		_triggers[hand] = pulled
		if pulled and not was and (_elevation_control.hands.has(hand) or (hand == right and hand.held == null)):
			fire()


func _pc_input() -> void:
	if _station != "gunner":
		_traverse_input = 0.0
		_elevate_input = 0.0
		_range_input = 0.0
		return
	var fine := 0.25 if Input.is_physical_key_pressed(KEY_CTRL) else 1.0
	_traverse_input = (float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))) * fine
	_elevate_input = (float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))) * fine
	_range_input = float(Input.is_physical_key_pressed(KEY_R)) - float(Input.is_physical_key_pressed(KEY_F))


func _unhandled_input(event: InputEvent) -> void:
	if not active or not is_instance_valid(player) or not player.desktop_mode:
		return
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var gunner := _station == "gunner"
	if event is InputEventMouseMotion and captured and gunner and _pc_sight:
		var motion := event as InputEventMouseMotion
		var zoom := SIGHT_FOVS[_zoom] / SIGHT_FOVS[0]
		_mouse_aim += Vector2(-motion.relative.x, -motion.relative.y) * 0.0005 * zoom
		_mouse_aim = _mouse_aim.clamp(Vector2(-0.2, -0.1), Vector2(0.2, 0.1))
	elif event is InputEventMouseButton and event.pressed and captured and gunner:
		var button := event as InputEventMouseButton
		match button.button_index:
			MOUSE_BUTTON_LEFT:
				if _pc_sight:
					fire()
			MOUSE_BUTTON_RIGHT:
				_pc_sight = not _pc_sight
				_mouse_aim = Vector2.ZERO
				if not _pc_sight:
					player.recenter_in_seat()
			MOUSE_BUTTON_WHEEL_UP:
				_range = clampf(_range + 50.0, 0.0, RANGE_MAX)
			MOUSE_BUTTON_WHEEL_DOWN:
				_range = clampf(_range - 50.0, 0.0, RANGE_MAX)
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).physical_keycode:
			KEY_TAB:
				_other_station()
			KEY_C:
				if gunner:
					_cycle_scale()
			KEY_Z:
				if gunner:
					_toggle_zoom()
			KEY_X:
				exit_mode()


func _pressed(hand: VRHand, button: String) -> bool:
	var key := "%s:%s" % [hand.name, button]
	var down := hand.is_button_pressed(button)
	var was: bool = _buttons.get(key, false)
	_buttons[key] = down
	return down and not was


func _free(hand: VRHand) -> bool:
	return hand.held == null or hand.held is CarControl


func _deadzone(value: float) -> float:
	return 0.0 if absf(value) < 0.18 else signf(value) * (absf(value) - 0.18) / 0.82


func _toggle_zoom() -> void:
	_zoom = 1 - _zoom
	Sfx.play_at(_sight, Sfx.button_click(), -8.0)


func _cycle_scale() -> void:
	_scale = TankRound.ORDER[(TankRound.ORDER.find(_scale) + 1) % TankRound.ORDER.size()]
	Sfx.play_at(_sight, Sfx.cylinder_tick(), -6.0)
	_message("Range drum scale: %s" % TankRound.AMMO[_scale].name, 2.5)


# --- Gun laying ---

func _update_gun(delta: float) -> void:
	if _lost_clock > 0.0:
		return
	var wanted_rate := clampf(_traverse_input, -1.0, 1.0) * TRAVERSE_SPEED
	_traverse_rate = move_toward(_traverse_rate, wanted_rate, 14.0 * delta)
	var yaw_step := -deg_to_rad(_traverse_rate) * delta
	var pitch_step := deg_to_rad(_elevate_input * ELEVATE_SPEED) * delta
	# PC mouse: the turret chases where you moved the mouse, no faster than it can traverse.
	var max_yaw := deg_to_rad(TRAVERSE_SPEED) * delta
	var mouse_yaw := clampf(_mouse_aim.x, -max_yaw, max_yaw)
	_mouse_aim.x -= mouse_yaw
	var max_pitch := deg_to_rad(ELEVATE_SPEED) * delta
	var mouse_pitch := clampf(_mouse_aim.y, -max_pitch, max_pitch)
	_mouse_aim.y -= mouse_pitch
	_turret.rotation.y = wrapf(_turret.rotation.y + yaw_step + mouse_yaw, -PI, PI)
	_elevation = clampf(_elevation + pitch_step + mouse_pitch, deg_to_rad(ELEVATION_MIN), deg_to_rad(ELEVATION_MAX))
	_gun.rotation.x = _elevation
	_range = clampf(_range + _range_input * 300.0 * delta, 0.0, RANGE_MAX)
	# The sight looks lower than the gun by the drop of the round at the set range.
	_objective.rotation.x = _elevation - _superelevation(_scale, _range)


func _update_handwheels() -> void:
	for entry: Array in [[_traverse_control, _traverse_wheel, true], [_elevation_control, _elevation_wheel, false]]:
		var control: CarControl = entry[0]
		var spinner: Node3D = entry[1]
		var hand := control.latest_hand()
		if hand == null:
			_wheel_angles.erase(control)
			continue
		var local := control.anchor.global_transform.affine_inverse() * hand.hold_point.global_position
		var angle := atan2(local.y, local.x)
		if _wheel_angles.has(control):
			var turn := wrapf(angle - float(_wheel_angles[control]), -PI, PI)
			spinner.rotation.z += turn
			if entry[2]:
				_turret.rotation.y += turn / TAU * deg_to_rad(TRAVERSE_PER_TURN)
			else:
				_elevation = clampf(_elevation + turn / TAU * deg_to_rad(ELEVATE_PER_TURN),
						deg_to_rad(ELEVATION_MIN), deg_to_rad(ELEVATION_MAX))
		_wheel_angles[control] = angle


## Upward tilt of the gun above the line of sight so this round lands on the aim point at `metres`.
func _superelevation(kind: String, metres: float) -> float:
	var step := metres / 100.0
	var below := floori(step)
	var t := step - float(below)
	return lerpf(_super_at(kind, below), _super_at(kind, below + 1), t)


func _super_at(kind: String, hundreds: int) -> float:
	var key := "%s:%d" % [kind, hundreds]
	if _super_cache.has(key):
		return _super_cache[key]
	var shell: Dictionary = TankRound.AMMO[kind]
	var distance := maxf(float(hundreds) * 100.0, 1.0)
	var low := 0.0
	var high := 0.25
	for i in 14:
		var mid := (low + high) * 0.5
		var heights := Ballistics.path_heights(float(shell.speed), float(shell.drag), mid, [distance], 14.0)
		var height: float = heights[0]
		if height < 0.0:
			low = mid
		else:
			high = mid
	var angle := (low + high) * 0.5
	_super_cache[key] = angle
	return angle


# --- Breech, loading and firing ---

func _update_lever() -> void:
	var hand := _lever_control.latest_hand()
	if hand == null:
		return
	var local := _gun.global_transform.affine_inverse() * hand.hold_point.global_position
	var moved := local - _lever_start
	if not _breech_open and (moved.y < -0.07 or moved.z > 0.08):
		_set_breech(true)
		_lever_start = local
	elif _breech_open and (moved.y > 0.07 or moved.z < -0.08):
		_set_breech(false)
		_lever_start = local


func _toggle_breech() -> void:
	_set_breech(not _breech_open)


func _set_breech(open: bool) -> void:
	if open == _breech_open or _ramming or _recoil_clock > 0.3:
		return
	_breech_open = open
	var tween := _block.create_tween().set_parallel()
	tween.tween_property(_block, "position:y", -0.27 if open else 0.0, 0.16)
	tween.tween_property(_lever, "rotation:x", 1.5 if open else 0.35, 0.16)
	if open:
		_set_safe(true, false)
		if _chamber != "":
			if _chamber_spent:
				_eject_case()
			else:
				_extract_round(_chamber)
			_chamber = ""
			_chamber_spent = false
		Sfx.play_at(_block, Sfx.break_open(), 4.0, 0.05)
	else:
		Sfx.play_at(_block, Sfx.bolt_lock(), 6.0, 0.05)
		Sfx.play_at(_block, Sfx.break_close(), 2.0, 0.05)


func _toggle_safety() -> void:
	if _safe and (_breech_open or _ramming):
		_message("Loader: close the breech before setting FEUER", 3.0)
		Sfx.play_at(_safety, Sfx.dry_click(), -2.0)
		return
	_set_safe(not _safe, true)


func _set_safe(value: bool, sound: bool) -> void:
	_safe = value
	_safety.rotation.x = 0.7 if value else -0.7
	_safety_lamp.material_override = _lamp_safe if value else _lamp_fire
	_safety_label.text = "SICHER" if value else "FEUER"
	_safety_label.modulate = Color(1.0, 0.35, 0.3) if value else Color(0.4, 1.0, 0.45)
	if sound:
		Sfx.play_at(_safety, Sfx.hammer_cock(), 0.0)
		if not value:
			_message("Loader: %s — FEUER BEREIT!" % _loaded_name(), 3.0)


## In VR the breech takes the round as soon as its nose is pushed into the open chamber.
func _check_vr_loading() -> void:
	if player.desktop_mode or not _breech_open or _chamber != "" or _ramming:
		return
	for hand: VRHand in [player.left_hand, player.right_hand]:
		var shell := hand.held as TankRound
		if shell and _round_at_mouth(shell, 0.12, 0.8):
			_ram(shell)
			return


func _round_at_mouth(shell: TankRound, distance: float, alignment: float) -> bool:
	var mouth := _recoil.global_transform * CHAMBER_MOUTH
	var bore := -_gun.global_basis.z
	var axis := -shell.global_basis.z
	return shell.nose_position().distance_to(mouth) < distance and axis.dot(bore) > alignment


## Called by a round when a hand lets go of it. Returns true when the tank took the round
## (into the breech or back into the rack).
func on_round_released(shell: TankRound) -> bool:
	if not active or not is_instance_valid(player):
		return false
	var desktop := player.desktop_mode
	var mouth := _recoil.global_transform * CHAMBER_MOUTH
	var at_breech := _looking_at(mouth, 0.35) if desktop else _round_at_mouth(shell, 0.25, 0.6)
	if at_breech:
		if _breech_open and _chamber == "" and not _ramming:
			shell.held_by = null
			_ram(shell)
			return true
		if desktop:
			_message("Loader: %s" % ("chamber already loaded" if _chamber != "" else "open the breech first (lever)"), 3.0)
	for slot in _slots:
		if slot.round != null or slot.ammo != shell.ammo:
			continue
		var slot_position := _turret.global_transform * (slot.pos as Vector3)
		var near := _looking_at(slot_position, 0.3) if desktop else slot_position.distance_to(shell.global_position) < 0.25
		if near:
			shell.held_by = null
			shell.freeze = true
			shell.transform = Transform3D(Basis.IDENTITY, slot.pos)
			slot.round = shell
			slot.refill = 0.0
			Sfx.play_at(shell, Sfx.mag_in(), -4.0)
			return true
	return false


## Called by a round when it is picked up (from the rack or anywhere).
func on_round_taken(shell: TankRound) -> void:
	for slot in _slots:
		if slot.round == shell:
			slot.round = null
			slot.refill = REFILL_TIME


func _ram(shell: TankRound) -> void:
	_ramming = true
	var hand := shell.held_by
	if hand != null and is_instance_valid(hand):
		hand.force_release()
		hand.pulse(0.6, 0.1)
	shell.held_by = null
	shell.freeze = true
	shell.collision_layer = 0
	shell.collision_mask = 0
	shell.reparent(_recoil, false)
	shell.transform = Transform3D(Basis.IDENTITY, CHAMBER_MOUTH + Vector3(0.0, 0.0, TankRound.NOSE))
	var kind := shell.ammo
	var tween := shell.create_tween()
	tween.tween_property(shell, "position:z", CHAMBER_MOUTH.z + TankRound.NOSE - TankRound.LENGTH + 0.02, 0.2) \
			.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tween.tween_callback(_rammed.bind(shell, kind))
	Sfx.play_at(_block, Sfx.insert_round(), 6.0, 0.05)


func _rammed(shell: TankRound, kind: String) -> void:
	if is_instance_valid(shell):
		shell.queue_free()
	_ramming = false
	_chamber = kind
	_chamber_spent = false
	# The rim of the case trips the extractors and the breech block snaps shut.
	_set_breech(false)
	_message("Loader: %s loaded. Safety to FEUER!" % TankRound.AMMO[kind].name, 3.0)


func _eject_case() -> void:
	var case := Grabbable.new()
	case.name = "SpentCase"
	case.mass = 6.0
	case.collision_layer = 4
	case.collision_mask = 1 | 4
	case.can_holster = false
	case.free_when_fallen = true
	var shape := CapsuleShape3D.new()
	shape.radius = 0.07
	shape.height = 0.58
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.rotation.x = PI * 0.5
	case.add_child(collision)
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.072
	mesh.bottom_radius = 0.06
	mesh.height = 0.57
	mesh.radial_segments = 12
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.rotation.x = PI * 0.5
	visual.material_override = _brass
	case.add_child(visual)
	_turret.add_child(case)
	case.global_transform = _recoil.global_transform * Transform3D(Basis.IDENTITY, CHAMBER_MOUTH + Vector3(0.0, 0.0, 0.1))
	case.linear_velocity = _gun.global_basis * Vector3(0.0, -0.4, 3.2)
	case.angular_velocity = Vector3(randf_range(-2.0, 2.0), randf_range(-2.0, 2.0), 0.0)
	get_tree().create_timer(40.0).timeout.connect(case.queue_free)
	_sound(case.global_position + Vector3.DOWN, Sfx.shell_drop(), 6.0, 0.6, 0.45)


func _extract_round(kind: String) -> void:
	var shell := TankRound.make(kind)
	_turret.add_child(shell)
	shell.global_transform = _recoil.global_transform * Transform3D(Basis.IDENTITY, CHAMBER_MOUTH + Vector3(0.0, 0.0, TankRound.NOSE + 0.05))
	shell.freeze = false
	shell.linear_velocity = _gun.global_basis * Vector3(0.0, 0.0, 1.4)
	_message("Loader: unloaded the %s" % TankRound.AMMO[kind].name, 3.0)


func fire() -> void:
	if not active or _recoil_clock > 0.0 or _lost_clock > 0.0:
		return
	var problem := ""
	if _breech_open:
		problem = "BREECH OPEN"
	elif _chamber == "" or _chamber_spent:
		problem = "NOT LOADED"
	elif _safe:
		problem = "SAFETY ON (SICHER): the loader must set FEUER"
	if problem != "":
		Sfx.play_at(_sight, Sfx.dry_click(), 0.0)
		_message(problem, 2.5)
		return
	var shell: Dictionary = TankRound.AMMO[_chamber]
	_chamber_spent = true
	_shots += 1
	var direction := -_gun.global_basis.z
	direction = (direction + Vector3(randfn(0.0, 0.00025), randfn(0.0, 0.00025), randfn(0.0, 0.00025))).normalized()
	_launch(_muzzle.global_position, direction, shell, false)
	_recoil_clock = 1.0
	var tween := _recoil.create_tween()
	tween.tween_property(_recoil, "position:z", RECOIL_LENGTH, 0.05).set_ease(Tween.EASE_OUT)
	tween.tween_property(_recoil, "position:z", 0.0, 0.9).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)
	_flash.light_energy = 14.0
	_muzzle_blast(_muzzle.global_position, direction, true)
	_sight.dust = 1.0
	_sound(_turret.global_position, Sfx.explosion(), 6.0, 0.75)
	_sound(_muzzle.global_position, Sfx.gunshot("sniper"), 12.0, 0.55)
	for hand: VRHand in [player.left_hand, player.right_hand]:
		hand.pulse(1.0, 0.3)


# --- Ready rack ---

func _update_rack(delta: float) -> void:
	for slot in _slots:
		if slot.round != null and not is_instance_valid(slot.round):
			slot.round = null
		if slot.round != null or int(_stock[slot.ammo]) <= 0:
			continue
		slot.refill = float(slot.refill) - delta
		if float(slot.refill) <= 0.0:
			_stock[slot.ammo] = int(_stock[slot.ammo]) - 1
			_fill_slot(slot)
			Sfx.play_at(slot.round as Node3D, Sfx.mag_in(), -6.0)


func _fill_slot(slot: Dictionary) -> void:
	var shell := TankRound.make(slot.ammo)
	_turret.add_child(shell)
	shell.position = slot.pos
	slot.round = shell


# --- Shells in flight ---

func _launch(from: Vector3, direction: Vector3, shell: Dictionary, enemy: bool) -> void:
	var streak := MeshInstance3D.new()
	streak.mesh = _streak_mesh
	streak.material_override = _tracer_material(shell.tracer)
	streak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	streak.top_level = true
	streak.visible = false
	add_child(streak)
	_shells.append({"pos": from, "start": from, "vel": direction.normalized() * float(shell.speed), "shell": shell,
			"enemy": enemy, "time": 0.0, "streak": streak, "spent": false})


func _update_shells(delta: float) -> void:
	if _shells.is_empty():
		return
	var space := get_world_3d().direct_space_state
	var viewer := _objective.global_position if (_sight.vr_view or _sight.pc_view) else player.camera.global_position
	for i in range(_shells.size() - 1, -1, -1):
		var s: Dictionary = _shells[i]
		var pos: Vector3 = s.pos
		var vel: Vector3 = s.vel
		var shell: Dictionary = s.shell
		vel -= vel * clampf(vel.length() * float(shell.drag) * delta, 0.0, 0.9)
		vel += Vector3.DOWN * Ballistics.GRAVITY * delta
		var next := pos + vel * delta
		var mask := 1 if s.enemy else 1 | EnemyTank.PLATE_LAYER
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pos, next, mask))
		s.time = float(s.time) + delta
		s.vel = vel
		if hit.is_empty():
			s.pos = next
			_draw_streak(s, viewer)
			if float(s.time) > 8.0 or next.y < -5.0:
				_remove_shell(i)
			continue
		s.pos = hit.position
		_draw_streak(s, viewer)
		if not _shell_hit(s, hit, vel):
			_remove_shell(i)


func _remove_shell(index: int) -> void:
	var streak: MeshInstance3D = _shells[index].streak
	if is_instance_valid(streak):
		streak.queue_free()
	_shells.remove_at(index)


func _draw_streak(s: Dictionary, viewer: Vector3) -> void:
	var streak: MeshInstance3D = s.streak
	var pos: Vector3 = s.pos
	var start: Vector3 = s.start
	var vel: Vector3 = s.vel
	var travelled := pos.distance_to(start)
	if travelled < 1.0 or vel.length_squared() < 1.0:
		streak.visible = false
		return
	var length := minf(travelled, 18.0)
	var dir := vel.normalized()
	# Wider far away so the tracer stays visible through the sight.
	var width := clampf(pos.distance_to(viewer) * 0.0012, 0.05, 2.5)
	var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	streak.global_transform = Transform3D(Basis.looking_at(dir, up).scaled_local(Vector3(width, width, length)), pos - dir * length * 0.5)
	streak.visible = true


## What happens where a shell hits. Returns true when it glances off and keeps flying.
func _shell_hit(s: Dictionary, hit: Dictionary, vel: Vector3) -> bool:
	var collider := hit.collider as Node
	var point: Vector3 = hit.position
	var normal: Vector3 = hit.normal
	var shell: Dictionary = s.shell
	var enemy_shot: bool = s.enemy
	var direction := vel.normalized()
	var blast: bool = shell.get("blast", false)
	if s.spent:
		_impact_effect(point, "nopen", false, enemy_shot)
		return false
	if collider != null and collider.has_meta("tank"):
		var tank := collider.get_meta("tank") as EnemyTank
		var report := tank.take_hit(collider as Node3D, point, normal, direction, shell, vel.length())
		var result: String = report.result
		_impact_effect(point, result, blast, enemy_shot)
		if not enemy_shot:
			_hits += 1
			_report_hit(report)
		if result == "ricochet":
			return _bounce(s, point, normal, vel)
		return false
	if collider != null and collider.has_meta("tiger_mm"):
		var result := _tiger_hit(collider as Node3D, point, normal, direction, shell, vel.length())
		if result == "ricochet":
			return _bounce(s, point, normal, vel)
		return false
	# Ground, banks and houses.
	_impact_effect(point, "ground", blast, enemy_shot)
	if blast and not enemy_shot:
		for tank in _enemies:
			if not is_instance_valid(tank) or tank.dead:
				continue
			var distance := tank.global_position.distance_to(point)
			if distance < 8.0:
				var effect := tank.near_blast(distance - float(tank.spec.length) * 0.4)
				if effect != "":
					_message("%s: %s" % [tank.display_name, effect], 5.0)
	return false


func _bounce(s: Dictionary, point: Vector3, normal: Vector3, vel: Vector3) -> bool:
	s.vel = vel.bounce(normal) * 0.5
	s.pos = point + normal * 0.05
	s.start = point
	s.spent = true
	return true


func _report_hit(report: Dictionary) -> void:
	var titles := {"pen": "PENETRATION", "nopen": "NO PENETRATION", "ricochet": "RICOCHET", "track": "TRACK HIT"}
	var title: String = titles.get(report.result, "HIT")
	var effect: String = report.effect
	_message("%s — %s, %d mm at %d° = %d mm (round: %d mm)\n%s%s" % [
		report.tank, report.zone, int(report.mm), int(report.angle), int(report.eff), int(report.pen),
		title, (": " + effect) if effect != "" else ""], 7.0)


# --- Enemy fire and our own armour ---

## Where enemy tanks aim (the middle of our turret).
func tiger_center() -> Vector3:
	return _hull.global_position + Vector3(0.0, 2.3, 0.0)


func enemy_fire(_tank: EnemyTank, muzzle: Vector3, gun: Dictionary, spread: float) -> void:
	if _lost_clock > 0.0:
		return
	var target := tiger_center() + Vector3(randf_range(-1.3, 1.3), randf_range(-0.8, 0.5), randf_range(-1.0, 1.0))
	var to := target - muzzle
	var distance := to.length()
	var tilt := Ballistics.zero_angle(float(gun.speed), float(gun.drag), distance)
	var direction := (to.normalized() + Vector3.UP * tan(tilt)).normalized()
	var error := 0.0016 * spread
	direction = (direction + Vector3(randfn(0.0, error), randfn(0.0, error * 0.7), randfn(0.0, error))).normalized()
	_launch(muzzle, direction, gun, true)
	_muzzle_blast(muzzle, direction, false)
	_sound(muzzle, Sfx.gunshot("sniper"), 22.0, 0.55, distance / 343.0)


func _tiger_hit(plate: Node3D, point: Vector3, normal: Vector3, direction: Vector3, shell: Dictionary, impact_speed: float) -> String:
	var mm: float = plate.get_meta("tiger_mm")
	var zone: String = plate.get_meta("zone")
	var angle := rad_to_deg(acos(clampf(-direction.dot(normal), 0.0, 1.0)))
	var check := armor_check(mm, angle, shell, impact_speed)
	var result: String = check.result
	_impact_effect(point, result, false, true)
	_sound(point, Sfx.steel_ping(), 14.0, 0.5)
	_sound(point, Sfx.impact_hard(), 16.0, 0.6)
	for hand: VRHand in [player.left_hand, player.right_hand]:
		hand.pulse(0.9, 0.25)
	if _lost_clock > 0.0:
		return result
	if result == "pen":
		var damage: float = float(shell.damage) * randf_range(0.8, 1.25)
		_tiger_hp = maxf(_tiger_hp - damage, 0.0)
		_sound(_turret.global_position, Sfx.explosion(), 2.0, 1.3)
		if player.health > 45.0:
			player.take_damage(minf(damage * 0.5, 20.0), point)
		_flicker_interior()
		_message("WE'RE HIT! Our %s (%d mm) was penetrated. Tiger %d%%" % [zone, int(mm), int(_tiger_hp)], 6.0)
		if _tiger_hp <= 0.0:
			_tiger_lost()
	elif result == "ricochet":
		_message("Ricochet off our %s (%d mm at %d°)" % [zone, int(mm), int(angle)], 4.0)
	else:
		_message("Hit on our %s: the armour held (%d mm vs their %d mm)" % [zone, int(check.eff), int(check.pen)], 4.0)
	return result


func _flicker_interior() -> void:
	var tween := _interior_light.create_tween()
	tween.tween_property(_interior_light, "light_energy", 0.05, 0.05)
	tween.tween_property(_interior_light, "light_energy", 1.2, 0.08)
	tween.tween_property(_interior_light, "light_energy", 0.2, 0.1)
	tween.tween_property(_interior_light, "light_energy", 0.9, 0.3)


func _tiger_lost() -> void:
	_lost_clock = 8.0
	_interior_light.light_color = Color(1.0, 0.3, 0.15)
	big_explosion(_hull.global_position + Vector3(0.0, 2.0, 1.5))
	_message("TIGER KNOCKED OUT! Bail out! (the battle starts again in a moment)", 8.0)


## Shell against armour: {result: "pen" / "nopen" / "ricochet", eff: effective mm, pen: mm}.
## Solid shot loses penetration as it slows (impact_speed). Sloped armour is thicker along the
## shell's path (thickness / cos(angle)), and at steep angles the shell glances off, unless the
## shell is so much bigger than the plate that it smashes through anyway (overmatch).
static func armor_check(mm: float, angle: float, shell: Dictionary, impact_speed: float) -> Dictionary:
	var pen: float = shell.pen
	if shell.kinetic:
		pen *= pow(clampf(impact_speed / float(shell.speed), 0.0, 1.2), 1.43)
	pen *= randf_range(0.95, 1.05)
	var overmatch := float(shell.caliber) > mm * 3.0
	var hit_angle := angle * 0.5 if overmatch else maxf(angle - float(shell.normalize), 0.0)
	var eff := mm / maxf(cos(deg_to_rad(minf(hit_angle, 85.0))), 0.087)
	if not overmatch and angle > float(shell.ricochet):
		return {"result": "ricochet", "eff": eff, "pen": pen}
	return {"result": "pen" if pen >= eff else "nopen", "eff": eff, "pen": pen}


# --- Waves ---

func _update_battle(delta: float) -> void:
	if _lost_clock > 0.0:
		_lost_clock -= delta
		if _lost_clock <= 0.0:
			_restart()
		return
	if _wave_clock > 0.0:
		_wave_clock -= delta
		if _wave_clock <= 0.0:
			_start_wave(_wave + 1)


func _start_wave(number: int) -> void:
	for tank in _enemies:
		if is_instance_valid(tank):
			tank.queue_free()
	_enemies.clear()
	for cover in _cover:
		cover.taken = false
	_wave = number
	var count := mini(2 + number, 7)
	for i in count:
		var kind := "t34"
		var roll := randf()
		if number >= 2 and roll < 0.12 + number * 0.04:
			kind = "is2"
		elif roll > 0.62:
			kind = "m4"
		var start := Vector3(randf_range(-800.0, 800.0), 0.0, randf_range(-2100.0, -1800.0))
		var tank := EnemyTank.new()
		tank.name = "%s_%d" % [kind, i]
		var route := _route_to_cover(tank, kind, start, true)
		tank.setup(kind, self, start, route)
		add_child(tank)
		_enemies.append(tank)
	_callout(_enemies[0], "%d tanks advancing" % count)


func _route_to_cover(tank: EnemyTank, kind: String, start: Vector3, approach: bool) -> Array[Vector3]:
	if tank.cover_index >= 0:
		_cover[tank.cover_index].taken = false
	var free: Array[int] = []
	for i in _cover.size():
		if not _cover[i].taken:
			free.append(i)
	var index: int = free.pick_random() if not free.is_empty() else randi() % _cover.size()
	_cover[index].taken = true
	tank.cover_index = index
	var cover: Vector3 = _cover[index].pos
	var behind := cover + Vector3(0.0, 0.0, -(float(EnemyTank.SPECS[kind].length) * 0.5 + 0.4))
	var route: Array[Vector3] = []
	if approach:
		route.append(Vector3(lerpf(start.x, behind.x, 0.5) + randf_range(-150.0, 150.0), 0.0, behind.z - 80.0))
	route.append(behind + Vector3(0.0, 0.0, -25.0))
	route.append(behind)
	return route


## An enemy that held one spot too long drives to other cover.
func relocate(tank: EnemyTank) -> void:
	tank.new_route(_route_to_cover(tank, tank.kind, tank.position, false))
	_callout(tank, "moving")


func on_enemy_halted(tank: EnemyTank) -> void:
	_callout(tank, "halted, hull down")


func on_enemy_destroyed(tank: EnemyTank) -> void:
	_kills += 1
	if tank.cover_index >= 0:
		_cover[tank.cover_index].taken = false
	for other in _enemies:
		if is_instance_valid(other) and not other.dead:
			return
	# Wave cleared: a supply truck tops up the hull stowage.
	for kind in TankRound.ORDER:
		_stock[kind] = int(_stock[kind]) + maxi(1, int(TankRound.AMMO[kind].stock) / 4)
	_wave_clock = 14.0
	_message("Wave %d destroyed! Resupplied. Next wave in 14 s" % _wave, 8.0)


func _restart() -> void:
	_interior_light.light_color = Color(1.0, 0.86, 0.66)
	_interior_light.light_energy = 0.9
	_tiger_hp = TIGER_HP
	_kills = 0
	for kind in TankRound.ORDER:
		_stock[kind] = int(TankRound.AMMO[kind].stock)
	for slot in _slots:
		if slot.round == null:
			_fill_slot(slot)
	_chamber = ""
	_chamber_spent = false
	_set_safe(true, false)
	player.full_heal()
	_start_wave(1)


## The commander calls out a target: direction as a clock (12 = ahead of the hull) and a range
## guess that is only roughly right.
func _callout(tank: EnemyTank, what: String) -> void:
	var local := tank.position - _hull.position
	var angle := rad_to_deg(atan2(local.x, -local.z))
	var hour := int(round(angle / 30.0))
	if hour <= 0:
		hour += 12
	var estimate := snappedf(local.length() * randf_range(0.9, 1.1), 50.0)
	_message("Commander: %s, %d o'clock, about %d m, %s" % [tank.display_name, hour, int(estimate), what], 7.0)


# --- Effects and sound ---

func _muzzle_blast(at: Vector3, direction: Vector3, ours: bool) -> void:
	_puff(at + direction * 0.5, Color(1.0, 0.7, 0.3, 0.95), 2.5 if ours else 2.0, 0.12, true)
	_puff(at + direction * 2.0, Color(0.7, 0.68, 0.62, 0.6), 5.0, 1.5, false)
	# The blast throws up dust in front of the tank.
	var ground := Vector3(at.x, 0.6, at.z) + Vector3(direction.x, 0.0, direction.z).normalized() * 2.0
	_puff(ground, Color(0.55, 0.48, 0.36, 0.75), 8.0 if ours else 6.0, 2.2, false)
	if not ours:
		_light_flash(at, 12.0, 6.0, 0.15)


func _impact_effect(at: Vector3, result: String, blast: bool, enemy_shot: bool) -> void:
	var delay := 0.0 if enemy_shot else at.distance_to(_hull.global_position) / 343.0
	if blast:
		_puff(at, Color(1.0, 0.6, 0.2, 0.9), 4.5, 0.3, true)
		_puff(at + Vector3.UP, Color(0.15, 0.13, 0.11, 0.8), 9.0, 2.5, false)
		_light_flash(at, 15.0, 8.0, 0.2)
		_sound(at, Sfx.explosion(), 14.0, 0.9, delay)
		return
	match result:
		"ground":
			_puff(at + Vector3.UP * 0.5, Color(0.45, 0.38, 0.28, 0.85), 5.0, 1.6, false)
			_sound(at, Sfx.thud(), 18.0, 0.6, delay)
		"pen":
			_puff(at, Color(1.0, 0.55, 0.15, 0.95), 2.2, 0.3, true)
			_light_flash(at, 8.0, 6.0, 0.2)
			_sound(at, Sfx.thud(), 20.0, 0.5, delay)
		_:
			_puff(at, Color(1.0, 0.95, 0.7, 0.95), 1.6, 0.15, true)
			_sound(at, Sfx.steel_ping(), 18.0, 0.7, delay)


## An enemy's ammunition goes up.
func big_explosion(at: Vector3) -> void:
	_puff(at, Color(1.0, 0.55, 0.15, 0.95), 10.0, 0.5, true)
	_puff(at + Vector3.UP * 2.0, Color(0.1, 0.09, 0.08, 0.85), 16.0, 4.0, false)
	_light_flash(at, 40.0, 16.0, 0.6)
	_sound(at, Sfx.explosion(), 24.0, 0.6, at.distance_to(_hull.global_position) / 343.0)


func _puff(at: Vector3, color: Color, size: float, time: float, glow: bool) -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if glow else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	material.roughness = 1.0
	var ball := MeshInstance3D.new()
	ball.mesh = _puff_mesh
	ball.material_override = material
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ball)
	ball.global_position = at
	ball.scale = Vector3.ONE * size * 0.3
	var tween := ball.create_tween().set_parallel()
	tween.tween_property(ball, "scale", Vector3.ONE * size, time).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(material, "albedo_color:a", 0.0, time)
	tween.chain().tween_callback(ball.queue_free)


func _light_flash(at: Vector3, light_range: float, energy: float, time: float) -> void:
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.65, 0.3)
	light.omni_range = light_range
	light.light_energy = energy
	add_child(light)
	light.global_position = at
	var tween := light.create_tween()
	tween.tween_property(light, "light_energy", 0.0, time)
	tween.tween_callback(light.queue_free)


## Plays a sound at a point, after `delay` seconds (sound takes time to come from far away).
func _sound(at: Vector3, stream: AudioStream, volume := 0.0, pitch := 1.0, delay := 0.0) -> void:
	if delay > 0.05:
		get_tree().create_timer(delay).timeout.connect(func() -> void:
			if active:
				_sound(at, stream, volume, pitch))
		return
	var audio := AudioStreamPlayer3D.new()
	audio.stream = stream
	audio.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	audio.volume_db = volume
	audio.max_db = 6.0
	audio.pitch_scale = pitch * randf_range(0.96, 1.04)
	add_child(audio)
	audio.global_position = at
	audio.finished.connect(audio.queue_free)
	audio.play()


func _tracer_material(color: Color) -> StandardMaterial3D:
	if not _tracer_materials.has(color):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = color
		_tracer_materials[color] = material
	return _tracer_materials[color]


# --- Texts ---

func _message(text: String, seconds := 5.0) -> void:
	_message_text = text
	_message_clock = seconds
	_ui_clock = 0.0


func _loaded_name() -> String:
	return String(TankRound.AMMO[_chamber].name) if _chamber != "" else "nothing"


func _gun_state() -> String:
	if _lost_clock > 0.0:
		return "KNOCKED OUT"
	if _ramming:
		return "RAMMING"
	if _breech_open:
		return "BREECH OPEN: loader, push a round in"
	if _chamber == "":
		return "NOT LOADED: loader, open the breech"
	if _chamber_spent:
		return "FIRED: loader, open the breech"
	var text := "%s LOADED · %s" % [_loaded_name(), "SICHER (safe)" if _safe else "FEUER: ready"]
	if _chamber != _scale:
		text += " · drum set for %s!" % TankRound.AMMO[_scale].name
	return text


func _turret_clock() -> String:
	var angle := -rad_to_deg(_turret.rotation.y)
	var hour := int(round(angle / 30.0))
	if hour <= 0:
		hour += 12
	return "%d o'clock" % hour


func _update_texts() -> void:
	var message := _message_text if _message_clock > 0.0 else ""
	var info := "Drum: %s · %s · turret %s\n%s" % [TankRound.AMMO[_scale].name, "2.5x" if _zoom == 0 else "5x",
			_turret_clock(), _gun_state()]
	_sight.set_text("%d m" % int(round(_range)), info, message, PC_HELP if player.desktop_mode else "")
	var header := "TIGER %d%%   WAVE %d   KILLS %d   HITS %d / %d" % [int(_tiger_hp), _wave, _kills, _hits, _shots]
	_board.text = "%s\nBREECH %s · SAFETY %s\n%s\n%s" % [header, "OPEN" if _breech_open else "CLOSED",
			"SICHER" if _safe else "FEUER", _gun_state(), message]
	for i in _rack_labels.size():
		var kind := TankRound.ORDER[i]
		var data: Dictionary = TankRound.AMMO[kind]
		_rack_labels[i].text = "%s  %s\nhull: %d" % [data.name, data.kind, int(_stock[kind])]
	_clock_label.text = "TURRET %s   GUN %.1f°" % [_turret_clock(), rad_to_deg(_elevation)]
	var station := "GUNNER" if _station == "gunner" else "LOADER"
	var status := "%s\n%s · %s" % [header, station, _gun_state()]
	if player.desktop_mode and _station == "loader":
		status += "\nE: rack / breech lever / safety · Tab: gunner"
	player.set_status(status)


func _update_prompts() -> void:
	_lever_control.prompt = "Close the breech" if _breech_open else "Open the breech (lever)"
	_safety_control.prompt = "Safety to FEUER (fire)" if _safe else "Safety to SICHER (safe)"
	if _chamber_control:
		var holding := player.right_hand.held is TankRound
		if not holding:
			_chamber_control.prompt = "Chamber: take a round from the rack first"
		elif not _breech_open:
			_chamber_control.prompt = "Chamber: open the breech first"
		elif _chamber != "":
			_chamber_control.prompt = "Chamber already loaded"
		else:
			_chamber_control.prompt = "Load the round"


func _looking_at(point: Vector3, radius: float, reach := 2.6) -> bool:
	var cam := player.camera.global_transform
	var forward := -cam.basis.z
	var to := point - cam.origin
	var along := to.dot(forward)
	if along < 0.1 or along > reach:
		return false
	return (to - forward * along).length() < radius


# --- Building: world ---

func _build_world() -> void:
	_paint = LevelBuilder.color_material(Color(0.6, 0.53, 0.35), 0.85)
	_steel_material = LevelBuilder.color_material(Color(0.33, 0.34, 0.33), 0.5)
	_steel_material.metallic = 0.6
	_dark_material = LevelBuilder.color_material(Color(0.12, 0.12, 0.11), 0.9)
	_ivory = LevelBuilder.color_material(Color(0.86, 0.83, 0.74), 0.8)
	_ivory.cull_mode = BaseMaterial3D.CULL_DISABLED
	_brass = LevelBuilder.color_material(Color(0.74, 0.58, 0.27), 0.35)
	_brass.metallic = 0.8
	_lamp_safe = LevelBuilder.color_material(Color(1.0, 0.15, 0.1), 0.4, 2.5)
	_lamp_fire = LevelBuilder.color_material(Color(0.2, 1.0, 0.3), 0.4, 2.5)
	_puff_mesh = SphereMesh.new()
	_puff_mesh.radius = 0.5
	_puff_mesh.height = 1.0
	_puff_mesh.radial_segments = 10
	_puff_mesh.rings = 5
	_streak_mesh = BoxMesh.new()
	_streak_mesh.size = Vector3.ONE
	_build_terrain()
	_build_tiger()
	_build_interior()
	_build_gun()
	_build_stations()
	_build_rack()
	_sight = TankSight.new()
	_sight.name = "GunnerSight"
	_sight.position = GUNNER_HEAD + Vector3(0.0, 0.0, -0.13)
	_turret.add_child(_sight)
	_sight.objective = _objective


func _build_terrain() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1943
	var grass := LevelBuilder.color_material(Color(0.33, 0.39, 0.22), 0.95)
	var earth := LevelBuilder.color_material(Color(0.4, 0.33, 0.24), 0.95)
	LevelBuilder.block(self, Vector3(9000.0, 1.0, 9000.0), Vector3(0.0, -0.5, -2500.0), grass)

	# Fields in different colours: they help to judge distance.
	var field_colors := [Color(0.62, 0.56, 0.3), Color(0.36, 0.29, 0.21), Color(0.38, 0.45, 0.24), Color(0.26, 0.33, 0.18)]
	var fields: Array[Transform3D] = []
	var colors: Array[Color] = []
	for i in 46:
		var size := Vector3(rng.randf_range(80.0, 320.0), 1.0, rng.randf_range(80.0, 320.0))
		var at := Vector3(rng.randf_range(-1600.0, 1600.0), 0.1, rng.randf_range(-3200.0, -60.0))
		fields.append(Transform3D(Basis(Vector3.UP, rng.randf_range(-0.3, 0.3)).scaled_local(size), at))
		colors.append(field_colors[i % field_colors.size()])
	var field_mesh := BoxMesh.new()
	field_mesh.size = Vector3(1.0, 0.02, 1.0)
	_multimesh(field_mesh, fields, colors, 0.95)

	# Our firing position: an earth bank in front of the Tiger hides its hull.
	LevelBuilder.block(self, Vector3(9.0, 1.3, 3.0), Vector3(0.0, 0.65, -5.4), earth)
	LevelBuilder.block(self, Vector3(12.0, 0.7, 3.0), Vector3(0.0, 0.35, -7.6), earth)

	# Hedgerows on low banks: enemy tanks hide behind these with only the turret showing.
	var bushes: Array[Transform3D] = []
	for row in 16:
		var z := -lerpf(450.0, 1650.0, float(row) / 15.0) + rng.randf_range(-40.0, 40.0)
		var x := rng.randf_range(-750.0, 750.0)
		var length := rng.randf_range(30.0, 60.0)
		LevelBuilder.block(self, Vector3(length, 1.4, 3.0), Vector3(x, 0.7, z), earth)
		var count := int(length / 5.0)
		for b in count:
			if rng.randf() < 0.3:
				continue
			var bx := x - length * 0.5 + (float(b) + 0.5) * length / float(count)
			var scale := Vector3(rng.randf_range(2.2, 3.2), rng.randf_range(1.6, 2.6), rng.randf_range(2.0, 2.8))
			bushes.append(Transform3D(Basis.IDENTITY.scaled(scale), Vector3(bx, 1.5, z + rng.randf_range(-0.6, 0.6))))
		for offset: float in [-0.3, 0.0, 0.3]:
			_cover.append({"pos": Vector3(x + offset * length, 0.0, z - 1.5), "taken": false})

	# Woods along the horizon and a few copses.
	var trunks: Array[Transform3D] = []
	var crowns: Array[Transform3D] = []
	var spots: Array[Vector3] = []
	for i in 520:
		spots.append(Vector3(rng.randf_range(-2600.0, 2600.0), 0.0, rng.randf_range(-3300.0, -2750.0)))
	for copse in 7:
		var center := Vector3(rng.randf_range(-1300.0, 1300.0), 0.0, rng.randf_range(-2500.0, -900.0))
		for i in 22:
			spots.append(center + Vector3(rng.randf_range(-35.0, 35.0), 0.0, rng.randf_range(-25.0, 25.0)))
	for spot in spots:
		var height := rng.randf_range(10.0, 17.0)
		trunks.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.0, height * 0.4, 1.0)), spot + Vector3.UP * height * 0.2))
		var width := rng.randf_range(2.6, 4.0)
		crowns.append(Transform3D(Basis.IDENTITY.scaled(Vector3(width, height * 0.75, width)), spot + Vector3.UP * height * 0.62))
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.25
	trunk_mesh.bottom_radius = 0.3
	trunk_mesh.height = 1.0
	trunk_mesh.radial_segments = 6
	trunk_mesh.material = LevelBuilder.color_material(Color(0.25, 0.2, 0.15), 0.95)
	_multimesh(trunk_mesh, trunks)
	var crown_mesh := CylinderMesh.new()
	crown_mesh.top_radius = 0.0
	crown_mesh.bottom_radius = 1.0
	crown_mesh.height = 1.0
	crown_mesh.radial_segments = 8
	crown_mesh.material = LevelBuilder.color_material(Color(0.16, 0.25, 0.13), 0.95)
	_multimesh(crown_mesh, crowns)
	var bush_mesh := SphereMesh.new()
	bush_mesh.radius = 0.5
	bush_mesh.height = 1.0
	bush_mesh.radial_segments = 8
	bush_mesh.rings = 4
	bush_mesh.material = LevelBuilder.color_material(Color(0.2, 0.3, 0.14), 0.95)
	_multimesh(bush_mesh, bushes)

	# A village by the road.
	var wall := LevelBuilder.color_material(Color(0.72, 0.68, 0.6), 0.9)
	var roof := LevelBuilder.color_material(Color(0.48, 0.22, 0.16), 0.85)
	LevelBuilder.visual_box(self, Vector3(6000.0, 0.05, 7.0), Vector3(0.0, 0.14, -1300.0), LevelBuilder.color_material(Color(0.5, 0.43, 0.32), 0.95))
	for house in 10:
		var at := Vector3(-320.0 + rng.randf_range(-90.0, 90.0), 0.0, -1300.0 + (14.0 if house % 2 == 0 else -14.0) + rng.randf_range(-4.0, 4.0))
		at.x += float(house) * 18.0
		var size := Vector3(rng.randf_range(6.0, 9.0), rng.randf_range(3.5, 5.0), rng.randf_range(7.0, 10.0))
		var ruined := rng.randf() < 0.3
		if ruined:
			size.y *= 0.5
		LevelBuilder.block(self, size, at + Vector3.UP * size.y * 0.5, wall)
		if not ruined:
			var prism := PrismMesh.new()
			prism.size = Vector3(size.x + 0.6, 2.6, size.z + 0.6)
			var top := MeshInstance3D.new()
			top.mesh = prism
			top.material_override = roof
			top.position = at + Vector3.UP * (size.y + 1.3)
			add_child(top)

	# Hills far away, a little hazy.
	var hill := LevelBuilder.color_material(Color(0.38, 0.45, 0.4), 1.0)
	for i in 7:
		var mound := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radial_segments = 24
		sphere.rings = 10
		mound.mesh = sphere
		mound.material_override = hill
		mound.position = Vector3(rng.randf_range(-3500.0, 3500.0), -40.0, rng.randf_range(-4600.0, -3700.0))
		mound.scale = Vector3(rng.randf_range(700.0, 1300.0), rng.randf_range(120.0, 260.0), rng.randf_range(300.0, 500.0))
		add_child(mound)


func _multimesh(mesh: Mesh, transforms: Array[Transform3D], colors: Array[Color] = [], roughness := 0.9) -> void:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = not colors.is_empty()
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for i in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
		if multimesh.use_colors:
			multimesh.set_instance_color(i, colors[i])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	if multimesh.use_colors:
		var material := StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.roughness = roughness
		instance.material_override = material
	add_child(instance)


# --- Building: the Tiger ---

func _build_tiger() -> void:
	_hull = Node3D.new()
	_hull.name = "Tiger"
	add_child(_hull)
	# Hull armour: enemy rounds hit these plates (thickness in mm, real Tiger I values).
	_tiger_plate(_hull, "driver's front plate", Vector3(0.0, 1.45, -3.08), Vector3(3.3, 0.82, 0.1), 0.0, 9.0, 100.0, _paint)
	_tiger_plate(_hull, "nose plate", Vector3(0.0, 0.78, -3.0), Vector3(1.9, 0.72, 0.1), 0.0, -24.0, 100.0, _paint)
	_tiger_plate(_hull, "hull rear", Vector3(0.0, 1.2, 3.1), Vector3(3.3, 1.35, 0.1), 180.0, 8.0, 80.0, _paint)
	for side: float in [-1.0, 1.0]:
		_tiger_plate(_hull, "hull side", Vector3(side * 1.72, 1.45, 0.0), Vector3(6.1, 0.8, 0.1), -90.0 * side, 0.0, 80.0, _paint)
		_tiger_plate(_hull, "lower hull side", Vector3(side * 0.95, 0.75, 0.0), Vector3(5.8, 0.6, 0.1), -90.0 * side, 0.0, 60.0, _dark_material)
		_tiger_plate(_hull, "track", Vector3(side * 1.42, 0.55, 0.0), Vector3(0.72, 1.05, 6.2), 0.0, 0.0, 25.0, _dark_material)
		# Interleaved road wheels.
		for i in 8:
			for layer in 2:
				var wheel := LevelBuilder.cylinder(_hull, 0.4, 0.1, Vector3.ZERO, _paint if layer == 0 else _dark_material, false)
				wheel.rotation.z = PI * 0.5
				wheel.position = Vector3(side * (1.8 - layer * 0.14), 0.45, -2.45 + i * 0.7 + layer * 0.35)
	# Hull roof, open where the turret sits.
	_tiger_plate(_hull, "hull roof", Vector3(0.0, 1.85, -2.05), Vector3(3.44, 2.1, 0.06), 0.0, 90.0, 25.0, _paint)
	_tiger_plate(_hull, "engine deck", Vector3(0.0, 1.85, 2.05), Vector3(3.44, 2.1, 0.06), 0.0, 90.0, 25.0, _paint)
	for side: float in [-1.0, 1.0]:
		_tiger_plate(_hull, "hull roof", Vector3(side * 1.33, 1.85, 0.0), Vector3(0.78, 2.0, 0.06), 0.0, 90.0, 25.0, _paint)

	_turret = Node3D.new()
	_turret.name = "Turret"
	_turret.position = Vector3(0.0, 1.85, 0.0)
	_hull.add_child(_turret)
	_tiger_plate(_turret, "turret front", Vector3(0.0, 0.45, -1.1), Vector3(2.24, 0.9, 0.1), 0.0, 0.0, 100.0, _paint)
	_lining(Vector3(0.0, 0.45, -1.03), Vector3(2.1, 0.88, 0.02), 0.0)
	for side: float in [-1.0, 1.0]:
		_tiger_plate(_turret, "turret side", Vector3(side * 1.12, 0.45, -0.475), Vector3(1.25, 0.9, 0.1), -90.0 * side, 0.0, 80.0, _paint)
		_lining(Vector3(side * 1.05, 0.45, -0.475), Vector3(1.2, 0.88, 0.02), -90.0 * side)
	# The horseshoe-shaped turret rear, in segments.
	var segments := 10
	for i in segments:
		var a0 := PI * float(i) / float(segments)
		var a1 := PI * float(i + 1) / float(segments)
		var p0 := _horseshoe(a0, 0.0)
		var p1 := _horseshoe(a1, 0.0)
		var middle := (a0 + a1) * 0.5
		var normal := Vector3(cos(middle) / 1.12, 0.0, sin(middle) / 1.25).normalized()
		var yaw := rad_to_deg(atan2(-normal.x, -normal.z))
		var zone := "turret side" if absf(normal.x) > 0.6 else "turret rear"
		_tiger_plate(_turret, zone, (p0 + p1) * 0.5 + Vector3.UP * 0.45, Vector3(p0.distance_to(p1) + 0.03, 0.9, 0.1),
				yaw, 0.0, 80.0, _paint)
		var q0 := _horseshoe(a0, 0.07)
		var q1 := _horseshoe(a1, 0.07)
		_lining((q0 + q1) * 0.5 + Vector3.UP * 0.45, Vector3(q0.distance_to(q1) + 0.03, 0.88, 0.02), yaw)
	# Turret roof.
	_tiger_plate(_turret, "turret roof", Vector3(0.0, 0.92, -0.475), Vector3(2.24, 1.25, 0.06), 0.0, 90.0, 25.0, _paint)
	_tiger_plate(_turret, "turret roof", Vector3(0.0, 0.92, 0.5), Vector3(1.6, 0.9, 0.06), 0.0, 90.0, 25.0, null)
	var rear_roof := LevelBuilder.cylinder(_turret, 1.0, 0.06, Vector3(0.0, 0.92, 0.1), _paint, false)
	rear_roof.scale = Vector3(1.12, 1.0, 1.25)
	var roof_lining := LevelBuilder.cylinder(_turret, 1.0, 0.02, Vector3(0.0, 0.88, 0.1), _ivory, false)
	roof_lining.scale = Vector3(1.05, 1.0, 1.18)
	_lining(Vector3(0.0, 0.88, -0.475), Vector3(2.1, 1.2, 0.02), 0.0, 90.0)
	# Commander's cupola (rear left) and the loader's hatch.
	LevelBuilder.cylinder(_turret, 0.34, 0.26, Vector3(-0.55, 1.05, 0.6), _paint, false)
	LevelBuilder.cylinder(_turret, 0.3, 0.08, Vector3(-0.55, 1.1, 0.6), _dark_material, false)
	LevelBuilder.cylinder(_turret, 0.28, 0.04, Vector3(0.5, 0.96, -0.3), _paint, false)


## A point on the horseshoe-shaped turret wall (angle 0 = right, PI/2 = rear), `inset` inwards.
func _horseshoe(angle: float, inset: float) -> Vector3:
	return Vector3((1.12 - inset) * cos(angle), 0.0, 0.1 + (1.25 - inset) * sin(angle))


## One plate of our own armour. Enemy rounds that hit it are worked out from its thickness.
func _tiger_plate(parent: Node3D, zone: String, center: Vector3, size: Vector3, yaw: float, slope: float, mm: float,
		material: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = center
	body.rotation = Vector3(deg_to_rad(slope), deg_to_rad(yaw), 0.0)
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	if material:
		var mesh := BoxMesh.new()
		mesh.size = size
		var visual := MeshInstance3D.new()
		visual.mesh = mesh
		visual.material_override = material
		body.add_child(visual)
	body.set_meta("tiger_mm", mm)
	body.set_meta("zone", zone)
	parent.add_child(body)
	return body


## Ivory paint on the inside of the turret walls.
func _lining(center: Vector3, size: Vector3, yaw: float, slope := 0.0) -> void:
	var panel := LevelBuilder.visual_box(_turret, size, center, _ivory)
	panel.rotation = Vector3(deg_to_rad(slope), deg_to_rad(yaw), 0.0)
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_interior() -> void:
	# Turret platform (turns with the turret) and the basket posts.
	var platform := StaticBody3D.new()
	platform.position = Vector3(0.0, -1.25, 0.0)
	var shape := CylinderShape3D.new()
	shape.radius = 0.92
	shape.height = 0.05
	var collision := CollisionShape3D.new()
	collision.shape = shape
	platform.add_child(collision)
	_turret.add_child(platform)
	LevelBuilder.cylinder(platform, 0.92, 0.05, Vector3.ZERO, _dark_material, false)
	# (None on the right front, where the ready rack is.)
	for angle: float in [PI * 0.35, PI * 0.65, PI * 1.2, PI * 1.55]:
		LevelBuilder.cylinder(_turret, 0.02, 1.25, Vector3(cos(angle) * 0.9, -0.62, sin(angle) * 0.9), _steel_material, false)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.9
	torus.outer_radius = 0.98
	torus.rings = 32
	torus.ring_segments = 6
	ring.mesh = torus
	ring.material_override = _steel_material
	_turret.add_child(ring)

	# Hull interior around the turret (does not turn): ivory walls, floor and ammunition bins.
	for side: float in [-1.0, 1.0]:
		var wall := LevelBuilder.visual_box(_hull, Vector3(0.02, 1.3, 5.9), Vector3(side * 1.64, 1.2, 0.0), _ivory)
		wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		LevelBuilder.visual_box(_hull, Vector3(0.45, 0.5, 3.2), Vector3(side * 1.36, 1.3, 0.0), LevelBuilder.color_material(Color(0.3, 0.32, 0.27), 0.9))
		for i in 10:
			var base := LevelBuilder.cylinder(_hull, 0.06, 0.02, Vector3(side * 1.12, 1.18 + (i % 2) * 0.18, -1.4 + floorf(i / 2.0) * 0.7), _brass, false)
			base.rotation.z = PI * 0.5
	LevelBuilder.visual_box(_hull, Vector3(3.2, 0.05, 5.9), Vector3(0.0, 0.5, 0.0), _dark_material)
	LevelBuilder.visual_box(_hull, Vector3(3.2, 1.3, 0.02), Vector3(0.0, 1.2, -2.95), _ivory)
	LevelBuilder.visual_box(_hull, Vector3(3.2, 1.3, 0.02), Vector3(0.0, 1.2, 2.2), _dark_material)

	_interior_light = OmniLight3D.new()
	_interior_light.light_color = Color(1.0, 0.86, 0.66)
	_interior_light.light_energy = 0.9
	_interior_light.omni_range = 3.5
	_interior_light.position = Vector3(0.1, 0.75, 0.25)
	_turret.add_child(_interior_light)
	var hull_light := OmniLight3D.new()
	hull_light.light_color = Color(1.0, 0.86, 0.66)
	hull_light.light_energy = 0.35
	hull_light.omni_range = 3.0
	hull_light.position = Vector3(0.0, 1.3, 0.0)
	_hull.add_child(hull_light)


func _build_gun() -> void:
	_gun = Node3D.new()
	_gun.name = "Gun"
	_gun.position = TRUNNION
	_turret.add_child(_gun)
	# Outside: the mantlet and the long 8.8 cm barrel with its muzzle brake.
	_tiger_plate(_gun, "gun mantlet", Vector3(0.0, 0.0, -0.24), Vector3(1.05, 0.72, 0.26), 0.0, 0.0, 120.0, _paint)
	var barrel := MeshInstance3D.new()
	var barrel_mesh := CylinderMesh.new()
	barrel_mesh.top_radius = 0.11
	barrel_mesh.bottom_radius = 0.09
	barrel_mesh.height = 4.63
	barrel_mesh.radial_segments = 16
	barrel.mesh = barrel_mesh
	barrel.rotation.x = PI * 0.5
	barrel.position.z = -2.685
	barrel.material_override = _paint
	barrel.layers = TankSight.OWN_TANK_LAYER
	_gun.add_child(barrel)
	for z: float in [-5.08, -5.3]:
		var baffle := LevelBuilder.cylinder(_gun, 0.17, 0.14, Vector3(0.0, 0.0, z), _dark_material, false) as MeshInstance3D
		baffle.rotation.x = PI * 0.5
		baffle.layers = TankSight.OWN_TANK_LAYER
	_muzzle = Node3D.new()
	_muzzle.position.z = MUZZLE_Z
	_gun.add_child(_muzzle)
	_flash = OmniLight3D.new()
	_flash.light_color = Color(1.0, 0.6, 0.25)
	_flash.omni_range = 18.0
	_flash.light_energy = 0.0
	_muzzle.add_child(_flash)
	# The sight's objective: beside the gun, tilted by the range drum.
	_objective = Node3D.new()
	_objective.name = "SightObjective"
	_objective.position = Vector3(-0.42, 0.5, -1.52)
	_turret.add_child(_objective)

	# Inside: everything that recoils (breech ring, breech block, lever).
	_recoil = Node3D.new()
	_recoil.name = "RecoilingParts"
	_gun.add_child(_recoil)
	var inner := LevelBuilder.cylinder(_recoil, 0.12, 0.85, Vector3(0.0, 0.0, 0.12), _steel_material, false)
	inner.rotation.x = PI * 0.5
	LevelBuilder.visual_box(_recoil, Vector3(0.5, 0.13, 0.5), Vector3(0.0, 0.195, 0.79), _steel_material)
	for side: float in [-1.0, 1.0]:
		LevelBuilder.visual_box(_recoil, Vector3(0.1, 0.7, 0.5), Vector3(side * 0.2, -0.13, 0.79), _steel_material)
	LevelBuilder.visual_box(_recoil, Vector3(0.5, 0.08, 0.5), Vector3(0.0, -0.44, 0.79), _steel_material)
	var chamber := LevelBuilder.cylinder(_recoil, 0.085, 0.02, Vector3(0.0, 0.0, 0.56), LevelBuilder.color_material(Color(0.02, 0.02, 0.02)), false)
	chamber.rotation.x = PI * 0.5
	var mouth_ring := MeshInstance3D.new()
	var mouth_torus := TorusMesh.new()
	mouth_torus.inner_radius = 0.075
	mouth_torus.outer_radius = 0.095
	mouth_ring.mesh = mouth_torus
	mouth_ring.rotation.x = PI * 0.5
	mouth_ring.position = Vector3(0.0, 0.0, 1.03)
	mouth_ring.material_override = _brass
	_recoil.add_child(mouth_ring)
	_block = Node3D.new()
	_block.name = "BreechBlock"
	_recoil.add_child(_block)
	LevelBuilder.visual_box(_block, Vector3(0.3, 0.26, 0.42), Vector3(0.0, 0.0, 0.79), LevelBuilder.color_material(Color(0.45, 0.46, 0.45), 0.35))
	LevelBuilder.visual_box(_block, Vector3(0.08, 0.05, 0.02), Vector3(0.0, 0.0, 1.01), _dark_material)
	_lever = Node3D.new()
	_lever.name = "BreechLever"
	_lever.position = Vector3(0.27, -0.02, 0.95)
	_lever.rotation.x = 0.35
	_recoil.add_child(_lever)
	LevelBuilder.visual_box(_lever, Vector3(0.035, 0.32, 0.035), Vector3(0.0, 0.15, 0.0), _steel_material)
	var knob := LevelBuilder.cylinder(_lever, 0.035, 0.1, Vector3(0.0, 0.3, 0.0), LevelBuilder.color_material(Color(0.15, 0.1, 0.06), 0.6), false)
	knob.rotation.z = PI * 0.5

	# The cradle (does not recoil): recoil cylinders and the recoil guard with the case bag.
	for at: Vector3 in [Vector3(0.0, 0.31, 0.1), Vector3(-0.17, -0.3, 0.1)]:
		var cylinder := LevelBuilder.cylinder(_gun, 0.07, 1.0, at, _steel_material, false)
		cylinder.rotation.x = PI * 0.5
	LevelBuilder.visual_box(_gun, Vector3(0.03, 0.46, 0.95), Vector3(-0.28, -0.08, 1.5), _steel_material)
	LevelBuilder.visual_box(_gun, Vector3(0.03, 0.03, 0.95), Vector3(-0.28, 0.16, 1.5), _steel_material)
	for side: float in [-1.0, 1.0]:
		LevelBuilder.visual_box(_gun, Vector3(0.03, 0.03, 0.95), Vector3(side * 0.22, -0.33, 1.5), _steel_material)
	LevelBuilder.visual_box(_gun, Vector3(0.5, 0.05, 0.05), Vector3(0.0, -0.33, 1.97), _steel_material)
	LevelBuilder.visual_box(_gun, Vector3(0.42, 0.26, 0.34), Vector3(0.0, -0.47, 1.78), LevelBuilder.color_material(Color(0.42, 0.37, 0.27), 1.0))
	LevelBuilder.visual_box(_gun, Vector3(0.05, 0.3, 0.42), Vector3(-0.32, -0.2, 0.3), _dark_material)

	# Loader's safety lever and lamp on the right rail of the recoil guard.
	_safety = Node3D.new()
	_safety.name = "Safety"
	_safety.position = Vector3(0.24, -0.27, 1.2)
	_gun.add_child(_safety)
	LevelBuilder.visual_box(_safety, Vector3(0.025, 0.14, 0.025), Vector3(0.0, 0.07, 0.0), LevelBuilder.color_material(Color(0.7, 0.12, 0.08), 0.5))
	LevelBuilder.visual_box(_gun, Vector3(0.07, 0.05, 0.12), Vector3(0.24, -0.3, 1.2), _dark_material)
	_safety_lamp = LevelBuilder.visual_box(_gun, Vector3(0.04, 0.04, 0.04), Vector3(0.24, -0.27, 1.05), _lamp_safe)
	_safety_label = LevelBuilder.label(_gun, "SICHER", Vector3(0.24, -0.15, 1.24), 0.0012, false, 32)

	_lever_control = CarControl.make(knob, Vector3(0.1, 0.12, 0.1), Vector3.ZERO, "Open the breech (lever)")
	_lever_control.on_grab = func(hand: VRHand) -> void:
		_lever_start = _gun.global_transform.affine_inverse() * hand.hold_point.global_position
	_lever_control.on_click = _toggle_breech
	_controls.append(_lever_control)
	_safety_control = CarControl.make(_safety, Vector3(0.1, 0.18, 0.12), Vector3(0.0, 0.07, 0.0), "Safety to FEUER (fire)")
	_safety_control.on_grab = func(_hand: VRHand) -> void:
		_toggle_safety()
	_safety_control.on_click = _toggle_safety
	_controls.append(_safety_control)
	_set_safe(true, false)


func _build_stations() -> void:
	_gunner_seat = Node3D.new()
	_gunner_seat.name = "GunnerSeat"
	_gunner_seat.position = GUNNER_HEAD
	_turret.add_child(_gunner_seat)
	_loader_seat = Node3D.new()
	_loader_seat.name = "LoaderPosition"
	_loader_seat.position = LOADER_HEAD
	_loader_seat.rotation.y = deg_to_rad(18.0)
	_turret.add_child(_loader_seat)

	# Gunner: seat, sight housing with brow pad, the two handwheels, turret position readout.
	LevelBuilder.visual_box(_turret, Vector3(0.36, 0.06, 0.34), GUNNER_HEAD + Vector3(0.0, -0.75, 0.12), _dark_material)
	LevelBuilder.visual_box(_turret, Vector3(0.34, 0.4, 0.05), GUNNER_HEAD + Vector3(0.0, -0.5, 0.32), _dark_material)
	LevelBuilder.visual_box(_turret, Vector3(0.11, 0.13, 0.42), Vector3(-0.5, 0.33, -0.98), _dark_material)
	LevelBuilder.visual_box(_turret, Vector3(0.18, 0.04, 0.05), GUNNER_HEAD + Vector3(0.0, 0.085, -0.13), LevelBuilder.color_material(Color(0.2, 0.13, 0.08), 0.8))
	var traverse := _handwheel(Vector3(-0.66, -0.12, -0.6), false, 0.12, "Traverse handwheel (A / D)")
	_traverse_wheel = traverse[0]
	_traverse_control = traverse[1]
	var elevation := _handwheel(Vector3(-0.27, -0.06, -0.52), true, 0.11, "Elevation handwheel (W / S)")
	_elevation_wheel = elevation[0]
	_elevation_control = elevation[1]
	# Firing trigger on the elevation handwheel's grip.
	LevelBuilder.visual_box(_elevation_wheel, Vector3(0.02, 0.03, 0.02), Vector3(0.11, -0.03, 0.07), _lamp_safe)
	_clock_label = LevelBuilder.label(_turret, "", Vector3(-0.55, 0.43, -0.78), 0.0009, false, 32)
	_clock_label.modulate = Color(1.0, 0.82, 0.45)
	var gunner_help := LevelBuilder.label(_turret, VR_GUNNER_HELP, Vector3(-0.98, 0.42, -0.45), 0.0011, false, 32)
	gunner_help.rotation.y = PI * 0.5

	# Loader: status board and instructions on the right wall.
	_board = LevelBuilder.label(_turret, "", Vector3(1.0, 0.58, 0.25), 0.0012, false, 32)
	_board.rotation.y = -PI * 0.5
	_board.width = 900.0
	_board.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var loader_help := LevelBuilder.label(_turret, VR_LOADER_HELP, Vector3(1.0, 0.25, 0.75), 0.0011, false, 32)
	loader_help.rotation.y = -PI * 0.5
	if player.desktop_mode:
		var mouth := Node3D.new()
		mouth.position = CHAMBER_MOUTH + Vector3(0.0, 0.0, 0.1)
		_recoil.add_child(mouth)
		_chamber_control = CarControl.make(mouth, Vector3(0.3, 0.3, 0.2), Vector3.ZERO, "Load the round")
		_chamber_control.on_click = func() -> void:
			_message("Loader: pick a round from the rack (E), then look here and press E", 4.0)
		_controls.append(_chamber_control)


## A handwheel in the turret. Returns [the spinning part, its grip control].
func _handwheel(center: Vector3, axis_x: bool, radius: float, prompt: String) -> Array:
	var anchor := Node3D.new()
	anchor.position = center
	if axis_x:
		anchor.rotation.y = PI * 0.5
	_turret.add_child(anchor)
	var spinner := Node3D.new()
	anchor.add_child(spinner)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.012
	torus.outer_radius = radius + 0.012
	torus.rings = 24
	torus.ring_segments = 8
	ring.mesh = torus
	ring.rotation.x = PI * 0.5
	ring.material_override = _steel_material
	spinner.add_child(ring)
	for i in 3:
		var angle := TAU * float(i) / 3.0
		var spoke := LevelBuilder.visual_box(spinner, Vector3(radius, 0.014, 0.014), Vector3(cos(angle), sin(angle), 0.0) * radius * 0.5, _steel_material)
		spoke.rotation.z = angle
	var handle := LevelBuilder.cylinder(spinner, 0.014, 0.09, Vector3(radius, 0.0, 0.045), _dark_material, false)
	handle.rotation.x = PI * 0.5
	var control := CarControl.make(anchor, Vector3(radius * 2.0 + 0.08, radius * 2.0 + 0.08, 0.12), Vector3.ZERO, prompt)
	control.on_click = func() -> void:
		_message("Gunner: use %s" % prompt.get_slice("(", 1).trim_suffix(")"), 2.0)
	_controls.append(control)
	return [spinner, control]


func _build_rack() -> void:
	# Ready rack on the right of the loader: one row per kind of round, two rounds per row.
	for end_z: float in [-0.6, 0.4]:
		LevelBuilder.visual_box(_turret, Vector3(0.34, 0.7, 0.03), Vector3(0.79, -0.33, end_z), _dark_material)
	for row in TankRound.ORDER.size():
		var y := -0.55 + row * 0.15
		LevelBuilder.visual_box(_turret, Vector3(0.34, 0.015, 1.0), Vector3(0.79, y - 0.078, -0.1), _steel_material)
		for column in 2:
			var slot := {"ammo": TankRound.ORDER[row], "pos": Vector3(0.86 - column * 0.14, y, -0.1), "round": null, "refill": 0.0}
			_slots.append(slot)
			_fill_slot(slot)
		var label := LevelBuilder.label(_turret, "", Vector3(0.6, y, -0.5), 0.0009, false, 32)
		label.rotation.y = -PI * 0.5
		label.modulate = Color(1.0, 0.9, 0.7)
		_rack_labels.append(label)
