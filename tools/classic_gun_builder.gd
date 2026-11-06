extends SceneTree
## Builds the hunting rifle, Scout rifle and flintlock scenes in scenes/items/ out of simple shapes.
## Run from the project folder:
##   Godot_console.exe --headless --path . -s res://tools/classic_gun_builder.gd
## Running it again overwrites those three scenes.

const ITEMS := "res://scenes/items/"
const BOLT_ACTION := "res://scripts/bolt_action.gd"
const FLINTLOCK := "res://scripts/flintlock_gun.gd"

var item: RigidBody3D
var model: Node3D
var mats := {}


func _initialize() -> void:
	_make_materials()
	build_bolt_rifle("hunting_rifle.tscn", "HuntingRifle", "walnut", 0.6, false, {
		"mass": 4.0, "damage": 75.0, "bullet_force": 20.0, "max_range": 500.0, "muzzle_velocity": 720.0,
		"recoil_angle_deg": 9.0, "recoil_distance": 0.028, "recoil_recovery": 7.0, "sound": "rifle",
		"start_attachments": _scenes(["scope_4x.tscn"])})
	build_bolt_rifle("scout_bolt_rifle.tscn", "ScoutBoltRifle", "synthetic", 0.48, true, {
		"mass": 3.6, "damage": 95.0, "bullet_force": 22.0, "max_range": 750.0, "muzzle_velocity": 760.0,
		"recoil_angle_deg": 10.0, "recoil_distance": 0.03, "recoil_recovery": 8.0, "sound": "sniper",
		"start_attachments": _scenes(["scope_4x.tscn", "rangefinder.tscn"])})
	build_flintlock()
	print("Classic gun scenes built.")
	quit()


# --- Building blocks (same style as weapon_builder.gd) ---

func _mat(color: Color, metallic := 0.0, roughness := 0.7, emission := false, unshaded := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = roughness
	if emission:
		m.emission_enabled = true
		m.emission = color * 0.9
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _make_materials() -> void:
	mats = {
		"walnut": _mat(Color(0.36, 0.2, 0.1), 0.0, 0.45),
		"walnut_dark": _mat(Color(0.2, 0.11, 0.05), 0.0, 0.7),
		"maple": _mat(Color(0.52, 0.3, 0.14), 0.0, 0.5),
		"synthetic": _mat(Color(0.34, 0.32, 0.26), 0.0, 0.9),
		"synthetic_dark": _mat(Color(0.12, 0.12, 0.11), 0.0, 0.9),
		"blued": _mat(Color(0.09, 0.09, 0.11), 0.85, 0.28),
		"steel": _mat(Color(0.45, 0.46, 0.48), 0.85, 0.3),
		"iron": _mat(Color(0.2, 0.2, 0.21), 0.7, 0.55),
		"brass": _mat(Color(0.78, 0.58, 0.22), 0.85, 0.3),
		"rubber": _mat(Color(0.05, 0.05, 0.05), 0.0, 0.95),
		"dark": _mat(Color(0.02, 0.02, 0.02), 0.0, 0.9),
		"flint": _mat(Color(0.35, 0.33, 0.3), 0.0, 0.6),
		"powder": _mat(Color(0.12, 0.12, 0.12), 0.0, 0.95),
		"flash": _mat(Color(1, 0.8, 0.35), 0.0, 0.5, false, true),
	}


func begin(name: String, script_path: String, mass: float, props := {}) -> void:
	item = RigidBody3D.new()
	item.name = name
	item.collision_layer = 4
	item.collision_mask = 13
	item.mass = mass
	item.continuous_cd = true
	var physics := PhysicsMaterial.new()
	physics.friction = 0.8
	physics.bounce = 0.05
	item.physics_material_override = physics
	item.set_script(load(script_path))
	for key: String in props:
		item.set(key, props[key])
	model = Node3D.new()
	model.name = "Model"
	item.add_child(model)


func finish(file: String) -> void:
	_own(item)
	var scene := PackedScene.new()
	var error := scene.pack(item)
	if error != OK:
		push_error("Could not pack %s" % file)
	ResourceSaver.save(scene, ITEMS + file)
	item.free()


func _own(node: Node) -> void:
	for child in node.get_children():
		child.owner = item
		_own(child)


func box(parent: Node3D, name: String, size: Vector3, pos: Vector3, mat: String, rot := Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mats[mat]
	return _mesh(parent, name, mesh, pos, rot)


## Cylinder along Z. `top` is the radius at the rear (+Z) end, `radius` at the front.
func cyl(parent: Node3D, name: String, radius: float, length: float, pos: Vector3, mat: String, top := -1.0, segments := 14, rot := Vector3(90, 0, 0)) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius if top < 0.0 else top
	mesh.bottom_radius = radius
	mesh.height = length
	mesh.radial_segments = segments
	mesh.rings = 1
	mesh.material = mats[mat]
	return _mesh(parent, name, mesh, pos, rot)


func sphere(parent: Node3D, name: String, radius: float, pos: Vector3, mat: String) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	mesh.material = mats[mat]
	return _mesh(parent, name, mesh, pos, Vector3.ZERO)


## A box with its front and back ends tapered (top and bottom edges), for stocks.
func wedge(parent: Node3D, name: String, width: float, rear_top: float, rear_bottom: float, front_top: float,
		front_bottom: float, rear_z: float, front_z: float, mat: String) -> MeshInstance3D:
	var hw := width * 0.5
	var corners := [
		Vector3(-hw, rear_bottom, rear_z), Vector3(hw, rear_bottom, rear_z), Vector3(hw, rear_top, rear_z), Vector3(-hw, rear_top, rear_z),
		Vector3(-hw, front_bottom, front_z), Vector3(hw, front_bottom, front_z), Vector3(hw, front_top, front_z), Vector3(-hw, front_top, front_z),
	]
	var faces := [[0, 1, 2, 3], [5, 4, 7, 6], [4, 0, 3, 7], [1, 5, 6, 2], [3, 2, 6, 7], [4, 5, 1, 0]]
	var center := Vector3.ZERO
	for corner: Vector3 in corners:
		center += corner / 8.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for face: Array in faces:
		var a: Vector3 = corners[face[0]]
		var b: Vector3 = corners[face[1]]
		var c: Vector3 = corners[face[2]]
		var d: Vector3 = corners[face[3]]
		var normal := (b - a).cross(c - a).normalized()
		var outward := (a + b + c + d) * 0.25 - center
		var order := [a, c, b, a, d, c]
		if normal.dot(outward) < 0.0:
			normal = -normal
			order = [a, b, c, a, c, d]
		# Godot treats clockwise triangles (seen from outside) as the front.
		for v: Vector3 in order:
			st.set_normal(normal)
			st.add_vertex(v)
	var mesh := st.commit()
	mesh.surface_set_material(0, mats[mat])
	return _mesh(parent, name, mesh, Vector3.ZERO, Vector3.ZERO)


func _mesh(parent: Node3D, name: String, mesh: Mesh, pos: Vector3, rot: Vector3) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = name
	instance.mesh = mesh
	instance.position = pos
	instance.rotation_degrees = rot
	parent.add_child(instance)
	return instance


func node3d(parent: Node3D, name: String, pos: Vector3, rot := Vector3.ZERO) -> Node3D:
	var node := Node3D.new()
	node.name = name
	node.position = pos
	node.rotation_degrees = rot
	parent.add_child(node)
	return node


func marker(name: String, pos: Vector3, rot := Vector3.ZERO, parent: Node3D = null) -> Marker3D:
	var node := Marker3D.new()
	node.name = name
	node.position = pos
	node.rotation_degrees = rot
	(parent if parent else item).add_child(node)
	return node


func shape(size: Vector3, pos: Vector3, rot := Vector3.ZERO) -> void:
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	var collision := CollisionShape3D.new()
	collision.name = "Shape%d" % item.get_child_count()
	collision.shape = box_shape
	collision.position = pos
	collision.rotation_degrees = rot
	item.add_child(collision)


func muzzle(pos: Vector3, flash_radius := 0.035, energy := 3.0) -> void:
	var muzzle_marker := marker("Muzzle", pos)
	var flash := node3d(muzzle_marker, "Flash", Vector3.ZERO)
	flash.visible = false
	var flash_mesh := sphere(flash, "FlashMesh", flash_radius, Vector3(0, 0, -flash_radius), "flash")
	flash_mesh.scale = Vector3(1, 1, 1.8)
	flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var light := OmniLight3D.new()
	light.name = "FlashLight"
	light.light_color = Color(1, 0.75, 0.35)
	light.light_energy = energy
	light.omni_range = 4.0
	flash.add_child(light)


func ammo_label(pos: Vector3, text: String, rot := Vector3.ZERO) -> void:
	var label := Label3D.new()
	label.name = "AmmoLabel"
	label.position = pos
	label.rotation_degrees = rot
	label.pixel_size = 0.0004
	label.font_size = 40
	label.outline_size = 10
	label.text = text
	item.add_child(label)


func _scenes(files: Array) -> Array[PackedScene]:
	var list: Array[PackedScene] = []
	for file: String in files:
		list.append(load(ITEMS + file))
	return list


# --- Bolt-action rifles ---

## Bore line at y = 0.04. Barrel points along -Z, butt towards +Z.
func build_bolt_rifle(file: String, name: String, stock: String, barrel_length: float, brake: bool, props: Dictionary) -> void:
	var settings := {
		"magazine_kind": "sniper", "magazine_scene": load(ITEMS + "sniper_magazine.tscn"),
		"start_magazine_rounds": 5, "magazine_capacity": 5, "manual_action": true,
		"slide_travel": 0.085, "rack_grab_distance": 0.1, "fire_interval": 0.25,
		"casing_scene": load(ITEMS + "round_762.tscn"), "haptic_strength": 0.95, "caliber": "762",
	}
	settings.merge(props, true)
	var mass: float = settings.mass
	settings.erase("mass")
	begin(name, BOLT_ACTION, mass, settings)
	var dark := stock + ("_dark" if stock == "synthetic" else "")
	if stock == "walnut":
		dark = "walnut_dark"
	var bore := 0.04
	var receiver_front := -0.13
	var muzzle_z := receiver_front - barrel_length

	# Stock: butt, comb, wrist (pistol grip), action area and fore-end.
	wedge(model, "Butt", 0.042, 0.032, -0.105, 0.03, -0.045, 0.47, 0.2, stock)
	box(model, "ButtPad", Vector3(0.044, 0.142, 0.016), Vector3(0, -0.037, 0.478), "rubber")
	wedge(model, "Comb", 0.036, 0.05, 0.03, 0.045, 0.028, 0.43, 0.22, stock)
	wedge(model, "Wrist", 0.034, 0.03, -0.035, 0.035, -0.02, 0.22, 0.1, stock)
	box(model, "Grip", Vector3(0.032, 0.085, 0.045), Vector3(0, -0.055, 0.155), stock, Vector3(-22, 0, 0))
	box(model, "GripCap", Vector3(0.034, 0.008, 0.047), Vector3(0, -0.097, 0.17), dark, Vector3(-22, 0, 0))
	wedge(model, "Action", 0.046, 0.034, -0.03, 0.034, -0.03, 0.1, receiver_front, stock)
	var fore_length := 0.36 if barrel_length > 0.55 else 0.3
	wedge(model, "ForeEnd", 0.042, 0.032, -0.022, 0.03, -0.004, receiver_front, receiver_front - fore_length, stock)
	if stock == "walnut":
		# Darker checkering panels and a rosewood tip.
		box(model, "CheckerGrip", Vector3(0.0335, 0.05, 0.03), Vector3(0, -0.045, 0.15), dark, Vector3(-22, 0, 0))
		box(model, "CheckerFore", Vector3(0.0425, 0.03, 0.12), Vector3(0, 0.008, receiver_front - 0.12), dark)
		box(model, "ForeTip", Vector3(0.041, 0.034, 0.03), Vector3(0, 0.014, receiver_front - fore_length - 0.012), dark)
	else:
		# Textured grip panels on the synthetic stock.
		box(model, "GripTexture", Vector3(0.0335, 0.05, 0.03), Vector3(0, -0.045, 0.15), dark, Vector3(-22, 0, 0))
		box(model, "ForeTexture", Vector3(0.043, 0.028, 0.14), Vector3(0, 0.006, receiver_front - 0.14), dark)
	# Sling swivels.
	box(model, "SwivelRear", Vector3(0.006, 0.014, 0.012), Vector3(0, -0.105, 0.37), "steel")
	box(model, "SwivelFront", Vector3(0.006, 0.014, 0.012), Vector3(0, -0.015, receiver_front - fore_length + 0.04), "steel")

	# Receiver, barrel and muzzle.
	cyl(model, "Receiver", 0.0165, 0.22, Vector3(0, bore, -0.02), "blued")
	box(model, "Port", Vector3(0.004, 0.016, 0.06), Vector3(0.0155, bore + 0.006, 0.0), "dark")
	box(model, "Tang", Vector3(0.016, 0.006, 0.05), Vector3(0, bore - 0.004, 0.11), "blued")
	cyl(model, "Barrel", 0.0085, barrel_length, Vector3(0, bore, receiver_front - barrel_length * 0.5), "blued", 0.0115)
	if brake:
		cyl(model, "MuzzleBrake", 0.011, 0.05, Vector3(0, bore, muzzle_z - 0.02), "blued", -1.0, 10)
		for i in 3:
			box(model, "BrakePort%d" % i, Vector3(0.0225, 0.004, 0.006), Vector3(0, bore, muzzle_z - 0.008 - i * 0.012), "dark")
		muzzle_z -= 0.045
	else:
		cyl(model, "Crown", 0.009, 0.006, Vector3(0, bore, muzzle_z - 0.003), "steel")
		muzzle_z -= 0.006
	cyl(model, "Bore", 0.0042, 0.002, Vector3(0, bore, muzzle_z - 0.001), "dark")

	# Bolt (turns around its own axis, slides back).
	var bolt := node3d(model, "Slide", Vector3(0, bore, 0.07))
	cyl(bolt, "BoltBody", 0.0095, 0.1, Vector3(0, 0, -0.03), "steel")
	cyl(bolt, "Shroud", 0.0115, 0.028, Vector3(0, 0, 0.02), "blued")
	box(bolt, "Handle", Vector3(0.042, 0.008, 0.008), Vector3(0.028, 0, 0.012), "steel", Vector3(0, -12, 0))
	sphere(bolt, "Knob", 0.0105, Vector3(0.051, 0, 0.018), "blued" if stock == "walnut" else "synthetic_dark")

	# Trigger guard and trigger.
	box(model, "GuardBottom", Vector3(0.008, 0.004, 0.07), Vector3(0, -0.045, 0.07), "blued")
	box(model, "GuardFront", Vector3(0.008, 0.018, 0.004), Vector3(0, -0.036, 0.035), "blued")
	box(model, "GuardRear", Vector3(0.008, 0.018, 0.004), Vector3(0, -0.036, 0.105), "blued")
	box(model, "Trigger", Vector3(0.005, 0.02, 0.005), Vector3(0, -0.026, 0.075), "steel", Vector3(-12, 0, 0))

	# Detachable 5-round magazine (shown when one is in).
	var mag := node3d(model, "Magazine", Vector3(0, -0.028, -0.04))
	box(mag, "Body", Vector3(0.028, 0.04, 0.075), Vector3(0, -0.008, 0), "blued")
	box(mag, "Base", Vector3(0.03, 0.008, 0.08), Vector3(0, -0.03, 0), "dark")

	marker("MountMuzzle", Vector3(0, bore, muzzle_z))
	marker("MountTop", Vector3(0, bore + 0.0165, -0.03))
	marker("MountSide", Vector3(0.023, 0.006, receiver_front - 0.16))
	muzzle(Vector3(0, bore, muzzle_z - 0.002), 0.04, 4.0)
	marker("GripPoint", Vector3(0, -0.04, 0.15))
	marker("ForeGrip", Vector3(0, -0.012, receiver_front - fore_length * 0.5))
	marker("MagWell", Vector3(0, -0.028, -0.04))
	marker("EjectionPort", Vector3(0.03, bore + 0.01, 0.0))
	marker("SlideRear", Vector3(0.051, bore, 0.088))
	ammo_label(Vector3(-0.024, 0.005, 0.03), "0+5", Vector3(0, -90, 0))
	var length := 0.486 - muzzle_z
	shape(Vector3(0.05, 0.075, length), Vector3(0, 0.005, (0.486 + muzzle_z) * 0.5))
	shape(Vector3(0.05, 0.12, 0.26), Vector3(0, -0.03, 0.35))
	shape(Vector3(0.034, 0.085, 0.045), Vector3(0, -0.055, 0.155), Vector3(-22, 0, 0))
	shape(Vector3(0.055, 0.06, 0.34), Vector3(0, 0.1, -0.03))
	finish(file)


# --- Flintlock ---

func build_flintlock() -> void:
	begin("Flintlock", FLINTLOCK, 3.2, {
		"fire_interval": 0.6, "damage": 85.0, "bullet_force": 24.0, "max_range": 180.0, "muzzle_velocity": 330.0,
		"drag": 0.003, "zero_distance": 30.0, "recoil_angle_deg": 15.0, "recoil_distance": 0.045,
		"recoil_recovery": 5.0, "sound": "musket", "haptic_strength": 1.0, "caliber": "musket"})
	var bore := 0.04
	var muzzle_z := -0.8
	var breech_z := 0.02
	# Full-length maple stock with a curved (dropped) butt.
	wedge(model, "Butt", 0.04, 0.024, -0.1, 0.028, -0.035, 0.46, 0.18, "maple")
	box(model, "ButtPlate", Vector3(0.042, 0.13, 0.008), Vector3(0, -0.038, 0.463), "brass", Vector3(-6, 0, 0))
	box(model, "PatchBox", Vector3(0.002, 0.04, 0.1), Vector3(0.021, -0.035, 0.33), "brass")
	box(model, "PatchBoxL", Vector3(0.002, 0.03, 0.06), Vector3(-0.021, -0.03, 0.33), "brass")
	wedge(model, "Comb", 0.034, 0.036, 0.02, 0.03, 0.015, 0.4, 0.2, "maple")
	wedge(model, "Wrist", 0.03, 0.028, -0.032, 0.034, -0.02, 0.2, 0.06, "maple")
	wedge(model, "LockPanel", 0.042, 0.04, -0.028, 0.04, -0.016, 0.07, -0.1, "maple")
	wedge(model, "ForeStock", 0.032, 0.034, 0.012, 0.034, 0.02, -0.1, muzzle_z + 0.06, "maple")
	box(model, "NoseCap", Vector3(0.033, 0.02, 0.012), Vector3(0, 0.025, muzzle_z + 0.054), "brass")
	# Octagonal barrel.
	cyl(model, "Barrel", 0.0125, breech_z - muzzle_z, Vector3(0, bore, (breech_z + muzzle_z) * 0.5), "iron", 0.0135, 8)
	cyl(model, "Bore", 0.0065, 0.002, Vector3(0, bore, muzzle_z - 0.001), "dark")
	box(model, "FrontSight", Vector3(0.002, 0.006, 0.008), Vector3(0, bore + 0.015, muzzle_z + 0.02), "brass")
	box(model, "RearSight", Vector3(0.012, 0.005, 0.004), Vector3(0, bore + 0.015, breech_z - 0.12), "iron")
	box(model, "BreechTang", Vector3(0.012, 0.005, 0.06), Vector3(0, bore + 0.009, breech_z + 0.03), "iron")
	# Ramrod in its pipes under the barrel.
	var rod := node3d(model, "Ramrod", Vector3(0, 0.006, -0.42))
	cyl(rod, "Rod", 0.0038, 0.66, Vector3.ZERO, "walnut_dark", -1.0, 8)
	cyl(rod, "Tip", 0.0045, 0.02, Vector3(0, 0, -0.33), "brass", -1.0, 8)
	for z in [-0.3, -0.55, muzzle_z + 0.09]:
		cyl(model, "Pipe%d" % int(-z * 100.0), 0.006, 0.02, Vector3(0, 0.006, z), "brass", -1.0, 8)
	# Lock on the right side: plate, pan, frizzen and the cock (hammer) holding a flint.
	box(model, "LockPlate", Vector3(0.004, 0.032, 0.12), Vector3(0.0215, 0.028, -0.02), "iron")
	box(model, "Pan", Vector3(0.012, 0.006, 0.02), Vector3(0.025, bore + 0.002, -0.045), "brass")
	box(model, "Powder", Vector3(0.008, 0.002, 0.014), Vector3(0.025, bore + 0.005, -0.045), "powder")
	var frizzen := node3d(model, "Frizzen", Vector3(0.026, bore + 0.006, -0.058))
	box(frizzen, "Face", Vector3(0.012, 0.03, 0.004), Vector3(0, 0.015, 0.012), "iron", Vector3(-12, 0, 0))
	box(frizzen, "Lid", Vector3(0.012, 0.003, 0.022), Vector3(0, 0.0, 0.011), "iron")
	box(model, "FrizzenSpring", Vector3(0.003, 0.006, 0.04), Vector3(0.025, 0.018, -0.07), "iron")
	var hammer := node3d(model, "Hammer", Vector3(0.026, 0.03, 0.012))
	box(hammer, "Neck", Vector3(0.005, 0.045, 0.01), Vector3(0, 0.02, -0.006), "iron", Vector3(-30, 0, 0))
	box(hammer, "Jaw", Vector3(0.007, 0.006, 0.02), Vector3(0, 0.04, -0.022), "iron")
	box(hammer, "Flint", Vector3(0.007, 0.006, 0.012), Vector3(0, 0.034, -0.032), "flint")
	box(hammer, "Spur", Vector3(0.005, 0.006, 0.02), Vector3(0, 0.042, -0.004), "iron")
	box(model, "SideNail", Vector3(0.002, 0.006, 0.006), Vector3(-0.021, 0.028, -0.02), "brass")
	# Trigger guard and trigger.
	box(model, "GuardBottom", Vector3(0.007, 0.004, 0.08), Vector3(0, -0.044, 0.06), "brass")
	box(model, "GuardFront", Vector3(0.007, 0.02, 0.004), Vector3(0, -0.034, 0.022), "brass")
	box(model, "GuardRear", Vector3(0.007, 0.01, 0.025), Vector3(0, -0.04, 0.105), "brass", Vector3(20, 0, 0))
	box(model, "Trigger", Vector3(0.004, 0.022, 0.004), Vector3(0, -0.027, 0.06), "iron", Vector3(-15, 0, 0))

	muzzle(Vector3(0, bore, muzzle_z - 0.002), 0.06, 5.0)
	marker("LoadingPort", Vector3(0, bore, muzzle_z))
	marker("PanFlash", Vector3(0.026, bore + 0.01, -0.045))
	marker("GripPoint", Vector3(0, -0.028, 0.13))
	marker("ForeGrip", Vector3(0, 0.0, -0.32))
	ammo_label(Vector3(-0.0225, 0.004, -0.02), "EMPTY", Vector3(0, -90, 0))
	shape(Vector3(0.046, 0.06, 0.82), Vector3(0, 0.025, (0.0 + muzzle_z) * 0.5 + 0.03))
	shape(Vector3(0.045, 0.13, 0.3), Vector3(0, -0.035, 0.32))
	shape(Vector3(0.034, 0.06, 0.14), Vector3(0, -0.005, 0.13))
	finish("flintlock.tscn")
