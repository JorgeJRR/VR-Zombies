class_name BarricadeWindow
extends Node3D
## A boarded-up window zombies break through (ZombiesMode).
##
## Place it in the wall opening: the origin sits on the floor in the middle of the opening and
## local +Z points into the room. The boards are built in code. Zombies stand at outside_point(),
## tear the boards off one at a time and climb over the sill to inside_point().
## Stand next to it on the inside to put the boards back (the mode pays for each board).
## An invisible barrier on the player_barrier layer fills the opening: it stops the player but
## not bullets or zombies.
##
## Optional child Marker3D named "Spawn": where its zombies appear. Otherwise 8 m outside.

const PLAYER_BARRIER_LAYER := 512

@export var max_boards := 6
## Height of the bottom of the opening above the floor.
@export var sill_height := 1.0
@export var opening_width := 1.2
@export var opening_height := 1.2
## How far the stand points are from the middle of the wall.
@export var stand_distance := 0.85
## Zombies only come through this window once its zone is open (0 = the starting room).
@export var zone := 0
## The boards are nailed on the inside face of the wall.
@export var wall_thickness := 0.4

var boards := 0
## The zombie working on this window (others wait behind it).
var occupant: Zombie = null

var _board_nodes: Array[MeshInstance3D] = []
var _board_rest: Array[Transform3D] = []
var _tweens := {}


func _ready() -> void:
	add_to_group("barricade_window")
	_build_boards()
	_build_player_barrier()
	reset()


## Puts every board back without points (new game).
func reset() -> void:
	occupant = null
	boards = max_boards
	for i in _board_nodes.size():
		_stop_tween(i)
		_board_nodes[i].visible = true
		_board_nodes[i].transform = _board_rest[i]


func inward() -> Vector3:
	var direction := global_basis.z
	direction.y = 0.0
	return direction.normalized()


func outside_point() -> Vector3:
	return global_position - inward() * stand_distance


func inside_point() -> Vector3:
	return global_position + inward() * stand_distance


func spawn_point() -> Vector3:
	var marker := get_node_or_null("Spawn") as Node3D
	if marker:
		return marker.global_position
	return global_position - inward() * 8.0


## A zombie rips the last board off. Returns false if there was none left.
func tear_board() -> bool:
	if boards <= 0:
		return false
	boards -= 1
	var board := _board_nodes[boards]
	Sfx.play_at(board, Sfx.thud(), 2.0, 0.15)
	# The board flies a little into the room, then disappears.
	var tween := _new_tween(boards)
	var fall := board.transform.translated_local(Vector3(0, -0.4, 0.5)).rotated_local(Vector3.FORWARD, randf_range(-1.2, 1.2))
	tween.tween_property(board, "transform", fall, 0.25)
	tween.tween_callback(func() -> void: board.visible = false)
	return true


## The player puts a board back. Returns false if the window is full.
func repair_board() -> bool:
	if boards >= max_boards:
		return false
	var board := _board_nodes[boards]
	boards += 1
	board.visible = true
	board.transform = _board_rest[boards - 1].translated_local(Vector3(0, 0, 0.35))
	var tween := _new_tween(boards - 1)
	tween.tween_property(board, "transform", _board_rest[boards - 1], 0.15)
	Sfx.play_at(board, Sfx.thud(), 0.0, 0.1)
	return true


func _new_tween(index: int) -> Tween:
	_stop_tween(index)
	var tween := create_tween()
	_tweens[index] = tween
	return tween


func _stop_tween(index: int) -> void:
	var tween: Tween = _tweens.get(index)
	if tween and tween.is_valid():
		tween.kill()
	_tweens.erase(index)


func _build_player_barrier() -> void:
	var body := StaticBody3D.new()
	body.name = "PlayerBarrier"
	body.collision_layer = PLAYER_BARRIER_LAYER
	body.collision_mask = 0
	var shape := BoxShape3D.new()
	shape.size = Vector3(opening_width, opening_height, wall_thickness)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position.y = sill_height + opening_height * 0.5
	body.add_child(collision)
	add_child(body)


func _build_boards() -> void:
	var wood := LevelBuilder.texture_material("Planks037A", 0.8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name)
	for i in max_boards:
		var mesh := BoxMesh.new()
		mesh.size = Vector3(opening_width + 0.3, 0.14, 0.035)
		var board := MeshInstance3D.new()
		board.mesh = mesh
		board.material_override = wood
		board.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Spread over the opening, crossed at different angles, on the inside of the wall.
		var height := sill_height + (i + 0.5) / max_boards * opening_height
		var tilt := rng.randf_range(-0.35, 0.35)
		var rest := Transform3D(Basis(Vector3.FORWARD, tilt), Vector3(0, height, wall_thickness * 0.5 + 0.03 + i * 0.005))
		board.transform = rest
		add_child(board)
		_board_nodes.append(board)
		_board_rest.append(rest)
