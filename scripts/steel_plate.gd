class_name SteelPlate
extends StaticBody3D
## A steel target plate on a post. Rings and swings when a bullet hits it.
## Far away plates also ring at the shooter (the sound arrives a moment later, like in real life).
## Built in code: set `size` and `color` before adding it to the scene.

signal hit(plate: SteelPlate, hit_position: Vector3)

@export var size := 1.0
@export var color := Color(0.55, 0.57, 0.6)
@export var post_height := 1.0

var _plate: MeshInstance3D
var _material: StandardMaterial3D
var _flash := 0.0
var _swing := 0.0


func _ready() -> void:
	var post_material := StandardMaterial3D.new()
	post_material.albedo_color = Color(0.25, 0.2, 0.15)
	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.12, post_height, 0.12)
	var post := MeshInstance3D.new()
	post.mesh = post_mesh
	post.material_override = post_material
	post.position = Vector3(0, post_height * 0.5, 0.1)
	add_child(post)
	_material = StandardMaterial3D.new()
	_material.albedo_color = color
	_material.metallic = 0.6
	_material.roughness = 0.4
	_material.emission_enabled = true
	_material.emission = Color.WHITE
	_material.emission_energy_multiplier = 0.0
	var plate_mesh := BoxMesh.new()
	plate_mesh.size = Vector3(size, size, 0.04)
	_plate = MeshInstance3D.new()
	_plate.mesh = plate_mesh
	_plate.material_override = _material
	_plate.position = Vector3(0, post_height + size * 0.5, 0)
	add_child(_plate)
	var shape := BoxShape3D.new()
	shape.size = plate_mesh.size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = _plate.position
	add_child(collision)


func on_bullet_hit(hit_position: Vector3, _direction: Vector3, _force: float) -> void:
	_flash = 1.0
	_swing = 1.0
	hit.emit(self, hit_position)
	var player := get_tree().get_first_node_in_group("player") as XRPlayer
	if player:
		var distance := player.global_position.distance_to(global_position)
		var delay := distance / 343.0
		var volume := clampf(4.0 - distance * 0.01, -8.0, 4.0)
		var camera := player.camera
		get_tree().create_timer(delay).timeout.connect(func() -> void:
			if is_instance_valid(camera):
				Sfx.play_at(camera, Sfx.steel_ping(), volume, 0.08))


func _process(delta: float) -> void:
	if _flash <= 0.0 and _swing <= 0.0:
		return
	_flash = move_toward(_flash, 0.0, delta * 2.0)
	_swing = move_toward(_swing, 0.0, delta * 1.2)
	_material.emission_energy_multiplier = _flash * 2.0
	_plate.rotation.x = sin(_swing * 18.0) * 0.35 * _swing
