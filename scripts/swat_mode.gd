class_name SwatMode
extends Node3D
## SWAT MODE: a night raid on a dark house with two teammates.
## You get a 30-round rifle with a silencer, a laser sight and a light + laser under the barrel.
## Stand on START MISSION at the van. Inside are civilians (don't shoot them!) and suspects
## with knives, bats, Glocks and Uzis. Suspects only hear you on their own floor; your silencer
## keeps you quiet, running is loud. Once alerted they rush you, wait beside their door, or hold
## their position and shoot on sight. Hostage takers kill their hostage about a second after you
## enter the room. Some suspects surrender when you aim at them: walk up to them to arrest them.
## Clear every suspect to pass. Each level has more suspects, Uzis, hostages and a second floor.
## Everything is built in code when you enter.

const SAVE_PATH := "user://swat_mode.cfg"
const WORLD_POSITION := Vector3(1500.0, 0.0, 1500.0)
const FLOOR_HEIGHT := 3.0
## Half the house size (x, z). The hallway runs along x through the middle.
const HOUSE_HALF := Vector2(8.0, 6.0)
const HALL_HALF := 1.0
const WALL := 0.2
const DOOR_WIDTH := 1.1
const DOOR_HEIGHT := 2.15
const START := Vector3(-16.5, 0.05, 0.0)
const RIFLE := "res://scenes/items/rifle.tscn"
const RIFLE_MAG := "res://scenes/items/rifle_magazine.tscn"
const SILENCER := "res://scenes/items/silencer.tscn"
const LASER := "res://scenes/items/laser.tscn"
const LASER_LIGHT := "res://scenes/items/laser_light.tscn"
const VEST := "res://scenes/items/military_vest.tscn"

var player: XRPlayer = null
var active := false
var level := 1
var best_level := 1
## "briefing", "mission", "done", "failed"
var state := "briefing"
var floors := 1
## Rooms: {floor, rect (Rect2 in x / z), door (Vector3 local, on the hallway wall), inward (Vector3)}.
var rooms: Array[Dictionary] = []

var suspects_total := 0
var suspects_down := 0
var arrests := 0
var civilians_total := 0
var civilians_lost := 0
var penalties := 0

var _sandbox_spawn: Transform3D
var _world: Node3D
var _house: Node3D
var _npcs: Array[SwatNpc] = []
var _officers: Array[SwatNpc] = []
var _items: Array[Node] = []
var _rifle: Gun = null
var _trail: Array[Vector3] = []
var _board: Label3D
var _notice: Label3D
var _notice_time := 0.0
var _saved_env := {}
var _step_noise := 0.0
var _fail_timer := -1.0
var _siren_lights: Array[OmniLight3D] = []
var _siren_time := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("swat_mode")
	add_to_group("noise_listener")
	position = WORLD_POSITION
	visible = false
	_rng.randomize()
	_load_progress()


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
	_set_night(true)
	_build_world()
	_build_house()
	_build_notice()
	if not player.died.is_connected(_on_player_died):
		player.died.connect(_on_player_died)
	_to_briefing()
	_give_loadout()
	_notify("SWAT MODE - level %d\nStand on START MISSION when ready" % level, 6.0)


func exit_to_sandbox() -> void:
	if not active:
		return
	active = false
	if player.died.is_connected(_on_player_died):
		player.died.disconnect(_on_player_died)
	_clear_npcs()
	for item in _items:
		if is_instance_valid(item):
			var grabbable := item as Grabbable
			if grabbable and grabbable.held_by:
				grabbable.held_by.force_release()
			item.queue_free()
	_items.clear()
	_rifle = null
	if is_instance_valid(_notice):
		_notice.queue_free()
	if is_instance_valid(_world):
		_world.queue_free()
	_set_night(false)
	visible = false
	player.set_spawn(_sandbox_spawn)
	player.full_heal()
	player.teleport(_sandbox_spawn)
	player.set_status("")


func _start_transform() -> Transform3D:
	return Transform3D(Basis.looking_at(Vector3.RIGHT, Vector3.UP), to_global(START))


func _to_briefing() -> void:
	state = "briefing"
	_fail_timer = -1.0
	player.full_heal()
	player.set_spawn(_start_transform())
	player.teleport(_start_transform())
	_spawn_officers()
	_reset_trail()
	_update_board()


func start_mission() -> void:
	if not active or state == "mission":
		return
	_clear_npcs()
	_build_house()
	_spawn_officers()
	_reset_trail()
	_spawn_people()
	_refill_magazines()
	if not is_instance_valid(_rifle):
		_give_loadout()
	player.full_heal()
	state = "mission"
	_update_board()
	_notify("LEVEL %d - Clear the house\n%d suspects, %d civilians.\nDon't shoot civilians!" % [level, suspects_total, civilians_total], 5.0)


# --- Game loop ---

func _physics_process(delta: float) -> void:
	if not active or player == null:
		return
	_update_trail()
	_update_siren(delta)
	_notice_time -= delta
	if _notice and _notice_time <= 0.0:
		_notice.visible = false
	if state == "mission":
		# Running is loud.
		_step_noise -= delta
		var speed := Vector2(player.velocity.x, player.velocity.z).length()
		if speed > 3.2 and _step_noise <= 0.0:
			_step_noise = 0.4
			make_noise(player.global_position, 4.5)
	if _fail_timer >= 0.0:
		_fail_timer -= delta
		if _fail_timer < 0.0:
			_clear_npcs()
			_build_house()
			_to_briefing()
	_update_status()


## Something loud at `where`: people on the same floor within `radius` hear it.
func make_noise(where: Vector3, radius: float) -> void:
	var noise_floor := floor_of(where)
	for npc in _npcs:
		if npc.dead or npc.kind == SwatNpc.Kind.OFFICER:
			continue
		if floor_of(npc.global_position) == noise_floor and npc.global_position.distance_to(where) < radius:
			npc.hear(where)


## Called by every gun the player fires (see Gun.fire_round).
func on_gunshot(_gun: Node3D, where: Vector3, quieter: float) -> void:
	if not active or state != "mission":
		return
	var radius := 30.0
	if quieter >= 20.0:
		radius = 6.0
	elif quieter > 0.0:
		radius = 10.0
	make_noise(where, radius)


func player_light_on() -> bool:
	for hand: VRHand in [player.left_hand, player.right_hand]:
		var gun := hand.held as Gun
		if gun == null:
			continue
		for attachment: Variant in gun.attachments.values():
			if is_instance_valid(attachment):
				var kind := (attachment as Attachment).kind
				if kind == Attachment.Kind.FLASHLIGHT or kind == Attachment.Kind.LASER_LIGHT:
					return true
	return false


func hostage_delay() -> float:
	return maxf(1.15 - level * 0.07, 0.6)


func _on_npc_died(npc: SwatNpc, by_player: bool) -> void:
	if state != "mission":
		return
	match npc.kind:
		SwatNpc.Kind.CIVILIAN:
			if by_player:
				_fail("You shot a civilian!")
				return
			civilians_lost += 1
			_notify("Civilian killed!", 2.5)
		SwatNpc.Kind.SUSPECT:
			suspects_down += 1
			if npc.is_surrendered and by_player:
				penalties += 1
				_notify("Unauthorized force:\nthat suspect had surrendered!", 3.0)
			else:
				_notify("Suspect down  (%d left)" % _suspects_left(), 1.8)
				# The nearest teammate calls it.
				var nearest: SwatNpc = null
				for officer in _officers:
					if is_instance_valid(officer) and not officer.dead and officer.global_position.distance_to(npc.global_position) < 15.0:
						if nearest == null or officer.global_position.distance_to(npc.global_position) < nearest.global_position.distance_to(npc.global_position):
							nearest = officer
				if nearest:
					nearest.shout(SwatNpc.OFFICER_DOWN, 0.9)
		SwatNpc.Kind.OFFICER:
			_notify("OFFICER DOWN!", 2.5)
	_update_board()
	_check_done()


func _on_surrendered(_npc: SwatNpc) -> void:
	_notify("Suspect surrendered!\nWalk up to arrest them", 3.0)


func on_arrested(_npc: SwatNpc) -> void:
	arrests += 1
	suspects_down += 1
	_notify("Suspect arrested  (%d left)" % _suspects_left(), 2.0)
	_update_board()
	_check_done()


func _suspects_left() -> int:
	return maxi(suspects_total - suspects_down, 0)


func _check_done() -> void:
	if state != "mission" or _suspects_left() > 0:
		return
	state = "done"
	var saved := civilians_total - civilians_lost
	var stars := 3 - mini(civilians_lost, 2) - mini(penalties, 1)
	var rating: String = ["D", "C", "B", "A"][clampi(stars, 0, 3)]
	_notify("HOUSE CLEAR!  Rating %s\nCivilians saved %d/%d   Arrests %d\nBack to the van for level %d" % [rating, saved, civilians_total, arrests, level + 1], 7.0)
	Sfx.play_at(player.camera, Sfx.ding(), 0.0)
	level += 1
	best_level = maxi(best_level, level)
	_save_progress()
	_update_board()


func _fail(reason: String) -> void:
	if state != "mission":
		return
	state = "failed"
	_notify("MISSION FAILED\n%s" % reason, 4.0)
	_fail_timer = 3.5
	_update_board()


func _on_player_died() -> void:
	_fail("You were killed")


# --- Places in the house (used by SwatNpc) ---

func floor_of(where: Vector3) -> int:
	var y := to_local(where).y
	return clampi(int(floor((y + 1.0) / FLOOR_HEIGHT)), 0, maxi(floors - 1, 0))


## Index into `rooms`, or -1 for the hallway / stairs / outside.
func room_index_at(where: Vector3) -> int:
	var local := to_local(where)
	var f := floor_of(where)
	for i in rooms.size():
		var room: Dictionary = rooms[i]
		if int(room.floor) == f and (room.rect as Rect2).has_point(Vector2(local.x, local.z)):
			return i
	return -1


func same_room(a: Node3D, b: Node3D) -> bool:
	var index := room_index_at(a.global_position)
	return index >= 0 and index == room_index_at(b.global_position)


## Waypoints from `from` to `to` on one floor: through the doors and the hallway.
func path(from: Vector3, to: Vector3) -> Array:
	var a := room_index_at(from)
	var b := room_index_at(to)
	var points: Array = []
	if a == b:
		return [to]
	if a >= 0:
		points.append(_door_point(a, 0.6))
		points.append(_door_point(a, -0.7))
	if b >= 0:
		points.append(_door_point(b, -0.7))
		points.append(_door_point(b, 0.6))
	points.append(to)
	return points


## A point on the line through a room's door: positive = inside the room.
func _door_point(index: int, inside: float) -> Vector3:
	var room: Dictionary = rooms[index]
	return to_global((room.door as Vector3) + (room.inward as Vector3) * inside)


## Where a "door" suspect waits: inside the room beside the doorway, facing it.
func ambush_spot(npc: SwatNpc) -> Variant:
	var index := room_index_at(npc.global_position)
	if index < 0:
		return null
	var room: Dictionary = rooms[index]
	var door: Vector3 = room.door
	var inward: Vector3 = room.inward
	var side := 1.0 if npc.get_instance_id() % 2 == 0 else -1.0
	var rect: Rect2 = room.rect
	var spot := door + inward * 0.6 + Vector3(side * 0.95, 0, 0)
	spot.x = clampf(spot.x, rect.position.x + 0.45, rect.end.x - 0.45)
	return [to_global(spot), to_global(door + Vector3(0, 1.4, 0))]


## Where teammate `index` should stand: a few steps back along your path.
func trail_point(index: int) -> Vector3:
	var back := (index + 1) * 5
	if _trail.size() > back:
		return _trail[_trail.size() - 1 - back]
	# Not enough trail yet (just started or respawned): stand behind you.
	var behind := player.camera.global_basis.z
	behind.y = 0.0
	if behind.length_squared() < 0.01:
		behind = Vector3.BACK
	return player.global_position + behind.normalized() * 1.6 * (index + 1)


func _reset_trail() -> void:
	_trail.clear()
	var start := to_global(START)
	for i in range(14, -1, -1):
		_trail.append(start + Vector3(-0.35 * i, 0, 0.0))


func _update_trail() -> void:
	var feet := player.global_position
	if _trail.is_empty() or _trail[-1].distance_to(feet) > 0.35:
		# A teleport (respawn) restarts the trail.
		if not _trail.is_empty() and _trail[-1].distance_to(feet) > 4.0:
			_trail.clear()
		_trail.append(feet)
		if _trail.size() > 80:
			_trail.pop_front()


# --- People ---

func _clear_npcs() -> void:
	for npc in _npcs:
		if is_instance_valid(npc):
			npc.queue_free()
	_npcs.clear()
	_officers.clear()


func _add_npc(kind: SwatNpc.Kind, weapon: String, where: Vector3, yaw: float) -> SwatNpc:
	var npc := SwatNpc.new()
	npc.setup(kind, weapon, level)
	npc.mode = self
	npc.position = where
	npc.rotation.y = yaw
	add_child(npc)
	npc.died.connect(_on_npc_died)
	npc.surrendered.connect(_on_surrendered)
	_npcs.append(npc)
	return npc


func _spawn_officers() -> void:
	for officer in _officers:
		if is_instance_valid(officer):
			_npcs.erase(officer)
			officer.queue_free()
	_officers.clear()
	for i in 2:
		var officer := _add_npc(SwatNpc.Kind.OFFICER, "rifle", START + Vector3(-1.8 - i * 1.6, 0, 0.7 if i == 0 else -0.7), -PI * 0.5)
		officer.officer_index = i
		_officers.append(officer)


func _spawn_people() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	suspects_total = mini(2 + level, 11)
	civilians_total = mini(2 + level / 2, 7)
	suspects_down = 0
	arrests = 0
	civilians_lost = 0
	penalties = 0
	var hostage_takers := mini(level - 1, 3)
	var used: Array[Vector3] = []
	var room_order: Array[int] = []
	for i in rooms.size():
		room_order.append(i)
	# Civilians first (some become hostages).
	var civilians: Array[SwatNpc] = []
	for i in civilians_total:
		var room := room_order[rng.randi() % room_order.size()]
		var spot := _free_spot(room, used, rng)
		civilians.append(_add_npc(SwatNpc.Kind.CIVILIAN, "", spot, rng.randf() * TAU))
	for i in suspects_total:
		var weapon := _pick_weapon(rng)
		var spot: Vector3
		var hostage: SwatNpc = null
		if i < hostage_takers and i < civilians.size():
			hostage = civilians[i]
			var room := room_index_at(to_global(hostage.position))
			# Stand just behind the hostage.
			spot = hostage.position + Vector3(rng.randf_range(-0.6, 0.6), 0, 0)
			spot += (rooms[maxi(room, 0)].inward as Vector3) * 0.8 if room >= 0 else Vector3.ZERO
			spot = _clamp_to_room(room, spot)
			used.append(spot)
		else:
			spot = _free_spot(room_order[rng.randi() % room_order.size()], used, rng)
		var suspect := _add_npc(SwatNpc.Kind.SUSPECT, weapon, spot, rng.randf() * TAU)
		var behaviors := ["rush", "door", "hold"]
		suspect.behavior = "rush" if weapon in ["knife", "bat"] else behaviors[rng.randi() % 3]
		suspect.will_surrender = hostage == null and rng.randf() < maxf(0.35 - level * 0.04, 0.1)
		if hostage:
			suspect.hostage = hostage
			hostage.cowering = true
			suspect.weapon = "glock" if weapon in ["knife", "bat"] and rng.randf() < 0.5 else weapon


func _pick_weapon(rng: RandomNumberGenerator) -> String:
	var roll := rng.randf()
	var uzi := minf(0.08 + level * 0.08, 0.45)
	var melee := maxf(0.4 - level * 0.05, 0.15)
	if roll < uzi:
		return "uzi"
	if roll < uzi + melee:
		return "knife" if rng.randf() < 0.5 else "bat"
	return "glock"


func _free_spot(room: int, used: Array[Vector3], rng: RandomNumberGenerator) -> Vector3:
	var data: Dictionary = rooms[room]
	var rect: Rect2 = data.rect
	var inward: Vector3 = data.inward
	var y := float(data.floor) * FLOOR_HEIGHT + 0.05
	var best := Vector3.ZERO
	for attempt in 12:
		var x := rng.randf_range(rect.position.x + 0.7, rect.end.x - 0.7)
		# Between the door wall and the furniture by the outside wall.
		var depth := rng.randf_range(0.9, rect.size.y - 2.15)
		var z := (rect.position.y + depth) if inward.z > 0.0 else (rect.end.y - depth)
		best = Vector3(x, y, z)
		var ok := true
		for other in used:
			if other.distance_to(best) < 0.9:
				ok = false
		if ok:
			break
	used.append(best)
	return best


func _clamp_to_room(room: int, spot: Vector3) -> Vector3:
	if room < 0:
		return spot
	var rect: Rect2 = rooms[room].rect
	spot.x = clampf(spot.x, rect.position.x + 0.45, rect.end.x - 0.45)
	spot.z = clampf(spot.z, rect.position.y + 0.45, rect.end.y - 0.45)
	return spot


# --- Loadout ---

func _give_loadout() -> void:
	if is_instance_valid(_rifle):
		return
	_rifle = _make_rifle(_start_transform())
	LevelBuilder.give(player, _rifle, player.right_hand)
	_refill_magazines()
	# You start the raid wearing a plate carrier.
	if player.holsters.worn_vest() == null:
		var vest := LevelBuilder.spawn_item(self, VEST, _start_transform())
		vest.free_when_fallen = false
		var slot := player.holsters.get_node_or_null("Chest") as HolsterSlot
		if slot and slot.item == null:
			vest.holster_into(slot)
		else:
			LevelBuilder.give(player, vest, null)
		_items.append(vest)


## The rifle with a silencer, a laser sight on the side and a light + laser underneath.
func _make_rifle(where: Transform3D) -> Gun:
	var rifle := (load(RIFLE) as PackedScene).instantiate() as Gun
	var bottom := Marker3D.new()
	bottom.name = "MountBottom"
	# Side-rail gear turned so it hangs under the handguard.
	bottom.transform = Transform3D(Basis(Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)), Vector3(0, 0.006, -0.3))
	rifle.add_child(bottom)
	Grabbable.add_to_world(rifle, where, Vector3.ZERO, self)
	rifle.free_when_fallen = false
	_items.append(rifle)
	for entry: Array in [[SILENCER, ""], [LASER, ""], [LASER_LIGHT, "bottom"]]:
		var attachment := (load(entry[0]) as PackedScene).instantiate() as Attachment
		if not String(entry[1]).is_empty():
			attachment.slot = entry[1]
		Grabbable.add_to_world(attachment, where, Vector3.ZERO, self)
		var mount := rifle.get_node_or_null(String(Gun.MOUNTS[attachment.slot])) as Node3D
		if mount and not rifle.attachments.has(attachment.slot):
			rifle.attachments[attachment.slot] = attachment
			attachment.mount_on(rifle, mount)
		_items.append(attachment)
	return rifle


## Spare magazines on the table at the van.
func _refill_magazines() -> void:
	# Forget items that are gone (a magazine pushed into the gun is deleted).
	for i in range(_items.size() - 1, -1, -1):
		if not is_instance_valid(_items[i]):
			_items.remove_at(i)
	# Clear unused spares left lying around the van, so they don't pile up.
	for item in _items.duplicate():
		var mag := item as Magazine
		if mag and not mag.is_held() and mag.holstered_in == null and mag.is_inside_tree():
			if mag.global_position.distance_to(to_global(START)) < 6.0:
				_items.erase(mag)
				mag.queue_free()
	for i in 4:
		var spot := to_global(Vector3(-17.9 + i * 0.16, 0.93, -2.2))
		var mag := LevelBuilder.spawn_item(self, RIFLE_MAG, LevelBuilder.on_side(spot, 90.0))
		mag.free_when_fallen = false
		_items.append(mag)


# --- Night ---

func _set_night(on: bool) -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var world := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	var sun := scene.get_node_or_null("Sun") as DirectionalLight3D
	var clouds := scene.get_node_or_null("CloudDome") as Node3D
	var env: Environment = world.environment if world else null
	var sky: ProceduralSkyMaterial = null
	var cloud_sky: ShaderMaterial = null
	if env and env.sky:
		sky = env.sky.sky_material as ProceduralSkyMaterial
		# The game normally uses the cloud sky shader (see cloud_dome.gd).
		cloud_sky = env.sky.sky_material as ShaderMaterial
	if on:
		_saved_env = {}
		if env:
			_saved_env["ambient_source"] = env.ambient_light_source
			_saved_env["ambient_color"] = env.ambient_light_color
			_saved_env["ambient_energy"] = env.ambient_light_energy
			_saved_env["fog"] = env.fog_enabled
			_saved_env["fog_color"] = env.fog_light_color
			_saved_env["fog_density"] = env.fog_density
			env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			env.ambient_light_color = Color(0.05, 0.06, 0.1)
			env.ambient_light_energy = 0.5
			env.fog_enabled = true
			env.fog_light_color = Color(0.02, 0.025, 0.05)
			env.fog_density = 0.012
		if sky:
			_saved_env["sky"] = [sky.sky_top_color, sky.sky_horizon_color, sky.ground_bottom_color, sky.ground_horizon_color]
			sky.sky_top_color = Color(0.005, 0.008, 0.02)
			sky.sky_horizon_color = Color(0.03, 0.04, 0.07)
			sky.ground_bottom_color = Color(0.01, 0.01, 0.015)
			sky.ground_horizon_color = Color(0.03, 0.04, 0.07)
		if cloud_sky:
			var night := {"sky_top_color": Color(0.005, 0.008, 0.02), "sky_horizon_color": Color(0.03, 0.04, 0.07),
				"ground_horizon_color": Color(0.03, 0.04, 0.07), "ground_bottom_color": Color(0.01, 0.01, 0.015),
				"clouds_enabled": 0.0}
			var saved := {}
			for key: String in night:
				saved[key] = cloud_sky.get_shader_parameter(key)
				cloud_sky.set_shader_parameter(key, night[key])
			_saved_env["cloud_sky"] = saved
		if sun:
			_saved_env["sun"] = [sun.light_energy, sun.light_color]
			sun.light_energy = 0.12
			sun.light_color = Color(0.6, 0.7, 1.0)
		if clouds:
			_saved_env["clouds"] = clouds.visible
			clouds.visible = false
	elif not _saved_env.is_empty():
		if env and _saved_env.has("ambient_source"):
			env.ambient_light_source = _saved_env.ambient_source
			env.ambient_light_color = _saved_env.ambient_color
			env.ambient_light_energy = _saved_env.ambient_energy
			env.fog_enabled = _saved_env.fog
			env.fog_light_color = _saved_env.fog_color
			env.fog_density = _saved_env.fog_density
		if sky and _saved_env.has("sky"):
			var colors: Array = _saved_env.sky
			sky.sky_top_color = colors[0]
			sky.sky_horizon_color = colors[1]
			sky.ground_bottom_color = colors[2]
			sky.ground_horizon_color = colors[3]
		if cloud_sky and _saved_env.has("cloud_sky"):
			var saved: Dictionary = _saved_env.cloud_sky
			for key: String in saved:
				cloud_sky.set_shader_parameter(key, saved[key])
		if sun and _saved_env.has("sun"):
			sun.light_energy = _saved_env.sun[0]
			sun.light_color = _saved_env.sun[1]
		if clouds and _saved_env.has("clouds"):
			clouds.visible = _saved_env.clouds
		_saved_env = {}


# --- Messages ---

func _build_notice() -> void:
	_notice = Label3D.new()
	_notice.pixel_size = 0.0012
	_notice.font_size = 40
	_notice.outline_size = 10
	_notice.no_depth_test = true
	_notice.fixed_size = false
	_notice.modulate = Color(1.0, 0.92, 0.55)
	_notice.position = Vector3(0, 0.12, -1.0)
	_notice.visible = false
	player.camera.add_child(_notice)


func _notify(text: String, seconds: float) -> void:
	if _notice == null or not is_instance_valid(_notice):
		return
	_notice.text = text
	_notice.visible = true
	_notice_time = seconds


func _update_status() -> void:
	var text := "SWAT  L%d" % level
	if state == "mission":
		text += "\nSuspects left %d\nCivilians %d/%d" % [_suspects_left(), civilians_total - civilians_lost, civilians_total]
	player.set_status(text)


func _update_board() -> void:
	if _board == null or not is_instance_valid(_board):
		return
	var text := "SWAT - LEVEL %d   (best %d)\n" % [level, best_level]
	match state:
		"mission":
			text += "Mission in progress\nSuspects left: %d   Arrests: %d\nCivilians: %d/%d alive" % [_suspects_left(), arrests, civilians_total - civilians_lost, civilians_total]
		"done":
			text += "House cleared!\nStand on START MISSION for the next level"
		"failed":
			text += "Mission failed. Regrouping..."
		_:
			text += "Stand on START MISSION.\nSilencer keeps you quiet. Running is loud.\nSuspects hear you only on their floor.\nAim at a suspect - some give up. Walk up to arrest."
	_board.text = text


func _update_siren(delta: float) -> void:
	_siren_time += delta
	for i in _siren_lights.size():
		var on := fmod(_siren_time * 2.5 + i * 0.5, 1.0) < 0.5
		_siren_lights[i].light_energy = 2.5 if on else 0.0


# --- Building ---

func _build_world() -> void:
	if is_instance_valid(_world):
		_world.queue_free()
	_siren_lights.clear()
	_world = Node3D.new()
	_world.name = "Street"
	add_child(_world)
	var grass := LevelBuilder.grid_material(Color(0.07, 0.1, 0.07), Color(0.09, 0.12, 0.09), 4.0)
	var asphalt := LevelBuilder.color_material(Color(0.08, 0.08, 0.09), 0.95)
	var concrete := LevelBuilder.color_material(Color(0.32, 0.32, 0.33), 0.9)
	var pole := LevelBuilder.color_material(Color(0.2, 0.2, 0.22), 0.5)
	LevelBuilder.block(_world, Vector3(120, 1, 120), Vector3(0, -0.5, 0), grass)
	LevelBuilder.visual_box(_world, Vector3(10, 0.02, 120), Vector3(-21, 0.01, 0), asphalt)
	LevelBuilder.visual_box(_world, Vector3(8.0, 0.02, 1.4), Vector3(-12.0, 0.012, 0), concrete)
	# Street lights.
	for z in [-9.0, 9.0]:
		LevelBuilder.cylinder(_world, 0.08, 5.0, Vector3(-15.5, 2.5, z), pole)
		LevelBuilder.visual_box(_world, Vector3(0.6, 0.12, 0.3), Vector3(-15.2, 5.0, z), LevelBuilder.color_material(Color(1.0, 0.8, 0.5), 0.4, 3.0))
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(-15.2, 4.7, z)
		lamp.light_color = Color(1.0, 0.78, 0.5)
		lamp.light_energy = 1.6
		lamp.omni_range = 13.0
		_world.add_child(lamp)
	# Police van with flashing lights.
	var van := LevelBuilder.color_material(Color(0.07, 0.08, 0.12), 0.5)
	LevelBuilder.block(_world, Vector3(2.3, 2.4, 5.4), Vector3(-20.0, 1.3, 3.2), van)
	for wheel_z in [1.4, 5.0]:
		for x in [-21.15, -18.85]:
			LevelBuilder.cylinder(_world, 0.38, 0.25, Vector3(x, 0.38, wheel_z), pole, false).rotation_degrees.z = 90.0
	var van_label := LevelBuilder.label(_world, "SWAT", Vector3(-18.84, 1.6, 3.2), 0.008, false, 96)
	van_label.rotation_degrees.y = 90.0
	for i in 2:
		var color := Color(1.0, 0.1, 0.1) if i == 0 else Color(0.15, 0.3, 1.0)
		LevelBuilder.visual_box(_world, Vector3(0.3, 0.15, 0.5), Vector3(-20.0, 2.58, 2.2 + i * 0.7), LevelBuilder.color_material(color, 0.3, 2.0))
		var light := OmniLight3D.new()
		light.position = Vector3(-20.0, 2.9, 2.2 + i * 0.7)
		light.light_color = color
		light.omni_range = 10.0
		_world.add_child(light)
		_siren_lights.append(light)
	# Gear table, pads and the board.
	LevelBuilder.table(_world, Vector3(-17.6, 0, -2.2))
	LevelBuilder.stand_pad(_world, Vector3(-14.8, 0, -2.6), "START MISSION", 2.0).activated.connect(start_mission)
	LevelBuilder.stand_pad(_world, Vector3(-21.0, 0, -3.5), "EXIT TO SANDBOX", 3.0).activated.connect(exit_to_sandbox)
	_board = LevelBuilder.label(_world, "", Vector3(-19.2, 2.5, -4.6), 0.004, false, 48)
	_board.rotation_degrees.y = 50.0
	_board.modulate = Color(0.85, 0.92, 1.0)
	var help := LevelBuilder.label(_world, "Spare magazines on the table", Vector3(-17.6, 1.25, -2.2), 0.003, true, 40)
	help.modulate = Color(0.8, 0.8, 0.8)
	StaticMerge.merge(_world)


func _build_house() -> void:
	if is_instance_valid(_house):
		_house.free()
	_house = Node3D.new()
	_house.name = "House"
	add_child(_house)
	floors = 1 if level < 3 else 2
	var rng := RandomNumberGenerator.new()
	rng.seed = level * 7919 + _rng.randi() % 1000
	_layout(rng)
	SwatHouseBuilder.new(_house, rooms, floors, level, rng).build()
	StaticMerge.merge(_house)


## Splits each floor into rooms on both sides of the hallway.
func _layout(rng: RandomNumberGenerator) -> void:
	rooms.clear()
	for f in floors:
		for side in [-1.0, 1.0]:
			var x := -HOUSE_HALF.x
			while x < HOUSE_HALF.x - 0.01:
				var width := rng.randf_range(3.8, 6.0)
				if HOUSE_HALF.x - (x + width) < 3.4:
					width = HOUSE_HALF.x - x
				var z0 := HALL_HALF if side > 0.0 else -HOUSE_HALF.y
				var z1 := HOUSE_HALF.y if side > 0.0 else -HALL_HALF
				var door_x := rng.randf_range(x + 0.9, x + width - 0.9)
				rooms.append({
					"floor": f,
					"rect": Rect2(x, z0, width, z1 - z0),
					"door": Vector3(door_x, f * FLOOR_HEIGHT, side * HALL_HALF),
					"inward": Vector3(0, 0, side),
				})
				x += width


# --- Saving ---

func _load_progress() -> void:
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) == OK:
		level = int(config.get_value("swat", "level", 1))
		best_level = int(config.get_value("swat", "best_level", level))


func _save_progress() -> void:
	var config := ConfigFile.new()
	config.set_value("swat", "level", level)
	config.set_value("swat", "best_level", best_level)
	config.save(SAVE_PATH)
