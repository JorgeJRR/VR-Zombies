extends Node3D
## Finds the VR headset through OpenXR and starts VR.
## Works on Meta Quest 3 (standalone build) and on PC through Quest Link / Air Link / SteamVR.
## If no headset is found (or PC mode is forced) the game runs in PC mode with keyboard and mouse.

## Refresh rate to ask the headset for. Quest 3 supports 72, 80, 90 and 120.
@export var preferred_refresh_rate := 90.0
## Always play with keyboard and mouse, even when a headset is connected.
## You can also start the game with the command line argument: -- --pc
@export var force_pc_mode := false

@onready var player: XRPlayer = $Player

var xr_interface: OpenXRInterface
var vr_running := false


func _enter_tree() -> void:
	var sfx_bus := AudioServer.get_bus_index("SFX")
	if sfx_bus < 0:
		AudioServer.add_bus()
		sfx_bus = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(sfx_bus, "SFX")
	AudioServer.set_bus_send(sfx_bus, "Master")
	var music_bus := AudioServer.get_bus_index("Music")
	if music_bus < 0:
		AudioServer.add_bus()
		music_bus = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(music_bus, "Music")
	AudioServer.set_bus_send(music_bus, "Master")
	# Footsteps (yours and the walking ragdolls') have their own volume in the settings.
	var steps_bus := AudioServer.get_bus_index("Footsteps")
	if steps_bus < 0:
		AudioServer.add_bus()
		steps_bus = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(steps_bus, "Footsteps")
	AudioServer.set_bus_send(steps_bus, "SFX")


func _ready() -> void:
	_setup_audio()
	player.died.connect(_on_player_died)
	var want_pc := force_pc_mode or OS.get_cmdline_user_args().has("--pc")
	xr_interface = XRServer.find_interface("OpenXR") as OpenXRInterface
	if not want_pc and xr_interface and xr_interface.is_initialized():
		print("VR headset found, starting VR.")
		_start_vr()
	else:
		if want_pc:
			print("PC mode forced.")
		else:
			print("No VR headset found, starting PC mode.")
		player.enable_desktop_mode()


func _start_vr() -> void:
	vr_running = true
	# The headset sets the frame rate, so the PC monitor's v-sync must not slow it down.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	get_viewport().use_xr = true

	xr_interface.session_begun.connect(_on_session_begun)
	xr_interface.session_stopping.connect(_on_session_stopping)
	xr_interface.pose_recentered.connect(_on_pose_recentered)


func _on_session_begun() -> void:
	var rates: Array = xr_interface.get_available_display_refresh_rates()
	if not rates.is_empty() and preferred_refresh_rate > 0.0:
		var best: float = rates[0]
		for rate in rates:
			if absf(rate - preferred_refresh_rate) < absf(best - preferred_refresh_rate):
				best = rate
		xr_interface.display_refresh_rate = best

	# Run physics at the headset's refresh rate so held items and hands move smoothly.
	var refresh := xr_interface.display_refresh_rate
	if refresh <= 0.0:
		refresh = 90.0
	Engine.physics_ticks_per_second = int(round(refresh))
	print("VR session started at %d Hz." % Engine.physics_ticks_per_second)


func _on_session_stopping() -> void:
	# The user quit from the headset menu.
	get_tree().quit()


func _on_pose_recentered() -> void:
	# The user held the Meta button to recenter the view.
	XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, true)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode == KEY_F5:
		get_tree().call_group("ragdoll", "reset")


func _setup_audio() -> void:
	# A limiter stops loud overlapping gunshots from distorting.
	var has_limiter := false
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, i) is AudioEffectHardLimiter:
			has_limiter = true
	if not has_limiter:
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -0.5
		AudioServer.add_bus_effect(0, limiter)
	var started := Time.get_ticks_msec()
	Sfx.warm_up()
	print("Sounds generated in %d ms." % (Time.get_ticks_msec() - started))


## Dying outside survival and zombies modes (grenades, barrels): respawn after a moment.
## Those modes handle their own deaths.
func _on_player_died() -> void:
	for group: String in ["survival", "zombies_mode"]:
		for mode in get_tree().get_nodes_in_group(group):
			if mode.get("active"):
				return
	await get_tree().create_timer(2.0).timeout
	player.full_heal()
	player.respawn()
