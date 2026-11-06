class_name CarBuilder
extends RefCounted
## Builds car models in code: body, glass, doors, trunk / hood, wheels, lights and (for the car
## you drive) a full interior with seats, dashboard, gauges, steering wheel, gear lever,
## handbrake, pedals and buttons.
## Cars face -Z, +X is their right, y = 0 is the ground. Left-hand drive.

## Body shape and driving numbers for each car.
## Body: L / W = length / width, wb = wheelbase, axle = how far both axles are shifted back,
## r = wheel radius, yb = body bottom, belt = bottom of the windows, roof = roof height,
## ws = windshield base (z), rf / rr = roof front / rear (z), rg = rear glass base (z).
const TYPES := {
	"sedan": {
		"name": "SEDAN", "L": 4.8, "W": 1.84, "wb": 2.8, "axle": 0.0, "r": 0.33, "track": 1.58,
		"yb": 0.2, "floor": 0.32, "sill": 0.45, "belt": 0.98, "roof": 1.43, "nose": 0.8, "tail": 0.96,
		"ws": -1.0, "rf": -0.25, "rr": 0.7, "rg": 1.3, "front": "hood", "rear": "trunk", "door_kind": "hinge",
		"doors": [[-1, -1.0, 0.3, "Driver door"], [1, -1.0, 0.3, "Passenger door"], [-1, 0.3, 1.1, "Rear door"], [1, 0.3, 1.1, "Rear door"]],
		"eye": Vector3(-0.4, 1.12, 0.1), "rear_seat": true, "color": Color(0.55, 0.06, 0.08),
		"mass": 1450.0, "engine": "inline4", "torque": 260.0, "peak": 4500.0, "idle": 800.0, "redline": 6600.0,
		"gears": [3.6, 2.15, 1.45, 1.08, 0.86, 0.72], "final": 3.9, "reverse": 3.4, "drive": "fwd",
		"steer": 0.6, "rest": 0.18, "travel": 0.2, "stiff": 38.0, "slip": 1.15, "brake": 9.5, "drag": 0.7, "downforce": 0.0, "com": 0.45,
	},
	"truck": {
		"name": "PICKUP TRUCK", "L": 5.9, "W": 2.0, "wb": 3.6, "axle": 0.05, "r": 0.42, "track": 1.72,
		"yb": 0.38, "floor": 0.55, "sill": 0.72, "belt": 1.32, "roof": 1.92, "nose": 1.25, "tail": 1.34,
		"ws": -1.15, "rf": -0.6, "rr": 1.08, "rg": 1.08, "front": "hood", "rear": "bed", "door_kind": "hinge",
		"doors": [[-1, -1.15, 0.05, "Driver door"], [1, -1.15, 0.05, "Passenger door"], [-1, 0.05, 1.05, "Rear door"], [1, 0.05, 1.05, "Rear door"]],
		"eye": Vector3(-0.42, 1.68, -0.12), "rear_seat": true, "color": Color(0.12, 0.22, 0.4),
		"mass": 2300.0, "engine": "v8", "torque": 540.0, "peak": 3800.0, "idle": 700.0, "redline": 5800.0,
		"gears": [4.0, 2.4, 1.55, 1.15, 0.9, 0.75], "final": 3.42, "reverse": 3.6, "drive": "rwd",
		"steer": 0.6, "rest": 0.25, "travel": 0.28, "stiff": 30.0, "slip": 1.0, "brake": 8.5, "drag": 1.3, "downforce": 0.0, "com": 0.6,
	},
	"van": {
		"name": "VAN", "L": 5.3, "W": 2.0, "wb": 3.3, "axle": -0.2, "r": 0.36, "track": 1.72,
		"yb": 0.3, "floor": 0.5, "sill": 0.62, "belt": 1.22, "roof": 2.3, "nose": 1.0, "tail": 2.25,
		"ws": -1.75, "rf": -1.0, "rr": 2.62, "rg": 2.62, "front": "hood", "rear": "cargo", "door_kind": "hinge",
		"doors": [[-1, -1.75, -0.7, "Driver door"], [1, -1.75, -0.7, "Passenger door"], [1, -0.62, 0.5, "Sliding door"]],
		"solid_sides": true, "eye": Vector3(-0.45, 1.72, -0.8), "rear_seat": false, "color": Color(0.92, 0.92, 0.9),
		"mass": 2100.0, "engine": "diesel", "torque": 420.0, "peak": 2200.0, "idle": 750.0, "redline": 4600.0,
		"gears": [4.4, 2.6, 1.65, 1.2, 0.92, 0.74], "final": 3.6, "reverse": 3.8, "drive": "rwd",
		"steer": 0.62, "rest": 0.22, "travel": 0.25, "stiff": 32.0, "slip": 0.95, "brake": 8.0, "drag": 1.3, "downforce": 0.0, "com": 0.62,
	},
	"supercar": {
		"name": "SUPERCAR", "L": 4.5, "W": 1.98, "wb": 2.65, "axle": 0.0, "r": 0.34, "track": 1.68,
		"yb": 0.11, "floor": 0.19, "sill": 0.36, "belt": 0.76, "roof": 1.12, "nose": 0.5, "tail": 0.86,
		"ws": -0.95, "rf": -0.15, "rr": 0.4, "rg": 2.1, "front": "frunk", "rear": "engine", "door_kind": "scissor",
		"doors": [[-1, -0.95, 0.42, "Driver door"], [1, -0.95, 0.42, "Passenger door"]],
		"eye": Vector3(-0.4, 0.97, 0.12), "rear_seat": false, "color": Color(0.95, 0.55, 0.02),
		"mass": 1500.0, "engine": "v10", "torque": 700.0, "peak": 6500.0, "idle": 1000.0, "redline": 8700.0,
		"gears": [3.13, 2.2, 1.65, 1.3, 1.06, 0.87], "final": 3.7, "reverse": 3.0, "drive": "awd",
		"steer": 0.55, "rest": 0.12, "travel": 0.14, "stiff": 70.0, "slip": 1.4, "brake": 12.0, "drag": 0.6, "downforce": 0.3, "com": 0.3,
	},
}

const TRAFFIC_COLORS := [Color(0.85, 0.85, 0.86), Color(0.08, 0.08, 0.09), Color(0.5, 0.52, 0.55), Color(0.6, 0.08, 0.08),
	Color(0.1, 0.2, 0.5), Color(0.15, 0.35, 0.2), Color(0.9, 0.75, 0.2), Color(0.35, 0.22, 0.12), Color(0.95, 0.95, 0.95)]

static var _materials := {}


static func spec(type: String) -> Dictionary:
	return TYPES.get(type, TYPES["sedan"])


## Builds the whole look of a car. Returns a dictionary of the parts the car script drives:
## "model", "openings" (name -> CarOpening), "wheels" (spinning visuals for traffic cars),
## "lights" (materials), and with `detail` the interior parts.
static func build(type: String, color: Color, detail: bool) -> Dictionary:
	var s := spec(type)
	var parts := {"type": type, "spec": s, "openings": {}, "door_list": [], "lights": {}}
	var model := Node3D.new()
	model.name = "Model"
	parts.model = model
	var paint := LevelBuilder.color_material(color, 0.25)
	paint.metallic = 0.4
	paint.metallic_specular = 0.7
	var trim := _mat("trim", Color(0.06, 0.06, 0.07), 0.6)
	var glass := _mat("glass", Color(0.35, 0.45, 0.5, 0.35), 0.05)
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass.metallic_specular = 1.0
	var inner := _mat("inner", Color(0.13, 0.13, 0.14), 0.8)
	var L: float = s.L
	var W: float = s.W
	var hw := W * 0.5
	var zf := -L * 0.5
	var zr := L * 0.5
	var yb: float = s.yb
	var floor_y: float = s.floor
	var sill: float = s.sill
	var belt: float = s.belt
	var roof: float = s.roof

	# Floor pan / chassis.
	_box(model, Vector3(W - 0.06, floor_y - yb, L - 0.3), Vector3(0, (yb + floor_y) * 0.5, 0), paint)
	_box(model, Vector3(W - 0.3, 0.06, L - 0.6), Vector3(0, yb - 0.02, 0), trim)

	# Front section (engine bay) as a solid wedge, with a lid on top.
	var ws: float = s.ws
	var nose: float = s.nose
	var front_poly := PackedVector2Array([Vector2(zf + 0.05, yb), Vector2(zf, nose - 0.05), Vector2(zf + 0.12, nose), Vector2(ws, belt - 0.04), Vector2(ws, yb)])
	_prism(model, front_poly, -hw, hw, paint)
	_box(model, Vector3(W - 0.5, 0.08, 0.12), Vector3(0, nose - 0.3, zf - 0.01), trim)
	if detail:
		# Engine (or front trunk tub) you see when the lid is open.
		if s.front == "hood":
			_box(model, Vector3(W * 0.45, 0.08, absf(ws - zf) * 0.45), Vector3(0, lerpf(nose, belt, 0.5) - 0.01, (zf + ws) * 0.5), _mat("engine", Color(0.2, 0.2, 0.22), 0.4))
			_box(model, Vector3(0.12, 0.05, 0.12), Vector3(W * 0.2, lerpf(nose, belt, 0.5) + 0.02, (zf + ws) * 0.5 + 0.1), _mat("cap", Color(0.9, 0.75, 0.1), 0.5))
		else:
			_box(model, Vector3(W * 0.6, 0.01, absf(ws - zf) * 0.55), Vector3(0, lerpf(nose, belt, 0.5) + 0.005, (zf + ws) * 0.5 + 0.1), inner)
	var front_lid := _opening(model, "Hood" if s.front == "hood" else "Front trunk", Vector3(0, belt - 0.02, ws), Vector3.RIGHT, deg_to_rad(65.0 if s.front == "hood" else 75.0))
	_slab(front_lid, Vector3(0, 0.03, 0), Vector3(0, nose + 0.02 - (belt - 0.02), zf + 0.12 - ws), W - 0.08, 0.04, paint)
	front_lid.handle_point = Vector3(0, nose - belt, zf + 0.15 - ws)
	parts.openings["front"] = front_lid

	# Bumpers, grille, lights, plates.
	_box(model, Vector3(W + 0.02, 0.2, 0.14), Vector3(0, yb + 0.12, zf + 0.04), trim)
	_box(model, Vector3(W + 0.02, 0.2, 0.14), Vector3(0, yb + 0.12, zr - 0.04), trim)
	var head := _mat("head_" + str(detail), Color(0.95, 0.95, 0.9), 0.1)
	head.emission_enabled = true
	head.emission = Color(1, 0.97, 0.85)
	var tail_mat := _light_mat(Color(0.7, 0.03, 0.03))
	var indicator_left := _light_mat(Color(1.0, 0.5, 0.0))
	var indicator_right := _light_mat(Color(1.0, 0.5, 0.0))
	var reverse := _light_mat(Color(0.9, 0.9, 0.9))
	if not detail:
		head = _mat("head_traffic", Color(0.95, 0.95, 0.9), 0.1)
		head.emission_enabled = true
		head.emission = Color(1, 0.97, 0.85)
		head.emission_energy_multiplier = 0.6
		tail_mat.emission_energy_multiplier = 0.6
	parts.lights = {"head": head, "tail": tail_mat, "left": indicator_left, "right": indicator_right, "reverse": reverse}
	var tail_y: float = s.tail
	for side in [-1.0, 1.0]:
		_box(model, Vector3(0.36, 0.1, 0.04), Vector3(side * (hw - 0.26), nose - 0.14, zf - 0.005), head)
		_box(model, Vector3(0.1, 0.06, 0.04), Vector3(side * (hw - 0.05), nose - 0.14, zf + 0.02), indicator_left if side < 0 else indicator_right)
		_box(model, Vector3(0.38, 0.1, 0.04), Vector3(side * (hw - 0.24), tail_y - 0.14, zr + 0.005), tail_mat)
		_box(model, Vector3(0.1, 0.1, 0.04), Vector3(side * (hw - 0.49), tail_y - 0.14, zr + 0.005), indicator_left if side < 0 else indicator_right)
		_box(model, Vector3(0.12, 0.06, 0.04), Vector3(side * 0.18, yb + 0.3, zr + 0.01), reverse)
	_box(model, Vector3(W * 0.42, 0.14, 0.03), Vector3(0, nose - 0.18, zf - 0.01), _mat("grille", Color(0.03, 0.03, 0.03), 0.4))
	if detail:
		var plate := _mat("plate", Color(0.95, 0.95, 0.9), 0.5)
		for end in [-1.0, 1.0]:
			var z := (zf - 0.035) if end < 0 else (zr + 0.035)
			_box(model, Vector3(0.52, 0.12, 0.01), Vector3(0, yb + 0.3 if end < 0 else yb + 0.45, z), plate)
			var text := Label3D.new()
			text.text = "VR 2026"
			text.pixel_size = 0.0018
			text.font_size = 40
			text.modulate = Color(0.1, 0.1, 0.3)
			text.outline_size = 0
			text.position = Vector3(0, yb + 0.3 if end < 0 else yb + 0.45, z + end * 0.006)
			if end < 0:
				text.rotation_degrees.y = 180.0
			model.add_child(text)

	# Rear section.
	var rr: float = s.rr
	var rg: float = s.rg
	match String(s.rear):
		"trunk":
			_rear_walls(model, rg, zr, yb, belt, tail_y, hw, paint, inner)
			var lid := _opening(model, "Trunk", Vector3(0, belt, rg), Vector3.LEFT, deg_to_rad(80.0))
			_slab(lid, Vector3(0, 0.02, 0), Vector3(0, tail_y - belt + 0.02, zr - rg), W - 0.06, 0.04, paint)
			lid.handle_point = Vector3(0, tail_y - belt, zr - rg)
			parts.openings["rear"] = lid
		"engine":
			_rear_walls(model, rr, zr, yb, belt, tail_y, hw, paint, inner)
			if detail:
				_box(model, Vector3(W * 0.5, 0.35, 1.0), Vector3(0, floor_y + 0.25, (rr + zr) * 0.5), _mat("engine", Color(0.2, 0.2, 0.22), 0.4))
				for k in 5:
					_box(model, Vector3(0.08, 0.06, 0.8), Vector3(-0.2 + k * 0.1, floor_y + 0.45, (rr + zr) * 0.5), _mat("red_cover", Color(0.7, 0.05, 0.05), 0.3))
			var cover := _opening(model, "Engine cover", Vector3(0, roof - 0.02, rr), Vector3.LEFT, deg_to_rad(55.0))
			_slab(cover, Vector3(0, 0, 0.02), Vector3(0, tail_y - roof + 0.02, zr - rr - 0.02), W - 0.1, 0.03, glass)
			_slab(cover, Vector3(-hw + 0.1, 0, 0.02), Vector3(-hw + 0.1, tail_y - roof + 0.02, zr - rr - 0.02), 0.16, 0.035, paint)
			_slab(cover, Vector3(hw - 0.1, 0, 0.02), Vector3(hw - 0.1, tail_y - roof + 0.02, zr - rr - 0.02), 0.16, 0.035, paint)
			cover.handle_point = Vector3(0, tail_y - roof, zr - rr)
			parts.openings["rear"] = cover
		"bed":
			# Cab back wall, bed walls, tailgate.
			_box(model, Vector3(W - 0.04, roof - floor_y, 0.08), Vector3(0, (roof + floor_y) * 0.5, rr + 0.04), paint)
			_box(model, Vector3(W * 0.6, 0.3, 0.02), Vector3(0, roof - 0.3, rr - 0.005), glass)
			var bed_floor := floor_y + 0.32
			_box(model, Vector3(W - 0.1, 0.04, zr - rr - 0.2), Vector3(0, bed_floor, (rr + zr) * 0.5 - 0.02), inner)
			_box(model, Vector3(W - 0.04, bed_floor - yb, zr - rr - 0.12), Vector3(0, (bed_floor + yb) * 0.5, (rr + zr) * 0.5), paint)
			for side in [-1.0, 1.0]:
				_box(model, Vector3(0.06, belt - bed_floor, zr - rr - 0.12), Vector3(side * (hw - 0.03), (belt + bed_floor) * 0.5, (rr + zr) * 0.5 - 0.02), paint)
			var gate := _opening(model, "Tailgate", Vector3(0, bed_floor, zr - 0.04), Vector3.RIGHT, deg_to_rad(90.0))
			_box(gate, Vector3(W - 0.08, belt - bed_floor, 0.06), Vector3(0, (belt - bed_floor) * 0.5, 0), paint)
			gate.handle_point = Vector3(0, belt - bed_floor - 0.05, 0.04)
			parts.openings["rear"] = gate
		"cargo":
			# Two rear doors, hinged at the corners.
			var height := roof - sill
			for side in [-1.0, 1.0]:
				var door := _opening(model, "Rear doors", Vector3(side * (hw - 0.02), sill, zr - 0.03), Vector3.DOWN if side < 0 else Vector3.UP, deg_to_rad(100.0))
				var width := hw - 0.03
				_box(door, Vector3(width, height - 0.05, 0.05), Vector3(-side * width * 0.5, height * 0.5, 0), paint)
				_box(door, Vector3(width - 0.2, 0.45, 0.02), Vector3(-side * width * 0.5, height - 0.45, 0.02), glass)
				door.handle_point = Vector3(-side * (width - 0.12), height * 0.45, 0.05)
				parts.openings["rear_" + ("l" if side < 0 else "r")] = door
			_box(model, Vector3(W - 0.04, sill - yb, 0.1), Vector3(0, (sill + yb) * 0.5, zr - 0.06), paint)

	# Greenhouse: windshield, roof, pillars, rear glass.
	var rf: float = s.rf
	_slab(model, Vector3(0, belt, ws), Vector3(0, roof, rf), W - 0.16, 0.02, glass)
	_box(model, Vector3(W - 0.08, 0.06, rr - rf), Vector3(0, roof - 0.03, (rf + rr) * 0.5), paint)
	if detail:
		_box(model, Vector3(W - 0.2, 0.02, rr - rf - 0.1), Vector3(0, roof - 0.07, (rf + rr) * 0.5), _mat("headliner", Color(0.55, 0.53, 0.5), 0.9))
	for side in [-1.0, 1.0]:
		_slab(model, Vector3(side * (hw - 0.05), belt, ws), Vector3(side * (hw - 0.05), roof, rf), 0.08, 0.06, paint)
	if s.rear == "trunk":
		_slab(model, Vector3(0, roof, rr), Vector3(0, belt, rg), W - 0.16, 0.02, glass)
		for side in [-1.0, 1.0]:
			_slab(model, Vector3(side * (hw - 0.06), roof, rr), Vector3(side * (hw - 0.06), belt, rg), 0.12, 0.06, paint)
	elif s.rear == "cargo":
		_box(model, Vector3(W - 0.04, 0.12, 0.08), Vector3(0, roof - 0.06, zr - 0.04), paint)
	elif s.rear == "engine":
		_box(model, Vector3(W - 0.2, roof - belt, 0.04), Vector3(0, (roof + belt) * 0.5, rr + 0.02), glass)

	# Sides: doors where the list says, body panels (and fixed glass) elsewhere.
	var profile := PackedVector2Array([Vector2(ws, belt), Vector2(rf, roof), Vector2(rr, roof), Vector2(rg, belt)])
	var cabin_end := rg if s.rear == "trunk" else rr
	if s.rear == "cargo":
		cabin_end = zr - 0.06
	for side in [-1.0, 1.0]:
		var covered: Array = []
		for d: Array in s.doors:
			if float(d[0]) == side:
				covered.append([float(d[1]), float(d[2])])
		covered.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		# Fixed panels between and after the doors, inside the cabin length.
		var cursor := ws
		var gaps: Array = []
		for c: Array in covered:
			if c[0] > cursor + 0.01:
				gaps.append([cursor, c[0]])
			cursor = maxf(cursor, c[1])
		if cabin_end > cursor + 0.01:
			gaps.append([cursor, cabin_end])
		for g: Array in gaps:
			var z0: float = g[0]
			var z1: float = g[1]
			_box(model, Vector3(0.06, belt - yb, z1 - z0), Vector3(side * (hw - 0.03), (belt + yb) * 0.5, (z0 + z1) * 0.5), paint)
			if s.get("solid_sides", false):
				_box(model, Vector3(0.06, roof - belt, z1 - z0), Vector3(side * (hw - 0.03), (roof + belt) * 0.5, (z0 + z1) * 0.5), paint)
			else:
				var piece := _clip(profile, z0 + 0.02, z1 - 0.02)
				if piece.size() >= 3:
					_polygon(model, piece, side * (hw - 0.05), glass)
		# Pillars where doors meet the body.
		for c: Array in covered:
			for z: float in [c[0], c[1]]:
				if z > rf + 0.05 and z < rr - 0.05 and not s.get("solid_sides", false):
					_box(model, Vector3(0.07, roof - belt, 0.09), Vector3(side * (hw - 0.05), (roof + belt) * 0.5, z), paint)
		# Sills under the doors.
		_box(model, Vector3(0.1, sill - yb, cabin_end - ws), Vector3(side * (hw - 0.05), (sill + yb) * 0.5, (ws + cabin_end) * 0.5), paint)

	# Doors.
	for d: Array in s.doors:
		var door := _build_door(model, s, d, paint, glass, inner, trim, profile, detail)
		parts.door_list.append(door)
		parts.openings[String(d[3]).to_snake_case() + ("_l" if float(d[0]) < 0 else "_r") + str(parts.door_list.size())] = door
	parts["driver_door"] = parts.door_list[0]

	# Wheel arches (dark) and wheels for traffic cars.
	var r: float = s.r
	var axle_z: Array = [-float(s.wb) * 0.5 + float(s.axle), float(s.wb) * 0.5 + float(s.axle)]
	parts["axles"] = axle_z
	for z: float in axle_z:
		for side in [-1.0, 1.0]:
			_box(model, Vector3(0.05, 0.12, r * 2.5), Vector3(side * (hw + 0.005), r + 0.22 + (yb - 0.15), z), trim)
	parts["wheels"] = []
	if not detail:
		for z: float in axle_z:
			for side in [-1.0, 1.0]:
				var wheel := wheel_visual(r, 0.24, false)
				wheel.position = Vector3(side * float(s.track) * 0.5, r, z)
				model.add_child(wheel)
				parts.wheels.append(wheel)
	if detail:
		_build_interior(model, s, parts, inner, trim)
	return parts


## A tyre with a rim and spokes. The returned node spins around its X axis.
static func wheel_visual(r: float, width: float, spokes := true) -> Node3D:
	var root := Node3D.new()
	root.name = "WheelVisual"
	root.set_meta("wheel", true)
	var tyre := CylinderMesh.new()
	tyre.top_radius = r
	tyre.bottom_radius = r
	tyre.height = width
	tyre.radial_segments = 20
	tyre.rings = 1
	var tyre_node := MeshInstance3D.new()
	tyre_node.mesh = tyre
	tyre_node.material_override = _mat("tyre", Color(0.05, 0.05, 0.05), 0.9)
	tyre_node.rotation_degrees.z = 90.0
	root.add_child(tyre_node)
	var rim := CylinderMesh.new()
	rim.top_radius = r * 0.66
	rim.bottom_radius = r * 0.66
	rim.height = width + 0.012
	rim.radial_segments = 16
	rim.rings = 1
	var rim_node := MeshInstance3D.new()
	rim_node.mesh = rim
	var metal := _mat("rim", Color(0.7, 0.72, 0.75), 0.25)
	metal.metallic = 0.8
	rim_node.material_override = metal
	rim_node.rotation_degrees.z = 90.0
	root.add_child(rim_node)
	var dark := _mat("rim_dark", Color(0.15, 0.15, 0.16), 0.4)
	for k in (5 if spokes else 0):
		for face in [-1.0, 1.0]:
			var spoke := _box(root, Vector3(0.02, r * 1.2, 0.045), Vector3(face * (width * 0.5 + 0.008), 0, 0), dark)
			spoke.rotation.x = TAU * k / 5.0
	return root


## Merges the body of a traffic car into one mesh (one part per material), so a street full of
## cars stays cheap to draw. Wheels (named "WheelVisual") stay separate so they can spin.
static func merge_model(model: Node3D) -> void:
	var tools := {}
	var found: Array[MeshInstance3D] = []
	_collect_meshes(model, found)
	for node in found:
		var relative := Transform3D.IDENTITY
		var walker: Node = node
		while walker != model:
			relative = (walker as Node3D).transform * relative
			walker = walker.get_parent()
		var material := node.material_override
		if not tools.has(material):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[material] = st
		var tool: SurfaceTool = tools[material]
		for surface in node.mesh.get_surface_count():
			tool.append_from(node.mesh, surface, relative)
	var merged := ArrayMesh.new()
	for material: Material in tools:
		(tools[material] as SurfaceTool).commit(merged)
		merged.surface_set_material(merged.get_surface_count() - 1, material)
	for node in found:
		node.get_parent().remove_child(node)
		node.free()
	# Empty helper nodes (door hinges) are no longer needed either.
	for child in model.get_children():
		if not child.has_meta("wheel") and child.get_child_count() == 0 and not child is MeshInstance3D:
			child.free()
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = merged
	model.add_child(body)


static func _collect_meshes(node: Node, found: Array[MeshInstance3D]) -> void:
	for child in node.get_children():
		if child.has_meta("wheel"):
			continue
		if child is MeshInstance3D and (child as MeshInstance3D).mesh:
			found.append(child)
		_collect_meshes(child, found)


## Collision for a car you can drive: chassis, engine bay, roof, trunk / bed walls.
## Shapes are added straight to `body` (they must be its direct children).
static func add_collision(body: CollisionObject3D, type: String) -> void:
	var s := spec(type)
	var L: float = s.L
	var W: float = s.W
	var hw := W * 0.5
	var zf := -L * 0.5
	var zr := L * 0.5
	var yb: float = s.yb + 0.04
	_shape_box(body, Vector3(W - 0.04, float(s.floor) - yb, L - 0.1), Vector3(0, (yb + float(s.floor)) * 0.5, 0))
	var points := PackedVector3Array()
	for x in [-hw, hw]:
		for p: Vector2 in [Vector2(zf, yb), Vector2(zf, float(s.nose)), Vector2(float(s.ws), float(s.belt)), Vector2(float(s.ws), yb)]:
			points.append(Vector3(x, p.y, p.x))
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	var collision := CollisionShape3D.new()
	collision.shape = hull
	body.add_child(collision)
	_shape_box(body, Vector3(W - 0.1, 0.08, float(s.rr) - float(s.rf)), Vector3(0, float(s.roof) - 0.04, (float(s.rf) + float(s.rr)) * 0.5))
	var rear_start: float = s.rg if s.rear == "trunk" else s.rr
	var top: float = s.belt
	if s.rear == "cargo":
		top = s.roof
		rear_start = s.rf
	if s.rear == "engine":
		_shape_box(body, Vector3(W - 0.04, float(s.tail) - yb, zr - rear_start), Vector3(0, (float(s.tail) + yb) * 0.5, (rear_start + zr) * 0.5))
		return
	# Hollow back (trunk, bed, cargo area): side walls and the rear panel, so things ride inside.
	for side in [-1.0, 1.0]:
		_shape_box(body, Vector3(0.08, top - yb, zr - rear_start), Vector3(side * (hw - 0.04), (top + yb) * 0.5, (rear_start + zr) * 0.5))
	if s.rear == "bed":
		_shape_box(body, Vector3(W - 0.04, float(s.floor) + 0.34 - yb, zr - rear_start), Vector3(0, (float(s.floor) + 0.34 + yb) * 0.5, (rear_start + zr) * 0.5))
		_shape_box(body, Vector3(W - 0.04, float(s.roof) - float(s.floor), 0.1), Vector3(0, (float(s.roof) + float(s.floor)) * 0.5, float(s.rr) + 0.04))
	else:
		_shape_box(body, Vector3(W - 0.04, float(s.sill) - yb, 0.1), Vector3(0, (float(s.sill) + yb) * 0.5, zr - 0.06))
	if s.rear == "trunk":
		_shape_box(body, Vector3(W - 0.04, float(s.tail) - yb, 0.1), Vector3(0, (float(s.tail) + yb) * 0.5, zr - 0.06))


static func _shape_box(body: Node, size: Vector3, pos: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = pos
	body.add_child(collision)


# --- Doors ---

static func _build_door(model: Node3D, s: Dictionary, d: Array, paint: Material, glass: Material, inner: Material, trim: Material, profile: PackedVector2Array, detail: bool) -> CarOpening:
	var side: float = d[0]
	var z0: float = d[1]
	var z1: float = d[2]
	var hw := float(s.W) * 0.5
	var sill: float = s.sill
	var belt: float = s.belt
	var roof: float = s.roof
	var sliding := String(d[3]) == "Sliding door"
	var scissor: bool = s.door_kind == "scissor"
	var door: CarOpening
	var hinge := Vector3(side * hw, sill, z0)
	if sliding:
		door = _opening(model, String(d[3]), hinge, Vector3.UP, 0.0)
		door.kind = "slide"
		door.slide = Vector3(0, 0, z1 - z0 + 0.05)
		door.slide_out = Vector3(side * 0.09, 0, 0)
	elif scissor:
		door = _opening(model, String(d[3]), Vector3(side * hw, belt, z0), Vector3.LEFT, deg_to_rad(78.0))
		hinge = Vector3(side * hw, belt, z0)
	else:
		door = _opening(model, String(d[3]), hinge, Vector3.DOWN if side < 0 else Vector3.UP, deg_to_rad(68.0))
	var o := hinge
	var length := z1 - z0
	# Outer skin and inner trim.
	_box(door, Vector3(0.05, belt - sill, length - 0.01), Vector3(side * hw - side * 0.025, (belt + sill) * 0.5, (z0 + z1) * 0.5) - o, paint)
	if detail:
		_box(door, Vector3(0.025, belt - sill - 0.06, length - 0.08), Vector3(side * hw - side * 0.065, (belt + sill) * 0.5, (z0 + z1) * 0.5) - o, inner)
		_box(door, Vector3(0.08, 0.03, length * 0.55), Vector3(side * hw - side * 0.1, belt - 0.2, (z0 + z1) * 0.5) - o, trim)
	# Window glass (follows the windshield and rear-glass slope).
	if not s.get("solid_sides", false) or z1 < float(s.rf) + 0.3:
		var piece := _clip(profile, z0 + 0.03, z1 - 0.03)
		if piece.size() >= 3:
			var shifted := PackedVector2Array()
			for p in piece:
				shifted.append(Vector2(p.x - o.z, p.y - o.y))
			_polygon(door, shifted, side * (hw - 0.03) - o.x, glass)
			# Window frame along the top of the glass.
			for i in shifted.size():
				var a := shifted[i]
				var b := shifted[(i + 1) % shifted.size()]
				if a.y > belt - o.y + 0.05 or b.y > belt - o.y + 0.05:
					_slab(door, Vector3(side * (hw - 0.03) - o.x, a.y, a.x), Vector3(side * (hw - 0.03) - o.x, b.y, b.x), 0.035, 0.03, trim)
	# Exterior handle (visual) near the back edge, and the mirror on front doors.
	var chrome := _mat("chrome", Color(0.8, 0.8, 0.82), 0.15)
	chrome.metallic = 0.9
	var handle_pos := Vector3(side * (hw + 0.01), belt - 0.1, z1 - 0.18) - o
	_box(door, Vector3(0.025, 0.035, 0.16), handle_pos, chrome)
	door.handle_point = handle_pos
	door.set_meta("handle_out", handle_pos)
	door.set_meta("handle_in", Vector3(side * (hw - 0.11), belt - 0.12, z0 + 0.3) - o)
	if detail:
		_box(door, Vector3(0.03, 0.03, 0.1), door.get_meta("handle_in"), chrome)
	if String(d[3]) in ["Driver door", "Passenger door"]:
		var mirror_pos := Vector3(side * (hw + 0.12), belt + 0.08, z0 + 0.22) - o
		_box(door, Vector3(0.2, 0.12, 0.08), mirror_pos, paint)
		_box(door, Vector3(0.17, 0.1, 0.01), mirror_pos + Vector3(0, 0, 0.042), _mat("mirror", Color(0.75, 0.8, 0.85), 0.02))
		_box(door, Vector3(0.1, 0.03, 0.04), mirror_pos + Vector3(-side * 0.1, 0, 0), trim)
	door.set_meta("side", side)
	door.set_meta("z0", z0)
	door.set_meta("z1", z1)
	return door


# --- Interior ---

static func _build_interior(model: Node3D, s: Dictionary, parts: Dictionary, inner: Material, trim: Material) -> void:
	var W: float = s.W
	var hw := W * 0.5
	var eye: Vector3 = s.eye
	var floor_y: float = s.floor
	var belt: float = s.belt
	var ws: float = s.ws
	var seat_mat := _mat("seat", Color(0.16, 0.14, 0.13), 0.85)
	var accent := _mat("accent", Color(0.5, 0.5, 0.52), 0.3)
	accent.metallic = 0.6
	var wheel_center := eye + Vector3(0, -0.3, -0.52)
	var cabin_back: float = s.rr if s.rear != "trunk" else s.rg
	# Carpet.
	_box(model, Vector3(W - 0.2, 0.02, cabin_back - ws - 0.1), Vector3(0, floor_y + 0.01, (ws + cabin_back) * 0.5), _mat("carpet", Color(0.1, 0.1, 0.11), 1.0))
	# Seats.
	var seat_y := eye.y - 0.78
	for x: float in [eye.x, -eye.x]:
		_seat(model, Vector3(x, seat_y, eye.z + 0.12), 0.52, seat_mat, floor_y)
	if s.rear_seat:
		_seat(model, Vector3(0, seat_y + 0.04, eye.z + 0.95), W - 0.4, seat_mat, floor_y)
	# Dashboard.
	var dash_top := wheel_center.y + 0.12
	var dash_back := wheel_center.z - 0.17
	var dash_low := minf(belt, dash_top)
	_box(model, Vector3(W - 0.14, dash_low - (belt - 0.35), dash_back - ws), Vector3(0, (dash_low + belt - 0.35) * 0.5, (ws + dash_back) * 0.5), inner)
	if dash_top > dash_low + 0.01:
		_box(model, Vector3(W - 0.14, dash_top - dash_low, 0.05), Vector3(0, (dash_top + dash_low) * 0.5, dash_back - 0.025), inner)
	_slab(model, Vector3(0, dash_top, dash_back), Vector3(0, dash_low - 0.01, ws + 0.04), W - 0.16, 0.03, _mat("dash_top", Color(0.09, 0.09, 0.1), 0.9))
	_box(model, Vector3(W - 0.2, 0.025, 0.02), Vector3(0, dash_top - 0.12, dash_back + 0.01), accent)
	# Gauge cluster facing the driver.
	var cluster := Node3D.new()
	cluster.name = "Cluster"
	# Low enough to be seen through the top opening of the steering wheel, and in front of the
	# dash face so nothing covers it.
	var cluster_pos := Vector3(eye.x, wheel_center.y + 0.075, dash_back + 0.022)
	cluster.transform = Transform3D(Basis.looking_at((cluster_pos - eye).normalized(), Vector3.UP), cluster_pos)
	model.add_child(cluster)
	_box(cluster, Vector3(0.36, 0.14, 0.02), Vector3(0, 0, -0.01), _mat("cluster", Color(0.02, 0.02, 0.025), 0.3))
	parts["needles"] = {}
	var dial_mat := _mat("dial", Color(0.05, 0.06, 0.08), 0.4)
	for i in 2:
		var dial_x := -0.1 if i == 0 else 0.1
		var face := CylinderMesh.new()
		face.top_radius = 0.055
		face.bottom_radius = 0.055
		face.height = 0.004
		var face_node := MeshInstance3D.new()
		face_node.mesh = face
		face_node.material_override = dial_mat
		face_node.rotation_degrees.x = 90.0
		face_node.position = Vector3(dial_x, 0, 0.002)
		cluster.add_child(face_node)
		var label := Label3D.new()
		label.text = "RPM x1000" if i == 0 else "km/h"
		label.pixel_size = 0.00022
		label.font_size = 32
		label.outline_size = 0
		label.modulate = Color(0.8, 0.85, 0.9)
		label.position = Vector3(dial_x, -0.028, 0.005)
		cluster.add_child(label)
		# Tick numbers around the dial.
		var top_value := ceili(float(s.redline) / 1000.0) if i == 0 else (360 if s.engine == "v10" else 240)
		var steps := top_value if i == 0 else 6
		for k in steps + 1:
			var f := float(k) / steps
			var angle := deg_to_rad(225.0 - f * 270.0)
			var num := Label3D.new()
			num.text = str(k) if i == 0 else str(int(top_value * f))
			num.pixel_size = 0.0002
			num.font_size = 32
			num.outline_size = 0
			var red := i == 0 and k * 1000 >= int(s.redline) - 500
			num.modulate = Color(1, 0.3, 0.2) if red else Color(0.9, 0.9, 0.95)
			num.position = Vector3(dial_x + cos(angle) * 0.042, sin(angle) * 0.042, 0.005)
			cluster.add_child(num)
		var pivot := Node3D.new()
		pivot.position = Vector3(dial_x, 0, 0.006)
		cluster.add_child(pivot)
		var needle_mat := _mat("needle", Color(1.0, 0.25, 0.1), 0.4)
		needle_mat.emission_enabled = true
		needle_mat.emission = Color(1.0, 0.25, 0.1)
		_box(pivot, Vector3(0.004, 0.048, 0.002), Vector3(0, 0.02, 0), needle_mat)
		pivot.set_meta("max", float(steps) * 1000.0 if i == 0 else float(top_value))
		parts.needles["rpm" if i == 0 else "speed"] = pivot
	var readout := Label3D.new()
	readout.text = "P"
	readout.pixel_size = 0.0004
	readout.font_size = 48
	readout.outline_size = 0
	readout.modulate = Color(0.5, 0.9, 1.0)
	readout.position = Vector3(0, 0.0, 0.006)
	cluster.add_child(readout)
	parts["readout"] = readout
	# Steering column and wheel.
	var column_dir := Vector3(0, 0.42, 1.0).normalized()
	var wheel_pivot := Node3D.new()
	wheel_pivot.name = "SteeringWheel"
	model.add_child(wheel_pivot)
	wheel_pivot.transform = Transform3D(Basis.looking_at(-column_dir, Vector3.UP), wheel_center)
	_slab(model, wheel_center - column_dir * 0.02, wheel_center - column_dir * 0.3, 0.07, 0.07, trim)
	var rim_spin := Node3D.new()
	rim_spin.name = "Rim"
	wheel_pivot.add_child(rim_spin)
	var torus := TorusMesh.new()
	torus.inner_radius = 0.165
	torus.outer_radius = 0.19
	torus.rings = 28
	torus.ring_segments = 8
	var rim := MeshInstance3D.new()
	rim.mesh = torus
	rim.material_override = _mat("wheel_rim", Color(0.07, 0.07, 0.07), 0.7)
	rim.rotation_degrees.x = 90.0
	rim_spin.add_child(rim)
	# Spokes left, right and down only: the top half of the wheel stays open so you can see
	# the gauges through it.
	for angle in [0.0, 180.0, 270.0]:
		var spoke := _box(rim_spin, Vector3(0.16, 0.035, 0.015), Vector3(cos(deg_to_rad(angle)) * 0.09, sin(deg_to_rad(angle)) * 0.09, -0.01), trim)
		spoke.rotation.z = deg_to_rad(angle)
	parts["wheel_pivot"] = wheel_pivot
	parts["wheel_spin"] = rim_spin
	parts["wheel_center"] = wheel_center
	parts["horn"] = CarButton.make(rim_spin, "HORN", Vector3(0, 0, 0.005), Basis.IDENTITY, 0.075)
	(parts.horn as CarButton).momentary = true
	# Paddles behind the wheel (shown for looks; B / A on the right controller use them).
	for side in [-1.0, 1.0]:
		_box(wheel_pivot, Vector3(0.05, 0.08, 0.008), Vector3(side * 0.13, 0.04, -0.04), accent)
	# Centre console.
	var console_top := seat_y + 0.12
	var console_z := wheel_center.z + 0.38
	_box(model, Vector3(0.24, console_top - floor_y, cabin_back - dash_back - 0.4 if s.rear_seat else 0.8), Vector3(0, (console_top + floor_y) * 0.5, dash_back + (cabin_back - dash_back - 0.4) * 0.5 if s.rear_seat else dash_back + 0.4), inner)
	var stack_top := dash_top - 0.1
	_box(model, Vector3(0.26, stack_top - console_top, 0.18), Vector3(0, (stack_top + console_top) * 0.5, dash_back + 0.04), inner)
	# Gear lever.
	var lever := Node3D.new()
	lever.name = "GearLever"
	lever.position = Vector3(0, console_top + 0.005, console_z)
	model.add_child(lever)
	var gate := Label3D.new()
	gate.pixel_size = 0.0004
	gate.font_size = 32
	gate.outline_size = 0
	gate.modulate = Color(0.85, 0.85, 0.9)
	gate.rotation_degrees.x = -90.0
	gate.position = lever.position + Vector3(0.1, 0.003, 0)
	model.add_child(gate)
	parts["gate_label"] = gate
	_box(model, Vector3(0.14, 0.006, 0.16), lever.position + Vector3(0, 0, 0), _mat("boot", Color(0.05, 0.05, 0.05), 0.95))
	var stick := Node3D.new()
	stick.name = "Stick"
	lever.add_child(stick)
	var rod := CylinderMesh.new()
	rod.top_radius = 0.008
	rod.bottom_radius = 0.012
	rod.height = 0.16
	var rod_node := MeshInstance3D.new()
	rod_node.mesh = rod
	rod_node.material_override = accent
	rod_node.position.y = 0.08
	stick.add_child(rod_node)
	var knob := SphereMesh.new()
	knob.radius = 0.028
	knob.height = 0.056
	var knob_node := MeshInstance3D.new()
	knob_node.mesh = knob
	knob_node.material_override = _mat("knob", Color(0.08, 0.08, 0.08), 0.35)
	knob_node.position.y = 0.17
	stick.add_child(knob_node)
	var knob_anchor := Node3D.new()
	knob_anchor.position.y = 0.17
	stick.add_child(knob_anchor)
	parts["lever"] = lever
	parts["lever_stick"] = stick
	parts["lever_knob"] = knob_anchor
	# Handbrake, behind the gear lever.
	var hb := Node3D.new()
	hb.name = "Handbrake"
	hb.position = Vector3(0.0, console_top + 0.01, console_z + 0.2)
	model.add_child(hb)
	var hb_arm := _box(hb, Vector3(0.035, 0.03, 0.24), Vector3(0, 0.0, -0.12), accent)
	hb_arm.name = "Arm"
	var hb_grip := _box(hb, Vector3(0.04, 0.04, 0.09), Vector3(0, 0.0, -0.22), knob_node.material_override)
	hb_grip.name = "Grip"
	var hb_anchor := Node3D.new()
	hb_anchor.position = Vector3(0, 0.0, -0.22)
	hb.add_child(hb_anchor)
	parts["handbrake"] = hb
	parts["handbrake_grip"] = hb_anchor
	# Pedals.
	parts["pedals"] = {}
	var pedal_mat := _mat("pedal", Color(0.3, 0.3, 0.32), 0.4)
	var pedal_z := ws + 0.35 if absf(ws - eye.z) > 1.0 else ws + 0.25
	for p: Array in [["clutch", -0.16], ["brake", -0.02], ["gas", 0.12]]:
		var pedal := Node3D.new()
		pedal.position = Vector3(eye.x + float(p[1]), floor_y + 0.25, pedal_z)
		model.add_child(pedal)
		_box(pedal, Vector3(0.07 if p[0] != "gas" else 0.05, 0.1, 0.015), Vector3(0, -0.14, 0.04), pedal_mat)
		_box(pedal, Vector3(0.015, 0.15, 0.015), Vector3(0, -0.06, 0.02), pedal_mat)
		parts.pedals[p[0]] = pedal
	# Centre stack: screen and buttons, angled toward the driver.
	var stack := Node3D.new()
	stack.name = "CentreStack"
	stack.position = Vector3(0, dash_top - 0.2, dash_back + 0.135)
	model.add_child(stack)
	stack.rotation_degrees.x = -20.0
	_box(stack, Vector3(0.24, 0.24, 0.01), Vector3(0, -0.02, -0.006), _mat("stack", Color(0.04, 0.04, 0.045), 0.5))
	var screen := Label3D.new()
	screen.pixel_size = 0.00028
	screen.font_size = 32
	screen.outline_size = 0
	screen.modulate = Color(0.6, 0.95, 1.0)
	screen.position = Vector3(0, 0.07, 0.001)
	screen.text = ""
	stack.add_child(screen)
	parts["screen"] = screen
	var buttons := {}
	var layout := [["engine", "ENGINE\nSTART", Vector2(-0.075, 0.0), Color(0.5, 0.05, 0.05)], ["lights", "LIGHTS", Vector2(0.0, 0.0), Color(0.18, 0.18, 0.2)],
		["hazard", "HAZARD", Vector2(0.075, 0.0), Color(0.55, 0.12, 0.05)], ["left", "< LEFT", Vector2(-0.075, -0.06), Color(0.18, 0.18, 0.2)],
		["trans", "AUTO /\nMANUAL", Vector2(0.0, -0.06), Color(0.18, 0.18, 0.2)], ["right", "RIGHT >", Vector2(0.075, -0.06), Color(0.18, 0.18, 0.2)],
		["recenter", "RE-\nCENTER", Vector2(-0.04, -0.115), Color(0.12, 0.25, 0.3)], ["reset", "FLIP\nCAR", Vector2(0.04, -0.115), Color(0.12, 0.25, 0.3)]]
	for b: Array in layout:
		var pos: Vector2 = b[2]
		var glow := Color(1.0, 0.5, 0.0) if b[0] in ["left", "right", "hazard"] else Color(0.3, 0.9, 1.0)
		if b[0] == "engine":
			glow = Color(1.0, 0.25, 0.15)
		buttons[b[0]] = CarButton.make(stack, b[1], Vector3(pos.x, pos.y, 0.0), Basis.IDENTITY, 0.06, b[3], glow)
	parts["buttons"] = buttons
	# Rear-view mirror (a small camera picture).
	var mirror_pos := Vector3(0, float(s.roof) - 0.14, float(s.rf) + 0.08)
	_box(model, Vector3(0.02, 0.08, 0.02), mirror_pos + Vector3(0, 0.07, 0), trim)
	var mirror_frame := _box(model, Vector3(0.27, 0.08, 0.02), mirror_pos, trim)
	mirror_frame.name = "MirrorFrame"
	var mirror_face := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.25, 0.065)
	mirror_face.mesh = quad
	var face_pos := mirror_pos + Vector3(0, 0, 0.012)
	mirror_face.transform = Transform3D(Basis.looking_at((face_pos - eye).normalized(), Vector3.UP), face_pos)
	model.add_child(mirror_face)
	parts["mirror_face"] = mirror_face
	parts["mirror_pos"] = mirror_pos
	# Sun visors.
	for x in [eye.x, -eye.x]:
		_box(model, Vector3(0.36, 0.015, 0.16), Vector3(x, float(s.roof) - 0.09, float(s.rf) + 0.12), _mat("headliner", Color(0.55, 0.53, 0.5), 0.9))


static func _seat(parent: Node3D, pos: Vector3, width: float, material: Material, floor_y: float) -> void:
	_box(parent, Vector3(width, 0.12, 0.5), pos + Vector3(0, 0.0, -0.08), material)
	_box(parent, Vector3(width * 0.8, maxf(pos.y - floor_y - 0.06, 0.02), 0.4), Vector3(pos.x, maxf((pos.y + floor_y) * 0.5 - 0.03, floor_y + 0.01), pos.z - 0.08), _mat("seat_base", Color(0.08, 0.08, 0.08), 0.8))
	var back := _box(parent, Vector3(width, 0.62, 0.12), pos + Vector3(0, 0.33, 0.2), material)
	back.rotation_degrees.x = 12.0
	if width < 0.7:
		_box(parent, Vector3(width * 0.5, 0.18, 0.1), pos + Vector3(0, 0.72, 0.28), material)


# --- Lights ---

static func _light_mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color.darkened(0.4)
	m.roughness = 0.2
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 0.0
	return m


# --- Shapes ---

static func _mat(key: String, color: Color, roughness: float) -> StandardMaterial3D:
	if not _materials.has(key):
		_materials[key] = LevelBuilder.color_material(color, roughness)
	return _materials[key]


static func _box(parent: Node, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = pos
	parent.add_child(node)
	return node


## A flat bar from a to b (its length along a -> b, `width` along X).
static func _slab(parent: Node, a: Vector3, b: Vector3, width: float, thickness: float, material: Material) -> MeshInstance3D:
	var along := b - a
	var mesh := BoxMesh.new()
	mesh.size = Vector3(width, thickness, along.length())
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	var z := along.normalized()
	var x := Vector3.RIGHT if absf(z.dot(Vector3.RIGHT)) < 0.95 else Vector3.UP
	var y := z.cross(x).normalized()
	x = y.cross(z).normalized()
	node.transform = Transform3D(Basis(x, y, z), (a + b) * 0.5)
	parent.add_child(node)
	return node


static func _opening(parent: Node3D, title: String, hinge: Vector3, axis: Vector3, angle: float) -> CarOpening:
	var opening := CarOpening.new()
	opening.name = title.replace(" ", "")
	opening.position = hinge
	opening.axis = axis
	opening.max_angle = angle
	parent.add_child(opening)
	opening.setup()
	opening.set_meta("title", title)
	return opening


## A shape from a side profile (z, y points, convex, either winding) between x0 and x1.
static func _prism(parent: Node, poly: PackedVector2Array, x0: float, x1: float, material: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var centre := Vector2.ZERO
	for p in poly:
		centre += p
	centre /= poly.size()
	for x: float in [x0, x1]:
		var n := Vector3(signf(x - (x0 + x1) * 0.5), 0, 0)
		for i in range(1, poly.size() - 1):
			_tri(st, Vector3(x, poly[0].y, poly[0].x), Vector3(x, poly[i].y, poly[i].x), Vector3(x, poly[i + 1].y, poly[i + 1].x), n)
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var edge := b - a
		var n2 := Vector2(-edge.y, edge.x).normalized()
		if n2.dot((a + b) * 0.5 - centre) < 0.0:
			n2 = -n2
		var n := Vector3(0, n2.y, n2.x)
		var pa0 := Vector3(x0, a.y, a.x)
		var pb0 := Vector3(x0, b.y, b.x)
		var pa1 := Vector3(x1, a.y, a.x)
		var pb1 := Vector3(x1, b.y, b.x)
		_tri(st, pa0, pb0, pb1, n)
		_tri(st, pa0, pb1, pa1, n)
	var node := MeshInstance3D.new()
	node.mesh = st.commit()
	node.material_override = material
	parent.add_child(node)
	return node


## A flat convex polygon (z, y points) at height x. Seen from both sides (use a double-sided material).
static func _polygon(parent: Node, poly: PackedVector2Array, x: float, material: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := Vector3(signf(x) if x != 0.0 else 1.0, 0, 0)
	for i in range(1, poly.size() - 1):
		_tri(st, Vector3(x, poly[0].y, poly[0].x), Vector3(x, poly[i].y, poly[i].x), Vector3(x, poly[i + 1].y, poly[i + 1].x), n)
	var node := MeshInstance3D.new()
	node.mesh = st.commit()
	node.material_override = material
	parent.add_child(node)
	return node


## Adds a triangle facing along n (Godot draws clockwise faces as the front).
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	if (b - a).cross(c - a).dot(n) > 0.0:
		var t := b
		b = c
		c = t
	st.set_normal(n)
	st.add_vertex(a)
	st.set_normal(n)
	st.add_vertex(b)
	st.set_normal(n)
	st.add_vertex(c)


## Like _tri, with a vertex colour.
static func _tri_colored(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, color: Color) -> void:
	if (b - a).cross(c - a).dot(n) > 0.0:
		var t := b
		b = c
		c = t
	for v: Vector3 in [a, b, c]:
		st.set_color(color)
		st.set_normal(n)
		st.add_vertex(v)


## Cuts a convex (z, y) polygon to z0 <= z <= z1.
static func _clip(poly: PackedVector2Array, z0: float, z1: float) -> PackedVector2Array:
	var out := _clip_side(poly, z0, 1.0)
	return _clip_side(out, z1, -1.0)


static func _clip_side(poly: PackedVector2Array, limit: float, keep_sign: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if poly.is_empty():
		return out
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var a_in := (a.x - limit) * keep_sign >= 0.0
		var b_in := (b.x - limit) * keep_sign >= 0.0
		if a_in:
			out.append(a)
		if a_in != b_in:
			var t := (limit - a.x) / (b.x - a.x)
			out.append(a.lerp(b, t))
	return out


static func _rear_walls(model: Node3D, z0: float, zr: float, yb: float, belt: float, tail_y: float, hw: float, paint: Material, inner: Material) -> void:
	for side in [-1.0, 1.0]:
		_prism(model, PackedVector2Array([Vector2(z0, yb), Vector2(z0, belt), Vector2(zr, tail_y), Vector2(zr, yb)]), side * hw - 0.04 * side - 0.03, side * hw - 0.04 * side + 0.03, paint)
	_box(model, Vector3(hw * 2.0 - 0.04, tail_y - yb, 0.08), Vector3(0, (tail_y + yb) * 0.5, zr - 0.04), paint)
	_box(model, Vector3(hw * 2.0 - 0.16, 0.02, zr - z0 - 0.1), Vector3(0, yb + 0.15, (z0 + zr) * 0.5), inner)
