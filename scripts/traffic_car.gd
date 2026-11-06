class_name TrafficCar
extends AnimatableBody3D
## A car that drives itself along a route (a list of points the map keeps adding to).
## It keeps its distance from cars in front (including yours), slows for corners and stops at
## red lights. Moved by code, so it pushes your car if you crash into it.

## The map that hands out more route.
var map: CarMap
var cruise := 12.0
var speed := 0.0
var length := 4.8
## Points still ahead of the car (the car sits between points[0] and points[1]).
var points: Array[Vector3] = []
## Speed limit for reaching each point.
var limits: Array[float] = []
## Stop lines: point -> the traffic light check for it (a Callable returning true for green).
var stops: Array[Dictionary] = []
## Free data for the map's router (city: which intersection and direction).
var route_state := {}

var _wheels: Array = []
var _tail: StandardMaterial3D
var _radius := 0.33
var _heading := Vector3.FORWARD


func setup(type: String, color: Color) -> void:
	var s := CarBuilder.spec(type)
	var parts := CarBuilder.build(type, color, false)
	var model: Node3D = parts.model
	CarBuilder.merge_model(model)
	add_child(model)
	_wheels = parts.wheels
	_tail = parts.lights.tail
	_radius = s.r
	length = s.L
	collision_layer = 1
	collision_mask = 0
	sync_to_physics = false
	var shape := BoxShape3D.new()
	var top: float = s.roof if s.rear != "bed" else s.belt + 0.2
	shape.size = Vector3(float(s.W) - 0.05, top - float(s.yb), float(s.L) - 0.05)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position.y = (top + float(s.yb)) * 0.5
	add_child(collision)


## Puts the car at the start of its route.
func place() -> void:
	if points.size() < 2:
		return
	_heading = (points[1] - points[0]).normalized()
	global_transform = Transform3D(Basis.looking_at(_heading, Vector3.UP), points[0])


func position_on_route() -> Vector3:
	return global_position


func heading() -> Vector3:
	return _heading


## One step. `others`: [position, heading, length] of every car around (yours included).
func drive(delta: float, others: Array) -> void:
	if points.size() < 6:
		map.extend_route(self)
	if points.size() < 2:
		return
	var pos := global_position
	# How fast we may go: the route's limit ahead, the car in front, the next red light.
	var wanted := cruise
	var ahead := 0.0
	var probe := pos
	for i in range(1, mini(points.size(), 12)):
		ahead += probe.distance_to(points[i])
		probe = points[i]
		if limits[i] < wanted:
			# Slow enough to reach that limit by then (comfortable braking).
			wanted = minf(wanted, sqrt(limits[i] * limits[i] + 2.0 * 3.0 * maxf(ahead - 4.0, 0.0)))
		if ahead > 60.0:
			break
	var gap := INF
	for other: Array in others:
		var other_pos: Vector3 = other[0]
		var rel := other_pos - pos
		rel.y = 0.0
		var along := rel.dot(_heading)
		if along <= 0.5 or along > 45.0:
			continue
		var side := (rel - _heading * along).length()
		if side > 2.3:
			continue
		var facing := _heading.dot(other[1])
		# Ignore oncoming cars that are just passing in the other lane.
		if facing < -0.5 and side > 1.6:
			continue
		gap = minf(gap, along - (length + float(other[2])) * 0.5)
	if gap < INF:
		wanted = minf(wanted, maxf((gap - 3.0) * 0.9, 0.0))
	if not stops.is_empty():
		var stop: Dictionary = stops[0]
		var distance := _distance_to(stop.point)
		var check: Callable = stop.check
		if distance < 70.0 and not check.call():
			var needed := speed * speed / (2.0 * 7.0)
			if distance > needed * 0.6 or speed < 3.0:
				wanted = minf(wanted, maxf((distance - length * 0.5 - 0.5) * 0.8, 0.0))
	var accel := 2.5 if wanted > speed else 7.0
	speed = move_toward(speed, wanted, accel * delta)
	_tail.emission_energy_multiplier = 2.6 if wanted < speed - 0.3 or speed < 0.3 else 0.6
	# Move along the route.
	var step := speed * delta
	while step > 0.0 and points.size() >= 2:
		var to_next := pos.distance_to(points[1])
		if step < to_next:
			pos = pos.move_toward(points[1], step)
			step = 0.0
		else:
			pos = points[1]
			step -= to_next
			_pop_point()
	# Face a point a little ahead (smooth through corners).
	var look := _point_ahead(pos, 3.5) - pos
	look.y = 0.0
	if look.length_squared() > 0.01:
		var turn := _heading.signed_angle_to(look.normalized(), Vector3.UP)
		_heading = _heading.rotated(Vector3.UP, turn * clampf(delta * 8.0, 0.0, 1.0))
		_heading.y = 0.0
		_heading = _heading.normalized()
	global_transform = Transform3D(Basis.looking_at(_heading, Vector3.UP), pos)
	for wheel: Node3D in _wheels:
		wheel.rotation.x -= speed / _radius * delta


func _pop_point() -> void:
	var gone := points[0]
	points.remove_at(0)
	limits.remove_at(0)
	while not stops.is_empty() and (stops[0].point as Vector3).is_equal_approx(gone):
		stops.remove_at(0)
	# Passed a stop line.
	while not stops.is_empty() and (stops[0].point as Vector3).is_equal_approx(points[0]) and points.size() > 1:
		stops.remove_at(0)


func _distance_to(target: Vector3) -> float:
	var total := global_position.distance_to(points[1]) if points.size() > 1 else 0.0
	if points.size() > 1 and points[1].is_equal_approx(target):
		return total
	for i in range(1, points.size() - 1):
		total += points[i].distance_to(points[i + 1])
		if points[i + 1].is_equal_approx(target):
			return total
		if total > 120.0:
			break
	return INF


func _point_ahead(from: Vector3, distance: float) -> Vector3:
	var left := distance
	var probe := from
	for i in range(1, points.size()):
		var d := probe.distance_to(points[i])
		if d >= left:
			return probe.move_toward(points[i], left)
		left -= d
		probe = points[i]
	return probe + _heading


## Adds a stretch of route. `stop_check`: if valid, the last point is a stop line that obeys it.
func add_points(new_points: Array, limit: float, stop_check := Callable()) -> void:
	for p: Vector3 in new_points:
		if not points.is_empty() and points[-1].distance_squared_to(p) < 0.0001:
			continue
		points.append(p)
		limits.append(limit)
	if stop_check.is_valid() and not new_points.is_empty():
		stops.append({"point": points[-1], "check": stop_check})
