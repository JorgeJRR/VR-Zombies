class_name FlightMode
extends Node3D
## Cessna-inspired single-engine trainer flight activity with a cold-and-dark start.

const START_POSITION := Vector3(0.0, 0.28, 55.0)
const RUNWAY_LENGTH := 1400.0
## Flight model, per kg of aircraft (so forces are accelerations in m/s^2).
## Lift = LIFT_FACTOR * lift coefficient * airspeed^2. Clean stall is about 49 knots.
const GRAVITY := 9.81
const LIFT_FACTOR := 0.0099
const CL_ZERO := 0.25
const CL_SLOPE := 5.0
const CL_MAX := 1.55
## Angle of attack (radians) where the wing stalls, about 15 degrees.
const STALL_ALPHA := (CL_MAX - CL_ZERO) / CL_SLOPE
const WING_INCIDENCE := 0.026
const DRAG_BASE := 0.032
const DRAG_INDUCED := 0.045
const MAX_THRUST := 2.9
## Airspeed (m/s) where the propeller stops pulling.
const PROP_LIMIT := 115.0
const ROLLING_FRICTION := 0.025
const BRAKE_FRICTION := 0.55
## Highest nose-up angle on the ground before the tail would hit.
const ROTATE_MAX := 0.21
## Sink rate (m/s) that breaks the landing gear (about 790 feet per minute).
const HARD_LANDING := 4.0
## Angle of attack the aircraft settles at with the yoke centred (about 70 knots).
const TRIM_ALPHA := 0.096
## Camera near clip in the cockpit, so panels and windows close to your face don't get cut off.
const COCKPIT_NEAR := 0.01
const KNOTS_PER_MPS := 1.94384
const FEET_PER_METER := 3.28084
## Where the pilot's eyes are, in aircraft space (the ground is at y = -0.28).
const EYE := Vector3(-0.25, 1.57, 0.0)
## Front of the instrument panel.
const PANEL_Z := -0.775
const GAUGE_RADIUS := 0.065
## How far you can see while flying (m).
const FLIGHT_VIEW_DISTANCE := 20000.0
const ATTITUDE_SHADER := "
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform float pitch = 0.0;
uniform float roll = 0.0;
void fragment() {
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
	float r = length(p);
	if (r > 1.0) { discard; }
	float c = cos(roll);
	float s = sin(roll);
	vec2 q = vec2(c * p.x - s * p.y, s * p.x + c * p.y);
	float horizon = q.y + pitch * 2.2;
	vec3 col = horizon > 0.0 ? vec3(0.15, 0.45, 0.85) : vec3(0.45, 0.28, 0.12);
	if (abs(horizon) < 0.015) { col = vec3(1.0); }
	for (int i = 1; i <= 3; i++) {
		float width = 0.12 + 0.06 * float(i % 2);
		float up = horizon - float(i) * 0.2;
		float down = horizon + float(i) * 0.2;
		if ((abs(up) < 0.008 || abs(down) < 0.008) && abs(q.x) < width) { col = vec3(1.0); }
	}
	// The fixed little aeroplane in the middle.
	if ((abs(p.y) < 0.025 && abs(p.x) > 0.18 && abs(p.x) < 0.55) || r < 0.04) { col = vec3(1.0, 0.6, 0.1); }
	col *= smoothstep(1.0, 0.9, r) * 0.35 + 0.65;
	ALBEDO = col;
}
"

var player: XRPlayer
var active := false
var engine_on := false
var _starting := false
var _start_timer := 0.0
var _master_on := false
var _fuel_on := false
var _mixture_rich := false
var _primer_pumps := 0
var _magneto := 0
var _throttle := 0.0
var _flaps := 0
var _brakes_on := true
var _airspeed := 0.0
var _vertical_speed := 0.0
var _fuel_gallons := 40.0
var _pitch := 0.0
var _roll := 0.0
var _heading := 0.0
var _message_text := ""
var _message_timer := 0.0
var _airfield: Node3D
var _aircraft: Node3D
var _seat: Node3D
var _propeller: Node3D
var _flight_display: Label3D
var _status_timer := 0.0
var _sandbox_spawn := Transform3D.IDENTITY
var _controls: Dictionary = {}
var _yoke: CarControl
var _throttle_control: CarControl
var _yoke_wheel: MeshInstance3D
var _throttle_visual: Node3D
var _yoke_rest := Vector3.ZERO
var _throttle_rest := Vector3.ZERO
var _yoke_hand: VRHand
var _throttle_hand: VRHand
var _engine_audio: AudioStreamPlayer3D
var _exit_button: CarButton
var _menu_was_down := false
var _gauges := {}
var _saved_view_distance := 0.0
var _saved_near := 0.0
var _velocity := Vector3.ZERO
var _on_ground := true
var _alpha := 0.0
var _elevator := 0.0
var _aileron := 0.0
var _rudder := 0.0
var _stall_side := 0.0
var _stall_warning := false
var _crash_timer := 0.0
var _weather: FlightWeather


func _ready() -> void:
	add_to_group("flight_mode")
	visible = false


func enter_from_pad() -> void:
	var found := get_tree().get_first_node_in_group("player") as XRPlayer
	if found:
		enter(found)


func enter(who: XRPlayer) -> void:
	if active or who == null or who.seat != null:
		return
	player = who
	active = true
	visible = true
	_sandbox_spawn = player.get_spawn()
	_reset_flight_state()
	_build_airfield()
	_build_aircraft()
	player.sit_in(_seat)
	player.set_status("")
	_saved_view_distance = player.camera.far
	player.camera.far = FLIGHT_VIEW_DISTANCE
	_saved_near = player.camera.near
	player.camera.near = COCKPIT_NEAR
	_build_weather()
	_update_gauges()
	_update_flight_display()


func exit_mode() -> void:
	if not active:
		return
	active = false
	engine_on = false
	_starting = false
	if is_instance_valid(_engine_audio):
		_engine_audio.stop()
	if is_instance_valid(_weather):
		_weather.restore()
	_weather = null
	if is_instance_valid(player):
		if _saved_view_distance > 0.0:
			player.camera.far = _saved_view_distance
		if _saved_near > 0.0:
			player.camera.near = _saved_near
		if player.seat == _seat:
			player.stand_up(_sandbox_spawn)
		player.set_spawn(_sandbox_spawn)
		player.teleport(_sandbox_spawn)
		player.set_status("")
	if is_instance_valid(_airfield):
		_airfield.queue_free()
	_airfield = null
	_aircraft = null
	_seat = null
	_yoke = null
	_throttle_control = null
	_yoke_wheel = null
	_throttle_visual = null
	_yoke_hand = null
	_throttle_hand = null
	_controls.clear()
	_gauges.clear()
	visible = false
	player = null


func _reset_flight_state() -> void:
	engine_on = false
	_starting = false
	_start_timer = 0.0
	_master_on = false
	_fuel_on = false
	_mixture_rich = false
	_primer_pumps = 0
	_magneto = 0
	_throttle = 0.0
	_flaps = 0
	_brakes_on = true
	_airspeed = 0.0
	_vertical_speed = 0.0
	_fuel_gallons = 40.0
	_pitch = 0.0
	_roll = 0.0
	_heading = 0.0
	_status_timer = 0.0
	_message_text = ""
	_message_timer = 0.0
	_menu_was_down = false
	_velocity = Vector3.ZERO
	_on_ground = true
	_alpha = 0.0
	_elevator = 0.0
	_aileron = 0.0
	_rudder = 0.0
	_stall_side = 0.0
	_stall_warning = false
	_crash_timer = 0.0
	_controls.clear()


func _build_airfield() -> void:
	_airfield = Node3D.new()
	_airfield.name = "TrainerAirfield"
	add_child(_airfield)
	var grass := LevelBuilder.color_material(Color(0.28, 0.38, 0.22), 0.95)
	var asphalt := LevelBuilder.color_material(Color(0.17, 0.18, 0.18), 0.9)
	var paint := LevelBuilder.color_material(Color(0.94, 0.92, 0.8), 0.75)
	var concrete := LevelBuilder.color_material(Color(0.42, 0.43, 0.4), 0.9)
	var ground := LevelBuilder.visual_box(_airfield, Vector3(48000.0, 0.15, 48000.0), Vector3(0, -0.205, 0), grass)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	LevelBuilder.block(_airfield, Vector3(28.0, 0.12, RUNWAY_LENGTH), Vector3(0, -0.06, -390.0), asphalt)
	LevelBuilder.block(_airfield, Vector3(62.0, 0.10, 175.0), Vector3(0, -0.062, 105.0), concrete)
	LevelBuilder.block(_airfield, Vector3(14.0, 0.08, 270.0), Vector3(0, -0.052, -125.0), asphalt)

	for side in [-1.0, 1.0]:
		LevelBuilder.visual_box(_airfield, Vector3(0.28, 0.015, RUNWAY_LENGTH - 24.0),
				Vector3(side * 12.3, 0.008, -390.0), paint)
		for z in range(-1040, 301, 80):
			LevelBuilder.visual_box(_airfield, Vector3(0.35, 0.02, 4.2),
					Vector3(0, 0.012, z), paint)
		for z in [-1060.0, 280.0]:
			for index in range(5):
				LevelBuilder.visual_box(_airfield, Vector3(0.85, 0.02, 24.0),
						Vector3(side * (1.15 + index * 1.65), 0.012, z), paint)
	for z in range(-1060, 301, 100):
		for side in [-1.0, 1.0]:
			var lamp := LevelBuilder.visual_box(_airfield, Vector3(0.12, 0.55, 0.12),
					Vector3(side * 14.2, 0.28, z), LevelBuilder.color_material(Color(0.8, 0.88, 1.0), 0.3, 1.8))
			lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_build_hangar(concrete)
	_build_tower(concrete)
	LevelBuilder.label(_airfield, "CEDAR VALLEY AIRFIELD  |  RUNWAY 18 / 36",
			Vector3(0, 0.05, 157.0), 0.012, false, 44)
	LevelBuilder.label(_airfield, "FLIGHT MODE EXIT",
			Vector3(10.0, 0.05, 61.0), 0.009, false, 36)
	var exit_pad := LevelBuilder.stand_pad(_airfield, Vector3(10.0, 0.0, 57.0), "EXIT FLIGHT MODE", 2.0)
	exit_pad.activated.connect(exit_mode)
	_build_scenery()


func _build_hangar(concrete: Material) -> void:
	var hangar := Node3D.new()
	hangar.name = "Hangar"
	hangar.position = Vector3(38.0, 0.0, 135.0)
	_airfield.add_child(hangar)
	LevelBuilder.block(hangar, Vector3(36.0, 8.0, 24.0), Vector3(0, 4.0, 0), concrete)
	var door := LevelBuilder.color_material(Color(0.19, 0.22, 0.23), 0.75)
	LevelBuilder.visual_box(hangar, Vector3(20.0, 6.0, 0.16), Vector3(0, 3.0, 12.1), door)
	LevelBuilder.visual_box(hangar, Vector3(38.0, 0.6, 25.0), Vector3(0, 8.2, 0),
			LevelBuilder.color_material(Color(0.31, 0.33, 0.32), 0.8))
	LevelBuilder.label(hangar, "CEDAR VALLEY FLIGHT SCHOOL", Vector3(0, 6.4, 12.3), 0.008, false, 44)


func _build_tower(concrete: Material) -> void:
	var tower := Node3D.new()
	tower.name = "ControlTower"
	tower.position = Vector3(-48.0, 0.0, 120.0)
	_airfield.add_child(tower)
	LevelBuilder.block(tower, Vector3(7.0, 14.0, 7.0), Vector3(0, 7.0, 0), concrete)
	LevelBuilder.block(tower, Vector3(11.0, 3.2, 11.0), Vector3(0, 15.0, 0),
			LevelBuilder.color_material(Color(0.24, 0.34, 0.37), 0.4))
	LevelBuilder.visual_box(tower, Vector3(0.25, 2.0, 11.1), Vector3(0, 15.0, 0),
			LevelBuilder.color_material(Color(0.48, 0.75, 0.8, 0.55), 0.25))
	LevelBuilder.label(tower, "TOWER", Vector3(0, 17.0, 5.8), 0.008, false, 42)


func _build_aircraft() -> void:
	_aircraft = Node3D.new()
	_aircraft.name = "CessnaTrainer"
	_aircraft.position = START_POSITION
	_airfield.add_child(_aircraft)
	_build_aircraft_visuals()
	_build_cockpit()
	_build_yoke_and_throttle()
	_build_engine_audio()


## The trainer, built to roughly real proportions. Aircraft-local coordinates: the ground is at
## y = -0.28 (START_POSITION.y), the nose points along -Z and the pilot's eye is at EYE.
func _build_aircraft_visuals() -> void:
	var white := LevelBuilder.color_material(Color(0.88, 0.89, 0.86), 0.45)
	var red := LevelBuilder.color_material(Color(0.72, 0.12, 0.09), 0.42)
	var blue := LevelBuilder.color_material(Color(0.12, 0.25, 0.55), 0.45)
	var glass := LevelBuilder.color_material(Color(0.6, 0.75, 0.82, 0.07), 0.08)
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var rubber := LevelBuilder.color_material(Color(0.075, 0.08, 0.08), 0.82)
	var metal := LevelBuilder.color_material(Color(0.5, 0.52, 0.52), 0.35)
	var interior := LevelBuilder.color_material(Color(0.36, 0.34, 0.31), 0.85)
	var carpet := LevelBuilder.color_material(Color(0.2, 0.2, 0.22), 0.95)
	var seat := LevelBuilder.color_material(Color(0.32, 0.24, 0.18), 0.8)

	# Cabin: floor, lower walls, roof and window frames.
	_box(_aircraft, Vector3(1.1, 0.06, 2.3), Vector3(0, 0.44, 0.25), carpet)
	_box(_aircraft, Vector3(1.16, 0.3, 2.4), Vector3(0, 0.27, 0.25), white)
	for side in [-1.0, 1.0]:
		_box(_aircraft, Vector3(0.05, 0.7, 2.2), Vector3(side * 0.57, 0.79, 0.25), white)
		_box(_aircraft, Vector3(0.02, 0.66, 2.1), Vector3(side * 0.54, 0.79, 0.25), interior)
		# Big side windows with thin frames between them.
		_box(_aircraft, Vector3(0.02, 0.62, 1.3), Vector3(side * 0.57, 1.45, -0.05), glass)
		_box(_aircraft, Vector3(0.02, 0.5, 0.55), Vector3(side * 0.57, 1.42, 1.02), glass)
		for z in [-0.72, 0.62, 1.32]:
			_box(_aircraft, Vector3(0.05, 0.66, 0.05), Vector3(side * 0.57, 1.45, z), white)
		_box(_aircraft, Vector3(0.05, 0.05, 2.1), Vector3(side * 0.57, 1.14, 0.3), white)
		# Door handle and armrest inside.
		_box(_aircraft, Vector3(0.04, 0.05, 0.25), Vector3(side * 0.51, 0.98, 0.1), interior)
	_box(_aircraft, Vector3(1.2, 0.05, 2.2), Vector3(0, 1.79, 0.3), white)
	_box(_aircraft, Vector3(1.08, 0.02, 2.0), Vector3(0, 1.755, 0.35), interior)
	# Windshield, sloping back from the glare shield to the roof, with a centre strip.
	var windshield := _box(_aircraft, Vector3(1.1, 0.02, 0.64), Vector3(0, 1.54, -0.62), glass)
	windshield.rotation.x = deg_to_rad(-50.0)
	var strip := _box(_aircraft, Vector3(0.03, 0.025, 0.64), Vector3(0, 1.54, -0.62), white)
	strip.rotation.x = deg_to_rad(-50.0)
	_box(_aircraft, Vector3(1.0, 0.45, 0.02), Vector3(0, 1.48, 1.62), glass)
	_box(_aircraft, Vector3(1.16, 0.4, 0.05), Vector3(0, 1.0, 1.62), white)

	# Seats (pilot on the left, passenger on the right, bench behind).
	for x in [EYE.x, -EYE.x]:
		_box(_aircraft, Vector3(0.46, 0.12, 0.5), Vector3(x, 0.74, 0.25), seat)
		_box(_aircraft, Vector3(0.46, 0.7, 0.1), Vector3(x, 1.1, 0.53), seat)
		_box(_aircraft, Vector3(0.3, 0.24, 0.08), Vector3(x, 1.55, 0.55), seat)
		_box(_aircraft, Vector3(0.36, 0.28, 0.4), Vector3(x, 0.55, 0.25), interior)
	_box(_aircraft, Vector3(1.0, 0.12, 0.45), Vector3(0, 0.74, 1.2), seat)
	_box(_aircraft, Vector3(1.0, 0.65, 0.1), Vector3(0, 1.08, 1.45), seat)
	# Rudder pedals.
	for x in [EYE.x - 0.1, EYE.x + 0.1, -EYE.x - 0.1, -EYE.x + 0.1]:
		var pedal := _box(_aircraft, Vector3(0.07, 0.12, 0.02), Vector3(x, 0.58, -0.82), metal)
		pedal.rotation.x = deg_to_rad(-30.0)

	# Engine cowling and propeller.
	_box(_aircraft, Vector3(1.0, 0.72, 1.05), Vector3(0, 0.82, -1.38), white)
	_box(_aircraft, Vector3(0.86, 0.6, 0.6), Vector3(0, 0.8, -2.15), white)
	_box(_aircraft, Vector3(0.6, 0.18, 0.12), Vector3(0, 0.62, -2.47), LevelBuilder.color_material(Color(0.05, 0.05, 0.05), 0.8))
	_box(_aircraft, Vector3(1.0, 0.05, 0.9), Vector3(0, 1.19, -1.4), white)
	_box(_aircraft, Vector3(0.06, 0.1, 0.3), Vector3(0.52, 0.62, -1.6), metal)
	var spinner := _cylinder_mesh(_aircraft, 0.04, 0.32, Vector3(0, 0.86, -2.6), white, Vector3(-90, 0, 0))
	(spinner.mesh as CylinderMesh).bottom_radius = 0.17
	_propeller = Node3D.new()
	_propeller.name = "Propeller"
	_propeller.position = Vector3(0, 0.86, -2.55)
	_aircraft.add_child(_propeller)
	var blade_material := LevelBuilder.color_material(Color(0.12, 0.12, 0.12), 0.5)
	for angle in [10.0, 190.0]:
		var blade := _box(_propeller, Vector3(0.12, 0.88, 0.035), Vector3.ZERO, blade_material)
		blade.rotation.z = deg_to_rad(angle)
		blade.position = Vector3(sin(deg_to_rad(-angle)), cos(deg_to_rad(angle)), 0.0) * 0.44
		var tip := _box(blade, Vector3(0.121, 0.09, 0.036), Vector3(0, 0.4, 0), red)
		tip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Tail cone, getting thinner and with the bottom sweeping up.
	_box(_aircraft, Vector3(1.0, 1.25, 1.0), Vector3(0, 1.16, 1.98), white)
	_box(_aircraft, Vector3(0.78, 0.9, 1.3), Vector3(0, 1.3, 3.1), white)
	_box(_aircraft, Vector3(0.52, 0.6, 1.3), Vector3(0, 1.43, 4.3), white)
	_box(_aircraft, Vector3(0.32, 0.36, 0.9), Vector3(0, 1.52, 5.3), white)
	for side in [-1.0, 1.0]:
		_box(_aircraft, Vector3(0.02, 0.08, 4.2), Vector3(side * 0.42, 1.05, 3.0), blue)
		_box(_aircraft, Vector3(0.02, 0.05, 2.3), Vector3(side * 0.585, 1.02, 0.1), blue)
	# Horizontal tail and fin.
	_box(_aircraft, Vector3(3.4, 0.07, 0.85), Vector3(0, 1.5, 5.45), white)
	_box(_aircraft, Vector3(3.4, 0.072, 0.3), Vector3(0, 1.5, 5.95), red)
	var fin := _box(_aircraft, Vector3(0.08, 1.35, 1.0), Vector3(0, 2.25, 5.35), white)
	fin.rotation.x = deg_to_rad(-28.0)
	var rudder := _box(_aircraft, Vector3(0.082, 1.2, 0.3), Vector3(0, 2.15, 5.95), red)
	rudder.rotation.x = deg_to_rad(-12.0)

	# High wing above the cabin, with red tips and two struts.
	_box(_aircraft, Vector3(11.0, 0.14, 1.5), Vector3(0, 1.88, -0.12), white)
	_box(_aircraft, Vector3(11.02, 0.02, 0.06), Vector3(0, 1.81, -0.85), LevelBuilder.color_material(Color(0.7, 0.72, 0.7), 0.4))
	for side in [-1.0, 1.0]:
		_box(_aircraft, Vector3(0.3, 0.145, 1.5), Vector3(side * 5.36, 1.88, -0.12), red)
		_box(_aircraft, Vector3(2.4, 0.1, 0.4), Vector3(side * 3.6, 1.86, 0.48), white)
		var strut := _box(_aircraft, Vector3(2.55, 0.04, 0.06), Vector3(side * 1.65, 1.2, 0.05), metal)
		strut.rotation.z = deg_to_rad(side * 26.0)
		# Navigation lights.
		_box(_aircraft, Vector3(0.05, 0.05, 0.1), Vector3(side * 5.53, 1.88, -0.75),
				LevelBuilder.color_material(Color(0.1, 1.0, 0.3) if side > 0 else Color(1.0, 0.15, 0.1), 0.3, 2.5))

	# Landing gear: spring legs, wheels and fairings. Wheel bottoms touch the ground (y -0.28).
	for side in [-1.0, 1.0]:
		var leg := _box(_aircraft, Vector3(0.06, 0.75, 0.1), Vector3(side * 0.88, 0.2, 0.45), metal)
		leg.rotation.z = deg_to_rad(side * 50.0)
		_cylinder_mesh(_aircraft, 0.24, 0.13, Vector3(side * 1.18, -0.04, 0.45), rubber, Vector3(0, 0, 90))
		_cylinder_mesh(_aircraft, 0.12, 0.14, Vector3(side * 1.18, -0.04, 0.45), metal, Vector3(0, 0, 90))
		_sphere_mesh(_aircraft, Vector3(side * 1.18, 0.02, 0.45), Vector3(0.2, 0.32, 0.75), white)
		# Boarding step.
		_box(_aircraft, Vector3(0.2, 0.03, 0.12), Vector3(side * 0.75, 0.15, 0.2), metal)
	_box(_aircraft, Vector3(0.07, 0.5, 0.07), Vector3(0, 0.12, -2.1), metal)
	_cylinder_mesh(_aircraft, 0.19, 0.1, Vector3(0, -0.09, -2.1), rubber, Vector3(0, 0, 90))
	_sphere_mesh(_aircraft, Vector3(0, -0.03, -2.1), Vector3(0.16, 0.26, 0.6), white)
	_add_sign(_aircraft, "N172SB", Vector3(0.43, 1.25, 3.2), 90.0, 0.006, Color(0.12, 0.2, 0.45))
	_add_sign(_aircraft, "N172SB", Vector3(-0.43, 1.25, 3.2), -90.0, 0.006, Color(0.12, 0.2, 0.45))


func _add_sign(parent: Node3D, text: String, where: Vector3, yaw_deg: float, pixel: float, color: Color) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.position = where
	label.rotation_degrees.y = yaw_deg
	label.pixel_size = pixel
	label.font_size = 48
	label.outline_size = 0
	label.modulate = color
	parent.add_child(label)
	return label


func _build_cockpit() -> void:
	_seat = Node3D.new()
	_seat.name = "PilotSeat"
	_seat.position = EYE
	_aircraft.add_child(_seat)
	var panel_material := LevelBuilder.color_material(Color(0.13, 0.14, 0.15), 0.6)
	var face_material := LevelBuilder.color_material(Color(0.2, 0.21, 0.22), 0.5)
	# Glare shield, instrument panel and the space under it.
	_box(_aircraft, Vector3(1.1, 0.04, 0.24), Vector3(0, 1.3, -0.74), panel_material)
	_box(_aircraft, Vector3(1.1, 0.52, 0.04), Vector3(0, 1.04, -0.8), face_material)
	_box(_aircraft, Vector3(1.1, 0.5, 0.35), Vector3(0, 0.6, -1.0), panel_material)
	_box(_aircraft, Vector3(1.1, 0.04, 0.12), Vector3(0, 0.79, -0.76), panel_material)

	# Six main instruments in front of the pilot.
	var columns := [EYE.x - 0.17, EYE.x, EYE.x + 0.17]
	_gauges.clear()
	_make_dial("asi", Vector3(columns[0], 1.18, PANEL_Z), "KNOTS", 0.0, 160.0, 8, 270.0)
	_make_attitude(Vector3(columns[1], 1.18, PANEL_Z))
	_make_dial("alt", Vector3(columns[2], 1.18, PANEL_Z), "ALT x100 FT", 0.0, 10.0, 10, 360.0)
	_make_dial("tach", Vector3(columns[0], 1.0, PANEL_Z), "RPM x100", 0.0, 30.0, 6, 270.0)
	_make_dial("hdg", Vector3(columns[1], 1.0, PANEL_Z), "HEADING", 0.0, 360.0, 0, 360.0)
	_make_dial("vsi", Vector3(columns[2], 1.0, PANEL_Z), "VS x100 FPM", -20.0, 20.0, 4, 270.0)

	# Text display on the right side of the panel: checklist, messages, fuel and flaps.
	_flight_display = Label3D.new()
	# Clear of the dark backing panel: when both sat at the same depth the text flickered.
	_flight_display.position = Vector3(0.28, 1.14, PANEL_Z + 0.006)
	_flight_display.pixel_size = 0.00042
	_flight_display.font_size = 32
	_flight_display.outline_size = 4
	_flight_display.modulate = Color(0.63, 1.0, 0.72)
	_flight_display.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_flight_display.width = 1000.0
	_flight_display.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_flight_display.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	_aircraft.add_child(_flight_display)
	_box(_aircraft, Vector3(0.44, 0.27, 0.004), Vector3(0.28, 1.14, PANEL_Z - 0.001), LevelBuilder.color_material(Color(0.02, 0.04, 0.03), 0.3))

	# Switches and engine controls along the bottom of the panel.
	var controls := [
		["MASTER", Vector3(-0.47, 0.88, PANEL_Z), _toggle_master],
		["FUEL", Vector3(-0.37, 0.88, PANEL_Z), _toggle_fuel],
		["MAGNETO", Vector3(-0.27, 0.88, PANEL_Z), _cycle_magneto],
		["START", Vector3(-0.17, 0.88, PANEL_Z), _starter_pressed],
		["PRIMER", Vector3(-0.07, 0.88, PANEL_Z), _prime_engine],
		["MIXTURE", Vector3(0.12, 0.88, PANEL_Z), _toggle_mixture],
		["FLAPS", Vector3(0.3, 0.88, PANEL_Z), _cycle_flaps],
		["BRAKES", Vector3(0.41, 0.88, PANEL_Z), _toggle_brakes],
	]
	for entry: Array in controls:
		var name: String = entry[0]
		var callback: Callable = entry[2]
		var button := CarButton.make(_aircraft, name, entry[1], Basis.IDENTITY, 0.085,
				Color(0.16, 0.2, 0.19), Color(0.22, 0.9, 0.55), 0.00045)
		button.pressed.connect(callback)
		_controls[name] = button
	_exit_button = CarButton.make(_aircraft, "EXIT", Vector3(0.44, 1.26, PANEL_Z), Basis.IDENTITY, 0.08,
			Color(0.3, 0.16, 0.14), Color(1.0, 0.28, 0.15), 0.0005)
	_exit_button.pressed.connect(exit_mode)
	_controls["EXIT"] = _exit_button
	var weather_button := CarButton.make(_aircraft, "WEATHER", Vector3(0.3, 0.967, PANEL_Z), Basis.IDENTITY, 0.07,
			Color(0.14, 0.18, 0.24), Color(0.4, 0.7, 1.0), 0.0004)
	weather_button.pressed.connect(_cycle_weather)
	_controls["WEATHER"] = weather_button
	_update_switch_lights()


## A round gauge with numbers and a needle. `sweep` is how far the needle turns from min to max.
func _make_dial(key: String, center: Vector3, title: String, min_value: float, max_value: float,
		numbers: int, sweep: float) -> void:
	var dial := Node3D.new()
	dial.name = "Gauge_" + key
	dial.position = center
	_aircraft.add_child(dial)
	var face := _cylinder_mesh(dial, GAUGE_RADIUS, 0.01, Vector3.ZERO,
			LevelBuilder.color_material(Color(0.04, 0.04, 0.05), 0.4), Vector3(90, 0, 0))
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bezel := TorusMesh.new()
	bezel.inner_radius = GAUGE_RADIUS
	bezel.outer_radius = GAUGE_RADIUS + 0.007
	var bezel_node := MeshInstance3D.new()
	bezel_node.mesh = bezel
	bezel_node.rotation_degrees.x = 90.0
	bezel_node.material_override = LevelBuilder.color_material(Color(0.25, 0.26, 0.27), 0.3)
	dial.add_child(bezel_node)
	var start := 225.0 if sweep < 360.0 else 90.0
	if key == "vsi":
		start = 225.0
	for i in numbers + (1 if sweep < 360.0 else 0):
		var f := float(i) / float(numbers)
		var angle := deg_to_rad(start - f * sweep)
		var value := min_value + (max_value - min_value) * f
		var number := Label3D.new()
		number.text = str(int(round(absf(value)))) if key != "vsi" else str(int(round(value)))
		number.pixel_size = 0.00028
		number.font_size = 32
		number.outline_size = 0
		number.position = Vector3(cos(angle), sin(angle), 0) * GAUGE_RADIUS * 0.72 + Vector3(0, 0, 0.007)
		dial.add_child(number)
	if key == "hdg":
		for i in 4:
			var angle := deg_to_rad(90.0 - i * 90.0)
			var letter := Label3D.new()
			letter.text = ["N", "E", "S", "W"][i]
			letter.pixel_size = 0.00034
			letter.font_size = 32
			letter.outline_size = 0
			letter.modulate = Color(1.0, 0.85, 0.4) if i == 0 else Color.WHITE
			letter.position = Vector3(cos(angle), sin(angle), 0) * GAUGE_RADIUS * 0.72 + Vector3(0, 0, 0.007)
			dial.add_child(letter)
	var label := Label3D.new()
	label.text = title
	label.pixel_size = 0.00018
	label.font_size = 32
	label.outline_size = 0
	label.modulate = Color(0.75, 0.8, 0.85)
	label.position = Vector3(0, -GAUGE_RADIUS * 0.4, 0.007)
	dial.add_child(label)
	var readout := Label3D.new()
	readout.pixel_size = 0.00026
	readout.font_size = 32
	readout.outline_size = 0
	readout.modulate = Color(1.0, 0.85, 0.4)
	readout.position = Vector3(0, GAUGE_RADIUS * 0.32, 0.007)
	dial.add_child(readout)
	var pivot := Node3D.new()
	pivot.position = Vector3(0, 0, 0.009)
	dial.add_child(pivot)
	var needle_material := LevelBuilder.color_material(Color(0.95, 0.95, 0.9), 0.4, 0.6)
	_box(pivot, Vector3(0.004, GAUGE_RADIUS * 0.85, 0.002), Vector3(0, GAUGE_RADIUS * 0.4, 0), needle_material)
	_cylinder_mesh(pivot, 0.006, 0.004, Vector3(0, 0, 0.002), LevelBuilder.color_material(Color(0.1, 0.1, 0.1), 0.4), Vector3(90, 0, 0))
	_gauges[key] = {"needle": pivot, "readout": readout, "min": min_value, "max": max_value,
			"start": start, "sweep": sweep}


func _make_attitude(center: Vector3) -> void:
	var dial := Node3D.new()
	dial.name = "Gauge_attitude"
	dial.position = center
	_aircraft.add_child(dial)
	var quad := QuadMesh.new()
	quad.size = Vector2(GAUGE_RADIUS * 2.0, GAUGE_RADIUS * 2.0)
	var shader := Shader.new()
	shader.code = ATTITUDE_SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	var face := MeshInstance3D.new()
	face.mesh = quad
	face.material_override = material
	face.position.z = 0.006
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dial.add_child(face)
	var bezel := TorusMesh.new()
	bezel.inner_radius = GAUGE_RADIUS
	bezel.outer_radius = GAUGE_RADIUS + 0.007
	var bezel_node := MeshInstance3D.new()
	bezel_node.mesh = bezel
	bezel_node.rotation_degrees.x = 90.0
	bezel_node.material_override = LevelBuilder.color_material(Color(0.25, 0.26, 0.27), 0.3)
	dial.add_child(bezel_node)
	_gauges["attitude"] = {"material": material}


## Moves the needles. Runs every physics frame so they move smoothly.
func _update_gauges() -> void:
	if _gauges.is_empty():
		return
	var altitude_ft := maxf((_aircraft.position.y - START_POSITION.y) * FEET_PER_METER, 0.0)
	var rpm := _rpm()
	var values := {
		"asi": _airspeed * KNOTS_PER_MPS,
		"alt": fmod(altitude_ft, 1000.0) / 100.0,
		"tach": rpm / 100.0,
		"hdg": fposmod(rad_to_deg(_compass_heading()), 360.0),
		"vsi": _vertical_speed * FEET_PER_METER * 60.0 / 100.0,
	}
	var readouts := {
		"asi": "%d" % int(round(values.asi)),
		"alt": "%d" % int(round(altitude_ft)),
		"tach": "%d" % int(round(rpm)),
		"hdg": "%03d" % int(round(values.hdg)) if int(round(values.hdg)) != 360 else "000",
		"vsi": "%+d" % int(round(values.vsi * 100.0)),
	}
	for key: String in values:
		var gauge: Dictionary = _gauges.get(key, {})
		if gauge.is_empty():
			continue
		var f := clampf((float(values[key]) - float(gauge.min)) / (float(gauge.max) - float(gauge.min)), 0.0, 1.0)
		var angle := float(gauge.start) - f * float(gauge.sweep)
		if key == "hdg":
			angle = 90.0 - float(values[key])
		(gauge.needle as Node3D).rotation.z = deg_to_rad(angle - 90.0)
		(gauge.readout as Label3D).text = String(readouts[key])
	var attitude: Dictionary = _gauges.get("attitude", {})
	if not attitude.is_empty():
		var material := attitude.material as ShaderMaterial
		material.set_shader_parameter("pitch", _pitch)
		material.set_shader_parameter("roll", _roll)


## Compass heading in radians (0 = north along -Z, turning clockwise seen from above).
func _compass_heading() -> float:
	return -_heading


func _build_yoke_and_throttle() -> void:
	var dark := LevelBuilder.color_material(Color(0.12, 0.13, 0.13), 0.45)
	var yoke_anchor := Node3D.new()
	yoke_anchor.name = "YokeAnchor"
	yoke_anchor.position = Vector3(EYE.x, 0.93, -0.46)
	_aircraft.add_child(yoke_anchor)
	_yoke = CarControl.make(yoke_anchor, Vector3(0.4, 0.28, 0.2), Vector3.ZERO, "Yoke")
	_yoke.on_grab = _on_yoke_grab
	_yoke.on_release = _on_yoke_release
	_yoke.on_click = func() -> void: pass
	# Shaft from the panel to the yoke.
	_cylinder_mesh(_aircraft, 0.018, 0.34, Vector3(EYE.x, 0.93, -0.64), LevelBuilder.color_material(Color(0.6, 0.6, 0.62), 0.25), Vector3(90, 0, 0))
	# Ram's horn yoke: a centre hub, a bar and two hand grips.
	_yoke_wheel = MeshInstance3D.new()
	var hub := BoxMesh.new()
	hub.size = Vector3(0.12, 0.07, 0.05)
	_yoke_wheel.mesh = hub
	_yoke_wheel.material_override = dark
	yoke_anchor.add_child(_yoke_wheel)
	_box(_yoke_wheel, Vector3(0.34, 0.035, 0.035), Vector3(0, -0.01, 0), dark)
	for side in [-1.0, 1.0]:
		_box(_yoke_wheel, Vector3(0.035, 0.13, 0.04), Vector3(side * 0.17, 0.04, 0), dark)
		_box(_yoke_wheel, Vector3(0.02, 0.02, 0.03), Vector3(side * 0.17, 0.11, 0), LevelBuilder.color_material(Color(0.7, 0.15, 0.1), 0.5))
	var badge := Label3D.new()
	badge.text = "CESSNA-STYLE"
	badge.pixel_size = 0.0002
	badge.font_size = 32
	badge.outline_size = 0
	badge.position = Vector3(0, 0.0, 0.026)
	_yoke_wheel.add_child(badge)

	var throttle_anchor := Node3D.new()
	throttle_anchor.name = "ThrottleAnchor"
	throttle_anchor.position = Vector3(0.02, 0.9, -0.72)
	_aircraft.add_child(throttle_anchor)
	_throttle_control = CarControl.make(throttle_anchor, Vector3(0.1, 0.1, 0.22), Vector3(0, 0, 0.06), "Throttle")
	_throttle_control.on_grab = _on_throttle_grab
	_throttle_control.on_release = _on_throttle_release
	_throttle_control.on_click = func() -> void: pass
	_throttle_visual = Node3D.new()
	_throttle_visual.name = "ThrottleLever"
	throttle_anchor.add_child(_throttle_visual)
	_cylinder_mesh(_throttle_visual, 0.008, 0.16, Vector3(0, 0, 0.08), LevelBuilder.color_material(Color(0.6, 0.6, 0.62), 0.25), Vector3(90, 0, 0))
	_cylinder_mesh(_throttle_visual, 0.022, 0.03, Vector3(0, 0, 0.16), dark, Vector3(90, 0, 0))
	var throttle_label := Label3D.new()
	throttle_label.text = "THROTTLE"
	throttle_label.pixel_size = 0.00025
	throttle_label.font_size = 32
	throttle_label.outline_size = 0
	throttle_label.position = Vector3(0.02, 0.945, PANEL_Z + 0.002)
	_aircraft.add_child(throttle_label)


## Fields, woods and a lake around the airfield so there's something to see from the air.
func _build_scenery() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 172
	var field_colors := [Color(0.36, 0.45, 0.22), Color(0.5, 0.48, 0.25), Color(0.3, 0.38, 0.2),
			Color(0.55, 0.5, 0.3), Color(0.25, 0.33, 0.18)]
	var field_materials: Array[Material] = []
	for color: Color in field_colors:
		field_materials.append(LevelBuilder.color_material(color, 0.95))
	for i in 140:
		var where := Vector3(rng.randf_range(-5500.0, 5500.0), -0.12, rng.randf_range(-5500.0, 5500.0))
		if absf(where.x) < 120.0 and where.z > -1200.0 and where.z < 300.0:
			continue
		var size := Vector3(rng.randf_range(120.0, 420.0), 0.02, rng.randf_range(120.0, 420.0))
		var field := LevelBuilder.visual_box(_airfield, size, where, field_materials[i % field_materials.size()])
		field.rotation.y = rng.randf_range(-0.3, 0.3)
		field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var wood := LevelBuilder.color_material(Color(0.12, 0.24, 0.12), 0.95)
	for i in 70:
		var where := Vector3(rng.randf_range(-5000.0, 5000.0), 6.0, rng.randf_range(-5000.0, 5000.0))
		if absf(where.x) < 200.0 and where.z > -1500.0 and where.z < 400.0:
			continue
		var forest := LevelBuilder.visual_box(_airfield, Vector3(rng.randf_range(60.0, 240.0), 12.0, rng.randf_range(60.0, 240.0)), where, wood)
		forest.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var lake := LevelBuilder.visual_box(_airfield, Vector3(900.0, 0.02, 600.0), Vector3(-1400.0, -0.1, -900.0),
			LevelBuilder.color_material(Color(0.15, 0.32, 0.45), 0.15))
	lake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var hill := LevelBuilder.color_material(Color(0.32, 0.36, 0.24), 0.95)
	for i in 12:
		var angle := rng.randf() * TAU
		var distance := rng.randf_range(3500.0, 5500.0)
		var mound := _sphere_mesh(_airfield, Vector3(cos(angle) * distance, -40.0, sin(angle) * distance),
				Vector3(rng.randf_range(600.0, 1400.0), rng.randf_range(160.0, 420.0), rng.randf_range(600.0, 1400.0)), hill)
		mound.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_engine_audio() -> void:
	_engine_audio = AudioStreamPlayer3D.new()
	_engine_audio.name = "EngineAudio"
	_engine_audio.stream = CarSfx.engine("inline4")
	_engine_audio.bus = "SFX"
	_engine_audio.unit_size = 24.0
	_engine_audio.max_db = 4.0
	_engine_audio.volume_db = -12.0
	_aircraft.add_child(_engine_audio)


func _physics_process(delta: float) -> void:
	if not active:
		return
	if _should_exit():
		exit_mode()
		return
	if _starting:
		_start_timer -= delta
		if _start_timer <= 0.0:
			_starting = false
			engine_on = true
			Sfx.play_at(_aircraft, Sfx.ding(), -2.0)
	_validate_engine()
	_read_controls(delta)
	_update_aircraft(delta)
	if is_instance_valid(_weather):
		var altitude := _aircraft.position.y - START_POSITION.y
		var air_velocity := _velocity - _weather.wind_at(_aircraft.global_position, altitude)
		_weather.step(delta, air_velocity, _velocity)
	_update_gauges()
	_update_switch_lights()
	_message_timer = maxf(_message_timer - delta, 0.0)
	_status_timer -= delta
	if _status_timer <= 0.0:
		_status_timer = 0.15
		_update_flight_display()


func _should_exit() -> bool:
	var menu_down := Input.is_key_pressed(KEY_ESCAPE)
	if not player.desktop_mode:
		menu_down = player.left_hand.is_button_pressed("menu_button")
	if menu_down and not _menu_was_down:
		_menu_was_down = true
		return true
	if not menu_down:
		_menu_was_down = false
	return false


func _read_controls(delta: float) -> void:
	var elevator := 0.0
	var aileron := 0.0
	var rudder := 0.0
	if player.desktop_mode:
		elevator = float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))
		aileron = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		rudder = float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
		var throttle_axis := (
			float(Input.is_physical_key_pressed(KEY_SHIFT))
			- float(Input.is_physical_key_pressed(KEY_CTRL))
		)
		_throttle = clampf(_throttle + throttle_axis * delta * 0.35, 0.0, 1.0)
	else:
		var yoke_hand := _yoke.latest_hand() if is_instance_valid(_yoke) else null
		if yoke_hand and yoke_hand == _yoke_hand:
			var yoke_local := _yoke.global_transform.affine_inverse() * yoke_hand.hold_point.global_position
			var displacement := yoke_local - _yoke_rest
			aileron = clampf(displacement.x / 0.18, -1.0, 1.0)
			elevator = clampf(displacement.z / 0.15, -1.0, 1.0)
		var throttle_hand := _throttle_control.latest_hand() if is_instance_valid(_throttle_control) else null
		if throttle_hand and throttle_hand == _throttle_hand:
			var throttle_local := _throttle_control.global_transform.affine_inverse() * throttle_hand.hold_point.global_position
			_throttle = clampf(_throttle + (_throttle_rest.z - throttle_local.z) * delta * 2.0, 0.0, 1.0)
	if not player.desktop_mode and is_instance_valid(_yoke) and _yoke.latest_hand() == null:
		var left_stick := player.left_hand.get_vector2("primary")
		var right_stick := player.right_hand.get_vector2("primary")
		elevator = clampf(-left_stick.y, -1.0, 1.0)
		aileron = clampf(right_stick.x, -1.0, 1.0)
		rudder = clampf(left_stick.x, -1.0, 1.0)
	if is_instance_valid(_yoke_wheel):
		# The yoke turns for the ailerons and slides in and out for the elevator.
		_yoke_wheel.rotation.z = -aileron * 0.6
		_yoke_wheel.position.z = elevator * 0.06
	if is_instance_valid(_throttle_visual):
		_throttle_visual.position.z = -_throttle * 0.15
	_apply_flight_controls(elevator, aileron, rudder, delta)


## Stores the stick and rudder inputs for _fly.
func _apply_flight_controls(elevator: float, aileron: float, rudder: float, _delta: float) -> void:
	_elevator = elevator
	_aileron = aileron
	_rudder = rudder


func _update_aircraft(delta: float) -> void:
	if engine_on:
		_fuel_gallons = maxf(_fuel_gallons - delta * (0.0007 + _throttle * 0.0021), 0.0)
		if _fuel_gallons <= 0.0:
			engine_on = false
			Sfx.play_at(_aircraft, Sfx.dry_click(), -3.0)
		_engine_audio.pitch_scale = 0.5 + _rpm() / 2600.0 * 0.75
		_engine_audio.volume_db = lerpf(-15.0, -7.0, _throttle)
		if not _engine_audio.playing:
			_engine_audio.play()
	else:
		_engine_audio.stop()

	if _crash_timer > 0.0:
		_crash_timer -= delta
		if _crash_timer <= 0.0:
			_reset_to_runway()
		return
	_fly(delta)
	if is_instance_valid(_propeller):
		_propeller.rotate_object_local(Vector3.FORWARD, delta * _rpm() / 60.0 * TAU * 0.25)


## Point-mass flight model. Thrust, drag, lift and gravity all act on the velocity, so
## climbing trades speed for height and diving trades height for speed. Wind from the weather
## changes the airflow over the wings: headwinds give lift, gusts and storms bounce you around.
func _fly(delta: float) -> void:
	var altitude := _aircraft.position.y - START_POSITION.y
	var wind := _weather.wind_at(_aircraft.global_position, altitude) if is_instance_valid(_weather) else Vector3.ZERO
	var air := _velocity - wind
	var airspeed := air.length()
	var aircraft_basis := _aircraft.basis.orthonormalized()
	var forward := -aircraft_basis.z
	var right := aircraft_basis.x
	var local_air := aircraft_basis.inverse() * air
	var forward_air := maxf(-local_air.z, 0.5)
	var alpha := atan2(-local_air.y, forward_air) + WING_INCIDENCE
	var sideslip := atan2(local_air.x, forward_air)
	if airspeed < 1.0:
		alpha = WING_INCIDENCE
		sideslip = 0.0
	var q := airspeed * airspeed
	# The control surfaces bite harder the faster the air flows over them.
	var authority := clampf(q / 900.0, 0.0, 1.6)

	var lift_coefficient := _lift_coefficient(alpha)
	var lift := LIFT_FACTOR * lift_coefficient * q
	var drag_coefficient := DRAG_BASE + DRAG_INDUCED * lift_coefficient * lift_coefficient + float(_flaps) * 0.0012
	var drag := LIFT_FACTOR * drag_coefficient * q
	var thrust := 0.0
	if engine_on:
		# A fixed-pitch propeller pulls hardest standing still and less as speed builds.
		thrust = _throttle * MAX_THRUST * clampf(1.0 - airspeed / PROP_LIMIT, 0.0, 1.0)
	var air_direction := air / airspeed if airspeed > 0.5 else forward
	var lift_direction := right.cross(air_direction)
	lift_direction = lift_direction.normalized() if lift_direction.length() > 0.01 else aircraft_basis.y
	var acceleration := forward * thrust - air_direction * drag + lift_direction * lift + Vector3.DOWN * GRAVITY
	# The fuselage and fin push back against air coming from the side.
	acceleration -= right * local_air.x * airspeed * LIFT_FACTOR * 1.2

	_alpha = alpha
	_airspeed = airspeed
	if _on_ground:
		_ground_roll(acceleration, sideslip, authority, delta)
	else:
		_air_rotation(alpha, sideslip, airspeed, authority, delta)
		_velocity += acceleration * delta
		_aircraft.position += _velocity * delta
		_read_attitude()
		if _aircraft.position.y <= START_POSITION.y:
			_touch_down()
	_vertical_speed = _velocity.y


## Lift coefficient for an angle of attack. Past the stall angle the wing quickly loses lift.
func _lift_coefficient(alpha: float) -> float:
	var flap_bonus := float(_flaps) * 0.017
	var coefficient := CL_ZERO + CL_SLOPE * alpha + flap_bonus
	if alpha > STALL_ALPHA:
		coefficient = maxf(CL_MAX + flap_bonus - (alpha - STALL_ALPHA) * 3.5, 0.7)
	return maxf(coefficient, -0.9)


func _ground_roll(acceleration: Vector3, sideslip: float, authority: float, delta: float) -> void:
	var heading_direction := Vector3(-sin(_heading), 0.0, -cos(_heading))
	var side_direction := Vector3(cos(_heading), 0.0, -sin(_heading))
	# How much weight is still on the wheels (none once the wings carry the aircraft).
	var load := maxf(-acceleration.y, 0.0)
	var friction := load * (ROLLING_FRICTION + (BRAKE_FRICTION if _brakes_on else 0.0))
	var along := _velocity.dot(heading_direction) + acceleration.dot(heading_direction) * delta
	# Friction slows the aircraft down but never pushes it backwards.
	if absf(along) <= friction * delta:
		along = 0.0
	else:
		along -= signf(along) * friction * delta
	# The tyres stop it sliding sideways.
	var sideways := lerpf(_velocity.dot(side_direction) + acceleration.dot(side_direction) * delta, 0.0,
			clampf(delta * 6.0, 0.0, 1.0))
	var climb := maxf(_velocity.y + acceleration.y * delta, 0.0)
	_velocity = heading_direction * along + side_direction * sideways + Vector3.UP * climb

	# Nose wheel steering at taxi speeds; the rudder takes over as speed builds.
	var ground_speed := absf(along)
	var steering := deg_to_rad(30.0) * clampf(ground_speed / 3.0, 0.0, 1.0) / (1.0 + ground_speed / 12.0)
	_heading -= _rudder * (steering + deg_to_rad(10.0) * minf(authority, 1.0)) * delta
	# A crosswind pushes on the tail, turning the nose into the wind (only while rolling).
	_heading -= sideslip * 0.3 * minf(authority, 1.0) * clampf(ground_speed / 8.0, 0.0, 1.0) * delta
	# Pulling back raises the nose once there's enough speed (rotate at about 55 knots).
	var nose_target := 0.0
	if _elevator > 0.0:
		nose_target = _elevator * ROTATE_MAX * clampf((authority - 0.35) / 0.5, 0.0, 1.0)
	_pitch = move_toward(_pitch, nose_target, deg_to_rad(8.0) * delta)
	_roll = 0.0
	_aircraft.rotation = Vector3(_pitch, _heading, 0.0)
	_aircraft.position += _velocity * delta
	if _aircraft.position.y > START_POSITION.y + 0.02:
		_on_ground = false
		_stall_side = 0.0
	elif _aircraft.position.y <= START_POSITION.y:
		_aircraft.position.y = START_POSITION.y
		_velocity.y = 0.0


## In the air the aircraft turns about its own axes. The elevator asks for an angle of attack
## and the tail swings the nose there; with the yoke centred it settles at a gentle cruise angle.
## Sideslip yaws the nose into the airflow, so banked turns come out coordinated.
func _air_rotation(alpha: float, sideslip: float, airspeed: float, authority: float, delta: float) -> void:
	var grip := clampf(authority, 0.12, 1.3)
	# Hands off, it's trimmed to fly at about 70 knots. Full back is just past the stall.
	# The vertical speed term damps the slow nose up / nose down swing (phugoid) a little.
	var alpha_target := TRIM_ALPHA + _elevator * deg_to_rad(11.0 if _elevator > 0.0 else 10.0) - _velocity.y * 0.006
	var pitch_rate := (alpha_target - alpha) * 2.0 * grip
	var roll_rate := -_aileron * deg_to_rad(65.0) * minf(authority, 1.2)
	if absf(_aileron) < 0.05:
		# The high wing slowly levels itself.
		roll_rate -= _roll * 0.25 * grip
	var yaw_rate := -_rudder * deg_to_rad(18.0) * minf(authority, 1.2) - sideslip * 2.5 * grip
	# In a stall one wing usually lets go first.
	if alpha > STALL_ALPHA:
		if _stall_side == 0.0:
			_stall_side = -1.0 if randf() < 0.5 else 1.0
		roll_rate += _stall_side * (alpha - STALL_ALPHA) * 5.0
	else:
		_stall_side = 0.0
	if is_instance_valid(_weather):
		var bump := _weather.bumps(airspeed)
		pitch_rate += bump.x
		yaw_rate += bump.y
		roll_rate += bump.z
	_aircraft.rotate_object_local(Vector3.RIGHT, pitch_rate * delta)
	_aircraft.rotate_object_local(Vector3.UP, yaw_rate * delta)
	_aircraft.rotate_object_local(Vector3.BACK, roll_rate * delta)
	_aircraft.basis = _aircraft.basis.orthonormalized()


func _read_attitude() -> void:
	var euler := _aircraft.basis.get_euler()
	_pitch = euler.x
	_heading = euler.y
	_roll = euler.z


func _touch_down() -> void:
	var sink := -_velocity.y
	var fpm := int(sink * FEET_PER_METER * 60.0)
	if sink > HARD_LANDING:
		_crash("CRASH: HIT THE GROUND AT %d FPM" % fpm)
		return
	if absf(_roll) > deg_to_rad(25.0):
		_crash("CRASH: WINGTIP HIT THE GROUND")
		return
	if _pitch < deg_to_rad(-8.0):
		_crash("CRASH: NOSE GEAR COLLAPSED")
		return
	_on_ground = true
	_aircraft.position.y = START_POSITION.y
	_velocity.y = 0.0
	_pitch = clampf(_pitch, 0.0, ROTATE_MAX)
	_roll = 0.0
	_aircraft.rotation = Vector3(_pitch, _heading, 0.0)
	if sink > 2.0:
		_show_message("HARD LANDING  %d FPM" % fpm)
		Sfx.play_at(_aircraft, Sfx.thud(), 0.0)
	elif _airspeed > 8.0:
		_show_message("TOUCHDOWN  %d FPM%s" % [fpm, "  - NICE!" if sink < 1.0 else ""])
		Sfx.play_at(_aircraft, Sfx.thud(), -8.0)


func _crash(reason: String) -> void:
	_crash_timer = 3.0
	_show_message(reason)
	Sfx.play_at(_aircraft, CarSfx.crash(), 2.0)
	engine_on = false
	_starting = false
	_throttle = 0.0
	_engine_audio.stop()
	_velocity = Vector3.ZERO
	_aircraft.position.y = START_POSITION.y
	_aircraft.rotation = Vector3(deg_to_rad(-6.0), _heading, _roll * 0.5)


func _reset_to_runway() -> void:
	_aircraft.position = START_POSITION
	_aircraft.rotation = Vector3.ZERO
	_velocity = Vector3.ZERO
	_on_ground = true
	_pitch = 0.0
	_roll = 0.0
	_heading = 0.0
	_airspeed = 0.0
	_vertical_speed = 0.0
	_brakes_on = true
	_show_message("BACK ON THE RUNWAY - RESTART THE ENGINE")


func _rpm() -> float:
	if engine_on:
		return minf(700.0 + _throttle * 1700.0 + _airspeed * 7.0, 2750.0)
	return 300.0 if _starting else 0.0


func _validate_engine() -> void:
	if not engine_on:
		return
	if not _master_on or not _fuel_on or not _mixture_rich or _magneto == 0:
		engine_on = false
		_engine_audio.stop()
		Sfx.play_at(_aircraft, Sfx.dry_click(), -3.0)


func _toggle_master() -> void:
	_master_on = not _master_on
	_show_message("MASTER SWITCH %s" % ("ON" if _master_on else "OFF"))


func _toggle_fuel() -> void:
	_fuel_on = not _fuel_on
	_show_message("FUEL SELECTOR %s" % ("ON" if _fuel_on else "OFF"))


func _prime_engine() -> void:
	if _primer_pumps < 3 and not engine_on:
		_primer_pumps += 1
	_show_message("PRIMER %d / 3" % _primer_pumps)


func _cycle_magneto() -> void:
	if engine_on:
		return
	_magneto = (_magneto + 1) % 4
	var names := ["OFF", "LEFT", "RIGHT", "BOTH"]
	_show_message("MAGNETOS %s" % names[_magneto])
	_update_switch_lights()


func _toggle_mixture() -> void:
	_mixture_rich = not _mixture_rich
	_show_message("MIXTURE %s" % ("RICH" if _mixture_rich else "IDLE CUTOFF"))


func _starter_pressed() -> void:
	if engine_on:
		engine_on = false
		_throttle = 0.0
		_engine_audio.stop()
		_show_message("ENGINE SHUT DOWN")
		return
	if _starting:
		return
	var missing: Array[String] = []
	if not _master_on:
		missing.append("MASTER")
	if not _fuel_on:
		missing.append("FUEL")
	if not _mixture_rich:
		missing.append("MIXTURE RICH")
	if _primer_pumps < 3:
		missing.append("PRIME 3 TIMES")
	if _magneto != 3:
		missing.append("MAGNETOS BOTH")
	if _fuel_gallons <= 0.0:
		missing.append("FUEL")
	if not missing.is_empty():
		_show_message("START CHECK: " + ", ".join(missing))
		Sfx.play_at(_aircraft, Sfx.dry_click(), -5.0)
		return
	_starting = true
	_start_timer = 2.2
	Sfx.play_at(_aircraft, CarSfx.starter(), 0.0)
	_show_message("STARTER ENGAGED...")


func _cycle_flaps() -> void:
	_flaps = (_flaps + 10) % 40
	Sfx.play_at(_aircraft, CarSfx.gear_shift(), -7.0)
	_show_message("FLAPS %d DEGREES" % _flaps)


func _toggle_brakes() -> void:
	_brakes_on = not _brakes_on
	_show_message("PARKING BRAKES %s" % ("SET" if _brakes_on else "RELEASED"))


func _cycle_weather() -> void:
	if not is_instance_valid(_weather):
		return
	_weather.cycle()
	_show_message("WEATHER CHANGING TO %s" % _weather.state_name())


## Weather, rain and the water drops on the cockpit windows.
func _build_weather() -> void:
	_weather = FlightWeather.new()
	_weather.name = "Weather"
	_airfield.add_child(_weather)
	_weather.setup(player.camera, _airfield.global_position.y)
	# Drop layers just inside each window (window positions match _build_aircraft_visuals).
	for side in [-1.0, 1.0]:
		var x: float = side * (0.57 - 0.016)
		_weather.add_window(_aircraft, Vector2(1.3, 0.62), Vector3(x, 1.45, -0.05), Vector3(0, 90, 0))
		_weather.add_window(_aircraft, Vector2(0.55, 0.5), Vector3(x, 1.42, 1.02), Vector3(0, 90, 0))
	var tilt := deg_to_rad(-50.0)
	var windshield_normal := Vector3(0.0, cos(tilt), sin(tilt))
	_weather.add_window(_aircraft, Vector2(1.08, 0.62), Vector3(0, 1.54, -0.62) - windshield_normal * 0.014, Vector3(-140, 0, 0))
	_weather.add_window(_aircraft, Vector2(1.0, 0.45), Vector3(0, 1.48, 1.62 - 0.016), Vector3.ZERO)


func _on_yoke_grab(hand: VRHand) -> void:
	_yoke_hand = hand
	_yoke_rest = _yoke.global_transform.affine_inverse() * hand.hold_point.global_position


func _on_yoke_release(hand: VRHand) -> void:
	if hand == _yoke_hand:
		_yoke_hand = null


func _on_throttle_grab(hand: VRHand) -> void:
	_throttle_hand = hand
	_throttle_rest = _throttle_control.global_transform.affine_inverse() * hand.hold_point.global_position


func _on_throttle_release(hand: VRHand) -> void:
	if hand == _throttle_hand:
		_throttle_hand = null


func _update_switch_lights() -> void:
	if _controls.is_empty():
		return
	(_controls["MASTER"] as CarButton).lit = _master_on
	(_controls["FUEL"] as CarButton).lit = _fuel_on
	(_controls["MIXTURE"] as CarButton).lit = _mixture_rich
	(_controls["MAGNETO"] as CarButton).lit = _magneto == 3
	(_controls["BRAKES"] as CarButton).lit = _brakes_on
	(_controls["START"] as CarButton).lit = engine_on
	(_controls["FLAPS"] as CarButton).lit = _flaps > 0


func _update_flight_display() -> void:
	if not is_instance_valid(_flight_display):
		return
	var magnetos := ["OFF", "LEFT", "RIGHT", "BOTH"]
	var heading := int(round(fposmod(rad_to_deg(_compass_heading()), 360.0))) % 360
	var lines := PackedStringArray()
	if _starting:
		lines.append("STARTER TURNING...")
	elif engine_on:
		lines.append("ENGINE RUNNING  %d RPM" % int(_rpm()))
	else:
		lines.append("COLD & DARK - START CHECKLIST")
	if not engine_on and not _starting:
		lines.append("%s MASTER ON" % _check(_master_on))
		lines.append("%s FUEL ON" % _check(_fuel_on))
		lines.append("%s MIXTURE RICH" % _check(_mixture_rich))
		lines.append("%s PRIMER x3  (%d/3)" % [_check(_primer_pumps >= 3), _primer_pumps])
		lines.append("%s MAGNETOS BOTH  (%s)" % [_check(_magneto == 3), magnetos[_magneto]])
		lines.append("   then START")
	else:
		lines.append("THROTTLE %d%%   FLAPS %d" % [int(round(_throttle * 100.0)), _flaps])
		lines.append("FUEL %.1f GAL   BRAKES %s" % [_fuel_gallons, "SET" if _brakes_on else "OFF"])
		# Switching on and off at slightly different angles keeps the warning from flickering.
		var airborne := not _on_ground and _aircraft.position.y > START_POSITION.y + 2.0
		var limit := STALL_ALPHA - deg_to_rad(4.0 if _stall_warning else 2.5)
		_stall_warning = airborne and _alpha > limit
		if _stall_warning:
			lines.append("!! STALL WARNING !!")
	if is_instance_valid(_weather):
		var wind := _weather.wind_report()
		lines.append("WX %s  WIND %03d/%02d KT" % [_weather.state_name(), int(round(wind.x)) % 360, int(round(wind.y))])
	if _message_timer > 0.0:
		lines.append("> " + _message_text)
	_flight_display.text = "
".join(lines)
	player.set_status("FLIGHT  %03d KT
ALT %d FT  HDG %03d" % [
		int(round(_airspeed * KNOTS_PER_MPS)),
		int(round((_aircraft.position.y - START_POSITION.y) * FEET_PER_METER)),
		heading])


func _check(done: bool) -> String:
	return "[x]" if done else "[ ]"


func _show_message(message: String) -> void:
	_message_text = message
	_message_timer = 3.0


func _unhandled_input(event: InputEvent) -> void:
	if not active or not player or not player.desktop_mode:
		return
	var key := event as InputEventKey
	if key and key.pressed and not key.echo:
		match key.physical_keycode:
			KEY_G:
				_cycle_flaps()
				get_viewport().set_input_as_handled()
			KEY_B:
				_toggle_brakes()
				get_viewport().set_input_as_handled()
			KEY_N:
				_cycle_weather()
				get_viewport().set_input_as_handled()
			KEY_ESCAPE:
				exit_mode()
				get_viewport().set_input_as_handled()


func _box(parent: Node3D, size: Vector3, where: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = where
	visual.material_override = material
	parent.add_child(visual)
	return visual


func _cylinder_mesh(parent: Node3D, radius: float, height: float, where: Vector3,
		material: Material, rotation_degrees := Vector3.ZERO) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 20
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = where
	visual.rotation_degrees = rotation_degrees
	visual.material_override = material
	parent.add_child(visual)
	return visual


func _sphere_mesh(parent: Node3D, where: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = where
	visual.scale = size
	visual.material_override = material
	parent.add_child(visual)
	return visual
