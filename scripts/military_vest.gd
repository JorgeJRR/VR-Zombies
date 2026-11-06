class_name MilitaryVest
extends Grabbable
## A military plate carrier. Let go of it at your chest slot (top left front) to put it on;
## it takes that slot. Grab it there again to take it off.
## While worn, hits to your chest and belly do only a third of the damage (the plates stop most
## of it); head, arms and legs are not protected. The model is built in code.

## Damage that gets through the plates (0.35 = 35%).
const PROTECTION := 0.35

@onready var model: Node3D = Node3D.new()


## Where the vest sits on you, in the holsters' frame (centred on your chest).
const WORN_SPOT := Vector3(0.0, 0.3, 0.02)


func _ready() -> void:
	super._ready()
	holster_slot_name = "Chest"
	add_to_group("military_vest")
	_build()


func is_worn() -> bool:
	return holstered_in != null


var _shape: CollisionShape3D
var _was_worn := false


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	var worn := is_worn()
	if worn and is_instance_valid(holstered_in):
		# The chest slot is up on the left; the vest itself sits centred on your body.
		var body := holstered_in.get_parent() as Node3D
		global_transform = body.global_transform * Transform3D(Basis.IDENTITY, WORN_SPOT)
	if worn == _was_worn or _shape == null:
		return
	_was_worn = worn
	var box := _shape.shape as BoxShape3D
	if worn:
		# Worn: grab it at the chest slot (top left front) to take it off.
		box.size = Vector3(0.12, 0.12, 0.12)
		_shape.position = Vector3(-0.12, 0.02, -0.14)
	else:
		box.size = Vector3(0.36, 0.38, 0.32)
		_shape.position = Vector3.ZERO


## How much of a hit gets through: plates cover the torso between `waist_y` and `shoulder_y`.
func reduce(amount: float, hit_position: Vector3, waist_y: float, shoulder_y: float) -> float:
	if hit_position == Vector3.ZERO:
		# Explosions and other hits with no spot: the vest still helps a little.
		return amount * 0.8
	if hit_position.y >= waist_y - 0.05 and hit_position.y <= shoulder_y:
		Sfx.play_at(self, Sfx.steel_ping(), -6.0, 0.1)
		return amount * PROTECTION
	return amount


func _build() -> void:
	model.name = "Model"
	add_child(model)
	var cloth := _mat(Color(0.42, 0.38, 0.27), 0.95)
	var dark := _mat(Color(0.25, 0.23, 0.17), 0.95)
	var strap := _mat(Color(0.12, 0.12, 0.1), 0.8)
	var buckle := _mat(Color(0.08, 0.08, 0.08), 0.5)
	# Front and back plate bags (the vest is centred on your chest; -Z is the front).
	for side: float in [-1.0, 1.0]:
		_box(Vector3(0.3, 0.36, 0.05), Vector3(0, 0.0, side * 0.14), cloth)
		# Shoulder straps.
		_box(Vector3(0.06, 0.03, 0.3), Vector3(side * 0.1, 0.19, 0.0), cloth)
		# Cummerbund around the sides.
		_box(Vector3(0.03, 0.16, 0.26), Vector3(side * 0.17, -0.08, 0.0), dark)
	# Molle webbing lines on the front.
	for i in 4:
		_box(Vector3(0.3, 0.012, 0.004), Vector3(0, -0.12 + i * 0.07, -0.167), strap)
	# Three rifle magazine pouches, a radio pouch and a name tape.
	for i in 3:
		_box(Vector3(0.08, 0.13, 0.05), Vector3(-0.09 + i * 0.09, -0.08, -0.195), dark)
		_box(Vector3(0.082, 0.03, 0.052), Vector3(-0.09 + i * 0.09, -0.02, -0.196), cloth)
	_box(Vector3(0.06, 0.1, 0.04), Vector3(0.12, 0.12, -0.185), dark)
	_box(Vector3(0.012, 0.12, 0.012), Vector3(0.13, 0.22, -0.185), buckle)
	_box(Vector3(0.1, 0.03, 0.006), Vector3(-0.07, 0.12, -0.168), _mat(Color(0.75, 0.72, 0.6), 0.9))
	# Drag handle on the back.
	_box(Vector3(0.1, 0.03, 0.03), Vector3(0, 0.17, 0.175), strap)
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.36, 0.38, 0.32)
	_shape = CollisionShape3D.new()
	_shape.shape = shape
	add_child(_shape)


func _box(size: Vector3, pos: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var box := MeshInstance3D.new()
	box.mesh = mesh
	box.material_override = material
	box.position = pos
	box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(box)


func _mat(color: Color, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material
