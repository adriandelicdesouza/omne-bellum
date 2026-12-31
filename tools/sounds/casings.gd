extends SceneTree
## An empty case on each sort of ground, made from the packed ring of one on a hard floor and the steps:
## OUT=folder godot --headless --path . --script res://tools/sounds/casings.gd, then pack.gd that folder.
var dsp
var rng := RandomNumberGenerator.new()
func _soft(x: PackedFloat32Array, hz: float, gain: float) -> PackedFloat32Array:
	return dsp.add(PackedFloat32Array(), x, gain, 0, hz)
func _head(x: PackedFloat32Array, sec: float, gain: float) -> PackedFloat32Array:
	var out := x.slice(0, mini(x.size(), int(sec * 44100)))
	var top: float = dsp.peak(out)
	for i in out.size():
		out[i] *= gain / top * minf(1.0, (out.size() - i) / 400.0)
	return out
func _initialize() -> void:
	dsp = load("res://addons/ballistic_audio/render/dsp.gd")
	dsp.sounds = "res://assets/sounds/"
	var out: String = OS.get_environment("OUT")
	for i in 4:
		var ring: PackedFloat32Array = dsp.takes("brass")[i]
		var sets := {
			# soil and grass: a dull tap, hardly any ring
			"brass_earth": dsp.add(_head(dsp.takes("step_field")[i], 0.07, 0.6), _soft(_head(ring, 0.05, 1.0), 2500.0, 0.35), 1.0),
			# mud: it goes in
			"brass_mud": dsp.add(_head(dsp.takes("step_mud")[i], 0.10, 0.7), _soft(_head(ring, 0.03, 1.0), 900.0, 0.2), 1.0),
			# snow: a short hiss
			"brass_snow": _soft(_head(dsp.takes("step_field")[i], 0.09, 0.4), 1800.0, 1.0),
			# boards: a knock and a short bright ring
			"brass_wood": dsp.add(_head(dsp.takes("hit_wood")[i], 0.05, 0.35), _soft(_head(ring, 0.25, 0.8), 6000.0, 1.0), 1.0),
		}
		for name: String in sets:
			var x: PackedFloat32Array = sets[name]
			var data := PackedByteArray()
			data.resize(x.size() * 2)
			for k in x.size():
				data.encode_s16(k * 2, int(clampf(x[k], -1.0, 1.0) * 32767.0))
			var wav := AudioStreamWAV.new()
			wav.format = AudioStreamWAV.FORMAT_16_BITS
			wav.mix_rate = 44100
			wav.data = data
			wav.save_to_wav(out.path_join("%s_%d.wav" % [name, i + 1]))
	quit()
