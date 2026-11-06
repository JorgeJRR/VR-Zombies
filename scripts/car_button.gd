class_name CarButton
extends Node3D
## A small push button inside a car. Poke it with a finger (or look at it and press E on PC).
## The button face points along +Z.

signal pressed

## Held down while a finger rests on it (the horn).
var momentary := false
## True while pushed in (momentary buttons).
var held := false
## Lights the button up (e.g. lights switched on).
var lit := false:
	set(value):
		lit = value
		if _material:
			_material.emission_energy_multiplier = 1.6 if lit else 0.0

var _cap: Node3D
var _material: StandardMaterial3D
var _touching := 0
var _cooldown := 0.0
var _pc_hold := 0.0


static func make(parent: Node3D, text: String, pos: Vector3, facing: Basis, size := 0.04, color := Color(0.18, 0.18, 0.2), glow_color := Color(0.3, 0.8, 1.0), label_pixel_size := 0.00035) -> CarButton:
	var button := CarButton.new()
	button.name = "Button" + text.replace(" ", "").replace("\n", "")
	button.position = pos
	button.basis = facing
	parent.add_child(button)
	button._build(text, size, color, glow_color, label_pixel_size)
	return button


func _build(text: String, size: float, color: Color, glow_color: Color, label_pixel_size: float) -> void:
	_material = StandardMaterial3D.new()
	_material.albedo_color = color
	_material.roughness = 0.4
	_material.emission_enabled = true
	_material.emission = glow_color
	_material.emission_energy_multiplier = 0.0
	var mesh := BoxMesh.new()
	mesh.size = Vector3(size, size * 0.7, 0.012)
	var cap := MeshInstance3D.new()
	cap.mesh = mesh
	cap.material_override = _material
	cap.position.z = 0.006
	add_child(cap)
	_cap = cap
	var label := Label3D.new()
	label.text = text
	label.pixel_size = label_pixel_size
	label.font_size = 32
	label.outline_size = 6
	label.position = Vector3(0, 0, 0.0135)
	label.modulate = Color(0.95, 0.95, 0.95)
	add_child(label)
	var area := Area3D.new()
	area.collision_layer = 64
	area.collision_mask = 32
	var shape := BoxShape3D.new()
	shape.size = Vector3(size, size * 0.7, 0.03)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position.z = 0.012
	area.add_child(collision)
	add_child(area)
	area.area_entered.connect(_on_area_entered)
	area.area_exited.connect(_on_area_exited)


## Press the button from code (PC mode does this).
func press() -> void:
	if momentary:
		_pc_hold = 0.4
	if _cooldown > 0.0:
		return
	_cooldown = 0.3
	var tween := create_tween()
	tween.tween_property(_cap, "position:z", 0.0, 0.04)
	tween.tween_property(_cap, "position:z", 0.006, 0.12)
	Sfx.play_at(self, Sfx.button_click(), -12.0)
	pressed.emit()


func _process(delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)
	_pc_hold = maxf(_pc_hold - delta, 0.0)
	held = _touching > 0 or _pc_hold > 0.0


func _on_area_entered(area: Area3D) -> void:
	if not area.is_in_group("hand_poke"):
		return
	_touching += 1
	var hand := area.get_parent() as VRHand
	if hand and _cooldown <= 0.0:
		hand.pulse(0.4, 0.04)
	press()


func _on_area_exited(area: Area3D) -> void:
	if area.is_in_group("hand_poke"):
		_touching = maxi(_touching - 1, 0)
