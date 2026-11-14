extends Node3D
## Extra things in the sandbox, built in code when the game starts:
## - GAME MODES: pads for City, Plank, Marksman, Car, Bank Chase and Fortress Defense.
## - GADGETS table: grappling guns, riot shield, medkits, rangefinder.
## - GRAPPLE PARK (back left corner): tall pillars, a beam to swing under, a high platform
##   and a jump pad that throws you up onto it.
## - BOWLING lane (left side) with a pin counter and a reset button.
## - BASKETBALL hoop (back right) with a basket counter.
## - A moving target at the back of the shooting range.

const I := "res://scenes/items/"
const TARGET_SCENE := preload("res://scenes/props/target.tscn")

var _pins: Array[Grabbable] = []
var _pin_spots: Array[Transform3D] = []
var _bowling_balls: Array[Grabbable] = []
var _pin_label: Label3D
var _pins_down_best := 0
var _baskets := 0
var _basket_label: Label3D
var _moving_target: Node3D
var _jump_pad: Area3D
var _time := 0.0
var _gallery_label: Label3D
var _gallery_hits := 0
var _gallery_hit_times: Dictionary = {}


func _ready() -> void:
	# Deferred: the main scene is still setting up its children right now.
	_build.call_deferred()


func _build() -> void:
	_build_mode_pads()
	_build_gadget_table()
	_build_grapple_park()
	_build_bowling()
	_build_basketball()
	_build_moving_target()
	_build_rifle_gallery()


func _physics_process(delta: float) -> void:
	_time += delta
	if _moving_target:
		_moving_target.position.x = 11.25 + sin(_time * 0.9) * 2.6
	_count_pins()


# --- Game mode hall ---
## A room behind a door in the east wall, with mode pads along both sides.
## The SURVIVAL and CESSNA FLIGHT pads live in main.tscn but are placed in this hall too.

const HALL_DOOR_Z := 2.0
const HALL_DOOR_WIDTH := 3.0
const HALL_DOOR_HEIGHT := 2.6
const HALL_WEST := 20.25
const HALL_EAST := 45.0
const HALL_HALF_WIDTH := 4.5
const HALL_HEIGHT := 3.6
## Pad rows: x along the hall, z for the north and south rows.
const HALL_PAD_X := [24.0, 27.5, 31.0, 34.5, 38.0, 41.5]
const HALL_NORTH_Z := HALL_DOOR_Z - 2.9
const HALL_SOUTH_Z := HALL_DOOR_Z + 2.9


func _build_mode_pads() -> void:
	_build_mode_hall()
	# North row (the survival pad from main.tscn takes the first spot).
	var north := [
		{"title": "CITY MODE", "group": "city_mode", "info": "Grapple between towers and fight"},
		{"title": "PLANK MODE", "group": "plank_mode", "info": "Elevator up, walk the plank, jump"},
		{"title": "MARKSMAN MODE", "group": "marksman_range", "info": "Long-range sniping"},
		{"title": "BOXING ARENA", "group": "boxing_mode", "info": "Punch, block and dodge in the ring"},
	]
	# South row (the flight pad from main.tscn takes the first spot).
	var south := [
		{"title": "CAR MODE", "group": "car_mode", "info": "Deliveries, cars and upgrades"},
		{"title": "BANK CHASE", "group": "bank_chase", "info": "Defend the truck"},
		{"title": "FORTRESS", "group": "fortress_defense", "info": "Defend against zombies"},
		{"title": "SWAT MODE", "group": "swat_mode", "info": "Night raid: clear the house"},
		{"title": "TIGER TANK CREW", "group": "tank_crew", "info": "Load and fire the 8.8 cm gun"},
	]
	for i in north.size():
		_mode_pad(north[i], Vector3(HALL_PAD_X[i + 1], 0.0, HALL_NORTH_Z), true)
	for i in south.size():
		_mode_pad(south[i], Vector3(HALL_PAD_X[i + 1], 0.0, HALL_SOUTH_Z), false)
	_wall_sign("SURVIVAL MODE\nWaves of enemies, money and a shop", Vector3(HALL_PAD_X[0], 0.0, HALL_NORTH_Z), true)
	_wall_sign("CESSNA FLIGHT\nCold start, fly, land. Weather changes!", Vector3(HALL_PAD_X[0], 0.0, HALL_SOUTH_Z), false)


func _mode_pad(mode: Dictionary, where: Vector3, north_side: bool) -> void:
	var pad := LevelBuilder.stand_pad(self, where, mode.title, 4.0)
	var group: String = mode.group
	pad.activated.connect(func() -> void:
		var target := get_tree().get_first_node_in_group(group)
		if target:
			target.call("enter_from_pad"))
	_wall_sign("%s\n%s" % [mode.title, mode.info], where, north_side)


## A sign on the wall behind a pad.
func _wall_sign(text: String, pad_position: Vector3, north_side: bool) -> void:
	var wall_z := HALL_DOOR_Z + (-HALL_HALF_WIDTH + 0.03 if north_side else HALL_HALF_WIDTH - 0.03)
	var sign_label := LevelBuilder.label(self, text, Vector3(pad_position.x, 1.75, wall_z), 0.0025, false, 44)
	sign_label.rotation_degrees.y = 0.0 if north_side else 180.0


func _build_mode_hall() -> void:
	var wall_material := LevelBuilder.grid_material(Color(0.55, 0.57, 0.6), Color(0.68, 0.7, 0.73), 1.0, 1.5)
	# Swap the east wall of the sandbox for one with a door into the hall.
	var level := get_parent().get_node_or_null("Level")
	if level:
		var old_wall := level.get_node_or_null("WallEast")
		if old_wall:
			old_wall.free()
		var door_north := HALL_DOOR_Z - HALL_DOOR_WIDTH * 0.5
		var door_south := HALL_DOOR_Z + HALL_DOOR_WIDTH * 0.5
		LevelBuilder.block(level, Vector3(0.5, 3.0, door_north + 20.0), Vector3(20.0, 1.5, (door_north - 20.0) * 0.5), wall_material)
		LevelBuilder.block(level, Vector3(0.5, 3.0, 20.0 - door_south), Vector3(20.0, 1.5, (door_south + 20.0) * 0.5), wall_material)
		LevelBuilder.block(level, Vector3(0.5, 3.0 - HALL_DOOR_HEIGHT, HALL_DOOR_WIDTH),
				Vector3(20.0, (3.0 + HALL_DOOR_HEIGHT) * 0.5, HALL_DOOR_Z), wall_material)

	var hall := Node3D.new()
	hall.name = "ModeHall"
	add_child(hall)
	var length := HALL_EAST - HALL_WEST
	var mid_x := (HALL_EAST + HALL_WEST) * 0.5
	var width := HALL_HALF_WIDTH * 2.0
	var floor_material := LevelBuilder.grid_material(Color(0.22, 0.24, 0.3), Color(0.36, 0.4, 0.5), 1.0, 1.2)
	var ceiling := LevelBuilder.color_material(Color(0.8, 0.8, 0.78), 0.95)
	var trim := LevelBuilder.color_material(Color(0.95, 0.55, 0.15), 0.5, 1.2)
	# The floor starts where the sandbox floor ends (x = 20), so the doorway has no gap.
	LevelBuilder.block(hall, Vector3(HALL_EAST - 20.0, 0.2, width), Vector3((HALL_EAST + 20.0) * 0.5, -0.1, HALL_DOOR_Z), floor_material)
	LevelBuilder.block(hall, Vector3(length + 0.6, 0.15, width + 0.6), Vector3(mid_x - 0.15, HALL_HEIGHT + 0.075, HALL_DOOR_Z), ceiling)
	for side in [-1.0, 1.0]:
		LevelBuilder.block(hall, Vector3(length + 0.6, HALL_HEIGHT, 0.3),
				Vector3(mid_x - 0.15, HALL_HEIGHT * 0.5, HALL_DOOR_Z + side * (HALL_HALF_WIDTH + 0.15)), wall_material)
		# Glowing strip along the bottom of each wall.
		LevelBuilder.visual_box(hall, Vector3(length, 0.05, 0.02),
				Vector3(mid_x, 0.12, HALL_DOOR_Z + side * (HALL_HALF_WIDTH - 0.01)), trim)
	LevelBuilder.block(hall, Vector3(0.3, HALL_HEIGHT, width + 0.6), Vector3(HALL_EAST + 0.15, HALL_HEIGHT * 0.5, HALL_DOOR_Z), wall_material)
	# The sandbox walls are only 3 m high: close the gap up to the hall ceiling.
	LevelBuilder.block(hall, Vector3(0.5, HALL_HEIGHT - 3.0, width + 0.6), Vector3(20.0, 3.0 + (HALL_HEIGHT - 3.0) * 0.5, HALL_DOOR_Z), wall_material)
	# Runner down the middle.
	var runner := LevelBuilder.visual_box(hall, Vector3(length - 0.6, 0.01, 1.4), Vector3(mid_x, 0.005, HALL_DOOR_Z),
			LevelBuilder.color_material(Color(0.42, 0.12, 0.1), 0.95))
	runner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for x in [mid_x - length * 0.27, mid_x + length * 0.27]:
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(x, HALL_HEIGHT - 0.4, HALL_DOOR_Z)
		lamp.light_energy = 1.3
		lamp.omni_range = 10.0
		lamp.shadow_enabled = false
		hall.add_child(lamp)
		LevelBuilder.visual_box(hall, Vector3(1.4, 0.04, 0.5), Vector3(x, HALL_HEIGHT - 0.02, HALL_DOOR_Z),
				LevelBuilder.color_material(Color(1.0, 0.97, 0.9), 0.5, 2.0))
	# Signs: above the door (seen from the sandbox) and on the far wall.
	var door_sign := LevelBuilder.label(self, "GAME MODES", Vector3(19.72, 2.8, HALL_DOOR_Z), 0.006, false, 48)
	door_sign.rotation_degrees.y = -90.0
	door_sign.modulate = Color(1.0, 0.75, 0.45)
	var far_sign := LevelBuilder.label(hall, "GAME MODES\nStand on a pad for a few seconds to start.\nEvery mode has an EXIT pad to come back.",
			Vector3(HALL_EAST - 0.03, 2.2, HALL_DOOR_Z), 0.005, false, 48)
	far_sign.rotation_degrees.y = -90.0


# --- Gadgets ---

func _build_gadget_table() -> void:
	LevelBuilder.table(self, Vector3(8.0, 0, 5.0))
	LevelBuilder.table(self, Vector3(10.0, 0, 5.0))
	var top := 0.93
	LevelBuilder.spawn_item(self, I + "grapple_gun.tscn", LevelBuilder.on_side(Vector3(7.6, top + 0.03, 4.9)), true)
	LevelBuilder.spawn_item(self, I + "grapple_gun.tscn", LevelBuilder.on_side(Vector3(8.0, top + 0.03, 4.9)), true)
	LevelBuilder.spawn_item(self, I + "rangefinder.tscn", Transform3D(Basis.IDENTITY, Vector3(8.4, top, 5.1)), true)
	LevelBuilder.spawn_item(self, I + "medkit.tscn", Transform3D(Basis.IDENTITY, Vector3(9.6, top, 5.15)), true)
	LevelBuilder.spawn_item(self, I + "medkit.tscn", Transform3D(Basis.IDENTITY, Vector3(9.75, top, 5.15)), true)
	# The shield lies flat, face up.
	LevelBuilder.spawn_item(self, I + "riot_shield.tscn", Transform3D(Basis(Vector3.RIGHT, deg_to_rad(90.0)), Vector3(10.3, top + 0.1, 4.9)), true)
	var label := LevelBuilder.label(self, "GADGETS\ngrapple guns, rangefinder,\nmedkits, riot shield", Vector3(9.0, 1.6, 4.55), 0.004, false, 40)
	label.rotation_degrees.y = 180.0
	# Puller and jetpack on a third table.
	LevelBuilder.table(self, Vector3(12.0, 0, 5.0))
	LevelBuilder.spawn_item(self, I + "puller.tscn", LevelBuilder.on_side(Vector3(11.6, top + 0.03, 4.9)), true)
	LevelBuilder.spawn_item(self, I + "puller.tscn", LevelBuilder.on_side(Vector3(11.9, top + 0.03, 4.9)), true)
	LevelBuilder.spawn_item(self, I + "jetpack.tscn", Transform3D(Basis.IDENTITY, Vector3(12.45, top + 0.27, 5.0)), true)
	var gear_label := LevelBuilder.label(self, "PULLER: aim at an item, hold the trigger\nJETPACK: put it on your back,\nhold X + A to fly (PC: J)", Vector3(12.0, 1.6, 4.55), 0.004, false, 40)
	gear_label.rotation_degrees.y = 180.0
	# Military vest on a fourth table.
	LevelBuilder.table(self, Vector3(14.0, 0, 5.0))
	LevelBuilder.spawn_item(self, I + "military_vest.tscn", Transform3D(Basis.IDENTITY, Vector3(14.0, top + 0.2, 5.0)), true)
	var vest_label := LevelBuilder.label(self, "MILITARY VEST: let go of it at your\nchest slot (top left) to wear it.\nStops most torso damage.", Vector3(14.0, 1.6, 4.55), 0.004, false, 40)
	vest_label.rotation_degrees.y = 180.0
	# Tools on a fifth table: gravity gun, remover and item gun.
	LevelBuilder.table(self, Vector3(16.0, 0, 5.0))
	LevelBuilder.spawn_item(self, I + "gravity_gun.tscn", LevelBuilder.on_side(Vector3(15.6, top + 0.03, 4.9)), true)
	LevelBuilder.spawn_item(self, I + "item_remover.tscn", LevelBuilder.on_side(Vector3(16.0, top + 0.03, 4.9)), true)
	LevelBuilder.spawn_item(self, I + "item_gun.tscn", LevelBuilder.on_side(Vector3(16.4, top + 0.03, 4.9)), true)
	var tools_label := LevelBuilder.label(self, "GRAVITY GUN: hold the trigger on an item,\nA/X push away, B/Y pull in, let go to shove.\nREMOVER: pull the trigger to delete it.\nITEM GUN: A/X and B/Y pick, trigger spawns.", Vector3(16.0, 1.6, 4.55), 0.004, false, 40)
	tools_label.rotation_degrees.y = 180.0


# --- Grapple park (back left corner) ---

func _build_grapple_park() -> void:
	var steel := LevelBuilder.color_material(Color(0.35, 0.37, 0.4), 0.5)
	var platform := LevelBuilder.grid_material(Color(0.2, 0.42, 0.55), Color(0.4, 0.65, 0.78), 0.5)
	var stripe := LevelBuilder.color_material(Color(0.95, 0.7, 0.1), 0.6)
	# High platform on four legs.
	var deck := Vector3(-16.0, 7.0, -15.5)
	LevelBuilder.block(self, Vector3(4, 0.3, 4), deck, platform)
	for x in [-1.8, 1.8]:
		for z in [-1.8, 1.8]:
			LevelBuilder.block(self, Vector3(0.25, 7.0, 0.25), Vector3(deck.x + x, 3.5, deck.z + z), steel)
	LevelBuilder.label(self, "You made it!\nNow grapple back down.", deck + Vector3(0, 1.4, 0), 0.004)
	# Two tall pillars with a beam to swing under.
	for z in [-6.0, -18.0]:
		LevelBuilder.block(self, Vector3(1.2, 11.0, 1.2), Vector3(-18.6, 5.5, z), steel)
		LevelBuilder.block(self, Vector3(1.25, 0.4, 1.25), Vector3(-18.6, 6.0, z), stripe)
	LevelBuilder.block(self, Vector3(1.0, 1.0, 13.2), Vector3(-18.6, 10.5, -12.0), steel)
	LevelBuilder.block(self, Vector3(1.5, 13.0, 1.5), Vector3(-10.5, 6.5, -18.5), steel)
	# Grapple guns waiting here too.
	LevelBuilder.table(self, Vector3(-12.5, 0, -16.8))
	LevelBuilder.spawn_item(self, I + "grapple_gun.tscn", LevelBuilder.on_side(Vector3(-12.8, 0.96, -16.8)), true)
	LevelBuilder.spawn_item(self, I + "grapple_gun.tscn", LevelBuilder.on_side(Vector3(-12.2, 0.96, -16.8)), true)
	var sign_label := LevelBuilder.label(self, "GRAPPLE PARK\nAim at a pillar, hold the trigger to reel in.\nLet go to fly. The jump pad throws you up high.", Vector3(-12.5, 2.0, -16.3), 0.004, false, 40)
	sign_label.rotation_degrees.y = 0.0
	# Jump pad that throws you onto the platform.
	_jump_pad = Area3D.new()
	_jump_pad.position = Vector3(-12.6, 0.0, -12.6)
	_jump_pad.collision_layer = 0
	_jump_pad.collision_mask = 2
	var shape := CylinderShape3D.new()
	shape.radius = 0.6
	shape.height = 0.4
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position.y = 0.2
	_jump_pad.add_child(collision)
	add_child(_jump_pad)
	LevelBuilder.cylinder(_jump_pad, 0.65, 0.06, Vector3(0, 0.03, 0), LevelBuilder.color_material(Color(0.2, 1.0, 0.4), 0.4, 1.5), false)
	LevelBuilder.label(_jump_pad, "JUMP PAD", Vector3(0, 0.6, 0), 0.004)
	_jump_pad.body_entered.connect(_on_jump_pad)


func _on_jump_pad(body: Node3D) -> void:
	var player := body as XRPlayer
	if player == null:
		return
	var target := Vector3(-16.0, 0, -15.5)
	var flat := Vector3(target.x - _jump_pad.global_position.x, 0, target.z - _jump_pad.global_position.z)
	player.launch(flat.normalized() * 2.6 + Vector3.UP * 13.0)
	Sfx.play_at(_jump_pad, Sfx.pump_forward(), 4.0)
	player.left_hand.pulse(0.6, 0.15)
	player.right_hand.pulse(0.6, 0.15)


# --- Bowling (left side) ---

func _build_bowling() -> void:
	var lane_x := -16.0
	var wood := LevelBuilder.color_material(Color(0.72, 0.55, 0.35), 0.35)
	var bumper := LevelBuilder.color_material(Color(0.25, 0.25, 0.3), 0.6)
	LevelBuilder.block(self, Vector3(1.6, 0.04, 17.0), Vector3(lane_x, 0.02, 6.0), wood)
	for side in [-1.0, 1.0]:
		LevelBuilder.block(self, Vector3(0.1, 0.15, 17.0), Vector3(lane_x + side * 0.85, 0.075, 6.0), bumper)
	LevelBuilder.block(self, Vector3(1.8, 0.8, 0.2), Vector3(lane_x, 0.4, -2.6), bumper)
	LevelBuilder.visual_box(self, Vector3(1.6, 0.005, 0.05), Vector3(lane_x, 0.045, 12.0), LevelBuilder.color_material(Color(0.8, 0.1, 0.1)))
	# Pins in a triangle, head pin closest to you.
	var pin_material := LevelBuilder.color_material(Color(0.95, 0.95, 0.92), 0.3)
	var stripe := LevelBuilder.color_material(Color(0.85, 0.1, 0.1), 0.4)
	for row in 4:
		for k in row + 1:
			var pos := Vector3(lane_x + (k - row * 0.5) * 0.3, 0.04 + 0.19, -0.6 - row * 0.26)
			var pin := _make_pin(pin_material, stripe)
			pin.transform = Transform3D(Basis.IDENTITY, pos)
			add_child(pin)
			_pins.append(pin)
			_pin_spots.append(pin.global_transform)
	# Balls on a rack at the throwing end.
	LevelBuilder.table(self, Vector3(lane_x + 1.9, 0, 13.0), 90.0)
	var colors := [Color(0.15, 0.2, 0.7), Color(0.6, 0.1, 0.5), Color(0.1, 0.5, 0.2)]
	for i in colors.size():
		var ball := _make_ball(0.11, 5.0, colors[i], 0.1)
		ball.position = Vector3(lane_x + 1.9, 1.02, 12.6 + i * 0.35)
		add_child(ball)
		_bowling_balls.append(ball)
	var reset := LevelBuilder.button(self, Vector3(lane_x + 1.9, 0, 14.6), "RESET\nPINS", 90.0)
	reset.connect("pressed", reset_pins)
	_pin_label = LevelBuilder.label(self, "BOWLING\nPins down: 0", Vector3(lane_x, 2.2, -2.4), 0.006, false, 48)
	_pin_label.rotation_degrees.y = 0.0


func _make_pin(material: Material, stripe: Material) -> Grabbable:
	var pin := Grabbable.new()
	pin.collision_layer = 4
	pin.collision_mask = 13
	pin.mass = 1.5
	pin.snap_to_grip_point = false
	var physics := PhysicsMaterial.new()
	physics.bounce = 0.3
	physics.friction = 0.6
	pin.physics_material_override = physics
	var shape := CylinderShape3D.new()
	shape.radius = 0.06
	shape.height = 0.38
	var collision := CollisionShape3D.new()
	collision.shape = shape
	pin.add_child(collision)
	var body := CapsuleMesh.new()
	body.radius = 0.06
	body.height = 0.38
	var visual := MeshInstance3D.new()
	visual.mesh = body
	visual.material_override = material
	pin.add_child(visual)
	var ring := CylinderMesh.new()
	ring.top_radius = 0.052
	ring.bottom_radius = 0.058
	ring.height = 0.025
	var ring_visual := MeshInstance3D.new()
	ring_visual.mesh = ring
	ring_visual.material_override = stripe
	ring_visual.position.y = 0.09
	pin.add_child(ring_visual)
	return pin


func _make_ball(radius: float, mass: float, color: Color, bounce: float) -> Grabbable:
	var ball := Grabbable.new()
	ball.collision_layer = 4
	ball.collision_mask = 13
	ball.mass = mass
	ball.continuous_cd = true
	var physics := PhysicsMaterial.new()
	physics.bounce = bounce
	physics.friction = 0.6
	ball.physics_material_override = physics
	var shape := SphereShape3D.new()
	shape.radius = radius
	var collision := CollisionShape3D.new()
	collision.shape = shape
	ball.add_child(collision)
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = LevelBuilder.color_material(color, 0.35)
	ball.add_child(visual)
	return ball


## Used by the RESET SANDBOX button.
func reset() -> void:
	reset_pins()
	_baskets = 0
	_gallery_hits = 0
	_gallery_hit_times.clear()
	if _basket_label:
		_basket_label.text = "BASKETBALL\nBaskets: 0"
	if _pin_label:
		_pin_label.text = "BOWLING\nPins down: 0"
	if _gallery_label:
		_gallery_label.text = "STEEL GALLERY\nHits: 0"


## Stands every pin back up and puts the balls back on the rack.
func reset_pins() -> void:
	for i in _pins.size():
		_put_back(_pins[i], _pin_spots[i])
	for ball in _bowling_balls:
		if not ball.is_held():
			_put_back(ball, ball.get("_spawn_transform"))
	_pins_down_best = 0


func _put_back(item: Grabbable, where: Transform3D) -> void:
	if item.is_held() and is_instance_valid(item.held_by):
		item.held_by.force_release()
		item.held_by = null
	item.freeze = false
	item.global_transform = where
	item.linear_velocity = Vector3.ZERO
	item.angular_velocity = Vector3.ZERO
	item.sleeping = false


func _count_pins() -> void:
	if _pins.is_empty() or Engine.get_physics_frames() % 15 != 0:
		return
	var down := 0
	for pin in _pins:
		if pin.global_basis.y.dot(Vector3.UP) < 0.75 or pin.is_held():
			down += 1
	if down > _pins_down_best:
		if down == 10 and _pins_down_best == 0:
			Sfx.play_at(_pin_label, Sfx.ding(), 4.0)
			_pin_label.text = "BOWLING\nSTRIKE!"
		else:
			_pin_label.text = "BOWLING\nPins down: %d" % down
		_pins_down_best = down
	elif down == 0 and _pins_down_best > 0:
		_pins_down_best = 0
		_pin_label.text = "BOWLING\nPins down: 0"


# --- Basketball (back right, on the south wall) ---

func _build_basketball() -> void:
	var hoop := Vector3(12.0, 3.05, 19.1)
	var white := LevelBuilder.color_material(Color(0.95, 0.95, 0.95), 0.5)
	var orange := LevelBuilder.color_material(Color(0.95, 0.4, 0.05), 0.5)
	var steel := LevelBuilder.color_material(Color(0.3, 0.3, 0.33), 0.5)
	LevelBuilder.block(self, Vector3(1.8, 1.05, 0.05), Vector3(hoop.x, hoop.y + 0.45, hoop.z + 0.42), white)
	LevelBuilder.visual_box(self, Vector3(0.59, 0.45, 0.01), Vector3(hoop.x, hoop.y + 0.25, hoop.z + 0.39), LevelBuilder.color_material(Color(0.8, 0.1, 0.1)))
	LevelBuilder.visual_box(self, Vector3(0.53, 0.39, 0.012), Vector3(hoop.x, hoop.y + 0.25, hoop.z + 0.388), white)
	LevelBuilder.block(self, Vector3(0.12, hoop.y + 0.9, 0.12), Vector3(hoop.x, (hoop.y + 0.9) * 0.5, hoop.z + 0.5), steel)
	# Rim: a ring of small blocks.
	var rim := StaticBody3D.new()
	rim.position = hoop
	add_child(rim)
	for i in 14:
		var angle := TAU * i / 14.0
		var piece := BoxShape3D.new()
		piece.size = Vector3(0.11, 0.02, 0.02)
		var collision := CollisionShape3D.new()
		collision.shape = piece
		collision.position = Vector3(cos(angle), 0, sin(angle)) * 0.23
		collision.rotation.y = -angle + PI * 0.5
		rim.add_child(collision)
	var torus := TorusMesh.new()
	torus.inner_radius = 0.22
	torus.outer_radius = 0.24
	var rim_visual := MeshInstance3D.new()
	rim_visual.mesh = torus
	rim_visual.material_override = orange
	rim.add_child(rim_visual)
	# Net (just for looks).
	var net_mesh := CylinderMesh.new()
	net_mesh.top_radius = 0.22
	net_mesh.bottom_radius = 0.14
	net_mesh.height = 0.4
	net_mesh.cap_top = false
	net_mesh.cap_bottom = false
	var net_material := LevelBuilder.color_material(Color(1, 1, 1, 0.35), 0.8)
	net_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var net := MeshInstance3D.new()
	net.mesh = net_mesh
	net.material_override = net_material
	net.position = Vector3(0, -0.2, 0)
	rim.add_child(net)
	# Score sensor just under the rim.
	var sensor := Area3D.new()
	sensor.collision_layer = 0
	sensor.collision_mask = 4
	sensor.position = hoop + Vector3(0, -0.22, 0)
	var sensor_shape := CylinderShape3D.new()
	sensor_shape.radius = 0.16
	sensor_shape.height = 0.1
	var sensor_collision := CollisionShape3D.new()
	sensor_collision.shape = sensor_shape
	sensor.add_child(sensor_collision)
	add_child(sensor)
	sensor.body_entered.connect(_on_basket)
	_basket_label = LevelBuilder.label(self, "BASKETBALL\nBaskets: 0", Vector3(hoop.x, hoop.y + 1.4, hoop.z + 0.38), 0.005, false, 48)
	_basket_label.rotation_degrees.y = 180.0
	# Balls on a table.
	LevelBuilder.table(self, Vector3(12.0, 0, 15.5))
	for i in 3:
		var ball := _make_ball(0.12, 0.6, Color(0.9, 0.42, 0.1), 0.75)
		ball.position = Vector3(11.6 + i * 0.4, 1.05, 15.5)
		ball.add_to_group("basketball")
		add_child(ball)


func _on_basket(body: Node3D) -> void:
	if not body.is_in_group("basketball") or (body as RigidBody3D).linear_velocity.y > 0.0:
		return
	_baskets += 1
	_basket_label.text = "BASKETBALL\nBaskets: %d" % _baskets
	Sfx.play_at(_basket_label, Sfx.ding(), 4.0)


# --- Moving target in the shooting range ---

func _build_moving_target() -> void:
	_moving_target = TARGET_SCENE.instantiate() as Node3D
	_moving_target.position = Vector3(11.25, 2.4, -19.0)
	add_child(_moving_target)
	var rail := LevelBuilder.color_material(Color(0.25, 0.25, 0.28), 0.5)
	LevelBuilder.visual_box(self, Vector3(6.5, 0.06, 0.06), Vector3(11.25, 2.78, -19.05), rail)


# --- Steel gallery (back right of the armory) ---

func _build_rifle_gallery() -> void:
	var targets := [
		{"x": 4.8, "z": -14.0, "size": 0.34, "color": Color(0.75, 0.28, 0.12)},
		{"x": 6.0, "z": -17.5, "size": 0.48, "color": Color(0.2, 0.65, 0.85)},
		{"x": 7.35, "z": -15.0, "size": 0.38, "color": Color(0.8, 0.68, 0.16)},
		{"x": 8.3, "z": -18.5, "size": 0.58, "color": Color(0.45, 0.75, 0.32)},
	]
	for target: Dictionary in targets:
		var plate := SteelPlate.new()
		plate.size = target.size
		plate.color = target.color
		plate.position = Vector3(target.x, 0.0, target.z)
		add_child(plate)
		plate.hit.connect(_on_gallery_hit)
	_gallery_label = LevelBuilder.label(self, "STEEL GALLERY\nHits: 0", Vector3(6.5, 2.7, -9.0), 0.004, false, 48)
	var reset_button := LevelBuilder.button(self, Vector3(6.5, 0.0, -8.0), "RESET\nGALLERY")
	reset_button.connect("pressed", reset_rifle_gallery)
	LevelBuilder.label(self, "STEEL GALLERY\nFour reactive plates at mixed ranges.\nReset the counter and try for a clean run.", Vector3(6.5, 1.8, -8.9), 0.0035, false, 32)


func _on_gallery_hit(plate: SteelPlate, _hit_position: Vector3) -> void:
	var key := plate.get_instance_id()
	var now := Time.get_ticks_msec()
	if now - int(_gallery_hit_times.get(key, 0)) < 400:
		return
	_gallery_hit_times[key] = now
	_gallery_hits += 1
	if _gallery_label:
		_gallery_label.text = "STEEL GALLERY\nHits: %d" % _gallery_hits


func reset_rifle_gallery() -> void:
	_gallery_hits = 0
	_gallery_hit_times.clear()
	if _gallery_label:
		_gallery_label.text = "STEEL GALLERY\nHits: 0"
