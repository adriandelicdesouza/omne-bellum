class_name SuiteEconomy
extends RefCounted
## Authoritative invariant suite for the Foxhole Resource-to-Armory Economy & Logistics Core
## (ItemCatalog, Stockpile, LogisticsEconomy — A4, D4, D10, D11, D20).
## All expected values are derived independently by hand calculation.


func run(t: SceneTree) -> void:
	_test_item_catalog_integrity(t)
	_test_resource_fields_and_refinery_math(t)
	_test_factory_mpf_and_vehicle_production(t)
	_test_armory_pull_kit_and_auto_unbox(t)
	_test_convoy_conservation_interdiction_and_standing_orders(t)
	_test_serialization_roundtrip(t)
	_test_deserialize_hardening_and_exploits(t)
	_test_non_finite_guards_and_input_validation(t)
	_test_reentrancy_and_signal_manifests(t)


func _test_item_catalog_integrity(t: SceneTree) -> void:
	t.check(ItemCatalog.RAW_RESOURCES.size() == 5, "Catalog: exactly 5 raw resources")
	for raw_id in ["salvage", "components", "sulfur", "crude_oil", "coal"]:
		t.check(ItemCatalog.has_raw(raw_id), "Catalog: raw resource present: " + raw_id)

	t.check(ItemCatalog.MATERIALS.size() == 7, "Catalog: exactly 7 refined materials")
	for mat_id in ["bmats", "rmats", "emats", "hemats", "concrete", "diesel", "petrol"]:
		t.check(ItemCatalog.has_material(mat_id), "Catalog: material present: " + mat_id)

	t.check(ItemCatalog.REFINERY_RECIPES.size() == 8, "Catalog: exactly 8 refinery conversion recipes")
	t.check(ItemCatalog.ITEMS.size() == 50, "Catalog: exactly 50 equipable/supply items (%d)" % ItemCatalog.ITEMS.size())
	t.check(ItemCatalog.VEHICLE_BLUEPRINTS.size() == 8, "Catalog: exactly 8 vehicle blueprints")
	t.check(ItemCatalog.PRESET_KITS.size() == 10, "Catalog: exactly 10 preset Armory kits")

	var required_item_keys: Array[String] = [
		"id", "name", "category", "slot", "weight_kg", "crate_size", "craft_cost",
		"craft_sec", "factory_line", "damage", "rpm", "range_m", "muzzle_vel_mps",
		"caliber", "penetration_mm", "mag_size", "ammo_id", "splash_radius_m", "era_tags",
	]
	var broken_refs: int = 0
	var missing_keys: int = 0
	for item_key in ItemCatalog.ITEMS.keys():
		var item_id: String = String(item_key)
		var item: Dictionary = ItemCatalog.ITEMS[item_key]
		if String(item.get("id", "")) != item_id:
			broken_refs += 1
		for req_k in required_item_keys:
			if not item.has(req_k):
				missing_keys += 1
		if int(item.get("crate_size", 0)) <= 0 or float(item.get("craft_sec", 0.0)) <= 0.0:
			broken_refs += 1
		if not ItemCatalog.FACTORY_LINES.has(String(item.get("factory_line", ""))):
			broken_refs += 1
		var cost: Dictionary = item.get("craft_cost", {})
		if cost.is_empty():
			broken_refs += 1
		for mat_key in cost.keys():
			if not ItemCatalog.has_material(String(mat_key)):
				broken_refs += 1
		var ammo_id: String = String(item.get("ammo_id", ""))
		if not ammo_id.is_empty() and not ItemCatalog.has_item(ammo_id):
			broken_refs += 1

	t.check(missing_keys == 0, "Catalog: every item defines all 19 typed metadata keys (missing=%d)" % missing_keys)

	for rec_key in ItemCatalog.REFINERY_RECIPES.keys():
		var rec: Dictionary = ItemCatalog.REFINERY_RECIPES[rec_key]
		if not ItemCatalog.has_raw(String(rec.get("input_id", ""))):
			broken_refs += 1
		if not ItemCatalog.has_material(String(rec.get("output_id", ""))):
			broken_refs += 1
		if int(rec.get("input_ratio", 0)) <= 0 or float(rec.get("sec_per_unit", 0.0)) <= 0.0:
			broken_refs += 1

	for veh_key in ItemCatalog.VEHICLE_BLUEPRINTS.keys():
		var veh: Dictionary = ItemCatalog.VEHICLE_BLUEPRINTS[veh_key]
		var cost: Dictionary = veh.get("craft_cost", {})
		for mat_key in cost.keys():
			if not ItemCatalog.has_material(String(mat_key)):
				broken_refs += 1
		var fuel_t: String = String(veh.get("fuel_type", ""))
		if not fuel_t.is_empty() and not ItemCatalog.has_material(fuel_t):
			broken_refs += 1
		var armor: Dictionary = veh.get("armor_mm", {})
		for face in ["front", "side", "rear", "top"]:
			if not armor.has(face):
				broken_refs += 1
		for raw_w in (veh.get("weapons", []) as Array):
			var w: Dictionary = raw_w
			var w_ammo: String = String(w.get("ammo_id", ""))
			if not w_ammo.is_empty() and not ItemCatalog.has_item(w_ammo):
				broken_refs += 1

	for kit_key in ItemCatalog.PRESET_KITS.keys():
		var kit: Dictionary = ItemCatalog.PRESET_KITS[kit_key]
		var kit_items: Dictionary = kit.get("items", {})
		if kit_items.is_empty():
			broken_refs += 1
		for item_key in kit_items.keys():
			if not ItemCatalog.has_item(String(item_key)) or int(kit_items[item_key]) <= 0:
				broken_refs += 1

	t.check(broken_refs == 0, "Catalog: zero broken ammo/material/fuel/kit references (broken=%d)" % broken_refs)

	# Verify lookup helpers
	t.check(String(ItemCatalog.get_item("bolt_rifle").get("caliber", "")) == "7.92x57mm", "Catalog: get_item returns bolt_rifle metadata")
	t.check(ItemCatalog.items_by_category("primary_weapon").size() == 10, "Catalog: 10 primary weapons via items_by_category")
	t.check(ItemCatalog.items_by_category("medical").size() == 4, "Catalog: 4 medical items via items_by_category")
	t.check(ItemCatalog.items_by_factory_line("medical").size() == 4, "Catalog: 4 items on medical factory line")
	t.check(String(ItemCatalog.get_recipe("salvage_to_bmats").get("output_id", "")) == "bmats", "Catalog: get_recipe finds salvage_to_bmats")
	t.check(String(ItemCatalog.get_recipe("rmats").get("id", "")) == "components_to_rmats", "Catalog: get_recipe resolves default output material")
	t.check(int(ItemCatalog.get_vehicle("logi_truck").get("cargo_slots", 0)) == 15, "Catalog: logi_truck holds 15 cargo crates")
	t.check(ItemCatalog.get_kit("combat_medic").has("items"), "Catalog: get_kit returns combat_medic kit")
	t.check(is_equal_approx(ItemCatalog.item_weight("bolt_rifle"), 4.1), "Catalog: bolt_rifle weighs 4.1 kg")


func _test_resource_fields_and_refinery_math(t: SceneTree) -> void:
	var econ := LogisticsEconomy.new()
	econ.register_field("salv_1", Vector2i(0, 0), Vector3(120.0, 0.0, -40.0), "salvage", 500, 60.0)

	# Harvest 200 salvage -> 300 remaining. Regen at 60/min == 1.0/s -> 30 s adds exact 30.
	var mined: int = econ.harvest("salv_1", 200)
	t.check(mined == 200 and int(econ.resource_fields["salv_1"]["remaining"]) == 300, "Field: harvesting 200 leaves 300/500")
	econ.tick(0.0)
	t.check(int(econ.resource_fields["salv_1"]["remaining"]) == 300, "D4: paused tick(0.0) does not regenerate field")
	econ.tick(30.0)
	t.check(int(econ.resource_fields["salv_1"]["remaining"]) == 330, "Field: 30 s at 60/min regenerates exact 30 salvage (300 -> 330)")

	var ref_sp := Stockpile.new("ref_north", 200)
	econ.register_refinery("ref_north", Vector2i(0, 0), ref_sp)

	# Refinery exact math #1: 200 salvage -> 100 bmats at ratio 2:1, 0.5 s/unit -> 50.0 s total
	ref_sp.add_raw("salvage", 200)
	var q_bmats: Dictionary = econ.queue_refine("ref_north", "salvage_to_bmats", 200, "friendly")
	t.check(bool(q_bmats.get("ok", false)) and int(q_bmats["units_total"]) == 100, "Refinery: 200 salvage queues 100 bmats")
	t.check(is_equal_approx(float(q_bmats["total_sec"]), 50.0), "Refinery: 100 bmats * 0.5 s == 50.0 s")
	t.check(ref_sp.get_raw("salvage") == 0, "Refinery: 200 salvage deducted immediately from stockpile")

	econ.tick(25.0)
	t.check(ref_sp.get_material("bmats") == 50, "Refinery: halfway at 25.0 s yields exact 50 bmats")
	econ.tick(24.5)
	t.check(ref_sp.get_material("bmats") == 99, "Refinery: at 49.5 s yields 99 bmats (not 100 yet)")
	econ.tick(0.5)
	t.check(ref_sp.get_material("bmats") == 100, "Refinery: at 50.0 s yields exact 100 bmats")
	t.check((econ.refineries["ref_north"]["queues"] as Array).is_empty(), "Refinery: completed bmat queue cleared")

	# Refinery exact math #2: 200 components -> 10 rmats at ratio 20:1, 2.0 s/unit -> 20.0 s total
	ref_sp.add_raw("components", 200)
	var q_rmats: Dictionary = econ.queue_refine("ref_north", "components_to_rmats", 200, "friendly")
	t.check(bool(q_rmats.get("ok", false)) and int(q_rmats["units_total"]) == 10, "Refinery: 200 components queues 10 rmats")
	t.check(is_equal_approx(float(q_rmats["total_sec"]), 20.0), "Refinery: 10 rmats * 2.0 s == 20.0 s")
	econ.tick(20.0)
	t.check(ref_sp.get_material("rmats") == 10 and ref_sp.get_raw("components") == 0, "Refinery: 200 components yields exact 10 rmats")

	# Remainder conservation: 25 salvage at 2:1 consumes 24, leaves 1 salvage untouched, yields 12 bmats
	ref_sp.add_raw("salvage", 25)
	var q_rem: Dictionary = econ.queue_refine("ref_north", "salvage_to_bmats", 25, "friendly")
	t.check(int(q_rem["raw_consumed"]) == 24 and ref_sp.get_raw("salvage") == 1, "Refinery: odd salvage leaves exact 1 remainder raw")
	econ.tick(6.0)
	t.check(ref_sp.get_material("bmats") == 112, "Refinery: 24 salvage adds exact 12 bmats (100 -> 112)")


func _test_factory_mpf_and_vehicle_production(t: SceneTree) -> void:
	var econ := LogisticsEconomy.new()
	var norm_sp := Stockpile.new("fac_norm", 100)
	var mpf_sp := Stockpile.new("fac_mpf", 100)
	econ.register_factory("fac_norm", Vector2i(0, 0), false, norm_sp)
	econ.register_factory("fac_mpf", Vector2i(0, 1), true, mpf_sp)

	# bolt_rifle: craft_cost = 120 bmats/crate, crate_size = 20, craft_sec = 70.0 s/crate.
	# Hand calc:
	# - Normal 5 crates = 5 * 120 = 600 bmats, time = 5 * 70.0 = 350.0 s.
	# - MPF discount for 5 crates = 5 / 30 = 1/6 (16.6667%): 600 * (25/30) = 500 bmats (saves exact 100 bmats).
	# - MPF bounds: 3 crates -> 10% (360 * 0.9 = 324), 6 crates -> 20% (720 * 0.8 = 576), 9 crates -> 30% (1080 * 0.7 = 756).
	t.check(is_equal_approx(LogisticsEconomy.mpf_discount_rate(3), 0.10), "MPF: 3 crates gives exact 10% discount")
	t.check(is_equal_approx(LogisticsEconomy.mpf_discount_rate(6), 0.20), "MPF: 6 crates gives exact 20% discount")
	t.check(is_equal_approx(LogisticsEconomy.mpf_discount_rate(9), 0.30), "MPF: 9 crates gives exact 30% discount")
	t.check(int(LogisticsEconomy.compute_production_cost("bolt_rifle", 3, true)["bmats"]) == 324, "MPF: 3 bolt_rifle crates cost 324 bmats")
	t.check(int(LogisticsEconomy.compute_production_cost("bolt_rifle", 9, true)["bmats"]) == 756, "MPF: 9 bolt_rifle crates cost 756 bmats")

	norm_sp.add_material("bmats", 1000)
	mpf_sp.add_material("bmats", 1000)

	var over_mpf: Dictionary = econ.queue_production("fac_mpf", "bolt_rifle", 10, "friendly")
	t.check(not bool(over_mpf.get("ok", true)), "MPF: rejects batch larger than 9 crates")

	var q_norm: Dictionary = econ.queue_production("fac_norm", "bolt_rifle", 5, "friendly")
	var q_mpf: Dictionary = econ.queue_production("fac_mpf", "bolt_rifle", 5, "friendly")
	t.check(bool(q_norm["ok"]) and int(q_norm["cost"]["bmats"]) == 600, "Factory: 5 crates of bolt_rifle cost exact 600 bmats")
	t.check(bool(q_mpf["ok"]) and int(q_mpf["cost"]["bmats"]) == 500, "MPF: 5 crates of bolt_rifle cost exact 500 bmats (100 bmat discount)")
	t.check(norm_sp.get_material("bmats") == 400 and mpf_sp.get_material("bmats") == 500, "Factory/MPF: materials deducted on queue")

	econ.tick(349.0)
	t.check(norm_sp.get_crates("bolt_rifle") == 0 and mpf_sp.get_crates("bolt_rifle") == 0, "Factory/MPF: 0 crates before 350.0 s")
	econ.tick(1.0)
	t.check(norm_sp.get_crates("bolt_rifle") == 5 and mpf_sp.get_crates("bolt_rifle") == 5, "Factory/MPF: exact 5 sealed crates produced at 350.0 s")

	# Unboxing 1 crate yields exact crate_size (20) individual rifles in Armory
	var unboxed_qty: int = mpf_sp.unbox_crates("bolt_rifle", 1)
	t.check(unboxed_qty == 20, "Armory: unboxing 1 bolt_rifle crate yields exact 20 rifles")
	t.check(mpf_sp.get_crates("bolt_rifle") == 4 and mpf_sp.get_unboxed("bolt_rifle") == 20, "Armory: crates 5 -> 4 and unboxed 0 -> 20")

	# Crate capacity limit check
	var small_sp := Stockpile.new("tiny_fob", 6)
	t.check(small_sp.add_crates("bolt_rifle", 4) == 4, "Stockpile: adds 4 crates into capacity 6")
	t.check(small_sp.add_crates("ammo_rifle", 5) == 2 and small_sp.total_crates() == 6, "Stockpile: caps crate intake at capacity_crates (6)")

	# Vehicle Garage: light_tank costs 135 rmats, craft_sec = 150.0 s
	var gar_sp := Stockpile.new("garage_1", 50)
	gar_sp.add_material("rmats", 150)
	econ.register_garage("garage_1", Vector2i(0, 0), gar_sp)
	var q_veh: Dictionary = econ.queue_vehicle("garage_1", "light_tank", "friendly")
	t.check(bool(q_veh["ok"]) and gar_sp.get_material("rmats") == 15, "Garage: light_tank deducts exact 135 rmats (150 -> 15)")
	econ.tick(149.0)
	t.check(econ.pop_completed_vehicles().is_empty(), "Garage: light_tank not done at 149.0 s")
	econ.tick(1.0)
	var built: Array[Dictionary] = econ.pop_completed_vehicles()
	t.check(built.size() == 1 and String(built[0]["vehicle_id"]) == "light_tank", "Garage: light_tank rolls out at 150.0 s")
	t.check(is_equal_approx(float(built[0]["hp"]), 2400.0) and int(built[0]["cargo_slots"]) == 2, "Garage: light_tank matches blueprint stats")


func _test_armory_pull_kit_and_auto_unbox(t: SceneTree) -> void:
	var armory := Stockpile.new("frontline_armory", 200)
	var medic_kit: Dictionary = ItemCatalog.get_kit("combat_medic")
	var req: Dictionary = medic_kit["items"]

	# Load 2 sealed crates of every item required by combat_medic, 0 unboxed.
	for item_key in req.keys():
		armory.add_crates(String(item_key), 2)

	var pull1: Dictionary = armory.pull_kit("combat_medic")
	var pulled1: Dictionary = pull1["pulled"]
	var missing1: Dictionary = pull1["missing"]
	t.check(bool(pull1.get("ok", false)), "Armory: combat_medic kit pull returns ok == true")
	t.check(missing1.is_empty(), "Armory: combat_medic kit pulls completely with 0 missing")
	t.check(pulled1 == req, "Armory: combat_medic pulled dict matches exact kit quantities")

	# Every item should have auto-unboxed exactly 1 crate (2 -> 1) and left (crate_size - qty) unboxed.
	for item_key in req.keys():
		var item_id: String = String(item_key)
		var qty: int = int(req[item_key])
		var expected_left: int = ItemCatalog.crate_size(item_id) - qty
		t.check(armory.get_crates(item_id) == 1, "Armory: auto-unboxed exact 1 crate of " + item_id)
		t.check(armory.get_unboxed(item_id) == expected_left, "Armory: exact unboxed remainder for %s (%d == %d)" % [item_id, armory.get_unboxed(item_id), expected_left])

	# Spot-check hand-calculated numbers for combat_medic:
	# bandage: 50 - 6 = 44; blood_plasma: 50 - 4 = 46; carbine: 20 - 1 = 19; ammo_rifle: 40 - 3 = 37
	t.check(armory.get_unboxed("bandage") == 44 and armory.get_unboxed("blood_plasma") == 46, "Armory: bandage (44) & blood_plasma (46) match hand calc")

	# Second pull must NOT open a second crate since unboxed stock is already sufficient.
	var pull2: Dictionary = armory.pull_kit("combat_medic")
	t.check((pull2["missing"] as Dictionary).is_empty(), "Armory: second combat_medic pull succeeds from unboxed stock")
	t.check(armory.get_crates("bandage") == 1 and armory.get_unboxed("bandage") == 38, "Armory: second pull keeps crate sealed and drops bandages 44 -> 38")

	# Partial pull when armory only has bandages reports all other kit items as missing.
	var scarce := Stockpile.new("scarce_fob", 50)
	scarce.add_crates("bandage", 1)
	var pull3: Dictionary = scarce.pull_kit("combat_medic")
	t.check(bool(pull3.get("ok", false)), "Armory: partial pull on known kit still returns ok == true")
	t.check(int((pull3["pulled"] as Dictionary).get("bandage", 0)) == 6, "Armory: scarce fob still issues 6 bandages")
	t.check((pull3["missing"] as Dictionary).size() == req.size() - 1, "Armory: scarce fob reports all missing kit items")

	# Unknown kit ID must return ok == false and empty manifests.
	var bad_pull: Dictionary = armory.pull_kit("nonexistent_kit_id")
	t.check(not bool(bad_pull.get("ok", true)), "Armory: unknown kit ID returns ok == false")
	t.check((bad_pull["pulled"] as Dictionary).is_empty() and (bad_pull["missing"] as Dictionary).is_empty(), "Armory: unknown kit ID pulls nothing")


func _test_convoy_conservation_interdiction_and_standing_orders(t: SceneTree) -> void:
	var econ := LogisticsEconomy.new()
	var back_sp := Stockpile.new("depot_rear", 500)
	var front_sp := Stockpile.new("depot_front", 200)
	econ.register_depot("depot_rear", Vector2i(0, 0), "friendly", back_sp, false)
	econ.register_depot("depot_front", Vector2i(2, 0), "friendly", front_sp, true)

	back_sp.add_crates("soldier_supplies", 30)
	back_sp.add_crates("ammo_rifle", 30)
	back_sp.add_material("bmats", 1000)

	# 1. Exact conservation of mass on standard delivery: 1450 m / 14.5 m/s == 100.0 s
	var c1: String = econ.dispatch_convoy(
		"depot_rear",
		"depot_front",
		"friendly",
		{"soldier_supplies": 6, "ammo_rifle": 4},
		{"bmats": 200},
		1450.0,
		14.5
	)
	t.check(not c1.is_empty(), "Convoy: dispatch returns valid convoy_id")
	t.check(back_sp.get_crates("soldier_supplies") == 24 and back_sp.get_crates("ammo_rifle") == 26 and back_sp.get_material("bmats") == 800, "Convoy: source deducts exact payload on dispatch")
	t.check(front_sp.get_crates("soldier_supplies") == 0 and front_sp.get_material("bmats") == 0, "Convoy: destination holds 0 before arrival")

	econ.tick(99.0)
	t.check(front_sp.get_crates("soldier_supplies") == 0 and econ.convoys.has(c1), "Convoy: still in transit at 99.0 s (< 100.0 s)")
	econ.tick(1.0)
	t.check(not econ.convoys.has(c1), "Convoy: delivered and cleared at exact 100.0 s")
	t.check(front_sp.get_crates("soldier_supplies") == 6 and front_sp.get_crates("ammo_rifle") == 4 and front_sp.get_material("bmats") == 200, "Convoy: destination gains exact payload on arrival")

	# 2. Partial interdiction: 10 ammo_rifle crates + 100 bmats take 50 damage (50% of 100 max_hp) -> lose 5 crates & 50 bmats
	var c2: String = econ.dispatch_convoy("depot_rear", "depot_front", "friendly", {"ammo_rifle": 10}, {"bmats": 100}, 1000.0, 10.0)
	econ.tick(50.0)
	var amb1: Dictionary = econ.interdict_convoy(c2, 50.0)
	t.check(bool(amb1["ok"]) and not bool(amb1["destroyed"]), "Interdiction: 50 damage damages convoy without destroying it")
	t.check(int((amb1["lost_crates"] as Dictionary).get("ammo_rifle", 0)) == 5 and int((amb1["lost_materials"] as Dictionary).get("bmats", 0)) == 50, "Interdiction: 50% hit destroys exact 5 crates & 50 bmats")
	econ.tick(50.0)
	# Frontline had 4 ammo_rifle + 200 bmats; receives 5 ammo_rifle + 50 bmats -> 9 and 250.
	# Conservation check: back (16) + front (9) + lost (5) == 30 initial ammo_rifle crates!
	t.check(front_sp.get_crates("ammo_rifle") == 9 and front_sp.get_material("bmats") == 250, "Interdiction: surviving 50% cargo arrives intact")
	t.check(back_sp.get_crates("ammo_rifle") + front_sp.get_crates("ammo_rifle") + 5 == 30, "Conservation: source + dest + lost == 30 crates")

	# 3. Total interdiction: 4 soldier_supplies crates hit for 120 damage -> destroyed, 0 delivered, never duplicated
	var c3: String = econ.dispatch_convoy("depot_rear", "depot_front", "friendly", {"soldier_supplies": 4}, {}, 1000.0, 10.0)
	var amb2: Dictionary = econ.interdict_convoy(c3, 120.0)
	t.check(bool(amb2["destroyed"]) and int((amb2["lost_crates"] as Dictionary).get("soldier_supplies", 0)) == 4, "Interdiction: lethal hit destroys all 4 crates")
	t.check(not econ.convoys.has(c3), "Interdiction: destroyed convoy removed from active transit")
	econ.tick(150.0)
	t.check(front_sp.get_crates("soldier_supplies") == 6, "Interdiction: destroyed convoy delivers 0 (no duplication)")
	t.check(back_sp.get_crates("soldier_supplies") + front_sp.get_crates("soldier_supplies") + 4 == 30, "Conservation: 20 rear + 6 front + 4 lost == 30")

	# 4. Standing orders + deficits() urgency ordering + auto_dispatch_standing_orders()
	var front2 := Stockpile.new("depot_front_2", 100)
	econ.register_depot("depot_front_2", Vector2i(1, 0), "friendly", front2, true)
	front2.add_crates("ammo_rifle", 2)
	front2.add_crates("bandage", 3)
	front2.set_standing_order("soldier_supplies", 5, 10) # 0/5 -> urgency 1.0 (needed 10)
	front2.set_standing_order("ammo_rifle", 4, 8)        # 2/4 -> urgency 0.5 (needed 6)
	front2.set_standing_order("bandage", 2, 5)           # 3/2 -> above min, NO deficit

	var defs: Dictionary = front2.deficits()
	var def_keys: Array = defs.keys()
	t.check(def_keys == ["soldier_supplies", "ammo_rifle"], "StandingOrders: deficits sorted by urgency and excludes healthy stock (%s)" % [def_keys])
	t.check(int(defs["soldier_supplies"]["needed"]) == 10 and int(defs["ammo_rifle"]["needed"]) == 6, "StandingOrders: needed quantities match target - have")

	var auto_ids: Array[String] = econ.auto_dispatch_standing_orders("friendly", 1000.0, 10.0, 15, 1000)
	t.check(auto_ids.size() == 2, "AutoDispatch: 16 crates split across 2 trucks (15 + 1) for depot_front_2")
	var repeat_ids: Array[String] = econ.auto_dispatch_standing_orders("friendly", 1000.0, 10.0, 15, 1000)
	t.check(repeat_ids.is_empty(), "AutoDispatch: does not double-dispatch while cargo is already in transit")

	# Hex distance (0,0) -> (1,0) == 1 hop * 1000 m / 10 m/s == 100 s
	econ.tick(100.0)
	t.check(front2.get_crates("soldier_supplies") == 10 and front2.get_crates("ammo_rifle") == 8, "AutoDispatch: frontline reaches exact standing order targets on arrival")
	t.check(front2.deficits().is_empty(), "AutoDispatch: frontline deficits cleared after replenishment")


func _test_serialization_roundtrip(t: SceneTree) -> void:
	var econ1 := LogisticsEconomy.new()
	var shared_sp := Stockpile.new("hub_alpha", 300)
	var front_sp := Stockpile.new("fob_bravo", 150)

	econ1.register_field("comp_1", Vector2i(1, -1), Vector3(40.0, 0.0, 80.0), "components", 400, 30.0)
	econ1.harvest("comp_1", 100) # 300 remaining, regen 0.5/s

	econ1.register_refinery("hub_ref", Vector2i(0, 0), shared_sp)
	econ1.register_factory("hub_mpf", Vector2i(0, 0), true, shared_sp)
	econ1.register_garage("hub_gar", Vector2i(0, 0), shared_sp)
	econ1.register_depot("hub_dep", Vector2i(0, 0), "friendly", shared_sp, false)
	econ1.register_depot("fob_dep", Vector2i(2, 0), "friendly", front_sp, true)

	shared_sp.add_raw("salvage", 200)
	shared_sp.add_material("bmats", 800)
	shared_sp.add_material("rmats", 200)
	shared_sp.add_crates("soldier_supplies", 10)
	front_sp.set_standing_order("soldier_supplies", 4, 8)
	front_sp.add_unboxed("bandage", 12)

	econ1.queue_refine("hub_ref", "salvage_to_bmats", 200, "friendly") # 100 bmats over 50 s
	econ1.queue_production("hub_mpf", "bolt_rifle", 5, "friendly")     # 5 crates over 350 s (500 bmats)
	econ1.queue_vehicle("hub_gar", "light_tank", "friendly")           # 135 rmats over 150 s
	econ1.dispatch_convoy("hub_dep", "fob_dep", "friendly", {"soldier_supplies": 6}, {"bmats": 100}, 1000.0, 10.0) # 100 s

	# Advance halfway so every subsystem has active mid-flight state.
	econ1.tick(25.0)

	# Full JSON string roundtrip to guarantee SQLite/JSON save compatibility (D10, D20).
	var json_text: String = JSON.stringify(econ1.serialize())
	var parsed: Variant = JSON.parse_string(json_text)
	t.check(parsed is Dictionary, "Serialize: JSON roundtrip parses cleanly back to Dictionary")

	var econ2 := LogisticsEconomy.new()
	econ2.deserialize(parsed as Dictionary)

	# Verify shared Stockpile object identity survived serialization.
	t.check(econ2.refineries["hub_ref"]["stockpile"] == econ2.factories["hub_mpf"]["stockpile"], "Serialize: shared Stockpile reference preserved across save/load")
	t.check(econ2.convoys.size() == 1, "Serialize: active in-transit convoy preserved")
	t.check((econ2.refineries["hub_ref"]["queues"] as Array).size() == 1, "Serialize: active refinery queue preserved")

	# Verify fractional regen_accum (0.5) survived JSON roundtrip: +1.0 s pushes 312 -> 313.
	econ1.tick(1.0)
	econ2.tick(1.0)
	t.check(int(econ1.resource_fields["comp_1"]["remaining"]) == 313 and int(econ2.resource_fields["comp_1"]["remaining"]) == 313, "Roundtrip: fractional field regen_accum survives JSON save/load (312 -> 313)")

	# Tick both original and deserialized economies through completion (324 s more -> total 350 s).
	econ1.tick(324.0)
	econ2.tick(324.0)

	var sp1_hub: Stockpile = econ1.depots["hub_dep"]["stockpile"]
	var sp2_hub: Stockpile = econ2.depots["hub_dep"]["stockpile"]
	var sp1_fob: Stockpile = econ1.depots["fob_dep"]["stockpile"]
	var sp2_fob: Stockpile = econ2.depots["fob_dep"]["stockpile"]

	# Hand-calculated absolute totals at t = 350.0 s:
	# - hub bmats: 800 - 500 (MPF 5 bolt_rifle) - 100 (convoy) + 100 (refinery 200 salvage) == 300
	# - hub rmats: 200 - 135 (light_tank) == 65
	# - hub soldier_supplies crates: 10 - 6 (convoy) == 4
	# - comp_1 remaining: min(400, 300 + 350 * 0.5) == 400
	t.check(is_equal_approx(econ1.sim_time_sec, 350.0) and is_equal_approx(econ2.sim_time_sec, 350.0), "Roundtrip: sim_time_sec matches exact 350.0 s")
	t.check(sp1_hub.get_material("bmats") == 300 and sp2_hub.get_material("bmats") == 300, "Roundtrip: hub bmats equal exact 300 (%d, %d)" % [sp1_hub.get_material("bmats"), sp2_hub.get_material("bmats")])
	t.check(sp1_hub.get_material("rmats") == 65 and sp2_hub.get_material("rmats") == 65, "Roundtrip: hub rmats equal exact 65 (%d, %d)" % [sp1_hub.get_material("rmats"), sp2_hub.get_material("rmats")])
	t.check(sp1_hub.get_crates("soldier_supplies") == 4 and sp2_hub.get_crates("soldier_supplies") == 4, "Roundtrip: hub remaining soldier_supplies crates equal exact 4")
	t.check(sp1_hub.get_crates("bolt_rifle") == 5 and sp2_hub.get_crates("bolt_rifle") == 5, "Roundtrip: MPF bolt_rifle crates complete identically (5)")
	t.check(sp1_fob.get_crates("soldier_supplies") == 6 and sp2_fob.get_crates("soldier_supplies") == 6, "Roundtrip: convoy crates arrive identically (6)")
	t.check(sp1_fob.get_material("bmats") == 100 and sp2_fob.get_material("bmats") == 100, "Roundtrip: convoy materials arrive identically (100)")
	t.check(sp1_fob.get_unboxed("bandage") == 12 and sp2_fob.get_unboxed("bandage") == 12, "Roundtrip: unboxed Armory items survive save/load (12)")
	t.check(int(econ1.resource_fields["comp_1"]["remaining"]) == 400 and int(econ2.resource_fields["comp_1"]["remaining"]) == 400, "Roundtrip: regenerating resource field reaches exact cap 400")
	var vehs1: Array[Dictionary] = econ1.pop_completed_vehicles()
	var vehs2: Array[Dictionary] = econ2.pop_completed_vehicles()
	t.check(vehs1.size() == 1 and vehs2.size() == 1 and String(vehs2[0]["vehicle_id"]) == "light_tank" and is_equal_approx(float(vehs2[0]["hp"]), 2400.0), "Roundtrip: queued light_tank completes identically after reload")
	t.check(econ2.convoys.is_empty() and (econ2.refineries["hub_ref"]["queues"] as Array).is_empty(), "Roundtrip: all active queues and convoys drain cleanly")


func _test_deserialize_hardening_and_exploits(t: SceneTree) -> void:
	# 1. Corrupt/null/wrong-type Stockpile.deserialize() must never crash or produce "<null>".
	var bad_sp := Stockpile.new("before", 100)
	bad_sp.deserialize({
		"owner_id": null,
		"capacity_crates": "not_an_int",
		"raw": null,
		"materials": [1, 2, 3],
		"crates": {
			"bolt_rifle": null,
			"ghost_crate": 5,
			"ammo_rifle": 3.0,
			"bandage": -4,
			"carbine": NAN,
		},
		"unboxed": {
			"bandage": "five",
			"carbine": 2.0,
			"ghost_item": 9,
		},
		"standing_orders": {
			"bolt_rifle": null,
			"carbine": "bad",
			"ghost_item": {"min": 2, "target": 5},
			"ammo_rifle": {"min": 2.0, "target": 5.0},
		},
	})
	t.check(bad_sp.owner_id == "", "Stockpile.deserialize: null owner_id becomes empty string, never '<null>'")
	t.check(bad_sp.capacity_crates == 500, "Stockpile.deserialize: wrong-typed capacity_crates falls back to default 500")
	t.check(bad_sp.get_crates("ammo_rifle") == 3 and bad_sp.total_crates() == 3, "Stockpile.deserialize: keeps only valid positive catalog crates")
	t.check(bad_sp.get_unboxed("carbine") == 2 and bad_sp.get_unboxed("ghost_item") == 0, "Stockpile.deserialize: drops wrong-typed and unknown unboxed items")
	t.check(bad_sp.standing_orders.size() == 1 and bad_sp.standing_orders.has("ammo_rifle"), "Stockpile.deserialize: keeps only valid standing order dicts")

	# 2. Corrupt/null/wrong-type LogisticsEconomy.deserialize() + exploit clamping + unknown ID pruning.
	var econ := LogisticsEconomy.new()
	econ.deserialize({
		"sim_time_sec": null,
		"next_seq": "corrupt",
		"stockpiles": {
			"sp_0": null,
			"sp_bad": 123,
			"sp_ref": {"owner_id": "r1", "capacity_crates": 50},
			"sp_fac": {"owner_id": "f1", "capacity_crates": 50},
			"sp_dst": {"owner_id": "dst", "capacity_crates": 50},
		},
		"resource_fields": {
			"bad_entry": "not_a_dict",
			"ghost_field": {"resource_id": "unobtanium", "max_yield": 100, "remaining": 50},
			"salv_clamped": {
				"id": null,
				"hex_coord": [null, 2],
				"pos": [null, "bad", INF],
				"resource_id": "salvage",
				"max_yield": 100,
				"remaining": 999,
				"regen_per_min": -50.0,
				"regen_accum": NAN,
			},
		},
		"refineries": {
			"bad_ref": null,
			"r1": {
				"id": null,
				"stockpile_ref": "sp_ref",
				"queues": [
					null,
					42,
					{"order_id": "ref_10", "recipe_id": "bogus_recipe", "output_id": "bmats", "units_total": 5},
					{"order_id": "ref_11", "recipe_id": "salvage_to_bmats", "input_id": "salvage", "output_id": "ghost_mat", "units_total": 5},
					{
						"order_id": "ref_12",
						"refinery_id": null,
						"recipe_id": "salvage_to_bmats",
						"input_id": "salvage",
						"output_id": "bmats",
						"faction": null,
						"raw_consumed": 20,
						"units_total": 10,
						"units_completed": -50,
						"sec_per_unit": 0.5,
						"progress_sec": -10.0,
						"total_sec": 5.0,
					},
				],
			},
		},
		"factories": {
			"f1": {
				"id": "f1",
				"is_mpf": "true",
				"stockpile_ref": "sp_fac",
				"queues_by_line": {
					"small_arms": [
						"bad_order",
						{"order_id": "fac_13", "item_id": "ghost_gun", "crate_count": 5, "total_sec": 10.0},
						{
							"order_id": "fac_14",
							"item_id": "bolt_rifle",
							"crate_count": 4,
							"crates_delivered": -20,
							"progress_sec": 0.0,
							"total_sec": 10.0,
						},
					],
				},
				"vehicle_queue": [
					{"order_id": "veh_15", "vehicle_id": "flying_saucer", "total_sec": 10.0},
				],
			},
		},
		"depots": {
			"d_dst": {"id": "d_dst", "faction": "friendly", "is_frontline": true, "stockpile_ref": "sp_dst"},
		},
		"convoys": {
			"bad_cnv": 99,
			"cnv_25": {
				"id": null,
				"from_id": "f1",
				"to_id": "d_dst",
				"faction": null,
				"crates": {"ghost_crate": 9, "ammo_rifle": 3},
				"materials": {"ghost_mat": 50, "bmats": 40},
				"distance_m": -100.0,
				"traveled_m": -50.0,
				"speed_mps": -5.0,
				"hp": -30.0,
				"max_hp": 100.0,
				"status": null,
			},
		},
		"completed_vehicles": [
			null,
			{"entity_id": "vinst_30", "vehicle_id": "ghost_tank"},
			{"entity_id": "vinst_31", "vehicle_id": "light_tank", "hp": -5.0, "max_hp": 2400.0, "fuel": 999.0, "fuel_cap": 180.0},
		],
	})

	t.check(is_equal_approx(econ.sim_time_sec, 0.0), "Deserialize: null sim_time_sec defaults cleanly to 0.0")
	t.check(not econ.resource_fields.has("ghost_field") and econ.resource_fields.has("salv_clamped"), "Deserialize: unknown raw resource field dropped")
	var sf: Dictionary = econ.resource_fields["salv_clamped"]
	t.check(String(sf["id"]) == "salv_clamped" and int(sf["remaining"]) == 100, "Deserialize: field remaining clamped to [0, max_yield] (999 -> 100)")
	t.check(is_finite(float(sf["regen_accum"])) and is_equal_approx(float(sf["regen_per_min"]), 0.0), "Deserialize: field NaN/negative regen sanitized")
	t.check((sf["pos"] as Vector3).is_finite(), "Deserialize: field pos with null/string/INF sanitized to finite Vector3")

	var ref_q: Array = econ.refineries["r1"]["queues"]
	t.check(String(econ.refineries["r1"]["id"]) == "r1", "Deserialize: null refinery id falls back to key, not '<null>'")
	t.check(ref_q.size() == 1 and int((ref_q[0] as Dictionary)["units_completed"]) == 0, "Deserialize: bogus refinery orders dropped and negative units_completed clamped to 0")
	t.check(String((ref_q[0] as Dictionary)["faction"]) == "", "Deserialize: null order faction becomes empty string, not '<null>'")

	var fac_d: Dictionary = econ.factories["f1"]
	t.check(not bool(fac_d["is_mpf"]), "Deserialize: string 'true' does not coerce to bool true")
	var sa_q: Array = (fac_d["queues_by_line"] as Dictionary)["small_arms"]
	t.check(sa_q.size() == 1 and int((sa_q[0] as Dictionary)["crates_delivered"]) == 0, "Deserialize: unknown factory item dropped and negative crates_delivered clamped to 0")
	t.check((fac_d["vehicle_queue"] as Array).is_empty(), "Deserialize: unknown vehicle_id dropped from vehicle queue")

	var cnv: Dictionary = econ.convoys["cnv_25"]
	t.check(String(cnv["id"]) == "cnv_25" and String(cnv["faction"]) == "" and String(cnv["status"]) == "in_transit", "Deserialize: convoy null strings sanitized without '<null>'")
	t.check((cnv["crates"] as Dictionary) == {"ammo_rifle": 3} and (cnv["materials"] as Dictionary) == {"bmats": 40}, "Deserialize: unknown convoy cargo IDs dropped")
	t.check(is_finite(float(cnv["distance_m"])) and float(cnv["distance_m"]) == 0.0, "Deserialize: negative convoy distance_m clamped to 0.0")
	t.check(is_finite(float(cnv["traveled_m"])) and float(cnv["traveled_m"]) == 0.0, "Deserialize: negative convoy traveled_m clamped to 0.0")
	t.check(is_finite(float(cnv["hp"])) and float(cnv["hp"]) == 0.0, "Deserialize: negative convoy hp clamped to 0.0")

	var cvehs: Array[Dictionary] = econ.pop_completed_vehicles()
	t.check(cvehs.size() == 1 and String(cvehs[0]["vehicle_id"]) == "light_tank", "Deserialize: unknown completed vehicle dropped")
	t.check(is_equal_approx(float(cvehs[0]["hp"]), 0.0) and is_equal_approx(float(cvehs[0]["fuel"]), 180.0), "Deserialize: completed vehicle hp/fuel clamped into valid ranges")

	# Tick through refinery (5.0 s), factory (10.0 s), and convoy (0.0 m -> instant):
	# Verify zero free-goods minting from clamped negative counters and zero convoy deadlock!
	econ.tick(10.0)
	var r_sp: Stockpile = econ.refineries["r1"]["stockpile"]
	var f_sp: Stockpile = econ.factories["f1"]["stockpile"]
	var dst_sp: Stockpile = econ.depots["d_dst"]["stockpile"]
	t.check(r_sp.get_material("bmats") == 10, "ExploitGuard: clamped units_completed yields exact 10 bmats, never 60")
	t.check(f_sp.get_crates("bolt_rifle") == 4, "ExploitGuard: clamped crates_delivered yields exact 4 crates, never 24")
	t.check(dst_sp.get_crates("ammo_rifle") == 3 and dst_sp.get_material("bmats") == 40 and econ.convoys.is_empty(), "DeadlockGuard: convoy with pruned unknown cargo delivers valid items and clears")

	# 3. Missing next_seq collision guard: loaded IDs advance _next_seq past highest numeric suffix.
	var econ_seq := LogisticsEconomy.new()
	econ_seq.deserialize({
		"stockpiles": {
			"sp_a": {"owner_id": "src", "capacity_crates": 100, "crates": {"ammo_rifle": 10}},
			"sp_b": {"owner_id": "dst", "capacity_crates": 100},
		},
		"depots": {
			"d_src": {"id": "d_src", "faction": "friendly", "is_frontline": false, "stockpile_ref": "sp_a"},
			"d_dst": {"id": "d_dst", "faction": "friendly", "is_frontline": true, "stockpile_ref": "sp_b"},
		},
		"convoys": {
			"cnv_17": {
				"id": "cnv_17",
				"from_id": "d_src",
				"to_id": "d_dst",
				"faction": "friendly",
				"crates": {"soldier_supplies": 2},
				"materials": {},
				"distance_m": 1000.0,
				"traveled_m": 100.0,
				"speed_mps": 10.0,
				"hp": 100.0,
				"max_hp": 100.0,
				"status": "in_transit",
			},
		},
	})
	var next_cid: String = econ_seq.dispatch_convoy("d_src", "d_dst", "friendly", {"ammo_rifle": 4}, {}, 500.0, 10.0)
	t.check(next_cid == "cnv_18", "NextSeqGuard: missing next_seq advances past cnv_17 to exact cnv_18 (got %s)" % next_cid)
	t.check(econ_seq.convoys.size() == 2 and econ_seq.convoys.has("cnv_17"), "NextSeqGuard: live loaded convoy cnv_17 is never overwritten")
	t.check(int((econ_seq.convoys["cnv_17"]["crates"] as Dictionary).get("soldier_supplies", 0)) == 2, "NextSeqGuard: live loaded convoy cargo remains intact")


func _test_non_finite_guards_and_input_validation(t: SceneTree) -> void:
	var econ := LogisticsEconomy.new()

	# 1. register_field rejects NaN / Inf / -Inf / negative regen_per_min.
	t.check(econ.register_field("f_nan", Vector2i.ZERO, Vector3.ZERO, "salvage", 100, NAN).is_empty(), "FiniteGuard: register_field rejects NaN regen")
	t.check(econ.register_field("f_inf", Vector2i.ZERO, Vector3.ZERO, "salvage", 100, INF).is_empty(), "FiniteGuard: register_field rejects +Inf regen")
	t.check(econ.register_field("f_ninf", Vector2i.ZERO, Vector3.ZERO, "salvage", 100, -INF).is_empty(), "FiniteGuard: register_field rejects -Inf regen")
	t.check(econ.register_field("f_neg", Vector2i.ZERO, Vector3.ZERO, "salvage", 100, -1.0).is_empty(), "FiniteGuard: register_field rejects negative regen")
	t.check(econ.resource_fields.is_empty(), "FiniteGuard: rejected fields are never stored")
	t.check(not econ.register_field("f_ok", Vector2i.ZERO, Vector3.ZERO, "salvage", 100, 60.0).is_empty(), "FiniteGuard: valid finite field registers cleanly")
	econ.harvest("f_ok", 50)

	# 2. tick rejects NaN / Inf / -Inf / negative dt without corrupting sim_time_sec or fields.
	econ.tick(NAN)
	econ.tick(INF)
	econ.tick(-INF)
	econ.tick(-10.0)
	t.check(is_finite(econ.sim_time_sec) and is_equal_approx(econ.sim_time_sec, 0.0), "FiniteGuard: tick ignores NaN/Inf/negative dt_sim")
	t.check(int(econ.resource_fields["f_ok"]["remaining"]) == 50, "FiniteGuard: rejected tick does not mutate field state")

	# 3. dispatch_convoy rejects NaN / Inf / invalid ranges and same-Stockpile aliases with ZERO cargo loss.
	var sp_a := Stockpile.new("depot_a", 100)
	var sp_b := Stockpile.new("depot_b", 100)
	sp_a.add_crates("ammo_rifle", 20)
	sp_a.add_material("bmats", 500)
	econ.register_depot("depot_a", Vector2i(0, 0), "friendly", sp_a, false)
	econ.register_depot("depot_a_alias", Vector2i(0, 0), "friendly", sp_a, false)
	econ.register_depot("depot_b", Vector2i(1, 0), "friendly", sp_b, true)

	for bad_pair in [
		[NAN, 10.0],
		[INF, 10.0],
		[-INF, 10.0],
		[-1.0, 10.0],
		[500.0, NAN],
		[500.0, INF],
		[500.0, -INF],
		[500.0, 0.0],
		[500.0, -5.0],
	]:
		var bad_cid: String = econ.dispatch_convoy("depot_a", "depot_b", "friendly", {"ammo_rifle": 5}, {"bmats": 100}, float(bad_pair[0]), float(bad_pair[1]))
		t.check(bad_cid.is_empty(), "FiniteGuard: dispatch_convoy rejects invalid (%s, %s)" % [bad_pair[0], bad_pair[1]])
	t.check(sp_a.get_crates("ammo_rifle") == 20 and sp_a.get_material("bmats") == 500, "FiniteGuard: rejected dispatches deduct ZERO cargo")

	var alias_cid: String = econ.dispatch_convoy("depot_a", "depot_a_alias", "friendly", {"ammo_rifle": 5}, {"bmats": 100}, 100.0, 10.0)
	t.check(alias_cid.is_empty() and sp_a.get_crates("ammo_rifle") == 20 and sp_a.get_material("bmats") == 500, "ConvoyGuard: rejects dispatch when from_sp == to_sp with zero cargo loss")

	# 4. auto_dispatch_standing_orders rejects NaN / Inf / negative distance / non-positive speed.
	sp_b.set_standing_order("ammo_rifle", 5, 10)
	t.check(econ.auto_dispatch_standing_orders("friendly", NAN, 10.0).is_empty(), "FiniteGuard: auto_dispatch rejects NaN hex_distance_m")
	t.check(econ.auto_dispatch_standing_orders("friendly", INF, 10.0).is_empty(), "FiniteGuard: auto_dispatch rejects +Inf hex_distance_m")
	t.check(econ.auto_dispatch_standing_orders("friendly", -100.0, 10.0).is_empty(), "FiniteGuard: auto_dispatch rejects negative hex_distance_m")
	t.check(econ.auto_dispatch_standing_orders("friendly", 1000.0, NAN).is_empty(), "FiniteGuard: auto_dispatch rejects NaN truck_speed_mps")
	t.check(econ.auto_dispatch_standing_orders("friendly", 1000.0, INF).is_empty(), "FiniteGuard: auto_dispatch rejects +Inf truck_speed_mps")
	t.check(econ.auto_dispatch_standing_orders("friendly", 1000.0, 0.0).is_empty(), "FiniteGuard: auto_dispatch rejects 0.0 truck_speed_mps")
	t.check(sp_a.get_crates("ammo_rifle") == 20, "FiniteGuard: rejected auto_dispatch deducts ZERO cargo")

	# 5. Accumulate duplicate keys with identical String(key) (String vs NodePath) in dispatch_convoy() and Stockpile.can_afford()/spend().
	var mixed_crates: Dictionary = {}
	mixed_crates["ammo_rifle"] = 3
	mixed_crates[^"ammo_rifle"] = 2
	var mixed_mats: Dictionary = {}
	mixed_mats["bmats"] = 40
	mixed_mats[^"bmats"] = 60
	t.check(mixed_crates.size() == 2 and mixed_mats.size() == 2, "Setup: String and NodePath keys coexist as 2 distinct Dictionary keys")
	var dup_cid: String = econ.dispatch_convoy("depot_a", "depot_b", "friendly", mixed_crates, mixed_mats, 100.0, 10.0)
	t.check(not dup_cid.is_empty(), "KeyAccum: dispatch_convoy succeeds with mixed String/NodePath keys")
	t.check(sp_a.get_crates("ammo_rifle") == 15 and sp_a.get_material("bmats") == 400, "KeyAccum: source deducts exact 5 crates and 100 bmats")
	t.check(int((econ.convoys[dup_cid]["crates"] as Dictionary).get("ammo_rifle", 0)) == 5, "KeyAccum: convoy accumulates exact 5 crates (3 + 2, no overwrite loss)")
	t.check(int((econ.convoys[dup_cid]["materials"] as Dictionary).get("bmats", 0)) == 100, "KeyAccum: convoy accumulates exact 100 bmats (40 + 60)")

	var sp_cost := Stockpile.new("cost_test", 50)
	sp_cost.add_material("bmats", 100)
	var over_cost: Dictionary = {}
	over_cost["bmats"] = 60
	over_cost[^"bmats"] = 60
	var exact_cost: Dictionary = {}
	exact_cost["bmats"] = 40
	exact_cost[^"bmats"] = 60
	t.check(not sp_cost.can_afford(over_cost), "KeyAccum: can_afford sums String/NodePath keys (120 > 100 -> false)")
	t.check(not sp_cost.spend(over_cost) and sp_cost.get_material("bmats") == 100, "KeyAccum: unaffordable mixed-key spend deducts nothing")
	t.check(not sp_cost.can_afford({"bmats": NAN}), "FiniteGuard: can_afford rejects NaN cost")
	t.check(sp_cost.spend(exact_cost) and sp_cost.get_material("bmats") == 0, "KeyAccum: affordable mixed-key spend deducts exact 100 bmats")

	# 6. interdict_convoy rejects 0.0, negative, NaN, Inf and emits ZERO signals.
	var interdict_events: Array[Dictionary] = []
	econ.convoy_interdicted.connect(func(ev: Dictionary) -> void: interdict_events.append(ev))
	for bad_dmg in [0.0, -10.0, NAN, INF, -INF]:
		var res: Dictionary = econ.interdict_convoy(dup_cid, float(bad_dmg))
		t.check(not bool(res.get("ok", true)), "InterdictGuard: rejects damage %s" % [bad_dmg])
	t.check(interdict_events.is_empty(), "InterdictGuard: rejected interdictions emit ZERO signals")
	t.check(is_equal_approx(float(econ.convoys[dup_cid]["hp"]), 100.0), "InterdictGuard: convoy HP untouched after rejected interdictions")
	t.check(int((econ.convoys[dup_cid]["crates"] as Dictionary).get("ammo_rifle", 0)) == 5, "InterdictGuard: convoy cargo untouched after rejected interdictions")

	# 7. queue_refine error message distinguishes raw_amount < input_ratio from insufficient stock.
	var ref_sp := Stockpile.new("ref_err", 50)
	econ.register_refinery("ref_err", Vector2i.ZERO, ref_sp)
	ref_sp.add_raw("components", 200) # components_to_rmats has input_ratio = 20
	var below_ratio: Dictionary = econ.queue_refine("ref_err", "components_to_rmats", 5, "friendly")
	t.check(not bool(below_ratio.get("ok", true)), "RefineryError: rejects raw_amount (5) < input_ratio (20)")
	t.check(String(below_ratio.get("error", "")).contains("ratio") and not String(below_ratio.get("error", "")).contains("Insufficient"), "RefineryError: distinguishes below-ratio request from insufficient stock (%s)" % String(below_ratio.get("error", "")))
	ref_sp.take_raw("components", 190) # 10 remaining (< 20)
	var low_stock: Dictionary = econ.queue_refine("ref_err", "components_to_rmats", 20, "friendly")
	t.check(not bool(low_stock.get("ok", true)) and String(low_stock.get("error", "")).contains("Insufficient"), "RefineryError: reports Insufficient stock when avail (10) < ratio (20)")


func _test_reentrancy_and_signal_manifests(t: SceneTree) -> void:
	# 1. Re-entrant queue_refine() inside refine_completed must NEVER have its new order wiped.
	var econ := LogisticsEconomy.new()
	var ref_sp := Stockpile.new("ref_re", 100)
	ref_sp.add_raw("salvage", 40) # Two batches of 20 salvage -> 10 bmats each (5.0 s each)
	econ.register_refinery("ref_re", Vector2i.ZERO, ref_sp)

	var ref_events: Array[Dictionary] = []
	econ.refine_completed.connect(func(ev: Dictionary) -> void:
		ref_events.append(ev)
		if ref_events.size() == 1:
			econ.queue_refine("ref_re", "salvage_to_bmats", 20, "friendly")
	)
	var q1: Dictionary = econ.queue_refine("ref_re", "salvage_to_bmats", 20, "friendly")
	t.check(bool(q1["ok"]) and ref_sp.get_raw("salvage") == 20, "Reentrancy: first refine queues 20 salvage")
	econ.tick(5.0)
	t.check(ref_events.size() == 1 and ref_sp.get_material("bmats") == 10, "Reentrancy: first refine completes at 5.0 s with 10 bmats")
	t.check(ref_sp.get_raw("salvage") == 0 and (econ.refineries["ref_re"]["queues"] as Array).size() == 1, "Reentrancy: second refine queued inside signal handler survives (NOT wiped)")
	econ.tick(5.0)
	t.check(ref_events.size() == 2 and ref_sp.get_material("bmats") == 20 and (econ.refineries["ref_re"]["queues"] as Array).is_empty(), "Reentrancy: second refine completes at 10.0 s with exact 20 total bmats")

	# 2. Re-entrant queue_production() inside production_completed must survive at progress_sec == 0.0.
	var fac_sp := Stockpile.new("fac_re", 50)
	fac_sp.add_material("bmats", 240) # 2 x 120 bmats = 2 crates of bolt_rifle (70.0 s each)
	econ.register_factory("fac_re", Vector2i.ZERO, false, fac_sp)
	var prod_events: Array[Dictionary] = []
	econ.production_completed.connect(func(ev: Dictionary) -> void:
		prod_events.append(ev)
		if prod_events.size() == 1:
			econ.queue_production("fac_re", "bolt_rifle", 1, "friendly")
	)
	econ.queue_production("fac_re", "bolt_rifle", 1, "friendly")
	econ.tick(100.0) # 30.0 s excess past 70.0 s must NOT retroactively apply to re-entrantly queued order
	var sa_queue: Array = (econ.factories["fac_re"]["queues_by_line"] as Dictionary)["small_arms"]
	t.check(prod_events.size() == 1 and fac_sp.get_crates("bolt_rifle") == 1, "Reentrancy: first factory order completes cleanly")
	t.check(sa_queue.size() == 1 and is_equal_approx(float((sa_queue[0] as Dictionary)["progress_sec"]), 0.0), "Reentrancy: second factory order survives at 0.0 s progress")
	econ.tick(70.0)
	t.check(prod_events.size() == 2 and fac_sp.get_crates("bolt_rifle") == 2 and sa_queue.is_empty(), "Reentrancy: second factory order completes cleanly after its own 70.0 s")

	# 3. Re-entrant queue_vehicle() inside vehicle_completed must survive at progress_sec == 0.0.
	var gar_sp := Stockpile.new("gar_re", 50)
	gar_sp.add_material("bmats", 200) # 2 x logi_truck (100 bmats, 60.0 s each)
	econ.register_garage("gar_re", Vector2i.ZERO, gar_sp)
	var veh_events: Array[Dictionary] = []
	econ.vehicle_completed.connect(func(ev: Dictionary) -> void:
		veh_events.append(ev)
		if veh_events.size() == 1:
			econ.queue_vehicle("gar_re", "logi_truck", "friendly")
	)
	econ.queue_vehicle("gar_re", "logi_truck", "friendly")
	econ.tick(90.0)
	var vq: Array = econ.garages["gar_re"]["vehicle_queue"]
	t.check(veh_events.size() == 1 and vq.size() == 1 and is_equal_approx(float((vq[0] as Dictionary)["progress_sec"]), 0.0), "Reentrancy: second vehicle order survives at 0.0 s progress")
	econ.tick(60.0)
	t.check(veh_events.size() == 2 and econ.pop_completed_vehicles().size() == 2 and vq.is_empty(), "Reentrancy: both vehicles roll out cleanly")

	# 4. convoy_delivered emits the actual delivered manifest (NOT empty dicts) on instant delivery.
	var src_sp := Stockpile.new("src_man", 200)
	var dst_sp := Stockpile.new("dst_man", 200)
	src_sp.add_crates("soldier_supplies", 10)
	src_sp.add_crates("ammo_rifle", 10)
	src_sp.add_material("bmats", 500)
	econ.register_depot("src_man", Vector2i(0, 0), "friendly", src_sp, false)
	econ.register_depot("dst_man", Vector2i(1, 0), "friendly", dst_sp, true)

	var delivered_events: Array[Dictionary] = []
	econ.convoy_delivered.connect(func(ev: Dictionary) -> void: delivered_events.append(ev))
	var cid_inst: String = econ.dispatch_convoy("src_man", "dst_man", "friendly", {"soldier_supplies": 6, "ammo_rifle": 4}, {"bmats": 200}, 1000.0, 10.0)
	econ.tick(100.0)
	t.check(delivered_events.size() == 1 and String(delivered_events[0]["id"]) == cid_inst, "SignalManifest: convoy_delivered emitted once on arrival")
	var ev_inst: Dictionary = delivered_events[0]
	t.check((ev_inst["delivered_crates"] as Dictionary) == {"soldier_supplies": 6, "ammo_rifle": 4}, "SignalManifest: delivered_crates matches exact manifest")
	t.check((ev_inst["delivered_materials"] as Dictionary) == {"bmats": 200}, "SignalManifest: delivered_materials matches exact manifest")
	t.check((ev_inst["crates"] as Dictionary) == {"soldier_supplies": 6, "ammo_rifle": 4} and (ev_inst["materials"] as Dictionary) == {"bmats": 200}, "SignalManifest: emitted crates/materials carry delivered manifest, never empty dicts")

	# 5. Full-depot multi-tick partial unload recovery (including JSON save/load mid-unload) + cumulative manifest.
	var tight_dst := Stockpile.new("tight_dst", 5)
	tight_dst.add_crates("bandage", 3) # 2 free crate slots remaining
	econ.register_depot("tight_dst", Vector2i(2, 0), "friendly", tight_dst, true)
	delivered_events.clear()

	var cid_part: String = econ.dispatch_convoy("src_man", "tight_dst", "friendly", {"ammo_rifle": 6}, {"bmats": 150}, 100.0, 10.0)
	econ.tick(10.0)
	t.check(delivered_events.is_empty() and econ.convoys.has(cid_part), "PartialUnload: convoy holds at full depot until all crates unload")
	t.check(tight_dst.get_material("bmats") == 150 and tight_dst.get_crates("ammo_rifle") == 2 and tight_dst.total_crates() == 5, "PartialUnload: unloads 150 bmats + 2 crates into 2 free slots")
	t.check((econ.convoys[cid_part]["crates"] as Dictionary) == {"ammo_rifle": 4} and (econ.convoys[cid_part]["delivered_crates"] as Dictionary) == {"ammo_rifle": 2}, "PartialUnload: tracks 4 remaining and 2 delivered crates accurately")

	# Save and reload mid-partial-unload to prove delivered_crates/delivered_materials persist.
	var mid_json: String = JSON.stringify(econ.serialize())
	var econ_reloaded := LogisticsEconomy.new()
	econ_reloaded.deserialize(JSON.parse_string(mid_json) as Dictionary)
	var reloaded_events: Array[Dictionary] = []
	econ_reloaded.convoy_delivered.connect(func(ev: Dictionary) -> void: reloaded_events.append(ev))
	var tight_dst2: Stockpile = econ_reloaded.depots["tight_dst"]["stockpile"]

	# Free 2 slots -> unloads 2 more crates (total delivered = 4, remaining = 2).
	tight_dst2.unbox_crates("bandage", 2)
	econ_reloaded.tick(1.0)
	t.check(reloaded_events.is_empty() and tight_dst2.get_crates("ammo_rifle") == 4, "PartialUnload: second partial unload delivers 2 more crates (2 -> 4)")
	t.check((econ_reloaded.convoys[cid_part]["delivered_crates"] as Dictionary) == {"ammo_rifle": 4}, "PartialUnload: cumulative delivered_crates reaches 4")

	# Free 3 slots -> unloads final 2 crates (total delivered = 6, convoy finishes!).
	tight_dst2.unbox_crates("bandage", 1)
	tight_dst2.unbox_crates("ammo_rifle", 2)
	econ_reloaded.tick(1.0)
	t.check(not econ_reloaded.convoys.has(cid_part) and reloaded_events.size() == 1, "PartialUnload: convoy finishes and emits convoy_delivered once all overflow clears")
	var ev_part: Dictionary = reloaded_events[0]
	t.check((ev_part["delivered_crates"] as Dictionary) == {"ammo_rifle": 6} and (ev_part["delivered_materials"] as Dictionary) == {"bmats": 150}, "PartialUnload: cumulative delivered manifest matches exact 6 crates & 150 bmats")
	t.check((ev_part["crates"] as Dictionary) == {"ammo_rifle": 6} and (ev_part["materials"] as Dictionary) == {"bmats": 150}, "PartialUnload: emitted crates/materials match cumulative delivered manifest")
	t.check(tight_dst2.get_crates("ammo_rifle") == 4 and tight_dst2.get_unboxed("ammo_rifle") == 80, "PartialUnload: exact mass conservation (4 sealed + 2*40 unboxed == 6 crates)")

	# 6. Full-stockpile factory partial unload recovery.
	var econ_f := LogisticsEconomy.new()
	var tight_fac_sp := Stockpile.new("tight_fac", 2)
	tight_fac_sp.add_material("bmats", 600)
	econ_f.register_factory("tight_fac", Vector2i.ZERO, false, tight_fac_sp)
	var fac_done: Array[Dictionary] = []
	econ_f.production_completed.connect(func(ev: Dictionary) -> void: fac_done.append(ev))
	econ_f.queue_production("tight_fac", "bolt_rifle", 4, "friendly") # 4 * 70.0 = 280.0 s
	econ_f.tick(280.0)
	var blocked_q: Array = (econ_f.factories["tight_fac"]["queues_by_line"] as Dictionary)["small_arms"]
	t.check(fac_done.is_empty() and tight_fac_sp.get_crates("bolt_rifle") == 2 and bool((blocked_q[0] as Dictionary)["blocked_full"]), "FactoryPartial: delivers 2/4 crates and flags blocked_full when stockpile full")
	tight_fac_sp.unbox_crates("bolt_rifle", 2)
	econ_f.tick(0.1)
	t.check(fac_done.size() == 1 and tight_fac_sp.get_crates("bolt_rifle") == 2 and tight_fac_sp.get_unboxed("bolt_rifle") == 40 and blocked_q.is_empty(), "FactoryPartial: recovers and finishes remaining 2 crates once space frees")
