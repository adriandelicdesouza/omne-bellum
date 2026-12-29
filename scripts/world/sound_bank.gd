class_name SoundBank
extends Node
## Every sound in the slice, synthesized at start-up so the repo ships no audio files (D14).
## World sounds arrive through AudioAcoustics with their travel delay already served; each is stored
## at four low-pass cutoffs, and the closest to the event's own cutoff is played.

const MIX_RATE: float = 22050.0
const CUTOFFS_HZ: Array[float] = [9000.0, 2600.0, 900.0, 380.0]
const WORLD_VOICES: int = 22
const WORLD_KINDS: Array[String] = ["rifle", "mg_burst", "105mm_muzzle", "105mm_impact", "81mm_impact", "distant_artillery", "whistle"]

var _streams: Dictionary = {}
var _voices: Array[AudioStreamPlayer3D] = []
var _next_voice: int = 0
var _local: Array[AudioStreamPlayer] = []
var _loops: Dictionary = {}
var _task: int = -1
var _ready_streams: Dictionary = {}
var _mutex := Mutex.new()

func _ready() -> void:
	add_to_group("sound_bank")
	for i in range(WORLD_VOICES):
		var v := AudioStreamPlayer3D.new()
		v.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		v.panning_strength = 0.8
		v.max_db = 3.0
		add_child(v)
		_voices.append(v)
	for i in range(8):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_local.append(p)
	for loop_name in ["rain", "wind", "engine"]:
		var p := AudioStreamPlayer.new()
		p.volume_db = -80.0
		add_child(p)
		_loops[loop_name] = p
	AudioAcoustics.sound_event_arrived.connect(_on_sound_arrived)
	SectorSim.shell_incoming.connect(_on_shell_incoming)
	_task = WorkerThreadPool.add_task(_synthesize_all)

func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

func _process(delta: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_streams = _ready_streams
		for loop_name in _loops:
			_loops[loop_name].stream = _streams[loop_name][0]
			_loops[loop_name].play()
	if _streams.is_empty():
		return
	var rain := WeatherModel.rain(GameState.sim_seconds)
	var inside := GameState.is_inside_hq
	_fade("rain", rain * (0.10 if inside else 0.42), delta)
	_fade("wind", (0.04 if inside else 0.10 + 0.10 * rain), delta)
	_fade("engine", _engine_level(), delta)

func _engine_level() -> float:
	var truck := SectorSim.get_entity("logi_truck_1")
	if truck.is_empty():
		return 0.0
	var driven: bool = truck["controller"] == "PLAYER"
	if not driven and String(truck["order"]) == "PARKED":
		return 0.0
	var cam := get_viewport().get_camera_3d()
	var far := cam.global_position.distance_to(truck["pos"]) if cam != null else 100.0
	_loops["engine"].pitch_scale = lerpf(_loops["engine"].pitch_scale, 0.75 + clampf(float(truck.get("speed", 5.0)) / 11.0, 0.0, 1.0) * 0.75, 0.05)
	return (0.30 if driven else 0.24 / (1.0 + far * 0.07)) * (0.4 if GameState.is_inside_hq else 1.0)

func _fade(loop_name: String, level: float, delta: float) -> void:
	var p: AudioStreamPlayer = _loops[loop_name]
	p.volume_db = linear_to_db(maxf(0.0001, lerpf(db_to_linear(p.volume_db), level, 1.0 - exp(-2.5 * delta))))

# ------------------------------------------------------------------ playing

func _on_sound_arrived(ev: Dictionary) -> void:
	var kind := String(ev["kind"])
	if not _streams.has(kind):
		return
	_play_world(kind, ev["world_pos"], float(ev["gain"]), float(ev["lowpass_hz"]))

func _on_shell_incoming(shell: Dictionary) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or not _streams.has("whistle"):
		return
	var far := cam.global_position.distance_to(shell["impact_pos"])
	if far < 170.0:
		_play_world("whistle", shell["impact_pos"], clampf(1.0 - far / 190.0, 0.05, 0.8), 500.0 if GameState.is_inside_hq else 9000.0)

func _play_world(kind: String, at: Vector3, gain: float, cutoff: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var v := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % _voices.size()
	var off := at - cam.global_position
	v.global_position = cam.global_position + (off.normalized() * 5.0 if off.length() > 1.5 else Vector3.ZERO)
	v.stream = _streams[kind][nearest_cutoff(cutoff)]
	v.volume_db = linear_to_db(clampf(gain, 0.01, 1.0)) + (2.0 if kind.begins_with("105") else 0.0)
	v.pitch_scale = randf_range(0.94, 1.06)
	v.play()

## Sounds made by the player's own hands and feet.
func play_local(kind: String, volume_db: float = -8.0, pitch: float = 1.0) -> void:
	if not _streams.has(kind):
		return
	for p in _local:
		if not p.playing:
			p.stream = _streams[kind][0]
			p.volume_db = volume_db
			p.pitch_scale = pitch * randf_range(0.95, 1.05)
			p.play()
			return

static func nearest_cutoff(hz: float) -> int:
	var best := 0
	for i in range(CUTOFFS_HZ.size()):
		if absf(log(CUTOFFS_HZ[i] / hz)) < absf(log(CUTOFFS_HZ[best] / hz)):
			best = i
	return best

# ------------------------------------------------------------------ filtering

## Smoothing factor of a one-pole (6 dB/octave) low-pass: a = 1 - e^(-2*pi*fc/fs).
## The cutoff is held below the 11025 Hz Nyquist limit of these samples.
static func lowpass_alpha(cutoff_hz: float) -> float:
	return 1.0 - exp(-TAU * clampf(cutoff_hz, 20.0, MIX_RATE * 0.45) / MIX_RATE)

static func lowpass(samples: PackedFloat32Array, cutoff_hz: float) -> PackedFloat32Array:
	var a := lowpass_alpha(cutoff_hz)
	var out := PackedFloat32Array()
	out.resize(samples.size())
	var state := 0.0
	for i in range(samples.size()):
		state += a * (samples[i] - state)
		out[i] = state
	return out

# ------------------------------------------------------------------ synthesis

func _synthesize_all() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6
	var raw := {
		"rifle": _shot(rng, 0.9, 1.0),
		"105mm_muzzle": _boom(rng, 2.2, 62.0, 30.0, 3.4, 0.9),
		"105mm_impact": _boom(rng, 2.8, 52.0, 24.0, 2.3, 1.2),
		"81mm_impact": _boom(rng, 1.7, 78.0, 38.0, 3.8, 1.2),
		"distant_artillery": _boom(rng, 2.8, 46.0, 30.0, 1.9, 0.5),
		"whistle": _whistle(rng)
	}
	raw["mg_burst"] = _burst_of(rng, 4, 0.115)
	var out := {}
	for kind in WORLD_KINDS:
		var set: Array[AudioStreamWAV] = []
		for hz in CUTOFFS_HZ:
			var s := lowpass(raw[kind], hz)
			set.append(_wav(s, 0.92 if hz > 5000.0 else 0.85, false))
		out[kind] = set
	out["bolt"] = [_wav(_clicks(rng, [[0.0, 2300.0, 0.6], [0.09, 1500.0, 0.8], [0.30, 1700.0, 0.7], [0.40, 2600.0, 1.0]], 0.6), 0.6, false)]
	out["reload"] = [_wav(_clicks(rng, [[0.0, 1500.0, 0.7], [0.55, 900.0, 0.8], [0.75, 1200.0, 0.7], [1.5, 1700.0, 0.8], [1.7, 2500.0, 1.0]], 2.0), 0.6, false)]
	out["empty"] = [_wav(_clicks(rng, [[0.0, 3000.0, 1.0]], 0.15), 0.4, false)]
	out["breech"] = [_wav(_clicks(rng, [[0.0, 420.0, 1.0], [0.35, 300.0, 1.0], [0.9, 700.0, 1.0], [0.98, 260.0, 1.0]], 1.4), 0.8, false)]
	out["step"] = [_wav(_squelch(rng, 0.20, 700.0), 0.5, false)]
	out["dig"] = [_wav(_squelch(rng, 0.42, 1500.0), 0.6, false)]
	out["cloth"] = [_wav(_squelch(rng, 0.7, 2600.0), 0.35, false)]
	out["paper"] = [_wav(_squelch(rng, 0.35, 5200.0), 0.35, false)]
	out["radio"] = [_wav(_squelch(rng, 0.5, 3600.0), 0.3, false)]
	out["rain"] = [_wav(_noise_loop(rng, 2.5, 5200.0, 600.0), 0.5, true)]
	out["wind"] = [_wav(_noise_loop(rng, 4.0, 320.0, 60.0), 0.8, true)]
	out["engine"] = [_wav(_engine(rng), 0.6, true)]
	_mutex.lock()
	_ready_streams = out
	_mutex.unlock()

static func _wav(samples: PackedFloat32Array, peak: float, loop: bool) -> AudioStreamWAV:
	var top := 0.0001
	for s in samples:
		top = maxf(top, absf(s))
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in range(samples.size()):
		data.encode_s16(i * 2, int(clampf(samples[i] / top * peak, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(MIX_RATE)
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = samples.size()
	return w

static func _buffer(seconds: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(seconds * MIX_RATE))
	return b

static func _shot(rng: RandomNumberGenerator, seconds: float, body: float) -> PackedFloat32Array:
	var b := _buffer(seconds)
	var phase := 0.0
	var tail := 0.0
	for i in range(b.size()):
		var t := i / MIX_RATE
		var n := rng.randf_range(-1.0, 1.0)
		tail += 0.18 * (n - tail)
		phase += (70.0 + 120.0 * exp(-t * 30.0)) / MIX_RATE
		b[i] = n * exp(-t * 60.0) + sin(phase * TAU) * exp(-t * 24.0) * 0.8 * body + tail * exp(-t * 6.0) * 0.75
	return b

static func _burst_of(rng: RandomNumberGenerator, rounds: int, gap: float) -> PackedFloat32Array:
	var b := _buffer(gap * rounds + 0.8)
	for r in range(rounds):
		var one := _shot(rng, 0.7, 1.0)
		var at := int((r * gap + rng.randf_range(-0.006, 0.006)) * MIX_RATE)
		for i in range(one.size()):
			if at + i >= 0 and at + i < b.size():
				b[at + i] += one[i] * 0.8
	return b

static func _boom(rng: RandomNumberGenerator, seconds: float, hz_from: float, hz_to: float, decay: float, grit: float) -> PackedFloat32Array:
	var b := _buffer(seconds)
	var phase := 0.0
	var rumble := 0.0
	for i in range(b.size()):
		var t := i / MIX_RATE
		var n := rng.randf_range(-1.0, 1.0)
		rumble += 0.045 * (n - rumble)
		phase += lerpf(hz_to, hz_from, exp(-t * 4.0)) / MIX_RATE
		b[i] = sin(phase * TAU) * exp(-t * decay) * 0.9 + rumble * 5.0 * exp(-t * decay * 0.75) * grit + n * exp(-t * 26.0) * 0.55 * grit
	return b

static func _whistle(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := _buffer(1.8)
	var phase := 0.0
	var air := 0.0
	for i in range(b.size()):
		var t := i / MIX_RATE
		var k := t / 1.8
		phase += lerpf(1750.0, 620.0, k * k) / MIX_RATE
		air += 0.35 * (rng.randf_range(-1.0, 1.0) - air)
		b[i] = (sin(phase * TAU) * 0.45 + air * 0.8) * pow(k, 1.7) * (1.0 - smoothstep(0.96, 1.0, k))
	return b

static func _clicks(rng: RandomNumberGenerator, hits: Array, seconds: float) -> PackedFloat32Array:
	var b := _buffer(seconds)
	for h in hits:
		var at := int(float(h[0]) * MIX_RATE)
		for i in range(int(0.09 * MIX_RATE)):
			if at + i >= b.size():
				break
			var t := i / MIX_RATE
			b[at + i] += (sin(t * float(h[1]) * TAU) * 0.5 + rng.randf_range(-0.6, 0.6)) * exp(-t * 75.0) * float(h[2])
	return b

static func _squelch(rng: RandomNumberGenerator, seconds: float, hz: float) -> PackedFloat32Array:
	var b := _buffer(seconds)
	for i in range(b.size()):
		var k := float(i) / b.size()
		b[i] = rng.randf_range(-1.0, 1.0) * sin(PI * pow(k, 0.45)) * (0.6 + 0.4 * sin(k * 37.0))
	return lowpass(lowpass(b, hz), hz)

static func _noise_loop(rng: RandomNumberGenerator, seconds: float, hz: float, floor_hz: float) -> PackedFloat32Array:
	var b := _buffer(seconds)
	for i in range(b.size()):
		b[i] = rng.randf_range(-1.0, 1.0)
	var high := lowpass(b, hz)
	var low := lowpass(b, floor_hz)
	for i in range(b.size()):
		b[i] = high[i] - low[i]
	# Cross-fade the ends so the loop has no seam
	var n := int(0.3 * MIX_RATE)
	for i in range(n):
		var k := float(i) / n
		b[i] = b[i] * k + b[b.size() - n + i] * (1.0 - k)
	return b.slice(0, b.size() - n)

static func _engine(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Whole number of cycles at 45 and 22.5 Hz, so the loop closes on itself
	var b := _buffer(0.8)
	var grit := 0.0
	for i in range(b.size()):
		var t := i / MIX_RATE
		grit += 0.10 * (rng.randf_range(-1.0, 1.0) - grit)
		var beat := 0.65 + 0.35 * sin(t * 22.5 * TAU)
		b[i] = (sin(t * 45.0 * TAU) * 0.6 + sin(t * 90.0 * TAU) * 0.35 + sin(t * 135.0 * TAU) * 0.16 + grit * 0.9) * beat
	return b
