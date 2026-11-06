class_name ItemRemover
extends Grabbable
## Remover: point it at an item and pull the trigger, and it's gone. Works on props, guns, tools
## and ragdolls (pointing at any part of a ragdoll removes the whole ragdoll). Anything someone
## is holding or wearing can't be removed, and neither can the building itself.
## The model is built in code, so the scene only needs this script on a RigidBody3D.

## How far it reaches (m).
@export var max_range := 40.0
@export var body_color := Color(0.9, 0.25, 0.3)

var _muzzle: Marker3D

static var _glow_material: StandardMaterial3D


func _ready() -> void:
	_build_model()
	super._ready()


func on_trigger_pressed(hand: VRHand) -> void:
	var from := _muzzle.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - _muzzle.global_basis.z.normalized() * max_range, 4 | 8)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var target: Node = _removable(hit.get("collider")) if not hit.is_empty() else null
	if target == null:
		Sfx.play_at(self, Sfx.dry_click(), -6.0)
		if hand:
			hand.pulse(0.1, 0.02)
		return
	Sfx.play_at_position(self, hit.position, Sfx.impact_hard(), -2.0, 0.1)
	if hand:
		hand.pulse(0.6, 0.08)
	target.queue_free()


## The node to delete for whatever was hit, or null if it can't go.
func _removable(collider: Object) -> Node:
	if collider is RagdollPart:
		var doll := (collider as RagdollPart).ragdoll
		if not is_instance_valid(doll) or _any_part_held(doll):
			return null
		return doll
	if collider is Grabbable:
		var item := collider as Grabbable
		if item.is_held() or item.holstered_in != null:
			return null
		return item
	return null


func _any_part_held(doll: Ragdoll) -> bool:
	for part in doll.parts:
		if is_instance_valid(part) and part.is_held():
			return true
	return false


func _build_model() -> void:
	if _glow_material == null:
		_glow_material = ToolModel.paint(Color(1.0, 0.35, 0.4), 0.3, 0.0, 2.0)
	var paint := ToolModel.paint(body_color, 0.4)
	var dark := ToolModel.paint(Color(0.12, 0.12, 0.14), 0.4, 0.6)

	var model := Node3D.new()
	model.name = "Model"
	add_child(model)
	ToolModel.box(model, Vector3(0.07, 0.07, 0.22), Vector3(0, 0.01, -0.02), paint)
	ToolModel.box(model, Vector3(0.035, 0.1, 0.045), Vector3(0, -0.06, 0.05), dark, Vector3(-15, 0, 0))
	# A wide emitter at the front, with a glowing ring around it.
	ToolModel.cylinder(model, 0.03, 0.06, Vector3(0, 0.01, -0.2), dark)
	ToolModel.cylinder(model, 0.036, 0.012, Vector3(0, 0.01, -0.23), _glow_material)

	_muzzle = Marker3D.new()
	_muzzle.name = "Muzzle"
	_muzzle.position = Vector3(0, 0.01, -0.25)
	add_child(_muzzle)
	var grip := Marker3D.new()
	grip.name = "GripPoint"
	grip.position = Vector3(0, -0.05, 0.05)
	add_child(grip)
	ToolModel.collision_box(self, Vector3(0.07, 0.14, 0.3), Vector3(0, -0.01, -0.07))
