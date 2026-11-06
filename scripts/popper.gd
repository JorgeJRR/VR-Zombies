class_name Popper
extends Node3D
## A steel knock-down target. Falls over when shot, stands up again on reset().
## The child StaticBody3D "Plate" rotates around its origin (the hinge at the base).

signal knocked_down

@onready var plate: Node3D = $Plate

var is_down := false


func on_bullet_hit(_hit_position: Vector3, _direction: Vector3, _force: float) -> void:
	if is_down:
		return
	is_down = true
	Sfx.play_at(plate, Sfx.ding(), -2.0, 0.08)
	create_tween().tween_property(plate, "rotation:x", deg_to_rad(-80.0), 0.25).set_ease(Tween.EASE_IN)
	knocked_down.emit()


func reset() -> void:
	is_down = false
	create_tween().tween_property(plate, "rotation:x", 0.0, 0.3)
