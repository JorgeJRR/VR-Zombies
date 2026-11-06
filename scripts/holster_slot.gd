class_name HolsterSlot
extends Node3D
## A spot on the player's body to store an item. Let go of an item close to it to holster it,
## grab it again to draw it. Items hang with their -Z axis along this node's -Z.

@export var radius := 0.16

var item: Grabbable = null

@onready var hint: Node3D = get_node_or_null("Hint")


func _ready() -> void:
	add_to_group("holster_slot")


func set_hint_visible(on: bool) -> void:
	if hint:
		hint.visible = on and item == null


func _physics_process(_delta: float) -> void:
	if item != null and not is_instance_valid(item):
		item = null
