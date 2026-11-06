class_name SwatNpc
extends CharacterBody3D
## A person in SWAT mode. One script for all of them:
## - CIVILIAN: stands around, cowers with hands up when shooting starts. Don't shoot them!
## - SUSPECT: armed with a knife / bat (melee), a Glock or an Uzi. Calm until they hear you
##   (only on their own floor) or see you. Then, depending on `behavior`:
##     "rush"  - runs at you,
##     "door"  - waits beside the door of their room and shoots whoever comes through,
##     "hold"  - stays put, aims the way the noise came from and shoots on sight.
##   A hostage taker shoots their hostage about a second after you enter the room.
##   Some suspects give up when you point your gun at them: walk up to them to arrest them.
## - OFFICER: your teammate. Follows your path through the house and shoots armed suspects.

signal died(npc: SwatNpc, by_player: bool)
signal surrendered(npc: SwatNpc)

enum Kind { CIVILIAN, SUSPECT, OFFICER }

const HEAD_HEIGHT := 1.62
const HEAD_RADIUS := 0.14
const EYE_HEIGHT := 1.58
const GRAVITY := 9.8
const ARM_LENGTH := 0.6
const CROUCH := 0.45

var mode: Node = null
var kind := Kind.CIVILIAN
## "knife", "bat", "glock", "uzi" (suspects) or "rifle" (officers).
var weapon := ""
var behavior := "hold"
var level := 1
var max_health := 100.0
var health := 100.0
var dead := false
var is_surrendered := false
var arrested := false
var will_surrender := false
var hostage: SwatNpc = null
var officer_index := 0
var alerted := false
var cowering := false

var _alert_pos := Vector3.ZERO
var _target: Node3D = null
var _seen_time := 0.0
var _shot_cooldown := 0.0
var _burst_left := 0
var _burst_pause := 0.0
var _melee_cooldown := 0.0
var _hostage_timer := -1.0
var _path: Array[Vector3] = []
var _path_goal := Vector3(INF, INF, INF)
var _repath := 0.0
var _think := 0.0
var _aimed_time := 0.0
var _walk_phase := 0.0
var _flinch := 0.0
var _swing := 0.0
var _fall := 0.0
var _crouch := 0.0
var _look_yaw := 0.0
var _idle_time := 0.0

var _model: Node3D
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _weapon_mesh: Node3D
var _muzzle: Node3D
var _body_shape: CollisionShape3D
var _head_shape: CollisionShape3D
var _light: SpotLight3D


func setup(npc_kind: Kind, npc_weapon := "", npc_level := 1) -> void:
	kind = npc_kind
	weapon = npc_weapon
	level = npc_level
	match kind:
		Kind.CIVILIAN:
			max_health = 60.0
		Kind.SUSPECT:
			max_health = 100.0
		Kind.OFFICER:
			max_health = 160.0
	health = max_health


func _ready() -> void:
	add_to_group("swat_npc")
	if kind == Kind.OFFICER:
		# Your bullets pass through teammates, and they never block you in a doorway.
		collision_layer = 128
		collision_mask = 1
	else:
		collision_layer = 16
		collision_mask = 1 | 16
	floor_snap_length = 0.4
	floor_max_angle = deg_to_rad(50.0)
	var body := CapsuleShape3D.new()
	body.radius = 0.25
	body.height = 1.45
	_body_shape = CollisionShape3D.new()
	_body_shape.shape = body
	_body_shape.position.y = 0.73
	add_child(_body_shape)
	var head := SphereShape3D.new()
	head.radius = HEAD_RADIUS
	_head_shape = CollisionShape3D.new()
	_head_shape.shape = head
	_head_shape.position.y = HEAD_HEIGHT
	add_child(_head_shape)
	_build_model()
	_look_yaw = rotation.y


func _physics_process(delta: float) -> void:
	if not _jets.is_empty() or not _drips.is_empty() or _bleed > 0.0 or _artery_bleed > 0.0:
		_update_bleeding(delta)
	_update_face(delta)
	if dead:
		_fall = minf(_fall + delta * 3.0, 1.0)
		_model.rotation.x = -PI * 0.5 * _fall * _fall
		_model.position.y = 0.12 * _fall
		return
	_shot_cooldown -= delta
	_burst_pause -= delta
	_melee_cooldown -= delta
	_flinch = move_toward(_flinch, 0.0, delta * 4.0)
	_swing = move_toward(_swing, 0.0, delta * 3.5)
	var move := Vector3.ZERO
	match kind:
		Kind.CIVILIAN:
			move = _civilian_update(delta)
		Kind.SUSPECT:
			move = _suspect_update(delta)
		Kind.OFFICER:
			move = _officer_update(delta)
	var blend := 1.0 - exp(-10.0 * delta)
	velocity.x = lerpf(velocity.x, move.x, blend)
	velocity.z = lerpf(velocity.z, move.z, blend)
	velocity.y = -0.5 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	_animate(delta)


# --- Damage ---

## Called by bullets, melee weapons and other people.
func take_damage(amount: float, hit_position: Vector3, direction: Vector3, _force: float, source: Node3D = null) -> void:
	if dead:
		return
	_last_by_player = _is_player_source(source)
	var head := _head_shape.global_position
	# The head itself, not the neck below it.
	var headshot := hit_position.distance_to(head) < HEAD_RADIUS + 0.03 and hit_position.y > head.y - 0.07
	health -= amount * (4.0 if headshot else 1.0)
	_flinch = 1.0
	# Bullets and blades make wounds that bleed; bats and fists only bruise.
	var blunt := source is MeleeWeapon and not (source as MeleeWeapon).blade
	if not blunt and amount > 0.0 and hit_position != Vector3.ZERO:
		Blood.spray(self, hit_position, direction, amount)
		_add_wound(hit_position, amount)
		var bullet := source == null or source is Gun or source is SwatNpc or source is Combatant
		# A bullet through an artery: a mist of blood.
		if _check_artery(hit_position) and bullet:
			Blood.mist(self, hit_position, direction, 1.0)
	if health <= 0.0:
		_die(_last_by_player)
		return
	_pain_time = 1.2
	shout(PAIN_LINES, 0.6, 1.5)
	# Getting shot tells you where the shooter is.
	if kind == Kind.SUSPECT and not is_surrendered and source:
		alert(source.global_position)
	elif kind == Kind.CIVILIAN:
		cowering = true


# --- Face and voice ---

const SUSPECT_HEARD := ["Who's there?!", "Did you hear that?", "Something's wrong...", "Check it out!"]
const SUSPECT_SPOTTED := ["POLICE!", "Cops! Get them!", "They're here!", "Light 'em up!", "It's a raid!"]
const HOSTAGE_LINES := ["Stay back or she dies!", "Don't come any closer!", "One more step...!"]
const SURRENDER_LINES := ["Okay! Okay! I give up!", "Don't shoot!", "I surrender!"]
const CIVILIAN_LINES := ["Help!", "Please don't hurt me!", "Don't shoot!", "Oh god oh god..."]
const CIVILIAN_SAVED := ["Thank god, police!", "Please get me out of here!", "They're upstairs!"]
const OFFICER_CONTACT := ["Contact!", "Drop the weapon!", "Police! Don't move!", "Suspect!"]
const OFFICER_DOWN := ["Suspect down!", "Tango down.", "Threat neutralized."]
const PAIN_LINES := ["ARGH!", "I'm hit!", "Ugh!", "Aah!"]

var _face_ui: Face
var _bubble: SpeechBubble
var _shout_cooldown := 0.0
var _pain_time := 0.0
var _greeted_police := false


## Says one of `lines` in a speech bubble (not too often).
func shout(lines: Array, chance := 1.0, seconds := 2.2) -> void:
	if dead or _bubble == null or _shout_cooldown > 0.0 or randf() > chance:
		return
	_shout_cooldown = 2.5
	_bubble.say(String(lines.pick_random()), seconds)


func _update_face(delta: float) -> void:
	_shout_cooldown = maxf(_shout_cooldown - delta, 0.0)
	_pain_time = maxf(_pain_time - delta, 0.0)
	if _face_ui == null:
		return
	var look := "neutral"
	if dead:
		look = "dead"
		if _bubble:
			_bubble.visible = false
	elif _pain_time > 0.0:
		look = "pain"
	elif is_surrendered or cowering:
		look = "scared"
	elif kind == Kind.SUSPECT and (alerted or _hostage_timer >= 0.0):
		look = "angry"
	elif kind == Kind.OFFICER and _target != null:
		look = "angry"
	elif health < max_health * 0.5:
		look = "hurt"
	_face_ui.set_expression(look)


# --- Bleeding ---

## Arteries close to the skin: [local position, outward direction, radius, bleed (health / s), size].
## On the body (the model faces -Z, +X is their right). Arm ones are on the arm (which moves).
const BODY_ARTERIES := [
	[Vector3(0.055, 1.53, -0.07), Vector3(0.5, 0.1, -1.0), 0.055, 7.0, 1.0],  # right carotid (neck)
	[Vector3(-0.055, 1.53, -0.07), Vector3(-0.5, 0.1, -1.0), 0.055, 7.0, 1.0],  # left carotid
	[Vector3(0.06, 0.78, -0.07), Vector3(-0.4, 0.0, -1.0), 0.05, 4.5, 0.9],  # right femoral (inner thigh)
	[Vector3(-0.06, 0.78, -0.07), Vector3(0.4, 0.0, -1.0), 0.05, 4.5, 0.9],  # left femoral
]
## Per arm (x is flipped for the left arm): brachial (inner upper arm) and the wrist.
const ARM_ARTERIES := [
	[Vector3(-0.04, -0.2, 0.0), Vector3(-1.0, 0.0, -0.3), 0.045, 2.5, 0.6],
	[Vector3(0.0, -0.52, -0.03), Vector3(0.0, 0.0, -1.0), 0.04, 1.3, 0.4],
]

var _bleed := 0.0
var _jets: Array = []
var _artery_bleed := 0.0
var _cut_arteries := {}
var _drips: Array = []
var _last_by_player := false


func _add_wound(at: Vector3, amount: float) -> void:
	_bleed += amount * 0.04
	if _drips.size() < 4:
		var drops := Blood.drip(_model, _model.global_transform.affine_inverse() * at)
		_drips.append(drops)


## Opens an artery if `at` is on one. Returns true if it hit an artery.
func _check_artery(at: Vector3) -> bool:
	var local := _model.global_transform.affine_inverse() * at
	for i in BODY_ARTERIES.size():
		var entry: Array = BODY_ARTERIES[i]
		if local.distance_to(entry[0]) < float(entry[2]):
			_open_artery("body %d" % i, _model, entry[0], entry[1], entry)
			return true
	for a in 2:
		var arm := _arms[a]
		var arm_local := arm.global_transform.affine_inverse() * at
		var flip := Vector3(-1.0 if a == 0 else 1.0, 1.0, 1.0)
		for i in ARM_ARTERIES.size():
			var entry: Array = ARM_ARTERIES[i]
			var pos: Vector3 = (entry[0] as Vector3) * flip
			if arm_local.distance_to(pos) < float(entry[2]):
				_open_artery("arm %d %d" % [a, i], arm, pos, (entry[1] as Vector3) * flip, entry)
				return true
	return false


func _open_artery(key: String, parent: Node3D, pos: Vector3, out: Vector3, entry: Array) -> void:
	if _cut_arteries.has(key):
		return
	_cut_arteries[key] = true
	_artery_bleed += float(entry[3])
	var jet := ArterialJet.new()
	jet.size = float(entry[4])
	parent.add_child(jet)
	var dir := out.normalized()
	jet.transform = Transform3D(Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.9 else Vector3.FORWARD), pos)
	_jets.append(jet)


func _update_bleeding(delta: float) -> void:
	var blood_left := clampf(health / max_health, 0.0, 1.0)
	for i in range(_jets.size() - 1, -1, -1):
		if not is_instance_valid(_jets[i]):
			_jets.remove_at(i)
			continue
		var jet: ArterialJet = _jets[i]
		if dead:
			jet.pressure *= exp(-delta / 1.2)
		else:
			jet.pressure = blood_left
			jet.heart_rate = lerpf(90.0, 165.0, 1.0 - blood_left)
	for drops: Variant in _drips:
		if is_instance_valid(drops):
			(drops as CPUParticles3D).global_rotation = Vector3.ZERO
			(drops as CPUParticles3D).emitting = _bleed > 0.08 and not dead
	if dead:
		return
	# Wounds clot slowly; an open artery doesn't, but flow falls with blood pressure.
	_bleed *= exp(-delta / 25.0)
	var loss := _bleed + _artery_bleed * clampf(blood_left + 0.2, 0.2, 1.0)
	if loss <= 0.0:
		return
	health -= loss * delta
	if health <= 0.0:
		_die(_last_by_player)


## Where a knife sticks into this person: their body, which falls over with them.
func stick_anchor() -> Node3D:
	return _model


func _is_player_source(source: Node3D) -> bool:
	if source == null:
		return false
	if source is XRPlayer:
		return true
	return source is Grabbable


func _die(by_player: bool) -> void:
	if dead:
		return
	dead = true
	collision_layer = 0
	collision_mask = 1
	_body_shape.set_deferred("disabled", true)
	_head_shape.set_deferred("disabled", true)
	if _light:
		_light.visible = false
	Sfx.play_at(self, Sfx.impact_flesh(), 0.0, 0.1)
	died.emit(self, by_player)


func is_threat() -> bool:
	return kind == Kind.SUSPECT and not dead and not is_surrendered


# --- Hearing and seeing ---

## Something loud happened near here (same floor, checked by the mode).
func hear(where: Vector3) -> void:
	if dead:
		return
	if kind == Kind.SUSPECT and not is_surrendered:
		if not alerted:
			shout(SUSPECT_HEARD, 0.8)
		alert(where)
	elif kind == Kind.CIVILIAN:
		if not cowering:
			shout(CIVILIAN_LINES, 0.7)
		cowering = true


func alert(where: Vector3) -> void:
	_alert_pos = where
	if not alerted:
		alerted = true
		_path_goal = Vector3(INF, INF, INF)


var _spotted_player := false


## A suspect who sees you shouts, and the others on this floor nearby hear it.
func _call_out_spotted() -> void:
	if _spotted_player:
		return
	_spotted_player = true
	_shout_cooldown = 0.0
	shout(SUSPECT_SPOTTED)
	if mode:
		mode.call("make_noise", global_position, 12.0)


func _aim_point(who: Node3D) -> Vector3:
	if who is XRPlayer:
		return (who as XRPlayer).camera.global_position - Vector3(0, 0.25, 0)
	if who is SwatNpc:
		return who.global_position + Vector3(0, 1.3 - (who as SwatNpc)._crouch * CROUCH, 0)
	return who.global_position + Vector3(0, 1.3, 0)


func _eye() -> Vector3:
	return global_position + Vector3(0, EYE_HEIGHT - _crouch * CROUCH, 0)


## Can this person see `who`? Walls block it. `cone` = only in front of them.
func can_see(who: Node3D, max_distance: float, cone := true) -> bool:
	if who == null or not is_instance_valid(who):
		return false
	var eye := _eye()
	var aim := _aim_point(who)
	var to := aim - eye
	if to.length() > max_distance:
		return false
	if cone:
		var flat := Vector3(to.x, 0, to.z).normalized()
		if (-global_basis.z).dot(flat) < 0.2:
			return false
	var query := PhysicsRayQueryParameters3D.create(eye, aim, 1, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _sight_range(who: Node3D) -> float:
	# It's dark: they spot you close up, or from further away when your light is on.
	var base := 7.0 + level * 0.5
	if who is XRPlayer and mode and mode.call("player_light_on"):
		base += 7.0
	return base


func _same_floor(who: Node3D) -> bool:
	return mode == null or int(mode.call("floor_of", who.global_position)) == int(mode.call("floor_of", global_position))


# --- Civilian ---

func _civilian_update(delta: float) -> Vector3:
	_crouch = move_toward(_crouch, 1.0 if cowering else 0.0, delta * 3.0)
	if not cowering:
		_idle_look(delta)
	# Relieved when the police reach them.
	var player: XRPlayer = mode.get("player") if mode else null
	if not _greeted_police and player and global_position.distance_to(player.global_position) < 4.0 and can_see(player, 5.0, false):
		_greeted_police = true
		_shout_cooldown = 0.0
		shout(CIVILIAN_SAVED, 1.0, 2.5)
	return Vector3.ZERO


func _idle_look(delta: float) -> void:
	_idle_time -= delta
	if _idle_time <= 0.0:
		_idle_time = randf_range(2.0, 5.0)
		_look_yaw = rotation.y + randf_range(-0.8, 0.8)
	rotation.y = lerp_angle(rotation.y, _look_yaw, 1.0 - exp(-2.0 * delta))


# --- Suspect ---

func _suspect_update(delta: float) -> Vector3:
	if is_surrendered:
		_crouch = move_toward(_crouch, 1.0, delta * 3.0)
		var player: XRPlayer = mode.get("player") if mode else null
		if not arrested and player and Vector2(player.global_position.x - global_position.x, player.global_position.z - global_position.z).length() < 1.1 and _same_floor(player):
			arrested = true
			Sfx.play_at(self, Sfx.cylinder_close(), 0.0)
			mode.call("on_arrested", self)
		return Vector3.ZERO
	var player: XRPlayer = mode.get("player") if mode else null

	# Hostage taker: once you're in the room (or he sees you), he shoots the hostage soon after.
	if hostage and is_instance_valid(hostage) and not hostage.dead:
		if _hostage_timer < 0.0 and player and (bool(mode.call("same_room", self, player)) or can_see(player, 9.0, false)):
			_hostage_timer = float(mode.call("hostage_delay"))
			alert(player.global_position)
			_shout_cooldown = 0.0
			shout(HOSTAGE_LINES, 1.0, 1.6)
		if _hostage_timer >= 0.0:
			_hostage_timer -= delta
			_face(hostage.global_position)
			_aim_arms_at(_aim_point(hostage), delta)
			if _hostage_timer <= 0.0:
				_execute_hostage()
			return Vector3.ZERO

	_check_surrender(delta, player)
	if is_surrendered:
		return Vector3.ZERO

	_think -= delta
	if _think <= 0.0:
		_think = 0.2
		_target = _pick_target()
	var visible := _target != null and can_see(_target, _sight_range(_target), not alerted)
	if visible:
		alert(_target.global_position)
		_call_out_spotted()
		_seen_time += delta
	else:
		_seen_time = 0.0
	if not alerted:
		_idle_look(delta)
		return Vector3.ZERO

	var melee := weapon == "knife" or weapon == "bat"
	if melee:
		var goal := _alert_pos
		if _target and _same_floor(_target):
			goal = _target.global_position
		var distance := _flat_distance(global_position, goal)
		if _target and distance < 1.2 and _same_floor(_target):
			_face(_target.global_position)
			if _melee_cooldown <= 0.0:
				_melee_cooldown = maxf(1.0 - level * 0.05, 0.6)
				_swing = 1.0
				var aim := _aim_point(_target)
				_target.call("take_damage", 18.0 + level * 2.0, aim, (aim - _eye()).normalized(), 4.0, self)
				Sfx.play_at(self, Sfx.impact_flesh(), 2.0, 0.1)
			return Vector3.ZERO
		return _move_to(goal, 3.4 + level * 0.15)

	# Guns.
	if visible:
		_face(_target.global_position)
		_aim_arms_at(_aim_point(_target), delta)
		if _seen_time >= _reaction_time():
			_shoot(_target)
		# Rushers keep coming while shooting; others stand their ground.
		if behavior == "rush" and _flat_distance(global_position, _target.global_position) > 3.0:
			return _move_to(_target.global_position, 1.4)
		return Vector3.ZERO
	_aim_arms_at(_eye() - global_basis.z * 3.0, delta)
	match behavior:
		"rush":
			var goal := _alert_pos
			if player and _same_floor(player):
				goal = player.global_position
			if _flat_distance(global_position, goal) > 1.0:
				return _move_to(goal, 3.0 + level * 0.12)
		"door":
			var spot: Variant = mode.call("ambush_spot", self)
			if spot is Array:
				var where: Vector3 = spot[0]
				if _flat_distance(global_position, where) > 0.25:
					return _move_to(where, 2.6)
				_face(spot[1])
			else:
				_face(_alert_pos)
		_:
			_face(_alert_pos)
	return Vector3.ZERO


func _reaction_time() -> float:
	return maxf(0.75 - level * 0.07, 0.25)


func _pick_target() -> Node3D:
	var best: Node3D = null
	var best_distance := INF
	var candidates: Array = []
	var player: XRPlayer = mode.get("player") if mode else null
	if player and player.health > 0.0:
		candidates.append(player)
	for npc in get_tree().get_nodes_in_group("swat_npc"):
		if (npc as SwatNpc).kind == Kind.OFFICER and not (npc as SwatNpc).dead:
			candidates.append(npc)
	for who: Node3D in candidates:
		if not _same_floor(who):
			continue
		var distance := global_position.distance_to(who.global_position)
		if not can_see(who, 30.0, false):
			distance += 30.0
		if distance < best_distance:
			best_distance = distance
			best = who
	return best


## Some suspects give up when you point your gun at them.
func _check_surrender(delta: float, player: XRPlayer) -> void:
	if not will_surrender or player == null:
		return
	var aimed := false
	for hand: VRHand in [player.left_hand, player.right_hand]:
		var gun := hand.held as Gun
		if gun == null or not is_instance_valid(gun.muzzle):
			continue
		var from := gun.muzzle.global_position
		var forward := -gun.muzzle.global_basis.z.normalized()
		var chest := global_position + Vector3(0, 1.3, 0)
		var along := (chest - from).dot(forward)
		if along > 0.0 and along < 9.0 and (from + forward * along).distance_to(chest) < 0.55:
			aimed = true
	if aimed and can_see(player, 10.0, false):
		_aimed_time += delta
	else:
		_aimed_time = maxf(_aimed_time - delta, 0.0)
	if _aimed_time > 0.5:
		surrender()


func surrender() -> void:
	if is_surrendered or dead:
		return
	is_surrendered = true
	alerted = false
	hostage = null
	_shout_cooldown = 0.0
	shout(SURRENDER_LINES, 1.0, 2.5)
	if _weapon_mesh:
		_weapon_mesh.visible = false
	Sfx.play_at(self, Sfx.thud(), -4.0)
	surrendered.emit(self)


func _execute_hostage() -> void:
	var victim := hostage
	hostage = null
	if victim == null or victim.dead:
		return
	var head := victim._head_shape.global_position
	if weapon == "knife" or weapon == "bat":
		_swing = 1.0
		Sfx.play_at(victim, Sfx.impact_flesh(), 4.0, 0.1)
	else:
		_muzzle_flash()
		Sfx.play_at_position(self, _muzzle.global_position, Sfx.gunshot("pistol"), 0.0, 0.06)
		mode.call("make_noise", _muzzle.global_position, 25.0)
	victim.take_damage(999.0, head, (head - _eye()).normalized(), 3.0, self)


func _shoot(who: Node3D) -> void:
	if _shot_cooldown > 0.0 or _burst_pause > 0.0 or _muzzle == null:
		return
	var uzi := weapon == "uzi"
	if _burst_left <= 0:
		_burst_left = randi_range(4, 7) if uzi else randi_range(1, 3)
	_burst_left -= 1
	_shot_cooldown = 0.075 if uzi else 0.38
	if _burst_left <= 0:
		_burst_pause = randf_range(0.5, 1.1) if uzi else randf_range(0.6, 1.2)
	var spread := (6.5 if uzi else 3.5) / (1.0 + (level - 1) * 0.12)
	_fire_bullet(who, spread, 7.0 if uzi else 11.0, 1 | 2 | 128, Color(1.0, 0.4, 0.2))
	Sfx.play_at_position(self, _muzzle.global_position, Sfx.gunshot("smg" if uzi else "pistol"), -2.0, 0.06)
	mode.call("make_noise", _muzzle.global_position, 25.0)


func _fire_bullet(who: Node3D, spread_deg: float, damage: float, mask: int, color: Color) -> void:
	var from := _muzzle.global_position
	var direction := (_aim_point(who) - from).normalized()
	var side := direction.cross(Vector3.UP).normalized()
	var up := side.cross(direction).normalized()
	var spread := deg_to_rad(spread_deg) * sqrt(randf())
	var around := randf() * TAU
	direction = (direction + side * tan(spread) * cos(around) + up * tan(spread) * sin(around)).normalized()
	var exclude: Array[RID] = [get_rid()]
	Ballistics.fire(self, from, direction, {"speed": 380.0, "drag": 0.0, "damage": damage, "force": 2.0,
		"mask": mask, "exclude": exclude, "source": self, "color": color, "sound": false})
	_muzzle_flash()


func _muzzle_flash() -> void:
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.75, 0.35)
	light.light_energy = 3.0
	light.omni_range = 4.0
	get_parent().add_child(light)
	light.global_position = _muzzle.global_position
	get_tree().create_timer(0.05).timeout.connect(light.queue_free)


# --- Officer (teammate) ---

func _officer_update(delta: float) -> Vector3:
	_think -= delta
	if _think <= 0.0:
		_think = 0.15
		_target = _pick_suspect()
	if _target and not (_target as SwatNpc).is_threat():
		_target = null
	if _target and _seen_time <= 0.0:
		shout(OFFICER_CONTACT, 0.8, 1.6)
	if _target:
		_seen_time += delta
		_face(_target.global_position)
		_aim_arms_at(_aim_point(_target), delta)
		if _seen_time > 0.45 and _shot_cooldown <= 0.0 and _burst_pause <= 0.0 and _clear_shot(_target):
			if _burst_left <= 0:
				_burst_left = 2
			_burst_left -= 1
			_shot_cooldown = 0.12
			if _burst_left <= 0:
				_burst_pause = 0.45
			_fire_bullet(_target, 1.2, 34.0, 1 | 16, Color(0.4, 0.75, 1.0))
			Sfx.play_at_position(self, _muzzle.global_position, Sfx.gunshot("rifle"), -20.0, 0.06)
			mode.call("make_noise", _muzzle.global_position, 6.0)
		return Vector3.ZERO
	_seen_time = 0.0
	# Follow your trail through the house, a few steps behind.
	var spot: Vector3 = mode.call("trail_point", officer_index)
	var distance := global_position.distance_to(spot)
	if distance < 0.6:
		var player: XRPlayer = mode.get("player")
		_face(player.global_position - player.camera.global_basis.z * 4.0)
		_aim_arms_at(_eye() - global_basis.z * 3.0 + Vector3(0, -0.6, 0), delta)
		return Vector3.ZERO
	var to := spot - global_position
	to.y = 0.0
	_face(global_position + to)
	_aim_arms_at(_eye() - global_basis.z * 3.0 + Vector3(0, -0.6, 0), delta)
	return to.normalized() * clampf(distance * 1.8, 1.0, 4.8)


func _pick_suspect() -> Node3D:
	var best: Node3D = null
	var best_distance := INF
	for node in get_tree().get_nodes_in_group("swat_npc"):
		var npc := node as SwatNpc
		if not npc.is_threat():
			continue
		# Only those who are a danger: alerted, or holding a hostage.
		if not npc.alerted and npc._hostage_timer < 0.0:
			continue
		var distance := global_position.distance_to(npc.global_position)
		if distance < best_distance and can_see(npc, 18.0, false):
			best_distance = distance
			best = npc
	return best


## True if nothing (a wall or a civilian) is between the gun and the target.
func _clear_shot(who: Node3D) -> bool:
	var query := PhysicsRayQueryParameters3D.create(_muzzle.global_position, _aim_point(who), 1 | 16, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and hit.collider == who


# --- Moving ---

func _move_to(goal: Vector3, speed: float) -> Vector3:
	_repath -= get_physics_process_delta_time()
	if goal.distance_to(_path_goal) > 0.7 or _repath <= 0.0:
		_repath = 0.5
		_path_goal = goal
		_path = []
		for point: Vector3 in mode.call("path", global_position, goal):
			_path.append(point)
	while _path.size() > 1 and _flat_distance(global_position, _path[0]) < 0.35:
		_path.pop_front()
	if _path.is_empty():
		return Vector3.ZERO
	var to := _path[0] - global_position
	to.y = 0.0
	if to.length() < 0.3:
		return Vector3.ZERO
	_face(global_position + to)
	return to.normalized() * speed


func _face(point: Vector3) -> void:
	var to := point - global_position
	to.y = 0.0
	if to.length_squared() < 0.0001:
		return
	var yaw := atan2(-to.x, -to.z)
	rotation.y = lerp_angle(rotation.y, yaw, 1.0 - exp(-10.0 * get_physics_process_delta_time()))
	_look_yaw = rotation.y


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# --- Looks ---

var _arm_pitch := 0.0
var _arms_up := false


func _aim_arms_at(point: Vector3, delta: float) -> void:
	var shoulder := global_position + Vector3(0, 1.45, 0)
	var to := point - shoulder
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	_arm_pitch = lerpf(_arm_pitch, pitch, 1.0 - exp(-10.0 * delta))


func _animate(delta: float) -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	_walk_phase += delta * speed * 3.2
	var step := sin(_walk_phase) * clampf(speed / 3.0, 0.0, 1.0) * 0.6
	var crouch := _crouch
	if kind == Kind.SUSPECT and is_surrendered:
		crouch = _crouch
	_model.position.y = -crouch * CROUCH
	_head_shape.position.y = HEAD_HEIGHT - crouch * CROUCH
	_body_shape.position.y = 0.73 - crouch * CROUCH * 0.5
	for i in 2:
		_legs[i].rotation.x = (step if i == 0 else -step) + crouch * 1.3
	var hands_up := (kind == Kind.CIVILIAN and cowering) or is_surrendered
	var armed := weapon != "" and not is_surrendered
	var gun := weapon in ["glock", "uzi", "rifle"]
	for i in 2:
		var arm := _arms[i]
		var side := -1.0 if i == 0 else 1.0
		var pitch := 0.0
		var roll := 0.0
		if hands_up:
			pitch = PI * 0.92
			roll = side * 0.25
		elif gun and armed and (alerted or kind == Kind.OFFICER or _hostage_timer >= 0.0):
			pitch = PI * 0.5 + _arm_pitch
			roll = -side * 0.22 if i == 0 else 0.0
		elif armed and (weapon == "knife" or weapon == "bat") and i == 1:
			pitch = 0.5 + _swing * 2.2 if alerted else 0.3
			if _swing > 0.0:
				pitch = lerpf(0.4, PI * 0.85, _swing)
		else:
			pitch = (step if i == 1 else -step) * 0.8
		arm.rotation = Vector3(pitch, 0, roll)
	_model.rotation.x = -_flinch * 0.25


func _build_model() -> void:
	_model = Node3D.new()
	add_child(_model)
	var skin_tones := [Color(0.92, 0.74, 0.6), Color(0.78, 0.56, 0.42), Color(0.55, 0.38, 0.27), Color(0.35, 0.24, 0.17)]
	var skin := _material(skin_tones[randi() % skin_tones.size()])
	var shirt: StandardMaterial3D
	var pants: StandardMaterial3D
	var head_color := skin
	match kind:
		Kind.CIVILIAN:
			shirt = _material(Color.from_hsv(randf(), randf_range(0.3, 0.7), randf_range(0.55, 0.95)))
			pants = _material(Color.from_hsv(randf_range(0.55, 0.65), randf_range(0.2, 0.5), randf_range(0.25, 0.5)))
		Kind.SUSPECT:
			shirt = _material(Color(0.12, 0.12, 0.13))
			pants = _material(Color(0.18, 0.18, 0.2))
			# Balaclava.
			head_color = _material(Color(0.06, 0.06, 0.06))
		_:
			shirt = _material(Color(0.1, 0.13, 0.22))
			pants = _material(Color(0.1, 0.13, 0.22))
	var dark := _material(Color(0.04, 0.04, 0.04))
	_box(_model, Vector3(0.32, 0.16, 0.2), Vector3(0, 0.96, 0), pants)
	_box(_model, Vector3(0.38, 0.5, 0.24), Vector3(0, 1.3, 0), shirt)
	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.12
	head_mesh.height = 0.25
	head.mesh = head_mesh
	head.material_override = head_color
	head.position = Vector3(0, HEAD_HEIGHT, 0)
	_model.add_child(head)
	# Face (looks along -Z like the body) and a speech bubble above the head.
	_face_ui = Face.new()
	head.add_child(_face_ui)
	_face_ui.setup(0.12, Color(0.1, 0.07, 0.05) if kind != Kind.SUSPECT else Color(0.02, 0.02, 0.02))
	_bubble = SpeechBubble.new()
	_bubble.follow = head
	_bubble.face = _face_ui
	add_child(_bubble)
	if kind == Kind.SUSPECT:
		_box(_model, Vector3(0.16, 0.04, 0.03), Vector3(0, HEAD_HEIGHT + 0.02, -0.105), skin)
	else:
		_box(_model, Vector3(0.15, 0.03, 0.03), Vector3(0, HEAD_HEIGHT + 0.02, -0.105), dark)
	if kind == Kind.OFFICER:
		# Helmet, vest and a SWAT patch on the back.
		_box(_model, Vector3(0.27, 0.1, 0.28), Vector3(0, HEAD_HEIGHT + 0.09, 0), dark)
		_box(_model, Vector3(0.42, 0.4, 0.28), Vector3(0, 1.32, 0), _material(Color(0.16, 0.18, 0.15)))
		var patch := Label3D.new()
		patch.text = "SWAT"
		patch.pixel_size = 0.0025
		patch.font_size = 48
		patch.position = Vector3(0, 1.38, 0.145)
		patch.modulate = Color(0.9, 0.9, 0.9)
		_model.add_child(patch)
	elif kind == Kind.CIVILIAN and randf() < 0.6:
		_box(_model, Vector3(0.25, 0.06, 0.25), Vector3(0, HEAD_HEIGHT + 0.1, 0.02), _material(Color.from_hsv(randf(), 0.4, 0.3)))
	for side in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.position = Vector3(0.1 * side, 0.9, 0)
		_model.add_child(leg)
		_capsule(leg, 0.075, 0.88, Vector3(0, -0.44, 0), pants)
		_legs.append(leg)
	for side in [-1.0, 1.0]:
		var arm := Node3D.new()
		arm.position = Vector3(0.24 * side, 1.5, 0)
		_model.add_child(arm)
		_capsule(arm, 0.055, ARM_LENGTH, Vector3(0, -ARM_LENGTH * 0.5, 0), shirt)
		_box(arm, Vector3(0.07, 0.08, 0.07), Vector3(0, -ARM_LENGTH, 0), skin if kind != Kind.OFFICER else dark)
		_arms.append(arm)
	_build_weapon(_arms[1], dark)


## The weapon sits in the right hand and points along the arm.
func _build_weapon(arm: Node3D, dark: StandardMaterial3D) -> void:
	if weapon == "":
		return
	_weapon_mesh = Node3D.new()
	_weapon_mesh.position = Vector3(0, -ARM_LENGTH, 0)
	arm.add_child(_weapon_mesh)
	var metal := _material(Color(0.25, 0.26, 0.28))
	var length := 0.0
	match weapon:
		"glock":
			_box(_weapon_mesh, Vector3(0.03, 0.17, 0.05), Vector3(0, -0.07, -0.02), dark)
			_box(_weapon_mesh, Vector3(0.025, 0.04, 0.1), Vector3(0, -0.01, 0.03), dark)
			length = 0.17
		"uzi":
			_box(_weapon_mesh, Vector3(0.04, 0.26, 0.07), Vector3(0, -0.1, -0.02), dark)
			_box(_weapon_mesh, Vector3(0.025, 0.04, 0.16), Vector3(0, -0.04, 0.06), metal)
			length = 0.26
		"rifle":
			_box(_weapon_mesh, Vector3(0.045, 0.62, 0.07), Vector3(0, -0.2, -0.02), dark)
			_box(_weapon_mesh, Vector3(0.03, 0.12, 0.03), Vector3(0, -0.55, -0.02), metal)
			length = 0.62
			# Weapon light, so you can see your teammates sweep rooms.
			_light = SpotLight3D.new()
			_light.spot_range = 14.0
			_light.spot_angle = 24.0
			_light.light_energy = 3.0
			_light.light_color = Color(1.0, 0.96, 0.88)
			_light.shadow_enabled = false
			_light.position = Vector3(0, -0.5, -0.05)
			# Shine along the barrel (the arm's -Y).
			_light.rotation.x = -PI * 0.5
			_weapon_mesh.add_child(_light)
		"knife":
			_box(_weapon_mesh, Vector3(0.02, 0.1, 0.025), Vector3(0, 0.0, 0), dark)
			_box(_weapon_mesh, Vector3(0.006, 0.18, 0.03), Vector3(0, -0.13, 0), _material(Color(0.75, 0.77, 0.8)))
		"bat":
			_box(_weapon_mesh, Vector3(0.05, 0.75, 0.05), Vector3(0, -0.33, 0), _material(Color(0.6, 0.45, 0.28)))
	_muzzle = Node3D.new()
	_muzzle.position = Vector3(0, -length - 0.04, -0.02)
	_weapon_mesh.add_child(_muzzle)
	if _muzzle.position.y == -0.04:
		_muzzle.position = Vector3(0, -0.1, 0)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	return material


func _box(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = pos
	parent.add_child(instance)


func _capsule(parent: Node3D, radius: float, height: float, pos: Vector3, material: Material) -> void:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = pos
	parent.add_child(instance)
