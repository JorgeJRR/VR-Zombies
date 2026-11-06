class_name Bandolier
extends Grabbable
## An ammo belt. It only fits your LEFT hip slot (it takes that slot).
## While worn, five pouches appear across your belly (see ammo_pouch.gd):
## each pouch holds a stack of loose rounds of one caliber, or one magazine.
## Take it off by grabbing it at your left hip; what's inside stays in it.

const POUCHES := 5

## What each pouch holds (null = empty). Managed by AmmoPouch.
var contents: Array = []

@onready var model: Node3D = $Model


func _ready() -> void:
	super._ready()
	holster_slot_name = "LeftHip"
	contents.resize(POUCHES)


func is_worn() -> bool:
	return holstered_in != null


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	# When worn, the pouches on your body show it instead.
	model.visible = not is_worn()
