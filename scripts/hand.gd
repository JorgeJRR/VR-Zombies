class_name VRHand
extends XRController3D
## One VR hand.
## Grip = grab / let go (let go while moving to throw).
## Trigger = use the held item (shoot).
## A/X and B/Y = the held item's own actions (see each item's script).
## Gripping an item that your other hand holds can work a part of it (pistol slide, revolver cylinder).

@export_range(0.0, 1.0) var grab_threshold := 0.7
@export_range(0.0, 1.0) var release_threshold := 0.35
@export_range(0.0, 1.0) var trigger_threshold := 0.6
## Thrown items get this much extra speed, so throwing feels less weak.
@export var throw_multiplier := 1.3
@export var hand_color := Color(0.95, 0.76, 0.62)
## Hand colour when something can be grabbed.
@export var highlight_color := Color(0.55, 0.85, 1.0)
## Outline drawn around the item this hand is about to grab.
@export var outline_color := Color(0.2, 0.55, 1.0)

const SAMPLE_COUNT := 6
## A bare hand moving this fast (m/s) into a ragdoll's arm punches it.
const PUNCH_SPEED := 2.5
const PUNCH_DAMAGE := 5.0
## Inverted hull: the back faces pushed out along their normals show as a rim around the item.
const OUTLINE_SHADER := "
shader_type spatial;
render_mode cull_front, unshaded;
uniform vec4 outline_color : source_color = vec4(0.2, 0.55, 1.0, 1.0);
uniform float thickness = 0.012;

void vertex() {
	VERTEX += NORMAL * thickness;
}

void fragment() {
	ALBEDO = outline_color.rgb;
}
"

@onready var hold_point: Node3D = $HoldPoint
@onready var hand_mesh: MeshInstance3D = $HoldPoint/HandMesh
@onready var grab_area: Area3D = $HoldPoint/GrabArea

## The item in this hand.
var held: Grabbable = null
## An item held by the other hand that this hand is working (e.g. pulling the slide).
var manipulating: Grabbable = null
var linear_velocity := Vector3.ZERO
var angular_velocity := Vector3.ZERO

var _grip_down := false
var _trigger_down := false
var _ax_down := false
var _ax_combo := false
var _ax_time := 0.0
var _by_down := false
var _samples: Array = []
var _punch_cooldown := 0.0
var _material: StandardMaterial3D
var _outline_material: ShaderMaterial
var _outlined: Grabbable = null


func _ready() -> void:
	_material = StandardMaterial3D.new()
	_material.albedo_color = hand_color
	_material.roughness = 0.6
	hand_mesh.material_override = _material
	var shader := Shader.new()
	shader.code = OUTLINE_SHADER
	_outline_material = ShaderMaterial.new()
	_outline_material.shader = shader
	_outline_material.set_shader_parameter("outline_color", outline_color)


## Where held items are attached.
func get_hold_transform() -> Transform3D:
	return hold_point.global_transform


## Vibrate the controller.
func pulse(strength := 0.5, duration := 0.05) -> void:
	trigger_haptic_pulse("haptic", 0.0, strength, duration, 0.0)


## Called by an item when it is taken out of this hand (by the other hand, a magazine well, a reset...).
func force_release() -> void:
	held = null
	hand_mesh.visible = true


# --- Direct controls, used by PC mode ---

## True in PC mode, where the hand is moved by the mouse instead of a controller.
var desktop_mode := false


func grab_item(item: Grabbable) -> void:
	if held or item == null:
		return
	var target := item.get_grab_target(self)
	if target == null:
		return
	held = target
	target.grab(self)
	hand_mesh.visible = false


func drop(velocity := Vector3.ZERO) -> void:
	if held == null:
		return
	var item := held
	force_release()
	item.release(velocity, Vector3.ZERO)


func trigger_press() -> void:
	if held:
		held.on_trigger_pressed(self)


func trigger_release() -> void:
	if held:
		held.on_trigger_released(self)


## Whether A / X is down on this hand (used for the jetpack's two-button thrust).
func is_ax_down() -> bool:
	return _ax_down


func _other_hand_ax() -> bool:
	for sibling in get_parent().get_children():
		if sibling != self and sibling is VRHand and (sibling as VRHand).is_ax_down():
			return true
	return false


func press_ax() -> void:
	if held:
		held.on_button_ax(self)


func press_by() -> void:
	if held:
		held.on_button_by(self)


func _physics_process(delta: float) -> void:
	_track_motion(delta)
	_punch_cooldown = maxf(_punch_cooldown - delta, 0.0)
	if held == null and manipulating == null and _punch_cooldown <= 0.0:
		_try_punch()
	if held != null and not is_instance_valid(held):
		force_release()
	if manipulating != null:
		if not is_instance_valid(manipulating) or not manipulating.is_held():
			_end_manipulation()
		else:
			manipulating.update_secondary_grab(self)

	var grip := get_float("grip")
	if not _grip_down and grip >= grab_threshold:
		_grip_down = true
		_try_grab()
	elif _grip_down and grip <= release_threshold:
		_grip_down = false
		_release()

	var trigger := get_float("trigger")
	if not _trigger_down and trigger >= trigger_threshold:
		_trigger_down = true
		if held:
			held.on_trigger_pressed(self)
	elif _trigger_down and trigger <= trigger_threshold * 0.5:
		_trigger_down = false
		if held:
			held.on_trigger_released(self)

	var ax := is_button_pressed("ax_button")
	if get_tree().get_first_node_in_group("worn_jetpack") != null:
		# Jetpack on: X + A together fly. A single A / X still works, on release.
		if ax and not _ax_down:
			_ax_combo = false
			_ax_time = 0.0
		if ax:
			_ax_time += delta
			if _other_hand_ax():
				_ax_combo = true
		elif _ax_down and not _ax_combo and _ax_time < 0.5 and held:
			held.on_button_ax(self)
	elif ax and not _ax_down and held:
		held.on_button_ax(self)
	_ax_down = ax
	var by := is_button_pressed("by_button")
	if by and not _by_down and held:
		held.on_button_by(self)
	_by_down = by

	var target: Grabbable = _find_nearest() if held == null and manipulating == null else null
	_set_outlined(target)
	_material.albedo_color = highlight_color if target != null else hand_color


## A fast swing of an empty hand into a ragdoll's arm or forearm hits it. Counts toward knocking a
## weapon out of its hand.
func _try_punch() -> void:
	if linear_velocity.length() < PUNCH_SPEED:
		return
	for body in grab_area.get_overlapping_bodies():
		var part := body as RagdollPart
		if part == null or (part.region != "arm" and part.region != "forearm") or part.is_held():
			continue
		_punch_cooldown = 0.4
		part.take_damage(PUNCH_DAMAGE, hold_point.global_position, linear_velocity.normalized(),
				linear_velocity.length() * 0.5, self)
		pulse(0.3, 0.04)
		return


## Outlines the item this hand would grab. A second hand on the same item keeps it outlined.
func _set_outlined(item: Grabbable) -> void:
	var previous: Grabbable = _outlined if is_instance_valid(_outlined) else null
	if item == previous:
		return
	_outlined = item
	if previous and not _outlined_by_other_hand(previous):
		_show_outline(previous, false)
	if item:
		_show_outline(item, true)


func _outlined_by_other_hand(item: Grabbable) -> bool:
	for sibling in get_parent().get_children():
		if sibling != self and sibling is VRHand and is_same((sibling as VRHand)._outlined, item):
			return true
	return false


func _show_outline(item: Grabbable, on: bool) -> void:
	for node in item.find_children("*", "MeshInstance3D", true, false):
		(node as MeshInstance3D).material_overlay = _outline_material if on else null


func _find_nearest() -> Grabbable:
	var best: Grabbable = null
	var best_distance := INF
	for body in grab_area.get_overlapping_bodies():
		var item := body as Grabbable
		if item == null or item == held:
			continue
		var distance := item.global_position.distance_to(hold_point.global_position)
		# Attachments on a gun only come off when you grab right at them.
		if item is Attachment and (item as Attachment).mounted_gun != null and distance > 0.06:
			continue
		if distance < best_distance:
			best_distance = distance
			best = item
	return best


func _try_grab() -> void:
	if held or manipulating:
		return
	var item := _find_nearest()
	# Bandolier pouches: take a round or magazine out.
	var pouch := _find_pouch()
	var pouch_first := pouch != null and (item == null or item is Bandolier \
			or pouch.global_position.distance_to(hold_point.global_position) < item.global_position.distance_to(hold_point.global_position))
	if pouch_first:
		var taken := pouch.take()
		if taken:
			grab_item(taken)
			pulse(0.3, 0.04)
			return
	if item == null:
		return
	if item.is_held() and item.held_by != self and item.try_secondary_grab(self):
		manipulating = item
		pulse(0.3, 0.04)
		return
	grab_item(item)
	if held:
		pulse(0.3, 0.04)


func _release() -> void:
	if manipulating:
		_end_manipulation()
		return
	if held == null:
		return
	var item := held
	force_release()
	item.release(linear_velocity * throw_multiplier, angular_velocity)


func _end_manipulation() -> void:
	var item := manipulating
	manipulating = null
	if is_instance_valid(item):
		item.end_secondary_grab(self)


## Remembers the last few hand positions so we know how fast the hand moves when throwing.
func _track_motion(delta: float) -> void:
	_samples.append([hold_point.global_position, hold_point.global_basis, delta])
	if _samples.size() > SAMPLE_COUNT:
		_samples.pop_front()
	if _samples.size() < 2:
		return
	var total_time := 0.0
	for i in range(1, _samples.size()):
		total_time += float(_samples[i][2])
	if total_time <= 0.0:
		return
	var first: Array = _samples[0]
	var last: Array = _samples[-1]
	var first_pos: Vector3 = first[0]
	var last_pos: Vector3 = last[0]
	var first_basis: Basis = first[1]
	var last_basis: Basis = last[1]
	linear_velocity = (last_pos - first_pos) / total_time

	var turn := (last_basis * first_basis.inverse()).get_rotation_quaternion()
	if turn.w < 0.0:
		turn = -turn
	var angle := turn.get_angle()
	angular_velocity = turn.get_axis() * (angle / total_time) if angle > 0.0001 else Vector3.ZERO


func _find_pouch() -> AmmoPouch:
	var best: AmmoPouch = null
	var best_distance := AmmoPouch.TAKE_DISTANCE
	for node in get_tree().get_nodes_in_group("ammo_pouch"):
		var pouch := node as AmmoPouch
		if not pouch.has_content():
			continue
		var distance := pouch.global_position.distance_to(hold_point.global_position)
		if distance < best_distance:
			best = pouch
			best_distance = distance
	return best
