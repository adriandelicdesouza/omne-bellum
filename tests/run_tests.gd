extends SceneTree
## Headless authoritative invariant test runner for Omne Bellum.
## Run via: godot --headless --path . --script res://tests/run_tests.gd
## Never weaken D4 (time-speed), D5 (ship-off defaults), D8 (era schemas),
## D14 (speed-of-sound & occlusion), or D19 (GOAP planner/inspector) assertions.

var _failures: int = 0
var _assertions: int = 0
var _arrived_events: Array[Dictionary] = []

var _ran: bool = false

func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	print("=== Omne Bellum Headless Invariant Suite ===")
	_test_ship_off_defaults()
	_test_time_speed_contract()
	_test_acoustics_speed_of_sound_and_occlusion()
	_test_era_loader()
	_test_goap_planner_and_inspector()

	if _failures > 0:
		push_error("FAILED: %d/%d assertions failed." % [_failures, _assertions])
		quit(1)
		return true

	print("PASSED: %d/%d assertions green." % [_assertions, _assertions])
	quit(0)
	return true

func _check(condition: bool, label: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("Assertion failed: %s" % label)

func _test_ship_off_defaults() -> void:
	var gs: Node = root.get_node_or_null("GameState")
	_check(gs != null, "GameState autoload exists")
	if gs == null:
		return
	_check(gs.offline_persistence == false, "D5: offline_persistence ships false")
	_check(gs.permadeath_enabled == false, "D5: permadeath_enabled ships false")
	_check(gs.seasonal_drift_enabled == false, "D5: seasonal_drift_enabled ships false")

func _test_time_speed_contract() -> void:
	var gs: Node = root.get_node("GameState")
	gs.set_mode(gs.Mode.HQ_ON_FOOT)
	_check(is_equal_approx(gs.time_speed, 1.0), "D4: HQ_ON_FOOT starts at 1.0x")

	gs.set_time_speed(4.0)
	_check(is_equal_approx(gs.time_speed, 1.0), "D4: HQ_ON_FOOT blocks 4x acceleration")
	gs.set_time_speed(0.0)
	_check(is_equal_approx(gs.time_speed, 1.0), "D4: HQ_ON_FOOT blocks 0x pause")

	gs.set_mode(gs.Mode.RADIO_DESK)
	gs.set_time_speed(2.0)
	_check(is_equal_approx(gs.time_speed, 1.0), "D4: RADIO_DESK blocks 2x acceleration")

	gs.set_mode(gs.Mode.FIELD_PERSONA)
	gs.set_time_speed(4.0)
	_check(is_equal_approx(gs.time_speed, 1.0), "D4: FIELD_PERSONA blocks 4x acceleration")

	gs.set_mode(gs.Mode.MAP_TABLE)
	gs.set_time_speed(4.0)
	_check(is_equal_approx(gs.time_speed, 4.0), "D4: MAP_TABLE allows 4x speed")
	gs.set_time_speed(0.0)
	_check(is_equal_approx(gs.time_speed, 0.0), "D4: MAP_TABLE allows 0x pause")

	# Leaving MAP_TABLE back to HQ_ON_FOOT or FIELD_PERSONA must immediately clamp to 1.0x
	gs.set_time_speed(4.0)
	gs.set_mode(gs.Mode.FIELD_PERSONA)
	_check(is_equal_approx(gs.time_speed, 1.0), "D4: Leaving MAP_TABLE to FIELD_PERSONA snaps back to 1.0x")
	gs.set_mode(gs.Mode.HQ_ON_FOOT)

func _test_acoustics_speed_of_sound_and_occlusion() -> void:
	var ac: Node = root.get_node_or_null("AudioAcoustics")
	_check(ac != null, "AudioAcoustics autoload exists")
	if ac == null:
		return

	_arrived_events.clear()
	ac._pending_events.clear()
	ac._ambient_timer = 999.0
	ac.sound_event_arrived.connect(_on_test_sound_arrived)

	# Worked example: 686.0 m / 343.0 m/s == exact 2.0 s delay
	ac.set_listener_position(Vector3.ZERO)
	ac.set_interior_occlusion(false)
	ac.queue_world_sound("test_clear", Vector3(686.0, 0.0, 0.0), 1.0)

	ac.set_interior_occlusion(true)
	ac.queue_world_sound("test_muffled", Vector3(686.0, 0.0, 0.0), 1.0)

	_check(ac._pending_events.size() == 2, "D14: queued 2 pending acoustic events")
	var ev_clear: Dictionary = ac._pending_events[0]
	var ev_muffled: Dictionary = ac._pending_events[1]

	_check(is_equal_approx(float(ev_clear["delay_remaining"]), 2.0), "D14: 686 m propagates in 2.0 s at 343 m/s")
	_check(float(ev_muffled["lowpass_hz"]) <= 650.0, "D14: interior dugout caps lowpass <= 650 Hz")
	_check(float(ev_clear["lowpass_hz"]) > float(ev_muffled["lowpass_hz"]), "D14: exterior is brighter than occluded dugout")
	_check(is_equal_approx(float(ev_muffled["gain"]), float(ev_clear["gain"]) * 0.65), "D14: interior dugout attenuates gain by 0.65x")

	ac._process(1.5)
	_check(_arrived_events.is_empty(), "D14: sound has not arrived at 1.5 s (< 2.0 s)")
	ac._process(0.6)
	_check(_arrived_events.size() == 2, "D14: sound arrives after 2.1 s (> 2.0 s)")

	ac.sound_event_arrived.disconnect(_on_test_sound_arrived)

func _on_test_sound_arrived(ev: Dictionary) -> void:
	_arrived_events.append(ev)

func _test_era_loader() -> void:
	var el: Node = root.get_node_or_null("EraLoader")
	_check(el != null, "EraLoader autoload exists")
	if el == null:
		return

	_check(el.load_era_pack("res://schemas/era_pack_ww2.example.json"), "D8: WW2 era pack loads")
	_check(el.active_era.get("era_id") == "ww2_western_front", "D8: WW2 era_id matches")
	_check(is_equal_approx(el.get_comms_latency_sec(), 12.0), "D8: WW2 comms latency is 12.0 s")

	_check(el.load_era_pack("res://schemas/era_pack.example.json"), "D8: Ukraine modern era pack loads")
	_check(el.active_era.get("era_id") == "ukraine_modern", "D8: Ukraine modern era_id matches")
	_check(is_equal_approx(el.get_comms_latency_sec(), 2.0), "D8: Ukraine modern comms latency is 2.0 s")

	# Restore default slice pack
	el.load_era_pack("res://schemas/era_pack_ww2.example.json")

func _test_goap_planner_and_inspector() -> void:
	var agent_script := load("res://scripts/ai/goap_agent.gd")
	var agent: Node3D = agent_script.new()
	agent.unit_name = "Test-Alpha-1"
	agent.role = "Squad Leader"
	root.add_child(agent)

	agent.world_state["under_suppression"] = true
	agent._replan()
	_check(agent.active_goal == "SurviveSuppression", "D19: suppression triggers SurviveSuppression goal")

	agent.world_state["under_suppression"] = false
	agent.world_state["has_ammo"] = false
	agent._replan()
	_check(agent.active_goal == "ResupplySquad", "D19: ammo depletion triggers ResupplySquad goal")

	agent.world_state["has_ammo"] = true
	agent._replan()
	_check(agent.active_goal == "HoldSector", "D19: clear state returns to HoldSector")

	var summary: String = agent.get_debug_summary()
	_check(summary.contains("Test-Alpha-1") and summary.contains("HoldSector") and summary.contains("->"), "D19: GOAP inspector summary exposes unit, goal, and plan chain")

	agent.free()
