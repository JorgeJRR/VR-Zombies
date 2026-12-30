class_name PaidDoor
extends Node3D
## Debris blocking a doorway (ZombiesMode). Pay to clear it and open the zone behind it.
##
## Place it in the doorway under the map's Navigation node, so the zombies' paths go around it
## until it's cleared: the origin sits on the floor in the middle of the opening. There is a BUY
## button on both sides. Clearing it opens `opens_zone`: the windows of that zone start getting
## zombies.

@export var title := "Debris"
@export var price := 750
@export var opens_zone := 1
@export var opening_width := 1.4
@export var opening_height := 2.2
## The buttons sit on both faces of the wall.
@export var wall_thickness := 0.4

var is_open := false

var _blocker: StaticBody3D
var _debris: Node3D
var _buttons: Array[Node3D] = []


func _ready() -> void:
	add_to_group("paid_door")
	_build_buttons()
	reset()


## Puts the debris back (new game). The mode rebakes the navigation afterwards.
func reset() -> void:
	is_open = false
	if _debris:
		_debris.queue_free()
	if _blocker:
		_blocker.queue_free()
	_build_debris()
	for button in _buttons:
		button.visible = true
		button.process_mode = Node.PROCESS_MODE_INHERIT


func _on_pressed() -> void:
	if is_open:
		return
	var mode := _find_mode()
	if mode == null or not mode.active:
		return
	if not mode.spend_points(price):
		mode.show_message("Not enough points (%d)" % price, 1.5)
		return
	_open(mode)


func _open(mode: ZombiesMode) -> void:
	is_open = true
	for button in _buttons:
		button.visible = false
		button.process_mode = Node.PROCESS_MODE_DISABLED
	# The blocker goes at once (so the navigation can be rebaked); the debris sinks away.
	_blocker.queue_free()
	_blocker = null
	Sfx.play_at(self, Sfx.thud(), 6.0, 0.1)
	var debris := _debris
	var tween := create_tween()
	tween.tween_property(debris, "position:y", -opening_height, 0.8).set_ease(Tween.EASE_IN)
	tween.tween_callback(debris.queue_free)
	_debris = null
	mode.open_zone(opens_zone)


func _find_mode() -> ZombiesMode:
	var node := get_parent()
	while node:
		if node is ZombiesMode:
			return node
		node = node.get_parent()
	return null


func _build_debris() -> void:
	_blocker = StaticBody3D.new()
	_blocker.name = "Blocker"
	var shape := BoxShape3D.new()
	shape.size = Vector3(opening_width, opening_height, wall_thickness + 0.1)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position.y = opening_height * 0.5
	_blocker.add_child(collision)
	add_child(_blocker)

	# A heap of planks and crates filling the doorway.
	_debris = Node3D.new()
	_debris.name = "Debris"
	add_child(_debris)
	var wood := LevelBuilder.texture_material("Planks037A", 0.8)
	var dark := LevelBuilder.texture_material("Planks037A", 0.8, Color(0.6, 0.55, 0.5))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name)
	var w := opening_width
	var h := opening_height
	LevelBuilder.visual_box(_debris, Vector3(w * 0.5, 0.5, 0.45), Vector3(-w * 0.22, 0.25, 0.0), dark)
	LevelBuilder.visual_box(_debris, Vector3(w * 0.45, 0.6, 0.45), Vector3(w * 0.25, 0.3, 0.02), wood)
	LevelBuilder.visual_box(_debris, Vector3(w * 0.4, 0.45, 0.4), Vector3(0.0, 0.82, -0.03), wood)
	for i in 7:
		var plank := LevelBuilder.visual_box(_debris, Vector3(w + 0.25, 0.12, 0.04),
				Vector3(rng.randf_range(-0.05, 0.05), 0.5 + i * (h - 0.6) / 6.0, rng.randf_range(-0.2, 0.2)), dark if i % 2 else wood)
		plank.rotation.z = rng.randf_range(-0.6, 0.6)


func _build_buttons() -> void:
	for side in [1.0, -1.0]:
		var holder := Node3D.new()
		holder.position = Vector3(opening_width * 0.5 + 0.35, 0.0, side * (wall_thickness * 0.5 + 0.01))
		if side < 0.0:
			holder.rotation.y = PI
			holder.position.x = -holder.position.x
		add_child(holder)
		var label := LevelBuilder.label(holder, "%s\nCLEAR %d" % [title, price], Vector3(0, 1.75, 0.0), 0.004, false, 44)
		label.modulate = Color(0.95, 0.9, 0.75)
		var button := CarButton.make(holder, "BUY", Vector3(0, 1.35, 0.0), Basis.IDENTITY, 0.14,
				Color(0.45, 0.12, 0.08), Color(1.0, 0.5, 0.2), 0.0012)
		button.pressed.connect(_on_pressed)
		_buttons.append(holder)
