class_name CarOpening
extends Node3D
## A part of a car that opens: a door, the trunk, the hood, a tailgate or a sliding door.
## This node is the hinge. Grab its handle and move your hand to swing it; it follows your hand
## around the hinge. Push it shut and it latches with a thunk.

signal opened
signal shut

## "hinge" swings around `axis`; "slide" moves out by `slide_out`, then along `slide`.
var kind := "hinge"
## Hinge axis in the parent's space. Opening turns the part by +angle around it.
var axis := Vector3.UP
var max_angle := deg_to_rad(70.0)
var slide := Vector3(0, 0, 0.9)
var slide_out := Vector3(0.08, 0, 0)
## Where the handle is (in this node's space, closed), used to follow the hand.
var handle_point := Vector3(0, 0, 1)
## 0 = shut, 1 = fully open.
var amount := 0.0
var latched := true

var _rest := Transform3D.IDENTITY
var _offset := 0.0
var _tween: Tween


## Call once after placing the node (closed).
func setup() -> void:
	_rest = transform


func is_open() -> bool:
	return amount > 0.02


func set_amount(value: float) -> void:
	amount = clampf(value, 0.0, 1.0)
	if kind == "slide":
		var out := clampf(amount * 6.0, 0.0, 1.0)
		transform = Transform3D(_rest.basis, _rest.origin + slide_out * out + slide * amount)
	else:
		transform = Transform3D(Basis(axis, amount * max_angle) * _rest.basis, _rest.origin)


## Start following a hand.
func begin_drag(hand_position: Vector3) -> void:
	_stop_tween()
	if latched:
		latched = false
		Sfx.play_at(self, CarSfx.door_open(), -6.0, 0.05)
		opened.emit()
	_offset = amount - _hand_value(hand_position)


func drag(hand_position: Vector3) -> void:
	var target := clampf(_hand_value(hand_position) + _offset, 0.0, 1.0)
	if target <= 0.015 and amount > 0.015:
		_latch()
		_offset = amount - _hand_value(hand_position)
		return
	if not latched:
		set_amount(target)


func end_drag() -> void:
	if amount < 0.05 and not latched:
		_latch()


## PC mode (and the car's "open the door for me"): swing fully open or shut.
func toggle() -> void:
	if latched or amount < 0.5:
		open_fully()
	else:
		close_fully()


func open_fully() -> void:
	_stop_tween()
	if latched:
		latched = false
		Sfx.play_at(self, CarSfx.door_open(), -6.0, 0.05)
		opened.emit()
	_tween = create_tween()
	_tween.tween_method(set_amount, amount, 1.0, 0.45).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)


func close_fully() -> void:
	_stop_tween()
	if latched:
		return
	_tween = create_tween()
	_tween.tween_method(set_amount, amount, 0.0, 0.35).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	_tween.tween_callback(_latch)


func _latch() -> void:
	set_amount(0.0)
	if latched:
		return
	latched = true
	Sfx.play_at(self, CarSfx.door_close(), -2.0, 0.05)
	shut.emit()


func _stop_tween() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = null


## How open the part would be with the handle at this hand position (not clamped).
func _hand_value(hand_position: Vector3) -> float:
	var parent := get_parent() as Node3D
	var local := parent.to_local(hand_position) - _rest.origin
	if kind == "slide":
		return local.dot(slide.normalized()) / slide.length() - _closed_slide_value()
	var reference := _rest.basis * handle_point
	var a := axis.normalized()
	var p := local - a * local.dot(a)
	var r := reference - a * reference.dot(a)
	if p.length_squared() < 0.0001 or r.length_squared() < 0.0001:
		return amount
	return atan2(a.dot(r.cross(p)), r.dot(p)) / max_angle


func _closed_slide_value() -> float:
	var reference := _rest.basis * handle_point
	return reference.dot(slide.normalized()) / slide.length()
