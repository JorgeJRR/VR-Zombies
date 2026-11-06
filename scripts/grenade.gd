class_name Grenade
extends Grabbable
## Hand grenade. Trigger (or A / X, B / Y) pulls the pin. It goes off a few seconds after you let go.
## Grenades placed in the level come back a few seconds after exploding.

@export var fuse_time := 3.0
@export var blast_radius := 6.0
@export var blast_force := 40.0
@export var damage := 160.0

@onready var pin: Node3D = $Model/Pin
@onready var spoon: Node3D = $Model/Spoon
@onready var blink: MeshInstance3D = $Model/Blink

var armed := false
var _fuse := -1.0
var _layer := 0
var _mask := 0


func _ready() -> void:
	super._ready()
	_layer = collision_layer
	_mask = collision_mask
	blink.visible = false


func on_trigger_pressed(hand: VRHand) -> void:
	_pull_pin(hand)


func on_button_ax(hand: VRHand) -> void:
	_pull_pin(hand)


func on_button_by(hand: VRHand) -> void:
	_pull_pin(hand)


func release(linear_vel := Vector3.ZERO, angular_vel := Vector3.ZERO) -> void:
	super.release(linear_vel, angular_vel)
	if armed and _fuse < 0.0:
		# The spoon flies off and the fuse starts.
		_fuse = fuse_time
		spoon.visible = false
		Sfx.play_at(self, Sfx.cylinder_tick(), 2.0)


func _pull_pin(hand: VRHand) -> void:
	if armed:
		return
	armed = true
	pin.visible = false
	Sfx.play_at(self, Sfx.pin_pull())
	if hand:
		hand.pulse(0.3, 0.04)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _fuse < 0.0:
		return
	_fuse -= delta
	blink.visible = fmod(_fuse, 0.4) < 0.15
	if _fuse <= 0.0:
		_explode()


func _explode() -> void:
	_fuse = -1.0
	var center := global_position
	if held_by:
		held_by.force_release()
		held_by = null
	_leave_holster()
	Explosion.detonate(self, center, blast_radius, blast_force, damage, self)
	if free_when_fallen:
		queue_free()
		return
	# Placed grenades come back after a while.
	visible = false
	collision_layer = 0
	collision_mask = 0
	freeze = true
	get_tree().create_timer(8.0).timeout.connect(_restore)


func _restore() -> void:
	global_transform = _spawn_transform
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	collision_layer = _layer
	collision_mask = _mask
	freeze = false
	visible = true
	armed = false
	pin.visible = true
	spoon.visible = true
	blink.visible = false
