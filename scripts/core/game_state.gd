extends Node
## Global state & non-negotiable time-speed contract for Omne Bellum.

signal mode_changed(new_mode: Mode)
signal time_speed_changed(new_speed: float)
signal sim_clock_updated(day: int, hour: float)
signal indoor_state_changed(is_inside_hq: bool)
signal radio_message_added(entry: Dictionary)

enum Mode {
	HQ_ON_FOOT,
	MAP_TABLE,
	RADIO_DESK,
	BUNK,
	FIELD_PERSONA,
	LOGISTICS_BOARD,
	PERSONNEL_DESK
}

## Campaign clock seconds per sector-simulation second (1 real min = 15 in-game min at 1x).
## SectorSim.advance_rest() uses the same ratio so sleep and fast-forward cost the front the same.
const CLOCK_SEC_PER_SECTOR_SEC: float = 15.0

## Toggle defaults (configured at campaign start)
var offline_persistence: bool = false
var permadeath_enabled: bool = false
var human_layer_enabled: bool = true
var seasonal_drift_enabled: bool = false
var medical_realism_level: int = 1 # 0=Basic, 1=Standard, 2=Elaborate
var artillery_difficulty: int = 1  # 0=Assisted, 1=Semi-Diegetic, 2=Manual, 3=Full Sim

## Live state
var current_mode: Mode = Mode.HQ_ON_FOOT
var time_speed: float = 1.0
var is_inside_hq: bool = true
var sim_seconds: float = 7.0 * 3600.0 # Start at 07:00, just after sunrise on a wet autumn morning

## Stocks of the live sector, by kind of crate (see Stores). The two ammunition counters are shorthand.
var backline: Dictionary = Stores.START_REAR.duplicate()
var forward: Dictionary = Stores.START_FORWARD.duplicate()
var artillery_shell_crates: int = Stores.START_PIT_SHELLS # single rounds lying ready at the gun pit
var backline_ammo_crates: int:
	get: return backline["small_arms"]
	set(value): backline["small_arms"] = value
var forward_ammo_crates: int:
	get: return forward["small_arms"]
	set(value): forward["small_arms"] = value

var radio_queue: Array[Dictionary] = [
	{
		"id": "msg_01",
		"sender": "Alpha",
		"text": "Dug in along hedgerow line. Hearing distant movement to the east.",
		"priority": "ROUTINE",
		"grid": "F4"
	},
	{
		"id": "msg_02",
		"sender": "Forward Depot",
		"text": "Ammo stock low (12 crates). Requesting resupply convoy when road clears.",
		"priority": "LOGI",
		"grid": "E4"
	}
]

func _process(delta: float) -> void:
	if time_speed > 0.0 and not SectorSim.stands_still():
		sim_seconds += delta * time_speed * CLOCK_SEC_PER_SECTOR_SEC
		var day := int(sim_seconds / 86400.0) + 1
		var hour := fmod(sim_seconds / 3600.0, 24.0)
		sim_clock_updated.emit(day, hour)

func can_adjust_time_speed() -> bool:
	# Core rule: Time can ONLY be accelerated/paused at the Map Table or Bunk.
	return current_mode == Mode.MAP_TABLE or current_mode == Mode.BUNK

func set_mode(new_mode: Mode) -> void:
	if current_mode == new_mode:
		return
	current_mode = new_mode
	if not can_adjust_time_speed() and time_speed != 1.0:
		set_time_speed(1.0)
	mode_changed.emit(current_mode)

func set_time_speed(speed: float) -> void:
	if not can_adjust_time_speed():
		time_speed = 1.0
	else:
		time_speed = clampf(speed, 0.0, 8.0)
	time_speed_changed.emit(time_speed)

func set_inside_hq(inside: bool) -> void:
	if is_inside_hq == inside:
		return
	is_inside_hq = inside
	indoor_state_changed.emit(is_inside_hq)
	AudioAcoustics.set_interior_occlusion(inside)

func reset_stocks() -> void:
	backline = Stores.START_REAR.duplicate()
	forward = Stores.START_FORWARD.duplicate()
	artillery_shell_crates = Stores.START_PIT_SHELLS

func post_radio(sender: String, text: String, priority: String = "ROUTINE", grid: String = "C4") -> void:
	var entry := {
		"id": "msg_%d" % (radio_queue.size() + 1),
		"sender": sender,
		"text": text,
		"priority": priority,
		"grid": grid
	}
	radio_queue.push_front(entry)
	radio_message_added.emit(entry)

func get_formatted_clock() -> String:
	var day := int(sim_seconds / 86400.0) + 1
	var total_minutes := int(fmod(sim_seconds, 86400.0) / 60.0)
	var hour := total_minutes / 60
	var minute := total_minutes % 60
	return "Day %d  %02d:%02d" % [day, hour, minute]
