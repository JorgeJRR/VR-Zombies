class_name StandPad
extends Node3D
## A pad you stand on for a few seconds to trigger something (enter / leave survival).

signal activated

@export var hold_time := 5.0
@export_multiline var title := "SURVIVAL MODE"
## Hidden (and switched off) until reveal() is called.
@export var start_hidden := false

@onready var area: Area3D = $Area
@onready var label: Label3D = $Label3D
@onready var progress: Node3D = $Progress

var _time := 0.0
var _fired := false
var _last_second := -1


func _ready() -> void:
	if start_hidden:
		visible = false
		process_mode = Node.PROCESS_MODE_DISABLED


## Shows and switches on a hidden pad.
func reveal() -> void:
	visible = true
	process_mode = Node.PROCESS_MODE_INHERIT


func _physics_process(delta: float) -> void:
	var standing := false
	for body in area.get_overlapping_bodies():
		if body is XRPlayer:
			standing = true
	if standing and not _fired:
		_time += delta
		var second := ceili(hold_time - _time)
		if second != _last_second:
			_last_second = second
			Sfx.play_at(self, Sfx.cylinder_tick(), 4.0)
		if _time >= hold_time:
			_fired = true
			Sfx.play_at(self, Sfx.ding(), 0.0)
			activated.emit()
	elif not standing:
		_time = 0.0
		_fired = false
		_last_second = -1
	var amount := clampf(_time / hold_time, 0.0, 1.0)
	progress.scale = Vector3(maxf(amount, 0.001), 1.0, maxf(amount, 0.001))
	if standing and not _fired:
		label.text = "%s\nStay here... %d" % [title, ceili(hold_time - _time)]
	else:
		label.text = "%s\nStand here for %d seconds" % [title, int(hold_time)]
