extends Node3D
## Shooting range: adds up bullseye points and times how fast you knock down all poppers.
## Its direct children can be ShootingTarget and Popper nodes, plus a Label3D called Scoreboard.

@onready var scoreboard: Label3D = $Scoreboard

var targets: Array[ShootingTarget] = []
var poppers: Array[Popper] = []
var score := 0
var hits := 0

var _timer_running := false
var _time := 0.0
var _best := INF


func _ready() -> void:
	for child in get_children():
		if child is ShootingTarget:
			targets.append(child)
			child.hit.connect(_on_target_hit)
		elif child is Popper:
			poppers.append(child)
			child.knocked_down.connect(_on_popper_down)
	_update_board()


func _process(delta: float) -> void:
	if _timer_running:
		_time += delta
		_update_board()


func reset() -> void:
	score = 0
	hits = 0
	_time = 0.0
	_timer_running = false
	for popper in poppers:
		popper.reset()
	for target in targets:
		target.clear_holes()
	_update_board()


func _on_target_hit(points: int) -> void:
	score += points
	hits += 1
	_update_board()


func _on_popper_down() -> void:
	var down := _poppers_down()
	if down == 1:
		_time = 0.0
		_timer_running = true
	if down == poppers.size():
		_timer_running = false
		_best = minf(_best, _time)
	_update_board()


func _poppers_down() -> int:
	var count := 0
	for popper in poppers:
		if popper.is_down:
			count += 1
	return count


func _update_board() -> void:
	var best := "--" if _best == INF else "%.2fs" % _best
	scoreboard.text = "SHOOTING RANGE\nTargets: %d points (%d hits)\nPoppers: %d/%d   Time: %.2fs   Best: %s" % [
		score, hits, _poppers_down(), poppers.size(), _time, best]
