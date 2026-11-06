class_name SwatHouseBuilder
extends RefCounted
## Builds the SWAT mode house from the room layout made by SwatMode:
## sided outside walls with windows and curtains, a gable roof with a chimney, a porch and a yard,
## and inside wood floors, painted walls with baseboards, door frames, open doors and furnished
## rooms (living room, kitchen, bedrooms, bathroom, office).
## Only walls, floors, glass and big furniture are solid. Small details are just for looks
## (and don't cast shadows, to keep it fast in VR).

const WALL := SwatMode.WALL
const DOOR_WIDTH := SwatMode.DOOR_WIDTH
const DOOR_HEIGHT := SwatMode.DOOR_HEIGHT
const FLOOR_HEIGHT := SwatMode.FLOOR_HEIGHT
const HALL_HALF := SwatMode.HALL_HALF
const WINDOW_BOTTOM := 1.0
const WINDOW_TOP := 2.1
const ROOF_RISE := 2.3

## Horizontal lap siding (outside walls).
const SIDING_SHADER := "
shader_type spatial;
uniform vec3 color : source_color = vec3(0.5);
uniform float board = 0.2;
varying vec3 wp;
varying vec3 wn;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	float f = fract(wp.y / board);
	float id = floor(wp.y / board);
	float n = fract(sin(id * 12.9898) * 43758.5453);
	float shade = mix(0.7, 1.0, smoothstep(0.0, 0.2, f));
	vec3 c = color * shade * (0.95 + n * 0.08);
	if (abs(wn.y) > 0.7) { c = color * 0.85; }
	ALBEDO = c;
	ROUGHNESS = 0.85;
}
"

## Wood planks (floors).
const PLANK_SHADER := "
shader_type spatial;
uniform vec3 color : source_color = vec3(0.4, 0.28, 0.17);
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void fragment() {
	float row = floor(wp.z / 0.16);
	float offset = hash(vec2(row, 3.0)) * 1.4;
	float col = floor((wp.x + offset) / 1.4);
	vec2 f = vec2(fract((wp.x + offset) / 1.4), fract(wp.z / 0.16));
	float n = hash(vec2(row, col));
	vec3 c = color * (0.78 + 0.32 * n);
	c *= 0.95 + 0.05 * sin(wp.x * 55.0 + n * 20.0);
	float seam = max(step(0.985, f.x), step(0.94, f.y));
	c *= 1.0 - 0.4 * seam;
	ALBEDO = c;
	ROUGHNESS = 0.6;
}
"

## Painted walls with a white baseboard at the floor and a thin crown line at the ceiling.
const PAINT_SHADER := "
shader_type spatial;
uniform vec3 color : source_color = vec3(0.7);
uniform vec3 trim : source_color = vec3(0.9, 0.9, 0.88);
uniform float storey = 3.0;
varying vec3 wp;
varying vec3 wn;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	float h = mod(wp.y, storey);
	float n = fract(sin(dot(floor(wp.xz * 6.0 + wp.y * 6.0), vec2(12.99, 78.23))) * 43758.5);
	vec3 c = color * (0.97 + n * 0.04);
	if (abs(wn.y) < 0.7) {
		if (h < 0.12) { c = trim * (h < 0.015 ? 0.7 : 1.0); }
		else if (h > storey - 0.2 && h < storey - 0.12) { c = trim; }
	}
	ALBEDO = c;
	ROUGHNESS = 0.9;
}
"

## Roof shingles.
const SHINGLE_SHADER := "
shader_type spatial;
uniform vec3 color : source_color = vec3(0.2, 0.18, 0.17);
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float row = floor(wp.y / 0.1);
	float col = floor((wp.x + mod(row, 2.0) * 0.17) / 0.34);
	float n = fract(sin(dot(vec2(row, col), vec2(12.99, 78.23))) * 43758.5);
	vec2 f = vec2(fract((wp.x + mod(row, 2.0) * 0.17) / 0.34), fract(wp.y / 0.1));
	vec3 c = color * (0.8 + 0.35 * n) * mix(0.65, 1.0, smoothstep(0.0, 0.3, f.y));
	c *= 1.0 - 0.3 * step(0.96, f.x);
	ALBEDO = c;
	ROUGHNESS = 0.95;
}
"

var _root: Node3D
var _rooms: Array[Dictionary]
var _floors: int
var _level: int
var _rng: RandomNumberGenerator
var _hx: float
var _hz: float
var _materials := {}
static var _shaders := {}


func _init(root: Node3D, rooms: Array[Dictionary], floors: int, level: int, rng: RandomNumberGenerator) -> void:
	_root = root
	_rooms = rooms
	_floors = floors
	_level = level
	_rng = rng
	_hx = SwatMode.HOUSE_HALF.x
	_hz = SwatMode.HOUSE_HALF.y


func build() -> void:
	var house_colors := [Color(0.62, 0.66, 0.68), Color(0.7, 0.64, 0.52), Color(0.45, 0.52, 0.58), Color(0.6, 0.5, 0.45), Color(0.52, 0.58, 0.5)]
	var siding := _shader("siding", SIDING_SHADER, {"color": house_colors[_rng.randi() % house_colors.size()]})
	var core := _mat(Color(0.5, 0.5, 0.5))
	var paints := [Color(0.72, 0.68, 0.6), Color(0.62, 0.66, 0.68), Color(0.7, 0.62, 0.55), Color(0.6, 0.62, 0.55), Color(0.75, 0.72, 0.68)]
	var hall_paint := _paint(paints[_rng.randi() % paints.size()])
	var floor_paint := hall_paint
	var planks := _shader("planks", PLANK_SHADER, {"color": Color(0.42, 0.29, 0.17)})
	var ceiling := _mat(Color(0.78, 0.78, 0.76), 0.95)
	var trim := _mat(Color(0.88, 0.88, 0.86), 0.6)
	_assign_room_types()
	for f in _floors:
		var y0 := f * FLOOR_HEIGHT
		floor_paint = _paint(paints[_rng.randi() % paints.size()])
		# Floor (with collision on upper floors).
		if f == 0:
			_vis(Vector3(_hx * 2.0, 0.02, _hz * 2.0), Vector3(0, 0.01, 0), planks, true)
		else:
			LevelBuilder.block(_root, Vector3(_hx * 2.0 + WALL, 0.2, _hz * 2.0 + WALL), Vector3(0, y0 - 0.1, 0), planks)
		_vis(Vector3(_hx * 2.0, 0.02, _hz * 2.0), Vector3(0, y0 + FLOOR_HEIGHT - 0.11, 0), ceiling, true)
		_outside_walls(f, y0, siding, floor_paint)
		# Hallway walls, with a framed doorway into every room.
		for side: float in [-1.0, 1.0]:
			var gaps: Array = []
			for room in _rooms:
				if int(room.floor) == f and signf((room.inward as Vector3).z) == side:
					gaps.append([(room.door as Vector3).x, DOOR_WIDTH, DOOR_HEIGHT])
			_wall_line(side * HALL_HALF, -_hx, _hx, true, y0, FLOOR_HEIGHT, gaps, floor_paint)
		for room in _rooms:
			if int(room.floor) != f:
				continue
			var rect: Rect2 = room.rect
			if rect.end.x < _hx - 0.1:
				_wall_line(rect.end.x, rect.position.y, rect.end.y, false, y0, FLOOR_HEIGHT, [], floor_paint)
			_door(room, trim)
			_furnish(room)
		# Hallway: a runner rug and a ceiling light.
		_vis(Vector3(_hx * 2.0 - 1.5, 0.012, 1.0), Vector3(0, y0 + 0.026, 0), _mat(Color(0.35, 0.12, 0.1), 0.95))
		for x: float in [-_hx * 0.5, _hx * 0.5]:
			_ceiling_light(Vector3(x, y0, 0))
	_roof(siding)
	_porch_and_yard(trim)
	_place_lamps()
	if _floors > 1:
		_stairs(core, siding, planks, hall_paint, trim)


# --- Materials ---

func _shader(kind: String, code: String, params: Dictionary) -> ShaderMaterial:
	var key := "%s %s" % [kind, str(params)]
	if _materials.has(key):
		return _materials[key]
	if not _shaders.has(kind):
		var shader := Shader.new()
		shader.code = code
		_shaders[kind] = shader
	var material := ShaderMaterial.new()
	material.shader = _shaders[kind]
	for name: String in params:
		material.set_shader_parameter(name, params[name])
	_materials[key] = material
	return material


func _paint(color: Color) -> ShaderMaterial:
	return _shader("paint", PAINT_SHADER, {"color": color, "storey": FLOOR_HEIGHT})


func _mat(color: Color, roughness := 0.8, glow := 0.0, metallic := 0.0) -> StandardMaterial3D:
	var key := "mat %s %s %s %s" % [color, roughness, glow, metallic]
	if _materials.has(key):
		return _materials[key]
	var material := LevelBuilder.color_material(color, roughness, glow)
	material.metallic = metallic
	_materials[key] = material
	return material


# --- Pieces ---

## A box you can see but not touch (no shadow unless `shadow`).
func _vis(size: Vector3, pos: Vector3, material: Material, shadow := false, yaw := 0.0) -> MeshInstance3D:
	var box := LevelBuilder.visual_box(_root, size, pos, material)
	box.rotation.y = yaw
	if not shadow:
		box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return box


## A solid box (blocks you, bullets and sight).
func _solid(size: Vector3, pos: Vector3, material: Material) -> StaticBody3D:
	return LevelBuilder.block(_root, size, pos, material)


func _cyl(radius: float, height: float, pos: Vector3, material: Material, top_radius := -1.0) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius if top_radius < 0.0 else top_radius
	mesh.height = height
	mesh.radial_segments = 12
	mesh.rings = 1
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = material
	visual.position = pos
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root.add_child(visual)
	return visual


func _ball(radius: float, pos: Vector3, material: Material, squash := Vector3.ONE) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = material
	visual.position = pos
	visual.scale = squash
	_root.add_child(visual)
	return visual


# --- Walls, doors, windows ---

## A straight wall with openings. `gaps`: [[centre, width, top, (bottom)], ...] along the wall.
## `skin` + `outward`: a siding layer on the outside face.
func _wall_line(fixed: float, t0: float, t1: float, along_x: bool, y0: float, height: float, gaps: Array,
		material: Material, skin: Material = null, outward := 0.0) -> void:
	gaps.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var t := t0
	for gap: Array in gaps:
		var g0 := float(gap[0]) - float(gap[1]) * 0.5
		var g1 := float(gap[0]) + float(gap[1]) * 0.5
		_wall_box(fixed, t, g0, along_x, y0, height, material, skin, outward)
		var bottom := float(gap[3]) if gap.size() > 3 else 0.0
		if bottom > 0.0:
			_wall_box(fixed, g0, g1, along_x, y0, bottom, material, skin, outward)
		var top := float(gap[2])
		if top < height:
			_wall_box(fixed, g0, g1, along_x, y0 + top, height - top, material, skin, outward)
		t = g1
	_wall_box(fixed, t, t1, along_x, y0, height, material, skin, outward)


func _wall_box(fixed: float, t0: float, t1: float, along_x: bool, y0: float, height: float,
		material: Material, skin: Material, outward: float) -> void:
	if t1 - t0 < 0.02:
		return
	var mid := (t0 + t1) * 0.5
	var size := Vector3(t1 - t0, height, WALL) if along_x else Vector3(WALL, height, t1 - t0)
	var pos := Vector3(mid, y0 + height * 0.5, fixed) if along_x else Vector3(fixed, y0 + height * 0.5, mid)
	LevelBuilder.block(_root, size, pos, material)
	if skin:
		var out := outward * (WALL * 0.5 + 0.012)
		var skin_size := Vector3(t1 - t0, height, 0.02) if along_x else Vector3(0.02, height, t1 - t0)
		var skin_pos := pos + (Vector3(0, 0, out) if along_x else Vector3(out, 0, 0))
		_vis(skin_size, skin_pos, skin, true)


func _outside_walls(f: int, y0: float, siding: Material, paint: Material) -> void:
	var north: Array = []
	var south: Array = []
	var west: Array = []
	var east: Array = []
	var windows: Array = []
	for room in _rooms:
		if int(room.floor) != f:
			continue
		var rect: Rect2 = room.rect
		var inward: Vector3 = room.inward
		var width := rect.size.x
		var count := 2 if width > 5.2 else 1
		for i in count:
			var x := rect.position.x + width * (i + 1) / (count + 1)
			var w := 1.1 if room.type != "bathroom" else 0.7
			var top := WINDOW_TOP
			var bottom := WINDOW_BOTTOM if room.type != "bathroom" else 1.4
			if inward.z > 0.0:
				north.append([x, w, top, bottom])
				windows.append([Vector3(x, y0, _hz), true, 1.0, w, bottom, top, room])
			else:
				south.append([x, w, top, bottom])
				windows.append([Vector3(x, y0, -_hz), true, -1.0, w, bottom, top, room])
		# Corner rooms get a window on the end wall too.
		var mid_z := rect.get_center().y
		if rect.position.x <= -_hx + 0.01:
			west.append([mid_z, 1.0, WINDOW_TOP, WINDOW_BOTTOM])
			windows.append([Vector3(-_hx, y0, mid_z), false, -1.0, 1.0, WINDOW_BOTTOM, WINDOW_TOP, room])
		if rect.end.x >= _hx - 0.01 and absf(mid_z) > 2.2:
			east.append([mid_z, 1.0, WINDOW_TOP, WINDOW_BOTTOM])
			windows.append([Vector3(_hx, y0, mid_z), false, 1.0, 1.0, WINDOW_BOTTOM, WINDOW_TOP, room])
	if f == 0:
		west.append([0.0, 1.3, 2.3])
	if _floors > 1:
		east.append([0.0, 2.0, 2.4] if f == 0 else [0.5, 1.0, 2.4])
	# Painted on the inside, sided on the outside.
	_wall_line(_hz, -_hx, _hx, true, y0, FLOOR_HEIGHT, north, paint, siding, 1.0)
	_wall_line(-_hz, -_hx, _hx, true, y0, FLOOR_HEIGHT, south, paint, siding, -1.0)
	_wall_line(-_hx, -_hz, _hz, false, y0, FLOOR_HEIGHT, west, paint, siding, -1.0)
	_wall_line(_hx, -_hz, _hz, false, y0, FLOOR_HEIGHT, east, paint, siding, 1.0)
	for window: Array in windows:
		_window(window[0], window[1], window[2], window[3], window[4], window[5])
	var trim := _mat(Color(0.9, 0.9, 0.88), 0.6)
	# Corner boards and a band between floors.
	for cx: float in [-1.0, 1.0]:
		for cz: float in [-1.0, 1.0]:
			_vis(Vector3(0.16, FLOOR_HEIGHT, 0.16), Vector3(cx * (_hx + 0.04), y0 + FLOOR_HEIGHT * 0.5, cz * (_hz + 0.04)), trim, true)
	if f > 0:
		for side: float in [-1.0, 1.0]:
			_vis(Vector3(_hx * 2.0 + 0.1, 0.14, 0.05), Vector3(0, y0, side * (_hz + 0.13)), trim)
			_vis(Vector3(0.05, 0.14, _hz * 2.0 + 0.1), Vector3(side * (_hx + 0.13), y0, 0), trim)
	else:
		# Foundation.
		var stone := _mat(Color(0.33, 0.32, 0.31), 0.95)
		for side: float in [-1.0, 1.0]:
			_vis(Vector3(_hx * 2.0 + 0.3, 0.35, 0.08), Vector3(0, 0.17, side * (_hz + 0.15)), stone)
			_vis(Vector3(0.08, 0.35, _hz * 2.0 + 0.3), Vector3(side * (_hx + 0.15), 0.17, 0), stone)


func _window(at: Vector3, along_x: bool, outward: float, width: float, bottom: float, top: float) -> void:
	var height := top - bottom
	var center := at + Vector3(0, bottom + height * 0.5, 0)
	var frame := _mat(Color(0.92, 0.92, 0.9), 0.5)
	var glass := _mat(Color(0.35, 0.45, 0.55, 0.28), 0.05, 0.0, 0.3)
	var flip := func(size: Vector3) -> Vector3: return size if along_x else Vector3(size.z, size.y, size.x)
	var shift := func(across: float, offset: float) -> Vector3:
		return Vector3(across, 0, offset * outward) if along_x else Vector3(offset * outward, 0, across)
	# Glass (solid: keeps people in and bullets out).
	var pane := LevelBuilder.block(_root, flip.call(Vector3(width, height, 0.02)), center, glass)
	for child in pane.get_children():
		if child is MeshInstance3D:
			(child as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var depth := WALL + 0.05
	_vis(flip.call(Vector3(width + 0.12, 0.06, depth)), center + Vector3(0, height * 0.5, 0), frame)
	_vis(flip.call(Vector3(width + 0.12, 0.06, depth)), center - Vector3(0, height * 0.5, 0), frame)
	for side: float in [-1.0, 1.0]:
		_vis(flip.call(Vector3(0.06, height, depth)), center + shift.call(side * width * 0.5, 0.0), frame)
	_vis(flip.call(Vector3(0.03, height, 0.03)), center, frame)
	_vis(flip.call(Vector3(width, 0.03, 0.03)), center, frame)
	# Sill outside.
	_vis(flip.call(Vector3(width + 0.2, 0.05, 0.14)), center + shift.call(0.0, WALL * 0.5 + 0.05) - Vector3(0, height * 0.5 + 0.03, 0), frame)
	# Curtains inside (mostly drawn: the house is dark).
	var cloth := _mat(Color.from_hsv(_rng.randf(), _rng.randf_range(0.3, 0.6), _rng.randf_range(0.2, 0.45)), 0.95)
	var closed := _rng.randf_range(0.3, 0.5)
	for side: float in [-1.0, 1.0]:
		var panel := width * closed + 0.1
		var across := side * (width * 0.5 + 0.05 - panel * 0.5)
		_vis(flip.call(Vector3(panel, height + 0.3, 0.03)), center + shift.call(across, -(WALL * 0.5 + 0.08)) + Vector3(0, 0.1, 0), cloth)
	_vis(flip.call(Vector3(width + 0.4, 0.03, 0.03)), center + shift.call(0.0, -(WALL * 0.5 + 0.1)) + Vector3(0, height * 0.5 + 0.25, 0), _mat(Color(0.2, 0.2, 0.2), 0.4, 0.0, 0.6))


## Door frame, and an open door swung into the room.
func _door(room: Dictionary, trim: Material) -> void:
	var door: Vector3 = room.door
	var inward: Vector3 = room.inward
	var rect: Rect2 = room.rect
	var depth := WALL + 0.05
	for side: float in [-1.0, 1.0]:
		_vis(Vector3(0.07, DOOR_HEIGHT, depth), door + Vector3(side * (DOOR_WIDTH * 0.5 + 0.02), DOOR_HEIGHT * 0.5, 0), trim)
	_vis(Vector3(DOOR_WIDTH + 0.18, 0.08, depth), door + Vector3(0, DOOR_HEIGHT + 0.03, 0), trim)
	# The door opens towards the side with more room.
	var hinge_side := -1.0 if door.x - rect.position.x > rect.end.x - door.x else 1.0
	var leaf_width := DOOR_WIDTH - 0.06
	var hinge := door + Vector3(hinge_side * (DOOR_WIDTH * 0.5 - 0.03), 0, inward.z * (WALL * 0.5 + 0.03))
	var colors := [Color(0.85, 0.84, 0.8), Color(0.45, 0.3, 0.18), Color(0.32, 0.22, 0.14)]
	var wood := _mat(colors[_rng.randi() % colors.size()], 0.6)
	var leaf_center := hinge + Vector3(0, DOOR_HEIGHT * 0.48, inward.z * leaf_width * 0.5)
	_vis(Vector3(0.045, DOOR_HEIGHT - 0.08, leaf_width), leaf_center, wood, true)
	# Panels and a knob.
	var panel := _mat(Color(0.0, 0.0, 0.0, 0.12), 0.8)
	for y: float in [0.55, 1.45]:
		_vis(Vector3(0.05, 0.6, leaf_width - 0.3), hinge + Vector3(0, y, inward.z * leaf_width * 0.5), panel)
	_ball(0.03, hinge + Vector3(0.04 * -hinge_side, 1.0, inward.z * (leaf_width - 0.08)), _mat(Color(0.75, 0.65, 0.3), 0.3, 0.0, 0.8))


func _ceiling_light(at: Vector3) -> void:
	_cyl(0.18, 0.06, at + Vector3(0, FLOOR_HEIGHT - 0.15, 0), _mat(Color(0.85, 0.85, 0.8), 0.3), 0.12)


# --- Rooms ---

func _assign_room_types() -> void:
	for f in _floors:
		var floor_rooms: Array[Dictionary] = []
		for room in _rooms:
			if int(room.floor) == f:
				floor_rooms.append(room)
		floor_rooms.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return (a.rect as Rect2).get_area() < (b.rect as Rect2).get_area())
		var types: Array[String] = []
		if f == 0:
			types = ["bathroom", "kitchen", "living"]
		else:
			types = ["bathroom", "office"]
		for i in floor_rooms.size():
			var room := floor_rooms[i]
			if i == 0:
				room.type = "bathroom"
			elif i < types.size():
				room.type = types[i]
			else:
				room.type = "bedroom" if f > 0 or _rng.randf() < 0.6 else "office"
		# The kitchen and the living room are the biggest rooms downstairs.
		if f == 0 and floor_rooms.size() >= 3:
			floor_rooms[-1].type = "living"
			floor_rooms[-2].type = "kitchen"
			for i in range(1, floor_rooms.size() - 2):
				floor_rooms[i].type = "bedroom" if _rng.randf() < 0.5 else "office"


## Turns (along the outer wall, distance from the outer wall, height) into a position.
## Everything stays within 1.7 m of the outer wall, so people spawn in free floor space.
func _spot(room: Dictionary, u: float, d: float, h: float) -> Vector3:
	var rect: Rect2 = room.rect
	var inward: Vector3 = room.inward
	var outer_z := rect.end.y if inward.z > 0.0 else rect.position.y
	return Vector3(rect.position.x + u, float(room.floor) * FLOOR_HEIGHT + h, outer_z - signf(inward.z) * (WALL * 0.5 + d))


func _furnish(room: Dictionary) -> void:
	var rect: Rect2 = room.rect
	match String(room.type):
		"bedroom":
			_bedroom(room)
		"living":
			_living(room)
		"kitchen":
			_kitchen(room)
		"bathroom":
			_bathroom(room)
		_:
			_office(room)
	_ceiling_light(Vector3(rect.get_center().x, float(room.floor) * FLOOR_HEIGHT, rect.get_center().y))
	# A picture on the side wall.
	if _rng.randf() < 0.75 and room.type != "bathroom":
		var y := float(room.floor) * FLOOR_HEIGHT + 1.6
		var at := Vector3(rect.position.x + WALL * 0.5 + 0.02, y, rect.get_center().y + _rng.randf_range(-0.8, 0.8))
		_vis(Vector3(0.03, 0.5, 0.7), at, _mat(Color(0.15, 0.1, 0.06), 0.5))
		_vis(Vector3(0.035, 0.4, 0.6), at, _mat(Color.from_hsv(_rng.randf(), 0.45, 0.55), 0.8))


func _bedroom(room: Dictionary) -> void:
	var width := (room.rect as Rect2).size.x
	var blanket := _mat(Color.from_hsv(_rng.randf(), _rng.randf_range(0.3, 0.6), _rng.randf_range(0.35, 0.65)), 0.95)
	var sheet := _mat(Color(0.88, 0.88, 0.85), 0.95)
	var wood := _mat(Color(0.4, 0.27, 0.16), 0.7)
	var bed_u := 0.85
	# Bed: headboard against the outer wall.
	_solid(Vector3(1.5, 0.42, 1.65), _spot(room, bed_u, 0.85, 0.21), wood)
	_vis(Vector3(1.6, 1.0, 0.08), _spot(room, bed_u, 0.04, 0.5), wood, true)
	_vis(Vector3(1.44, 0.18, 1.6), _spot(room, bed_u, 0.85, 0.51), sheet)
	_vis(Vector3(1.48, 0.07, 1.1), _spot(room, bed_u, 1.1, 0.6), blanket)
	for side: float in [-0.35, 0.35]:
		_vis(Vector3(0.5, 0.12, 0.3), _spot(room, bed_u + side, 0.25, 0.65), sheet)
	# Nightstand with a lamp.
	_solid(Vector3(0.45, 0.5, 0.4), _spot(room, bed_u + 1.05, 0.22, 0.25), wood)
	_cyl(0.05, 0.25, _spot(room, bed_u + 1.05, 0.22, 0.62), _mat(Color(0.3, 0.3, 0.3), 0.4))
	_cyl(0.13, 0.16, _spot(room, bed_u + 1.05, 0.22, 0.8), _mat(Color(0.9, 0.85, 0.7), 0.8), 0.08)
	# Wardrobe in the far corner.
	if width > 3.4:
		var u := width - 0.65
		_solid(Vector3(1.0, 1.95, 0.55), _spot(room, u, 0.3, 0.975), wood)
		_vis(Vector3(0.01, 1.85, 0.56), _spot(room, u, 0.3, 0.975), _mat(Color(0.15, 0.1, 0.05)))
		for side: float in [-0.06, 0.06]:
			_vis(Vector3(0.02, 0.18, 0.03), _spot(room, u + side, 0.59, 1.0), _mat(Color(0.7, 0.65, 0.4), 0.3, 0.0, 0.8))
	_rug(room, bed_u, 1.4, Vector2(2.0, 1.2))


func _living(room: Dictionary) -> void:
	var width := (room.rect as Rect2).size.x
	var fabric := _mat(Color.from_hsv(_rng.randf(), _rng.randf_range(0.2, 0.5), _rng.randf_range(0.25, 0.5)), 0.95)
	var cushion := _mat((fabric.albedo_color as Color).lightened(0.12), 0.95)
	var wood := _mat(Color(0.3, 0.2, 0.12), 0.6)
	var sofa_u := 1.3
	_solid(Vector3(2.1, 0.42, 0.85), _spot(room, sofa_u, 0.45, 0.21), fabric)
	_vis(Vector3(2.1, 0.5, 0.2), _spot(room, sofa_u, 0.12, 0.65), fabric, true)
	for side: float in [-1.0, 1.0]:
		_vis(Vector3(0.18, 0.62, 0.85), _spot(room, sofa_u + side * 1.0, 0.45, 0.31), fabric)
	for i in 3:
		_vis(Vector3(0.6, 0.1, 0.6), _spot(room, sofa_u - 0.62 + i * 0.62, 0.5, 0.47), cushion)
	# Coffee table.
	_solid(Vector3(1.1, 0.42, 0.55), _spot(room, sofa_u, 1.35, 0.21), wood)
	_vis(Vector3(1.16, 0.04, 0.6), _spot(room, sofa_u, 1.35, 0.44), wood)
	# TV on a stand at the other end, with a faint glow.
	if width > 3.8:
		var u := width - 0.95
		_solid(Vector3(1.4, 0.5, 0.45), _spot(room, u, 0.25, 0.25), wood)
		_vis(Vector3(1.15, 0.67, 0.06), _spot(room, u, 0.2, 0.85), _mat(Color(0.03, 0.03, 0.04), 0.3), true)
		_vis(Vector3(1.05, 0.58, 0.01), _spot(room, u, 0.2 + 0.035, 0.85), _mat(Color(0.12, 0.2, 0.35), 0.2, 0.6))
		# Floor lamp.
		_cyl(0.02, 1.5, _spot(room, u - 1.0, 0.25, 0.75), _mat(Color(0.2, 0.2, 0.2), 0.4))
		_cyl(0.18, 0.28, _spot(room, u - 1.0, 0.25, 1.55), _mat(Color(0.9, 0.85, 0.72), 0.8), 0.12)
	_rug(room, sofa_u, 1.3, Vector2(2.6, 1.6))


func _kitchen(room: Dictionary) -> void:
	var width := (room.rect as Rect2).size.x
	var cabinet_colors := [Color(0.85, 0.84, 0.8), Color(0.3, 0.38, 0.45), Color(0.45, 0.32, 0.2)]
	var cabinet := _mat(cabinet_colors[_rng.randi() % cabinet_colors.size()], 0.6)
	var top := _mat(Color(0.25, 0.25, 0.26), 0.3)
	var steel := _mat(Color(0.75, 0.76, 0.78), 0.3, 0.0, 0.8)
	var run := minf(width - 1.4, 3.6)
	var start := 0.15
	# Counter along the outer wall, with cabinets above.
	_solid(Vector3(run, 0.9, 0.62), _spot(room, start + run * 0.5, 0.31, 0.45), cabinet)
	_vis(Vector3(run + 0.04, 0.04, 0.66), _spot(room, start + run * 0.5, 0.33, 0.92), top)
	var doors := int(run / 0.6)
	for i in doors:
		_vis(Vector3(0.015, 0.75, 0.01), _spot(room, start + (i + 1) * run / (doors + 1), 0.625, 0.45), _mat(Color(0.1, 0.1, 0.1, 0.4)))
	_vis(Vector3(run, 0.7, 0.35), _spot(room, start + run * 0.5, 0.175, 1.95), cabinet)
	# Sink and stove.
	_vis(Vector3(0.6, 0.02, 0.42), _spot(room, start + run * 0.3, 0.33, 0.945), steel)
	_cyl(0.015, 0.25, _spot(room, start + run * 0.3, 0.1, 1.05), steel)
	for i in 4:
		_cyl(0.09, 0.015, _spot(room, start + run * 0.72 + (i % 2) * 0.28, 0.2 + (i / 2) * 0.25, 0.95), _mat(Color(0.05, 0.05, 0.05), 0.4))
	# Fridge.
	var fridge_u := start + run + 0.5
	if fridge_u + 0.4 < width:
		_solid(Vector3(0.8, 1.85, 0.7), _spot(room, fridge_u, 0.36, 0.925), steel)
		_vis(Vector3(0.81, 0.01, 0.71), _spot(room, fridge_u, 0.36, 1.25), _mat(Color(0.3, 0.3, 0.3)))
		_vis(Vector3(0.03, 0.4, 0.04), _spot(room, fridge_u - 0.3, 0.73, 1.5), _mat(Color(0.2, 0.2, 0.2), 0.3, 0.0, 0.8))
	# Small table with two chairs.
	var wood := _mat(Color(0.5, 0.36, 0.22), 0.6)
	_solid(Vector3(1.1, 0.76, 0.7), _spot(room, width * 0.5, 1.3, 0.38), wood)
	_vis(Vector3(1.16, 0.04, 0.76), _spot(room, width * 0.5, 1.3, 0.77), wood)
	for side: float in [-1.0, 1.0]:
		var at := _spot(room, width * 0.5 + side * 0.8, 1.3, 0.0)
		_vis(Vector3(0.42, 0.05, 0.42), at + Vector3(0, 0.46, 0), wood)
		_vis(Vector3(0.05, 0.5, 0.42), at + Vector3(side * 0.2, 0.72, 0), wood)
		for leg in [Vector2(-0.17, -0.17), Vector2(0.17, -0.17), Vector2(-0.17, 0.17), Vector2(0.17, 0.17)]:
			_vis(Vector3(0.04, 0.46, 0.04), at + Vector3(leg.x, 0.23, leg.y), wood)
	_tile_floor(room)


func _bathroom(room: Dictionary) -> void:
	var width := (room.rect as Rect2).size.x
	var porcelain := _mat(Color(0.93, 0.93, 0.92), 0.2)
	var steel := _mat(Color(0.75, 0.76, 0.78), 0.3, 0.0, 0.8)
	# Bathtub.
	_solid(Vector3(1.6, 0.55, 0.75), _spot(room, 0.95, 0.4, 0.275), porcelain)
	_vis(Vector3(1.45, 0.02, 0.6), _spot(room, 0.95, 0.4, 0.56), _mat(Color(0.7, 0.75, 0.78), 0.15))
	_cyl(0.015, 0.3, _spot(room, 0.3, 0.08, 1.0), steel)
	# Toilet.
	var toilet_u := minf(2.2, width - 0.5)
	_solid(Vector3(0.4, 0.42, 0.55), _spot(room, toilet_u, 0.45, 0.21), porcelain)
	_vis(Vector3(0.42, 0.45, 0.2), _spot(room, toilet_u, 0.12, 0.65), porcelain)
	_vis(Vector3(0.38, 0.03, 0.42), _spot(room, toilet_u, 0.5, 0.44), _mat(Color(0.85, 0.85, 0.83), 0.3))
	# Sink with a mirror.
	if width > 3.2:
		var u := width - 0.45
		_solid(Vector3(0.6, 0.85, 0.45), _spot(room, u, 0.25, 0.425), _mat(Color(0.4, 0.32, 0.25), 0.6))
		_vis(Vector3(0.5, 0.03, 0.35), _spot(room, u, 0.25, 0.87), porcelain)
		_vis(Vector3(0.55, 0.7, 0.02), _spot(room, u, 0.01, 1.45), _mat(Color(0.7, 0.75, 0.8), 0.05, 0.0, 1.0))
	_tile_floor(room)


func _office(room: Dictionary) -> void:
	var width := (room.rect as Rect2).size.x
	var wood := _mat(Color(0.35, 0.24, 0.15), 0.6)
	# Desk with a computer and a chair.
	_solid(Vector3(1.4, 0.74, 0.7), _spot(room, 1.0, 0.4, 0.37), wood)
	_vis(Vector3(1.46, 0.04, 0.76), _spot(room, 1.0, 0.4, 0.76), wood)
	_vis(Vector3(0.55, 0.35, 0.04), _spot(room, 1.0, 0.18, 1.0), _mat(Color(0.04, 0.04, 0.05), 0.3))
	_vis(Vector3(0.5, 0.3, 0.01), _spot(room, 1.0, 0.205, 1.0), _mat(Color(0.1, 0.25, 0.3), 0.2, 0.5))
	_vis(Vector3(0.45, 0.02, 0.15), _spot(room, 1.0, 0.5, 0.79), _mat(Color(0.1, 0.1, 0.1)))
	var chair := _spot(room, 1.0, 1.05, 0.0)
	var dark := _mat(Color(0.12, 0.12, 0.13), 0.6)
	_vis(Vector3(0.5, 0.08, 0.5), chair + Vector3(0, 0.48, 0), dark)
	_vis(Vector3(0.5, 0.55, 0.06), _spot(room, 1.0, 1.3, 0.8), dark)
	_cyl(0.03, 0.44, chair + Vector3(0, 0.22, 0), dark)
	# Bookshelf.
	if width > 3.0:
		var u := width - 0.65
		_solid(Vector3(1.0, 1.9, 0.35), _spot(room, u, 0.18, 0.95), wood)
		for shelf in 4:
			var y := 0.3 + shelf * 0.42
			var x := u - 0.42
			while x < u + 0.38:
				var w := _rng.randf_range(0.12, 0.26)
				var h := _rng.randf_range(0.22, 0.32)
				_vis(Vector3(w - 0.01, h, 0.24), _spot(room, x + w * 0.5, 0.2, y + h * 0.5),
						_mat(Color.from_hsv(_rng.randf(), _rng.randf_range(0.3, 0.7), _rng.randf_range(0.25, 0.6)), 0.8))
				x += w
	_rug(room, 1.0, 1.0, Vector2(1.8, 1.4))


func _rug(room: Dictionary, u: float, d: float, size: Vector2) -> void:
	var color := Color.from_hsv(_rng.randf(), _rng.randf_range(0.3, 0.6), _rng.randf_range(0.25, 0.5))
	var y := 0.022 if int(room.floor) == 0 else 0.012
	_vis(Vector3(size.x, 0.012, size.y), _spot(room, u, d, y), _mat(color, 0.95))
	_vis(Vector3(size.x - 0.2, 0.013, size.y - 0.2), _spot(room, u, d, y + 0.001), _mat(color.lightened(0.15), 0.95))


func _tile_floor(room: Dictionary) -> void:
	var rect: Rect2 = room.rect
	var tiles := LevelBuilder.grid_material(Color(0.78, 0.78, 0.76), Color(0.55, 0.55, 0.53), 0.4, 1.0)
	var y := float(room.floor) * FLOOR_HEIGHT + 0.022
	_vis(Vector3(rect.size.x - WALL, 0.01, rect.size.y - WALL), Vector3(rect.get_center().x, y, rect.get_center().y), tiles)


func _place_lamps() -> void:
	var count := clampi(3 - _level / 2, 0, 3)
	for i in count:
		var room: Dictionary = _rooms[_rng.randi() % _rooms.size()]
		var rect: Rect2 = room.rect
		var center := rect.get_center()
		var y := float(room.floor) * FLOOR_HEIGHT
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(center.x, y + 1.2, center.y)
		var tv: bool = room.type == "living"
		lamp.light_color = Color(0.45, 0.6, 1.0) if tv else Color(1.0, 0.7, 0.4)
		lamp.light_energy = 0.55
		lamp.omni_range = 4.0
		lamp.shadow_enabled = false
		_root.add_child(lamp)


# --- Outside ---

func _roof(siding: Material) -> void:
	var top := _floors * FLOOR_HEIGHT
	# Flat ceiling slab (solid) under a pitched roof (looks).
	LevelBuilder.block(_root, Vector3(_hx * 2.0 + 0.3, 0.25, _hz * 2.0 + 0.3), Vector3(0, top + 0.12, 0), _mat(Color(0.3, 0.3, 0.3)))
	var base := top + 0.25
	var shingles := _shader("shingles", SHINGLE_SHADER, {"color": [Color(0.22, 0.2, 0.19), Color(0.3, 0.2, 0.17), Color(0.18, 0.2, 0.24)][_rng.randi() % 3]})
	var run := _hz + 0.6
	var length := sqrt(run * run + ROOF_RISE * ROOF_RISE)
	var angle := atan2(ROOF_RISE, run)
	for side: float in [-1.0, 1.0]:
		var slab := _vis(Vector3(_hx * 2.0 + 1.0, 0.14, length), Vector3(0, base + ROOF_RISE * 0.5, side * run * 0.5), shingles, true)
		slab.rotation.x = side * angle
		# Fascia board and gutter along the eave.
		_vis(Vector3(_hx * 2.0 + 1.0, 0.18, 0.05), Vector3(0, base - 0.05, side * (run + 0.02)), _mat(Color(0.9, 0.9, 0.88), 0.6))
	_vis(Vector3(_hx * 2.0 + 1.05, 0.12, 0.25), Vector3(0, base + ROOF_RISE + 0.03, 0), shingles)
	# Gable ends.
	for side: float in [-1.0, 1.0]:
		var prism := PrismMesh.new()
		prism.size = Vector3(_hz * 2.0, ROOF_RISE, 0.22)
		var gable := MeshInstance3D.new()
		gable.mesh = prism
		gable.material_override = siding
		gable.position = Vector3(side * _hx, base + ROOF_RISE * 0.5, 0)
		gable.rotation.y = PI * 0.5
		_root.add_child(gable)
		# Attic vent.
		_vis(Vector3(0.06, 0.4, 0.5), Vector3(side * (_hx + 0.12), base + ROOF_RISE * 0.4, 0), _mat(Color(0.15, 0.15, 0.15)))
	# Chimney.
	var brick := LevelBuilder.grid_material(Color(0.45, 0.2, 0.15), Color(0.6, 0.55, 0.5), 0.2, 0.8)
	_vis(Vector3(0.8, ROOF_RISE + 1.0, 0.8), Vector3(_hx - 3.0, base + (ROOF_RISE + 1.0) * 0.5 - 0.2, 2.2), brick, true)
	_vis(Vector3(0.9, 0.1, 0.9), Vector3(_hx - 3.0, base + ROOF_RISE + 0.35, 2.2), _mat(Color(0.3, 0.3, 0.3)))


func _porch_and_yard(trim: Material) -> void:
	var concrete := _mat(Color(0.45, 0.45, 0.46), 0.9)
	var x := -_hx - 1.3
	# Porch floor (flat, so you walk straight on), roof and posts.
	_vis(Vector3(2.4, 0.04, 3.4), Vector3(x, 0.02, 0), concrete)
	_vis(Vector3(2.7, 0.1, 3.8), Vector3(x - 0.05, 2.75, 0), _mat(Color(0.25, 0.23, 0.22), 0.9), true)
	for z: float in [-1.6, 1.6]:
		_cyl(0.07, 2.7, Vector3(x - 1.1, 1.35, z), trim)
	# Front door, kicked open, and its frame.
	var door_wood := _mat(Color(0.5, 0.12, 0.1), 0.5)
	_vis(Vector3(1.2, 2.2, 0.05), Vector3(-_hx + 0.75, 1.1, 0.68), door_wood, true)
	for side: float in [-1.0, 1.0]:
		_vis(Vector3(WALL + 0.06, 2.3, 0.08), Vector3(-_hx, 1.15, side * 0.69), trim)
	_vis(Vector3(WALL + 0.06, 0.1, 1.5), Vector3(-_hx, 2.33, 0), trim)
	_vis(Vector3(0.3, 0.2, 0.02), Vector3(-_hx - 0.13, 2.55, 0.0), _mat(Color(0.8, 0.75, 0.6)))
	# Hedges along the front, a mailbox, bins, trees and a car in the driveway.
	var hedge := _mat(Color(0.08, 0.18, 0.08), 0.95)
	for side: float in [-1.0, 1.0]:
		_vis(Vector3(0.7, 0.8, 3.5), Vector3(-_hx - 0.6, 0.4, side * 3.6), hedge, true)
	_cyl(0.04, 1.1, Vector3(-13.5, 0.55, 1.6), _mat(Color(0.3, 0.25, 0.2)))
	_vis(Vector3(0.25, 0.25, 0.45), Vector3(-13.5, 1.2, 1.6), _mat(Color(0.15, 0.2, 0.35), 0.5, 0.0, 0.4))
	for i in 2:
		_cyl(0.28, 0.95, Vector3(-_hx - 0.6 + i * 0.65, 0.475, -_hz - 1.2), _mat([Color(0.1, 0.3, 0.12), Color(0.15, 0.15, 0.2)][i], 0.7))
	var bark := _mat(Color(0.25, 0.17, 0.1), 0.9)
	var leaves := _mat(Color(0.06, 0.14, 0.07), 0.95)
	for spot: Vector3 in [Vector3(-12.0, 0, 8.0), Vector3(3.0, 0, 10.5), Vector3(-4.0, 0, -11.0)]:
		_cyl(0.18, 3.0, spot + Vector3(0, 1.5, 0), bark)
		_ball(1.6, spot + Vector3(0, 3.8, 0), leaves, Vector3(1.0, 1.2, 1.0)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var driveway := _mat(Color(0.2, 0.2, 0.21), 0.9)
	_vis(Vector3(9.0, 0.02, 3.4), Vector3(-12.0, 0.012, -8.5), driveway)
	var paint := _mat(Color.from_hsv(_rng.randf(), 0.6, 0.45), 0.35, 0.0, 0.4)
	var car := Vector3(-10.5, 0, -8.5)
	_solid(Vector3(4.2, 0.75, 1.75), car + Vector3(0, 0.62, 0), paint)
	_vis(Vector3(2.2, 0.55, 1.6), car + Vector3(-0.2, 1.25, 0), paint, true)
	_vis(Vector3(2.0, 0.45, 1.62), car + Vector3(-0.2, 1.25, 0), _mat(Color(0.05, 0.07, 0.1, 0.8), 0.1, 0.0, 0.5))
	var tire := _mat(Color(0.05, 0.05, 0.05), 0.9)
	for wx: float in [-1.3, 1.3]:
		for wz: float in [-0.85, 0.85]:
			_cyl(0.33, 0.22, car + Vector3(wx, 0.33, wz), tire).rotation.x = PI * 0.5
	# Low fence around the back yard.
	var fence := _mat(Color(0.82, 0.8, 0.75), 0.8)
	for side: float in [-1.0, 1.0]:
		var z := side * 12.0
		for h: float in [0.35, 0.8]:
			_vis(Vector3(22.0, 0.08, 0.04), Vector3(1.0, h, z), fence)
		for i in 12:
			_vis(Vector3(0.09, 1.0, 0.09), Vector3(-10.0 + i * 2.0, 0.5, z), fence)
	for h: float in [0.35, 0.8]:
		_vis(Vector3(0.04, 0.08, 24.0), Vector3(12.0, h, 0), fence)


## Stairwell east of the house: stairs up to a landing, then a walkway back to the top hallway.
func _stairs(core: Material, siding: Material, planks: Material, paint: Material, trim: Material) -> void:
	var h := FLOOR_HEIGHT
	var x0 := _hx
	var x1 := x0 + 6.0
	_wall_line(1.5, x0, x1, true, 0.0, h * 2.0, [], paint, siding, 1.0)
	_wall_line(-1.5, x0, x1, true, 0.0, h * 2.0, [], paint, siding, -1.0)
	_wall_line(x1, -1.5, 1.5, false, 0.0, h * 2.0, [], paint, siding, 1.0)
	_vis(Vector3(x1 - x0, 0.02, 3.0), Vector3((x0 + x1) * 0.5, 0.01, 0), planks)
	LevelBuilder.block(_root, Vector3(x1 - x0 + 0.4, 0.25, 3.4), Vector3((x0 + x1) * 0.5, h * 2.0 + 0.12, 0), _mat(Color(0.25, 0.23, 0.22), 0.9))
	# Ramp (smooth to walk on) dressed up as steps.
	var start := Vector3(x0 + 0.4, 0.0, -0.75)
	var finish := Vector3(x1 - 1.0, h, -0.75)
	var run := finish - start
	var angle := atan2(run.y, run.x)
	var ramp := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(run.length() + 0.3, 0.2, 1.5)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	ramp.add_child(collision)
	ramp.rotation.z = angle
	ramp.position = (start + finish) * 0.5 - Vector3(-sin(angle), cos(angle), 0) * 0.1
	_root.add_child(ramp)
	var steps := int(ceil(h / 0.18))
	var step_run := run.x / steps
	var stone := _mat(Color(0.38, 0.27, 0.18), 0.7)
	for i in steps:
		var top := (i + 1) * h / steps
		_vis(Vector3(step_run + 0.02, 0.05, 1.5), Vector3(start.x + (i + 0.5) * step_run, top - 0.025, -0.75), stone, true)
		_vis(Vector3(0.03, h / steps, 1.5), Vector3(start.x + i * step_run + 0.015, top - h / steps * 0.5, -0.75), stone)
	_vis(Vector3(run.length(), 0.3, 0.06), (start + finish) * 0.5 + Vector3(0, -0.05, -0.75), core).rotation.z = angle
	# Handrail on the wall side.
	var rail := _vis(Vector3(run.length(), 0.05, 0.05), (start + finish) * 0.5 + Vector3(0, 0.9, -0.68), _mat(Color(0.3, 0.2, 0.12), 0.5))
	rail.rotation.z = angle
	# Landing, walkway and railing.
	LevelBuilder.block(_root, Vector3(1.0, 0.2, 3.0), Vector3(x1 - 0.5, h - 0.1, 0), planks)
	LevelBuilder.block(_root, Vector3(x1 - 1.0 - x0, 0.2, 1.5), Vector3((x0 + x1 - 1.0) * 0.5, h - 0.1, 0.75), planks)
	var railing := LevelBuilder.block(_root, Vector3(x1 - 1.0 - x0, 1.0, 0.04), Vector3((x0 + x1 - 1.0) * 0.5, h + 0.5, 0.0), _mat(Color(0, 0, 0, 0)))
	railing.get_child(1).queue_free()
	_vis(Vector3(x1 - 1.0 - x0, 0.06, 0.08), Vector3((x0 + x1 - 1.0) * 0.5, h + 1.0, 0.0), trim)
	var balusters := int((x1 - 1.0 - x0) / 0.25)
	for i in balusters:
		_vis(Vector3(0.03, 0.95, 0.03), Vector3(x0 + 0.12 + i * 0.25, h + 0.5, 0.0), trim)
	_ceiling_light(Vector3((x0 + x1) * 0.5, h, 0))
