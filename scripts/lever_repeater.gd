class_name LeverRepeater
extends MagazineGun
## Tube-fed repeater. Cycle the lever with B / Y after each shot.

@export var caliber := "556"
@export_range(1, 12) var tube_capacity := 8
@export_range(0, 12) var start_tube_rounds := 7

@onready var loading_port: Node3D = $LoadingPort
@onready var lever: Node3D = $Model/Lever

var tube_rounds := 0
var _lever_rest := Vector3.ZERO


func _ready() -> void:
	super._ready()
	tube_rounds = clampi(start_tube_rounds, 0, tube_capacity)
	_lever_rest = lever.rotation
	_feed()
	_refresh()


func try_accept_magazine(_mag: Magazine) -> bool:
	return false


func try_accept_cartridge(cartridge: Cartridge) -> bool:
	if cartridge.spent or cartridge.caliber != caliber or tube_rounds >= tube_capacity:
		return false
	var port := loading_port.global_position
	if cartridge.get_tip_position().distance_to(port) > 0.05 \
			and cartridge.global_position.distance_to(port) > 0.05:
		return false
	tube_rounds += 1
	var hand := cartridge.held_by
	cartridge.consume()
	Sfx.play_at(self, Sfx.insert_round(), 0.0, 0.08)
	if hand:
		hand.pulse(0.3, 0.03)
	_refresh()
	return true


func get_insert_target(item: Grabbable) -> Variant:
	if not item is Cartridge or (item as Cartridge).spent \
			or (item as Cartridge).caliber != caliber or tube_rounds >= tube_capacity:
		return null
	var cartridge := item as Cartridge
	return Transform3D(global_basis, loading_port.global_position - global_basis * Vector3(0, 0, -cartridge.tip_offset))


func _feed() -> void:
	if chamber == Chamber.EMPTY and tube_rounds > 0:
		tube_rounds -= 1
		chamber = Chamber.LIVE


func _update_visuals(delta: float) -> void:
	super._update_visuals(delta)
	var cycle := sin(PI * (1.0 - _rack_left / RACK_TIME)) if _rack_left > 0.0 else 0.0
	lever.rotation.x = _lever_rest.x + deg_to_rad(48.0) * cycle


func _refresh() -> void:
	super._refresh()
	if ammo_label:
		ammo_label.text = "%s+%d" % ["1" if chamber == Chamber.LIVE else "0", tube_rounds]
		ammo_label.modulate = Color.WHITE if chamber == Chamber.LIVE else Color(1, 0.35, 0.3)
