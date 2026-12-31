class_name BaCrack
extends RefCounted
## Builds the sound of one bullet's crack, sample by sample, from what GunshotAcoustics says of it and from
## what stands around the listener. No recording is played or pitched: a longer wave from further off, the
## ground's answer and the returns from trees and walls all come out of the geometry, new for every shot.

const RATE: float = 44100.0
const SECONDS: float = 0.4
const GROUND_BACK: float = 0.6 ## assumption: what flat ground sends back of a pressure wave
## What each type of gun's crack is made of, beyond the wave itself. `front`: how many wrinkles and over how many
## seconds, which is how fat the crack is. `snap` and `roll`: the hiss right behind the front and what the land
## sends back, with `tail` seconds to die away. assumption: all of it, set by ear-free comparison with a recording.
const TYPES: Dictionary = {
	"handgun": {"level": 0.5, "front": 4, "span": 0.0006, "snap": 0.08, "roll": 0.006, "tail": 0.018},
	"rifle": {"level": 1.0, "front": 12, "span": 0.0022, "snap": 0.14, "roll": 0.012, "tail": 0.035},
	"sniper": {"level": 1.15, "front": 18, "span": 0.0036, "snap": 0.18, "roll": 0.022, "tail": 0.075},
	"autocannon": {"level": 1.3, "front": 22, "span": 0.0060, "snap": 0.22, "roll": 0.040, "tail": 0.11},
	"tank": {"level": 1.4, "front": 30, "span": 0.0120, "snap": 0.26, "roll": 0.075, "tail": 0.17},
}
## No gun on the soldier level is this big yet. Metres a second, and the shot's width and length in metres,
## for GunshotAcoustics.length: assumption, a 30 mm autocannon and a 120 mm tank gun.
const HEAVY: Dictionary = {
	"autocannon": {"speed": 1080.0, "wide": 0.030, "long": 0.17},
	"tank": {"speed": 1100.0, "wide": 0.120, "long": 0.60},
}

## Which of TYPES a weapon's `kind` in arms.json belongs to.
static func type_of(kind: String) -> String:
	return "handgun" if kind == "pistol" else ("sniper" if kind == "marksman" else ("rifle" if not TYPES.has(kind) else kind))

static var _noise := PackedFloat32Array()

## What the bullet itself decides, with no chance in it. A crack comes from GunshotAcoustics alone; on top of
## it, or by itself for a bullet slower than sound: a snap within SNAP_M of a supersonic one, a whiz within
## WHIZ_M of any, and from HEAVY_MM of bore the whiz whines. assumption: all three.
## A whiz is the bullet's wake heard as it goes away, its pitch from the Doppler shift along its real path.
## assumption: the note of a 5.56 mm round at Mach 2.7, and that the path is heard STRETCH times as far off as
## it is, since at true scale a near pass is over in a few thousandths of a second.
## Everything that can be turned in the sound lab (scripts/ui/sound_lab.gd), with what the game ships. `_m` is metres,
## `_ms` milliseconds, `_db` decibels, `peak` a share of the crack's own, `tone` how much of it is whistle.
const DEFAULTS: Dictionary = {
	"crack_up_db": 8.0, ## At 1 m a rifle's crack then peaks about as high as your own shot.
	"whiz_alone": 1.0, ## A near one without a crack, about as loud as the whiz under one.
	"snap_m": 3.0, "snap_peak": 1.0, "snap_ms": 1.1,
	"whiz_m": 8.0, "heavy_mm": 7.0, "wake_hz": 6600.0, "stretch": 14.0, "flutter_hz": 55.0,
	"whiz_note": 1.0, "whiz_peak": 0.40, "whiz_q": 3.0, "whiz_tone": 0.0, "whiz_late_ms": 4.0, "whiz_long": 1.0,
	"whine_note": 0.65, "whine_peak": 0.36, "whine_q": 7.0, "whine_tone": 0.55, "whine_late_ms": 20.0, "whine_long": 1.8,
}
## How each part is shaped after it is made, as the lab's curves leave it: gain, delay, high and low cut (20 and
## 20000 Hz are off), drive (squeezing), `env` loudness over the part's own length and `pitch` (whizzes only)
## as [share of the length, times] points. All flat as shipped.
const PLAIN: Dictionary = {"gain": 1.0, "delay_ms": 0.0, "hp_hz": 20.0, "lp_hz": 20000.0, "drive": 0.0, "env": [[0.0, 1.0], [1.0, 1.0]], "pitch": [[0.0, 1.0], [1.0, 1.0]]}
const PARTS: Array[String] = ["crack", "snap", "whiz", "whine"]
static var tune: Dictionary = DEFAULTS.duplicate()
static var layers: Dictionary = plain_layers()

static func plain_layers() -> Dictionary:
	var out: Dictionary = {}
	for part in PARTS:
		out[part] = PLAIN.duplicate(true)
	return out

## The value at `at` (0 to 1) of a line through [at, value] points in order.
static func curve(points: Array, at: float) -> float:
	for i in range(points.size()):
		if at <= float(points[i][0]):
			if i == 0:
				return points[0][1]
			return lerpf(points[i - 1][1], points[i][1], (at - float(points[i - 1][0])) / maxf(0.000001, float(points[i][0]) - float(points[i - 1][0])))
	return points.back()[1]

## A copy of `x` as this part's settings leave it, or `x` itself where they change nothing.
static func shape(x: PackedFloat32Array, part: String) -> PackedFloat32Array:
	var how: Dictionary = layers[part]
	var flat: bool = how["env"] == PLAIN["env"]
	if flat and how["gain"] == 1.0 and how["delay_ms"] == 0.0 and how["hp_hz"] <= 20.0 and how["lp_hz"] >= 20000.0 and how["drive"] == 0.0:
		return x
	var late := int(float(how["delay_ms"]) * 0.001 * RATE)
	var out := PackedFloat32Array()
	out.resize(late + x.size())
	var top := 0.0001
	for v in x:
		top = maxf(top, absf(v))
	var drive: float = how["drive"]
	var high := 1.0 - exp(-TAU * float(how["hp_hz"]) / RATE)
	var low := 1.0 - exp(-TAU * float(how["lp_hz"]) / RATE)
	var h1 := 0.0
	var h2 := 0.0
	var l1 := 0.0
	var l2 := 0.0
	for i in range(x.size()):
		var v := x[i]
		if drive > 0.0:
			v = tanh(v / top * (1.0 + drive)) / tanh(1.0 + drive) * top
		if how["hp_hz"] > 20.0:
			h1 += high * (v - h1)
			v -= h1
			h2 += high * (v - h2)
			v -= h2
		if how["lp_hz"] < 20000.0:
			l1 += low * (v - l1)
			l2 += low * (l1 - l2)
			v = l2
		if not flat:
			v *= curve(how["env"], i / float(x.size()))
		out[late + i] = v * float(how["gain"])
	return out
static var types: Dictionary = TYPES.duplicate(true)
const TAKES: int = 4 ## Of the snap, made once; of each kind of pass, made as they are first heard.
static var _snaps: Array = []
static var _lock := Mutex.new() ## The takes below are shared; cracks are made on several threads.
static var _passes: Dictionary = {}

## `miss` and `length` come from GunshotAcoustics.crack. `ground_late` is how long after the wave itself its
## reflection off the ground arrives, `backs` are [seconds late, strength against the wave, miss] per object.
static func _make(miss: float, length: float, ground_late: float, backs: Array, rng: RandomNumberGenerator, type: String = "rifle", mach: float = 0.0,
		bore: float = 5.56) -> AudioStreamWAV:
	var t: Dictionary = types[type]
	var x := PackedFloat32Array()
	x.resize(int(SECONDS * RATE))
	var long := length * rng.randf_range(0.9, 1.12) # assumption: turbulent air never carries two alike
	var soft := clampf(miss / 40.0, 0.0, 1.0) # assumption: the shock front thickens on the way
	_wave(x, 0.0, long, 1.0, soft)
	var span: float = t["span"]
	for i in range(int(t["front"])): # the front arrives wrinkled, the wrinkles crowding and fading
		var late := 0.00005 + pow(rng.randf(), 1.6) * span
		_wave(x, late, long * rng.randf_range(0.6, 1.8), rng.randf_range(-0.75, 0.75) * (1.0 - 0.7 * late / span), soft)
	_wave(x, ground_late, long, GROUND_BACK * rng.randf_range(0.8, 1.1), minf(1.0, soft + 0.3))
	for b in backs:
		# Bark, leaves and brickwork are rough, so what comes back is smeared into several weaker waves
		for i in range(4):
			_wave(x, float(b[0]) + rng.randf_range(0.0, 0.0025), long * rng.randf_range(1.0, 2.2), float(b[1]) * rng.randf_range(-0.7, 0.9), 0.6)
	_wash(x, rng, t)
	warm()
	var top := _peak(x) # the plain crack sets the level of everything
	x = shape(x, "crack")
	var add: Array = []
	if mach > 1.0 and miss < tune["snap_m"]:
		add.append(shape(_snaps[rng.randi_range(0, TAKES - 1)], "snap"))
	if mach > 1.0 and miss < tune["whiz_m"]:
		add.append(shape(_pass(miss, mach, bore, rng), tail_of(bore)))
	return _wav(x, add, top)

static func tail_of(bore: float) -> String:
	return "whine" if bore >= float(tune["heavy_mm"]) else "whiz"

static func _whiz_alone(miss: float, mach: float, bore: float, rng: RandomNumberGenerator) -> AudioStreamWAV:
	var x := _pass(miss, mach, bore, rng)
	return _wav(shape(x, tail_of(bore)).duplicate(), [], _peak(x))

static func _peak(x: PackedFloat32Array) -> float:
	var top := 0.0001
	for s in x:
		top = maxf(top, absf(s))
	return top

static func _retune() -> void:
	_snaps.clear()
	_passes.clear()

static func _warm() -> void:
	if not _snaps.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 2900
	for i in range(TAKES):
		_snaps.append(_snap(rng))

## The sound of a pass this near, this fast and this big. The same pass gives the same pitch and length; only
## the grain of the noise differs, between a few takes of it.
static func _pass(miss: float, mach: float, bore: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var near := clampi(roundi(log(maxf(miss, 0.5)) / log(2.0) * 2.0), -2, 6) # half a metre to 8
	var fast := clampi(roundi(mach * 10.0), 5, 40)
	if fast == 10: # doppler() has no answer at the speed of sound itself
		fast = 9 if mach < 1.0 else 11
	var key := "%d %d %d" % [near, fast, roundi(bore * 10.0)]
	if not _passes.has(key):
		_passes[key] = []
	var takes: Array = _passes[key]
	if takes.size() < TAKES:
		takes.append(_whiz(rng, tail_of(bore) + "_", pow(2.0, near / 2.0), fast / 10.0, bore))
		return takes.back()
	return takes[rng.randi_range(0, TAKES - 1)]

## Hz heard `after` seconds behind the crack (or, slower than sound, from when the closest point is heard), from a bullet at `mach` passing `miss` metres off that gives off
## `hz`. With x along the path in units of the miss, sound gets here at x / mach + sqrt(1 + x²) and is shifted
## by 1 + mach x / sqrt(1 + x²), which is nothing at the crack and settles at 1 + mach.
static func doppler(after: float, miss: float, mach: float, hz: float) -> float:
	var a := 1.0 - 1.0 / (mach * mach)
	var when := after * 343.0 / miss + (sqrt(a) if mach > 1.0 else 1.0)
	var x := (-when / mach + sqrt(maxf(0.0, when * when - a))) / a
	return hz / maxf(0.05, 1.0 + mach * x / sqrt(1.0 + x * x))

## A whip-like click, bright because the low half of the noise is taken out.
static func _snap(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(0.012 * RATE))
	var edge := int(0.0009 * RATE)
	var was := rng.randf_range(-1.0, 1.0)
	for i in range(out.size()):
		var now := rng.randf_range(-1.0, 1.0)
		out[i] = (now - was) * exp(-i / (float(tune["snap_ms"]) * 0.001 * RATE))
		if i < edge:
			out[i] += lerpf(2.0, -2.0, i / float(edge - 1))
		was = now
	return _to_peak(out, float(tune["snap_peak"]))

## Noise through a narrow band that follows the pass down; `tone` mixes in a fluttering whistle. A wider round
## sounds lower, assumption: by the square root of the width, so that big ones stay well above a rumble.
static func _whiz(rng: RandomNumberGenerator, how: String, miss: float, mach: float, bore: float) -> PackedFloat32Array:
	var sec: float = clampf(0.18 + 0.02 * miss, 0.2, 0.45) * float(tune[how + "long"])
	var tone: float = tune[how + "tone"]
	var hz: float = float(tune["wake_hz"]) * float(tune[how + "note"]) * sqrt(5.56 / bore) * mach / 2.7
	var spin := float(tune["flutter_hz"]) * mach / 2.7 # the flutter, assumption
	var lead: float = 0.0 if mach > 1.0 else sec * 0.4 # a slow one is heard coming
	var body := PackedFloat32Array()
	var freq := PackedFloat32Array()
	body.resize(int(sec * RATE))
	freq.resize(body.size())
	var bend: Array = layers[how.trim_suffix("_")]["pitch"]
	var low := 0.0
	var band := 0.0
	for i in range(body.size()):
		if i % 32 == 0:
			freq[i] = clampf(doppler(i / RATE - lead, miss * float(tune["stretch"]), mach, hz), 250.0, RATE / 7.0)
		else:
			freq[i] = freq[i - 1]
		var f := 2.0 * sin(PI * clampf(freq[i] * curve(bend, i / float(body.size())), 60.0, RATE / 7.0) / RATE)
		low += f * band
		var high := rng.randf_range(-1.0, 1.0) - low - band / float(tune[how + "q"])
		band += f * high
		body[i] = band
	body = _to_peak(body, 1.0)
	var phase := 0.0
	var late := int(float(tune[how + "late_ms"]) * 0.001 * RATE)
	var out := PackedFloat32Array()
	out.resize(late + body.size())
	for i in range(body.size()):
		var time := i / RATE
		phase += TAU * freq[i] * curve(bend, i / float(body.size())) * 0.8 / RATE
		var whistle := sin(phase + 0.6 * sin(TAU * spin * time)) * (0.7 + 0.3 * sin(TAU * spin * 0.57 * time))
		var env := minf(1.0, time / 0.012) * exp(-absf(time - lead) / (sec * 0.3)) * minf(1.0, (sec - time) / 0.02)
		out[late + i] = lerpf(body[i], whistle, tone) * env
	return _to_peak(out, float(tune[how + "peak"]))

static func _to_peak(x: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var top := 0.0001
	for s in x:
		top = maxf(top, absf(s))
	for i in range(x.size()):
		x[i] *= peak / top
	return x

## The unbroken part of the sound: smoothed noise, loud for an instant and then rolling away. Separate little
## waves here sounded like broken digital audio. Last, the whole crack is rounded over neighbouring samples.
static func _wash(x: PackedFloat32Array, rng: RandomNumberGenerator, t: Dictionary) -> void:
	if _noise.is_empty():
		_noise = _make_noise()
	var from := rng.randi_range(0, _noise.size() - x.size() - 1)
	var tail: float = t["tail"]
	var snap: float = t["snap"]
	var near: float = t["roll"]
	var far: float = near * 0.2
	var snap_keep := exp(-1.0 / (0.0025 * RATE))
	var near_keep := exp(-1.0 / (tail * RATE))
	var far_keep := exp(-1.0 / (tail * 4.0 * RATE))
	var was := 0.0
	var last := x.size() - 1
	for i in range(x.size()):
		var here := x[i] + _noise[from + i] * (snap + near + far) * minf(1.0, i / 8.0)
		x[i] = 0.25 * was + 0.5 * here + 0.25 * (x[i + 1] if i < last else 0.0)
		was = here
		snap *= snap_keep
		near *= near_keep
		far *= far_keep

## A second and more of soft noise without rumble, made once; each crack takes its own stretch of it.
static func _make_noise() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 343
	var out := PackedFloat32Array()
	out.resize(65536)
	var soft := 0.0
	var softer := 0.0
	var low := 0.0
	for i in range(out.size()):
		soft += 0.55 * (rng.randf_range(-1.0, 1.0) - soft)
		softer += 0.55 * (soft - softer)
		low += 0.06 * (softer - low)
		out[i] = softer - low
	return out

## One N-shaped wave: a jump up, a straight fall as far below, a jump back. Each sample gets the average of
## the wave over its own time, so a wave of a few samples does not alias. `soft` rounds it off.
static func _wave(x: PackedFloat32Array, at: float, long: float, much: float, soft: float) -> void:
	var from := at * RATE
	var wide := maxf(long * RATE, 1.5)
	var first := int(from)
	var last := mini(int(from + wide) + 1, x.size() - 1)
	if first < 0 or first >= x.size():
		return
	var smooth := 1.0 - 0.75 * soft
	var now := 0.0
	var i := first
	while i <= last or (absf(now) > 0.004 and i < x.size()):
		var a := clampf(float(i) - from, 0.0, wide)
		var b := clampf(float(i + 1) - from, 0.0, wide)
		var here := (b - b * b / wide) - (a - a * a / wide)
		now += smooth * (here - now)
		x[i] += now * much
		i += 1

## The crack sets the level. What is added on top is clipped where it goes over, so the crack stays as loud.
static func _wav(x: PackedFloat32Array, add: Array, top: float) -> AudioStreamWAV:
	var scale := 30000.0 / top
	for layer in add:
		if x.size() < layer.size():
			x.resize(layer.size())
		for i in range(layer.size()):
			x[i] += layer[i] * top
	var data := PackedByteArray()
	data.resize(x.size() * 2)
	for i in range(x.size()):
		data.encode_s16(i * 2, clampi(int(x[i] * scale), -32767, 32767))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(RATE)
	w.data = data
	return w

static func make(miss: float, length: float, ground_late: float, backs: Array, rng: RandomNumberGenerator, type: String = "rifle", mach: float = 0.0,
		bore: float = 5.56) -> AudioStreamWAV:
	_lock.lock()
	var out := _make(miss, length, ground_late, backs, rng, type, mach, bore)
	_lock.unlock()
	return out

## The pass with no crack: a bullet slower than sound, or heard from outside its cone.
static func whiz(miss: float, mach: float, bore: float, rng: RandomNumberGenerator) -> AudioStreamWAV:
	_lock.lock()
	var out := _whiz_alone(miss, mach, bore, rng)
	_lock.unlock()
	return out

## Drops what was made ahead, after `tune` or `layers` was changed.
static func retune() -> void:
	_lock.lock()
	_snaps.clear()
	_passes.clear()
	_lock.unlock()

## Makes the snaps ahead of the first shot.
static func warm() -> void:
	_lock.lock()
	_warm()
	_lock.unlock()
