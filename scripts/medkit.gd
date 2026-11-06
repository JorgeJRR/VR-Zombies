class_name Medkit
extends Grabbable
## A health syringe. Hold it and press the trigger to heal. It's used up after that.
## The model is built in code, so the scene only needs this script on a RigidBody3D.

@export var heal_amount := 60.0

var _used := false


func _ready() -> void:
	_build_model()
	super._ready()


func on_trigger_pressed(hand: VRHand) -> void:
	if _used:
		return
	var player := get_tree().get_first_node_in_group("player") as XRPlayer
	if player == null:
		return
	_used = true
	player.heal(heal_amount)
	Sfx.play_at(self, Sfx.ding(), -2.0)
	if hand:
		hand.pulse(0.4, 0.15)
	var tween := create_tween()
	tween.tween_property($Model, "scale", Vector3.ONE * 0.01, 0.25)
	tween.tween_callback(consume)


func _build_model() -> void:
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.92, 0.92, 0.9)
	white.roughness = 0.4
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.85, 0.08, 0.08)
	red.emission_enabled = true
	red.emission = Color(0.6, 0.0, 0.0)
	var green := StandardMaterial3D.new()
	green.albedo_color = Color(0.2, 1.0, 0.4, 0.8)
	green.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	green.emission_enabled = true
	green.emission = Color(0.1, 0.8, 0.3)
	var model := Node3D.new()
	model.name = "Model"
	add_child(model)
	_cylinder(model, 0.018, 0.16, Vector3(0, 0, -0.02), white)
	_cylinder(model, 0.014, 0.1, Vector3(0, 0, -0.03), green)
	_cylinder(model, 0.004, 0.05, Vector3(0, 0, -0.125), white)
	_cylinder(model, 0.02, 0.02, Vector3(0, 0, 0.07), red)
	var cross := MeshInstance3D.new()
	var bar := BoxMesh.new()
	bar.size = Vector3(0.012, 0.004, 0.04)
	bar.material = red
	cross.mesh = bar
	cross.position = Vector3(0, 0.019, 0.0)
	model.add_child(cross)
	var cross2 := MeshInstance3D.new()
	var bar2 := BoxMesh.new()
	bar2.size = Vector3(0.03, 0.004, 0.012)
	bar2.material = red
	cross2.mesh = bar2
	cross2.position = Vector3(0, 0.019, 0.0)
	model.add_child(cross2)
	var grip := Marker3D.new()
	grip.name = "GripPoint"
	grip.position = Vector3(0, 0, 0.02)
	add_child(grip)
	var shape := CapsuleShape3D.new()
	shape.radius = 0.022
	shape.height = 0.22
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.rotation_degrees.x = 90.0
	collision.position = Vector3(0, 0, -0.02)
	add_child(collision)


func _cylinder(parent: Node3D, radius: float, length: float, pos: Vector3, material: Material) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mesh.radial_segments = 12
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.rotation_degrees.x = 90.0
	instance.position = pos
	parent.add_child(instance)
