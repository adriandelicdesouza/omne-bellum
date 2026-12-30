class_name SuiteLoadoutDeploy
extends RefCounted
## Authoritative invariant suite for SoldierLoadout & DeploymentManager (A5, D3, D4, D10, D11, D20, docs/11).
## Every expected value is derived independently by hand calculation from ItemCatalog constants.


func run(t: SceneTree) -> void:
	_test_weight_encumbrance_and_uniform_bonuses(t)
	_test_armory_equip_auto_unbox_and_conservation(t)
	_test_fire_reload_and_combat_ops(t)
	_test_custom_squad_deploy_reinforce_disband_and_shirts(t)
	_test_leader_casualty_promotion(t)
	_test_controller_handoff_and_grace_countdown(t)
	_test_corrupt_deserialize_and_json_roundtrip(t)


func _test_weight_encumbrance_and_uniform_bonuses(t: SceneTree) -> void:
	# 1. Fresh default loadout carries only uniform_infantry (2.0 kg).
	var empty_lo := SoldierLoadout.new()
	t.check(empty_lo.uniform_id == "uniform_infantry", "Loadout: default uniform_id is uniform_infantry")
	t.check(is_equal_approx(empty_lo.total_weight_kg(), 2.0), "Loadout: default weight is 2.0 kg")
	t.check(absf(empty_lo.encumbrance_ratio() - (2.0 / 35.0)) < 1e-5, "Loadout: default encumbrance is 2.0 / 35.0")
	t.check(is_equal_approx(empty_lo.move_speed_multiplier(), 1.0), "Loadout: 2.0 kg moves at full 1.0x speed")

	var sp := _make_stocked_armory(5)

	# 2. Rifleman kit:
	# uniform_infantry(2.0) + bolt_rifle(4.1) + ammo_rifle x4(1.4) + frag_grenade x2(1.2)
	# + smoke_grenade x1(0.5) + bandage x2(0.3) = exact 9.5 kg == ItemCatalog.kit_weight("rifleman").
	var rifleman := SoldierLoadout.new()
	var r_res: Dictionary = rifleman.equip_from_stockpile(sp, "rifleman")
	t.check(bool(r_res["ok"]) and (r_res["missing"] as Dictionary).is_empty(), "Loadout: rifleman equips cleanly")
	t.check(absf(rifleman.total_weight_kg() - 9.5) < 0.001, "Weight: rifleman weighs exact 9.5 kg (got %.3f)" % rifleman.total_weight_kg())
	t.check(absf(rifleman.total_weight_kg() - ItemCatalog.kit_weight("rifleman")) < 0.001, "Weight: rifleman matches ItemCatalog.kit_weight")
	t.check(absf(rifleman.encumbrance_ratio() - (9.5 / 35.0)) < 1e-5, "Encumbrance: rifleman ratio is 9.5 / 35.0")
	t.check(is_equal_approx(rifleman.move_speed_multiplier(), 1.0), "Speed: 9.5 kg (<= 18 kg) gives 1.0x move speed")

	# 3. Combat Medic uniform bonus (0.65x on medical items):
	# Non-medical: uniform_medic(2.1) + carbine(2.8) + ammo_rifle x3(1.05) + smoke_grenade x2(1.0) = 6.95 kg
	# Medical raw: first_aid_kit(1.4) + trauma_kit(2.6) + bandage x6(0.9) + blood_plasma x4(2.0) = 6.90 kg
	# Medical @ 0.65x: 6.90 * 0.65 = 4.485 kg -> Total = 6.95 + 4.485 = 11.435 kg (vs 13.85 kg raw).
	var medic := SoldierLoadout.new()
	medic.equip_from_stockpile(sp, "combat_medic")
	t.check(medic.uniform_id == "uniform_medic", "Loadout: combat_medic equips uniform_medic")
	t.check(absf(medic.total_weight_kg() - 11.435) < 0.001, "Weight: uniform_medic reduces medical gear to exact 11.435 kg (got %.3f)" % medic.total_weight_kg())
	t.check(medic.total_weight_kg() < ItemCatalog.kit_weight("combat_medic") - 2.4, "Weight: medic bonus saves 2.415 kg over raw catalog weight")

	# 4. Combat Engineer uniform bonus (0.70x on tools & refined materials):
	# Non-tool: uniform_engineer(2.4) + carbine(2.8) + ammo_rifle x3(1.05) + mine_at(7.5) + bandage x2(0.3) = 14.05 kg
	# Tools raw: hammer(1.2) + shovel(1.8) + wrench(1.6) = 4.60 kg -> @ 0.70x = 3.22 kg
	# Subtotal = 17.27 kg (<= 18.0 kg -> 1.0x speed).
	var eng := SoldierLoadout.new()
	eng.equip_from_stockpile(sp, "combat_engineer")
	t.check(eng.uniform_id == "uniform_engineer", "Loadout: combat_engineer equips uniform_engineer")
	t.check(eng.has_tool("hammer") and eng.has_tool("shovel") and eng.has_tool("wrench"), "Tools: combat_engineer has all 3 tools across slot + backpack")
	t.check(not eng.has_tool("sledgehammer"), "Tools: combat_engineer does not falsely report sledgehammer")
	t.check(absf(eng.total_weight_kg() - 17.27) < 0.001, "Weight: uniform_engineer reduces tools to exact 17.27 kg (got %.3f)" % eng.total_weight_kg())
	t.check(is_equal_approx(eng.move_speed_multiplier(), 1.0), "Speed: 17.27 kg (<= 18 kg) keeps 1.0x speed")

	# Add 10 bmats (1.5 kg each = 15.0 kg raw -> @ 0.70x = 10.5 kg) -> 17.27 + 10.5 = 27.77 kg.
	sp.add_material("bmats", 20)
	var pulled_bmats: int = eng.pull_item(sp, "bmats", 10)
	t.check(pulled_bmats == 10 and eng.count_item("bmats") == 10, "Pull: engineer pulls 10 bmats into backpack")
	t.check(absf(eng.total_weight_kg() - 27.77) < 0.001, "Weight: engineer + 10 bmats weighs exact 27.77 kg (got %.3f)" % eng.total_weight_kg())
	var expected_eng_speed: float = 1.0 - 0.45 * ((27.77 - 18.0) / 22.0)
	t.check(absf(eng.move_speed_multiplier() - expected_eng_speed) < 0.0005, "Speed: 27.77 kg ramps smoothly to %.4f" % expected_eng_speed)

	# 5. Exact movement-speed ramp boundaries (18 kg -> 1.0, 29 kg midpoint -> 0.775, 40 kg -> 0.55, 47 kg -> 0.55).
	var edge18 := SoldierLoadout.new()
	edge18.backpack["concrete"] = 2 # 2.0 + 2 * 8.0 = 18.0 kg
	t.check(is_equal_approx(edge18.total_weight_kg(), 18.0) and is_equal_approx(edge18.move_speed_multiplier(), 1.0), "Speed: exact 18.0 kg boundary stays at 1.0x")

	var mid29 := SoldierLoadout.new()
	mid29.backpack["bmats"] = 18 # 2.0 + 18 * 1.5 = 29.0 kg (exact midpoint of [18, 40])
	t.check(is_equal_approx(mid29.total_weight_kg(), 29.0), "Weight: midpoint test weighs exact 29.0 kg")
	t.check(absf(mid29.encumbrance_ratio() - (29.0 / 35.0)) < 1e-5, "Encumbrance: 29.0 kg ratio is 29/35")
	t.check(absf(mid29.move_speed_multiplier() - 0.775) < 1e-5, "Speed: exact 29.0 kg midpoint yields exact 0.775x")

	var edge40 := SoldierLoadout.new()
	edge40.primary_id = "hmg" # 16.5 kg
	edge40.backpack["shell_arty_105"] = 1 # 15.0 kg
	edge40.backpack["radio_backpack"] = 1 # 6.5 kg -> 2.0 + 16.5 + 15.0 + 6.5 = 40.0 kg
	t.check(is_equal_approx(edge40.total_weight_kg(), 40.0) and is_equal_approx(edge40.move_speed_multiplier(), 0.55), "Speed: exact 40.0 kg boundary hits 0.55x floor")

	var over47 := SoldierLoadout.new()
	over47.backpack["shell_arty_105"] = 3 # 2.0 + 45.0 = 47.0 kg
	t.check(is_equal_approx(over47.total_weight_kg(), 47.0) and is_equal_approx(over47.move_speed_multiplier(), 0.55), "Speed: 47.0 kg clamps cleanly at 0.55x floor")


func _test_armory_equip_auto_unbox_and_conservation(t: SceneTree) -> void:
	var armory := Stockpile.new("armory_conserve", 200)
	var rifle_items: Dictionary = ItemCatalog.get_kit("rifleman")["items"]
	for k in rifle_items.keys():
		armory.add_crates(String(k), 1)
	armory.add_crates("gas_mask", 1) # crate_size = 20

	var lo := SoldierLoadout.new()
	# Returning a brand-new loadout that drew nothing must NOT inject a phantom default uniform.
	t.check(lo.return_all_to(armory) == 0, "Conservation: fresh loadout returns 0 items")
	t.check(armory.get_unboxed("uniform_infantry") == 0, "Conservation: fresh return creates no phantom uniform")

	var res: Dictionary = lo.equip_from_stockpile(armory, "rifleman")
	t.check(bool(res["ok"]) and bool(res["complete"]), "Armory: rifleman equips from sealed crates")
	t.check(lo.primary_id == "bolt_rifle" and lo.primary_mag_rounds == 5, "Armory: bolt_rifle chambered with 5 rounds")
	t.check(lo.count_item("ammo_rifle") == 3, "Armory: 3 spare ammo_rifle mags in backpack after loading 1st mag")
	t.check(armory.get_crates("bolt_rifle") == 0 and armory.get_unboxed("bolt_rifle") == 19, "Armory: auto-unboxed 1 bolt_rifle crate (20 -> 19)")
	t.check(armory.get_crates("ammo_rifle") == 0 and armory.get_unboxed("ammo_rifle") == 36, "Armory: auto-unboxed 1 ammo_rifle crate (40 -> 36)")
	t.check(armory.get_crates("uniform_infantry") == 0 and armory.get_unboxed("uniform_infantry") == 14, "Armory: auto-unboxed 1 uniform_infantry crate (15 -> 14)")

	# pull_item auto-unboxes 1 sealed crate when unboxed stock is 0.
	var got_mask: int = lo.pull_item(armory, "gas_mask", 1)
	t.check(got_mask == 1 and lo.has_gas_mask and lo.count_item("gas_mask") == 1, "Armory: pull_item auto-unboxes gas_mask crate and equips head slot")
	t.check(armory.get_crates("gas_mask") == 0 and armory.get_unboxed("gas_mask") == 19, "Armory: gas_mask stock drops 20 -> 19")

	# Returning unfired loadout restores exact 100% conservation across all 7 item types (11 kit + 1 mask = 12).
	var returned_1: int = lo.return_all_to(armory)
	t.check(returned_1 == 12, "Conservation: unfired return deposits exact 12 items (got %d)" % returned_1)
	t.check(armory.get_unboxed("uniform_infantry") == 15, "Conservation: uniform_infantry conserved at exact 15")
	t.check(armory.get_unboxed("bolt_rifle") == 20, "Conservation: bolt_rifle conserved at exact 20")
	t.check(armory.get_unboxed("ammo_rifle") == 40, "Conservation: ammo_rifle conserved at exact 40 (3 spare + 1 full loaded)")
	t.check(armory.get_unboxed("frag_grenade") == 20, "Conservation: frag_grenade conserved at exact 20")
	t.check(armory.get_unboxed("smoke_grenade") == 20, "Conservation: smoke_grenade conserved at exact 20")
	t.check(armory.get_unboxed("bandage") == 50, "Conservation: bandage conserved at exact 50")
	t.check(armory.get_unboxed("gas_mask") == 20, "Conservation: gas_mask conserved at exact 20")

	# Repeated return_all_to must return 0 (zero duplication).
	var returned_2: int = lo.return_all_to(armory)
	t.check(returned_2 == 0 and armory.get_unboxed("bolt_rifle") == 20 and armory.get_unboxed("uniform_infantry") == 15, "Conservation: second return_all_to produces zero duplication")


func _test_fire_reload_and_combat_ops(t: SceneTree) -> void:
	var sp := _make_stocked_armory(5)
	var lo := SoldierLoadout.new()
	lo.equip_from_stockpile(sp, "rifleman")

	# Primary fire & reload (bolt_rifle: mag_size 5, starts loaded 5/5 + 3 spare mags).
	t.check(String(lo.get_active_weapon_def().get("id", "")) == "bolt_rifle", "Combat: active weapon def is bolt_rifle")
	t.check(lo.can_fire(), "Combat: loaded bolt_rifle can fire")
	t.check(lo.reload_active() == 0 and lo.count_item("ammo_rifle") == 3, "Combat: reload_active on full mag wastes 0 spare mags")

	for _i in range(5):
		t.check(lo.consume_round(), "Combat: firing round succeeds while mag has ammo")
	t.check(lo.primary_mag_rounds == 0 and not lo.can_fire(), "Combat: empty mag blocks firing")
	t.check(not lo.consume_round(), "Combat: consume_round returns false on empty mag")

	var loaded: int = lo.reload_active()
	t.check(loaded == 5 and lo.primary_mag_rounds == 5 and lo.count_item("ammo_rifle") == 2, "Combat: reload_active consumes 1 ammo_rifle mag and loads 5 rounds")

	# Partial magazine weight check: 1 mag spent earlier (-0.35 kg) + 1 round fired (-0.07 kg) -> 9.50 - 0.42 = 9.08 kg.
	t.check(lo.consume_round() and lo.primary_mag_rounds == 4, "Combat: 1 round fired leaves 4/5 rounds")
	t.check(absf(lo.total_weight_kg() - 9.08) < 0.001, "Weight: firing 1 mag + 1 round lowers weight to 9.08 kg (got %.3f)" % lo.total_weight_kg())

	# Returning a partially fired mag must NOT mint a full magazine in the stockpile.
	var return_sp := Stockpile.new("return_check", 100)
	lo.return_all_to(return_sp)
	t.check(return_sp.get_unboxed("ammo_rifle") == 2, "Conservation: partially fired chambered mag is not refunded as a full mag (only 2 spare returned)")

	# Exhausting all magazines on auto_rifleman secondary pistol (mag_size 8, starts 8/8 + 1 spare ammo_smg).
	var ar := SoldierLoadout.new()
	ar.equip_from_stockpile(sp, "auto_rifleman")
	t.check(ar.set_active_slot("secondary"), "Combat: switch active_slot to secondary")
	t.check(String(ar.get_active_weapon_def().get("id", "")) == "pistol" and ar.secondary_mag_rounds == 8, "Combat: secondary pistol loaded with 8 rounds")
	for _j in range(8):
		t.check(ar.consume_round(), "Combat: pistol fires round")
	t.check(ar.secondary_mag_rounds == 0 and ar.reload_active() == 8 and ar.count_item("ammo_smg") == 0, "Combat: pistol reloads final spare ammo_smg mag")
	for _k in range(8):
		ar.consume_round()
	t.check(ar.reload_active() == 0 and not ar.can_fire(), "Combat: reload_active returns 0 when backpack has no spare mags")

	# Grenade & medical slot + backpack consumption checks.
	var gr := SoldierLoadout.new()
	gr.equip_from_stockpile(sp, "rifleman")
	t.check(gr.set_active_slot("grenade") and String(gr.get_active_weapon_def().get("id", "")) == "frag_grenade", "Combat: grenade slot selects frag_grenade")
	t.check(gr.can_fire() and gr.consume_round() and gr.count_item("frag_grenade") == 1, "Combat: throwing frag consumes 1 from backpack (2 -> 1)")
	t.check(gr.set_active_slot("medical") and String(gr.get_active_weapon_def().get("id", "")) == "bandage" and not gr.can_fire(), "Combat: medical slot exposes bandage and is non-firing")
	t.check(gr.consume_backpack_item("bandage", 2) and gr.count_item("bandage") == 0, "Combat: consume_backpack_item consumes exact 2 bandages")
	t.check(not gr.consume_backpack_item("bandage", 1), "Combat: consume_backpack_item rejects insufficient count")


func _test_custom_squad_deploy_reinforce_disband_and_shirts(t: SceneTree) -> void:
	var dm := DeploymentManager.new()
	t.check(DeploymentManager.ROLES.size() == 9, "Deploy: exposes all 9 tactical roles")

	var deployed_sigs: Array[String] = []
	var updated_sigs: Array[String] = []
	var disbanded_sigs: Array[String] = []
	dm.squad_deployed.connect(func(sq_id: String) -> void: deployed_sigs.append(sq_id))
	dm.squad_updated.connect(func(sq_id: String) -> void: updated_sigs.append(sq_id))
	dm.squad_disbanded.connect(func(sq_id: String) -> void: disbanded_sigs.append(sq_id))

	# 1. Zero-shirt rejection & empty member_kits rejection.
	var empty_sp := Stockpile.new("empty_fob", 50)
	var one_rifle: Array[String] = ["rifleman"]
	var fail_zero: Dictionary = dm.deploy_squad("friendly", Vector2i.ZERO, Vector3.ZERO, empty_sp, "Empty Test", "infantry", one_rifle)
	t.check(not bool(fail_zero["ok"]) and int(fail_zero["deployed"]) == 0, "Deploy: zero-shirt stockpile rejects deployment")
	t.check(int((fail_zero["missing_gear"] as Dictionary).get("soldier_supplies", 0)) == 1, "Deploy: reports exact 1 missing soldier_supplies")
	t.check(dm.squads.is_empty() and dm.soldiers.is_empty(), "Deploy: failed deploy leaves zero state")

	var empty_kits: Array[String] = []
	var fail_empty_kits: Dictionary = dm.deploy_squad("friendly", Vector2i.ZERO, Vector3.ZERO, empty_sp, "No Kits", "infantry", empty_kits)
	t.check(not bool(fail_empty_kits["ok"]), "Deploy: empty member_kits array is rejected")

	# 2. Seed stockpile with exact 2 crates of soldier_supplies (2 * 10 = 20 shirts) + ample weapon crates.
	var armory := _make_stocked_armory(4)
	armory.add_crates("soldier_supplies", 2) # 20 shirts total, 0 unboxed

	# Deploy 1-man recon squad -> auto-unboxes 1 crate (10), deducts 1 -> 1 crate + 9 unboxed (19 left).
	var kits_1: Array[String] = ["scout_sniper"]
	var d1: Dictionary = dm.deploy_squad("friendly", Vector2i(0, 0), Vector3(10.0, 0.0, 20.0), armory, "Ghost-1", "recon", kits_1)
	var sq1: String = String(d1["squad_id"])
	t.check(bool(d1["ok"]) and int(d1["deployed"]) == 1 and (d1["missing_gear"] as Dictionary).is_empty(), "Deploy: 1-man recon squad deploys cleanly")
	t.check(armory.get_crates("soldier_supplies") == 1 and armory.get_unboxed("soldier_supplies") == 9, "Shirts: 1-man deploy auto-unboxes 1 crate and leaves 1 crate + 9 unboxed")
	t.check(dm.living_count("friendly") == 1 and dm.soldiers_in_squad(sq1).size() == 1, "Deploy: 1 living soldier in Ghost-1")

	var s1_rec: Dictionary = dm.soldiers_in_squad(sq1)[0]
	t.check(String(dm.squads[sq1]["leader_id"]) == String(s1_rec["id"]), "Deploy: first soldier set as squad leader_id")
	t.check(is_equal_approx(float(s1_rec["hp"]), 100.0) and is_equal_approx(float(s1_rec["stamina"]), 100.0) and is_equal_approx(float(s1_rec["morale"]), 1.0), "Soldier: initialized with full hp/stamina/morale")
	t.check(bool(s1_rec["alive"]) and not bool(s1_rec["downed"]) and String(s1_rec["controller"]) == "AI" and is_equal_approx(float(s1_rec["grace_hold_sec"]), 0.0) and int(s1_rec["seat_idx"]) == -1, "Soldier: initialized with default AI/alive/seat_idx fields")
	t.check(s1_rec["loadout"] is SoldierLoadout and String((s1_rec["loadout"] as SoldierLoadout).primary_id) == "sniper_rifle", "Soldier: equipped with real SoldierLoadout from armory")

	# Deploy 4-man fireteam -> uses 4 from unboxed (9 -> 5 unboxed, 1 sealed crate still intact = 15 left).
	var kits_4: Array[String] = ["rifleman", "auto_rifleman", "grenadier", "combat_medic"]
	var d4: Dictionary = dm.deploy_squad("friendly", Vector2i(0, 0), Vector3(30.0, 0.0, 20.0), armory, "Alpha Fireteam", "infantry", kits_4, "veh_apc_1")
	var sq4: String = String(d4["squad_id"])
	t.check(bool(d4["ok"]) and int(d4["deployed"]) == 4 and (d4["missing_gear"] as Dictionary).is_empty(), "Deploy: 4-man fireteam deploys cleanly")
	t.check(armory.get_crates("soldier_supplies") == 1 and armory.get_unboxed("soldier_supplies") == 5, "Shirts: 4-man deploy uses unboxed stock (9 -> 5)")
	t.check(dm.living_count("friendly") == 5, "Deploy: total friendly living count is 1 + 4 = 5")

	# Deploy 9-man rifle squad -> 5 < 9 triggers auto-unbox of 2nd crate (5 + 10 = 15), deducts 9 -> 0 crates + 6 unboxed.
	var kits_9: Array[String] = [
		"rifleman", "rifleman", "rifleman", "rifleman", "auto_rifleman",
		"grenadier", "at_specialist", "combat_medic", "combat_engineer",
	]
	var d9: Dictionary = dm.deploy_squad("friendly", Vector2i(1, 0), Vector3(100.0, 0.0, -50.0), armory, "Bravo Section", "infantry", kits_9)
	var sq9: String = String(d9["squad_id"])
	t.check(bool(d9["ok"]) and int(d9["deployed"]) == 9 and (d9["missing_gear"] as Dictionary).is_empty(), "Deploy: 9-man custom squad deploys cleanly")
	t.check(armory.get_crates("soldier_supplies") == 0 and armory.get_unboxed("soldier_supplies") == 6, "Shirts: 9-man deploy auto-unboxes 2nd crate and leaves exact 6 unboxed")
	t.check(dm.living_count("friendly") == 14 and dm.squads_for_faction("friendly").size() == 3, "Deploy: 1 + 4 + 9 = 14 living soldiers across 3 squads")
	t.check(deployed_sigs == [sq1, sq4, sq9], "Signals: squad_deployed emitted for all 3 squads")

	# Attempt 7-man squad with only 6 shirts left -> rejected atomically without touching stock.
	var kits_7: Array[String] = ["rifleman", "rifleman", "rifleman", "rifleman", "rifleman", "rifleman", "rifleman"]
	var fail_short: Dictionary = dm.deploy_squad("friendly", Vector2i.ZERO, Vector3.ZERO, armory, "Too Big", "infantry", kits_7)
	t.check(not bool(fail_short["ok"]) and int((fail_short["missing_gear"] as Dictionary).get("soldier_supplies", 0)) == 1, "Deploy: 7-man deploy rejected when only 6 shirts remain (short by 1)")
	t.check(armory.get_unboxed("soldier_supplies") == 6 and dm.living_count("friendly") == 14, "Deploy: failed deploy leaves shirts (6) and living_count (14) intact")

	# Disband 4-man fireteam -> returns 4 loadouts + exact 4 shirts (6 -> 10).
	var rifle_before_disband: int = armory.get_unboxed("bolt_rifle")
	var dis_res: Dictionary = dm.disband_squad(sq4, armory)
	t.check(bool(dis_res["ok"]) and int(dis_res["survivors"]) == 4 and int(dis_res["shirts_returned"]) == 4, "Disband: 4 survivors return exact 4 shirts")
	t.check(int(dis_res["items_returned"]) > 0 and armory.get_unboxed("bolt_rifle") == rifle_before_disband + 1, "Disband: returns surviving loadouts to stockpile")
	t.check(armory.get_unboxed("soldier_supplies") == 10 and dm.living_count("friendly") == 10, "Disband: shirts 6 -> 10 and living_count 14 -> 10")
	t.check(disbanded_sigs == [sq4] and dm.squads_for_faction("friendly").size() == 2, "Signals: squad_disbanded emitted and squad removed")

	# Reinforce 1-man recon squad with 2 riflemen -> shirts 10 -> 8, Ghost-1 grows 1 -> 3.
	var reinf_kits: Array[String] = ["rifleman", "rifleman"]
	var reinf: Dictionary = dm.reinforce_squad(sq1, armory, reinf_kits)
	t.check(bool(reinf["ok"]) and int(reinf["deployed"]) == 2, "Reinforce: adds 2 soldiers to Ghost-1")
	t.check(armory.get_unboxed("soldier_supplies") == 8 and dm.soldiers_in_squad(sq1).size() == 3 and dm.living_count("friendly") == 12, "Reinforce: shirts 10 -> 8 and squad size 1 -> 3")

	# Transfer soldier from Ghost-1 into Bravo Section.
	var xfer_id: String = String((reinf["added_ids"] as Array)[0])
	t.check(dm.transfer_soldier(xfer_id, sq9), "Transfer: moves soldier between friendly squads")
	t.check(dm.soldiers_in_squad(sq1).size() == 2 and dm.soldiers_in_squad(sq9).size() == 10, "Transfer: source shrinks 3 -> 2, target grows 9 -> 10")
	t.check(String(dm.find_soldier(xfer_id)["squad_id"]) == sq9, "Transfer: updates soldier squad_id")

	# Set tactical squad order.
	var order_pos := Vector3(240.0, 3.5, -180.0)
	var order_hex := Vector2i(2, -1)
	t.check(dm.set_squad_order(sq9, "ASSAULT", order_pos, order_hex), "Orders: set_squad_order succeeds")
	t.check(String(dm.squads[sq9]["order_type"]) == "ASSAULT" and (dm.squads[sq9]["order_target_pos"] as Vector3).is_equal_approx(order_pos) and Vector2i(dm.squads[sq9]["order_target_hex"]) == order_hex, "Orders: stores order_type, target_pos, and target_hex")
	t.check(updated_sigs.size() >= 3, "Signals: squad_updated emitted across reinforce/transfer/order")


func _test_leader_casualty_promotion(t: SceneTree) -> void:
	var dm := DeploymentManager.new()
	var armory := _make_stocked_armory(2)
	armory.add_unboxed("soldier_supplies", 5)

	var killed_sigs: Array[String] = []
	dm.soldier_killed.connect(func(sid: String) -> void: killed_sigs.append(sid))

	var kits_3: Array[String] = ["rifleman", "combat_medic", "auto_rifleman"]
	var d: Dictionary = dm.deploy_squad("friendly", Vector2i.ZERO, Vector3.ZERO, armory, "Line-1", "infantry", kits_3)
	var sq_id: String = String(d["squad_id"])
	var members: Array[Dictionary] = dm.soldiers_in_squad(sq_id)
	var s1: String = String(members[0]["id"])
	var s2: String = String(members[1]["id"])
	var s3: String = String(members[2]["id"])

	t.check(String(dm.squads[sq_id]["leader_id"]) == s1, "Promotion: s1 starts as squad leader")

	# Kill s1 -> s2 promoted.
	dm.record_casualty(s1, "artillery_105mm", 120.5)
	t.check(not bool(dm.find_soldier(s1)["alive"]) and is_equal_approx(float(dm.find_soldier(s1)["hp"]), 0.0), "Casualty: s1 marked dead at 0 hp")
	t.check(String(dm.squads[sq_id]["leader_id"]) == s2, "Promotion: s2 promoted to leader_id when s1 falls")
	t.check(dm.casualties.size() == 1 and String(dm.casualties[0]["soldier_id"]) == s1 and String(dm.casualties[0]["cause"]) == "artillery_105mm", "Casualty: appended to casualties ledger")
	t.check(killed_sigs == [s1] and dm.living_count("friendly") == 2, "Casualty: signal emitted and living_count drops 3 -> 2")

	# Idempotent casualty call on already-dead soldier does nothing.
	dm.record_casualty(s1, "duplicate", 125.0)
	t.check(dm.casualties.size() == 1 and killed_sigs.size() == 1, "Casualty: duplicate record_casualty is idempotent")

	# Kill s2 -> s3 promoted.
	dm.record_casualty(s2, "mg_fire", 140.0)
	t.check(String(dm.squads[sq_id]["leader_id"]) == s3 and dm.living_count("friendly") == 1, "Promotion: s3 promoted when s2 falls")

	# Disband with 1 survivor (s3) and 2 KIA (s1, s2): ONLY 1 shirt refunded (2 -> 3), KIA gear not refunded.
	t.check(armory.get_unboxed("soldier_supplies") == 2, "Setup: 2 shirts left before disband")
	var dis: Dictionary = dm.disband_squad(sq_id, armory)
	t.check(int(dis["survivors"]) == 1 and int(dis["shirts_returned"]) == 1, "Disband: only 1 surviving soldier refunds 1 shirt (KIA not refunded)")
	t.check(armory.get_unboxed("soldier_supplies") == 3 and dm.living_count("friendly") == 0, "Disband: shirts 2 -> 3 and living_count -> 0")
	t.check(dm.casualties.size() == 2, "Disband: historical casualty ledger preserved (2 entries)")


func _test_controller_handoff_and_grace_countdown(t: SceneTree) -> void:
	var dm := DeploymentManager.new()
	var armory := _make_stocked_armory(2)
	armory.add_unboxed("soldier_supplies", 4)

	var kits_2: Array[String] = ["rifleman", "combat_engineer"]
	var d: Dictionary = dm.deploy_squad("friendly", Vector2i.ZERO, Vector3.ZERO, armory, "Scout-2", "recon", kits_2)
	var members: Array[Dictionary] = dm.soldiers_in_squad(String(d["squad_id"]))
	var s1: String = String(members[0]["id"])
	var s2: String = String(members[1]["id"])

	t.check(String(dm.find_soldier(s1)["controller"]) == "AI" and is_equal_approx(float(dm.find_soldier(s1)["grace_hold_sec"]), 0.0), "D3: freshly deployed soldier starts AI with 0.0 s grace")
	t.check(dm.set_controller(s1, "PLAYER"), "D3: possess s1 succeeds")
	t.check(String(dm.find_soldier(s1)["controller"]) == "PLAYER" and is_equal_approx(float(dm.find_soldier(s1)["grace_hold_sec"]), 0.0), "D3: possessed s1 is PLAYER with 0.0 s grace")

	# Direct handoff s1 -> s2 grants s1 exact 5.0 s grace window.
	t.check(dm.set_controller(s2, "PLAYER"), "D3: direct swap to s2 succeeds")
	t.check(String(dm.find_soldier(s1)["controller"]) == "AI" and is_equal_approx(float(dm.find_soldier(s1)["grace_hold_sec"]), 5.0), "D3: previous PLAYER s1 switches to AI with exact 5.0 s grace")
	t.check(String(dm.find_soldier(s2)["controller"]) == "PLAYER" and is_equal_approx(float(dm.find_soldier(s2)["grace_hold_sec"]), 0.0), "D3: new PLAYER s2 holds 0.0 s grace")

	# Explicit return of s2 to AI sets exact 5.0 s grace window.
	t.check(dm.set_controller(s2, "AI"), "D3: handoff s2 to AI succeeds")
	t.check(String(dm.find_soldier(s2)["controller"]) == "AI" and is_equal_approx(float(dm.find_soldier(s2)["grace_hold_sec"]), 5.0), "D3: s2 handoff initializes exact 5.0 s grace")

	# Reject paused (0.0), negative, NAN, and INF ticks (D4).
	dm.tick(0.0)
	dm.tick(-2.5)
	dm.tick(NAN)
	dm.tick(INF)
	t.check(is_equal_approx(float(dm.find_soldier(s2)["grace_hold_sec"]), 5.0), "D4: tick rejects 0.0, negative, NAN, and INF")

	# Exact linear countdown: 5.0 -> 3.0 -> 0.5 -> 0.0 (clamped).
	dm.tick(2.0)
	t.check(is_equal_approx(float(dm.find_soldier(s2)["grace_hold_sec"]), 3.0), "D3: 2.0 s tick reduces grace 5.0 -> 3.0 s")
	dm.tick(2.5)
	t.check(is_equal_approx(float(dm.find_soldier(s2)["grace_hold_sec"]), 0.5), "D3: +2.5 s tick reduces grace 3.0 -> 0.5 s")
	dm.tick(1.0)
	t.check(is_equal_approx(float(dm.find_soldier(s2)["grace_hold_sec"]), 0.0), "D3: grace clamps cleanly at 0.0 s (never negative)")

	# Invalid controller and dead soldier possession rejected.
	t.check(not dm.set_controller(s1, "INVALID_CTRL"), "D3: invalid controller string rejected")
	dm.record_casualty(s1, "rifle_fire", 10.0)
	t.check(not dm.set_controller(s1, "PLAYER"), "D3: cannot possess KIA soldier")


func _test_corrupt_deserialize_and_json_roundtrip(t: SceneTree) -> void:
	# 1. Corrupt / empty / null SoldierLoadout deserialization under Godot 4.8 strict typing.
	var lo_empty := SoldierLoadout.new()
	lo_empty.deserialize({})
	t.check(lo_empty.uniform_id == "uniform_infantry" and lo_empty.primary_id.is_empty() and lo_empty.active_slot == "primary" and lo_empty.backpack.is_empty(), "D20: SoldierLoadout.deserialize({}) restores clean defaults")

	var lo_corrupt := SoldierLoadout.new()
	lo_corrupt.deserialize({
		"primary_id": null,
		"primary_mag_rounds": "not_a_number",
		"secondary_id": 42,
		"secondary_mag_rounds": null,
		"tool_id": [],
		"uniform_id": null,
		"uniform_owned": "nope",
		"has_gas_mask": 123,
		"backpack": "not_a_dict",
		"active_slot": "bogus_slot",
	})
	t.check(lo_corrupt.uniform_id == "uniform_infantry" and lo_corrupt.primary_id.is_empty() and lo_corrupt.active_slot == "primary" and not lo_corrupt.has_gas_mask and lo_corrupt.backpack.is_empty(), "D20: SoldierLoadout.deserialize survives null & wrong-type corruption")

	var lo_mixed_bp := SoldierLoadout.new()
	lo_mixed_bp.deserialize({
		"primary_id": "bolt_rifle",
		"primary_mag_rounds": 999, # clamped to bolt_rifle mag_size (5)
		"backpack": {
			"bandage": 3.0,
			"frag_grenade": -4,
			"ammo_rifle": null,
			"smoke_grenade": "bad",
		},
	})
	t.check(lo_mixed_bp.primary_mag_rounds == 5 and lo_mixed_bp.count_item("bandage") == 3 and lo_mixed_bp.backpack.size() == 1, "D20: SoldierLoadout clamps mag_rounds and filters corrupt backpack entries")

	# 2. Corrupt / empty / null DeploymentManager deserialization + ID counter advancement.
	var dm_empty := DeploymentManager.new()
	dm_empty.deserialize({})
	t.check(dm_empty.soldiers.is_empty() and dm_empty.squads.is_empty() and dm_empty.casualties.is_empty(), "D20: DeploymentManager.deserialize({}) clears to clean empty state")

	var dm_corrupt := DeploymentManager.new()
	dm_corrupt.deserialize({
		"next_squad_seq": null,
		"next_soldier_seq": "bad",
		"soldiers": {
			"sol_null": null,
			"sol_num": 77,
			"sol_42": {
				"id": "sol_42",
				"name": "Victor Stone",
				"faction": "friendly",
				"squad_id": "sq_15",
				"role": "invalid_role",
				"kit_id": "rifleman",
				"pos": "bad_pos",
				"hp": null,
				"alive": "bad_bool",
				"controller": null,
				"grace_hold_sec": "bad",
				"loadout": null,
			},
		},
		"squads": {
			"sq_bad": "oops",
			"sq_15": {
				"id": "sq_15",
				"name": "Survivor Squad",
				"faction": "friendly",
				"role": null,
				"hex_coord": "bad",
				"spawn_pos": null,
				"member_ids": ["sol_42", null, 99, "missing_sol"],
				"leader_id": null,
				"order_type": null,
			},
		},
		"casualties": [
			null,
			123,
			{"soldier_id": null},
			{"soldier_id": "sol_50", "cause": "shell", "sim_time_sec": null, "pos": "bad"},
		],
	})
	t.check(dm_corrupt.soldiers.size() == 1 and dm_corrupt.squads.size() == 1 and dm_corrupt.casualties.size() == 1, "D20: DeploymentManager skips corrupt/null records and keeps valid sanitized entries")
	t.check(String(dm_corrupt.squads["sq_15"]["leader_id"]) == "sol_42", "D20: sanitizes null leader_id to first living member")
	t.check(is_equal_approx(float(dm_corrupt.soldiers["sol_42"]["hp"]), 100.0) and String(dm_corrupt.soldiers["sol_42"]["role"]) == "infantry", "D20: falls back corrupt hp/role safely")

	# Verify ID counters advanced strictly past loaded sq_15 and sol_50 (casualty!).
	var sp_after := _make_stocked_armory(2)
	sp_after.add_unboxed("soldier_supplies", 5)
	var one_kit: Array[String] = ["rifleman"]
	var post_dep: Dictionary = dm_corrupt.deploy_squad("friendly", Vector2i.ZERO, Vector3.ZERO, sp_after, "Post-Load", "infantry", one_kit)
	var new_sq_id: String = String(post_dep["squad_id"])
	var new_sol_id: String = String(dm_corrupt.soldiers_in_squad(new_sq_id)[0]["id"])
	t.check(new_sq_id == "sq_16", "D20: squad ID counter advances past loaded sq_15 -> sq_16 (got %s)" % new_sq_id)
	t.check(new_sol_id == "sol_51", "D20: soldier ID counter advances past loaded sol_42 & KIA sol_50 -> sol_51 (got %s)" % new_sol_id)

	# 3. Full JSON roundtrip on a populated DeploymentManager.
	var dm1 := DeploymentManager.new()
	var armory := _make_stocked_armory(4)
	armory.add_unboxed("soldier_supplies", 10)
	var sq_a_kits: Array[String] = ["rifleman", "combat_medic", "combat_engineer"]
	var dep_a: Dictionary = dm1.deploy_squad("friendly", Vector2i(2, -1), Vector3(120.0, 4.5, -80.0), armory, "Vanguard", "infantry", sq_a_kits, "tank_1")
	var sq_a: String = String(dep_a["squad_id"])
	var mem_a: Array[Dictionary] = dm1.soldiers_in_squad(sq_a)
	var id_0: String = String(mem_a[0]["id"])
	var id_1: String = String(mem_a[1]["id"])
	var id_2: String = String(mem_a[2]["id"])

	# Fire 2 rounds from id_0's bolt_rifle (5 -> 3), set order, kill id_0 (promotes id_1), hand off id_1 with 3.25 s grace left, possess id_2.
	var lo_0: SoldierLoadout = mem_a[0]["loadout"] as SoldierLoadout
	lo_0.consume_round()
	lo_0.consume_round()
	dm1.set_squad_order(sq_a, "DEFEND", Vector3(140.0, 4.5, -95.0), Vector2i(2, -1))
	dm1.record_casualty(id_0, "mortar_81mm", 312.5)
	dm1.set_controller(id_1, "PLAYER")
	dm1.set_controller(id_2, "PLAYER") # id_1 switches to AI with 5.0 s grace
	dm1.tick(1.75) # id_1 grace -> exact 3.25 s

	var json_text: String = JSON.stringify(dm1.serialize())
	var parsed: Variant = JSON.parse_string(json_text)
	t.check(parsed is Dictionary, "Roundtrip: JSON.stringify -> JSON.parse_string yields Dictionary")

	var dm2 := DeploymentManager.new()
	dm2.deserialize(parsed as Dictionary)

	t.check(dm2.squads.size() == 1 and dm2.soldiers.size() == 3 and dm2.casualties.size() == 1, "Roundtrip: preserves squads (1), soldiers (3), and casualties (1)")
	t.check(dm2.living_count("friendly") == 2, "Roundtrip: preserves exact living_count (2)")
	t.check(String(dm2.squads[sq_a]["leader_id"]) == id_1, "Roundtrip: preserves promoted leader_id")
	t.check(String(dm2.squads[sq_a]["order_type"]) == "DEFEND" and (dm2.squads[sq_a]["order_target_pos"] as Vector3).is_equal_approx(Vector3(140.0, 4.5, -95.0)), "Roundtrip: preserves squad order & target_pos")
	t.check(Vector2i(dm2.squads[sq_a]["hex_coord"]) == Vector2i(2, -1), "Roundtrip: preserves hex_coord")
	t.check(String(dm2.find_soldier(id_1)["controller"]) == "AI" and absf(float(dm2.find_soldier(id_1)["grace_hold_sec"]) - 3.25) < 0.001, "Roundtrip: preserves active 3.25 s grace_hold_sec")
	t.check(String(dm2.find_soldier(id_2)["controller"]) == "PLAYER", "Roundtrip: preserves PLAYER controller")

	var rest_lo_0: SoldierLoadout = dm2.find_soldier(id_0)["loadout"] as SoldierLoadout
	var rest_lo_1: SoldierLoadout = dm2.find_soldier(id_1)["loadout"] as SoldierLoadout
	var rest_lo_2: SoldierLoadout = dm2.find_soldier(id_2)["loadout"] as SoldierLoadout
	t.check(rest_lo_0.primary_id == "bolt_rifle" and rest_lo_0.primary_mag_rounds == 3, "Roundtrip: preserves partially fired magazine (3/5)")
	t.check(absf(rest_lo_1.total_weight_kg() - 11.435) < 0.001, "Roundtrip: preserves combat_medic loadout & weight (11.435 kg)")
	t.check(rest_lo_2.has_tool("hammer") and rest_lo_2.has_tool("shovel") and rest_lo_2.has_tool("wrench"), "Roundtrip: preserves combat_engineer tools")

	# Deploying after JSON roundtrip allocates non-colliding IDs (sq_2, sol_4).
	var medic_kits: Array[String] = ["combat_medic"]
	var post_rt: Dictionary = dm2.deploy_squad("friendly", Vector2i.ZERO, Vector3.ZERO, armory, "Reserve", "medic", medic_kits)
	var rt_sq_id: String = String(post_rt["squad_id"])
	var rt_sol_id: String = String(dm2.soldiers_in_squad(rt_sq_id)[0]["id"])
	t.check(rt_sq_id == "sq_2" and rt_sol_id == "sol_4", "Roundtrip: post-load deploy allocates sq_2 & sol_4 without collision")


static func _make_stocked_armory(crates_per_item: int) -> Stockpile:
	var sp := Stockpile.new("test_armory", -1)
	for item_key in ItemCatalog.ITEMS.keys():
		var item_id: String = String(item_key)
		if item_id == "soldier_supplies":
			continue
		sp.add_crates(item_id, crates_per_item)
	return sp
