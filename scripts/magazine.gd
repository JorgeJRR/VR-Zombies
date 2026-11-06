class_name Magazine
extends Grabbable
## A pistol magazine.
## Push rounds into its top one by one to load it.
## Push its top into the bottom of a pistol grip to insert it.

## Which guns it fits (must match MagazineGun.magazine_kind).
@export var kind := "pistol"
## Which rounds it takes.
@export var caliber := "9mm"
@export var capacity := 15
@export var rounds := 15

@onready var top: Node3D = $Top
@onready var top_round: Node3D = $TopRound
@onready var count_label: Label3D = $CountLabel


func _ready() -> void:
	super._ready()
	add_to_group("cartridge_receiver")
	rounds = clampi(rounds, 0, capacity)
	_refresh()


func try_accept_cartridge(cartridge: Cartridge) -> bool:
	if rounds >= capacity or cartridge.spent or cartridge.caliber != caliber or not is_inside_tree():
		return false
	if cartridge.get_tip_position().distance_to(top.global_position) > 0.035 \
			and cartridge.global_position.distance_to(top.global_position) > 0.035:
		return false
	rounds += 1
	var hand := cartridge.held_by
	cartridge.consume()
	Sfx.play_at(self, Sfx.insert_round())
	if hand:
		hand.pulse(0.25, 0.03)
	if held_by:
		held_by.pulse(0.15, 0.02)
	_refresh()
	return true


## Where a round should be to slide into this magazine (used by PC mode).
func get_insert_target(item: Grabbable) -> Variant:
	if not item is Cartridge or rounds >= capacity or (item as Cartridge).caliber != caliber:
		return null
	return Transform3D(global_basis, top.global_position - global_basis * Vector3(0, 0, -(item as Cartridge).tip_offset))


## Adds a round without a physical cartridge (PC mode loading from a box).
func load_round_direct(round_caliber: String) -> bool:
	if rounds >= capacity or round_caliber != caliber:
		return false
	rounds += 1
	Sfx.play_at(self, Sfx.insert_round())
	_refresh()
	return true


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if held_by == null or is_queued_for_deletion():
		return
	for receiver in get_tree().get_nodes_in_group("magazine_receiver"):
		if receiver.call("try_accept_magazine", self):
			return


func _refresh() -> void:
	top_round.visible = rounds > 0
	count_label.text = str(rounds)
	count_label.modulate = Color(1, 1, 1) if rounds > 0 else Color(1, 0.35, 0.3)
