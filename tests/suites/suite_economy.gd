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


func _test_item_catalog_integrity(t: SceneTree) -> void:
	t.check(ItemCatalog.RAW_RESOURCES.size() == 5, "Catalog: exactly 5 raw resources")
	for raw_id in ["salvage", "components", "sulfur", "crude_oil", "coal"]:
		t.check(ItemCatalog.has_raw(raw_id), "Catalog: raw resource present: " + raw_id)

	t.check(ItemCatalog.MATERIALS.size() == 7, "Catalog: exactly 7 refined materials")
	for mat_id in ["bmats", "rmats", "emats", "hemats", "concrete", "diesel", "petrol"]:
		t.check(ItemCatalog.has_material(mat_id), "Catalog: material present: " + mat_id)

	t.check(ItemCatalog.REFINERY_RECIPES.size() == 8, "Catalog: exactly 8 refinery conversion recipes")
	t.check(ItemCatalog.ITEMS.size() >= 38, "Catalog: at least 38 equipable/supply items (%d)" % ItemCatalog.ITEMS.size())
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
	t.check(int((pull3["pulled"] as Dictionary).get("bandage", 0)) == 6, "Armory: scarce fob still issues 6 bandages")
	t.check((pull3["missing"] as Dictionary).size() == req.size() - 1, "Armory: scarce fob reports all missing kit items")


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

	t.check(sp1_hub.get_material("bmats") == sp2_hub.get_material("bmats"), "Roundtrip: hub bmats match (%d == %d)" % [sp1_hub.get_material("bmats"), sp2_hub.get_material("bmats")])
	t.check(sp1_hub.get_material("rmats") == sp2_hub.get_material("rmats"), "Roundtrip: hub rmats match (%d == %d)" % [sp1_hub.get_material("rmats"), sp2_hub.get_material("rmats")])
	t.check(sp1_hub.get_crates("bolt_rifle") == 5 and sp2_hub.get_crates("bolt_rifle") == 5, "Roundtrip: MPF bolt_rifle crates complete identically (5)")
	t.check(sp1_fob.get_crates("soldier_supplies") == 6 and sp2_fob.get_crates("soldier_supplies") == 6, "Roundtrip: convoy crates arrive identically (6)")
	t.check(sp1_fob.get_material("bmats") == 100 and sp2_fob.get_material("bmats") == 100, "Roundtrip: convoy materials arrive identically (100)")
	t.check(sp2_fob.get_unboxed("bandage") == 12, "Roundtrip: unboxed Armory items survive save/load")
	t.check(int(econ1.resource_fields["comp_1"]["remaining"]) == int(econ2.resource_fields["comp_1"]["remaining"]), "Roundtrip: regenerating resource field state matches identically")
	t.check(econ1.pop_completed_vehicles().size() == 1 and econ2.pop_completed_vehicles().size() == 1, "Roundtrip: queued vehicle completes identically after reload")
	t.check(econ2.convoys.is_empty() and (econ2.refineries["hub_ref"]["queues"] as Array).is_empty(), "Roundtrip: all active queues and convoys drain cleanly")
