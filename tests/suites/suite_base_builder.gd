class_name SuiteBaseBuilder
extends RefCounted
## Deterministic unit & integration tests for BaseCatalog and BaseBuilder (A5, D10, D20).
## Every expected value is derived by hand from catalog specs and physical/network formulas.


func run(t: SceneTree) -> void:
	_test_base_catalog(t)
	_test_placement_validation(t)
	_test_construction_and_materials(t)
	_test_bunker_network_power_and_garrison_ai(t)
	_test_upgrade_curing_damage_repair_and_decay(t)
	_test_voxel_carving_integration(t)
	_test_serialization_roundtrip(t)


func _test_base_catalog(t: SceneTree) -> void:
	var ids: Array[String] = BaseCatalog.all_ids()
	t.check(ids.size() >= 28, "BaseCatalog defines >= 28 distinct structures (got %d)" % ids.size())
	t.check(ids.size() == 38, "BaseCatalog defines all 38 Foxhole-style structures")

	var cats: Array[String] = BaseCatalog.categories()
	t.check(cats == ["command", "bunker", "defense", "industry", "military"], "BaseCatalog exposes all 5 categories")
	t.check(BaseCatalog.by_category("command").size() == 6, "Command category has 6 structures")
	t.check(BaseCatalog.by_category("bunker").size() == 12, "Bunker category has 12 modular pieces")
	t.check(BaseCatalog.by_category("defense").size() == 9, "Defense category has 9 structures")
	t.check(BaseCatalog.by_category("industry").size() == 7, "Industry category has 7 structures")
	t.check(BaseCatalog.by_category("military").size() == 4, "Military category has 4 structures")

	var required_ids: Array[String] = [
		"town_hall", "relic_base", "fob", "bunker_core", "command_post", "radio_tower",
		"trench", "trench_connector", "bunker_square", "bunker_corner", "bunker_ramp",
		"rifle_garrison", "mg_garrison", "at_garrison", "howitzer_garrison",
		"engine_room", "observation_bunker", "ammo_room",
		"rifle_pillbox", "mg_pillbox", "at_pillbox", "watchtower",
		"sandbag_wall", "barbed_wire", "tank_traps", "concrete_gate", "minefield",
		"resource_mine", "refinery", "factory", "storage_depot", "vehicle_garage",
		"fuel_silo", "power_generator",
		"barracks", "armory", "field_hospital", "artillery_pit",
	]
	for req_id in required_ids:
		t.check(BaseCatalog.has_def(req_id), "BaseCatalog defines required structure: %s" % req_id)

	var seen: Dictionary = {}
	for id in ids:
		t.check(not seen.has(id), "BaseCatalog ID is unique: %s" % id)
		seen[id] = true
		var d: Dictionary = BaseCatalog.get_def(id)
		t.check(String(d["id"]) == id and not String(d["name"]).is_empty(), "Valid id/name for %s" % id)
		t.check(cats.has(String(d["category"])), "Valid category for %s" % id)
		var fp: Vector2 = d["footprint_m"]
		t.check(fp.x > 0.0 and fp.y > 0.0 and float(d["height_m"]) > 0.0, "Positive dimensions for %s" % id)
		var max_t: int = int(d["max_tier"])
		t.check(max_t >= 1 and max_t <= 3, "max_tier in 1..3 for %s" % id)
		var hp_arr: Array = d["hp_by_tier"]
		t.check(hp_arr.size() == max_t, "hp_by_tier matches max_tier for %s" % id)
		var prev_hp: float = 0.0
		for tier_idx in range(hp_arr.size()):
			var hp_val: float = float(hp_arr[tier_idx])
			t.check(hp_val > prev_hp, "Tier %d HP strictly increases for %s" % [tier_idx + 1, id])
			prev_hp = hp_val
		t.check(float(d["work_required"]) > 0.0, "Positive work_required for %s" % id)
		t.check(not (d["build_cost_t1"] as Dictionary).is_empty(), "Non-empty T1 cost for %s" % id)
		t.check(BaseCatalog.VALID_VOXEL_CARVES.has(String(d["voxel_carve"])), "Valid voxel_carve for %s" % id)
		var imult: float = float(d["integrity_mult"])
		t.check(imult > 0.0 and imult <= 1.0, "integrity_mult in (0, 1] for %s" % id)

	# Spot-check helper queries
	t.check(is_equal_approx(BaseCatalog.max_hp("bunker_square", 1), 1400.0), "bunker_square T1 HP is 1400")
	t.check(is_equal_approx(BaseCatalog.max_hp("bunker_square", 2), 2800.0), "bunker_square T2 HP is 2800")
	t.check(is_equal_approx(BaseCatalog.max_hp("bunker_square", 3), 6200.0), "bunker_square T3 HP is 6200")
	t.check(int(BaseCatalog.upgrade_cost("bunker_square", 3).get("concrete", 0)) == 30, "bunker_square T3 costs 30 concrete")
	t.check(BaseCatalog.upgrade_cost("rifle_pillbox", 2).is_empty(), "T1-only pillbox has empty T2 upgrade cost")
	t.check(BaseCatalog.get_def("nonexistent").is_empty(), "Unknown structure returns empty dict")


func _test_placement_validation(t: SceneTree) -> void:
	var b := BaseBuilder.new()

	var ok_flat: Dictionary = b.validate_placement("bunker_square", Vector3.ZERO, 0.0, Vector3.ZERO, "friendly", 5.0, 0.0)
	t.check(bool(ok_flat["ok"]), "Valid flat dry ground accepted")

	var ok_edge: Dictionary = b.validate_placement("bunker_square", Vector3.ZERO, 0.0, Vector3.ZERO, "friendly", 32.0, 0.3)
	t.check(bool(ok_edge["ok"]), "Exact boundary (slope 32 deg, water 0.3 m) accepted")

	var bad_water: Dictionary = b.validate_placement("bunker_square", Vector3.ZERO, 0.0, Vector3.ZERO, "friendly", 0.0, 0.35)
	t.check(not bool(bad_water["ok"]), "Water depth 0.35 m (> 0.3 m) rejected")

	var bad_slope: Dictionary = b.validate_placement("bunker_square", Vector3.ZERO, 0.0, Vector3.ZERO, "friendly", 32.5, 0.0)
	t.check(not bool(bad_slope["ok"]), "Terrain slope 32.5 deg (> 32 deg) rejected")

	var bad_def: Dictionary = b.validate_placement("fake_bunker", Vector3.ZERO, 0.0, Vector3.ZERO, "friendly", 0.0, 0.0)
	t.check(not bool(bad_def["ok"]), "Unknown structure ID rejected")

	var bad_short_trench: Dictionary = b.validate_placement("trench", Vector3.ZERO, 0.0, Vector3(1.5, 0.0, 0.0), "friendly")
	t.check(not bool(bad_short_trench["ok"]), "Trench span 1.5 m (< 2.0 m) rejected")

	var bad_long_trench: Dictionary = b.validate_placement("trench", Vector3.ZERO, 0.0, Vector3(60.0, 0.0, 0.0), "friendly")
	t.check(not bool(bad_long_trench["ok"]), "Trench span 60.0 m (> 48.0 m) rejected")

	# Place a 5x5 bunker_square at (0, 0, 0) and test overlap vs flush modular snap
	var p1: Dictionary = b.place_blueprint("bunker_square", "friendly", Vector2i(0, 0), Vector3.ZERO, 0.0)
	t.check(bool(p1["ok"]), "Initial bunker_square blueprint placed")

	var overlap_same: Dictionary = b.validate_placement("bunker_square", Vector3.ZERO, 0.0, Vector3.ZERO, "friendly")
	t.check(not bool(overlap_same["ok"]), "Exact overlapping footprint rejected")

	var overlap_partial: Dictionary = b.validate_placement("bunker_square", Vector3(3.0, 0.0, 0.0), 0.0, Vector3.ZERO, "friendly")
	t.check(not bool(overlap_partial["ok"]), "Partially overlapping footprint at 3.0 m rejected")

	var flush_snap: Dictionary = b.validate_placement("rifle_garrison", Vector3(5.0, 0.0, 0.0), 0.0, Vector3.ZERO, "friendly")
	t.check(bool(flush_snap["ok"]), "Flush edge-to-edge 5.0 m modular bunker snap accepted")


func _test_construction_and_materials(t: SceneTree) -> void:
	var b := BaseBuilder.new()
	var placed_ids: Array[String] = []
	var updated_ids: Array[String] = []
	b.structure_placed.connect(func(id: String) -> void: placed_ids.append(id))
	b.structure_updated.connect(func(id: String) -> void: updated_ids.append(id))

	# rifle_garrison T1: build_cost_t1 = {"bmats": 100}, work_required = 130.0, T1 HP = 1600.0
	var p: Dictionary = b.place_blueprint("rifle_garrison", "friendly", Vector2i(0, 0), Vector3(10.0, 0.0, 10.0), 0.0)
	t.check(bool(p["ok"]), "rifle_garrison blueprint placed")
	var gid: String = String(p["id"])
	t.check(placed_ids == [gid], "structure_placed signal emitted")

	var s: Dictionary = b.get_structure(gid)
	t.check(String(s["state"]) == "blueprint" and is_equal_approx(float(s["build_progress"]), 0.0), "Starts as blueprint at 0% progress")
	t.check(is_equal_approx(float(s["hp"]), 160.0), "Blueprint starts at 10% HP (160 / 1600)")

	var empty_mats: Dictionary = {"bmats": 0}
	var fail_w: Dictionary = b.work_structure(gid, 65.0, empty_mats)
	t.check(not bool(fail_w["ok"]) and is_equal_approx(float(s["build_progress"]), 0.0), "Working with 0 bmats fails cleanly")

	# 65.0 / 130.0 = exact 0.5 progress -> consumes exact 50 bmats (100 -> 50)
	var mats: Dictionary = {"bmats": 100}
	var w1: Dictionary = b.work_structure(gid, 65.0, mats)
	t.check(bool(w1["ok"]) and not bool(w1["completed"]), "Half work keeps blueprint incomplete")
	t.check(is_equal_approx(float(s["build_progress"]), 0.5), "65 / 130 work reaches exact 0.5 progress")
	t.check(int((w1["consumed"] as Dictionary).get("bmats", 0)) == 50 and int(mats["bmats"]) == 50, "Exact 50 bmats consumed at 50%")
	t.check(String(s["state"]) == "blueprint", "Still blueprint at 50%")

	# Second 65.0 work -> exact 1.0 progress -> consumes remaining 50 bmats (50 -> 0) -> built
	var w2: Dictionary = b.work_structure(gid, 65.0, mats)
	t.check(bool(w2["ok"]) and bool(w2["completed"]), "Remaining 65 work completes structure")
	t.check(is_equal_approx(float(s["build_progress"]), 1.0), "Progress reaches exact 1.0")
	t.check(int((w2["consumed"] as Dictionary).get("bmats", 0)) == 50 and int(mats["bmats"]) == 0, "Exact 100 total bmats consumed")
	t.check(String(s["state"]) == "built" and is_equal_approx(float(s["hp"]), 1600.0), "Transitions to built at full 1600 HP")
	t.check(updated_ids.size() >= 2, "structure_updated emitted on progress and completion")

	# Partial material limit test: rifle_pillbox costs 60 bmats & 60 work; 15 bmats caps progress at 15/60 = 0.25
	var pp: Dictionary = b.place_blueprint("rifle_pillbox", "friendly", Vector2i(0, 0), Vector3(30.0, 0.0, 10.0), 0.0)
	var pid: String = String(pp["id"])
	var low_mats: Dictionary = {"bmats": 15}
	var wp: Dictionary = b.work_structure(pid, 60.0, low_mats)
	t.check(bool(wp["ok"]) and not bool(wp["completed"]), "Partial bmats allows partial build")
	t.check(absf(float(b.get_structure(pid)["build_progress"]) - 0.25) < 0.001, "15 / 60 bmats caps progress at exact 25%")
	t.check(int(low_mats["bmats"]) == 0, "All 15 available bmats consumed")

	# Shovel-only trench requires no physical materials at T1
	var pt: Dictionary = b.place_blueprint("trench", "friendly", Vector2i(0, 0), Vector3(0.0, 0.0, -20.0), 0.0, Vector3(8.0, 0.0, -20.0))
	var tid: String = String(pt["id"])
	var wt: Dictionary = b.work_structure(tid, 100.0, {})
	t.check(bool(wt["ok"]) and bool(wt["completed"]), "Shovel-only T1 trench completes with empty materials")
	t.check(String(b.get_structure(tid)["state"]) == "built", "Completed trench is built")


func _test_bunker_network_power_and_garrison_ai(t: SceneTree) -> void:
	var b := BaseBuilder.new()
	var destroyed_ids: Array[String] = []
	b.structure_destroyed.connect(func(id: String) -> void: destroyed_ids.append(id))

	var hex := Vector2i(1, -1)
	var p_core: Dictionary = b.place_blueprint("bunker_core", "friendly", hex, Vector3(0.0, 0.0, 0.0), 0.0)
	var p_gar: Dictionary = b.place_blueprint("rifle_garrison", "friendly", hex, Vector3(5.0, 0.0, 0.0), 0.0)
	var p_eng: Dictionary = b.place_blueprint("engine_room", "friendly", hex, Vector3(-5.0, 0.0, 0.0), 0.0)
	t.check(bool(p_core["ok"]) and bool(p_gar["ok"]) and bool(p_eng["ok"]), "Core, Rifle Garrison, and Engine Room placed flush at 5 m")

	var cid: String = String(p_core["id"])
	var gid: String = String(p_gar["id"])
	var eid: String = String(p_eng["id"])

	# All three immediately snap into one shared network_id
	var net_id: String = String(b.get_structure(cid)["network_id"])
	t.check(not net_id.is_empty(), "Bunker modules assigned non-empty network_id")
	t.check(String(b.get_structure(gid)["network_id"]) == net_id, "Rifle Garrison linked into core network_id")
	t.check(String(b.get_structure(eid)["network_id"]) == net_id, "Engine Room linked into core network_id")
	t.check(not bool(b.get_structure(gid)["is_powered"]), "Unbuilt garrison is not powered")
	t.check(not bool(b.get_structure(gid)["has_garrison_ai"]), "Unbuilt garrison has no Garrison AI")

	# Build all three pieces (bunker_core 300 bmats, rifle_garrison 100 bmats, engine_room 125 bmats)
	var pool: Dictionary = {"bmats": 1000}
	b.work_structure(cid, 500.0, pool)
	b.work_structure(gid, 500.0, pool)
	b.work_structure(eid, 500.0, pool)
	t.check(int(pool["bmats"]) == 475, "Exact 525 bmats (300 + 100 + 125) consumed building the 3-piece bunker")

	var gar: Dictionary = b.get_structure(gid)
	var net: Dictionary = b.get_network(net_id)
	t.check(String(gar["network_id"]) == net_id, "Built pieces retain shared network_id")
	t.check(is_equal_approx(float(net["power_gen_mw"]), 10.0), "Engine Room supplies 10.0 MW to network")
	t.check(is_equal_approx(float(net["power_draw_mw"]), 2.5), "Core (1.0 MW) + Rifle Garrison (1.5 MW) draws 2.5 MW")
	t.check(bool(gar["is_powered"]), "Engine Room powers Rifle Garrison (10.0 >= 2.5 MW)")
	t.check(bool(gar["has_garrison_ai"]), "Built Bunker Core activates Garrison AI on Rifle Garrison")

	# Hand-calculated Foxhole structural integrity for 3 built pieces:
	# avg_mult = (0.94 + 0.86 + 0.88) / 3 = 2.68 / 3 = 0.89333333...
	# integrity = avg_mult^(3 - 1) = 0.89333333^2 = 0.79804444...
	# rifle_garrison T1 max_hp = 1600.0 * 0.79804444 = 1276.8711
	var expected_integrity: float = pow((0.94 + 0.86 + 0.88) / 3.0, 2.0)
	t.check(absf(float(net["structural_integrity"]) - expected_integrity) < 0.0005, "3-piece structural integrity matches hand calculation (%.4f)" % expected_integrity)
	t.check(absf(float(gar["max_hp"]) - 1600.0 * expected_integrity) < 0.1, "Rifle Garrison max_hp scales by structural integrity (1276.87)")

	# Garrison AI range check (bunker_core garrison_range_m == 60.0 m)
	var near_pb: String = String(b.place_blueprint("rifle_pillbox", "friendly", hex, Vector3(45.0, 0.0, 0.0), 0.0)["id"])
	var far_pb: String = String(b.place_blueprint("rifle_pillbox", "friendly", hex, Vector3(85.0, 0.0, 0.0), 0.0)["id"])
	b.work_structure(near_pb, 100.0, pool)
	b.work_structure(far_pb, 100.0, pool)
	t.check(bool(b.get_structure(near_pb)["has_garrison_ai"]), "Pillbox at 45 m (<= 60 m) activates Garrison AI")
	t.check(not bool(b.get_structure(far_pb)["has_garrison_ai"]), "Pillbox at 85 m (> 60 m) stays without Garrison AI")

	# Active garrisons query includes powered rifle_garrison and nearby pillbox, excludes far pillbox
	var active: Array[Dictionary] = b.active_garrisons("friendly")
	t.check(active.size() == 2, "active_garrisons returns 2 active defenses (garrison + near pillbox)")
	var found_gar: Dictionary = {}
	for entry in active:
		if String(entry["id"]) == gid:
			found_gar = entry
	t.check(not found_gar.is_empty() and is_equal_approx(float(found_gar["fire_dps"]), 32.0), "Powered T1 Rifle Garrison fires at full 32.0 DPS")

	# Watchtower & Observation Bunker intel circles
	var wt_id: String = String(b.place_blueprint("watchtower", "friendly", hex, Vector3(20.0, 0.0, 20.0), 0.0)["id"])
	b.work_structure(wt_id, 100.0, pool)
	var obs_id: String = String(b.place_blueprint("observation_bunker", "friendly", hex, Vector3(0.0, 0.0, 5.0), 0.0)["id"])
	b.work_structure(obs_id, 200.0, pool)
	var circles_on: Array[Dictionary] = b.watchtower_circles("friendly")
	var has_wt: bool = false
	var has_obs: bool = false
	for c in circles_on:
		if String(c["id"]) == wt_id and is_equal_approx(float(c["radius_m"]), 80.0):
			has_wt = true
		if String(c["id"]) == obs_id and is_equal_approx(float(c["radius_m"]), 200.0):
			has_obs = true
	t.check(has_wt, "Built Watchtower exposes 80 m intel circle")
	t.check(has_obs, "Powered Observation Bunker exposes 200 m intel circle")

	# Destroying Engine Room drops is_powered to false and shuts down Observation Bunker
	var dmg_res: Dictionary = b.damage_structure(eid, 5000.0)
	t.check(bool(dmg_res["ok"]) and bool(dmg_res["destroyed"]), "Destroying Engine Room transitions it to ruined")
	t.check(String(b.get_structure(eid)["state"]) == "ruined", "Engine Room state is ruined")
	t.check(destroyed_ids == [eid], "structure_destroyed signal emitted for Engine Room")
	t.check(not bool(b.get_structure(gid)["is_powered"]), "Destroying Engine Room drops Rifle Garrison is_powered to false")
	t.check(bool(b.get_structure(gid)["has_garrison_ai"]), "Rifle Garrison keeps Garrison AI while Core stands")

	var circles_off: Array[Dictionary] = b.watchtower_circles("friendly")
	var obs_still_active: bool = false
	for c in circles_off:
		if String(c["id"]) == obs_id:
			obs_still_active = true
	t.check(not obs_still_active, "Unpowered Observation Bunker drops off intel circles")

	var active_unpowered: Array[Dictionary] = b.active_garrisons("friendly")
	for entry in active_unpowered:
		if String(entry["id"]) == gid:
			# 32.0 * 0.65 = 20.8 DPS while unpowered
			t.check(is_equal_approx(float(entry["fire_dps"]), 20.8), "Unpowered Rifle Garrison drops to 65% DPS (20.8)")


func _test_upgrade_curing_damage_repair_and_decay(t: SceneTree) -> void:
	var b := BaseBuilder.new()
	var hex := Vector2i(0, 0)
	var sid: String = String(b.place_blueprint("bunker_square", "friendly", hex, Vector3(0.0, 0.0, 0.0), 0.0)["id"])
	b.work_structure(sid, 120.0, {})
	var s: Dictionary = b.get_structure(sid)
	t.check(int(s["tier"]) == 1 and is_equal_approx(float(s["max_hp"]), 1400.0), "Standalone T1 bunker_square has 1400 max HP")

	# Reject skipping directly from T1 to T3
	var skip_res: Dictionary = b.start_upgrade(sid, 3)
	t.check(not bool(skip_res["ok"]), "Skipping T1 -> T3 is rejected")

	# Bunker base tech gating
	b.set_faction_tech_tier("friendly", 1)
	var blocked_t2: Dictionary = b.start_upgrade(sid, 2)
	t.check(not bool(blocked_t2["ok"]), "Tech Tier 1 blocks T2 upgrade")
	b.set_faction_tech_tier("friendly", 2)
	var start_t2: Dictionary = b.start_upgrade(sid, 2)
	t.check(bool(start_t2["ok"]) and String(s["state"]) == "upgrading", "Tech Tier 2 allows T1 -> T2 upgrade")

	# Complete T2 upgrade: 75 bmats, 120 * 1.25 = 150.0 work -> 2800 max HP
	var mats_t2: Dictionary = {"bmats": 75}
	var wt2: Dictionary = b.work_structure(sid, 150.0, mats_t2)
	t.check(bool(wt2["ok"]) and bool(wt2["completed"]), "T2 upgrade completes at 150 work")
	t.check(int(mats_t2["bmats"]) == 0, "Exact 75 bmats consumed for T2 upgrade")
	t.check(int(s["tier"]) == 2 and is_equal_approx(float(s["max_hp"]), 2800.0), "T2 bunker_square max HP increases 1400 -> 2800")
	t.check(is_equal_approx(float(s["dry_sec"]), 0.0), "T2 plank/sandbag has no concrete curing timer")

	# T3 tech gate & concrete upgrade: 30 concrete, 120 * 1.60 = 192.0 work -> 6200 max HP, dry_sec = 1800.0
	t.check(not bool(b.start_upgrade(sid, 3)["ok"]), "Tech Tier 2 blocks T3 concrete upgrade")
	b.set_faction_tech_tier("friendly", 3)
	var start_t3: Dictionary = b.start_upgrade(sid, 3)
	t.check(bool(start_t3["ok"]), "Tech Tier 3 allows T2 -> T3 concrete upgrade")

	var mats_t3: Dictionary = {"concrete": 30}
	var wt3: Dictionary = b.work_structure(sid, 192.0, mats_t3)
	t.check(bool(wt3["ok"]) and bool(wt3["completed"]), "T3 concrete upgrade completes at 192 work")
	t.check(int(mats_t3["concrete"]) == 0, "Exact 30 concrete consumed for T3 upgrade")
	t.check(int(s["tier"]) == 3 and is_equal_approx(float(s["max_hp"]), 6200.0), "T3 concrete bunker_square max HP increases 2800 -> 6200")
	t.check(is_equal_approx(float(s["dry_sec"]), 1800.0) and float(s["dry_sec"]) > 0.0, "T3 concrete enters curing timer (1800 s > 0)")

	# Wet concrete takes 1.75x damage: 200 * 1.75 = 350 -> 6200 - 350 = 5850 HP
	var wet_hit: Dictionary = b.damage_structure(sid, 200.0, 1.0)
	t.check(is_equal_approx(float(wet_hit["damage_applied"]), 350.0) and is_equal_approx(float(s["hp"]), 5850.0), "Wet concrete takes 1.75x damage (350)")

	# Repair back to full HP using bmats
	var rep_mats: Dictionary = {"bmats": 100}
	var rep: Dictionary = b.repair_structure(sid, 200.0, rep_mats)
	t.check(bool(rep["ok"]) and is_equal_approx(float(s["hp"]), 6200.0), "repair_structure restores bunker to full 6200 HP")
	t.check(int((rep["consumed"] as Dictionary).get("bmats", 0)) > 0 and int(rep_mats["bmats"]) < 100, "repair_structure consumes bmats")

	# Concrete curing tick (supplied via callback so gsup_protected stays true)
	var gsup_calls: Array[float] = []
	var always_supply := func(_fac: String, _hc: Vector2i, units: float) -> bool:
		gsup_calls.append(units)
		return true

	b.tick(900.0, always_supply)
	t.check(is_equal_approx(float(s["dry_sec"]), 900.0), "900 s tick halves curing timer (1800 -> 900)")
	b.tick(900.0, always_supply)
	t.check(is_equal_approx(float(s["dry_sec"]), 0.0), "Second 900 s tick completes concrete curing")

	# Cured concrete takes normal 1.0x damage: 6200 - 200 = 6000 HP
	var dry_hit: Dictionary = b.damage_structure(sid, 200.0, 1.0)
	t.check(is_equal_approx(float(dry_hit["damage_applied"]), 200.0) and is_equal_approx(float(s["hp"]), 6000.0), "Cured T3 concrete takes 1.0x damage (200)")

	# Garrison Supply upkeep: gsup_per_hour = 1.0; 1800 s already elapsed -> another 1800 s triggers first 1.0 unit request
	b.tick(1800.0, always_supply)
	t.check(gsup_calls.size() == 1 and is_equal_approx(gsup_calls[0], 1.0), "Garrison Supply provider called for 1 unit after 1 hour")
	t.check(bool(s["gsup_protected"]) and is_equal_approx(float(s["hp"]), 6000.0), "Supplied structure does not decay")

	# Unsupplied decay: 1 full hour with no supply flips gsup_protected = false and decays 4% of 6200 = 248 HP -> 5752 HP
	b.tick(3600.0)
	t.check(not bool(s["gsup_protected"]), "Unsupplied structure loses gsup_protected after upkeep hour")
	t.check(absf(float(s["hp"]) - 5752.0) < 0.05, "Unsupplied structure decays 4% max_hp/hr (6000 -> 5752)")


func _test_voxel_carving_integration(t: SceneTree) -> void:
	# Flat relief=0.0 terrain: base_height == 0.0, density(x, y, z) == y (negative = solid, positive = air)
	var vw := VoxelWorldData.new(1944, "temperate", 0.0)
	var b := BaseBuilder.new()
	b.bind_voxel_world(vw)

	# 1. Trench carving
	var trench_probe := Vector3(20.0, -0.8, 0.0)
	t.check(vw.density_at(trench_probe) < 0.0, "Ground at (20, -0.8, 0) is solid before trench")
	var tid: String = String(b.place_blueprint("trench", "friendly", Vector2i.ZERO, Vector3(16.0, 0.0, 0.0), 0.0, Vector3(24.0, 0.0, 0.0))["id"])
	t.check(vw.edits.is_empty(), "Blueprint alone does not carve voxel terrain")
	b.work_structure(tid, 100.0, {})
	t.check(vw.edits.size() == 1, "Completing trench appends 1 voxel carve edit")
	t.check(vw.density_at(trench_probe) > 0.0, "Completed trench carves open air at (20, -0.8, 0)")
	t.check(vw.surface_y(20.0, 0.0) < -1.0, "Trench floor cuts below -1.0 m (got %.2f)" % vw.surface_y(20.0, 0.0))

	# 2. Bunker room carving (open interior + overhead concrete roof)
	var bunker_probe := Vector3(40.0, -1.2, 0.0)
	t.check(vw.density_at(bunker_probe) < 0.0, "Ground at (40, -1.2, 0) is solid before bunker")
	var bid: String = String(b.place_blueprint("bunker_square", "friendly", Vector2i.ZERO, Vector3(40.0, 0.0, 0.0), 0.0)["id"])
	b.work_structure(bid, 120.0, {})
	t.check(vw.edits.size() == 2, "Completing bunker_square appends voxel bunker room edit")
	t.check(vw.density_at(bunker_probe) > 0.0, "Completed bunker_square carves open room interior")
	t.check(vw.is_underground(bunker_probe), "Completed bunker_square leaves solid overhead bunker roof")

	# 3. Artillery pit carving
	var pit_probe := Vector3(60.0, -1.0, 0.0)
	t.check(vw.density_at(pit_probe) < 0.0, "Ground at (60, -1.0, 0) is solid before artillery pit")
	var aid: String = String(b.place_blueprint("artillery_pit", "friendly", Vector2i.ZERO, Vector3(60.0, 0.0, 0.0), 0.0)["id"])
	b.work_structure(aid, 140.0, {})
	t.check(vw.edits.size() == 3, "Completing artillery_pit appends voxel sphere pit edit")
	t.check(vw.density_at(pit_probe) > 0.0, "Completed artillery_pit carves recessed gun pit")


func _test_serialization_roundtrip(t: SceneTree) -> void:
	var b := BaseBuilder.new()
	b.set_faction_tech_tier("friendly", 3)
	b.set_faction_tech_tier("enemy", 2)

	var hex := Vector2i(2, -1)
	var cid: String = String(b.place_blueprint("bunker_core", "friendly", hex, Vector3(0.0, 0.0, 0.0), 0.0)["id"])
	var gid: String = String(b.place_blueprint("rifle_garrison", "friendly", hex, Vector3(5.0, 0.0, 0.0), 0.0)["id"])
	var eid: String = String(b.place_blueprint("engine_room", "friendly", hex, Vector3(-5.0, 0.0, 0.0), 0.0)["id"])
	var bp_id: String = String(b.place_blueprint("rifle_pillbox", "friendly", hex, Vector3(25.0, 0.0, 0.0), 0.5)["id"])

	var pool: Dictionary = {"bmats": 2000, "concrete": 200}
	b.work_structure(cid, 500.0, pool)
	b.work_structure(gid, 500.0, pool)
	b.work_structure(eid, 500.0, pool)
	# Upgrade rifle_garrison to T2 -> T3 so it has dry_sec > 0 and partial HP
	b.start_upgrade(gid, 2)
	b.work_structure(gid, 500.0, pool)
	b.start_upgrade(gid, 3)
	b.work_structure(gid, 500.0, pool)
	b.damage_structure(gid, 400.0)
	# Partially build pillbox (50%)
	b.work_structure(bp_id, 30.0, pool)

	var snap: Dictionary = b.serialize()
	var json_text: String = JSON.stringify(snap)
	var parsed: Variant = JSON.parse_string(json_text)
	t.check(parsed is Dictionary, "Serialized BaseBuilder encodes/decodes cleanly via JSON")

	var restored := BaseBuilder.new()
	restored.deserialize(parsed as Dictionary)

	t.check(restored.structures.size() == 4, "Roundtrip preserves all 4 structures")
	t.check(restored.get_faction_tech_tier("friendly") == 3 and restored.get_faction_tech_tier("enemy") == 2, "Roundtrip preserves faction tech tiers")

	var orig_g: Dictionary = b.get_structure(gid)
	var rest_g: Dictionary = restored.get_structure(gid)
	t.check(int(rest_g["tier"]) == 3, "Roundtrip preserves T3 tier")
	t.check(String(rest_g["state"]) == "built", "Roundtrip preserves built state")
	t.check(absf(float(rest_g["hp"]) - float(orig_g["hp"])) < 0.01, "Roundtrip preserves exact damaged HP")
	t.check(absf(float(rest_g["max_hp"]) - float(orig_g["max_hp"])) < 0.01, "Roundtrip preserves exact integrity-scaled max_hp")
	t.check(is_equal_approx(float(rest_g["dry_sec"]), float(orig_g["dry_sec"])), "Roundtrip preserves T3 curing dry_sec")
	t.check(String(rest_g["network_id"]) == String(orig_g["network_id"]), "Roundtrip preserves shared network_id")
	t.check(bool(rest_g["is_powered"]) and bool(rest_g["has_garrison_ai"]), "Roundtrip preserves power & Garrison AI state")

	var rest_bp: Dictionary = restored.get_structure(bp_id)
	t.check(String(rest_bp["state"]) == "blueprint", "Roundtrip preserves blueprint state")
	t.check(is_equal_approx(float(rest_bp["build_progress"]), 0.5), "Roundtrip preserves 50% blueprint progress")
	t.check(int((rest_bp["materials_spent"] as Dictionary).get("bmats", 0)) == 30, "Roundtrip preserves spent materials")
	t.check(Vector2i(rest_bp["hex_coord"]) == hex, "Roundtrip preserves hex_coord")
	t.check((rest_bp["pos"] as Vector3).is_equal_approx(Vector3(25.0, 0.0, 0.0)), "Roundtrip preserves 3D pos")
