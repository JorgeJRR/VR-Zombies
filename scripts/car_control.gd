class_name CarControl
extends Grabbable
## An invisible handle on a car that a hand can grip: steering wheel, gear lever, handbrake,
## door handles. It stays on the car (following its anchor) instead of moving into your hand;
## the car reads the hands holding it. Both hands can hold it at once (steering wheel).
## PC mode: grabbing it (E) "clicks" it instead (opens a door, etc.).

## Shown in PC mode when you look at it.
var prompt := "Use"
## The node it sits on.
var anchor: Node3D
## Called with the hand when a hand grips it / lets go.
var on_grab := Callable()
var on_release := Callable()
## Called in PC mode instead of grabbing.
var on_click := Callable()
## Hands holding it, oldest first.
var hands: Array[VRHand] = []

var _primary: VRHand = null


## Makes a handle with a box shape on `anchor` (at `offset` in the anchor's space).
static func make(anchor_node: Node3D, size: Vector3, offset := Vector3.ZERO, prompt_text := "Use") -> CarControl:
	var control := CarControl.new()
	control.name = prompt_text.capitalize().replace(" ", "")
	control.prompt = prompt_text
	control.collision_layer = 4
	control.collision_mask = 0
	control.can_holster = false
	control.snap_to_grip_point = false
	control.gravity_scale = 0.0
	control.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	control.freeze = true
	control.top_level = true
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = offset
	control.add_child(collision)
	control.anchor = anchor_node
	anchor_node.add_child(control)
	if anchor_node.is_inside_tree():
		control.global_transform = anchor_node.global_transform
	return control


## The hand that grabbed most recently (or null).
func latest_hand() -> VRHand:
	return hands[-1] if not hands.is_empty() else null


func grab(hand: VRHand) -> void:
	if hand.desktop_mode:
		if on_click.is_valid():
			on_click.call()
		hand.force_release.call_deferred()
		return
	_primary = hand
	_add_hand(hand)
	# The hand hides its model when it grabs; keep it visible on the control.
	hand.hand_mesh.set_deferred("visible", true)


func release(_linear_vel := Vector3.ZERO, _angular_vel := Vector3.ZERO) -> void:
	# The hand letting go has already cleared its `held`, so drop every hand that let go.
	for hand in hands.duplicate():
		if not is_instance_valid(hand) or (hand.held != self and hand.manipulating != self):
			_remove_hand(hand)
	_primary = null


func try_secondary_grab(hand: VRHand) -> bool:
	_add_hand(hand)
	return true


func end_secondary_grab(hand: VRHand) -> void:
	_remove_hand(hand)


## Lets go with every hand (e.g. when you leave the car).
func release_all() -> void:
	for hand in hands.duplicate():
		if not is_instance_valid(hand):
			continue
		if hand.held == self:
			hand.force_release()
		if hand.manipulating == self:
			hand.manipulating = null
		_remove_hand(hand)
	_primary = null


func _add_hand(hand: VRHand) -> void:
	if hands.has(hand):
		return
	hands.append(hand)
	held_by = hands[0]
	if on_grab.is_valid():
		on_grab.call(hand)


func _remove_hand(hand: VRHand) -> void:
	if not hands.has(hand):
		return
	hands.erase(hand)
	held_by = hands[0] if not hands.is_empty() else null
	if on_release.is_valid():
		on_release.call(hand)


func _physics_process(_delta: float) -> void:
	_follow()
	# Drop hands that no longer hold it (switched off, other code took the item...).
	for hand in hands.duplicate():
		if not is_instance_valid(hand) or (hand.held != self and hand.manipulating != self):
			hands.erase(hand)
			if hand == _primary:
				_primary = null
			held_by = hands[0] if not hands.is_empty() else null
			if on_release.is_valid() and is_instance_valid(hand):
				on_release.call(hand)


func _process(_delta: float) -> void:
	_follow()


func _follow() -> void:
	if anchor and is_instance_valid(anchor) and anchor.is_inside_tree():
		global_transform = anchor.global_transform
