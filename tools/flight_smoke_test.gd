extends SceneTree
## Headless check of the flight model. Run:
## godot --headless --path . --script res://tools/flight_smoke_test.gd

var _frame := 0
var _flight: FlightMode
var _log_every := 270


func _initialize() -> void:
	change_scene_to_file("res://scenes/main.tscn")


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)


func _physics_process(_delta: float) -> bool:
	_frame += 1
	if _frame == 30:
		_flight = current_scene.get_node("FlightMode") as FlightMode
		_flight.enter_from_pad()
		print("entered: ", _flight.active, " weather: ", _flight._weather.state_name(), " near: ", _flight.player.camera.near)
		_flight._weather._set_state(0, true)
		_flight._master_on = true
		_flight._fuel_on = true
		_flight._mixture_rich = true
		_flight._primer_pumps = 3
		_flight._magneto = 3
		_flight._starter_pressed()
	if _frame == 300:
		print("engine on: ", _flight.engine_on)
		_flight._brakes_on = false
		_flight._throttle = 1.0
	var t := _frame - 300
	if t > 0:
		# Takeoff roll, rotate, then let go of the yoke and climb hands-off.
		if t == 1300:
			_key(KEY_W, true)
		if t == 1550:
			_key(KEY_W, false)
		if t == 4500:
			print("--- throttle back to 60%")
			_flight._throttle = 0.6
		# At altitude: pull up and watch speed drop, then push down and watch it rise.
		if t == 6300:
			print("--- pulling up (speed should drop)")
			_key(KEY_W, true)
		if t == 6700:
			_key(KEY_W, false)
			print("--- pushing down (speed should rise)")
			_key(KEY_S, true)
		if t == 7000:
			_key(KEY_S, false)
		if t == 7500:
			print("--- storm")
			_flight._weather._set_state(3, true)
		if t == 10800:
			print("--- clear, power off, glide down")
			_flight._weather._set_state(0, true)
			_flight._throttle = 0.0
			_flight._aircraft.position.y = FlightMode.START_POSITION.y + 60.0
		# Flare close to the ground.
		var height := _flight._aircraft.position.y - FlightMode.START_POSITION.y
		if t > 10800 and not _flight._on_ground:
			_key(KEY_W, height < 3.0 and _flight._velocity.y < -0.6)
		if t % _log_every == 0 or (t > 10800 and t % 45 == 0):
			print("t=%5.1fs  ias=%5.1f kt  alt=%6.1f ft  vs=%+6.0f fpm  pitch=%+5.1f  roll=%+5.1f  hdg=%5.1f  ground=%s  alpha=%+5.1f  wx=%s  msg=%s" % [
				t / 90.0, _flight._airspeed * 1.94384,
				(_flight._aircraft.position.y - FlightMode.START_POSITION.y) * 3.28084,
				_flight._vertical_speed * 196.85, rad_to_deg(_flight._pitch), rad_to_deg(_flight._roll),
				fposmod(rad_to_deg(-_flight._heading), 360.0), _flight._on_ground, rad_to_deg(_flight._alpha),
				_flight._weather.state_name(), _flight._message_text if _flight._message_timer > 0.0 else ""])
	if t == 16000 or (t > 10900 and _flight._on_ground and _flight._airspeed < 5.0) or (t > 10900 and _flight._crash_timer > 0.0):
		_flight.exit_mode()
		print("exited, near restored: ", current_scene.get_node("Player").camera.near)
		quit()
	return false
