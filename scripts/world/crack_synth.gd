class_name CrackSynth
extends RefCounted
## Builds the sound of one bullet's crack, sample by sample, from what GunshotAcoustics says of it and from
## what stands around the listener. No recording is played or pitched: a longer wave from further off, the
## ground's answer and the returns from trees and walls all come out of the geometry, new for every shot.

const RATE: float = 44100.0
const SECONDS: float = 0.4
const GROUND_BACK: float = 0.6 ## assumption: what flat ground sends back of a pressure wave
const GRAINS: int = 140 ## assumption: small returns off grass, stones and uneven ground

## `miss` and `length` come from GunshotAcoustics.crack. `ground_late` is how long after the wave itself its
## reflection off the ground arrives, `backs` are [seconds late, strength against the wave, miss] per object.
static func make(miss: float, length: float, ground_late: float, backs: Array, rng: RandomNumberGenerator) -> AudioStreamWAV:
	var x := PackedFloat32Array()
	x.resize(int(SECONDS * RATE))
	var long := length * rng.randf_range(0.9, 1.12) # assumption: turbulent air never carries two alike
	var soft := clampf(miss / 40.0, 0.0, 1.0) # assumption: the shock front thickens on the way
	_wave(x, 0.0, long, 1.0, soft)
	for i in range(3): # the front arrives wrinkled
		_wave(x, rng.randf_range(0.00005, 0.0011), long * rng.randf_range(0.7, 1.3), rng.randf_range(-0.18, 0.3), soft)
	_wave(x, ground_late, long, GROUND_BACK * rng.randf_range(0.8, 1.1), minf(1.0, soft + 0.3))
	for b in backs:
		# Bark, leaves and brickwork are rough, so what comes back is smeared into several weaker waves
		for i in range(4):
			_wave(x, float(b[0]) + rng.randf_range(0.0, 0.0025), long * rng.randf_range(1.0, 2.2), float(b[1]) * rng.randf_range(-0.7, 0.9), 0.6)
	for i in range(GRAINS):
		var late := 0.0008 + pow(rng.randf(), 2.0) * (SECONDS - 0.05)
		_wave(x, late, long * rng.randf_range(0.8, 3.0), rng.randf_range(-1.0, 1.0) * 0.16 / (1.0 + late * 18.0), rng.randf_range(0.3, 0.9))
	return _wav(x)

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
