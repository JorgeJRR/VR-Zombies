class_name Jetpack
extends Grabbable
## Jetpack. Put it in the slot on your back (let go of it behind your shoulder), then hold
## X and A together to fly up. Steer with the thumbstick or by swinging your arms as usual.
## PC mode: hold J. Let go of the buttons to fall (gently with a short burst before landing).
## The model is built in code, so the scene only needs this script on a RigidBody3D.

## Upward push while thrusting (m/s²). Gravity is 9.8, so more than that climbs.
@export var thrust := 15.5
## Fastest climb (m/s).
@export var max_climb := 5.5
@export var body_color := Color(0.75, 0.2, 0.12)

var thrusting := false

var _flames: Array[Node3D] = []
var _light: OmniLight3D
var _roar: AudioStreamPlayer3D
var _haptic_timer := 0.0


func _ready() -> void:
	holster_slot_name = "Back"
	_build_model()
	super._ready()


func is_worn() -> bool:
	return holstered_in != null and is_instance_valid(holstered_in) and holstered_in.name == "Back"


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	var player := _wearer()
	var wanted := false
	if player != null and player.seat == null:
		if player.desktop_mode:
			wanted = Input.is_physical_key_pressed(KEY_J)
		else:
			wanted = player.left_hand.is_button_pressed("ax_button") and player.right_hand.is_button_pressed("ax_button")
	thrusting = wanted
	if player != null:
		player.jet_accel = Vector3.ZERO
		if thrusting:
			# Full push until the top climb speed, then just enough to hold it.
			var push := thrust if player.velocity.y < max_climb else player.gravity
			player.jet_accel = Vector3.UP * push
			_haptic_timer -= delta
			if _haptic_timer <= 0.0 and not player.desktop_mode:
				_haptic_timer = 0.1
				player.left_hand.pulse(0.12, 0.08)
				player.right_hand.pulse(0.12, 0.08)
	if is_worn():
		add_to_group("worn_jetpack")
	elif is_in_group("worn_jetpack"):
		remove_from_group("worn_jetpack")
	for flame in _flames:
		flame.visible = thrusting
		if thrusting:
			flame.scale = Vector3(1.0, randf_range(0.8, 1.25), 1.0)
	_light.visible = thrusting
	if thrusting and not _roar.playing:
		_roar.play()
	elif not thrusting and _roar.playing:
		_roar.stop()


func _wearer() -> XRPlayer:
	if not is_worn():
		return null
	var node: Node = holstered_in
	while node != null:
		if node is XRPlayer:
			return node as XRPlayer
		node = node.get_parent()
	return null


func _exit_tree() -> void:
	var player := get_tree().get_first_node_in_group("player") as XRPlayer if is_inside_tree() else null
	if player:
		player.jet_accel = Vector3.ZERO


func _build_model() -> void:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = body_color
	paint.metallic = 0.4
	paint.roughness = 0.4
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.55, 0.57, 0.6)
	steel.metallic = 0.85
	steel.roughness = 0.3
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.1, 0.1, 0.11)
	dark.roughness = 0.6
	var flame_material := StandardMaterial3D.new()
	flame_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_material.albedo_color = Color(1.0, 0.6, 0.15, 0.85)
	flame_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	# Built standing up (tanks along Y), straps towards -Z (your back).
	var model := Node3D.new()
	model.name = "Model"
	add_child(model)
	_box(model, Vector3(0.28, 0.36, 0.06), Vector3(0, 0, -0.06), dark)
	for side in [-1.0, 1.0]:
		var x: float = side * 0.075
		_cylinder(model, 0.065, 0.42, Vector3(x, 0.0, 0.03), paint)
		_sphere(model, 0.065, Vector3(x, 0.21, 0.03), paint)
		_cylinder(model, 0.045, 0.07, Vector3(x, -0.245, 0.03), steel, 0.03)
		var flame := Node3D.new()
		flame.position = Vector3(x, -0.28, 0.03)
		flame.visible = false
		model.add_child(flame)
		var cone := CylinderMesh.new()
		cone.top_radius = 0.035
		cone.bottom_radius = 0.0
		cone.height = 0.3
		cone.radial_segments = 10
		cone.rings = 1
		cone.material = flame_material
		var cone_visual := MeshInstance3D.new()
		cone_visual.mesh = cone
		cone_visual.position = Vector3(0, -0.15, 0)
		cone_visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flame.add_child(cone_visual)
		_flames.append(flame)
		# Shoulder straps.
		_box(model, Vector3(0.04, 0.38, 0.015), Vector3(x * 1.3, 0.02, -0.1), dark)
	_box(model, Vector3(0.14, 0.03, 0.06), Vector3(0, 0.24, -0.01), steel)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.6, 0.25)
	_light.light_energy = 2.0
	_light.omni_range = 3.0
	_light.position = Vector3(0, -0.4, 0.03)
	_light.visible = false
	model.add_child(_light)

	# Grab it by the handle on top. The grip point is turned like the back slot, so the
	# pack hangs straight up on your back.
	var grip := Marker3D.new()
	grip.name = "GripPoint"
	grip.position = Vector3(0, 0.24, -0.01)
	grip.basis = Basis.from_euler(Holsters.BACK_SLOT_ROTATION * (PI / 180.0))
	add_child(grip)
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.3, 0.52, 0.18)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	add_child(collision)

	_roar = AudioStreamPlayer3D.new()
	_roar.stream = Sfx.jet_roar()
	_roar.bus = "SFX"
	_roar.volume_db = -6.0
	_roar.unit_size = 6.0
	add_child(_roar)


func _box(parent: Node3D, size: Vector3, where: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = where
	parent.add_child(visual)


func _cylinder(parent: Node3D, radius: float, length: float, where: Vector3, material: Material, bottom := -1.0) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius if bottom < 0.0 else bottom
	mesh.height = length
	mesh.radial_segments = 14
	mesh.rings = 1
	mesh.material = material
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = where
	parent.add_child(visual)


func _sphere(parent: Node3D, radius: float, where: Vector3, material: Material) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 14
	mesh.rings = 7
	mesh.material = material
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = where
	parent.add_child(visual)
