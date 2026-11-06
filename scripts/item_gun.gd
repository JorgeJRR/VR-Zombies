class_name ItemGun
extends Grabbable
## Item gun: pick what it makes with A or X (next) and B or Y (previous), PC: R and F. Pull the
## trigger and one comes out in front of the gun. It can make everything in the shop, the gadgets,
## the props and ragdolls. The newest items are kept, and the oldest loose ones are removed past
## MAX_SPAWNED. Items in a hand or holster are never removed.
## The model is built in code, so the scene only needs this script on a RigidBody3D.

const SHOP := preload("res://scripts/shop.gd")
const ITEMS := "res://scenes/items/"
const PROPS := "res://scenes/props/"
## Things the shop doesn't sell.
const EXTRAS := [
	["Jetpack", ITEMS + "jetpack.tscn"],
	["Puller", ITEMS + "puller.tscn"],
	["Gravity gun", ITEMS + "gravity_gun.tscn"],
	["Remover", ITEMS + "item_remover.tscn"],
	["Item gun", ITEMS + "item_gun.tscn"],
	["Ball", PROPS + "ball.tscn"],
	["Can", PROPS + "can.tscn"],
	["Crate", PROPS + "crate.tscn"],
	["Cube", PROPS + "cube.tscn"],
	["Barrel", PROPS + "explosive_barrel.tscn"],
	["Ragdoll", PROPS + "ragdoll.tscn"],
]
const MAX_SPAWNED := 40

## How fast a spawned item flies out (m/s).
@export var launch_speed := 5.0
@export var body_color := Color(0.95, 0.8, 0.2)

var _muzzle: Marker3D
var _label: Label3D
var _index := 0
var _spawned: Array = []

static var _list: Array = []


func _ready() -> void:
	_build_model()
	super._ready()
	_show_choice()


func on_trigger_pressed(hand: VRHand) -> void:
	var choice := _choices()[_index] as Dictionary
	var scene := load(String(choice.scene)) as PackedScene
	var where := Transform3D(Basis(Vector3.UP, _muzzle.global_rotation.y), _muzzle.global_position)
	var node := scene.instantiate()
	if node is Grabbable:
		var item := node as Grabbable
		Grabbable.add_to_world(item, where, -_muzzle.global_basis.z.normalized() * launch_speed, self)
		_spawned.append(item)
	else:
		# Not a loose item (a ragdoll): stand it on the floor where the gun points.
		var root: Node = get_tree().current_scene if get_tree().current_scene else get_tree().root
		root.add_child(node)
		(node as Node3D).global_position = Vector3(where.origin.x, 0.0, where.origin.z)
		(node as Node3D).rotation.y = _muzzle.global_rotation.y
		_spawned.append(node)
	_trim()
	Sfx.play_at(self, Sfx.pin_pull(), -4.0, 0.1)
	if hand:
		hand.pulse(0.5, 0.06)


func on_button_ax(hand: VRHand) -> void:
	_index = (_index + 1) % _choices().size()
	_show_choice()
	hand.pulse(0.2, 0.03)


func on_button_by(hand: VRHand) -> void:
	_index = (_index - 1 + _choices().size()) % _choices().size()
	_show_choice()
	hand.pulse(0.2, 0.03)


func _show_choice() -> void:
	var choice := _choices()[_index] as Dictionary
	_label.text = "%s\n%d / %d" % [choice.name, _index + 1, _choices().size()]


## Makes room: removes the oldest spawned items that nobody is holding.
func _trim() -> void:
	var i := 0
	while _spawned.size() > MAX_SPAWNED and i < _spawned.size():
		var old: Variant = _spawned[i]
		if not is_instance_valid(old):
			_spawned.remove_at(i)
		elif old is Grabbable and ((old as Grabbable).is_held() or (old as Grabbable).holstered_in != null):
			i += 1
		else:
			(old as Node).queue_free()
			_spawned.remove_at(i)


## Every choice: the shop items that have a model, then the extras.
static func _choices() -> Array:
	if _list.is_empty():
		for entry: Dictionary in SHOP.CATALOG:
			if entry.has("scene"):
				_list.append({"name": entry.name, "scene": entry.scene})
		for extra: Array in EXTRAS:
			_list.append({"name": extra[0], "scene": extra[1]})
	return _list


func _build_model() -> void:
	var paint := ToolModel.paint(body_color, 0.4)
	var dark := ToolModel.paint(Color(0.12, 0.12, 0.14), 0.4, 0.6)
	var screen := ToolModel.paint(Color(0.3, 1.0, 0.6), 0.3, 0.0, 1.5)

	var model := Node3D.new()
	model.name = "Model"
	add_child(model)
	ToolModel.box(model, Vector3(0.09, 0.08, 0.24), Vector3(0, 0.01, -0.02), paint)
	ToolModel.box(model, Vector3(0.035, 0.1, 0.045), Vector3(0, -0.06, 0.05), dark, Vector3(-15, 0, 0))
	# A small green screen on top, and an open barrel at the front to fire out of.
	ToolModel.box(model, Vector3(0.05, 0.01, 0.07), Vector3(0, 0.055, -0.04), screen)
	ToolModel.cylinder(model, 0.035, 0.08, Vector3(0, 0.01, -0.2), dark)
	ToolModel.cylinder(model, 0.02, 0.012, Vector3(0, 0.01, -0.245), screen)

	_muzzle = Marker3D.new()
	_muzzle.name = "Muzzle"
	_muzzle.position = Vector3(0, 0.01, -0.26)
	add_child(_muzzle)
	var grip := Marker3D.new()
	grip.name = "GripPoint"
	grip.position = Vector3(0, -0.05, 0.05)
	add_child(grip)
	ToolModel.collision_box(self, Vector3(0.09, 0.14, 0.3), Vector3(0, -0.01, -0.07))

	_label = Label3D.new()
	_label.name = "Choice"
	_label.position = Vector3(0, 0.09, -0.04)
	_label.pixel_size = 0.0014
	_label.font_size = 40
	_label.outline_size = 8
	_label.double_sided = true
	add_child(_label)
