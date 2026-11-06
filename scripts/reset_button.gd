extends Node3D
## A big button you push with your hand. Emits "pressed".

signal pressed

## Text shown above the button. Leave empty to keep the text in the scene.
@export_multiline var label_text := ""
@export var press_depth := 0.02
## Seconds before the button can be pressed again.
@export var cooldown := 0.6

@onready var cap: Node3D = $Cap
@onready var press_area: Area3D = $PressArea

var _cap_rest := Vector3.ZERO
var _cooldown_left := 0.0
var _audio: AudioStreamPlayer3D


func _ready() -> void:
	_cap_rest = cap.position
	if not label_text.is_empty():
		$Label3D.text = label_text
	press_area.area_entered.connect(_on_area_entered)
	_audio = AudioStreamPlayer3D.new()
	_audio.stream = Sfx.button_click()
	_audio.bus = "SFX"
	_audio.add_to_group("sfx_player")
	add_child(_audio)
	_audio.position = _cap_rest


func _process(delta: float) -> void:
	_cooldown_left = maxf(_cooldown_left - delta, 0.0)


## Press the button from code.
func press() -> void:
	if _cooldown_left > 0.0:
		return
	_cooldown_left = cooldown
	var tween := create_tween()
	tween.tween_property(cap, "position", _cap_rest - Vector3(0, press_depth, 0), 0.05)
	tween.tween_property(cap, "position", _cap_rest, 0.2)
	_audio.play()
	pressed.emit()


func _on_area_entered(area: Area3D) -> void:
	if not area.is_in_group("hand_poke"):
		return
	if _cooldown_left <= 0.0:
		var hand := area.get_parent() as VRHand
		if hand:
			hand.pulse(0.6, 0.06)
	press()
