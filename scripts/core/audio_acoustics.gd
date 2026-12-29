extends Node
## Physically grounded distant acoustic event queue (~343 m/s speed of sound).
## Simulates delayed artillery booms, distant Tier 2 rumble, and dugout occlusion.

const SPEED_OF_SOUND_MPS: float = 343.0
const CRACK_REACH_M: float = 40.0 # assumption: beyond this the crack is lost in the noise of the fight
const CRACK_MIN_PATH_M: float = 10.0 # nearer the muzzle, crack and report are one sound

signal sound_event_arrived(event: Dictionary)

var _pending_events: Array[Dictionary] = []
var _interior_occlusion: bool = true
var _listener_position: Vector3 = Vector3.ZERO
var _ambient_timer: float = 4.0

func _process(frame_delta: float) -> void:
	# Sound travels on the simulation's clock, so it waits while the Map Table is paused (D4).
	var delta := frame_delta * GameState.time_speed
	if delta <= 0.0 or SectorSim.stands_still():
		return
	# With a theatre around it the sector hears its real neighbours; on its own it gets a stand-in rumble
	_ambient_timer -= delta
	if _ambient_timer <= 0.0 and SectorSim.theatre == null:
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

func _ready() -> void:
	# Sounds still on their way belong to the ground they were made on, not to the next one
	SectorSim.sector_changed.connect(func(_id: String) -> void: _pending_events.clear())

func set_listener_position(pos: Vector3) -> void:
	_listener_position = pos

func set_interior_occlusion(is_inside: bool) -> void:
	_interior_occlusion = is_inside

func queue_world_sound(kind: String, world_pos: Vector3, base_intensity: float = 1.0) -> void:
	var dist := _listener_position.distance_to(world_pos)
	_queue(kind, world_pos, dist, dist / SPEED_OF_SOUND_MPS, base_intensity)

## Close supersonic rounds crack before the report of the rifle arrives (docs/05).
func queue_bullet_crack(from: Vector3, to: Vector3, speed_mps: float, rounds: int) -> void:
	var heard := bullet_crack(from, to, speed_mps, _listener_position)
	if not heard.is_empty() and float(heard["miss_m"]) <= CRACK_REACH_M:
		_queue("crack_burst" if rounds > 1 else "crack", heard["source"], heard["miss_m"], heard["delay_sec"], 1.0 / (1.0 + float(heard["miss_m"]) * 0.08))

## Where on its path a round was when it made the crack the listener hears, and when that arrives.
## With M = v/c, a round passing at distance d is heard from d / sqrt(M^2 - 1) before its closest
## point, at (along + d * sqrt(M^2 - 1)) / v after firing. Empty when no crack reaches the listener.
## assumption: the round keeps its muzzle velocity.
static func bullet_crack(from: Vector3, to: Vector3, speed_mps: float, listener: Vector3) -> Dictionary:
	var mach := speed_mps / SPEED_OF_SOUND_MPS
	if mach <= 1.0:
		return {}
	var dir := (to - from).normalized()
	var along := (listener - from).dot(dir)
	var miss := listener.distance_to(from + dir * along)
	var root := sqrt(mach * mach - 1.0)
	var source := along - miss / root
	if source < CRACK_MIN_PATH_M or source > from.distance_to(to):
		return {}
	return {"source": from + dir * source, "miss_m": miss, "delay_sec": (along + miss * root) / speed_mps}

func _queue(kind: String, world_pos: Vector3, dist: float, delay_sec: float, base_intensity: float) -> void:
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
