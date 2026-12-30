class_name SuiteTacticalAI
extends RefCounted
## Deterministic unit & integration tests for Arma Reforger-style SquadTactics and
## Strict Fog-of-War StrategicAI (A3, A4, A5, D3, D4, D12, D19, D20).
## Every expected value is derived independently by hand calculation.


func run(t: SceneTree) -> void:
	_test_fireteam_splits(t)
	_test_voxel_and_bunker_cover_scoring(t)
	_test_bounding_overwatch_flank_and_smoke(t)
	_test_medic_triage_engineer_and_logi(t)
	_test_vehicle_tactics_alignment_ammo_and_withdraw(t)
	_test_strategic_ai_strict_d12_fog_of_war(t)
	_test_d3_acting_commander_preserves_blueprints_and_supplies(t)
	_test_strategic_ai_serialization_roundtrip(t)


func _test_fireteam_splits(t: SceneTree) -> void:
	var tac := SquadTactics.new()

	# N = 0
	var s0: Dictionary = tac.split_fireteams([] as Array[String], {})
	t.check((s0["base_of_fire"] as Array).is_empty() and (s0["maneuver"] as Array).is_empty(), "Fireteams N=0: both teams empty")

	# N = 1 (handles single soldier cleanly without crash or drop)
	var ids1: Array[String] = ["solo_1"]
	var s1: Dictionary = tac.split_fireteams(ids1, {"solo_1": "rifleman"})
	var bof1: Array[String] = s1["base_of_fire"]
	var man1: Array[String] = s1["maneuver"]
	t.check(bof1 == ["solo_1"] and man1.is_empty(), "Fireteams N=1: lone soldier assigned cleanly")

	# N = 2 (MG listed second must still be prioritized into base_of_fire)
	var ids2: Array[String] = ["m1_rfl", "m2_mg"]
	var s2: Dictionary = tac.split_fireteams(ids2, {"m1_rfl": "rifleman", "m2_mg": "mg"})
	var bof2: Array[String] = s2["base_of_fire"]
	var man2: Array[String] = s2["maneuver"]
	t.check(bof2 == ["m2_mg"] and man2 == ["m1_rfl"], "Fireteams N=2: MG prioritized into base_of_fire, rifleman in maneuver")

	# N = 6 (half = 3 base_of_fire, 3 maneuver; MG in base_of_fire)
	var ids6: Array[String] = ["r1", "r2", "r3", "sl", "med", "ar_mg"]
	var roles6: Dictionary = {
		"r1": "rifleman",
		"r2": "rifleman",
		"r3": "grenadier",
		"sl": "squad_leader",
		"med": "combat_medic",
		"ar_mg": "auto_rifleman",
	}
	var s6: Dictionary = tac.split_fireteams(ids6, roles6)
	var bof6: Array[String] = s6["base_of_fire"]
	var man6: Array[String] = s6["maneuver"]
	t.check(bof6.size() == 3 and man6.size() == 3, "Fireteams N=6: 3/3 balanced split")
	t.check(bof6.has("ar_mg"), "Fireteams N=6: auto_rifleman placed in base_of_fire")
	t.check(_all_unique_union(ids6, bof6, man6), "Fireteams N=6: disjoint complete partition")

	# N = 11 (half = 5 base_of_fire, 6 maneuver; both MG & fire_support in base_of_fire)
	var ids11: Array[String] = ["r1", "r2", "r3", "r4", "r5", "r6", "mg1", "fs2", "at1", "sl1", "med1"]
	var roles11: Dictionary = {
		"r1": "rifleman",
		"r2": "rifleman",
		"r3": "rifleman",
		"r4": "rifleman",
		"r5": "grenadier",
		"r6": "assault",
		"mg1": "mg",
		"fs2": "fire_support",
		"at1": "at_specialist",
		"sl1": "squad_leader",
		"med1": "medic",
	}
	var s11: Dictionary = tac.split_fireteams(ids11, roles11)
	var bof11: Array[String] = s11["base_of_fire"]
	var man11: Array[String] = s11["maneuver"]
	t.check(bof11.size() == 5 and man11.size() == 6, "Fireteams N=11: 5/6 custom squad split")
	t.check(bof11.has("mg1") and bof11.has("fs2") and bof11.has("at1"), "Fireteams N=11: MG, fire_support, and AT prioritized in base_of_fire")
	t.check(_all_unique_union(ids11, bof11, man11), "Fireteams N=11: disjoint complete partition")


func _test_voxel_and_bunker_cover_scoring(t: SceneTree) -> void:
	var tac := SquadTactics.new()
	var threat := Vector3(40.0, 0.0, 0.0)

	# Null-safe baseline on open ground: exact exposed penalty -2.0
	var score_null: float = tac.score_cover_point(Vector3.ZERO, threat, null, null)
	t.check(absf(score_null - (-2.0)) < 0.001, "Cover: null voxel/builder returns exact exposed score -2.0 (got %.3f)" % score_null)

	# Flat voxel terrain (relief = 0.0): open ground = -2.0
	var vw := VoxelWorldData.new(1944, "temperate", 0.0)
	var score_open: float = tac.score_cover_point(Vector3.ZERO, threat, vw, null)
	t.check(absf(score_open - (-2.0)) < 0.001, "Cover: flat open voxel ground scores -2.0 (got %.3f)" % score_open)

	# Carve 1.5 m deep trench with 0.45 m parapet along Z at x = 0:
	# recess = 1.5 m (+2.7), parapet lip rise (+1.35), crouch LOS blocked (+2.2 + 0.4/0.8) -> > +6.0
	vw.carve_trench_capsule(Vector3(0.0, 0.0, -8.0), Vector3(0.0, 0.0, 8.0), 1.6, 1.5, 0.45)
	var score_trench: float = tac.score_cover_point(Vector3(0.0, -1.5, 0.0), threat, vw, null)
	t.check(score_trench > 5.0 and score_trench > score_open + 6.0, "Cover: recessed voxel trench outranks open ground (trench=%.2f vs open=%.2f)" % [score_trench, score_open])

	# Carve underground bunker room at (20, -3.0, 20):
	# is_underground (+4.5) + solid overhead/wall LOS block (+2.2 + 0.8 = +3.0) = +7.5
	vw.carve_bunker_room(Vector3(20.0, -3.0, 20.0), Vector3(3.0, 1.2, 2.5), 0.0, Vector3(0.0, 0.0, 1.0))
	var score_bunker: float = tac.score_cover_point(Vector3(20.0, -3.0, 20.0), Vector3(60.0, 0.0, 20.0), vw, null)
	t.check(absf(score_bunker - 7.5) < 0.01, "Cover: underground voxel bunker scores exact 7.5 (got %.3f)" % score_bunker)
	t.check(score_bunker > score_trench and score_trench > score_open, "Cover: underground bunker > voxel trench > open ground")

	# Built BaseBuilder sandbag_wall & bunker_core (even with voxel_world == null)
	var bb := BaseBuilder.new()
	var mats: Dictionary = {"bmats": 1000}
	var wall_res: Dictionary = bb.place_blueprint("sandbag_wall", "west", Vector2i.ZERO, Vector3(5.0, 0.0, 0.0), 0.0)
	bb.work_structure(String(wall_res["id"]), 500.0, mats)

	# Soldier at (3.5, 0, 0) behind sandbag wall at x=5 facing threat at (40, 0, 0): dist_to_obb = 0.9 <= 3.5 -> +2.6
	var score_behind_wall: float = tac.score_cover_point(Vector3(3.5, 0.0, 0.0), threat, null, bb, "west")
	# Soldier at (6.5, 0, 0) on exposed side of wall facing (40, 0, 0): no wall between -> -2.0
	var score_front_wall: float = tac.score_cover_point(Vector3(6.5, 0.0, 0.0), threat, null, bb, "west")
	t.check(absf(score_behind_wall - 2.6) < 0.01, "Cover: behind built sandbag wall scores exact 2.6 (got %.3f)" % score_behind_wall)
	t.check(absf(score_front_wall - (-2.0)) < 0.01, "Cover: exposed front side of sandbag wall scores -2.0 (got %.3f)" % score_front_wall)

	var core_res: Dictionary = bb.place_blueprint("bunker_core", "west", Vector2i.ZERO, Vector3(-20.0, 0.0, 0.0), 0.0)
	bb.work_structure(String(core_res["id"]), 500.0, mats)
	var score_built_bunker: float = tac.score_cover_point(Vector3(-20.0, 0.0, 0.0), threat, null, bb, "west")
	t.check(score_built_bunker > score_behind_wall and score_built_bunker > 4.0, "Cover: occupying built bunker_core outranks sandbag wall (%.2f > %.2f)" % [score_built_bunker, score_behind_wall])


func _test_bounding_overwatch_flank_and_smoke(t: SceneTree) -> void:
	var tac := SquadTactics.new()
	var vw := VoxelWorldData.new(1944, "temperate", 0.0)

	var members: Array = [
		{"id": "a_sl", "role": "squad_leader", "pos": Vector3(0.0, 0.0, 0.0), "suppression": 0.20, "ammo_ratio": 0.9, "smoke_count": 2},
		{"id": "a_mg", "role": "mg", "pos": Vector3(0.0, 0.0, -2.0), "suppression": 0.20, "ammo_ratio": 0.9, "smoke_count": 1},
		{"id": "a_at", "role": "marksman", "pos": Vector3(0.0, 0.0, 2.0), "suppression": 0.20, "ammo_ratio": 0.9, "smoke_count": 1},
		{"id": "a_r1", "role": "rifleman", "pos": Vector3(1.0, 0.0, -1.0), "suppression": 0.20, "ammo_ratio": 0.9, "smoke_count": 1},
		{"id": "a_r2", "role": "rifleman", "pos": Vector3(1.0, 0.0, 1.0), "suppression": 0.20, "ammo_ratio": 0.9, "smoke_count": 1},
		{"id": "a_r3", "role": "grenadier", "pos": Vector3(1.0, 0.0, 3.0), "suppression": 0.20, "ammo_ratio": 0.9, "smoke_count": 1},
	]
	var squad: Dictionary = {
		"id": "alpha_1",
		"faction": "west",
		"order": "FLANK",
		"objective_pos": Vector3(80.0, 0.0, 0.0),
		"members": members,
	}
	var threats: Array[Dictionary] = [
		{"id": "foe_1", "pos": Vector3(80.0, 0.0, 0.0), "type": "infantry", "armor_mm": 0.0, "spotted": true},
		{"id": "hidden_foe", "pos": Vector3(30.0, 0.0, 0.0), "type": "tank", "armor_mm": 90.0, "spotted": false},
	]

	var res0: Dictionary = tac.evaluate_squad(squad, threats, [] as Array[Dictionary], vw, null, 1.0)
	var insp0: Dictionary = res0["inspector"]
	var dirs0: Dictionary = res0["directives"]

	# Verify D19 F3 inspector fields & D12 unspotted threat filtering
	for key in ["active_tactic", "bounding_phase", "base_of_fire_ids", "maneuver_ids", "threat_count", "suppression_avg", "supply_status"]:
		t.check(insp0.has(key), "D19 Inspector exposes key: %s" % key)
	t.check(String(insp0["active_tactic"]) == SquadTactics.SUPPRESS_AND_FLANK, "Bounding: enters SUPPRESS_AND_FLANK against spotted contact")
	t.check(int(insp0["bounding_phase"]) == 0, "Bounding: starts in phase 0")
	t.check(int(insp0["threat_count"]) == 1, "D12: unspotted threat filtered out (count == 1)")
	t.check(absf(float(insp0["suppression_avg"]) - 0.20) < 0.001, "Inspector: suppression_avg is exact 0.20")
	t.check(String(insp0["supply_status"]) == "GREEN", "Inspector: supply_status is GREEN at 0.9 ammo")

	var bof_ids: Array[String] = insp0["base_of_fire_ids"]
	var man_ids: Array[String] = insp0["maneuver_ids"]
	t.check(bof_ids.has("a_mg"), "Bounding: MG anchored in base_of_fire")

	# Base of fire suppresses in crouch/prone with no smoke at 0.20 suppression
	var bof_ok: bool = true
	for bid in bof_ids:
		var d: Dictionary = dirs0[bid]
		if String(d["action"]) != "suppress" or not (String(d["stance"]) in ["crouch", "prone"]) or bool(d["use_smoke"]):
			bof_ok = false
	t.check(bof_ok, "Bounding phase 0: base_of_fire suppresses in crouch/prone without smoke at 0.20 suppression")

	# Maneuver element flanks ~50 deg off threat axis (+X)
	var threat_axis := Vector2(1.0, 0.0)
	var flank_ok: bool = true
	for mid in man_ids:
		var d: Dictionary = dirs0[mid]
		var tp: Vector3 = d["target_pos"]
		var v2 := Vector2(tp.x - 0.5, tp.z - 0.5)
		var ang_deg: float = rad_to_deg(absf(threat_axis.angle_to(v2)))
		if String(d["action"]) != "flank_bound" or ang_deg < 30.0 or ang_deg > 70.0:
			flank_ok = false
	t.check(flank_ok, "Bounding phase 0: maneuver team flanks ~50 deg off threat axis")

	# Raise suppression to 0.65 (> 0.55 threshold): smoke must pop!
	for raw_m in members:
		(raw_m as Dictionary)["suppression"] = 0.65
	var res_smoke: Dictionary = tac.evaluate_squad(squad, threats, [] as Array[Dictionary], vw, null, 0.5)
	var insp_s: Dictionary = res_smoke["inspector"]
	var dirs_s: Dictionary = res_smoke["directives"]
	t.check(absf(float(insp_s["suppression_avg"]) - 0.65) < 0.001, "Suppression: average updated to 0.65")
	t.check(bool((dirs_s["a_mg"] as Dictionary)["use_smoke"]) and String((dirs_s["a_mg"] as Dictionary)["stance"]) == "prone", "Suppression > 0.55: base_of_fire pops smoke and goes prone")

	# Advance dt_sim past BOUND_PHASE_SEC (8.0 s): bounding_phase toggles 0 -> 1
	var res_p1: Dictionary = tac.evaluate_squad(squad, threats, [] as Array[Dictionary], vw, null, SquadTactics.BOUND_PHASE_SEC)
	var insp_p1: Dictionary = res_p1["inspector"]
	var dirs_p1: Dictionary = res_p1["directives"]
	t.check(int(insp_p1["bounding_phase"]) == 1, "Bounding: advancing dt_sim by 8.0 s flips bounding_phase to 1")
	t.check(String((dirs_p1["a_mg"] as Dictionary)["action"]) == "bound_up", "Bounding phase 1: base_of_fire bounds up")
	t.check(String((dirs_p1[man_ids[0]] as Dictionary)["action"]) == "suppress", "Bounding phase 1: maneuver team provides suppressive overwatch")

	# Single-soldier squad (N == 1) evaluates cleanly
	var solo_squad: Dictionary = {
		"id": "solo_sq",
		"faction": "west",
		"members": [{"id": "lone_1", "role": "rifleman", "pos": Vector3.ZERO, "suppression": 0.1}],
	}
	var res_solo: Dictionary = tac.evaluate_squad(solo_squad, threats, [] as Array[Dictionary], vw, null, 1.0)
	t.check((res_solo["directives"] as Dictionary).has("lone_1") and (res_solo["inspector"]["maneuver_ids"] as Array).is_empty(), "N=1 squad evaluates cleanly without empty maneuver crash")


func _test_medic_triage_engineer_and_logi(t: SceneTree) -> void:
	var tac := SquadTactics.new()

	# 1. Medic triage under fire: pops smoke & moves to downed squadmate
	var med_squad: Dictionary = {
		"id": "med_sq",
		"faction": "west",
		"members": [
			{"id": "doc_1", "role": "combat_medic", "pos": Vector3(0.0, 0.0, 0.0), "suppression": 0.3, "smoke_count": 2},
			{"id": "cas_1", "role": "rifleman", "pos": Vector3(12.0, 0.0, 4.0), "hp": 0.0, "downed": true, "bleeding": 1.0},
			{"id": "rfl_1", "role": "rifleman", "pos": Vector3(-2.0, 0.0, 2.0), "suppression": 0.3},
		],
	}
	var threats: Array[Dictionary] = [{"id": "e1", "pos": Vector3(65.0, 0.0, 0.0), "type": "infantry", "spotted": true}]
	var r_med: Dictionary = tac.evaluate_squad(med_squad, threats, [] as Array[Dictionary], null, null, 1.0)
	var doc_dir: Dictionary = r_med["directives"]["doc_1"]
	t.check(String(doc_dir["action"]) == "move_to_casualty", "Medic: moves toward downed squadmate")
	t.check((doc_dir["target_pos"] as Vector3).is_equal_approx(Vector3(12.0, 0.0, 4.0)), "Medic: targets exact casualty position")
	t.check(bool(doc_dir["use_smoke"]), "Medic: pops smoke under enemy fire to screen triage")

	# Move medic within revive range (<= 3.0 m) with clear field -> MEDIC_TRIAGE + revive_casualty
	(med_squad["members"][0] as Dictionary)["pos"] = Vector3(10.5, 0.0, 4.0)
	var r_rev: Dictionary = tac.evaluate_squad(med_squad, [] as Array[Dictionary], [] as Array[Dictionary], null, null, 1.0)
	t.check(String(r_rev["inspector"]["active_tactic"]) == SquadTactics.MEDIC_TRIAGE, "Medic: quiet casualty recovery enters MEDIC_TRIAGE")
	t.check(String((r_rev["directives"]["doc_1"] as Dictionary)["action"]) == "revive_casualty", "Medic: revives downed casualty within 3.0 m")

	# 2. Engineer targets nearest friendly blueprint, then damaged built structure
	var bb := BaseBuilder.new()
	var bp_far: Dictionary = bb.place_blueprint("watchtower", "west", Vector2i.ZERO, Vector3(60.0, 0.0, 0.0), 0.0)
	var bp_near: Dictionary = bb.place_blueprint("bunker_core", "west", Vector2i.ZERO, Vector3(25.0, 0.0, 10.0), 0.0)
	var near_id: String = String(bp_near["id"])
	var far_id: String = String(bp_far["id"])
	t.check(not near_id.is_empty() and not far_id.is_empty(), "Setup: placed two friendly blueprints")

	var eng_squad: Dictionary = {
		"id": "eng_sq",
		"faction": "west",
		"members": [
			{"id": "eng_1", "role": "combat_engineer", "pos": Vector3(0.0, 0.0, 0.0)},
			{"id": "grd_1", "role": "rifleman", "pos": Vector3(2.0, 0.0, 0.0)},
		],
	}
	var r_eng: Dictionary = tac.evaluate_squad(eng_squad, [] as Array[Dictionary], [] as Array[Dictionary], null, bb, 1.0)
	var eng_dir: Dictionary = r_eng["directives"]["eng_1"]
	t.check(String(r_eng["inspector"]["active_tactic"]) == SquadTactics.ENGINEER_BUILD, "Engineer: enters ENGINEER_BUILD when friendly blueprint awaits")
	t.check(String(eng_dir["action"]) == "build_structure" and String(eng_dir["target_struct_id"]) == near_id, "Engineer: targets nearest friendly blueprint (%s)" % near_id)
	t.check((eng_dir["target_pos"] as Vector3).is_equal_approx(Vector3(25.0, 0.0, 10.0)), "Engineer: moves to exact blueprint position")

	# Finish both blueprints and damage the closer one -> repair_structure
	var mats: Dictionary = {"bmats": 2000}
	bb.work_structure(near_id, 500.0, mats)
	bb.work_structure(far_id, 500.0, mats)
	bb.damage_structure(near_id, 600.0)
	var r_rep: Dictionary = tac.evaluate_squad(eng_squad, [] as Array[Dictionary], [] as Array[Dictionary], null, bb, 1.0)
	var rep_dir: Dictionary = r_rep["directives"]["eng_1"]
	t.check(String(rep_dir["action"]) == "repair_structure" and String(rep_dir["target_struct_id"]) == near_id, "Engineer: repairs damaged built structure")

	# 3. Logistics unit targets most urgent Stockpile.deficits() item
	var sp := Stockpile.new("depot_alpha", 200)
	sp.set_standing_order("bandage", 10, 20)
	sp.add_crates("bandage", 5) # urgency = 1.0 - 5/10 = 0.50
	sp.set_standing_order("ammo_rifle", 10, 20) # have 0 -> urgency = 1.00 (most urgent)
	var logi_squad: Dictionary = {
		"id": "logi_sq",
		"faction": "west",
		"depots": [{"id": "depot_alpha", "pos": Vector3(120.0, 0.0, -40.0), "stockpile": sp}],
		"members": [{"id": "drv_1", "role": "logi_driver", "pos": Vector3.ZERO}],
	}
	var r_logi: Dictionary = tac.evaluate_squad(logi_squad, [] as Array[Dictionary], [] as Array[Dictionary], null, null, 1.0)
	var drv_dir: Dictionary = r_logi["directives"]["drv_1"]
	t.check(String(r_logi["inspector"]["active_tactic"]) == SquadTactics.LOGI_HAUL, "Logistics: enters LOGI_HAUL for depot deficit")
	t.check(String(drv_dir["action"]) == "haul_supply" and String(drv_dir["ammo_choice"]) == "ammo_rifle" and String(drv_dir["target_struct_id"]) == "depot_alpha", "Logistics: targets highest-urgency Stockpile.deficits() item (ammo_rifle)")


func _test_vehicle_tactics_alignment_ammo_and_withdraw(t: SceneTree) -> void:
	var tac := SquadTactics.new()
	var tank: Dictionary = {
		"id": "tank_1",
		"vehicle_id": "medium_tank",
		"pos": Vector3(0.0, 0.0, 0.0),
		"yaw_rad": 0.0,
		"hp": 3400.0,
		"max_hp": 3400.0,
		"tracks_hp": 100.0,
	}
	var mixed_threats: Array[Dictionary] = [
		{"id": "inf_1", "pos": Vector3(0.0, 0.0, -35.0), "type": "infantry", "armor_mm": 0.0, "spotted": true},
		{"id": "enemy_mbt", "pos": Vector3(50.0, 0.0, -30.0), "type": "medium_tank", "armor_mm": 95.0, "has_at": true, "spotted": true},
	]

	var res_ap: Dictionary = tac.choose_vehicle_tactics(tank, mixed_threats)
	var yaw_ap: float = float(res_ap["desired_yaw_rad"])
	var hull_fwd: Vector3 = Basis(Vector3.UP, yaw_ap) * Vector3.FORWARD
	var to_mbt: Vector3 = Vector3(50.0, 0.0, -30.0).normalized()
	t.check(String(res_ap["target_id"]) == "enemy_mbt", "Armor: prioritizes strongest AT/armor threat over nearby rifleman")
	t.check(hull_fwd.dot(to_mbt) > 0.99, "Armor: frontal glacis aligns with enemy tank (dot=%.4f > 0.9)" % hull_fwd.dot(to_mbt))
	t.check(String(res_ap["ammo_choice"]) == "shell_tank_75" and String(res_ap["ammo_mode"]) == "AP", "Armor: selects AP shell_tank_75 against >= 15 mm armor")
	t.check(not bool(res_ap["should_withdraw"]) and String(res_ap["action"]) == "engage", "Armor: healthy tank engages")

	# Exact 15 mm threshold selects AP
	var light_armor: Array[Dictionary] = [{"id": "ac_1", "pos": Vector3(-40.0, 0.0, 0.0), "type": "armored_car", "armor_mm": 15.0, "spotted": true}]
	var res_edge: Dictionary = tac.choose_vehicle_tactics(tank, light_armor)
	t.check(String(res_edge["ammo_choice"]) == "shell_tank_75", "Armor: selects AP shell_tank_75 at exact 15 mm boundary")

	# Pure infantry selects coax MG (NOT AP)
	var inf_only: Array[Dictionary] = [{"id": "inf_1", "pos": Vector3(0.0, 0.0, -40.0), "type": "infantry", "armor_mm": 0.0, "spotted": true}]
	var res_coax: Dictionary = tac.choose_vehicle_tactics(tank, inf_only)
	t.check(String(res_coax["ammo_choice"]) == "ammo_mg" and String(res_coax["ammo_mode"]) == "COAX", "Armor: selects coax MG against infantry")

	# Unarmored structure selects HE
	var struct_only: Array[Dictionary] = [{"id": "bunk_1", "pos": Vector3(0.0, 0.0, -60.0), "type": "bunker", "armor_mm": 0.0, "spotted": true}]
	var res_he: Dictionary = tac.choose_vehicle_tactics(tank, struct_only)
	t.check(String(res_he["ammo_mode"]) == "HE" and String(res_he["ammo_choice"]) == "he", "Armor: selects HE against soft structure/bunker")

	# Hull HP below 35% (1000 / 3400 = 29.4%) triggers reverse-withdraw keeping front armor angled
	var low_hp_tank: Dictionary = tank.duplicate(true)
	low_hp_tank["hp"] = 1000.0
	var res_wd_hp: Dictionary = tac.choose_vehicle_tactics(low_hp_tank, mixed_threats)
	var fwd_wd: Vector3 = Basis(Vector3.UP, float(res_wd_hp["desired_yaw_rad"])) * Vector3.FORWARD
	t.check(bool(res_wd_hp["should_withdraw"]) and String(res_wd_hp["action"]) == "withdraw_repair" and bool(res_wd_hp["reverse"]) and bool(res_wd_hp["use_smoke"]), "Armor: withdraws in reverse under smoke below 35% HP")
	t.check(fwd_wd.dot(to_mbt) > 0.99, "Armor: maintains frontal armor facing threat during withdrawal")

	# Tracks HP below 40.0 triggers withdraw even at 100% hull HP
	var bad_tracks_tank: Dictionary = tank.duplicate(true)
	bad_tracks_tank["tracks_hp"] = 35.0
	var res_wd_tr: Dictionary = tac.choose_vehicle_tactics(bad_tracks_tank, mixed_threats)
	t.check(bool(res_wd_tr["should_withdraw"]) and String(res_wd_tr["action"]) == "withdraw_repair", "Armor: withdraws to repair when tracks_hp < 40.0")


func _test_strategic_ai_strict_d12_fog_of_war(t: SceneTree) -> void:
	var world := HexWorld.create({"seed": 2026, "radius": 2})

	# Find a west-owned land hex with a non-west land neighbor and set that neighbor to strong east force.
	var pair: Dictionary = _find_border_pair(world, "west")
	var west_hex: Vector2i = pair["own"]
	var enemy_hex: Vector2i = pair["neighbor"]
	t.check(bool(pair["ok"]), "Setup: found west frontline hex bordering non-west land hex")

	# Claim enemy_hex for east (HexWorld.set_hex_owner updates ONLY east's intel, keeping it unspotted to west!)
	world.set_hex_owner(enemy_hex, "east", true)
	world.regions[enemy_hex]["garrison_strength"] = 95.0
	t.check(not bool(world.get_intel_for("west", enemy_hex)["spotted"]), "Setup D12: strong east hex is initially unspotted by west")

	var west_ai := StrategicAI.new("methodical", false, 77)
	var r0: Dictionary = west_ai.plan_tick("west", world, null, null, 1.0)
	t.check(int(r0["known_threat_count"]) == 0 and (r0["known_threats"] as Array).is_empty(), "D12: unspotted strong enemy produces known_threats == 0")
	t.check(not _has_directive(r0["directives"], StrategicAI.DIR_DEFEND) and not _has_directive(r0["directives"], StrategicAI.DIR_ASSAULT_WEAK_HEX), "D12: AI never defends or assaults unspotted enemy hexes")
	t.check(_has_directive(r0["directives"], StrategicAI.DIR_PROBE_UNSPOTTED), "D12: AI emits PROBE_UNSPOTTED for unspotted border hexes")

	# Spot enemy_hex with 12.0 s WW2 comms latency: must remain invisible at t = 6.0 s
	world.spot_hex("west", enemy_hex, "recon", 12.0)
	world.tick_strategic(6.0)
	var r1: Dictionary = west_ai.plan_tick("west", world, null, null, 1.0)
	t.check(int(r1["known_threat_count"]) == 0, "D12: spotted enemy still unknown during 12.0 s comms latency (t=6 s)")

	# Advance past comms latency (total 13.0 s > 12.0 s): report arrives!
	world.tick_strategic(7.0)
	var r2: Dictionary = west_ai.plan_tick("west", world, null, null, 1.0)
	t.check(int(r2["known_threat_count"]) == 1, "D12: spotted enemy appears after 12.0 s comms latency delivers report")
	if int(r2["known_threat_count"]) == 1:
		var tr: Dictionary = r2["known_threats"][0]
		t.check((tr["coord"] as Vector2i) == enemy_hex and is_equal_approx(float(tr["force_estimate"]), 95.0), "D12: reported threat matches spotted coord and force 95.0")
	t.check(_has_directive(r2["directives"], StrategicAI.DIR_DEFEND), "StrategicAI: emits DEFEND against strong spotted neighbor")

	# Spot weak enemy force (20.0 <= 50.0 methodical threshold) -> ASSAULT_WEAK_HEX
	world.spot_hex("west", enemy_hex, "recon", 0.0, 20.0)
	var r3: Dictionary = west_ai.plan_tick("west", world, null, null, 1.0)
	t.check(_has_directive(r3["directives"], StrategicAI.DIR_ASSAULT_WEAK_HEX), "StrategicAI: emits ASSAULT_WEAK_HEX against weak spotted enemy (force 20)")

	# Encircled own hex -> REINFORCE_ENCIRCLED takes top priority
	world.regions[west_hex]["is_encircled"] = true
	var r4: Dictionary = west_ai.plan_tick("west", world, null, null, 1.0)
	var dirs4: Array = r4["directives"]
	t.check(not dirs4.is_empty() and String((dirs4[0] as Dictionary)["directive"]) == StrategicAI.DIR_REINFORCE_ENCIRCLED, "StrategicAI: REINFORCE_ENCIRCLED takes top operational priority")


func _test_d3_acting_commander_preserves_blueprints_and_supplies(t: SceneTree) -> void:
	var world := HexWorld.create({"seed": 3030, "radius": 2})
	var pair: Dictionary = _find_border_pair(world, "west")
	var enemy_hex: Vector2i = pair["neighbor"]
	world.set_hex_owner(enemy_hex, "east", true)
	world.regions[enemy_hex]["garrison_strength"] = 85.0
	world.spot_hex("west", enemy_hex, "watchtower", 0.0)
	var front_hex: Vector2i = _highest_priority_west_neighbor(world, enemy_hex, pair["own"] as Vector2i)

	# Player draws two explicit blueprints on front_hex (one right at origin (0,0,0)!)
	var bb := BaseBuilder.new()
	var p_trench_res: Dictionary = bb.place_blueprint("trench", "west", front_hex, Vector3(0.0, 0.0, 0.0), 0.0, Vector3(0.0, 0.0, 12.0))
	var p_wall_res: Dictionary = bb.place_blueprint("sandbag_wall", "west", front_hex, Vector3(8.0, 0.0, 0.0), 0.0, Vector3(8.0, 0.0, 6.0))
	var p_trench_id: String = String(p_trench_res["id"])
	var p_wall_id: String = String(p_wall_res["id"])
	t.check(bool(p_trench_res["ok"]) and bool(p_wall_res["ok"]), "Setup D3: player placed 2 blueprints on frontline hex")

	# Set up Foxhole economy for west: refinery (raw salvage), factory (bmats), backline depot (crates), frontline depot (deficit)
	var econ := LogisticsEconomy.new()
	var ref_sp := Stockpile.new("west_ref", 500)
	ref_sp.add_raw("salvage", 1000)
	econ.register_refinery("west_ref", world.west_capital, ref_sp)

	var fac_sp := Stockpile.new("west_fac", 500)
	fac_sp.add_material("bmats", 1000)
	econ.register_factory("west_fac", world.west_capital, false, fac_sp)

	var back_sp := Stockpile.new("west_back_depot", 500)
	back_sp.add_crates("ammo_rifle", 20)
	back_sp.add_material("bmats", 500)
	econ.register_depot("west_back_depot", world.west_capital, "west", back_sp, false)

	var front_sp := Stockpile.new("west_front_depot", 200)
	front_sp.set_standing_order("ammo_rifle", 5, 10)
	front_sp.set_standing_order("bmats", 100, 200)
	econ.register_depot("west_front_depot", front_hex, "west", front_sp, true)

	var acting := StrategicAI.new("methodical", true, 99)

	# D4 pause invariant: dt_sim == 0.0 makes zero mutations
	var r_paused: Dictionary = acting.plan_tick("west", world, econ, bb, 0.0)
	t.check(bool(r_paused["paused"]) and bb.structures.size() == 2 and econ.convoys.is_empty(), "D4: plan_tick(dt_sim=0) performs zero mutations while paused")

	# Run 5 ticks so Acting Commander handles economy, convoys, and full defense chain
	var total_refined: int = 0
	var total_produced: int = 0
	var total_convoys: int = 0
	var placed_defs: Array[String] = []
	for _i in range(5):
		var r: Dictionary = acting.plan_tick("west", world, econ, bb, 2.0)
		var ea: Dictionary = r["economy_actions"]
		total_refined += (ea["refined"] as Array).size()
		total_produced += (ea["produced"] as Array).size()
		total_convoys += (ea["convoys_dispatched"] as Array).size()
		for ba in (r["build_actions"] as Array):
			placed_defs.append(String((ba as Dictionary)["def_id"]))

	# Verify D3: player blueprints are 100% preserved and unaltered
	t.check(bb.structures.has(p_trench_id) and bb.structures.has(p_wall_id), "D3: Acting Commander never deletes player blueprints")
	var trench_after: Dictionary = bb.get_structure(p_trench_id)
	var wall_after: Dictionary = bb.get_structure(p_wall_id)
	t.check(
		String(trench_after["def_id"]) == "trench"
		and String(trench_after["state"]) == "blueprint"
		and (trench_after["pos"] as Vector3).is_equal_approx(Vector3(0.0, 0.0, 0.0))
		and (trench_after["end_pos"] as Vector3).is_equal_approx(Vector3(0.0, 0.0, 12.0)),
		"D3: player trench blueprint geometry and state remain untouched"
	)
	t.check(
		String(wall_after["def_id"]) == "sandbag_wall"
		and String(wall_after["state"]) == "blueprint"
		and (wall_after["pos"] as Vector3).is_equal_approx(Vector3(8.0, 0.0, 0.0)),
		"D3: player sandbag_wall blueprint remains untouched"
	)

	# Verify real LogisticsEconomy & BaseBuilder integration
	t.check(total_refined >= 1, "StrategicAI: queued real refinery orders (%d)" % total_refined)
	t.check(total_produced >= 1, "StrategicAI: queued real factory production orders (%d)" % total_produced)
	t.check(total_convoys >= 1, "StrategicAI: dispatched standing-order convoys (%d)" % total_convoys)
	t.check(placed_defs.has("watchtower") and placed_defs.has("bunker_core") and placed_defs.has("rifle_garrison") and placed_defs.has("armory"), "StrategicAI: placed Watchtower, Bunker Core, Garrison, and Armory on threatened frontline hex")
	t.check(bb.structures_in_hex(front_hex, "west").size() >= 6, "StrategicAI: fortified threatened front_hex alongside preserved player blueprints")


func _test_strategic_ai_serialization_roundtrip(t: SceneTree) -> void:
	var world := HexWorld.create({"seed": 4040, "radius": 2})
	var bb := BaseBuilder.new()
	var ai := StrategicAI.new("maneuver", true, 777)

	# Run several ticks to populate state and verify decision_log bounding
	for _i in range(4):
		ai.plan_tick("west", world, null, bb, 3.5)

	var serialized: Dictionary = ai.serialize()
	var json_text: String = JSON.stringify(serialized)
	var parsed: Variant = JSON.parse_string(json_text)
	t.check(parsed is Dictionary, "D20: StrategicAI serializes to valid JSON Dictionary")

	var restored := StrategicAI.new()
	restored.deserialize(parsed as Dictionary)
	t.check(restored.doctrine == "maneuver", "D20: doctrine preserved across JSON roundtrip")
	t.check(restored.is_acting_commander == true, "D20: is_acting_commander preserved across JSON roundtrip")
	t.check(restored.rng_seed == 777, "D20: rng_seed preserved across JSON roundtrip")
	t.check(is_equal_approx(restored.sim_time_sec, 14.0), "D20: sim_time_sec preserved exactly (4 * 3.5 == 14.0)")
	t.check(restored.tick_count == 4, "D20: tick_count preserved (4)")
	t.check(restored.decision_log.size() == ai.decision_log.size(), "D20: decision_log preserved across JSON roundtrip")
	t.check(restored.decision_log.size() <= StrategicAI.MAX_DECISION_LOG, "StrategicAI: decision_log remains bounded <= %d" % StrategicAI.MAX_DECISION_LOG)
	t.check(restored.last_directives.size() == ai.last_directives.size(), "D20: last_directives preserved across JSON roundtrip")

	# Corrupt / empty legacy payload fallback (D20 forward-compatibility)
	var legacy := StrategicAI.new()
	legacy.deserialize({"doctrine": "unknown_doctrine", "tick_count": -10, "sim_time_sec": -4.0, "decision_log": "bad"})
	t.check(legacy.doctrine == "methodical" and legacy.tick_count == 0 and is_equal_approx(legacy.sim_time_sec, 0.0), "D20: corrupt/legacy payload falls back cleanly to safe defaults")


# ==============================================================================
# Test Helpers
# ==============================================================================

static func _all_unique_union(expected: Array[String], a: Array[String], b: Array[String]) -> bool:
	if a.size() + b.size() != expected.size():
		return false
	var seen: Dictionary = {}
	for id in a:
		if seen.has(id):
			return false
		seen[id] = true
	for id in b:
		if seen.has(id):
			return false
		seen[id] = true
	for id in expected:
		if not seen.has(id):
			return false
	return true


static func _has_directive(directives: Array, wanted: String) -> bool:
	for raw_d in directives:
		if raw_d is Dictionary and String((raw_d as Dictionary).get("directive", "")) == wanted:
			return true
	return false


static func _find_border_pair(world: HexWorld, faction: String) -> Dictionary:
	for coord in world.ordered_coords:
		var reg: Dictionary = world.get_region(coord)
		if bool(reg["is_water"]) or String(reg["owner"]) != faction:
			continue
		for n in HexMath.neighbors(coord):
			if not world.has_hex(n):
				continue
			var nreg: Dictionary = world.get_region(n)
			if not bool(nreg["is_water"]) and String(nreg["owner"]) != faction:
				return {"ok": true, "own": coord, "neighbor": n}
	return {"ok": false, "own": Vector2i.ZERO, "neighbor": Vector2i.ZERO}


static func _highest_priority_west_neighbor(world: HexWorld, enemy_hex: Vector2i, fallback: Vector2i) -> Vector2i:
	var best: Vector2i = fallback
	var best_score: float = -INF
	for n in HexMath.neighbors(enemy_hex):
		if not world.has_hex(n):
			continue
		var reg: Dictionary = world.get_region(n)
		if bool(reg["is_water"]) or String(reg["owner"]) != "west":
			continue
		var sc: float = (30.0 if bool(reg["is_capital"]) else (15.0 if bool(reg["is_victory_town"]) else 0.0))
		if sc > best_score or (is_equal_approx(sc, best_score) and (n.x < best.x or (n.x == best.x and n.y < best.y))):
			best_score = sc
			best = n
	return best
