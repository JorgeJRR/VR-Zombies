class_name BankChaseMode
extends Node3D
## Armored truck chase. The truck drives down an endless highway through traffic with police on
## its tail. You stand in the roof hatch, facing backwards, on a minigun.
## - Police cars drive themselves: they weave around traffic, catch up, pull alongside and ram.
## - Shoot a driver (behind the windscreen) and that car loses control and crashes. Shoot out
##   tyres: one flat pulls the car to that side and slows it, two flats spin it out.
##   Police that hit traffic or the barrier spin out too.
## - Every ram damages the truck. When the truck is wrecked the run is over.
## - The minigun spins up before it fires and overheats if you hold the trigger too long.
## VR: point with either hand and pull its trigger. PC: aim with the mouse, hold left click.
## RESTART and EXIT buttons sit next to the gun (PC: look at one and press E, or R / Escape).

const WORLD_POSITION := Vector3(-1500.0, 0.0, -1500.0)
const LANES := [-5.25, -1.75, 1.75, 5.25]
const ROAD_EDGE := 6.2
const SEGMENT_LENGTH := 40.0
const SEGMENT_COUNT := 12
const TRUCK_SPEED := 24.0
const TRUCK_MAX_HEALTH := 100.0
## Truck size (half width, half length) and car size, for collisions.
const TRUCK_HALF := Vector2(1.35, 3.3)
const CAR_HALF := Vector2(1.0, 2.25)
const FIRE_INTERVAL := 0.065
const SPIN_UP_TIME := 0.4
## Seconds of non-stop fire before the minigun overheats.
const HEAT_TIME := 7.0
const MAX_TRAFFIC := 8
## Everything is shifted back towards the start every so often, so numbers stay small.
const REBASE_DISTANCE := 1200.0
## Gunner's eyes and the gun, in truck space (the truck drives towards -Z).
const SEAT := Vector3(0.0, 3.3, 1.3)
const GUN_PIVOT := Vector3(0.0, 2.98, 2.05)

var player: XRPlayer
var active := false
## "running" or "wrecked".
var state := "idle"
var elapsed := 0.0
var score := 0
var truck_health := TRUCK_MAX_HEALTH

var _world_root: Node3D
var _segments: Array[Node3D] = []
var _ground: Node3D
var _truck_root: Node3D
var _truck_body: Node3D
var _seat: Node3D
var _gun_yaw: Node3D
var _gun_pitch: Node3D
var _barrels: Node3D
var _muzzle: Node3D
var _flash: OmniLight3D
var _flash_mesh: MeshInstance3D
var _hud: Label3D
var _banner: Label3D
var _aim: TurretAim
var _truck_z := 0.0
var _truck_x: float = LANES[1]
var _truck_lane := 1
var _truck_speed := TRUCK_SPEED
var _truck_yaw := 0.0
var _lane_timer := 5.0
var _shake := 0.0
var _cars: Array[Dictionary] = []
var _police_timer := 3.0
var _traffic_timer := 0.5
var _fire_timer := 0.0
var _spin := 0.0
var _heat := 0.0
var _overheated := false
var _shots := 0
var _message := ""
var _message_timer := 0.0
var _sandbox_spawn := Transform3D.IDENTITY
var _menu_was_down := false
var _rng := RandomNumberGenerator.new()
var _tracers: Array[Dictionary] = []
var _materials := {}
var _whine: AudioStreamPlayer3D
var _engine_audio: AudioStreamPlayer
var _road_audio: AudioStreamPlayer
var _siren_clock := 0.0
var _hud_timer := 0.0
static var _siren_stream: AudioStreamWAV


func _ready() -> void:
	add_to_group("bank_chase")
	visible = false
	_rng.randomize()


func enter_from_pad() -> void:
	var found := get_tree().get_first_node_in_group("player") as XRPlayer
	if found:
		attach(found)


## Attach this mode to a player after adding it to the active scene tree.
func attach(who: XRPlayer) -> void:
	if active or who == null:
		return
	player = who
	active = true
	visible = true
	_sandbox_spawn = player.get_spawn()
	_menu_was_down = false
	# Built at its own spot far from the sandbox and the other modes.
	global_transform = Transform3D(Basis.IDENTITY, WORLD_POSITION)
	_start_run()


## Restore the player and remove everything created by this mode.
func exit_mode() -> void:
	if not active:
		return
	active = false
	state = "idle"
	if is_instance_valid(player):
		if player.seat == _seat:
			player.stand_up(_sandbox_spawn)
		player.set_status("")
		player.set_spawn(_sandbox_spawn)
		player.teleport(_sandbox_spawn)
	_clear_world()
	visible = false
	player = null


func cleanup() -> void:
	exit_mode()


func exit_to_sandbox() -> void:
	exit_mode()


## Start a fresh run without leaving the mode.
func restart() -> void:
	if active:
		_start_run()


func _start_run() -> void:
	_clear_world()
	state = "running"
	elapsed = 0.0
	score = 0
	truck_health = TRUCK_MAX_HEALTH
	_truck_z = 0.0
	_truck_lane = 1
	_truck_x = LANES[_truck_lane]
	_truck_speed = TRUCK_SPEED
	_truck_yaw = 0.0
	_lane_timer = 5.0
	_police_timer = 3.0
	_traffic_timer = 0.5
	_spin = 0.0
	_heat = 0.0
	_overheated = false
	_shake = 0.0
	_message = ""
	_world_root = Node3D.new()
	_world_root.name = "BankChaseWorld"
	add_child(_world_root)
	_build_road()
	_build_truck()
	_build_audio()
	_aim = TurretAim.new()
	_aim.name = "Aim"
	_world_root.add_child(_aim)
	for i in 4:
		_spawn_traffic(_truck_z - _rng.randf_range(40.0, 220.0))
	_place_truck()
	player.sit_in(_seat)
	player.set_status("")
	_show_message("POLICE ARE COMING! SHOOT DRIVERS OR TYRES", 4.0)


func _clear_world() -> void:
	if is_instance_valid(player) and player.seat != null and player.seat == _seat:
		# Keep the player seated somewhere safe while the old truck goes away.
		player.seat = null
	if is_instance_valid(_world_root):
		_world_root.free()
	_world_root = null
	_segments.clear()
	_cars.clear()
	_tracers.clear()
	_seat = null
	_aim = null


func _physics_process(delta: float) -> void:
	if not active or not is_instance_valid(_world_root):
		return
	var menu_down := Input.is_key_pressed(KEY_ESCAPE)
	if not player.desktop_mode:
		menu_down = player.left_hand.is_button_pressed("menu_button")
	if menu_down and not _menu_was_down:
		exit_mode()
		return
	_menu_was_down = menu_down
	_siren_clock += delta
	_message_timer -= delta
	if state == "running":
		elapsed += delta
		_police_timer -= delta
		if _police_timer <= 0.0 and _police_count() < _max_police():
			_spawn_police()
			_police_timer = maxf(2.5, 8.0 - elapsed * 0.05) * _rng.randf_range(0.8, 1.2)
		_traffic_timer -= delta
		if _traffic_timer <= 0.0 and _traffic_count() < MAX_TRAFFIC:
			_spawn_traffic(_truck_z - _rng.randf_range(170.0, 230.0))
			_traffic_timer = _rng.randf_range(1.5, 4.0)
	_drive_truck(delta)
	for car in _cars:
		_drive_car(car, delta)
	_resolve_collisions()
	_remove_far_cars()
	_recycle_road()
	_update_gun(delta)
	_update_tracers(delta)
	_update_sirens()
	_update_audio()
	if _truck_z < -REBASE_DISTANCE:
		_rebase()
	_hud_timer -= delta
	if _hud_timer <= 0.0:
		_hud_timer = 0.1
		_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	var key := event as InputEventKey
	if key and key.pressed and not key.echo:
		if key.physical_keycode == KEY_R:
			restart()
		elif key.physical_keycode == KEY_ESCAPE:
			exit_mode()


# --- The truck ---

func _drive_truck(delta: float) -> void:
	if state == "wrecked":
		_truck_speed = move_toward(_truck_speed, 0.0, 7.0 * delta)
	else:
		# Pick a lane: move over when traffic blocks the way ahead, and now and then anyway.
		_lane_timer -= delta
		var blocked: Variant = _traffic_ahead(_truck_x, _truck_z, 45.0)
		if blocked != null or _lane_timer <= 0.0:
			var choices: Array[int] = []
			for lane in [_truck_lane - 1, _truck_lane + 1]:
				if lane >= 0 and lane < LANES.size() and _traffic_ahead(LANES[lane], _truck_z + 8.0, 50.0) == null:
					choices.append(lane)
			if not choices.is_empty():
				_truck_lane = choices[_rng.randi_range(0, choices.size() - 1)]
			_lane_timer = _rng.randf_range(6.0, 12.0)
		var wanted_speed := TRUCK_SPEED
		var ahead: Variant = _traffic_ahead(_truck_x, _truck_z, 25.0)
		if ahead != null:
			wanted_speed = minf(wanted_speed, float(ahead.speed))
		_truck_speed = move_toward(_truck_speed, wanted_speed, 5.0 * delta)
	var lateral := clampf((LANES[_truck_lane] - _truck_x) * 0.8, -3.0, 3.0)
	if state == "wrecked":
		lateral = 0.0
	_truck_yaw = lerpf(_truck_yaw, -asin(clampf(lateral / maxf(_truck_speed, 5.0), -0.3, 0.3)), clampf(delta * 3.0, 0.0, 1.0))
	_truck_x += -sin(_truck_yaw) * _truck_speed * delta
	_truck_z -= cos(_truck_yaw) * _truck_speed * delta
	_truck_x = clampf(_truck_x, -ROAD_EDGE + 0.5, ROAD_EDGE - 0.5)
	_shake = maxf(_shake - delta * 2.0, 0.0)
	_place_truck()


func _place_truck() -> void:
	_truck_root.position = Vector3(_truck_x, 0.0, _truck_z)
	_truck_root.rotation.y = _truck_yaw
	# A little lean in the turns, and a jolt when you get rammed.
	var jolt := sin(_siren_clock * 47.0) * _shake * 0.03
	_truck_body.rotation = Vector3(jolt * 0.5, 0.0, _truck_yaw * 0.25 + jolt)
	if is_instance_valid(_ground):
		_ground.position.z = _truck_z


func _traffic_ahead(x: float, z: float, distance: float) -> Variant:
	var nearest: Variant = null
	var best := distance
	for car in _cars:
		if bool(car.police) or car.state != "drive":
			continue
		var gap: float = z - float(car.z)
		if gap > 0.0 and gap < best and absf(float(car.x) - x) < 2.6:
			best = gap
			nearest = car
	return nearest


# --- Cars ---

func _police_count() -> int:
	var count := 0
	for car in _cars:
		if bool(car.police) and car.state == "chase":
			count += 1
	return count


func _traffic_count() -> int:
	var count := 0
	for car in _cars:
		if not bool(car.police):
			count += 1
	return count


func _max_police() -> int:
	return mini(2 + int(elapsed / 25.0), 7)


func _spawn_police() -> void:
	var lane: int = _rng.randi_range(0, LANES.size() - 1)
	var car := _new_car(true, LANES[lane], _truck_z + _rng.randf_range(90.0, 120.0), _truck_speed + 8.0)
	car.slot = -1.0 if _rng.randf() < 0.5 else 1.0
	car.aggression = _rng.randf_range(0.8, 1.2) + minf(elapsed / 200.0, 0.6)


func _spawn_traffic(z: float) -> void:
	var lane: int = _rng.randi_range(0, LANES.size() - 1)
	for car in _cars:
		if absf(float(car.z) - z) < 14.0 and absf(float(car.x) - LANES[lane]) < 2.0:
			return
	_new_car(false, LANES[lane], z, _rng.randf_range(13.0, 18.0))


func _new_car(police: bool, x: float, z: float, speed: float) -> Dictionary:
	var node := Node3D.new()
	node.name = "PoliceCar" if police else "TrafficCar"
	_world_root.add_child(node)
	var body := Node3D.new()
	node.add_child(body)
	var data := {
		"node": node, "body": body, "police": police, "x": x, "z": z, "yaw": 0.0, "speed": speed,
		"cruise": speed, "state": "chase" if police else "drive", "slot": 1.0, "aggression": 1.0,
		"ram_cooldown": 1.5, "spin_rate": 0.0, "pull": 0.0, "grip": 1.0, "drift": 0.0,
		"tires": {"left_front": 30.0, "right_front": 30.0, "left_rear": 30.0, "right_rear": 30.0},
		"wheels": {}, "lights": [], "siren": null,
	}
	_build_car_model(data)
	_cars.append(data)
	_place_car(data)
	return data


func _drive_car(car: Dictionary, delta: float) -> void:
	match String(car.state):
		"chase":
			_police_ai(car, delta)
		"drive":
			_traffic_ai(car, delta)
		"no_driver":
			# Nobody at the wheel: it drifts off to one side until it hits something.
			car.yaw = move_toward(float(car.yaw), float(car.drift) * 0.3, 0.6 * delta)
			car.speed = move_toward(float(car.speed), 0.0, 3.0 * delta)
		"spin":
			car.yaw = float(car.yaw) + float(car.spin_rate) * delta
			car.spin_rate = move_toward(float(car.spin_rate), 0.0, 2.5 * delta)
			car.speed = move_toward(float(car.speed), 0.0, 11.0 * delta)
		"wreck":
			car.speed = move_toward(float(car.speed), 0.0, 14.0 * delta)
	var speed := float(car.speed)
	var yaw := float(car.yaw)
	car.x = float(car.x) - sin(yaw) * speed * delta
	car.z = float(car.z) - cos(yaw) * speed * delta
	car.ram_cooldown = float(car.ram_cooldown) - delta
	# The barriers along the road.
	if absf(float(car.x)) > ROAD_EDGE:
		car.x = signf(float(car.x)) * ROAD_EDGE
		if car.state == "no_driver" or (car.state == "chase" and absf(yaw) > 0.25):
			_crash_car(car, "HIT THE BARRIER", 60)
		else:
			car.yaw = yaw * 0.5
	_place_car(car)


## Police driving: catch up, weave through traffic, pull alongside the truck and ram it.
func _police_ai(car: Dictionary, delta: float) -> void:
	var behind: float = float(car.z) - _truck_z
	var side: float = car.slot
	var wanted_x: float
	var wanted_gap: float
	if state == "wrecked":
		# Box the truck in once it's stopped.
		wanted_x = _truck_x + side * 2.8
		wanted_gap = 4.0 + absf(side) * 2.0
	elif float(car.ram_cooldown) > 0.0:
		# Back off after a ram, then try again.
		wanted_x = _truck_x + side * 3.6
		wanted_gap = 10.0
	elif behind > 14.0:
		wanted_x = _truck_x + side * 3.3
		wanted_gap = 5.0
	else:
		# Alongside the back half of the truck, then swerve into it.
		wanted_gap = 1.5
		wanted_x = _truck_x + side * (1.9 if absf(behind - wanted_gap) < 3.0 else 3.0)
	# A flat tyre pulls the car to one side.
	wanted_x += float(car.pull) * 2.5
	var limit := 99.0
	# Steer around traffic and other police ahead.
	for other in _cars:
		if is_same(other, car) or other.state == "wreck":
			continue
		var ahead: float = float(car.z) - float(other.z)
		if ahead > 0.0 and ahead < 18.0 and absf(float(other.x) - float(car.x)) < 2.4:
			var dodge := 1.0 if float(car.x) >= float(other.x) else -1.0
			if absf(float(other.x) + dodge * 3.5) > ROAD_EDGE - 0.3:
				dodge = -dodge
			wanted_x = float(other.x) + dodge * 3.5
			if ahead < 8.0:
				limit = float(other.speed)
	# Pick a new side if the truck pins this one against the barrier.
	if absf(_truck_x + side * 3.0) > ROAD_EDGE:
		car.slot = -side
	wanted_x = clampf(wanted_x, -ROAD_EDGE + 0.8, ROAD_EDGE - 0.8)
	var wanted_speed := _truck_speed + clampf((behind - wanted_gap) * 0.9 * float(car.aggression), -8.0, 16.0)
	wanted_speed = minf(wanted_speed * float(car.grip), limit if limit < 99.0 else 999.0)
	var accel := 7.0 if wanted_speed > float(car.speed) else 11.0
	car.speed = move_toward(float(car.speed), wanted_speed, accel * delta)
	_steer(car, wanted_x, delta, 1.8)


## Traffic keeps to its lane and brakes for cars in front.
func _traffic_ai(car: Dictionary, delta: float) -> void:
	var wanted_speed := float(car.cruise)
	for other in _cars:
		if is_same(other, car):
			continue
		var ahead: float = float(car.z) - float(other.z)
		if ahead > 0.0 and ahead < 14.0 and absf(float(other.x) - float(car.x)) < 2.2:
			wanted_speed = minf(wanted_speed, float(other.speed) - 1.0)
	car.speed = move_toward(float(car.speed), maxf(wanted_speed, 0.0), 6.0 * delta)
	var lane_x: float = LANES[0]
	for lane: float in LANES:
		if absf(lane - float(car.x)) < absf(lane_x - float(car.x)):
			lane_x = lane
	_steer(car, lane_x, delta, 1.0)


func _steer(car: Dictionary, wanted_x: float, delta: float, turn_rate: float) -> void:
	var lateral := clampf((wanted_x - float(car.x)) * 1.1, -6.0, 6.0)
	var wanted_yaw := -asin(clampf(lateral / maxf(float(car.speed), 4.0), -0.4, 0.4))
	car.yaw = move_toward(float(car.yaw), wanted_yaw, turn_rate * delta)


func _place_car(car: Dictionary) -> void:
	var node := car.node as Node3D
	if not is_instance_valid(node):
		return
	node.position = Vector3(float(car.x), 0.0, float(car.z))
	node.rotation.y = float(car.yaw)
	var body := car.body as Node3D
	body.rotation.z = clampf(float(car.yaw) * 0.3, -0.08, 0.08) if car.state != "spin" else 0.0
	for wheel: Node3D in (car.wheels as Dictionary).values():
		if is_instance_valid(wheel):
			wheel.rotate_object_local(Vector3.UP, -float(car.speed) * 0.016)


func _resolve_collisions() -> void:
	# Cars against the truck.
	for car in _cars:
		var dx: float = float(car.x) - _truck_x
		var dz: float = float(car.z) - _truck_z
		if absf(dx) >= TRUCK_HALF.x + CAR_HALF.x or absf(dz) >= TRUCK_HALF.y + CAR_HALF.y:
			continue
		var push_side := absf(dz) < TRUCK_HALF.y + CAR_HALF.y - 1.2
		if push_side:
			car.x = _truck_x + signf(dx) * (TRUCK_HALF.x + CAR_HALF.x + 0.05)
			car.yaw = float(car.yaw) * -0.4
		elif dz > 0.0:
			car.z = _truck_z + TRUCK_HALF.y + CAR_HALF.y + 0.05
			car.speed = minf(float(car.speed), _truck_speed - 2.0)
		else:
			car.z = _truck_z - TRUCK_HALF.y - CAR_HALF.y - 0.05
			car.speed = maxf(float(car.speed), _truck_speed + 2.0)
		if bool(car.police) and car.state == "chase" and float(car.ram_cooldown) <= 0.0 and state == "running":
			car.ram_cooldown = _rng.randf_range(2.2, 3.5)
			var damage := 9.0 + float(car.aggression) * 4.0
			truck_health = maxf(truck_health - damage, 0.0)
			_shake = 1.0
			_truck_x -= signf(dx) * 0.35 if push_side else 0.0
			Sfx.play_at(_truck_root, CarSfx.crash(), -2.0)
			_pulse_hands(0.8, 0.15)
			_show_message("RAMMED! TRUCK %d%%" % int(truck_health), 1.5)
			if truck_health <= 0.0:
				_wreck_truck()
		elif not bool(car.police) and car.state == "drive":
			# The heavy truck shoves traffic out of the way.
			_crash_car(car, "", 0)
	# Cars against each other: police that hit something spin out.
	for i in _cars.size():
		for j in range(i + 1, _cars.size()):
			var a := _cars[i]
			var b := _cars[j]
			var dx: float = float(a.x) - float(b.x)
			var dz: float = float(a.z) - float(b.z)
			if absf(dx) >= CAR_HALF.x * 2.0 or absf(dz) >= CAR_HALF.y * 2.0:
				continue
			var impact := absf(float(a.speed) - float(b.speed))
			var overlap_x := CAR_HALF.x * 2.0 - absf(dx)
			a.x = float(a.x) + signf(dx) * overlap_x * 0.5
			b.x = float(b.x) - signf(dx) * overlap_x * 0.5
			if impact > 4.0 or a.state != "chase" and b.state != "chase":
				for car: Dictionary in [a, b]:
					if car.state == "chase":
						_crash_car(car, "POLICE CRASHED", 75)
					elif car.state == "drive" and impact > 4.0:
						_crash_car(car, "", 0)


func _crash_car(car: Dictionary, message: String, points: int) -> void:
	if car.state == "spin" or car.state == "wreck":
		return
	var was_police: bool = car.state == "chase" or car.state == "no_driver"
	car.state = "spin"
	car.spin_rate = _rng.randf_range(2.5, 5.0) * (1.0 if _rng.randf() < 0.5 else -1.0)
	_siren(car, false)
	if is_instance_valid(car.node):
		Sfx.play_at(car.node as Node3D, CarSfx.crash(), -4.0)
	if was_police and points > 0 and state == "running":
		score += points
		_show_message("%s  +%d" % [message, points], 1.5)
	get_tree().create_timer(2.5).timeout.connect(func() -> void:
		if car.state == "spin":
			car.state = "wreck")


func _remove_far_cars() -> void:
	var i := _cars.size() - 1
	while i >= 0:
		var car := _cars[i]
		var offset: float = float(car.z) - _truck_z
		if offset > 170.0 or offset < -260.0:
			if is_instance_valid(car.node):
				(car.node as Node3D).queue_free()
			_cars.remove_at(i)
		i -= 1


# --- Shooting ---

func _update_gun(delta: float) -> void:
	if not is_instance_valid(_gun_yaw) or not is_instance_valid(_aim):
		return
	var ray := _aim.aim_ray(player)
	var origin: Vector3 = ray[0]
	var direction: Vector3 = (ray[1] as Vector3).normalized()
	var aim_hit := _ray_targets(origin, direction, 260.0)
	var aim_point: Vector3 = aim_hit.position if not aim_hit.is_empty() else _ground_point(origin, direction, 260.0)
	# Turn the gun towards the aim point (it can only cover the back of the truck).
	var to_point := aim_point - _gun_yaw.global_position
	var truck_basis := _truck_root.global_basis
	var local := truck_basis.inverse() * to_point
	var yaw := clampf(atan2(local.x, local.z), deg_to_rad(-115.0), deg_to_rad(115.0))
	var pitch := clampf(atan2(local.y, Vector2(local.x, local.z).length()), deg_to_rad(-35.0), deg_to_rad(30.0))
	_gun_yaw.rotation = Vector3(0.0, yaw + PI, 0.0)
	_gun_pitch.rotation = Vector3(pitch, 0.0, 0.0)
	# The dot shows where the barrel really points (it can't turn past its limits).
	var barrel := -_gun_pitch.global_basis.z
	var muzzle := _muzzle.global_position
	var gun_hit := _ray_targets(muzzle, barrel, 260.0)
	aim_point = gun_hit.position if not gun_hit.is_empty() else _ground_point(muzzle, barrel, 260.0)
	_aim.show_aim(muzzle, aim_point, player.camera.global_position)

	var wants_fire := _aim.fire_held(player) and state == "running"
	_spin = move_toward(_spin, 1.0 if wants_fire else 0.0, delta / SPIN_UP_TIME * (1.0 if wants_fire else 0.5))
	_barrels.rotate_object_local(Vector3.BACK, _spin * 45.0 * delta)
	_fire_timer -= delta
	var firing := wants_fire and _spin >= 0.99 and not _overheated
	if firing:
		_heat = minf(_heat + delta / HEAT_TIME, 1.0)
		if _heat >= 1.0:
			_overheated = true
			Sfx.play_at(_muzzle, Sfx.dry_click(), 0.0)
			_show_message("OVERHEATED! LET IT COOL", 2.0)
		while _fire_timer <= 0.0:
			_fire_timer += FIRE_INTERVAL
			_fire_round(aim_point)
	else:
		_fire_timer = maxf(_fire_timer, 0.0)
		_heat = maxf(_heat - delta * (0.22 if _overheated else 0.3), 0.0)
		if _overheated and _heat <= 0.35:
			_overheated = false
	_flash.light_energy = move_toward(_flash.light_energy, 0.0, delta * 60.0)
	_flash_mesh.visible = _flash.light_energy > 1.5


func _fire_round(aim_point: Vector3) -> void:
	_shots += 1
	var muzzle := _muzzle.global_position
	var direction := (aim_point - muzzle).normalized()
	var spread := deg_to_rad(0.7)
	var side := direction.cross(Vector3.UP).normalized()
	direction = direction.rotated(Vector3.UP, _rng.randf_range(-spread, spread))
	if side.length() > 0.1:
		direction = direction.rotated(side, _rng.randf_range(-spread, spread)).normalized()
	var hit := _ray_targets(muzzle, direction, 260.0)
	var end: Vector3 = hit.position if not hit.is_empty() else _ground_point(muzzle, direction, 260.0)
	if not hit.is_empty():
		var area := hit.collider as Area3D
		_damage_car(area.get_meta("car") as Dictionary, String(area.get_meta("part")), end)
	else:
		_impact_flash(end, Color(1.0, 0.75, 0.4), 0.15)
	if _shots % 2 == 0:
		_spawn_tracer(muzzle, end)
	Sfx.play_at(_muzzle, Sfx.gunshot("smg"), -5.0, 0.07)
	_flash.light_energy = 6.0
	_flash_mesh.scale = Vector3(1.0, 1.0, _rng.randf_range(1.5, 3.0))
	var hand := _aim.aiming_hand(player)
	if hand:
		hand.pulse(0.25, 0.03)


func _ray_targets(origin: Vector3, direction: Vector3, distance: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * distance, 16)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	return get_world_3d().direct_space_state.intersect_ray(query)


## Where a ray meets the road (or a point far away if it points at the sky).
func _ground_point(origin: Vector3, direction: Vector3, distance: float) -> Vector3:
	var ground_y := global_position.y
	if direction.y < -0.001:
		var t := (ground_y - origin.y) / direction.y
		if t < distance:
			return origin + direction * t
	return origin + direction * distance


func _damage_car(car: Dictionary, part: String, at: Vector3) -> void:
	if not _cars.has(car):
		return
	if part == "driver":
		_impact_flash(at, Color(0.8, 0.05, 0.03), 0.25)
		if car.state == "chase":
			car.state = "no_driver"
			car.drift = 1.0 if _rng.randf() < 0.5 else -1.0
			_siren(car, false)
			Sfx.play_at(car.node as Node3D, Sfx.impact_flesh(), 0.0)
			score += 150
			_show_message("DRIVER DOWN  +150", 1.5)
		return
	if part.begins_with("tire_"):
		var wheel := part.trim_prefix("tire_")
		var tires: Dictionary = car.tires
		if float(tires.get(wheel, 0.0)) <= 0.0:
			return
		tires[wheel] = float(tires[wheel]) - 12.0
		_impact_flash(at, Color(0.9, 0.9, 0.85), 0.15)
		if float(tires[wheel]) > 0.0:
			return
		# Flat: it sags, pulls to that side and slows the car.
		var visual := (car.wheels as Dictionary).get(wheel) as Node3D
		if is_instance_valid(visual):
			visual.scale = Vector3(1.0, 1.0, 0.6)
			visual.position.y -= 0.12
		Sfx.play_at(car.node as Node3D, Sfx.impact_hard(), 2.0)
		var flats := 0
		var pull := 0.0
		for key: String in tires:
			if float(tires[key]) <= 0.0:
				flats += 1
				pull += -1.0 if key.begins_with("left") else 1.0
		car.pull = pull * 0.6
		car.grip = maxf(1.0 - flats * 0.3, 0.3)
		if car.state == "chase":
			if flats >= 2:
				_crash_car(car, "SPUN OUT", 100)
			else:
				score += 25
				_show_message("TYRE OUT  +25", 1.0)
		return
	# Body hits just spark.
	_impact_flash(at, Color(1.0, 0.85, 0.5), 0.12)
	if _rng.randf() < 0.3:
		Sfx.play_at(car.node as Node3D, Sfx.steel_ping(), -14.0, 0.15)


func _impact_flash(at: Vector3, color: Color, size: float) -> void:
	var spark := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = size
	mesh.height = size * 2.0
	mesh.radial_segments = 8
	mesh.rings = 4
	spark.mesh = mesh
	spark.material_override = _material(color, 0.5, 3.0, true)
	spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world_root.add_child(spark)
	spark.global_position = at
	_tracers.append({"node": spark, "time": 0.06})


func _spawn_tracer(start: Vector3, finish: Vector3) -> void:
	var tracer := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.025, 0.025, 1.0)
	tracer.mesh = mesh
	tracer.material_override = _material(Color(1.0, 0.8, 0.35), 0.5, 4.0, true)
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world_root.add_child(tracer)
	var length := start.distance_to(finish)
	if length < 0.1:
		tracer.queue_free()
		return
	tracer.global_transform = Transform3D(Basis.looking_at(finish - start, Vector3.UP).scaled_local(Vector3(1.0, 1.0, length)), (start + finish) * 0.5)
	_tracers.append({"node": tracer, "time": 0.05})


func _update_tracers(delta: float) -> void:
	var i := _tracers.size() - 1
	while i >= 0:
		var tracer: Dictionary = _tracers[i]
		tracer.time = float(tracer.time) - delta
		if float(tracer.time) <= 0.0:
			if is_instance_valid(tracer.node):
				(tracer.node as Node3D).queue_free()
			_tracers.remove_at(i)
		i -= 1


func _wreck_truck() -> void:
	state = "wrecked"
	_show_message("", 0.0)
	Sfx.play_at(_truck_root, Sfx.explosion(), -6.0)


func _pulse_hands(strength: float, seconds: float) -> void:
	if player and not player.desktop_mode:
		player.left_hand.pulse(strength, seconds)
		player.right_hand.pulse(strength, seconds)


func _show_message(text: String, seconds: float) -> void:
	_message = text
	_message_timer = seconds


func _update_hud() -> void:
	if not is_instance_valid(_hud):
		return
	var bars := int(round(truck_health / TRUCK_MAX_HEALTH * 10.0))
	var heat_bars := int(round(_heat * 10.0))
	var time_text := "%d:%02d" % [int(elapsed) / 60, int(elapsed) % 60]
	_hud.text = "SCORE %d   TIME %s\nTRUCK [%s%s]\nGUN HEAT [%s%s]%s\nPOLICE %d" % [
		score, time_text, "|".repeat(bars), ".".repeat(10 - bars),
		"|".repeat(heat_bars), ".".repeat(10 - heat_bars), "  HOT!" if _overheated else "",
		_police_count()]
	_hud.modulate = Color(1.0, 0.45, 0.35) if truck_health < 30.0 else Color(0.85, 1.0, 0.85)
	if state == "wrecked":
		_banner.text = "TRUCK WRECKED\nSCORE %d   TIME %s\nPress RESTART" % [score, time_text]
	else:
		_banner.text = _message if _message_timer > 0.0 else ""
	player.set_status("BANK CHASE  %s\nSCORE %d\nTRUCK %d%%" % [time_text, score, int(truck_health)])


# --- Road ---

func _build_road() -> void:
	var grass := _material(Color(0.24, 0.32, 0.2), 0.95)
	_ground = Node3D.new()
	_ground.name = "Ground"
	_world_root.add_child(_ground)
	_box(_ground, Vector3(700.0, 0.2, 700.0), Vector3(0.0, -0.25, 0.0), grass)
	for i in SEGMENT_COUNT:
		var segment := _build_segment(i)
		segment.position.z = _truck_z + 100.0 - i * SEGMENT_LENGTH
		_segments.append(segment)


func _build_segment(index: int) -> Node3D:
	var segment := Node3D.new()
	segment.name = "RoadSegment%d" % index
	_world_root.add_child(segment)
	var half := SEGMENT_LENGTH * 0.5
	_box(segment, Vector3(15.0, 0.2, SEGMENT_LENGTH), Vector3(0.0, -0.1, 0.0), _material(Color(0.13, 0.14, 0.15), 0.9))
	_box(segment, Vector3(4.0, 0.18, SEGMENT_LENGTH), Vector3(-9.5, -0.08, 0.0), _material(Color(0.4, 0.4, 0.38), 0.9))
	_box(segment, Vector3(4.0, 0.18, SEGMENT_LENGTH), Vector3(9.5, -0.08, 0.0), _material(Color(0.4, 0.4, 0.38), 0.9))
	var white := _material(Color(0.88, 0.88, 0.84), 0.8)
	for x in [-3.5, 0.0, 3.5]:
		for z in [-half + 4.0, -half + 16.0, -half + 28.0]:
			_box(segment, Vector3(0.15, 0.02, 4.0), Vector3(x, 0.005, z), white)
	for side in [-1.0, 1.0]:
		_box(segment, Vector3(0.15, 0.02, SEGMENT_LENGTH), Vector3(side * 6.9, 0.005, 0.0), white)
		# Concrete barrier and a street lamp.
		_box(segment, Vector3(0.35, 0.85, SEGMENT_LENGTH), Vector3(side * 7.4, 0.42, 0.0), _material(Color(0.6, 0.6, 0.57), 0.85))
		_box(segment, Vector3(0.15, 7.0, 0.15), Vector3(side * 7.8, 3.5, -half + 6.0), _material(Color(0.3, 0.32, 0.33), 0.5))
		_box(segment, Vector3(1.6, 0.12, 0.3), Vector3(side * 7.1, 7.0, -half + 6.0), _material(Color(0.3, 0.32, 0.33), 0.5))
		_box(segment, Vector3(0.5, 0.08, 0.25), Vector3(side * 6.5, 6.92, -half + 6.0), _material(Color(1.0, 0.92, 0.7), 0.4, 2.0))
		# Buildings set back from the road.
		var z := -half
		while z < half - 4.0:
			var depth := _rng.randf_range(10.0, 18.0)
			depth = minf(depth, half - z)
			var width := _rng.randf_range(10.0, 18.0)
			var height := _rng.randf_range(8.0, 34.0)
			var shade := _rng.randf()
			var color := Color(0.42, 0.42, 0.44).lerp(Color(0.55, 0.45, 0.36), shade)
			_box(segment, Vector3(width, height, depth - 1.5), Vector3(side * (13.0 + width * 0.5), height * 0.5 - 0.2, z + depth * 0.5),
					_material(color.darkened(_rng.randf() * 0.25), 0.85))
			# Rows of lit and dark windows facing the road.
			var window_material := _material(Color(0.95, 0.85, 0.55), 0.4, 1.2) if _rng.randf() < 0.4 else _material(Color(0.15, 0.2, 0.25), 0.2)
			for floor_y in range(3, mini(int(height) - 1, 16), 5):
				_box(segment, Vector3(0.05, 1.3, depth - 3.0), Vector3(side * 12.98, float(floor_y), z + depth * 0.5), window_material)
			z += depth
	# Now and then an overpass, so you can feel the speed.
	if index % 4 == 2:
		var concrete := _material(Color(0.52, 0.52, 0.5), 0.85)
		_box(segment, Vector3(30.0, 1.2, 8.0), Vector3(0.0, 6.6, 0.0), concrete)
		_box(segment, Vector3(30.0, 0.9, 0.3), Vector3(0.0, 7.6, -3.9), concrete)
		_box(segment, Vector3(30.0, 0.9, 0.3), Vector3(0.0, 7.6, 3.9), concrete)
		for x in [-8.5, 8.5]:
			_box(segment, Vector3(1.2, 6.0, 1.2), Vector3(x, 3.0, 0.0), concrete)
	return segment


func _recycle_road() -> void:
	for segment in _segments:
		if segment.position.z - SEGMENT_LENGTH * 0.5 > _truck_z + 120.0:
			segment.position.z -= SEGMENT_COUNT * SEGMENT_LENGTH


## Moves everything back towards z = 0 so the numbers never get big.
func _rebase() -> void:
	var shift := -_truck_z
	_truck_z = 0.0
	for child in _world_root.get_children():
		if child is Node3D and child != _aim:
			(child as Node3D).position.z += shift
	for car in _cars:
		car.z = float(car.z) + shift
	_place_truck()


# --- Models ---

func _build_truck() -> void:
	_truck_root = Node3D.new()
	_truck_root.name = "ArmoredBankTruck"
	_world_root.add_child(_truck_root)
	_truck_body = Node3D.new()
	_truck_root.add_child(_truck_body)
	var armor := _material(Color(0.72, 0.74, 0.7), 0.5)
	var dark := _material(Color(0.12, 0.13, 0.13), 0.7)
	var glass := _material(Color(0.1, 0.14, 0.18), 0.1)
	var stripe := _material(Color(0.15, 0.3, 0.5), 0.5)
	var b := _truck_body
	_box(b, Vector3(2.4, 0.45, 6.5), Vector3(0, 0.6, 0), dark)
	_box(b, Vector3(2.4, 1.0, 0.8), Vector3(0, 1.1, -2.9), armor)
	_box(b, Vector3(2.5, 1.65, 1.6), Vector3(0, 1.65, -1.75), armor)
	_box(b, Vector3(2.3, 0.65, 0.04), Vector3(0, 2.0, -2.56), glass)
	for side in [-1.0, 1.0]:
		_box(b, Vector3(0.04, 0.55, 0.9), Vector3(side * 1.26, 2.0, -1.85), glass)
	_box(b, Vector3(2.7, 2.2, 4.3), Vector3(0, 1.66, 1.15), armor)
	_box(b, Vector3(2.72, 0.25, 4.32), Vector3(0, 1.2, 1.15), stripe)
	_box(b, Vector3(2.4, 0.3, 0.1), Vector3(0, 0.75, -3.33), _material(Color(0.3, 0.3, 0.3), 0.4))
	for x in [-0.85, 0.85]:
		_box(b, Vector3(0.4, 0.2, 0.05), Vector3(x, 1.25, -3.31), _material(Color(1.0, 0.95, 0.8), 0.3, 2.0))
		_box(b, Vector3(0.35, 0.18, 0.05), Vector3(x * 1.2, 1.0, 3.31), _material(Color(0.9, 0.1, 0.05), 0.3, 1.5))
	# Rear doors.
	_box(b, Vector3(0.04, 1.8, 0.03), Vector3(0, 1.66, 3.31), dark)
	for side in [-1.0, 1.0]:
		var sign_label := Label3D.new()
		sign_label.text = "SECURE CASH\nTRANSPORT"
		sign_label.pixel_size = 0.008
		sign_label.font_size = 48
		sign_label.modulate = Color(0.15, 0.3, 0.5)
		sign_label.outline_size = 0
		sign_label.position = Vector3(side * 1.36, 1.85, 1.15)
		sign_label.rotation.y = side * PI * 0.5
		b.add_child(sign_label)
	for z in [-2.3, 1.0, 2.4]:
		for side in [-1.0, 1.0]:
			var wheel := _cylinder(b, 0.5, 0.35, Vector3(side * 1.22, 0.5, z), dark)
			wheel.rotation.z = PI * 0.5
	# Roof hatch the gunner stands in.
	var hatch := _material(Color(0.3, 0.32, 0.3), 0.5)
	_box(b, Vector3(1.0, 0.18, 0.08), Vector3(0, 2.85, 0.85), hatch)
	_box(b, Vector3(1.0, 0.18, 0.08), Vector3(0, 2.85, 1.75), hatch)
	for side in [-1.0, 1.0]:
		_box(b, Vector3(0.08, 0.18, 0.9), Vector3(side * 0.5, 2.85, 1.3), hatch)
	# Gun mount.
	_cylinder(b, 0.07, 0.25, Vector3(GUN_PIVOT.x, 2.86, GUN_PIVOT.z), dark)
	_seat = Node3D.new()
	_seat.name = "GunnerHatch"
	_seat.position = SEAT
	_seat.rotation.y = PI
	_truck_root.add_child(_seat)
	_build_minigun()
	# Status panel on the left and buttons on the right of the gun, facing the gunner.
	var panel := _material(Color(0.08, 0.09, 0.1), 0.5)
	var facing := Basis(Vector3.UP, PI)
	_box(b, Vector3(0.55, 0.32, 0.03), Vector3(-0.62, 2.98, 1.92), panel)
	_hud = Label3D.new()
	_hud.pixel_size = 0.0009
	_hud.font_size = 32
	_hud.outline_size = 4
	_hud.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_hud.width = 560.0
	_hud.position = Vector3(-0.62, 2.98, 1.9)
	_hud.basis = facing
	_truck_body.add_child(_hud)
	_banner = Label3D.new()
	_banner.pixel_size = 0.004
	_banner.font_size = 48
	_banner.outline_size = 12
	_banner.modulate = Color(1.0, 0.85, 0.4)
	_banner.position = Vector3(0.0, 4.2, 6.0)
	_banner.basis = facing
	_truck_body.add_child(_banner)
	_box(b, Vector3(0.3, 0.32, 0.03), Vector3(0.62, 2.98, 1.92), panel)
	var restart_button := CarButton.make(_truck_body, "RESTART", Vector3(0.62, 3.06, 1.9), facing, 0.12,
			Color(0.15, 0.3, 0.18), Color(0.3, 1.0, 0.4), 0.0006)
	restart_button.pressed.connect(func() -> void: restart.call_deferred())
	var exit_button := CarButton.make(_truck_body, "EXIT", Vector3(0.62, 2.9, 1.9), facing, 0.12,
			Color(0.3, 0.15, 0.13), Color(1.0, 0.3, 0.2), 0.0006)
	exit_button.pressed.connect(func() -> void: exit_mode.call_deferred())


func _build_minigun() -> void:
	var dark := _material(Color(0.1, 0.1, 0.11), 0.4)
	var steel := _material(Color(0.32, 0.33, 0.35), 0.3)
	_gun_yaw = Node3D.new()
	_gun_yaw.name = "Minigun"
	_gun_yaw.position = GUN_PIVOT
	_truck_body.add_child(_gun_yaw)
	_gun_pitch = Node3D.new()
	_gun_yaw.add_child(_gun_pitch)
	_box(_gun_pitch, Vector3(0.22, 0.24, 0.45), Vector3(0, 0, 0.05), dark)
	_box(_gun_pitch, Vector3(0.12, 0.2, 0.25), Vector3(0.18, -0.02, 0.0), steel)
	# Spade grips facing the gunner.
	for x in [-0.14, 0.14]:
		_box(_gun_pitch, Vector3(0.035, 0.14, 0.035), Vector3(x, 0.0, 0.33), dark)
	_box(_gun_pitch, Vector3(0.32, 0.03, 0.03), Vector3(0, 0.06, 0.33), dark)
	_barrels = Node3D.new()
	_barrels.position = Vector3(0, 0, -0.2)
	_gun_pitch.add_child(_barrels)
	for i in 6:
		var angle := TAU * i / 6.0
		var barrel := _cylinder(_barrels, 0.017, 0.85, Vector3(cos(angle), sin(angle), 0.0) * 0.055 + Vector3(0, 0, -0.42), steel)
		barrel.rotation.x = PI * 0.5
	for z in [-0.1, -0.75]:
		var ring := _cylinder(_barrels, 0.085, 0.04, Vector3(0, 0, z), dark)
		ring.rotation.x = PI * 0.5
	_muzzle = Node3D.new()
	_muzzle.position = Vector3(0, 0, -1.1)
	_gun_pitch.add_child(_muzzle)
	_flash = OmniLight3D.new()
	_flash.light_color = Color(1.0, 0.7, 0.3)
	_flash.omni_range = 6.0
	_flash.light_energy = 0.0
	_muzzle.add_child(_flash)
	var flash_shape := SphereMesh.new()
	flash_shape.radius = 0.07
	flash_shape.height = 0.14
	flash_shape.radial_segments = 8
	flash_shape.rings = 4
	_flash_mesh = MeshInstance3D.new()
	_flash_mesh.mesh = flash_shape
	_flash_mesh.scale = Vector3(1.0, 1.0, 2.2)
	_flash_mesh.material_override = _material(Color(1.0, 0.8, 0.35), 0.5, 4.0, true)
	_flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash_mesh.visible = false
	_muzzle.add_child(_flash_mesh)


func _build_car_model(car: Dictionary) -> void:
	var body := car.body as Node3D
	var police := bool(car.police)
	var paint: Color
	if police:
		paint = Color(0.92, 0.93, 0.94)
	else:
		var colors := [Color(0.6, 0.1, 0.1), Color(0.15, 0.25, 0.5), Color(0.2, 0.2, 0.22), Color(0.75, 0.72, 0.65),
				Color(0.2, 0.4, 0.25), Color(0.8, 0.6, 0.15)]
		paint = colors[_rng.randi_range(0, colors.size() - 1)]
	var dark := _material(Color(0.08, 0.08, 0.09), 0.7)
	var glass := _material(Color(0.12, 0.16, 0.2), 0.1)
	var body_material := _material(paint, 0.35)
	_box(body, Vector3(2.0, 0.6, 4.5), Vector3(0, 0.65, 0), body_material)
	_box(body, Vector3(1.75, 0.55, 2.2), Vector3(0, 1.22, 0.15), glass)
	_box(body, Vector3(1.78, 0.08, 2.0), Vector3(0, 1.52, 0.2), body_material)
	if police:
		# Black doors and bonnet, a light bar, a push bar and a driver behind the windscreen.
		_box(body, Vector3(2.02, 0.45, 1.9), Vector3(0, 0.62, 0.2), dark)
		_box(body, Vector3(1.9, 0.08, 1.2), Vector3(0, 0.98, -1.6), dark)
		_box(body, Vector3(1.6, 0.4, 0.15), Vector3(0, 0.6, -2.32), dark)
		var red := _material(Color(1.0, 0.05, 0.03), 0.3, 3.0)
		var blue := _material(Color(0.05, 0.2, 1.0), 0.3, 3.0)
		_box(body, Vector3(0.6, 0.14, 0.28), Vector3(-0.35, 1.63, 0.2), red)
		_box(body, Vector3(0.6, 0.14, 0.28), Vector3(0.35, 1.63, 0.2), blue)
		car.lights = [red, blue]
		var skin := _material(Color(0.78, 0.6, 0.48), 0.8)
		var head := _sphere(body, 0.15, Vector3(-0.42, 1.28, -0.35), skin)
		_box(head, Vector3(0.32, 0.08, 0.32), Vector3(0, 0.12, 0), dark)
		_box(body, Vector3(0.45, 0.4, 0.3), Vector3(-0.42, 0.98, -0.3), _material(Color(0.12, 0.15, 0.3), 0.8))
		_add_target(body, car, "driver", Vector3(-0.42, 1.15, -0.4), Vector3(0.6, 0.6, 0.5))
		_add_target(body, car, "body", Vector3(0, 0.75, 0), Vector3(2.0, 1.0, 4.5))
		var siren := AudioStreamPlayer3D.new()
		siren.stream = _siren_sound()
		siren.bus = "SFX"
		siren.unit_size = 14.0
		siren.volume_db = -6.0
		siren.max_db = 0.0
		siren.pitch_scale = _rng.randf_range(0.95, 1.05)
		(car.node as Node3D).add_child(siren)
		siren.play(_rng.randf() * 1.0)
		car.siren = siren
	_box(body, Vector3(1.5, 0.15, 0.05), Vector3(0, 0.7, -2.26), _material(Color(1.0, 0.95, 0.8), 0.3, 2.0))
	_box(body, Vector3(1.6, 0.12, 0.05), Vector3(0, 0.75, 2.26), _material(Color(0.8, 0.05, 0.03), 0.3, 1.0))
	var wheels := {}
	for side in ["left", "right"]:
		for end in ["front", "rear"]:
			var x := -0.95 if side == "left" else 0.95
			var z := -1.45 if end == "front" else 1.45
			var holder := Node3D.new()
			holder.position = Vector3(x, 0.35, z)
			holder.rotation.z = PI * 0.5
			body.add_child(holder)
			_cylinder(holder, 0.35, 0.24, Vector3.ZERO, dark)
			_box(holder, Vector3(0.12, 0.25, 0.5), Vector3.ZERO, _material(Color(0.5, 0.5, 0.52), 0.4))
			wheels["%s_%s" % [side, end]] = holder
			if police:
				_add_target(body, car, "tire_%s_%s" % [side, end], Vector3(x * 1.02, 0.35, z), Vector3(0.4, 0.75, 0.8))
	car.wheels = wheels


func _add_target(parent: Node3D, car: Dictionary, part: String, at: Vector3, size: Vector3) -> void:
	var area := Area3D.new()
	area.name = "Target_" + part
	area.position = at
	area.collision_layer = 16
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = true
	area.set_meta("car", car)
	area.set_meta("part", part)
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	area.add_child(collision)
	parent.add_child(area)


func _siren(car: Dictionary, on: bool) -> void:
	var siren := car.siren as AudioStreamPlayer3D
	if is_instance_valid(siren) and not on:
		siren.stop()
	if not on:
		for material: StandardMaterial3D in car.lights:
			material.emission_energy_multiplier = 0.0
		car.lights = []


func _update_sirens() -> void:
	var red_on := fposmod(_siren_clock, 0.4) < 0.2
	for car in _cars:
		var lights: Array = car.lights
		if lights.size() == 2:
			(lights[0] as StandardMaterial3D).emission_energy_multiplier = 3.0 if red_on else 0.2
			(lights[1] as StandardMaterial3D).emission_energy_multiplier = 0.2 if red_on else 3.0


# --- Sound ---

func _build_audio() -> void:
	_whine = AudioStreamPlayer3D.new()
	_whine.stream = Sfx.pull_hum()
	_whine.bus = "SFX"
	_whine.volume_db = -60.0
	_muzzle.add_child(_whine)
	_whine.play()
	_engine_audio = AudioStreamPlayer.new()
	_engine_audio.stream = CarSfx.engine("diesel")
	_engine_audio.bus = "SFX"
	_engine_audio.volume_db = -18.0
	_world_root.add_child(_engine_audio)
	_engine_audio.play()
	_road_audio = AudioStreamPlayer.new()
	_road_audio.stream = CarSfx.road()
	_road_audio.bus = "SFX"
	_road_audio.volume_db = -16.0
	_world_root.add_child(_road_audio)
	_road_audio.play()


func _update_audio() -> void:
	if not is_instance_valid(_whine):
		return
	_whine.pitch_scale = 0.5 + _spin * 1.8
	_whine.volume_db = linear_to_db(maxf(_spin, 0.001)) - 8.0
	var speed_fraction := clampf(_truck_speed / TRUCK_SPEED, 0.0, 1.2)
	_engine_audio.pitch_scale = 0.6 + speed_fraction * 0.5
	_road_audio.pitch_scale = 0.7 + speed_fraction * 0.4
	_road_audio.volume_db = linear_to_db(maxf(speed_fraction, 0.001)) - 16.0


## A wailing police siren, made in code like the other sounds.
static func _siren_sound() -> AudioStreamWAV:
	if _siren_stream:
		return _siren_stream
	var rate := 22050
	var length := rate * 2
	var data := PackedByteArray()
	data.resize(length * 2)
	var phase := 0.0
	for i in length:
		var t := float(i) / rate
		# Rises and falls once a second (the loop holds two).
		var sweep := 0.5 - 0.5 * cos(TAU * t)
		var frequency := 650.0 + sweep * 700.0
		phase += TAU * frequency / rate
		var sample := sin(phase) * 0.55 + sin(phase * 2.0) * 0.18 + signf(sin(phase)) * 0.08
		data.encode_s16(i * 2, int(clampf(sample, -1.0, 1.0) * 26000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = length
	_siren_stream = wav
	return wav


# --- Helpers ---

func _box(parent: Node3D, size: Vector3, position: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = position
	visual.material_override = material
	parent.add_child(visual)
	return visual


func _cylinder(parent: Node3D, radius: float, height: float, position: Vector3, material: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 14
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = position
	visual.material_override = material
	parent.add_child(visual)
	return visual


func _sphere(parent: Node3D, radius: float, position: Vector3, material: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = position
	visual.material_override = material
	parent.add_child(visual)
	return visual


## Shared materials (unique ones for lights that flash, and for unshaded effects).
func _material(color: Color, roughness := 0.7, glow := 0.0, unshaded := false) -> StandardMaterial3D:
	var flashing := glow >= 3.0 and not unshaded
	var key := "%s|%.2f|%.2f|%s" % [color.to_html(), roughness, glow, unshaded]
	if not flashing and _materials.has(key):
		return _materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	if unshaded:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if glow > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = glow
	if not flashing:
		_materials[key] = material
	return material
