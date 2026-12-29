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
	_test_gun_never_starts_laid_on_unspotted_enemy()
	_test_splash_report_waits_for_comms_latency()
	_test_squads_move_without_scene_nodes()
	_test_sleep_advances_clock_and_sector_together()
	_test_ai_units_face_their_direction_of_travel()
	_test_boom_synth_applies_event_lowpass()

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

func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))

func _count_radio_containing(gs: Node, needle: String) -> int:
	var count := 0
	for msg in gs.radio_queue:
		if String(msg["text"]).contains(needle):
			count += 1
	return count

func _test_gun_never_starts_laid_on_unspotted_enemy() -> void:
	var gs: Node = root.get_node("GameState")
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	gs.artillery_shell_crates = 5

	# Registration lay from (20, 8): 060 deg at 100 m -> x = 20 + 100 sin60 = 106.60, z = 8 - 100 cos60 = -42.0
	var lay: Vector3 = sim.compute_gun_impact_point("gun_105mm_1")
	_check(_flat_distance(lay, Vector3(106.6025, 0.0, -42.0)) < 0.01, "D17: gun starts on its registration lay (106.6, -42.0)")
	for ent in sim.entities.values():
		if ent["faction"] == "enemy":
			_check(_flat_distance(lay, ent["pos"]) > sim.SHELL_BLAST_SUPPRESS_RADIUS_M, "D12: starting lay does not reveal " + String(ent["id"]))

	_check(sim.get_reported_fire_solutions().is_empty(), "D12: firing card lists no targets before any report")
	sim.order_fire_mission()
	_check(gs.artillery_shell_crates == 5 and sim._inflight_shells.is_empty(), "D12: fire mission without a reported contact fires nothing")

	# Scout reported at (88, 2), then moves away unseen. Card and mission must use the report, not the live position.
	# From (20, 8): dx = 68, dz = -6 -> range sqrt(4660) = 68.264 m, bearing atan(68 / 6) = 84.96 deg
	sim._queue_intel_observation("east_1_scout", "East-1 Scout", Vector3(88.0, 0.9, 2.0), "Alpha-1 SL", 12.0)
	sim.get_entity("east_1_scout")["pos"] = Vector3(100.0, 0.9, 60.0)
	sim.get_entity("east_1_scout")["order_target"] = Vector3(100.0, 0.9, 60.0)
	sim.step_simulation(11.0)
	_check(sim.get_reported_fire_solutions().is_empty(), "D12: firing card stays empty at 11 s (< 12 s latency)")
	sim.step_simulation(1.5)
	var sols: Array = sim.get_reported_fire_solutions()
	_check(sols.size() == 1, "D12: reported contact appears on the firing card after 12 s")
	if sols.size() == 1:
		_check(absf(float(sols[0]["range_m"]) - 68.264) < 0.01, "D17: reported range is 68.26 m")
		_check(absf(float(sols[0]["azimuth_deg"]) - 84.96) < 0.01, "D17: reported bearing is 084.96 deg")
	sim.order_fire_mission()
	_check(gs.artillery_shell_crates == 4, "D11: fire mission consumes one physical shell (5 -> 4)")
	_check(_flat_distance(sim.compute_gun_impact_point(), Vector3(88.0, 0.0, 2.0)) < 0.01, "D12: fire mission lands on the reported position")

	sim.reset_vertical_slice_state()
	gs.artillery_shell_crates = 18

func _test_splash_report_waits_for_comms_latency() -> void:
	var gs: Node = root.get_node("GameState")
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	gs.artillery_shell_crates = 5
	var before := _count_radio_containing(gs, "splash observed")

	# Registration range 100 m / 180 m/s = 0.56 s, held at the 1.1 s minimum flight time
	sim.load_gun_shell()
	sim.fire_gun()
	sim.step_simulation(1.2)
	_check(sim.craters.size() == 1, "Setup: shell has landed at 1.2 s")
	_check(_count_radio_containing(gs, "splash observed") == before, "D12: splash is not reported at the moment of impact")
	_check(sim.get_reported_crater_count() == 0, "D12: Map Table does not count an unreported crater")
	sim.step_simulation(11.5)
	_check(_count_radio_containing(gs, "splash observed") == before, "D12: splash report still in transit at 11.5 s (< 12 s)")
	sim.step_simulation(1.0)
	_check(_count_radio_containing(gs, "splash observed") == before + 1, "D12: splash report arrives once after 12 s")
	_check(sim.get_reported_crater_count() == 1, "D12: Map Table counts the crater once it is reported")

	sim.reset_vertical_slice_state()
	gs.artillery_shell_crates = 18

func _test_squads_move_without_scene_nodes() -> void:
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	var alpha: Dictionary = sim.get_entity("alpha_1_sl")
	var yard := Vector3(11.0, 0.9, -2.5)
	alpha["order"] = "FALLBACK"
	alpha["order_target"] = yard

	# (43, -4) to (11, -2.5) is sqrt(32^2 + 1.5^2) = 32.035 m; 10 s at 2.6 m/s covers 26 m, leaving 6.035 m
	sim.step_simulation(5.0)
	sim.step_simulation(5.0)
	_check(absf(_flat_distance(alpha["pos"], yard) - 6.035) < 0.01, "D10: squad covers 26 m in 10 s with no 3D node")
	sim.step_simulation(5.0)
	_check(_flat_distance(alpha["pos"], yard) < 0.01, "D10: squad reaches its order target")

	# The 3D node mirrors the record instead of owning it
	var agent: Node3D = load("res://scripts/ai/goap_agent.gd").new()
	agent.entity_id = "alpha_1_sl"
	root.add_child(agent)
	alpha["pos"] = Vector3(30.0, 0.9, 5.0)
	agent._process(0.016)
	_check(agent.global_position.is_equal_approx(Vector3(30.0, 0.9, 5.0)), "D10: 3D node follows the persistent record")
	_check(agent.active_order == "FALLBACK", "D10: 3D node restores its order from the persistent record")
	agent.free()

	# Handoff grace and suppression both hold a soldier in place
	var start: Vector3 = alpha["pos"]
	alpha["handoff_grace_sec"] = 5.0
	sim.step_simulation(3.0)
	_check((alpha["pos"] as Vector3).is_equal_approx(start), "D3: soldier holds position during the 5 s grace window")
	alpha["handoff_grace_sec"] = 0.0
	alpha["suppression"] = 1.0
	sim.step_simulation(1.0)
	_check((alpha["pos"] as Vector3).is_equal_approx(start), "D19: suppressed soldier stays down")

	# The Commander's body stays where the player left it, even with a stale order target
	var commander: Dictionary = sim.get_entity("hq_commander")
	commander["pos"] = Vector3(9.0, 1.0, 0.0)
	sim.swap_to_entity("logi_truck_1")
	sim.step_simulation(5.0)
	_check((commander["pos"] as Vector3).is_equal_approx(Vector3(9.0, 1.0, 0.0)), "D3: leaving HQ preserves the Commander's position")

	sim.return_to_hq()
	sim.reset_vertical_slice_state()

func _test_sleep_advances_clock_and_sector_together() -> void:
	var gs: Node = root.get_node("GameState")
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	gs.forward_ammo_crates = 60
	var clock_before: float = gs.sim_seconds

	gs.set_mode(gs.Mode.HQ_ON_FOOT)
	_check(not sim.advance_rest(4.0), "D4: rest fast-forward is refused on foot")
	_check(is_equal_approx(gs.sim_seconds, clock_before) and gs.forward_ammo_crates == 60, "D4: refused rest changes nothing")

	# 4 h = 14400 clock s; at 15 clock s per sector s that is 960 sector s; one crate per 45 s -> 21 crates
	gs.set_mode(gs.Mode.BUNK)
	_check(sim.advance_rest(4.0), "D4: rest fast-forward is allowed at the Bunk")
	_check(is_equal_approx(gs.sim_seconds - clock_before, 14400.0), "D4: 4 h of sleep advances the clock 14400 s")
	_check(gs.forward_ammo_crates == 39, "D4/D11: 4 h of sleep burns 21 crates (60 -> 39)")

	gs.set_mode(gs.Mode.HQ_ON_FOOT)
	gs.sim_seconds = clock_before
	gs.forward_ammo_crates = 12
	sim.reset_vertical_slice_state()

func _test_ai_units_face_their_direction_of_travel() -> void:
	var gs: Node = root.get_node("GameState")
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()

	# Godot forward is -Z, so yaw 0 faces north, +90 deg faces west (-X), -90 deg faces east (+X)
	_check(is_equal_approx(sim.yaw_from_direction(Vector3(-1.0, 0.0, 0.0)), PI * 0.5), "D15: west is yaw +90 deg")
	_check(is_equal_approx(sim.yaw_from_direction(Vector3(1.0, 0.0, 0.0)), -PI * 0.5), "D15: east is yaw -90 deg")

	gs.forward_ammo_crates = 12
	sim.set_standing_logistics_order(true, 40)
	var alpha: Dictionary = sim.get_entity("alpha_1_sl")
	alpha["order"] = "FALLBACK"
	alpha["order_target"] = Vector3(11.0, 0.9, -2.5)
	for id in ["logi_truck_1", "alpha_1_sl"]:
		var ent: Dictionary = sim.get_entity(id)
		var from: Vector3 = ent["pos"]
		sim.step_simulation(1.0)
		var moved := ((ent["pos"] as Vector3) - from).normalized()
		var facing := Basis(Vector3.UP, float(ent["yaw_rad"])) * Vector3.FORWARD
		_check(moved.length() > 0.9 and facing.dot(moved) > 0.999, "D3: %s faces the way it is moving" % id)

	sim.reset_vertical_slice_state()

func _test_boom_synth_applies_event_lowpass() -> void:
	var synth: Node = load("res://scripts/world/acoustic_visualizer.gd").new()

	# A first-order low-pass passes a tone at its own cutoff at 1/sqrt(2) = 0.707 of full level (-3 dB)
	synth._on_sound_arrived({"gain": 1.0, "lowpass_hz": 650.0})
	var peak := 0.0
	for i in range(4410):
		var out: float = synth.filter_sample(sin(TAU * 650.0 * float(i) / 22050.0))
		if i > 2205:
			peak = maxf(peak, absf(out))
	_check(absf(peak - 0.707) < 0.02, "D14: 650 Hz tone through a 650 Hz low-pass drops 3 dB")

	# Sample-to-sample roughness tracks high-frequency hiss, which the dugout must remove
	var rough := {}
	for cutoff in [16000.0, 650.0]:
		seed(1944)
		synth._on_sound_arrived({"gain": 1.0, "lowpass_hz": cutoff})
		synth._lowpass_state = 0.0
		var total := 0.0
		var previous := 0.0
		for _i in range(4000):
			var sample: float = synth.next_boom_sample()
			total += absf(sample - previous)
			previous = sample
		rough[cutoff] = total
	_check(float(rough[650.0]) < float(rough[16000.0]) * 0.25, "D14: occluded boom loses most of its high-frequency crack")

	synth.free()
