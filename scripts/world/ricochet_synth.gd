class_name RicochetSynth
extends RefCounted
## The whirr of something small and misshapen flying off end over end: a round that has glanced off, or a
## fragment. Built for each one from its speed, so no two are alike. A tumbling slug chops the air at its
## own turning rate, the note it makes is carried down as it slows, and air noise rides on it.
## assumption: every figure here, set by ear-free judgement; no measurement of a ricochet was found.

const RATE: float = 22050.0

## `speed` in metres a second sets the note; `small` is a fragment: shorter, rougher and higher.
static func make(speed: float, small: bool, rng: RandomNumberGenerator) -> AudioStreamWAV:
	var seconds := rng.randf_range(0.18, 0.35) if small else rng.randf_range(0.5, 0.95)
	var note := clampf(speed, 120.0, 700.0) * rng.randf_range(4.0, 7.0) * (1.4 if small else 1.0)
	var ends := note * rng.randf_range(0.35, 0.55)
	var turns := rng.randf_range(35.0, 110.0)
	var rough := 0.55 if small else 0.22
	var x := PackedFloat32Array()
	x.resize(int(seconds * RATE))
	var phase := 0.0
	var chop := rng.randf() * TAU
	var hiss := 0.0
	var wander := 0.0
	for i in range(x.size()):
		var t := i / RATE
		var k := t / seconds
		wander += 0.002 * (rng.randf_range(-1.0, 1.0) - wander)
		phase += TAU * lerpf(note, ends, sqrt(k)) * (1.0 + wander * 1.5) / RATE
		chop += TAU * turns * (1.0 - 0.4 * k) / RATE
		hiss += 0.35 * (rng.randf_range(-1.0, 1.0) - hiss)
		var blade := 0.55 + 0.45 * sin(chop)
		var env := minf(1.0, t / 0.008) * (1.0 - k) * (1.0 - k)
		x[i] = (sin(phase) + 0.3 * sin(2.01 * phase) * blade + hiss * rough * 2.0) * blade * env
	var data := PackedByteArray()
	data.resize(x.size() * 2)
	for i in range(x.size()):
		data.encode_s16(i * 2, int(clampf(x[i] * 0.5, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(RATE)
	w.data = data
	return w
