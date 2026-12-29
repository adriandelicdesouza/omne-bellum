extends SceneTree
## Headless authoritative invariant test runner for Omne Bellum.
## Run via: godot --headless --path . --script res://tests/run_tests.gd
## Never weaken D4 (time-speed), D5 (ship-off defaults), D8 (era schemas),
## D14 (speed-of-sound & occlusion), or D19 (GOAP planner/inspector) assertions.
## Soldiers' brains are switched off for the pure simulation tests, so each expected number can be
## worked out by hand; the AI tests switch them on for themselves.
## Newer tests live in tests/suites/suite_<name>.gd. Everything runs by default; to run parts side by
## side, name them after a double dash: `... --script res://tests/run_tests.gd -- base` or `-- gunnery`.

## Counts script errors. One stops a test halfway, and without this the checks that never ran would go
## unnoticed and the suite would still call itself green.
class ErrorWatch extends Logger:
	var count: int = 0
	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _notify: bool, error_type: int, _traces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			count += 1

var _watch := ErrorWatch.new()
var _failures: int = 0
var _assertions: int = 0
var _arrived_events: Array[Dictionary] = []

var _ran: bool = false
var _done: bool = false

func _process(_delta: float) -> bool:
	if not _ran:
		_ran = true
		_run_all()
	return _done

func _run_all() -> void:
	print("=== Omne Bellum Headless Invariant Suite ===")
	OS.add_logger(_watch)
	root.get_node("AIDirector").enabled = false
	var wanted := OS.get_cmdline_user_args()
	if wanted.is_empty() or wanted.has("base"):
		_run_base()
	for file in DirAccess.get_files_at("res://tests/suites"):
		if not file.ends_with(".gd") or not (wanted.is_empty() or wanted.has(file.trim_prefix("suite_").trim_suffix(".gd"))):
			continue
		var suite: Script = load("res://tests/suites/" + file)
		check(suite != null and suite.can_instantiate(), "Test suite loads: " + file)
		if suite != null and suite.can_instantiate():
			root.get_node("AIDirector").enabled = false
			await suite.new().run(self)
	OS.remove_logger(_watch)
	check(_watch.count == 0, "%d script errors while testing" % _watch.count)
	if _failures > 0:
		push_error("FAILED: %d/%d assertions failed." % [_failures, _assertions])
		quit(1)
	else:
		print("PASSED: %d/%d assertions green." % [_assertions, _assertions])
		quit(0)
	_done = true

func _run_base() -> void:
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
	_test_sound_bank_lowpass()
	_test_gunshots_sound_like_gunshots()
	_test_supersonic_crack_beats_the_report()
	_test_terrain_trenches_and_craters()
	_test_line_of_sight_and_cover()
	_test_combat_model_numbers()
	_test_spotting_is_symmetric_and_delayed()
	_test_player_rounds_fly_and_hit()
	_test_wounds_and_field_death()
	_test_map_table_orders_take_time()
	_test_fire_mission_fires_three_shells()
	_test_support_requests()
	_test_player_truck_handling()
	_test_sector_is_won_and_lost()
	_test_weather_follows_the_clock()
	_test_planner_finds_cheapest_plan()
	_test_enemy_commander_uses_reports_only()
	_test_squads_fight_on_their_own()
	_test_hq_sheets_and_pick_lists()

func _check(condition: bool, label: String) -> void:
	check(condition, label)

func check(condition: bool, label: String) -> void:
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
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	var ent: Dictionary = sim.get_entity("alpha_5_rfl")
	var agent: RefCounted = load("res://scripts/ai/goap_agent.gd").new("alpha_5_rfl")

	ent["suppression"] = 0.9
	agent.think()
	_check(agent.active_goal == "SurviveSuppression", "D19: suppression triggers SurviveSuppression goal")

	ent["suppression"] = 0.0
	ent["rounds"] = 0
	agent.think()
	_check(agent.active_goal == "ResupplySquad", "D19: ammo depletion triggers ResupplySquad goal")

	ent["rounds"] = 60
	ent["activity"] = {}
	agent.think()
	_check(agent.active_goal == "HoldSector", "D19: clear state returns to HoldSector")

	# 36 m from the squad's crates, so he has to go there first and the plan has two steps
	_place(sim, "alpha_5_rfl", Vector2(290.0, -60.0))
	ent["rounds"] = 0
	agent.think()
	_check(agent.active_plan == ["ReachAmmoCache", "RearmFromCache"], "D19: a man away from the crates plans to walk there, then rearm")
	var summary: String = agent.get_debug_summary()
	_check(summary.contains("Alpha-5") and summary.contains("ResupplySquad") and summary.contains("->"), "D19: GOAP inspector summary exposes unit, goal, and plan chain")
	_check(summary.contains("Blocked:"), "D19: GOAP inspector summary has a place for blocked preconditions")
	sim.reset_vertical_slice_state()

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

	# Manual cargo load at the Backline Depot and unload at the Forward Depot
	sim.sync_entity_transform("logi_truck_1", sim.BACKLINE_DEPOT_POS, 0.0)
	sim.transfer_truck_cargo("logi_truck_1")
	_check(gs.backline_ammo_crates == 50, "D11: loading 10 crates deducts Backline stock (60 -> 50)")
	_check(int(sim.get_entity("logi_truck_1")["cargo_crates"]) == 10, "D10: truck persistent record holds 10 crates")

	sim.sync_entity_transform("logi_truck_1", sim.FORWARD_DEPOT_POS, 0.0)
	sim.transfer_truck_cargo("logi_truck_1")
	_check(int(sim.get_entity("logi_truck_1")["cargo_crates"]) == 0, "D11: unloading clears truck bed")
	_check(gs.forward_ammo_crates == 22, "D11: unloading adds 10 crates to Forward Depot (12 -> 22)")

	# A 9 m trench in the field behind the ridge. Two men dig 2 * 0.02 = 0.04 m of trench a second,
	# so half of it (4.5 m) takes 112.5 s and all of it 225 s.
	sim.place_trench_blueprint("ridge_center", "Center sunken cut", Vector3(290.0, 0.0, -60.0), 9.0)
	for id in ["alpha_4_eng", "alpha_5_rfl"]:
		_place(sim, id, Vector2(290.0, -60.0))
	for _i in range(25):
		sim.step_simulation(4.5)
	var bp: Dictionary = sim.trenches["ridge_center"]
	_check(absf(float(bp["progress"]) - 0.5) < 0.001, "D17: 2 diggers reach 50% excavation in 112.5 s")
	_check(bool(bp["excavated"]) == false, "D17: blueprint not yet marked excavated at 50%")

	# A pinned man stops digging, so one man alone adds 45 s * 0.02 / 9 = 10%
	var pinned: Dictionary = sim.get_entity("alpha_4_eng")
	for _i in range(10):
		pinned["suppression"] = 1.0
		sim.step_simulation(4.5)
	_check(absf(float(bp["progress"]) - 0.6) < 0.001, "D17: a suppressed digger adds nothing")
	pinned["suppression"] = 0.0
	for _i in range(21):
		sim.step_simulation(4.5)
	_check(bool(bp["excavated"]) == true, "D17: trench completes excavation")

	# Lines sketched on the Map Table are held to 36 m and at least 4 m
	_check(sim.place_trench_line(Vector2(300, -60), Vector2(300, -57)).is_empty(), "D17: a 3 m line is refused")
	_check(is_equal_approx(float(sim.place_trench_line(Vector2(300, -90), Vector2(300, -30))["length_m"]), 36.0), "D17: a 60 m line is cut to 36 m")
	sim.reset_vertical_slice_state()

func _test_artillery_ballistics_and_symmetric_intel() -> void:
	var gs: Node = root.get_node("GameState")
	var el: Node = root.get_node("EraLoader")
	var sim: Node = root.get_node("SectorSim")
	el.load_era_pack("res://schemas/era_pack_ww2.example.json")
	sim.reset_vertical_slice_state()
	gs.artillery_shell_crates = 5

	# Gun at (28, 38): Azimuth 090° (due East +X), Range 360 m -> impact (388, 0, 38), TOF = 360 / 198 = 1.8 s
	var gun: Dictionary = sim.get_entity("gun_105mm_1")
	gun["azimuth_deg"] = 90.0
	gun["range_m"] = 360.0
	var expected_impact := Vector3(388.0, 0.0, 38.0)
	_check(sim.compute_gun_impact_point("gun_105mm_1").is_equal_approx(expected_impact), "D17: 090° bearing at 360 m lands due East at (388, 0, 38)")

	sim.load_gun_shell("gun_105mm_1")
	_check(gs.artillery_shell_crates == 4, "D11: loading 105mm gun consumes 1 physical shell (5 -> 4)")
	sim.fire_gun("gun_105mm_1")
	sim.step_simulation(1.5)
	_check(sim.craters.is_empty(), "D17: 105mm shell still in flight at 1.5 s (< 1.8 s TOF)")
	sim.step_simulation(0.6)
	_check(sim.craters.size() == 1, "D10/D17: persistent crater recorded after 2.1 s")
	_check((sim.craters[0]["pos"] as Vector3).is_equal_approx(expected_impact), "D17: crater recorded at exact ballistic impact point")

	# Fog of war (D12): a man standing in the open is noticed out to 210 m in daylight. At 220 m he is not.
	gs.sim_seconds = 7.0 * 3600.0
	sim.reset_vertical_slice_state()
	_clear_field(sim, ["alpha_1_sl", "east_1_4_scout"])
	_place(sim, "alpha_1_sl", Vector2(50.0, -230.0), 0)
	_place(sim, "east_1_4_scout", Vector2(270.0, -230.0), 0)
	sim.step_simulation(1.0)
	sim.step_simulation(15.0)
	_check(sim.perceived_contacts.is_empty(), "D12: unspotted enemy at 220 m never leaks to Map Table")

	# Move him to 200 m; WW2 field-phone latency = 12.0 s
	_place(sim, "east_1_4_scout", Vector2(250.0, -230.0), 0)
	sim.step_simulation(1.0) # triggers 1 Hz spotting check, queues report with 12.0 s latency
	sim.step_simulation(8.0) # 8.0 s < 12.0 s latency
	_check(sim.perceived_contacts.is_empty(), "D12: spotted contact withheld during 12.0 s WW2 comms latency")
	sim.step_simulation(5.0) # 13.0 s > 12.0 s latency
	_check(sim.perceived_contacts.has("east_1_4_scout"), "D12: spotted contact arrives on Map Table after 12.0 s latency")

	# Clean up back to baseline state
	sim.reset_vertical_slice_state()
	gs.backline_ammo_crates = 60
	gs.forward_ammo_crates = 12
	gs.artillery_shell_crates = 18

## Puts a soldier on a spot and has him stay there.
func _place(sim: Node, id: String, at: Vector2, stance: int = 1) -> void:
	var ent: Dictionary = sim.get_entity(id)
	ent["pos"] = sim.infantry.ground_pos(at)
	ent["order_target"] = ent["pos"]
	ent["stance"] = stance

## Takes every soldier but these off the field, so nobody else can see or be seen.
func _clear_field(sim: Node, keep: Array) -> void:
	for ent in sim.entities.values():
		if ent.get("kind") == "infantry" and ent["id"] != "hq_commander" and not keep.has(ent["id"]):
			ent["status"] = "dead"
	sim.reserves = {"friendly": 1, "enemy": 1} # keeps the exhaustion rule out of the way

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

	# Registration lay from (28, 38): 084.7 deg at 414 m
	# -> x = 28 + 414 * 0.995725 = 440.230, z = 38 - 414 * 0.092371 = -0.242
	var lay: Vector3 = sim.compute_gun_impact_point("gun_105mm_1")
	_check(_flat_distance(lay, Vector3(440.230, 0.0, -0.242)) < 0.01, "D17: gun starts on its registration lay (440.2, -0.2)")
	for ent in sim.entities.values():
		if ent["faction"] == "enemy":
			_check(_flat_distance(lay, ent["pos"]) > sim.SHELL_BLAST_SUPPRESS_RADIUS_M, "D12: starting lay does not reveal " + String(ent["id"]))

	_check(sim.get_reported_fire_solutions().is_empty(), "D12: firing card lists no targets before any report")
	sim.order_fire_mission()
	_check(gs.artillery_shell_crates == 5 and sim._inflight_shells.is_empty(), "D12: fire mission without a reported contact fires nothing")

	# Scout reported at (88, 2), then moves away unseen. Card and mission must use the report, not the live position.
	# From (28, 38): dx = 60, dz = -36 -> range sqrt(4896) = 69.971 m, bearing atan(60 / 36) = 59.036 deg
	sim._queue_intel_observation("east_1_4_scout", "East-1 Scout", Vector3(88.0, 0.9, 2.0), "Alpha-1 SL", 12.0)
	sim.get_entity("east_1_4_scout")["pos"] = Vector3(100.0, 0.9, 60.0)
	sim.get_entity("east_1_4_scout")["order_target"] = Vector3(100.0, 0.9, 60.0)
	sim.step_simulation(11.0)
	_check(sim.get_reported_fire_solutions().is_empty(), "D12: firing card stays empty at 11 s (< 12 s latency)")
	sim.step_simulation(1.5)
	var sols: Array = sim.get_reported_fire_solutions()
	_check(sols.size() == 1, "D12: reported contact appears on the firing card after 12 s")
	if sols.size() == 1:
		_check(absf(float(sols[0]["range_m"]) - 69.971) < 0.01, "D17: reported range is 69.97 m")
		_check(absf(float(sols[0]["azimuth_deg"]) - 59.036) < 0.01, "D17: reported bearing is 059.04 deg")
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

	# Registration range 414 m at charge 1: 414 / 198 = 2.09 s without air, about 1 % more with it = 2.11 s
	sim.load_gun_shell()
	sim.fire_gun()
	sim.step_simulation(2.05)
	_check(sim.craters.is_empty(), "D17: shell is still in the air at 2.05 s")
	sim.step_simulation(0.15)
	_check(sim.craters.size() == 1, "Setup: shell has landed at 2.2 s")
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
	_place(sim, "alpha_1_sl", Vector2(310.0, -30.0))
	var yard: Vector3 = sim.infantry.ground_pos(Vector2(278.0, -28.5))
	alpha["order"] = "FALLBACK"
	alpha["order_target"] = yard

	# (310, -30) to (278, -28.5) is sqrt(32^2 + 1.5^2) = 32.035 m; 10 s at 2.6 m/s covers 26 m, leaving 6.035 m
	sim.step_simulation(5.0)
	sim.step_simulation(5.0)
	_check(absf(_flat_distance(alpha["pos"], yard) - 6.035) < 0.01, "D10: squad covers 26 m in 10 s with no 3D node")
	sim.step_simulation(5.0)
	_check(_flat_distance(alpha["pos"], yard) < 0.01, "D10: squad reaches its order target")

	# The 3D body mirrors the record instead of owning it
	var body: Node3D = load("res://scripts/world/soldier_view.gd").new()
	root.add_child(body)
	body.setup("alpha_1_sl")
	alpha["pos"] = sim.infantry.ground_pos(Vector2(300.0, -20.0))
	alpha["order_target"] = alpha["pos"]
	body.update_pose(0.016, false)
	_check(_flat_distance(body.global_position, alpha["pos"]) < 0.01, "D10: 3D body follows the persistent record")
	body.free()
	alpha["order_target"] = yard
	var agent: RefCounted = load("res://scripts/ai/goap_agent.gd").new("alpha_1_sl")
	agent.think()
	_check(agent.active_goal == "ExecuteOrder:FALLBACK", "D10: a new brain picks its order up from the persistent record")
	alpha.erase("move_to") # the brain's own next step; the checks below are about the order alone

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
	_place(sim, "alpha_1_sl", Vector2(310.0, -30.0))
	alpha["order"] = "FALLBACK"
	alpha["order_target"] = sim.infantry.ground_pos(Vector2(278.0, -28.5))
	for id in ["logi_truck_1", "alpha_1_sl"]:
		var ent: Dictionary = sim.get_entity(id)
		var from: Vector3 = ent["pos"]
		sim.step_simulation(0.1) # one short tick, so the path is straight
		var moved := ((ent["pos"] as Vector3) - from) * Vector3(1.0, 0.0, 1.0)
		moved = moved.normalized()
		var facing := Basis(Vector3.UP, float(ent["yaw_rad"])) * Vector3.FORWARD
		_check(moved.length() > 0.9 and facing.dot(moved) > 0.999, "D3: %s faces the way it is moving" % id)

	sim.reset_vertical_slice_state()

func _test_sound_bank_lowpass() -> void:
	var bank: GDScript = load("res://scripts/world/sound_bank.gd")

	# A first-order low-pass passes a tone at its own cutoff at 1/sqrt(2) = 0.707 of full level (-3 dB)
	var tone := PackedFloat32Array()
	for i in range(8820):
		tone.append(sin(TAU * 650.0 * float(i) / float(bank.MIX_RATE)))
	var out: PackedFloat32Array = bank.lowpass(tone, 650.0)
	var peak := 0.0
	for i in range(4410, 8820):
		peak = maxf(peak, absf(out[i]))
	_check(absf(peak - 0.707) < 0.02, "D14: 650 Hz tone through a 650 Hz low-pass drops 3 dB")

	# Sample-to-sample roughness tracks high-frequency hiss, which the dugout must remove
	var rng := RandomNumberGenerator.new()
	rng.seed = 1944
	var boom: PackedFloat32Array = bank._boom(rng, 0.2, 700.0, 70.0, 1.9, 1.3)
	var rough := {}
	for cutoff in [16000.0, 650.0]:
		var heard: PackedFloat32Array = bank.lowpass(boom, cutoff)
		var total := 0.0
		for i in range(1, heard.size()):
			total += absf(heard[i] - heard[i - 1])
		rough[cutoff] = total
	_check(float(rough[650.0]) < float(rough[16000.0]) * 0.25, "D14: occluded boom loses most of its high-frequency crack")
	# Stored cutoffs are 9000, 2600, 900 and 380 Hz; on a log scale 650 Hz lies nearest 900
	_check(bank.nearest_cutoff(650.0) == 2 and bank.nearest_cutoff(16000.0) == 0, "D14: playback picks the stored version nearest the event's cutoff")

## Share of the 1-4 kHz energy held by its strongest 50 Hz step, times the number of steps: about 5
## for noise, and far more when one note stands out.
func _tone_ratio(samples: PackedFloat32Array, rate: float) -> float:
	var total := 0.0
	var top := 0.0
	var steps := 0
	for hz in range(1000, 4001, 50):
		var re := 0.0
		var im := 0.0
		for i in range(samples.size()):
			var turn := TAU * hz * i / rate
			re += samples[i] * cos(turn)
			im += samples[i] * sin(turn)
		total += re * re + im * im
		top = maxf(top, re * re + im * im)
		steps += 1
	return top * steps / total

func _test_gunshots_sound_like_gunshots() -> void:
	var bank: GDScript = load("res://scripts/world/sound_bank.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 1944
	var rate: float = bank.MIX_RATE

	# The measure itself: a 1500 Hz beep dying at 75 per second, as the first bolt sound had, must fail
	var beep := PackedFloat32Array()
	for i in range(int(0.09 * rate)):
		beep.append(sin(TAU * 1500.0 * i / rate) * exp(-75.0 * i / rate))
	_check(_tone_ratio(beep, rate) > 15.0, "Setup: the tone check catches a beep")
	var shot: Array = bank._shot(rng, 1.0)
	_check(_tone_ratio(shot[0].slice(0, int(0.09 * rate)), rate) < 15.0, "D14: a rifle shot has no ringing note in it")
	_check(_tone_ratio(bank._action(rng, 0.09, [[0.0, 1900.0, 0.9, 1.0]], []), rate) < 15.0, "D14: a rifle bolt clacks without a ringing note")

	# A bang is a spike: the first 20 ms must be well above the level 100 ms later (10 dB = 10x power)
	var early := 0.0
	var late := 0.0
	for i in range(int(0.02 * rate)):
		early += pow(shot[0][i], 2.0)
		late += pow(shot[0][i + int(0.1 * rate)], 2.0)
	_check(early > late * 10.0, "D14: a shot falls away sharply after the bang")

	# lowpass_hz is 16000 / (1 + 0.008 d): 16000 at the muzzle, 5480 at 240 m, 2424 at 700 m
	var stored: Array[float] = bank.SHOT_CUTOFFS_HZ
	_check(bank.nearest_cutoff(16000.0, stored) == 0 and bank.nearest_cutoff(5480.0, stored) == 2 and bank.nearest_cutoff(2424.0, stored) == 3, "D14: shots at 0, 240 and 700 m each play a different recording")
	_check(bank.nearest_cutoff(650.0, stored) == 4, "D14: shots heard from the dugout play the muffled recording")
	# 1 / sqrt(1 + 180 / 60) = 0.5
	_check(is_equal_approx(bank.shot_distance_gain(180.0), 0.5) and is_equal_approx(bank.shot_distance_gain(0.0), 1.0), "D14: a rifle 180 m off loses a further half")

func _test_supersonic_crack_beats_the_report() -> void:
	var sim: Node = root.get_node("SectorSim")
	var ac: Node = root.get_node("AudioAcoustics")
	var ear := Vector3(200.0, 0.0, 30.0)
	# 686 m/s is Mach 2, so sqrt(M^2 - 1) = 1.73205. The round passes 30 m off, 200 m along its path:
	# made at 200 - 30 / 1.73205 = 182.679 m, heard at (200 + 30 * 1.73205) / 686 = 0.36729 s
	var heard: Dictionary = ac.bullet_crack(Vector3.ZERO, Vector3(400.0, 0.0, 0.0), 686.0, ear)
	_check(absf(float(heard["source"].x) - 182.679) < 0.01, "D14: the crack comes from the round's path, not the rifle")
	_check(absf(float(heard["delay_sec"]) - 0.36729) < 0.0001, "D14: the crack arrives after 0.367 s")
	# The report covers sqrt(200^2 + 30^2) = 202.237 m at 343 m/s = 0.5896 s
	_check(float(heard["delay_sec"]) < ear.length() / 343.0, "D14: the crack arrives before the report")
	_check(ac.bullet_crack(Vector3.ZERO, Vector3(400.0, 0.0, 0.0), 300.0, ear).is_empty(), "D14: a subsonic round does not crack")
	_check(ac.bullet_crack(Vector3.ZERO, Vector3(-400.0, 0.0, 0.0), 686.0, ear).is_empty(), "D14: a round fired the other way is not heard passing")

	# Your own rifle: one report and no crack. An enemy's round going past you: both, crack first.
	var occluded: bool = ac._interior_occlusion
	var listener: Vector3 = ac._listener_position
	ac._pending_events.clear()
	ac.set_listener_position(Vector3(50.0, 1.6, -230.0))
	sim.announce_shot(sim.get_entity("alpha_5_rfl"), Vector3(50.0, 1.6, -230.0), Vector3(350.0, 1.6, -230.0), 1, false)
	_check(ac._pending_events.size() == 1 and ac._pending_events[0]["kind"] == "rifle", "D14: your own shot is one sound")
	ac._pending_events.clear()
	sim.announce_shot(sim.get_entity("east_1_4_scout"), Vector3(250.0, 1.6, -228.0), Vector3(40.0, 1.6, -230.0), 1, false)
	var due := {}
	for ev in ac._pending_events:
		due[ev["kind"]] = float(ev["delay_remaining"])
	_check(due.size() == 2 and due.get("crack", 9.0) < due.get("rifle", 0.0), "D14: a near miss cracks before the rifle is heard")
	ac._pending_events.clear()
	ac.set_listener_position(listener)
	ac.set_interior_occlusion(occluded)

func _test_terrain_trenches_and_craters() -> void:
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	var t: RefCounted = sim.terrain
	var bp: Dictionary = sim.place_trench_line(Vector2(290.0, -70.0), Vector2(290.0, -50.0))
	var level: float = t.base_height_at(290.0, -60.0)
	_check(is_equal_approx(t.height_at(290.0, -60.0), level), "D17: a blueprint does not move earth")
	bp["progress"] = 1.0
	_check(absf(t.height_at(290.0, -60.0) - (level - 1.2)) < 0.01, "D17: a finished trench is 1.2 m deep")

	# 105 mm crater: 0.95 m deep, 2.4 m radius
	var pit: float = t.base_height_at(150.0, -230.0)
	sim._resolve_shell_impact({"impact_pos": Vector3(150.0, 0.0, -230.0), "scale": 1.0, "kind": "105mm", "faction": "friendly"})
	_check(absf(t.height_at(150.0, -230.0) - (pit - 0.95)) < 0.01, "D17: a 105 mm crater is cut 0.95 m into the ground")
	_check(t.cover_at(Vector2(150.0, -230.0), Vector2.RIGHT) >= 0.5, "D17: men can shelter in a crater")

	# Trench cover grows with the digging: 0.35 + 0.5 * progress
	_check(is_equal_approx(t.cover_at(Vector2(290.0, -60.0), Vector2.RIGHT), 0.85), "D17: a finished trench gives 0.85 cover")
	bp["progress"] = 0.5
	_check(is_equal_approx(t.cover_at(Vector2(290.0, -60.0), Vector2.RIGHT), 0.60), "D17: a half-dug trench gives 0.60 cover")
	sim.reset_vertical_slice_state()
	_check(is_equal_approx(t.height_at(290.0, -60.0), level), "A new sector starts with unbroken ground")

func _test_line_of_sight_and_cover() -> void:
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	var t: RefCounted = sim.terrain
	var eye := func(x: float, z: float) -> Vector3: return Vector3(x, t.height_at(x, z) + 1.65, z)

	# The ridge hedge runs near x = 328 at z = -100 and is 3.2 m high
	_check(t.has_line_of_sight(eye.call(324.0, -100.0), eye.call(400.0, -100.0)), "D12: a man close behind a hedge sees through it")
	_check(not t.has_line_of_sight(eye.call(310.0, -100.0), eye.call(400.0, -100.0)), "D12: a hedge blocks the view from further back")
	_check(t.has_line_of_sight(eye.call(400.0, -100.0), eye.call(324.0, -100.0)), "D12: sight lines work the same both ways")
	_check(not t.has_line_of_sight(eye.call(624.0, -30.0), eye.call(624.0, 4.0)), "D12: a house blocks the view")

	var smokes: Array[Dictionary] = [{"c": Vector2(360.0, -100.0), "radius": 9.0}]
	_check(not t.has_line_of_sight(eye.call(324.0, -100.0), eye.call(400.0, -100.0), smokes), "D12: smoke on the line blocks the view")
	smokes[0]["c"] = Vector2(360.0, -112.0)
	_check(t.has_line_of_sight(eye.call(324.0, -100.0), eye.call(400.0, -100.0), smokes), "D12: smoke 12 m off the line does not")

	_check(is_equal_approx(t.cover_at(Vector2(325.0, -100.0), Vector2.RIGHT), 0.6), "Hedge bank gives 0.6 cover toward the threat")
	_check(is_equal_approx(t.cover_at(Vector2(325.0, -100.0), Vector2.LEFT), 0.0), "Hedge gives no cover from behind")

func _test_combat_model_numbers() -> void:
	var model: GDScript = load("res://scripts/core/combat_model.gd")
	# sigma = 4 mrad * 100 m = 0.4 m; p = 1 - exp(-0.5 / (2 pi * 0.16)) = 0.3918
	_check(absf(model.hit_probability(100.0, 4.0, 1.0) - 0.3918) < 0.0005, "Rifle at 100 m on a standing man hits 39%")
	# sigma = 0.8 m; p = 1 - exp(-0.5 / (2 pi * 0.64)) = 0.1169
	_check(absf(model.hit_probability(200.0, 4.0, 1.0) - 0.1169) < 0.0005, "Rifle at 200 m hits 12%")
	# Full suppression triples sigma to 1.2 m; p = 1 - exp(-0.5 / (2 pi * 1.44)) = 0.0538
	_check(absf(model.hit_probability(100.0, 4.0, 1.0, 1.0) - 0.0538) < 0.0005, "A suppressed rifleman at 100 m hits 5%")
	_check(model.hit_probability(100.0, 4.0, 0.15) < model.hit_probability(100.0, 4.0, 1.0) * 0.25, "Cover cuts hits")

	# 160 inside 9 m. Half way out (20.5 m) falls to 160 * 0.5^2 = 40. Nothing at 32 m.
	_check(is_equal_approx(model.blast_damage(5.0, 1.0), 160.0), "105 mm burst is fatal inside 9 m")
	_check(is_equal_approx(model.blast_damage(20.5, 1.0), 40.0), "105 mm burst does 40 damage at 20.5 m")
	_check(is_equal_approx(model.blast_damage(32.0, 1.0), 0.0), "105 mm fragments stop at 32 m")
	# Finished trench: 160 * 0.15 = 24
	_check(absf(model.blast_damage(5.0, 0.15) - 24.0) < 0.001, "D17: a man in a finished trench survives a close burst")

	# theta = 9.81 * 100 / (2 * 760^2) = 0.000849 rad
	_check(absf(model.zero_angle(100.0, 760.0) - 0.000849) < 0.000001, "Sights are zeroed for 100 m")

	# D8: weapon numbers come from the era pack, and older packs fall back to the defaults
	var tuned := {"weapons": {"bolt_rifle": {"muzzle_velocity_mps": 700}}}
	_check(is_equal_approx(float(model.weapon("bolt_rifle", tuned)["muzzle_velocity_mps"]), 700.0), "D8: era pack overrides weapon numbers")
	_check(is_equal_approx(float(model.weapon("bolt_rifle", {})["muzzle_velocity_mps"]), 760.0), "D20: era packs without a weapons block still load")

func _test_spotting_is_symmetric_and_delayed() -> void:
	var gs: Node = root.get_node("GameState")
	var sim: Node = root.get_node("SectorSim")
	gs.sim_seconds = 7.0 * 3600.0
	sim.reset_vertical_slice_state()
	_clear_field(sim, ["alpha_1_sl", "east_1_4_scout"])
	_place(sim, "alpha_1_sl", Vector2(50.0, -230.0), 0)
	_place(sim, "east_1_4_scout", Vector2(250.0, -230.0), 0)
	sim.step_simulation(1.0)
	_check((sim.get_entity("alpha_1_sl")["visible"] as Array).has("east_1_4_scout") and (sim.get_entity("east_1_4_scout")["visible"] as Array).has("alpha_1_sl"), "D12: two men in the open notice each other at 200 m")
	sim.step_simulation(10.0)
	_check(sim.perceived_contacts.is_empty() and sim.enemy_perceived_contacts.is_empty(), "D12: neither side's HQ knows at 10 s")
	sim.step_simulation(3.0)
	_check(sim.perceived_contacts.size() == 1 and sim.enemy_perceived_contacts.size() == 1, "D12: both sides' HQs learn after the same 12 s")

	# Prone halves the 210 m range to 105 m
	sim.reset_vertical_slice_state()
	_clear_field(sim, ["alpha_1_sl", "east_1_4_scout"])
	_place(sim, "alpha_1_sl", Vector2(50.0, -230.0), 0)
	_place(sim, "east_1_4_scout", Vector2(170.0, -230.0), 2)
	sim.step_simulation(1.0)
	_check((sim.get_entity("alpha_1_sl")["visible"] as Array).is_empty(), "D12: a prone man at 120 m goes unnoticed")
	sim.reset_vertical_slice_state()

func _test_player_rounds_fly_and_hit() -> void:
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	_clear_field(sim, ["alpha_1_sl", "east_1_4_scout"])
	_place(sim, "alpha_1_sl", Vector2(100.0, -230.0), 0)
	_place(sim, "east_1_4_scout", Vector2(200.0, -230.0), 0)
	sim.swap_to_entity("alpha_1_sl")
	var me: Dictionary = sim.get_entity("alpha_1_sl")
	var foe: Dictionary = sim.get_entity("east_1_4_scout")
	var from: Vector3 = sim.infantry.eye_pos(me)
	var line: Vector3 = ((foe["pos"] as Vector3) - from).normalized()
	line = (line + Vector3.UP * 0.000849).normalized()

	# 100 m at 760 m/s takes 0.132 s
	_check(sim.infantry.fire_player_round("alpha_1_sl", from, line), "A loaded rifle fires")
	_check(int(me["mag"]) == 4, "One pull of the trigger uses one round (5 -> 4)")
	sim.infantry.tick_projectiles(0.12)
	_check(is_equal_approx(float(foe["health"]), 100.0), "The round is still in flight at 0.12 s")
	sim.infantry.tick_projectiles(0.03)
	_check(is_equal_approx(float(foe["health"]), 22.0), "A body hit does 78 damage (100 -> 22)")

	# Without holding over, a round fired level drops 0.5 * 9.81 * (200 / 760)^2 = 0.34 m by 200 m
	sim.infantry.projectiles.clear()
	sim.infantry.fire_player_round("alpha_1_sl", Vector3(50.0, 500.0, -230.0), Vector3.RIGHT)
	sim.infantry.tick_projectiles(200.0 / 760.0)
	_check(absf(500.0 - float(sim.infantry.projectiles[0]["pos"].y) - 0.34) < 0.01, "Bullets drop 0.34 m in 200 m")

	me["mag"] = 0
	_check(not sim.infantry.fire_player_round("alpha_1_sl", from, line), "D11: an empty rifle does not fire")
	me["rounds"] = 3
	_check(sim.infantry.reload_player_weapon("alpha_1_sl") == 3 and int(me["rounds"]) == 0, "D11: reloading takes rounds from the pouches")
	sim.return_to_hq()
	sim.reset_vertical_slice_state()

func _test_wounds_and_field_death() -> void:
	var gs: Node = root.get_node("GameState")
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	var men: Dictionary = {}
	sim.swap_to_entity("alpha_1_sl")
	sim.player_fell.connect(func(id: String, _text: String) -> void: men["fell"] = id, CONNECT_ONE_SHOT)
	sim.infantry.damage(sim.get_entity("alpha_1_sl"), 500.0)
	_check(sim.get_entity("alpha_1_sl")["status"] == "dead", "D6: the possessed soldier is dead for good")
	_check(sim.possessed_entity_id == "hq_commander" and men.get("fell") == "alpha_1_sl", "D6: control returns to the Commander at HQ")
	_check(gs.current_mode == gs.Mode.HQ_ON_FOOT and sim.sector_result.is_empty(), "D6: losing a swapped soldier does not end the campaign")
	_check(not sim.swap_to_entity("alpha_1_sl"), "D3: a dead soldier cannot be taken over")

	# A casualty bleeds out after 150 s unless treated
	var hurt: Dictionary = sim.get_entity("alpha_5_rfl")
	hurt["status"] = "down"
	hurt["bleed_sec"] = 150.0
	sim.step_simulation(149.0)
	_check(hurt["status"] == "down", "A casualty is still alive at 149 s")
	sim.step_simulation(2.0)
	_check(hurt["status"] == "dead", "An untreated casualty dies after 150 s")
	sim.reset_vertical_slice_state()

func _test_map_table_orders_take_time() -> void:
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	sim.issue_squad_order("alpha", "ADVANCE", Vector2(400.0, -40.0))
	sim.step_simulation(11.0)
	_check(sim.squads["alpha"]["order"] == "HOLD", "D12: an order is still on the wire at 11 s")
	sim.step_simulation(1.5)
	_check(sim.squads["alpha"]["order"] == "ADVANCE", "D12: the squad has its order after 12 s")
	sim.issue_squad_order("bravo", "FOLLOW", Vector2(320.0, 40.0), true)
	_check(sim.squads["bravo"]["order"] == "FOLLOW", "An order shouted on the spot is heard at once")
	sim.reset_vertical_slice_state()

func _test_fire_mission_fires_three_shells() -> void:
	var gs: Node = root.get_node("GameState")
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	gs.artillery_shell_crates = 5
	sim.order_fire_mission_at(Vector2(450.0, -230.0))
	_check(gs.artillery_shell_crates == 4, "D11: the first shell goes at once (5 -> 4)")
	for _i in range(30):
		sim.step_simulation(1.0)
	_check(gs.artillery_shell_crates == 2, "D11: a mission uses three shells in all (5 -> 2)")
	_check(sim.craters.size() == 3, "D17: a mission leaves three craters")
	_check(_flat_distance(sim.craters[0]["pos"], Vector3(450.0, 0.0, -230.0)) < 0.01, "D17: the first round lands on the mark")
	for c in sim.craters:
		_check(_flat_distance(c["pos"], Vector3(450.0, 0.0, -230.0)) <= 11.01, "D17: later rounds land within 11 m of it")
	_check(sim.order_fire_mission_at(Vector2(1000.0, 38.0)).contains("outside"), "D17: a target at 972 m is out of range")
	sim.reset_vertical_slice_state()
	gs.artillery_shell_crates = 18

func _test_support_requests() -> void:
	var gs: Node = root.get_node("GameState")
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	gs.artillery_shell_crates = 5
	sim.post_support_request("alpha", "fire", Vector2(450.0, -230.0), "Pinned down.")
	sim.post_support_request("alpha", "fire", Vector2(450.0, -230.0), "Pinned down.")
	_check(sim.support_requests.size() == 1, "D16: a squad has at most one call waiting")
	sim.answer_support_request(int(sim.support_requests[0]["id"]), false)
	_check(sim.support_requests.is_empty() and gs.artillery_shell_crates == 5, "D11: a refused call costs nothing")
	sim.post_support_request("alpha", "fire", Vector2(450.0, -230.0), "Pinned down.")
	sim.answer_support_request(int(sim.support_requests[0]["id"]), true)
	_check(gs.artillery_shell_crates == 4, "D11: an approved call fires a real shell")
	sim.post_support_request("bravo", "fire", Vector2(450.0, 80.0), "Pinned down.")
	sim.step_simulation(89.0)
	_check(sim.support_requests.size() == 1, "A call waits 90 s for an answer")
	sim.step_simulation(2.0)
	_check(sim.support_requests.is_empty(), "An unanswered call goes stale")
	sim.reset_vertical_slice_state()
	gs.artillery_shell_crates = 18

func _test_player_truck_handling() -> void:
	var gs: Node = root.get_node("GameState")
	var sim: Node = root.get_node("SectorSim")
	gs.sim_seconds = 7.0 * 3600.0
	sim.reset_vertical_slice_state()
	var truck: Dictionary = sim.get_entity("logi_truck_1")
	# Open field, heading east (yaw -90 deg). Pulling away at 2.6 m/s2 reaches the 5.5 m/s field limit in 2.1 s
	truck["pos"] = Vector3(100.0, 0.0, -230.0)
	truck["yaw_rad"] = -PI * 0.5
	for _i in range(60):
		sim.drive_truck(1.0, 0.0, 0.05)
	_check(absf(float(truck["speed"]) - 5.5) < 0.01, "Mud holds a truck to 5.5 m/s off the road")
	_check(absf(float(truck["pos"].z) + 230.0) < 0.05 and float(truck["pos"].x) > 105.0, "The truck drives where it points")

	# Main road in the rear, on the straight from (-130, -14) to (-30, -24)
	truck["speed"] = 0.0
	truck["pos"] = Vector3(-125.0, 0.0, -14.5)
	truck["yaw_rad"] = sim.yaw_from_direction(Vector3(100.0, 0.0, -10.0))
	for _i in range(110):
		sim.drive_truck(1.0, 0.0, 0.05)
	_check(absf(float(truck["speed"]) - 12.5) < 0.01, "The same truck reaches 12.5 m/s on the road")

	truck["speed"] = 0.0
	truck["pos"] = Vector3(312.0, 0.0, -100.0)
	truck["yaw_rad"] = -PI * 0.5
	for _i in range(120):
		sim.drive_truck(1.0, 0.0, 0.05)
	_check(float(truck["pos"].x) < 326.0, "A hedge stops the truck")
	sim.reset_vertical_slice_state()

func _test_sector_is_won_and_lost() -> void:
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	for ent in sim.entities.values():
		if ent["faction"] == "enemy":
			_place(sim, ent["id"], Vector2(880.0, -24.0))
	var village := Vector2(640.0, 8.0)
	for id in ["alpha_1_sl", "alpha_2_mg"]:
		_place(sim, id, village)
	for _i in range(50):
		sim.step_simulation(1.0)
	_check(sim.sector_result.is_empty(), "D7: two men are too few to hold the village")
	_place(sim, "alpha_3_medic", village)
	for _i in range(39):
		sim.step_simulation(1.0)
	_check(sim.sector_result.is_empty(), "D7: the village must be held for 40 s")
	for _i in range(2):
		sim.step_simulation(1.0)
	_check(sim.sector_result == "victory", "D7: three men holding the village for 40 s win the sector")

	sim.reset_vertical_slice_state()
	for id in ["east_1_1_sl", "east_1_2_mg"]:
		_place(sim, id, Vector2(20.0, 0.0))
	for _i in range(41):
		sim.step_simulation(1.0)
	_check(sim.sector_result == "defeat", "D7: an enemy holding HQ for 40 s ends the sector")

	sim.reset_vertical_slice_state()
	for ent in sim.entities.values():
		if ent["faction"] == "enemy":
			ent["status"] = "dead"
	sim.step_simulation(1.0)
	_check(sim.sector_result.is_empty(), "D7: the enemy fights on while he has replacements")
	sim.reserves["enemy"] = 0
	sim.step_simulation(1.0)
	_check(sim.sector_result == "victory", "D7: an enemy with no men and no replacements is beaten")
	sim.reset_vertical_slice_state()

func _test_weather_follows_the_clock() -> void:
	var gs: Node = root.get_node("GameState")
	var sim: Node = root.get_node("SectorSim")
	var w: GDScript = load("res://scripts/core/weather_model.gd")
	_check(is_equal_approx(w.daylight(12.0 * 3600.0), 1.0) and is_equal_approx(w.daylight(0.0), 0.0), "D15: noon is light and midnight is dark")
	_check(w.visibility(24.0 * 3600.0) <= 0.25, "D15: at night men see a quarter as far at best")
	sim.reset_vertical_slice_state()
	gs.sim_seconds = 7.0 * 3600.0
	gs.set_mode(gs.Mode.BUNK)
	sim.advance_rest(4.0)
	gs.set_mode(gs.Mode.HQ_ON_FOOT)
	_check(absf(w.hour_of(gs.sim_seconds) - 11.0) < 0.001, "D4: sleeping 4 h from 07:00 wakes at 11:00")
	_check(is_equal_approx(w.rain(gs.sim_seconds), w.rain(11.0 * 3600.0)), "D4: the weather after a sleep depends only on the clock")
	var driest := 1.0
	var wettest := 0.0
	for h in range(24):
		driest = minf(driest, w.rain(h * 3600.0))
		wettest = maxf(wettest, w.rain(h * 3600.0))
	_check(driest < 0.05 and wettest > 0.9, "D13: one day has both dry spells and heavy rain")
	gs.sim_seconds = 7.0 * 3600.0
	sim.reset_vertical_slice_state()

func _test_planner_finds_cheapest_plan() -> void:
	var planner: GDScript = load("res://scripts/ai/goap_planner.gd")
	var calm := {"under_fire": false}
	# SeekCover 2 + WaitForLull 1 = 3, against HugGround 7
	var r: Dictionary = planner.plan({"under_fire": true, "cover_nearby": true}, calm)
	_check(r["plan"] == ["SeekCover", "WaitForLull"] and is_equal_approx(r["cost"], 3.0), "D19: under fire near cover, a man takes cover")
	r = planner.plan({"under_fire": true, "has_smoke": true}, calm)
	_check(r["plan"] == ["PopSmoke", "CrawlClear"], "D19: with no cover, he uses smoke")
	r = planner.plan({"under_fire": true}, calm)
	_check(r["plan"] == ["HugGround"], "D19: with neither, he hugs the ground")
	r = planner.plan({"wounded": true}, {"wounded": false})
	_check((r["plan"] as Array).is_empty() and (r["blocked"] as Array).has("has_bandage"), "D19: an impossible goal names what is missing")

func _test_enemy_commander_uses_reports_only() -> void:
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	var boss: RefCounted = load("res://scripts/ai/enemy_commander.gd").new()
	sim.sector_time = 500.0
	boss.tick(3.0)
	_check(sim._fire_missions.is_empty(), "D12: enemy mortars stay silent while nothing is reported")
	# Reported at (323, -100); the man has since moved to (300, 40)
	sim._queue_intel_observation("alpha_5_rfl", "Alpha-5", Vector3(323.0, 0.9, -100.0), "East-1 SL", 0.0, "enemy")
	sim._tick_pending_intel(0.1)
	_place(sim, "alpha_5_rfl", Vector2(300.0, 40.0))
	boss.tick(3.0)
	_check(sim._fire_missions.size() == 1, "D12: a report brings mortar fire")
	if sim._fire_missions.size() == 1:
		_check((sim._fire_missions[0]["target"] as Vector2).distance_to(Vector2(323.0, -100.0)) < 0.01, "D12: mortars aim at the reported position, not the real one")
	sim.reset_vertical_slice_state()

## Four sector minutes with every brain running: the front has to be alive without the player.
func _test_squads_fight_on_their_own() -> void:
	var gs: Node = root.get_node("GameState")
	var sim: Node = root.get_node("SectorSim")
	var ai: Node = root.get_node("AIDirector")
	gs.reset_stocks()
	gs.sim_seconds = 7.0 * 3600.0
	ai.enabled = true
	sim.reset_vertical_slice_state()
	var seen := {"shots": 0}
	var count := func(_shot: Dictionary) -> void: seen["shots"] += 1
	sim.shot_fired.connect(count)
	for _i in range(2400):
		sim.step_simulation(0.1)
	sim.shot_fired.disconnect(count)
	_check(int(seen["shots"]) > 20, "D13: the squads open fire on each other unprompted (%d shots)" % seen["shots"])
	_check(not sim.perceived_contacts.is_empty(), "D12: sightings reach the Map Table")
	_check(not sim.squad_reports.is_empty(), "D12: squads report in")
	var inspector := "\n".join(ai.get_summaries())
	_check(inspector.contains("Goal:") and inspector.contains("Plan:") and inspector.contains("Blocked:"), "D19: the F3 inspector lists live plans")
	ai.enabled = false
	gs.reset_stocks()
	gs.sim_seconds = 7.0 * 3600.0
	sim.reset_vertical_slice_state()

func _test_hq_sheets_and_pick_lists() -> void:
	var gs: Node = root.get_node("GameState")
	var sim: Node = root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var table: Control = load("res://scripts/ui/map_table_view.gd").new()
	layer.add_child(table)
	_check(table.size.x > 100.0 and table.size.y > 100.0, "D2: the map sheet fills the screen")
	table._rebuild()
	_check(table._actions.size() <= 9, "D16: Map Table list stays within nine entries")
	var there: Vector2 = table._to_world(table._to_px(Vector2(323.0, -46.0)))
	_check(there.distance_to(Vector2(323.0, -46.0)) < 0.01, "D2: a click on the map lands where it was drawn")

	sim.post_support_request("alpha", "fire", Vector2(450.0, -100.0), "Pinned down.")
	sim.post_support_request("bravo", "fallback", Vector2(260.0, 40.0), "Too few left.")
	var desk: Control = load("res://scripts/ui/radio_desk_view.gd").new()
	layer.add_child(desk)
	desk._rebuild()
	_check(desk._actions.size() == 9, "D16: Radio Desk stays at nine entries even with two calls waiting")
	layer.free()
	sim.reset_vertical_slice_state()
	gs.artillery_shell_crates = 18

