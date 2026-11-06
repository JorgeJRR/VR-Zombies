extends Node3D
## In-world settings kiosk for audio, graphics quality and procedural clouds.

const SAVE_PATH := "user://sandbox_settings.cfg"
const QUALITY_NAMES := ["PERFORMANCE", "BALANCED", "QUALITY"]

var _master_level := 10
var _sfx_level := 10
var _steps_level := 7
var _music_level := 5
var _quality := 1
var _clouds_enabled := true
var _volumetric_clouds := false
var _faces := true
var _faces_readout: Label3D
var _master_bus := -1
var _sfx_bus := -1
var _steps_bus := -1
var _music_controller: Node
var _master_readout: Label3D
var _sfx_readout: Label3D
var _steps_readout: Label3D
var _music_readout: Label3D
var _quality_readout: Label3D
var _cloud_readout: Label3D
var _volumetric_readout: Label3D
var _sun: DirectionalLight3D
var _cloud_dome: Node3D


func _ready() -> void:
	_master_bus = AudioServer.get_bus_index("Master")
	_sfx_bus = AudioServer.get_bus_index("SFX")
	_steps_bus = AudioServer.get_bus_index("Footsteps")
	if _master_bus < 0 or _sfx_bus < 0 or AudioServer.get_bus_index("Music") < 0:
		push_error("Sandbox settings require Master, SFX and Music audio buses.")
		return
	var scene := get_tree().current_scene
	_sun = scene.get_node_or_null("Sun") as DirectionalLight3D if scene else null
	_cloud_dome = scene.get_node_or_null("CloudDome") if scene else null
	_music_controller = scene.get_node_or_null("LobbyMusic") if scene else null
	_load_settings()
	_build_panel()
	_apply_audio()
	_apply_graphics()
	_update_readouts()


func _build_panel() -> void:
	var panel_material := StandardMaterial3D.new()
	panel_material.albedo_color = Color(0.12, 0.17, 0.22, 1.0)
	panel_material.metallic = 0.25
	panel_material.roughness = 0.55
	LevelBuilder.block(self, Vector3(3.2, 2.8, 0.14), Vector3(0, 1.55, 0), panel_material)

	var title := Label3D.new()
	title.text = "SANDBOX SETTINGS"
	title.position = Vector3(0, 2.55, 0.09)
	title.pixel_size = 0.0025
	title.font_size = 42
	title.outline_size = 10
	title.modulate = Color(0.55, 0.9, 1.0)
	add_child(title)

	_master_readout = _make_readout(Vector3(0, 2.24, 0.1))
	_music_readout = _make_readout(Vector3(0, 1.9, 0.1))
	_sfx_readout = _make_readout(Vector3(0, 1.56, 0.1))
	_steps_readout = _make_readout(Vector3(0, 1.22, 0.1))
	_quality_readout = _make_readout(Vector3(0, 0.88, 0.1))
	_cloud_readout = _make_readout(Vector3(-0.42, 0.52, 0.1))
	_volumetric_readout = _make_readout(Vector3(0.42, 0.52, 0.1))

	_add_button("MASTER -", Vector3(-1.05, 2.24, 0.11), _change_master.bind(-1))
	_add_button("MASTER +", Vector3(1.05, 2.24, 0.11), _change_master.bind(1))
	_add_button("MUSIC -", Vector3(-1.05, 1.9, 0.11), _change_music.bind(-1))
	_add_button("MUSIC +", Vector3(1.05, 1.9, 0.11), _change_music.bind(1))
	_add_button("SFX -", Vector3(-1.05, 1.56, 0.11), _change_sfx.bind(-1))
	_add_button("SFX +", Vector3(1.05, 1.56, 0.11), _change_sfx.bind(1))
	_add_button("STEPS -", Vector3(-1.05, 1.22, 0.11), _change_steps.bind(-1))
	_add_button("STEPS +", Vector3(1.05, 1.22, 0.11), _change_steps.bind(1))
	_add_button("GRAPHICS", Vector3(-1.05, 0.88, 0.11), _cycle_quality)
	_add_button("DEFAULTS", Vector3(1.05, 0.88, 0.11), _reset_defaults)
	_add_button("CLOUDS", Vector3(-1.05, 0.52, 0.11), _toggle_clouds)
	_add_button("3D CLOUDS", Vector3(1.05, 0.52, 0.11), _toggle_volumetric)
	_faces_readout = _make_readout(Vector3(-0.42, 0.22, 0.1))
	_add_button("FACES", Vector3(-1.05, 0.22, 0.11), _toggle_faces)

	var footnote := Label3D.new()
	footnote.text = "Poke a control or\nlook at it and press E."
	footnote.position = Vector3(0.75, 0.22, 0.1)
	footnote.pixel_size = 0.0018
	footnote.font_size = 28
	footnote.outline_size = 6
	add_child(footnote)


func _make_readout(where: Vector3) -> Label3D:
	var label := Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = where
	label.pixel_size = 0.0024
	label.font_size = 36
	label.outline_size = 8
	add_child(label)
	return label


func _add_button(text: String, where: Vector3, callback: Callable) -> void:
	var button := CarButton.make(self, text, where, Basis.IDENTITY, 0.36,
			Color(0.16, 0.22, 0.27), Color(0.2, 0.8, 1.0), 0.001)
	button.pressed.connect(callback)


func _change_master(amount: int) -> void:
	_master_level = clampi(_master_level + amount, 0, 10)
	_apply_audio()
	_update_readouts()
	_save_settings()


func _change_sfx(amount: int) -> void:
	_sfx_level = clampi(_sfx_level + amount, 0, 10)
	_apply_audio()
	_update_readouts()
	_save_settings()


func _change_steps(amount: int) -> void:
	_steps_level = clampi(_steps_level + amount, 0, 10)
	_apply_audio()
	_update_readouts()
	_save_settings()


func _change_music(amount: int) -> void:
	_music_level = clampi(_music_level + amount, 0, 10)
	_apply_audio()
	_update_readouts()
	_save_settings()


func _cycle_quality() -> void:
	_quality = (_quality + 1) % QUALITY_NAMES.size()
	_apply_graphics()
	_update_readouts()
	_save_settings()


func _toggle_clouds() -> void:
	_clouds_enabled = not _clouds_enabled
	if is_instance_valid(_cloud_dome):
		_cloud_dome.visible = _clouds_enabled
	_update_readouts()
	_save_settings()


func _toggle_volumetric() -> void:
	_volumetric_clouds = not _volumetric_clouds
	_apply_graphics()
	_update_readouts()
	_save_settings()


func _toggle_faces() -> void:
	_faces = not _faces
	Face.set_enabled(get_tree(), _faces)
	_update_readouts()
	_save_settings()


func _reset_defaults() -> void:
	_master_level = 10
	_sfx_level = 10
	_steps_level = 7
	_music_level = 5
	_quality = 1
	_clouds_enabled = true
	_volumetric_clouds = false
	_faces = true
	Face.set_enabled(get_tree(), true)
	_apply_audio()
	_apply_graphics()
	_update_readouts()
	_save_settings()


func _apply_audio() -> void:
	AudioServer.set_bus_volume_db(_master_bus, _volume_db(_master_level))
	AudioServer.set_bus_volume_db(_sfx_bus, _volume_db(_sfx_level))
	if _steps_bus >= 0:
		AudioServer.set_bus_volume_db(_steps_bus, _volume_db(_steps_level))
	if is_instance_valid(_music_controller):
		_music_controller.call("set_music_level", _music_level)


func _apply_graphics() -> void:
	var viewport := get_viewport()
	match _quality:
		0:
			viewport.msaa_3d = Viewport.MSAA_DISABLED
			if _sun:
				_sun.shadow_enabled = false
		1:
			viewport.msaa_3d = Viewport.MSAA_2X
			if _sun:
				_sun.shadow_enabled = true
				_sun.directional_shadow_max_distance = 25.0
		2:
			viewport.msaa_3d = Viewport.MSAA_4X
			if _sun:
				_sun.shadow_enabled = true
				_sun.directional_shadow_max_distance = 40.0
	if is_instance_valid(_cloud_dome):
		_cloud_dome.visible = _clouds_enabled
		if _cloud_dome.has_method("set_volumetric"):
			_cloud_dome.call("set_volumetric", _volumetric_clouds)


func _update_readouts() -> void:
	if _master_readout:
		_master_readout.text = "MASTER %d%%" % (_master_level * 10)
	if _sfx_readout:
		_sfx_readout.text = "SFX %d%%" % (_sfx_level * 10)
	if _steps_readout:
		_steps_readout.text = "STEPS %d%%" % (_steps_level * 10)
	if _music_readout:
		_music_readout.text = "MUSIC %d%%" % (_music_level * 10)
	if _quality_readout:
		_quality_readout.text = QUALITY_NAMES[_quality]
	if _cloud_readout:
		_cloud_readout.text = "CLOUDS ON" if _clouds_enabled else "CLOUDS OFF"
	if _volumetric_readout:
		_volumetric_readout.text = "3D ON" if _volumetric_clouds else "3D OFF"
	if _faces_readout:
		_faces_readout.text = "FACES ON" if _faces else "FACES OFF"


func _load_settings() -> void:
	var config := ConfigFile.new()
	var error := config.load(SAVE_PATH)
	if error == ERR_FILE_NOT_FOUND:
		return
	if error != OK:
		push_error("Could not load sandbox settings: %s" % error_string(error))
		return
	_master_level = clampi(int(config.get_value("audio", "master", 10)), 0, 10)
	_sfx_level = clampi(int(config.get_value("audio", "sfx", 10)), 0, 10)
	_steps_level = clampi(int(config.get_value("audio", "steps", 7)), 0, 10)
	_music_level = clampi(int(config.get_value("audio", "music", 5)), 0, 10)
	_quality = clampi(int(config.get_value("graphics", "quality", 1)), 0, QUALITY_NAMES.size() - 1)
	_clouds_enabled = bool(config.get_value("graphics", "clouds", true))
	_volumetric_clouds = bool(config.get_value("graphics", "volumetric_clouds", false))
	_faces = bool(config.get_value("graphics", "faces", true))
	Face.enabled = _faces


func _save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("audio", "master", _master_level)
	config.set_value("audio", "sfx", _sfx_level)
	config.set_value("audio", "steps", _steps_level)
	config.set_value("audio", "music", _music_level)
	config.set_value("graphics", "quality", _quality)
	config.set_value("graphics", "clouds", _clouds_enabled)
	config.set_value("graphics", "volumetric_clouds", _volumetric_clouds)
	config.set_value("graphics", "faces", _faces)
	var error := config.save(SAVE_PATH)
	if error != OK:
		push_error("Could not save sandbox settings: %s" % error_string(error))


func _volume_db(level: int) -> float:
	return -80.0 if level == 0 else linear_to_db(float(level) / 10.0)
