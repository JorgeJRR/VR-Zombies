extends MeshInstance3D
## Puts drifting clouds into the sky. The clouds are drawn by the sky shader, so they always
## sit behind the world (no smearing over distant terrain). Hide this node to turn them off;
## the sandbox settings panel does that with its CLOUDS button.

const SKY_SHADER := preload("res://materials/sky_clouds.gdshader")

## 0 = clear sky, 1 = overcast.
@export_range(0.0, 1.0) var coverage := 0.48
## Raymarched 3D clouds instead of the flat layer. Looks better, costs much more GPU time.
var volumetric := false

var _sky_material: ShaderMaterial


func _ready() -> void:
	var world := get_parent().get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world == null or world.environment == null:
		push_error("CloudDome needs a WorldEnvironment next to it.")
		return
	var environment := world.environment
	if environment.sky == null:
		environment.sky = Sky.new()
	environment.background_mode = Environment.BG_SKY
	_sky_material = ShaderMaterial.new()
	_sky_material.shader = SKY_SHADER
	_sky_material.set_shader_parameter("cloud_coverage", coverage)
	_sky_material.set_shader_parameter("cloud_noise", _make_noise())
	environment.sky.sky_material = _sky_material
	# The sky moves (drifting clouds), but the reflections don't need to follow every frame.
	environment.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	environment.sky.radiance_size = Sky.RADIANCE_SIZE_64
	visibility_changed.connect(_apply)
	_apply()


static func _make_noise() -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	noise.seed = 2026
	var texture := NoiseTexture2D.new()
	texture.width = 512
	texture.height = 512
	texture.seamless = true
	texture.generate_mipmaps = true
	texture.noise = noise
	return texture


func set_volumetric(on: bool) -> void:
	volumetric = on
	_apply()


func _apply() -> void:
	if _sky_material:
		_sky_material.set_shader_parameter("volumetric", 1.0 if volumetric else 0.0)
		_sky_material.set_shader_parameter("clouds_enabled", 1.0 if is_visible_in_tree() else 0.0)
