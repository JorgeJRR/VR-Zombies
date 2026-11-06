extends Node3D
## The lobby building west of the sandbox, and the outdoor courtyard to the south.
##
## Layout of the west wing (x from -20 at the lobby wall to -64 at the far end):
##   Foyer (x -20..-30): reception desk, seating, plants and a directory sign.
##   Hall (z -4..4, x -30..-64) with three rooms on each side:
##     north: QUIET LOUNGE, WORKSHOP, GAME ROOM
##     south: ARCADE, MUSIC ROOM (working jukebox), CAFE
## Every room has its own floor, ceiling and light, so no mesh gets more lights than the
## mobile renderer can handle.

const WING_EAST := -20.0
const FOYER_WEST := -30.0
const WING_WEST := -64.0
const WING_HALF_Z := 16.0
const HALL_HALF_Z := 4.0
const WALL_HEIGHT := 3.6
const WALL_THICK := 0.25
const DOOR_WIDTH := 3.0
const DOOR_HEIGHT := 2.6
const ROOM_WIDTH := (FOYER_WEST - WING_WEST) / 3.0
const ROOM_DEPTH := WING_HALF_Z - HALL_HALF_Z

const SCREEN_SHADER := "
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform vec3 tint : source_color = vec3(0.2, 0.9, 1.0);
uniform float seed = 0.0;
uniform float brightness = 1.0;
void fragment() {
	vec2 uv = UV;
	float t = TIME + seed * 7.0;
	vec2 ball = vec2(0.5 + 0.38 * sin(t * 1.3 + seed), 0.5 + 0.34 * sin(t * 1.9 + seed * 2.0));
	float blob = smoothstep(0.09, 0.07, length((uv - ball) * vec2(1.6, 1.0)));
	float paddle_y = 0.5 + 0.3 * sin(t * 1.9 + seed * 2.0 - 0.3);
	float paddles = step(abs(uv.x - 0.06), 0.015) * step(abs(uv.y - paddle_y), 0.1)
			+ step(abs(uv.x - 0.94), 0.015) * step(abs(uv.y - (1.0 - paddle_y)), 0.1);
	float stars = step(0.985, fract(sin(dot(floor(uv * vec2(40.0, 24.0) + vec2(t * 3.0, 0.0)), vec2(12.9898, 78.233))) * 43758.5453));
	float net = step(abs(uv.x - 0.5), 0.004) * step(0.5, fract(uv.y * 14.0));
	vec3 col = tint * 0.12 + tint * (blob + paddles) + vec3(0.6) * (stars * 0.6 + net * 0.5);
	col *= 0.82 + 0.18 * sin(uv.y * 520.0);
	col *= smoothstep(0.0, 0.05, uv.x) * smoothstep(1.0, 0.95, uv.x) * smoothstep(0.0, 0.05, uv.y) * smoothstep(1.0, 0.95, uv.y);
	ALBEDO = col * brightness;
}
"

const GLOW_SHADER := "
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform float speed = 0.25;
uniform float offset = 0.0;
void fragment() {
	float h = fract(TIME * speed + offset + UV.y * 0.35);
	vec3 col = clamp(abs(mod(h * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
	ALBEDO = mix(vec3(1.0), col, 0.75) * 1.4;
}
"

var _materials := {}
var _screen_shader: Shader
var _glow_shader: Shader
var _music: Node
var _jukebox_label: Label3D
var _props_to_spawn: Array = []


func _ready() -> void:
	_screen_shader = Shader.new()
	_screen_shader.code = SCREEN_SHADER
	_glow_shader = Shader.new()
	_glow_shader.code = GLOW_SHADER
	_music = get_parent().get_node_or_null("LobbyMusic")
	_open_main_walls()
	_build_wing_shell()
	_build_foyer()
	_build_hall()
	_build_rooms()
	_build_courtyard()
	_spawn_props.call_deferred()
	# Performance: join the hundreds of static wall / furniture pieces into a few meshes.
	StaticMerge.merge.call_deferred(self)


# --- Helpers ---

func _mat(key: String, color: Color, roughness := 0.75, glow := 0.0) -> StandardMaterial3D:
	if not _materials.has(key):
		_materials[key] = LevelBuilder.color_material(color, roughness, glow)
	return _materials[key]


func _solid(parent: Node3D, size: Vector3, where: Vector3, material: Material, yaw_deg := 0.0) -> StaticBody3D:
	return LevelBuilder.block(parent, size, where, material, yaw_deg)


func _deco(parent: Node3D, size: Vector3, where: Vector3, material: Material, yaw_deg := 0.0) -> MeshInstance3D:
	var visual := LevelBuilder.visual_box(parent, size, where, material)
	visual.rotation_degrees.y = yaw_deg
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return visual


func _round(parent: Node3D, radius: float, height: float, where: Vector3, material: Material, solid := true) -> Node3D:
	var node := LevelBuilder.cylinder(parent, radius, height, where, material, solid)
	return node


func _ball(parent: Node3D, radius: float, where: Vector3, material: Material, squash := 1.0) -> MeshInstance3D:
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 16
	sphere.rings = 8
	var visual := MeshInstance3D.new()
	visual.mesh = sphere
	visual.position = where
	visual.scale = Vector3(1.0, squash, 1.0)
	visual.material_override = material
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(visual)
	return visual


func _sign(parent: Node3D, text: String, where: Vector3, yaw_deg := 0.0, pixel := 0.006,
		color := Color(0.95, 0.92, 0.82), size := 44) -> Label3D:
	var sign_label := LevelBuilder.label(parent, text, where, pixel, false, size)
	sign_label.rotation_degrees.y = yaw_deg
	sign_label.modulate = color
	sign_label.outline_size = 8
	return sign_label


func _light(parent: Node3D, where: Vector3, color: Color, energy := 0.9, reach := 8.5) -> void:
	var light := OmniLight3D.new()
	light.position = where
	light.light_color = color
	light.light_energy = energy
	light.omni_range = reach
	light.omni_attenuation = 1.2
	light.shadow_enabled = false
	parent.add_child(light)


func _screen(parent: Node3D, size: Vector2, where: Vector3, tint: Color, seed: float, yaw_deg := 0.0,
		tilt_deg := 0.0) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = size
	var material := ShaderMaterial.new()
	material.shader = _screen_shader
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("seed", seed)
	var visual := MeshInstance3D.new()
	visual.mesh = quad
	visual.material_override = material
	visual.position = where
	visual.rotation_degrees = Vector3(tilt_deg, yaw_deg, 0.0)
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(visual)
	return visual


func _glow(offset: float, speed := 0.25) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = _glow_shader
	material.set_shader_parameter("offset", offset)
	material.set_shader_parameter("speed", speed)
	return material


## Queue a grabbable prop. `room` is the node the local position is relative to.
func _prop(room: Node3D, path: String, local: Vector3, yaw_deg := 0.0) -> void:
	_props_to_spawn.append([room, path, local, yaw_deg])


func _spawn_props() -> void:
	for entry: Array in _props_to_spawn:
		var room: Node3D = entry[0]
		if not is_instance_valid(room):
			continue
		var local := Transform3D(Basis(Vector3.UP, deg_to_rad(float(entry[3]))), entry[2])
		LevelBuilder.spawn_item(self, String(entry[1]), room.global_transform * local, true)
	_props_to_spawn.clear()


# --- Shell: walls, floors, ceilings ---

func _open_main_walls() -> void:
	var level := get_parent().get_node("Level")
	for wall_name in ["WallSouth", "WallWest"]:
		var wall := level.get_node_or_null(wall_name)
		if wall:
			wall.free()
	var wall_material := LevelBuilder.color_material(Color(0.55, 0.57, 0.6), 0.85)
	# A wide opening into the courtyard (south) and the lobby building (west).
	for segment in [
		[Vector3(1.25, 3.0, 0.5), Vector3(-19.375, 1.5, 20.0)],
		[Vector3(31.25, 3.0, 0.5), Vector3(4.375, 1.5, 20.0)],
		[Vector3(0.5, 3.0, 13.0), Vector3(-20.0, 1.5, -13.5)],
		[Vector3(0.5, 3.0, 13.0), Vector3(-20.0, 1.5, 13.5)],
	]:
		LevelBuilder.block(level, segment[0], segment[1], wall_material)


func _build_wing_shell() -> void:
	var wall := _mat("wall", Color(0.78, 0.76, 0.71), 0.85)
	var floor_wood := _mat("floor_wood", Color(0.42, 0.3, 0.2), 0.7)
	var ceiling := _mat("ceiling", Color(0.86, 0.85, 0.82), 0.95)
	var trim := _mat("trim", Color(0.24, 0.2, 0.17), 0.6)
	var length := WING_EAST - WING_WEST
	var mid_x := (WING_EAST + WING_WEST) * 0.5

	# Foyer and hall floors and ceilings (rooms get their own in _build_room).
	var foyer_x := (WING_EAST + FOYER_WEST) * 0.5
	var foyer_len := WING_EAST - FOYER_WEST
	_solid(self, Vector3(foyer_len, 0.2, WING_HALF_Z * 2.0), Vector3(foyer_x, -0.1, 0), floor_wood)
	_solid(self, Vector3(foyer_len, 0.15, WING_HALF_Z * 2.0), Vector3(foyer_x, WALL_HEIGHT + 0.075, 0), ceiling)
	var hall_len := FOYER_WEST - WING_WEST
	var hall_x := (FOYER_WEST + WING_WEST) * 0.5
	_solid(self, Vector3(hall_len, 0.2, HALL_HALF_Z * 2.0), Vector3(hall_x, -0.1, 0), _mat("hall_floor", Color(0.5, 0.48, 0.44), 0.55))
	_solid(self, Vector3(hall_len, 0.15, HALL_HALF_Z * 2.0), Vector3(hall_x, WALL_HEIGHT + 0.075, 0), ceiling)

	# Outer walls.
	for side in [-1.0, 1.0]:
		_solid(self, Vector3(length, WALL_HEIGHT, 0.3), Vector3(mid_x, WALL_HEIGHT * 0.5, side * WING_HALF_Z), wall)
		_deco(self, Vector3(length, 0.12, 0.04), Vector3(mid_x, 0.06, side * (WING_HALF_Z - 0.17)), trim)
	_solid(self, Vector3(0.3, WALL_HEIGHT, WING_HALF_Z * 2.0), Vector3(WING_WEST, WALL_HEIGHT * 0.5, 0), wall)
	# Above the opening to the main lobby (its walls are only 3 m high).
	_solid(self, Vector3(0.3, WALL_HEIGHT - 3.0, WING_HALF_Z * 2.0), Vector3(WING_EAST, 3.0 + (WALL_HEIGHT - 3.0) * 0.5, 0), wall)

	# Wall between the foyer and the first rooms (the hall stays open).
	for side in [-1.0, 1.0]:
		var z: float = side * (HALL_HALF_Z + ROOM_DEPTH * 0.5)
		_solid(self, Vector3(WALL_THICK, WALL_HEIGHT, ROOM_DEPTH), Vector3(FOYER_WEST, WALL_HEIGHT * 0.5, z), wall)
	# Hall walls with a door into each room.
	for side in [-1.0, 1.0]:
		_build_hall_wall(side * HALL_HALF_Z, wall, trim)
	# Walls between rooms.
	for i: int in [1, 2]:
		var x: float = FOYER_WEST - ROOM_WIDTH * i
		for side in [-1.0, 1.0]:
			_solid(self, Vector3(WALL_THICK, WALL_HEIGHT, ROOM_DEPTH),
					Vector3(x, WALL_HEIGHT * 0.5, side * (HALL_HALF_Z + ROOM_DEPTH * 0.5)), wall)


func _build_hall_wall(z: float, wall: Material, trim: Material) -> void:
	var cursor := FOYER_WEST
	for i in 3:
		var door_x := FOYER_WEST - ROOM_WIDTH * (i + 0.5)
		var door_east := door_x + DOOR_WIDTH * 0.5
		var segment := cursor - door_east
		_solid(self, Vector3(segment, WALL_HEIGHT, WALL_THICK), Vector3(cursor - segment * 0.5, WALL_HEIGHT * 0.5, z), wall)
		# Above the door.
		_solid(self, Vector3(DOOR_WIDTH, WALL_HEIGHT - DOOR_HEIGHT, WALL_THICK),
				Vector3(door_x, DOOR_HEIGHT + (WALL_HEIGHT - DOOR_HEIGHT) * 0.5, z), wall)
		# Door frame.
		for edge in [-1.0, 1.0]:
			_deco(self, Vector3(0.12, DOOR_HEIGHT, WALL_THICK + 0.06),
					Vector3(door_x + edge * (DOOR_WIDTH * 0.5 + 0.06), DOOR_HEIGHT * 0.5, z), trim)
		_deco(self, Vector3(DOOR_WIDTH + 0.36, 0.14, WALL_THICK + 0.06), Vector3(door_x, DOOR_HEIGHT + 0.07, z), trim)
		cursor = door_x - DOOR_WIDTH * 0.5
	var last := cursor - WING_WEST
	_solid(self, Vector3(last, WALL_HEIGHT, WALL_THICK), Vector3(cursor - last * 0.5, WALL_HEIGHT * 0.5, z), wall)
	# Skirting along the hall side.
	var facing := -signf(z)
	_deco(self, Vector3(FOYER_WEST - WING_WEST, 0.12, 0.03),
			Vector3((FOYER_WEST + WING_WEST) * 0.5, 0.06, z + facing * (WALL_THICK * 0.5 + 0.015)), trim)


# --- Foyer ---

func _build_foyer() -> void:
	var foyer := Node3D.new()
	foyer.name = "Foyer"
	foyer.position = Vector3((WING_EAST + FOYER_WEST) * 0.5, 0, 0)
	add_child(foyer)
	var wood := _mat("desk_wood", Color(0.36, 0.24, 0.15), 0.6)
	var stone := _mat("desk_top", Color(0.88, 0.87, 0.84), 0.3)
	var accent := _mat("teal", Color(0.12, 0.42, 0.44), 0.6)

	# Reception desk on the north side, facing the passage.
	_solid(foyer, Vector3(3.6, 1.05, 0.7), Vector3(0.0, 0.525, -9.6), wood)
	_deco(foyer, Vector3(3.8, 0.06, 0.9), Vector3(0.0, 1.08, -9.55), stone)
	_deco(foyer, Vector3(3.6, 0.12, 0.02), Vector3(0.0, 0.8, -9.24), _mat("desk_glow", Color(0.4, 0.85, 0.9), 0.4, 1.5))
	_sign(foyer, "WELCOME", Vector3(0.0, 0.55, -9.22), 0.0, 0.006, Color(0.95, 0.9, 0.8), 48)
	_solid(foyer, Vector3(3.0, 2.6, 0.2), Vector3(0.0, 1.3, -15.7), accent)
	_sign(foyer, "SANDBOX LOBBY", Vector3(0.0, 2.2, -15.58), 0.0, 0.008, Color(1.0, 0.95, 0.8), 56)
	_sign(foyer, "Rooms, games, music and coffee: straight ahead", Vector3(0.0, 1.7, -15.58), 0.0, 0.004,
			Color(0.85, 0.95, 0.95), 40)
	_screen(foyer, Vector2(0.5, 0.32), Vector3(-0.8, 1.32, -9.75), Color(0.3, 0.9, 1.0), 0.3, 180.0, -15.0)

	# Lounge corner on the south side.
	var rug := _mat("foyer_rug", Color(0.5, 0.2, 0.16), 0.95)
	_deco(foyer, Vector3(5.0, 0.02, 4.0), Vector3(0.0, 0.01, 10.5), rug)
	_sofa(foyer, Vector3(0.0, 0, 13.2), 0.0, 2.6, Color(0.2, 0.32, 0.36))
	_sofa(foyer, Vector3(-2.4, 0, 10.4), -90.0, 2.0, Color(0.2, 0.32, 0.36))
	_sofa(foyer, Vector3(2.4, 0, 10.4), 90.0, 2.0, Color(0.2, 0.32, 0.36))
	_coffee_table(foyer, Vector3(0.0, 0, 10.4))
	for spot in [Vector3(-4.2, 0, -14.8), Vector3(4.2, 0, -14.8), Vector3(-4.3, 0, 7.4), Vector3(4.3, 0, 7.4),
			Vector3(-4.2, 0, 15.0), Vector3(4.2, 0, 15.0)]:
		_plant(foyer, spot, 1.0)
	# Directory on the wall next to the hall.
	for side in [-1.0, 1.0]:
		var rooms := "QUIET LOUNGE\nWORKSHOP\nGAME ROOM" if side < 0.0 else "ARCADE\nMUSIC ROOM\nCAFE"
		_deco(foyer, Vector3(0.05, 1.3, 2.2), Vector3(-4.84, 1.75, side * 5.6), _mat("board", Color(0.14, 0.17, 0.19), 0.5))
		_sign(foyer, rooms, Vector3(-4.8, 1.75, side * 5.6), 90.0, 0.005, Color(0.95, 0.88, 0.6), 44)
	_deco(foyer, Vector3(0.06, 0.55, 2.2), Vector3(-4.9, 3.05, 0.0), _mat("board", Color(0.14, 0.17, 0.19), 0.5))
	_sign(foyer, "ROOMS", Vector3(-4.86, 3.05, 0.0), 90.0, 0.008, Color(1.0, 0.9, 0.65), 56)
	# Ceiling lights.
	var panel := _mat("light_panel", Color(1.0, 0.92, 0.78), 0.3, 2.2)
	for z in [-9.0, 0.0, 9.0]:
		_deco(foyer, Vector3(1.6, 0.04, 1.6), Vector3(0.0, WALL_HEIGHT - 0.02, z), panel)
	_light(foyer, Vector3(0.0, 3.2, -8.0), Color(1.0, 0.88, 0.72), 1.0, 10.0)
	_light(foyer, Vector3(0.0, 3.2, 8.0), Color(1.0, 0.88, 0.72), 1.0, 10.0)


# --- Hall ---

func _build_hall() -> void:
	var hall := Node3D.new()
	hall.name = "Hall"
	add_child(hall)
	var hall_x := (FOYER_WEST + WING_WEST) * 0.5
	var runner := _mat("runner", Color(0.18, 0.3, 0.33), 0.95)
	var runner_edge := _mat("runner_edge", Color(0.75, 0.6, 0.3), 0.6)
	_deco(hall, Vector3(FOYER_WEST - WING_WEST - 1.0, 0.02, 2.4), Vector3(hall_x, 0.01, 0), runner)
	for side in [-1.0, 1.0]:
		_deco(hall, Vector3(FOYER_WEST - WING_WEST - 1.0, 0.022, 0.08), Vector3(hall_x, 0.012, side * 1.2), runner_edge)

	var panel := _mat("light_panel", Color(1.0, 0.92, 0.78), 0.3, 2.2)
	var sconce := _mat("sconce", Color(1.0, 0.8, 0.55), 0.3, 2.5)
	var frame := _mat("frame", Color(0.2, 0.16, 0.12), 0.5)
	var art_colors := [Color(0.85, 0.45, 0.2), Color(0.2, 0.5, 0.75), Color(0.35, 0.6, 0.35),
			Color(0.75, 0.3, 0.45), Color(0.9, 0.75, 0.3), Color(0.4, 0.35, 0.7)]
	var art_index := 0
	for i in 3:
		var door_x := FOYER_WEST - ROOM_WIDTH * (i + 0.5)
		_deco(hall, Vector3(1.2, 0.04, 1.2), Vector3(door_x, WALL_HEIGHT - 0.02, 0), panel)
		for side in [-1.0, 1.0]:
			var wall_z: float = side * (HALL_HALF_Z - WALL_THICK * 0.5)
			# Paintings either side of each door.
			for edge in [-1.0, 1.0]:
				var x: float = door_x + edge * (DOOR_WIDTH * 0.5 + 2.2)
				if x > FOYER_WEST - 0.8 or x < WING_WEST + 0.8:
					continue
				_deco(hall, Vector3(1.3, 0.95, 0.04), Vector3(x, 1.65, wall_z - side * 0.02), frame)
				var art := _deco(hall, Vector3(1.15, 0.8, 0.02), Vector3(x, 1.65, wall_z - side * 0.045),
						_mat("art%d" % art_index, art_colors[art_index % art_colors.size()], 0.8))
				art_index += 1
				# A second colour block makes them look like simple abstract prints.
				_deco(hall, Vector3(0.45, 0.35, 0.01), art.position + Vector3(0.18 * edge, -0.1, -side * 0.012),
						_mat("art%d" % art_index, art_colors[(art_index + 2) % art_colors.size()], 0.8))
				_deco(hall, Vector3(0.12, 0.2, 0.08), Vector3(x, 2.45, wall_z - side * 0.05), sconce)
			# Sign above the door, readable from the hall.
			var room := _room_name(i, side)
			_sign(hall, room, Vector3(door_x, DOOR_HEIGHT + 0.42, wall_z - side * 0.02), 0.0 if side < 0.0 else 180.0,
					0.0055, Color(1.0, 0.92, 0.7), 44)
	# Benches and plants along the hall.
	for x in [-41.3, -52.7]:
		for side in [-1.0, 1.0]:
			_plant(hall, Vector3(x, 0, side * 3.4), 0.85)
	_bench(hall, Vector3(WING_WEST + 1.0, 0, 0), 90.0, Color(0.3, 0.22, 0.15))
	_plant(hall, Vector3(WING_WEST + 0.8, 0, -3.0), 1.1)
	_plant(hall, Vector3(WING_WEST + 0.8, 0, 3.0), 1.1)
	_deco(hall, Vector3(0.04, 1.4, 2.6), Vector3(WING_WEST + 0.17, 1.8, 0), frame)
	_deco(hall, Vector3(0.02, 1.22, 2.42), Vector3(WING_WEST + 0.2, 1.8, 0), _mat("art_big", Color(0.25, 0.45, 0.6), 0.8))
	_deco(hall, Vector3(0.01, 0.5, 1.6), Vector3(WING_WEST + 0.215, 1.6, 0.2), _mat("art_big2", Color(0.92, 0.7, 0.35), 0.8))
	_light(hall, Vector3(-39.0, 3.2, 0.0), Color(1.0, 0.88, 0.72), 0.9, 9.0)
	_light(hall, Vector3(-55.0, 3.2, 0.0), Color(1.0, 0.88, 0.72), 0.9, 9.0)


func _room_name(index: int, side: float) -> String:
	if side < 0.0:
		return ["QUIET LOUNGE", "WORKSHOP", "GAME ROOM"][index]
	return ["ARCADE", "MUSIC ROOM", "CAFE"][index]


# --- Rooms ---

func _build_rooms() -> void:
	for i in 3:
		for side in [-1.0, 1.0]:
			var room := Node3D.new()
			room.name = _room_name(i, side).replace(" ", "").capitalize().replace(" ", "")
			room.position = Vector3(FOYER_WEST - ROOM_WIDTH * (i + 0.5), 0, side * (HALL_HALF_Z + ROOM_DEPTH * 0.5))
			# Local -Z points at the back wall, +Z at the door.
			room.rotation_degrees.y = 0.0 if side < 0.0 else 180.0
			add_child(room)
			match _room_name(i, side):
				"QUIET LOUNGE":
					_build_lounge(room)
				"WORKSHOP":
					_build_workshop(room)
				"GAME ROOM":
					_build_game_room(room)
				"ARCADE":
					_build_arcade(room)
				"MUSIC ROOM":
					_build_music_room(room)
				"CAFE":
					_build_cafe(room)


## Floor, ceiling, light and an accent wall for one room.
func _room_shell(room: Node3D, floor_material: Material, accent: Color, light_color: Color, energy := 0.95) -> void:
	_solid(room, Vector3(ROOM_WIDTH, 0.2, ROOM_DEPTH), Vector3(0, -0.1, 0), floor_material)
	_solid(room, Vector3(ROOM_WIDTH, 0.15, ROOM_DEPTH), Vector3(0, WALL_HEIGHT + 0.075, 0), _mat("ceiling", Color(0.86, 0.85, 0.82), 0.95))
	var back := -ROOM_DEPTH * 0.5 + 0.17
	_deco(room, Vector3(ROOM_WIDTH - 0.3, WALL_HEIGHT - 0.02, 0.02), Vector3(0, WALL_HEIGHT * 0.5, back),
			LevelBuilder.color_material(accent, 0.85))
	_deco(room, Vector3(ROOM_WIDTH - 0.3, 0.12, 0.04), Vector3(0, 0.06, back + 0.02), _mat("trim", Color(0.24, 0.2, 0.17), 0.6))
	_deco(room, Vector3(1.4, 0.04, 1.4), Vector3(0, WALL_HEIGHT - 0.02, 0), _mat("light_panel", Color(1.0, 0.92, 0.78), 0.3, 2.2))
	_light(room, Vector3(0, 3.1, 0.0), light_color, energy, 9.0)


func _build_lounge(room: Node3D) -> void:
	_room_shell(room, _mat("lounge_floor", Color(0.45, 0.33, 0.22), 0.7), Color(0.3, 0.42, 0.42), Color(1.0, 0.85, 0.66))
	_deco(room, Vector3(5.0, 0.02, 3.8), Vector3(0, 0.01, -2.0), _mat("lounge_rug", Color(0.72, 0.62, 0.45), 0.95))
	# TV on the back wall.
	_deco(room, Vector3(2.5, 1.45, 0.08), Vector3(0, 1.65, -5.75), _mat("tv_frame", Color(0.05, 0.05, 0.06), 0.3))
	_screen(room, Vector2(2.36, 1.3), Vector3(0, 1.65, -5.7), Color(0.95, 0.6, 0.25), 1.7)
	_solid(room, Vector3(2.8, 0.5, 0.45), Vector3(0, 0.25, -5.55), _mat("desk_wood", Color(0.36, 0.24, 0.15), 0.6))
	_sofa(room, Vector3(0, 0, -0.6), 0.0, 2.8, Color(0.24, 0.36, 0.38))
	_sofa(room, Vector3(-2.9, 0, -2.6), -90.0, 1.4, Color(0.55, 0.32, 0.22))
	_sofa(room, Vector3(2.9, 0, -2.6), 90.0, 1.4, Color(0.55, 0.32, 0.22))
	_coffee_table(room, Vector3(0, 0, -2.4))
	_bookshelf(room, Vector3(5.35, 0, 1.8), -90.0)
	_bookshelf(room, Vector3(-5.35, 0, 1.8), 90.0)
	_floor_lamp(room, Vector3(-4.9, 0, -5.2))
	_floor_lamp(room, Vector3(4.9, 0, -5.2))
	_plant(room, Vector3(-5.0, 0, 5.2), 1.1)
	_plant(room, Vector3(5.0, 0, 5.2), 1.1)
	_prop(room, "res://scenes/props/can.tscn", Vector3(-0.3, 0.5, -2.4))
	_prop(room, "res://scenes/props/can.tscn", Vector3(0.25, 0.5, -2.3))
	_prop(room, "res://scenes/props/ball.tscn", Vector3(0.0, 0.62, -0.5))


func _build_workshop(room: Node3D) -> void:
	_room_shell(room, _mat("concrete", Color(0.45, 0.45, 0.43), 0.9), Color(0.55, 0.42, 0.28), Color(1.0, 0.95, 0.88), 1.05)
	var wood := _mat("bench_wood", Color(0.55, 0.4, 0.24), 0.75)
	var steel := _mat("steel", Color(0.35, 0.37, 0.4), 0.45)
	var red := _mat("tool_red", Color(0.7, 0.12, 0.1), 0.5)
	# Workbench along the back wall.
	_solid(room, Vector3(4.4, 0.08, 0.9), Vector3(0, 0.94, -5.2), wood)
	for x in [-2.05, 2.05]:
		for z in [-5.55, -4.85]:
			_solid(room, Vector3(0.08, 0.9, 0.08), Vector3(x, 0.45, z), steel)
	_deco(room, Vector3(4.3, 0.04, 0.8), Vector3(0, 0.3, -5.2), wood)
	# Pegboard with tools.
	_deco(room, Vector3(4.0, 1.3, 0.03), Vector3(0, 1.95, -5.78), _mat("pegboard", Color(0.62, 0.5, 0.36), 0.9))
	for t in 7:
		var x := -1.6 + t * 0.52
		_deco(room, Vector3(0.05, 0.38, 0.03), Vector3(x, 1.95, -5.74), steel)
		_deco(room, Vector3(0.16, 0.08, 0.04), Vector3(x, 2.15, -5.73), red if t % 2 == 0 else steel)
	# Vice and a toolbox on the bench.
	_deco(room, Vector3(0.2, 0.16, 0.24), Vector3(1.7, 1.06, -5.0), steel)
	_deco(room, Vector3(0.55, 0.3, 0.3), Vector3(-1.6, 1.13, -5.25), red)
	# Storage shelves on the side wall.
	for level in 4:
		_solid(room, Vector3(0.5, 0.04, 2.6), Vector3(5.35, 0.3 + level * 0.55, -1.5), steel)
	for x_off in [-1.0, 1.0]:
		_deco(room, Vector3(0.5, 2.0, 0.04), Vector3(5.35, 1.0, -1.5 + x_off * 1.3), steel)
	var box_colors := [Color(0.55, 0.42, 0.25), Color(0.3, 0.45, 0.6), Color(0.6, 0.55, 0.3)]
	for level in 3:
		for b in 3:
			_deco(room, Vector3(0.38, 0.3, 0.6), Vector3(5.35, 0.47 + level * 0.55, -2.4 + b * 0.85),
					_mat("box%d" % ((level + b) % 3), box_colors[(level + b) % 3], 0.85))
	# Sawhorses with a plank.
	for x in [-3.6, -2.0]:
		_solid(room, Vector3(0.1, 0.7, 0.6), Vector3(x, 0.35, 1.5), wood)
	_solid(room, Vector3(2.4, 0.05, 0.3), Vector3(-2.8, 0.725, 1.5), _mat("plank", Color(0.7, 0.55, 0.35), 0.8))
	_plant(room, Vector3(-5.0, 0, 5.2), 0.9)
	_prop(room, "res://scenes/props/crate.tscn", Vector3(3.6, 0.4, 3.8))
	_prop(room, "res://scenes/props/crate.tscn", Vector3(-4.6, 0.4, -2.0))
	for i in 3:
		_prop(room, "res://scenes/props/cube.tscn", Vector3(-0.6 + i * 0.4, 1.06, -5.1))


func _build_game_room(room: Node3D) -> void:
	_room_shell(room, _mat("game_floor", Color(0.3, 0.22, 0.18), 0.8), Color(0.22, 0.3, 0.45), Color(1.0, 0.86, 0.7))
	var wood := _mat("pool_wood", Color(0.3, 0.17, 0.1), 0.55)
	var felt := _mat("felt", Color(0.08, 0.42, 0.22), 0.95)
	# Pool table: the rails are solid so the balls stay on it.
	var table_center := Vector3(0, 0, -1.2)
	_solid(room, Vector3(2.5, 0.78, 1.4), table_center + Vector3(0, 0.39, 0), wood)
	_deco(room, Vector3(2.3, 0.02, 1.2), table_center + Vector3(0, 0.79, 0), felt)
	for side in [-1.0, 1.0]:
		_solid(room, Vector3(2.5, 0.1, 0.1), table_center + Vector3(0, 0.83, side * 0.65), wood)
		_solid(room, Vector3(0.1, 0.1, 1.4), table_center + Vector3(side * 1.2, 0.83, 0), wood)
	var pocket := _mat("pocket", Color(0.02, 0.02, 0.02), 0.9)
	for x in [-1.12, 0.0, 1.12]:
		for side in [-1.0, 1.0]:
			_deco(room, Vector3(0.12, 0.025, 0.12), table_center + Vector3(x, 0.8, side * 0.57), pocket)
	# Pendant light over the table.
	_deco(room, Vector3(1.6, 0.12, 0.3), table_center + Vector3(0, 2.3, 0), _mat("pendant", Color(0.1, 0.25, 0.15), 0.4))
	_deco(room, Vector3(1.5, 0.02, 0.25), table_center + Vector3(0, 2.23, 0), _mat("pendant_glow", Color(1.0, 0.9, 0.7), 0.3, 2.5))
	_deco(room, Vector3(0.02, 1.2, 0.02), table_center + Vector3(0, 2.95, 0), _mat("steel", Color(0.35, 0.37, 0.4), 0.45))
	for i in 6:
		_prop(room, "res://scenes/props/ball.tscn", table_center + Vector3(-0.6 + (i % 3) * 0.16, 0.9, -0.12 + floorf(i / 3.0) * 0.16))
	# Mini basketball hoop on the back wall.
	_deco(room, Vector3(1.0, 0.7, 0.04), Vector3(-3.0, 2.45, -5.78), _mat("backboard", Color(0.92, 0.92, 0.9), 0.4))
	_deco(room, Vector3(0.4, 0.3, 0.02), Vector3(-3.0, 2.35, -5.75), _mat("hoop_red", Color(0.8, 0.2, 0.1), 0.5))
	var rim := TorusMesh.new()
	rim.inner_radius = 0.17
	rim.outer_radius = 0.19
	var rim_node := MeshInstance3D.new()
	rim_node.mesh = rim
	rim_node.position = Vector3(-3.0, 2.15, -5.5)
	rim_node.material_override = _mat("hoop_orange", Color(0.95, 0.45, 0.1), 0.4)
	room.add_child(rim_node)
	_prop(room, "res://scenes/props/ball.tscn", Vector3(-3.0, 0.1, -4.0))
	_prop(room, "res://scenes/props/ball.tscn", Vector3(-2.7, 0.1, -4.2))
	# Dartboard on the side wall.
	var dart := _round(room, 0.25, 0.04, Vector3(5.5, 1.75, -2.5), _mat("dart_black", Color(0.08, 0.08, 0.08), 0.8), false)
	dart.rotation_degrees.z = 90.0
	var ring := _round(room, 0.17, 0.045, Vector3(5.49, 1.75, -2.5), _mat("dart_red", Color(0.7, 0.12, 0.1), 0.8), false)
	ring.rotation_degrees.z = 90.0
	var bull := _round(room, 0.05, 0.05, Vector3(5.48, 1.75, -2.5), _mat("dart_green", Color(0.1, 0.5, 0.2), 0.8), false)
	bull.rotation_degrees.z = 90.0
	_sign(room, "301", Vector3(5.47, 2.15, -2.5), -90.0, 0.005, Color(1, 1, 1), 40)
	# Stools and a high table.
	_round(room, 0.4, 1.05, Vector3(3.2, 0.525, 2.6), wood)
	for offset in [Vector3(0.75, 0, 0), Vector3(-0.75, 0, 0), Vector3(0, 0, 0.75)]:
		_stool(room, Vector3(3.2, 0, 2.6) + offset)
	_plant(room, Vector3(-5.0, 0, 5.2), 1.0)


func _build_arcade(room: Node3D) -> void:
	var carpet := LevelBuilder.grid_material(Color(0.1, 0.06, 0.18), Color(0.35, 0.15, 0.6), 0.5, 1.5)
	_room_shell(room, carpet, Color(0.08, 0.06, 0.14), Color(0.75, 0.55, 1.0), 0.75)
	var cabinet := _mat("cabinet", Color(0.08, 0.08, 0.12), 0.5)
	var tints := [Color(0.2, 0.9, 1.0), Color(1.0, 0.35, 0.6), Color(0.5, 1.0, 0.3), Color(1.0, 0.8, 0.2)]
	var names := ["ROCKET\nRALLY", "NEON\nPADDLE", "STAR\nHOPPER", "BRICK\nBUSTER"]
	for i in 4:
		var x := -3.0 + i * 2.0
		_arcade_cabinet(room, Vector3(x, 0, -5.3), cabinet, tints[i], names[i], float(i) * 1.37)
	# Claw machine near the door.
	_claw_machine(room, Vector3(-4.3, 0, 2.6))
	# Neon strips along the ceiling edge.
	for side in [-1.0, 1.0]:
		_deco(room, Vector3(0.05, 0.05, ROOM_DEPTH - 0.6), Vector3(side * (ROOM_WIDTH * 0.5 - 0.25), WALL_HEIGHT - 0.1, 0),
				_glow(0.25 if side > 0 else 0.75, 0.08))
	_deco(room, Vector3(ROOM_WIDTH - 0.6, 0.05, 0.05), Vector3(0, WALL_HEIGHT - 0.1, -ROOM_DEPTH * 0.5 + 0.3), _glow(0.5, 0.08))
	_sign(room, "ARCADE", Vector3(0, 3.0, -5.8), 0.0, 0.009, Color(1.0, 0.45, 0.9), 64)
	# Seating.
	_bench(room, Vector3(2.8, 0, 2.2), 0.0, Color(0.35, 0.15, 0.5))
	_prop(room, "res://scenes/props/ball.tscn", Vector3(2.8, 0.6, 2.2))


func _build_music_room(room: Node3D) -> void:
	_room_shell(room, _mat("music_floor", Color(0.38, 0.26, 0.18), 0.7), Color(0.42, 0.18, 0.2), Color(1.0, 0.78, 0.6), 0.9)
	_deco(room, Vector3(4.5, 0.02, 3.5), Vector3(0, 0.01, -2.0), _mat("music_rug", Color(0.15, 0.2, 0.32), 0.95))
	_build_jukebox(room, Vector3(0, 0, -5.4))
	# Big speakers either side of the jukebox.
	for side in [-1.0, 1.0]:
		var at := Vector3(side * 2.4, 0, -5.3)
		_solid(room, Vector3(0.8, 1.5, 0.6), at + Vector3(0, 0.75, 0), _mat("speaker", Color(0.07, 0.07, 0.07), 0.6))
		for cone in [[0.26, 0.55], [0.14, 1.15]]:
			var c := _round(room, cone[0], 0.04, at + Vector3(0, cone[1], 0.31), _mat("cone", Color(0.18, 0.18, 0.19), 0.8), false)
			c.rotation_degrees.x = 90.0
	# Keyboard on a stand.
	var keyboard_at := Vector3(4.0, 0, -1.5)
	_deco(room, Vector3(0.05, 0.8, 0.05), keyboard_at + Vector3(-0.5, 0.4, 0), _mat("steel", Color(0.35, 0.37, 0.4), 0.45))
	_deco(room, Vector3(0.05, 0.8, 0.05), keyboard_at + Vector3(0.5, 0.4, 0), _mat("steel", Color(0.35, 0.37, 0.4), 0.45))
	_solid(room, Vector3(1.3, 0.1, 0.38), keyboard_at + Vector3(0, 0.85, 0), _mat("keyboard", Color(0.06, 0.06, 0.07), 0.4), 90.0)
	_deco(room, Vector3(0.18, 0.02, 1.2), keyboard_at + Vector3(0.05, 0.91, 0), _mat("keys", Color(0.95, 0.95, 0.92), 0.4))
	for k in 8:
		_deco(room, Vector3(0.1, 0.025, 0.06), keyboard_at + Vector3(0.0, 0.92, -0.5 + k * 0.14), _mat("keys_black", Color(0.05, 0.05, 0.05), 0.4))
	# Guitar on a stand.
	var guitar_at := Vector3(-4.2, 0, -2.0)
	var body := _ball(room, 0.22, guitar_at + Vector3(0, 0.5, 0), _mat("guitar", Color(0.75, 0.35, 0.12), 0.35), 1.2)
	body.scale = Vector3(1.0, 1.25, 0.4)
	_deco(room, Vector3(0.06, 0.65, 0.03), guitar_at + Vector3(0, 1.0, 0), _mat("neck", Color(0.25, 0.15, 0.08), 0.5))
	_deco(room, Vector3(0.04, 0.5, 0.02), guitar_at + Vector3(0, 0.3, -0.12), _mat("steel", Color(0.35, 0.37, 0.4), 0.45))
	# Record shelf.
	_solid(room, Vector3(0.4, 1.0, 2.2), Vector3(-5.4, 0.5, 2.5), _mat("desk_wood", Color(0.36, 0.24, 0.15), 0.6))
	var sleeve_colors := [Color(0.85, 0.3, 0.2), Color(0.2, 0.4, 0.8), Color(0.9, 0.8, 0.2), Color(0.3, 0.7, 0.4)]
	for r in 10:
		_deco(room, Vector3(0.3, 0.3, 0.02), Vector3(-5.4, 1.15, 1.6 + r * 0.2), _mat("sleeve%d" % (r % 4), sleeve_colors[r % 4], 0.8))
	_sofa(room, Vector3(0, 0, 0.4), 0.0, 2.6, Color(0.45, 0.2, 0.18))
	_plant(room, Vector3(5.0, 0, 5.2), 1.0)


func _build_jukebox(room: Node3D, at: Vector3) -> void:
	var shell := _mat("jukebox_wood", Color(0.45, 0.2, 0.1), 0.35)
	var chrome := _mat("chrome", Color(0.85, 0.85, 0.88), 0.2)
	chrome.metallic = 0.9
	_solid(room, Vector3(1.1, 1.3, 0.65), at + Vector3(0, 0.65, 0), shell)
	var crown := _round(room, 0.55, 0.65, at + Vector3(0, 1.3, 0), shell)
	crown.rotation_degrees.x = 90.0
	# Glowing bubble tubes.
	for side in [-1.0, 1.0]:
		_deco(room, Vector3(0.08, 1.2, 0.08), at + Vector3(side * 0.5, 0.75, 0.31), _glow(0.2 if side > 0 else 0.6))
	var arch := TorusMesh.new()
	arch.inner_radius = 0.42
	arch.outer_radius = 0.5
	var arch_node := MeshInstance3D.new()
	arch_node.mesh = arch
	arch_node.rotation_degrees.x = 90.0
	arch_node.position = at + Vector3(0, 1.3, 0.33)
	arch_node.material_override = _glow(0.0)
	room.add_child(arch_node)
	_deco(room, Vector3(0.8, 0.45, 0.02), at + Vector3(0, 1.2, 0.33), _mat("jukebox_window", Color(0.15, 0.1, 0.08), 0.2))
	_deco(room, Vector3(0.9, 0.04, 0.05), at + Vector3(0, 0.95, 0.33), chrome)
	_deco(room, Vector3(0.7, 0.35, 0.02), at + Vector3(0, 0.45, 0.33), _mat("grille", Color(0.6, 0.45, 0.25), 0.6))
	_jukebox_label = Label3D.new()
	_jukebox_label.position = at + Vector3(0, 1.22, 0.35)
	_jukebox_label.pixel_size = 0.0028
	_jukebox_label.font_size = 40
	_jukebox_label.outline_size = 8
	_jukebox_label.modulate = Color(1.0, 0.9, 0.6)
	room.add_child(_jukebox_label)
	var next_button := CarButton.make(room, "NEXT", at + Vector3(0.18, 0.82, 0.34), Basis.IDENTITY, 0.14,
			Color(0.3, 0.12, 0.08), Color(1.0, 0.6, 0.2), 0.0009)
	next_button.pressed.connect(_on_jukebox_next)
	var pause_button := CarButton.make(room, "PLAY /\nPAUSE", at + Vector3(-0.18, 0.82, 0.34), Basis.IDENTITY, 0.14,
			Color(0.3, 0.12, 0.08), Color(1.0, 0.6, 0.2), 0.0007)
	pause_button.pressed.connect(_on_jukebox_pause)
	_sign(room, "JUKEBOX", at + Vector3(0, 1.72, 0.34), 0.0, 0.004, Color(1.0, 0.85, 0.5), 44)
	if is_instance_valid(_music) and _music.has_signal("track_changed"):
		_music.connect("track_changed", _on_track_changed)
	_update_jukebox_label()


func _on_jukebox_next() -> void:
	if is_instance_valid(_music):
		if bool(_music.get("paused")):
			_music.call("toggle_pause")
		_music.call("next_track")
	_update_jukebox_label()


func _on_jukebox_pause() -> void:
	if is_instance_valid(_music):
		_music.call("toggle_pause")
	_update_jukebox_label()


func _on_track_changed(_title: String) -> void:
	_update_jukebox_label()


func _update_jukebox_label() -> void:
	if _jukebox_label == null:
		return
	if not is_instance_valid(_music):
		_jukebox_label.text = "NO MUSIC"
		return
	var state := "PAUSED" if bool(_music.get("paused")) else "NOW PLAYING"
	_jukebox_label.text = "%s\n%s" % [state, String(_music.call("get_track_title"))]


func _build_cafe(room: Node3D) -> void:
	_room_shell(room, LevelBuilder.grid_material(Color(0.82, 0.8, 0.74), Color(0.25, 0.25, 0.25), 0.6, 1.0),
			Color(0.36, 0.48, 0.38), Color(1.0, 0.88, 0.7))
	var wood := _mat("cafe_wood", Color(0.5, 0.33, 0.2), 0.6)
	var top := _mat("desk_top", Color(0.88, 0.87, 0.84), 0.3)
	var steel := _mat("steel", Color(0.35, 0.37, 0.4), 0.45)
	# Counter along the back wall.
	_solid(room, Vector3(5.0, 1.0, 0.7), Vector3(0, 0.5, -4.2), wood)
	_deco(room, Vector3(5.2, 0.06, 0.85), Vector3(0, 1.03, -4.2), top)
	_solid(room, Vector3(5.0, 0.9, 0.6), Vector3(0, 0.45, -5.5), wood)
	_deco(room, Vector3(5.0, 0.05, 0.6), Vector3(0, 0.92, -5.5), top)
	# Coffee machine and a pastry case.
	_deco(room, Vector3(0.6, 0.55, 0.45), Vector3(-1.6, 1.23, -5.5), steel)
	_deco(room, Vector3(0.5, 0.08, 0.02), Vector3(-1.6, 1.32, -5.26), _mat("machine_glow", Color(0.3, 0.9, 0.5), 0.3, 2.0))
	_deco(room, Vector3(1.2, 0.4, 0.6), Vector3(1.2, 1.26, -4.2), _mat("glass", Color(0.7, 0.85, 0.9, 0.35), 0.1))
	var pastry := _mat("pastry", Color(0.85, 0.6, 0.3), 0.8)
	for p in 4:
		_ball(room, 0.07, Vector3(0.8 + p * 0.27, 1.12, -4.2), pastry, 0.6)
	# Menu board.
	_deco(room, Vector3(3.0, 1.2, 0.04), Vector3(0, 2.35, -5.78), _mat("chalk", Color(0.1, 0.13, 0.11), 0.9))
	_sign(room, "MENU\nCoffee .......... 2\nHot chocolate ... 2\nTea ............. 1\nCake ............ 3",
			Vector3(0, 2.35, -5.74), 0.0, 0.0035, Color(0.95, 0.95, 0.9), 44)
	for i in 3:
		_prop(room, "res://scenes/props/can.tscn", Vector3(-1.0 + i * 0.45, 1.12, -4.15))
	# Tables and stools.
	for spot in [Vector3(-3.2, 0, 1.0), Vector3(0.0, 0, 2.2), Vector3(3.2, 0, 1.0)]:
		_round(room, 0.06, 0.72, spot + Vector3(0, 0.36, 0), steel)
		_round(room, 0.45, 0.04, spot + Vector3(0, 0.74, 0), wood)
		for offset in [Vector3(0.75, 0, 0), Vector3(-0.75, 0, 0)]:
			_stool(room, spot + offset, 0.48)
	for z in [-3.4]:
		for x in [-1.6, 0.0, 1.6]:
			_stool(room, Vector3(x, 0, z))
	for x in [-1.8, 0.0, 1.8]:
		_deco(room, Vector3(0.01, 0.9, 0.01), Vector3(x, 3.15, -4.2), steel)
		_ball(room, 0.14, Vector3(x, 2.65, -4.2), _mat("pendant_glow", Color(1.0, 0.9, 0.7), 0.3, 2.5))
	_plant(room, Vector3(-5.0, 0, 5.2), 1.0)
	_plant(room, Vector3(5.0, 0, 5.2), 1.0)


# --- Furniture ---

func _sofa(parent: Node3D, at: Vector3, yaw_deg: float, width: float, color: Color) -> void:
	var holder := Node3D.new()
	holder.position = at
	holder.rotation_degrees.y = yaw_deg
	parent.add_child(holder)
	var fabric := _mat("sofa_%s" % color.to_html(), color, 0.95)
	var cushion := _mat("cushion_%s" % color.to_html(), color.lightened(0.12), 0.95)
	_solid(holder, Vector3(width, 0.42, 0.85), Vector3(0, 0.21, 0), fabric)
	_solid(holder, Vector3(width, 0.5, 0.2), Vector3(0, 0.67, 0.33), fabric)
	for side in [-1.0, 1.0]:
		_solid(holder, Vector3(0.18, 0.62, 0.85), Vector3(side * (width * 0.5 - 0.09), 0.31, 0), fabric)
	var seats := maxi(1, int(round(width / 0.9)))
	var seat_width := (width - 0.36) / seats
	for i in seats:
		var x := -width * 0.5 + 0.18 + seat_width * (i + 0.5)
		_deco(holder, Vector3(seat_width - 0.04, 0.1, 0.62), Vector3(x, 0.47, -0.08), cushion)


func _coffee_table(parent: Node3D, at: Vector3) -> void:
	var wood := _mat("desk_wood", Color(0.36, 0.24, 0.15), 0.6)
	_solid(parent, Vector3(1.3, 0.06, 0.7), at + Vector3(0, 0.42, 0), wood)
	for x in [-0.58, 0.58]:
		for z in [-0.28, 0.28]:
			_deco(parent, Vector3(0.05, 0.4, 0.05), at + Vector3(x, 0.2, z), wood)


func _bookshelf(parent: Node3D, at: Vector3, yaw_deg: float) -> void:
	var holder := Node3D.new()
	holder.position = at
	holder.rotation_degrees.y = yaw_deg
	parent.add_child(holder)
	var wood := _mat("shelf_wood", Color(0.32, 0.21, 0.13), 0.65)
	_solid(holder, Vector3(2.0, 2.2, 0.35), Vector3(0, 1.1, -0.05), wood)
	var colors := [Color(0.7, 0.2, 0.15), Color(0.2, 0.35, 0.6), Color(0.85, 0.75, 0.4), Color(0.25, 0.5, 0.3), Color(0.5, 0.3, 0.55)]
	for level in 4:
		var x := -0.85
		var n := 0
		while x < 0.82:
			var w := 0.05 + float((level * 7 + n * 3) % 5) * 0.012
			var h := 0.26 + float((level * 3 + n * 5) % 4) * 0.03
			_deco(holder, Vector3(w, h, 0.22), Vector3(x + w * 0.5, 0.18 + level * 0.52 + h * 0.5, 0.14),
					_mat("book%d" % ((level + n) % 5), colors[(level + n) % 5], 0.85))
			x += w + 0.008
			n += 1


func _floor_lamp(parent: Node3D, at: Vector3) -> void:
	var steel := _mat("lamp_steel", Color(0.15, 0.15, 0.15), 0.4)
	_round(parent, 0.18, 0.04, at + Vector3(0, 0.02, 0), steel, false)
	_round(parent, 0.02, 1.5, at + Vector3(0, 0.77, 0), steel, false)
	var shade := _mat("lamp_shade", Color(1.0, 0.86, 0.62), 0.6, 1.4)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.14
	cone.bottom_radius = 0.24
	cone.height = 0.3
	var visual := MeshInstance3D.new()
	visual.mesh = cone
	visual.material_override = shade
	visual.position = at + Vector3(0, 1.6, 0)
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(visual)


func _plant(parent: Node3D, at: Vector3, plant_scale: float) -> void:
	var pot := _mat("pot", Color(0.62, 0.36, 0.24), 0.8)
	var leaf := _mat("leaf", Color(0.2, 0.45, 0.22), 0.9)
	var leaf_dark := _mat("leaf_dark", Color(0.13, 0.33, 0.17), 0.9)
	_round(parent, 0.24 * plant_scale, 0.5 * plant_scale, at + Vector3(0, 0.25 * plant_scale, 0), pot)
	_ball(parent, 0.38 * plant_scale, at + Vector3(0, 0.85 * plant_scale, 0), leaf, 1.3)
	_ball(parent, 0.26 * plant_scale, at + Vector3(0.14, 1.25 * plant_scale, 0.08), leaf_dark, 1.2)
	_ball(parent, 0.22 * plant_scale, at + Vector3(-0.15, 1.15 * plant_scale, -0.1), leaf, 1.1)


func _bench(parent: Node3D, at: Vector3, yaw_deg: float, color: Color) -> void:
	var holder := Node3D.new()
	holder.position = at
	holder.rotation_degrees.y = yaw_deg
	parent.add_child(holder)
	var seat := _mat("bench_%s" % color.to_html(), color, 0.7)
	var frame := _mat("bench_frame", Color(0.16, 0.18, 0.18), 0.55)
	_solid(holder, Vector3(2.1, 0.12, 0.6), Vector3(0, 0.46, 0), seat)
	for x in [-0.85, 0.85]:
		_solid(holder, Vector3(0.1, 0.4, 0.5), Vector3(x, 0.2, 0), frame)


func _stool(parent: Node3D, at: Vector3, height := 0.75) -> void:
	var steel := _mat("steel", Color(0.35, 0.37, 0.4), 0.45)
	var seat := _mat("stool_seat", Color(0.55, 0.15, 0.12), 0.7)
	_round(parent, 0.04, height, at + Vector3(0, height * 0.5, 0), steel, false)
	_round(parent, 0.2, 0.03, at + Vector3(0, 0.015, 0), steel, false)
	_round(parent, 0.2, 0.08, at + Vector3(0, height + 0.04, 0), seat)


func _arcade_cabinet(parent: Node3D, at: Vector3, body: Material, tint: Color, title: String, seed: float) -> void:
	_solid(parent, Vector3(0.75, 1.85, 0.7), at + Vector3(0, 0.925, 0), body)
	for side in [-1.0, 1.0]:
		_deco(parent, Vector3(0.02, 1.8, 0.66), at + Vector3(side * 0.385, 0.95, 0.0),
				LevelBuilder.color_material(tint.darkened(0.4), 0.5))
	_screen(parent, Vector2(0.58, 0.46), at + Vector3(0, 1.38, 0.36), tint, seed, 0.0, -10.0)
	_deco(parent, Vector3(0.7, 0.22, 0.04), at + Vector3(0, 1.74, 0.34), LevelBuilder.color_material(tint, 0.3, 2.2))
	var marquee := _sign(parent, title, at + Vector3(0, 1.74, 0.37), 0.0, 0.0022, Color(0.05, 0.05, 0.08), 40)
	marquee.outline_size = 0
	# Control panel.
	var panel := _deco(parent, Vector3(0.75, 0.05, 0.3), at + Vector3(0, 1.02, 0.45), _mat("panel_top", Color(0.15, 0.15, 0.2), 0.5))
	panel.rotation_degrees.x = 12.0
	_round(parent, 0.012, 0.1, at + Vector3(-0.15, 1.1, 0.45), _mat("steel", Color(0.35, 0.37, 0.4), 0.45), false)
	_ball(parent, 0.03, at + Vector3(-0.15, 1.16, 0.45), _mat("knob_red", Color(0.9, 0.1, 0.1), 0.4))
	for b in 3:
		_round(parent, 0.025, 0.02, at + Vector3(0.05 + b * 0.08, 1.06, 0.46), LevelBuilder.color_material(tint, 0.3, 1.2), false)


func _claw_machine(parent: Node3D, at: Vector3) -> void:
	var frame := _mat("claw_frame", Color(0.9, 0.3, 0.55), 0.4)
	_solid(parent, Vector3(1.0, 0.9, 1.0), at + Vector3(0, 0.45, 0), frame)
	_solid(parent, Vector3(1.0, 1.0, 1.0), at + Vector3(0, 1.4, 0), _mat("claw_glass", Color(0.7, 0.85, 1.0, 0.25), 0.1))
	_deco(parent, Vector3(1.04, 0.2, 1.04), at + Vector3(0, 2.0, 0), _glow(0.33, 0.1))
	var colors := [Color(1, 0.4, 0.4), Color(0.4, 0.8, 1), Color(1, 0.9, 0.3), Color(0.5, 1, 0.5), Color(0.9, 0.5, 1)]
	for i in 14:
		var x := -0.35 + float(i % 5) * 0.17
		var z := -0.3 + float((i * 3) % 4) * 0.18
		_ball(parent, 0.085, at + Vector3(x, 0.98 + floorf(i / 5.0) * 0.1, z), _mat("toy%d" % (i % 5), colors[i % 5], 0.8))
	_deco(parent, Vector3(0.03, 0.4, 0.03), at + Vector3(0.1, 1.7, 0.1), _mat("steel", Color(0.35, 0.37, 0.4), 0.45))
	_sign(parent, "PRIZE CLAW", at + Vector3(0, 2.0, 0.53), 0.0, 0.003, Color(1, 1, 1), 40)


# --- Courtyard ---

func _build_courtyard() -> void:
	var grass := LevelBuilder.color_material(Color(0.27, 0.39, 0.24), 0.96)
	var path := LevelBuilder.color_material(Color(0.62, 0.61, 0.56), 0.9)
	var fence := LevelBuilder.color_material(Color(0.32, 0.35, 0.32), 0.78)
	# Starts just past the lobby building so the floors don't overlap.
	LevelBuilder.block(self, Vector3(90.0, 0.3, 103.8), Vector3(-10.0, -0.15, 68.1), grass)
	LevelBuilder.block(self, Vector3(5.5, 0.08, 47.0), Vector3(-15.0, 0.01, 43.5), path)

	var trim := LevelBuilder.color_material(Color(0.26, 0.31, 0.29), 0.7)
	for x_side in [-1.0, 1.0]:
		var x: float = -10.0 + x_side * 45.0
		for z in range(34, 111, 6):
			LevelBuilder.block(self, Vector3(0.12, 1.35, 0.12), Vector3(x, 0.68, z), fence)
		LevelBuilder.block(self, Vector3(0.12, 0.12, 78.0), Vector3(x, 1.16, 72.0), trim)
		LevelBuilder.block(self, Vector3(0.12, 0.12, 78.0), Vector3(x, 0.58, 72.0), trim)
	LevelBuilder.block(self, Vector3(88.0, 1.35, 0.12), Vector3(-10.0, 0.68, 110.0), fence)
	LevelBuilder.block(self, Vector3(88.0, 0.12, 0.12), Vector3(-10.0, 1.16, 110.0), trim)
	LevelBuilder.block(self, Vector3(88.0, 0.12, 0.12), Vector3(-10.0, 0.58, 110.0), trim)

	_build_outdoor_entry(trim)
	_build_outdoor_seating()
	_build_fountain()
	_build_trees()
	LevelBuilder.label(self, "THE COURTYARD", Vector3(-15.0, 2.8, 80.0), 0.009, true, 56)


func _build_outdoor_entry(trim: Material) -> void:
	for x in [-18.65, -11.35]:
		LevelBuilder.block(self, Vector3(0.22, 3.0, 0.22), Vector3(x, 1.5, 20.12), trim)
	LevelBuilder.visual_box(self, Vector3(7.5, 0.24, 0.3), Vector3(-15.0, 3.0, 20.12), trim)
	LevelBuilder.label(self, "COURTYARD", Vector3(-15.0, 2.7, 23.2), 0.007, true, 44)


func _build_outdoor_seating() -> void:
	var bench_color := Color(0.36, 0.27, 0.18)
	for position in [Vector3(-28, 0, 53), Vector3(2, 0, 53), Vector3(-28, 0, 80), Vector3(2, 0, 80)]:
		_bench(self, position, 0.0, bench_color)
	var table_material := LevelBuilder.color_material(Color(0.4, 0.33, 0.23), 0.7)
	LevelBuilder.block(self, Vector3(3.0, 0.16, 1.5), Vector3(-13.0, 0.95, 54.0), table_material)
	for x in [-1.2, 1.2]:
		for z in [-0.5, 0.5]:
			LevelBuilder.block(self, Vector3(0.12, 0.9, 0.12),
					Vector3(-13.0 + x, 0.45, 54.0 + z), table_material)


func _build_fountain() -> void:
	var stone := LevelBuilder.color_material(Color(0.5, 0.53, 0.52), 0.4)
	var water := LevelBuilder.color_material(Color(0.12, 0.42, 0.58, 0.82), 0.2)
	LevelBuilder.cylinder(self, 2.2, 0.42, Vector3(12.0, 0.21, 69.0), stone)
	LevelBuilder.cylinder(self, 1.72, 0.1, Vector3(12.0, 0.46, 69.0), water, false)
	LevelBuilder.cylinder(self, 0.28, 1.15, Vector3(12.0, 0.82, 69.0), stone)
	LevelBuilder.cylinder(self, 0.8, 0.12, Vector3(12.0, 1.43, 69.0), stone, false)


func _build_trees() -> void:
	var trunk := LevelBuilder.color_material(Color(0.28, 0.19, 0.12), 0.92)
	var leaves := LevelBuilder.color_material(Color(0.16, 0.34, 0.18), 0.95)
	for position in [
		Vector3(-48.0, 0.0, 43.0), Vector3(-39.0, 0.0, 94.0),
		Vector3(27.0, 0.0, 43.0), Vector3(28.0, 0.0, 94.0),
		Vector3(-43.0, 0.0, 73.0), Vector3(24.0, 0.0, 73.0)
	]:
		LevelBuilder.cylinder(self, 0.34, 3.2, position + Vector3(0, 1.6, 0), trunk)
		_add_tree_crown(position + Vector3(0, 4.1, 0), leaves)


func _add_tree_crown(position: Vector3, material: Material) -> void:
	for offset in [Vector3.ZERO, Vector3(0.8, 0.0, 0.0), Vector3(-0.7, 0.25, 0.1), Vector3(0.0, 0.65, 0.5)]:
		var crown := SphereMesh.new()
		crown.radius = 1.65
		crown.height = 3.3
		var visual := MeshInstance3D.new()
		visual.mesh = crown
		visual.position = position + offset
		visual.material_override = material
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(visual)
