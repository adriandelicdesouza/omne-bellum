class_name SuiteVehicles
extends RefCounted
## Authoritative invariant suite for VehicleRegistry: multi-crew seats, D3 handoff grace,
## D4 scaled simulation clock, driving/fuel kinematics, turret traverse/gunnery,
## sloped armor ballistics, subsystem immobilization/repair, NaN safety, and JSON save/load.
## Every expected numerical value is derived independently by hand calculation.


func run(t: SceneTree) -> void:
	_test_all_eight_blueprints(t)
	_test_sloped_armor_penetration_and_crits(t)
	_test_ballistic_and_he_damage_profiles(t)
	_test_tracks_immobilization_engine_cap_and_repair(t)
	_test_multi_crew_seats_enemy_block_and_grace(t)
	_test_pause_invariance_and_nan_rejection(t)
	_test_kinematics_steering_and_fuel_burn(t)
	_test_turret_traverse_ammo_and_firing(t)
	_test_corrupt_deserialize_and_json_roundtrip(t)


func _test_all_eight_blueprints(t: SceneTree) -> void:
	var reg := VehicleRegistry.new()
	var spawned_ids: Array[String] = []
	reg.vehicle_spawned.connect(func(vid: String) -> void: spawned_ids.append(vid))

	var expected_specs: Array[Dictionary] = [
		{"id": "logi_truck", "hp": 900.0, "fuel_cap": 100.0, "fuel_type": "diesel", "slots": 15, "seats": 2, "ammo": ""},
		{"id": "flatbed_truck", "hp": 1100.0, "fuel_cap": 140.0, "fuel_type": "diesel", "slots": 60, "seats": 2, "ammo": ""},
		{"id": "harvester", "hp": 1400.0, "fuel_cap": 160.0, "fuel_type": "diesel", "slots": 25, "seats": 2, "ammo": ""},
		{"id": "armored_car", "hp": 1350.0, "fuel_cap": 110.0, "fuel_type": "diesel", "slots": 4, "seats": 2, "ammo": "ammo_mg"},
		{"id": "halftrack_apc", "hp": 1850.0, "fuel_cap": 150.0, "fuel_type": "diesel", "slots": 8, "seats": 8, "ammo": "ammo_mg"},
		{"id": "light_tank", "hp": 2400.0, "fuel_cap": 180.0, "fuel_type": "petrol", "slots": 2, "seats": 3, "ammo": "shell_tank_75"},
		{"id": "medium_tank", "hp": 3400.0, "fuel_cap": 220.0, "fuel_type": "petrol", "slots": 2, "seats": 4, "ammo": "shell_tank_75"},
		{"id": "towed_howitzer", "hp": 950.0, "fuel_cap": 0.0, "fuel_type": "", "slots": 0, "seats": 2, "ammo": "shell_arty_105"},
	]

	t.check(ItemCatalog.VEHICLE_BLUEPRINTS.size() == 8, "Vehicles: ItemCatalog exposes all 8 blueprints")

	for i in range(expected_specs.size()):
		var spec: Dictionary = expected_specs[i]
		var bp_id: String = String(spec["id"])
		var fac: String = "friendly" if i < 6 else "enemy"
		var vid: String = reg.spawn_vehicle(bp_id, fac, Vector2i(i, -i), Vector3(float(i) * 10.0, 0.0, 0.0), 0.0, 0.5)
		t.check(not vid.is_empty(), "Vehicles: spawned blueprint %s (%s)" % [bp_id, vid])

		var v: Dictionary = reg.get_vehicle(vid)
		t.check(String(v["blueprint_id"]) == bp_id, "Vehicles: blueprint_id matches for " + bp_id)
		t.check(is_equal_approx(float(v["hp"]), float(spec["hp"])), "Vehicles: HP matches blueprint for " + bp_id)
		t.check(is_equal_approx(float(v["max_hp"]), float(spec["hp"])), "Vehicles: max_hp matches blueprint for " + bp_id)
		t.check(is_equal_approx(float(v["fuel_cap"]), float(spec["fuel_cap"])), "Vehicles: fuel_cap matches for " + bp_id)
		t.check(is_equal_approx(float(v["fuel"]), float(spec["fuel_cap"]) * 0.5), "Vehicles: initial 0.5 fuel ratio applied for " + bp_id)
		t.check(String(v["fuel_type"]) == String(spec["fuel_type"]), "Vehicles: fuel_type matches for " + bp_id)
		t.check((v["seats"] as Array).size() == int(spec["seats"]), "Vehicles: seat count matches for " + bp_id)
		t.check(String(v["selected_ammo"]) == String(spec["ammo"]), "Vehicles: default selected_ammo matches for " + bp_id)
		t.check(is_equal_approx(float(v["engine_hp"]), 100.0) and is_equal_approx(float(v["tracks_hp"]), 100.0) and is_equal_approx(float(v["turret_hp"]), 100.0), "Vehicles: all subsystems start at 100 HP for " + bp_id)
		var sp: Stockpile = v["stockpile"]
		t.check(sp != null and sp.capacity_crates == int(spec["slots"]), "Vehicles: Stockpile capacity matches cargo_slots for " + bp_id)

	t.check(spawned_ids.size() == 8, "Vehicles: vehicle_spawned emitted 8 times")
	t.check(reg.vehicles_for_faction("friendly").size() == 6, "Vehicles: vehicles_for_faction('friendly') returns 6")
	t.check(reg.vehicles_for_faction("enemy").size() == 2, "Vehicles: vehicles_for_faction('enemy') returns 2")
	t.check(reg.spawn_vehicle("nonexistent_tank", "friendly", Vector2i.ZERO, Vector3.ZERO).is_empty(), "Vehicles: unknown blueprint rejected")


func _test_sloped_armor_penetration_and_crits(t: SceneTree) -> void:
	var reg := VehicleRegistry.new()
	var dmg_events: Array[Dictionary] = []
	var destroyed_ids: Array[String] = []
	reg.vehicle_damaged.connect(func(vid: String, dmg: float, pen: bool) -> void:
		dmg_events.append({"id": vid, "dmg": dmg, "pen": pen})
	)
	reg.vehicle_destroyed.connect(func(vid: String) -> void: destroyed_ids.append(vid))

	# 1. Medium Tank facing North (-Z, yaw=0): front nominal = 95 mm, glacis slope = 35 deg.
	# Hand calc: effective_armor = 95.0 / cos(35 deg) = 95.0 / 0.81915204 = 115.9736 mm.
	var mt_id: String = reg.spawn_vehicle("medium_tank", "friendly", Vector2i.ZERO, Vector3.ZERO, 0.0)
	var bounce_res: Dictionary = reg.resolve_hit(mt_id, Vector3(0.0, 0.0, 1.0), 600.0, 115.0, "ap")
	t.check(bool(bounce_res["ok"]) and String(bounce_res["face"]) == "front", "Armor: Southbound round strikes North-facing front plate")
	t.check(absf(float(bounce_res["effective_armor_mm"]) - 115.9736) < 0.01, "Armor: medium_tank 35 deg glacis yields 115.97 mm effective")
	t.check(not bool(bounce_res["penetrated"]) and is_equal_approx(float(bounce_res["damage_applied"]), 0.0), "Armor: 115 mm AP bounces off 115.97 mm sloped medium_tank front")
	t.check(is_equal_approx(float(reg.get_vehicle(mt_id)["hp"]), 3400.0), "Armor: bounced shot preserves full 3400 HP")
	t.check(dmg_events.size() == 1 and not bool(dmg_events[0]["pen"]) and is_equal_approx(float(dmg_events[0]["dmg"]), 0.0), "Armor: vehicle_damaged emits ricochet signal")

	# 30 deg horizontal hull angling on medium_tank front:
	# cos(35 deg) * cos(30 deg) = 0.709406 -> effective = 95.0 / 0.709406 = 133.9148 mm.
	# A 130 mm AP shell bounces off angled glacis even though it would penetrate dead-on (115.97 mm)!
	var angled_dir := Vector3(-sin(deg_to_rad(30.0)), 0.0, cos(deg_to_rad(30.0)))
	var angled_res: Dictionary = reg.resolve_hit(mt_id, angled_dir, 600.0, 130.0, "ap")
	t.check(absf(float(angled_res["effective_armor_mm"]) - 133.9148) < 0.02, "Armor: 30 deg angled medium_tank glacis yields 133.91 mm effective")
	t.check(not bool(angled_res["penetrated"]), "Armor: 130 mm AP bounces off 30 deg angled medium_tank front")

	# High-velocity 135 mm AP dead-on penetrates 115.97 mm glacis for full 600 damage (3400 -> 2800).
	var pen_res: Dictionary = reg.resolve_hit(mt_id, Vector3(0.0, 0.0, 1.0), 600.0, 135.0, "ap")
	t.check(bool(pen_res["penetrated"]) and not bool(pen_res["crit"]), "Armor: 135 mm AP penetrates medium_tank front without rear/top crit")
	t.check(is_equal_approx(float(pen_res["damage_applied"]), 600.0), "Armor: frontal penetration deals exact 600.0 damage")
	t.check(is_equal_approx(float(reg.get_vehicle(mt_id)["hp"]), 2800.0), "Armor: medium_tank HP drops 3400 -> 2800")

	# 2. Light Tank facing East (+X, yaw = -PI/2): front nominal = 55 mm, glacis slope = 25 deg.
	# Hand calc: effective_armor = 55.0 / cos(25 deg) = 55.0 / 0.90630779 = 60.6858 mm.
	# World-space Westbound round (-1, 0, 0) strikes the East-facing front glacis!
	var lt_id: String = reg.spawn_vehicle("light_tank", "enemy", Vector2i.ZERO, Vector3.ZERO, -PI * 0.5)
	var lt_front_bounce: Dictionary = reg.resolve_hit(lt_id, Vector3(-1.0, 0.0, 0.0), 160.0, 40.0, "at")
	t.check(String(lt_front_bounce["face"]) == "front", "Armor: Westbound round hits East-facing light_tank front")
	t.check(absf(float(lt_front_bounce["effective_armor_mm"]) - 60.6858) < 0.01, "Armor: light_tank 25 deg glacis yields 60.69 mm effective")
	t.check(not bool(lt_front_bounce["penetrated"]), "Armor: 40 mm AT rifle bounces off 60.69 mm light_tank front")

	# Eastbound round (+1, 0, 0) strikes East-facing light_tank REAR (nominal 25 mm, unsloped -> 25 mm).
	# 40 mm AT rifle penetrates rear for 1.35x crit: 160 * 1.35 = 216.0 dmg (2400 -> 2184), engine_hp -16 (100 -> 84).
	var lt_rear_crit: Dictionary = reg.resolve_hit(lt_id, Vector3(1.0, 0.0, 0.0), 160.0, 40.0, "at")
	t.check(String(lt_rear_crit["face"]) == "rear" and bool(lt_rear_crit["penetrated"]) and bool(lt_rear_crit["crit"]), "Armor: Eastbound round crits East-facing light_tank rear")
	t.check(is_equal_approx(float(lt_rear_crit["damage_applied"]), 216.0), "Armor: rear AP crit deals exact 1.35x (160 * 1.35 = 216.0)")
	t.check(is_equal_approx(float(reg.get_vehicle(lt_id)["hp"]), 2184.0), "Armor: light_tank HP drops 2400 -> 2184")
	t.check(is_equal_approx(float(reg.get_vehicle(lt_id)["engine_hp"]), 84.0), "Armor: rear hull penetration spalls engine_hp 100 -> 84")

	# Top plunging hit (0, -1, 0) on light_tank roof (18 mm) -> 1.35x crit: 200 * 1.35 = 270.0 (2184 -> 1914).
	var lt_top_crit: Dictionary = reg.resolve_hit(lt_id, Vector3(0.0, -1.0, 0.0), 200.0, 30.0, "ap")
	t.check(String(lt_top_crit["face"]) == "top" and bool(lt_top_crit["crit"]), "Armor: plunging vertical hit classifies as top crit")
	t.check(is_equal_approx(float(lt_top_crit["damage_applied"]), 270.0), "Armor: top AP crit deals exact 270.0")
	t.check(is_equal_approx(float(reg.get_vehicle(lt_id)["hp"]), 1914.0), "Armor: light_tank HP drops 2184 -> 1914")

	# 3. Armored Car (15 deg glacis: 20 / cos(15) = 20.7055 mm) & destruction clearing crew seats.
	var ac_id: String = reg.spawn_vehicle("armored_car", "enemy", Vector2i.ZERO, Vector3.ZERO, 0.0)
	reg.enter_seat(ac_id, "crew_driver", "DRIVER", false, "enemy")
	reg.enter_seat(ac_id, "crew_gunner", "GUNNER", false, "enemy")
	var ac_bounce: Dictionary = reg.resolve_hit(ac_id, Vector3(0.0, 0.0, 1.0), 95.0, 20.5, "ap")
	t.check(absf(float(ac_bounce["effective_armor_mm"]) - 20.7055) < 0.01 and not bool(ac_bounce["penetrated"]), "Armor: armored_car 15 deg glacis (20.71 mm) bounces 20.5 mm AP")

	# Lethal rear hit (10 mm rear): 1100 * 1.35 = 1485 >= 1350 HP -> destroys and clears crew.
	var kill_res: Dictionary = reg.resolve_hit(ac_id, Vector3(0.0, 0.0, -1.0), 1100.0, 100.0, "ap")
	t.check(bool(kill_res["destroyed"]) and bool(reg.get_vehicle(ac_id)["destroyed"]), "Armor: lethal hit marks armored_car destroyed")
	t.check(is_equal_approx(float(reg.get_vehicle(ac_id)["hp"]), 0.0), "Armor: destroyed vehicle HP clamped to 0")
	t.check(reg.find_actor_vehicle("crew_driver").is_empty() and reg.find_actor_vehicle("crew_gunner").is_empty(), "Armor: destruction clears all crew seats cleanly")
	t.check(destroyed_ids == [ac_id], "Armor: vehicle_destroyed emitted once")
	t.check(reg.enter_seat(ac_id, "late_crew", "DRIVER") == -1, "Armor: destroyed vehicle rejects seat entry")
	t.check(not bool(reg.resolve_hit(ac_id, Vector3(0.0, 0.0, 1.0), 500.0, 100.0, "ap")["ok"]), "Armor: hitting already-destroyed vehicle returns ok=false without duplicate emit")
	t.check(destroyed_ids.size() == 1, "Armor: vehicle_destroyed not double-emitted")


func _test_ballistic_and_he_damage_profiles(t: SceneTree) -> void:
	var reg := VehicleRegistry.new()
	var mt_id: String = reg.spawn_vehicle("medium_tank", "friendly", Vector2i.ZERO, Vector3.ZERO)
	var ac_id: String = reg.spawn_vehicle("armored_car", "friendly", Vector2i.ZERO, Vector3.ZERO)
	var truck_id: String = reg.spawn_vehicle("logi_truck", "friendly", Vector2i.ZERO, Vector3.ZERO)
	var flat_id: String = reg.spawn_vehicle("flatbed_truck", "friendly", Vector2i.ZERO, Vector3.ZERO)
	var harv_id: String = reg.spawn_vehicle("harvester", "friendly", Vector2i.ZERO, Vector3.ZERO)

	# Small arms ("ballistic") bounce off armor >= 15 mm (medium_tank front 95, armored_car front 20).
	var r_mt: Dictionary = reg.resolve_hit(mt_id, Vector3(0.0, 0.0, 1.0), 78.0, 10.0, "ballistic")
	var r_ac: Dictionary = reg.resolve_hit(ac_id, Vector3(0.0, 0.0, 1.0), 78.0, 10.0, "ballistic")
	t.check(not bool(r_mt["penetrated"]) and is_equal_approx(float(r_mt["damage_applied"]), 0.0), "Ballistic: rifle bounces off medium_tank")
	t.check(not bool(r_ac["penetrated"]) and is_equal_approx(float(r_ac["damage_applied"]), 0.0), "Ballistic: rifle bounces off armored_car front (>= 15 mm)")

	# Small arms damage soft vehicles: logi_truck, flatbed_truck, harvester.
	var r_tr: Dictionary = reg.resolve_hit(truck_id, Vector3(0.0, 0.0, 1.0), 78.0, 10.0, "ballistic")
	var r_fl: Dictionary = reg.resolve_hit(flat_id, Vector3(0.0, 0.0, 1.0), 78.0, 10.0, "ballistic")
	var r_hv: Dictionary = reg.resolve_hit(harv_id, Vector3(0.0, 0.0, 1.0), 78.0, 10.0, "ballistic")
	t.check(bool(r_tr["penetrated"]) and is_equal_approx(float(r_tr["damage_applied"]), 78.0), "Ballistic: rifle damages logi_truck (900 -> 822)")
	t.check(bool(r_fl["penetrated"]) and is_equal_approx(float(r_fl["damage_applied"]), 78.0), "Ballistic: rifle damages flatbed_truck")
	t.check(bool(r_hv["penetrated"]) and is_equal_approx(float(r_hv["damage_applied"]), 78.0), "Ballistic: rifle damages harvester")

	# HE vs heavy armor (>= 25 mm): 25% hull splash (520 * 0.25 = 130.0) + always hurts tracks (520 * 0.20 = 104 -> 0).
	var he_mt: Dictionary = reg.resolve_hit(mt_id, Vector3(0.0, 0.0, 1.0), 520.0, 35.0, "he")
	t.check(not bool(he_mt["penetrated"]) and is_equal_approx(float(he_mt["damage_applied"]), 130.0), "HE: heavy armor takes exact 25% hull splash (130.0)")
	t.check(is_equal_approx(float(reg.get_vehicle(mt_id)["hp"]), 3270.0), "HE: medium_tank HP drops 3400 -> 3270")
	t.check(is_equal_approx(float(reg.get_vehicle(mt_id)["tracks_hp"]), 0.0), "HE: heavy splash still strips tracks_hp 100 -> 0")

	# Explosive vs soft vehicle (< 25 mm): 100% hull damage (520.0) + tracks_hp damaged.
	var he_tr: Dictionary = reg.resolve_hit(truck_id, Vector3(0.0, 0.0, 1.0), 520.0, 35.0, "explosive")
	t.check(bool(he_tr["penetrated"]) and is_equal_approx(float(he_tr["damage_applied"]), 520.0), "HE: soft truck takes full 100% explosive damage (520.0)")
	t.check(is_equal_approx(float(reg.get_vehicle(truck_id)["hp"]), 302.0), "HE: logi_truck HP drops 822 -> 302")
	t.check(is_equal_approx(float(reg.get_vehicle(truck_id)["tracks_hp"]), 0.0), "HE: logi_truck tracks_hp drops 100 -> 0")


func _test_tracks_immobilization_engine_cap_and_repair(t: SceneTree) -> void:
	var reg := VehicleRegistry.new()
	var vid: String = reg.spawn_vehicle("light_tank", "friendly", Vector2i.ZERO, Vector3.ZERO, 0.0, 1.0)
	reg.enter_seat(vid, "driver_1", "DRIVER", false, "friendly")

	# Direct AP hit to tracks: 500 dmg * 0.20 = 100 tracks_hp -> tracks disabled (0.0), hull 2400 -> 1900.
	var hit_tr: Dictionary = reg.resolve_hit(vid, Vector3(0.0, 0.0, 1.0), 500.0, 120.0, "ap", "tracks")
	t.check(bool(hit_tr["penetrated"]) and is_equal_approx(float(reg.get_vehicle(vid)["tracks_hp"]), 0.0), "Subsys: direct track hit drops tracks_hp to 0")
	t.check(is_equal_approx(float(reg.get_vehicle(vid)["hp"]), 1900.0), "Subsys: hull HP drops 2400 -> 1900")

	# Immobilized tank cannot move, steer, or burn fuel.
	reg.set_driver_input(vid, 1.0, 0.5, 0.0)
	reg.tick(3.0)
	var v: Dictionary = reg.get_vehicle(vid)
	t.check((v["pos"] as Vector3).is_equal_approx(Vector3.ZERO), "Subsys: disabled tracks immobilize vehicle position")
	t.check(is_equal_approx(float(v["speed_mps"]), 0.0) and is_equal_approx(float(v["yaw_rad"]), 0.0), "Subsys: disabled tracks lock speed and hull yaw")
	t.check(is_equal_approx(float(v["fuel"]), 180.0), "Subsys: immobilized tank burns 0 fuel")

	# Repair requires bmats; 0 bmats fails cleanly without modifying state.
	var no_mats: Dictionary = {"bmats": 0}
	var rep_fail: Dictionary = reg.repair_vehicle(vid, 10.0, no_mats)
	t.check(not bool(rep_fail["ok"]) and is_equal_approx(float(v["tracks_hp"]), 0.0), "Repair: 0 bmats rejected cleanly")

	# 10.0 work points with 50 bmats: consumes 10 bmats (50 -> 40), hull +200 (1900 -> 2100), tracks +50 (0 -> 50).
	var mats: Dictionary = {"bmats": 50}
	var rep_ok: Dictionary = reg.repair_vehicle(vid, 10.0, mats)
	t.check(bool(rep_ok["ok"]) and int(mats["bmats"]) == 40, "Repair: 10 work consumes exact 10 bmats (50 -> 40)")
	t.check(is_equal_approx(float(v["hp"]), 2100.0) and is_equal_approx(float(v["tracks_hp"]), 50.0), "Repair: restores +200 hull HP and +50 tracks HP")

	# Damage engine to exact 50% (250 AP direct engine hit -> 250 * 0.20 = 50 engine_hp).
	reg.resolve_hit(vid, Vector3(0.0, 0.0, 1.0), 250.0, 120.0, "ap", "engine")
	t.check(is_equal_approx(float(v["engine_hp"]), 50.0), "Subsys: engine_hp drops 100 -> 50")

	# Light tank max_speed_mps = 11.5; at 50% engine_hp, top speed caps at exact 5.75 m/s!
	reg.set_driver_input(vid, 1.0, 0.0, 0.0)
	reg.tick(5.0)
	t.check(is_equal_approx(float(v["speed_mps"]), 5.75), "Subsys: 50% engine_hp caps light_tank speed at exact 5.75 m/s")
	t.check((v["pos"] as Vector3).z < -20.0, "Subsys: repaired tracks restore mobility")


func _test_multi_crew_seats_enemy_block_and_grace(t: SceneTree) -> void:
	var reg := VehicleRegistry.new()
	var seat_events: Array[Dictionary] = []
	reg.vehicle_seat_changed.connect(func(vid: String, idx: int, actor: String) -> void:
		seat_events.append({"id": vid, "idx": idx, "actor": actor})
	)

	var vid: String = reg.spawn_vehicle("light_tank", "friendly", Vector2i.ZERO, Vector3.ZERO, 0.0, 1.0)
	var s_driver: int = reg.enter_seat(vid, "player_cmd", "DRIVER", true, "friendly")
	t.check(s_driver == 0 and reg.find_actor_vehicle("player_cmd") == vid, "Crew: player enters DRIVER seat 0")

	# Occupied friendly tank blocks enemy entry!
	var blocked: int = reg.enter_seat(vid, "enemy_saboteur", "GUNNER", false, "enemy")
	t.check(blocked == -1 and reg.find_actor_vehicle("enemy_saboteur").is_empty(), "Crew: enemy faction blocked from occupied vehicle")

	# Friendly gunner boards seat 1.
	var s_gunner: int = reg.enter_seat(vid, "ai_gunner", "GUNNER", false, "friendly")
	t.check(s_gunner == 1, "Crew: friendly AI enters GUNNER seat 1")

	# Player switches from seat 0 (DRIVER) to seat 2 (COMMANDER); fails if target seat is occupied.
	t.check(not reg.switch_seat(vid, "player_cmd", 1), "Crew: switch_seat refuses occupied seat 1")
	t.check(reg.switch_seat(vid, "player_cmd", 2), "Crew: switch_seat moves player 0 -> 2 (COMMANDER)")
	var seats: Array = reg.get_vehicle(vid)["seats"]
	t.check(String(seats[0]["occupant_id"]).is_empty() and String(seats[2]["occupant_id"]) == "player_cmd" and bool(seats[2]["is_player"]), "Crew: seat swap preserves player flag and vacates old seat")
	t.check(is_equal_approx(float(reg.get_vehicle(vid)["grace_hold_sec"]), 0.0), "Crew: internal seat swap does NOT trigger exit grace")

	# Player exits -> triggers exact 5.0 s D3 handoff grace window!
	t.check(reg.exit_seat(vid, "player_cmd"), "Crew: player exits seat 2 cleanly")
	t.check(is_equal_approx(float(reg.get_vehicle(vid)["grace_hold_sec"]), 5.0), "D3: player exit triggers exact 5.0 s grace window")

	# AI driver boards seat 0 and floors throttle; tank MUST hold position during 5.0 s grace.
	t.check(reg.enter_seat(vid, "ai_driver", "DRIVER", false, "friendly") == 0, "Crew: AI driver takes vacated seat 0")
	reg.set_driver_input(vid, 1.0, 0.0, 0.0)
	reg.tick(3.0)
	t.check((reg.get_vehicle(vid)["pos"] as Vector3).is_equal_approx(Vector3.ZERO), "D3: vehicle holds position during grace window (t=3 s)")
	t.check(is_equal_approx(float(reg.get_vehicle(vid)["grace_hold_sec"]), 2.0), "D3: 2.0 s grace remaining after 3.0 s")

	# Next 3.0 s: 2.0 s finishes grace, remaining 1.0 s accelerates light_tank at 3.0 m/s^2 -> v=3.0, dist=1.5 m North (-Z).
	reg.tick(3.0)
	t.check(is_equal_approx(float(reg.get_vehicle(vid)["grace_hold_sec"]), 0.0), "D3: grace expires to 0.0")
	t.check(is_equal_approx(float(reg.get_vehicle(vid)["speed_mps"]), 3.0), "D3: resumes accelerating for 1.0 s post-grace (v=3.0 m/s)")
	t.check(absf((reg.get_vehicle(vid)["pos"] as Vector3).z - (-1.5)) < 0.001, "D3: travels exact 1.5 m in 1.0 s post-grace")

	# Unoccupied vehicle can be captured by enemy faction, then blocks friendly.
	reg.exit_seat(vid, "ai_driver")
	reg.exit_seat(vid, "ai_gunner")
	t.check(reg.enter_seat(vid, "enemy_driver", "DRIVER", false, "enemy") == 0, "Crew: enemy captures empty vehicle")
	t.check(String(reg.get_vehicle(vid)["faction"]) == "enemy", "Crew: captured vehicle faction flips to enemy")
	t.check(reg.enter_seat(vid, "friendly_late", "GUNNER", false, "friendly") == -1, "Crew: enemy-occupied vehicle now blocks friendly entry")
	t.check(seat_events.size() >= 6, "Crew: vehicle_seat_changed emitted across enter/swap/exit events")


func _test_pause_invariance_and_nan_rejection(t: SceneTree) -> void:
	var reg := VehicleRegistry.new()
	var fired_count: int = 0
	var damaged_count: int = 0
	reg.vehicle_fired.connect(func(_v: String, _w: String, _m: Vector3, _d: Vector3, _s: String) -> void: fired_count += 1)
	reg.vehicle_damaged.connect(func(_v: String, _dmg: float, _p: bool) -> void: damaged_count += 1)

	# NaN / INF spawn rejection
	t.check(reg.spawn_vehicle("light_tank", "friendly", Vector2i.ZERO, Vector3(NAN, 0.0, 0.0)).is_empty(), "Safety: NaN spawn pos rejected")
	t.check(reg.spawn_vehicle("light_tank", "friendly", Vector2i.ZERO, Vector3.ZERO, INF).is_empty(), "Safety: INF spawn yaw rejected")
	t.check(reg.spawn_vehicle("light_tank", "", Vector2i.ZERO, Vector3.ZERO).is_empty(), "Safety: empty faction rejected")

	var vid: String = reg.spawn_vehicle("light_tank", "friendly", Vector2i.ZERO, Vector3(5.0, 0.0, 10.0), 0.25, 1.0)
	reg.enter_seat(vid, "drv", "DRIVER")
	reg.enter_seat(vid, "gnr", "GUNNER")
	(reg.get_vehicle(vid)["stockpile"] as Stockpile).add_unboxed("shell_tank_75", 5)
	reg.set_driver_input(vid, 1.0, 0.5, 0.0)
	reg.set_gunner_input(vid, 1.0, 0.2, true)

	# D4 pause invariance + negative/NaN/INF dt rejection
	reg.tick(0.0)
	reg.tick(-2.0)
	reg.tick(NAN)
	reg.tick(INF)
	var v: Dictionary = reg.get_vehicle(vid)
	t.check((v["pos"] as Vector3).is_equal_approx(Vector3(5.0, 0.0, 10.0)), "D4: dt=0/neg/NaN/INF leaves pos unchanged")
	t.check(is_equal_approx(float(v["speed_mps"]), 0.0) and is_equal_approx(float(v["fuel"]), 180.0), "D4: dt=0 leaves speed and fuel unchanged")
	t.check(is_equal_approx(float(v["turret_yaw_rad"]), 0.0) and fired_count == 0, "D4: dt=0 neither traverses turret nor fires")
	t.check((v["stockpile"] as Stockpile).get_unboxed("shell_tank_75") == 5, "D4: dt=0 consumes 0 shells")

	# NaN / <= 0 rejection on resolve_hit, inputs, refuel, repair
	t.check(not bool(reg.resolve_hit(vid, Vector3(0.0, 0.0, 1.0), 0.0, 100.0)["ok"]), "Safety: 0 damage rejected")
	t.check(not bool(reg.resolve_hit(vid, Vector3(0.0, 0.0, 1.0), -100.0, 100.0)["ok"]), "Safety: negative damage rejected")
	t.check(not bool(reg.resolve_hit(vid, Vector3(0.0, 0.0, 1.0), NAN, 100.0)["ok"]), "Safety: NaN damage rejected")
	t.check(not bool(reg.resolve_hit(vid, Vector3(0.0, 0.0, 1.0), INF, 100.0)["ok"]), "Safety: INF damage rejected")
	t.check(not bool(reg.resolve_hit(vid, Vector3(0.0, 0.0, 1.0), 200.0, NAN)["ok"]), "Safety: NaN penetration rejected")
	t.check(not bool(reg.resolve_hit(vid, Vector3(NAN, 0.0, 1.0), 200.0, 100.0)["ok"]), "Safety: NaN incoming_dir rejected")
	t.check(damaged_count == 0 and is_equal_approx(float(v["hp"]), 2400.0), "Safety: rejected hits emit 0 signals and preserve HP")

	t.check(not reg.set_driver_input(vid, NAN, 0.0, 0.0), "Safety: NaN driver throttle rejected")
	t.check(not reg.set_gunner_input(vid, INF, 0.0, true), "Safety: INF gunner yaw rejected")
	t.check(is_equal_approx(reg.refuel_vehicle(vid, NAN), 0.0) and is_equal_approx(reg.refuel_vehicle(vid, -5.0), 0.0), "Safety: NaN/negative refuel rejected")
	t.check(not bool(reg.repair_vehicle(vid, NAN, {"bmats": 100})["ok"]), "Safety: NaN repair work rejected")


func _test_kinematics_steering_and_fuel_burn(t: SceneTree) -> void:
	var reg := VehicleRegistry.new()

	# logi_truck: accel = 4.0 m/s^2, max_speed = 14.5 m/s, fuel_cap = 100.0, burn = 0.10 / s.
	# Hand calc for 2.0 s full throttle straight North (-Z):
	# v = 4.0 * 2.0 = 8.0 m/s; dist = 0.5 * 4.0 * 2^2 = 8.0 m -> pos = (0, 0, -8.0); fuel = 100.0 - 0.20 = 99.8.
	var t1: String = reg.spawn_vehicle("logi_truck", "friendly", Vector2i.ZERO, Vector3.ZERO, 0.0, 1.0)
	reg.enter_seat(t1, "d1", "DRIVER")
	reg.set_driver_input(t1, 1.0, 0.0, 0.0)
	reg.tick(2.0)
	var v1: Dictionary = reg.get_vehicle(t1)
	t.check(is_equal_approx(float(v1["speed_mps"]), 8.0), "Kinematics: logi_truck reaches exact 8.0 m/s in 2.0 s")
	t.check((v1["pos"] as Vector3).is_equal_approx(Vector3(0.0, 0.0, -8.0)), "Kinematics: logi_truck covers exact 8.0 m North (-Z)")
	t.check(is_equal_approx(float(v1["fuel"]), 99.8), "Kinematics: burns exact 0.20 diesel in 2.0 s (100.0 -> 99.8)")

	# Frame-rate invariance: 1 tick of 3.0 s vs 3 ticks of 1.0 s from rest (v=12.0, z=-18.0).
	var ta: String = reg.spawn_vehicle("logi_truck", "friendly", Vector2i.ZERO, Vector3.ZERO, 0.0, 1.0)
	var tb: String = reg.spawn_vehicle("logi_truck", "friendly", Vector2i.ZERO, Vector3.ZERO, 0.0, 1.0)
	reg.enter_seat(ta, "da", "DRIVER")
	reg.enter_seat(tb, "db", "DRIVER")
	reg.set_driver_input(ta, 1.0, 0.0, 0.0)
	reg.tick(3.0)
	var pos_a: Vector3 = reg.get_vehicle(ta)["pos"]
	var spd_a: float = float(reg.get_vehicle(ta)["speed_mps"])

	reg.set_driver_input(ta, 0.0, 0.0, 1.0) # stop ta while stepping tb
	reg.set_driver_input(tb, 1.0, 0.0, 0.0)
	reg.tick(1.0)
	reg.tick(1.0)
	reg.tick(1.0)
	t.check(pos_a.is_equal_approx(Vector3(0.0, 0.0, -18.0)) and is_equal_approx(spd_a, 12.0), "Kinematics: 3.0 s straight acceleration gives exact z=-18.0 m, v=12.0 m/s")
	t.check((reg.get_vehicle(tb)["pos"] as Vector3).is_equal_approx(pos_a) and is_equal_approx(float(reg.get_vehicle(tb)["speed_mps"]), spd_a), "Kinematics: 3x1.0 s ticks match 1x3.0 s tick identically")

	# Right steering turns yaw negative (toward +X East in right-handed Godot coords).
	reg.set_driver_input(t1, 1.0, 1.0, 0.0)
	reg.tick(0.5)
	t.check(float(reg.get_vehicle(t1)["yaw_rad"]) < -0.5, "Kinematics: positive steer turns right (-Y yaw toward East)")

	# Empty fuel halts vehicle cleanly; refueling caps at fuel_cap.
	var dry_id: String = reg.spawn_vehicle("logi_truck", "friendly", Vector2i.ZERO, Vector3.ZERO, 0.0, 0.0)
	reg.enter_seat(dry_id, "dry_drv", "DRIVER")
	reg.set_driver_input(dry_id, 1.0, 0.0, 0.0)
	reg.tick(5.0)
	t.check((reg.get_vehicle(dry_id)["pos"] as Vector3).is_equal_approx(Vector3.ZERO) and is_equal_approx(float(reg.get_vehicle(dry_id)["speed_mps"]), 0.0), "Fuel: empty fuel halts vehicle completely")

	var added1: float = reg.refuel_vehicle(dry_id, 150.0)
	var added2: float = reg.refuel_vehicle(dry_id, 20.0)
	t.check(is_equal_approx(added1, 100.0) and is_equal_approx(float(reg.get_vehicle(dry_id)["fuel"]), 100.0), "Fuel: refuel caps cleanly at fuel_cap (100.0)")
	t.check(is_equal_approx(added2, 0.0), "Fuel: full tank accepts 0 additional fuel")

	# Mid-tick fuel exhaustion: 0.05 fuel lasts 0.5 s at 0.10/s -> accelerates to v=2.0 (d=0.5 m),
	# then coasts for 1.5 s at COAST_DECEL=2.0 m/s^2 (stops in 1.0 s, d=1.0 m) -> total z = -1.5 m, v = 0.0.
	var mid_id: String = reg.spawn_vehicle("logi_truck", "friendly", Vector2i.ZERO, Vector3.ZERO, 0.0, 0.0005)
	reg.enter_seat(mid_id, "mid_drv", "DRIVER")
	reg.set_driver_input(mid_id, 1.0, 0.0, 0.0)
	reg.tick(2.0)
	var vm: Dictionary = reg.get_vehicle(mid_id)
	t.check(is_equal_approx(float(vm["fuel"]), 0.0) and is_equal_approx(float(vm["speed_mps"]), 0.0), "Fuel: mid-tick fuel exhaustion halts vehicle smoothly")
	t.check(absf((vm["pos"] as Vector3).z - (-1.5)) < 0.001, "Fuel: mid-tick exhaustion travels exact 0.5 m powered + 1.0 m coast = 1.5 m")


func _test_turret_traverse_ammo_and_firing(t: SceneTree) -> void:
	var reg := VehicleRegistry.new()
	var shots: Array[Dictionary] = []
	reg.vehicle_fired.connect(func(vid: String, wid: String, muzzle: Vector3, dir: Vector3, shell: String) -> void:
		shots.append({"vid": vid, "wid": wid, "muzzle": muzzle, "dir": dir, "shell": shell})
	)

	var vid: String = reg.spawn_vehicle("light_tank", "friendly", Vector2i.ZERO, Vector3.ZERO, 0.0, 1.0)
	var v: Dictionary = reg.get_vehicle(vid)
	var sp: Stockpile = v["stockpile"]

	# Without a gunner, turret does not traverse and weapon does not fire.
	reg.set_gunner_input(vid, -PI * 0.5, 0.2, true)
	sp.add_unboxed("shell_tank_75", 3)
	reg.tick(1.0)
	t.check(is_equal_approx(float(v["turret_yaw_rad"]), 0.0) and shots.is_empty(), "Gunnery: unmanned turret neither traverses nor fires")

	# Gunner boards; aim right (-PI/2) and pitch +0.2 rad without firing yet.
	# light_tank traverse = 0.60 rad/s, pitch = 0.50 rad/s.
	reg.enter_seat(vid, "gunner_1", "GUNNER")
	reg.set_gunner_input(vid, -PI * 0.5, 0.2, false)
	reg.tick(1.0)
	t.check(absf(float(v["turret_yaw_rad"]) - (-0.60)) < 0.0001, "Gunnery: light_tank traverses exact 0.60 rad in 1.0 s")
	t.check(absf(float(v["barrel_pitch_rad"]) - 0.20) < 0.0001, "Gunnery: barrel elevates to target 0.20 rad")

	reg.tick(2.0)
	t.check(absf(float(v["turret_yaw_rad"]) - (-PI * 0.5)) < 0.0001, "Gunnery: turret reaches exact -PI/2 East aim")

	# Fire main cannon: consumes 1 shell (3 -> 2), reload_timer = 60/10 = 6.0 s, emits vehicle_fired.
	# World dir for yaw=-PI/2, pitch=+0.2 rad: (cos(0.2), sin(0.2), 0) = (0.980067, 0.198669, 0.0).
	reg.set_gunner_input(vid, -PI * 0.5, 0.2, true)
	reg.tick(0.1)
	t.check(shots.size() == 1, "Gunnery: emits vehicle_fired once on trigger")
	t.check(sp.get_unboxed("shell_tank_75") == 2, "Gunnery: firing consumes exact 1 shell from stockpile (3 -> 2)")
	t.check(is_equal_approx(float(v["reload_timer_sec"]), 6.0), "Gunnery: 10 RPM main cannon sets exact 6.0 s reload")
	t.check(String(shots[0]["wid"]) == "main_cannon_75" and String(shots[0]["shell"]) == "shell_tank_75", "Gunnery: signal reports main_cannon_75 and shell_tank_75")
	var expected_dir := Vector3(cos(0.2), sin(0.2), 0.0)
	t.check((shots[0]["dir"] as Vector3).distance_to(expected_dir) < 0.001, "Gunnery: fire direction matches world yaw -90 deg & pitch +0.2 rad")

	# Held trigger during reload cannot fire early; fires exact 6.0 s later.
	reg.tick(5.0)
	t.check(shots.size() == 1 and is_equal_approx(float(v["reload_timer_sec"]), 1.0), "Gunnery: cannot fire while 1.0 s reload remains")
	reg.tick(1.0)
	t.check(shots.size() == 2 and sp.get_unboxed("shell_tank_75") == 1, "Gunnery: fires 2nd shell when 6.0 s reload completes (2 -> 1)")

	# Dry-fire check when empty: drain last shell, wait reload, verify 0 extra shots.
	reg.tick(6.0)
	t.check(shots.size() == 3 and sp.get_unboxed("shell_tank_75") == 0, "Gunnery: 3rd shell empties ammo rack (1 -> 0)")
	reg.tick(6.0)
	t.check(shots.size() == 3 and is_equal_approx(float(v["reload_timer_sec"]), 0.0), "Gunnery: dry-fire with 0 shells emits nothing and leaves reload at 0")

	# Switch to coaxial MG and verify auto-unboxing from a sealed ammo crate (crate_size 25 -> 24 unboxed).
	sp.add_crates("ammo_mg", 1)
	reg.set_gunner_input(vid, -PI * 0.5, 0.0, true, "ammo_mg")
	reg.tick(0.2)
	t.check(shots.size() == 4 and String(shots[3]["wid"]) == "coax_mg" and String(shots[3]["shell"]) == "ammo_mg", "Gunnery: switches to coax_mg and fires ammo_mg")
	t.check(sp.get_crates("ammo_mg") == 0 and sp.get_unboxed("ammo_mg") == 24, "Gunnery: auto-unboxes 1 ammo_mg crate (25) and consumes 1 belt -> 24")
	reg.set_gunner_input(vid, -PI * 0.5, 0.0, false)

	# Towed howitzer (cargo_slots=0) fires unboxed 105mm artillery shell at +45 deg elevation.
	var how_id: String = reg.spawn_vehicle("towed_howitzer", "friendly", Vector2i.ZERO, Vector3.ZERO, 0.0, 0.0)
	reg.enter_seat(how_id, "arty_gnr", "GUNNER")
	(reg.get_vehicle(how_id)["stockpile"] as Stockpile).add_unboxed("shell_arty_105", 2)
	reg.set_gunner_input(how_id, 0.0, deg_to_rad(45.0), true)
	reg.tick(2.0)
	t.check(shots.size() == 5 and String(shots[4]["wid"]) == "howitzer_105" and String(shots[4]["shell"]) == "shell_arty_105", "Gunnery: towed_howitzer fires 105mm shell from unboxed ready rack")
	t.check((shots[4]["dir"] as Vector3).distance_to(Vector3(0.0, sin(deg_to_rad(45.0)), -cos(deg_to_rad(45.0)))) < 0.001, "Gunnery: howitzer 45 deg elevation vector matches hand calc")
	t.check(is_equal_approx(float(reg.get_vehicle(how_id)["reload_timer_sec"]), 10.0), "Gunnery: 6 RPM howitzer sets exact 10.0 s reload")


func _test_corrupt_deserialize_and_json_roundtrip(t: SceneTree) -> void:
	# 1. Empty & null saves reset cleanly without error.
	var r_empty := VehicleRegistry.new()
	r_empty.spawn_vehicle("logi_truck", "friendly", Vector2i.ZERO, Vector3.ZERO)
	r_empty.deserialize({})
	t.check(r_empty.vehicles.is_empty(), "Save: deserialize({}) clears registry cleanly")
	r_empty.deserialize(null)
	t.check(r_empty.vehicles.is_empty(), "Save: deserialize(null) handled safely")
	t.check(r_empty.spawn_vehicle("logi_truck", "friendly", Vector2i.ZERO, Vector3.ZERO) == "veh_1", "Save: empty deserialize resets ID counter to veh_1")

	# 2. Corrupt / malformed save entries filtered cleanly and ID counter advances past loaded IDs.
	var corrupt_save: Dictionary = {
		"next_id": "corrupt_string",
		"vehicles": [
			null,
			42,
			{"id": "veh_99", "blueprint_id": "nonexistent_mech"},
			{
				"id": "veh_17",
				"blueprint_id": "light_tank",
				"faction": "friendly",
				"hex_coord": "bad",
				"pos": "bad",
				"hp": NAN,
				"engine_hp": -50.0,
				"tracks_hp": 999.0,
				"fuel": INF,
				"seats": "not_an_array",
				"stockpile": {
					"raw": 123,
					"unboxed": {"shell_tank_75": 4, "bad_qty": "oops"},
					"standing_orders": "corrupt",
				},
			},
		],
	}
	var r_corrupt := VehicleRegistry.new()
	r_corrupt.deserialize(corrupt_save)
	t.check(r_corrupt.vehicles.size() == 1 and r_corrupt.vehicles.has("veh_17"), "Save: corrupt entries skipped while valid veh_17 restored")
	var cv: Dictionary = r_corrupt.get_vehicle("veh_17")
	t.check(is_equal_approx(float(cv["hp"]), 2400.0) and is_equal_approx(float(cv["engine_hp"]), 0.0) and is_equal_approx(float(cv["tracks_hp"]), 100.0), "Save: NaN/out-of-range fields clamped or defaulted cleanly")
	t.check((cv["pos"] as Vector3).is_equal_approx(Vector3.ZERO) and (cv["seats"] as Array).size() == 3, "Save: corrupt pos/seats restored to valid defaults")
	t.check((cv["stockpile"] as Stockpile).get_unboxed("shell_tank_75") == 4, "Save: valid stockpile entries survive alongside corrupt fields")
	var next_id: String = r_corrupt.spawn_vehicle("logi_truck", "friendly", Vector2i.ZERO, Vector3.ZERO)
	t.check(next_id == "veh_18", "Save: ID counter advances strictly past loaded veh_17 -> veh_18 (got %s)" % next_id)

	# 3. Full JSON stringify -> parse_string roundtrip + post-load simulation parity.
	var reg1 := VehicleRegistry.new()
	var mt_id: String = reg1.spawn_vehicle("medium_tank", "friendly", Vector2i(2, -1), Vector3(12.5, 0.0, -34.0), -0.5, 0.8)
	var tr_id: String = reg1.spawn_vehicle("logi_truck", "enemy", Vector2i(-1, 3), Vector3(-20.0, 0.0, 8.0), 1.0, 0.6)

	reg1.enter_seat(mt_id, "player_1", "DRIVER", true, "friendly")
	reg1.enter_seat(mt_id, "ai_gnr", "GUNNER", false, "friendly")
	var mt_sp: Stockpile = reg1.get_vehicle(mt_id)["stockpile"]
	mt_sp.add_unboxed("shell_tank_75", 7)
	mt_sp.add_crates("ammo_mg", 1)
	reg1.resolve_hit(mt_id, Vector3(0.0, 0.0, 1.0), 250.0, 140.0, "ap", "tracks")
	reg1.set_driver_input(mt_id, 0.75, 0.0, 0.0)
	reg1.set_gunner_input(mt_id, 0.8, 0.15, true)
	reg1.tick(1.0)
	t.check(not (reg1.get_vehicle(mt_id)["pos"] as Vector3).is_equal_approx(Vector3(12.5, 0.0, -34.0)), "Roundtrip: medium_tank with partial tracks_hp (50) drives forward")

	var json_str: String = JSON.stringify(reg1.serialize())
	var parsed: Variant = JSON.parse_string(json_str)
	t.check(parsed is Dictionary, "Roundtrip: JSON.stringify/parse_string yields Dictionary")

	var reg2 := VehicleRegistry.new()
	reg2.deserialize(parsed)
	t.check(reg2.vehicles.size() == 2 and reg2.vehicles.has(mt_id) and reg2.vehicles.has(tr_id), "Roundtrip: restores both vehicles")

	var m1: Dictionary = reg1.get_vehicle(mt_id)
	var m2: Dictionary = reg2.get_vehicle(mt_id)
	t.check(Vector2i(m2["hex_coord"]) == Vector2i(2, -1), "Roundtrip: preserves hex_coord")
	t.check((m2["pos"] as Vector3).distance_to(m1["pos"] as Vector3) < 0.001, "Roundtrip: preserves exact 3D pos")
	t.check(absf(float(m2["hp"]) - float(m1["hp"])) < 0.001 and absf(float(m2["tracks_hp"]) - float(m1["tracks_hp"])) < 0.001, "Roundtrip: preserves hull and subsystem HP")
	t.check(absf(float(m2["fuel"]) - float(m1["fuel"])) < 0.001, "Roundtrip: preserves fuel")
	t.check(absf(float(m2["turret_yaw_rad"]) - float(m1["turret_yaw_rad"])) < 0.001 and absf(float(m2["barrel_pitch_rad"]) - float(m1["barrel_pitch_rad"])) < 0.001, "Roundtrip: preserves turret & barrel angles")
	t.check(absf(float(m2["reload_timer_sec"]) - float(m1["reload_timer_sec"])) < 0.001, "Roundtrip: preserves reload_timer_sec")
	t.check(reg2.find_actor_vehicle("player_1") == mt_id and reg2.find_actor_seat(mt_id, "ai_gnr") == 1, "Roundtrip: preserves seated multi-crew assignments")
	var m2_sp: Stockpile = m2["stockpile"]
	t.check(m2_sp.get_unboxed("shell_tank_75") == 6 and m2_sp.get_crates("ammo_mg") == 1, "Roundtrip: preserves vehicle Stockpile cargo & shells")

	# Simulation parity: stepping both registries forward by 2.0 s produces identical state.
	reg1.tick(2.0)
	reg2.tick(2.0)
	t.check((reg2.get_vehicle(mt_id)["pos"] as Vector3).distance_to(reg1.get_vehicle(mt_id)["pos"] as Vector3) < 0.0001, "Roundtrip: post-load simulation pos stays identical")
	t.check(absf(float(reg2.get_vehicle(mt_id)["fuel"]) - float(reg1.get_vehicle(mt_id)["fuel"])) < 0.0001, "Roundtrip: post-load simulation fuel stays identical")
	t.check(absf(float(reg2.get_vehicle(mt_id)["turret_yaw_rad"]) - float(reg1.get_vehicle(mt_id)["turret_yaw_rad"])) < 0.0001, "Roundtrip: post-load simulation turret_yaw stays identical")
	t.check(reg2.spawn_vehicle("armored_car", "friendly", Vector2i.ZERO, Vector3.ZERO) == "veh_3", "Roundtrip: next spawned vehicle advances cleanly to veh_3")
