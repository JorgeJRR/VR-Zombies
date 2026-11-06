class_name Ballistics
extends Node3D
## Simulated bullets. Every bullet flies at its own speed, drops with gravity and slows down
## from air resistance. Each physics step a ray checks the bit of path it just travelled.
## Used by player guns and enemy / helper shots. One of these is created automatically.

const GRAVITY := 9.8
const MAX_TIME := 4.0
const MAX_HOLES := 100
const STREAK_LENGTH := 4.0

static var _holes: Array = []
static var _materials: Dictionary = {}
static var _hole_mesh: SphereMesh
static var _hole_material: StandardMaterial3D
static var _spark_mesh: SphereMesh

var _bullets: Array = []


## Fires one bullet. Settings (all optional):
## speed (m/s), drag (air resistance), damage, force (push), mask, exclude (Array[RID]),
## source (the gun or fighter that fired), color, tracer (draw a streak), sound (impact sound).
static func fire(context: Node3D, from: Vector3, direction: Vector3, settings: Dictionary) -> void:
	var manager := get_for(context)
	var bullet := {
		"pos": from,
		"vel": direction.normalized() * float(settings.get("speed", 400.0)),
		"drag": float(settings.get("drag", 0.0025)),
		"damage": float(settings.get("damage", 20.0)),
		"force": float(settings.get("force", 5.0)),
		"mask": int(settings.get("mask", 1 | 4 | 8 | 16)),
		"exclude": settings.get("exclude", []),
		"source": weakref(settings.get("source")) if settings.get("source") else null,
		"sound": bool(settings.get("sound", true)),
		"time": 0.0,
		"max_time": float(settings.get("max_time", MAX_TIME)),
		"streak": null,
	}
	if settings.get("tracer", true):
		bullet.streak = manager._make_streak(settings.get("color", Color(1.0, 0.85, 0.45)))
	manager._bullets.append(bullet)


static func get_for(context: Node) -> Ballistics:
	var tree := context.get_tree()
	var manager := tree.get_first_node_in_group("ballistics") as Ballistics
	if manager == null:
		manager = Ballistics.new()
		manager.name = "Ballistics"
		manager.add_to_group("ballistics")
		(tree.current_scene if tree.current_scene else tree.root).add_child(manager)
	return manager


## Upward tilt so a bullet with this speed lands on the aim point at `distance`.
static func zero_angle(speed: float, drag: float, distance: float) -> float:
	if speed <= 0.0 or distance <= 0.0:
		return 0.0
	# With drag that grows with speed squared, speed falls off as v0 * e^(-drag * x),
	# so the time to cover the distance is (e^(drag * d) - 1) / (drag * v0).
	var time := distance / speed if drag <= 0.0 else (exp(drag * distance) - 1.0) / (drag * speed)
	return atan2(0.5 * GRAVITY * time * time, distance)


## How high (+) or low (-) a bullet is compared to the barrel's line at each distance,
## when fired from a level gun tilted up by `tilt` (radians). Uses the same flight model as real bullets.
static func path_heights(speed: float, drag: float, tilt: float, distances: Array, max_time := 6.0) -> Array:
	var heights: Array = []
	var dt := 1.0 / 90.0
	var pos := Vector2.ZERO
	var vel := Vector2(cos(tilt), sin(tilt)) * speed
	var index := 0
	var time := 0.0
	while index < distances.size() and time < max_time:
		var v := vel.length()
		vel -= vel * clampf(v * drag * dt, 0.0, 0.9)
		vel.y -= GRAVITY * dt
		var next := pos + vel * dt
		while index < distances.size() and next.x >= float(distances[index]):
			var t := (float(distances[index]) - pos.x) / maxf(next.x - pos.x, 0.0001)
			heights.append(lerpf(pos.y, next.y, t))
			index += 1
		pos = next
		time += dt
	while heights.size() < distances.size():
		heights.append(-INF)
	return heights


func _physics_process(delta: float) -> void:
	if _bullets.is_empty():
		return
	var space := get_world_3d().direct_space_state
	for i in range(_bullets.size() - 1, -1, -1):
		var bullet: Dictionary = _bullets[i]
		var pos: Vector3 = bullet.pos
		var vel: Vector3 = bullet.vel
		var speed := vel.length()
		# Air resistance (grows with speed squared) and gravity.
		vel -= vel * clampf(speed * float(bullet.drag) * delta, 0.0, 0.9)
		vel += Vector3.DOWN * GRAVITY * delta
		var next := pos + vel * delta
		var query := PhysicsRayQueryParameters3D.create(pos, next, int(bullet.mask), bullet.exclude)
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			_update_streak(bullet, pos, hit.position)
			_on_hit(bullet, hit, vel.normalized())
			_remove(i)
			continue
		_update_streak(bullet, pos, next)
		bullet.pos = next
		bullet.vel = vel
		bullet.time = float(bullet.time) + delta
		if bullet.time > float(bullet.max_time) or next.y < -50.0:
			_remove(i)


func _on_hit(bullet: Dictionary, hit: Dictionary, direction: Vector3) -> void:
	var collider: Object = hit.collider
	var point: Vector3 = hit.position
	var normal: Vector3 = hit.normal
	var source: Node3D = null
	if bullet.source:
		source = (bullet.source as WeakRef).get_ref() as Node3D
	_spark(point)
	if collider is Node3D:
		_hole(collider as Node3D, point, normal)
	if bullet.sound:
		var soft := collider is Combatant or collider is XRPlayer or (collider is Grabbable and (collider as Node).get_parent() is Ragdoll)
		Sfx.play_at_position(self, point, Sfx.impact_flesh() if soft else Sfx.impact_hard(), -4.0, 0.15)
	var force := float(bullet.force)
	if collider.has_method("take_damage"):
		collider.call("take_damage", float(bullet.damage), point, direction, force, source)
	elif collider.has_method("on_bullet_hit"):
		collider.call("on_bullet_hit", point, direction, force)
	elif collider is Node and (collider as Node).get_parent() and (collider as Node).get_parent().has_method("on_bullet_hit"):
		(collider as Node).get_parent().call("on_bullet_hit", point, direction, force)
	elif collider is RigidBody3D:
		var body := collider as RigidBody3D
		body.apply_impulse(direction * force, point - body.global_position)


func _remove(index: int) -> void:
	var bullet: Dictionary = _bullets[index]
	if bullet.streak and is_instance_valid(bullet.streak):
		var streak := bullet.streak as Node
		get_tree().create_timer(0.03).timeout.connect(streak.queue_free)
	_bullets.remove_at(index)


func _make_streak(color: Color) -> MeshInstance3D:
	var key := color.to_html()
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = color
		_materials[key] = material
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.006, 0.006, 1.0)
	var streak := MeshInstance3D.new()
	streak.mesh = mesh
	streak.material_override = _materials[key]
	streak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	streak.visible = false
	add_child(streak)
	return streak


## The tracer streak trails behind the bullet.
func _update_streak(bullet: Dictionary, from: Vector3, to: Vector3) -> void:
	if bullet.streak == null:
		return
	var streak := bullet.streak as MeshInstance3D
	var length := from.distance_to(to)
	if length < 0.01:
		return
	var direction := (to - from) / length
	length = minf(length, STREAK_LENGTH)
	var up := Vector3.UP if absf(direction.y) < 0.99 else Vector3.RIGHT
	streak.global_transform = Transform3D(Basis.looking_at(direction, up), to - direction * length * 0.5)
	streak.scale = Vector3(1, 1, length)
	streak.visible = true


func _spark(at: Vector3) -> void:
	if _spark_mesh == null:
		_spark_mesh = SphereMesh.new()
		_spark_mesh.radius = 0.02
		_spark_mesh.height = 0.04
		_spark_mesh.radial_segments = 8
		_spark_mesh.rings = 4
	var spark := MeshInstance3D.new()
	spark.mesh = _spark_mesh
	spark.material_override = _materials.values()[0] if not _materials.is_empty() else null
	spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(spark)
	spark.global_position = at
	get_tree().create_timer(0.05).timeout.connect(spark.queue_free)


func _hole(target: Node3D, at: Vector3, normal: Vector3) -> void:
	if target is XRPlayer:
		return
	if _hole_mesh == null:
		_hole_mesh = SphereMesh.new()
		_hole_mesh.radius = 0.007
		_hole_mesh.height = 0.014
		_hole_mesh.radial_segments = 8
		_hole_mesh.rings = 4
		_hole_material = StandardMaterial3D.new()
		_hole_material.albedo_color = Color(0.04, 0.04, 0.04)
		_hole_material.roughness = 1.0
	var hole := MeshInstance3D.new()
	hole.mesh = _hole_mesh
	hole.material_override = _hole_material
	hole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hole.add_to_group("bullet_hole")
	target.add_child(hole)
	hole.global_position = at + normal * 0.002
	_holes.append(hole)
	while _holes.size() > MAX_HOLES:
		var old: Variant = _holes.pop_front()
		if is_instance_valid(old):
			(old as Node).queue_free()
