extends SceneTree
## Builds the extra weapon, magazine and ammo scenes in scenes/items/ out of simple shapes.
## Run from the project folder:
##   Godot_console.exe --headless --path . -s res://tools/weapon_builder.gd
## Running it again overwrites those scenes (any edits made to them in the editor are lost).

const ITEMS := "res://scenes/items/"
const MAGAZINE_GUN := "res://scripts/magazine_gun.gd"

var item: RigidBody3D
var model: Node3D
var mats := {}


func _initialize() -> void:
	_make_materials()
	build_round_762()
	build_ammo_box_762()
	build_magazine("smg_magazine.tscn", "SmgMagazine", "smg", "9mm", 30, Vector3(0.022, 0.18, 0.03), false)
	build_magazine("battle_magazine.tscn", "BattleMagazine", "battle", "762", 20, Vector3(0.026, 0.11, 0.065), false)
	build_magazine("sniper_magazine.tscn", "SniperMagazine", "sniper", "762", 5, Vector3(0.026, 0.045, 0.075), false)
	build_magazine("lmg_magazine.tscn", "LmgBox", "lmg", "556", 100, Vector3(0.08, 0.11, 0.12), false, "od")
	build_magazine("shotgun_magazine.tscn", "ShotgunMagazine", "shotgun_box", "12ga", 8, Vector3(0.04, 0.12, 0.075), true)
	build_attachments()
	build_compact_pistol()
	build_machine_pistol()
	build_smg()
	build_battle_rifle(false)
	build_battle_rifle(true)
	build_sniper()
	build_lmg()
	build_auto_shotgun()
	build_revolver("snub_revolver.tscn", "SnubRevolver", 0.05, "blued", "rubber", 5, 0.7,
		{"damage": 35.0, "bullet_force": 14.0, "fire_interval": 0.28, "recoil_angle_deg": 15.0, "recoil_distance": 0.025, "recoil_recovery": 7.0, "sound": "revolver", "haptic_strength": 0.9, "chamber_count": 5})
	build_revolver("magnum_revolver.tscn", "MagnumRevolver", 0.2, "stainless", "darkwood", 6, 1.5,
		{"damage": 65.0, "bullet_force": 28.0, "fire_interval": 0.35, "recoil_angle_deg": 20.0, "recoil_distance": 0.035, "recoil_recovery": 6.0, "sound": "revolver", "haptic_strength": 1.0})
	build_double_barrel()
	build_riot_shotgun()
	build_knife()
	build_machete()
	build_sledgehammer()
	build_grenade()
	print("Weapon scenes built.")
	quit()


# --- Building blocks ---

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
		"black": _mat(Color(0.08, 0.08, 0.09), 0.5, 0.5),
		"polymer": _mat(Color(0.13, 0.13, 0.12), 0.0, 0.85),
		"dark": _mat(Color(0.02, 0.02, 0.02), 0.0, 0.9),
		"steel": _mat(Color(0.4, 0.41, 0.43), 0.85, 0.35),
		"stainless": _mat(Color(0.72, 0.73, 0.76), 0.9, 0.25),
		"blued": _mat(Color(0.1, 0.1, 0.13), 0.85, 0.3),
		"wood": _mat(Color(0.45, 0.26, 0.12), 0.0, 0.6),
		"darkwood": _mat(Color(0.3, 0.16, 0.07), 0.0, 0.6),
		"tan": _mat(Color(0.62, 0.52, 0.36), 0.0, 0.8),
		"od": _mat(Color(0.28, 0.3, 0.2), 0.0, 0.85),
		"brass": _mat(Color(0.85, 0.65, 0.25), 0.8, 0.3),
		"copper": _mat(Color(0.75, 0.42, 0.25), 0.8, 0.3),
		"red": _mat(Color(0.75, 0.1, 0.08), 0.0, 0.55),
		"rubber": _mat(Color(0.05, 0.05, 0.05), 0.0, 0.95),
		"blade": _mat(Color(0.75, 0.77, 0.8), 0.95, 0.15),
		"sight": _mat(Color(1, 0.55, 0.1), 0.0, 0.5, true),
		"flash": _mat(Color(1, 0.8, 0.35), 0.0, 0.5, false, true),
		"blink": _mat(Color(1, 0.1, 0.05), 0.0, 0.5, true, true),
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


## Cylinder along Z (top end towards +Z). Use rot (-90, 0, 0) to point the top towards -Z.
func cyl(parent: Node3D, name: String, radius: float, length: float, pos: Vector3, mat: String, rot := Vector3(90, 0, 0), top := -1.0, segments := 12) -> MeshInstance3D:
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
	mesh.radial_segments = 10
	mesh.rings = 5
	mesh.material = mats[mat]
	return _mesh(parent, name, mesh, pos, Vector3.ZERO)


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


## The part of an inserted magazine you can see below the gun.
func mag_visual(well: Vector3, tilt: float, size: Vector3, inset: float, mat := "black") -> void:
	var holder := node3d(model, "Magazine", well, Vector3(tilt, 0, 0))
	box(holder, "Body", size, Vector3(0, -size.y * 0.5 + inset, 0), mat)
	box(holder, "Base", Vector3(size.x + 0.004, 0.008, size.z + 0.006), Vector3(0, -size.y + inset - 0.002, 0), "dark")


func trigger_group(z: float, y: float, mat := "black") -> void:
	box(model, "GuardBottom", Vector3(0.006, 0.004, 0.045), Vector3(0, y - 0.012, z), mat)
	box(model, "Trigger", Vector3(0.005, 0.018, 0.005), Vector3(0, y, z + 0.003), "steel")



# --- Ammo ---

func build_round_762() -> void:
	begin("Round762", "res://scripts/cartridge.gd", 0.02, {"caliber": "762", "tip_offset": 0.04})
	cyl(item, "Case", 0.0058, 0.044, Vector3(0, 0, 0.012), "brass")
	cyl(item, "Neck", 0.0058, 0.008, Vector3(0, 0, -0.014), "brass", Vector3(-90, 0, 0), 0.004)
	cyl(item, "Bullet", 0.0039, 0.022, Vector3(0, 0, -0.029), "copper", Vector3(-90, 0, 0), 0.001)
	marker("GripPoint", Vector3(0, 0, 0.055))
	shape(Vector3(0.012, 0.012, 0.074), Vector3(0, 0, -0.003))
	finish("round_762.tscn")


func build_ammo_box_762() -> void:
	var size := Vector3(0.12, 0.08, 0.1)
	begin("AmmoBox762", "res://scripts/ammo_box.gd", 0.8, {
		"snap_to_grip_point": false, "round_scene": load(ITEMS + "round_762.tscn"), "caliber": "762", "rounds": 20,
		"columns": 5, "rows": 4, "spacing": Vector2(0.022, 0.022), "round_size": Vector2(0.0058, 0.07), "round_y": -0.003})
	var color := "od"
	box(item, "Bottom", Vector3(size.x, 0.004, size.z), Vector3(0, -size.y * 0.5 + 0.002, 0), "tan")
	box(item, "WallFront", Vector3(size.x, size.y, 0.004), Vector3(0, 0, size.z * 0.5 - 0.002), color)
	box(item, "WallBack", Vector3(size.x, size.y, 0.004), Vector3(0, 0, -size.z * 0.5 + 0.002), color)
	box(item, "WallLeft", Vector3(0.004, size.y, size.z), Vector3(-size.x * 0.5 + 0.002, 0, 0), color)
	box(item, "WallRight", Vector3(0.004, size.y, size.z), Vector3(size.x * 0.5 - 0.002, 0, 0), color)
	var side := Label3D.new()
	side.name = "SideLabel"
	side.text = "7.62 x 20"
	side.pixel_size = 0.0005
	side.font_size = 40
	side.outline_size = 8
	side.position = Vector3(0, 0, size.z * 0.5 + 0.0005)
	item.add_child(side)
	var lid := node3d(item, "Lid", Vector3(0, size.y * 0.5, -size.z * 0.5))
	box(lid, "LidMesh", Vector3(size.x + 0.002, 0.004, size.z + 0.002), Vector3(0, 0.002, size.z * 0.5 + 0.001), color)
	var lid_label := Label3D.new()
	lid_label.name = "LidLabel"
	lid_label.text = "7.62"
	lid_label.pixel_size = 0.0006
	lid_label.font_size = 48
	lid_label.outline_size = 8
	lid_label.position = Vector3(0, 0.0045, size.z * 0.5 + 0.001)
	lid_label.rotation_degrees = Vector3(-90, 0, 0)
	lid.add_child(lid_label)
	shape(size, Vector3.ZERO)
	finish("ammo_box_762.tscn")


func build_magazine(file: String, name: String, kind: String, caliber: String, capacity: int, size: Vector3, shells: bool, mat := "black") -> void:
	begin(name, "res://scripts/magazine.gd", 0.12 + capacity * 0.012, {"kind": kind, "caliber": caliber, "capacity": capacity, "rounds": capacity})
	box(model, "Body", size, Vector3.ZERO, mat)
	box(model, "BasePlate", Vector3(size.x + 0.004, 0.008, size.z + 0.006), Vector3(0, -size.y * 0.5 - 0.003, 0), "dark")
	var radius := 0.0105 if shells else (0.0058 if caliber == "762" else 0.0048)
	var top := node3d(item, "TopRound", Vector3(0, size.y * 0.5 + radius * 0.9, 0))
	var length := minf(size.z - 0.01, 0.065)
	cyl(top, "Case", radius, length * 0.7, Vector3(0, 0, length * 0.15), "red" if shells else "brass")
	cyl(top, "Bullet", radius * 0.8, length * 0.3, Vector3(0, 0, -length * 0.35), "red" if shells else "copper", Vector3(-90, 0, 0), radius * (0.8 if shells else 0.3))
	marker("Top", Vector3(0, size.y * 0.5, 0))
	marker("GripPoint", Vector3(0, -size.y * 0.15, 0))
	var label := Label3D.new()
	label.name = "CountLabel"
	label.text = str(capacity)
	label.pixel_size = 0.0003 if size.x < 0.05 else 0.0006
	label.font_size = 40
	label.outline_size = 10
	label.position = Vector3(0, -size.y * 0.2, size.z * 0.5 + 0.0006)
	item.add_child(label)
	shape(size + Vector3(0, 0.01, 0), Vector3(0, -0.004, 0))
	finish(file)


# --- Handguns ---

func build_compact_pistol() -> void:
	begin("CompactPistol", MAGAZINE_GUN, 0.7, {
		"magazine_kind": "pistol", "magazine_scene": load(ITEMS + "magazine.tscn"), "start_magazine_rounds": 15, "magazine_capacity": 15,
		"slide_travel": 0.025, "fire_interval": 0.07, "damage": 22.0, "bullet_force": 7.0,
		"recoil_angle_deg": 7.0, "recoil_distance": 0.014, "sound": "pistol", "haptic_strength": 0.5})
	var slide := box(model, "Slide", Vector3(0.026, 0.028, 0.165), Vector3(0, 0.019, -0.022), "black")
	for i in 4:
		box(slide, "Serration%d" % i, Vector3(0.0265, 0.02, 0.0025), Vector3(0, -0.001, 0.055 + 0.006 * i), "dark")
	box(slide, "FrontSight", Vector3(0.004, 0.006, 0.005), Vector3(0, 0.017, -0.075), "sight")
	box(slide, "RearSight", Vector3(0.02, 0.006, 0.006), Vector3(0, 0.017, 0.074), "dark")
	cyl(slide, "Bore", 0.0042, 0.002, Vector3(0, -0.002, -0.083), "dark")
	box(model, "Frame", Vector3(0.025, 0.02, 0.13), Vector3(0, -0.003, -0.035), "tan")
	box(model, "Grip", Vector3(0.028, 0.08, 0.042), Vector3(0, -0.055, 0.03), "tan", Vector3(-18, 0, 0))
	box(model, "GripPanels", Vector3(0.0295, 0.06, 0.032), Vector3(0, -0.056, 0.031), "dark", Vector3(-18, 0, 0))
	box(model, "GuardBottom", Vector3(0.006, 0.004, 0.038), Vector3(0, -0.033, -0.024), "tan")
	box(model, "GuardFront", Vector3(0.006, 0.022, 0.004), Vector3(0, -0.022, -0.043), "tan")
	box(model, "Trigger", Vector3(0.005, 0.018, 0.005), Vector3(0, -0.021, -0.012), "steel")
	box(model, "MagRelease", Vector3(0.004, 0.007, 0.007), Vector3(-0.014, -0.016, -0.003), "steel")
	mag_visual(Vector3(0, -0.093, 0.042), -18, Vector3(0.026, 0.02, 0.038), 0.01)
	muzzle(Vector3(0, 0.018, -0.106), 0.028)
	marker("GripPoint", Vector3(0, -0.04, 0.03))
	marker("MagWell", Vector3(0, -0.093, 0.042), Vector3(-18, 0, 0))
	marker("EjectionPort", Vector3(0.02, 0.026, -0.01))
	marker("SlideRear", Vector3(0, 0.021, 0.05))
	mounts(Vector3(0, 0.018, -0.106), null, Vector3(0, -0.014, -0.07), true)
	ammo_label(Vector3(0, 0.045, 0.06), "0+15")
	shape(Vector3(0.028, 0.05, 0.17), Vector3(0, 0.008, -0.022))
	shape(Vector3(0.03, 0.085, 0.045), Vector3(0, -0.055, 0.03), Vector3(-18, 0, 0))
	finish("compact_pistol.tscn")


func build_machine_pistol() -> void:
	begin("MachinePistol", MAGAZINE_GUN, 1.0, {
		"magazine_kind": "smg", "magazine_scene": load(ITEMS + "smg_magazine.tscn"), "start_magazine_rounds": 30, "magazine_capacity": 30,
		"slide_travel": 0.028, "automatic": true, "fire_interval": 0.055, "damage": 17.0, "bullet_force": 6.0,
		"recoil_angle_deg": 5.0, "recoil_distance": 0.012, "recoil_recovery": 16.0, "sound": "smg", "haptic_strength": 0.4})
	var slide := box(model, "Slide", Vector3(0.028, 0.03, 0.19), Vector3(0, 0.02, -0.03), "black")
	for i in 5:
		box(slide, "Serration%d" % i, Vector3(0.0295, 0.022, 0.0025), Vector3(0, -0.001, 0.065 + 0.006 * i), "dark")
	box(slide, "FrontSight", Vector3(0.004, 0.006, 0.005), Vector3(0, 0.018, -0.088), "sight")
	box(slide, "RearSight", Vector3(0.022, 0.006, 0.006), Vector3(0, 0.018, 0.085), "dark")
	var comp := box(model, "Compensator", Vector3(0.03, 0.028, 0.035), Vector3(0, 0.02, -0.142), "dark")
	box(comp, "Vent", Vector3(0.012, 0.003, 0.02), Vector3(0, 0.0135, 0), "steel")
	box(model, "Frame", Vector3(0.026, 0.02, 0.15), Vector3(0, -0.003, -0.048), "polymer")
	box(model, "Grip", Vector3(0.03, 0.105, 0.045), Vector3(0, -0.062, 0.036), "polymer", Vector3(-18, 0, 0))
	box(model, "GuardBottom", Vector3(0.006, 0.004, 0.042), Vector3(0, -0.036, -0.026), "polymer")
	box(model, "GuardFront", Vector3(0.006, 0.026, 0.004), Vector3(0, -0.024, -0.047), "polymer")
	box(model, "Trigger", Vector3(0.005, 0.02, 0.005), Vector3(0, -0.022, -0.013), "steel")
	box(model, "Selector", Vector3(0.004, 0.006, 0.01), Vector3(-0.015, 0.0, 0.03), "red")
	mag_visual(Vector3(0, -0.112, 0.052), -18, Vector3(0.024, 0.17, 0.032), 0.03)
	muzzle(Vector3(0, 0.02, -0.162), 0.03)
	marker("GripPoint", Vector3(0, -0.045, 0.035))
	marker("MagWell", Vector3(0, -0.112, 0.052), Vector3(-18, 0, 0))
	marker("EjectionPort", Vector3(0.022, 0.03, -0.01))
	marker("SlideRear", Vector3(0, 0.022, 0.055))
	ammo_label(Vector3(0, 0.048, 0.064), "0+30")
	mounts(Vector3(0, 0.02, -0.16), null, Vector3(0, -0.014, -0.09), true)
	shape(Vector3(0.03, 0.055, 0.23), Vector3(0, 0.007, -0.045))
	shape(Vector3(0.032, 0.11, 0.05), Vector3(0, -0.062, 0.036), Vector3(-18, 0, 0))
	finish("machine_pistol.tscn")


func build_revolver(file: String, name: String, barrel: float, frame: String, grip_mat: String, chambers: int, mass: float, props: Dictionary) -> void:
	props["chamber_count"] = chambers
	begin(name, "res://scripts/revolver.gd", mass, props)
	box(model, "TopStrap", Vector3(0.018, 0.008, 0.075), Vector3(0, 0.037, 0), frame)
	box(model, "BottomStrap", Vector3(0.024, 0.012, 0.075), Vector3(0, -0.011, 0), frame)
	box(model, "RecoilShield", Vector3(0.026, 0.048, 0.012), Vector3(0, 0.013, 0.033), frame)
	box(model, "FrontFrame", Vector3(0.022, 0.04, 0.008), Vector3(0, 0.016, -0.033), frame)
	var barrel_z := -0.037 - barrel * 0.5
	cyl(model, "Barrel", 0.0095 if barrel < 0.1 else 0.0105, barrel, Vector3(0, 0.026, barrel_z), frame)
	box(model, "Rib", Vector3(0.008, 0.006, barrel), Vector3(0, 0.036, barrel_z), frame)
	box(model, "Underlug", Vector3(0.012, 0.014, barrel * 0.9), Vector3(0, 0.011, barrel_z + barrel * 0.05), frame)
	cyl(model, "Bore", 0.004, 0.002, Vector3(0, 0.026, -0.037 - barrel - 0.0005), "dark")
	box(model, "FrontSight", Vector3(0.003, 0.009, 0.008), Vector3(0, 0.043, -0.037 - barrel + 0.008), "sight")
	box(model, "RearSight", Vector3(0.012, 0.005, 0.006), Vector3(0, 0.043, 0.032), "dark")
	var grip_size := Vector3(0.028, 0.08, 0.036) if barrel < 0.1 else Vector3(0.03, 0.105, 0.042)
	box(model, "Grip", grip_size, Vector3(0, -0.012 - grip_size.y * 0.45, 0.055), grip_mat, Vector3(-20, 0, 0))
	box(model, "GuardBottom", Vector3(0.006, 0.004, 0.04), Vector3(0, -0.033, -0.004), frame)
	box(model, "GuardFront", Vector3(0.006, 0.018, 0.004), Vector3(0, -0.024, -0.024), frame)
	box(model, "Trigger", Vector3(0.005, 0.02, 0.006), Vector3(0, -0.021, -0.006), "steel")
	var hammer := node3d(model, "Hammer", Vector3(0, 0.03, 0.04))
	box(hammer, "HammerMesh", Vector3(0.007, 0.022, 0.01), Vector3(0, 0.006, 0.002), "dark")
	box(hammer, "Spur", Vector3(0.007, 0.006, 0.012), Vector3(0, 0.016, 0.008), "dark")
	box(model, "Latch", Vector3(0.004, 0.008, 0.012), Vector3(-0.0145, 0.014, 0.034), "dark")
	var crane := node3d(model, "Crane", Vector3(-0.011, -0.004, 0))
	box(crane, "CraneArm", Vector3(0.005, 0.016, 0.006), Vector3(0.004, 0.008, -0.027), frame)
	var cylinder := node3d(crane, "Cylinder", Vector3(0.011, 0.018, 0))
	cyl(cylinder, "CylinderMesh", 0.019, 0.048, Vector3.ZERO, frame, Vector3(90, 0, 0), -1.0, 18)
	muzzle(Vector3(0, 0.026, -0.037 - barrel - 0.003), 0.04, 4.0)
	marker("GripPoint", Vector3(0, -0.032, 0.05))
	shape(Vector3(0.04, 0.055, 0.08 + barrel), Vector3(0, 0.015, -barrel * 0.5))
	shape(grip_size + Vector3(0.002, 0, 0.004), Vector3(0, -0.012 - grip_size.y * 0.45, 0.055), Vector3(-20, 0, 0))
	finish(file)


# --- Submachine gun, rifles ---

func build_smg() -> void:
	begin("Smg", MAGAZINE_GUN, 2.4, {
		"magazine_kind": "smg", "magazine_scene": load(ITEMS + "smg_magazine.tscn"), "start_magazine_rounds": 30, "magazine_capacity": 30,
		"slide_travel": 0.03, "rack_grab_distance": 0.07, "automatic": true, "fire_interval": 0.07, "damage": 20.0, "bullet_force": 7.0,
		"recoil_angle_deg": 3.0, "recoil_distance": 0.012, "recoil_recovery": 16.0, "sound": "smg", "haptic_strength": 0.4})
	box(model, "Receiver", Vector3(0.034, 0.055, 0.3), Vector3(0, 0.02, -0.05), "black")
	box(model, "Rail", Vector3(0.02, 0.007, 0.22), Vector3(0, 0.051, -0.06), "dark")
	cyl(model, "Barrel", 0.009, 0.08, Vector3(0, 0.025, -0.24), "black")
	cyl(model, "Bore", 0.0045, 0.002, Vector3(0, 0.025, -0.2805), "dark")
	box(model, "FrontSight", Vector3(0.006, 0.022, 0.008), Vector3(0, 0.064, -0.17), "black")
	box(model, "FrontSightTip", Vector3(0.004, 0.006, 0.006), Vector3(0, 0.076, -0.17), "sight")
	box(model, "RearSight", Vector3(0.02, 0.018, 0.012), Vector3(0, 0.064, 0.07), "black")
	box(model, "Grip", Vector3(0.026, 0.08, 0.034), Vector3(0, -0.045, 0.05), "polymer", Vector3(-15, 0, 0))
	box(model, "MagWellMesh", Vector3(0.03, 0.04, 0.038), Vector3(0, -0.025, -0.04), "black")
	box(model, "ForeGripMesh", Vector3(0.026, 0.075, 0.03), Vector3(0, -0.035, -0.15), "polymer")
	box(model, "StockWireL", Vector3(0.006, 0.006, 0.2), Vector3(-0.012, 0.02, 0.2), "steel")
	box(model, "StockWireR", Vector3(0.006, 0.006, 0.2), Vector3(0.012, 0.02, 0.2), "steel")
	box(model, "ButtPlate", Vector3(0.03, 0.08, 0.012), Vector3(0, 0.005, 0.3), "rubber")
	trigger_group(0.01, -0.012)
	box(model, "PortMesh", Vector3(0.003, 0.014, 0.035), Vector3(0.0175, 0.025, -0.03), "dark")
	box(model, "Slide", Vector3(0.002, 0.012, 0.03), Vector3(0.0185, 0.025, -0.03), "steel")
	box(model, "ChargingHandle", Vector3(0.012, 0.01, 0.012), Vector3(-0.022, 0.03, -0.12), "black")
	mag_visual(Vector3(0, -0.045, -0.04), 0, Vector3(0.024, 0.16, 0.032), 0.02)
	muzzle(Vector3(0, 0.025, -0.285), 0.03)
	marker("GripPoint", Vector3(0, -0.03, 0.05))
	marker("ForeGrip", Vector3(0, -0.04, -0.15))
	marker("MagWell", Vector3(0, -0.045, -0.04))
	marker("EjectionPort", Vector3(0.035, 0.028, -0.03))
	marker("SlideRear", Vector3(-0.022, 0.03, -0.12))
	mounts(Vector3(0, 0.025, -0.28), Vector3(0, 0.055, -0.06), Vector3(0.017, 0.02, -0.13))
	ammo_label(Vector3(0, 0.062, 0.09), "0+30")
	shape(Vector3(0.042, 0.07, 0.6), Vector3(0, 0.012, 0.0))
	shape(Vector3(0.028, 0.08, 0.036), Vector3(0, -0.045, 0.05), Vector3(-15, 0, 0))
	shape(Vector3(0.028, 0.075, 0.032), Vector3(0, -0.035, -0.15))
	shape(Vector3(0.03, 0.05, 0.04), Vector3(0, -0.03, -0.04))
	finish("smg.tscn")


## Battle rifle (wood, iron sights) or DMR (black, longer barrel, scope).
func build_battle_rifle(dmr: bool) -> void:
	var furniture := "polymer" if dmr else "wood"
	var props := {
		"magazine_kind": "battle", "magazine_scene": load(ITEMS + "battle_magazine.tscn"), "start_magazine_rounds": 20, "magazine_capacity": 20,
		"slide_travel": 0.035, "rack_grab_distance": 0.07, "fire_interval": 0.2 if dmr else 0.14, "damage": 60.0 if dmr else 45.0,
		"bullet_force": 22.0 if dmr else 18.0, "max_range": 1000.0 if dmr else 300.0, "casing_scene": load(ITEMS + "round_762.tscn"),
		"recoil_angle_deg": 8.0 if dmr else 9.0, "recoil_distance": 0.03, "recoil_recovery": 9.0, "sound": "rifle", "haptic_strength": 0.8}
	if dmr:
		props["start_attachments"] = _scenes(["scope_4x.tscn"])
	begin("Dmr" if dmr else "BattleRifle", MAGAZINE_GUN, 4.6 if dmr else 4.2, props)
	var barrel := 0.32 if dmr else 0.26
	box(model, "Receiver", Vector3(0.032, 0.05, 0.26), Vector3(0, 0.025, 0), "black")
	box(model, "Handguard", Vector3(0.042, 0.042, 0.28), Vector3(0, 0.028, -0.27), furniture)
	cyl(model, "Barrel", 0.009, barrel, Vector3(0, 0.03, -0.41 - barrel * 0.5), "black")
	cyl(model, "FlashHider", 0.012, 0.05, Vector3(0, 0.03, -0.41 - barrel - 0.025), "black", Vector3(90, 0, 0), -1.0, 6)
	cyl(model, "Bore", 0.0045, 0.002, Vector3(0, 0.03, -0.41 - barrel - 0.051), "dark")
	box(model, "GasBlock", Vector3(0.02, 0.03, 0.02), Vector3(0, 0.05, -0.42), "black")
	if not dmr:
		box(model, "FrontSight", Vector3(0.006, 0.03, 0.008), Vector3(0, 0.075, -0.42), "black")
		box(model, "FrontSightTip", Vector3(0.004, 0.006, 0.006), Vector3(0, 0.092, -0.42), "sight")
		box(model, "RearSight", Vector3(0.022, 0.022, 0.016), Vector3(0, 0.06, 0.09), "black")
	box(model, "Stock", Vector3(0.038, 0.075, 0.3), Vector3(0, 0.005, 0.27), furniture, Vector3(5, 0, 0))
	box(model, "ButtPad", Vector3(0.04, 0.08, 0.015), Vector3(0, -0.008, 0.42), "rubber")
	box(model, "Grip", Vector3(0.026, 0.08, 0.034), Vector3(0, -0.045, 0.065), furniture, Vector3(-20, 0, 0))
	trigger_group(0.02, -0.015)
	box(model, "MagWellMesh", Vector3(0.03, 0.03, 0.07), Vector3(0, -0.01, -0.04), "black")
	box(model, "PortMesh", Vector3(0.003, 0.014, 0.045), Vector3(0.0165, 0.03, 0.0), "dark")
	box(model, "Slide", Vector3(0.002, 0.012, 0.04), Vector3(0.0175, 0.03, 0.0), "steel")
	box(model, "ChargingHandle", Vector3(0.022, 0.01, 0.012), Vector3(-0.024, 0.035, -0.07), "black")
	mag_visual(Vector3(0, -0.025, -0.04), 0, Vector3(0.026, 0.11, 0.065), 0.01)
	var muzzle_z := -0.41 - barrel - 0.052
	muzzle(Vector3(0, 0.03, muzzle_z), 0.04)
	marker("GripPoint", Vector3(0, -0.035, 0.062))
	marker("ForeGrip", Vector3(0, 0.008, -0.27))
	marker("MagWell", Vector3(0, -0.025, -0.04))
	marker("EjectionPort", Vector3(0.032, 0.03, 0.0))
	marker("SlideRear", Vector3(-0.024, 0.035, -0.07))
	mounts(Vector3(0, 0.03, muzzle_z), Vector3(0, 0.05, 0.0), Vector3(0.021, 0.028, -0.3))
	if dmr:
		ammo_label(Vector3(0.026, 0.03, 0.05), "0+20", Vector3(0, 90, 0))
	else:
		ammo_label(Vector3(0, 0.07, 0.11), "0+20")
	var length := 0.43 - muzzle_z
	shape(Vector3(0.046, 0.085, length), Vector3(0, 0.02, (0.43 + muzzle_z) * 0.5))
	shape(Vector3(0.028, 0.08, 0.036), Vector3(0, -0.045, 0.065), Vector3(-20, 0, 0))
	shape(Vector3(0.03, 0.08, 0.07), Vector3(0, -0.04, -0.04))
	if dmr:
		shape(Vector3(0.045, 0.05, 0.36), Vector3(0, 0.085, 0.0))
	finish("dmr.tscn" if dmr else "battle_rifle.tscn")


func build_sniper() -> void:
	begin("SniperRifle", MAGAZINE_GUN, 5.5, {
		"magazine_kind": "sniper", "magazine_scene": load(ITEMS + "sniper_magazine.tscn"), "start_magazine_rounds": 5, "magazine_capacity": 5,
		"manual_action": true, "slide_travel": 0.07, "rack_grab_distance": 0.09, "fire_interval": 0.25, "damage": 150.0,
		"bullet_force": 30.0, "max_range": 1200.0, "casing_scene": load(ITEMS + "round_762.tscn"),
		"start_attachments": _scenes(["scope_8x.tscn", "rangefinder.tscn"]),
		"recoil_angle_deg": 14.0, "recoil_distance": 0.04, "recoil_recovery": 6.0, "sound": "sniper", "haptic_strength": 1.0})
	box(model, "Stock", Vector3(0.04, 0.065, 0.62), Vector3(0, 0.005, -0.07), "od")
	box(model, "Butt", Vector3(0.04, 0.11, 0.2), Vector3(0, -0.01, 0.33), "od")
	box(model, "ButtPad", Vector3(0.042, 0.115, 0.015), Vector3(0, -0.01, 0.437), "rubber")
	box(model, "CheekRest", Vector3(0.034, 0.02, 0.15), Vector3(0, 0.055, 0.3), "od")
	box(model, "Grip", Vector3(0.03, 0.075, 0.035), Vector3(0, -0.05, 0.12), "od", Vector3(-20, 0, 0))
	cyl(model, "Receiver", 0.016, 0.22, Vector3(0, 0.045, -0.02), "black")
	cyl(model, "Barrel", 0.0095, 0.62, Vector3(0, 0.045, -0.44), "black")
	box(model, "MuzzleBrake", Vector3(0.026, 0.022, 0.04), Vector3(0, 0.045, -0.77), "black")
	cyl(model, "Bore", 0.0045, 0.002, Vector3(0, 0.045, -0.791), "dark")
	var bolt := node3d(model, "Slide", Vector3(0, 0.045, 0.06))
	cyl(bolt, "BoltBody", 0.009, 0.07, Vector3.ZERO, "steel")
	box(bolt, "Handle", Vector3(0.04, 0.008, 0.008), Vector3(0.028, 0, 0.012), "steel")
	sphere(bolt, "Knob", 0.009, Vector3(0.05, -0.004, 0.012), "black")
	trigger_group(0.065, -0.025)
	box(model, "BipodLeft", Vector3(0.008, 0.008, 0.22), Vector3(-0.014, -0.035, -0.27), "black")
	box(model, "BipodRight", Vector3(0.008, 0.008, 0.22), Vector3(0.014, -0.035, -0.27), "black")
	mag_visual(Vector3(0, -0.028, -0.04), 0, Vector3(0.028, 0.04, 0.075), 0.012)
	mounts(Vector3(0, 0.045, -0.79), Vector3(0, 0.061, -0.03), Vector3(0.02, 0.0, -0.28))
	muzzle(Vector3(0, 0.045, -0.792), 0.045, 4.0)
	marker("GripPoint", Vector3(0, -0.035, 0.12))
	marker("ForeGrip", Vector3(0, -0.01, -0.3))
	marker("MagWell", Vector3(0, -0.028, -0.04))
	marker("EjectionPort", Vector3(0.035, 0.05, 0.0))
	marker("SlideRear", Vector3(0.05, 0.045, 0.072))
	ammo_label(Vector3(0.0215, 0.012, 0.05), "0+5", Vector3(0, 90, 0))
	shape(Vector3(0.05, 0.09, 1.24), Vector3(0, 0.02, -0.18))
	shape(Vector3(0.055, 0.06, 0.42), Vector3(0, 0.105, -0.03))
	shape(Vector3(0.032, 0.08, 0.038), Vector3(0, -0.05, 0.12), Vector3(-20, 0, 0))
	finish("sniper.tscn")


func build_lmg() -> void:
	begin("Lmg", MAGAZINE_GUN, 8.0, {
		"magazine_kind": "lmg", "magazine_scene": load(ITEMS + "lmg_magazine.tscn"), "start_magazine_rounds": 100, "magazine_capacity": 100,
		"slide_travel": 0.04, "rack_grab_distance": 0.08, "automatic": true, "fire_interval": 0.075, "damage": 24.0, "bullet_force": 9.0,
		"max_range": 300.0, "casing_scene": load(ITEMS + "rifle_round.tscn"),
		"recoil_angle_deg": 3.0, "recoil_distance": 0.015, "recoil_recovery": 14.0, "sound": "rifle", "haptic_strength": 0.6})
	box(model, "Receiver", Vector3(0.05, 0.07, 0.32), Vector3(0, 0.025, 0), "black")
	box(model, "FeedCover", Vector3(0.052, 0.015, 0.2), Vector3(0, 0.067, -0.02), "black")
	cyl(model, "Barrel", 0.011, 0.42, Vector3(0, 0.035, -0.37), "black")
	box(model, "Handguard", Vector3(0.055, 0.05, 0.24), Vector3(0, 0.03, -0.28), "polymer")
	box(model, "FrontSight", Vector3(0.006, 0.03, 0.008), Vector3(0, 0.065, -0.55), "black")
	cyl(model, "FlashHider", 0.014, 0.06, Vector3(0, 0.035, -0.61), "black", Vector3(90, 0, 0), -1.0, 6)
	cyl(model, "Bore", 0.005, 0.002, Vector3(0, 0.035, -0.641), "dark")
	box(model, "CarryHandle", Vector3(0.012, 0.012, 0.12), Vector3(0, 0.11, -0.25), "black")
	box(model, "CarryLegFront", Vector3(0.012, 0.04, 0.012), Vector3(0, 0.09, -0.3), "black")
	box(model, "CarryLegRear", Vector3(0.012, 0.04, 0.012), Vector3(0, 0.09, -0.2), "black")
	box(model, "BipodLeft", Vector3(0.01, 0.01, 0.25), Vector3(-0.02, -0.005, -0.47), "black")
	box(model, "BipodRight", Vector3(0.01, 0.01, 0.25), Vector3(0.02, -0.005, -0.47), "black")
	box(model, "Stock", Vector3(0.04, 0.08, 0.26), Vector3(0, 0.01, 0.29), "polymer")
	box(model, "ButtPad", Vector3(0.042, 0.085, 0.015), Vector3(0, 0.01, 0.427), "rubber")
	box(model, "Grip", Vector3(0.028, 0.085, 0.036), Vector3(0, -0.05, 0.08), "polymer", Vector3(-20, 0, 0))
	trigger_group(0.035, -0.02)
	box(model, "PortMesh", Vector3(0.003, 0.016, 0.05), Vector3(0.0255, 0.03, 0.0), "dark")
	box(model, "Slide", Vector3(0.002, 0.014, 0.045), Vector3(0.0265, 0.03, 0.0), "steel")
	box(model, "ChargingHandle", Vector3(0.02, 0.012, 0.014), Vector3(0.03, 0.03, -0.1), "black")
	mag_visual(Vector3(0, -0.01, -0.08), 0, Vector3(0.08, 0.11, 0.12), 0.0, "od")
	muzzle(Vector3(0, 0.035, -0.642), 0.04)
	marker("GripPoint", Vector3(0, -0.04, 0.075))
	marker("ForeGrip", Vector3(0, 0.005, -0.28))
	marker("MagWell", Vector3(0, -0.01, -0.08))
	marker("EjectionPort", Vector3(0.045, 0.03, 0.0))
	marker("SlideRear", Vector3(0.03, 0.03, -0.1))
	ammo_label(Vector3(0, 0.085, 0.1), "0+100")
	mounts(Vector3(0, 0.035, -0.64), Vector3(0, 0.075, -0.02), Vector3(0.028, 0.03, -0.3))
	shape(Vector3(0.06, 0.1, 1.1), Vector3(0, 0.025, -0.14))
	shape(Vector3(0.03, 0.085, 0.038), Vector3(0, -0.05, 0.08), Vector3(-20, 0, 0))
	shape(Vector3(0.08, 0.11, 0.12), Vector3(0, -0.065, -0.08))
	finish("lmg.tscn")


# --- Shotguns ---

func build_auto_shotgun() -> void:
	begin("AutoShotgun", MAGAZINE_GUN, 4.0, {
		"magazine_kind": "shotgun_box", "magazine_scene": load(ITEMS + "shotgun_magazine.tscn"), "start_magazine_rounds": 8, "magazine_capacity": 8,
		"slide_travel": 0.035, "rack_grab_distance": 0.08, "fire_interval": 0.2, "damage": 13.0, "bullet_force": 32.0,
		"pellets": 8, "spread_deg": 5.0, "casing_scene": load(ITEMS + "shell.tscn"),
		"recoil_angle_deg": 11.0, "recoil_distance": 0.03, "recoil_recovery": 8.0, "sound": "shotgun", "haptic_strength": 1.0})
	box(model, "Receiver", Vector3(0.042, 0.07, 0.3), Vector3(0, 0.02, -0.02), "black")
	box(model, "Rail", Vector3(0.02, 0.007, 0.2), Vector3(0, 0.0585, -0.02), "dark")
	cyl(model, "Barrel", 0.012, 0.32, Vector3(0, 0.04, -0.33), "black")
	box(model, "Handguard", Vector3(0.046, 0.04, 0.2), Vector3(0, 0.012, -0.26), "polymer")
	cyl(model, "Bore", 0.009, 0.002, Vector3(0, 0.04, -0.4905), "dark")
	box(model, "FrontSight", Vector3(0.006, 0.02, 0.008), Vector3(0, 0.06, -0.45), "sight")
	box(model, "RearSight", Vector3(0.02, 0.02, 0.012), Vector3(0, 0.07, 0.08), "black")
	box(model, "Grip", Vector3(0.028, 0.085, 0.036), Vector3(0, -0.05, 0.07), "polymer", Vector3(-20, 0, 0))
	box(model, "Stock", Vector3(0.04, 0.08, 0.26), Vector3(0, 0.005, 0.24), "polymer")
	box(model, "ButtPad", Vector3(0.042, 0.085, 0.015), Vector3(0, 0.005, 0.377), "rubber")
	trigger_group(0.03, -0.02)
	box(model, "PortMesh", Vector3(0.003, 0.02, 0.05), Vector3(0.0215, 0.03, -0.02), "dark")
	box(model, "Slide", Vector3(0.002, 0.018, 0.045), Vector3(0.0225, 0.03, -0.02), "steel")
	box(model, "ChargingHandle", Vector3(0.02, 0.012, 0.014), Vector3(0.025, 0.03, -0.1), "black")
	mag_visual(Vector3(0, -0.015, -0.08), 0, Vector3(0.04, 0.12, 0.075), 0.0)
	muzzle(Vector3(0, 0.04, -0.492), 0.05, 5.0)
	marker("GripPoint", Vector3(0, -0.04, 0.065))
	marker("ForeGrip", Vector3(0, 0.005, -0.26))
	marker("MagWell", Vector3(0, -0.015, -0.08))
	marker("EjectionPort", Vector3(0.04, 0.03, -0.02))
	marker("SlideRear", Vector3(0.025, 0.03, -0.1))
	ammo_label(Vector3(0, 0.07, 0.12), "0+8")
	mounts(null, Vector3(0, 0.062, -0.02), Vector3(0.023, 0.012, -0.27))
	shape(Vector3(0.05, 0.09, 0.88), Vector3(0, 0.02, -0.06))
	shape(Vector3(0.03, 0.085, 0.038), Vector3(0, -0.05, 0.07), Vector3(-20, 0, 0))
	shape(Vector3(0.04, 0.12, 0.075), Vector3(0, -0.075, -0.08))
	finish("auto_shotgun.tscn")


func build_double_barrel() -> void:
	begin("DoubleBarrel", "res://scripts/break_action.gd", 3.2, {
		"damage": 16.0, "bullet_force": 40.0, "pellets": 9, "spread_deg": 3.5, "fire_interval": 0.2,
		"casing_scene": load(ITEMS + "shell.tscn"), "recoil_angle_deg": 16.0, "recoil_distance": 0.035, "recoil_recovery": 7.0,
		"sound": "shotgun", "haptic_strength": 1.0})
	box(model, "Receiver", Vector3(0.042, 0.048, 0.065), Vector3(0, 0.018, 0.035), "steel")
	box(model, "TopLever", Vector3(0.008, 0.004, 0.025), Vector3(0, 0.044, 0.05), "blued")
	box(model, "Wrist", Vector3(0.034, 0.05, 0.12), Vector3(0, 0.002, 0.12), "darkwood", Vector3(10, 0, 0))
	box(model, "Butt", Vector3(0.038, 0.11, 0.24), Vector3(0, -0.035, 0.29), "darkwood", Vector3(8, 0, 0))
	box(model, "ButtPad", Vector3(0.04, 0.115, 0.015), Vector3(0, -0.05, 0.41), "rubber", Vector3(8, 0, 0))
	box(model, "GuardBottom", Vector3(0.006, 0.004, 0.045), Vector3(0, -0.022, 0.04), "blued")
	box(model, "Trigger", Vector3(0.005, 0.016, 0.005), Vector3(0, -0.014, 0.033), "blued")
	box(model, "Trigger2", Vector3(0.005, 0.016, 0.005), Vector3(0, -0.014, 0.046), "blued")
	var barrels := node3d(model, "Barrels", Vector3(0, -0.005, 0))
	for side in [1.0, -1.0]:
		var n := "Right" if side > 0.0 else "Left"
		cyl(barrels, "Barrel" + n, 0.011, 0.6, Vector3(0.0115 * side, 0.027, -0.3), "blued")
		cyl(barrels, "Bore" + n, 0.009, 0.002, Vector3(0.0115 * side, 0.027, -0.6005), "dark")
		marker("Chamber" + n, Vector3(0.0115 * side, 0.027, 0), Vector3.ZERO, barrels)
	box(barrels, "Rib", Vector3(0.008, 0.006, 0.6), Vector3(0, 0.04, -0.3), "blued")
	box(barrels, "Forend", Vector3(0.036, 0.026, 0.2), Vector3(0, 0.007, -0.12), "darkwood")
	sphere(barrels, "Bead", 0.0028, Vector3(0, 0.046, -0.592), "brass")
	muzzle(Vector3(0, 0.022, -0.605), 0.06, 6.0)
	marker("GripPoint", Vector3(0, -0.005, 0.11))
	marker("ForeGrip", Vector3(0, 0.0, -0.13))
	shape(Vector3(0.046, 0.06, 0.68), Vector3(0, 0.016, -0.27))
	shape(Vector3(0.04, 0.11, 0.36), Vector3(0, -0.02, 0.24))
	finish("double_barrel.tscn")


func build_riot_shotgun() -> void:
	begin("RiotShotgun", "res://scripts/pump_shotgun.gd", 3.0, {
		"tube_capacity": 5, "start_tube": 5, "pump_travel": 0.08, "damage": 14.0, "bullet_force": 34.0,
		"pellets": 9, "spread_deg": 5.0, "fire_interval": 0.25, "casing_scene": load(ITEMS + "shell.tscn"),
		"recoil_angle_deg": 12.0, "recoil_distance": 0.035, "recoil_recovery": 7.0, "sound": "shotgun", "haptic_strength": 1.0})
	box(model, "Receiver", Vector3(0.034, 0.055, 0.2), Vector3(0, 0.015, 0), "black")
	cyl(model, "Barrel", 0.011, 0.36, Vector3(0, 0.03, -0.28), "black")
	box(model, "HeatShield", Vector3(0.026, 0.01, 0.26), Vector3(0, 0.045, -0.26), "dark")
	cyl(model, "Tube", 0.011, 0.3, Vector3(0, 0.005, -0.25), "black")
	cyl(model, "TubeCap", 0.0125, 0.016, Vector3(0, 0.005, -0.405), "black")
	cyl(model, "Bore", 0.009, 0.002, Vector3(0, 0.03, -0.4605), "dark")
	sphere(model, "Bead", 0.0028, Vector3(0, 0.044, -0.45), "sight")
	var pump := box(model, "Pump", Vector3(0.044, 0.044, 0.15), Vector3(0, 0.004, -0.24), "polymer")
	for i in 4:
		box(pump, "Groove%d" % i, Vector3(0.0455, 0.0455, 0.005), Vector3(0, 0, -0.045 + 0.03 * i), "dark")
	box(model, "Grip", Vector3(0.028, 0.085, 0.036), Vector3(0, -0.04, 0.06), "polymer", Vector3(-20, 0, 0))
	box(model, "Stock", Vector3(0.036, 0.07, 0.26), Vector3(0, -0.01, 0.23), "polymer")
	box(model, "ButtPad", Vector3(0.038, 0.075, 0.015), Vector3(0, -0.01, 0.367), "rubber")
	trigger_group(0.035, -0.018)
	box(model, "PortMesh", Vector3(0.003, 0.018, 0.05), Vector3(0.0165, 0.022, -0.02), "dark")
	box(model, "LoadingPortMesh", Vector3(0.022, 0.002, 0.07), Vector3(0, -0.0128, -0.03), "dark")
	muzzle(Vector3(0, 0.03, -0.465), 0.05, 5.0)
	marker("GripPoint", Vector3(0, -0.03, 0.058))
	marker("ForeGrip", Vector3(0, 0.004, -0.24))
	marker("LoadingPort", Vector3(0, -0.03, -0.03))
	marker("EjectionPort", Vector3(0.032, 0.022, -0.02))
	ammo_label(Vector3(0, 0.055, 0.09), "0+5")
	mounts(null, Vector3(0, 0.0425, 0.0), Vector3(0.012, 0.03, -0.38))
	shape(Vector3(0.05, 0.1, 0.84), Vector3(0, 0.0, -0.045))
	finish("riot_shotgun.tscn")


# --- Melee and throwables ---

func _hit_area(pos: Vector3, size: Vector3) -> void:
	var area := Area3D.new()
	area.name = "HitArea"
	area.position = pos
	area.collision_layer = 0
	area.collision_mask = 29
	area.monitorable = false
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	var collision := CollisionShape3D.new()
	collision.name = "CollisionShape3D"
	collision.shape = box_shape
	area.add_child(collision)
	item.add_child(area)


func build_knife() -> void:
	begin("Knife", "res://scripts/melee.gd", 0.3, {"hit_force_per_speed": 1.5, "min_hit_speed": 1.5, "damage_per_speed": 14.0, "min_damage": 25.0, "max_damage": 90.0})
	box(model, "Handle", Vector3(0.022, 0.026, 0.11), Vector3(0, 0, 0.01), "rubber")
	box(model, "Guard", Vector3(0.012, 0.05, 0.008), Vector3(0, 0, -0.048), "steel")
	box(model, "Blade", Vector3(0.004, 0.03, 0.15), Vector3(0, 0.003, -0.125), "blade")
	box(model, "Tip", Vector3(0.004, 0.018, 0.035), Vector3(0, -0.003, -0.212), "blade", Vector3(-20, 0, 0))
	box(model, "Pommel", Vector3(0.024, 0.028, 0.01), Vector3(0, 0, 0.068), "steel")
	marker("GripPoint", Vector3(0, 0, 0.0))
	_hit_area(Vector3(0, 0, -0.15), Vector3(0.05, 0.06, 0.2))
	shape(Vector3(0.05, 0.04, 0.3), Vector3(0, 0, -0.07))
	finish("knife.tscn")


func build_machete() -> void:
	begin("Machete", "res://scripts/melee.gd", 0.6, {"hit_force_per_speed": 2.5, "min_hit_speed": 1.8, "damage_per_speed": 13.0, "min_damage": 30.0, "max_damage": 100.0})
	box(model, "Handle", Vector3(0.024, 0.03, 0.13), Vector3(0, 0, 0.02), "wood")
	box(model, "Blade", Vector3(0.004, 0.055, 0.42), Vector3(0, 0.008, -0.255), "blade")
	box(model, "Spine", Vector3(0.005, 0.006, 0.42), Vector3(0, 0.033, -0.255), "steel")
	marker("GripPoint", Vector3(0, 0, 0.02))
	_hit_area(Vector3(0, 0.008, -0.3), Vector3(0.05, 0.09, 0.4))
	shape(Vector3(0.05, 0.07, 0.56), Vector3(0, 0.004, -0.18))
	finish("machete.tscn")


func build_sledgehammer() -> void:
	begin("Sledgehammer", "res://scripts/melee.gd", 4.5, {"hit_force_per_speed": 7.0, "min_hit_speed": 1.5, "damage_per_speed": 16.0, "min_damage": 40.0, "max_damage": 150.0})
	cyl(model, "Handle", 0.016, 0.8, Vector3(0, 0, -0.33), "wood")
	box(model, "Head", Vector3(0.075, 0.17, 0.075), Vector3(0, 0, -0.74), "steel")
	box(model, "Grip", Vector3(0.036, 0.036, 0.16), Vector3(0, 0, 0.0), "rubber")
	marker("GripPoint", Vector3(0, 0, 0.0))
	_hit_area(Vector3(0, 0, -0.74), Vector3(0.14, 0.24, 0.14))
	shape(Vector3(0.035, 0.035, 0.8), Vector3(0, 0, -0.33))
	shape(Vector3(0.075, 0.17, 0.075), Vector3(0, 0, -0.74))
	finish("sledgehammer.tscn")


func build_grenade() -> void:
	begin("Grenade", "res://scripts/grenade.gd", 0.4, {})
	cyl(model, "Body", 0.028, 0.07, Vector3.ZERO, "od", Vector3.ZERO, -1.0, 14)
	cyl(model, "Cap", 0.014, 0.015, Vector3(0, 0.042, 0), "steel", Vector3.ZERO)
	var spoon := node3d(model, "Spoon", Vector3.ZERO)
	box(spoon, "SpoonMesh", Vector3(0.008, 0.06, 0.012), Vector3(0.03, 0.015, 0), "steel")
	var pin := node3d(model, "Pin", Vector3(0, 0.045, 0))
	cyl(pin, "Ring", 0.011, 0.003, Vector3(0.022, 0, 0), "steel", Vector3(0, 0, 90))
	sphere(model, "Blink", 0.006, Vector3(0, 0.052, 0), "blink")
	marker("GripPoint", Vector3.ZERO)
	shape(Vector3(0.056, 0.09, 0.056), Vector3(0, 0.005, 0))
	finish("grenade.tscn")


# --- Attachments ---

## Adds the mount points attachments clip onto. Pass null to leave one out.
## `under` puts the side mount under the barrel (pistols) instead of on the right side.
func mounts(muzzle_pos: Variant, top_pos: Variant, side_pos: Variant, under := false) -> void:
	if muzzle_pos != null:
		marker("MountMuzzle", muzzle_pos)
	if top_pos != null:
		marker("MountTop", top_pos)
	if side_pos != null:
		marker("MountSide", side_pos, Vector3(0, 0, -90) if under else Vector3.ZERO)


func _scenes(files: Array) -> Array[PackedScene]:
	var list: Array[PackedScene] = []
	for file: String in files:
		list.append(load(ITEMS + file))
	return list


func build_attachments() -> void:
	_muzzle_device("suppressor.tscn", "Suppressor", 0, 0.019, 0.19, 0.35)
	_muzzle_device("silencer.tscn", "Silencer", 1, 0.014, 0.13, 0.2)
	_side_device("laser.tscn", "LaserSight", 2)
	_side_device("flashlight.tscn", "Flashlight", 3)
	_side_device("laser_light.tscn", "LaserLight", 4)
	_red_dot()
	_scope_attachment("scope_4x.tscn", "Scope4x", 0.26, 0.016, 12.0)
	_scope_attachment("scope_8x.tscn", "Scope8x", 0.32, 0.018, 5.0)


func _attachment(name: String, kind: int, slot: String, mass: float) -> void:
	begin(name, "res://scripts/attachment.gd", mass, {"kind": kind, "slot": slot})


func _muzzle_device(file: String, name: String, kind: int, radius: float, length: float, mass: float) -> void:
	_attachment(name, kind, "muzzle", mass)
	cyl(model, "Body", radius, length, Vector3(0, 0, -length * 0.5), "black", Vector3(90, 0, 0), -1.0, 16)
	cyl(model, "Cap", radius * 0.95, 0.006, Vector3(0, 0, -length - 0.002), "steel", Vector3(90, 0, 0), -1.0, 16)
	cyl(model, "Bore", radius * 0.35, 0.002, Vector3(0, 0, -length - 0.0055), "dark")
	box(model, "Band", Vector3(radius * 2.05, radius * 2.05, 0.01), Vector3(0, 0, -0.012), "steel")
	marker("GripPoint", Vector3(0, 0, -length * 0.5))
	shape(Vector3(radius * 2.0, radius * 2.0, length), Vector3(0, 0, -length * 0.5))
	finish(file)


func _side_device(file: String, name: String, kind: int) -> void:
	_attachment(name, kind, "side", 0.15)
	var x := 0.015
	if kind == 3:
		cyl(model, "Body", 0.014, 0.09, Vector3(x + 0.002, 0, -0.03), "black", Vector3(90, 0, 0), -1.0, 14)
		cyl(model, "Lens", 0.0125, 0.002, Vector3(x + 0.002, 0, -0.0755), "blink" if false else "flash")
		marker("Emitter", Vector3(x + 0.002, 0, -0.077))
	else:
		var size := Vector3(0.02, 0.022, 0.045) if kind == 2 else Vector3(0.026, 0.03, 0.065)
		box(model, "Body", size, Vector3(x, 0, -size.z * 0.5 + 0.005), "black" if kind == 2 else "od")
		box(model, "Rail", Vector3(0.006, 0.016, size.z * 0.8), Vector3(0.003, 0, -size.z * 0.5 + 0.005), "dark")
		sphere(model, "LaserLens", 0.0035, Vector3(x, 0.005, -size.z + 0.005), "blink")
		if kind == 4:
			cyl(model, "Lens", 0.009, 0.002, Vector3(x, -0.006, -size.z + 0.004), "flash")
		marker("Emitter", Vector3(x, 0.005, -size.z + 0.003))
	marker("GripPoint", Vector3(x, 0, -0.02))
	shape(Vector3(0.03, 0.032, 0.07), Vector3(x, 0, -0.03))
	finish(file)


func _red_dot() -> void:
	_attachment("RedDot", 5, "top", 0.2)
	box(model, "Base", Vector3(0.03, 0.012, 0.045), Vector3(0, 0.006, 0), "black")
	box(model, "PostLeft", Vector3(0.004, 0.034, 0.03), Vector3(-0.017, 0.029, 0), "black")
	box(model, "PostRight", Vector3(0.004, 0.034, 0.03), Vector3(0.017, 0.029, 0), "black")
	box(model, "Hood", Vector3(0.038, 0.004, 0.03), Vector3(0, 0.048, 0), "black")
	var shader := Shader.new()
	shader.code = "shader_type spatial;\nrender_mode unshaded, blend_mix, cull_disabled, shadows_disabled;\nvoid fragment() {\n\tfloat d = length(UV - 0.5);\n\tbool dot = d < 0.04;\n\tALBEDO = dot ? vec3(1.0, 0.12, 0.08) : vec3(0.45, 0.7, 0.85);\n\tALPHA = dot ? 1.0 : 0.1;\n}\n"
	var material := ShaderMaterial.new()
	material.shader = shader
	var quad := QuadMesh.new()
	quad.size = Vector2(0.03, 0.03)
	quad.material = material
	_mesh(model, "Glass", quad, Vector3(0, 0.029, 0), Vector3.ZERO)
	marker("GripPoint", Vector3(0, 0.02, 0))
	shape(Vector3(0.038, 0.05, 0.045), Vector3(0, 0.025, 0))
	finish("red_dot.tscn")


func _scope_attachment(file: String, name: String, length: float, radius: float, zoom: float) -> void:
	_attachment(name, 6, "top", 0.5)
	var height := 0.042
	box(model, "RingFront", Vector3(0.012, 0.03, 0.016), Vector3(0, 0.015, -length * 0.25), "black")
	box(model, "RingRear", Vector3(0.012, 0.03, 0.016), Vector3(0, 0.015, length * 0.2), "black")
	cyl(model, "Tube", radius, length, Vector3(0, height, 0), "black")
	cyl(model, "Objective", radius * 1.5, length * 0.22, Vector3(0, height, -length * 0.6), "black")
	cyl(model, "Eyepiece", radius * 1.3, length * 0.18, Vector3(0, height, length * 0.58), "black")
	cyl(model, "Turret", radius * 0.6, 0.025, Vector3(0, height + radius + 0.01, 0), "black", Vector3.ZERO)
	var sight := Node3D.new()
	sight.name = "Scope"
	sight.set_script(load("res://scripts/scope_sight.gd"))
	sight.set("zoom_fov", zoom)
	sight.set("lens_size", radius * 2.2)
	sight.position = Vector3(0, height, length * 0.67 + 0.001)
	item.add_child(sight)
	marker("GripPoint", Vector3(0, height, 0))
	shape(Vector3(radius * 3.0, height + radius * 1.6, length * 1.3), Vector3(0, (height + radius) * 0.5, 0))
	finish(file)
