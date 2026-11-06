class_name AmmoBox
extends Grabbable
## A box of rounds or shells.
## While holding it: trigger, A / X or B / Y opens and closes the lid.
## When it's open: grip with your other hand (or reach in from above when it's on a table)
## to take out one round.

@export var round_scene: PackedScene = preload("res://scenes/items/cartridge.tscn")
## Must match the round_scene's caliber.
@export var caliber := "9mm"
@export var rounds := 20
@export var start_open := false

@export_group("Look inside")
@export var columns := 5
@export var rows := 4
@export var spacing := Vector2(0.02, 0.016)
## Radius and length of the rounds standing in the box.
@export var round_size := Vector2(0.0048, 0.028)
## Height of the centre of the standing rounds.
@export var round_y := -0.004
@export var round_color := Color(0.85, 0.65, 0.25)
@export var tip_color := Color(0.75, 0.42, 0.25)
## Plastic shotgun shells instead of brass.
@export var plastic_rounds := false

@onready var lid: Node3D = $Lid

var is_open := false
var _round_meshes: Array[Node3D] = []


func _ready() -> void:
	super._ready()
	_build_rounds()
	is_open = start_open
	lid.rotation.x = deg_to_rad(-110.0) if is_open else 0.0
	_refresh()


func on_trigger_pressed(hand: VRHand) -> void:
	toggle_lid(hand)


func on_button_ax(hand: VRHand) -> void:
	toggle_lid(hand)


func on_button_by(hand: VRHand) -> void:
	toggle_lid(hand)


func toggle_lid(hand: VRHand = null) -> void:
	is_open = not is_open
	create_tween().tween_property(lid, "rotation:x", deg_to_rad(-110.0) if is_open else 0.0, 0.15)
	Sfx.play_at(self, Sfx.box_lid())
	if hand:
		hand.pulse(0.2, 0.03)


func get_grab_target(hand: VRHand) -> Grabbable:
	if not is_open or rounds <= 0:
		return self
	var local := to_local(hand.get_hold_transform().origin)
	var from_above := local.y > 0.015 and absf(local.x) < 0.1 and absf(local.z) < 0.09
	if hand.desktop_mode:
		from_above = false
	if not (is_held() or from_above):
		return self
	take_round()
	var round_item := round_scene.instantiate() as Cartridge
	Grabbable.add_to_world(round_item, hand.get_hold_transform(), Vector3.ZERO, self)
	return round_item


## Removes one round from the box. Returns false when it's empty.
func take_round() -> bool:
	if rounds <= 0:
		return false
	rounds -= 1
	_refresh()
	Sfx.play_at(self, Sfx.insert_round(), -8.0, 0.1)
	return true


func _build_rounds() -> void:
	var case_material := StandardMaterial3D.new()
	case_material.albedo_color = round_color
	case_material.metallic = 0.1 if plastic_rounds else 0.8
	case_material.roughness = 0.35
	var tip_material := StandardMaterial3D.new()
	tip_material.albedo_color = tip_color
	tip_material.metallic = 0.7
	tip_material.roughness = 0.35
	var case_mesh := CylinderMesh.new()
	case_mesh.top_radius = round_size.x
	case_mesh.bottom_radius = round_size.x
	case_mesh.height = round_size.y * 0.7
	case_mesh.radial_segments = 8
	case_mesh.rings = 1
	case_mesh.material = case_material
	var tip_mesh := CylinderMesh.new()
	tip_mesh.top_radius = round_size.x * 0.35
	tip_mesh.bottom_radius = round_size.x * 0.95
	tip_mesh.height = round_size.y * 0.3
	tip_mesh.radial_segments = 8
	tip_mesh.rings = 1
	tip_mesh.material = tip_material
	for row in rows:
		for column in columns:
			var holder := Node3D.new()
			holder.position = Vector3((column - (columns - 1) * 0.5) * spacing.x, round_y, (row - (rows - 1) * 0.5) * spacing.y)
			var case_instance := MeshInstance3D.new()
			case_instance.mesh = case_mesh
			case_instance.position.y = -round_size.y * 0.15
			holder.add_child(case_instance)
			var tip_instance := MeshInstance3D.new()
			tip_instance.mesh = tip_mesh
			tip_instance.position.y = round_size.y * 0.35
			holder.add_child(tip_instance)
			add_child(holder)
			_round_meshes.append(holder)


func _refresh() -> void:
	for i in _round_meshes.size():
		_round_meshes[i].visible = i < rounds
