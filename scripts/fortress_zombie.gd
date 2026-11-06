extends CharacterBody3D
## Lightweight enemy used only by FortressDefense.

const GRAVITY := 9.8

var mode: Variant
var health := 75.0
var move_speed := 1.5
var gate_damage := 8.0
var reward := 22
var tint := Color(0.42, 0.48, 0.31)
## Size of the zombie (brutes are bigger, runners smaller).
var body_scale := 1.0
var is_dead := false

var _attack_clock := 0.7
var _walk_clock := 0.0
var _model: Node3D


func _ready() -> void:
	collision_layer = 16
	collision_mask = 1
	floor_snap_length = 0.25
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.55
	var collision := CollisionShape3D.new()
	collision.shape = capsule
	collision.position.y = 0.78
	add_child(collision)
	_build_model()
	add_to_group("fortress_zombie")


func _physics_process(delta: float) -> void:
	if is_dead or not is_instance_valid(mode) or not mode.active:
		return
	_attack_clock -= delta
	_walk_clock += delta
	# Zombies only go for the gate; if it breaks the fortress is lost.
	var target: Vector3 = mode.gate_target()
	var offset := target - global_position
	offset.y = 0.0
	var distance := offset.length()
	var movement := Vector3.ZERO
	if distance > 1.05:
		movement = offset.normalized() * move_speed
	elif _attack_clock <= 0.0:
		_attack_clock = maxf(0.65, 1.65 - mode.wave * 0.025)
		mode.zombie_reached_gate(self)
	velocity.x = movement.x
	velocity.z = movement.z
	velocity.y = -0.5 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	if movement.length_squared() > 0.01:
		rotation.y = atan2(-movement.x, -movement.z)
	if _model:
		_model.position.y = 0.04 * sin(_walk_clock * 9.0) if movement.length_squared() > 0.01 else 0.0
	if global_position.y < -10.0:
		_die(false)


func take_damage(amount: float, headshot: bool) -> void:
	if is_dead:
		return
	# Headshots hurt three times as much (brutes can take a few).
	health -= amount * (3.0 if headshot else 1.0)
	if health <= 0.0:
		_die(headshot)


func _die(headshot: bool) -> void:
	if is_dead:
		return
	is_dead = true
	if is_instance_valid(mode):
		mode.zombie_killed(self, headshot)
	queue_free()


func _build_model() -> void:
	_model = Node3D.new()
	_model.name = "ZombieModel"
	_model.scale = Vector3.ONE * body_scale
	add_child(_model)
	var body := MeshInstance3D.new()
	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = 0.29
	body_mesh.height = 1.4
	body.mesh = body_mesh
	body.position.y = 0.76
	var skin := StandardMaterial3D.new()
	skin.albedo_color = tint
	skin.roughness = 0.94
	body.material_override = skin
	_model.add_child(body)
	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.19
	head_mesh.height = 0.38
	head.mesh = head_mesh
	head.position.y = 1.57
	head.material_override = skin
	_model.add_child(head)
	var eyes := MeshInstance3D.new()
	var eyes_mesh := BoxMesh.new()
	eyes_mesh.size = Vector3(0.16, 0.035, 0.035)
	eyes.mesh = eyes_mesh
	eyes.position = Vector3(0.0, 1.59, -0.17)
	var eyes_material := StandardMaterial3D.new()
	eyes_material.albedo_color = Color(0.88, 0.1, 0.06)
	eyes_material.emission_enabled = true
	eyes_material.emission = Color(0.4, 0.015, 0.005)
	eyes.material_override = eyes_material
	_model.add_child(eyes)
