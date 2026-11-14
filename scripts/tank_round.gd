class_name TankRound
extends Grabbable
## One round for the Tiger's 8.8 cm KwK 36 gun. Take it from the ready rack, hold it behind the
## open breech and push its nose into the chamber: the breech takes it and closes by itself.
## The four kinds look different: black armour piercing shells with a red (PzGr 39) or white
## (PzGr 40) tip, a grey hollow charge shell (Gr 39 HL) and a yellow high explosive shell (SprGr).

## pen: armour (mm) it goes through at the muzzle when it hits a plate square on. Solid shot
## loses penetration as it slows down; the hollow charge's jet does not care about speed.
## damage: how hard it hits what is behind the armour. ricochet: above this angle (degrees from
## square on) it glances off. normalize: the soft cap turns the shell into the plate a little.
## drag: air resistance, same model as Ballistics. rack / stock: ready rack slots / hull stowage.
const AMMO := {
	"pzgr39": {
		"name": "PzGr 39", "kind": "APCBC-HE", "node_name": "ArmorPiercingRound",
		"speed": 773.0, "drag": 0.000113, "caliber": 88.0, "pen": 165.0, "kinetic": true,
		"damage": 95.0, "ricochet": 70.0, "normalize": 4.0,
		"body": Color(0.07, 0.07, 0.07), "tip": Color(0.72, 0.1, 0.07), "tracer": Color(1.0, 0.32, 0.12),
		"stock": 34,
	},
	"pzgr40": {
		"name": "PzGr 40", "kind": "APCR", "node_name": "TungstenCoreRound",
		"speed": 930.0, "drag": 0.000223, "caliber": 88.0, "pen": 215.0, "kinetic": true,
		"damage": 60.0, "ricochet": 62.0, "normalize": 0.0,
		"body": Color(0.07, 0.07, 0.07), "tip": Color(0.85, 0.85, 0.82), "tracer": Color(1.0, 0.5, 0.2),
		"stock": 6,
	},
	"gr39hl": {
		"name": "Gr 39 HL", "kind": "HEAT", "node_name": "HollowChargeRound",
		"speed": 600.0, "drag": 0.00014, "caliber": 88.0, "pen": 95.0, "kinetic": false,
		"damage": 70.0, "ricochet": 80.0, "normalize": 0.0,
		"body": Color(0.33, 0.35, 0.31), "tip": Color(0.86, 0.72, 0.16), "tracer": Color(1.0, 0.65, 0.3),
		"stock": 12,
	},
	"sprgr": {
		"name": "SprGr 18", "kind": "HE", "node_name": "HighExplosiveRound",
		"speed": 820.0, "drag": 0.00016, "caliber": 88.0, "pen": 18.0, "kinetic": false,
		"damage": 35.0, "ricochet": 90.0, "normalize": 0.0, "blast": true,
		"body": Color(0.6, 0.55, 0.22), "tip": Color(0.22, 0.22, 0.22), "tracer": Color(1.0, 0.8, 0.45),
		"stock": 26,
	},
}
const ORDER: Array[String] = ["pzgr39", "pzgr40", "gr39hl", "sprgr"]
const LENGTH := 0.93
## The nose is this far in front of the round's centre (the round points along -Z).
const NOSE := 0.465
const RADIUS := 0.072

var ammo := "pzgr39"

static var _materials := {}


static func make(kind: String) -> TankRound:
	var shell := TankRound.new()
	shell.ammo = kind
	shell.name = String(AMMO[kind].node_name)
	shell.mass = 20.0
	shell.collision_layer = 4
	shell.collision_mask = 1 | 4
	shell.can_holster = false
	shell.free_when_fallen = true
	shell.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	shell.freeze = true
	shell._build()
	return shell


## Where the tip of the shell is.
func nose_position() -> Vector3:
	return global_transform * Vector3(0.0, 0.0, -NOSE)


func grab(hand: VRHand) -> void:
	# PC mode carries the round in front of you, pointing ahead. In VR it stays where you grip it.
	snap_to_grip_point = hand.desktop_mode
	var crew := _crew()
	if crew:
		crew.on_round_taken(self)
	super.grab(hand)


func release(linear_vel := Vector3.ZERO, angular_vel := Vector3.ZERO) -> void:
	var crew := _crew()
	if held_by != null and crew != null and crew.on_round_released(self):
		return
	super.release(linear_vel, angular_vel)


func _crew() -> TankCrew:
	if not is_inside_tree():
		return null
	var crew := get_tree().get_first_node_in_group("tank_crew") as TankCrew
	return crew if crew != null and crew.active else null


func _build() -> void:
	var data: Dictionary = AMMO[ammo]
	var shape := CapsuleShape3D.new()
	shape.radius = RADIUS
	shape.height = LENGTH
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.rotation.x = PI * 0.5
	add_child(collision)
	var brass := _material("brass", Color(0.74, 0.58, 0.27), 0.35, 0.8)
	# Brass case (narrow at the front, wide at the base) and its rim.
	_part(0.06, RADIUS, 0.57, 0.18, brass)
	_part(0.075, 0.075, 0.015, 0.458, brass)
	# Shell body, copper driving band and the pointed nose.
	_part(0.044, 0.044, 0.24, -0.225, _material("body_" + ammo, data.body, 0.6, 0.3))
	_part(0.047, 0.047, 0.03, -0.14, _material("copper", Color(0.62, 0.32, 0.18), 0.4, 0.7))
	_part(0.008, 0.044, 0.12, -0.405, _material("tip_" + ammo, data.tip, 0.55, 0.2))
	var grip := Marker3D.new()
	grip.name = "GripPoint"
	grip.position = Vector3(0.0, 0.0, 0.12)
	add_child(grip)


## A round section along the Z axis, `front` radius at -Z and `back` radius at +Z.
func _part(front: float, back: float, length: float, z: float, material: Material) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = back
	mesh.bottom_radius = front
	mesh.height = length
	mesh.radial_segments = 14
	mesh.rings = 1
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = material
	visual.rotation.x = PI * 0.5
	visual.position.z = z
	add_child(visual)


static func _material(key: String, color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	if not _materials.has(key):
		var material := LevelBuilder.color_material(color, roughness)
		material.metallic = metallic
		_materials[key] = material
	return _materials[key]
