class_name SpeechBubble
extends Label3D
## A speech bubble that floats above someone's head: dark text with a thick white outline,
## always facing you. say() shows a line for a few seconds. The owner's face talks meanwhile.

## The node to float above (a head).
var follow: Node3D
## Height above `follow`.
var height := 0.45
## The face to animate while the line is shown (optional).
var face: Face

var _time := 0.0


func _ready() -> void:
	top_level = true
	billboard = BaseMaterial3D.BILLBOARD_ENABLED
	pixel_size = 0.0022
	font_size = 38
	outline_size = 26
	modulate = Color(0.05, 0.05, 0.08)
	outline_modulate = Color(1, 1, 1, 0.92)
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	width = 420.0
	vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	visible = false


func say(line: String, seconds := 2.6) -> void:
	text = line
	visible = true
	_time = seconds
	if face:
		face.talking = true


func is_talking() -> bool:
	return _time > 0.0


func _process(delta: float) -> void:
	if not visible:
		return
	_time -= delta
	if is_instance_valid(follow):
		global_position = follow.global_position + Vector3(0, height, 0)
	if _time <= 0.0:
		visible = false
		if face:
			face.talking = false
