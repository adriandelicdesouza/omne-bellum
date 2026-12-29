extends Node
## Physically grounded distant acoustic event queue (~343 m/s speed of sound).
## Simulates delayed artillery booms, distant Tier 2 rumble, and dugout occlusion.

const SPEED_OF_SOUND_MPS: float = 343.0

signal sound_event_arrived(event: Dictionary)

var _pending_events: Array[Dictionary] = []
var _interior_occlusion: bool = true
var _listener_position: Vector3 = Vector3.ZERO
var _ambient_timer: float = 4.0

func _process(delta: float) -> void:
	# Ambient distant frontline artillery/firefight rumble for vertical slice mood
	_ambient_timer -= delta
	if _ambient_timer <= 0.0:
		_ambient_timer = randf_range(7.0, 18.0)
		var fake_front_pos := Vector3(randf_range(450.0, 1400.0), 0.0, randf_range(-600.0, 600.0))
		queue_world_sound("distant_artillery", fake_front_pos, 1.0)

	if _pending_events.is_empty():
		return

	var remaining: Array[Dictionary] = []
	for ev in _pending_events:
		ev["delay_remaining"] -= delta
		if ev["delay_remaining"] <= 0.0:
			sound_event_arrived.emit(ev)
		else:
			remaining.append(ev)
	_pending_events = remaining

func set_listener_position(pos: Vector3) -> void:
	_listener_position = pos

func set_interior_occlusion(is_inside: bool) -> void:
	_interior_occlusion = is_inside

func queue_world_sound(kind: String, world_pos: Vector3, base_intensity: float = 1.0) -> void:
	var dist := _listener_position.distance_to(world_pos)
	var delay_sec := dist / SPEED_OF_SOUND_MPS
	var distance_gain := clampf(base_intensity / (1.0 + dist * 0.0025), 0.03, 1.0)
	var lowpass_hz := clampf(16000.0 / (1.0 + dist * 0.008), 320.0, 16000.0)
	if _interior_occlusion:
		lowpass_hz = minf(lowpass_hz, 650.0)
		distance_gain *= 0.65

	_pending_events.append({
		"kind": kind,
		"world_pos": world_pos,
		"distance_m": dist,
		"delay_remaining": delay_sec,
		"gain": distance_gain,
		"lowpass_hz": lowpass_hz,
		"occluded": _interior_occlusion
	})
