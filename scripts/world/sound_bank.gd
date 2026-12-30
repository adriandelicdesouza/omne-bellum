class_name SoundBank
extends Node
## Every sound in the slice, synthesized at start-up so the repo ships no audio files (D14).
## World sounds arrive through AudioAcoustics with their travel delay already served; each is stored
## at several low-pass cutoffs, and the closest to the event's own cutoff is played.
## Gunshots are built from noise and pressure pulses only: any steady tone in them is heard as a plink.

const MIX_RATE: float = 44100.0
const CUTOFFS_HZ: Array[float] = [9000.0, 2600.0, 900.0, 380.0]
## Small arms, from your own muzzle out to a far field, then heard from inside the dugout. The further
## off a shot is, the less of the blast and the more of its echo is left. assumption: the mix levels
const SHOT_CUTOFFS_HZ: Array[float] = [16000.0, 10500.0, 5500.0, 2200.0, 650.0]
const SHOT_BLAST_MIX: Array[float] = [1.0, 1.0, 1.0, 0.7, 1.0]
const SHOT_ECHO_MIX: Array[float] = [0.24, 0.32, 0.48, 0.85, 0.50]
const SHOT_PEAK: Array[float] = [0.97, 0.92, 0.85, 0.8, 0.85]
const SHOT_KINDS: Array[String] = ["rifle", "mg_burst", "crack", "crack_burst"]
const BURST_GAP_SEC: float = 0.115 # assumption: about 520 rounds a minute
const WORLD_VOICES: int = 32

const RAIN_LEVEL: float = 0.06 # assumption: just enough to tell that it rains

## kind -> takes -> one stream per cutoff. Several takes keep repeated shots from sounding copied.
var _streams: Dictionary = {}
var _voices: Array[AudioStreamPlayer3D] = []
var _next_voice: int = 0
var _local: Array[AudioStreamPlayer] = []
var _loops: Dictionary = {}
var _task: int = -1
var _held: bool = false
var _ready_streams: Dictionary = {}
var _mutex := Mutex.new()

func _ready() -> void:
	add_to_group("sound_bank")
	# Many shots at once would otherwise clip into a harsh crackle
	if AudioServer.get_bus_effect_count(0) == 0:
		AudioServer.add_bus_effect(0, AudioEffectHardLimiter.new())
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
	for loop_name in ["rain", "engine", "buzz", "rotor"]:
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
			_loops[loop_name].stream = _streams[loop_name][0][0]
			_loops[loop_name].play()
	if _streams.is_empty():
		return
	hold_still(GameState.time_speed <= 0.0 or SectorSim.stands_still())
	var rain := WeatherModel.rain(GameState.sim_seconds)
	var inside := GameState.is_inside_hq
	_fade("rain", rain * (0.0 if inside else RAIN_LEVEL), delta) # dry air is silent: a steady wash only hides the battle
	_fade("engine", _engine_level(), delta)
	_fade("buzz", _flight_level(["recon", "strike"], 0.42, 0.045), delta)
	_fade("rotor", _flight_level(["lift"], 0.75, 0.012), delta)

## While the clock stands still so does the battlefield: what is already sounding stops where it is and
## goes on with the clock (D4). Rain and the player's own hands belong to the room and carry on.
func hold_still(held: bool) -> void:
	if held:
		for v in _voices: # every frame, because a voice only begins to sound the frame after play()
			if v.playing and not v.stream_paused:
				v.stream_paused = true
	if held == _held:
		return
	_held = held
	if not held:
		for v in _voices:
			v.stream_paused = false
	for loop_name in ["engine", "buzz", "rotor"]:
		_loops[loop_name].stream_paused = held

static func _loudness(truck: Dictionary, cam: Camera3D) -> float:
	var running: bool = truck["controller"] == "PLAYER" or String(truck["order"]) != "PARKED"
	return (1.0 if running else 0.0) / (1.0 + cam.global_position.distance_to(truck["pos"]))

func _engine_level() -> float:
	var cam := get_viewport().get_camera_3d()
	var truck: Dictionary = {}
	for ent in SectorSim.entities.values(): # the nearest engine that is running, or any lorry
		if ent["kind"] == "truck" and cam != null and (truck.is_empty() or _loudness(ent, cam) > _loudness(truck, cam)):
			truck = ent
	if truck.is_empty() or cam == null:
		return 0.0
	var tracks := 0.0
	for side in ArmorSim.SIDES:
		var v := SectorSim.armor.vehicle_of(side)
		if not v.is_empty():
			tracks = maxf(tracks, (0.40 if v["moving"] else 0.16) / (1.0 + cam.global_position.distance_to(v["pos"]) * 0.05) * (0.3 if GameState.is_inside_hq else 1.0))
	var driven: bool = truck["controller"] == "PLAYER"
	if not driven and String(truck["order"]) == "PARKED":
		return tracks
	var far := cam.global_position.distance_to(truck["pos"])
	_loops["engine"].pitch_scale = lerpf(_loops["engine"].pitch_scale, 0.75 + clampf(float(truck.get("speed", 5.0)) / 11.0, 0.0, 1.0) * 0.75, 0.05)
	return maxf(tracks, (0.30 if driven else 0.24 / (1.0 + far * 0.07)) * (0.4 if GameState.is_inside_hq else 1.0))

## Aircraft are heard long before they are seen; walls and earth take most of it away.
func _flight_level(kinds: Array, loud: float, fall_off: float) -> float:
	var cam := get_viewport().get_camera_3d()
	if cam == null or SectorSim.air.flights.is_empty():
		return 0.0
	var far := MachinesView.nearest_flight(cam.global_position, kinds)
	if far > 1200.0:
		return 0.0
	return loud / (1.0 + far * fall_off) * (0.15 if GameState.is_inside_hq else 1.0)

func _fade(loop_name: String, level: float, delta: float) -> void:
	var p: AudioStreamPlayer = _loops[loop_name]
	p.volume_db = linear_to_db(maxf(0.0001, lerpf(db_to_linear(p.volume_db), level, 1.0 - exp(-2.5 * delta))))

# ------------------------------------------------------------------ playing

func _on_sound_arrived(ev: Dictionary) -> void:
	var kind := String(ev["kind"])
	if not _streams.has(kind):
		return
	var gain := float(ev["gain"])
	if kind == "rifle" or kind == "mg_burst":
		gain *= shot_distance_gain(float(ev["distance_m"]))
	_play_world(kind, ev["world_pos"], gain, float(ev["lowpass_hz"]))

func _on_shell_incoming(shell: Dictionary) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or shell["kind"] == "grenade" or not _streams.has("whistle"):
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
	var is_shot := SHOT_KINDS.has(kind)
	var take: Array = _streams[kind].pick_random()
	v.stream = take[mini(take.size() - 1, nearest_cutoff(cutoff, SHOT_CUTOFFS_HZ if is_shot else CUTOFFS_HZ))] # hand noises have only one
	v.volume_db = linear_to_db(clampf(gain, 0.01, 1.0)) + (3.0 if is_shot else (2.0 if kind.begins_with("105") else 0.0))
	v.pitch_scale = randf_range(0.97, 1.03) if is_shot else randf_range(0.94, 1.06)
	v.play()

## Sounds made by the player's own hands and feet.
func play_local(kind: String, volume_db: float = -8.0, pitch: float = 1.0) -> void:
	if not _streams.has(kind):
		return
	for p in _local:
		if not p.playing:
			p.stream = _streams[kind].pick_random()[0]
			p.volume_db = volume_db
			p.pitch_scale = pitch * randf_range(0.95, 1.05)
			p.play()
			return

static func nearest_cutoff(hz: float, stored: Array[float] = CUTOFFS_HZ) -> int:
	var best := 0
	for i in range(stored.size()):
		if absf(log(stored[i] / hz)) < absf(log(stored[best] / hz)):
			best = i
	return best

## Extra fall-off for small arms, so a rifle across the valley is not nearly as loud as your own.
## 3 dB per doubling past 60 m. assumption: half the real 6 dB, or far fights would be inaudible.
static func shot_distance_gain(distance_m: float) -> float:
	return 1.0 / sqrt(1.0 + distance_m / 60.0)

# ------------------------------------------------------------------ filtering

## Smoothing factor of a one-pole (6 dB/octave) low-pass: a = 1 - e^(-2*pi*fc/fs).
## The cutoff is held below the 22050 Hz Nyquist limit of these samples.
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
	var out := {}
	var rifle: Array = []
	for i in range(4):
		rifle.append(_shot(rng, 2.0))
	out["rifle"] = rifle.map(_shot_streams)
	out["mg_burst"] = [_shot_streams(_burst_of(rng, rifle, 4)), _shot_streams(_burst_of(rng, rifle, 4)), _shot_streams(_burst_of(rng, rifle, 3))]
	var cracks: Array = []
	for i in range(3):
		cracks.append(_crack(rng))
	out["crack"] = cracks.map(_shot_streams)
	out["crack_burst"] = [_shot_streams(_burst_of(rng, cracks, 4)), _shot_streams(_burst_of(rng, cracks, 3))]
	var booms := {
		"105mm_muzzle": _boom(rng, 3.2, 900.0, 90.0, 2.2, 1.0),
		"105mm_impact": _boom(rng, 3.4, 700.0, 70.0, 1.9, 1.3),
		"81mm_impact": _boom(rng, 2.2, 1100.0, 110.0, 3.0, 1.3),
		"grenade_impact": _boom(rng, 1.6, 1500.0, 160.0, 4.5, 1.5),
		"launcher": _boom(rng, 0.7, 1300.0, 240.0, 9.0, 0.8),
		"distant_artillery": _boom(rng, 3.4, 160.0, 60.0, 1.5, 0.15),
		"distant_battle": _rattle(rng),
		"whistle": _whistle(rng)
	}
	for kind in booms:
		var set: Array[AudioStreamWAV] = []
		for hz in CUTOFFS_HZ:
			set.append(_wav(lowpass(booms[kind], hz), 0.92 if hz > 5000.0 else 0.85, false))
		out[kind] = [set]
	# Working parts. Hits: [seconds, brightness Hz, weight, loudness]; slides: [from, to, loudness]
	out["bolt"] = []
	for i in range(3):
		var d := rng.randf_range(-0.02, 0.02)
		out["bolt"].append([_wav(_action(rng, 1.15, [[0.34 + d, 2600.0, 0.5, 0.5], [0.55 + d, 1900.0, 0.9, 1.0], [0.80 - d, 2300.0, 0.7, 0.8], [0.93 - d, 3000.0, 0.6, 0.7]], [[0.40 + d, 0.54 + d, 0.22], [0.66 - d, 0.79 - d, 0.20]]), 0.7, false)])
	out["reload"] = [[_wav(_action(rng, 3.1, [[0.20, 2600.0, 0.5, 0.5], [0.42, 1900.0, 0.9, 0.9], [1.05, 2400.0, 0.4, 0.5], [1.62, 1700.0, 0.8, 0.7], [1.98, 3200.0, 0.3, 0.3], [2.55, 2200.0, 0.8, 0.9], [2.74, 3000.0, 0.6, 0.8]], [[0.27, 0.41, 0.2], [1.15, 1.60, 0.35], [2.38, 2.54, 0.22]]), 0.7, false)]]
	out["empty"] = [[_wav(_action(rng, 0.2, [[0.0, 3000.0, 0.35, 1.0]], []), 0.4, false)]]
	out["breech"] = [[_wav(_action(rng, 1.6, [[0.0, 900.0, 1.6, 0.8], [0.38, 700.0, 2.0, 0.9], [0.98, 800.0, 2.2, 1.0], [1.06, 1300.0, 1.4, 0.6]], [[0.45, 0.95, 0.30]]), 0.8, false)]]
	out["step"] = [[_wav(_squelch(rng, 0.20, 700.0), 0.5, false)]]
	out["dig"] = [[_wav(_squelch(rng, 0.42, 1500.0), 0.6, false)]]
	out["cloth"] = [[_wav(_squelch(rng, 0.7, 2600.0), 0.35, false)]]
	out["paper"] = [[_wav(_squelch(rng, 0.35, 5200.0), 0.35, false)]]
	out["radio"] = [[_wav(_squelch(rng, 0.5, 3600.0), 0.3, false)]]
	out["rain"] = [[_wav(_noise_loop(rng, 2.5, 2400.0, 300.0), 0.5, true)]]
	out["engine"] = [[_wav(_engine(rng), 0.6, true)]]
	out["buzz"] = [[_wav(_buzz(rng), 0.5, true)]]
	out["rotor"] = [[_wav(_rotor(rng), 0.85, true)]]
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

## One rifle shot as two layers: [blast, echo]. The blast itself is over in under 3 ms (Maher,
## "Acoustical characterization of gunshots", IEEE SAFE 2007). What makes it a bang and not a click is
## that it overloads the ear, bounces off the ground, and comes back from every hedge and wall.
static func _shot(rng: RandomNumberGenerator, seconds: float) -> Array[PackedFloat32Array]:
	var blast := _buffer(seconds)
	var a_mid := lowpass_alpha(1300.0)
	var a_low := lowpass_alpha(240.0)
	var mid := 0.0
	var low := 0.0
	var crack_ms := rng.randf_range(0.007, 0.010)
	for i in range(int(0.7 * MIX_RATE)):
		var t := i / MIX_RATE
		var n := rng.randf_range(-1.0, 1.0)
		mid += a_mid * (n - mid)
		low += a_low * (n - low)
		var x := _pressure(t, 0.0006) * 2.0 + _pressure(t, 0.0050) * 1.6
		x += (n - mid) * exp(-t / crack_ms) * 1.7
		x += (mid - low) * exp(-t / 0.026) * 5.0
		x += low * exp(-t / 0.055) * 9.0
		blast[i] = tanh(x * 1.6)
	# Off the ground: 1.55 m high and 1 m ahead gives sqrt(1 + 3.1^2) - 1 = 2.26 m further, 6.6 ms
	_add_delayed(blast, lowpass(blast, 2500.0), 0.0066, 0.45)
	var echoes: Array = []
	for i in range(6):
		# assumption: hedges, banks and tree lines 15 to 110 m off, each return weaker than the last
		var at := lerpf(0.09, 0.64, pow(i / 5.0, 1.2)) * rng.randf_range(0.9, 1.1)
		echoes.append([at, 0.9 * exp(-at * 2.6) * rng.randf_range(0.6, 1.0), rng.randf_range(0.025, 0.06)])
	return [_to_peak(blast), _echo(rng, seconds, 3200.0, 330.0, 0.11, 0.42, echoes)]

## Pressure of a blast wave: a sharp push, then a longer pull that adds up to nothing
## (Friedlander's waveform, p = (1 - t/T) e^(-t/T)).
static func _pressure(t: float, positive_sec: float) -> float:
	var k := t / positive_sec
	return (1.0 - k) * exp(-k) if k < 30.0 else 0.0

static func _to_peak(samples: PackedFloat32Array) -> PackedFloat32Array:
	var top := 0.0001
	for s in samples:
		top = maxf(top, absf(s))
	for i in range(samples.size()):
		samples[i] /= top
	return samples

static func _add_delayed(into: PackedFloat32Array, from: PackedFloat32Array, delay_sec: float, gain: float) -> void:
	var d := int(delay_sec * MIX_RATE)
	for i in range(mini(from.size(), into.size() - d)):
		into[i + d] += from[i] * gain

## Sound coming back from open country: a wash of noise that rolls, darkens and dies away, with a few
## separate returns [seconds, strength, length] standing out of it.
static func _echo(rng: RandomNumberGenerator, seconds: float, hz_from: float, hz_to: float, fast_sec: float, slow_sec: float, returns: Array) -> PackedFloat32Array:
	var b := _buffer(seconds)
	var a := 0.0
	var a_floor := lowpass_alpha(70.0)
	var one := 0.0
	var two := 0.0
	var floor_level := 0.0
	var level := 0.0
	var roll := 1.0
	var roll_to := 1.0
	for i in range(b.size()):
		var t := i / MIX_RATE
		if i % 64 == 0:
			a = lowpass_alpha(lerpf(hz_to, hz_from, exp(-t / (slow_sec * 0.55))))
			if i % 4096 == 0:
				roll_to = rng.randf_range(0.45, 1.25)
			roll += (roll_to - roll) * 0.03
			level = (1.0 - exp(-t / 0.018)) * (0.55 * exp(-t / fast_sec) + 0.40 * exp(-t / slow_sec)) * roll
			for r in returns:
				var since := t - float(r[0])
				if since > 0.0:
					level += float(r[1]) * 0.5 * (1.0 - exp(-since / 0.006)) * exp(-since / float(r[2]))
			level *= 1.0 - smoothstep(seconds - 0.35, seconds, t)
		one += a * (rng.randf_range(-1.0, 1.0) - one)
		two += a * (one - two)
		floor_level += a_floor * (two - floor_level)
		b[i] = (two - floor_level) * level
	return _to_peak(b)

## The snap of a supersonic round going past: its shock wave lasts a fraction of a millisecond.
static func _crack(rng: RandomNumberGenerator) -> Array[PackedFloat32Array]:
	var b := _buffer(0.8)
	var a := lowpass_alpha(1800.0)
	var dark := 0.0
	for i in range(int(0.12 * MIX_RATE)):
		var t := i / MIX_RATE
		var n := rng.randf_range(-1.0, 1.0)
		dark += a * (n - dark)
		var shock := 1.0 - t / 0.00015 if t < 0.0003 else 0.0
		b[i] = tanh(shock * 2.5 + (n - dark) * exp(-t / 0.0022) * 1.8 + dark * exp(-t / 0.012) * 1.4)
	return [_to_peak(b), _echo(rng, 0.8, 4200.0, 900.0, 0.05, 0.14, [[0.05, 0.35, 0.03], [0.12, 0.2, 0.04]])]

## The two layers blended for each distance in SHOT_CUTOFFS_HZ.
static func _shot_streams(layers: Array) -> Array[AudioStreamWAV]:
	var set: Array[AudioStreamWAV] = []
	for k in range(SHOT_CUTOFFS_HZ.size()):
		var mix := PackedFloat32Array()
		mix.resize(layers[0].size())
		for i in range(mix.size()):
			mix[i] = layers[0][i] * SHOT_BLAST_MIX[k] + layers[1][i] * SHOT_ECHO_MIX[k]
		mix = lowpass(mix, SHOT_CUTOFFS_HZ[k])
		if SHOT_CUTOFFS_HZ[k] < 3000.0:
			mix = lowpass(mix, SHOT_CUTOFFS_HZ[k] * 1.5) # a second pole: earth and air take more off the top
		set.append(_wav(mix, SHOT_PEAK[k], false))
	return set

static func _burst_of(rng: RandomNumberGenerator, takes: Array, rounds: int) -> Array[PackedFloat32Array]:
	var seconds: float = takes[0][0].size() / MIX_RATE + BURST_GAP_SEC * rounds
	var out: Array[PackedFloat32Array] = [_buffer(seconds), _buffer(seconds)]
	for r in range(rounds):
		var one: Array = takes[(r + rng.randi() % 2) % takes.size()]
		var at := maxf(0.0, r * BURST_GAP_SEC + rng.randf_range(-0.006, 0.006))
		_add_delayed(out[0], one[0], at, rng.randf_range(0.8, 1.0))
		_add_delayed(out[1], one[1], at, 0.7)
	return out

## A heavy gun or a burst: a long pressure pulse and a hard crack, then noise that darkens from
## hz_from to hz_to.
static func _boom(rng: RandomNumberGenerator, seconds: float, hz_from: float, hz_to: float, decay: float, grit: float) -> PackedFloat32Array:
	var b := _buffer(seconds)
	var a := 0.0
	var one := 0.0
	var two := 0.0
	var gain := 0.0
	for i in range(b.size()):
		var t := i / MIX_RATE
		var n := rng.randf_range(-1.0, 1.0)
		if i % 64 == 0:
			var hz := lerpf(hz_to, hz_from, exp(-t * 9.0))
			a = lowpass_alpha(hz)
			# Darker noise is weaker noise, so bring it back up to an even level before it decays
			gain = sqrt(MIX_RATE / hz) * (1.1 * exp(-t * decay * 5.0) + 0.42 * exp(-t * decay)) * (1.0 - smoothstep(seconds * 0.8, seconds, t))
		one += a * (n - one)
		two += a * (one - two)
		b[i] = tanh(_pressure(t, 0.012) * 2.2 + two * gain * (0.6 + 0.4 * grit) + n * exp(-t * 42.0) * 2.0 * grit)
	return b

## A whole firefight heard from kilometres away: soft irregular thuds that run into each other.
static func _rattle(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := _buffer(3.6)
	var t := 0.1
	while t < 3.0:
		var hit := lowpass(_boom(rng, 0.5, 420.0, 120.0, 12.0, 0.6), 500.0)
		_add_delayed(out, hit, t, rng.randf_range(0.15, 0.6) * sin(PI * t / 3.2))
		t += rng.randf_range(0.05, 0.34)
	return out

static func _whistle(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := _buffer(1.8)
	var phase := 0.0
	var air := 0.0
	for i in range(b.size()):
		var t := i / MIX_RATE
		var k := t / 1.8
		phase += lerpf(1750.0, 620.0, k * k) / MIX_RATE
		air += lowpass_alpha(1500.0) * (rng.randf_range(-1.0, 1.0) - air)
		b[i] = (sin(phase * TAU) * 0.45 + air * 1.1) * pow(k, 1.7) * (1.0 - smoothstep(0.96, 1.0, k))
	return b

## Metal parts moving: each hit is a short clatter over a dull knock, and slides are a scrape.
## Many ringing parts at unrelated pitches, gone within a few milliseconds, so no single note is heard.
static func _action(rng: RandomNumberGenerator, seconds: float, hits: Array, slides: Array) -> PackedFloat32Array:
	var b := _buffer(seconds)
	for h in hits:
		var at := int(float(h[0]) * MIX_RATE)
		var bright: float = h[1]
		var weight: float = h[2]
		var hz: Array[float] = []
		var ring: Array[float] = []
		for k in range(9):
			hz.append(bright * rng.randf_range(0.45, 2.4))
			ring.append(rng.randf_range(0.0015, 0.0045))
		var a := lowpass_alpha(bright * 1.4)
		var a_knock := lowpass_alpha(260.0)
		var clatter := 0.0
		var knock := 0.0
		for i in range(mini(int(0.12 * MIX_RATE), b.size() - at)):
			var t := i / MIX_RATE
			var n := rng.randf_range(-1.0, 1.0)
			clatter += a * (n - clatter)
			knock += a_knock * (n - knock)
			var x := clatter * exp(-t / 0.005) * 1.6 + knock * exp(-t / 0.016) * 3.5 * weight + _pressure(t, 0.0016) * 0.5 * weight
			if t < 0.03:
				for k in range(9):
					x += sin(t * hz[k] * TAU) * exp(-t / ring[k]) * 0.10
			b[at + i] += tanh(x) * float(h[3])
	for sl in slides:
		var from := int(float(sl[0]) * MIX_RATE)
		var count := int((float(sl[1]) - float(sl[0])) * MIX_RATE)
		var hiss := 0.0
		var dull := 0.0
		for i in range(mini(count, b.size() - from)):
			hiss += lowpass_alpha(3600.0) * (rng.randf_range(-1.0, 1.0) - hiss)
			dull += lowpass_alpha(700.0) * (hiss - dull)
			b[from + i] += (hiss - dull) * sin(PI * i / count) * float(sl[2])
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

## Four small motors a few hertz apart. Whole cycles in two seconds, so the loop closes on itself.
static func _buzz(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := _buffer(2.0)
	var hiss := 0.0
	for i in range(b.size()):
		var t := i / MIX_RATE
		hiss += lowpass_alpha(3800.0) * (rng.randf_range(-1.0, 1.0) - hiss)
		var v := 0.0
		for hz in [186.0, 191.5, 197.0, 203.5]:
			var ph := fposmod(t * hz, 1.0)
			v += (ph * 2.0 - 1.0) * 0.16 + sin(ph * TAU * 2.0) * 0.10 # blades slapping the air: saw plus an octave
		b[i] = v + hiss * 0.45
	return lowpass(b, 2600.0)

## Two blades at 324 rounds a minute give 10.8 beats a second; ten beats close the loop.
## 324 rpm is the main rotor speed of the UH-1H.
static func _rotor(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var beat := 60.0 / (324.0 * 2.0)
	var b := _buffer(beat * 10.0)
	var low := 0.0
	var mid := 0.0
	for i in range(b.size()):
		var t := i / MIX_RATE
		var white := rng.randf_range(-1.0, 1.0)
		low += lowpass_alpha(95.0) * (white - low)
		mid += lowpass_alpha(900.0) * (white - mid)
		var ph := fposmod(t / beat, 1.0)
		var slap := exp(-ph * 9.0)
		b[i] = low * (1.2 + 5.0 * slap) + mid * (0.16 + 0.9 * slap) + sin(minf(ph * 5.0, 1.0) * PI) * 0.35
	return b

static func _engine(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Whole number of cycles at 45 and 22.5 Hz, so the loop closes on itself
	var b := _buffer(0.8)
	var grit := 0.0
	for i in range(b.size()):
		var t := i / MIX_RATE
		grit += lowpass_alpha(370.0) * (rng.randf_range(-1.0, 1.0) - grit)
		var beat := 0.65 + 0.35 * sin(t * 22.5 * TAU)
		b[i] = (sin(t * 45.0 * TAU) * 0.6 + sin(t * 90.0 * TAU) * 0.35 + sin(t * 135.0 * TAU) * 0.16 + grit * 1.25) * beat
	return b
