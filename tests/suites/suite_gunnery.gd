extends RefCounted
## Howitzer flight, the four difficulty steps, fall-of-shot reports and finite enemy supply
## (D11, D12, D17).

func run(t: SceneTree) -> void:
	_test_shell_flight(t)
	_test_manual_gun(t)
	_test_assisted_gun(t)
	_test_corrections(t)
	_test_enemy_supply_is_finite(t)
	_test_sound_waits_while_paused(t)

func _test_shell_flight(t: SceneTree) -> void:
	# Without air: R = v^2 sin(2 el) / g. At 198 m/s and 100 mils (5.625 deg): 39204 * 0.19509 / 9.81
	# = 779.6 m from ground level. The muzzle is 1.1 m up, which adds about 1.1 / tan(5.625 deg) = 11.2 m,
	# and drag of 5.31e-5 per metre takes off about k R / 3 * 2 = 2.8 %. So 760 to 791 m.
	var r := Ballistics.level_range(100.0, 1)
	t.check(r > 760.0 and r < 791.0, "D17: charge 1 at 100 mils carries about 775 m (%.0f m)" % r)
	for range_m in [120.0, 414.0, 655.0, 880.0]:
		for charge in [1, 4, 7]:
			var back := Ballistics.level_range(Ballistics.elevation_for(range_m, charge), charge)
			t.check(absf(back - range_m) < 0.5, "D17: firing table at %.0f m, charge %d, is flown back to %.1f m" % [range_m, charge, back])
	# 600 m at 472 m/s is 1.27 s without air; at 198 m/s it is 3.03 s
	t.check(absf(Ballistics.flight_time(600.0, 7) - 1.29) < 0.03, "D17: charge 7 needs 1.3 s for 600 m")
	t.check(absf(Ballistics.flight_time(600.0, 1) - 3.09) < 0.06, "D17: charge 1 needs 3.1 s for 600 m")
	# A steady cross wind of 9 m/s pushes sideways at about k v w = 5.31e-5 * 198 * 9 = 0.0946 m/s^2,
	# so 0.5 * 0.0946 * 3.09^2 = 0.45 m over a 600 m shot.
	var shot := Ballistics.fly(Vector3(0, 1.1, 0), 90.0, Ballistics.elevation_for(600.0, 1), 1, Vector2(0.0, 9.0))
	t.check(absf((shot["pos"] as Vector3).z - 0.45) < 0.05, "D17: a 9 m/s cross wind moves a 600 m shot 0.45 m (%.2f)" % shot["pos"].z)
	t.check(absf(Ballistics.site_mil(3.0, 600.0) - 5.09) < 0.01, "D17: 3 m higher at 600 m is 5.09 mils")

func _test_manual_gun(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var sim: Node = t.root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	gs.artillery_difficulty = 2
	sim.swap_to_entity("gun_105mm_1")
	var gun: Dictionary = sim.get_entity("gun_105mm_1")
	t.check(sim.gun_is_manual(gun), "D17: a player on the manual step lays the gun himself")
	gun["azimuth_deg"] = 90.0
	gun["elevation_mil"] = 0.0
	sim.adjust_gun_dials(-160.0, 80.0)
	t.check(is_equal_approx(float(gun["azimuth_deg"]), 81.0), "D17: 160 mils left of east is a bearing of 081")
	t.check(is_equal_approx(float(gun["elevation_mil"]), 80.0), "D17: the elevation dial reads 80 mils")
	sim.adjust_gun_dials(0.0, -200.0)
	t.check(float(gun["elevation_mil"]) == 0.0, "D17: the barrel stops at level")
	# Too flat: at 30 mils charge 1 tops out near 1.1 + 660 * tan(1.69 deg) / 4 = 5 m, under the 6 m ridge
	gun["azimuth_deg"] = 88.0
	gun["elevation_mil"] = 24.0
	var short: Vector3 = sim.compute_gun_impact_point()
	t.check(short.x < 330.0, "D17: a shell fired too flat hits the ridge in front (%.0f m east)" % short.x)
	gun["elevation_mil"] = 80.0
	var long: Vector3 = sim.compute_gun_impact_point()
	t.check(long.x > 560.0, "D17: a steeper one clears it and reaches the village (%.0f m east)" % long.x)
	t.check(sim.set_gun_charge(7).contains("7") and int(gun["charge"]) == 7, "D17: the player picks the charge")
	sim.load_gun_shell()
	sim.set_gun_charge(2)
	t.check(int(gun["charge"]) == 7, "D17: the charge cannot change once the breech is shut")
	gs.artillery_difficulty = 1
	t.check(not sim.gun_is_manual(gun), "D17: below step 2 the crew allows for ridge and height")
	sim.return_to_hq()
	sim.reset_vertical_slice_state()
	gs.artillery_shell_crates = 18

func _test_assisted_gun(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var sim: Node = t.root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	gs.artillery_difficulty = 0
	sim.swap_to_entity("gun_105mm_1")
	t.check(sim.set_gun_target(Vector2(2000.0, 0.0)).contains("outside"), "D17: the crew refuses a target out of range")
	# Target due south-east of the pit at (328, 338): bearing 135 deg, range 424.3 m. From the registration
	# lay of 84.7 deg that is 50.3 deg of traverse, at 9 deg/s 5.6 s.
	sim.set_gun_target(Vector2(328.0, 338.0))
	sim.step_simulation(5.0)
	t.check(sim.gun_is_laying(), "D17: the crew is still turning the gun after 5 s")
	sim.step_simulation(1.0)
	t.check(not sim.gun_is_laying(), "D17: the gun is laid after 6 s")
	var at: Vector3 = sim.compute_gun_impact_point()
	t.check(Vector2(at.x, at.z).distance_to(Vector2(328.0, 338.0)) < 0.05, "D17: it is laid on the chosen target")
	gs.artillery_difficulty = 1
	sim.return_to_hq()
	sim.reset_vertical_slice_state()

func _test_corrections(t: SceneTree) -> void:
	var sim: Node = t.root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	# Gun at (28, 38), target due east at (628, 38). A shell at (578, 58) is 50 m short and, looking east,
	# 20 m to the right (south), so the observer calls "Add 50, left 20".
	var shell := {"aim": Vector2(628.0, 38.0), "gun_pos": Vector3(28.0, 0.0, 38.0)}
	var miss: Dictionary = sim._measure_miss(shell, Vector2(578.0, 58.0))
	t.check(is_equal_approx(float(miss["long"]), -50.0) and is_equal_approx(float(miss["right"]), 20.0), "D17: short by 50 and right by 20")
	t.check(sim._correction_words(miss) == "Add 50, left 20.", "D17: the observer says \"Add 50, left 20.\"")
	t.check(sim._correction_words(sim._measure_miss(shell, Vector2(630.0, 36.0))) == "On target. Fire for effect.", "D17: 2 m off is on target")
	# A reported enemy nearer to the burst takes over as the mark
	sim.perceived_contacts["x"] = {"entity_id": "x", "reported_pos": Vector3(600.0, 0.0, 58.0), "observed_sim_sec": 0.0}
	t.check(sim._correction_words(sim._measure_miss(shell, Vector2(578.0, 58.0))) == "Add 20.", "D12: corrections run from the reported enemy")
	sim.reset_vertical_slice_state()

func _test_enemy_supply_is_finite(t: SceneTree) -> void:
	var sim: Node = t.root.get_node("SectorSim")
	sim.reset_vertical_slice_state()
	t.check(sim.enemy_forward_crates == 12 and sim.enemy_rear_crates == 60, "D11: the enemy starts with the player's stocks")
	sim.enemy_forward_crates = 1
	t.check(sim.take_supply_crate(sim.squads["east_1"]), "D11: his last crate can be drawn")
	t.check(not sim.take_supply_crate(sim.squads["east_1"]), "D11: after that his squads go without")
	sim._tick_enemy_supply(240.0)
	t.check(sim.enemy_forward_crates == 10 and sim.enemy_rear_crates == 50, "D11: a lorry load moves 10 crates forward")
	sim.enemy_rear_crates = 4
	sim._tick_enemy_supply(240.0)
	t.check(sim.enemy_forward_crates == 14 and sim.enemy_rear_crates == 0, "D11: it cannot bring more than the rear has")
	sim.reset_vertical_slice_state()

func _test_sound_waits_while_paused(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var audio: Node = t.root.get_node("AudioAcoustics")
	audio._pending_events.clear()
	audio._ambient_timer = 1000.0
	audio.set_listener_position(Vector3.ZERO)
	audio.queue_world_sound("rifle", Vector3(343.0, 0.0, 0.0))
	gs.set_mode(gs.Mode.MAP_TABLE)
	gs.set_time_speed(0.0)
	audio._process(5.0)
	t.check(audio._pending_events.size() == 1, "D4/D14: a shot 343 m away stays in the air while the clock is paused")
	gs.set_time_speed(1.0)
	audio._process(0.9)
	t.check(audio._pending_events.size() == 1, "D14: and still needs its full second afterwards")
	audio._process(0.2)
	t.check(audio._pending_events.is_empty(), "D14: it arrives after 1.0 s of running time")
	gs.set_mode(gs.Mode.HQ_ON_FOOT)
	audio._ambient_timer = 4.0
