class_name LevelBuilder
extends RefCounted
## Small helpers for building level pieces in code (used by the city, plank and marksman modes
## and the extra sandbox content).

const STAND_PAD := preload("res://scenes/props/stand_pad.tscn")
const BUTTON := preload("res://scenes/props/reset_button.tscn")
const TABLE := preload("res://scenes/props/table.tscn")

static var _grid_shader: Shader
static var _texture_materials := {}


## The grid look used everywhere in the game.
static func grid_material(base: Color, line: Color, cell := 2.0, line_width := 1.2) -> ShaderMaterial:
	if _grid_shader == null:
		_grid_shader = load("res://materials/grid.gdshader") as Shader
	var material := ShaderMaterial.new()
	material.shader = _grid_shader
	material.set_shader_parameter("base_color", base)
	material.set_shader_parameter("line_color", line)
	material.set_shader_parameter("cell_size", cell)
	material.set_shader_parameter("line_width", line_width)
	material.set_shader_parameter("roughness_value", 0.85)
	return material


static func color_material(color: Color, roughness := 0.7, glow := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if glow > 0.0:
		material.emission_enabled = true
		material.emission = Color(color.r, color.g, color.b)
		material.emission_energy_multiplier = glow
	return material


## A material from the ambientCG textures in textures/ambientcg (for example "Planks037A"),
## mapped by position (triplanar) so it tiles on any box. `meters` is how big one tile is.
## Materials are shared, so don't change the one you get.
static func texture_material(texture: String, meters := 1.0, tint := Color.WHITE) -> StandardMaterial3D:
	var key := "%s/%s/%s" % [texture, meters, tint]
	if _texture_materials.has(key):
		return _texture_materials[key]
	var base := "res://textures/ambientcg/%s_" % texture
	var material := StandardMaterial3D.new()
	material.albedo_texture = load(base + "Color.jpg") as Texture2D
	material.albedo_color = tint
	material.normal_enabled = true
	material.normal_texture = load(base + "NormalGL.jpg") as Texture2D
	material.roughness_texture = load(base + "Roughness.jpg") as Texture2D
	material.uv1_triplanar = true
	material.uv1_scale = Vector3.ONE / meters
	_texture_materials[key] = material
	return material


## A solid box (wall, floor, building...) on the world layer.
static func block(parent: Node, size: Vector3, pos: Vector3, material: Material, yaw_deg := 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation_degrees.y = yaw_deg
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = material
	body.add_child(visual)
	parent.add_child(body)
	return body


## A box you can see but not touch.
static func visual_box(parent: Node, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = material
	visual.position = pos
	parent.add_child(visual)
	return visual


static func cylinder(parent: Node, radius: float, height: float, pos: Vector3, material: Material, solid := true) -> Node3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 24
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = material
	if not solid:
		visual.position = pos
		parent.add_child(visual)
		return visual
	var body := StaticBody3D.new()
	body.position = pos
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	body.add_child(visual)
	parent.add_child(body)
	return body


static func label(parent: Node, text: String, pos: Vector3, pixel_size := 0.006, billboard := true, font_size := 48) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.pixel_size = pixel_size
	l.font_size = font_size
	l.outline_size = 12
	if billboard:
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	parent.add_child(l)
	return l


static func stand_pad(parent: Node, pos: Vector3, title: String, hold_time := 3.0) -> StandPad:
	var pad := STAND_PAD.instantiate() as StandPad
	pad.title = title
	pad.hold_time = hold_time
	pad.position = pos
	parent.add_child(pad)
	return pad


static func button(parent: Node, pos: Vector3, text: String, yaw_deg := 0.0) -> Node3D:
	var b := BUTTON.instantiate() as Node3D
	b.set("label_text", text)
	b.position = pos
	b.rotation_degrees.y = yaw_deg
	parent.add_child(b)
	return b


static func table(parent: Node, pos: Vector3, yaw_deg := 0.0) -> Node3D:
	var t := TABLE.instantiate() as Node3D
	t.position = pos
	t.rotation_degrees.y = yaw_deg
	parent.add_child(t)
	return t


## Spawns an item (gun, magazine...) from a scene path into the level.
## `keep`: a permanent item that goes back to this spot if it falls out of the world.
static func spawn_item(context: Node, path: String, where: Transform3D, keep := false) -> Grabbable:
	var item := (load(path) as PackedScene).instantiate() as Grabbable
	Grabbable.add_to_world(item, where, Vector3.ZERO, context)
	if keep:
		item.free_when_fallen = false
		item.set("_spawn_transform", where)
	return item


## Lying flat on a table: guns and magazines rest on their side like the ones in the sandbox.
static func on_side(pos: Vector3, yaw_deg := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)) * Basis(Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)), pos)


## Long guns lie on their side with the barrel pointing along +X.
static func long_gun(pos: Vector3) -> Transform3D:
	return Transform3D(Basis(Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)), pos)


## Puts an item into the player's hand (dropping whatever was there) or into a free holster.
static func give(player: XRPlayer, item: Grabbable, hand: VRHand) -> void:
	if hand:
		if hand.held and hand.held != item:
			hand.drop()
		if hand.held == null:
			hand.grab_item(item)
			return
	for slot: HolsterSlot in player.holsters.slots:
		if slot.item == null and item.can_use_slot(slot):
			item.holster_into(slot)
			return
	item.global_transform = player.camera.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, -0.4, -0.5))
	item.freeze = false


## Holsters an item, preferring the named slot.
static func holster(player: XRPlayer, item: Grabbable, preferred := "Chest") -> void:
	var slots: Array[HolsterSlot] = []
	for slot in player.holsters.slots:
		if slot.name == preferred:
			slots.push_front(slot)
		else:
			slots.append(slot)
	for slot: HolsterSlot in slots:
		if slot.item == null and item.can_use_slot(slot):
			item.holster_into(slot)
			return
	give(player, item, null)
