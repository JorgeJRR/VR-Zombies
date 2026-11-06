class_name ScopeSight
extends Node3D
## A working rifle scope. Put this on a Node3D named "Scope" at the back lens of the scope,
## facing along the barrel (-Z). The lens shows a zoomed view from a second camera.
## The second camera only renders while the gun is held, to save performance.
## In PC mode, aiming (right click) with a scoped gun shows a full screen scope instead.
##
## Bullet drop lines: below the crosshair are short lines for longer distances (200 m, 300 m...).
## They are worked out from the gun the scope sits on (bullet speed, air resistance, zero distance).
## Put the target on the line for its distance and the bullet drops onto it.

## Field of view through the scope (smaller = more zoom). 5 is about 10x.
## How far you can see through a scope (m), both the lens view and PC full screen scoping.
const VIEW_DISTANCE := 6000.0
## Render layer for meshes that show a live camera picture (scope lenses, car mirrors).
## Those little cameras must never see these meshes, or Godot errors every frame
## ("same texture in framebuffer attachment and a uniform") and the game slows down.
const SCREEN_LAYER := 1 << 19

@export var zoom_fov := 6.0
@export var lens_size := 0.036
@export var resolution := 512
@export var close_resolution := 1024
## Show bullet drop lines under the crosshair.
@export var show_drop_marks := true

const MAX_MARKS := 12
const MARK_LIMIT := 0.43

const LENS_SHADER := "
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform sampler2D view : source_color, filter_linear, repeat_disable;
uniform bool active = false;
uniform int mark_count = 0;
uniform float marks[12];
uniform float mark_widths[12];
void fragment() {
	vec2 c = UV - 0.5;
	float r = length(c) * 2.0;
	if (r > 1.0) { discard; }
	vec3 col = active ? texture(view, UV).rgb : vec3(0.03, 0.05, 0.08) + vec3(0.12) * (1.0 - r);
	float line = 0.005;
	bool thin = (abs(c.x) < line && abs(c.y) < 0.46) || (abs(c.y) < line && abs(c.x) < 0.46);
	// Thick posts: left, right and top. The bottom one starts low so the drop lines stay clear.
	bool thick = (abs(c.x) < line * 3.0 && (c.y < -0.24 || c.y > 0.445)) || (abs(c.y) < line * 3.0 && abs(c.x) > 0.24);
	bool mark = false;
	for (int i = 0; i < mark_count; i++) {
		if (abs(c.y - marks[i]) < line * 0.9 && abs(c.x) < mark_widths[i]) { mark = true; }
	}
	if (thin || thick || mark) { col = vec3(0.0); }
	if (length(c) < 0.01) { col = vec3(1.0, 0.1, 0.1); }
	col *= smoothstep(1.0, 0.8, r);
	ALBEDO = col;
}
"

## Drop lines for the gun this scope is on: [{distance, offset (0..0.5 of the lens, down), width}].
var drop_marks: Array = []

var _viewport: SubViewport
var _camera: Camera3D
var _material: ShaderMaterial
var _gun: Grabbable
var _marks_for: Gun = null
var _labels: Array[Label3D] = []
var _close_view := false


func _ready() -> void:
	_gun = get_parent() as Grabbable
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(resolution, resolution)
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)
	_camera = Camera3D.new()
	_camera.fov = zoom_fov
	# Start past the end of the scope (and the barrel) so the camera sees past them.
	_camera.near = 0.9
	_camera.far = ScopeSight.VIEW_DISTANCE
	_camera.cull_mask = 0xFFFFF & ~SCREEN_LAYER
	_viewport.add_child(_camera)
	_camera.current = true

	var shader := Shader.new()
	shader.code = LENS_SHADER
	_material = ShaderMaterial.new()
	_material.shader = shader
	_material.set_shader_parameter("view", _viewport.get_texture())
	var quad := QuadMesh.new()
	quad.size = Vector2(lens_size, lens_size)
	var lens := MeshInstance3D.new()
	lens.mesh = quad
	lens.material_override = _material
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lens.layers = SCREEN_LAYER
	add_child(lens)


## The gun this scope is on (the scope may be built in or clipped on as an attachment).
func get_gun() -> Gun:
	if _gun is Attachment:
		var mounted := (_gun as Attachment).mounted_gun
		return mounted if mounted != null and is_instance_valid(mounted) else null
	return _gun as Gun


func is_active() -> bool:
	if _gun is Attachment:
		return (_gun as Attachment).is_in_use()
	return _gun != null and _gun.is_held() and _gun.visible


func _process(_delta: float) -> void:
	var on := is_active()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	_material.set_shader_parameter("active", on)
	var gun := get_gun()
	if on:
		_camera.global_transform = global_transform
		var player := get_tree().get_first_node_in_group("player") as XRPlayer
		# Sharper picture with your eye near the eyepiece. A little gap between the two
		# distances stops it switching back and forth every frame.
		if player != null:
			var eye_distance := player.camera.global_position.distance_to(global_position)
			if _close_view and eye_distance > 0.95:
				_close_view = false
			elif not _close_view and eye_distance < 0.8:
				_close_view = true
		var wanted_resolution := close_resolution if _close_view else resolution
		if _viewport.size.x != wanted_resolution or _viewport.size.y != wanted_resolution:
			_viewport.size = Vector2i(wanted_resolution, wanted_resolution)
		_camera.near = _clear_distance(gun)
	if gun != _marks_for:
		_marks_for = gun
		_build_drop_marks(gun)


## How far ahead the scope camera starts drawing. It has to start past the front lens of the
## scope and past the end of the barrel (and any suppressor), or it looks at the inside of
## the scope or the gun and the lens goes black.
func _clear_distance(gun: Gun) -> float:
	var distance := 0.42
	if gun != null and is_instance_valid(gun.muzzle):
		var muzzle_ahead := -(global_transform.affine_inverse() * gun.muzzle.global_position).z
		var device: Variant = gun.attachments.get("muzzle")
		if device != null and is_instance_valid(device):
			muzzle_ahead += 0.3
		distance = maxf(distance, muzzle_ahead + 0.08)
	return distance


# --- Bullet drop lines ---

func _build_drop_marks(gun: Gun) -> void:
	drop_marks.clear()
	for label in _labels:
		label.queue_free()
	_labels.clear()
	if gun != null and show_drop_marks:
		var speed := gun.get_muzzle_velocity()
		var air := gun.get_drag()
		var zero := gun.get_zero_distance()
		var tilt := Ballistics.zero_angle(speed, air, zero)
		# How far the scope sits above the barrel.
		var sight_height := (gun.global_transform.affine_inverse() * global_position).y - gun.muzzle.position.y
		var step := 100.0 if zero >= 75.0 else 25.0
		var distances: Array = []
		var d := zero + step
		while distances.size() < 16:
			distances.append(d)
			d += step
		# Bullets disappear after this long (see Gun.fire_round), so no lines past that.
		var heights := Ballistics.path_heights(speed, air, tilt, distances, gun.max_range * 1.3 / speed)
		var view_scale := 1.0 / (2.0 * tan(deg_to_rad(zoom_fov) * 0.5))
		var last_offset := 0.0
		for i in distances.size():
			var distance: float = distances[i]
			var height: float = heights[i]
			if height == -INF:
				break
			var offset := tan(atan2(sight_height - height, distance)) * view_scale
			if offset > MARK_LIMIT or drop_marks.size() >= MAX_MARKS:
				break
			if offset - last_offset < 0.011:
				continue
			last_offset = offset
			var major := int(round(distance / step)) % 2 == 0
			drop_marks.append({"distance": distance, "offset": offset, "width": 0.07 if major else 0.045})
	var offsets := PackedFloat32Array()
	var widths := PackedFloat32Array()
	offsets.resize(MAX_MARKS)
	widths.resize(MAX_MARKS)
	for i in drop_marks.size():
		offsets[i] = drop_marks[i].offset
		widths[i] = drop_marks[i].width
	_material.set_shader_parameter("mark_count", drop_marks.size())
	_material.set_shader_parameter("marks", offsets)
	_material.set_shader_parameter("mark_widths", widths)
	# Distance numbers next to the lines, on alternating sides. Lines too close to the
	# last number on that side get no number (count them from the neighbours).
	var last_label := [-1.0, -1.0]
	var side := 0
	for i in drop_marks.size():
		var mark: Dictionary = drop_marks[i]
		if float(mark.offset) - float(last_label[side]) < 0.045:
			side = 1 - side
			if float(mark.offset) - float(last_label[side]) < 0.045:
				continue
		last_label[side] = mark.offset
		mark.labelled = true
		mark.right = side == 0
		var right: bool = mark.right
		side = 1 - side
		var label := Label3D.new()
		label.text = str(int(mark.distance))
		label.font_size = 32
		label.outline_size = 8
		label.pixel_size = lens_size * 0.0012
		label.modulate = Color(1.0, 0.85, 0.25)
		label.shaded = false
		label.double_sided = false
		label.render_priority = 2
		label.outline_render_priority = 1
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if right else HORIZONTAL_ALIGNMENT_RIGHT
		var x := (float(mark.width) + 0.015) * lens_size
		label.position = Vector3(x if right else -x, -float(mark.offset) * lens_size, 0.0004)
		add_child(label)
		_labels.append(label)
