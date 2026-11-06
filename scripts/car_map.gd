class_name CarMap
extends RefCounted
## The three driving areas of car mode, built in code, and the routes traffic follows on them.
## - "city": a grid of streets with traffic lights, sidewalks, crossings, buildings and a park.
##   Cars drive on the right, turn at intersections and stop at red lights.
## - "farm": a country road loop through fields, barns, silos and rolling hills, with a dirt road
##   across the middle, hay bales to knock over and a farmyard to start from.
## - "highway": a 4.4 km highway loop, three lanes each way, guardrails and a concrete median,
##   overpasses, and a rest area where you start.
## Every map has a "base": where the selection kiosk and your car wait.

const CITY_BLOCK := 90.0
const CITY_BLOCKS := 5
const ROAD_HALF := 5.0
const CITY_LANE := 2.5
const STOP_BACK := 7.5
const HIGHWAY_CHUNK_LENGTH := 200.0
## Traffic light cycle (seconds): N-S green, yellow, all red, E-W green, yellow, all red.
const LIGHT_TIMES := [13.0, 3.0, 1.5, 13.0, 3.0, 1.5]
const DIRS := [Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 0, -1)]
const STEPS := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]

var kind := "city"
var root: Node3D
## Where the kiosk and car wait (map space; -Z = toward the road).
var base := Transform3D.IDENTITY
var traffic_count := 20
var traffic_types: Array = ["sedan", "sedan", "sedan", "truck", "van"]
## Loop maps: lanes as {"points": Array[Vector3] (global), "limits": Array[float], "speed": float}.
var lanes: Array = []

var _offset := Vector3.ZERO
var _time := 0.0
var _lamps: Array = []
var _rng := RandomNumberGenerator.new()
var _city_starts: Array = []
var _materials := {}
var _highway_chunks: Dictionary = {}


## Shared materials, so each colour is only one part of the batched map mesh.
func _m(color: Color, roughness := 0.7) -> StandardMaterial3D:
	var key := "%s_%s" % [color.to_html(), roughness]
	if not _materials.has(key):
		_materials[key] = LevelBuilder.color_material(color, roughness)
	return _materials[key]


func build(map_kind: String, parent: Node3D) -> void:
	kind = map_kind
	root = Node3D.new()
	root.name = "Map_" + kind
	parent.add_child(root)
	_offset = root.global_position
	_rng.seed = 2026
	match kind:
		"farm":
			_build_farm()
		"highway":
			_build_highway()
		_:
			_build_city()


func free_map() -> void:
	if root and is_instance_valid(root):
		root.queue_free()
	root = null


func update(delta: float, focus_position := Vector3.ZERO) -> void:
	_time += delta
	if not _lamps.is_empty():
		for axis in 2:
			var state := light_state(axis)
			var mats: Array = _lamps[axis]
			for k in 3:
				(mats[k] as StandardMaterial3D).emission_energy_multiplier = 3.0 if k == state else 0.0
	if kind == "highway":
		_stream_highway(focus_position)


## 0 = red, 1 = yellow, 2 = green, for traffic along X (axis 0) or along Z (axis 1).
func light_state(axis: int) -> int:
	var total := 0.0
	for t: float in LIGHT_TIMES:
		total += t
	var t := fmod(_time, total)
	var phase := 0
	while t >= LIGHT_TIMES[phase]:
		t -= LIGHT_TIMES[phase]
		phase += 1
	var green_phase := 0 if axis == 1 else 3
	if phase == green_phase:
		return 2
	if phase == green_phase + 1:
		return 1
	return 0


# --- Traffic routes ---

## Gives a new traffic car its first stretch of route and puts it there.
func start_car(car: TrafficCar, slot: int) -> void:
	if kind == "city":
		if _city_starts.is_empty():
			for i in CITY_BLOCKS + 1:
				for j in CITY_BLOCKS + 1:
					for d in 4:
						if _node_exists(Vector2i(i, j) + STEPS[d]) and not (i in [1, 2] and j in [1, 2]):
							_city_starts.append([Vector2i(i, j), d])
			_shuffle(_city_starts)
		var start: Array = _city_starts[slot % _city_starts.size()]
		car.route_state = {"node": start[0], "dir": start[1]}
		car.cruise = _rng.randf_range(10.0, 13.5)
		extend_route(car)
		car.points[0] = car.points[0].lerp(car.points[1], _rng.randf_range(0.1, 0.6))
	elif kind == "highway":
		var lane_index := slot % lanes.size()
		var lane: Dictionary = lanes[lane_index]
		var z := _rng.randf_range(-1200.0, 1200.0)
		if absf(z) < 100.0:
			z += 180.0
		car.route_state = {"lane": lane_index, "z": z}
		car.cruise = float(lane.speed) * _rng.randf_range(0.92, 1.05)
		extend_route(car)
	else:
		var lane_index := slot % lanes.size()
		var lane: Dictionary = lanes[lane_index]
		var per_lane := ceili(float(traffic_count) / lanes.size())
		var k: int = (slot / lanes.size()) * (lane.points.size() / per_lane) + _rng.randi_range(0, 6)
		car.route_state = {"lane": lane_index, "index": k % lane.points.size()}
		car.cruise = float(lane.speed) * _rng.randf_range(0.92, 1.05)
		extend_route(car)
	car.place()


func extend_route(car: TrafficCar) -> void:
	if kind == "city":
		_extend_city(car)
		return
	var lane: Dictionary = lanes[car.route_state.lane]
	if kind == "highway":
		var z: float = car.route_state.z
		for _point in 30:
			car.add_points([_offset + Vector3(float(lane.x), 0.0, z)], float(lane.speed))
			z += float(lane.direction) * 20.0
		car.route_state.z = z
		return
	var pts: Array = lane.points
	var lim: Array = lane.limits
	var index: int = car.route_state.index
	for n in 30:
		var i := (index + n) % pts.size()
		car.add_points([pts[i]], lim[i])
	car.route_state.index = (index + 30) % pts.size()


func _extend_city(car: TrafficCar) -> void:
	var node: Vector2i = car.route_state.node
	var d: int = car.route_state.dir
	var next: Vector2i = node + STEPS[d]
	var dir: Vector3 = DIRS[d]
	var right := dir.cross(Vector3.UP)
	var a := _node_pos(node)
	var b := _node_pos(next)
	var p0 := a + dir * STOP_BACK + right * CITY_LANE
	var p1 := b - dir * STOP_BACK + right * CITY_LANE
	var axis := 0 if d % 2 == 0 else 1
	car.add_points([p0, p0.lerp(p1, 0.5), p1], car.cruise, func() -> bool: return light_state(axis) == 2)
	# Pick where to go at the next intersection.
	var options: Array = []
	for turn: int in [0, 0, 0, 1, 1, 3]:
		var nd := (d + turn) % 4
		if _node_exists(next + STEPS[nd]):
			options.append(nd)
	if options.is_empty():
		options.append((d + 2) % 4)
	var nd2: int = options[_rng.randi() % options.size()]
	var dir2: Vector3 = DIRS[nd2]
	var right2 := dir2.cross(Vector3.UP)
	var exit := b + dir2 * STOP_BACK + right2 * CITY_LANE
	if nd2 != d:
		var corner := b + right * CITY_LANE + right2 * CITY_LANE
		if nd2 == (d + 2) % 4:
			corner = b + dir * STOP_BACK
		var curve: Array = []
		for k in range(1, 7):
			var t := k / 6.0
			curve.append(p1.lerp(corner, t).lerp(corner.lerp(exit, t), t))
		car.add_points(curve, 6.0 if nd2 == (d + 1) % 4 else 7.5)
	car.route_state = {"node": next, "dir": nd2}


func _node_exists(n: Vector2i) -> bool:
	return n.x >= 0 and n.y >= 0 and n.x <= CITY_BLOCKS and n.y <= CITY_BLOCKS


func _node_pos(n: Vector2i) -> Vector3:
	return _offset + Vector3(-CITY_BLOCK * 0.5 + n.x * CITY_BLOCK, 0, -CITY_BLOCK * 0.5 + n.y * CITY_BLOCK)


func _shuffle(list: Array) -> void:
	for i in range(list.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var t: Variant = list[i]
		list[i] = list[j]
		list[j] = t


## A lane around a loop: `centre` points offset to the right of the driving direction.
func _add_lane(centre: Array, offset: float, speed: float, reverse: bool) -> void:
	var src := centre.duplicate()
	if reverse:
		src.reverse()
	var shifted := _offset_path(src, offset, true)
	var pts: Array[Vector3] = []
	var lim: Array[float] = []
	for i in shifted.size():
		pts.append(_offset + (shifted[i] as Vector3))
		var r := _radius_at(shifted, i)
		lim.append(minf(speed, sqrt(3.2 * r)))
	lanes.append({"points": pts, "limits": lim, "speed": speed})


static func _radius_at(path: Array, i: int) -> float:
	var n := path.size()
	var a: Vector3 = path[(i - 4 + n) % n]
	var b: Vector3 = path[i]
	var c: Vector3 = path[(i + 4) % n]
	var ab := a.distance_to(b)
	var bc := b.distance_to(c)
	var ca := c.distance_to(a)
	var area := absf((b - a).cross(c - a).y) * 0.5
	if area < 0.01:
		return 100000.0
	return ab * bc * ca / (4.0 * area)


# --- Shapes ---

## Rounded rectangle path around `centre`, going +X along its +Z side (counter-clockwise from above).
static func rounded_rect(centre: Vector3, hx: float, hz: float, r: float, step: float) -> Array:
	var pts: Array = []
	var ax := hx - r
	var az := hz - r
	var corners := [[Vector2(ax, az), 90.0], [Vector2(ax, -az), 0.0], [Vector2(-ax, -az), -90.0], [Vector2(-ax, az), -180.0]]
	var straight_starts := [Vector2(-ax, hz), Vector2(hx, az), Vector2(ax, -hz), Vector2(-hx, -az)]
	var straight_ends := [Vector2(ax, hz), Vector2(hx, -az), Vector2(-ax, -hz), Vector2(-hx, az)]
	for side in 4:
		var s0: Vector2 = straight_starts[side]
		var s1: Vector2 = straight_ends[side]
		var count := maxi(int(s0.distance_to(s1) / step), 1)
		for k in count:
			var p := s0.lerp(s1, float(k) / count)
			pts.append(centre + Vector3(p.x, 0, p.y))
		var c: Vector2 = corners[side][0]
		var start_angle: float = corners[side][1]
		var arc_count := maxi(int(r * PI * 0.5 / step), 2)
		for k in arc_count:
			var angle := deg_to_rad(start_angle - 90.0 * float(k) / arc_count)
			pts.append(centre + Vector3(c.x + cos(angle) * r, 0, c.y + sin(angle) * r))
	return pts


## Moves every point sideways (to the right of travel for positive `offset`).
static func _offset_path(path: Array, offset: float, closed: bool) -> Array:
	var out: Array = []
	var n := path.size()
	for i in n:
		var prev: Vector3 = path[(i - 1 + n) % n] if closed or i > 0 else path[i]
		var next: Vector3 = path[(i + 1) % n] if closed or i < n - 1 else path[i]
		var dir := (next - prev)
		dir.y = 0.0
		dir = dir.normalized()
		out.append((path[i] as Vector3) + dir.cross(Vector3.UP) * offset)
	return out


## Signed distance to a rounded rectangle's outline (negative inside).
static func _rounded_rect_sdf(p: Vector2, hx: float, hz: float, r: float) -> float:
	var q := Vector2(absf(p.x) - (hx - r), absf(p.y) - (hz - r))
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - r


# --- City ---

func _build_city() -> void:
	traffic_count = 26
	# You start in a parking lot in block (1, 1), with streets all around it.
	base = Transform3D(Basis.IDENTITY, Vector3(CITY_BLOCK, 0, CITY_BLOCK))
	var x0 := -CITY_BLOCK * 0.5
	var span := CITY_BLOCK * CITY_BLOCKS
	var centre := Vector3(x0 + span * 0.5, 0, x0 + span * 0.5)
	var asphalt := _m(Color(0.16, 0.16, 0.17), 0.9)
	LevelBuilder.block(root, Vector3(span + 260, 1, span + 260), centre + Vector3(0, -0.5, 0), asphalt)
	var batch := Batch.new()
	var sidewalk := LevelBuilder.grid_material(Color(0.55, 0.55, 0.53), Color(0.45, 0.45, 0.44), 2.0, 1.5)
	var yellow := _m(Color(0.95, 0.75, 0.1), 0.6)
	var white := _m(Color(0.92, 0.92, 0.9), 0.6)
	var grass := _m(Color(0.25, 0.45, 0.2), 0.95)
	var walls: Array[ShaderMaterial] = [
		LevelBuilder.grid_material(Color(0.45, 0.47, 0.52), Color(0.3, 0.33, 0.4), 3.0, 2.0),
		LevelBuilder.grid_material(Color(0.6, 0.55, 0.48), Color(0.4, 0.36, 0.3), 3.0, 2.0),
		LevelBuilder.grid_material(Color(0.42, 0.3, 0.26), Color(0.3, 0.2, 0.17), 3.0, 2.0),
		LevelBuilder.grid_material(Color(0.28, 0.36, 0.45), Color(0.6, 0.7, 0.8), 3.0, 3.0),
		LevelBuilder.grid_material(Color(0.7, 0.68, 0.62), Color(0.5, 0.48, 0.44), 2.5, 2.0),
	]
	var parks := [Vector2i(2, 3), Vector2i(4, 1)]
	var awnings: Array[Material] = []
	for hue in [0.0, 0.08, 0.33, 0.58, 0.75]:
		awnings.append(_m(Color.from_hsv(hue, 0.6, 0.7), 0.6))
	# Blocks: sidewalks, then buildings, a park or the parking lot you start in.
	for bi in CITY_BLOCKS:
		for bj in CITY_BLOCKS:
			var bx := x0 + (bi + 0.5) * CITY_BLOCK
			var bz := x0 + (bj + 0.5) * CITY_BLOCK
			var inner := CITY_BLOCK - ROAD_HALF * 2.0
			batch.box(sidewalk, Vector3(inner, 0.04, inner), Vector3(bx, 0.02, bz))
			if bi == 1 and bj == 1:
				_parking_lot(batch, Vector3(bx, 0, bz), inner - 8.0, white)
				continue
			if Vector2i(bi, bj) in parks:
				batch.box(grass, Vector3(inner - 8, 0.05, inner - 8), Vector3(bx, 0.04, bz))
				for t in 14:
					_tree(batch, Vector3(bx + _rng.randf_range(-30, 30), 0, bz + _rng.randf_range(-30, 30)), _rng.randf_range(0.8, 1.3), true)
				continue
			for qx in [-1.0, 1.0]:
				for qz in [-1.0, 1.0]:
					var w := _rng.randf_range(22.0, 30.0)
					var d := _rng.randf_range(22.0, 30.0)
					var h := _rng.randf_range(10.0, 60.0) if _rng.randf() < 0.8 else _rng.randf_range(60.0, 110.0)
					var pos := Vector3(bx + qx * 17.5, h * 0.5, bz + qz * 17.5)
					LevelBuilder.block(root, Vector3(w, h, d), pos, walls[_rng.randi() % walls.size()])
					# Shop awning and door on the street side.
					batch.box(awnings[_rng.randi() % awnings.size()], Vector3(w * 0.6, 0.15, 1.5), pos + Vector3(0, -h * 0.5 + 3.2, qz * (d * 0.5 + 0.7)))
	# A ring of tall buildings around the outside so you stay in town.
	for k in 4:
		var count := int(span / 40.0) + 4
		for n in count:
			var along := -80.0 + n * (span + 160.0) / (count - 1)
			var h := _rng.randf_range(40.0, 120.0)
			var out := span * 0.5 + 45.0
			var pos: Vector3
			match k:
				0:
					pos = centre + Vector3(along - span * 0.5, h * 0.5, -out)
				1:
					pos = centre + Vector3(along - span * 0.5, h * 0.5, out)
				2:
					pos = centre + Vector3(-out, h * 0.5, along - span * 0.5)
				_:
					pos = centre + Vector3(out, h * 0.5, along - span * 0.5)
			LevelBuilder.block(root, Vector3(36, h, 36), pos, walls[_rng.randi() % walls.size()])
	# Road markings.
	for i in CITY_BLOCKS + 1:
		var line := x0 + i * CITY_BLOCK
		for j in CITY_BLOCKS:
			var from := x0 + j * CITY_BLOCK + STOP_BACK + 1.0
			var to := x0 + (j + 1) * CITY_BLOCK - STOP_BACK - 1.0
			var z := from
			while z + 3.0 < to:
				batch.box(yellow, Vector3(0.15, 0.02, 3.0), Vector3(line, 0.012, z + 1.5))
				batch.box(yellow, Vector3(3.0, 0.02, 0.15), Vector3(z + 1.5, 0.012, line))
				z += 7.0
			for side in [-1.0, 1.0]:
				batch.box(white, Vector3(0.12, 0.02, to - from + 2.0), Vector3(line + side * (ROAD_HALF - 0.3), 0.012, (from + to) * 0.5))
				batch.box(white, Vector3(to - from + 2.0, 0.02, 0.12), Vector3((from + to) * 0.5, 0.012, line + side * (ROAD_HALF - 0.3)))
	# Intersections: stop lines, zebra crossings and traffic lights.
	_lamps = [[], []]
	for axis in 2:
		for c: Color in [Color(1, 0.1, 0.05), Color(1, 0.7, 0.05), Color(0.1, 1, 0.3)]:
			var m := LevelBuilder.color_material(c.darkened(0.6), 0.3)
			m.emission_enabled = true
			m.emission = c
			_lamps[axis].append(m)
	var pole_mat := _m(Color(0.2, 0.2, 0.22), 0.5)
	var housing := _m(Color(0.08, 0.08, 0.08), 0.6)
	for i in CITY_BLOCKS + 1:
		for j in CITY_BLOCKS + 1:
			var c := _node_pos(Vector2i(i, j)) - _offset
			for d in 4:
				if not _node_exists(Vector2i(i, j) - STEPS[d]):
					continue
				var dir: Vector3 = DIRS[d]
				var right := dir.cross(Vector3.UP)
				var yaw := atan2(dir.x, dir.z)
				# Stop line across the right half of the approach.
				batch.box(white, Vector3(ROAD_HALF, 0.02, 0.35), c - dir * (STOP_BACK - 0.6) + right * ROAD_HALF * 0.5, yaw)
				for s in 6:
					batch.box(white, Vector3(0.5, 0.02, 2.4), c - dir * (STOP_BACK - 2.2) + right * (-ROAD_HALF + 0.8 + s * 1.7), yaw)
				var pole := c - dir * (ROAD_HALF + 1.2) + right * (ROAD_HALF + 1.0)
				batch.box(pole_mat, Vector3(0.14, 4.2, 0.14), pole + Vector3(0, 2.1, 0))
				batch.box(pole_mat, Vector3(0.1, 0.1, 0.1), pole + Vector3(0, 4.15, 0) - right * 0.2, yaw)
				var head := pole + Vector3(0, 3.6, 0) - right * 0.35
				batch.box(housing, Vector3(0.32, 0.95, 0.25), head, yaw)
				var axis := 0 if d % 2 == 0 else 1
				for k in 3:
					var lamp := head + Vector3(0, 0.3 - k * 0.3, 0) - dir * 0.13
					batch.box(_lamps[axis][k], Vector3(0.2, 0.2, 0.04), lamp, yaw)
	# Street lamps along the sidewalks.
	for i in CITY_BLOCKS + 1:
		for j in CITY_BLOCKS:
			for side in [-1.0, 1.0]:
				var line: float = x0 + i * CITY_BLOCK + side * (ROAD_HALF + 0.8)
				var z := x0 + (j + 0.5) * CITY_BLOCK
				batch.box(pole_mat, Vector3(0.12, 6.0, 0.12), Vector3(line, 3.0, z))
				batch.box(pole_mat, Vector3(0.12, 6.0, 0.12), Vector3(z, 3.0, line))
	batch.commit(root)


func _parking_lot(batch: Batch, centre: Vector3, size: float, white: Material) -> void:
	batch.box(_m(Color(0.2, 0.2, 0.21), 0.9), Vector3(size, 0.05, size), centre + Vector3(0, 0.03, 0))
	for n in 10:
		var x := centre.x - size * 0.5 + 6.0 + n * 3.0
		batch.box(white, Vector3(0.12, 0.02, 5.5), Vector3(x, 0.06, centre.z + size * 0.5 - 6.0))
	var sign_label := LevelBuilder.label(root, "CITY\nDrive on the right. Stop at red lights.", centre + Vector3(-14, 3.2, -6), 0.006, true, 48)
	sign_label.modulate = Color(1.0, 0.9, 0.5)


# --- Farmlands ---

func _build_farm() -> void:
	traffic_count = 10
	traffic_types = ["sedan", "truck", "truck", "van", "sedan"]
	base = Transform3D(Basis.IDENTITY, Vector3(0, 0, 22))
	var loop_centre := Vector3(0, 0, -330)
	var hx := 450.0
	var hz := 300.0
	var r := 120.0
	var road := rounded_rect(loop_centre, hx, hz, r, 5.0)
	var batch := Batch.new()
	var asphalt := _m(Color(0.2, 0.2, 0.21), 0.9)
	var dirt := _m(Color(0.45, 0.35, 0.22), 1.0)
	var gravel := _m(Color(0.55, 0.52, 0.46), 1.0)
	var yellow := _m(Color(0.95, 0.75, 0.1), 0.6)
	var white := _m(Color(0.92, 0.92, 0.9), 0.6)
	_terrain(func(p: Vector2) -> float:
		var d := absf(_rounded_rect_sdf(p - Vector2(loop_centre.x, loop_centre.z), hx, hz, r))
		d = minf(d, absf(p.x) if p.y < -20.0 and p.y > -640.0 else INF)
		d = minf(d, Vector2(p.x, p.y - 30.0).length() - 40.0)
		return d)
	_ribbon(batch, road, 4.2, 0.03, asphalt, true)
	_dashes(batch, road, 0.0, 0.14, yellow, 2)
	for side in [-1.0, 1.0]:
		_ribbon(batch, _offset_path(road, side * 3.9, true), 0.08, 0.035, white, true)
	# Dirt road across the middle, and the drive from the farmyard.
	_ribbon(batch, [Vector3(0, 0, -34), Vector3(0, 0, -626)], 2.6, 0.025, dirt, false)
	_ribbon(batch, [Vector3(9, 0, 30), Vector3(9, 0, -26)], 2.4, 0.025, gravel, false)
	batch.box(gravel, Vector3(40, 0.04, 26), Vector3(0, 0.02, 24))
	for side in [-1.0, 1.0]:
		_add_lane(road, 2.0, 17.0, side > 0)
	# Fields along both sides of the road.
	var crops := [Color(0.85, 0.72, 0.3), Color(0.35, 0.55, 0.2), Color(0.4, 0.28, 0.16), Color(0.55, 0.65, 0.25), Color(0.75, 0.6, 0.25)]
	for f in 26:
		var t := float(f) / 26.0
		var i := int(t * road.size())
		var p: Vector3 = road[i]
		var nxt: Vector3 = road[(i + 1) % road.size()]
		var dir := (nxt - p).normalized()
		var side := 1.0 if f % 2 == 0 else -1.0
		var out := dir.cross(Vector3.UP) * side
		var centre := p + out * 55.0
		if absf(centre.x) < 30.0 and centre.z > -60.0:
			continue
		if absf(centre.x) < 40.0:
			continue
		var yaw := atan2(dir.x, dir.z)
		var colour: Color = crops[_rng.randi() % crops.size()]
		var field := _m(colour, 1.0)
		var row := _m(colour.darkened(0.25), 1.0)
		batch.box(field, Vector3(70, 0.06, 70), centre + Vector3(0, 0.03, 0), yaw)
		for k in 12:
			var across := dir.cross(Vector3.UP) * (-30.0 + k * 5.5)
			batch.box(row, Vector3(0.9, 0.35, 66), centre + across + Vector3(0, 0.15, 0), yaw)
		# A fence along the road edge.
		var fence := _m(Color(0.5, 0.36, 0.22), 0.9)
		var edge := p + out * 16.0
		for k in 15:
			var post := edge + dir * (-35.0 + k * 5.0)
			batch.box(fence, Vector3(0.15, 1.1, 0.15), post + Vector3(0, 0.55, 0))
		batch.box(fence, Vector3(0.08, 0.12, 70), edge + Vector3(0, 0.8, 0), yaw)
		batch.box(fence, Vector3(0.08, 0.12, 70), edge + Vector3(0, 0.45, 0), yaw)
	# Farmyard: barn, house, silos, hay bales, a tractor shed.
	var red := _m(Color(0.6, 0.12, 0.1), 0.8)
	var roof := _m(Color(0.3, 0.3, 0.32), 0.7)
	var cream := _m(Color(0.9, 0.86, 0.75), 0.8)
	_barn(Vector3(-22, 0, 32), red, roof, cream)
	_barn(Vector3(140, 0, -80), red, roof, cream)
	_barn(Vector3(-230, 0, -250), red, roof, cream)
	LevelBuilder.block(root, Vector3(10, 6, 9), Vector3(26, 3, 36), cream)
	LevelBuilder.block(root, Vector3(11, 0.4, 10), Vector3(26, 6.2, 36), roof)
	for k in 2:
		var silo := LevelBuilder.cylinder(root, 3.0, 16.0, Vector3(-40 - k * 7.0, 8, 22), _m(Color(0.75, 0.76, 0.78), 0.4))
		silo.name = "Silo"
		LevelBuilder.cylinder(root, 3.1, 0.6, Vector3(-40 - k * 7.0, 16.3, 22), roof, false)
	var hay := _m(Color(0.85, 0.72, 0.35), 1.0)
	for k in 10:
		var bale := RigidBody3D.new()
		bale.mass = 250.0
		bale.collision_layer = 4
		bale.collision_mask = 1 | 4
		var shape := CylinderShape3D.new()
		shape.radius = 0.8
		shape.height = 1.2
		var collision := CollisionShape3D.new()
		collision.shape = shape
		bale.add_child(collision)
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.8
		mesh.bottom_radius = 0.8
		mesh.height = 1.2
		var visual := MeshInstance3D.new()
		visual.mesh = mesh
		visual.material_override = hay
		bale.add_child(visual)
		bale.position = Vector3(-30 + (k % 5) * 1.9, 0.8 + (k / 5) * 1.6, 8)
		bale.rotation_degrees.z = 90.0
		root.add_child(bale)
	# Cows in a pasture.
	var cow_white := _m(Color(0.95, 0.95, 0.93), 0.9)
	var cow_black := _m(Color(0.08, 0.08, 0.08), 0.9)
	for k in 7:
		var cow := Vector3(-90 + _rng.randf_range(-25, 25), 0, -70 + _rng.randf_range(-20, 20))
		var yaw := _rng.randf() * TAU
		LevelBuilder.block(root, Vector3(0.9, 0.9, 2.0), cow + Vector3(0, 1.1, 0), cow_white, rad_to_deg(yaw))
		var fwd := Vector3(sin(yaw), 0, cos(yaw))
		batch.box(cow_black, Vector3(0.5, 0.5, 0.6), cow + Vector3(0, 1.5, 0) + fwd * 1.2, yaw)
		batch.box(cow_black, Vector3(0.92, 0.5, 0.8), cow + Vector3(0, 1.2, 0) - fwd * 0.3, yaw)
		for lx in [-0.3, 0.3]:
			for lz in [-0.7, 0.7]:
				batch.box(cow_white, Vector3(0.15, 0.7, 0.15), cow + Vector3(0, 0.35, 0) + fwd * lz + fwd.cross(Vector3.UP) * lx, yaw)
	# Trees scattered beyond the fields, and windbreak rows.
	for k in 160:
		var p := Vector2(_rng.randf_range(-650, 650), _rng.randf_range(-820, 160))
		var d := absf(_rounded_rect_sdf(p - Vector2(loop_centre.x, loop_centre.z), hx, hz, r))
		if d < 100.0 or absf(p.x) < 15.0 or Vector2(p.x, p.y - 30.0).length() < 70.0:
			continue
		_tree(batch, Vector3(p.x, _height(p) - 0.3, p.y), _rng.randf_range(0.9, 1.6), d < 140.0)
	var sign_label := LevelBuilder.label(root, "FARMLANDS\nCountry road loop, dirt road across the middle.", Vector3(-12, 3.2, 14), 0.006, true, 48)
	sign_label.modulate = Color(1.0, 0.9, 0.5)
	batch.commit(root)


var _height_fn := Callable()
var _noise: FastNoiseLite


func _height(p: Vector2) -> float:
	if not _height_fn.is_valid():
		return 0.0
	var d: float = _height_fn.call(p)
	var mask := smoothstep(100.0, 230.0, d)
	var h := (_noise.get_noise_2d(p.x, p.y) * 0.5 + 0.5) * 38.0 * mask
	h += smoothstep(560.0, 700.0, absf(p.x)) * 70.0 + smoothstep(760.0, 860.0, -p.y) * 70.0 + smoothstep(120.0, 200.0, p.y) * 60.0
	return h


## Rolling hills that stay flat near the roads (`distance` gives how far a point is from them).
func _terrain(distance: Callable) -> void:
	_height_fn = distance
	_noise = FastNoiseLite.new()
	_noise.seed = 77
	_noise.frequency = 0.004
	var step := 10.0
	var x_min := -720.0
	var z_min := -880.0
	var nx := 145
	var nz := 111
	var heights := PackedFloat32Array()
	heights.resize(nx * nz)
	for j in nz:
		for i in nx:
			heights[j * nx + i] = _height(Vector2(x_min + i * step, z_min + j * step))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	var grass_low := Color(0.3, 0.5, 0.2)
	var grass_high := Color(0.45, 0.55, 0.3)
	for j in nz - 1:
		for i in nx - 1:
			var a := Vector3(x_min + i * step, heights[j * nx + i], z_min + j * step)
			var b := Vector3(a.x + step, heights[j * nx + i + 1], a.z)
			var c := Vector3(a.x, heights[(j + 1) * nx + i], a.z + step)
			var d := Vector3(a.x + step, heights[(j + 1) * nx + i + 1], a.z + step)
			for tri: Array in [[a, b, d], [a, d, c]]:
				var p0: Vector3 = tri[0]
				var p1: Vector3 = tri[1]
				var p2: Vector3 = tri[2]
				var n := (p2 - p0).cross(p1 - p0).normalized()
				if n.y < 0.0:
					n = -n
				var shade := grass_low.lerp(grass_high, clampf((p0.y + p1.y + p2.y) / 90.0, 0.0, 1.0))
				shade = shade.darkened(_rng.randf_range(0.0, 0.06))
				CarBuilder._tri_colored(st, p0, p1, p2, n, shade)
				faces.append(p0)
				faces.append(p1)
				faces.append(p2)
	var mesh_node := MeshInstance3D.new()
	mesh_node.mesh = st.commit()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.95
	mesh_node.material_override = material
	var body := StaticBody3D.new()
	body.name = "Terrain"
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	body.add_child(mesh_node)
	root.add_child(body)


func _barn(pos: Vector3, red: Material, roof: Material, trim: Material) -> void:
	LevelBuilder.block(root, Vector3(14, 7, 20), pos + Vector3(0, 3.5, 0), red)
	var roof_l := LevelBuilder.block(root, Vector3(8.6, 0.4, 21), pos + Vector3(-3.6, 9.0, 0), roof)
	roof_l.rotation_degrees.z = 38.0
	var roof_r := LevelBuilder.block(root, Vector3(8.6, 0.4, 21), pos + Vector3(3.6, 9.0, 0), roof)
	roof_r.rotation_degrees.z = -38.0
	LevelBuilder.visual_box(root, Vector3(10.5, 5.2, 19.8), pos + Vector3(0, 8.0, 0), red).scale = Vector3(0.6, 0.55, 1.0)
	LevelBuilder.visual_box(root, Vector3(5, 5, 0.1), pos + Vector3(0, 2.5, -10.05), trim)
	LevelBuilder.visual_box(root, Vector3(4.6, 4.6, 0.12), pos + Vector3(0, 2.5, -10.06), red)


func _tree(batch: Batch, pos: Vector3, size: float, solid: bool) -> void:
	var trunk := _m(Color(0.35, 0.24, 0.15), 0.9)
	var leaves := _m(Color(0.18, 0.38, 0.15), 0.9)
	batch.box(trunk, Vector3(0.5, 4.0, 0.5) * size, pos + Vector3(0, 2.0 * size, 0))
	batch.box(leaves, Vector3(3.6, 3.2, 3.6) * size, pos + Vector3(0, 5.2 * size, 0), 0.4)
	batch.box(leaves, Vector3(2.6, 2.2, 2.6) * size, pos + Vector3(0, 7.2 * size, 0), 1.1)
	if solid:
		var body := StaticBody3D.new()
		body.position = pos + Vector3(0, 2.0 * size, 0)
		var shape := CylinderShape3D.new()
		shape.radius = 0.3 * size
		shape.height = 4.0 * size
		var collision := CollisionShape3D.new()
		collision.shape = shape
		body.add_child(collision)
		root.add_child(body)


# --- Highway ---

func _build_highway() -> void:
	traffic_count = 36
	base = Transform3D.IDENTITY
	for side in [-1.0, 1.0]:
		for lane: Array in [[3.35, 33.0], [7.05, 28.0], [10.75, 23.5]]:
			_add_highway_lane(side * lane[0], 1.0 if side < 0 else -1.0, lane[1])
	_stream_highway(root.global_position)

	var asphalt := _m(Color(0.17, 0.17, 0.18), 0.9)
	var white := _m(Color(0.92, 0.92, 0.9), 0.6)
	var concrete := _m(Color(0.62, 0.62, 0.6), 0.9)
	LevelBuilder.block(root, Vector3(110, 0.12, 40), Vector3(0, -0.03, 2), asphalt)
	for n in 12:
		LevelBuilder.visual_box(root, Vector3(0.12, 0.02, 5.5), Vector3(-30 + n * 3.0, 0.06, 14), white)
	LevelBuilder.block(root, Vector3(16, 4, 8), Vector3(-30, 2, 18), concrete)
	LevelBuilder.label(root, "REST AREA", Vector3(-30, 4.8, 13.9), 0.012, false, 64)
	var sign_label := LevelBuilder.label(root, "ENDLESS HIGHWAY\nDeliveries, traffic and open road.", Vector3(-12, 3.2, -6), 0.006, true, 48)
	sign_label.modulate = Color(1.0, 0.9, 0.5)


func _add_highway_lane(x: float, direction: float, speed: float) -> void:
	lanes.append({"x": x, "direction": direction, "speed": speed, "points": [], "limits": []})


func _stream_highway(focus_position: Vector3) -> void:
	if root == null:
		return
	var local_z := root.to_local(focus_position).z
	var centre_index := int(floor(-local_z / HIGHWAY_CHUNK_LENGTH))
	for index in range(centre_index - 10, centre_index + 11):
		if _highway_chunks.has(index):
			continue
		var chunk := Node3D.new()
		chunk.name = "Highway_%d" % index
		chunk.position.z = -index * HIGHWAY_CHUNK_LENGTH
		root.add_child(chunk)
		_build_highway_chunk(chunk, index)
		_highway_chunks[index] = chunk
	for index: int in _highway_chunks.keys():
		if absf(float(index - centre_index)) > 10.0:
			(_highway_chunks[index] as Node3D).queue_free()
			_highway_chunks.erase(index)


func _build_highway_chunk(chunk: Node3D, index: int) -> void:
	var grass := _m(Color(0.32, 0.48, 0.22), 0.95)
	var asphalt := _m(Color(0.17, 0.17, 0.18), 0.9)
	var white := _m(Color(0.92, 0.92, 0.9), 0.6)
	var yellow := _m(Color(0.95, 0.75, 0.1), 0.6)
	var concrete := _m(Color(0.62, 0.62, 0.6), 0.9)
	var steel := _m(Color(0.7, 0.72, 0.75), 0.35)
	var local_centre := Vector3(0, 0, -HIGHWAY_CHUNK_LENGTH * 0.5)
	LevelBuilder.block(chunk, Vector3(420, 1, HIGHWAY_CHUNK_LENGTH), local_centre + Vector3(0, -0.5, 0), grass)
	LevelBuilder.block(chunk, Vector3(31, 0.08, HIGHWAY_CHUNK_LENGTH), local_centre + Vector3(0, 0.0, 0), asphalt)
	LevelBuilder.block(chunk, Vector3(0.8, 0.95, HIGHWAY_CHUNK_LENGTH), local_centre + Vector3(0, 0.47, 0), concrete)
	for side in [-1.0, 1.0]:
		LevelBuilder.block(chunk, Vector3(0.38, 0.85, HIGHWAY_CHUNK_LENGTH), local_centre + Vector3(side * 15.2, 0.42, 0), steel)

	var batch := Batch.new()
	for side in [-1.0, 1.0]:
		for offset in [1.6, 12.75]:
			batch.box(yellow if offset == 1.6 else white, Vector3(0.1, 0.02, HIGHWAY_CHUNK_LENGTH), local_centre + Vector3(side * offset, 0.055, 0))
		for offset in [5.2, 8.9]:
			for dash in 20:
				if dash % 2 == 1:
					continue
				batch.box(white, Vector3(0.12, 0.02, 5.0), local_centre + Vector3(side * offset, 0.055, -dash * 10.0 - 2.5))
	for lamp in 4:
		var z := -20.0 - lamp * 50.0
		batch.box(steel, Vector3(0.18, 9.0, 0.18), Vector3(0, 4.5, z))
		batch.box(steel, Vector3(6.0, 0.18, 0.18), Vector3(3.0, 8.9, z))
		batch.box(white, Vector3(0.8, 0.14, 0.32), Vector3(5.5, 8.75, z))
	var chunk_rng := RandomNumberGenerator.new()
	chunk_rng.seed = hash(index) + 2026
	for _tree_index in 5:
		var side := -1.0 if chunk_rng.randf() < 0.5 else 1.0
		var tree_pos := Vector3(side * chunk_rng.randf_range(42.0, 100.0), 0, -chunk_rng.randf_range(12.0, HIGHWAY_CHUNK_LENGTH - 12.0))
		_tree(batch, tree_pos, chunk_rng.randf_range(0.8, 1.5), false)
	batch.commit(chunk)


## A strip lying on the ground along a path, `half` wide each side.
func _ribbon(batch: Batch, path: Array, half: float, y: float, material: Material, closed: bool) -> void:
	var left := _offset_path(path, -half, closed)
	var right := _offset_path(path, half, closed)
	var n := path.size()
	for i in (n if closed else n - 1):
		var j := (i + 1) % n
		var lift := Vector3(0, y, 0)
		batch.quad(material, (left[i] as Vector3) + lift, (right[i] as Vector3) + lift, (right[j] as Vector3) + lift, (left[j] as Vector3) + lift, Vector3.UP)


## Dashed line `offset` to the side of a closed path (every other `every` segments).
func _dashes(batch: Batch, path: Array, offset: float, width: float, material: Material, every: int) -> void:
	var line := _offset_path(path, offset, true)
	var l := _offset_path(line, -width * 0.5, true)
	var rr := _offset_path(line, width * 0.5, true)
	var n := path.size()
	for i in n:
		if (i / every) % 2 == 1:
			continue
		var j := (i + 1) % n
		var lift := Vector3(0, 0.036, 0)
		batch.quad(material, (l[i] as Vector3) + lift, (rr[i] as Vector3) + lift, (rr[j] as Vector3) + lift, (l[j] as Vector3) + lift, Vector3.UP)


## A barrier along a closed path, from y0 up to y1 (solid from the ground to `solid_top`).
func _wall(batch: Batch, path: Array, y0: float, y1: float, solid_top: float, material: Material, thickness: float, skip: Callable) -> void:
	var body := StaticBody3D.new()
	body.name = "Barrier"
	var n := path.size()
	var a_side := _offset_path(path, -thickness, true)
	var b_side := _offset_path(path, thickness, true)
	for i in n:
		var j := (i + 1) % n
		var p: Vector3 = path[i]
		var q: Vector3 = path[j]
		if skip.is_valid() and (skip.call(p) or skip.call(q)):
			continue
		for side: Array in [a_side, b_side]:
			var s0: Vector3 = side[i]
			var s1: Vector3 = side[j]
			var normal := (s0 - p).normalized()
			batch.quad(material, s0 + Vector3(0, y0, 0), s1 + Vector3(0, y0, 0), s1 + Vector3(0, maxf(y1, solid_top), 0), s0 + Vector3(0, maxf(y1, solid_top), 0), normal)
		batch.quad(material, (a_side[i] as Vector3) + Vector3(0, solid_top, 0), (b_side[i] as Vector3) + Vector3(0, solid_top, 0), (b_side[j] as Vector3) + Vector3(0, solid_top, 0), (a_side[j] as Vector3) + Vector3(0, solid_top, 0), Vector3.UP)
		if y0 > 0.0:
			# Posts under a guardrail.
			if i % 2 == 0:
				batch.box(material, Vector3(0.12, y0 + 0.01, 0.12), p + Vector3(0, y0 * 0.5, 0))
		# Solid boxes (thick enough that a fast car can't punch through).
		var along := q - p
		var shape := BoxShape3D.new()
		shape.size = Vector3(maxf(thickness * 2.0, 0.5), solid_top + 0.3, along.length() + 0.2)
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.transform = Transform3D(Basis.looking_at(along.normalized(), Vector3.UP), (p + q) * 0.5 + Vector3(0, (solid_top + 0.3) * 0.5 - 0.3, 0))
		body.add_child(collision)
	root.add_child(body)


## Collects many boxes and quads into one mesh (one part per material) so a whole map is
## only a few draw calls.
class Batch:
	var tools := {}

	func _tool(material: Material) -> SurfaceTool:
		if not tools.has(material):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[material] = st
		return tools[material]

	func quad(material: Material, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3) -> void:
		var st := _tool(material)
		CarBuilder._tri(st, a, b, c, normal)
		CarBuilder._tri(st, a, c, d, normal)

	func box(material: Material, size: Vector3, pos: Vector3, yaw := 0.0) -> void:
		var basis := Basis(Vector3.UP, yaw)
		var h := size * 0.5
		var st := _tool(material)
		for axis in 3:
			for sgn in [-1.0, 1.0]:
				var n := Vector3.ZERO
				n[axis] = sgn
				var u := Vector3.ZERO
				var v := Vector3.ZERO
				u[(axis + 1) % 3] = 1.0
				v[(axis + 2) % 3] = 1.0
				var centre := n * h
				var du := u * h
				var dv := v * h
				var corners := [centre - du - dv, centre + du - dv, centre + du + dv, centre - du + dv]
				var world: Array = []
				for corner: Vector3 in corners:
					world.append(pos + basis * corner)
				var wn := basis * n
				CarBuilder._tri(st, world[0], world[1], world[2], wn)
				CarBuilder._tri(st, world[0], world[2], world[3], wn)

	func commit(parent: Node3D) -> MeshInstance3D:
		var mesh := ArrayMesh.new()
		for material: Material in tools:
			(tools[material] as SurfaceTool).commit(mesh)
			mesh.surface_set_material(mesh.get_surface_count() - 1, material)
		var node := MeshInstance3D.new()
		node.name = "Batched"
		node.mesh = mesh
		parent.add_child(node)
		return node
