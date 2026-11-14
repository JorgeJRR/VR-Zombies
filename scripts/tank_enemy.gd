class_name EnemyTank
extends Node3D
## An enemy tank in the Tiger crew mode, built from armour plates with real thicknesses and slopes.
## Every plate is its own collision body that knows its thickness (mm) and what lies behind it
## (crew, ammunition, engine, tracks, turret ring, gun). A hit is worked out from the plate's
## thickness and the angle the round strikes it at, so the same round can bounce off the sloped
## front and go straight through the thin side or rear.
## Behaviour: drives from far away to cover behind a hedgerow (hull down), turns its turret
## towards the Tiger and fires from short halts. After a while it moves to other cover.

## mm / slope pairs are [thickness, degrees from vertical]. Values follow the real tanks.
const SPECS := {
	"t34": {
		"name": "T-34-85", "hp": 100.0, "drive_speed": 4.8, "color": Color(0.25, 0.3, 0.19), "marking": "214",
		"length": 6.1, "width": 3.0, "clearance": 0.4, "nose_y": 0.85, "top_y": 1.5, "track_h": 1.0,
		"track_w": 0.5, "wheels": 5, "wheel_r": 0.4,
		"front_upper": [45.0, 60.0], "front_lower": [45.0, 53.0], "side_upper": [45.0, 40.0], "side_lower": 45.0,
		"rear": [45.0, 47.0], "roof": 20.0,
		"turret": {"z": -0.55, "w": 2.0, "l": 2.5, "h": 0.75, "front": [90.0, 20.0], "side": [75.0, 20.0],
			"rear": [52.0, 10.0], "roof": 20.0, "mantlet": 80.0, "ring": 45.0, "cupola": 52.0},
		"gun": {"name": "85 mm ZiS-S-53", "length": 4.6, "radius": 0.075, "caliber": 85.0, "speed": 792.0,
			"drag": 0.00015, "pen": 140.0, "kinetic": true, "damage": 32.0, "ricochet": 70.0, "normalize": 4.0,
			"reload": [9.0, 14.0], "tracer": Color(1.0, 0.9, 0.6)},
	},
	"m4": {
		"name": "M4A3 Sherman", "hp": 95.0, "drive_speed": 4.5, "color": Color(0.3, 0.31, 0.2), "marking": "A 12",
		"length": 5.9, "width": 2.62, "clearance": 0.45, "nose_y": 1.05, "top_y": 1.95, "track_h": 1.0,
		"track_w": 0.42, "wheels": 6, "wheel_r": 0.26,
		"front_upper": [63.0, 47.0], "front_lower": [51.0, 40.0], "side_upper": [38.0, 0.0], "side_lower": 38.0,
		"rear": [38.0, 10.0], "roof": 19.0,
		"turret": {"z": -0.25, "w": 1.75, "l": 2.1, "h": 0.72, "front": [76.0, 30.0], "side": [51.0, 5.0],
			"rear": [51.0, 0.0], "roof": 25.0, "mantlet": 89.0, "ring": 38.0, "cupola": 51.0},
		"gun": {"name": "75 mm M3", "length": 3.0, "radius": 0.06, "caliber": 75.0, "speed": 619.0,
			"drag": 0.00014, "pen": 104.0, "kinetic": true, "damage": 26.0, "ricochet": 70.0, "normalize": 4.0,
			"reload": [7.0, 11.0], "tracer": Color(1.0, 0.95, 0.75)},
	},
	"is2": {
		"name": "IS-2", "hp": 130.0, "drive_speed": 3.6, "color": Color(0.26, 0.29, 0.18), "marking": "101",
		"length": 6.8, "width": 3.07, "clearance": 0.42, "nose_y": 0.9, "top_y": 1.55, "track_h": 1.0,
		"track_w": 0.65, "wheels": 6, "wheel_r": 0.33,
		"front_upper": [120.0, 60.0], "front_lower": [100.0, 30.0], "side_upper": [90.0, 15.0], "side_lower": 90.0,
		"rear": [60.0, 49.0], "roof": 30.0,
		"turret": {"z": -0.4, "w": 2.1, "l": 2.6, "h": 0.82, "front": [100.0, 25.0], "side": [90.0, 20.0],
			"rear": [90.0, 30.0], "roof": 30.0, "mantlet": 100.0, "ring": 60.0, "cupola": 90.0},
		"gun": {"name": "122 mm D-25T", "length": 5.2, "radius": 0.09, "caliber": 122.0, "speed": 795.0,
			"drag": 0.00012, "pen": 190.0, "kinetic": true, "damage": 50.0, "ricochet": 70.0, "normalize": 4.0,
			"reload": [22.0, 30.0], "tracer": Color(1.0, 0.85, 0.55)},
	},
}
const PLATE := 0.08
## Physics layer of enemy armour plates (the "enemy" layer).
const PLATE_LAYER := 16
const TURN_SPEED := 0.35
const TURRET_SPEED := 0.25

var kind := ""
var spec: Dictionary
var gun_data: Dictionary
var display_name := ""
var crew: TankCrew
var hp := 100.0
var dead := false
var immobile := false
var gun_broken := false
var turret_jammed := false
## Engine fire: the tank burns out unless it is already dead.
var burning := false
## Waypoints (in the crew mode's space). Empty = holding position.
var path: Array[Vector3] = []
var speed := 4.0
## Index of the cover point it is using (the crew mode hands these out).
var cover_index := -1

var _turret: Node3D
var _gun: Node3D
var _muzzle: Node3D
var _paint: StandardMaterial3D
var _dark: StandardMaterial3D
var _fire_clock := 8.0
var _spread := 1.6
var _aimed := false
var _still_time := 0.0
var _drive_clock := 0.0
var _short_halt := 0.0
var _hold_clock := 0.0
var _hold_limit := 50.0
var _fire_light: OmniLight3D
var _wreck_time := 0.0


func setup(kind_name: String, owner_crew: TankCrew, start: Vector3, route: Array[Vector3]) -> void:
	kind = kind_name
	spec = SPECS[kind_name]
	gun_data = spec.gun
	crew = owner_crew
	display_name = spec.name
	hp = spec.hp
	speed = spec.drive_speed
	path = route
	position = start
	_fire_clock = randf_range(6.0, 12.0)
	_hold_limit = randf_range(40.0, 70.0)
	_build()
	if not path.is_empty():
		var to := path[0] - start
		rotation.y = atan2(-to.x, -to.z)


func is_moving() -> bool:
	return not dead and not immobile and not path.is_empty() and _short_halt <= 0.0


# --- Hits ---

## Works out what a round does where it hit. Returns a report for the gunner's sight.
func take_hit(plate: Node3D, point: Vector3, normal: Vector3, direction: Vector3, shell: Dictionary, impact_speed: float) -> Dictionary:
	var mm: float = plate.get_meta("mm")
	var zone: String = plate.get_meta("zone")
	var module: String = plate.get_meta("module")
	var angle := rad_to_deg(acos(clampf(-direction.dot(normal), 0.0, 1.0)))
	var check := TankCrew.armor_check(mm, angle, shell, impact_speed)
	var report := {"tank": display_name, "zone": zone, "mm": mm, "angle": angle, "eff": check.eff,
			"pen": check.pen, "result": check.result, "effect": ""}
	if dead:
		report.effect = "already knocked out"
		return report
	if module == "track":
		report.result = "track"
		report.effect = "track already broken" if immobile else "track broken, immobilised"
		immobile = true
		return report
	if check.result == "pen":
		report.effect = _penetrate(_module_at(module, point), shell, plate, point, normal)
	elif shell.get("blast", false):
		report.effect = _blast(module)
	elif check.result == "nopen":
		report.effect = "no damage"
	return report


## Track damage from a high explosive round landing next to the tank.
func near_blast(distance: float) -> String:
	if dead or distance > 4.0:
		return ""
	if not immobile and randf() < 0.5:
		immobile = true
		return "track blown off"
	hp -= 4.0
	return ""


func _module_at(module: String, point: Vector3) -> String:
	if module != "hull":
		return module
	var local := to_local(point)
	var along := local.z / (float(spec.length) * 0.5)
	if along > 0.3:
		return "engine"
	if along > -0.35 and local.y < float(spec.top_y) - 0.25:
		return "ammo"
	return "crew"


func _penetrate(module: String, shell: Dictionary, plate: Node3D, point: Vector3, normal: Vector3) -> String:
	_hole(plate, point, normal)
	var damage: float = float(shell.damage) * randf_range(0.8, 1.2)
	var effect := "crew hit"
	match module:
		"ammo":
			if randf() < 0.45:
				_knock_out(true)
				return "AMMUNITION EXPLODED"
			damage *= 1.3
			effect = "fighting compartment hit"
		"engine":
			immobile = true
			damage *= 0.6
			effect = "engine destroyed"
			if randf() < 0.45 and not burning:
				burning = true
				_start_fire()
				effect = "engine on fire"
		"turret":
			damage *= 1.1
			effect = "turret crew hit"
			if randf() < 0.35:
				gun_broken = true
				effect = "gun knocked out"
		"ring":
			turret_jammed = true
			damage *= 0.7
			effect = "turret jammed"
		"gun":
			gun_broken = true
			return "gun barrel destroyed"
	hp -= damage
	if hp <= 0.0:
		_knock_out(false)
		return "KNOCKED OUT"
	return "%s (%d%% left)" % [effect, int(hp / float(spec.hp) * 100.0)]


## High explosive that did not get through the armour still wrecks what is outside.
func _blast(module: String) -> String:
	match module:
		"gun":
			gun_broken = true
			return "gun barrel damaged"
		"turret", "ring":
			if randf() < 0.3:
				gun_broken = true
				return "gun and sights damaged"
		"hull":
			if randf() < 0.15:
				immobile = true
				return "running gear damaged"
	hp -= 6.0
	if hp <= 0.0:
		_knock_out(false)
		return "KNOCKED OUT"
	return "crew shaken, armour held"


## A glowing hole where a round went through.
func _hole(plate: Node3D, point: Vector3, normal: Vector3) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.07
	mesh.bottom_radius = 0.07
	mesh.height = 0.02
	mesh.radial_segments = 10
	var material := LevelBuilder.color_material(Color(1.0, 0.45, 0.1), 0.5, 3.0)
	var hole := MeshInstance3D.new()
	hole.mesh = mesh
	hole.material_override = material
	plate.add_child(hole)
	# The disc's axis (Y) points out of the plate.
	var x_axis := normal.cross(Vector3.UP if absf(normal.y) < 0.99 else Vector3.RIGHT).normalized()
	hole.global_transform = Transform3D(Basis(x_axis, normal, x_axis.cross(normal)), point + normal * 0.01)
	var tween := hole.create_tween()
	tween.tween_property(material, "albedo_color", Color(0.05, 0.04, 0.03), 4.0)
	tween.parallel().tween_property(material, "emission_energy_multiplier", 0.0, 4.0)


func _knock_out(explode: bool) -> void:
	if dead:
		return
	dead = true
	hp = 0.0
	_paint.albedo_color = _paint.albedo_color.darkened(0.65)
	_start_fire()
	_add_smoke()
	if explode and is_instance_valid(_turret):
		crew.big_explosion(global_position + Vector3.UP * 1.6)
		# The turret is thrown off and lands beside the hull.
		var landing := _turret.position + Vector3(randf_range(-2.5, 2.5), -0.6, randf_range(-1.5, 2.5))
		var tween := _turret.create_tween()
		tween.tween_property(_turret, "position", _turret.position + Vector3(landing.x * 0.3, 7.0, 0.0), 0.7) \
				.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tween.parallel().tween_property(_turret, "rotation", Vector3(randf_range(-0.6, 0.6), randf_range(-3.0, 3.0), randf_range(-0.8, 0.8)), 1.4)
		tween.tween_property(_turret, "position", landing, 0.7).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	crew.on_enemy_destroyed(self)


func _start_fire() -> void:
	if _fire_light:
		return
	_fire_light = OmniLight3D.new()
	_fire_light.light_color = Color(1.0, 0.5, 0.15)
	_fire_light.omni_range = 9.0
	_fire_light.light_energy = 3.0
	_fire_light.position = Vector3(0.0, float(spec.top_y) + 0.8, float(spec.length) * 0.25)
	add_child(_fire_light)


func _add_smoke() -> void:
	var smoke := CPUParticles3D.new()
	smoke.amount = 18
	smoke.lifetime = 7.0
	var mesh := SphereMesh.new()
	mesh.radius = 0.9
	mesh.height = 1.8
	mesh.radial_segments = 8
	mesh.rings = 4
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.roughness = 1.0
	mesh.material = material
	smoke.mesh = mesh
	smoke.direction = Vector3.UP
	smoke.spread = 12.0
	smoke.initial_velocity_min = 1.5
	smoke.initial_velocity_max = 3.0
	smoke.gravity = Vector3(0.7, 0.35, 0.0)
	smoke.scale_amount_min = 0.8
	smoke.scale_amount_max = 1.8
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.08, 0.08, 0.08, 0.85))
	ramp.set_color(1, Color(0.35, 0.35, 0.35, 0.0))
	smoke.color_ramp = ramp
	smoke.position = Vector3(0.0, float(spec.top_y) + 0.6, 0.3)
	add_child(smoke)


# --- Behaviour ---

func _physics_process(delta: float) -> void:
	if crew == null or not crew.active or is_queued_for_deletion():
		return
	if dead:
		_wreck_time += delta
		if _fire_light:
			_fire_light.light_energy = maxf(0.0, 2.5 + sin(_wreck_time * 13.0) * 0.8 + randf() * 0.6 - _wreck_time * 0.02)
		return
	if burning:
		hp -= 7.0 * delta
		_fire_light.light_energy = 2.5 + randf() * 1.5
		if hp <= 0.0:
			_knock_out(false)
			return
	_drive(delta)
	_aim_turret(delta)
	_fire_control(delta)


func _drive(delta: float) -> void:
	if immobile or path.is_empty():
		_still_time += delta
		if path.is_empty() and not immobile:
			_hold_clock += delta
			if _hold_clock > _hold_limit:
				_hold_clock = 0.0
				_hold_limit = randf_range(40.0, 70.0)
				crew.relocate(self)
		return
	if _short_halt > 0.0:
		_short_halt -= delta
		_still_time += delta
		return
	var to := path[0] - position
	to.y = 0.0
	if to.length() < 3.0:
		path.remove_at(0)
		if path.is_empty():
			_still_time = 0.0
			crew.on_enemy_halted(self)
		return
	var wanted := atan2(-to.x, -to.z)
	var diff := wrapf(wanted - rotation.y, -PI, PI)
	rotation.y += clampf(diff, -TURN_SPEED * delta, TURN_SPEED * delta)
	_still_time = 0.0
	if absf(diff) < 0.4:
		position += -transform.basis.z * speed * delta
		# Short halts to fire on the way.
		_drive_clock += delta
		if _drive_clock > 22.0 and not gun_broken:
			_drive_clock = 0.0
			_short_halt = 8.0
			_fire_clock = minf(_fire_clock, 4.0)


func _aim_turret(delta: float) -> void:
	if not is_instance_valid(_turret):
		return
	var target := to_local(crew.tiger_center()) - _turret.position
	var wanted := atan2(-target.x, -target.z)
	var diff := wrapf(wanted - _turret.rotation.y, -PI, PI)
	if not turret_jammed:
		_turret.rotation.y += clampf(diff, -TURRET_SPEED * delta, TURRET_SPEED * delta)
	_aimed = absf(diff) < 0.03


func _fire_control(delta: float) -> void:
	if gun_broken or _still_time < 2.0:
		return
	_fire_clock -= delta
	if _fire_clock > 0.0 or not _aimed:
		return
	var reload: Array = gun_data.reload
	_fire_clock = randf_range(float(reload[0]), float(reload[1]))
	crew.enemy_fire(self, _muzzle.global_position, gun_data, _spread)
	# Every shot from the same spot gets closer.
	_spread = maxf(_spread * 0.72, 0.45)


## Called when it starts driving to new cover: it has to find the range again.
func new_route(route: Array[Vector3]) -> void:
	path = route
	_spread = maxf(_spread, 1.2)
	_drive_clock = 0.0


# --- Building ---

func _build() -> void:
	_paint = LevelBuilder.color_material(spec.color, 0.85)
	_dark = LevelBuilder.color_material(Color(0.1, 0.1, 0.09), 0.9)
	var length: float = spec.length
	var width: float = spec.width
	var clearance: float = spec.clearance
	var nose_y: float = spec.nose_y
	var top_y: float = spec.top_y
	var track_h: float = spec.track_h
	var track_w: float = spec.track_w
	var front := -length * 0.5
	var back := length * 0.5

	var upper: Array = spec.front_upper
	var upper_h := top_y - nose_y
	var upper_a := deg_to_rad(float(upper[1]))
	var glacis_depth := upper_h * tan(upper_a)
	_armor(self, "upper front plate", Vector3(0.0, nose_y + upper_h * 0.5, front + glacis_depth * 0.5),
			Vector3(width - 0.12, upper_h / cos(upper_a), PLATE), 0.0, upper[1], upper[0], "hull", _paint)
	var lower: Array = spec.front_lower
	var lower_h := nose_y - clearance
	var lower_a := deg_to_rad(float(lower[1]))
	_armor(self, "lower front plate", Vector3(0.0, clearance + lower_h * 0.5, front + lower_h * tan(lower_a) * 0.5),
			Vector3(width - track_w * 2.0 - 0.04, lower_h / cos(lower_a), PLATE), 0.0, -float(lower[1]), lower[0], "hull", _paint)
	var rear: Array = spec.rear
	var rear_h := top_y - clearance
	var rear_a := deg_to_rad(float(rear[1]))
	var rear_depth := rear_h * tan(rear_a)
	_armor(self, "rear plate", Vector3(0.0, clearance + rear_h * 0.5, back - rear_depth * 0.5),
			Vector3(width - 0.12, rear_h / cos(rear_a), PLATE), 180.0, rear[1], rear[0], "hull", _paint)

	var side: Array = spec.side_upper
	var side_h := top_y - track_h
	var side_a := deg_to_rad(float(side[1]))
	var side_inset := side_h * tan(side_a)
	var side_start := front + glacis_depth * 0.5
	var side_end := back - rear_depth * 0.5
	var side_z := (side_start + side_end) * 0.5
	var side_length := side_end - side_start
	for s: float in [-1.0, 1.0]:
		_armor(self, "upper side", Vector3(s * (width * 0.5 - side_inset * 0.5), track_h + side_h * 0.5, side_z),
				Vector3(side_length, side_h / cos(side_a), PLATE), -90.0 * s, side[1], side[0], "hull", _paint)
		_armor(self, "lower side", Vector3(s * (width * 0.5 - track_w - 0.03), (clearance + track_h) * 0.5, 0.0),
				Vector3(length * 0.85, track_h - clearance, PLATE), -90.0 * s, 0.0, spec.side_lower, "hull", _dark)
		_armor(self, "track", Vector3(s * (width * 0.5 - track_w * 0.5), track_h * 0.5, 0.0),
				Vector3(track_w, track_h, length * 0.98), 0.0, 0.0, 20.0, "track", _dark)
		var wheels: int = spec.wheels
		var wheel_r: float = spec.wheel_r
		for i in wheels:
			var wheel := LevelBuilder.cylinder(self, wheel_r, 0.1, Vector3.ZERO, _dark, false)
			wheel.rotation.z = PI * 0.5
			wheel.position = Vector3(s * (width * 0.5 + 0.02), wheel_r + 0.04,
					lerpf(front + 0.6, back - 0.6, float(i) / float(maxi(wheels - 1, 1))))
	_armor(self, "hull roof", Vector3(0.0, top_y, side_z), Vector3(width - side_inset * 2.0 - 0.1, side_length, PLATE),
			0.0, 90.0, spec.roof, "hull", _paint)
	# Plugs the gaps between the plates.
	_armor(self, "hull", Vector3(0.0, (clearance + top_y) * 0.5, side_z),
			Vector3(minf(width - track_w * 2.0, width - side_inset * 2.0) - 0.25, top_y - clearance - 0.25, side_length - 0.5),
			0.0, 0.0, spec.side_lower, "hull", null)
	_build_turret(top_y)


func _build_turret(top_y: float) -> void:
	var t: Dictionary = spec.turret
	_turret = Node3D.new()
	_turret.name = "Turret"
	_turret.position = Vector3(0.0, top_y + 0.1, float(t.z))
	add_child(_turret)
	var w: float = t.w
	var l: float = t.l
	var h: float = t.h
	var front: Array = t.front
	var side: Array = t.side
	var rear: Array = t.rear
	var front_a := deg_to_rad(float(front[1]))
	var front_depth := h * tan(front_a)
	var side_a := deg_to_rad(float(side[1]))
	var side_in := h * tan(side_a)
	var rear_a := deg_to_rad(float(rear[1]))
	var rear_in := h * tan(rear_a)
	_armor(_turret, "turret front", Vector3(0.0, h * 0.5, -l * 0.5 + front_depth * 0.5),
			Vector3(w - side_in, h / cos(front_a), PLATE), 0.0, front[1], front[0], "turret", _paint)
	for s: float in [-1.0, 1.0]:
		_armor(_turret, "turret side", Vector3(s * (w * 0.5 - side_in * 0.5), h * 0.5, 0.0),
				Vector3(l - (front_depth + rear_in) * 0.5, h / cos(side_a), PLATE), -90.0 * s, side[1], side[0], "turret", _paint)
		var marking := LevelBuilder.label(_turret, String(spec.marking), Vector3(s * (w * 0.5 - side_in * 0.5 + 0.06), h * 0.5, 0.15),
				0.006, false, 48)
		marking.rotation.y = -PI * 0.5 * s
		marking.modulate = Color(0.9, 0.9, 0.85)
	_armor(_turret, "turret rear", Vector3(0.0, h * 0.5, l * 0.5 - rear_in * 0.5),
			Vector3(w - side_in, h / cos(rear_a), PLATE), 180.0, rear[1], rear[0], "turret", _paint)
	_armor(_turret, "turret roof", Vector3(0.0, h, (front_depth - rear_in) * 0.5),
			Vector3(w - side_in * 2.0, l - front_depth - rear_in, PLATE), 0.0, 90.0, t.roof, "turret", _paint)
	_armor(_turret, "turret ring", Vector3(0.0, -0.05, 0.0), Vector3(w * 0.7, 0.1, l * 0.6), 0.0, 0.0, t.ring, "ring", _dark)
	_armor(_turret, "turret", Vector3(0.0, h * 0.5, 0.0),
			Vector3(w - side_in * 2.0 - 0.2, h - 0.15, l - front_depth - rear_in - 0.2), 0.0, 0.0, side[0], "turret", null)
	_armor(_turret, "commander's cupola", Vector3(-w * 0.22, h + 0.13, l * 0.12), Vector3(0.55, 0.26, 0.55),
			0.0, 0.0, t.cupola, "turret", _paint)
	var mantlet_z := -l * 0.5 + front_depth * 0.5 - 0.14
	_armor(_turret, "gun mantlet", Vector3(0.0, h * 0.5, mantlet_z), Vector3(w * 0.42, h * 0.62, 0.22),
			0.0, 0.0, t.mantlet, "turret", _paint)
	_gun = Node3D.new()
	_gun.position = Vector3(0.0, h * 0.5, mantlet_z - 0.11)
	_turret.add_child(_gun)
	var gun_length: float = gun_data.length
	var radius: float = gun_data.radius
	var barrel := LevelBuilder.cylinder(_gun, radius, gun_length, Vector3(0.0, 0.0, -gun_length * 0.5), _paint, false)
	barrel.rotation.x = PI * 0.5
	_armor(_gun, "gun barrel", Vector3(0.0, 0.0, -gun_length * 0.5), Vector3(radius * 2.4, radius * 2.4, gun_length),
			0.0, 0.0, 25.0, "gun", null)
	_muzzle = Node3D.new()
	_muzzle.position.z = -gun_length - 0.1
	_gun.add_child(_muzzle)


## One armour plate (or block): a collision body on the enemy layer that knows its thickness.
## The plate faces -Z, then is tilted back by `slope` and turned by `yaw` (degrees).
## size: width, height along the slope, thickness. No material = invisible (fills gaps).
func _armor(parent: Node3D, zone: String, center: Vector3, size: Vector3, yaw: float, slope: float, mm: float,
		module: String, material: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = PLATE_LAYER
	body.collision_mask = 0
	body.position = center
	body.rotation = Vector3(deg_to_rad(slope), deg_to_rad(yaw), 0.0)
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	if material:
		var mesh := BoxMesh.new()
		mesh.size = size
		var visual := MeshInstance3D.new()
		visual.mesh = mesh
		visual.material_override = material
		body.add_child(visual)
	body.set_meta("zone", zone)
	body.set_meta("mm", mm)
	body.set_meta("module", module)
	body.set_meta("tank", self)
	parent.add_child(body)
	return body
