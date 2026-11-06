class_name RiotShield
extends Grabbable
## A see-through riot shield. Hold it up to stop bullets (yours and enemies').
## Every hit leaves a mark and gives a small kick in your hand.
## The model is built in code, so the scene only needs this script on a RigidBody3D.

const WIDTH := 0.55
const HEIGHT := 0.9


func _ready() -> void:
	_build_model()
	super._ready()


func on_bullet_hit(hit_position: Vector3, direction: Vector3, force: float) -> void:
	super.on_bullet_hit(hit_position, direction, force)
	Sfx.play_at_position(self, hit_position, Sfx.impact_hard(), 2.0, 0.15)
	if held_by:
		held_by.pulse(0.5, 0.05)


func _build_model() -> void:
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.7, 0.8, 0.9, 0.35)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.1
	glass.metallic = 0.2
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var frame := StandardMaterial3D.new()
	frame.albedo_color = Color(0.1, 0.1, 0.12)
	frame.roughness = 0.6
	var model := Node3D.new()
	model.name = "Model"
	add_child(model)
	# The shield stands up along Y and faces -Z (away from you).
	_box(model, Vector3(WIDTH, HEIGHT, 0.012), Vector3(0, 0, -0.06), glass)
	_box(model, Vector3(WIDTH + 0.02, 0.025, 0.02), Vector3(0, HEIGHT * 0.5, -0.06), frame)
	_box(model, Vector3(WIDTH + 0.02, 0.025, 0.02), Vector3(0, -HEIGHT * 0.5, -0.06), frame)
	_box(model, Vector3(0.025, HEIGHT, 0.02), Vector3(WIDTH * 0.5, 0, -0.06), frame)
	_box(model, Vector3(0.025, HEIGHT, 0.02), Vector3(-WIDTH * 0.5, 0, -0.06), frame)
	_box(model, Vector3(WIDTH * 0.8, 0.06, 0.004), Vector3(0, 0.18, -0.068), frame)
	# Handle on the back.
	_box(model, Vector3(0.03, 0.14, 0.03), Vector3(0, 0, -0.02), frame)
	var label := Label3D.new()
	label.text = "POLICE"
	label.font_size = 48
	label.pixel_size = 0.0025
	label.modulate = Color(1, 1, 1, 0.9)
	label.position = Vector3(0, 0.18, -0.072)
	label.rotation_degrees.y = 180.0
	model.add_child(label)
	var grip := Marker3D.new()
	grip.name = "GripPoint"
	grip.position = Vector3(0, 0, -0.02)
	add_child(grip)
	var shape := BoxShape3D.new()
	shape.size = Vector3(WIDTH, HEIGHT, 0.03)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = Vector3(0, 0, -0.06)
	add_child(collision)


func _box(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	var see_through := material is BaseMaterial3D and (material as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if see_through else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(instance)
