class_name PlankMode
extends Node3D
## PLANK MODE: step into the glass elevator on the side of a 120 m skyscraper. It takes you up
## to the roof, where a plank sticks out over the street. Walk the plank and jump!
## Land as close to the bullseye in the street as you can. After you land you respawn in front
## of the elevator. Your best landing is saved.
## Everything is built in code when the game starts.

const SAVE_PATH := "user://plank_mode.cfg"
const HEIGHT := 120.0
const TOWER := Vector3(16, 0, 16)
## Elevator speed (m/s).
const LIFT_SPEED := 9.0
const BULLSEYE := Vector3(0, 0, -30)

var player: XRPlayer = null
var active := false
var best := -1.0
var jumps := 0

var _sandbox_spawn: Transform3D
var _lift: AnimatableBody3D
var _lift_area: Area3D
var _gate: CollisionShape3D
var _gate_mesh: MeshInstance3D
var _lift_y := 0.0
## "bottom", "up", "top", "down"
var _lift_state := "bottom"
var _lift_wait := 0.0
var _airborne_from := -1.0
var _landed_timer := -1.0
var _board: Label3D
var _top_label: Label3D
var _land_label: Label3D


func _ready() -> void:
	add_to_group("plank_mode")
	# Carry the player after their own movement each step.
	process_physics_priority = 10
	visible = false
	_build()
	_load_best()
	_update_board("")


func enter_from_pad() -> void:
	var found := get_tree().get_first_node_in_group("player") as XRPlayer
	if found:
		enter(found)


func enter(who: XRPlayer) -> void:
	if active:
		return
	player = who
	active = true
	visible = true
	jumps = 0
	_sandbox_spawn = player.get_spawn()
	player.set_spawn(_ground_spawn())
	player.full_heal()
	player.teleport(_ground_spawn())
	_update_board("Step into the elevator and wait.\nWalk the plank and JUMP. Aim for the bullseye!")


func exit_to_sandbox() -> void:
	if not active:
		return
	active = false
	visible = false
	player.set_spawn(_sandbox_spawn)
	player.teleport(_sandbox_spawn)
	player.set_status("")


func _ground_spawn() -> Transform3D:
	# In front of the elevator, facing it.
	return Transform3D(Basis.IDENTITY, to_global(Vector3(0, 0.05, TOWER.z * 0.5 + 6.5)))


# --- Game loop ---

func _physics_process(delta: float) -> void:
	_update_lift(delta)
	if not active or player == null:
		return
	var local := to_local(player.global_position)
	# Watch the fall.
	if not player.is_on_floor() and local.y > 30.0 and _airborne_from < 0.0 and not _in_lift():
		_airborne_from = local.y
	if _airborne_from > 0.0 and player.is_on_floor() and local.y < 3.0:
		_landed(local)
	if _landed_timer > 0.0:
		_landed_timer -= delta
		if _landed_timer <= 0.0:
			player.respawn()
	# Off the roof some other way (or stuck somewhere): back to the elevator.
	if local.y < -5.0:
		player.respawn()


func _landed(local: Vector3) -> void:
	_airborne_from = -1.0
	jumps += 1
	var miss := Vector2(local.x - BULLSEYE.x, local.z - BULLSEYE.z).length()
	var points := clampi(10 - int(miss / 1.5), 0, 10)
	var record := points > 0 and (best < 0.0 or miss < best)
	if record:
		best = miss
		_save_best()
	var text := "%s  %.1f m from the centre%s" % ["BULLSEYE!" if points == 10 else ("%d points" % points if points > 0 else "Missed"), miss, "  NEW BEST!" if record else ""]
	_land_label.text = text
	_land_label.global_position = player.global_position + Vector3(0, 2.2, 0)
	_land_label.visible = true
	get_tree().create_timer(3.0).timeout.connect(func() -> void: _land_label.visible = false)
	Sfx.play_at(player, Sfx.land(), 6.0)
	if points > 0:
		Sfx.play_at(player, Sfx.ding(), 2.0)
	player.left_hand.pulse(1.0, 0.25)
	player.right_hand.pulse(1.0, 0.25)
	_landed_timer = 1.6
	_update_board(text)


func _update_board(message: String) -> void:
	var text := "PLANK MODE   Best landing: %s   Jumps: %d" % ["%.1f m" % best if best >= 0.0 else "--", jumps]
	if not message.is_empty():
		text += "\n" + message
	_board.text = text
	_top_label.text = text
	if active and player:
		player.set_status("PLANK\n%s" % ("Best %.1f m" % best if best >= 0.0 else "No landing yet"))


# --- Elevator ---

func _in_lift() -> bool:
	if player == null:
		return false
	for body in _lift_area.get_overlapping_bodies():
		if body == player:
			return true
	return false


func _update_lift(delta: float) -> void:
	var inside := active and _in_lift()
	match _lift_state:
		"bottom":
			_lift_wait = _lift_wait + delta if inside else 0.0
			if _lift_wait > 1.2:
				_set_gate(true)
				_lift_state = "up"
				Sfx.play_at(_lift, Sfx.button_click(), 0.0)
		"up":
			_lift_y = minf(_lift_y + LIFT_SPEED * delta, HEIGHT)
			if _lift_y >= HEIGHT:
				_lift_state = "top"
				_lift_wait = 0.0
				_set_gate(false)
				Sfx.play_at(_lift, Sfx.ding(), 0.0)
		"top":
			_lift_wait = 0.0 if inside else _lift_wait + delta
			if _lift_wait > 2.5:
				_set_gate(true)
				_lift_state = "down"
		"down":
			_lift_y = maxf(_lift_y - LIFT_SPEED * 3.0 * delta, 0.0)
			if _lift_y <= 0.0:
				_lift_state = "bottom"
				_lift_wait = 0.0
				_set_gate(false)
	var before := _lift.position.y
	_lift.position.y = _lift_y
	# Carry the player with the car (more reliable than moving-platform physics in VR).
	if inside and absf(_lift_y - before) > 0.0001:
		player.global_position.y = to_global(Vector3(0, _lift_y + 0.15, 0)).y
		player.velocity.y = 0.0


func _set_gate(closed: bool) -> void:
	_gate.set_deferred("disabled", not closed)
	_gate_mesh.visible = closed


# --- Building ---

func _build() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var ground := LevelBuilder.grid_material(Color(0.19, 0.19, 0.21), Color(0.27, 0.27, 0.29), 4.0)
	var glass_wall := LevelBuilder.grid_material(Color(0.26, 0.34, 0.44), Color(0.6, 0.7, 0.8), 3.0, 3.0)
	var walls: Array[ShaderMaterial] = [
		LevelBuilder.grid_material(Color(0.45, 0.47, 0.52), Color(0.3, 0.33, 0.4), 3.0, 2.0),
		LevelBuilder.grid_material(Color(0.55, 0.5, 0.44), Color(0.38, 0.34, 0.3), 3.0, 2.0),
		LevelBuilder.grid_material(Color(0.42, 0.3, 0.26), Color(0.3, 0.2, 0.17), 3.0, 2.0),
	]
	var concrete := LevelBuilder.color_material(Color(0.5, 0.5, 0.52), 0.9)
	var wood := LevelBuilder.color_material(Color(0.55, 0.38, 0.22), 0.8)
	var steel := LevelBuilder.color_material(Color(0.3, 0.32, 0.35), 0.4)
	LevelBuilder.block(self, Vector3(300, 1, 300), Vector3(0, -0.5, 0), ground)

	# The skyscraper.
	LevelBuilder.block(self, Vector3(TOWER.x, HEIGHT, TOWER.z), Vector3(0, HEIGHT * 0.5, 0), glass_wall)
	var half := TOWER.x * 0.5
	# Railings around the roof, with a gap in the south side (elevator) and the north side (plank).
	LevelBuilder.block(self, Vector3(0.3, 1.1, TOWER.z), Vector3(-(half - 0.15), HEIGHT + 0.55, 0), concrete)
	LevelBuilder.block(self, Vector3(0.3, 1.1, TOWER.z), Vector3(half - 0.15, HEIGHT + 0.55, 0), concrete)
	for side in [-1.0, 1.0]:
		for x_side in [-1.0, 1.0]:
			LevelBuilder.block(self, Vector3(half - 1.5, 1.1, 0.3), Vector3(x_side * (half * 0.5 + 0.75), HEIGHT + 0.55, side * (half - 0.15)), concrete)
	# Roof props.
	LevelBuilder.block(self, Vector3(3, 2.5, 3), Vector3(-4, HEIGHT + 1.25, -2), steel)
	LevelBuilder.cylinder(self, 1.2, 3.0, Vector3(4.5, HEIGHT + 1.5, -3), steel)

	# The plank, sticking out of the north side.
	LevelBuilder.block(self, Vector3(0.55, 0.1, 6.5), Vector3(0, HEIGHT + 0.0, -half - 2.5), wood)
	var plank_sign := LevelBuilder.label(self, "WALK THE PLANK\nand jump!", Vector3(0, HEIGHT + 2.6, -half + 1.0), 0.006, true, 48)
	plank_sign.modulate = Color(1.0, 0.85, 0.3)
	_top_label = LevelBuilder.label(self, "", Vector3(0, HEIGHT + 3.6, 2.0), 0.004, true, 48)

	# Bullseye in the street below.
	var rings := [[9.0, Color(1, 1, 1)], [7.5, Color(0.85, 0.1, 0.1)], [6.0, Color(1, 1, 1)], [4.5, Color(0.85, 0.1, 0.1)], [3.0, Color(1, 1, 1)], [1.5, Color(0.95, 0.75, 0.1)]]
	for i in rings.size():
		var ring: Array = rings[i]
		LevelBuilder.cylinder(self, ring[0], 0.02, BULLSEYE + Vector3(0, 0.01 + i * 0.004, 0), LevelBuilder.color_material(ring[1], 0.8), false)

	# Glass elevator on the south face.
	var shaft_z := half + 1.6
	for x_side in [-1.0, 1.0]:
		LevelBuilder.block(self, Vector3(0.25, HEIGHT + 3.0, 0.25), Vector3(x_side * 1.75, (HEIGHT + 3.0) * 0.5, shaft_z + 1.5), steel)
		LevelBuilder.block(self, Vector3(0.25, HEIGHT + 3.0, 0.25), Vector3(x_side * 1.75, (HEIGHT + 3.0) * 0.5, half + 0.15), steel)
	_lift = AnimatableBody3D.new()
	_lift.sync_to_physics = false
	_lift.position = Vector3(0, 0, shaft_z)
	add_child(_lift)
	_lift_part(Vector3(3.2, 0.15, 3.0), Vector3(0, 0.075, 0), steel)
	var glass := LevelBuilder.color_material(Color(0.6, 0.8, 0.9, 0.25), 0.1)
	for x_side in [-1.0, 1.0]:
		_lift_part(Vector3(0.08, 2.4, 3.0), Vector3(x_side * 1.56, 1.25, 0), glass)
	_lift_part(Vector3(3.2, 0.1, 3.0), Vector3(0, 2.5, 0), steel)
	var gate_shape := BoxShape3D.new()
	gate_shape.size = Vector3(3.2, 2.4, 0.08)
	_gate = CollisionShape3D.new()
	_gate.shape = gate_shape
	_gate.position = Vector3(0, 1.25, 1.46)
	_gate.disabled = true
	_lift.add_child(_gate)
	var gate_mesh := BoxMesh.new()
	gate_mesh.size = gate_shape.size
	_gate_mesh = MeshInstance3D.new()
	_gate_mesh.mesh = gate_mesh
	_gate_mesh.material_override = glass
	_gate_mesh.position = _gate.position
	_gate_mesh.visible = false
	_lift.add_child(_gate_mesh)
	_lift_area = Area3D.new()
	_lift_area.collision_layer = 0
	_lift_area.collision_mask = 2
	var area_shape := BoxShape3D.new()
	area_shape.size = Vector3(3.0, 2.2, 2.8)
	var area_collision := CollisionShape3D.new()
	area_collision.shape = area_shape
	area_collision.position = Vector3(0, 1.2, 0)
	_lift_area.add_child(area_collision)
	_lift.add_child(_lift_area)
	var lift_sign := LevelBuilder.label(self, "ELEVATOR\nstep in and wait", Vector3(0, 3.4, shaft_z + 1.6), 0.005, false, 48)
	lift_sign.modulate = Color(0.6, 0.9, 1.0)

	# Board and exit pad at street level.
	_board = LevelBuilder.label(self, "PLANK MODE", Vector3(-4.5, 3.0, half + 7.0), 0.004, true, 56)
	LevelBuilder.stand_pad(self, Vector3(5.0, 0.0, half + 8.0), "EXIT TO SANDBOX", 3.0).activated.connect(exit_to_sandbox)
	_land_label = LevelBuilder.label(self, "", Vector3.ZERO, 0.008, true, 64)
	_land_label.no_depth_test = true
	_land_label.modulate = Color(1.0, 0.9, 0.3)
	_land_label.top_level = true
	_land_label.visible = false

	# The city around it (kept away from the jump zone and the elevator).
	for gx in range(-140, 141, 28):
		for gz in range(-140, 141, 28):
			var p := Vector3(gx + rng.randf_range(-4, 4), 0, gz + rng.randf_range(-4, 4))
			if absf(p.x) < 26.0 and p.z > -60.0 and p.z < 30.0:
				continue
			var h := rng.randf_range(12.0, 90.0) if Vector2(p.x, p.z).length() > 60.0 else rng.randf_range(8.0, 40.0)
			var w := rng.randf_range(10.0, 18.0)
			var d := rng.randf_range(10.0, 18.0)
			LevelBuilder.block(self, Vector3(w, h, d), Vector3(p.x, h * 0.5, p.z), walls[rng.randi() % walls.size()])
	# Parked cars in the street.
	var car := LevelBuilder.color_material(Color(0.6, 0.15, 0.12), 0.4)
	for i in 8:
		var x := -14.0 if i % 2 == 0 else 14.0
		LevelBuilder.block(self, Vector3(1.8, 1.4, 4.2), Vector3(x, 0.7, -50.0 + i * 9.0), car)


func _lift_part(size: Vector3, pos: Vector3, material: Material) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = pos
	_lift.add_child(collision)
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = material
	visual.position = pos
	_lift.add_child(visual)


func _load_best() -> void:
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) == OK:
		best = float(config.get_value("plank", "best", -1.0))


func _save_best() -> void:
	var config := ConfigFile.new()
	config.set_value("plank", "best", best)
	config.save(SAVE_PATH)
