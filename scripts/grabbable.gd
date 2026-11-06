class_name Grabbable
extends RigidBody3D
## A physics object you can pick up with your hands.
## Put this script on any RigidBody3D to make it grabbable.
## Extend it (like gun.gd does) to make an item that does something when used.

signal grabbed(hand: Node3D)
signal released(hand: Node3D)
signal shot(hit_position: Vector3, direction: Vector3, force: float)

## If the item has a child Marker3D named "GripPoint", it snaps into the hand at that point.
## Otherwise it is held exactly where you grabbed it.
@export var snap_to_grip_point := true
## Let go of the item near a body holster to store it there.
@export var can_holster := true
## Only this holster slot may hold it (e.g. "LeftHip"). Empty = any slot.
@export var holster_slot_name := ""
## If the item falls below this height it goes back to where it started.
@export var respawn_below_y := -20.0

var held_by: VRHand = null
var holstered_in: HolsterSlot = null
## Items spawned during play are deleted (not respawned) when they fall out of the world.
var free_when_fallen := false

var _hold_offset := Transform3D.IDENTITY
var _spawn_transform: Transform3D


## Adds an item made during play (ejected casing, dropped magazine...) to the level.
static func add_to_world(item: Grabbable, where: Transform3D, velocity: Vector3, context: Node) -> void:
	var tree := context.get_tree()
	var parent: Node = tree.current_scene if tree.current_scene else tree.root
	item.free_when_fallen = true
	parent.add_child(item)
	item.global_transform = where
	item.linear_velocity = velocity


func _ready() -> void:
	_spawn_transform = global_transform


func is_held() -> bool:
	return held_by != null


func grab(hand: VRHand) -> void:
	if held_by == hand:
		return
	if held_by != null and is_instance_valid(held_by):
		held_by.force_release()
	_leave_holster()
	held_by = hand
	grabbed.emit(hand)

	var grip := get_node_or_null("GripPoint") as Node3D
	if snap_to_grip_point and grip:
		_hold_offset = grip.transform.affine_inverse()
	elif hand.desktop_mode:
		# PC mode grabs from a distance: bring the item into the hand, keeping how it's turned.
		_hold_offset = Transform3D(hand.get_hold_transform().basis.inverse() * global_basis, Vector3.ZERO)
	else:
		_hold_offset = hand.get_hold_transform().affine_inverse() * global_transform

	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	global_transform = hand.get_hold_transform() * _hold_offset


func release(linear_vel := Vector3.ZERO, angular_vel := Vector3.ZERO) -> void:
	if held_by == null:
		return
	var hand := held_by
	held_by = null
	# Ammo let go near a worn bandolier pouch goes into the pouch.
	var pouches := get_tree().get_nodes_in_group("ammo_pouch")
	pouches.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return a.global_position.distance_to(global_position) < b.global_position.distance_to(global_position))
	for pouch in pouches:
		if pouch.call("try_store", self):
			released.emit(hand)
			return
	var slot := _find_free_holster()
	if slot:
		_enter_holster(slot)
	else:
		freeze = false
		sleeping = false
		linear_velocity = linear_vel
		angular_velocity = angular_vel
	released.emit(hand)


## Puts the item straight into a holster slot (used by PC mode).
func holster_into(slot: HolsterSlot) -> void:
	if held_by != null and is_instance_valid(held_by):
		held_by.force_release()
	held_by = null
	_leave_holster()
	_enter_holster(slot)


## How the item sits relative to the hand holding it.
func get_hold_offset() -> Transform3D:
	return _hold_offset


## Removes the item from the game (for example a round pushed into a magazine).
func consume() -> void:
	if held_by != null and is_instance_valid(held_by):
		held_by.force_release()
	held_by = null
	_leave_holster()
	queue_free()


## Called by guns when a bullet hits this object.
func on_bullet_hit(hit_position: Vector3, direction: Vector3, force: float) -> void:
	shot.emit(hit_position, direction, force)
	if not freeze:
		apply_impulse(direction * force, hit_position - global_position)


# --- Override these in items that can be used ---

func on_trigger_pressed(_hand: VRHand) -> void:
	pass


func on_trigger_released(_hand: VRHand) -> void:
	pass


## A or X button while held.
func on_button_ax(_hand: VRHand) -> void:
	pass


## B or Y button while held.
func on_button_by(_hand: VRHand) -> void:
	pass


## What a hand gets when it grabs this item. An ammo box returns a new round instead of itself.
func get_grab_target(_hand: VRHand) -> Grabbable:
	return self


## Called when a second hand grips this item while another hand holds it.
## Return true to let that hand work a part of the item (like pulling a pistol slide).
func try_secondary_grab(_hand: VRHand) -> bool:
	return false


func update_secondary_grab(_hand: VRHand) -> void:
	pass


func end_secondary_grab(_hand: VRHand) -> void:
	pass


func _physics_process(_delta: float) -> void:
	if held_by != null:
		if is_instance_valid(held_by):
			global_transform = _held_transform()
		else:
			held_by = null
			freeze = false
	elif holstered_in != null:
		if is_instance_valid(holstered_in):
			global_transform = holstered_in.global_transform * _hold_offset
		else:
			holstered_in = null
			freeze = false
	elif global_position.y < respawn_below_y:
		if free_when_fallen:
			queue_free()
		else:
			global_transform = _spawn_transform
			linear_velocity = Vector3.ZERO
			angular_velocity = Vector3.ZERO


## Where the item should be while held. Guns override this for two-handed aiming.
func _held_transform() -> Transform3D:
	return held_by.get_hold_transform() * _hold_offset


func _grip_position() -> Vector3:
	var grip := get_node_or_null("GripPoint") as Node3D
	return grip.global_position if grip else global_position


func _find_free_holster() -> HolsterSlot:
	if not can_holster or not is_inside_tree():
		return null
	var best: HolsterSlot = null
	var best_distance := INF
	for node in get_tree().get_nodes_in_group("holster_slot"):
		var slot := node as HolsterSlot
		if slot == null or slot.item != null or not can_use_slot(slot):
			continue
		var distance := slot.global_position.distance_to(_grip_position())
		if distance < slot.radius and distance < best_distance:
			best = slot
			best_distance = distance
	return best


## Whether this item may go in that holster slot.
func can_use_slot(slot: HolsterSlot) -> bool:
	return can_holster and (holster_slot_name.is_empty() or slot.name == holster_slot_name)


func _enter_holster(slot: HolsterSlot) -> void:
	holstered_in = slot
	slot.item = self
	var grip := get_node_or_null("GripPoint") as Node3D
	_hold_offset = grip.transform.affine_inverse() if grip else Transform3D.IDENTITY
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	global_transform = slot.global_transform * _hold_offset
	Sfx.play_at(self, Sfx.holster(), -6.0)


func _leave_holster() -> void:
	if holstered_in != null and is_instance_valid(holstered_in) and holstered_in.item == self:
		holstered_in.item = null
	holstered_in = null
