class_name Ragdoll
extends Node3D
## A crash-test-dummy ragdoll built from physics bodies and joints.
##
## Alive (the default for the sandbox dummies): "muscles" keep every body part upright and hold
## the hips at standing height. Knock it down and it pushes itself back up after a moment.
## Grab it and it struggles weakly, so you can drag it around.
##
## It only dies two ways:
##   - a bullet to the head (instant),
##   - blood loss. Every bullet (or blade) wound bleeds. How fast depends on where it hit
##     (chest worst, a hit near the heart much worse, limbs least) and on the gun's damage,
##     so bigger calibers bleed faster. Losing blood makes it weaker, then too weak to stand,
##     then it dies. Bumps, grabs and blunt hits only knock it over.
##
## Corpses from the game modes use start_limp and are dead from the start.
## Call reset() to bring it back to life at its starting spot.

@export var body_color := Color(0.95, 0.55, 0.15)
## Start limp (dead) instead of standing.
@export var start_limp := false
## Reset by the reset button / F5. Off for enemy corpses.
@export var in_reset_group := true
## Name shown above the head. Empty = picked from the body colour: pink ragdolls get girl
## names, red ones are all "Liam De gargantuan" (bigger and tougher), the rest a random name.
@export var display_name := ""
## Body size (1 = normal). Red ragdolls are bigger.
@export var size_scale := 1.0
## Damage is divided by this. Red ragdolls are tougher.
@export var toughness := 1.0
## Hide the name tag (corpses in game modes).
@export var show_name := true

const GIRL_NAMES := ["Emma", "Olivia", "Ava", "Sophia", "Mia", "Isabella", "Lily", "Ella", "Chloe", "Zoe",
		"Nora", "Hannah", "Maja", "Alice", "Elsa", "Freya", "Luna", "Ida", "Wilma", "Ebba", "Saga", "Stella"]
const OTHER_NAMES := ["Noah", "Oliver", "Lucas", "Elias", "Hugo", "Leo", "Oscar", "William", "Axel", "Theo",
		"Jack", "Ben", "Max", "Sam", "Alex", "Robin", "Charlie", "Kim", "Finn", "Otto", "Gus", "Milo", "Dave", "Steve"]
const BIG_NAME := "Liam De gargantuan"
## Small blue ragdolls (set by the walker manager). Other minis rush to help them.
const MINI_NAME := "Joel the mini"
const PAIN_LINES := ["Ow!", "OUCH!", "AAH!", "That hurts!", "Why?!", "Stop it!", "Hey!", "Owww...", "My arm!", "Not cool!"]
const BIG_PAIN_LINES := ["YOU DARE?!", "That tickles.", "I AM LIAM DE GARGANTUAN!", "Puny human.", "Is that all?"]

## Something hurt it (damage after toughness). Used by the walkers to react.
signal hurt(doll: Ragdoll, damage: float)
## It just died.
signal died(doll: Ragdoll)
## An arm or forearm was hit (by a shot, a blade, a blow or a punch). Walkers count these to knock a weapon out of a hand.
signal arm_hit(doll: Ragdoll, damage: float)

var _face: Face
var _bubble: SpeechBubble
var _pain := 0.0
var _scared := 0.0
var _happy := 0.0
var _talk_cooldown := 0.0
var _turn_target := Vector3.ZERO
var _has_turn := false

## Elbow and knee bend limits in degrees (the ragdoll faces +Z).
## Elbows bend the forearm forward, knees bend the shin backward.
const ELBOW_LIMITS := Vector2(0.0, 145.0)
const KNEE_LIMITS := Vector2(-140.0, 0.0)

## Hip height above the floor when standing.
const STAND_HEIGHT := 1.0
const MAX_BLOOD := 100.0
## Below this much blood it's too weak to stand.
const COLLAPSE_BLOOD := 30.0
const GET_UP_TIME := 2.2
const MAX_WOUNDS := 10
const MAX_SPLATS := 140

## Bleeding per point of weapon damage, per second, for each body region.
const BLEED := {"head": 0.0, "chest": 0.075, "pelvis": 0.05, "thigh": 0.045, "shin": 0.018,
		"arm": 0.022, "forearm": 0.016}
## Blood lost right away per point of damage (the shock of the hit).
const SHOCK := {"head": 0.0, "chest": 0.22, "pelvis": 0.16, "thigh": 0.12, "shin": 0.06,
		"arm": 0.07, "forearm": 0.05}

var parts: Array[Grabbable] = []
var alive := true
## Walking (used by the wandering ragdolls, see ragdoll_walkers.gd).
var walking := false
var walk_target := Vector3.ZERO
@export var walk_speed := 1.0
var blood := MAX_BLOOD

var _limp := false
var _material: StandardMaterial3D
var _eye_material: StandardMaterial3D
var _physics_material: PhysicsMaterial
var _pelvis: RagdollPart
var _chest: RagdollPart
var _head: RagdollPart
var _tag: Label3D
var _wounds: Array = []
var _jets: Array = []
var _cut_arteries := {}
var _stun := 0.0
var _down_time := 0.0
var _get_up := -1.0
var _get_up_from := 0.0
var _rest_after_fail := 0.0
var _leg_damage := 0.0
## Blunt hits to the head add up; too much and it dies.
var _head_trauma := 0.0
var _facing_yaw := 0.0
var _gait_phase := 0.0
var _gait_amount := 0.0
var _walk_direction := Vector3.ZERO
## Right arm aiming (see aim_arm): the hand points along the line from the shoulder to _arm_target.
var _arm_active := false
var _arm_target := Vector3.ZERO
var _arm_yaw := 0.0
## Whatever last hurt it (a gun, blade, player or another ragdoll). Minis use it to pick who to help against.
var last_attacker: Node3D = null

static var _blood_material: StandardMaterial3D
static var _wound_material: StandardMaterial3D
static var _drop_mesh: SphereMesh
static var _wound_mesh: SphereMesh
static var _splat_mesh: CylinderMesh
static var _splats: Array = []


func _ready() -> void:
	if in_reset_group:
		add_to_group("ragdoll")
	_material = StandardMaterial3D.new()
	_material.albedo_color = body_color
	_material.roughness = 0.7
	_eye_material = StandardMaterial3D.new()
	_eye_material.albedo_color = Color(0.05, 0.05, 0.05)
	_physics_material = PhysicsMaterial.new()
	_physics_material.friction = 0.9
	_physics_material.bounce = 0.05
	_make_blood_resources()
	_pick_identity()
	_build()


## Name (and size) from the body colour, unless set already.
func _pick_identity() -> void:
	var hue := body_color.h
	var saturated := body_color.s > 0.3
	var pink := saturated and hue > 0.78 and hue < 0.97
	# (Game mode corpses start limp and keep their normal size.)
	var red := saturated and (hue < 0.04 or hue >= 0.97) and body_color.s > 0.45 and not start_limp
	if red:
		if display_name.is_empty():
			display_name = BIG_NAME
		if is_equal_approx(size_scale, 1.0):
			size_scale = 1.3
		if is_equal_approx(toughness, 1.0):
			toughness = 2.5
	if display_name.is_empty():
		display_name = GIRL_NAMES.pick_random() if pink else OTHER_NAMES.pick_random()


func _process(delta: float) -> void:
	if _tag and is_instance_valid(_head):
		_tag.global_position = _head.global_position + Vector3(0, 0.3 * size_scale, 0)
	_pain = maxf(_pain - delta, 0.0)
	_scared = maxf(_scared - delta, 0.0)
	_happy = maxf(_happy - delta, 0.0)
	_talk_cooldown = maxf(_talk_cooldown - delta, 0.0)
	if _face == null or not is_instance_valid(_face):
		return
	var look := "neutral"
	if not alive:
		look = "dead"
	elif _pain > 0.0:
		look = "pain"
	elif _stun > 0.3:
		look = "dizzy"
	elif _scared > 0.0:
		look = "scared"
	elif blood < MAX_BLOOD * 0.6:
		look = "hurt"
	elif _happy > 0.0:
		look = "happy"
	_face.set_expression(look)


## Shows a speech bubble above the head (the mouth moves while it's up).
func say(line: String, seconds := 2.6) -> void:
	if _bubble and is_instance_valid(_bubble) and alive:
		_bubble.say(line, seconds)


func is_talking() -> bool:
	return _bubble != null and is_instance_valid(_bubble) and _bubble.is_talking()


## Looks scared for a while.
func scare(seconds: float) -> void:
	_scared = maxf(_scared, seconds)


## Smiles for a while.
func cheer(seconds: float) -> void:
	_happy = maxf(_happy, seconds)


## Turns to face a point while standing still (talking to someone).
func turn_to(point: Vector3) -> void:
	_turn_target = point
	_has_turn = true


## Stand the ragdoll back up at its starting spot, alive and unhurt.
func reset() -> void:
	for part in parts:
		if is_instance_valid(part) and part.held_by and is_instance_valid(part.held_by):
			part.held_by.force_release()
	parts.clear()
	_wounds.clear()
	_jets.clear()
	_cut_arteries.clear()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_build()


## Dead: all muscles off for good (until reset).
func go_limp() -> void:
	if _limp:
		return
	_limp = true
	var was_alive := alive
	alive = false
	if _bubble and is_instance_valid(_bubble):
		_bubble.visible = false
	if was_alive:
		died.emit(self)
	_get_up = -1.0
	for part in parts:
		if not part.is_held():
			part.freeze = false
			part.sleeping = false
	_material.albedo_color = body_color.lerp(Color(0.55, 0.55, 0.55), 0.35)
	if _tag and is_instance_valid(_tag):
		_tag.modulate = Color(0.55, 0.55, 0.55)
		_tag.text = display_name + "  (dead)"


func is_dead() -> bool:
	return not alive


func is_mini() -> bool:
	return display_name == MINI_NAME


## Which way it faces (radians around Y). Used to hold a weapon in front of it.
func get_facing_yaw() -> float:
	return _facing_yaw


## A punch from another ragdoll or fighter, landing on the chest.
func take_blow(damage: float, source: Node3D) -> void:
	if not is_instance_valid(_chest) or not is_instance_valid(source):
		return
	var at := _chest.global_position
	_chest.take_damage(damage, at, (at - source.global_position).normalized(), 3.0, source)


## Points the right arm (hand, weapon side) at a spot, from the shoulder. `yaw_offset` swings the
## line around the body (radians): a positive value winds up to one side, a sweep moves it across.
func aim_arm(target: Vector3, yaw_offset := 0.0) -> void:
	_arm_target = target
	_arm_yaw = yaw_offset
	_arm_active = true


func stop_aiming() -> void:
	_arm_active = false


## Where a weapon in the right hand sits: its -Z points down the arm, out of the fist.
func get_hand_transform() -> Transform3D:
	var forearm := get_node_or_null("ForearmR") as RigidBody3D
	if forearm == null:
		return global_transform
	var hand_basis := forearm.global_basis
	return Transform3D(hand_basis * Basis(Vector3.RIGHT, -PI * 0.5), forearm.global_position + hand_basis * Vector3(0, -0.2 * size_scale, 0))


## Turns the upper arm and forearm so the arm lies straight along the aim line.
func _drive_arm() -> void:
	var upper := get_node_or_null("UpperArmR") as RigidBody3D
	var forearm := get_node_or_null("ForearmR") as RigidBody3D
	if upper == null or forearm == null:
		return
	var direction := (_arm_target - upper.global_position).rotated(Vector3.UP, _arm_yaw)
	if direction.length_squared() < 0.0001:
		return
	direction = direction.normalized()
	var up := Vector3.UP if absf(direction.y) < 0.95 else Vector3.FORWARD
	# The limbs hang along -Y, so turn the aim line's basis to put -Y along the arm.
	var wanted := Basis.looking_at(direction, up) * Basis(Vector3.RIGHT, PI * 0.5)
	_turn_part(upper, wanted, 0.6)
	_turn_part(forearm, wanted, 0.6)


func _turn_part(part: RigidBody3D, wanted: Basis, gain: float) -> void:
	var current := part.global_basis.get_rotation_quaternion()
	var difference := wanted.get_rotation_quaternion() * current.inverse()
	if difference.w < 0.0:
		difference = -difference
	var angle := difference.get_angle()
	var turn := Vector3.ZERO
	if angle > 0.0005:
		turn = difference.get_axis().normalized() * angle
	part.angular_velocity = part.angular_velocity.lerp((turn * 14.0).limit_length(20.0), clampf(gain, 0.0, 1.0))


# --- Hits ---

## Called by a RagdollPart when something hits it.
func on_part_hit(part: RagdollPart, damage: float, at: Vector3, direction: Vector3, force: float, source: Node3D) -> void:
	var kind := _hit_kind(source, damage)
	if damage > 0.0 and source != null:
		last_attacker = source
	damage /= maxf(toughness, 0.1)
	if kind != "push" and (part.region == "arm" or part.region == "forearm"):
		arm_hit.emit(self, damage)
	if alive and kind != "push":
		_pain = maxf(_pain, 1.0 + damage * 0.03)
		if _talk_cooldown <= 0.0 and randf() < 0.7:
			_talk_cooldown = 1.5
			say((BIG_PAIN_LINES if display_name == BIG_NAME else PAIN_LINES).pick_random(), 1.6)
		hurt.emit(self, damage)
	if kind == "bullet" or kind == "blade":
		_spray(at, direction, damage)
		if part.region == "head" and kind == "bullet" and alive:
			# Headshot: drops on the spot.
			blood = minf(blood, MAX_BLOOD * 0.6)
			_add_wound(part, at, direction, 2.5)
			_die()
			return
		var artery := _artery_at(part, at)
		if not artery.is_empty():
			_cut_artery(part, artery)
			# A bullet through an artery: a mist of blood.
			if kind == "bullet":
				Blood.mist(part, at, direction, 1.0)
		var bleed: float = float(BLEED.get(part.region, 0.03)) * damage
		var shock: float = float(SHOCK.get(part.region, 0.1)) * damage
		if part.region == "chest" and _near_heart(part, at):
			bleed *= 4.0
			shock *= 2.0
		if kind == "blade":
			bleed *= 0.6
			shock *= 0.5
		blood -= shock
		_add_wound(part, at, direction, bleed)
		if part.region == "thigh" or part.region == "shin":
			_leg_damage = minf(_leg_damage + damage * 0.006, 0.6)
	elif kind == "blunt":
		if part.region == "head":
			_head_trauma += damage
			if _head_trauma >= 90.0 and alive:
				_add_wound(part, at, direction, 0.6)
				_die()
				return
		else:
			# Bruising and internal bleeding: no hole, but it adds up over a beating.
			blood -= damage * 0.12
			_wounds.append({"part": part, "drip": null, "rate": damage * 0.012, "splat": 99.0, "outward": Vector3.ZERO})
	elif kind == "blast":
		# Shrapnel: several small wounds on the chest.
		blood -= damage * 0.25
		_add_wound(_chest, _chest.global_position + Vector3(randf_range(-0.1, 0.1), randf_range(-0.1, 0.1), 0.0),
				direction, damage * 0.04)
	# Every hit staggers it; hard hits knock it down for a while.
	_stun = maxf(_stun, clampf((force - 6.0) * 0.08 + damage * 0.006, 0.12, 3.0))
	if blood <= 0.0:
		_die()


## Is `at` on an artery close to the skin? Returns {index, pos, out, bleed, size} or {}.
## Positions are on the body part (the ragdoll faces +Z; "L" parts are on the +X side).
func _artery_at(part: RagdollPart, at: Vector3) -> Dictionary:
	var side := 1.0 if String(part.name).ends_with("L") else -1.0
	var list: Array = []
	match part.region:
		"chest", "head":
			# Carotid arteries, either side of the neck.
			var y := 0.19 if part.region == "chest" else -0.09
			for s: float in [1.0, -1.0]:
				list.append([Vector3(s * 0.055, y, 0.07), Vector3(s * 0.5, 0.2, 1.0), 0.05, 7.0, 1.0])
		"thigh":
			# Femoral artery: inner front of the upper thigh.
			list.append([Vector3(-side * 0.035, 0.12, 0.05), Vector3(-side * 0.4, 0.0, 1.0), 0.05, 4.5, 0.9])
		"arm":
			# Brachial artery: inside of the upper arm.
			list.append([Vector3(-side * 0.04, -0.02, 0.025), Vector3(-side * 0.7, 0.0, 0.7), 0.045, 2.2, 0.6])
		"forearm":
			# Radial / ulnar arteries at the wrist.
			list.append([Vector3(0.0, -0.13, 0.035), Vector3(0.0, 0.0, 1.0), 0.04, 1.2, 0.4])
	var local := (part.global_transform.affine_inverse() * at) / size_scale
	for i in list.size():
		var entry: Array = list[i]
		if local.distance_to(entry[0]) < float(entry[2]):
			return {"index": i, "pos": entry[0], "out": (entry[1] as Vector3).normalized(), "bleed": entry[3], "size": entry[4]}
	return {}


## An open artery: a pulsing jet, and heavy bleeding that doesn't clot.
func _cut_artery(part: RagdollPart, artery: Dictionary) -> void:
	var key := "%s %d" % [part.name, artery.index]
	if _cut_arteries.has(key):
		return
	_cut_arteries[key] = true
	var jet := ArterialJet.new()
	jet.size = artery.size
	part.add_child(jet)
	var out: Vector3 = artery.out
	jet.transform = Transform3D(Basis.looking_at(out, Vector3.UP if absf(out.y) < 0.9 else Vector3.FORWARD), (artery.pos as Vector3) * size_scale)
	_jets.append(jet)
	_wounds.append({"part": part, "drip": null, "rate": float(artery.bleed), "base": float(artery.bleed), "splat": 99.0,
			"outward": Vector3.ZERO, "arterial": true})


func _hit_kind(source: Node3D, damage: float) -> String:
	if damage <= 0.0:
		return "push"
	if source == null or source is Gun or source is Combatant:
		return "bullet"
	# Fists (another ragdoll's punch, or yours) bruise like a blunt hit.
	if source is Ragdoll or source is VRHand:
		return "blunt"
	if source is MeleeWeapon:
		return "blade" if (source as MeleeWeapon).blade else "blunt"
	return "blast"


func _near_heart(part: RagdollPart, at: Vector3) -> bool:
	# The heart is a little left of centre and high in the chest (the ragdoll faces +Z, left is +X).
	var local := part.global_transform.affine_inverse() * at
	return Vector2(local.x - 0.05, local.y - 0.06).length() < 0.08


func _die() -> void:
	if alive:
		go_limp()


# --- Muscles ---

func _physics_process(delta: float) -> void:
	if parts.is_empty():
		return
	if parts[0].global_position.y < -20.0:
		reset()
		return
	_update_bleeding(delta)
	if not alive or not is_instance_valid(_pelvis):
		return
	_stun = maxf(_stun - delta, 0.0)
	_rest_after_fail = maxf(_rest_after_fail - delta, 0.0)

	var held := false
	for part in parts:
		if part.is_held():
			held = true
	# Weaker with blood loss; no strength at all while stunned.
	var strength := clampf((blood - COLLAPSE_BLOOD * 0.5) / (MAX_BLOOD - COLLAPSE_BLOOD * 0.5), 0.0, 1.0)
	strength = pow(strength, 0.6)
	if _stun > 0.0:
		strength *= 0.06
	if held:
		strength *= 0.3

	var floor_y := _floor_below(_pelvis.global_position)
	var hip_height := _pelvis.global_position.y - floor_y
	var stand := STAND_HEIGHT * size_scale
	var can_stand := blood > COLLAPSE_BLOOD and not held and _stun <= 0.0

	# Down on the ground: after a moment, try to get up.
	if hip_height < stand *0.7 and _get_up < 0.0:
		_down_time += delta
		if can_stand and _down_time > 1.0 and _rest_after_fail <= 0.0:
			_get_up = 0.0
			_get_up_from = hip_height
	else:
		_down_time = 0.0

	var support := 0.0
	var target_height := stand *(1.0 - _leg_damage * 0.25)
	if _get_up >= 0.0:
		_get_up += delta
		var t := clampf(_get_up / GET_UP_TIME, 0.0, 1.0)
		target_height = lerpf(_get_up_from, target_height, t * t * (3.0 - 2.0 * t))
		support = strength * lerpf(0.5, 1.0, t)
		if not can_stand:
			_get_up = -1.0
		elif t >= 1.0:
			_get_up = -1.0
			if hip_height < stand *0.7:
				# Too weak or stuck: lie there for a bit, then try again.
				_rest_after_fail = 2.0
	elif hip_height > stand *0.55 and can_stand:
		support = strength

	var upright := strength if (_get_up >= 0.0 or hip_height > stand *0.55) else strength * 0.25
	var striding := _update_walk(support, delta)
	_drive_parts(upright, delta)
	if _arm_active:
		_drive_arm()
	if support > 0.0:
		_hold_height(_pelvis, floor_y + target_height, support)
		_hold_height(_chest, floor_y + target_height + 0.32 * size_scale, support * 0.6)
		_place_feet(support)
		for part: RigidBody3D in [_pelvis, _chest]:
			var v := part.linear_velocity
			if striding:
				# Walk: carry the body towards the target.
				var wanted := _walk_direction * walk_speed * strength
				part.linear_velocity = Vector3(lerpf(v.x, wanted.x, 0.2 * support), v.y, lerpf(v.z, wanted.z, 0.2 * support))
			else:
				# Stand still: soak up sideways drift.
				part.linear_velocity = Vector3(v.x * (1.0 - 0.15 * support), v.y, v.z * (1.0 - 0.15 * support))


# --- Walking ---

## Walk towards a point on the ground. The ragdoll stops when it gets there (see has_arrived()).
func walk_to(point: Vector3) -> void:
	walk_target = point
	walking = true
	_has_turn = false


func stop_walking() -> void:
	walking = false
	_walk_direction = Vector3.ZERO


func has_arrived() -> bool:
	return not walking


## Hip position (for the walker manager).
func get_hip_position() -> Vector3:
	return _pelvis.global_position if is_instance_valid(_pelvis) else global_position


## Turns towards the walk target and moves the legs and arms in a stride. Returns true while striding.
func _update_walk(support: float, delta: float) -> bool:
	var forward := _pelvis.global_basis.z
	forward.y = 0.0
	if forward.length_squared() > 0.0001:
		_facing_yaw = atan2(forward.x, forward.z)
	_gait_amount = move_toward(_gait_amount, 0.0, delta * 2.0)
	if not walking or support < 0.3 or _get_up >= 0.0:
		_walk_direction = Vector3.ZERO
		# Standing: turn towards whoever it's talking to.
		if _has_turn and support >= 0.3 and _get_up < 0.0:
			var to_point := _turn_target - _pelvis.global_position
			to_point.y = 0.0
			if to_point.length() > 0.2:
				_facing_yaw = rotate_toward(_facing_yaw, atan2(to_point.x, to_point.z), delta * 2.5)
		return false
	var to_target := walk_target - _pelvis.global_position
	to_target.y = 0.0
	if to_target.length() < 0.7:
		stop_walking()
		return false
	_walk_direction = to_target.normalized()
	var wanted_yaw := atan2(_walk_direction.x, _walk_direction.z)
	_facing_yaw = rotate_toward(_facing_yaw, wanted_yaw, delta * 2.5)
	# Only stride once roughly facing the way it's going.
	var facing_error := absf(angle_difference(_facing_yaw, wanted_yaw))
	_gait_amount = move_toward(_gait_amount, 1.0 if facing_error < 0.9 else 0.3, delta * 4.0)
	var before := sin(_gait_phase)
	_gait_phase += delta * walk_speed * 5.2
	# A footstep each time a leg passes through the middle of its swing.
	if signf(sin(_gait_phase)) != signf(before):
		Sfx.play_at_position(self, _pelvis.global_position - Vector3(0, 0.95, 0), Sfx.footstep(), -10.0, 0.12, "Footsteps")
	if facing_error > 0.9:
		_walk_direction *= 0.2
	return true


## The pose a body part should have while walking (relative to the facing direction).
func _gait_pose(part: RagdollPart) -> Quaternion:
	if _gait_amount <= 0.01:
		return Quaternion.IDENTITY
	var side := 1.0 if String(part.name).ends_with("L") else -1.0
	var swing := sin(_gait_phase + (PI if side < 0.0 else 0.0)) * _gait_amount
	match part.region:
		"thigh":
			return Quaternion(Vector3.RIGHT, deg_to_rad(-26.0) * swing)
		"shin":
			var knee := maxf(0.0, cos(_gait_phase + (PI if side < 0.0 else 0.0))) * _gait_amount
			return Quaternion(Vector3.RIGHT, deg_to_rad(-26.0) * swing + deg_to_rad(32.0) * knee)
		"arm":
			return Quaternion(Vector3.RIGHT, deg_to_rad(20.0) * swing)
		"forearm":
			return Quaternion(Vector3.RIGHT, deg_to_rad(20.0) * swing - deg_to_rad(15.0) * _gait_amount)
		"chest":
			return Quaternion(Vector3.RIGHT, deg_to_rad(-5.0) * _gait_amount)
	return Quaternion.IDENTITY


## Turns every free body part towards standing upright (or its walking pose), facing _facing_yaw.
func _drive_parts(strength: float, _delta: float) -> void:
	if strength <= 0.001:
		return
	var facing := Quaternion(Vector3.UP, _facing_yaw)
	for part in parts:
		if part.is_held() or part.freeze:
			continue
		# The aiming arm is driven by _drive_arm instead.
		if _arm_active and (part.name == "UpperArmR" or part.name == "ForearmR"):
			continue
		var target := facing * _gait_pose(part as RagdollPart)
		var current := part.global_basis.get_rotation_quaternion()
		var difference := target * current.inverse()
		if difference.w < 0.0:
			difference = -difference
		var angle := difference.get_angle()
		var turn := Vector3.ZERO
		if angle > 0.0005:
			turn = difference.get_axis().normalized() * angle
		var wanted := (turn * 10.0).limit_length(12.0)
		var gain := 0.3
		var region := (part as RagdollPart).region
		if region == "thigh" or region == "shin":
			gain = 0.55
		elif region == "head" or region == "chest":
			gain = 0.42
		part.angular_velocity = part.angular_velocity.lerp(wanted, clampf(gain * strength, 0.0, 1.0))


## Keeps the feet under the hips (standing), or stepping ahead and behind (walking).
func _place_feet(strength: float) -> void:
	var forward := Vector3(sin(_facing_yaw), 0.0, cos(_facing_yaw))
	var right := Vector3(forward.z, 0.0, -forward.x)
	for side: float in [1.0, -1.0]:
		var shin := get_node_or_null("Shin" + ("L" if side > 0.0 else "R")) as RigidBody3D
		if shin == null or (shin as Grabbable).is_held():
			continue
		var stride := sin(_gait_phase + (PI if side < 0.0 else 0.0)) * 0.22 * _gait_amount * size_scale
		var target := _pelvis.global_position + right * (0.1 * side * size_scale) + forward * stride
		var offset := target - shin.global_position
		offset.y = 0.0
		var v := shin.linear_velocity
		var wanted := (offset * 8.0).limit_length(2.5)
		shin.linear_velocity = Vector3(lerpf(v.x, wanted.x, 0.3 * strength), v.y, lerpf(v.z, wanted.z, 0.3 * strength))


func _hold_height(part: RigidBody3D, height: float, strength: float) -> void:
	var v := part.linear_velocity
	var wanted := clampf((height - part.global_position.y) * 10.0, -3.0, 3.0)
	part.linear_velocity = Vector3(v.x, lerpf(v.y, wanted, 0.45 * strength), v.z)


func _floor_below(from: Vector3) -> float:
	var query := PhysicsRayQueryParameters3D.create(from + Vector3.UP * 0.1, from + Vector3.DOWN * 3.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return (hit.position as Vector3).y if not hit.is_empty() else from.y - 3.0


# --- Blood ---

func _add_wound(part: RagdollPart, at: Vector3, direction: Vector3, rate: float) -> void:
	if part == null or not is_instance_valid(part):
		return
	var local := part.global_transform.affine_inverse() * at
	# Pull the mark onto the surface of the part.
	var visual := MeshInstance3D.new()
	visual.mesh = _wound_mesh
	visual.material_override = _wound_material
	visual.position = local
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.add_child(visual)
	var drip := CPUParticles3D.new()
	drip.amount = 10
	drip.lifetime = 0.9
	drip.local_coords = false
	drip.mesh = _drop_mesh
	drip.direction = Vector3(0, -1, 0)
	drip.spread = 35.0
	drip.initial_velocity_min = 0.1
	drip.initial_velocity_max = 0.5
	drip.scale_amount_min = 0.6
	drip.scale_amount_max = 1.4
	drip.position = local
	part.add_child(drip)
	drip.global_rotation = Vector3.ZERO
	drip.emitting = rate > 0.05
	_wounds.append({"part": part, "drip": drip, "rate": rate, "splat": randf() * 0.5, "outward": -direction})
	# Too many wounds: forget the oldest small ones (open arteries keep bleeding).
	var i := 0
	while _wounds.size() > MAX_WOUNDS and i < _wounds.size():
		var old: Dictionary = _wounds[i]
		if old.get("arterial", false):
			i += 1
			continue
		_wounds.remove_at(i)
		if is_instance_valid(old.drip):
			(old.drip as CPUParticles3D).emitting = false


func _update_bleeding(delta: float) -> void:
	# Open arteries spurt with the heartbeat: weaker as blood runs out, faster heart as it does.
	for i in range(_jets.size() - 1, -1, -1):
		# Check before typing it: a jet frees itself once the bleeding stops.
		if not is_instance_valid(_jets[i]):
			_jets.remove_at(i)
			continue
		var jet: ArterialJet = _jets[i]
		if alive:
			jet.pressure = clampf(blood / MAX_BLOOD, 0.0, 1.0)
			jet.heart_rate = lerpf(80.0, 160.0, 1.0 - clampf(blood / MAX_BLOOD, 0.0, 1.0))
		else:
			jet.pressure *= exp(-delta / 1.2)
	if _wounds.is_empty():
		return
	var total := 0.0
	for wound: Dictionary in _wounds:
		var rate: float = wound.rate
		# Wounds slowly clot; small ones stop sooner (an open artery doesn't). A dead heart stops pumping.
		if not wound.get("arterial", false):
			rate *= exp(-delta / (40.0 if rate > 2.0 else 20.0))
		elif alive:
			# Flow follows blood pressure, which falls as blood runs out.
			rate = float(wound.base) * clampf(blood / MAX_BLOOD + 0.2, 0.2, 1.0)
		if not alive:
			rate *= exp(-delta / 3.0)
		wound.rate = rate
		total += rate
		var drip: CPUParticles3D = wound.drip if is_instance_valid(wound.drip) else null
		if drip:
			drip.emitting = rate > 0.05
			drip.speed_scale = clampf(0.6 + rate * 0.3, 0.6, 2.0)
			drip.global_rotation = Vector3.ZERO
		# Drops land on the floor as splats.
		wound.splat = float(wound.splat) - delta * clampf(rate, 0.0, 6.0)
		if float(wound.splat) <= 0.0 and rate > 0.05:
			wound.splat = randf_range(0.6, 1.2)
			if is_instance_valid(wound.part) and drip:
				_splat(drip.global_position, clampf(0.025 + rate * 0.012, 0.025, 0.09))
	if alive:
		blood -= total * delta
		if blood <= 0.0:
			_die()


## Blood spraying out of a fresh hit, mostly back towards the shooter and out the far side.
func _spray(at: Vector3, direction: Vector3, damage: float) -> void:
	var tree := get_tree()
	var parent: Node = tree.current_scene if tree.current_scene else tree.root
	for side in [-1.0, 1.0]:
		var spray := CPUParticles3D.new()
		spray.one_shot = true
		spray.amount = int(clampf(6.0 + damage * 0.12, 6.0, 24.0))
		spray.lifetime = 0.7
		spray.explosiveness = 1.0
		spray.local_coords = false
		spray.mesh = _drop_mesh
		spray.direction = (direction * side).normalized() if direction != Vector3.ZERO else Vector3.UP
		spray.spread = 28.0
		spray.initial_velocity_min = 0.8
		spray.initial_velocity_max = clampf(1.5 + damage * 0.02, 1.5, 4.0)
		spray.scale_amount_min = 0.7
		spray.scale_amount_max = 1.8
		parent.add_child(spray)
		spray.global_position = at
		spray.emitting = true
		tree.create_timer(1.2).timeout.connect(spray.queue_free)
	# A splash on the ground below.
	_splat(at, clampf(0.05 + damage * 0.0015, 0.05, 0.16))


func _splat(from: Vector3, radius: float) -> void:
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 3.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	var splat := MeshInstance3D.new()
	splat.mesh = _splat_mesh
	splat.material_override = _blood_material
	splat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var normal: Vector3 = hit.normal
	var tree := get_tree()
	var parent: Node = tree.current_scene if tree.current_scene else tree.root
	parent.add_child(splat)
	var up := normal.normalized()
	var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	var basis := Basis(side, up, side.cross(up)).rotated(up, randf() * TAU)
	var stretch := randf_range(0.7, 1.3)
	splat.global_transform = Transform3D(basis * Basis.from_scale(Vector3(radius * stretch, 1.0, radius / stretch)),
			(hit.position as Vector3) + up * (0.002 + randf() * 0.002))
	_splats.append(splat)
	while _splats.size() > MAX_SPLATS:
		var old: Variant = _splats.pop_front()
		if is_instance_valid(old):
			(old as Node).queue_free()


static func _make_blood_resources() -> void:
	if _blood_material:
		return
	_blood_material = StandardMaterial3D.new()
	_blood_material.albedo_color = Color(0.38, 0.0, 0.01)
	_blood_material.roughness = 0.25
	_blood_material.metallic_specular = 0.7
	_wound_material = StandardMaterial3D.new()
	_wound_material.albedo_color = Color(0.2, 0.0, 0.0)
	_wound_material.roughness = 0.3
	_drop_mesh = SphereMesh.new()
	_drop_mesh.radius = 0.006
	_drop_mesh.height = 0.012
	_drop_mesh.radial_segments = 6
	_drop_mesh.rings = 3
	_drop_mesh.material = _blood_material
	_wound_mesh = SphereMesh.new()
	_wound_mesh.radius = 0.016
	_wound_mesh.height = 0.032
	_wound_mesh.radial_segments = 8
	_wound_mesh.rings = 4
	_splat_mesh = CylinderMesh.new()
	_splat_mesh.top_radius = 1.0
	_splat_mesh.bottom_radius = 1.0
	_splat_mesh.height = 0.002
	_splat_mesh.radial_segments = 12
	_splat_mesh.rings = 1


# --- Building ---

func _build() -> void:
	_limp = false
	alive = true
	blood = MAX_BLOOD
	_stun = 0.0
	_get_up = -1.0
	_down_time = 0.0
	_leg_damage = 0.0
	_head_trauma = 0.0
	_material.albedo_color = body_color
	_pelvis = _add_part("Pelvis", "box", Vector3(0.32, 0.18, 0.2), Vector3(0, 1.0, 0), 8.0, "pelvis")
	_chest = _add_part("Chest", "box", Vector3(0.38, 0.42, 0.22), Vector3(0, 1.32, 0), 12.0, "chest")
	_head = _add_part("Head", "sphere", Vector3(0.11, 0, 0), Vector3(0, 1.68, 0), 4.0, "head")
	# Face (the ragdoll faces +Z, the face looks along its own -Z).
	_face = Face.new()
	_face.rotation.y = PI
	_head.add_child(_face)
	_face.setup(0.11 * size_scale)
	_bubble = SpeechBubble.new()
	_bubble.follow = _head
	_bubble.height = 0.5 * size_scale
	_bubble.face = _face
	add_child(_bubble)
	_cone(_pelvis, _chest, Vector3(0, 1.1, 0), true, 25.0, 20.0)
	_cone(_chest, _head, Vector3(0, 1.55, 0), true, 40.0, 45.0)

	for side in [1.0, -1.0]:
		var s := "L" if side > 0.0 else "R"
		var upper_arm := _add_part("UpperArm" + s, "capsule", Vector3(0.055, 0.32, 0), Vector3(0.26 * side, 1.36, 0), 2.5, "arm")
		var forearm := _add_part("Forearm" + s, "capsule", Vector3(0.05, 0.3, 0), Vector3(0.26 * side, 1.04, 0), 1.5, "forearm")
		var thigh := _add_part("Thigh" + s, "capsule", Vector3(0.075, 0.44, 0), Vector3(0.1 * side, 0.68, 0), 6.0, "thigh")
		var shin := _add_part("Shin" + s, "capsule", Vector3(0.06, 0.44, 0), Vector3(0.1 * side, 0.23, 0), 4.0, "shin")
		_cone(_chest, upper_arm, Vector3(0.26 * side, 1.52, 0), false, 85.0, 45.0)
		_hinge(upper_arm, forearm, Vector3(0.26 * side, 1.195, 0), ELBOW_LIMITS)
		_cone(_pelvis, thigh, Vector3(0.1 * side, 0.905, 0), false, 55.0, 20.0)
		_hinge(thigh, shin, Vector3(0.1 * side, 0.455, 0), KNEE_LIMITS)

	# Name tag above the head.
	_tag = null
	if show_name:
		_tag = Label3D.new()
		_tag.name = "NameTag"
		_tag.text = display_name
		_tag.top_level = true
		_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_tag.pixel_size = 0.0028 * size_scale
		_tag.font_size = 40
		_tag.outline_size = 10
		_tag.modulate = Color(1.0, 1.0, 1.0) if display_name != BIG_NAME else Color(1.0, 0.45, 0.35)
		add_child(_tag)
		_tag.global_position = _head.global_position + Vector3(0, 0.3 * size_scale, 0)

	if start_limp:
		go_limp()
	else:
		# Alive: physics on from the start, the muscles hold it up.
		for part in parts:
			part.freeze = false


func _add_part(part_name: String, kind: String, size: Vector3, pos: Vector3, part_mass: float, region: String) -> RagdollPart:
	var body := RagdollPart.new()
	body.name = part_name
	body.region = region
	body.ragdoll = self
	body.mass = part_mass
	body.collision_layer = 8
	body.collision_mask = 1 | 4 | 8
	body.linear_damp = 0.1
	body.angular_damp = 1.5
	body.physics_material_override = _physics_material
	body.snap_to_grip_point = false
	body.can_holster = false
	body.respawn_below_y = -INF
	body.freeze = true
	# Bigger ragdolls: everything scaled up, and heavier.
	body.position = pos * size_scale
	size *= size_scale
	body.mass = part_mass * size_scale * size_scale * size_scale

	var shape: Shape3D
	var mesh: Mesh
	match kind:
		"box":
			var box_shape := BoxShape3D.new()
			box_shape.size = size
			var box_mesh := BoxMesh.new()
			box_mesh.size = size
			shape = box_shape
			mesh = box_mesh
		"sphere":
			var sphere_shape := SphereShape3D.new()
			sphere_shape.radius = size.x
			var sphere_mesh := SphereMesh.new()
			sphere_mesh.radius = size.x
			sphere_mesh.height = size.x * 2.0
			shape = sphere_shape
			mesh = sphere_mesh
		_:
			var capsule_shape := CapsuleShape3D.new()
			capsule_shape.radius = size.x
			capsule_shape.height = size.y
			var capsule_mesh := CapsuleMesh.new()
			capsule_mesh.radius = size.x
			capsule_mesh.height = size.y
			shape = capsule_shape
			mesh = capsule_mesh

	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = _material
	# Performance: only the big parts cast shadows (each shadow is extra drawing per light pass).
	if region in ["arm", "forearm", "shin", "head"]:
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(visual)

	add_child(body)
	parts.append(body)
	return body


func _add_eyes(head: Node3D) -> void:
	var eye_mesh := SphereMesh.new()
	eye_mesh.radius = 0.018
	eye_mesh.height = 0.036
	for x in [-0.04, 0.04]:
		var eye := MeshInstance3D.new()
		eye.mesh = eye_mesh
		eye.material_override = _eye_material
		eye.position = Vector3(x, 0.025, 0.095) * size_scale
		eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		head.add_child(eye)


## Ball-and-socket joint. The joint's X axis is the twist axis, so it is pointed along the limb.
func _cone(a: Node3D, b: Node3D, pivot: Vector3, points_up: bool, swing_deg: float, twist_deg: float) -> void:
	var joint := ConeTwistJoint3D.new()
	joint.transform = Transform3D(Basis(Vector3.BACK, deg_to_rad(90.0 if points_up else -90.0)), pivot * size_scale)
	add_child(joint)
	joint.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(swing_deg))
	joint.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(twist_deg))
	joint.node_a = joint.get_path_to(a)
	joint.node_b = joint.get_path_to(b)


## Elbow/knee joint that only bends around the ragdoll's left-right (X) axis.
## A 6DOF joint is used because Jolt's HingeJoint3D ignores one-sided limits like 0..140.
func _hinge(a: Node3D, b: Node3D, pivot: Vector3, limits_deg: Vector2) -> void:
	var joint := Generic6DOFJoint3D.new()
	joint.position = pivot * size_scale
	add_child(joint)
	joint.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, deg_to_rad(limits_deg.x))
	joint.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, deg_to_rad(limits_deg.y))
	joint.node_a = joint.get_path_to(a)
	joint.node_b = joint.get_path_to(b)


## Pushes the body part closest to `at` (used when an enemy dies from a shot).
func hit_nearest(at: Vector3, direction: Vector3, force: float) -> void:
	var nearest: Grabbable = null
	var best := INF
	for part in parts:
		var distance := part.global_position.distance_to(at)
		if distance < best:
			best = distance
			nearest = part
	if nearest:
		nearest.apply_impulse(direction * force, at - nearest.global_position)
