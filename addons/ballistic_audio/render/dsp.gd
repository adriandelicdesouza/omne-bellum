class_name BaDsp
extends RefCounted
## Sample work on mono PackedFloat32Array at RATE: the recorded sources, per-octave filtering, the parts
## made from noise and waves. No nodes, so it runs on any thread once the sources are loaded.

const RATE: float = 44100.0
## Where one octave band hands over to the next.
const EDGES: Array[float] = [89.0, 177.0, 354.0, 707.0, 1414.0, 2828.0, 5657.0]

static var sounds: String = "res://addons/ballistic_audio/data/sounds/" ## A game may keep the recordings elsewhere.
static var _takes: Dictionary = {} ## "name" -> Array of takes
static var _lock := Mutex.new() ## Renders on several threads ask for takes.

## Loads every take of a recording. Call on the main thread before rendering elsewhere.
static func takes(sound: String) -> Array:
	_lock.lock()
	if not _takes.has(sound):
		_takes[sound] = _load(sound)
	var found: Array = _takes[sound]
	_lock.unlock()
	return found

static func _load(sound: String) -> Array:
	var out: Array = []
	var path := sounds + sound + ".res"
	if ResourceLoader.exists(path):
		var res: AudioStream = load(path)
		var streams: Array = []
		if res is AudioStreamRandomizer:
			for i in range((res as AudioStreamRandomizer).streams_count):
				streams.append((res as AudioStreamRandomizer).get_stream(i))
		else:
			streams.append(res)
		var mix := AudioServer.get_mix_rate()
		for stream: AudioStream in streams:
			var playing := stream.instantiate_playback()
			playing.start()
			var frames := playing.mix_audio(1.0, int(stream.get_length() * mix))
			var mono := PackedFloat32Array()
			mono.resize(int(frames.size() * RATE / mix))
			for i in range(mono.size()):
				var at := i * mix / RATE
				var k := mini(int(at), frames.size() - 1)
				var j := mini(k + 1, frames.size() - 1)
				var a: Vector2 = frames[k]
				var b: Vector2 = frames[j]
				mono[i] = lerpf(a.x + a.y, b.x + b.y, at - int(at)) * 0.5
			out.append(mono)
	return out

static func take(sound: String, index: int) -> PackedFloat32Array:
	var all := takes(sound)
	return PackedFloat32Array() if all.is_empty() else (all[posmod(index, all.size())] as PackedFloat32Array)

## Adds `src` into `dst` from `offset` samples on, growing it as needed.
static func add(dst: PackedFloat32Array, src: PackedFloat32Array, gain: float, offset: int = 0, lp_hz: float = 0.0) -> PackedFloat32Array:
	if dst.size() < src.size() + offset:
		dst.resize(src.size() + offset)
	if lp_hz <= 0.0 or lp_hz >= RATE * 0.45:
		for i in range(src.size()):
			dst[i + offset] += src[i] * gain
		return dst
	var a := 1.0 - exp(-TAU * lp_hz / RATE)
	var state := 0.0
	for i in range(src.size()):
		state += a * (src[i] - state)
		dst[i + offset] += state * gain
	return dst

## Applies a gain to each octave band (dB, BaAtmosphere.BANDS): one gain for the lowest, then a first-order
## high shelf at each edge for the step to the next band.
static func eq(x: PackedFloat32Array, bands: PackedFloat32Array) -> PackedFloat32Array:
	var base := db_to_linear(maxf(-90.0, bands[0]))
	for i in range(x.size()):
		x[i] *= base
	for k in range(EDGES.size()):
		var step := clampf(maxf(-90.0, bands[k + 1]) - maxf(-90.0, bands[k]), -36.0, 24.0)
		if absf(step) < 0.25:
			continue
		var g := db_to_linear(step)
		var w := tan(PI * EDGES[k] / RATE) * sqrt(g) # the corner halfway up the step
		var b0 := (g + w) / (1.0 + w)
		var b1 := (w - g) / (1.0 + w)
		var a1 := (w - 1.0) / (1.0 + w)
		var x1 := 0.0
		var y1 := 0.0
		for i in range(x.size()):
			var v := x[i]
			var y := b0 * v + b1 * x1 - a1 * y1
			x1 = v
			y1 = y
			x[i] = y
	return x

static func peak(x: PackedFloat32Array) -> float:
	var top := 0.000001
	for v in x:
		top = maxf(top, absf(v))
	return top

static func normalise(x: PackedFloat32Array, to: float) -> PackedFloat32Array:
	var scale := to / peak(x)
	for i in range(x.size()):
		x[i] *= scale
	return x

## The blast made from parts: a Friedlander front, noise about `body_hz` dying over `body_ms`, and a low
## thump falling from 130 to 50 Hz. Body and thump as picked by ear for the game's own rifle (round 12).
static func blast(body_hz: float, body_ms: float, thump: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(RATE * maxf(0.12, body_ms * 0.007))
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 1.0 - exp(-TAU * body_hz * 2.0 / RATE)
	var hp := 1.0 - exp(-TAU * body_hz * 0.5 / RATE)
	var a := 0.0
	var b := 0.0
	var low := 0.0
	var phase := 0.0
	var front := 0.00025 * RATE * clampf(650.0 / body_hz, 0.6, 3.0) # positive phase, longer for a deeper gun
	for i in range(n):
		var t := i / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		a += lp * (noise - a)
		b += lp * (a - b)
		low += hp * (b - low)
		var body := (b - low) * (1.6 * exp(-t / 0.003) + 0.7 * exp(-t / (body_ms * 0.001)))
		var shock := (1.0 - i / front) * exp(-i / front) * 0.9
		phase += TAU * 130.0 * pow(50.0 / 130.0, minf(1.0, t / 0.12)) / RATE
		out[i] = body * 1.4 + shock + sin(phase) * thump * exp(-t / 0.035) * minf(1.0, t / 0.002)
	return out

## The answer of a place as noise: in the open a silence and then a slow, wavering roll; closed in, at once.
static func roll(rt60: float, open: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(RATE * clampf(rt60 + 0.3 * open, 0.15, 1.8))
	var out := PackedFloat32Array()
	out.resize(n)
	var soft := 1.0 - exp(-TAU * lerpf(3500.0, 500.0, open) / RATE)
	var a := 0.0
	var b := 0.0
	var fall := 6.9 / maxf(0.1, rt60)
	var rise := lerpf(0.004, 0.25, open)
	var wait := lerpf(0.003, 0.12, open)
	for i in range(n):
		var t := i / RATE
		a += soft * (rng.randf_range(-1.0, 1.0) - a)
		b += soft * (a - b)
		var wobble := 1.0 + 0.5 * open * sin(TAU * 3.1 * t) * sin(TAU * 1.3 * t)
		var env := clampf((t - wait) / rise, 0.0, 1.0) * exp(-maxf(0.0, t - wait) * fall) * minf(1.0, (n - i) / (0.05 * RATE))
		out[i] = b * env * wobble
	return out

## Rough air far off: a sharp front arrives several times a moment apart.
static func smear(x: PackedFloat32Array, much: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	if much <= 0.01:
		return x
	var out := add(PackedFloat32Array(), x, 1.0 - 0.45 * much)
	for i in range(3):
		out = add(out, x, much * rng.randf_range(0.2, 0.4), int(rng.randf_range(0.003, 0.028) * RATE), 2500.0)
	return out

static func _soft_clip(v: float) -> float:
	return v if absf(v) < 0.85 else signf(v) * (0.85 + 0.15 * tanh((absf(v) - 0.85) / 0.15))

## Lightweight binaural stereo rendering for near-field events: ITD (up to 0.65 ms), far-ear head shadow,
## and a subtle high-frequency pinna dip when the source is behind the listener.
## `az_rad`: radians to the right of ahead (0 ahead, +PI/2 right, +-PI behind).
static func binaural(x: PackedFloat32Array, az_rad: float) -> Array[PackedFloat32Array]:
	var n := x.size()
	var left := PackedFloat32Array()
	var right := PackedFloat32Array()
	left.resize(n)
	right.resize(n)
	if n == 0:
		return [left, right]
	var pan := sin(az_rad)
	var rear := maxf(0.0, -cos(az_rad)) # 0 in front, 1 directly behind
	var delay_f := absf(pan) * 0.00065 * RATE
	var d0 := int(delay_f)
	var df := delay_f - d0
	var far_gain := lerpf(1.0, 0.72, absf(pan))
	var shadow_a := 1.0 - exp(-TAU * lerpf(18000.0, 1800.0, absf(pan)) / RATE)
	# Pinna shelf for rear sources: -3 dB high shelf above 3500 Hz
	var pinna_g := db_to_linear(-3.0 * rear)
	var pinna_w := tan(PI * 3500.0 / RATE) * sqrt(pinna_g)
	var pb0 := (pinna_g + pinna_w) / (1.0 + pinna_w)
	var pb1 := (pinna_w - pinna_g) / (1.0 + pinna_w)
	var pa1 := (pinna_w - 1.0) / (1.0 + pinna_w)
	var px1 := 0.0
	var py1 := 0.0
	var shadow_state := 0.0
	for i in range(n):
		var s := x[i]
		if rear > 0.05:
			var y := pb0 * s + pb1 * px1 - pa1 * py1
			px1 = s
			py1 = y
			s = y
		var delayed := 0.0
		var idx := i - d0
		if idx >= 1:
			delayed = lerpf(x[idx - 1], x[idx], 1.0 - df)
		elif idx == 0:
			delayed = x[0] * (1.0 - df)
		if rear > 0.05:
			# apply same rear darkening to delayed ear approximately via gain
			delayed *= lerpf(1.0, 0.85, rear)
		shadow_state += shadow_a * (delayed - shadow_state)
		var far_s := shadow_state * far_gain
		if pan >= 0.0:
			right[i] = s
			left[i] = far_s
		else:
			left[i] = s
			right[i] = far_s
	return [left, right]

static func wav(x: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(x.size() * 2)
	for i in range(x.size()):
		data.encode_s16(i * 2, clampi(int(_soft_clip(x[i]) * 32767.0), -32767, 32767))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(RATE)
	w.data = data
	return w

static func wav_stereo(left: PackedFloat32Array, right: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(left.size() * 4)
	for i in range(left.size()):
		data.encode_s16(i * 4, clampi(int(_soft_clip(left[i]) * 32767.0), -32767, 32767))
		data.encode_s16(i * 4 + 2, clampi(int(_soft_clip(right[i]) * 32767.0), -32767, 32767))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(RATE)
	w.stereo = true
	w.data = data
	return w

static func samples(w: AudioStreamWAV) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(w.data.size() / 2)
	for i in range(out.size()):
		out[i] = w.data.decode_s16(i * 2) / 32767.0
	return out
