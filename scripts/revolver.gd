class_name Revolver
extends Gun
## A revolver with six chambers you load one round at a time.
##
## SWING_OUT (modern double-action revolver):
##   A / X: swing the cylinder out / back in. Flicking your wrist also closes it.
##   While open: push rounds into the chambers, B / Y (or swipe with your other hand) spins the cylinder,
##   pointing the gun up or pulling the trigger ejects all rounds and casings.
##   Closed: trigger turns the cylinder and fires. B / Y cocks the hammer.
##
## LOADING_GATE (western single-action revolver):
##   B / Y: cock the hammer (needed before every shot).
##   A / X: open / close the loading gate on the right side.
##   While the gate is open: B / Y turns the cylinder one chamber, push a round into the chamber
##   at the gate, trigger ejects the round at the gate.

enum Chamber { EMPTY, LIVE, SPENT }
enum Loading { SWING_OUT, LOADING_GATE }

@export_group("Revolver")
@export var loading_style := Loading.SWING_OUT
## Double action: the trigger cocks the hammer itself. Single action: cock it with B / Y first.
@export var double_action := true
@export var chamber_count := 6
@export var start_loaded := true
## Distance from the cylinder's centre to each chamber.
@export var chamber_radius := 0.012
## Where the back face of the cylinder is (local Z of the Cylinder node).
@export var chamber_rear_z := 0.0245
@export var open_angle_deg := 80.0
## Which rounds fit.
@export var caliber := "9mm"

@onready var crane: Node3D = $Model/Crane
@onready var cylinder: Node3D = $Model/Crane/Cylinder
@onready var hammer: Node3D = get_node_or_null("Model/Hammer")
@onready var gate: Node3D = get_node_or_null("Model/Gate")

var chambers: Array[int] = []
var is_open := false
var cocked := false

var _step := 0.0
var _cyl_angle := 0.0
var _cyl_visual := 0.0
var _spinning := false
var _spin_velocity := 0.0
var _spin_hand: VRHand = null
var _spin_prev_angle := 0.0
var _last_tick_index := 0
var _open_time := 0.0
var _rims: Array[MeshInstance3D] = []

static var _live_material: StandardMaterial3D
static var _spent_material: StandardMaterial3D
static var _hole_disc_material: StandardMaterial3D


func _ready() -> void:
	super._ready()
	add_to_group("cartridge_receiver")
	_step = TAU / chamber_count
	for i in chamber_count:
		chambers.append(Chamber.LIVE if start_loaded else Chamber.EMPTY)
	_build_chamber_visuals()
	_refresh_rims()


func _pull_trigger(hand: VRHand) -> void:
	if is_open:
		if loading_style == Loading.SWING_OUT:
			eject_all()
		else:
			_eject_chamber(gate_index())
		return
	if not cocked:
		if not double_action:
			return
		_advance()
	cocked = false
	var i := top_index()
	if chambers[i] == Chamber.LIVE:
		chambers[i] = Chamber.SPENT
		fire_round(hand)
	else:
		Sfx.play_at(self, Sfx.dry_click(), -6.0)
		if hand:
			hand.pulse(0.15, 0.02)
	_refresh_rims()


## A / X: open or close the cylinder (or the loading gate).
func on_button_ax(hand: VRHand) -> void:
	_set_open(not is_open)
	if hand:
		hand.pulse(0.3, 0.04)


## B / Y: spin / turn the cylinder when open, cock the hammer when closed.
func on_button_by(hand: VRHand) -> void:
	if is_open:
		if loading_style == Loading.SWING_OUT:
			_spinning = true
			_spin_velocity = randf_range(14.0, 24.0)
		else:
			_advance()
			Sfx.play_at(self, Sfx.cylinder_tick())
	elif not cocked:
		cocked = true
		_advance()
		Sfx.play_at(self, Sfx.hammer_cock())
		if hand:
			hand.pulse(0.25, 0.03)


## Called by rounds held near the open cylinder.
func try_accept_cartridge(cartridge: Cartridge) -> bool:
	if not is_open or _spinning or cartridge.caliber != caliber:
		return false
	var candidates: Array[int] = []
	if loading_style == Loading.SWING_OUT:
		candidates.assign(range(chamber_count))
	else:
		candidates.append(gate_index())
	var tip := cartridge.get_tip_position()
	var best := -1
	var best_distance := 0.025
	for i in candidates:
		if chambers[i] != Chamber.EMPTY:
			continue
		var distance := tip.distance_to(_rims[i].global_position)
		if distance < best_distance:
			best = i
			best_distance = distance
	if best < 0:
		return false
	chambers[best] = Chamber.SPENT if cartridge.spent else Chamber.LIVE
	var hand := cartridge.held_by
	cartridge.consume()
	Sfx.play_at(self, Sfx.insert_round())
	if hand:
		hand.pulse(0.3, 0.03)
	_refresh_rims()
	return true


## Where a round should be to slide into the next empty chamber (used by PC mode).
func get_insert_target(item: Grabbable) -> Variant:
	if not item is Cartridge or not is_open or _spinning or (item as Cartridge).caliber != caliber:
		return null
	var i := _first_loadable_chamber()
	if i < 0:
		return null
	return Transform3D(global_basis, _rims[i].global_position - global_basis * Vector3(0, 0, -0.014))


## Loads the next empty chamber without a physical cartridge (PC mode loading from a box).
func load_round_direct(round_caliber: String) -> bool:
	if not is_open or _spinning or round_caliber != caliber:
		return false
	var i := _first_loadable_chamber()
	if i < 0:
		if loading_style == Loading.LOADING_GATE:
			_advance()
		return false
	chambers[i] = Chamber.LIVE
	Sfx.play_at(self, Sfx.insert_round())
	if loading_style == Loading.LOADING_GATE:
		_advance()
	_refresh_rims()
	return true


func _first_loadable_chamber() -> int:
	if loading_style == Loading.LOADING_GATE:
		return gate_index() if chambers[gate_index()] == Chamber.EMPTY else -1
	for offset in chamber_count:
		var i := (top_index() + offset) % chamber_count
		if chambers[i] == Chamber.EMPTY:
			return i
	return -1


func eject_all() -> void:
	for i in chamber_count:
		_eject_chamber(i)


## The chamber lined up with the barrel.
func top_index() -> int:
	return posmod(roundi(-_cyl_angle / _step), chamber_count)


## The chamber you can reach through the loading gate.
func gate_index() -> int:
	return posmod(top_index() + 2, chamber_count)


# --- Spinning the open cylinder with the other hand ---

func try_secondary_grab(hand: VRHand) -> bool:
	if not is_open or loading_style != Loading.SWING_OUT or _spin_hand != null:
		return false
	if hand.get_hold_transform().origin.distance_to(cylinder.global_position) > 0.08:
		return false
	_spin_hand = hand
	_spin_prev_angle = _hand_angle(hand)
	_spinning = true
	_spin_velocity = 0.0
	return true


func update_secondary_grab(hand: VRHand) -> void:
	var angle := _hand_angle(hand)
	var change := wrapf(angle - _spin_prev_angle, -PI, PI)
	_spin_prev_angle = angle
	_cyl_angle += change
	var dt := get_physics_process_delta_time()
	_spin_velocity = clampf(lerpf(_spin_velocity, change / dt, 0.5), -40.0, 40.0)
	_tick_if_turned()


func end_secondary_grab(_hand: VRHand) -> void:
	_spin_hand = null
	if absf(_spin_velocity) < 2.0:
		_stop_spin()


# --- Internals ---

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _spinning and _spin_hand == null:
		_cyl_angle += _spin_velocity * delta
		_spin_velocity *= exp(-1.0 * delta)
		_tick_if_turned()
		if absf(_spin_velocity) < 1.5:
			_stop_spin()

	if is_open:
		_open_time += delta
		if loading_style == Loading.SWING_OUT and held_by:
			# Flick your wrist to snap the cylinder shut.
			var roll := held_by.angular_velocity.dot(global_basis.z)
			if absf(roll) > 9.0 and _open_time > 0.3:
				_set_open(false)
			# Point the gun up to dump the rounds out.
			elif (-global_basis.z).y > 0.8:
				eject_all()


func _update_visuals(delta: float) -> void:
	if _spinning:
		_cyl_visual = _cyl_angle
	else:
		_cyl_visual = lerpf(_cyl_visual, _cyl_angle, 1.0 - exp(-30.0 * delta))
	cylinder.rotation.z = -_cyl_visual
	if hammer:
		hammer.rotation.x = lerpf(hammer.rotation.x, 0.6 if cocked else 0.0, 1.0 - exp(-40.0 * delta))


func _set_open(open: bool) -> void:
	if open == is_open:
		return
	if _spinning:
		_stop_spin()
	is_open = open
	_open_time = 0.0
	cocked = false
	if loading_style == Loading.SWING_OUT:
		create_tween().tween_property(crane, "rotation:z", deg_to_rad(open_angle_deg) if open else 0.0, 0.12)
		Sfx.play_at(self, Sfx.cylinder_open() if open else Sfx.cylinder_close())
	else:
		if gate:
			create_tween().tween_property(gate, "rotation:z", deg_to_rad(-80.0) if open else 0.0, 0.1)
		Sfx.play_at(self, Sfx.cylinder_tick(), 3.0)


## Turns the cylinder to the next chamber.
func _advance() -> void:
	_cyl_angle = roundf(_cyl_angle / _step) * _step - _step
	_last_tick_index = top_index()


func _stop_spin() -> void:
	_spinning = false
	_spin_velocity = 0.0
	_cyl_angle = roundf(_cyl_angle / _step) * _step
	_last_tick_index = top_index()
	Sfx.play_at(self, Sfx.cylinder_tick(), 2.0)


func _tick_if_turned() -> void:
	var index := top_index()
	if index != _last_tick_index:
		_last_tick_index = index
		Sfx.play_at(self, Sfx.cylinder_tick(), -4.0)


func _hand_angle(hand: VRHand) -> float:
	var offset := hand.get_hold_transform().origin - cylinder.global_position
	return atan2(offset.dot(crane.global_basis.x), offset.dot(crane.global_basis.y))


func _eject_chamber(i: int) -> void:
	if chambers[i] == Chamber.EMPTY:
		return
	var spent := chambers[i] == Chamber.SPENT
	chambers[i] = Chamber.EMPTY
	var where := Transform3D(global_basis, _rims[i].global_position + global_basis.z * 0.016)
	spawn_cartridge(where, spent, hand_velocity() + global_basis.z * 0.8)
	_refresh_rims()


func _build_chamber_visuals() -> void:
	_make_materials()
	var hole_mesh := CylinderMesh.new()
	hole_mesh.top_radius = 0.0052
	hole_mesh.bottom_radius = 0.0052
	hole_mesh.height = 0.001
	hole_mesh.radial_segments = 10
	hole_mesh.rings = 1
	var rim_mesh := CylinderMesh.new()
	rim_mesh.top_radius = 0.0058
	rim_mesh.bottom_radius = 0.0058
	rim_mesh.height = 0.0016
	rim_mesh.radial_segments = 10
	rim_mesh.rings = 1
	var facing := Basis(Vector3.RIGHT, PI * 0.5)
	for i in chamber_count:
		var angle := i * _step
		var spot := Vector3(sin(angle) * chamber_radius, cos(angle) * chamber_radius, chamber_rear_z)
		var hole := MeshInstance3D.new()
		hole.mesh = hole_mesh
		hole.material_override = _hole_disc_material
		hole.transform = Transform3D(facing, spot + Vector3(0, 0, 0.0003))
		cylinder.add_child(hole)
		var rim := MeshInstance3D.new()
		rim.mesh = rim_mesh
		rim.transform = Transform3D(facing, spot + Vector3(0, 0, 0.0009))
		cylinder.add_child(rim)
		_rims.append(rim)


func _refresh_rims() -> void:
	for i in chamber_count:
		_rims[i].visible = chambers[i] != Chamber.EMPTY
		_rims[i].material_override = _live_material if chambers[i] == Chamber.LIVE else _spent_material


static func _make_materials() -> void:
	if _live_material:
		return
	_live_material = StandardMaterial3D.new()
	_live_material.albedo_color = Color(0.85, 0.65, 0.25)
	_live_material.metallic = 0.8
	_live_material.roughness = 0.3
	_spent_material = StandardMaterial3D.new()
	_spent_material.albedo_color = Color(0.45, 0.33, 0.15)
	_spent_material.metallic = 0.6
	_spent_material.roughness = 0.6
	_hole_disc_material = StandardMaterial3D.new()
	_hole_disc_material.albedo_color = Color(0.02, 0.02, 0.02)
