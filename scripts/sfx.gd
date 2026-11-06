class_name Sfx
extends RefCounted
## All sound effects are made in code, so the project needs no audio files.
## Gunshots are built from layers: a sharp crack, a noisy body, a low boom that drops in pitch,
## a long tail and echoes. Mechanical sounds are built from metal "pings" (several resonances),
## sliding friction noise and soft thunks.
## To use real recordings instead, replace what these functions return.

const MIX_RATE := 32000
const SHOT_VARIANTS := 5

static var _cache: Dictionary = {}
static var _last_shot_variant: Dictionary = {}

## Gunshot settings per gun type.
const GUNSHOTS := {
	"pistol": {"crack": 0.004, "body_decay": 28.0, "body_tone": 0.45, "boom": Vector2(170, 60), "boom_decay": 32.0,
		"tail": 0.7, "tail_decay": 5.5, "echo": 0.11, "echo_gain": 0.28, "gain": 1.0},
	"revolver": {"crack": 0.005, "body_decay": 20.0, "body_tone": 0.35, "boom": Vector2(130, 45), "boom_decay": 22.0,
		"tail": 0.9, "tail_decay": 4.2, "echo": 0.13, "echo_gain": 0.32, "gain": 1.1},
	"rifle": {"crack": 0.0025, "body_decay": 34.0, "body_tone": 0.65, "boom": Vector2(210, 70), "boom_decay": 38.0,
		"tail": 1.1, "tail_decay": 3.4, "echo": 0.17, "echo_gain": 0.36, "gain": 1.0},
	"shotgun": {"crack": 0.006, "body_decay": 13.0, "body_tone": 0.25, "boom": Vector2(95, 35), "boom_decay": 13.0,
		"tail": 1.3, "tail_decay": 3.0, "echo": 0.15, "echo_gain": 0.38, "gain": 1.15},
	"sawed_off": {"crack": 0.007, "body_decay": 11.0, "body_tone": 0.22, "boom": Vector2(85, 30), "boom_decay": 10.0,
		"tail": 1.4, "tail_decay": 2.8, "echo": 0.14, "echo_gain": 0.4, "gain": 1.25},
	"smg": {"crack": 0.003, "body_decay": 34.0, "body_tone": 0.55, "boom": Vector2(190, 70), "boom_decay": 40.0,
		"tail": 0.55, "tail_decay": 6.5, "echo": 0.1, "echo_gain": 0.22, "gain": 0.9},
	"sniper": {"crack": 0.002, "body_decay": 26.0, "body_tone": 0.7, "boom": Vector2(150, 40), "boom_decay": 16.0,
		"tail": 1.9, "tail_decay": 2.0, "echo": 0.32, "echo_gain": 0.42, "gain": 1.3},
	# Black powder: a soft crack and a big rolling boom.
	"musket": {"crack": 0.009, "body_decay": 9.0, "body_tone": 0.18, "boom": Vector2(80, 28), "boom_decay": 7.0,
		"tail": 2.2, "tail_decay": 1.9, "echo": 0.22, "echo_gain": 0.45, "gain": 1.3},
}


# --- Playing sounds ---

## Plays a one-shot sound at a node's position. `vary` randomises the pitch a little (0.1 = ±10%).
static func play_at(context: Node3D, stream: AudioStream, volume_db := 0.0, vary := 0.025, bus := "SFX") -> void:
	if context == null or not context.is_inside_tree():
		return
	play_at_position(context, context.global_position, stream, volume_db, vary, bus)


## `bus`: "SFX" for most sounds, "Footsteps" for steps (it has its own volume in the settings).
static func play_at_position(context: Node, position: Vector3, stream: AudioStream, volume_db := 0.0, vary := 0.0, bus := "SFX") -> void:
	if context == null or not context.is_inside_tree():
		return
	var tree := context.get_tree()
	var parent: Node = tree.current_scene if tree.current_scene else tree.root
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.bus = bus if AudioServer.get_bus_index(bus) >= 0 else "SFX"
	player.add_to_group("sfx_player")
	player.volume_db = volume_db + randf_range(-0.45, 0.45)
	player.pitch_scale = randf_range(1.0 - vary, 1.0 + vary) if vary > 0.0 else 1.0
	parent.add_child(player)
	player.global_position = position
	player.finished.connect(player.queue_free)
	player.play()


# --- Guns ---

static func gunshot(profile := "pistol") -> AudioStreamWAV:
	var key := "shot_bank_" + profile
	if not _cache.has(key):
		var variants: Array[AudioStreamWAV] = []
		for variant in SHOT_VARIANTS:
			variants.append(_build_gunshot(profile, variant))
		_cache[key] = variants
	var bank: Array = _cache[key]
	var choice := randi_range(0, bank.size() - 1)
	if bank.size() > 1 and choice == int(_last_shot_variant.get(profile, -1)):
		choice = (choice + randi_range(1, bank.size() - 1)) % bank.size()
	_last_shot_variant[profile] = choice
	return bank[choice] as AudioStreamWAV


static func _build_gunshot(profile: String, variant: int) -> AudioStreamWAV:
	var p: Dictionary = GUNSHOTS.get(profile, GUNSHOTS["pistol"])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(profile) + variant * 104729
	var key := "shot_%s_%d" % [profile, variant]
	var crack_gain := rng.randf_range(0.9, 1.12)
	var body_gain := rng.randf_range(0.88, 1.13)
	var boom_pitch := rng.randf_range(0.94, 1.06)
	var tail_gain := rng.randf_range(0.82, 1.18)
	var body_cutoff := clampf(float(p.body_tone) * rng.randf_range(0.94, 1.06), 0.05, 0.95)
	var length: float = p.tail + 0.12
	var samples := PackedFloat32Array()
	samples.resize(int(MIX_RATE * length))
	var body_lp := 0.0
	var tail_lp := 0.0
	var tail_lp2 := 0.0
	var previous := 0.0
	var phase := 0.0
	var boom: Vector2 = p.boom * boom_pitch
	for i in samples.size():
		var t := float(i) / MIX_RATE
		var noise := rng.randf_range(-1.0, 1.0)
		# Crack: bright high-passed noise for the first few milliseconds.
		var crack := (noise - previous) * 0.8 * exp(-t / float(p.crack)) * crack_gain if t < float(p.crack) * 8.0 else 0.0
		previous = noise
		# Body: filtered noise burst.
		body_lp += body_cutoff * (noise - body_lp)
		var body := body_lp * 2.2 * exp(-t * float(p.body_decay)) * body_gain
		# Boom: low sine that drops in pitch.
		var freq: float = boom.y + (boom.x - boom.y) * exp(-t * 25.0)
		phase += TAU * freq / MIX_RATE
		var low := sin(phase) * exp(-t * float(p.boom_decay)) * minf(t * 2000.0, 1.0)
		# Tail: dark rumbling noise that fades slowly.
		tail_lp += 0.045 * (noise - tail_lp)
		tail_lp2 += 0.075 * (tail_lp - tail_lp2)
		var tail := tail_lp2 * 4.0 * exp(-t * float(p.tail_decay)) * minf(t * 60.0, 1.0) * tail_gain
		samples[i] = crack + body * 0.9 + low * 1.1 + tail * 0.8
	var early_reflection := float(p.echo) * rng.randf_range(0.9, 1.1)
	_add_echo(samples, early_reflection, float(p.echo_gain) * rng.randf_range(0.88, 1.12))
	_add_echo(samples, early_reflection * rng.randf_range(2.5, 2.9), float(p.echo_gain) * 0.45)
	_soft_clip(samples, 1.6 * float(p.gain))
	return _store(key, samples)


static func dry_click() -> AudioStreamWAV:
	return _mech("dry", 0.08, [["click", 0.0, 3200.0, 0.5], ["click", 0.012, 1900.0, 0.25]])


static func rack() -> AudioStreamWAV:
	return _mech("rack", 0.34, [["slide", 0.0, 0.07, 0.35], ["click", 0.06, 1700.0, 0.55],
		["slide", 0.16, 0.05, 0.3], ["click", 0.2, 2500.0, 0.8], ["thunk", 0.2, 180.0, 0.35]])


static func slide_back() -> AudioStreamWAV:
	return _mech("slide_back", 0.14, [["slide", 0.0, 0.07, 0.35], ["click", 0.06, 1700.0, 0.55]])


static func slide_forward() -> AudioStreamWAV:
	return _mech("slide_forward", 0.16, [["slide", 0.0, 0.035, 0.3], ["click", 0.035, 2500.0, 0.85], ["thunk", 0.035, 180.0, 0.4]])


static func mag_out() -> AudioStreamWAV:
	return _mech("mag_out", 0.2, [["click", 0.0, 1500.0, 0.45], ["slide", 0.01, 0.06, 0.25], ["thunk", 0.06, 140.0, 0.2]])


static func mag_in() -> AudioStreamWAV:
	return _mech("mag_in", 0.18, [["slide", 0.0, 0.03, 0.25], ["click", 0.03, 2100.0, 0.8], ["thunk", 0.03, 160.0, 0.5]])


static func insert_round() -> AudioStreamWAV:
	return _mech("insert", 0.1, [["slide", 0.0, 0.025, 0.15], ["click", 0.022, 4200.0, 0.35]])


static func shell_insert() -> AudioStreamWAV:
	return _mech("shell_insert", 0.16, [["slide", 0.0, 0.05, 0.25], ["thunk", 0.045, 260.0, 0.5], ["click", 0.05, 1500.0, 0.35]])


static func pump_back() -> AudioStreamWAV:
	return _mech("pump_back", 0.16, [["slide", 0.0, 0.08, 0.45], ["click", 0.075, 1200.0, 0.7], ["thunk", 0.075, 150.0, 0.4]])


static func pump_forward() -> AudioStreamWAV:
	return _mech("pump_forward", 0.16, [["slide", 0.0, 0.065, 0.4], ["click", 0.06, 1600.0, 0.85], ["thunk", 0.06, 170.0, 0.5]])


static func break_open() -> AudioStreamWAV:
	return _mech("break_open", 0.22, [["click", 0.0, 1400.0, 0.6], ["thunk", 0.03, 140.0, 0.4], ["slide", 0.02, 0.06, 0.2]])


static func break_close() -> AudioStreamWAV:
	return _mech("break_close", 0.2, [["thunk", 0.0, 120.0, 0.8], ["click", 0.0, 1100.0, 0.9], ["click", 0.015, 2300.0, 0.4]])


static func cylinder_open() -> AudioStreamWAV:
	return _mech("cylinder_open", 0.18, [["click", 0.0, 1800.0, 0.5], ["slide", 0.01, 0.05, 0.2], ["click", 0.06, 1000.0, 0.35]])


static func cylinder_close() -> AudioStreamWAV:
	return _mech("cylinder_close", 0.16, [["click", 0.0, 1300.0, 0.85], ["thunk", 0.0, 170.0, 0.4]])


static func cylinder_tick() -> AudioStreamWAV:
	return _mech("tick", 0.05, [["click", 0.0, 3600.0, 0.3]])


static func pin_pull() -> AudioStreamWAV:
	return _mech("pin", 0.2, [["click", 0.0, 3400.0, 0.4], ["slide", 0.01, 0.05, 0.25], ["click", 0.08, 2600.0, 0.3]])


## Two soft low thumps (lub-dub).
static func heartbeat() -> AudioStreamWAV:
	if _cache.has("heartbeat"):
		return _cache["heartbeat"]
	var samples := _empty(0.45)
	_add_thunk(samples, 0.0, 55.0, 1.0)
	_add_thunk(samples, 0.16, 48.0, 0.7)
	return _store("heartbeat", samples)


static func hammer_cock() -> AudioStreamWAV:
	return _mech("cock", 0.16, [["click", 0.0, 2000.0, 0.55], ["click", 0.07, 2900.0, 0.75]])


## Looping electric hum (the puller's beam, the jetpack's thrust uses jet_roar).
static func pull_hum() -> AudioStreamWAV:
	if _cache.has("pull_hum"):
		return _cache["pull_hum"]
	var samples := _empty(1.0)
	for i in samples.size():
		var t := float(i) / MIX_RATE
		samples[i] = sin(TAU * 110.0 * t) * 0.4 + sin(TAU * 220.0 * t) * 0.25 + sin(TAU * 333.0 * t) * 0.12 * (0.6 + 0.4 * sin(TAU * 4.0 * t))
	var wav := _store("pull_hum", samples)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = samples.size()
	return wav


## Looping rocket roar for the jetpack.
static func jet_roar() -> AudioStreamWAV:
	if _cache.has("jet_roar"):
		return _cache["jet_roar"]
	var samples := _empty(1.5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var lp := 0.0
	var lp2 := 0.0
	for i in samples.size():
		var noise := rng.randf_range(-1.0, 1.0)
		lp += 0.18 * (noise - lp)
		lp2 += 0.04 * (noise - lp2)
		samples[i] = lp * 0.9 + lp2 * 2.2
	# Cross-fade the ends so the loop has no click.
	var fade := int(MIX_RATE * 0.1)
	for i in fade:
		var k := float(i) / fade
		samples[i] = samples[i] * k + samples[samples.size() - fade + i] * (1.0 - k)
	samples.resize(samples.size() - fade)
	_soft_clip(samples, 1.0)
	var wav := _store("jet_roar", samples)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = samples.size()
	return wav


## Bolt handle turning up out of its locking notch.
static func bolt_lift() -> AudioStreamWAV:
	return _mech("bolt_lift", 0.09, [["click", 0.0, 1500.0, 0.45], ["slide", 0.005, 0.04, 0.18]])


## Bolt handle turning down into its notch (locked, ready to fire).
static func bolt_lock() -> AudioStreamWAV:
	return _mech("bolt_lock", 0.12, [["click", 0.0, 1150.0, 0.8], ["thunk", 0.0, 200.0, 0.35]])


## A ramrod pushing a ball down the barrel.
static func ramrod() -> AudioStreamWAV:
	return _mech("ramrod", 0.32, [["slide", 0.0, 0.2, 0.35], ["thunk", 0.19, 110.0, 0.7], ["click", 0.2, 900.0, 0.25]])


## Priming powder flashing in the pan of a flintlock.
static func pan_flash() -> AudioStreamWAV:
	if _cache.has("pan_flash"):
		return _cache["pan_flash"]
	var samples := _empty(0.35)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var lp := 0.0
	for i in samples.size():
		var t := float(i) / MIX_RATE
		var noise := rng.randf_range(-1.0, 1.0)
		lp += 0.45 * (noise - lp)
		samples[i] = (noise - lp * 0.6) * exp(-t * 11.0) * (1.0 - exp(-t * 400.0))
	_add_click(samples, 0.0, 2600.0, 0.6)
	_soft_clip(samples, 1.4)
	return _store("pan_flash", samples)


# --- Items and world ---

static func casing_clink() -> AudioStreamWAV:
	if _cache.has("clink"):
		return _cache["clink"]
	var samples := _empty(0.35)
	_add_ping(samples, 0.0, 3900.0, 0.5, 18.0)
	_add_ping(samples, 0.045, 4300.0, 0.25, 22.0)
	return _store("clink", samples)


static func shell_drop() -> AudioStreamWAV:
	return _mech("shell_drop", 0.12, [["thunk", 0.0, 230.0, 0.5], ["click", 0.0, 900.0, 0.2]])


static func holster() -> AudioStreamWAV:
	return _mech("holster", 0.18, [["slide", 0.0, 0.1, 0.35], ["thunk", 0.08, 120.0, 0.35]])


static func box_lid() -> AudioStreamWAV:
	return _mech("lid", 0.12, [["slide", 0.0, 0.03, 0.2], ["thunk", 0.02, 220.0, 0.35]])


static func button_click() -> AudioStreamWAV:
	if _cache.has("button"):
		return _cache["button"]
	var samples := _empty(0.25)
	_add_click(samples, 0.0, 900.0, 0.6)
	_add_thunk(samples, 0.0, 200.0, 0.4)
	for i in samples.size():
		var t := float(i) / MIX_RATE
		if t > 0.03:
			samples[i] += sin(TAU * 880.0 * t) * exp(-(t - 0.03) * 14.0) * 0.25
	return _store("button", samples)


static func footstep() -> AudioStreamWAV:
	if _cache.has("step"):
		return _cache["step"]
	var samples := _empty(0.16)
	_add_thunk(samples, 0.0, 90.0, 0.6)
	_add_slide(samples, 0.0, 0.05, 0.25)
	return _store("step", samples)


static func land() -> AudioStreamWAV:
	if _cache.has("land"):
		return _cache["land"]
	var samples := _empty(0.3)
	_add_thunk(samples, 0.0, 70.0, 1.0)
	_add_slide(samples, 0.0, 0.08, 0.35)
	return _store("land", samples)


static func impact_hard() -> AudioStreamWAV:
	if _cache.has("impact_hard"):
		return _cache["impact_hard"]
	var samples := _empty(0.18)
	_add_click(samples, 0.0, 2400.0, 0.6)
	_add_slide(samples, 0.0, 0.03, 0.45)
	_add_thunk(samples, 0.0, 200.0, 0.3)
	return _store("impact_hard", samples)


static func impact_flesh() -> AudioStreamWAV:
	if _cache.has("impact_flesh"):
		return _cache["impact_flesh"]
	var samples := _empty(0.16)
	_add_thunk(samples, 0.0, 110.0, 0.9)
	_add_slide(samples, 0.0, 0.02, 0.5)
	return _store("impact_flesh", samples)


static func thud() -> AudioStreamWAV:
	if _cache.has("thud"):
		return _cache["thud"]
	var samples := _empty(0.3)
	_add_thunk(samples, 0.0, 95.0, 1.0)
	_add_slide(samples, 0.0, 0.03, 0.5)
	_add_ping(samples, 0.0, 700.0, 0.15, 30.0)
	_soft_clip(samples, 1.2)
	return _store("thud", samples)


static func ding() -> AudioStreamWAV:
	if _cache.has("ding"):
		return _cache["ding"]
	var samples := _empty(1.2)
	_add_ping(samples, 0.0, 1150.0, 0.7, 3.5)
	_add_click(samples, 0.0, 3000.0, 0.3)
	_soft_clip(samples, 1.0)
	return _store("ding", samples)


static func steel_ping() -> AudioStreamWAV:
	if _cache.has("steel_ping"):
		return _cache["steel_ping"]
	var samples := _empty(1.35)
	_add_click(samples, 0.0, 2450.0, 0.24)
	_add_ping(samples, 0.0, 720.0, 0.72, 2.0)
	_add_ping(samples, 0.008, 1180.0, 0.38, 3.2)
	_add_ping(samples, 0.017, 1940.0, 0.2, 5.0)
	_add_echo(samples, 0.12, 0.16)
	_soft_clip(samples, 1.0)
	return _store("steel_ping", samples)


static func explosion() -> AudioStreamWAV:
	if _cache.has("explosion"):
		return _cache["explosion"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var samples := _empty(2.2)
	var lp1 := 0.0
	var lp2 := 0.0
	var phase := 0.0
	for i in samples.size():
		var t := float(i) / MIX_RATE
		var noise := rng.randf_range(-1.0, 1.0)
		lp1 += 0.05 * (noise - lp1)
		lp2 += 0.05 * (lp1 - lp2)
		var rumble := lp2 * 7.0 * exp(-t * 2.2)
		phase += TAU * (30.0 + 50.0 * exp(-t * 6.0)) / MIX_RATE
		var boom := sin(phase) * exp(-t * 3.5)
		var crack := noise * exp(-t * 35.0) * 0.8
		samples[i] = rumble + boom * 1.2 + crack
	_add_echo(samples, 0.21, 0.35)
	_add_echo(samples, 0.47, 0.2)
	_soft_clip(samples, 1.8)
	return _store("explosion", samples)


# --- Building blocks ---

## A sound made of building blocks. Each event: [type, start time, value, volume]
## where type is "click" (value = pitch), "thunk" (value = pitch) or "slide" (value = length).
static func _mech(key: String, length: float, events: Array) -> AudioStreamWAV:
	if _cache.has(key):
		return _cache[key]
	var samples := _empty(length)
	for event: Array in events:
		match String(event[0]):
			"click":
				_add_click(samples, event[1], event[2], event[3])
			"thunk":
				_add_thunk(samples, event[1], event[2], event[3])
			"slide":
				_add_slide(samples, event[1], event[2], event[3])
	_soft_clip(samples, 1.2)
	return _store(key, samples)


static func _empty(length: float) -> PackedFloat32Array:
	var samples := PackedFloat32Array()
	samples.resize(int(MIX_RATE * length))
	return samples


## Metal click: a short noise snap plus a few inharmonic metal resonances.
static func _add_click(samples: PackedFloat32Array, start_time: float, freq: float, volume: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(freq * 7.0 + start_time * 1000.0)
	var start := int(start_time * MIX_RATE)
	var previous := 0.0
	for i in range(start, mini(samples.size(), start + int(MIX_RATE * 0.12))):
		var t := float(i - start) / MIX_RATE
		var noise := rng.randf_range(-1.0, 1.0)
		var snap := (noise - previous) * exp(-t * 900.0) * 0.9
		previous = noise
		var ring := (sin(TAU * freq * t) * 0.5
			+ sin(TAU * freq * 2.76 * t) * 0.3
			+ sin(TAU * freq * 5.4 * t) * 0.2) * exp(-t * 70.0)
		samples[i] += (snap + ring * 0.6) * volume


## Soft low knock (plastic, wood, a body hitting the floor).
static func _add_thunk(samples: PackedFloat32Array, start_time: float, freq: float, volume: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(freq * 13.0 + start_time * 1000.0)
	var start := int(start_time * MIX_RATE)
	var lp := 0.0
	var phase := 0.0
	for i in range(start, mini(samples.size(), start + int(MIX_RATE * 0.25))):
		var t := float(i - start) / MIX_RATE
		lp += 0.2 * (rng.randf_range(-1.0, 1.0) - lp)
		phase += TAU * freq * (1.0 + exp(-t * 60.0)) / MIX_RATE
		samples[i] += (sin(phase) * exp(-t * 28.0) + lp * 1.5 * exp(-t * 60.0)) * volume


## Sliding friction (metal on metal, a pump or slide moving).
static func _add_slide(samples: PackedFloat32Array, start_time: float, length: float, volume: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(length * 10000.0 + start_time * 1000.0)
	var start := int(start_time * MIX_RATE)
	var lp := 0.0
	var count := int(length * MIX_RATE)
	for i in range(start, mini(samples.size(), start + count)):
		var x := float(i - start) / count
		var noise := rng.randf_range(-1.0, 1.0)
		lp += 0.35 * (noise - lp)
		var envelope := sin(PI * x) * (0.7 + 0.3 * sin(x * 90.0))
		samples[i] += (noise - lp) * envelope * volume


## Ringing metal (brass casings, steel targets).
static func _add_ping(samples: PackedFloat32Array, start_time: float, freq: float, volume: float, decay: float) -> void:
	var start := int(start_time * MIX_RATE)
	for i in range(start, samples.size()):
		var t := float(i - start) / MIX_RATE
		samples[i] += (sin(TAU * freq * t) * 0.5
			+ sin(TAU * freq * 2.32 * t) * 0.3 * exp(-t * decay * 0.5)
			+ sin(TAU * freq * 4.25 * t) * 0.2 * exp(-t * decay)) * exp(-t * decay) * volume


## Adds a darker, delayed copy (a wall or ground reflection).
static func _add_echo(samples: PackedFloat32Array, delay: float, gain: float) -> void:
	var offset := int(delay * MIX_RATE)
	var lp := 0.0
	var source := samples.duplicate()
	for i in range(offset, samples.size()):
		lp += 0.25 * (source[i - offset] - lp)
		samples[i] += lp * gain


## Smoothly limits loud peaks and normalises the volume.
static func _soft_clip(samples: PackedFloat32Array, drive: float) -> void:
	var peak := 0.0
	for i in samples.size():
		samples[i] = tanh(samples[i] * drive)
		peak = maxf(peak, absf(samples[i]))
	if peak > 0.0:
		var scale := 0.95 / peak
		for i in samples.size():
			samples[i] *= scale


static func _store(key: String, samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	_cache[key] = wav
	return wav


## Builds every sound up front so nothing stutters the first time it plays.
static func warm_up() -> void:
	for profile: String in GUNSHOTS:
		gunshot(profile)
	for maker: Callable in [dry_click, rack, slide_back, slide_forward, mag_out, mag_in, insert_round,
			shell_insert, pump_back, pump_forward, break_open, break_close, cylinder_open, cylinder_close,
			cylinder_tick, hammer_cock, bolt_lift, bolt_lock, ramrod, pan_flash, casing_clink, shell_drop,
			holster, box_lid, button_click, footstep, land, impact_hard, impact_flesh, thud, ding,
			explosion, pin_pull, heartbeat, steel_ping]:
		maker.call()
