class_name Holsters
extends Node3D
## Keeps the holster slots at the player's waist, turning with the direction you look.
## Slots light up while you hold something you could holster.
## When a bandolier is worn in the left hip slot, five ammo pouches appear across your belly.

## How the back slot is turned: items hang diagonally, barrel up over your right shoulder.
const BACK_SLOT_ROTATION := Vector3(80.0, 0.0, 30.0)

## Waist height as a fraction of your head height.
@export var waist_height := 0.58
## How quickly the holsters turn to follow your view.
@export var turn_speed := 6.0

@onready var player: XRPlayer = get_parent()

var slots: Array[HolsterSlot] = []
var pouches: Array[AmmoPouch] = []
var _yaw := 0.0
var _belt: MeshInstance3D


func _ready() -> void:
	top_level = true
	# Move before the items that hang on the slots.
	process_physics_priority = -5
	_add_back_slot()
	for child in get_children():
		if child is HolsterSlot:
			slots.append(child)
	_build_bandolier_pouches()


## The military vest, if you're wearing one (it takes the chest slot).
func worn_vest() -> MilitaryVest:
	var slot := get_node_or_null("Chest") as HolsterSlot
	if slot and is_instance_valid(slot.item) and slot.item is MilitaryVest:
		return slot.item as MilitaryVest
	return null


func worn_bandolier() -> Bandolier:
	for slot in slots:
		# The item may have just been deleted (game modes clear their gear when you leave).
		if is_instance_valid(slot.item) and slot.item is Bandolier:
			return slot.item as Bandolier
	return null


func _physics_process(delta: float) -> void:
	var camera := player.camera
	var forward := -camera.global_basis.z
	forward.y = 0.0
	if forward.length_squared() > 0.001:
		var target_yaw := atan2(-forward.x, -forward.z)
		_yaw = lerp_angle(_yaw, target_yaw, 1.0 - exp(-turn_speed * delta))
	var head := camera.global_position
	var waist_y := player.global_position.y + camera.position.y * waist_height
	global_transform = Transform3D(Basis(Vector3.UP, _yaw), Vector3(head.x, waist_y, head.z))

	var holding := not player.desktop_mode and (player.left_hand.held != null or player.right_hand.held != null)
	for slot in slots:
		slot.set_hint_visible(holding)

	var bandolier := worn_bandolier()
	_belt.visible = bandolier != null
	for pouch in pouches:
		pouch.bandolier = bandolier
		pouch.visible = bandolier != null


## A slot behind your shoulders for rifles (and the jetpack). Reach over your shoulder and
## let go to put something there; reach back and grab to take it.
func _add_back_slot() -> void:
	if get_node_or_null("Back"):
		return
	var slot := HolsterSlot.new()
	slot.name = "Back"
	slot.radius = 0.28
	slot.position = Vector3(0.0, 0.32, 0.17)
	slot.rotation_degrees = BACK_SLOT_ROTATION
	var chest_hint := get_node_or_null("Chest/Hint") as MeshInstance3D
	if chest_hint:
		var hint := chest_hint.duplicate() as MeshInstance3D
		hint.name = "Hint"
		hint.visible = false
		slot.add_child(hint)
	add_child(slot)


func _build_bandolier_pouches() -> void:
	var leather := StandardMaterial3D.new()
	leather.albedo_color = Color(0.25, 0.16, 0.08)
	leather.roughness = 0.9
	var belt_mesh := BoxMesh.new()
	belt_mesh.size = Vector3(0.44, 0.05, 0.02)
	belt_mesh.material = leather
	_belt = MeshInstance3D.new()
	_belt.mesh = belt_mesh
	_belt.position = Vector3(0, 0.1, -0.16)
	_belt.visible = false
	add_child(_belt)
	for i in Bandolier.POUCHES:
		var x := (i - (Bandolier.POUCHES - 1) * 0.5) * 0.085
		var pouch := AmmoPouch.new()
		pouch.index = i
		pouch.position = Vector3(x, 0.1, -0.18 + absf(x) * 0.35)
		pouch.rotation.y = -x * 2.0
		pouch.visible = false
		add_child(pouch)
		pouches.append(pouch)
