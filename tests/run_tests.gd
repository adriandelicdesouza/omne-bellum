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
	_test_all_scripts_and_scenes_compile()
	_test_ship_off_defaults()
	_test_time_speed_contract()
	_test_acoustics_speed_of_sound_and_occlusion()
	_test_era_loader()
	_test_goap_planner_and_inspector()
	_test_role_handoff_and_grace_window()
	_test_logistics_cargo_and_trench_excavation()
	_test_artillery_ballistics_and_symmetric_intel()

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

func _test_all_scripts_and_scenes_compile() -> void:
	var dirs: Array[String] = [
		"res://scripts/core",
		"res://scripts/ai",
		"res://scripts/hq",
		"res://scripts/world",
		"res://scripts/player",
		"res://scripts/ui"
	]
	for dpath in dirs:
		var da := DirAccess.open(dpath)
		_check(da != null, "Directory exists: " + dpath)
		if da == null:
			continue
		for fname in da.get_files():
			if fname.ends_with(".gd"):
				var full_path := dpath + "/" + fname
				var scr := load(full_path) as GDScript
				_check(scr != null and scr.can_instantiate(), "GDScript compiles cleanly: " + full_path)

	var main_packed := load("res://scenes/main.tscn") as PackedScene
	_check(main_packed != null, "Main scene loads cleanly")
	if main_packed != null:
		var inst := main_packed.instantiate()
		_check(inst != null, "Main scene instantiates cleanly")
		if inst != null:
			root.add_child(inst)
			inst.free()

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

func _test_role_handoff_and_grace_window() -> void:
	var gs: Node = root.get_node("GameState")
	var sim: Node = root.get_node_or_null("SectorSim")
	_check(sim != null, "SectorSim autoload exists")
	if sim == null:
		return

	sim.reset_vertical_slice_state()
	gs.set_mode(gs.Mode.MAP_TABLE)
	gs.set_time_speed(4.0)
	_check(is_equal_approx(gs.time_speed, 4.0), "Setup: Map Table at 4x before swap")

	# Swapping into field truck must lock mode to FIELD_PERSONA and clamp speed to 1.0x (D3, D4)
	_check(sim.swap_to_entity("logi_truck_1"), "D3: swap into logi_truck_1 succeeds")
	_check(gs.current_mode == gs.Mode.FIELD_PERSONA, "D3: swap enters FIELD_PERSONA")
	_check(is_equal_approx(gs.time_speed, 1.0), "D4: swap into field unit clamps time_speed to 1.0x")

	# Returning to HQ must grant 5.0 s Hold/Resume grace window before AI drives off (D3)
	sim.set_standing_logistics_order(true, 40)
	_check(sim.return_to_hq(), "D3: return_to_hq succeeds")
	var truck: Dictionary = sim.get_entity("logi_truck_1")
	_check(String(truck.get("controller")) == "AI", "D3: outgoing truck returns to AI controller")
	_check(is_equal_approx(float(truck.get("handoff_grace_sec")), 5.0), "D3: 5.0 s handoff grace initialized")

	var start_pos: Vector3 = truck["pos"]
	sim.step_simulation(3.0)
	_check((truck["pos"] as Vector3).is_equal_approx(start_pos), "D3: AI truck holds position during 5 s grace window (t=3 s)")
	_check(is_equal_approx(float(truck.get("handoff_grace_sec")), 2.0), "D3: 2.0 s grace remaining after 3.0 s")

	sim.step_simulation(3.0)
	_check((truck["pos"] as Vector3).x < start_pos.x, "D11: AI truck resumes driving west toward Backline Depot after grace expires")

func _test_logistics_cargo_and_trench_excavation() -> void:
	var gs: Node = root.get_node("GameState")
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	gs.backline_ammo_crates = 60
	gs.forward_ammo_crates = 12

	# Manual cargo load at Backline (-18, 1.1, -6) and unload at Forward (34, 1.1, -6)
	sim.sync_entity_transform("logi_truck_1", sim.BACKLINE_DEPOT_POS, 0.0)
	sim.transfer_truck_cargo("logi_truck_1")
	_check(gs.backline_ammo_crates == 50, "D11: loading 10 crates deducts Backline stock (60 -> 50)")
	_check(int(sim.get_entity("logi_truck_1")["cargo_crates"]) == 10, "D10: truck persistent record holds 10 crates")

	sim.sync_entity_transform("logi_truck_1", sim.FORWARD_DEPOT_POS, 0.0)
	sim.transfer_truck_cargo("logi_truck_1")
	_check(int(sim.get_entity("logi_truck_1")["cargo_crates"]) == 0, "D11: unloading clears truck bed")
	_check(gs.forward_ammo_crates == 22, "D11: unloading adds 10 crates to Forward Depot (12 -> 22)")

	# Trench excavation math: 2 friendly soldiers within 7.5 m dig at 2 * 0.08 = 0.16 /s -> 6.25 s total
	sim.place_trench_blueprint("ridge_center", "Center sunken cut", Vector3(44.5, 0.0, 0.0), 9.0)
	sim.step_simulation(3.125)
	var bp: Dictionary = sim.trenches["ridge_center"]
	_check(is_equal_approx(float(bp["progress"]), 0.5), "D17: 2 diggers reach 50% excavation in 3.125 s")
	_check(bool(bp["excavated"]) == false, "D17: blueprint not yet marked excavated at 50%")

	sim.step_simulation(3.125)
	_check(bool(bp["excavated"]) == true, "D17: trench completes excavation at 6.25 s")

func _test_artillery_ballistics_and_symmetric_intel() -> void:
	var gs: Node = root.get_node("GameState")
	var el: Node = root.get_node("EraLoader")
	var sim: Node = root.get_node("SectorSim")
	el.load_era_pack("res://schemas/era_pack_ww2.example.json")
	sim.reset_vertical_slice_state()
	gs.artillery_shell_crates = 5

	# Gun at (20, 0.85, 8): Azimuth 090° (due East +X), Range 360 m -> impact (380, 0, 8), TOF = 360 / 180 = 2.0 s
	var gun: Dictionary = sim.get_entity("gun_105mm_1")
	gun["azimuth_deg"] = 90.0
	gun["range_m"] = 360.0
	var expected_impact := Vector3(380.0, 0.0, 8.0)
	_check(sim.compute_gun_impact_point("gun_105mm_1").is_equal_approx(expected_impact), "D17: 090° bearing at 360 m lands due East at (380, 0, 8)")

	sim.load_gun_shell("gun_105mm_1")
	_check(gs.artillery_shell_crates == 4, "D11: loading 105mm gun consumes 1 physical shell (5 -> 4)")
	sim.fire_gun("gun_105mm_1")
	sim.step_simulation(1.5)
	_check(sim.craters.is_empty(), "D17: 105mm shell still in flight at 1.5 s (< 2.0 s TOF)")
	sim.step_simulation(0.6)
	_check(sim.craters.size() == 1, "D10/D17: persistent crater recorded after 2.1 s")
	_check((sim.craters[0]["pos"] as Vector3).is_equal_approx(expected_impact), "D17: crater recorded at exact ballistic impact point")

	# Symmetric fog-of-war (D12): at spawn (45.4 m > 40.0 m bocage spotting range), East-1 is unspotted
	sim.step_simulation(15.0)
	_check(sim.perceived_contacts.is_empty(), "D12: unspotted enemy beyond 40 m hedgerow range never leaks to Map Table")

	# Move Alpha-1 forward to X=55 (distance sqrt(33^2 + 6^2) = 33.5 m <= 40 m); WW2 field-phone latency = 12.0 s
	sim.sync_entity_transform("alpha_1_sl", Vector3(55.0, 0.9, -4.0), 0.0)
	sim.step_simulation(1.0) # triggers 1 Hz spotting check, queues report with 12.0 s latency
	sim.step_simulation(8.0) # 8.0 s < 12.0 s latency
	_check(sim.perceived_contacts.is_empty(), "D12: spotted contact withheld during 12.0 s WW2 comms latency")
	sim.step_simulation(5.0) # 13.0 s > 12.0 s latency
	_check(sim.perceived_contacts.has("east_1_scout"), "D12: spotted contact arrives on Map Table after 12.0 s latency")

	# Clean up back to baseline state
	sim.reset_vertical_slice_state()
	gs.backline_ammo_crates = 60
	gs.forward_ammo_crates = 12
	gs.artillery_shell_crates = 18
