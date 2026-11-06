class_name FlightWeather
extends Node3D
## Changing weather for flight mode: clear, cloudy, rain and thunderstorms.
## - Wind, gusts, up/down drafts and turbulence push the aircraft around (see wind_at and bumps).
## - Rain falls around the camera, water drops run down the cockpit windows, lightning strikes
##   in storms, and the sky, sun and fog darken with the weather.
## Everything it changes in the main scene (sky, sun, fog) is put back by restore().

const STATES := [
	{"name": "CLEAR", "rain": 0.0, "cover": 0.3, "wind": 3.0, "gust": 1.0, "turbulence": 0.1, "dark": 0.0, "fog": 0.0},
	{"name": "CLOUDY", "rain": 0.0, "cover": 0.7, "wind": 6.0, "gust": 2.5, "turbulence": 0.3, "dark": 0.3, "fog": 0.15},
	{"name": "RAIN", "rain": 0.65, "cover": 0.9, "wind": 9.0, "gust": 4.5, "turbulence": 0.55, "dark": 0.6, "fog": 0.5},
	{"name": "STORM", "rain": 1.0, "cover": 1.0, "wind": 14.0, "gust": 8.0, "turbulence": 1.0, "dark": 0.85, "fog": 0.8},
]
## Seconds for the weather to blend into a new state on its own.
const BLEND_TIME := 25.0
## How long a weather state lasts before it changes (seconds).
const STATE_TIME := Vector2(70.0, 160.0)
const RAIN_DROPS := 2400
const RAIN_LIFETIME := 0.9
## Thickness of a falling rain streak (m). Thin enough to look like rain, thick enough to see.
const RAIN_WIDTH := 0.02
## Sky shader settings the weather changes (and restore() puts back).
const SKY_KEYS := ["sky_top_color", "sky_horizon_color", "ground_horizon_color", "cloud_coverage"]
## The ground in flight mode is at this height (aircraft-space y of the wheels).
var ground_height := 0.0

const DROPLET_SHADER := "
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
// Water on a window. Small beads sit still; bigger drops run along `flow_dir`, leaving trails.
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
// Size of the window in metres, so drops are the same size on every window.
uniform vec2 size = vec2(1.0, 1.0);
// Which way drops run, in UV space (+y is down the quad).
uniform vec2 flow_dir = vec2(0.0, 1.0);
// How far running drops have moved so far (metres), and how hard the airflow pushes (0..1).
uniform float travel = 0.0;
uniform float blow = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Still beads of water. Returns (body, rim): drops look like little lenses with a darker edge.
vec2 beads(vec2 p) {
	vec2 cell = p / 0.022;
	vec2 id = floor(cell);
	vec2 st = fract(cell) - 0.5;
	float n = hash12(id);
	if (n > wetness * 0.45) {
		return vec2(0.0);
	}
	vec2 offset = vec2(hash12(id + 7.1), hash12(id + 3.3)) - 0.5;
	// Each bead appears, sits a while, then is gone (and a new one forms later).
	float life = fract(TIME * (0.04 + 0.08 * hash12(id + 9.2)) + n * 13.0);
	float radius = (0.09 + 0.17 * hash12(id + 1.7)) * smoothstep(0.0, 0.04, life) * (1.0 - smoothstep(0.75, 1.0, life));
	float d = length(st - offset * 0.5);
	float body = smoothstep(radius, radius * 0.75, d);
	return vec2(body, body - smoothstep(radius * 0.75, radius * 0.4, d));
}

void fragment() {
	vec2 p = UV * size;
	vec2 f = normalize(flow_dir);
	vec2 s = vec2(-f.y, f.x);
	vec2 q = vec2(dot(p, s), dot(p, f));
	float column_width = 0.04 - 0.015 * blow;
	float column = floor(q.x / column_width);
	float cn = hash12(vec2(column, 3.7));
	float y = q.y - travel * (0.6 + 0.8 * cn) + cn * 10.0;
	float cell_height = 0.16 + 0.2 * blow;
	float row = floor(y / cell_height);
	float rn = hash12(vec2(column, row));
	float running = 0.0;
	float highlight = 0.0;
	if (rn < wetness * 0.55) {
		vec2 st = vec2(fract(q.x / column_width) - 0.5, fract(y / cell_height) - 0.5);
		float wobble = sin(y * 45.0 + cn * 6.0) * 0.14 * (1.0 - blow);
		float dx = (st.x - (hash12(vec2(column, row) + 2.0) - 0.5) * 0.4 - wobble) * column_width;
		float dy = (st.y - 0.3) * cell_height;
		float r = 0.0035 + 0.004 * rn;
		float head = smoothstep(r, r * 0.45, length(vec2(dx, dy * (0.8 - 0.4 * blow))));
		float behind = clamp(-dy / (cell_height * 0.75), 0.0, 1.0);
		float trail = smoothstep(r * 0.4, r * 0.1, abs(dx)) * step(dy, 0.0) * (1.0 - behind) * 0.55;
		running = max(head, trail);
		highlight = smoothstep(r * 0.5, 0.0, length(vec2(dx + r * 0.3, dy - r * 0.3))) * head;
	}
	vec2 still = beads(p) * (1.0 - blow * 0.85);
	float body = max(running, still.x);
	float rim = max(still.y, running * 0.5);
	// Darker edges, a clear middle and a small bright glint, like light bent through water.
	ALBEDO = mix(mix(vec3(0.55, 0.6, 0.66), vec3(0.18, 0.2, 0.23), rim), vec3(1.0), highlight);
	ALPHA = clamp(body * 0.16 + rim * 0.28 + highlight * 0.45 + wetness * 0.04, 0.0, 0.7);
}
"

var state_index := 0
## Current (blended) weather values.
var rain := 0.0
var cover := 0.3
var wind_speed := 3.0
var gust := 1.0
var turbulence := 0.1
var dark := 0.0
var fog := 0.0
## Direction the wind blows towards (radians around Y, 0 = towards +Z).
var wind_direction := 0.0

var _target: Dictionary = STATES[0]
var _blend_time := BLEND_TIME
var _state_timer := 0.0
var _time := 0.0
var _noise: FastNoiseLite
var _rng := RandomNumberGenerator.new()
var _camera: Node3D
var _rain: GPUParticles3D
var _rain_process: ParticleProcessMaterial
var _rain_mesh: BoxMesh
var _rain_audio: AudioStreamPlayer
var _wind_audio: AudioStreamPlayer
var _thunder_audio: AudioStreamPlayer
var _windows: Array[Dictionary] = []
var _droplet_shader: Shader
var _wetness := 0.0
var _lightning_timer := 8.0
var _thunder_delay := -1.0
var _flash := 0.0
var _bolt: Node3D
var _bolt_material: StandardMaterial3D
var _bolt_time := 0.0
# Main scene things we change, and their original values.
var _environment: Environment
var _sky_material: ShaderMaterial
var _sun: DirectionalLight3D
var _saved := {}


## Call once after adding to the tree. `camera` is followed by the rain.
func setup(camera: Node3D, ground: float) -> void:
	_camera = camera
	ground_height = ground
	_rng.randomize()
	_noise = FastNoiseLite.new()
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	_noise.seed = _rng.randi()
	_droplet_shader = Shader.new()
	_droplet_shader.code = DROPLET_SHADER
	wind_direction = _rng.randf() * TAU
	# Start with clear, cloudy or rainy weather (storms build up later, or with the button).
	_set_state(_rng.randi_range(0, 2), true)
	_grab_scene_settings()
	_build_rain()
	_build_audio()
	_build_bolt()


func _set_state(index: int, instant := false, blend := BLEND_TIME) -> void:
	state_index = clampi(index, 0, STATES.size() - 1)
	_target = STATES[state_index]
	_blend_time = blend
	_state_timer = _rng.randf_range(STATE_TIME.x, STATE_TIME.y)
	if instant:
		rain = _target.rain
		cover = _target.cover
		wind_speed = _target.wind
		gust = _target.gust
		turbulence = _target.turbulence
		dark = _target.dark
		fog = _target.fog
		_wetness = rain


## Next weather (button in the cockpit). It holds for a while, then keeps changing on its own.
func cycle() -> void:
	_set_state((state_index + 1) % STATES.size(), false, 6.0)
	_state_timer = 150.0


func state_name() -> String:
	return String(_target.name)


## Wind in m/s at a point. `altitude` (m above the ground) makes the wind weaker near the ground.
func wind_at(where: Vector3, altitude: float) -> Vector3:
	var t := _time
	var steady := Vector3(sin(wind_direction), 0.0, cos(wind_direction)) * wind_speed
	# Slow gusts, plus up and down drafts that get much stronger in storms.
	var gusts := Vector3(
		_noise.get_noise_2d(t * 0.25, 0.0),
		_noise.get_noise_2d(t * 0.4, 40.0) * (0.35 + 0.9 * turbulence),
		_noise.get_noise_2d(t * 0.25, 80.0)) * gust * 1.8
	# Fast, choppy turbulence that also changes as you fly through the air.
	var p := where * 0.015
	var chop := Vector3(
		_noise.get_noise_3d(p.x, p.y, p.z + t * 1.3),
		_noise.get_noise_3d(p.x + 31.0, p.y, p.z + t * 1.6),
		_noise.get_noise_3d(p.x, p.y + 17.0, p.z + t * 1.3)) * turbulence * 3.5
	var near_ground := clampf(0.5 + altitude / 250.0, 0.5, 1.0)
	var wind := (steady + gusts) * near_ground + chop * clampf(altitude / 40.0, 0.15, 1.0)
	if altitude < 3.0:
		wind.y = minf(wind.y, 0.0) * 0.2
	return wind


## Random jolts (body rotation rates, rad/s: pitch, yaw, roll) from turbulence.
func bumps(airspeed: float) -> Vector3:
	var t := _time * 2.6
	var amount := turbulence * clampf(airspeed / 30.0, 0.0, 1.5)
	return Vector3(
		_noise.get_noise_2d(t, 200.0) * 0.22,
		_noise.get_noise_2d(t, 260.0) * 0.08,
		_noise.get_noise_2d(t, 320.0) * 0.45) * amount


## Wind as the tower would read it: "from" direction in compass degrees and speed in knots.
func wind_report() -> Vector2:
	var toward := Vector3(sin(wind_direction), 0.0, cos(wind_direction))
	var from_degrees := fposmod(rad_to_deg(atan2(-toward.x, toward.z)), 360.0)
	return Vector2(from_degrees, wind_speed * 1.94384)


## A quad on a window that shows water drops. `size` is the quad size in metres.
func add_window(parent: Node3D, size: Vector2, where: Vector3, rotation_degrees: Vector3) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = size
	var material := ShaderMaterial.new()
	material.shader = _droplet_shader
	material.render_priority = 2
	material.set_shader_parameter("size", size)
	var window := MeshInstance3D.new()
	window.name = "RainOnWindow"
	window.mesh = quad
	window.material_override = material
	window.position = where
	window.rotation_degrees = rotation_degrees
	window.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(window)
	_windows.append({"node": window, "material": material, "flow": Vector2(0.0, 1.0), "travel": 0.0})
	return window


## Runs every physics frame. `air_velocity` is how the aircraft moves through the air (m/s).
func step(delta: float, air_velocity: Vector3, aircraft_velocity: Vector3) -> void:
	_time += delta
	_state_timer -= delta
	if _state_timer <= 0.0:
		_pick_next_state()
	var k := 1.0 - exp(-delta * 3.0 / _blend_time)
	rain = lerpf(rain, _target.rain, k)
	cover = lerpf(cover, _target.cover, k)
	wind_speed = lerpf(wind_speed, _target.wind, k)
	gust = lerpf(gust, _target.gust, k)
	turbulence = lerpf(turbulence, _target.turbulence, k)
	dark = lerpf(dark, _target.dark, k)
	fog = lerpf(fog, _target.fog, k)
	wind_direction += _noise.get_noise_1d(_time * 0.01 + 500.0) * delta * 0.03
	# Windows get wet quickly in rain and dry slowly afterwards.
	_wetness = move_toward(_wetness, rain, delta * (0.12 if rain > _wetness else 0.015))
	_update_lightning(delta)
	_update_rain(air_velocity, aircraft_velocity)
	_update_windows(delta, air_velocity)
	_update_sky()
	_update_audio(air_velocity.length())


func _pick_next_state() -> void:
	var next := state_index + (1 if _rng.randf() < 0.5 else -1)
	if state_index == 0:
		next = 1
	elif state_index == STATES.size() - 1:
		next = 2
	_set_state(next)


# --- Rain ---

func _build_rain() -> void:
	_rain = GPUParticles3D.new()
	_rain.name = "Rain"
	_rain.top_level = true
	_rain.amount = RAIN_DROPS
	_rain.lifetime = RAIN_LIFETIME
	_rain.preprocess = RAIN_LIFETIME
	_rain.fixed_fps = 0
	_rain.local_coords = true
	_rain.visibility_aabb = AABB(Vector3(-90, -90, -90), Vector3(180, 180, 180))
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain_process = ParticleProcessMaterial.new()
	_rain_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_rain_process.emission_box_extents = Vector3(24.0, 16.0, 24.0)
	_rain_process.gravity = Vector3.ZERO
	_rain_process.spread = 1.5
	_rain_process.particle_flag_align_y = true
	_rain.process_material = _rain_process
	_rain_mesh = BoxMesh.new()
	_rain_mesh.size = Vector3(RAIN_WIDTH, 0.5, RAIN_WIDTH)
	var drop_material := StandardMaterial3D.new()
	drop_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_material.albedo_color = Color(0.78, 0.82, 0.88, 0.4)
	# No drops inside the cockpit: they fade out close to the camera.
	drop_material.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	drop_material.distance_fade_min_distance = 2.0
	drop_material.distance_fade_max_distance = 4.5
	_rain_mesh.material = drop_material
	_rain.draw_pass_1 = _rain_mesh
	add_child(_rain)


func _update_rain(_air_velocity: Vector3, aircraft_velocity: Vector3) -> void:
	if not is_instance_valid(_camera):
		return
	_rain.amount_ratio = clampf(rain, 0.0, 1.0)
	_rain.emitting = rain > 0.02
	if not _rain.emitting:
		return
	_rain.global_position = _camera.global_position
	_rain.global_basis = Basis.IDENTITY
	# The emitter moves with the camera, so drops move relative to the aircraft.
	var drop_velocity := Vector3(0.0, -9.0, 0.0) + wind_at(_camera.global_position, 200.0) * 0.8
	var relative := drop_velocity - aircraft_velocity
	var speed := maxf(relative.length(), 1.0)
	_rain_process.direction = relative / speed
	_rain_process.initial_velocity_min = speed * 0.95
	_rain_process.initial_velocity_max = speed * 1.05
	# Start drops upstream so they stream past the camera.
	_rain_process.emission_shape_offset = -relative * RAIN_LIFETIME * 0.5
	# Longer streaks when they rush past.
	var streak := clampf(speed * 0.025, 0.35, 1.6)
	if absf(_rain_mesh.size.y - streak) > streak * 0.15:
		_rain_mesh.size = Vector3(RAIN_WIDTH, streak, RAIN_WIDTH)


func _update_windows(delta: float, air_velocity: Vector3) -> void:
	var airspeed := air_velocity.length()
	# Airflow pushes water back along the aircraft; it beats gravity at speed.
	var push := clampf(pow(airspeed / 18.0, 2.0), 0.0, 8.0)
	var airflow := -air_velocity / airspeed if airspeed > 0.5 else Vector3.ZERO
	for window in _windows:
		var node := window.node as MeshInstance3D
		if not is_instance_valid(node):
			continue
		var b := node.global_basis.orthonormalized()
		var normal := b.z
		var flow_world := Vector3.DOWN + airflow * push
		flow_world -= normal * flow_world.dot(normal)
		var flow := Vector2(flow_world.dot(b.x), flow_world.dot(-b.y))
		var strength := flow.length()
		var wanted := flow / strength if strength > 0.01 else Vector2(0.0, 1.0)
		var smoothed: Vector2 = (window.flow as Vector2).lerp(wanted, clampf(delta * 2.0, 0.0, 1.0))
		if smoothed.length() < 0.01:
			smoothed = wanted
		window.flow = smoothed.normalized()
		window.travel = float(window.travel) + delta * (0.05 + 0.07 * strength)
		var material := window.material as ShaderMaterial
		material.set_shader_parameter("wetness", _wetness)
		material.set_shader_parameter("flow_dir", window.flow)
		material.set_shader_parameter("travel", window.travel)
		material.set_shader_parameter("blow", clampf(push / 4.0, 0.0, 1.0))


# --- Lightning ---

func _build_bolt() -> void:
	_bolt = Node3D.new()
	_bolt.name = "LightningBolt"
	_bolt.top_level = true
	_bolt.visible = false
	add_child(_bolt)
	_bolt_material = StandardMaterial3D.new()
	_bolt_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bolt_material.albedo_color = Color(0.92, 0.94, 1.0)
	_bolt_material.set("disable_fog", true)
	for i in 12:
		var segment := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(4.0, 1.0, 4.0)
		segment.mesh = mesh
		segment.material_override = _bolt_material
		segment.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_bolt.add_child(segment)


func _update_lightning(delta: float) -> void:
	_flash = maxf(_flash - delta * 3.5, 0.0)
	_bolt_time -= delta
	_bolt.visible = _bolt_time > 0.0 and fmod(_bolt_time, 0.12) > 0.04
	if _thunder_delay >= 0.0:
		_thunder_delay -= delta
		if _thunder_delay < 0.0:
			_thunder_audio.pitch_scale = _rng.randf_range(0.42, 0.6)
			_thunder_audio.volume_db = _rng.randf_range(-6.0, 2.0)
			_thunder_audio.play()
	if turbulence < 0.75 or rain < 0.7:
		return
	_lightning_timer -= delta
	if _lightning_timer <= 0.0:
		_lightning_timer = _rng.randf_range(5.0, 16.0)
		_strike()


func _strike() -> void:
	_flash = 1.0
	_bolt_time = 0.32
	var distance := _rng.randf_range(900.0, 3500.0)
	var angle := _rng.randf() * TAU
	var center := _camera.global_position if is_instance_valid(_camera) else global_position
	var base := Vector3(center.x + cos(angle) * distance, ground_height, center.z + sin(angle) * distance)
	var top := base + Vector3(_rng.randf_range(-200.0, 200.0), 900.0, _rng.randf_range(-200.0, 200.0))
	var points: Array[Vector3] = []
	var count := _bolt.get_child_count()
	for i in count + 1:
		var f := float(i) / float(count)
		var point := top.lerp(base, f)
		if i > 0 and i < count:
			point += Vector3(_rng.randf_range(-60.0, 60.0), 0.0, _rng.randf_range(-60.0, 60.0))
		points.append(point)
	for i in count:
		var segment := _bolt.get_child(i) as MeshInstance3D
		var a := points[i]
		var b := points[i + 1]
		var length := a.distance_to(b)
		var up := (a - b) / length
		var side := up.cross(Vector3.FORWARD).normalized() if absf(up.z) < 0.9 else up.cross(Vector3.RIGHT).normalized()
		segment.global_transform = Transform3D(Basis(side, up * length, side.cross(up)), (a + b) * 0.5)
	# Sound travels about 340 m/s.
	_thunder_delay = distance / 340.0


# --- Sky, sun and fog ---

func _grab_scene_settings() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var world := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world and world.environment:
		_environment = world.environment
		_saved["fog_enabled"] = _environment.fog_enabled
		_saved["fog_density"] = _environment.fog_density
		_saved["fog_light_color"] = _environment.fog_light_color
		_saved["fog_sky_affect"] = _environment.fog_sky_affect
		if _environment.sky and _environment.sky.sky_material is ShaderMaterial:
			_sky_material = _environment.sky.sky_material as ShaderMaterial
			for key in SKY_KEYS:
				_saved["sky_" + key] = _sky_material.get_shader_parameter(key)
	_sun = scene.get_node_or_null("Sun") as DirectionalLight3D
	if _sun:
		_saved["sun_energy"] = _sun.light_energy
		_saved["sun_color"] = _sun.light_color


func _update_sky() -> void:
	var flash := _flash * (0.6 + 0.4 * signf(sin(_time * 70.0)))
	if _sky_material:
		var top := _color("sky_sky_top_color", Color(0.23, 0.43, 0.76))
		var horizon := _color("sky_sky_horizon_color", Color(0.68, 0.77, 0.88))
		var ground := _color("sky_ground_horizon_color", Color(0.6, 0.66, 0.72))
		var storm_top := Color(0.2, 0.22, 0.26)
		var storm_horizon := Color(0.4, 0.42, 0.45)
		var lit := Color(0.85, 0.86, 0.95)
		_sky_material.set_shader_parameter("sky_top_color", top.lerp(storm_top, dark).lerp(lit, flash * 0.5))
		_sky_material.set_shader_parameter("sky_horizon_color", horizon.lerp(storm_horizon, dark).lerp(lit, flash * 0.6))
		_sky_material.set_shader_parameter("ground_horizon_color", ground.lerp(storm_horizon, dark))
		_sky_material.set_shader_parameter("cloud_coverage", cover)
	if _environment:
		_environment.fog_enabled = fog > 0.01 or bool(_saved.get("fog_enabled", false))
		_environment.fog_density = lerpf(0.00006, 0.0011, fog)
		_environment.fog_light_color = Color(0.68, 0.74, 0.82).lerp(Color(0.36, 0.38, 0.42), dark).lerp(Color(0.8, 0.82, 0.9), flash * 0.5)
		_environment.fog_sky_affect = fog * 0.6
	if _sun:
		_sun.light_energy = float(_saved.get("sun_energy", 1.0)) * (1.0 - dark * 0.7) + flash * 2.5
		_sun.light_color = (_saved.get("sun_color", Color.WHITE) as Color).lerp(Color(0.7, 0.75, 0.85), dark)


func _color(key: String, fallback: Color) -> Color:
	var value: Variant = _saved.get(key)
	if value is Color:
		return value
	if value is Vector3:
		return Color(value.x, value.y, value.z)
	return fallback


## Puts the sky, sun and fog back the way they were.
func restore() -> void:
	if _environment:
		_environment.fog_enabled = bool(_saved.get("fog_enabled", false))
		_environment.fog_density = float(_saved.get("fog_density", 0.01))
		_environment.fog_light_color = _saved.get("fog_light_color", Color(0.5, 0.6, 0.7))
		_environment.fog_sky_affect = float(_saved.get("fog_sky_affect", 1.0))
	if _sky_material:
		# A null value means it was never set, and setting null goes back to the shader default.
		for key in SKY_KEYS:
			_sky_material.set_shader_parameter(key, _saved.get("sky_" + key))
	if _sun:
		_sun.light_energy = float(_saved.get("sun_energy", 1.0))
		_sun.light_color = _saved.get("sun_color", Color.WHITE)
	_environment = null
	_sky_material = null
	_sun = null


func _exit_tree() -> void:
	restore()


# --- Sound ---

func _build_audio() -> void:
	_rain_audio = _loop_player(CarSfx.road(), 2.6)
	_wind_audio = _loop_player(CarSfx.road(), 0.8)
	_thunder_audio = AudioStreamPlayer.new()
	_thunder_audio.stream = Sfx.explosion()
	_thunder_audio.bus = "SFX"
	add_child(_thunder_audio)


func _loop_player(stream: AudioStream, pitch: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = "SFX"
	player.pitch_scale = pitch
	player.volume_db = -60.0
	add_child(player)
	player.play()
	return player


func _update_audio(airspeed: float) -> void:
	_rain_audio.volume_db = linear_to_db(maxf(rain * (0.5 + clampf(airspeed / 60.0, 0.0, 0.6)), 0.0001)) - 10.0
	var wind_level := clampf(airspeed / 70.0, 0.0, 1.0) * 0.7 + turbulence * 0.25
	_wind_audio.volume_db = linear_to_db(maxf(wind_level, 0.0001)) - 14.0
	_wind_audio.pitch_scale = 0.6 + clampf(airspeed / 70.0, 0.0, 1.0) * 0.5
