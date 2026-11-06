class_name Car
extends VehicleBody3D
## A car you can drive (sedan, pickup truck, van or supercar), built in code by CarBuilder.
##
## VR: open the driver door by its handle, stand next to it and press A / X with an empty hand.
## Grip the steering wheel with one or both hands and turn it. Right trigger = gas,
## left trigger = brake. Gear lever and handbrake are between the seats: grab and move them.
## While holding the wheel: right B / A = shift up / down (paddles), left X = horn,
## left Y = handbrake (hold). Manual: left stick down = clutch. Both sticks in = flip the car.
## Poke the dashboard buttons: engine start, lights, hazards, indicators, auto / manual.
## Get out: open the door from inside (inner handle) and press A / X with an empty hand.
##
## PC: X get in / out, W / S gas / brake, A / D steer, Space handbrake, R / F shift up / down,
## C clutch, I engine, L lights, H horn, , / . indicators, K hazards, M auto / manual,
## Backspace flip. Look at a handle or button and press E to use it.

signal note(text: String)

## Steering wheel turns this many times more than the road wheels.
const STEER_RATIO := 15.0
const LEVER_X := 0.055
const LEVER_Z := 0.065
const COLUMNS := [-1.5, -0.5, 0.5, 1.5]
const AUTO_POSITIONS := {"P": -1.0, "R": -0.33, "N": 0.33, "D": 1.0}

var type := "sedan"
var spec: Dictionary
var parts: Dictionary
var manual := false
## The player sitting in the driver's seat.
var driver: XRPlayer = null
## The player who can get in (set by car mode).
var player: XRPlayer = null
## Optional: returns where to put the car back on its wheels. Called with the car.
var reset_provider := Callable()

var engine_on := false
var rpm := 0.0
## -1 reverse, 0 neutral, 1.. forward gears.
var gear := 0
## Automatic: "P", "R", "N" or "D".
var selector := "P"
var throttle := 0.0
var brake_input := 0.0
var clutch_pedal := 0.0
var handbrake_lever := 0.0
var handbrake_hold := false
var steer := 0.0
var wheel_angle := 0.0
var speed := 0.0
var lights_on := false
var hazard := false
var indicator := 0
var horn_on := false
var installed_upgrades: Array[String] = []
var _torque_multiplier := 1.0
var _grip_multiplier := 1.0
var _brake_multiplier := 1.0

var seat: Node3D
var _front_wheels: Array[VehicleWheel3D] = []
var _rear_wheels: Array[VehicleWheel3D] = []
var _controls: Array[CarControl] = []
var _opening_controls: Array = []
var _wheel_control: CarControl
var _lever_control: CarControl
var _handbrake_control: CarControl
var _hand_angles := {}
var _lever := Vector2.ZERO
var _lever_offset := Vector3.ZERO
var _hb_offset := 0.0
var _shift_timer := 0.0
var _starting := 0.0
var _blink_time := 0.0
var _blink_on := false
var _steer_input := 0.0
var _screen_timer := 0.0
var _haptic_timer := 0.0
var _message := ""
var _message_time := 0.0
var _prev_velocity := Vector3.ZERO
var _crash_cooldown := 0.0
var _last_buttons := {}
var _engine_audio: AudioStreamPlayer3D
var _intake_audio: AudioStreamPlayer3D
var _screech_audio: AudioStreamPlayer3D
var _road_audio: AudioStreamPlayer3D
var _horn_audio: AudioStreamPlayer3D
var _engine_ref := 1800.0
var _headlights: Array[SpotLight3D] = []
var _mirror_viewport: SubViewport
var _mirror_camera: Camera3D
var _prompt: Label3D
var _limiter := 0.0
var _mirror_frame := 0


## Builds the car. Call before adding it to the scene.
func setup(car_type: String, color: Color, is_manual: bool) -> void:
	type = car_type
	spec = CarBuilder.spec(car_type)
	manual = is_manual
	name = "Car"
	parts = CarBuilder.build(car_type, color, true)
	add_child(parts.model)
	CarBuilder.add_collision(self, car_type)
	collision_layer = 1
	collision_mask = 1 | 8
	mass = spec.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, spec.com, 0)
	can_sleep = false
	continuous_cd = true
	_build_wheels()
	seat = Node3D.new()
	seat.name = "DriverSeat"
	seat.position = spec.eye
	parts.model.add_child(seat)
	_build_controls()
	_build_sounds()
	_build_lights()
	_build_prompt()
	gear = 0
	selector = "P" if not manual else "N"
	_set_lever_from_gear()
	_update_gate_label()
	var buttons: Dictionary = parts.buttons
	buttons.engine.pressed.connect(toggle_engine)
	buttons.lights.pressed.connect(func() -> void: lights_on = not lights_on)
	buttons.hazard.pressed.connect(func() -> void: hazard = not hazard)
	buttons.left.pressed.connect(func() -> void: indicator = 0 if indicator == -1 else -1)
	buttons.right.pressed.connect(func() -> void: indicator = 0 if indicator == 1 else 1)
	buttons.trans.pressed.connect(toggle_transmission)
	buttons.recenter.pressed.connect(func() -> void:
		if driver:
			driver.recenter_in_seat())
	buttons.reset.pressed.connect(flip_upright)


func _ready() -> void:
	_build_mirror()


func display_name() -> String:
	return "%s (%s)" % [spec.name, "MANUAL" if manual else "AUTOMATIC"]


func install_upgrade(upgrade_id: String) -> bool:
	if not CarUpgradeItem.CATALOG.has(upgrade_id) or installed_upgrades.has(upgrade_id):
		return false
	installed_upgrades.append(upgrade_id)
	match upgrade_id:
		"turbo":
			_torque_multiplier = 1.3
		"tires":
			_grip_multiplier = 1.18
		"brakes":
			_brake_multiplier = 1.25
	for wheel in _front_wheels + _rear_wheels:
		wheel.wheel_friction_slip = float(spec.slip) * _grip_multiplier
	return true


# --- Getting in and out ---

func can_enter() -> bool:
	if driver != null or player == null or player.seat != null:
		return false
	var door: CarOpening = parts.driver_door
	return door.amount > 0.3 and _near_door(1.5)


func _near_door(reach: float) -> bool:
	var entry := to_global(Vector3(-float(spec.W) * 0.5 - 0.5, float(spec.eye.y), float(spec.eye.z)))
	var head := player.camera.global_position
	return Vector2(head.x - entry.x, head.z - entry.z).length() < reach and absf(head.y - entry.y) < 1.8


func enter() -> void:
	if player == null or driver != null:
		return
	for hand in [player.left_hand, player.right_hand]:
		if hand.held is CarControl:
			(hand.held as CarControl).release_all()
	driver = player
	player.sit_in(seat)
	_steer_input = 0.0
	if _mirror_viewport:
		_mirror_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_say("Press ENGINE START" if not engine_on else "")


func exit() -> void:
	if driver == null:
		return
	for control in _controls:
		control.release_all()
	var who := driver
	driver = null
	throttle = 0.0
	brake_input = 0.0
	clutch_pedal = 0.0
	horn_on = false
	handbrake_hold = false
	var spot := to_global(Vector3(-float(spec.W) * 0.5 - 0.75, 0.1, float(spec.eye.z)))
	var forward := -global_basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.01:
		forward = Vector3.FORWARD
	who.stand_up(Transform3D(Basis.looking_at(forward.normalized(), Vector3.UP), spot))
	who.set_status("")
	if _mirror_viewport:
		_mirror_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


## PC: X to get in (opens the door for you) or out.
func pc_enter_or_exit() -> void:
	var door: CarOpening = parts.driver_door
	if driver:
		if absf(speed) > 3.0:
			_say("Stop the car before getting out")
			return
		if door.amount < 0.3:
			door.open_fully()
			await get_tree().create_timer(0.45).timeout
		exit()
	elif player and player.seat == null and _near_door(3.0):
		if door.amount < 0.3:
			door.open_fully()
			await get_tree().create_timer(0.45).timeout
		enter()


func _try_vr_exit() -> void:
	var door: CarOpening = parts.driver_door
	if absf(speed) > 3.0:
		_say("Stop the car before getting out")
	elif door.amount < 0.3:
		_say("Open the door first:\ngrab the handle inside the door and push")
	else:
		exit()


# --- Controls ---

func toggle_engine() -> void:
	if engine_on:
		engine_on = false
		_starting = 0.0
		_say("Engine off")
		return
	if _starting > 0.0:
		return
	if manual and gear != 0 and clutch_pedal < 0.5:
		_say("Press the clutch (left stick down / C)\nor shift to neutral to start")
		return
	if not manual and selector != "P" and selector != "N":
		_say("Shift to P or N to start")
		return
	_starting = 1.0
	Sfx.play_at(_engine_audio, CarSfx.starter(), 0.0)


func toggle_transmission() -> void:
	if absf(speed) > 1.0:
		_say("Stop the car to switch\nbetween automatic and manual")
		return
	manual = not manual
	gear = 0
	selector = "N" if manual else "P"
	_set_lever_from_gear()
	_update_gate_label()
	_say("Manual gearbox" if manual else "Automatic gearbox")


## Puts the car back on its wheels.
func flip_upright() -> void:
	var where: Transform3D
	if reset_provider.is_valid():
		where = reset_provider.call(self)
	else:
		var forward := -global_basis.z
		forward.y = 0.0
		if forward.length_squared() < 0.01:
			forward = Vector3.FORWARD
		where = Transform3D(Basis.looking_at(forward.normalized(), Vector3.UP), global_position + Vector3.UP * 0.8)
	global_transform = where
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_prev_velocity = Vector3.ZERO


func shift_up() -> void:
	if manual:
		_select_gear(mini(gear + 1, spec.gears.size()))
	else:
		var order := ["P", "R", "N", "D"]
		_select_auto(order[mini(order.find(selector) + 1, 3)])


func shift_down() -> void:
	if manual:
		_select_gear(maxi(gear - 1, -1))
	else:
		var order := ["P", "R", "N", "D"]
		_select_auto(order[maxi(order.find(selector) - 1, 0)])


func _select_gear(wanted: int) -> void:
	if wanted == gear:
		return
	if wanted == -1 and speed > 2.0:
		_say("Too fast for reverse")
		Sfx.play_at(_engine_audio, Sfx.dry_click(), -4.0)
		return
	gear = wanted
	_shift_timer = 0.12
	Sfx.play_at(_lever_control, CarSfx.gear_shift(), -10.0)
	_set_lever_from_gear()


func _select_auto(wanted: String) -> void:
	if wanted == selector:
		return
	if (wanted == "R" and speed > 2.0) or (wanted == "P" and absf(speed) > 1.5):
		_say("Slow down first")
		return
	selector = wanted
	match selector:
		"R":
			gear = -1
		"D":
			gear = 1
		_:
			gear = 0
	Sfx.play_at(_lever_control, CarSfx.gear_shift(), -12.0)
	_set_lever_from_gear()


func _set_lever_from_gear() -> void:
	if manual:
		match gear:
			-1:
				_lever = Vector2(COLUMNS[0], -1.0)
			0:
				_lever = Vector2(clampf(_lever.x, -0.5, 0.5) if absf(_lever.y) < 0.3 else 0.0, 0.0)
			_:
				_lever = Vector2(COLUMNS[1 + (gear - 1) / 2], -1.0 if gear % 2 == 1 else 1.0)
	else:
		_lever = Vector2(0.0, AUTO_POSITIONS[selector])


func _update_gate_label() -> void:
	var label: Label3D = parts.gate_label
	label.text = "R  1  3  5\n|  |  |  |\n   2  4  6" if manual else "P\nR\nN\nD"


func _say(text: String) -> void:
	_message = text
	_message_time = 4.0 if not text.is_empty() else 0.0
	_screen_timer = 0.0
	if not text.is_empty():
		note.emit(text)


# --- Main loop ---

func _physics_process(delta: float) -> void:
	_read_input(delta)
	_update_controls()
	_update_engine(delta)
	_apply_forces(delta)
	_update_lights(delta)
	_update_sounds(delta)
	_update_dashboard(delta)
	_check_crash(delta)
	_update_prompt()


func _process(_delta: float) -> void:
	if _mirror_camera and driver:
		_mirror_camera.global_transform = global_transform * Transform3D(Basis(Vector3.UP, PI), parts.mirror_pos + Vector3(0, 0.02, 0.06))
		# Performance: the mirror draws the whole scene again, so only every third frame.
		_mirror_frame += 1
		_mirror_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE if _mirror_frame % 3 == 0 else SubViewport.UPDATE_DISABLED


func _read_input(delta: float) -> void:
	if player and driver == null and player.seat == null and not player.desktop_mode:
		# Get in: A / X with a free hand next to the open driver door.
		for hand: VRHand in [player.left_hand, player.right_hand]:
			if _pressed_edge(hand, "ax_button") and (hand.held == null or hand.held is CarControl) and can_enter():
				enter()
				return
	if driver == null:
		throttle = move_toward(throttle, 0.0, delta * 4.0)
		brake_input = 0.0
		return
	if driver.desktop_mode:
		_read_keyboard(delta)
		return
	var left := driver.left_hand
	var right := driver.right_hand
	throttle = right.get_float("trigger") if _hand_free_for_pedals(right) else 0.0
	brake_input = left.get_float("trigger") if _hand_free_for_pedals(left) else 0.0
	clutch_pedal = clampf(-left.get_vector2("primary").y * 1.25, 0.0, 1.0) if manual else 0.0
	var right_on_wheel := _wheel_control.hands.has(right)
	var left_on_wheel := _wheel_control.hands.has(left)
	if right_on_wheel and _pressed_edge(right, "by_button"):
		shift_up()
	if right_on_wheel and _pressed_edge(right, "ax_button"):
		shift_down()
	horn_on = (left_on_wheel and left.is_button_pressed("ax_button")) or (parts.horn as CarButton).held
	handbrake_hold = left_on_wheel and left.is_button_pressed("by_button")
	# Get out: A / X with a free hand.
	for hand: VRHand in [left, right]:
		if hand.held == null and hand.manipulating == null and _pressed_edge(hand, "ax_button"):
			_try_vr_exit()
			return
	var sticks := left.is_button_pressed("primary_click") and right.is_button_pressed("primary_click")
	if sticks and not _last_buttons.get("sticks", false):
		flip_upright()
	_last_buttons["sticks"] = sticks


func _hand_free_for_pedals(hand: VRHand) -> bool:
	return hand.held == null or hand.held is CarControl


func _pressed_edge(hand: VRHand, button: String) -> bool:
	var key := "%s_%s" % [hand.get_instance_id(), button]
	var down := hand.is_button_pressed(button)
	var was: bool = _last_buttons.get(key, false)
	_last_buttons[key] = down
	return down and not was


func _read_keyboard(delta: float) -> void:
	throttle = move_toward(throttle, 1.0 if Input.is_physical_key_pressed(KEY_W) else 0.0, delta * 5.0)
	brake_input = move_toward(brake_input, 1.0 if Input.is_physical_key_pressed(KEY_S) else 0.0, delta * 6.0)
	clutch_pedal = move_toward(clutch_pedal, 1.0 if Input.is_physical_key_pressed(KEY_C) else 0.0, delta * 6.0)
	handbrake_hold = Input.is_physical_key_pressed(KEY_SPACE)
	horn_on = Input.is_physical_key_pressed(KEY_H) or (parts.horn as CarButton).held
	var target := float(Input.is_physical_key_pressed(KEY_A)) - float(Input.is_physical_key_pressed(KEY_D))
	var rate := 2.2 if absf(target) > 0.0 else 3.5
	_steer_input = move_toward(_steer_input, target, delta * rate)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or player == null or not player.desktop_mode:
		return
	if driver == null:
		if key.physical_keycode == KEY_X and player.seat == null and _near_door(3.0):
			pc_enter_or_exit()
			get_viewport().set_input_as_handled()
		return
	var handled := true
	match key.physical_keycode:
		KEY_X:
			pc_enter_or_exit()
		KEY_R:
			shift_up()
		KEY_F:
			shift_down()
		KEY_I:
			toggle_engine()
		KEY_L:
			lights_on = not lights_on
		KEY_K:
			hazard = not hazard
		KEY_COMMA:
			indicator = 0 if indicator == -1 else -1
		KEY_PERIOD:
			indicator = 0 if indicator == 1 else 1
		KEY_M:
			toggle_transmission()
		KEY_BACKSPACE:
			flip_upright()
		KEY_H:
			pass
		_:
			handled = false
	if handled:
		get_viewport().set_input_as_handled()


## Steering wheel, gear lever, handbrake and door handles follow the hands holding them.
func _update_controls() -> void:
	var lock := float(spec.steer) * STEER_RATIO
	if driver and not driver.desktop_mode:
		var hands := _wheel_control.hands
		if not hands.is_empty():
			var pivot: Node3D = parts.wheel_pivot
			var inverse := pivot.global_transform.affine_inverse()
			var total := 0.0
			for hand in hands:
				var local := inverse * hand.hold_point.global_position
				var angle := atan2(local.y, local.x)
				if _hand_angles.has(hand):
					total += wrapf(angle - float(_hand_angles[hand]), -PI, PI)
				_hand_angles[hand] = angle
			wheel_angle = clampf(wheel_angle + total / hands.size(), -lock, lock)
		else:
			_hand_angles.clear()
			# Self-centring as the car rolls.
			wheel_angle = move_toward(wheel_angle, 0.0, get_physics_process_delta_time() * minf(absf(speed) * 0.35, 6.0))
		steer = wheel_angle / STEER_RATIO
	else:
		# Keyboard steering gets gentler with speed (like a real driver's small inputs).
		var speed_factor := 1.0 / (1.0 + speed * speed / 120.0)
		steer = _steer_input * float(spec.steer) * speed_factor
		wheel_angle = steer * STEER_RATIO
	(parts.wheel_spin as Node3D).rotation.z = wheel_angle

	# Gear lever.
	var lever_hand := _lever_control.latest_hand()
	if lever_hand:
		var lever: Node3D = parts.lever
		var local := lever.global_transform.affine_inverse() * lever_hand.hold_point.global_position + _lever_offset
		_move_lever(local.x / LEVER_X, local.z / LEVER_Z)
	var stick: Node3D = parts.lever_stick
	stick.position = Vector3(_lever.x * LEVER_X, 0, _lever.y * LEVER_Z) * 0.35
	stick.rotation = Vector3(_lever.y * 0.32, 0, -_lever.x * 0.25)

	# Handbrake lever.
	var hb_hand := _handbrake_control.latest_hand()
	if hb_hand:
		var hb: Node3D = parts.handbrake
		var local := hb.get_parent_node_3d().global_transform.affine_inverse() * hb_hand.hold_point.global_position - hb.position
		var angle := atan2(local.y, -local.z) + _hb_offset
		handbrake_lever = clampf(angle / 0.6, 0.0, 1.0)
	var shown := maxf(handbrake_lever, 1.0 if handbrake_hold else 0.0)
	(parts.handbrake as Node3D).rotation.x = shown * 0.6

	# Doors, trunk, hood.
	for entry: Array in _opening_controls:
		var control: CarControl = entry[0]
		var hand := control.latest_hand()
		if hand:
			(entry[1] as CarOpening).drag(hand.hold_point.global_position)

	# Pedals.
	var pedals: Dictionary = parts.pedals
	(pedals.gas as Node3D).rotation.x = -throttle * 0.35
	(pedals.brake as Node3D).rotation.x = -brake_input * 0.3
	(pedals.clutch as Node3D).rotation.x = -clutch_pedal * 0.35
	(pedals.clutch as Node3D).visible = manual


func _move_lever(tx: float, tz: float) -> void:
	if not manual:
		var z := clampf(tz, -1.0, 1.0)
		_lever = Vector2(0.0, z)
		var best := selector
		for key: String in AUTO_POSITIONS:
			if absf(AUTO_POSITIONS[key] - z) < absf(AUTO_POSITIONS[best] - z):
				best = key
		if best != selector:
			_select_auto(best)
			_lever = Vector2(0.0, z)
		return
	# H pattern: move sideways only in the neutral lane, forward / back only in a column.
	var x := _lever.x
	var z2 := _lever.y
	if absf(z2) <= 0.25:
		x = clampf(tx, -1.5, 1.5)
		var column: float = COLUMNS[0]
		for c: float in COLUMNS:
			if absf(c - x) < absf(column - x):
				column = c
		if absf(x - column) < 0.22:
			z2 = clampf(tz, -1.0, 0.25 if column == COLUMNS[0] else 1.0)
			if absf(z2) > 0.25:
				x = column
		else:
			z2 = clampf(tz, -0.25, 0.25)
	else:
		z2 = clampf(tz, -1.0, 0.25 if x == COLUMNS[0] else 1.0)
	_lever = Vector2(x, z2)
	var wanted := 0
	if absf(z2) > 0.7:
		var index := COLUMNS.find(x)
		if index == 0:
			wanted = -1
		elif index > 0:
			wanted = (index - 1) * 2 + (1 if z2 < 0.0 else 2)
	if wanted != gear:
		if wanted == -1 and speed > 2.0:
			_lever.y = -0.65
			Sfx.play_at(_lever_control, Sfx.dry_click(), -4.0)
			return
		gear = wanted
		if wanted != 0:
			Sfx.play_at(_lever_control, CarSfx.gear_shift(), -10.0)


# --- Engine and gearbox ---

func _engine_torque(at_rpm: float) -> float:
	var idle: float = spec.idle
	var peak: float = spec.peak
	var redline: float = spec.redline
	var f := 1.0
	if at_rpm < peak:
		f = lerpf(0.55, 1.0, smoothstep(0.0, 1.0, clampf((at_rpm - idle * 0.5) / (peak - idle * 0.5), 0.0, 1.0)))
	else:
		f = lerpf(1.0, 0.78, clampf((at_rpm - peak) / (redline - peak), 0.0, 1.0))
	return float(spec.torque) * _torque_multiplier * f


func _ratio() -> float:
	if gear > 0:
		return float(spec.gears[gear - 1])
	if gear < 0:
		return -float(spec.reverse)
	return 0.0


var _drive_force := 0.0


func _update_engine(delta: float) -> void:
	_shift_timer = maxf(_shift_timer - delta, 0.0)
	speed = -linear_velocity.dot(global_basis.z)
	if _starting > 0.0:
		_starting -= delta
		rpm = 250.0 + sin(_starting * 70.0) * 60.0
		if _starting <= 0.0:
			engine_on = true
			rpm = float(spec.idle) * 1.4
			_say("")
	var idle: float = spec.idle
	var redline: float = spec.redline
	var final_drive: float = spec.final
	var driven := _driven_wheels()
	var wheel_rpm := 0.0
	for w in driven:
		wheel_rpm += -w.get_rpm()
	wheel_rpm /= maxf(driven.size(), 1)
	var ratio := _ratio()
	var engine_from_wheels := absf(wheel_rpm * ratio * final_drive)
	var gas := throttle if engine_on else 0.0
	var holding_lever := _lever_control != null and not _lever_control.hands.is_empty()
	var clutch := 1.0
	if manual:
		clutch = 1.0 - clutch_pedal
		if holding_lever:
			clutch = 0.0
	if gear == 0 or _shift_timer > 0.0:
		clutch = 0.0
	var torque := 0.0
	var max_torque: float = float(spec.torque) * _torque_multiplier
	if not engine_on:
		if _starting <= 0.0:
			rpm = move_toward(rpm, 0.0, 2500.0 * delta)
	elif clutch < 0.05:
		var free_target := idle + gas * (redline - idle) * 1.03
		rpm = move_toward(rpm, free_target, (9000.0 if free_target > rpm else 3500.0) * delta)
	else:
		var launch := idle + gas * (1700.0 if manual else 1500.0)
		if engine_from_wheels < launch and (gas > 0.05 or not manual):
			# Clutch slipping (manual) or torque converter (automatic).
			rpm = move_toward(rpm, maxf(launch, engine_from_wheels), 7000.0 * delta)
			torque = _engine_torque(rpm) * gas * clutch * (1.5 if not manual else 1.0)
			if not manual and gas <= 0.05:
				torque = max_torque * 0.12
		else:
			rpm = maxf(engine_from_wheels, idle * 0.5)
			if manual and engine_from_wheels < idle * 0.55 and gas <= 0.05 and clutch > 0.9 and brake_input + handbrake_lever > 0.2:
				_stall()
			elif manual and engine_from_wheels < idle * 0.4 and gas <= 0.05 and clutch > 0.9:
				_stall()
			torque = _engine_torque(rpm) * gas
			if gas < 0.05:
				# Engine braking, or the idle control keeping the engine running.
				torque = -max_torque * 0.18 * clampf((rpm - idle) / (redline - idle), 0.0, 1.0)
				if rpm < idle:
					torque = max_torque * 0.5 * (idle - rpm) / idle
			torque *= clutch
	if engine_on and rpm >= redline:
		torque = minf(torque, 0.0)
		_limiter = 0.08
	_limiter = maxf(_limiter - delta, 0.0)
	if not manual and engine_on and selector == "D":
		_auto_shift(gas, engine_from_wheels)
	_drive_force = torque * ratio * final_drive * 0.88 / float(spec.r)


func _driven_wheels() -> Array[VehicleWheel3D]:
	match String(spec.drive):
		"fwd":
			return _front_wheels
		"rwd":
			return _rear_wheels
	var all: Array[VehicleWheel3D] = []
	all.append_array(_front_wheels)
	all.append_array(_rear_wheels)
	return all


func _auto_shift(gas: float, engine_from_wheels: float) -> void:
	if _shift_timer > 0.0 or gear < 1:
		return
	var redline: float = spec.redline
	var gears: Array = spec.gears
	var up_rpm := lerpf(0.42, 0.93, gas) * redline
	if gear < gears.size() and engine_from_wheels > up_rpm:
		gear += 1
		_shift_timer = 0.22
		return
	if gear > 1:
		var lower_rpm := engine_from_wheels * float(gears[gear - 2]) / float(gears[gear - 1])
		var down_rpm := (0.27 + gas * 0.33) * redline
		if engine_from_wheels < down_rpm and lower_rpm < up_rpm * 0.9:
			gear -= 1
			_shift_timer = 0.18


func _stall() -> void:
	engine_on = false
	rpm = 0.0
	Sfx.play_at(_engine_audio, Sfx.thud(), -4.0)
	_say("STALLED!\nClutch in (or neutral) and press ENGINE START")


func _apply_forces(delta: float) -> void:
	var m := mass
	var front_share := 1.0
	match String(spec.drive):
		"rwd":
			front_share = 0.0
		"awd":
			front_share = 0.35
	for w in _front_wheels:
		w.engine_force = -_drive_force * front_share / _front_wheels.size()
		w.steering = steer
	for w in _rear_wheels:
		w.engine_force = -_drive_force * (1.0 - front_share) / _rear_wheels.size()
	# Brakes (an impulse limit per wheel each physics step).
	var parked := not manual and selector == "P"
	var hold := 0.0
	if driver == null and absf(speed) < 2.0:
		hold = 0.4
	var b := maxf(brake_input, hold)
	var brake_total := m * float(spec.brake) * _brake_multiplier * b * delta
	var hb := maxf(handbrake_lever, 1.0 if handbrake_hold else 0.0)
	for w in _front_wheels:
		w.brake = brake_total * 0.3 + (m * 6.0 * delta * 0.5 if parked else 0.0)
	for w in _rear_wheels:
		w.brake = brake_total * 0.2 + hb * m * 7.0 * delta * 0.5 + (m * 6.0 * delta * 0.5 if parked else 0.0)
		w.wheel_friction_slip = float(spec.slip) * _grip_multiplier * (0.6 if hb > 0.5 and absf(speed) > 3.0 else 1.0)
	# Godot skips a wheel's brake while it has engine force, so braking wins.
	for w in _front_wheels + _rear_wheels:
		if w.brake > 0.0:
			w.engine_force = 0.0
	# Air drag, rolling resistance, downforce.
	var v := linear_velocity
	apply_central_force(-v * v.length() * float(spec.drag))
	var flat_speed := Vector3(v.x, 0, v.z).length()
	if flat_speed > 0.3:
		apply_central_force(-Vector3(v.x, 0, v.z).normalized() * 0.012 * m * 9.8)
	if float(spec.downforce) > 0.0:
		apply_central_force(-global_basis.y * float(spec.downforce) * v.length_squared())


# --- Lights, sounds, dashboard ---

func _update_lights(delta: float) -> void:
	_blink_time += delta
	var blink := fmod(_blink_time, 0.75) < 0.4
	var blinking := hazard or indicator != 0
	if blinking and blink != _blink_on and driver:
		Sfx.play_at(parts.buttons.hazard, CarSfx.indicator_tick() if blink else CarSfx.indicator_tock(), -10.0)
	_blink_on = blink
	var lights: Dictionary = parts.lights
	(lights.head as StandardMaterial3D).emission_energy_multiplier = 3.0 if lights_on else 0.0
	var tail := 0.8 if lights_on else 0.0
	if brake_input > 0.05:
		tail = 3.0
	(lights.tail as StandardMaterial3D).emission_energy_multiplier = tail
	(lights.left as StandardMaterial3D).emission_energy_multiplier = 3.0 if blink and (hazard or indicator == -1) else 0.0
	(lights.right as StandardMaterial3D).emission_energy_multiplier = 3.0 if blink and (hazard or indicator == 1) else 0.0
	(lights.reverse as StandardMaterial3D).emission_energy_multiplier = 2.5 if gear == -1 else 0.0
	for light in _headlights:
		light.visible = lights_on
	var buttons: Dictionary = parts.buttons
	(buttons.lights as CarButton).lit = lights_on
	(buttons.hazard as CarButton).lit = hazard and blink
	(buttons.left as CarButton).lit = indicator == -1 and blink
	(buttons.right as CarButton).lit = indicator == 1 and blink
	(buttons.engine as CarButton).lit = engine_on
	(buttons.trans as CarButton).lit = manual
	# Indicators switch off by themselves after a turn.
	if indicator != 0 and absf(wheel_angle) > 3.0 and signf(wheel_angle) == float(indicator):
		set_meta("indicator_turned", true)
	elif indicator != 0 and has_meta("indicator_turned") and absf(wheel_angle) < 0.6:
		indicator = 0
		remove_meta("indicator_turned")


func _update_sounds(delta: float) -> void:
	if engine_on:
		if not _engine_audio.playing:
			_engine_audio.play()
		var shake := randf_range(-0.04, 0.04) if _limiter > 0.0 else 0.0
		var revs := clampf(rpm / _engine_ref, 0.3, 8.0)
		_engine_audio.pitch_scale = revs + shake
		var load := clampf(throttle, 0.0, 1.0)
		_engine_audio.volume_db = lerpf(-13.0, 0.0, load) + (2.0 if driver == null else -3.0)
		if load > 0.04:
			if not _intake_audio.playing:
				_intake_audio.play()
			_intake_audio.pitch_scale = clampf(0.7 + revs * 0.32, 0.75, 2.8)
			_intake_audio.volume_db = lerpf(-30.0, -13.0, load) + (3.0 if installed_upgrades.has("turbo") else 0.0)
		elif _intake_audio.playing:
			_intake_audio.stop()
	elif _engine_audio.playing:
		_engine_audio.stop()
		if _intake_audio.playing:
			_intake_audio.stop()
	var skid := 0.0
	for w in _front_wheels + _rear_wheels:
		if w.is_in_contact():
			skid = maxf(skid, 1.0 - w.get_skidinfo())
	var flat_speed := Vector2(linear_velocity.x, linear_velocity.z).length()
	var screech := skid > 0.35 and (flat_speed > 3.0 or absf(rpm) > 2000.0 and throttle > 0.6)
	if screech:
		if not _screech_audio.playing:
			_screech_audio.play()
		_screech_audio.volume_db = lerpf(-14.0, 0.0, clampf((skid - 0.35) * 2.0, 0.0, 1.0))
		_screech_audio.pitch_scale = 0.9 + clampf(flat_speed / 60.0, 0.0, 0.3)
	elif _screech_audio.playing:
		_screech_audio.stop()
	if flat_speed > 2.0:
		if not _road_audio.playing:
			_road_audio.play()
		_road_audio.volume_db = lerpf(-28.0, -4.0, clampf(flat_speed / 45.0, 0.0, 1.0))
		_road_audio.pitch_scale = 0.7 + clampf(flat_speed / 60.0, 0.0, 0.8)
	elif _road_audio.playing:
		_road_audio.stop()
	if horn_on and not _horn_audio.playing:
		_horn_audio.play()
	elif not horn_on and _horn_audio.playing:
		_horn_audio.stop()
	# Feel the engine and the road through the wheel.
	_haptic_timer -= delta
	if driver and not driver.desktop_mode and _haptic_timer <= 0.0:
		_haptic_timer = 0.09
		var strength := (0.04 + rpm / float(spec.redline) * 0.06 if engine_on else 0.0) + skid * 0.35 + clampf(flat_speed / 80.0, 0.0, 0.1)
		for hand in _wheel_control.hands:
			hand.pulse(strength, 0.08)


func _update_dashboard(delta: float) -> void:
	var needles: Dictionary = parts.needles
	var rpm_needle: Node3D = needles.rpm
	var speed_needle: Node3D = needles.speed
	var kmh := absf(speed) * 3.6
	rpm_needle.rotation.z = deg_to_rad(225.0 - clampf(rpm / float(rpm_needle.get_meta("max")), 0.0, 1.0) * 270.0 - 90.0)
	speed_needle.rotation.z = deg_to_rad(225.0 - clampf(kmh / float(speed_needle.get_meta("max")), 0.0, 1.0) * 270.0 - 90.0)
	var gear_text := _gear_text()
	(parts.readout as Label3D).text = "%s\n%d" % [gear_text, int(round(kmh))]
	_message_time -= delta
	_screen_timer -= delta
	if _screen_timer > 0.0:
		return
	_screen_timer = 0.2
	var lines := PackedStringArray()
	lines.append(display_name())
	if _message_time > 0.0 and not _message.is_empty():
		lines.append(_message)
	elif _starting > 0.0:
		lines.append("Starting...")
	elif not engine_on:
		lines.append("Engine off - press ENGINE START")
	else:
		lines.append("%s   %d km/h   %d rpm" % [gear_text, int(round(kmh)), int(rpm)])
		if handbrake_lever > 0.5:
			lines.append("(!) HANDBRAKE ON")
		elif lights_on:
			lines.append("Lights on")
	(parts.screen as Label3D).text = "\n".join(lines)
	if driver:
		driver.set_status("%s\n%s  %d km/h" % [spec.name, gear_text, int(round(kmh))])


func _gear_text() -> String:
	if not manual:
		if selector == "D":
			return "D%d" % gear
		return selector
	if gear == -1:
		return "R"
	if gear == 0:
		return "N"
	return str(gear)


func _check_crash(delta: float) -> void:
	_crash_cooldown -= delta
	var change := (linear_velocity - _prev_velocity).length()
	_prev_velocity = linear_velocity
	if change > 6.0 and _crash_cooldown <= 0.0:
		_crash_cooldown = 0.4
		Sfx.play_at(self, CarSfx.crash(), clampf(change - 12.0, -10.0, 6.0), 0.1)
		if driver and not driver.desktop_mode:
			driver.left_hand.pulse(1.0, 0.25)
			driver.right_hand.pulse(1.0, 0.25)


func _update_prompt() -> void:
	if _prompt == null:
		return
	var show := player != null and driver == null and player.seat == null and _near_door(2.2)
	_prompt.visible = show
	if show:
		var door: CarOpening = parts.driver_door
		if player.desktop_mode:
			_prompt.text = "X: get in"
		elif door.amount > 0.3:
			_prompt.text = "A / X: get in"
		else:
			_prompt.text = "Open the door:\ngrab the handle"


# --- Building ---

func _build_wheels() -> void:
	var r: float = spec.r
	var rest: float = spec.rest
	var k: float = spec.stiff
	var axles: Array = parts.axles
	for i in 2:
		for side in [-1.0, 1.0]:
			var w := VehicleWheel3D.new()
			w.name = ("Front" if i == 0 else "Rear") + ("Left" if side < 0 else "Right")
			w.position = Vector3(side * float(spec.track) * 0.5, r + rest - 0.1, axles[i])
			w.wheel_radius = r
			w.wheel_rest_length = rest
			w.suspension_travel = spec.travel
			w.suspension_stiffness = k
			w.suspension_max_force = float(spec.mass) * 9.8 * 2.0
			w.damping_compression = 0.3 * sqrt(k)
			w.damping_relaxation = 0.45 * sqrt(k)
			w.wheel_friction_slip = spec.slip
			w.wheel_roll_influence = 0.08
			w.use_as_steering = i == 0
			w.use_as_traction = (i == 0 and spec.drive != "rwd") or (i == 1 and spec.drive != "fwd")
			w.add_child(CarBuilder.wheel_visual(r, 0.26 if type != "supercar" else 0.3))
			add_child(w)
			if i == 0:
				_front_wheels.append(w)
			else:
				_rear_wheels.append(w)


func _build_controls() -> void:
	# Steering wheel: a flat ring you can grip anywhere.
	var wheel_anchor: Node3D = parts.wheel_pivot
	_wheel_control = CarControl.make(wheel_anchor, Vector3(0.42, 0.42, 0.07), Vector3.ZERO, "Steering wheel")
	_wheel_control.on_click = func() -> void: pass
	_controls.append(_wheel_control)
	_lever_control = CarControl.make(parts.lever_knob, Vector3(0.07, 0.08, 0.07), Vector3.ZERO, "Gear lever")
	_lever_control.on_grab = func(hand: VRHand) -> void:
		var lever: Node3D = parts.lever
		var knob := Vector3(_lever.x * LEVER_X, 0.17, _lever.y * LEVER_Z)
		_lever_offset = knob - lever.global_transform.affine_inverse() * hand.hold_point.global_position
	_lever_control.on_release = func(_hand: VRHand) -> void:
		if _lever_control.hands.is_empty():
			if manual:
				if absf(_lever.y) < 0.7:
					_lever.y = 0.0
					if gear != 0:
						gear = 0
			else:
				_set_lever_from_gear()
	_lever_control.on_click = func() -> void: shift_up()
	_controls.append(_lever_control)
	_handbrake_control = CarControl.make(parts.handbrake_grip, Vector3(0.08, 0.08, 0.12), Vector3.ZERO, "Handbrake")
	_handbrake_control.on_grab = func(hand: VRHand) -> void:
		var hb: Node3D = parts.handbrake
		var local := hb.get_parent_node_3d().global_transform.affine_inverse() * hand.hold_point.global_position - hb.position
		_hb_offset = handbrake_lever * 0.6 - atan2(local.y, -local.z)
	_handbrake_control.on_click = func() -> void: handbrake_lever = 0.0 if handbrake_lever > 0.5 else 1.0
	_controls.append(_handbrake_control)
	# Handles on every door, lid and gate.
	for key: String in parts.openings:
		var opening: CarOpening = parts.openings[key]
		var title: String = opening.get_meta("title")
		var points: Array = [opening.handle_point]
		if opening.has_meta("handle_in") and title in ["Driver door", "Passenger door"]:
			points = [opening.get_meta("handle_out"), opening.get_meta("handle_in")]
		for point: Vector3 in points:
			var marker := Node3D.new()
			marker.position = point
			opening.add_child(marker)
			var control := CarControl.make(marker, Vector3(0.1, 0.1, 0.22), Vector3.ZERO, "Open / close the " + title.to_lower())
			control.on_grab = func(hand: VRHand) -> void: opening.begin_drag(hand.hold_point.global_position)
			control.on_release = func(_hand: VRHand) -> void:
				if control.hands.is_empty():
					opening.end_drag()
			control.on_click = opening.toggle
			_controls.append(control)
			_opening_controls.append([control, opening])
	for control in _controls:
		add_collision_exception_with(control)


func _build_sounds() -> void:
	_engine_ref = CarSfx.ref_rpm(spec.engine)
	var engine_z: float = -float(spec.L) * 0.32 if spec.rear != "engine" else float(spec.L) * 0.25
	_engine_audio = _audio(CarSfx.engine(spec.engine), Vector3(0, 0.6, engine_z), 10.0)
	_intake_audio = _audio(CarSfx.intake(), Vector3(0, 0.5, -float(spec.L) * 0.4), 8.0)
	_screech_audio = _audio(CarSfx.screech(), Vector3(0, 0.2, 0), 8.0)
	_road_audio = _audio(CarSfx.road(), Vector3(0, 0.4, 0), 4.0)
	_horn_audio = _audio(CarSfx.horn(type == "truck" or type == "van"), Vector3(0, 0.6, -float(spec.L) * 0.45), 12.0)


func _audio(stream: AudioStream, pos: Vector3, unit: float) -> AudioStreamPlayer3D:
	var audio := AudioStreamPlayer3D.new()
	audio.stream = stream
	audio.bus = "SFX"
	audio.add_to_group("sfx_player")
	audio.position = pos
	audio.unit_size = unit
	audio.max_db = 4.0
	add_child(audio)
	return audio


func _build_lights() -> void:
	var hw := float(spec.W) * 0.5
	for side in [-1.0, 1.0]:
		var light := SpotLight3D.new()
		light.position = Vector3(side * (hw - 0.26), float(spec.nose) - 0.14, -float(spec.L) * 0.5 - 0.05)
		light.rotation_degrees.x = -4.0
		light.spot_range = 70.0
		light.spot_angle = 32.0
		light.light_energy = 5.0
		light.light_color = Color(1.0, 0.96, 0.88)
		light.shadow_enabled = false
		light.visible = false
		add_child(light)
		_headlights.append(light)


func _build_prompt() -> void:
	_prompt = Label3D.new()
	_prompt.position = Vector3(-float(spec.W) * 0.5 - 0.35, float(spec.belt) + 0.6, float(spec.eye.z))
	_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt.pixel_size = 0.003
	_prompt.font_size = 36
	_prompt.outline_size = 10
	_prompt.modulate = Color(1.0, 0.95, 0.5)
	_prompt.no_depth_test = true
	_prompt.visible = false
	add_child(_prompt)


func _build_mirror() -> void:
	_mirror_viewport = SubViewport.new()
	_mirror_viewport.size = Vector2i(320, 84)
	_mirror_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_mirror_viewport.positional_shadow_atlas_size = 0
	add_child(_mirror_viewport)
	_mirror_camera = Camera3D.new()
	_mirror_camera.fov = 28.0
	_mirror_camera.far = 150.0
	_mirror_camera.cull_mask = 0xFFFFF & ~ScopeSight.SCREEN_LAYER
	_mirror_camera.current = true
	_mirror_viewport.add_child(_mirror_camera)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture = _mirror_viewport.get_texture()
	# Flip left / right like a real mirror.
	material.uv1_scale = Vector3(-1, 1, 1)
	material.uv1_offset = Vector3(1, 0, 0)
	(parts.mirror_face as MeshInstance3D).material_override = material
	(parts.mirror_face as MeshInstance3D).layers = ScopeSight.SCREEN_LAYER
