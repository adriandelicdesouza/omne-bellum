class_name SuiteHexWorld
extends RefCounted
## Headless deterministic unit tests for HexMath & HexWorld (Sprint 0: A3, D7, D10, D12, D20).
## Every expected value is derived by independent hand calculation.

func run(t: SceneTree) -> void:
	_test_hex_math_counts_and_geometry(t)
	_test_hex_math_astar_and_supply_bfs(t)
	_test_world_presets_and_structure(t)
	_test_continental_mountains_and_road_graph(t)
	_test_border_gate_symmetry(t)
	_test_deterministic_seed_parity(t)
	_test_encirclement_and_supply_cutoff(t)
	_test_symmetric_fog_of_war(t)
	_test_tiers_strategic_tick_and_victory(t)
	_test_serialize_deserialize_roundtrip(t)
	_test_corrupt_and_empty_deserialize(t)


func _test_hex_math_counts_and_geometry(t: SceneTree) -> void:
	# Exact spiral counts: 1 + 3 * R * (R + 1)
	t.check(HexMath.spiral(Vector2i.ZERO, 0).size() == 1, "HexMath: spiral R=0 has 1 hex")
	t.check(HexMath.spiral(Vector2i.ZERO, 1).size() == 7, "HexMath: spiral R=1 has 7 hexes")
	t.check(HexMath.spiral(Vector2i.ZERO, 2).size() == 19, "HexMath: spiral R=2 (SKIRMISH) has 19 hexes")
	t.check(HexMath.spiral(Vector2i.ZERO, 4).size() == 61, "HexMath: spiral R=4 (CAMPAIGN) has 61 hexes")
	t.check(HexMath.spiral(Vector2i.ZERO, 6).size() == 127, "HexMath: spiral R=6 (GRAND_WAR) has 127 hexes")
	t.check(HexMath.spiral(Vector2i.ZERO, 10).size() == 331, "HexMath: spiral R=10 (CONTINENTAL) has 331 hexes")

	# Ring counts (6*R for R>=1) and uniqueness + exact distance
	var ring3: Array[Vector2i] = HexMath.ring(Vector2i(2, -1), 3)
	var seen3: Dictionary = {}
	var all_dist3: bool = true
	for c in ring3:
		seen3[c] = true
		if HexMath.distance(Vector2i(2, -1), c) != 3:
			all_dist3 = false
	t.check(ring3.size() == 18 and seen3.size() == 18 and all_dist3, "HexMath: ring R=3 has 18 distinct hexes at exact distance 3")

	# Hand-calculated axial distances: (|dq| + |dr| + |-dq-dr|) / 2
	t.check(HexMath.distance(Vector2i(0, 0), Vector2i(0, 0)) == 0, "HexMath: distance to self is 0")
	t.check(HexMath.distance(Vector2i(0, 0), Vector2i(3, -2)) == 3, "HexMath: distance (0,0)->(3,-2) is 3")
	t.check(HexMath.distance(Vector2i(-2, 3), Vector2i(2, -1)) == 4, "HexMath: distance (-2,3)->(2,-1) is 4")
	t.check(HexMath.distance(Vector2i(1, 2), Vector2i(-2, 4)) == 3, "HexMath: distance (1,2)->(-2,4) is 3")

	# Neighbor symmetry and opposite_dir involution
	var sym_ok: bool = true
	var center := Vector2i(3, -2)
	var nbrs: Array[Vector2i] = HexMath.neighbors(center)
	t.check(nbrs.size() == 6, "HexMath: neighbors returns 6 coords")
	for d in range(6):
		var opp: int = HexMath.opposite_dir(d)
		if HexMath.opposite_dir(opp) != d:
			sym_ok = false
		if HexMath.DIRS[d] + HexMath.DIRS[opp] != Vector2i.ZERO:
			sym_ok = false
		var n: Vector2i = nbrs[d]
		if HexMath.distance(center, n) != 1:
			sym_ok = false
		if HexMath.neighbors(n)[opp] != center:
			sym_ok = false
		if HexMath.dir_index(center, n) != d or HexMath.dir_index(n, center) != opp:
			sym_ok = false
	t.check(sym_ok, "HexMath: all 6 directions satisfy opposite_dir & neighbor symmetry")

	# Hand-calculated pointy-top world projection (hex_radius_m = 1000.0 m)
	var r_m: float = 1000.0
	var p_e: Vector2 = HexMath.to_world_2d(Vector2i(1, 0), r_m)
	var p_se: Vector2 = HexMath.to_world_2d(Vector2i(0, 1), r_m)
	var p_ne: Vector2 = HexMath.to_world_2d(Vector2i(1, -1), r_m)
	t.check(p_e.distance_to(Vector2(1732.0508, 0.0)) < 0.01, "HexMath: (1,0) projects due East to (1732.05, 0)")
	t.check(p_se.distance_to(Vector2(866.0254, 1500.0)) < 0.01, "HexMath: (0,1) projects SE to (866.03, 1500)")
	t.check(p_ne.distance_to(Vector2(866.0254, -1500.0)) < 0.01, "HexMath: (1,-1) projects NE to (866.03, -1500)")

	# Exact roundtrip to_world_2d -> from_world_2d for centers AND interior offsets
	var roundtrip_ok: bool = true
	var offsets: Array[Vector2] = [
		Vector2.ZERO,
		Vector2(350.0, 0.0),
		Vector2(-300.0, 250.0),
		Vector2(200.0, -350.0),
		Vector2(-150.0, -300.0),
	]
	for coord in HexMath.spiral(Vector2i.ZERO, 4):
		var cpos: Vector2 = HexMath.to_world_2d(coord, r_m)
		for off in offsets:
			if HexMath.from_world_2d(cpos + off, r_m) != coord:
				roundtrip_ok = false
	t.check(roundtrip_ok, "HexMath: to_world_2d -> from_world_2d cube-rounding roundtrips accurately across R=4")

	# Strict coord-key parsing rejects malformed strings
	var p_ok: Dictionary = HexMath.try_parse_coord_key(" -3 , 7 ")
	var p_bad1: Dictionary = HexMath.try_parse_coord_key("abc,def")
	var p_bad2: Dictionary = HexMath.try_parse_coord_key("1,2,3")
	t.check(bool(p_ok["ok"]) and (p_ok["coord"] as Vector2i) == Vector2i(-3, 7), "HexMath: try_parse_coord_key parses valid integers")
	t.check(not bool(p_bad1["ok"]) and not bool(p_bad2["ok"]), "HexMath: try_parse_coord_key rejects malformed keys")

	# Gate local positions: exact inradius (866.0254 m) and cross-hex seam coincidence
	var gate_ok: bool = true
	var expected_inradius: float = r_m * HexMath.SQRT3_HALF
	var anchor := Vector2i(-2, 3)
	for d in range(6):
		var local_a: Vector2 = HexMath.gate_local_pos(d, r_m)
		if absf(local_a.length() - expected_inradius) > 0.01:
			gate_ok = false
		var world_a: Vector2 = HexMath.to_world_2d(anchor, r_m) + local_a
		var nb: Vector2i = anchor + HexMath.DIRS[d]
		var world_b: Vector2 = HexMath.to_world_2d(nb, r_m) + HexMath.gate_local_pos(HexMath.opposite_dir(d), r_m)
		if world_a.distance_to(world_b) > 0.001:
			gate_ok = false
	t.check(gate_ok, "HexMath: gate_local_pos lies at exact inradius 866.03 m and coincides across shared edges")


func _test_hex_math_astar_and_supply_bfs(t: SceneTree) -> void:
	# Bounded R=3 hex board with an impassable barrier blocking direct path from (-2,0) to (2,0)
	var board: Dictionary = {}
	for c in HexMath.spiral(Vector2i.ZERO, 3):
		board[c] = true
	var wall: Array[Vector2i] = [Vector2i(0, 0), Vector2i(0, -1), Vector2i(0, 1)]
	for w in wall:
		board.erase(w)

	var passable := func(c: Vector2i) -> bool:
		return board.has(c)

	# Optimal detour around q=0 wall passes through (0,-2) or (0,2): dist 2+4 = 6 steps (7 hexes)
	var path: Array[Vector2i] = HexMath.astar(Vector2i(-2, 0), Vector2i(2, 0), passable)
	var path_valid: bool = path.size() == 7 and path[0] == Vector2i(-2, 0) and path[-1] == Vector2i(2, 0)
	for i in range(path.size()):
		if not board.has(path[i]):
			path_valid = false
		if i > 0 and HexMath.distance(path[i - 1], path[i]) != 1:
			path_valid = false
	t.check(path_valid, "HexMath: A* routes cleanly around impassable hex wall")

	# Weighted A*: penalize (0,0) heavily so A* detours around it instead of taking the 2-step center
	var full_board: Dictionary = {}
	for c in HexMath.spiral(Vector2i.ZERO, 2):
		full_board[c] = true
	var cost_fn := func(_a: Vector2i, b: Vector2i) -> float:
		return 10.0 if b == Vector2i.ZERO else 1.0
	var weighted: Array[Vector2i] = HexMath.astar(Vector2i(-1, 0), Vector2i(1, 0), func(c: Vector2i) -> bool: return full_board.has(c), cost_fn)
	t.check(weighted.size() == 4 and not weighted.has(Vector2i.ZERO), "HexMath: A* prefers 3-step detour (cost 3) over center mountain (cost 11)")

	# Fractional step cost optimality (min_step_cost = 0.5):
	# Direct 2-step path via (0,0) costs 0.9 + 0.9 = 1.8; 3-step detour costs 0.5 * 3 = 1.5.
	# Without min_step_cost scaling h, unscaled h=1.0 would expand (1,0) at f=1.8 prematurely.
	var frac_cost := func(a: Vector2i, b: Vector2i) -> float:
		return 0.9 if (a == Vector2i.ZERO or b == Vector2i.ZERO) else 0.5
	var frac_path: Array[Vector2i] = HexMath.astar(Vector2i(-1, 0), Vector2i(1, 0), func(c: Vector2i) -> bool: return full_board.has(c), frac_cost, 0.5)
	t.check(frac_path.size() == 4 and not frac_path.has(Vector2i.ZERO), "HexMath: A* with min_step_cost=0.5 finds optimal 1.5-cost detour over 1.8-cost direct path")

	# Unreachable island returns empty path and is excluded from find_supplied_hexes
	var isolated_board: Dictionary = {
		Vector2i(-2, 0): true,
		Vector2i(-1, 0): true,
		Vector2i(2, 0): true,
	}
	var iso_pass := func(c: Vector2i) -> bool:
		return isolated_board.has(c)
	t.check(HexMath.astar(Vector2i(-2, 0), Vector2i(2, 0), iso_pass).is_empty(), "HexMath: A* returns empty array when goal is disconnected")
	var supplied: Dictionary = HexMath.find_supplied_hexes([Vector2i(-2, 0)], iso_pass)
	t.check(supplied.has(Vector2i(-2, 0)) and supplied.has(Vector2i(-1, 0)) and not supplied.has(Vector2i(2, 0)), "HexMath: find_supplied_hexes marks connected hexes and excludes cut-off island")


func _test_world_presets_and_structure(t: SceneTree) -> void:
	var w_skirmish := HexWorld.new({"seed": 101, "size_preset": "SKIRMISH", "biome_mix": "mixed"})
	var w_campaign := HexWorld.new({"seed": 202, "size_preset": "CAMPAIGN", "biome_mix": "mixed"})
	var w_grand := HexWorld.new({"seed": 303, "size_preset": "GRAND_WAR", "biome_mix": "mixed"})

	t.check(w_skirmish.regions.size() == 19, "HexWorld: SKIRMISH preset generates exact 19 hexes (R=2)")
	t.check(w_campaign.regions.size() == 61, "HexWorld: CAMPAIGN preset generates exact 61 hexes (R=4)")
	t.check(w_grand.regions.size() == 127, "HexWorld: GRAND_WAR preset generates exact 127 hexes (R=6)")
	t.check(HexWorld.radius_for_preset("CONTINENTAL") == 10, "HexWorld: CONTINENTAL preset maps to R=10 (331 hexes)")

	# Capitals, Victory Towns, Relic Bases, all 5 Resource types, and Industry hubs
	var worlds: Array[HexWorld] = [w_skirmish, w_campaign]
	for w in worlds:
		t.check(w.west_capital != w.east_capital, "HexWorld: West and East capitals are distinct")
		var wc: Dictionary = w.get_region(w.west_capital)
		var ec: Dictionary = w.get_region(w.east_capital)
		t.check(not bool(wc["is_water"]) and not bool(ec["is_water"]), "HexWorld: both capitals sit on solid land")
		t.check(String(wc["owner"]) == w.west_faction and String(ec["owner"]) == w.east_faction, "HexWorld: capitals belong to their factions")
		t.check(w.victory_towns.size() >= 3 and w.relic_bases.size() >= 2, "HexWorld: Victory Towns and Relic Bases are placed")

		var found_resources: Dictionary = {}
		var found_industry: Dictionary = {}
		var seaports_coastal: bool = true
		for coord in w.ordered_coords:
			var reg: Dictionary = w.regions[coord]
			for f in reg["resource_fields"]:
				found_resources[String(f["type"])] = true
			for ind in reg["industry"]:
				var ind_s: String = String(ind)
				found_industry[ind_s] = true
				if ind_s == "seaport" and not bool(reg["is_coastal"]):
					seaports_coastal = false

		for rt in HexWorld.RESOURCE_TYPES:
			t.check(found_resources.has(rt), "HexWorld: all 5 Foxhole resource types present (%s, R=%d)" % [rt, w.radius])
		for it in ["refinery", "factory", "mpf", "storage_depot", "vehicle_garage"]:
			t.check(found_industry.has(it), "HexWorld: core industry hub present (%s, R=%d)" % [it, w.radius])
		t.check(seaports_coastal, "HexWorld: every Seaport sits on a coastal hex (R=%d)" % w.radius)

	# Uniform biome override check
	var w_winter := HexWorld.new({"seed": 404, "radius": 2, "biome_mix": "winter"})
	var all_winter: bool = true
	for coord in w_winter.ordered_coords:
		if String(w_winter.regions[coord]["biome"]) != "winter":
			all_winter = false
	t.check(all_winter, "HexWorld: biome_mix='winter' generates winter biome across continent")


func _test_continental_mountains_and_road_graph(t: SceneTree) -> void:
	# Instantiate full CONTINENTAL (R=10, 331 hexes) and verify invariants, mountains, passes & connected roads
	var w_cont := HexWorld.new({"seed": 9090, "size_preset": "CONTINENTAL", "biome_mix": "mixed"})
	t.check(w_cont.regions.size() == 331, "HexWorld: CONTINENTAL preset generates exact 331 hexes (R=10)")

	var cont_resources: Dictionary = {}
	var mtn_count: int = 0
	var pass_count: int = 0
	var mtn_roadless: bool = true
	var pass_has_road: bool = true
	for coord in w_cont.ordered_coords:
		var reg: Dictionary = w_cont.regions[coord]
		for f in reg["resource_fields"]:
			cont_resources[String(f["type"])] = true
		var terr: String = String(reg["terrain"])
		if terr == "mountain":
			mtn_count += 1
			if int(reg["gate_mask"]) != 0:
				mtn_roadless = false
		elif terr == "pass":
			pass_count += 1
			if int(reg["gate_mask"]) == 0:
				pass_has_road = false

	t.check(cont_resources.size() == 5, "HexWorld: CONTINENTAL contains all 5 Foxhole resource types")
	t.check(mtn_count > 0 and mtn_roadless, "HexWorld: CONTINENTAL preserves genuine mountain peaks (%d) without dead-end roads" % mtn_count)
	t.check(pass_count > 0 and pass_has_road, "HexWorld: CONTINENTAL carves mountain passes (%d) where highways cross ridges" % pass_count)

	# Native 2-arg has_road_between works directly in astar & find_supplied_hexes with ZERO (a == b) wrapper
	var self_road: Array[Vector2i] = HexMath.astar(w_cont.west_capital, w_cont.west_capital, w_cont.has_road_between)
	t.check(self_road.size() == 1 and self_road[0] == w_cont.west_capital, "HexMath: 2-arg astar(cap, cap, has_road_between) returns [cap] without self-loop check")
	var direct_path: Array[Vector2i] = HexMath.astar(w_cont.west_capital, w_cont.east_capital, w_cont.has_road_between)
	t.check(not direct_path.is_empty() and direct_path[0] == w_cont.west_capital and direct_path[-1] == w_cont.east_capital, "HexWorld: direct astar(west_cap, east_cap, has_road_between) finds CONTINENTAL highway")

	# Every non-mountain land hex AND every hex with any road gate is reachable from west_capital (zero disconnected road islands)
	var road_net: Dictionary = HexMath.find_supplied_hexes([w_cont.west_capital], w_cont.has_road_between)
	var road_islands: int = 0
	for coord in w_cont.ordered_coords:
		var reg: Dictionary = w_cont.regions[coord]
		if bool(reg["is_water"]):
			continue
		var should_connect: bool = String(reg["terrain"]) != "mountain" or int(reg["gate_mask"]) != 0
		if should_connect and not road_net.has(coord):
			road_islands += 1
	t.check(road_islands == 0, "HexWorld: CONTINENTAL has zero disconnected road islands or roadless non-mountain hexes (%d)" % road_islands)

	# Campaign (R=4) also preserves non-zero mountain peaks
	var w_camp := HexWorld.new({"seed": 202, "radius": 4, "biome_mix": "mixed"})
	var camp_mtns: int = 0
	for coord in w_camp.ordered_coords:
		if String(w_camp.regions[coord]["terrain"]) == "mountain":
			camp_mtns += 1
	t.check(camp_mtns > 0, "HexWorld: CAMPAIGN (R=4) preserves non-zero mountain peaks (%d)" % camp_mtns)


func _test_border_gate_symmetry(t: SceneTree) -> void:
	for r_val in [2, 4]:
		var w := HexWorld.new({"seed": 777 + r_val, "radius": r_val, "biome_mix": "mixed"})
		var road_sym: bool = true
		var rail_sym: bool = true
		var river_sym: bool = true
		for coord in w.ordered_coords:
			var reg: Dictionary = w.regions[coord]
			var gm: int = int(reg["gate_mask"])
			var rm: int = int(reg["rail_mask"])
			var rvm: int = int(reg["river_mask"])
			for d in range(6):
				var bit: int = 1 << d
				var opp_bit: int = 1 << HexMath.opposite_dir(d)
				var nb: Vector2i = coord + HexMath.DIRS[d]
				if (gm & bit) != 0:
					if not w.regions.has(nb) or (int(w.regions[nb]["gate_mask"]) & opp_bit) == 0:
						road_sym = false
				if (rm & bit) != 0:
					if not w.regions.has(nb) or (int(w.regions[nb]["rail_mask"]) & opp_bit) == 0:
						rail_sym = false
				if (rvm & bit) != 0:
					if not w.regions.has(nb) or (int(w.regions[nb]["river_mask"]) & opp_bit) == 0:
						river_sym = false

		t.check(road_sym, "HexWorld: road gate_mask is strictly symmetric across all borders (R=%d)" % r_val)
		t.check(rail_sym, "HexWorld: rail_mask is strictly symmetric across all borders (R=%d)" % r_val)
		t.check(river_sym, "HexWorld: river_mask is strictly symmetric across all borders (R=%d)" % r_val)

		# Verify continuous highway path following ONLY gate_mask edges directly via has_road_between
		var road_path: Array[Vector2i] = HexMath.astar(w.west_capital, w.east_capital, w.has_road_between)
		t.check(not road_path.is_empty() and road_path[0] == w.west_capital and road_path[-1] == w.east_capital, "HexWorld: continuous gate-matched highway connects West & East capitals (R=%d)" % r_val)


func _test_deterministic_seed_parity(t: SceneTree) -> void:
	var cfg := {
		"seed": 424242,
		"radius": 4,
		"biome_mix": "mixed",
		"resource_density": 1.2,
		"water_level": 0.28,
		"west_faction": "coalition",
		"east_faction": "syndicate",
	}
	var w1 := HexWorld.new(cfg)
	var w2 := HexWorld.new(cfg)
	var cfg_diff := cfg.duplicate(true)
	cfg_diff["seed"] = 987654
	var w3 := HexWorld.new(cfg_diff)

	var parity_ok: bool = (
		w1.west_capital == w2.west_capital
		and w1.east_capital == w2.east_capital
		and w1.victory_towns == w2.victory_towns
		and w1.relic_bases == w2.relic_bases
		and w1.active_hex == w2.active_hex
	)
	var elev_diff_count: int = 0
	for coord in w1.ordered_coords:
		var r1: Dictionary = w1.regions[coord]
		var r2: Dictionary = w2.regions[coord]
		var r3: Dictionary = w3.regions[coord]
		if not is_equal_approx(float(r1["elevation"]), float(r2["elevation"])):
			parity_ok = false
		if String(r1["terrain"]) != String(r2["terrain"]) or String(r1["owner"]) != String(r2["owner"]):
			parity_ok = false
		if int(r1["gate_mask"]) != int(r2["gate_mask"]) or int(r1["rail_mask"]) != int(r2["rail_mask"]) or int(r1["river_mask"]) != int(r2["river_mask"]):
			parity_ok = false
		if (r1["resource_fields"] as Array).size() != (r2["resource_fields"] as Array).size():
			parity_ok = false
		else:
			var f1: Array = r1["resource_fields"]
			var f2: Array = r2["resource_fields"]
			for i in range(f1.size()):
				if String(f1[i]["type"]) != String(f2[i]["type"]) or not is_equal_approx(float(f1[i]["max_yield"]), float(f2[i]["max_yield"])):
					parity_ok = false
		if absf(float(r1["elevation"]) - float(r3["elevation"])) > 0.01:
			elev_diff_count += 1

	t.check(parity_ok, "HexWorld: identical seed produces bit-for-bit identical capitals, towns, masks, resources, and elevation")
	t.check(elev_diff_count >= 10, "HexWorld: different seed produces a distinct continent (%d differing hexes)" % elev_diff_count)


func _test_encirclement_and_supply_cutoff(t: SceneTree) -> void:
	var w := HexWorld.new({"seed": 555123, "radius": 4, "biome_mix": "mixed"})
	t.check(w.get_encircled_hexes().is_empty(), "HexWorld: newly generated continent has zero encircled pockets")

	# Pick an inland West-owned non-capital, non-seaport hex at distance >= 2 from west_capital
	var target := Vector2i(999999, 999999)
	for coord in w.ordered_coords:
		var reg: Dictionary = w.regions[coord]
		if bool(reg["is_water"]) or String(reg["owner"]) != w.west_faction:
			continue
		if bool(reg["is_capital"]) or (reg["industry"] as Array).has("seaport"):
			continue
		if HexMath.distance(coord, w.west_capital) >= 2:
			target = coord
			break

	t.check(target != Vector2i(999999, 999999), "Setup: found inland West hex at distance >= 2 from capital")
	if target == Vector2i(999999, 999999):
		return

	t.check(bool(w.regions[target]["is_supplied"]) and not bool(w.regions[target]["is_encircled"]), "HexWorld: target hex starts supplied and not encircled")

	# Cut off target completely by flipping all adjacent land hexes to East
	for n in HexMath.neighbors(target):
		if w.has_hex(n) and not bool(w.regions[n]["is_water"]):
			w.regions[n]["owner"] = w.east_faction

	w.recompute_frontlines()
	var treg: Dictionary = w.regions[target]
	t.check(not bool(treg["is_supplied"]) and bool(treg["is_encircled"]) and int(treg["supply_hops"]) == -1, "HexWorld: surrounded inland hex is flagged is_encircled == true and unsupplied")

	# Hand-calculated attrition over 100 s: supplies 80 - 0.15*100 = 65.0, strength 60 - 0.08*100 = 52.0
	treg["garrison_supplies"] = 80.0
	treg["garrison_strength"] = 60.0
	treg["encircled_sec"] = 0.0
	w.tick_strategic(100.0)
	t.check(is_equal_approx(float(treg["encircled_sec"]), 100.0), "HexWorld: encircled_sec accumulates 100.0 s")
	t.check(absf(float(treg["garrison_supplies"]) - 65.0) < 0.01, "HexWorld: encircled garrison supplies drop 80 -> 65 in 100 s")
	t.check(absf(float(treg["garrison_strength"]) - 52.0) < 0.01, "HexWorld: encircled garrison strength drops 60 -> 52 in 100 s")

	# Piecewise dt-invariant starved encirclement attrition:
	# Starting at supplies=6.0, strength=60.0 over 100 s:
	# First 6.0 / 0.15 = 40.0 s supplied (drain 40 * 0.08 = 3.2), then 60.0 s starved (drain 60 * 0.25 = 15.0)
	# Total strength loss = 18.2 -> 41.8, whether integrated in 1x100 s tick or 100x1 s ticks!
	var w_big := HexWorld.new({"seed": 555123, "radius": 4, "biome_mix": "mixed"})
	w_big.deserialize(w.serialize())
	var w_small := HexWorld.new({"seed": 555123, "radius": 4, "biome_mix": "mixed"})
	w_small.deserialize(w.serialize())
	w_big.regions[target]["garrison_supplies"] = 6.0
	w_big.regions[target]["garrison_strength"] = 60.0
	w_small.regions[target]["garrison_supplies"] = 6.0
	w_small.regions[target]["garrison_strength"] = 60.0
	w_big.tick_strategic(100.0)
	for _step in range(100):
		w_small.tick_strategic(1.0)
	t.check(is_equal_approx(float(w_big.regions[target]["garrison_supplies"]), 0.0) and absf(float(w_big.regions[target]["garrison_strength"]) - 41.8) < 0.001, "HexWorld: piecewise encirclement drains exact 18.2 strength across starvation boundary (60 -> 41.8)")
	t.check(absf(float(w_big.regions[target]["garrison_strength"]) - float(w_small.regions[target]["garrison_strength"])) < 0.001, "HexWorld: single 100 s tick matches 100x1 s ticks (dt-invariant)")

	# Reconnect a friendly land corridor from west_capital to target and verify encirclement clears
	var is_land := func(c: Vector2i) -> bool:
		return w.has_hex(c) and not bool(w.regions[c]["is_water"])
	var rescue_path: Array[Vector2i] = HexMath.astar(w.west_capital, target, is_land)
	for step in rescue_path:
		w.regions[step]["owner"] = w.west_faction
	w.recompute_frontlines()
	t.check(bool(treg["is_supplied"]) and not bool(treg["is_encircled"]) and int(treg["supply_hops"]) >= 1, "HexWorld: reconnecting supply corridor clears is_encircled and restores supply_hops")


func _test_symmetric_fog_of_war(t: SceneTree) -> void:
	var w := HexWorld.new({"seed": 888999, "radius": 4, "biome_mix": "mixed"})

	# D12: Neither faction initially sees the enemy's interior capital
	var west_view_east_cap: Dictionary = w.get_intel_for(w.west_faction, w.east_capital)
	var east_view_west_cap: Dictionary = w.get_intel_for(w.east_faction, w.west_capital)
	t.check(not bool(west_view_east_cap["spotted"]) and String(west_view_east_cap["owner"]) == "unknown", "D12: West cannot see unspotted East capital")
	t.check(not bool(east_view_west_cap["spotted"]) and String(east_view_west_cap["owner"]) == "unknown", "D12: East cannot see unspotted West capital")

	# Hidden enemy interior update must NOT leak to West's intel
	w.regions[w.east_capital]["garrison_strength"] = 42.0
	var hidden_check: Dictionary = w.get_intel_for(w.west_faction, w.east_capital)
	t.check(not bool(hidden_check["spotted"]) and float(hidden_check["force_estimate"]) < 0.0, "D12: mutating hidden enemy interior hex does not leak into West intel")

	# Spot East capital with 12.0 s comms latency: withheld at 8 s, delivered after 13 s
	w.spot_hex(w.west_faction, w.east_capital, "recon", 12.0)
	w.tick_strategic(8.0)
	t.check(not bool(w.get_intel_for(w.west_faction, w.east_capital)["spotted"]), "D12: recon report withheld during 12.0 s comms latency (t=8 s)")
	w.tick_strategic(5.0)
	var spotted_view: Dictionary = w.get_intel_for(w.west_faction, w.east_capital)
	t.check(bool(spotted_view["spotted"]) and String(spotted_view["owner"]) == w.east_faction and is_equal_approx(float(spotted_view["force_estimate"]), 42.0), "D12: recon report arrives after 12.0 s latency with snapshot force 42.0")
	t.check(not bool(w.get_intel_for(w.east_faction, w.west_capital)["spotted"]), "D12: West recon does not expose West capital to East")

	# Subsequent unspotted enemy change leaves West holding stale intel (42.0, not live 99.0)
	w.regions[w.east_capital]["garrison_strength"] = 99.0
	var stale_view: Dictionary = w.get_intel_for(w.west_faction, w.east_capital)
	t.check(is_equal_approx(float(stale_view["force_estimate"]), 42.0), "D12: West intel retains last spotted value (42.0) instead of live enemy truth (99.0)")

	# Stale delayed scout report must NOT overwrite fresher own-territory capture
	var capture_target: Vector2i = w.east_capital
	w.spot_hex(w.west_faction, capture_target, "recon", 12.0, 99.0) # reported_at_sec == 13.0, arrives at t=25.0
	w.tick_strategic(5.0) # t == 18.0
	t.check(not w.set_hex_owner(capture_target, "invalid_faction_id"), "HexWorld: set_hex_owner rejects invalid faction strings")
	t.check(w.set_hex_owner(capture_target, w.west_faction), "HexWorld: West captures target at t=18.0")
	w.tick_strategic(10.0) # t == 28.0; delayed t=13.0 report expires & must be ignored
	var fresh_view: Dictionary = w.get_intel_for(w.west_faction, capture_target)
	t.check(String(fresh_view["owner"]) == w.west_faction and is_equal_approx(float(fresh_view["reported_at_sec"]), 18.0), "D12: stale delayed scout report (t=13 s) does not overwrite fresher capture intel (t=18 s)")


func _test_tiers_strategic_tick_and_victory(t: SceneTree) -> void:
	var w := HexWorld.new({"seed": 314159, "radius": 4, "biome_mix": "mixed"})

	# D10 3-tier classification: active=1, adjacent/contested=2, deep backline=3
	t.check(w.tier_of(w.active_hex) == 1, "D10: active_hex runs at Tier 1")
	var adj_ok: bool = true
	for n in HexMath.neighbors(w.active_hex):
		if w.has_hex(n) and w.tier_of(n) != 2:
			adj_ok = false
	t.check(adj_ok, "D10: hexes adjacent to active_hex run at Tier 2")
	t.check(w.tier_of(w.west_capital) == 3 and w.tier_of(w.east_capital) == 3, "D10: backline capitals far from active_hex run at Tier 3")

	# Hand-calculated resource regeneration + Tier 3 passive industry output over 10.0 s
	var wc: Dictionary = w.regions[w.west_capital]
	wc["industry_output"] = {"bmats": 0.0, "rmats": 0.0, "emats": 0.0, "hemats": 0.0, "diesel": 0.0, "petrol": 0.0, "crates": 0.0}
	var sample_field: Dictionary = {}
	for coord in w.ordered_coords:
		var flist: Array = w.regions[coord]["resource_fields"]
		if not flist.is_empty():
			sample_field = flist[0]
			break
	t.check(not sample_field.is_empty(), "Setup: located resource field for regen check")
	var expected_yield: float = 0.0
	if not sample_field.is_empty():
		var max_y: float = float(sample_field["max_yield"])
		var regen_rate: float = float(sample_field["regen_per_sec"])
		sample_field["yield_remaining"] = max_y - 1000.0
		expected_yield = minf(max_y, (max_y - 1000.0) + regen_rate * 10.0)

	w.tick_strategic(10.0)
	if not sample_field.is_empty():
		t.check(absf(float(sample_field["yield_remaining"]) - expected_yield) < 0.01, "HexWorld: resource field regenerates exact regen_per_sec * 10 s")

	# Capital has refinery (0.5 bmats/s, 0.25 diesel/s, 0.08 rmats/s), factory (0.05 crates/s), mpf (0.12 crates/s), vehicle_garage (0.04 rmats/s)
	var out: Dictionary = wc["industry_output"]
	var expected_bmats: float = 5.0 + (2.0 if (wc["industry"] as Array).has("seaport") else 0.0)
	t.check(absf(float(out["crates"]) - 1.7) < 0.001, "HexWorld: Tier 3 capital factory+mpf outputs exact 1.7 crates in 10 s")
	t.check(absf(float(out["diesel"]) - 2.5) < 0.001, "HexWorld: Tier 3 capital refinery outputs exact 2.5 diesel in 10 s")
	t.check(absf(float(out["rmats"]) - 1.2) < 0.001, "HexWorld: Tier 3 capital refinery+garage outputs exact 1.2 rmats in 10 s")
	t.check(absf(float(out["bmats"]) - expected_bmats) < 0.001, "HexWorld: Tier 3 capital refinery outputs exact %.1f bmats in 10 s" % expected_bmats)

	# D7 Dynamic Victory conditions: undecided initially, then capital, VT majority, manpower, morale
	var st0: Dictionary = w.victory_status()
	t.check(not bool(st0["decided"]), "D7: fresh campaign starts undecided")

	# 1. Capital capture
	w.regions[w.east_capital]["owner"] = w.west_faction
	var st_cap: Dictionary = w.victory_status()
	t.check(bool(st_cap["decided"]) and String(st_cap["winner"]) == w.west_faction and String(st_cap["reason"]) == "capital_captured", "D7: capturing East capital awards West victory")
	w.regions[w.east_capital]["owner"] = w.east_faction

	# 2. Morale collapse
	w.morale[w.east_faction] = 0.10
	var st_mor: Dictionary = w.victory_status()
	t.check(bool(st_mor["decided"]) and String(st_mor["winner"]) == w.west_faction and String(st_mor["reason"]) == "morale_collapsed", "D7: East morale below 0.15 awards West victory")
	w.morale[w.east_faction] = 1.0

	# 3. Manpower exhaustion
	w.manpower[w.west_faction] = 0.0
	var st_mp: Dictionary = w.victory_status()
	t.check(bool(st_mp["decided"]) and String(st_mp["winner"]) == w.east_faction and String(st_mp["reason"]) == "manpower_exhausted", "D7: West manpower exhaustion awards East victory")
	w.manpower[w.west_faction] = 1000.0

	# 4. Victory Town majority (without taking enemy capital)
	var req_vt: int = int(st0["victory_towns_required"])
	var given: int = 0
	for vt in w.victory_towns:
		if vt == w.east_capital:
			continue
		w.regions[vt]["owner"] = w.west_faction
		given += 1
		if given >= req_vt:
			break
	var st_vt: Dictionary = w.victory_status()
	t.check(bool(st_vt["decided"]) and String(st_vt["winner"]) == w.west_faction and String(st_vt["reason"]) == "victory_towns", "D7: holding >= %d/%d Victory Towns wins without taking enemy capital" % [req_vt, w.victory_towns.size()])


func _test_serialize_deserialize_roundtrip(t: SceneTree) -> void:
	var w := HexWorld.new({"seed": 202612, "radius": 4, "biome_mix": "mixed", "west_faction": "wardens", "east_faction": "colonials"})
	w.manpower[w.west_faction] = 735.5
	w.morale[w.east_faction] = 0.68
	w.spot_hex(w.west_faction, w.east_capital, "recon", 0.0, 55.0)
	w.spot_hex(w.east_faction, w.west_capital, "recon", 15.0, 88.0)
	w.tick_strategic(5.0)

	# Full JSON roundtrip (exercises stringified keys and JSON float coercion)
	var raw_dict: Dictionary = w.serialize()
	var json_text: String = JSON.stringify(raw_dict)
	var parsed: Variant = JSON.parse_string(json_text)
	t.check(parsed is Dictionary, "D20: serialized HexWorld encodes to valid JSON Dictionary")
	if not (parsed is Dictionary):
		return

	var restored := HexWorld.new({"seed": 1, "radius": 2})
	restored.deserialize(parsed as Dictionary)

	t.check(restored.world_seed == w.world_seed and restored.radius == w.radius, "D20: seed and radius roundtrip cleanly")
	t.check(restored.west_faction == "wardens" and restored.east_faction == "colonials", "D20: faction ids roundtrip cleanly")
	t.check(restored.west_capital == w.west_capital and restored.east_capital == w.east_capital and restored.active_hex == w.active_hex, "D20: capitals and active_hex roundtrip cleanly")
	t.check(is_equal_approx(restored.sim_time_sec, 5.0), "D20: sim_time_sec roundtrips cleanly")
	t.check(is_equal_approx(float(restored.manpower["wardens"]), 735.5) and is_equal_approx(float(restored.morale["colonials"]), 0.68), "D20: manpower and morale roundtrip cleanly")
	t.check(restored.regions.size() == w.regions.size() and restored.victory_towns == w.victory_towns and restored.relic_bases == w.relic_bases, "D20: region count, Victory Towns, and Relic Bases roundtrip cleanly")

	var all_regions_match: bool = true
	for coord in w.ordered_coords:
		var a: Dictionary = w.regions[coord]
		var b: Dictionary = restored.regions[coord]
		if String(a["owner"]) != String(b["owner"]) or String(a["terrain"]) != String(b["terrain"]) or String(a["name"]) != String(b["name"]):
			all_regions_match = false
		if int(a["gate_mask"]) != int(b["gate_mask"]) or int(a["rail_mask"]) != int(b["rail_mask"]) or int(a["river_mask"]) != int(b["river_mask"]):
			all_regions_match = false
		if not is_equal_approx(float(a["elevation"]), float(b["elevation"])):
			all_regions_match = false
		if (a["resource_fields"] as Array).size() != (b["resource_fields"] as Array).size():
			all_regions_match = false
	t.check(all_regions_match, "D20: every hex region field matches after JSON serialize/deserialize")

	# Verify both delivered intel AND in-flight delayed intel roundtrip
	var rw_intel: Dictionary = restored.get_intel_for("wardens", restored.east_capital)
	t.check(bool(rw_intel["spotted"]) and is_equal_approx(float(rw_intel["force_estimate"]), 55.0), "D20: delivered intel roundtrips faithfully")
	t.check(not bool(restored.get_intel_for("colonials", restored.west_capital)["spotted"]), "D20: in-flight delayed intel stays withheld after restore (10 s remaining)")
	restored.tick_strategic(11.0)
	var re_intel: Dictionary = restored.get_intel_for("colonials", restored.west_capital)
	t.check(bool(re_intel["spotted"]) and is_equal_approx(float(re_intel["force_estimate"]), 88.0), "D20: pending delayed intel delivers on schedule after restore")

	# Forward compatibility (D20): partial older save missing optional fields loads cleanly with defaults
	var older: Dictionary = (parsed as Dictionary).duplicate(true)
	older.erase("pending_intel")
	older.erase("morale")
	older.erase("sim_time_sec")
	var legacy := HexWorld.new({"seed": 1, "radius": 2})
	legacy.deserialize(older)
	t.check(legacy.regions.size() == 61 and is_equal_approx(float(legacy.morale["wardens"]), 1.0), "D20: partial older save deserializes cleanly with safe defaults")


func _test_corrupt_and_empty_deserialize(t: SceneTree) -> void:
	# Empty {} save must deserialize safely into a valid default world with recomputed tiers
	var empty_world := HexWorld.new({"seed": 1, "radius": 2})
	empty_world.deserialize({})
	var empty_vs: Dictionary = empty_world.victory_status()
	t.check(empty_world.regions.size() == 61 and empty_world.has_hex(empty_world.active_hex) and empty_world.tier_of(empty_world.active_hex) == 1, "D20: empty {} save deserializes safely with valid active_hex and tiers")
	t.check(not bool(empty_vs["decided"]), "D20: empty {} save evaluates victory_status without crashing")

	# Corrupt save with null fields, wrong container types, out-of-range coords, and malformed intel keys
	var corrupt := {
		"config": {"seed": null, "radius": "bad", "water_level": null, "west_faction": null},
		"sim_time_sec": null,
		"active_hex": "not_a_coord",
		"west_capital": [999, 999],
		"east_capital": null,
		"victory_towns": [null, "junk", [99, 99], [0, 0]],
		"relic_bases": "not_an_array",
		"manpower": null,
		"morale": 42,
		"regions": {
			"0,0": {"elevation": null, "gate_mask": "bad", "resource_fields": [null, "junk"], "industry": [null, "factory"], "industry_output": "bad"},
			"1,0": null,
		},
		"intel_west": {
			"not_a_coord": {"owner": "east", "force_estimate": 77.0},
			"0,0": {"owner": "west", "force_estimate": 33.0, "reported_at_sec": 4.0},
			"1,0": "bad_record",
		},
		"intel_east": "bad_map",
		"pending_intel": [null, "junk", {"coord": [99, 99], "report": {}}],
	}
	var resilient := HexWorld.new({"seed": 1, "radius": 2})
	resilient.deserialize(corrupt)
	t.check(resilient.regions.size() == 61 and resilient.has_hex(resilient.active_hex), "D20: corrupt save with nulls/wrong types deserializes without crashing")
	t.check(resilient.victory_towns.size() == 1 and resilient.victory_towns[0] == Vector2i.ZERO, "D20: out-of-bounds and null Victory Towns are rejected during deserialize")
	var w_intel_0: Dictionary = resilient.get_intel_for(resilient.west_faction, Vector2i.ZERO)
	t.check(bool(w_intel_0["spotted"]) and String(w_intel_0["owner"]) == "west" and is_equal_approx(float(w_intel_0["force_estimate"]), 33.0), "D20: malformed intel key 'not_a_coord' does not clobber valid (0,0) intel")
	var corrupt_vs: Dictionary = resilient.victory_status()
	t.check(int(corrupt_vs["total_victory_towns"]) == 1, "D20: victory_status runs cleanly on deserialized corrupt save")
