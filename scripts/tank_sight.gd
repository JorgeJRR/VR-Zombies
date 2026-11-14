class_name TankSight
extends Node3D
## The Tiger gunner's telescope (like the TZF 9). A camera at the front of the turret, beside the
## gun, sends its picture to the eyepiece: in VR put your eye to the eyepiece, on PC the picture
## fills the screen. Two magnifications (2.5x and 5x).
## Reticle: a big aiming triangle (its tip is the aim point) with smaller triangles beside it for
## leading moving targets, and the range drum at the top. Turn the drum to the target's range and
## the gun tilts up above the line of sight, so the round drops onto the tip of the triangle.

const LENS_SIZE := 0.09
const RESOLUTION := 1024
## Our own barrel and muzzle brake sit on this render layer so the sight camera does not see them.
const OWN_TANK_LAYER := 1 << 18
## Text colour of the sight readouts.
const INK := Color(1.0, 0.78, 0.32)

const RETICLE_CODE := "
uniform float range_value = 800.0;
uniform float dust = 0.0;

float tri(vec2 p, vec2 apex, float h, float hw) {
	float dy = apex.y - p.y;
	if (dy < 0.0 || dy > h) { return 0.0; }
	return abs(p.x - apex.x) <= hw * dy / h ? 1.0 : 0.0;
}

float reticle(vec2 c) {
	float ink = tri(c, vec2(0.0), 0.05, 0.024);
	for (int i = 1; i <= 3; i++) {
		float x = float(i) * 0.07;
		ink = max(ink, tri(c, vec2(x, 0.0), 0.028, 0.013));
		ink = max(ink, tri(c, vec2(-x, 0.0), 0.028, 0.013));
	}
	// Range drum: ticks every 100 m (long ones every 500 m) slide past the pointer at the top.
	float r = length(c);
	float a = atan(c.x, c.y);
	if (abs(a) < 0.95) {
		if (abs(r - 0.435) < 0.0018) { ink = 1.0; }
		float metres = range_value + a / 0.95 * 1000.0;
		if (metres >= 0.0 && metres <= 4000.0) {
			float width = 0.0022 / max(r, 0.01) / 0.95 * 1000.0;
			float to100 = abs(fract(metres / 100.0 + 0.5) - 0.5) * 100.0;
			float to500 = abs(fract(metres / 500.0 + 0.5) - 0.5) * 500.0;
			if (to100 < width && r > 0.412 && r < 0.435) { ink = 1.0; }
			if (to500 < width * 1.5 && r > 0.392 && r < 0.435) { ink = 1.0; }
		}
	}
	ink = max(ink, tri(c, vec2(0.0, 0.385), 0.03, 0.014));
	return ink;
}

vec3 sight_color(vec3 picture, vec2 c) {
	// Dust and smoke thrown up by our own shot hide the target for a moment.
	vec3 col = mix(picture, vec3(0.56, 0.5, 0.41), clamp(dust, 0.0, 1.0) * 0.9);
	col = mix(col, vec3(0.02, 0.02, 0.015), reticle(c));
	return col * smoothstep(0.5, 0.43, length(c));
}
"

const LENS_SHADER := "
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform sampler2D view : source_color, filter_linear, repeat_disable;
uniform bool active = false;
#RETICLE
void fragment() {
	vec2 c = vec2(UV.x - 0.5, 0.5 - UV.y);
	if (length(c) > 0.5) { discard; }
	vec3 v = active ? texture(view, UV).rgb : vec3(0.02, 0.03, 0.04);
	ALBEDO = sight_color(v, c);
}
"

const SCREEN_SHADER := "
shader_type canvas_item;
#RETICLE
void fragment() {
	vec2 c = vec2(UV.x - 0.5, 0.5 - UV.y);
	COLOR = vec4(sight_color(texture(TEXTURE, UV).rgb, c), 1.0);
	if (length(c) > 0.5) { COLOR = vec4(0.0, 0.0, 0.0, 1.0); }
}
"

## Where the sight camera sits and looks (the tank moves and tilts it).
var objective: Node3D
var zoom_fov := 24.0
var range_m := 800.0
## 1 = view hidden by dust, fades back to 0.
var dust := 0.0
## Show the picture in the eyepiece (VR gunner) / on the whole screen (PC gunner).
var vr_view := false
var pc_view := false

var _viewport: SubViewport
var _camera: Camera3D
var _lens_material: ShaderMaterial
var _screen_material: ShaderMaterial
var _layer: CanvasLayer
var _picture: TextureRect
var _lens_labels: Array[Label3D] = []
var _screen_labels: Array[Label] = []
var _help: Label


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(RESOLUTION, RESOLUTION)
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)
	_camera = Camera3D.new()
	_camera.near = 0.05
	_camera.far = ScopeSight.VIEW_DISTANCE
	_camera.cull_mask = 0xFFFFF & ~ScopeSight.SCREEN_LAYER & ~OWN_TANK_LAYER
	_viewport.add_child(_camera)
	_camera.current = true

	var lens_shader := Shader.new()
	lens_shader.code = LENS_SHADER.replace("#RETICLE", RETICLE_CODE)
	_lens_material = ShaderMaterial.new()
	_lens_material.shader = lens_shader
	_lens_material.set_shader_parameter("view", _viewport.get_texture())
	var quad := QuadMesh.new()
	quad.size = Vector2(LENS_SIZE, LENS_SIZE)
	var lens := MeshInstance3D.new()
	lens.mesh = quad
	lens.material_override = _lens_material
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lens.layers = ScopeSight.SCREEN_LAYER
	add_child(lens)
	# Rubber eyecup around the lens.
	var cup := MeshInstance3D.new()
	var cup_mesh := CylinderMesh.new()
	cup_mesh.top_radius = LENS_SIZE * 0.62
	cup_mesh.bottom_radius = LENS_SIZE * 0.56
	cup_mesh.height = 0.05
	cup_mesh.cap_top = false
	cup_mesh.cap_bottom = false
	cup.mesh = cup_mesh
	cup.rotation.x = PI * 0.5
	cup.position.z = -0.012
	var rubber := LevelBuilder.color_material(Color(0.05, 0.05, 0.05), 0.95)
	rubber.cull_mode = BaseMaterial3D.CULL_DISABLED
	cup.material_override = rubber
	add_child(cup)
	# Readouts on the lens: range (top), gun state (bottom), messages (lowest).
	for y: float in [0.33, -0.31, -0.375]:
		var label := Label3D.new()
		label.font_size = 32
		label.outline_size = 6
		label.pixel_size = LENS_SIZE * 0.0011
		label.modulate = INK
		label.shaded = false
		label.double_sided = false
		label.render_priority = 2
		label.outline_render_priority = 1
		label.position = Vector3(0.0, y * LENS_SIZE, 0.0006)
		label.width = 700.0
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(label)
		_lens_labels.append(label)
	_build_screen()


func _build_screen() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 10
	_layer.visible = false
	add_child(_layer)
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(black)
	var shader := Shader.new()
	shader.code = SCREEN_SHADER.replace("#RETICLE", RETICLE_CODE)
	_screen_material = ShaderMaterial.new()
	_screen_material.shader = shader
	_picture = TextureRect.new()
	_picture.texture = _viewport.get_texture()
	_picture.material = _screen_material
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_picture)
	for i in 3:
		var label := Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_color_override("font_color", INK)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.add_theme_constant_override("outline_size", 6)
		label.add_theme_font_size_override("font_size", 26 if i == 0 else 20)
		_layer.add_child(label)
		_screen_labels.append(label)
	_help = Label.new()
	_help.position = Vector2(14, 14)
	_help.add_theme_color_override("font_color", Color(0.85, 0.85, 0.8))
	_help.add_theme_font_size_override("font_size", 16)
	_layer.add_child(_help)


## range_text above the triangle, info and message below it, help (PC) at the top left.
func set_text(range_text: String, info: String, message: String, help := "") -> void:
	var texts := [range_text, info, message]
	for i in 3:
		_lens_labels[i].text = texts[i]
		_screen_labels[i].text = texts[i]
	_help.text = help


func _process(delta: float) -> void:
	dust = move_toward(dust, 0.0, delta * 0.6)
	var on := vr_view or pc_view
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	_lens_material.set_shader_parameter("active", vr_view)
	for material in [_lens_material, _screen_material]:
		material.set_shader_parameter("range_value", range_m)
		material.set_shader_parameter("dust", dust)
	if on and is_instance_valid(objective):
		_camera.global_transform = objective.global_transform
		_camera.fov = zoom_fov
	_layer.visible = pc_view
	if pc_view:
		var screen := get_viewport().get_visible_rect().size
		var side := screen.y
		var left := (screen.x - side) * 0.5
		_picture.position = Vector2(left, 0.0)
		_picture.size = Vector2(side, side)
		var rows := [0.13, 0.80, 0.86]
		for i in 3:
			var label := _screen_labels[i]
			label.size = Vector2(side * 0.7, 30.0)
			label.position = Vector2(left + side * 0.15, side * float(rows[i]))
