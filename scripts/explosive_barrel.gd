class_name ExplosiveBarrel
extends Grabbable
## Explodes when shot (or hit), pushing everything nearby and setting off other barrels.
## Comes back after a few seconds.

@export var blast_radius := 4.5
@export var blast_force := 45.0
@export var fuse_time := 0.12
@export var respawn_time := 10.0

var _exploded := false
var _spawn: Transform3D
var _layer := 0
var _mask := 0


func _ready() -> void:
	super._ready()
	_spawn = global_transform
	_layer = collision_layer
	_mask = collision_mask


func on_bullet_hit(hit_position: Vector3, direction: Vector3, force: float) -> void:
	apply_impulse(direction * force, hit_position - global_position)
	if _exploded:
		return
	_exploded = true
	get_tree().create_timer(fuse_time).timeout.connect(_explode)


func _explode() -> void:
	if held_by != null and is_instance_valid(held_by):
		held_by.force_release()
	_leave_holster()
	Explosion.detonate(self, global_position, blast_radius, blast_force, 120.0, self)
	visible = false
	collision_layer = 0
	collision_mask = 0
	freeze = true
	get_tree().create_timer(respawn_time).timeout.connect(_respawn)


func _respawn() -> void:
	global_transform = _spawn
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	collision_layer = _layer
	collision_mask = _mask
	freeze = false
	visible = true
	_exploded = false
