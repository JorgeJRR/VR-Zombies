extends StaticBody3D
## A tiny hidden target. Shooting it reveals the secret sniper-mode pad.

@export var pad_path: NodePath

var found := false


func on_bullet_hit(_hit_position: Vector3, _direction: Vector3, _force: float) -> void:
	if found:
		return
	found = true
	Sfx.play_at(self, Sfx.ding(), 6.0)
	var pad := get_node_or_null(pad_path)
	if pad and pad.has_method("reveal"):
		pad.call("reveal")
