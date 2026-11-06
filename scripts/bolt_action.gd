class_name BoltActionRifle
extends MagazineGun
## A bolt-action rifle with a bolt that works like the real thing:
##   1. lift the handle up (unlocks), 2. pull it back (throws out the case),
##   3. push it forward (pushes the next round into the chamber), 4. turn it down (locks).
## It only fires with the bolt closed and locked.
##
## By hand: grab the bolt knob with your other hand and do the four moves.
## B / Y: the whole cycle in one go (or just closes the bolt if you left it open).
## With the bolt pulled back you can push single rounds into the open action: they go into the
## magazine (or straight into the chamber when there's no magazine).
##
## Needs Model/Slide (the bolt, turning around its local Z axis) and Model/Slide/Knob.

## Bolt handle angle when locked (degrees, 0 = sticking straight out to the right).
@export var handle_rest_deg := -18.0
## Bolt handle angle when lifted.
@export var handle_lift_deg := 62.0
## Which loose rounds fit the open action.
@export var caliber := "762"

const AUTO_LIFT := 0.1
const AUTO_BACK := 0.14
const AUTO_FORWARD := 0.13
const AUTO_LOWER := 0.1

## 0 = handle down, 1 = handle up.
var bolt_lift := 0.0
## 0 = forward, 1 = all the way back.
var bolt_pull := 0.0

var _knob: Node3D
var _bolt_rest_rotation := Vector3.ZERO
var _grab_z := 0.0
var _auto_time := -1.0
var _auto_close_only := false
var _auto_from := Vector2.ZERO
var _was_locked := true
## The bolt already went all the way back during this B / Y cycle.
var _auto_racked := false


func _ready() -> void:
	super._ready()
	manual_action = true
	add_to_group("cartridge_receiver")
	_knob = get_node_or_null("Model/Slide/Knob") as Node3D
	_bolt_rest_rotation = slide.rotation
	_apply_bolt_pose()
	_refresh()


func is_bolt_locked() -> bool:
	return bolt_lift < 0.05 and bolt_pull < 0.02


func _pull_trigger(hand: VRHand) -> void:
	if not is_bolt_locked() or _auto_time >= 0.0:
		# The trigger won't release the striker with the bolt open.
		_trigger_held = false
		if hand:
			hand.pulse(0.08, 0.02)
		return
	super._pull_trigger(hand)


## B / Y: cycle the bolt, or close it if it's open.
func on_button_by(hand: VRHand) -> void:
	if _slide_hand != null or _auto_time >= 0.0:
		return
	_auto_close_only = not is_bolt_locked()
	_auto_from = Vector2(bolt_lift, bolt_pull)
	_auto_time = 0.0
	_auto_racked = false
	if hand:
		hand.pulse(0.2, 0.03)


# --- Working the bolt by hand ---

func try_secondary_grab(hand: VRHand) -> bool:
	var hand_pos := hand.get_hold_transform().origin
	var knob_pos := _knob.global_position if _knob else slide_rear.global_position
	if _slide_hand == null and hand_pos.distance_to(knob_pos) < rack_grab_distance:
		_slide_hand = hand
		_auto_time = -1.0
		_grab_z = to_local(hand_pos).z - bolt_pull * slide_travel
		hand.pulse(0.15, 0.02)
		return true
	if fore_grip and support_hand == null and hand_pos.distance_to(fore_grip.global_position) < 0.15:
		support_hand = hand
		return true
	return false


func update_secondary_grab(hand: VRHand) -> void:
	if hand != _slide_hand:
		return
	var local := to_local(hand.get_hold_transform().origin)
	# Turning: where the hand is around the bolt's axis.
	var around := Vector2(local.x - _slide_rest.x, local.y - _slide_rest.y)
	var angle := rad_to_deg(atan2(around.y, around.x))
	var wanted_lift := clampf((angle - handle_rest_deg) / (handle_lift_deg - handle_rest_deg), 0.0, 1.0)
	var wanted_pull := clampf((local.z - _grab_z) / slide_travel, 0.0, 1.0)
	var lift := bolt_lift
	var pull := bolt_pull
	# The handle can only turn while the bolt is forward, and only slides once it's turned up.
	if pull < 0.04:
		lift = wanted_lift
	if lift > 0.9:
		lift = 1.0 if pull > 0.04 or wanted_lift > 0.9 else lift
		pull = wanted_pull
	else:
		pull = 0.0
	_set_bolt(lift, pull, hand)


func end_secondary_grab(hand: VRHand) -> void:
	if hand == support_hand:
		support_hand = null
		return
	if hand != _slide_hand:
		return
	_slide_hand = null
	# Let go of a half-turned handle and it drops back down (like a real bolt would).
	if bolt_pull < 0.04 and bolt_lift < 0.6:
		_set_bolt(0.0, 0.0, null)
	_refresh()


# --- Loading single rounds through the open action ---

func try_accept_cartridge(cartridge: Cartridge) -> bool:
	if bolt_pull < 0.8 or cartridge.spent or cartridge.caliber != caliber:
		return false
	if cartridge.get_tip_position().distance_to(ejection_port.global_position) > 0.06 \
			and cartridge.global_position.distance_to(ejection_port.global_position) > 0.06:
		return false
	if has_magazine and magazine_rounds < magazine_capacity:
		magazine_rounds += 1
	elif chamber == Chamber.EMPTY:
		chamber = Chamber.LIVE
	else:
		return false
	var hand := cartridge.held_by
	cartridge.consume()
	Sfx.play_at(self, Sfx.insert_round(), 0.0, 0.08)
	if hand:
		hand.pulse(0.3, 0.03)
	_refresh()
	return true


# --- Internals ---

## Moves the bolt and plays what happens along the way (eject, feed, lock).
func _set_bolt(lift: float, pull: float, hand: VRHand) -> void:
	var old_lift := bolt_lift
	bolt_lift = clampf(lift, 0.0, 1.0)
	bolt_pull = clampf(pull, 0.0, 1.0)
	if old_lift < 0.85 and bolt_lift >= 0.85 and bolt_pull < 0.05:
		Sfx.play_at(self, Sfx.bolt_lift(), -2.0)
		if hand:
			hand.pulse(0.2, 0.02)
	if bolt_pull > 0.9 and not _racked_back:
		_racked_back = true
		_eject_chambered_round()
		Sfx.play_at(self, Sfx.slide_back())
		if hand:
			hand.pulse(0.4, 0.04)
		_refresh()
	elif bolt_pull < 0.12 and _racked_back:
		_racked_back = false
		_feed()
		Sfx.play_at(self, Sfx.slide_forward(), -2.0)
		if hand:
			hand.pulse(0.35, 0.04)
		_refresh()
	var locked := is_bolt_locked()
	if locked and not _was_locked:
		Sfx.play_at(self, Sfx.bolt_lock())
		if hand:
			hand.pulse(0.3, 0.03)
		_refresh()
	elif not locked and _was_locked:
		_refresh()
	_was_locked = locked


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _auto_time < 0.0:
		return
	_auto_time += delta
	var t := _auto_time
	var lift := 1.0
	var pull := 0.0
	if _auto_close_only:
		# Push forward (if back), then turn down.
		var forward_time := AUTO_FORWARD * _auto_from.y
		if t < forward_time:
			pull = lerpf(_auto_from.y, 0.0, t / forward_time)
			lift = 1.0
		else:
			pull = 0.0
			var start_lift := 1.0 if _auto_from.y > 0.0 else _auto_from.x
			lift = lerpf(start_lift, 0.0, clampf((t - forward_time) / AUTO_LOWER, 0.0, 1.0))
		if t >= forward_time + AUTO_LOWER:
			_auto_time = -1.0
	else:
		if t < AUTO_LIFT:
			lift = t / AUTO_LIFT
		elif t < AUTO_LIFT + AUTO_BACK:
			pull = (t - AUTO_LIFT) / AUTO_BACK
		elif t < AUTO_LIFT + AUTO_BACK + AUTO_FORWARD:
			pull = 1.0 - (t - AUTO_LIFT - AUTO_BACK) / AUTO_FORWARD
		else:
			lift = 1.0 - clampf((t - AUTO_LIFT - AUTO_BACK - AUTO_FORWARD) / AUTO_LOWER, 0.0, 1.0)
		if t >= AUTO_LIFT + AUTO_BACK + AUTO_FORWARD + AUTO_LOWER:
			_auto_time = -1.0
			lift = 0.0
			pull = 0.0
	# Make sure the bolt reaches the back even on a slow frame - but only once per cycle,
	# or it would go back again after feeding and throw out the fresh round too.
	if not _auto_close_only and not _auto_racked and t >= AUTO_LIFT + AUTO_BACK * 0.95 \
			and t < AUTO_LIFT + AUTO_BACK + AUTO_FORWARD:
		pull = maxf(pull, 0.95)
	_set_bolt(lift, pull, held_by)
	if _racked_back:
		_auto_racked = true


func _update_visuals(_delta: float) -> void:
	_apply_bolt_pose()


func _apply_bolt_pose() -> void:
	var angle := lerpf(handle_rest_deg, handle_lift_deg, bolt_lift)
	slide.rotation = _bolt_rest_rotation + Vector3(0, 0, deg_to_rad(angle))
	slide.position = _slide_rest + Vector3(0, 0, slide_travel * bolt_pull)


func _refresh() -> void:
	super._refresh()
	if ammo_label and not is_bolt_locked():
		ammo_label.text += "  OPEN"
