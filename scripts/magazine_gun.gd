class_name MagazineGun
extends Gun
## A magazine-fed gun with a chamber: pistol or rifle.
## Trigger: fire. The slide / bolt cycles on every shot and locks back when the magazine runs dry.
## B / Y: rack (chambers a round), or release a locked slide / bolt.
## A / X: magazine release, the magazine drops out.
## Other hand: grip the slide (pistol) or charging handle (rifle) and pull it back to rack by hand.
## Other hand on the ForeGrip (rifle): hold it with two hands for steadier aim.
## Insert a magazine by pushing its top into the magazine well (marker "MagWell").

const CYCLE_TIME := 0.09
const RACK_TIME := 0.3

enum Chamber { EMPTY, LIVE, SPENT }

@export_group("Magazine")
## Which magazines fit (must match Magazine.kind).
@export var magazine_kind := "pistol"
## Scene used for the magazine that drops out.
@export var magazine_scene: PackedScene = preload("res://scenes/items/magazine.tscn")
@export var start_with_magazine := true
@export var start_magazine_rounds := 15
@export var magazine_capacity := 15
## Start with a round already in the chamber (otherwise you rack it first).
@export var start_chambered := false
## How far the slide / bolt moves back (meters).
@export var slide_travel := 0.03
## How close the second hand must be to the slide / charging handle to grab it.
@export var rack_grab_distance := 0.09
## Bolt action: after every shot you work the bolt (B / Y, or pull it back with your other hand)
## to throw out the empty case and load the next round.
@export var manual_action := false

@onready var slide: Node3D = $Model/Slide
@onready var charging_handle: Node3D = get_node_or_null("Model/ChargingHandle")
@onready var magazine_visual: Node3D = $Model/Magazine
@onready var mag_well: Node3D = $MagWell
@onready var ejection_port: Node3D = $EjectionPort
@onready var slide_rear: Node3D = $SlideRear
@onready var ammo_label: Label3D = get_node_or_null("AmmoLabel")

var has_magazine := false
var magazine_rounds := 0
var chamber := Chamber.EMPTY
var slide_locked := false

var _slide_rest := Vector3.ZERO
var _handle_rest := Vector3.ZERO
var _cycle_left := 0.0
var _rack_left := 0.0
var _slide_hand: VRHand = null
var _hand_pull := 0.0
var _slide_grab_z := 0.0
var _racked_back := false


func _ready() -> void:
	super._ready()
	add_to_group("magazine_receiver")
	has_magazine = start_with_magazine
	magazine_rounds = clampi(start_magazine_rounds, 0, magazine_capacity)
	if start_chambered:
		_feed()
	_slide_rest = slide.position
	if charging_handle:
		_handle_rest = charging_handle.position
	_refresh()


func _pull_trigger(hand: VRHand) -> void:
	if slide_locked or _slide_hand != null:
		_trigger_held = false
		return
	if chamber != Chamber.LIVE:
		_trigger_held = false
		Sfx.play_at(self, Sfx.dry_click(), -6.0)
		if hand:
			hand.pulse(0.15, 0.02)
		return
	if manual_action:
		chamber = Chamber.SPENT
		fire_round(hand)
		_trigger_held = false
		_refresh()
		return
	chamber = Chamber.EMPTY
	fire_round(hand)
	_eject(true)
	_cycle_left = CYCLE_TIME
	_feed()
	if chamber == Chamber.EMPTY and has_magazine:
		slide_locked = true
	_refresh()


## A / X: drop the magazine.
func on_button_ax(hand: VRHand) -> void:
	if not has_magazine:
		return
	has_magazine = false
	var mag := magazine_scene.instantiate() as Magazine
	mag.capacity = magazine_capacity
	mag.rounds = magazine_rounds
	magazine_rounds = 0
	var where := mag_well.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, -0.07, 0))
	Grabbable.add_to_world(mag, where, hand_velocity() - mag_well.global_basis.y * 0.8, self)
	mag.add_collision_exception_with(self)
	Sfx.play_at(self, Sfx.mag_out())
	if hand:
		hand.pulse(0.25, 0.04)
	_refresh()


## B / Y: rack the slide / bolt.
func on_button_by(hand: VRHand) -> void:
	if _slide_hand != null:
		return
	if slide_locked:
		slide_locked = false
		_feed()
		Sfx.play_at(self, Sfx.slide_forward())
	else:
		_eject_chambered_round()
		_feed()
		_rack_left = RACK_TIME
		Sfx.play_at(self, Sfx.rack())
	if hand:
		hand.pulse(0.35, 0.05)
	_refresh()


## Called by magazines held near the magazine well.
func try_accept_magazine(mag: Magazine) -> bool:
	if has_magazine or mag.kind != magazine_kind:
		return false
	if mag.top.global_position.distance_to(mag_well.global_position) > 0.045:
		return false
	if mag.global_basis.y.dot(mag_well.global_basis.y) < 0.6:
		return false
	has_magazine = true
	magazine_capacity = mag.capacity
	magazine_rounds = mag.rounds
	var mag_hand := mag.held_by
	mag.consume()
	Sfx.play_at(self, Sfx.mag_in())
	if mag_hand:
		mag_hand.pulse(0.5, 0.05)
	if held_by:
		held_by.pulse(0.3, 0.04)
	_refresh()
	return true


## Where a magazine should be to slide into the gun (used by PC mode).
func get_insert_target(item: Grabbable) -> Variant:
	if not item is Magazine or has_magazine or (item as Magazine).kind != magazine_kind:
		return null
	var target := mag_well.global_transform
	target.origin -= target.basis * (item as Magazine).top.position
	return target


# --- Second hand: rack the slide / charging handle, or hold the fore grip ---

func try_secondary_grab(hand: VRHand) -> bool:
	var hand_pos := hand.get_hold_transform().origin
	if _slide_hand == null and hand_pos.distance_to(slide_rear.global_position) < rack_grab_distance:
		_slide_hand = hand
		var start_pull := 1.0 if slide_locked else 0.0
		_racked_back = slide_locked
		slide_locked = false
		_hand_pull = start_pull
		_slide_grab_z = to_local(hand_pos).z - start_pull * slide_travel
		return true
	if fore_grip and support_hand == null and hand_pos.distance_to(fore_grip.global_position) < 0.15:
		support_hand = hand
		return true
	return false


func update_secondary_grab(hand: VRHand) -> void:
	if hand != _slide_hand:
		return
	var local_z := to_local(hand.get_hold_transform().origin).z
	_hand_pull = clampf((local_z - _slide_grab_z) / slide_travel, 0.0, 1.0)
	if _hand_pull > 0.9 and not _racked_back:
		_racked_back = true
		_eject_chambered_round()
		Sfx.play_at(self, Sfx.slide_back())
		hand.pulse(0.4, 0.04)
		_refresh()
	elif _hand_pull < 0.15 and _racked_back:
		_racked_back = false
		_feed()
		Sfx.play_at(self, Sfx.slide_forward())
		hand.pulse(0.4, 0.04)
		_refresh()


func end_secondary_grab(hand: VRHand) -> void:
	if hand == support_hand:
		support_hand = null
		return
	if hand != _slide_hand:
		return
	if _racked_back:
		_racked_back = false
		_feed()
		Sfx.play_at(self, Sfx.slide_forward())
	_slide_hand = null
	_hand_pull = 0.0
	_refresh()


# --- Internals ---

func _update_visuals(delta: float) -> void:
	_cycle_left = maxf(_cycle_left - delta, 0.0)
	_rack_left = maxf(_rack_left - delta, 0.0)
	var rack := sin(PI * (1.0 - _rack_left / RACK_TIME)) if _rack_left > 0.0 else 0.0
	var cycle := sin(PI * (1.0 - _cycle_left / CYCLE_TIME)) if _cycle_left > 0.0 else 0.0
	var amount := maxf(maxf(_hand_pull, rack), cycle)
	if slide_locked:
		amount = 1.0
	slide.position = _slide_rest + Vector3(0, 0, slide_travel * amount)
	if charging_handle:
		charging_handle.position = _handle_rest + Vector3(0, 0, slide_travel * maxf(_hand_pull, rack))


## Moves the next round from the magazine into the chamber.
func _feed() -> void:
	if chamber == Chamber.EMPTY and has_magazine and magazine_rounds > 0:
		magazine_rounds -= 1
		chamber = Chamber.LIVE


func _eject_chambered_round() -> void:
	if chamber != Chamber.EMPTY:
		var spent := chamber == Chamber.SPENT
		chamber = Chamber.EMPTY
		_eject(spent)


## Throws a round (or an empty casing after a shot) out of the ejection port.
func _eject(spent: bool) -> void:
	var b := global_basis
	var velocity := hand_velocity() + b.x * randf_range(1.4, 2.0) + b.y * randf_range(1.0, 1.6) + b.z * 0.3
	spawn_cartridge(Transform3D(b.rotated(b.y.normalized(), PI * 0.5), ejection_port.global_position), spent, velocity)


func _refresh() -> void:
	magazine_visual.visible = has_magazine
	if ammo_label:
		var in_chamber := 1 if chamber == Chamber.LIVE else 0
		ammo_label.text = "%d+%s" % [in_chamber, str(magazine_rounds) if has_magazine else "-"]
		ammo_label.modulate = Color(1, 1, 1) if in_chamber == 1 else Color(1, 0.35, 0.3)
