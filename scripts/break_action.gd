class_name BreakActionShotgun
extends Gun
## Double-barrel break-action shotgun (sawed-off).
## A / X: break it open (fired shells pop out) or snap it shut. Flicking the gun upward also closes it.
## While open: push shells into the barrels. Point the muzzle up to dump the unfired shells too.
## Trigger: fire one barrel (right first, then left).
## B / Y: fire both barrels at once.

enum Chamber { EMPTY, LIVE, SPENT }

@export_group("Break action")
@export var caliber := "12ga"
@export var start_loaded := true
@export var open_angle_deg := -35.0

@onready var barrels: Node3D = $Model/Barrels
@onready var chamber_spots: Array[Node3D] = [$Model/Barrels/ChamberRight, $Model/Barrels/ChamberLeft]

var chambers: Array[int] = []
var is_open := false

var _open_time := 0.0
var _rims: Array[MeshInstance3D] = []

static var _live_material: StandardMaterial3D
static var _spent_material: StandardMaterial3D


func _ready() -> void:
	super._ready()
	add_to_group("cartridge_receiver")
	for i in 2:
		chambers.append(Chamber.LIVE if start_loaded else Chamber.EMPTY)
	_build_rims()
	_refresh()


func _pull_trigger(hand: VRHand) -> void:
	if is_open:
		return
	var i := chambers.find(Chamber.LIVE)
	if i < 0:
		Sfx.play_at(self, Sfx.dry_click(), -6.0)
		if hand:
			hand.pulse(0.15, 0.02)
		return
	chambers[i] = Chamber.SPENT
	fire_round(hand)
	_refresh()


## B / Y: both barrels at once.
func on_button_by(hand: VRHand) -> void:
	if is_open or _cooldown > 0.0:
		return
	var live := chambers.count(Chamber.LIVE)
	if live == 0:
		Sfx.play_at(self, Sfx.dry_click(), -6.0)
		return
	_cooldown = fire_interval
	for i in 2:
		if chambers[i] == Chamber.LIVE:
			chambers[i] = Chamber.SPENT
	fire_round(hand, float(live))
	_refresh()


## A / X: open or close.
func on_button_ax(hand: VRHand) -> void:
	_set_open(not is_open)
	if hand:
		hand.pulse(0.35, 0.04)


func try_accept_cartridge(shell: Cartridge) -> bool:
	if not is_open or shell.caliber != caliber:
		return false
	var tip := shell.get_tip_position()
	var best := -1
	var best_distance := 0.04
	for i in 2:
		if chambers[i] != Chamber.EMPTY:
			continue
		var distance := tip.distance_to(chamber_spots[i].global_position)
		if distance < best_distance:
			best = i
			best_distance = distance
	if best < 0:
		return false
	chambers[best] = Chamber.SPENT if shell.spent else Chamber.LIVE
	var hand := shell.held_by
	shell.consume()
	Sfx.play_at(self, Sfx.shell_insert(), 0.0, 0.08)
	if hand:
		hand.pulse(0.3, 0.03)
	_refresh()
	return true


## Where a shell should be to slide into the next empty barrel (used by PC mode).
func get_insert_target(item: Grabbable) -> Variant:
	if not item is Cartridge or not is_open or (item as Cartridge).caliber != caliber:
		return null
	var i := chambers.find(Chamber.EMPTY)
	if i < 0:
		return null
	var shell := item as Cartridge
	var b := chamber_spots[i].global_basis
	return Transform3D(b, chamber_spots[i].global_position - b * Vector3(0, 0, -shell.tip_offset))


func load_round_direct(round_caliber: String) -> bool:
	if not is_open or round_caliber != caliber:
		return false
	var i := chambers.find(Chamber.EMPTY)
	if i < 0:
		return false
	chambers[i] = Chamber.LIVE
	Sfx.play_at(self, Sfx.shell_insert(), 0.0, 0.08)
	_refresh()
	return true


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not is_open:
		return
	_open_time += delta
	if held_by:
		# Flick the gun upward to snap it shut.
		var pitch := held_by.angular_velocity.dot(global_basis.x)
		if pitch > 8.0 and _open_time > 0.3:
			_set_open(false)
		# Muzzle up: everything slides out of the barrels.
		elif (-global_basis.z).y > 0.75:
			for i in 2:
				_eject(i)


func _set_open(open: bool) -> void:
	if open == is_open:
		return
	if open:
		support_hand = null
	is_open = open
	_open_time = 0.0
	create_tween().tween_property(barrels, "rotation:x", deg_to_rad(open_angle_deg) if open else 0.0, 0.12)
	if open:
		Sfx.play_at(self, Sfx.break_open())
		# Ejectors kick out the fired shells.
		get_tree().create_timer(0.1).timeout.connect(func() -> void:
			for i in 2:
				if chambers[i] == Chamber.SPENT:
					_eject(i))
	else:
		Sfx.play_at(self, Sfx.break_close())


func _eject(i: int) -> void:
	if chambers[i] == Chamber.EMPTY:
		return
	var spent := chambers[i] == Chamber.SPENT
	chambers[i] = Chamber.EMPTY
	var spot := chamber_spots[i]
	var b := spot.global_basis
	var where := Transform3D(b, spot.global_position + b.z * 0.04)
	spawn_cartridge(where, spent, hand_velocity() + b.z * 2.2 + global_basis.y * 1.0)
	_refresh()


func _build_rims() -> void:
	if _live_material == null:
		_live_material = StandardMaterial3D.new()
		_live_material.albedo_color = Color(0.85, 0.65, 0.25)
		_live_material.metallic = 0.8
		_live_material.roughness = 0.3
		_spent_material = StandardMaterial3D.new()
		_spent_material.albedo_color = Color(0.5, 0.38, 0.18)
		_spent_material.metallic = 0.6
		_spent_material.roughness = 0.6
	var rim_mesh := CylinderMesh.new()
	rim_mesh.top_radius = 0.011
	rim_mesh.bottom_radius = 0.011
	rim_mesh.height = 0.002
	rim_mesh.radial_segments = 12
	rim_mesh.rings = 1
	for spot in chamber_spots:
		var rim := MeshInstance3D.new()
		rim.mesh = rim_mesh
		rim.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, -0.0005))
		spot.add_child(rim)
		_rims.append(rim)


func _refresh() -> void:
	for i in 2:
		_rims[i].visible = chambers[i] != Chamber.EMPTY
		_rims[i].material_override = _live_material if chambers[i] == Chamber.LIVE else _spent_material


# --- Second hand on the fore end (guns with a ForeGrip marker) ---

func try_secondary_grab(hand: VRHand) -> bool:
	if fore_grip == null or support_hand != null or is_open:
		return false
	if hand.get_hold_transform().origin.distance_to(fore_grip.global_position) > 0.15:
		return false
	support_hand = hand
	return true


func end_secondary_grab(hand: VRHand) -> void:
	if hand == support_hand:
		support_hand = null
