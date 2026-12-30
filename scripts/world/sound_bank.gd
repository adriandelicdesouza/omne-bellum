class_name SoundBank
extends Node
## Every sound the game makes. Nearly all are field recordings, cut by tools/sounds/build.py; each file in
## assets/sounds holds several takes of one sound. World sounds arrive through AudioAcoustics with their
## travel delay already served (D14). What air, walls and earth take off a sound is done by the audio buses
## in AIR_HZ, so one recording serves every distance.

const FOLDER: String = "res://assets/sounds/"
const MIX_RATE: float = 44100.0
## Cutoffs of the muffled buses. Above the first one a sound is played as recorded.
const AIR_HZ: Array[float] = [9000.0, 4500.0, 2200.0, 1100.0, 550.0]
## The engine dulls whatever it plays quietly, by up to 24 dB above 5 kHz, as if quiet always meant far away.
## From this cutoff on it leaves the sound alone: air_bus does that job, by the real distance.
const OPEN_HZ: float = 20500.0
const WORLD_VOICES: int = 64
const HAND_VOICES: int = 20
const RECORDED: Array[String] = ["rifle", "mg_burst", "crack", "crack_burst", "105mm_muzzle", "105mm_impact", "81mm_impact", "grenade_impact", "launcher", "distant_artillery", "distant_battle",
	"bolt", "reload", "empty", "breech", "step_field", "dig", "cloth", "paper", "radio", "rain", "engine", "rotor"]

const RAIN_LEVEL: float = 0.06 # assumption: just enough to tell that it rains

var _streams: Dictionary = {} ## kind -> AudioStream
var _voices: Array[AudioStreamPlayer3D] = []
var _next_voice: int = 0
var _local: Array[AudioStreamPlayer] = []
var _loops: Dictionary = {}
var _task: int = -1
var _held: bool = false
var _ready_streams: Dictionary = {}

func _ready() -> void:
	add_to_group("sound_bank")
	make_buses()
	for i in range(WORLD_VOICES):
		var v := AudioStreamPlayer3D.new()
		v.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		v.panning_strength = 0.8
		v.attenuation_filter_cutoff_hz = OPEN_HZ
		v.max_db = 3.0
		add_child(v)
		_voices.append(v)
	for i in range(HAND_VOICES):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_local.append(p)
	_open()

## The older game: its loops, its sounds, and the two that are still made by code.
func _open() -> void:
	for loop_name in ["rain", "engine", "buzz", "rotor"]:
		var p := AudioStreamPlayer.new()
		p.volume_db = -80.0
		add_child(p)
		_loops[loop_name] = p
	AudioAcoustics.sound_event_arrived.connect(_on_sound_arrived)
	SectorSim.shell_incoming.connect(_on_shell_incoming)
	for kind in RECORDED:
		fetch(kind)
	_streams["step"] = _streams["step_field"]
	_task = WorkerThreadPool.add_task(_synthesize)

## Takes a recording off the shelf. The engine keeps it for as long as anybody holds it.
func fetch(kind: String) -> void:
	_streams[kind] = load(FOLDER + kind + ".res")

static func make_buses() -> void:
	# Many shots at once would otherwise clip into a harsh crackle
	if AudioServer.get_bus_effect_count(0) == 0:
		AudioServer.add_bus_effect(0, AudioEffectHardLimiter.new())
	if AudioServer.get_bus_index("Air0") >= 0:
		return
	for i in range(AIR_HZ.size()):
		var thin := AudioEffectLowPassFilter.new()
		thin.cutoff_hz = AIR_HZ[i]
		thin.resonance = 0.5
		_bus("Air%d" % i, thin)
	var walls := AudioEffectReverb.new() # assumption: a small bare room
	walls.room_size = 0.28
	walls.damping = 0.55
	walls.predelay_msec = 12.0
	walls.hipass = 0.12
	walls.wet = 0.30
	walls.dry = 0.85
	_bus("Room", walls)
	var open := AudioEffectReverb.new() # assumption: open country with hedges and woods some way off
	open.room_size = 0.82
	open.damping = 0.62
	open.spread = 1.0
	open.predelay_msec = 45.0
	open.predelay_feedback = 0.2
	open.hipass = 0.18
	open.wet = 0.22
	open.dry = 1.0
	_bus("Field", open)

static func _bus(called: String, effect: AudioEffect) -> void:
	var n := AudioServer.bus_count
	AudioServer.add_bus(n)
	AudioServer.set_bus_name(n, called)
	AudioServer.set_bus_send(n, "Master")
	AudioServer.add_bus_effect(n, effect)

func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

func _process(delta: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_streams.merge(_ready_streams)
		for loop_name in _loops:
			_loops[loop_name].stream = _streams[loop_name]
			_loops[loop_name].play()
	if _task >= 0:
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
		if _loops.has(loop_name):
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

func _play_world(kind: String, at: Vector3, gain: float, cutoff: float, pitch: float = 1.0, made: AudioStream = null) -> AudioStreamPlayer3D:
	var cam := get_viewport().get_camera_3d()
	if cam == null or (made == null and not _streams.has(kind)):
		return null
	var v := _free_voice()
	v.max_db = 3.0
	var off := at - cam.global_position
	v.global_position = cam.global_position + (off.normalized() * 5.0 if off.length() > 1.5 else Vector3.ZERO)
	v.stream = _streams[kind] if made == null else made
	v.bus = air_bus(cutoff)
	v.volume_db = linear_to_db(clampf(gain, 0.003, 1.4))
	v.pitch_scale = pitch if made != null else pitch * randf_range(0.97, 1.03) # what is built for one shot differs already
	v.play()
	return v

## One that is silent, or else the quietest, so that a blast is not cut off by a footstep.
func _free_voice() -> AudioStreamPlayer3D:
	var pick := -1
	for i in range(_voices.size()):
		var k := (_next_voice + i) % _voices.size()
		if not _voices[k].playing:
			pick = k
			break
		if pick < 0 or _voices[k].volume_db < _voices[pick].volume_db:
			pick = k
	_next_voice = (pick + 1) % _voices.size()
	return _voices[pick]

## Sounds made by the player's own hands and feet.
func play_local(kind: String, volume_db: float = -8.0, pitch: float = 1.0, bus: StringName = &"Master") -> AudioStreamPlayer:
	if not _streams.has(kind):
		return null
	for p in _local:
		if not p.playing:
			p.stream = _streams[kind]
			p.bus = bus
			p.volume_db = volume_db
			p.pitch_scale = pitch * randf_range(0.97, 1.03)
			p.play()
			return p
	return null

## The bus that takes off about what the air and the ground have taken.
static func air_bus(hz: float) -> StringName:
	var best := -1
	var near := absf(log(14000.0 / hz)) if hz < 14000.0 else 0.0
	for i in range(AIR_HZ.size()):
		if absf(log(AIR_HZ[i] / hz)) < near:
			near = absf(log(AIR_HZ[i] / hz))
			best = i
	return &"Master" if best < 0 else StringName("Air%d" % best)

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

# ------------------------------------------------------------------ the two still made by code

func _synthesize() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6
	_ready_streams = {"whistle": _wav(_whistle(rng), 0.92, false), "buzz": _wav(_buzz(rng), 0.5, true)}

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
