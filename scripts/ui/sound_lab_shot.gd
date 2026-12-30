extends RefCounted
## Renders a gunshot from layers: transient, body, sub, mechanics and tail, each pitched, timed, filtered,
## saturated and drawn over, then a master chain of EQ, saturation, parallel compression and a limiter.
## There are two designs, "own" (your rifle) and "far" (one fired at you), and both start as exactly what the
## game plays: see defaults(). Everything that changes the sound starts at nothing.
const PARTS: Array[String] = ["transient", "body", "sub", "mech", "tail"]
const GUNS: Array[String] = ["rifle_west", "rifle_east", "marksman_west", "marksman_east", "pistol_west", "pistol_east"]
const FLAT: Array = [[0.0, 1.0], [1.0, 1.0]]

static var _taken: Dictionary = {}

static func defaults(view: String = "own") -> Dictionary:
	var out := {"view": view, "gun": "rifle_west", "far_m": 60.0,
		"vary": {"pitch_st": 0.0, "gain_db": 0.0, "time_ms": 0.0},
		"master": {"low_db": 0.0, "mid_hz": 900.0, "mid_db": 0.0, "mid_q": 1.0, "high_db": 0.0, "drive": 0.0, "squash": 0.0, "gain": 1.0, "ceiling_db": 0.0}}
	var own := view == "own"
	var parts := {
		"transient": {"gain": 0.0, "hp_hz": 2000.0, "lp_hz": 6000.0, "length_ms": 14.0, "noise": 0.0, "blast_ms": 0.25, "ground_ms": 7.2, "ground": 0.5},
		"body": {"gain": 1.0, "length_ms": 2000.0},
		"sub": {"gain": 0.0, "from_hz": 170.0, "to_hz": 55.0, "length_ms": 140.0},
		"mech": {"gain": db_to_linear(-7.0) if own else 0.0, "length_ms": 1000.0}, # FightSound plays the action 7 dB down
		# Heard from afar the game sends the bang FightSound.BOOM louder than its echo
		"tail": {"gain": 1.0 if own else 1.0 / FightSound.BOOM, "length_ms": 3000.0, "fade_in_ms": 0.0, "noise": 0.0},
	}
	for name_of in PARTS:
		var p := {"gain": 1.0, "offset_ms": 0.0, "pitch": 1.0, "hp_hz": 20.0, "lp_hz": 20000.0, "drive": 0.0, "env": FLAT.duplicate(true)}
		p.merge(parts[name_of], true)
		out[name_of] = p
	return out

static func rate() -> float:
	return AudioServer.get_mix_rate()

static func takes(sound_name: String) -> int:
	var path := "res://assets/sounds/%s.res" % sound_name
	var stream: Variant = load(path) if ResourceLoader.exists(path) else null
	return (stream as AudioStreamRandomizer).streams_count if stream is AudioStreamRandomizer else 1

## One side (0 left, 1 right) of take `index` of a recording, as plain samples.
static func take(sound_name: String, index: int = 0, side: int = 0) -> PackedFloat32Array:
	var key := "%s %d" % [sound_name, index]
	if not _taken.has(key):
		var sides := [PackedFloat32Array(), PackedFloat32Array()]
		var path := "res://assets/sounds/%s.res" % sound_name
		if ResourceLoader.exists(path):
			var stream: AudioStream = load(path)
			if stream is AudioStreamRandomizer:
				stream = stream.get_stream(index % (stream as AudioStreamRandomizer).streams_count)
			var playing := stream.instantiate_playback()
			playing.start()
			var frames := playing.mix_audio(1.0, int(stream.get_length() * rate()))
			sides[0].resize(frames.size())
			sides[1].resize(frames.size())
			for i in range(frames.size()):
				sides[0][i] = frames[i].x
				sides[1][i] = frames[i].y
		_taken[key] = sides
	return _taken[key][side]

## The bang of a rifle fired at you from `far_m` off: low, middle and high part at the game's own levels.
static func boom(gun: String, far_m: float, index: int, side: int) -> PackedFloat32Array:
	var arm := SmallArms.arm(gun)
	var levels := FightSound.band_db(arm["kind"], 0.0, far_m)
	var tilt: float = (1.0 - float(arm["sound"])) * 30.0
	levels[0] += tilt
	levels[2] -= tilt
	var out := PackedFloat32Array()
	for i in range(FightSound.BANDS.size()):
		var x := take("%s_%s" % [gun, FightSound.BANDS[i]], index, side)
		if out.size() < x.size():
			out.resize(x.size())
		var much := db_to_linear(float(levels[i]))
		for k in range(x.size()):
			out[k] += x[k] * much
	return out

## `pitch` above 1 plays it higher and shorter; `length` samples at most, faded out over 20 ms where it is cut.
static func repitch(x: PackedFloat32Array, pitch: float, length: int) -> PackedFloat32Array:
	var whole := int(x.size() / pitch)
	var out := PackedFloat32Array()
	out.resize(mini(length, whole))
	var fade := 0.02 * rate()
	if pitch == 1.0: # copied whole, which is much quicker
		var cut := x.slice(0, out.size())
		if cut.size() < whole:
			for i in range(maxi(0, cut.size() - int(fade)), cut.size()):
				cut[i] *= (cut.size() - i) / fade
		return cut
	for i in range(out.size()):
		var at := i * pitch
		var k := int(at)
		var v := x[k] if k + 1 >= x.size() else lerpf(x[k], x[k + 1], at - k)
		out[i] = v if out.size() == whole else v * minf(1.0, (out.size() - i) / fade)
	return out

## The second-order filters of the Audio EQ Cookbook (R. Bristow-Johnson), in place.
static func biquad(x: PackedFloat32Array, kind: String, hz: float, db: float = 0.0, q: float = 0.707) -> void:
	var w := TAU * clampf(hz, 10.0, rate() * 0.45) / rate()
	var c := cos(w)
	var alpha := sin(w) / (2.0 * q)
	var a := pow(10.0, db / 40.0)
	var k: Array
	match kind:
		"high_pass": k = [(1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + alpha, -2 * c, 1 - alpha]
		"low_pass": k = [(1 - c) / 2, 1 - c, (1 - c) / 2, 1 + alpha, -2 * c, 1 - alpha]
		"peak": k = [1 + alpha * a, -2 * c, 1 - alpha * a, 1 + alpha / a, -2 * c, 1 - alpha / a]
		"low_shelf", "high_shelf":
			var s := 1.0 if kind == "low_shelf" else -1.0
			var r := 2.0 * sqrt(a) * alpha
			k = [a * ((a + 1) - s * (a - 1) * c + r), s * 2 * a * ((a - 1) - s * (a + 1) * c), a * ((a + 1) - s * (a - 1) * c - r),
				(a + 1) + s * (a - 1) * c + r, -s * 2 * ((a - 1) + s * (a + 1) * c), (a + 1) + s * (a - 1) * c - r]
	var b0: float = k[0] / k[3]
	var b1: float = k[1] / k[3]
	var b2: float = k[2] / k[3]
	var a1: float = k[4] / k[3]
	var a2: float = k[5] / k[3]
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	for i in range(x.size()):
		var v := x[i]
		var y := b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
		x2 = x1
		x1 = v
		y2 = y1
		y1 = y
		x[i] = y

static func peak_of(x: PackedFloat32Array) -> float:
	var top := 0.000001
	for v in x:
		top = maxf(top, absf(v))
	return top

static func saturate(x: PackedFloat32Array, drive: float) -> void:
	if drive <= 0.0:
		return
	var top := peak_of(x)
	for i in range(x.size()):
		x[i] = tanh(x[i] / top * (1.0 + drive)) / tanh(1.0 + drive) * top

## A muzzle blast as a Friedlander wave, (1 - t/T) e^(-t/T), with T the positive phase, and the same again off
## the ground. With T 0.25 ms its spectrum peaks near 650 Hz, as measured 90 degrees off an M16A4 (Rasband et
## al., "Impulse noise measurements of M16 rifles at Quantico Marine Base"). 7.2 ms is the ground's path for a
## muzzle and an ear 1.5 m up and 0.6 m apart; Routh and Maher (2016) measured 7 to 8 ms in one of their set-ups.
static func blast(length: int, phase_ms: float, ground_ms: float, ground: float) -> PackedFloat32Array:
	var x := PackedFloat32Array()
	x.resize(length)
	var span := phase_ms * 0.001 * rate()
	for late in [[0, 1.0], [int(ground_ms * 0.001 * rate()), ground]]:
		for i in range(late[0], length):
			var t: float = (i - late[0]) / span
			x[i] += (1.0 - t) * exp(-t) * float(late[1])
	return x

## One part before its gain and place in time.
static func part(design: Dictionary, name_of: String, rng: RandomNumberGenerator, bend: float = 1.0, index: int = 0, side: int = 0) -> PackedFloat32Array:
	var how: Dictionary = design[name_of]
	var gun: String = design["gun"]
	var length := int(float(how["length_ms"]) * 0.001 * rate())
	var pitch: float = float(how["pitch"]) * bend
	var x := PackedFloat32Array()
	if name_of == "sub":
		x.resize(length)
		var phase := 0.0
		for i in range(length):
			var t := i / float(length)
			phase += TAU * float(how["from_hz"]) * pow(float(how["to_hz"]) / float(how["from_hz"]), t) * pitch / rate()
			x[i] = 0.8 * sin(phase) * exp(-t * 4.0) * minf(1.0, i / (0.002 * rate()))
	elif name_of == "transient" and how["noise"] >= 1.5:
		x = blast(length, float(how["blast_ms"]) / pitch, how["ground_ms"], how["ground"])
	elif name_of in ["transient", "tail"] and how.get("noise", 0.0) >= 0.5:
		x.resize(length)
		var fall := 5.0 if name_of == "transient" else 4.0
		for i in range(length):
			x[i] = rng.randf_range(-0.7, 0.7) * exp(-fall * i / float(length))
	else:
		var far: bool = design["view"] == "far"
		var from: PackedFloat32Array
		if name_of == "mech":
			from = take({"marksman_west": "rifle_west", "marksman_east": "rifle_east", "pistol_east": "pistol_west"}.get(gun, gun) + "_action", index, side)
		elif name_of == "tail":
			from = take(gun + ("_near_echo" if far else "_own_echo"), index, side)
		elif far:
			from = boom(gun, design["far_m"], index, side)
		else:
			from = take(gun + "_own", index, side)
		x = repitch(from, pitch, length)
	if how["hp_hz"] > 20.0:
		biquad(x, "high_pass", how["hp_hz"])
	if how["lp_hz"] < 20000.0:
		biquad(x, "low_pass", how["lp_hz"])
	saturate(x, how["drive"])
	var rise := float(how.get("fade_in_ms", 0.0)) * 0.001 * rate()
	if how["env"] == FLAT and rise <= 0.0:
		return x
	for i in range(x.size()):
		var v: float = x[i] * CrackSynth.curve(how["env"], i / float(x.size()))
		if rise > 0.0:
			v *= minf(1.0, i / rise)
		x[i] = v
	return x

## Both sides of the whole shot. The same dice for both, so that they are one shot.
static func stereo(design: Dictionary, only: Array = PARTS, rng: RandomNumberGenerator = null, vary: float = 0.0) -> Array:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.seed = 7
	var state := rng.state
	var left := render(design, only, rng, vary, 0)
	rng.state = state
	return [left, render(design, only, rng, vary, 1)]

## One side of the whole shot. `only` leaves out all other parts; `vary` above 0 makes it one of many like it,
## from another of the recorded takes.
static func render(design: Dictionary, only: Array = PARTS, rng: RandomNumberGenerator = null, vary: float = 0.0, side: int = 0) -> PackedFloat32Array:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.seed = 7
	var by: Dictionary = design["vary"]
	var made: Array = []
	var first := 0
	var index := rng.randi_range(0, takes(design["gun"] + "_own") - 1) if vary > 0.0 else 0
	for name_of in PARTS:
		var how: Dictionary = design[name_of]
		if not name_of in only or how["gain"] <= 0.0:
			continue
		var bend := pow(2.0, rng.randf_range(-1.0, 1.0) * float(by["pitch_st"]) * vary / 12.0)
		var x := part(design, name_of, rng, bend, index, side)
		var gain: float = float(how["gain"]) * db_to_linear(rng.randf_range(-1.0, 1.0) * float(by["gain_db"]) * vary)
		var at := float(how["offset_ms"])
		if name_of in ["mech", "tail"]: # the others are the blast itself and stay together, or they would comb
			at += rng.randf_range(-1.0, 1.0) * float(by["time_ms"]) * vary
		var start := int(at * 0.001 * rate())
		first = mini(first, start)
		made.append([start, x, gain])
	var size := 0
	for m in made:
		size = maxi(size, m[0] - first + m[1].size())
	var out := PackedFloat32Array()
	out.resize(size)
	for m in made:
		var x: PackedFloat32Array = m[1]
		var start: int = m[0] - first
		for i in range(x.size()):
			out[start + i] += x[i] * m[2]
	if out.is_empty():
		return out
	var master: Dictionary = design["master"]
	if master["low_db"] != 0.0:
		biquad(out, "low_shelf", 150.0, master["low_db"])
	if master["mid_db"] != 0.0:
		biquad(out, "peak", master["mid_hz"], master["mid_db"], master["mid_q"])
	if master["high_db"] != 0.0:
		biquad(out, "high_shelf", 5000.0, master["high_db"])
	saturate(out, master["drive"])
	_squash(out, master["squash"])
	var ceiling := db_to_linear(master["ceiling_db"])
	for i in range(out.size()):
		var v: float = out[i] * float(master["gain"])
		var knee := ceiling * 0.7
		if float(master["ceiling_db"]) >= 0.0: # off: the game's own limiter is all there is
			v = clampf(v, -1.0, 1.0)
		elif absf(v) > knee: # a soft knee, so that what goes over is rounded off and not cut flat
			v = signf(v) * (knee + (ceiling - knee) * tanh((absf(v) - knee) / (ceiling - knee)))
		out[i] = v
	return out

## Parallel compression: a hard-squeezed copy (threshold -24 dB, 8 to 1, 2 ms in, 90 ms out) mixed under the dry.
static func _squash(x: PackedFloat32Array, mix: float) -> void:
	if mix <= 0.0:
		return
	var rise := 1.0 - exp(-1.0 / (0.002 * rate()))
	var fall := 1.0 - exp(-1.0 / (0.09 * rate()))
	var level := 0.0
	var threshold := db_to_linear(-24.0)
	for i in range(x.size()):
		var v := absf(x[i])
		level += (rise if v > level else fall) * (v - level)
		var turn := 1.0 if level <= threshold else pow(level / threshold, 1.0 / 8.0 - 1.0)
		x[i] += x[i] * turn * 3.0 * mix

## `sides` as stereo() gives them.
static func stream(sides: Array) -> AudioStreamWAV:
	var left: PackedFloat32Array = sides[0]
	var right: PackedFloat32Array = sides[1]
	var data := PackedByteArray()
	data.resize(left.size() * 4)
	for i in range(left.size()):
		data.encode_s16(i * 4, clampi(int(left[i] * 32767.0), -32767, 32767))
		data.encode_s16(i * 4 + 2, clampi(int(right[i] * 32767.0), -32767, 32767))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(rate())
	w.stereo = true
	w.data = data
	return w
