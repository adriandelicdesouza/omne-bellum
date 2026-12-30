class_name CrackSynth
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

const SMACK: float = 1.6 ## assumption: the body of the blow, a few milliseconds of rough air that the ear reads as force
const DRIVE: float = 3.5 ## assumption: how hard the first milliseconds are squeezed, so that they carry, not only spike
const DRIVEN_SEC: float = 0.008
## The land's answer even where nothing stands near: [earliest, latest, strength] seconds after the front, from
## the next fold, hedge or wood. assumption: times and strengths, after the echoes in a recorded crack.
const SLAPS: Array = [[0.028, 0.055, 0.34], [0.075, 0.130, 0.24], [0.160, 0.290, 0.17]]
static var _noise := PackedFloat32Array()

## `miss` and `length` come from GunshotAcoustics.crack. `ground_late` is how long after the wave itself its
## reflection off the ground arrives, `backs` are [seconds late, strength against the wave, miss] per object.
static func make(miss: float, length: float, ground_late: float, backs: Array, rng: RandomNumberGenerator, type: String = "rifle") -> AudioStreamWAV:
	var t: Dictionary = TYPES[type]
	var slaps: Array = SLAPS.map(func(s: Array) -> Array: return [rng.randf_range(s[0], s[1]), float(s[2]) * rng.randf_range(0.75, 1.2)])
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
	_smack(x, miss, rng)
	_drive(x)
	_slaps(x, slaps, t)
	return _wav(x)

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

## The blow itself: fuller the closer the bullet went.
static func _smack(x: PackedFloat32Array, miss: float, rng: RandomNumberGenerator) -> void:
	var from := rng.randi_range(0, _noise.size() - 1024)
	var much := SMACK * lerpf(1.0, 0.45, clampf(miss / 20.0, 0.0, 1.0))
	var keep := exp(-1.0 / (0.0028 * RATE))
	for i in range(1024):
		x[i] += _noise[from + i] * much * minf(1.0, i / 4.0)
		much *= keep

## The first milliseconds again, later, weaker and duller each time, smeared as rough ground and leaves would.
static func _slaps(x: PackedFloat32Array, slaps: Array, t: Dictionary) -> void:
	var head := x.slice(0, int(0.006 * RATE))
	var bigger: float = 1.0 + float(t["roll"]) * 6.0
	var spread := int(0.004 * RATE)
	var smeared := PackedFloat32Array()
	smeared.resize(head.size() + spread * 3)
	for i in range(head.size()):
		smeared[i] += head[i]
		smeared[i + spread] += head[i] * 0.6
		smeared[i + spread * 2 + 7] += head[i] * 0.6
	var dull := 0.55
	for s in slaps:
		var soft := 0.0
		var from := int(float(s[0]) * RATE)
		var much: float = float(s[1]) * bigger
		for i in range(mini(smeared.size(), x.size() - from)):
			soft += dull * (smeared[i] - soft)
			x[from + i] += soft * much
		dull *= 0.62

## Squeezes the front: the peak stays where it is and everything just under it comes up to meet it. What follows
## is left alone, so the tail does not turn into hiss.
static func _drive(x: PackedFloat32Array) -> void:
	var full := int(DRIVEN_SEC * RATE)
	var top := 0.0001
	for i in range(full * 2): # the wave and its wrinkles are here, and nothing later comes near them
		top = maxf(top, absf(x[i]))
	var norm := tanh(DRIVE)
	for i in range(full * 2):
		var held := tanh(DRIVE * x[i] / top) / norm * top
		x[i] = lerpf(held, x[i], clampf(float(i - full) / full, 0.0, 1.0))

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

static func _wav(x: PackedFloat32Array) -> AudioStreamWAV:
	var top := 0.0001
	for s in x:
		top = maxf(top, absf(s))
	var scale := 30000.0 / top
	var data := PackedByteArray()
	data.resize(x.size() * 2)
	for i in range(x.size()):
		data.encode_s16(i * 2, int(x[i] * scale))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(RATE)
	w.data = data
	return w
