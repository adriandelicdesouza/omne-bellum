class_name AcousticVisualizer
extends Node
## Synthesizes a subtle low-frequency distant artillery thump via AudioStreamGenerator
## so the vertical slice immediately demonstrates delayed distant acoustics with zero .wav assets.

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _boom_env: float = 0.0
var _boom_phase: float = 0.0
var _boom_freq: float = 52.0

func _ready() -> void:
	_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.25
	_player.stream = gen
	_player.volume_db = -8.0
	add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback
	AudioAcoustics.sound_event_arrived.connect(_on_sound_arrived)

func _on_sound_arrived(ev: Dictionary) -> void:
	var gain := float(ev.get("gain", 0.3))
	_boom_env = clampf(gain * 0.9, 0.12, 0.85)
	_boom_freq = randf_range(38.0, 62.0)

func _process(delta: float) -> void:
	if _playback == null:
		return
	var frames := _playback.get_frames_available()
	var sr := 22050.0
	for i in range(frames):
		if _boom_env > 0.001:
			_boom_phase += _boom_freq / sr
			var sample := (sin(_boom_phase * TAU) * 0.7 + randf_range(-0.3, 0.3)) * _boom_env
			_playback.push_frame(Vector2(sample, sample))
			_boom_env *= 0.99945
		else:
			_playback.push_frame(Vector2.ZERO)
	# Avoid unused warning
	var _d := delta
