class_name Face
extends Node3D
## A simple cartoon face on a round head: eyes (with blinking), eyebrows and a mouth.
## Put it at the centre of the head; the face looks along this node's -Z.
## set_expression(): "neutral", "happy", "talk", "pain", "hurt", "scared", "angry", "dizzy", "dead".
## Expressions blend smoothly. While talking the mouth flaps.

const EXPRESSIONS := {
	# eye_open (0 shut .. 1.3 wide), brow_y, brow_tilt (+ = inner ends up, worried / pained;
	# - = inner ends down, angry), mouth_w, mouth_open, mouth_y, smile (+ corners up).
	"neutral": [1.0, 0.0, 0.0, 1.0, 0.1, 0.0, 0.25],
	"happy": [0.9, 0.01, 0.1, 1.15, 0.25, 0.0, 1.0],
	"talk": [1.0, 0.01, 0.05, 1.0, 0.5, 0.0, 0.4],
	"pain": [0.12, -0.012, 0.55, 1.5, 1.0, -0.005, -0.9],
	"hurt": [0.6, -0.005, 0.35, 1.1, 0.25, 0.0, -0.6],
	"scared": [1.35, 0.025, 0.45, 0.7, 0.9, -0.004, -0.5],
	"angry": [0.7, -0.012, -0.6, 1.25, 0.15, 0.0, -0.7],
	"dizzy": [0.45, 0.01, 0.3, 0.9, 0.35, 0.0, -0.2],
	"dead": [1.0, -0.005, 0.0, 1.2, 0.7, -0.005, -0.3],
}

## Faces can be switched off in the sandbox settings (FACES button).
static var enabled := true

var talking := false
var expression := "neutral"

var _radius := 0.11
var _params: Array = EXPRESSIONS.neutral.duplicate()
var _eyes: Array[Node3D] = []
var _pupils: Array[MeshInstance3D] = []
var _brows: Array[MeshInstance3D] = []
var _crosses: Array[Node3D] = []
var _mouth: MeshInstance3D
var _mouth_corners: Array[MeshInstance3D] = []
var _blink := 0.0
var _next_blink := 2.0
var _talk_phase := 0.0
var _dizzy := 0.0

static var _white: StandardMaterial3D
static var _dark: StandardMaterial3D
static var _mouth_material: StandardMaterial3D
static var _sphere: SphereMesh
static var _box: BoxMesh


## `radius`: head radius. `brow_color`: eyebrow colour.
func setup(radius: float, brow_color := Color(0.12, 0.08, 0.05)) -> void:
	_radius = radius
	_make_resources()
	var r := radius
	var brow_material := StandardMaterial3D.new()
	brow_material.albedo_color = brow_color
	brow_material.roughness = 0.9
	for side: float in [-1.0, 1.0]:
		var eye := Node3D.new()
		eye.position = Vector3(side * r * 0.38, r * 0.18, -r * 0.86)
		add_child(eye)
		var white := _part(eye, _sphere, _white, Vector3.ONE * r * 0.36, Vector3.ZERO)
		white.scale = Vector3(r * 0.36, r * 0.36, r * 0.2)
		var pupil := _part(eye, _sphere, _dark, Vector3(r * 0.17, r * 0.17, r * 0.1), Vector3(0, 0, -r * 0.09))
		_eyes.append(eye)
		_pupils.append(pupil)
		var brow := _part(self, _box, brow_material, Vector3(r * 0.42, r * 0.08, r * 0.08), Vector3(side * r * 0.38, r * 0.48, -r * 0.84))
		_brows.append(brow)
		# X eyes, shown when dead.
		var cross := Node3D.new()
		cross.position = eye.position + Vector3(0, 0, -r * 0.06)
		cross.visible = false
		add_child(cross)
		for angle: float in [0.785, -0.785]:
			var bar := _part(cross, _box, _dark, Vector3(r * 0.42, r * 0.07, r * 0.04), Vector3.ZERO)
			bar.rotation.z = angle
		_crosses.append(cross)
	_mouth = _part(self, _box, _mouth_material, Vector3(r * 0.5, r * 0.08, r * 0.06), Vector3(0, -r * 0.42, -r * 0.88))
	for side: float in [-1.0, 1.0]:
		_mouth_corners.append(_part(self, _box, _mouth_material, Vector3(r * 0.14, r * 0.06, r * 0.06), Vector3.ZERO))
	_next_blink = randf_range(1.0, 4.0)


func _ready() -> void:
	add_to_group("face")
	visible = enabled
	set_process(enabled)


## Shows or hides every face (now and for people who appear later).
static func set_enabled(tree: SceneTree, on: bool) -> void:
	enabled = on
	for node in tree.get_nodes_in_group("face"):
		(node as Face).visible = on
		(node as Face).set_process(on)


func set_expression(name: String) -> void:
	if EXPRESSIONS.has(name):
		expression = name


func _process(delta: float) -> void:
	var target: Array = EXPRESSIONS[expression]
	var blend := 1.0 - exp(-12.0 * delta)
	for i in _params.size():
		_params[i] = lerpf(_params[i], target[i], blend)
	var r := _radius
	var dead := expression == "dead"
	# Blinking (not when dead or squeezed shut in pain).
	_next_blink -= delta
	if _next_blink <= 0.0:
		_next_blink = randf_range(2.0, 5.0)
		_blink = 0.15
	_blink = maxf(_blink - delta, 0.0)
	var open: float = _params[0] * (0.08 if _blink > 0.0 and not dead else 1.0)
	_dizzy += delta * 9.0
	for i in 2:
		var eye := _eyes[i]
		eye.visible = not dead
		eye.scale = Vector3(1.0, maxf(open, 0.05), 1.0)
		var wobble := Vector3(cos(_dizzy + i * PI), sin(_dizzy + i * PI), 0) * r * 0.08 if expression == "dizzy" else Vector3.ZERO
		_pupils[i].position = Vector3(0, 0, -r * 0.09) + wobble
		_crosses[i].visible = dead
		var side := -1.0 if i == 0 else 1.0
		var brow := _brows[i]
		brow.position = Vector3(side * r * 0.38, r * 0.48 + float(_params[1]), -r * 0.84)
		# Tilt: + raises the inner end (towards the nose).
		brow.rotation.z = -side * float(_params[2]) * 0.6
	# Mouth: width, how open, smile or frown at the corners. Flaps while talking.
	var mouth_open: float = _params[4]
	if talking:
		_talk_phase += delta * 14.0
		mouth_open *= 0.35 + 0.65 * absf(sin(_talk_phase))
	var width: float = _params[3]
	var mouth_y := -r * 0.42 + float(_params[5])
	_mouth.scale = Vector3(r * 0.5 * width, r * 0.08 * (1.0 + mouth_open * 3.5), r * 0.06)
	_mouth.position = Vector3(0, mouth_y, -r * 0.88)
	var smile: float = _params[6]
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var corner := _mouth_corners[i]
		corner.position = Vector3(side * r * 0.25 * width, mouth_y + smile * r * 0.07, -r * 0.88)
		corner.rotation.z = side * smile * 0.6


func _part(parent: Node3D, mesh: Mesh, material: Material, size: Vector3, pos: Vector3) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.scale = size
	instance.position = pos
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


static func _make_resources() -> void:
	if _white:
		return
	_white = StandardMaterial3D.new()
	_white.albedo_color = Color(0.95, 0.95, 0.93)
	_white.roughness = 0.4
	_dark = StandardMaterial3D.new()
	_dark.albedo_color = Color(0.04, 0.04, 0.05)
	_dark.roughness = 0.3
	_mouth_material = StandardMaterial3D.new()
	_mouth_material.albedo_color = Color(0.25, 0.04, 0.05)
	_mouth_material.roughness = 0.6
	# Unit shapes, sized by each part's scale.
	_sphere = SphereMesh.new()
	_sphere.radius = 0.5
	_sphere.height = 1.0
	_sphere.radial_segments = 10
	_sphere.rings = 6
	_box = BoxMesh.new()
	_box.size = Vector3.ONE
