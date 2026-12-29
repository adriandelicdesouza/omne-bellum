class_name AcousticVisualizer
extends Node
## Synthesizes a subtle low-frequency distant artillery thump via AudioStreamGenerator
## so the vertical slice immediately demonstrates delayed distant acoustics with zero .wav assets.
## Each boom runs through a low-pass at the event's cutoff, so distance and the dugout muffle it (D14).

const MIX_RATE: float = 22050.0

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _boom_env: float = 0.0
var _boom_phase: float = 0.0
var _boom_freq: float = 52.0
var _lowpass_alpha: float = 1.0
var _lowpass_state: float = 0.0

func _ready() -> void:
	_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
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
	_lowpass_alpha = lowpass_alpha(float(ev.get("lowpass_hz", 16000.0)))

## Smoothing factor of a one-pole (6 dB/octave) low-pass: a = 1 - e^(-2*pi*fc/fs).
## The cutoff is held below the 11025 Hz Nyquist limit of this generator.
static func lowpass_alpha(cutoff_hz: float) -> float:
	return 1.0 - exp(-TAU * clampf(cutoff_hz, 20.0, MIX_RATE * 0.45) / MIX_RATE)

func filter_sample(raw: float) -> float:
	_lowpass_state += _lowpass_alpha * (raw - _lowpass_state)
	return _lowpass_state

func next_boom_sample() -> float:
	if _boom_env <= 0.001:
		_lowpass_state = 0.0
		return 0.0
	_boom_phase += _boom_freq / MIX_RATE
	var raw := (sin(_boom_phase * TAU) * 0.7 + randf_range(-0.3, 0.3)) * _boom_env
	_boom_env *= 0.99945
	return filter_sample(raw)

func _process(delta: float) -> void:
	if _playback == null:
		return
	for i in range(_playback.get_frames_available()):
		var sample := next_boom_sample()
		_playback.push_frame(Vector2(sample, sample))
	# Avoid unused warning
	var _d := delta
