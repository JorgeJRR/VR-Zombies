class_name CarUpgradeItem
extends Grabbable
## A physical upgrade kit bought at the car-mode garage and installed under an open hood.

const CATALOG := {
	"turbo": {"name": "TURBO KIT", "price": 850, "color": Color(0.92, 0.28, 0.08)},
	"tires": {"name": "SPORT TYRES", "price": 500, "color": Color(0.12, 0.62, 0.9)},
	"brakes": {"name": "RACING BRAKES", "price": 450, "color": Color(0.92, 0.68, 0.12)},
}

var upgrade_id := ""


static func create(id: String) -> CarUpgradeItem:
	var item := CarUpgradeItem.new()
	item.name = "Upgrade_" + id
	item.upgrade_id = id
	item.collision_layer = 4
	item.collision_mask = 1
	item.mass = 1.5
	item.can_holster = false
	item.snap_to_grip_point = true

	var data: Dictionary = CATALOG[id]
	var material := LevelBuilder.color_material(data.color, 0.35, 0.45)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.32, 0.16, 0.24)
	var visual := MeshInstance3D.new()
	visual.name = "UpgradeCase"
	visual.mesh = mesh
	visual.material_override = material
	item.add_child(visual)

	var shape := BoxShape3D.new()
	shape.size = mesh.size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	item.add_child(collision)

	var label := Label3D.new()
	label.text = data.name
	label.font_size = 32
	label.pixel_size = 0.004
	label.position.y = 0.15
	label.modulate = Color(1.0, 0.95, 0.75)
	item.add_child(label)

	var grip := Marker3D.new()
	grip.name = "GripPoint"
	grip.position.y = -0.04
	item.add_child(grip)
	return item
