class_name MeleeWeapon
extends Grabbable
## A melee weapon (like a bat). Swing it into things to hit them.
## Needs a child Area3D called HitArea around the striking end.
##
## How you hold it depends on how you pick it up: grab it with the blade / head pointing the
## way your hand points and you hold it normally; grab it pointing back at you and you hold it
## upside down (reverse grip, like a knife held for stabbing downwards).
##
## Blades (`blade`): swing the edge into someone to slash them (the flat of the blade only
## slaps). Point-first with a `stab_depth` (knives, machete): the blade goes in as far as you
## push it, slides back out as you pull, and moves with the body while it's in. Yank your hand
## sideways to tear it out. Dragging a stuck knife pulls ragdolls along. Thrown knives stick too.

## Hit force per m/s of swing speed.
@export var hit_force_per_speed := 2.5
## The swing must be at least this fast (m/s) to count as a hit.
@export var min_hit_speed := 2.0
## Damage = swing speed x this, kept between min_damage and max_damage.
@export var damage_per_speed := 9.0
@export var min_damage := 20.0
@export var max_damage := 70.0
## How deep (m) the blade can go in when stabbing. 0 = can't stab in.
@export var stab_depth := 0.0
## Has a sharp edge: slashes cut (and bleed) instead of just hitting.
@export var blade := false

@onready var hit_area: Area3D = $HitArea

var _cooldowns := {}
var _stuck_body: Node3D = null
## The node the blade moves with (a ragdoll part, or a person's body).
var _anchor: Node3D = null
## Where the blade went in, relative to the anchor.
var _entry := Transform3D.IDENTITY
var _depth := 0.0
## A thrown knife slides in to this depth.
var _push_to := -1.0
var _deep_done := false
var _unstick_block := 0.0
var _last_velocity := Vector3.ZERO
var _blade_half := 0.1


func _ready() -> void:
	super._ready()
	var shape := hit_area.get_child(0) as CollisionShape3D if hit_area.get_child_count() > 0 else null
	if shape and shape.shape is BoxShape3D:
		_blade_half = (shape.shape as BoxShape3D).size.z * 0.5
	if stab_depth > 0.0:
		contact_monitor = true
		max_contacts_reported = 4
		body_entered.connect(_on_body_entered)


## Normal or upside-down grip, whichever matches the way the item is pointing.
func grab(hand: VRHand) -> void:
	var pointing := -global_basis.z.normalized()
	super.grab(hand)
	if not snap_to_grip_point or get_node_or_null("GripPoint") == null:
		return
	var hold := hand.get_hold_transform()
	var grip_offset := _hold_offset
	# Reverse grip (pointing down out of the bottom of the fist).
	var flipped := Transform3D(Basis(Vector3.RIGHT, PI), Vector3.ZERO) * grip_offset
	# Normal grip: blades roll over so the sharp edge faces away from you.
	var normal := grip_offset
	if blade:
		normal = Transform3D(Basis(Vector3.BACK, PI), Vector3.ZERO) * grip_offset
	var normal_dir := -(hold.basis * normal.basis).z.normalized()
	var flipped_dir := -(hold.basis * flipped.basis).z.normalized()
	_hold_offset = flipped if flipped_dir.dot(pointing) > normal_dir.dot(pointing) else normal
	if _stuck_body == null:
		global_transform = hold * _hold_offset


func _physics_process(delta: float) -> void:
	for body: Variant in _cooldowns.keys():
		_cooldowns[body] -= delta
		if _cooldowns[body] <= 0.0:
			_cooldowns.erase(body)
	_unstick_block -= delta
	if _stuck_body != null:
		_update_stuck(delta)
		return
	super._physics_process(delta)
	_last_velocity = linear_velocity
	if held_by == null:
		return

	var tip := hit_area.global_position
	var velocity := held_by.linear_velocity + held_by.angular_velocity.cross(tip - held_by.get_hold_transform().origin)
	var speed := velocity.length()
	if speed < min_hit_speed:
		return
	var direction := velocity.normalized()
	var along := direction.dot(-global_basis.z.normalized())
	var edge := direction.dot(-global_basis.y.normalized())
	for body in hit_area.get_overlapping_bodies():
		if body == self or _cooldowns.has(body):
			continue
		if body.has_method("take_damage"):
			var damage := clampf(speed * damage_per_speed, min_damage, max_damage)
			var force := speed * hit_force_per_speed
			var stab := stab_depth > 0.0 and along > 0.55 and not body is XRPlayer
			var at := _contact_point(body, velocity)
			if blade and not stab:
				# A slash: the edge cuts deep, the flat of the blade only slaps. Cuts don't shove.
				if absf(edge) < 0.35:
					damage *= 0.25
				force *= 0.3
			body.call("take_damage", damage, at, direction, force, self)
			if stab:
				_stick(body, 0.0, -1.0)
		elif body.has_method("on_bullet_hit"):
			body.call("on_bullet_hit", tip, direction, speed * hit_force_per_speed)
		else:
			continue
		_cooldowns[body] = 0.35
		Sfx.play_at(self, Sfx.thud() if not blade else Sfx.impact_flesh(), 0.0, 0.1)
		held_by.pulse(clampf(speed / 8.0, 0.3, 1.0), 0.06)
		if _stuck_body != null:
			return


## Where the blade actually touches `body`: short rays along the swing from points on the blade.
func _contact_point(body: Node3D, velocity: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var step := velocity.normalized() * 0.08
	var exclude: Array[RID] = [get_rid()]
	var best := hit_area.global_position
	var best_t := INF
	for i in 3:
		var local_z := lerpf(-_blade_half, _blade_half, i / 2.0)
		var point := hit_area.global_transform * Vector3(0, 0, local_z)
		var query := PhysicsRayQueryParameters3D.create(point - step, point + step, 0xFFFFFFFF, exclude)
		var hit := space.intersect_ray(query)
		if not hit.is_empty() and hit.collider == body:
			var t := (hit.position as Vector3).distance_to(point - step)
			if t < best_t:
				best_t = t
				best = hit.position
	return best


# --- Stabbing in ---

## A thrown knife hitting someone point first.
func _on_body_entered(body: Node) -> void:
	if held_by != null or _stuck_body != null or holstered_in != null or _unstick_block > 0.0:
		return
	var speed := _last_velocity.length()
	if speed < 3.5 or body is XRPlayer or not body.has_method("take_damage"):
		return
	if _last_velocity.normalized().dot(-global_basis.z.normalized()) < 0.5:
		return
	var tip := hit_area.global_position
	body.call("take_damage", clampf(speed * damage_per_speed * 0.8, min_damage, max_damage), tip, _last_velocity.normalized(), speed * hit_force_per_speed * 0.5, self)
	_stick(body as Node3D, 0.0, clampf(speed * 0.012, 0.03, stab_depth))


func _stick(body: Node3D, start_depth: float, push_to: float) -> void:
	if body == null or _stuck_body != null or _unstick_block > 0.0 or body == self:
		return
	var anchor: Node3D = body
	if body.has_method("stick_anchor"):
		anchor = body.call("stick_anchor")
	if body is CollisionObject3D:
		add_collision_exception_with(body)
	_stuck_body = body
	_anchor = anchor
	_entry = anchor.global_transform.affine_inverse() * global_transform
	_depth = start_depth
	_push_to = push_to
	_deep_done = false
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	Sfx.play_at(self, Sfx.impact_flesh(), 3.0, 0.1)
	if held_by:
		held_by.pulse(0.8, 0.1)


func _update_stuck(delta: float) -> void:
	if not is_instance_valid(_stuck_body) or not is_instance_valid(_anchor) or _stuck_body.is_queued_for_deletion() \
			or holstered_in != null:
		_unstick()
		return
	var entry := _anchor.global_transform * _entry
	var forward := -entry.basis.z.normalized()
	if held_by != null and is_instance_valid(held_by):
		var in_hand := _held_transform()
		var offset := in_hand.origin - entry.origin
		var want := offset.dot(forward)
		var sideways := (offset - forward * want).length()
		# Pulled all the way back out, or torn out sideways.
		if want < -0.03 or sideways > 0.4:
			_unstick()
			global_transform = in_hand
			return
		# Flesh resists: the blade slides in (and back out) at a limited speed.
		var rate := 1.0 if want > _depth else 2.5
		_depth = move_toward(_depth, clampf(want, 0.0, stab_depth), delta * rate)
		# Drag loose bodies (ragdolls) by the knife.
		var rigid := _stuck_body as RigidBody3D
		if rigid and not rigid.freeze:
			var pull := in_hand.origin - (entry.origin + forward * _depth)
			rigid.apply_central_force(pull * 60.0 * rigid.mass)
	elif _push_to > 0.0:
		_depth = move_toward(_depth, _push_to, delta * 3.0)
	# Pushed in deep: more damage where the point is now.
	if not _deep_done and _depth > stab_depth * 0.6:
		_deep_done = true
		var point := entry.origin + forward * (_depth + _blade_half * 2.0)
		if _stuck_body.has_method("take_damage"):
			_stuck_body.call("take_damage", min_damage * 0.8, point, forward, 0.5, self)
		if held_by:
			held_by.pulse(0.6, 0.08)
	freeze = true
	global_transform = entry.translated(forward * _depth)


func _unstick() -> void:
	if is_instance_valid(_stuck_body) and _stuck_body is CollisionObject3D:
		remove_collision_exception_with(_stuck_body as CollisionObject3D)
	_stuck_body = null
	_anchor = null
	_unstick_block = 0.4
	Sfx.play_at(self, Sfx.slide_back(), -6.0, 0.15)
	if held_by == null and holstered_in == null:
		freeze = false
		linear_velocity = Vector3.ZERO
	elif held_by:
		held_by.pulse(0.4, 0.05)


## True while the blade is stuck in someone.
func is_stuck() -> bool:
	return _stuck_body != null
