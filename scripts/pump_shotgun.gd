class_name PumpShotgun
extends Gun
## Pump-action shotgun with a tube magazine.
## Trigger: fire (a spread of pellets). The empty shell stays in the chamber until you pump.
## Other hand on the pump: hold it for two-handed aim, pull it back and push it forward to pump.
## B / Y: pump with one hand.
## Load: push shells one at a time into the loading port under the gun.

enum Chamber { EMPTY, LIVE, SPENT }

@export_group("Shotgun")
@export var caliber := "12ga"
@export var tube_capacity := 6
@export var start_tube := 6
## Start with a shell in the chamber (otherwise pump first).
@export var start_chambered := false
## How far the pump slides back (meters).
@export var pump_travel := 0.085
const BUTTON_PUMP_TIME := 0.35

@onready var pump: Node3D = $Model/Pump
@onready var loading_port: Node3D = $LoadingPort
@onready var ejection_port: Node3D = $EjectionPort
@onready var ammo_label: Label3D = get_node_or_null("AmmoLabel")

var tube := 0
var chamber := Chamber.EMPTY

var _pump_rest := Vector3.ZERO
var _pump_amount := 0.0
var _pump_grab_z := 0.0
var _pumped_back := false
var _button_pump_left := 0.0


func _ready() -> void:
	super._ready()
	add_to_group("cartridge_receiver")
	tube = clampi(start_tube, 0, tube_capacity)
	if start_chambered and tube > 0:
		tube -= 1
		chamber = Chamber.LIVE
	_pump_rest = pump.position
	_refresh()


func _pull_trigger(hand: VRHand) -> void:
	if _pump_amount > 0.1 or _button_pump_left > 0.0:
		return
	if chamber != Chamber.LIVE:
		Sfx.play_at(self, Sfx.dry_click(), -6.0)
		if hand:
			hand.pulse(0.15, 0.02)
		return
	chamber = Chamber.SPENT
	fire_round(hand)
	_refresh()


## B / Y: pump with one hand.
func on_button_by(hand: VRHand) -> void:
	if support_hand != null or _button_pump_left > 0.0:
		return
	_button_pump_left = BUTTON_PUMP_TIME
	_pump_back()
	get_tree().create_timer(BUTTON_PUMP_TIME * 0.5).timeout.connect(_pump_forward)
	if hand:
		hand.pulse(0.4, 0.05)


func try_accept_cartridge(shell: Cartridge) -> bool:
	if shell.caliber != caliber or tube >= tube_capacity or shell.spent:
		return false
	if shell.get_tip_position().distance_to(loading_port.global_position) > 0.05 \
			and shell.global_position.distance_to(loading_port.global_position) > 0.05:
		return false
	tube += 1
	var hand := shell.held_by
	shell.consume()
	Sfx.play_at(self, Sfx.shell_insert(), 0.0, 0.08)
	if hand:
		hand.pulse(0.3, 0.03)
	_refresh()
	return true


## Where a shell should be to slide into the loading port (used by PC mode).
func get_insert_target(item: Grabbable) -> Variant:
	if not item is Cartridge or (item as Cartridge).caliber != caliber or tube >= tube_capacity:
		return null
	var shell := item as Cartridge
	return Transform3D(global_basis, loading_port.global_position - global_basis * Vector3(0, 0, -shell.tip_offset))


func load_round_direct(round_caliber: String) -> bool:
	if round_caliber != caliber or tube >= tube_capacity:
		return false
	tube += 1
	Sfx.play_at(self, Sfx.shell_insert(), 0.0, 0.08)
	_refresh()
	return true


# --- Second hand on the pump ---

func try_secondary_grab(hand: VRHand) -> bool:
	if support_hand != null or fore_grip == null:
		return false
	var hand_pos := hand.get_hold_transform().origin
	if hand_pos.distance_to(pump.global_position) > 0.14:
		return false
	support_hand = hand
	_pump_grab_z = to_local(hand_pos).z - _pump_amount * pump_travel
	return true


func update_secondary_grab(hand: VRHand) -> void:
	if hand != support_hand:
		return
	var local_z := to_local(hand.get_hold_transform().origin).z
	_pump_amount = clampf((local_z - _pump_grab_z) / pump_travel, 0.0, 1.0)
	if _pump_amount > 0.9 and not _pumped_back:
		_pump_back()
		hand.pulse(0.45, 0.04)
	elif _pump_amount < 0.1 and _pumped_back:
		_pump_forward()
		hand.pulse(0.45, 0.04)


func end_secondary_grab(hand: VRHand) -> void:
	if hand != support_hand:
		return
	support_hand = null
	if _pumped_back:
		_pump_forward()
	_pump_amount = 0.0


# --- Internals ---

func _pump_back() -> void:
	_pumped_back = true
	if chamber != Chamber.EMPTY:
		var b := global_basis
		var velocity := hand_velocity() + b.x * randf_range(1.2, 1.8) + b.y * randf_range(0.8, 1.3)
		spawn_cartridge(Transform3D(b.rotated(b.y.normalized(), PI * 0.5), ejection_port.global_position), chamber == Chamber.SPENT, velocity)
		chamber = Chamber.EMPTY
	Sfx.play_at(self, Sfx.pump_back())
	_refresh()


func _pump_forward() -> void:
	if not _pumped_back:
		return
	_pumped_back = false
	if chamber == Chamber.EMPTY and tube > 0:
		tube -= 1
		chamber = Chamber.LIVE
	Sfx.play_at(self, Sfx.pump_forward())
	_refresh()


func _update_visuals(delta: float) -> void:
	var amount := _pump_amount
	if _button_pump_left > 0.0:
		_button_pump_left = maxf(_button_pump_left - delta, 0.0)
		amount = sin(PI * (1.0 - _button_pump_left / BUTTON_PUMP_TIME))
	pump.position = _pump_rest + Vector3(0, 0, pump_travel * amount)


func _refresh() -> void:
	if ammo_label:
		var in_chamber := 1 if chamber == Chamber.LIVE else 0
		ammo_label.text = "%d+%d" % [in_chamber, tube]
		ammo_label.modulate = Color(1, 1, 1) if in_chamber == 1 else Color(1, 0.35, 0.3)
