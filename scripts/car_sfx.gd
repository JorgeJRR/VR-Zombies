class_name CarSfx
extends RefCounted
## Car sounds, made in code like the rest of the game (see sfx.gd).
## Engine, tyre and wind sounds are seamless loops: the car changes their pitch and volume.

const MIX_RATE := 32000

## Engine sounds. "fire_hz" is how often a cylinder fires in the loop; the car plays the loop at
## pitch = rpm / ref_rpm, where ref_rpm = fire_hz * 120 / cylinders.
const ENGINES := {
	"inline4": {"fire_hz": 60.0, "cylinders": 4, "pattern": [1.0, 0.86, 0.95, 0.8], "tone": 2.2, "decay": 90.0, "rumble": 0.25, "rasp": 0.25},
	"v6": {"fire_hz": 60.0, "cylinders": 6, "pattern": [1.0, 0.8, 0.92, 0.85, 0.97, 0.78], "tone": 2.6, "decay": 70.0, "rumble": 0.4, "rasp": 0.3},
	"v8": {"fire_hz": 48.0, "cylinders": 8, "pattern": [1.0, 0.6, 0.9, 0.55], "tone": 1.7, "decay": 45.0, "rumble": 0.9, "rasp": 0.35},
	"v10": {"fire_hz": 100.0, "cylinders": 10, "pattern": [1.0, 0.82, 0.95, 0.78, 0.9], "tone": 2.8, "decay": 80.0, "rumble": 0.3, "rasp": 0.6},
	"diesel": {"fire_hz": 40.0, "cylinders": 4, "pattern": [1.0, 0.9, 0.97, 0.88], "tone": 3.6, "decay": 55.0, "rumble": 0.6, "rasp": 0.5},
}

static var _cache: Dictionary = {}


static func ref_rpm(profile: String) -> float:
	var engine: Dictionary = ENGINES.get(profile, ENGINES["inline4"])
	return float(engine.fire_hz) * 120.0 / float(engine.cylinders)


## One second of engine: a burst of sound every firing, with a little difference between
## cylinders (the lumpy part of an engine note).
static func engine(profile: String) -> AudioStreamWAV:
	var key := "engine_" + profile
	if _cache.has(key):
		return _cache[key]
	var e: Dictionary = ENGINES.get(profile, ENGINES["inline4"])
	var fire_hz: float = e.fire_hz
	var pattern: Array = e.pattern
	var period := int(MIX_RATE / fire_hz)
	var count := period * int(round(fire_hz))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(profile)
	# Noise for one round of the firing pattern, repeated, so the loop is seamless.
	var noise := PackedFloat32Array()
	noise.resize(period * pattern.size())
	for i in noise.size():
		noise[i] = rng.randf_range(-1.0, 1.0)
	var samples := PackedFloat32Array()
	samples.resize(count)
	for i in count:
		var firing := i / period
		var t := float(i % period) / MIX_RATE
		var amp: float = pattern[firing % pattern.size()]
		var burst := sin(TAU * fire_hz * float(e.tone) * t) * exp(-t * float(e.decay))
		burst += sin(TAU * fire_hz * float(e.tone) * 2.03 * t) * 0.35 * exp(-t * float(e.decay) * 1.6)
		burst += sin(TAU * fire_hz * float(e.tone) * 3.97 * t) * 0.16 * exp(-t * float(e.decay) * 2.1)
		var rasp: float = noise[i % noise.size()] * exp(-t * float(e.decay) * 1.3) * float(e.rasp)
		var rumble := sin(TAU * 0.5 * float(i) / period) * float(e.rumble) * 0.4
		samples[i] = (burst + rasp) * amp + rumble
	_lowpass_loop(samples, 0.35)
	_normalize(samples, 1.4)
	return _store(key, samples, true)


## Air rushing through the intake under throttle, separate from the exhaust note.
static func intake() -> AudioStreamWAV:
	if _cache.has("intake"):
		return _cache["intake"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 187
	var n := MIX_RATE
	var fade := 4000
	var raw := PackedFloat32Array()
	raw.resize(n + fade)
	var low := 0.0
	for i in raw.size():
		var t := float(i) / MIX_RATE
		var noise := rng.randf_range(-1.0, 1.0)
		low += 0.12 * (noise - low)
		var hiss := (noise - low) * 0.72
		var whistle := sin(TAU * (520.0 + 80.0 * sin(TAU * 2.0 * t)) * t) * 0.18
		raw[i] = hiss + whistle
	var looped := _loop_crossfade(raw, n, fade)
	_normalize(looped, 0.8)
	return _store("intake", looped, true)


## Tyres sliding on tarmac.
static func screech() -> AudioStreamWAV:
	if _cache.has("screech"):
		return _cache["screech"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 91
	var n := MIX_RATE
	var fade := 4000
	var raw := PackedFloat32Array()
	raw.resize(n + fade)
	var bp1 := 0.0
	var bp2 := 0.0
	for i in raw.size():
		var t := float(i) / MIX_RATE
		var x := rng.randf_range(-1.0, 1.0)
		bp1 += 0.25 * (x - bp1)
		bp2 += 0.25 * (bp1 - bp2)
		var squeal := sin(TAU * (1150.0 + sin(t * 31.0) * 60.0) * t) * (0.5 + 0.3 * sin(t * 13.0))
		raw[i] = (bp1 - bp2) * 1.2 + squeal * 0.45
	return _store("screech", _loop_crossfade(raw, n, fade), true)


## Wind and road roar, louder with speed.
static func road() -> AudioStreamWAV:
	if _cache.has("road"):
		return _cache["road"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var n := MIX_RATE
	var fade := 6000
	var raw := PackedFloat32Array()
	raw.resize(n + fade)
	var lp1 := 0.0
	var lp2 := 0.0
	for i in raw.size():
		lp1 += 0.06 * (rng.randf_range(-1.0, 1.0) - lp1)
		lp2 += 0.06 * (lp1 - lp2)
		raw[i] = lp2 * 6.0 + lp1 * 0.6
	var looped := _loop_crossfade(raw, n, fade)
	_normalize(looped, 1.0)
	return _store("road", looped, true)


## Two-tone car horn (loop while held).
static func horn(low := false) -> AudioStreamWAV:
	var key := "horn_low" if low else "horn"
	if _cache.has(key):
		return _cache[key]
	var samples := PackedFloat32Array()
	samples.resize(MIX_RATE / 2)
	var a := 310.0 if low else 420.0
	var b := 390.0 if low else 520.0
	for i in samples.size():
		var t := float(i) / MIX_RATE
		var s := 0.0
		for h in [1, 2, 3, 4, 5]:
			s += sin(TAU * a * h * t) / h + sin(TAU * b * h * t) / h
		samples[i] = tanh(s * 0.8)
	_normalize(samples, 1.0)
	return _store(key, samples, true)


## The starter motor turning the engine over, then catching.
static func starter() -> AudioStreamWAV:
	if _cache.has("starter"):
		return _cache["starter"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var samples := PackedFloat32Array()
	samples.resize(int(MIX_RATE * 1.1))
	var lp := 0.0
	for i in samples.size():
		var t := float(i) / MIX_RATE
		lp += 0.2 * (rng.randf_range(-1.0, 1.0) - lp)
		var crank := 0.0
		if t < 0.75:
			var chug := pow(0.5 + 0.5 * sin(TAU * 11.0 * t), 4.0)
			crank = (sin(TAU * 140.0 * t) * 0.3 + lp) * (0.3 + chug) * 0.8
		else:
			var u := t - 0.75
			crank = (sin(TAU * (45.0 + 30.0 * exp(-u * 8.0)) * t) + lp * 0.8) * exp(-u * 6.0) * 1.6
		samples[i] = crank
	_normalize(samples, 1.2)
	return _store("starter", samples, false)


static func door_open() -> AudioStreamWAV:
	return _one_shot("door_open", func(s: PackedFloat32Array) -> void:
		_click(s, 0.0, 1800.0, 0.8)
		_thunk(s, 0.01, 160.0, 0.4))


static func door_close() -> AudioStreamWAV:
	return _one_shot("door_close", func(s: PackedFloat32Array) -> void:
		_thunk(s, 0.0, 70.0, 1.2)
		_click(s, 0.005, 900.0, 0.5))


static func indicator_tick() -> AudioStreamWAV:
	return _one_shot("tick", func(s: PackedFloat32Array) -> void:
		_click(s, 0.0, 2600.0, 0.5))


static func indicator_tock() -> AudioStreamWAV:
	return _one_shot("tock", func(s: PackedFloat32Array) -> void:
		_click(s, 0.0, 1900.0, 0.45))


static func gear_shift() -> AudioStreamWAV:
	return _one_shot("shift", func(s: PackedFloat32Array) -> void:
		_click(s, 0.0, 1400.0, 0.5)
		_thunk(s, 0.02, 220.0, 0.4))


static func crash() -> AudioStreamWAV:
	return _one_shot("crash", func(s: PackedFloat32Array) -> void:
		_thunk(s, 0.0, 60.0, 1.5)
		_click(s, 0.0, 700.0, 1.0)
		_click(s, 0.03, 1300.0, 0.7)
		_click(s, 0.07, 2100.0, 0.5), 0.6)


static func warm_up() -> void:
	for profile: String in ENGINES:
		engine(profile)
	for maker: Callable in [intake, screech, road, horn, starter, door_open, door_close, indicator_tick, indicator_tock, gear_shift, crash]:
		maker.call()
	horn(true)


# --- Building blocks ---

static func _one_shot(key: String, build: Callable, length := 0.35) -> AudioStreamWAV:
	if _cache.has(key):
		return _cache[key]
	var samples := PackedFloat32Array()
	samples.resize(int(MIX_RATE * length))
	build.call(samples)
	_normalize(samples, 1.3)
	return _store(key, samples, false)


static func _click(samples: PackedFloat32Array, start_time: float, freq: float, volume: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(freq + start_time * 1000.0)
	var start := int(start_time * MIX_RATE)
	var previous := 0.0
	for i in range(start, mini(samples.size(), start + int(MIX_RATE * 0.1))):
		var t := float(i - start) / MIX_RATE
		var x := rng.randf_range(-1.0, 1.0)
		samples[i] += ((x - previous) * exp(-t * 700.0) + (sin(TAU * freq * t) * 0.6 + sin(TAU * freq * 2.7 * t) * 0.3) * exp(-t * 60.0)) * volume
		previous = x


static func _thunk(samples: PackedFloat32Array, start_time: float, freq: float, volume: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(freq * 3.0 + start_time * 1000.0)
	var start := int(start_time * MIX_RATE)
	var lp := 0.0
	var phase := 0.0
	for i in range(start, mini(samples.size(), start + int(MIX_RATE * 0.3))):
		var t := float(i - start) / MIX_RATE
		lp += 0.15 * (rng.randf_range(-1.0, 1.0) - lp)
		phase += TAU * freq * (1.0 + exp(-t * 50.0)) / MIX_RATE
		samples[i] += (sin(phase) * exp(-t * 22.0) + lp * 1.8 * exp(-t * 45.0)) * volume


## Low-pass filter that wraps around, so a loop has no click where it restarts.
static func _lowpass_loop(samples: PackedFloat32Array, amount: float) -> void:
	var lp := 0.0
	for i in samples.size():
		lp += amount * (samples[i] - lp)
	for i in samples.size():
		lp += amount * (samples[i] - lp)
		samples[i] = lp


## Takes `n` samples out of `raw` (n + fade long) and blends the end into the start.
static func _loop_crossfade(raw: PackedFloat32Array, n: int, fade: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = raw[i]
	for i in fade:
		var k := float(i) / fade
		out[i] = raw[i] * k + raw[n + i] * (1.0 - k)
	return out


static func _normalize(samples: PackedFloat32Array, drive: float) -> void:
	var peak := 0.0
	for i in samples.size():
		samples[i] = tanh(samples[i] * drive)
		peak = maxf(peak, absf(samples[i]))
	if peak > 0.0:
		var scale := 0.9 / peak
		for i in samples.size():
			samples[i] *= scale


static func _store(key: String, samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = samples.size()
	_cache[key] = wav
	return wav
