class_name BaOffline
extends RefCounted
## The same events and renders as the game, mixed to a stereo file instead of played: for comparisons,
## samples and tests.

## `listener` gives ear place and facing. Returns a stereo AudioStreamWAV, or null for silence.
static func mix(shots: Array, listener: Transform3D, scene: BaScene, air: BaAtmosphere, settings: Dictionary = {}) -> AudioStreamWAV:
	var parts: Array = []
	var seed_value: int = settings.get("seed", 7)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	seed(seed_value)
	BaCrack.retune() # or the second of two identical runs would draw other takes
	BaEngine.preload_sources()
	var end := 0
	for shot: Dictionary in shots:
		for event: Dictionary in BaSolver.solve(shot, listener.origin, scene, air):
			if (settings.get("muted", []) as Array).has(event["kind"]):
				continue
			var s := settings.duplicate()
			s["seed"] = rng.randi()
			s["lod"] = event["lod"]
			var made := BaRender.render(event, s)
			var x: PackedFloat32Array = made["samples"]
			if x.is_empty():
				continue
			var gain := db_to_linear(made["gain_db"])
			var off: Vector3 = (event["at"] as Vector3) - listener.origin
			var start := int((float(event["delay"]) + float(shot.get("at_s", 0.0))) * BaDsp.RATE)
			if int(event["lod"]) == 0 and off.length() >= 1.5 and not event.get("own", false):
				var local: Vector3 = listener.basis.inverse() * off
				var lr := BaDsp.binaural(x, atan2(local.x, -local.z))
				parts.append([start, lr[0], lr[1], gain])
			else:
				var side := 0.0 if off.length() < 1.5 or event.get("own", false) else clampf(off.normalized().dot(listener.basis.x), -1.0, 1.0) * 0.8
				parts.append([start, x, x, gain * sqrt(0.5 * (1.0 - side)), gain * sqrt(0.5 * (1.0 + side))])
			end = maxi(end, start + x.size())
	if parts.is_empty():
		return null
	var left := PackedFloat32Array()
	var right := PackedFloat32Array()
	left.resize(end)
	right.resize(end)
	var scale := 1.414 * float(settings.get("master", 0.9))
	for p: Array in parts:
		var xl: PackedFloat32Array = p[1]
		var xr: PackedFloat32Array = p[2]
		var start: int = p[0]
		var gl: float = p[3] * scale
		var gr: float = (p[4] if p.size() > 4 else p[3]) * scale
		for i in range(xl.size()):
			left[start + i] += xl[i] * gl
			right[start + i] += xr[i] * gr
	return stereo(left, right)

## Soft-limits what goes over, as the game's limiter would.
static func stereo(left: PackedFloat32Array, right: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(left.size() * 4)
	for i in range(left.size()):
		data.encode_s16(i * 4, clampi(int(_limit(left[i]) * 32767.0), -32767, 32767))
		data.encode_s16(i * 4 + 2, clampi(int(_limit(right[i]) * 32767.0), -32767, 32767))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(BaDsp.RATE)
	w.stereo = true
	w.data = data
	return w

static func _limit(v: float) -> float:
	return v if absf(v) < 0.8 else signf(v) * (0.8 + 0.2 * tanh((absf(v) - 0.8) / 0.2))
