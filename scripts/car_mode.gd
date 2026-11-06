class_name CarMode
extends Node3D
## CAR MODE: drive real-feeling cars. At the kiosk, push buttons to pick a car (sedan,
## pickup truck, van, supercar), the gearbox (automatic or manual), where to drive (city,
## farmlands, highway) and whether there is traffic. Your car waits next to the kiosk.
## See car.gd for how to drive. Everything is built in code when you enter.

const SAVE_PATH := "user://car_mode.cfg"
const VEHICLES := ["sedan", "truck", "van", "supercar"]
const VEHICLE_NAMES := {"sedan": "SEDAN", "truck": "TRUCK", "van": "VAN", "supercar": "SUPERCAR"}
const VEHICLE_PRICES := {"sedan": 0, "truck": 700, "van": 900, "supercar": 2400}
const MAPS := ["city", "farm", "highway"]
const MAP_NAMES := {"city": "CITY", "farm": "FARMLANDS", "highway": "HIGHWAY"}
## Where your car is parked, relative to the kiosk.
const CAR_SPOT := Vector3(9.5, 0.4, 1.0)

var player: XRPlayer = null
var active := false
var vehicle := "sedan"
var manual := false
var map_kind := "city"
var traffic := true
var cash := 350
var unlocked_vehicles: Dictionary = {"sedan": true}
var upgrade_inventory: Array[String] = []
var installed_by_vehicle: Dictionary = {}

var map: CarMap
var car: Car
var traffic_cars: Array[TrafficCar] = []
var _upgrade_items: Array[CarUpgradeItem] = []

var _kiosk: Node3D
var _board: Label3D
var _buttons := {}
var _delivery_marker: Node3D
var _delivery_target_z := 0.0
var _delivery_distance := 0.0
var _ui_timer := 0.0
var _sandbox_spawn: Transform3D
var _saved_view := {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("car_mode")
	visible = false
	_rng.randomize()
	_load_settings()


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
	_sandbox_spawn = player.get_spawn()
	player.full_heal()
	# Car sounds are made the first time you come here (not at game start).
	CarSfx.warm_up()
	_set_view(true)
	_load_map(map_kind)


func exit_to_sandbox() -> void:
	if not active:
		return
	if car and car.driver:
		car.exit()
	active = false
	visible = false
	_clear_all()
	_set_view(false)
	player.set_spawn(_sandbox_spawn)
	player.teleport(_sandbox_spawn)
	player.set_status("")


# --- Building ---

func _load_map(kind: String) -> void:
	if car and car.driver:
		car.exit()
	_clear_all()
	map_kind = kind
	map = CarMap.new()
	map.build(kind, self)
	_build_kiosk()
	_spawn_car()
	_spawn_upgrade_inventory()
	_start_delivery_route()
	if traffic:
		_spawn_traffic()
	var spawn := _kiosk.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0.05, 3.2))
	player.set_spawn(spawn)
	player.teleport(spawn)
	player.set_status("CAR MODE\n%s" % MAP_NAMES[kind])


func _clear_all() -> void:
	_clear_traffic()
	for item in _upgrade_items:
		if is_instance_valid(item):
			if item.held_by and is_instance_valid(item.held_by):
				item.held_by.force_release()
			item.queue_free()
	_upgrade_items.clear()
	if _delivery_marker and is_instance_valid(_delivery_marker):
		_delivery_marker.queue_free()
	_delivery_marker = null
	if car:
		car.queue_free()
		car = null
	if _kiosk:
		_kiosk.queue_free()
		_kiosk = null
	if map:
		map.free_map()
		map = null


func _spawn_car() -> void:
	if car:
		if car.driver:
			car.exit()
		car.queue_free()
	car = Car.new()
	car.setup(vehicle, CarBuilder.spec(vehicle).color, manual)
	car.player = player
	var installed: Array = installed_by_vehicle.get(vehicle, [])
	for upgrade_id: String in installed:
		car.install_upgrade(upgrade_id)
	add_child(car)
	car.global_transform = _kiosk.global_transform * Transform3D(Basis.IDENTITY, CAR_SPOT)


func _spawn_traffic() -> void:
	_clear_traffic()
	if map == null:
		return
	for i in map.traffic_count:
		var tc := TrafficCar.new()
		var types: Array = map.traffic_types
		tc.setup(types[_rng.randi() % types.size()], CarBuilder.TRAFFIC_COLORS[_rng.randi() % CarBuilder.TRAFFIC_COLORS.size()])
		tc.map = map
		add_child(tc)
		map.start_car(tc, i)
		traffic_cars.append(tc)


func _clear_traffic() -> void:
	for tc in traffic_cars:
		if is_instance_valid(tc):
			tc.queue_free()
	traffic_cars.clear()


func _build_kiosk() -> void:
	_kiosk = Node3D.new()
	_kiosk.name = "Kiosk"
	_kiosk.transform = map.base
	add_child(_kiosk)
	var concrete := LevelBuilder.color_material(Color(0.5, 0.5, 0.52), 0.8)
	LevelBuilder.block(_kiosk, Vector3(9.6, 0.08, 3.8), Vector3(-0.2, 0.04, -0.65), concrete)
	_buttons.clear()
	var groups := [
		["CAR", -3.3, VEHICLES.map(func(v: String) -> Array: return [v, VEHICLE_NAMES[v]])],
		["GEARBOX", -1.1, [["auto", "AUTOMATIC"], ["manual", "MANUAL"]]],
		["WHERE", 0.9, MAPS.map(func(m: String) -> Array: return [m, MAP_NAMES[m]])],
		["TRAFFIC", 2.55, [["traffic", "TRAFFIC"]]],
		["CAR", 3.65, [["respawn", "BRING CAR\nBACK"]]],
	]
	for group: Array in groups:
		var options: Array = group[2]
		var centre: float = group[1]
		var header := LevelBuilder.label(_kiosk, group[0], Vector3(centre, 1.75, 0.0), 0.004, false, 48)
		header.modulate = Color(0.6, 0.9, 1.0)
		for k in options.size():
			var option: Array = options[k]
			var x := centre + (k - (options.size() - 1) * 0.5) * 0.62
			var button := LevelBuilder.button(_kiosk, Vector3(x, 0.08, 0.0), option[1])
			var id: String = option[0]
			button.connect("pressed", func() -> void: _on_button(id))
			_buttons[id] = [button, option[1]]
	var upgrade_header := LevelBuilder.label(_kiosk, "BUY UPGRADES", Vector3(0, 1.75, -1.45), 0.004, false, 44)
	upgrade_header.modulate = Color(0.6, 0.9, 1.0)
	for id in ["turbo", "tires", "brakes"]:
		var data: Dictionary = CarUpgradeItem.CATALOG[id]
		var x := float(["turbo", "tires", "brakes"].find(id) - 1) * 1.25
		var button := LevelBuilder.button(_kiosk, Vector3(x, 0.08, -1.45), "%s\n$%d" % [data.name, data.price])
		var button_id: String = "upgrade_" + id
		button.connect("pressed", func() -> void: _on_button(button_id))
		_buttons[button_id] = [button, "%s\n$%d" % [data.name, data.price]]
	_board = LevelBuilder.label(_kiosk, "", Vector3(0, 2.75, -0.3), 0.0045, false, 48)
	var help := LevelBuilder.label(_kiosk, _help_text(), Vector3(-6.4, 1.9, 0.6), 0.0028, false, 36)
	help.rotation_degrees.y = 30.0
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	LevelBuilder.stand_pad(_kiosk, Vector3(-6.5, 0.0, 3.4), "EXIT TO SANDBOX", 3.0).activated.connect(exit_to_sandbox)
	_update_kiosk()


func _help_text() -> String:
	if player and player.desktop_mode:
		return """HOW TO DRIVE / GARAGE (PC)
X  get in / out (next to the driver door)
W / S  gas / brake      A / D  steer
Space  handbrake      I  engine start / stop
R / F  shift up / down      C  clutch (manual)
H  horn    L  lights    K  hazards    , / .  indicators
M  automatic / manual    Backspace  flip the car
Mouse  look around    E on a handle: open / close
(doors, trunk, hood) and on dashboard buttons
Drive the endless highway to green delivery beacons.
Buy parts at the kiosk, open the hood, and fit them by hand."""
	return """HOW TO DRIVE / GARAGE (VR)
Grab the door handle and swing the door open.
Stand by the open door, press A / X to get in.
Press ENGINE START on the dashboard.
Grip the wheel with one or both hands and turn it.
Right trigger = gas, left trigger = brake.
Gear lever and handbrake: between the seats, grab them.
Paddles (hands on the wheel): right B up, right A down.
Left X = horn, left Y = handbrake.  Manual: left stick
down = clutch.  Both sticks in = flip the car.
To get out: open the door from inside, press A / X.
Follow green highway beacons for delivery cash.
Buy parts at the kiosk, open the hood, and fit them by hand."""


func _on_button(id: String) -> void:
	match id:
		"upgrade_turbo", "upgrade_tires", "upgrade_brakes":
			_buy_upgrade(id.trim_prefix("upgrade_"))
		"auto", "manual":
			manual = id == "manual"
			if car and car.manual != manual:
				if absf(car.speed) < 1.0:
					car.toggle_transmission()
				else:
					_spawn_car()
		"traffic":
			traffic = not traffic
			if traffic:
				_spawn_traffic()
			else:
				_clear_traffic()
		"respawn":
			_spawn_car()
		_:
			if id in VEHICLES:
				var price: int = VEHICLE_PRICES[id]
				if not unlocked_vehicles.get(id, false):
					if cash < price:
						_say("Need $%d to unlock the %s" % [price, VEHICLE_NAMES[id]])
					else:
						cash -= price
						unlocked_vehicles[id] = true
						vehicle = id
						_spawn_car()
						_say("%s unlocked" % VEHICLE_NAMES[id])
				else:
					vehicle = id
					_spawn_car()
			elif id in MAPS:
				_save_settings()
				_load_map(id)
				return
	_save_settings()
	_update_kiosk()


func _update_kiosk() -> void:
	if _board == null:
		return
	var objective := "DRIVE THE OPEN ROAD"
	if map_kind == "highway":
		var car_local_position := map.root.to_local(car.global_position) if car else Vector3.ZERO
		var distance_left := absf(_delivery_target_z - car_local_position.z)
		objective = "NEXT DELIVERY %.1f km" % (distance_left / 1000.0)
	_board.text = "CAR MODE  |  $%d\n%s   %s   %s   Traffic %s\n%s" % [cash, VEHICLE_NAMES[vehicle], "MANUAL" if manual else "AUTOMATIC", MAP_NAMES[map_kind], "ON" if traffic else "OFF", objective]
	var selected := [vehicle, "manual" if manual else "auto", map_kind]
	for id: String in _buttons:
		var entry: Array = _buttons[id]
		var label := (entry[0] as Node).get_node_or_null("Label3D") as Label3D
		if label == null:
			continue
		var text: String = entry[1]
		var locked := false
		if id in VEHICLES and not unlocked_vehicles.get(id, false):
			locked = true
			text = "%s\n$%d" % [VEHICLE_NAMES[id], VEHICLE_PRICES[id]]
		elif id.begins_with("upgrade_"):
			var upgrade_id := id.trim_prefix("upgrade_")
			var installed: Array = installed_by_vehicle.get(vehicle, [])
			if upgrade_inventory.has(upgrade_id):
				text = "%s\nIN INVENTORY" % CarUpgradeItem.CATALOG[upgrade_id].name
			elif installed.has(upgrade_id):
				text = "%s\nINSTALLED" % CarUpgradeItem.CATALOG[upgrade_id].name
		if id == "traffic":
			text = "TRAFFIC\n%s" % ("ON" if traffic else "OFF")
		var on: bool = id in selected or (id == "traffic" and traffic)
		label.text = ("> %s <" % text) if id in selected else text
		label.modulate = Color(0.4, 0.42, 0.44) if locked else (Color(1.0, 0.85, 0.3) if on else Color(1, 1, 1))


func _buy_upgrade(upgrade_id: String) -> void:
	var data: Dictionary = CarUpgradeItem.CATALOG[upgrade_id]
	var installed: Array = installed_by_vehicle.get(vehicle, [])
	if upgrade_inventory.has(upgrade_id):
		_say("Pick up your purchased %s and install it" % data.name)
		return
	if installed.has(upgrade_id):
		_say("%s is already installed on this car" % data.name)
		return
	var price: int = data.price
	if cash < price:
		_say("Need $%d for %s" % [price, data.name])
		return
	cash -= price
	upgrade_inventory.append(upgrade_id)
	_spawn_upgrade_item(upgrade_id)
	_save_settings()
	_update_kiosk()
	_say("%s bought. Open the hood and fit it by hand." % data.name)


func _spawn_upgrade_inventory() -> void:
	if _kiosk == null:
		return
	for upgrade_id in upgrade_inventory:
		_spawn_upgrade_item(upgrade_id)


func _spawn_upgrade_item(upgrade_id: String) -> void:
	for existing in _upgrade_items:
		if is_instance_valid(existing) and existing.upgrade_id == upgrade_id:
			return
	var index := upgrade_inventory.find(upgrade_id)
	if index < 0:
		return
	var item := CarUpgradeItem.create(upgrade_id)
	item.transform = _kiosk.transform * Transform3D(Basis.IDENTITY, Vector3(4.0, 0.55, -2.35 + index * 0.32))
	add_child(item)
	_upgrade_items.append(item)


func _start_delivery_route() -> void:
	if _delivery_marker and is_instance_valid(_delivery_marker):
		_delivery_marker.queue_free()
	_delivery_marker = null
	if map_kind != "highway":
		_delivery_target_z = 0.0
		return
	_delivery_distance = _rng.randf_range(650.0, 850.0)
	var car_local_position := map.root.to_local(car.global_position) if car else Vector3(0.0, 0.0, 1.0)
	_delivery_target_z = car_local_position.z - _delivery_distance
	_make_delivery_marker()
	_update_kiosk()


func _make_delivery_marker() -> void:
	if map == null or map.root == null:
		return
	_delivery_marker = Node3D.new()
	_delivery_marker.name = "DeliveryDropoff"
	map.root.add_child(_delivery_marker)
	_delivery_marker.position = Vector3(13.2, 0.0, _delivery_target_z)
	var glow := LevelBuilder.color_material(Color(0.1, 0.9, 0.65), 0.35, 2.0)
	var body := LevelBuilder.visual_box(_delivery_marker, Vector3(0.18, 5.0, 0.18), Vector3(0, 2.5, 0), glow)
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	LevelBuilder.cylinder(_delivery_marker, 1.2, 0.12, Vector3(0, 0.08, 0), glow, false)
	var lamp := OmniLight3D.new()
	lamp.position.y = 4.4
	lamp.light_color = Color(0.1, 1.0, 0.68)
	lamp.light_energy = 3.0
	lamp.omni_range = 18.0
	_delivery_marker.add_child(lamp)
	var label := LevelBuilder.label(_delivery_marker, "DELIVERY\nDROP OFF", Vector3(0, 5.4, 0), 0.006, true, 48)
	label.modulate = Color(0.35, 1.0, 0.72)


func _check_delivery() -> void:
	if map_kind != "highway" or car == null or _delivery_marker == null:
		return
	var car_local_position := map.root.to_local(car.global_position)
	var dropoff := Vector2(13.2, _delivery_target_z)
	if Vector2(car_local_position.x, car_local_position.z).distance_to(dropoff) > 18.0:
		return
	var reward := 450 + int(round(_delivery_distance * 0.5))
	cash += reward
	_delivery_marker.queue_free()
	_delivery_marker = null
	_delivery_distance = _rng.randf_range(650.0, 1000.0)
	_delivery_target_z -= _delivery_distance
	_make_delivery_marker()
	_save_settings()
	_update_kiosk()
	_say("DELIVERY COMPLETE  +$%d" % reward)


func _try_install_upgrade() -> void:
	if player == null or car == null or car.engine_on:
		return
	var rear_engine := String(car.spec.rear) == "engine"
	var access_key := "rear" if rear_engine else "front"
	var cover := car.parts.openings.get(access_key) as CarOpening
	if cover == null or cover.amount < 0.3:
		return
	var bay_local: Vector3
	if rear_engine:
		bay_local = Vector3(0, float(car.spec.floor) + 0.5, (float(car.spec.rr) + float(car.spec.L) * 0.5) * 0.5)
	else:
		var front_z := -float(car.spec.L) * 0.5
		bay_local = Vector3(0, (float(car.spec.nose) + float(car.spec.belt)) * 0.5 + 0.18, (front_z + float(car.spec.ws)) * 0.5)
	var bay_point := car.to_global(bay_local)
	for hand in [player.left_hand, player.right_hand]:
		if not hand.held is CarUpgradeItem:
			continue
		var item := hand.held as CarUpgradeItem
		if item.global_position.distance_to(bay_point) > 0.42:
			continue
		var upgrade_id := item.upgrade_id
		if not car.install_upgrade(upgrade_id):
			continue
		upgrade_inventory.erase(upgrade_id)
		var installed: Array = installed_by_vehicle.get(vehicle, [])
		installed.append(upgrade_id)
		installed_by_vehicle[vehicle] = installed
		item.consume()
		_upgrade_items.erase(item)
		_save_settings()
		_update_kiosk()
		_say("%s installed" % CarUpgradeItem.CATALOG[upgrade_id].name)
		return


func _say(text: String) -> void:
	if player:
		player.set_status(text)
	if car:
		car._say(text)


# --- Loop ---

func _physics_process(delta: float) -> void:
	if not active or map == null:
		return
	var focus := car.global_position if car else (player.global_position if player else Vector3.ZERO)
	map.update(delta, focus)
	_try_install_upgrade()
	_check_delivery()
	_ui_timer -= delta
	if _ui_timer <= 0.0:
		_ui_timer = 1.0
		_update_kiosk()
	if not traffic_cars.is_empty():
		var others: Array = []
		for tc in traffic_cars:
			others.append([tc.global_position, tc.heading(), tc.length])
		if car:
			others.append([car.global_position, -car.global_basis.z, float(car.spec.L)])
		if player and player.seat == null:
			others.append([player.global_position, Vector3.ZERO, 0.6])
		for tc in traffic_cars:
			tc.drive(delta, others)
	# A car that fell off the world goes back to its spot.
	if car and car.global_position.y < global_position.y - 30.0:
		var was_driving := car.driver != null
		if was_driving:
			car.exit()
		_spawn_car()


## Car mode can see far (highway) and has a little haze in the distance.
func _set_view(on: bool) -> void:
	var scene := get_tree().current_scene
	var world := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment if scene else null
	var sun := scene.get_node_or_null("Sun") as DirectionalLight3D if scene else null
	if on:
		_saved_view = {"far": player.camera.far}
		player.camera.far = 1800.0
		if world and world.environment:
			var env := world.environment
			_saved_view["fog"] = env.fog_enabled
			_saved_view["fog_density"] = env.fog_density
			_saved_view["fog_color"] = env.fog_light_color
			_saved_view["fog_sky"] = env.fog_sky_affect
			env.fog_enabled = true
			env.fog_light_color = Color(0.68, 0.74, 0.82)
			env.fog_density = 0.0008
			env.fog_sky_affect = 0.0
		if sun:
			_saved_view["shadow"] = sun.directional_shadow_max_distance
			sun.directional_shadow_max_distance = 60.0
	elif not _saved_view.is_empty():
		player.camera.far = _saved_view.far
		if world and world.environment and _saved_view.has("fog"):
			var env := world.environment
			env.fog_enabled = _saved_view.fog
			env.fog_density = _saved_view.fog_density
			env.fog_light_color = _saved_view.fog_color
			env.fog_sky_affect = _saved_view.fog_sky
		if sun and _saved_view.has("shadow"):
			sun.directional_shadow_max_distance = _saved_view.shadow
		_saved_view.clear()


func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) != OK:
		return
	vehicle = config.get_value("car", "vehicle", vehicle)
	manual = config.get_value("car", "manual", manual)
	map_kind = config.get_value("car", "map", map_kind)
	traffic = config.get_value("car", "traffic", traffic)
	cash = maxi(int(config.get_value("economy", "cash", cash)), 0)
	var unlocked: Variant = config.get_value("economy", "unlocked_vehicles", unlocked_vehicles)
	if unlocked is Dictionary:
		unlocked_vehicles = unlocked
	var inventory: Variant = config.get_value("economy", "upgrade_inventory", [])
	if inventory is Array:
		for upgrade_id: String in inventory:
			if CarUpgradeItem.CATALOG.has(upgrade_id) and not upgrade_inventory.has(upgrade_id):
				upgrade_inventory.append(upgrade_id)
	var installed: Variant = config.get_value("economy", "installed_by_vehicle", {})
	if installed is Dictionary:
		installed_by_vehicle = installed
	if not vehicle in VEHICLES:
		vehicle = "sedan"
	if not map_kind in MAPS:
		map_kind = "city"
	# Keep the selected vehicle from a pre-progression save available.
	unlocked_vehicles[vehicle] = true


func _save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("car", "vehicle", vehicle)
	config.set_value("car", "manual", manual)
	config.set_value("car", "map", map_kind)
	config.set_value("car", "traffic", traffic)
	config.set_value("economy", "cash", cash)
	config.set_value("economy", "unlocked_vehicles", unlocked_vehicles)
	config.set_value("economy", "upgrade_inventory", upgrade_inventory)
	config.set_value("economy", "installed_by_vehicle", installed_by_vehicle)
	var error := config.save(SAVE_PATH)
	if error != OK:
		push_error("Could not save car mode progress: %s" % error_string(error))
