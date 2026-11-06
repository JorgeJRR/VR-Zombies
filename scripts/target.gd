class_name ShootingTarget
extends StaticBody3D
## A round bullseye target facing +Z. Hits score 1 (edge) to 10 (centre).

signal hit(points: int)

@export var radius := 0.3


func on_bullet_hit(hit_position: Vector3, _direction: Vector3, _force: float) -> void:
	var local := to_local(hit_position)
	var distance := Vector2(local.x, local.y).length()
	var points := clampi(10 - int(distance / (radius / 10.0)), 1, 10)
	hit.emit(points)
	Sfx.play_at(self, Sfx.ding(), -4.0, 0.06)
	_show_points(points, hit_position)


func clear_holes() -> void:
	for child in get_children():
		if child.is_in_group("bullet_hole"):
			child.queue_free()


func _show_points(points: int, at: Vector3) -> void:
	var label := Label3D.new()
	label.text = str(points)
	label.font_size = 64
	label.pixel_size = 0.003
	label.outline_size = 12
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.modulate = Color(1, 0.9, 0.2) if points >= 9 else Color(1, 1, 1)
	add_child(label)
	label.global_position = at + Vector3(0, 0.1, 0.05)
	var tween := label.create_tween().set_parallel()
	tween.tween_property(label, "position:y", label.position.y + 0.35, 0.9)
	tween.tween_property(label, "modulate:a", 0.0, 0.9)
	tween.chain().tween_callback(label.queue_free)
