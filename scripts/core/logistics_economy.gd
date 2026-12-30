class_name LogisticsEconomy
extends RefCounted
## Authoritative Foxhole Resource-to-Armory Economy & Logistics Core (A4, D4, D10, D11, D21).
## Simulates regenerating resource fields, timed refinery queues, normal & MPF factory crate lines,
## vehicle assembly garages, standing-order convoy dispatch, and ambush interdiction.
## Strictly inside scripts/core/ (depends only on ItemCatalog, Stockpile, HexMath).

signal refine_completed(order: Dictionary)
signal production_completed(order: Dictionary)
signal vehicle_completed(vehicle_record: Dictionary)
signal convoy_dispatched(convoy: Dictionary)
signal convoy_delivered(convoy: Dictionary)
signal convoy_interdicted(event: Dictionary)

const MPF_MIN_DISCOUNT_CRATES: int = 3
const MPF_MAX_CRATES: int = 9
const MAX_AUTO_DISPATCH_PER_PAIR: int = 16
const TIME_EPSILON: float = 1e-6

var sim_time_sec: float = 0.0
var resource_fields: Dictionary = {} ## field_id -> Dictionary
var refineries: Dictionary = {} ## refinery_id -> Dictionary
var factories: Dictionary = {} ## factory_id -> Dictionary
var garages: Dictionary = {} ## garage_id -> Dictionary
var depots: Dictionary = {} ## depot_id -> Dictionary
var convoys: Dictionary = {} ## convoy_id -> Dictionary
var completed_vehicles: Array[Dictionary] = []

var _next_seq: int = 1


# ==============================================================================
# Resource Fields
# ==============================================================================

func register_field(id: String, hex_coord: Vector2i, pos: Vector3, resource_id: String, max_yield: int, regen_per_min: float) -> Dictionary:
	if id.is_empty() or not ItemCatalog.has_raw(resource_id):
		return {}
	var capped_max: int = maxi(1, max_yield)
	var field: Dictionary = {
		"id": id,
		"hex_coord": hex_coord,
		"pos": pos,
		"resource_id": resource_id,
		"max_yield": capped_max,
		"remaining": capped_max,
		"regen_per_min": maxf(0.0, regen_per_min),
		"regen_accum": 0.0,
	}
	resource_fields[id] = field
	return field


func harvest(field_id: String, amount: int) -> int:
	if amount <= 0 or not resource_fields.has(field_id):
		return 0
	var field: Dictionary = resource_fields[field_id]
	var rem: int = int(field["remaining"])
	var taken: int = mini(rem, amount)
	if taken <= 0:
		return 0
	field["remaining"] = rem - taken
	return taken


# ==============================================================================
# Refineries
# ==============================================================================

func register_refinery(id: String, hex_coord: Vector2i, stockpile: Stockpile) -> Dictionary:
	if id.is_empty() or stockpile == null:
		return {}
	var ref: Dictionary = {
		"id": id,
		"hex_coord": hex_coord,
		"stockpile": stockpile,
		"queues": [],
	}
	refineries[id] = ref
	return ref


## Pulls raw resource from the refinery stockpile, queues timed conversion at exact
## ItemCatalog.REFINERY_RECIPES rates, and deposits finished materials incrementally as units complete.
func queue_refine(refinery_id: String, recipe_id: String, raw_amount: int, faction: String) -> Dictionary:
	if not refineries.has(refinery_id):
		return {"ok": false, "error": "Unknown refinery: %s" % refinery_id}
	var recipe: Dictionary = ItemCatalog.get_recipe(recipe_id)
	if recipe.is_empty():
		return {"ok": false, "error": "Unknown refinery recipe: %s" % recipe_id}
	if raw_amount <= 0:
		return {"ok": false, "error": "Raw amount must be positive"}

	var ref: Dictionary = refineries[refinery_id]
	var sp: Stockpile = ref["stockpile"]
	var input_id: String = String(recipe["input_id"])
	var output_id: String = String(recipe["output_id"])
	var input_ratio: int = int(recipe["input_ratio"])
	var output_ratio: int = int(recipe["output_ratio"])
	var sec_per_unit: float = float(recipe["sec_per_unit"])

	var avail: int = sp.get_raw(input_id)
	var usable_raw: int = mini(raw_amount, avail)
	var batches: int = _idiv(usable_raw, input_ratio)
	if batches <= 0:
		return {
			"ok": false,
			"error": "Insufficient %s in refinery stockpile (need at least %d, have %d)" % [input_id, input_ratio, avail],
		}

	var raw_consumed: int = batches * input_ratio
	var units_total: int = batches * output_ratio
	sp.take_raw(input_id, raw_consumed)

	var order_id: String = _next_id("ref")
	var total_sec: float = float(units_total) * sec_per_unit
	var order: Dictionary = {
		"order_id": order_id,
		"refinery_id": refinery_id,
		"recipe_id": String(recipe["id"]),
		"input_id": input_id,
		"output_id": output_id,
		"faction": faction,
		"raw_consumed": raw_consumed,
		"units_total": units_total,
		"units_completed": 0,
		"sec_per_unit": sec_per_unit,
		"progress_sec": 0.0,
		"total_sec": total_sec,
	}
	(ref["queues"] as Array).append(order)

	return {
		"ok": true,
		"order_id": order_id,
		"recipe_id": String(recipe["id"]),
		"input_id": input_id,
		"output_id": output_id,
		"raw_consumed": raw_consumed,
		"units_total": units_total,
		"total_sec": total_sec,
	}


# ==============================================================================
# Factories, Mass Production Factories (MPF) & Vehicle Garages
# ==============================================================================

func register_factory(id: String, hex_coord: Vector2i, is_mpf: bool, stockpile: Stockpile) -> Dictionary:
	if id.is_empty() or stockpile == null:
		return {}
	var fac: Dictionary = {
		"id": id,
		"hex_coord": hex_coord,
		"is_mpf": is_mpf,
		"stockpile": stockpile,
		"queues_by_line": {},
		"vehicle_queue": [],
	}
	factories[id] = fac
	return fac


func register_garage(id: String, hex_coord: Vector2i, stockpile: Stockpile) -> Dictionary:
	if id.is_empty() or stockpile == null:
		return {}
	var gar: Dictionary = {
		"id": id,
		"hex_coord": hex_coord,
		"stockpile": stockpile,
		"vehicle_queue": [],
	}
	garages[id] = gar
	return gar


## Foxhole-style MPF bulk discount: 10% at 3 crates linearly up to 30% at 9 crates (crate_count / 30.0).
static func mpf_discount_rate(crate_count: int) -> float:
	if crate_count < MPF_MIN_DISCOUNT_CRATES:
		return 0.0
	var clamped: int = mini(crate_count, MPF_MAX_CRATES)
	return float(clamped) / 30.0


## Computes total material cost for manufacturing `crate_count` crates of `item_id`.
static func compute_production_cost(item_id: String, crate_count: int, is_mpf: bool) -> Dictionary:
	var item: Dictionary = ItemCatalog.get_item(item_id)
	if item.is_empty() or crate_count <= 0:
		return {}
	var discount: float = mpf_discount_rate(crate_count) if is_mpf else 0.0
	var base_cost: Dictionary = item.get("craft_cost", {})
	var out: Dictionary = {}
	for key in base_cost.keys():
		var mat_id: String = String(key)
		var per_crate: int = int(base_cost[key])
		if per_crate <= 0:
			continue
		var gross: int = per_crate * crate_count
		var net: int = maxi(1, roundi(float(gross) * (1.0 - discount)))
		out[mat_id] = net
	return out


func queue_production(factory_id: String, item_id: String, crate_count: int, faction: String) -> Dictionary:
	if not factories.has(factory_id):
		return {"ok": false, "error": "Unknown factory: %s" % factory_id}
	var item: Dictionary = ItemCatalog.get_item(item_id)
	if item.is_empty():
		return {"ok": false, "error": "Unknown catalog item: %s" % item_id}
	if crate_count <= 0:
		return {"ok": false, "error": "Crate count must be at least 1"}

	var fac: Dictionary = factories[factory_id]
	var is_mpf: bool = bool(fac["is_mpf"])
	if is_mpf and crate_count > MPF_MAX_CRATES:
		return {"ok": false, "error": "MPF orders allow at most %d crates per queue" % MPF_MAX_CRATES}

	var sp: Stockpile = fac["stockpile"]
	var cost: Dictionary = compute_production_cost(item_id, crate_count, is_mpf)
	if not sp.spend(cost):
		return {"ok": false, "error": "Insufficient materials in factory stockpile", "cost": cost}

	var line: String = String(item["factory_line"])
	var total_sec: float = float(item["craft_sec"]) * float(crate_count)
	var discount: float = mpf_discount_rate(crate_count) if is_mpf else 0.0
	var order_id: String = _next_id("fac")

	var order: Dictionary = {
		"order_id": order_id,
		"factory_id": factory_id,
		"item_id": item_id,
		"factory_line": line,
		"faction": faction,
		"crate_count": crate_count,
		"crates_delivered": 0,
		"is_mpf": is_mpf,
		"discount_rate": discount,
		"cost_paid": cost.duplicate(true),
		"progress_sec": 0.0,
		"total_sec": total_sec,
		"blocked_full": false,
	}
	var lines_map: Dictionary = fac["queues_by_line"]
	if not lines_map.has(line):
		lines_map[line] = []
	(lines_map[line] as Array).append(order)

	return {
		"ok": true,
		"order_id": order_id,
		"item_id": item_id,
		"factory_line": line,
		"crate_count": crate_count,
		"cost": cost,
		"discount_rate": discount,
		"total_sec": total_sec,
	}


func queue_vehicle(garage_id: String, vehicle_id: String, faction: String) -> Dictionary:
	var facility: Dictionary = {}
	if garages.has(garage_id):
		facility = garages[garage_id]
	elif factories.has(garage_id):
		facility = factories[garage_id]
	else:
		return {"ok": false, "error": "Unknown vehicle garage: %s" % garage_id}

	var bp: Dictionary = ItemCatalog.get_vehicle(vehicle_id)
	if bp.is_empty():
		return {"ok": false, "error": "Unknown vehicle blueprint: %s" % vehicle_id}

	var sp: Stockpile = facility["stockpile"]
	var cost: Dictionary = (bp.get("craft_cost", {}) as Dictionary).duplicate(true)
	if not sp.spend(cost):
		return {"ok": false, "error": "Insufficient materials for vehicle assembly", "cost": cost}

	var order_id: String = _next_id("veh")
	var total_sec: float = float(bp["craft_sec"])
	var order: Dictionary = {
		"order_id": order_id,
		"garage_id": garage_id,
		"vehicle_id": vehicle_id,
		"faction": faction,
		"cost_paid": cost.duplicate(true),
		"progress_sec": 0.0,
		"total_sec": total_sec,
	}
	(facility["vehicle_queue"] as Array).append(order)

	return {
		"ok": true,
		"order_id": order_id,
		"vehicle_id": vehicle_id,
		"cost": cost,
		"total_sec": total_sec,
	}


## Drains and returns all vehicle records assembled since the last pop.
func pop_completed_vehicles() -> Array[Dictionary]:
	var out: Array[Dictionary] = completed_vehicles.duplicate(true)
	completed_vehicles.clear()
	return out


# ==============================================================================
# Depots & Standing-Order Convoy Dispatch
# ==============================================================================

func register_depot(id: String, hex_coord: Vector2i, faction: String, stockpile: Stockpile, is_frontline: bool) -> Dictionary:
	if id.is_empty() or stockpile == null:
		return {}
	var dep: Dictionary = {
		"id": id,
		"hex_coord": hex_coord,
		"faction": faction,
		"stockpile": stockpile,
		"is_frontline": is_frontline,
	}
	depots[id] = dep
	return dep


## Atomically deducts available crates & materials from `from_id` and dispatches an in-transit convoy
## to `to_id`. Returns the new convoy_id, or "" if invalid or nothing could be loaded.
func dispatch_convoy(from_id: String, to_id: String, faction: String, payload_crates: Dictionary, payload_materials: Dictionary, distance_m: float, speed_mps: float) -> String:
	if from_id == to_id or distance_m < 0.0 or speed_mps <= 0.0:
		return ""
	var from_sp: Stockpile = _get_stockpile(from_id)
	var to_sp: Stockpile = _get_stockpile(to_id)
	if from_sp == null or to_sp == null:
		return ""

	var actual_crates: Dictionary = {}
	for key in payload_crates.keys():
		var item_id: String = String(key)
		var want: int = int(payload_crates[key])
		var taken: int = from_sp.take_crates(item_id, want)
		if taken > 0:
			actual_crates[item_id] = taken

	var actual_materials: Dictionary = {}
	for key in payload_materials.keys():
		var mat_id: String = String(key)
		var want: int = int(payload_materials[key])
		var taken: int = from_sp.take_material(mat_id, want)
		if taken > 0:
			actual_materials[mat_id] = taken

	if actual_crates.is_empty() and actual_materials.is_empty():
		return ""

	var convoy_id: String = _next_id("cnv")
	var convoy: Dictionary = {
		"id": convoy_id,
		"from_id": from_id,
		"to_id": to_id,
		"faction": faction,
		"crates": actual_crates,
		"materials": actual_materials,
		"distance_m": distance_m,
		"traveled_m": 0.0,
		"speed_mps": speed_mps,
		"hp": 100.0,
		"max_hp": 100.0,
		"status": "in_transit",
	}
	convoys[convoy_id] = convoy
	convoy_dispatched.emit(convoy.duplicate(true))
	return convoy_id


## Applies ambush/interdiction damage to an active convoy. Lost cargo is permanently destroyed
## (never duplicated or refunded). If HP reaches 0, the convoy and all remaining cargo are destroyed.
func interdict_convoy(convoy_id: String, damage: float) -> Dictionary:
	if not convoys.has(convoy_id):
		return {"ok": false, "destroyed": false, "remaining_hp": 0.0, "lost_crates": {}, "lost_materials": {}}
	var c: Dictionary = convoys[convoy_id]
	if String(c["status"]) != "in_transit":
		return {"ok": false, "destroyed": false, "remaining_hp": float(c["hp"]), "lost_crates": {}, "lost_materials": {}}

	var dmg: float = maxf(0.0, damage)
	var max_hp: float = maxf(1.0, float(c["max_hp"]))
	var new_hp: float = maxf(0.0, float(c["hp"]) - dmg)
	c["hp"] = new_hp

	var lost_crates: Dictionary = {}
	var lost_materials: Dictionary = {}
	var destroyed: bool = new_hp <= 0.0

	if destroyed:
		lost_crates = (c["crates"] as Dictionary).duplicate(true)
		lost_materials = (c["materials"] as Dictionary).duplicate(true)
		c["crates"] = {}
		c["materials"] = {}
		c["status"] = "destroyed"
		convoys.erase(convoy_id)
	elif dmg > 0.0:
		var loss_ratio: float = clampf(dmg / max_hp, 0.0, 1.0)
		lost_crates = _apply_cargo_loss(c["crates"], loss_ratio)
		lost_materials = _apply_cargo_loss(c["materials"], loss_ratio)

	var ev: Dictionary = {
		"ok": true,
		"convoy_id": convoy_id,
		"destroyed": destroyed,
		"remaining_hp": new_hp,
		"lost_crates": lost_crates,
		"lost_materials": lost_materials,
	}
	convoy_interdicted.emit(ev.duplicate(true))
	return ev


## Scans all frontline depots of `faction` for Stockpile.deficits(), matches available backline
## supply (accounting for cargo already in transit and backline reserves), and dispatches convoys.
func auto_dispatch_standing_orders(
	faction: String,
	hex_distance_m: float = 2000.0,
	truck_speed_mps: float = 14.5,
	max_crates_per_truck: int = 15,
	max_materials_per_truck: int = 1500
) -> Array[String]:
	var dispatched: Array[String] = []
	var frontline_ids: Array[String] = []
	var backline_ids: Array[String] = []

	var sorted_depot_ids: Array[String] = []
	for key in depots.keys():
		sorted_depot_ids.append(String(key))
	sorted_depot_ids.sort()

	for dep_id in sorted_depot_ids:
		var dep: Dictionary = depots[dep_id]
		if String(dep["faction"]) != faction:
			continue
		if bool(dep["is_frontline"]):
			frontline_ids.append(dep_id)
		else:
			backline_ids.append(dep_id)

	if frontline_ids.is_empty() or backline_ids.is_empty():
		return dispatched

	# Tally cargo already in transit to each destination so we do not double-dispatch.
	var transit_crates: Dictionary = {} # dest_id -> {item_id: int}
	var transit_mats: Dictionary = {} # dest_id -> {mat_id: int}
	var transit_total_crates: Dictionary = {} # dest_id -> int
	for cid in convoys.keys():
		var c: Dictionary = convoys[cid]
		if String(c["faction"]) != faction or String(c["status"]) != "in_transit":
			continue
		var dest_id: String = String(c["to_id"])
		if not transit_crates.has(dest_id):
			transit_crates[dest_id] = {}
		if not transit_mats.has(dest_id):
			transit_mats[dest_id] = {}
		for ik in (c["crates"] as Dictionary).keys():
			var item_id: String = String(ik)
			var qty: int = int(c["crates"][ik])
			transit_crates[dest_id][item_id] = int(transit_crates[dest_id].get(item_id, 0)) + qty
			transit_total_crates[dest_id] = int(transit_total_crates.get(dest_id, 0)) + qty
		for mk in (c["materials"] as Dictionary).keys():
			var mat_id: String = String(mk)
			var qty: int = int(c["materials"][mk])
			transit_mats[dest_id][mat_id] = int(transit_mats[dest_id].get(mat_id, 0)) + qty

	for dest_id in frontline_ids:
		var dest: Dictionary = depots[dest_id]
		var dest_sp: Stockpile = dest["stockpile"]
		var defs: Dictionary = dest_sp.deficits()
		if defs.is_empty():
			continue

		# Sort backline depots by hex distance to this frontline depot.
		var dest_hex: Vector2i = dest["hex_coord"]
		var ranked_sources: Array[Dictionary] = []
		for src_id in backline_ids:
			var src: Dictionary = depots[src_id]
			var hops: int = HexMath.distance(src["hex_coord"] as Vector2i, dest_hex)
			ranked_sources.append({"id": src_id, "hops": hops})
		ranked_sources.sort_custom(_compare_source_distance)

		if not transit_crates.has(dest_id):
			transit_crates[dest_id] = {}
		if not transit_mats.has(dest_id):
			transit_mats[dest_id] = {}

		for src_entry in ranked_sources:
			var src_id: String = String(src_entry["id"])
			var src_sp: Stockpile = depots[src_id]["stockpile"]
			var hops: int = maxi(1, int(src_entry["hops"]))
			var dist_m: float = float(hops) * hex_distance_m

			for _trip in range(MAX_AUTO_DISPATCH_PER_PAIR):
				var payload_c: Dictionary = {}
				var payload_m: Dictionary = {}
				var truck_crates_used: int = 0
				var truck_mats_used: int = 0
				var dest_free_crates: int = maxi(0, dest_sp.free_crate_capacity() - int(transit_total_crates.get(dest_id, 0)))

				for key in defs.keys():
					var id: String = String(key)
					var info: Dictionary = defs[key]
					var kind: String = String(info["kind"])
					var raw_needed: int = int(info["needed"])

					if kind == "crate":
						var already: int = int(transit_crates[dest_id].get(id, 0))
						var rem_need: int = raw_needed - already
						if rem_need <= 0:
							continue
						var truck_room: int = mini(max_crates_per_truck - truck_crates_used, dest_free_crates - truck_crates_used)
						if truck_room <= 0:
							continue
						var reserve: int = int((src_sp.standing_orders.get(id, {}) as Dictionary).get("min", 0))
						var avail: int = maxi(0, src_sp.get_crates(id) - reserve)
						var take_qty: int = mini(rem_need, mini(avail, truck_room))
						if take_qty > 0:
							payload_c[id] = take_qty
							truck_crates_used += take_qty
					elif kind == "material":
						var already: int = int(transit_mats[dest_id].get(id, 0))
						var rem_need: int = raw_needed - already
						if rem_need <= 0:
							continue
						var mat_room: int = max_materials_per_truck - truck_mats_used
						if mat_room <= 0:
							continue
						var reserve: int = int((src_sp.standing_orders.get(id, {}) as Dictionary).get("min", 0))
						var avail: int = maxi(0, src_sp.get_material(id) - reserve)
						var take_qty: int = mini(rem_need, mini(avail, mat_room))
						if take_qty > 0:
							payload_m[id] = take_qty
							truck_mats_used += take_qty

				if payload_c.is_empty() and payload_m.is_empty():
					break

				var cid: String = dispatch_convoy(src_id, dest_id, faction, payload_c, payload_m, dist_m, truck_speed_mps)
				if cid.is_empty():
					break
				dispatched.append(cid)
				for ik in payload_c.keys():
					var item_id: String = String(ik)
					var qty: int = int(payload_c[ik])
					transit_crates[dest_id][item_id] = int(transit_crates[dest_id].get(item_id, 0)) + qty
					transit_total_crates[dest_id] = int(transit_total_crates.get(dest_id, 0)) + qty
				for mk in payload_m.keys():
					var mat_id: String = String(mk)
					var qty: int = int(payload_m[mk])
					transit_mats[dest_id][mat_id] = int(transit_mats[dest_id].get(mat_id, 0)) + qty

	return dispatched


# ==============================================================================
# Simulation Tick (scaled by delta * GameState.time_speed per D4)
# ==============================================================================

func tick(dt_sim: float) -> void:
	if dt_sim <= 0.0:
		return
	sim_time_sec += dt_sim
	_tick_fields(dt_sim)
	_tick_refineries(dt_sim)
	_tick_factories(dt_sim)
	_tick_garages(dt_sim)
	_tick_convoys(dt_sim)


func _tick_fields(dt_sim: float) -> void:
	for fid in resource_fields.keys():
		var field: Dictionary = resource_fields[fid]
		var rem: int = int(field["remaining"])
		var cap: int = int(field["max_yield"])
		var rate_min: float = float(field["regen_per_min"])
		if rem >= cap or rate_min <= 0.0:
			continue
		var accum: float = float(field["regen_accum"]) + (rate_min / 60.0) * dt_sim
		var whole: int = floori(accum + TIME_EPSILON)
		if whole > 0:
			var added: int = mini(whole, cap - rem)
			field["remaining"] = rem + added
			accum = maxf(0.0, accum - float(whole))
			if int(field["remaining"]) >= cap:
				accum = 0.0
		field["regen_accum"] = accum


func _tick_refineries(dt_sim: float) -> void:
	for rid in refineries.keys():
		var ref: Dictionary = refineries[rid]
		var sp: Stockpile = ref["stockpile"]
		var queues: Array = ref["queues"]
		var keep: Array = []
		for raw_order in queues:
			var order: Dictionary = raw_order
			var sec_per_unit: float = maxf(0.001, float(order["sec_per_unit"]))
			var total_units: int = int(order["units_total"])
			var done_units: int = int(order["units_completed"])
			var prog: float = float(order["progress_sec"]) + dt_sim
			order["progress_sec"] = prog

			var expected: int = mini(total_units, floori((prog + TIME_EPSILON) / sec_per_unit))
			var newly_done: int = expected - done_units
			if newly_done > 0:
				sp.add_material(String(order["output_id"]), newly_done)
				done_units += newly_done
				order["units_completed"] = done_units

			if done_units >= total_units:
				refine_completed.emit(order.duplicate(true))
			else:
				keep.append(order)
		ref["queues"] = keep


func _tick_factories(dt_sim: float) -> void:
	for fid in factories.keys():
		var fac: Dictionary = factories[fid]
		var sp: Stockpile = fac["stockpile"]
		var lines_map: Dictionary = fac["queues_by_line"]
		for line_key in lines_map.keys():
			var queue: Array = lines_map[line_key]
			var rem_dt: float = dt_sim
			while not queue.is_empty() and rem_dt >= 0.0:
				var order: Dictionary = queue[0]
				var total_sec: float = float(order["total_sec"])
				var prog: float = float(order["progress_sec"])
				var needed: float = maxf(0.0, total_sec - prog)
				if rem_dt + TIME_EPSILON >= needed:
					rem_dt = maxf(0.0, rem_dt - needed)
					order["progress_sec"] = total_sec
					var to_deliver: int = int(order["crate_count"]) - int(order["crates_delivered"])
					if to_deliver > 0:
						var added: int = sp.add_crates(String(order["item_id"]), to_deliver)
						order["crates_delivered"] = int(order["crates_delivered"]) + added
					if int(order["crates_delivered"]) >= int(order["crate_count"]):
						order["blocked_full"] = false
						queue.pop_front()
						production_completed.emit(order.duplicate(true))
						if rem_dt <= 0.0:
							break
					else:
						order["blocked_full"] = true
						break
				else:
					order["progress_sec"] = prog + rem_dt
					break
		_tick_vehicle_queue(fac, dt_sim)


func _tick_garages(dt_sim: float) -> void:
	for gid in garages.keys():
		_tick_vehicle_queue(garages[gid], dt_sim)


func _tick_vehicle_queue(facility: Dictionary, dt_sim: float) -> void:
	var queue: Array = facility["vehicle_queue"]
	var rem_dt: float = dt_sim
	while not queue.is_empty() and rem_dt > 0.0:
		var order: Dictionary = queue[0]
		var total_sec: float = float(order["total_sec"])
		var prog: float = float(order["progress_sec"])
		var needed: float = maxf(0.0, total_sec - prog)
		if rem_dt + TIME_EPSILON >= needed:
			rem_dt = maxf(0.0, rem_dt - needed)
			queue.pop_front()
			var vehicle_id: String = String(order["vehicle_id"])
			var bp: Dictionary = ItemCatalog.get_vehicle(vehicle_id)
			# Fresh rollout starts with 0.0 fuel; crews fuel from diesel/petrol stockpiles (D11).
			var record: Dictionary = {
				"entity_id": _next_id("vinst"),
				"vehicle_id": vehicle_id,
				"garage_id": String(order["garage_id"]),
				"hex_coord": facility["hex_coord"],
				"faction": String(order["faction"]),
				"hp": float(bp.get("hp", 1000.0)),
				"max_hp": float(bp.get("hp", 1000.0)),
				"fuel": 0.0,
				"fuel_cap": float(bp.get("fuel_cap", 0.0)),
				"fuel_type": String(bp.get("fuel_type", "")),
				"cargo_slots": int(bp.get("cargo_slots", 0)),
			}
			completed_vehicles.append(record)
			vehicle_completed.emit(record.duplicate(true))
		else:
			order["progress_sec"] = prog + rem_dt
			break


func _tick_convoys(dt_sim: float) -> void:
	var finished_ids: Array[String] = []
	for cid in convoys.keys():
		var c: Dictionary = convoys[cid]
		if String(c["status"]) != "in_transit":
			continue
		var dist: float = float(c["distance_m"])
		var traveled: float = minf(dist, float(c["traveled_m"]) + float(c["speed_mps"]) * dt_sim)
		c["traveled_m"] = traveled

		if traveled + TIME_EPSILON >= dist:
			var to_sp: Stockpile = _get_stockpile(String(c["to_id"]))
			if to_sp == null:
				continue
			# Deliver materials first (unbounded by crate slots).
			var mats: Dictionary = c["materials"]
			for mk in mats.keys().duplicate():
				var mat_id: String = String(mk)
				var qty: int = int(mats[mk])
				var added: int = to_sp.add_material(mat_id, qty)
				var left: int = qty - added
				if left > 0:
					mats[mat_id] = left
				else:
					mats.erase(mat_id)
			# Deliver crates up to destination capacity; hold overflow rather than losing mass.
			var crt: Dictionary = c["crates"]
			for ik in crt.keys().duplicate():
				var item_id: String = String(ik)
				var qty: int = int(crt[ik])
				var added: int = to_sp.add_crates(item_id, qty)
				var left: int = qty - added
				if left > 0:
					crt[item_id] = left
				else:
					crt.erase(item_id)

			if mats.is_empty() and crt.is_empty():
				c["status"] = "delivered"
				finished_ids.append(String(cid))

	for cid in finished_ids:
		var done_convoy: Dictionary = convoys[cid]
		convoys.erase(cid)
		convoy_delivered.emit(done_convoy.duplicate(true))


# ==============================================================================
# Serialization / Persistence (D10, D20 — 100% JSON/SQLite safe)
# ==============================================================================

func serialize() -> Dictionary:
	var sp_ids: Dictionary = {} # instance_id: int -> ref_key: String
	var sp_store: Dictionary = {} # ref_key: String -> Stockpile dict

	var fields_out: Dictionary = {}
	for fid in resource_fields.keys():
		var f: Dictionary = resource_fields[fid]
		var hc: Vector2i = f["hex_coord"]
		var p: Vector3 = f["pos"]
		fields_out[String(fid)] = {
			"id": String(f["id"]),
			"hex_coord": [hc.x, hc.y],
			"pos": [p.x, p.y, p.z],
			"resource_id": String(f["resource_id"]),
			"max_yield": int(f["max_yield"]),
			"remaining": int(f["remaining"]),
			"regen_per_min": float(f["regen_per_min"]),
			"regen_accum": float(f["regen_accum"]),
		}

	var refs_out: Dictionary = {}
	for rid in refineries.keys():
		var r: Dictionary = refineries[rid]
		var hc: Vector2i = r["hex_coord"]
		var sp_ref: String = _register_stockpile_for_save(r["stockpile"] as Stockpile, sp_ids, sp_store)
		refs_out[String(rid)] = {
			"id": String(r["id"]),
			"hex_coord": [hc.x, hc.y],
			"stockpile_ref": sp_ref,
			"queues": (r["queues"] as Array).duplicate(true),
		}

	var facs_out: Dictionary = {}
	for fid in factories.keys():
		var fac: Dictionary = factories[fid]
		var hc: Vector2i = fac["hex_coord"]
		var sp_ref: String = _register_stockpile_for_save(fac["stockpile"] as Stockpile, sp_ids, sp_store)
		facs_out[String(fid)] = {
			"id": String(fac["id"]),
			"hex_coord": [hc.x, hc.y],
			"is_mpf": bool(fac["is_mpf"]),
			"stockpile_ref": sp_ref,
			"queues_by_line": (fac["queues_by_line"] as Dictionary).duplicate(true),
			"vehicle_queue": (fac["vehicle_queue"] as Array).duplicate(true),
		}

	var gars_out: Dictionary = {}
	for gid in garages.keys():
		var gar: Dictionary = garages[gid]
		var hc: Vector2i = gar["hex_coord"]
		var sp_ref: String = _register_stockpile_for_save(gar["stockpile"] as Stockpile, sp_ids, sp_store)
		gars_out[String(gid)] = {
			"id": String(gar["id"]),
			"hex_coord": [hc.x, hc.y],
			"stockpile_ref": sp_ref,
			"vehicle_queue": (gar["vehicle_queue"] as Array).duplicate(true),
		}

	var deps_out: Dictionary = {}
	for did in depots.keys():
		var dep: Dictionary = depots[did]
		var hc: Vector2i = dep["hex_coord"]
		var sp_ref: String = _register_stockpile_for_save(dep["stockpile"] as Stockpile, sp_ids, sp_store)
		deps_out[String(did)] = {
			"id": String(dep["id"]),
			"hex_coord": [hc.x, hc.y],
			"faction": String(dep["faction"]),
			"is_frontline": bool(dep["is_frontline"]),
			"stockpile_ref": sp_ref,
		}

	var convoys_out: Dictionary = {}
	for cid in convoys.keys():
		convoys_out[String(cid)] = (convoys[cid] as Dictionary).duplicate(true)

	var vehs_out: Array = []
	for v in completed_vehicles:
		var vc: Dictionary = v.duplicate(true)
		var hc: Vector2i = vc["hex_coord"]
		vc["hex_coord"] = [hc.x, hc.y]
		vehs_out.append(vc)

	return {
		"version": 1,
		"sim_time_sec": sim_time_sec,
		"next_seq": _next_seq,
		"stockpiles": sp_store,
		"resource_fields": fields_out,
		"refineries": refs_out,
		"factories": facs_out,
		"garages": gars_out,
		"depots": deps_out,
		"convoys": convoys_out,
		"completed_vehicles": vehs_out,
	}


func deserialize(data: Dictionary) -> void:
	sim_time_sec = float(data.get("sim_time_sec", 0.0))
	_next_seq = maxi(1, int(data.get("next_seq", 1)))
	resource_fields = {}
	refineries = {}
	factories = {}
	garages = {}
	depots = {}
	convoys = {}
	completed_vehicles = []

	var restored_sps: Dictionary = {}
	var sp_store: Dictionary = data.get("stockpiles", {})
	for ref_key in sp_store.keys():
		restored_sps[String(ref_key)] = Stockpile.from_dict(sp_store[ref_key] as Dictionary)

	var fields_in: Dictionary = data.get("resource_fields", {})
	for fid in fields_in.keys():
		var f: Dictionary = fields_in[fid]
		resource_fields[String(fid)] = {
			"id": String(f.get("id", fid)),
			"hex_coord": _parse_vec2i(f.get("hex_coord", [0, 0])),
			"pos": _parse_vec3(f.get("pos", [0.0, 0.0, 0.0])),
			"resource_id": String(f.get("resource_id", "")),
			"max_yield": maxi(1, int(f.get("max_yield", 1))),
			"remaining": maxi(0, int(f.get("remaining", 0))),
			"regen_per_min": maxf(0.0, float(f.get("regen_per_min", 0.0))),
			"regen_accum": maxf(0.0, float(f.get("regen_accum", 0.0))),
		}

	var refs_in: Dictionary = data.get("refineries", {})
	for rid in refs_in.keys():
		var r: Dictionary = refs_in[rid]
		var q_list: Array = []
		for raw_q in (r.get("queues", []) as Array):
			var q: Dictionary = raw_q
			q_list.append({
				"order_id": String(q.get("order_id", "")),
				"refinery_id": String(q.get("refinery_id", rid)),
				"recipe_id": String(q.get("recipe_id", "")),
				"input_id": String(q.get("input_id", "")),
				"output_id": String(q.get("output_id", "")),
				"faction": String(q.get("faction", "")),
				"raw_consumed": int(q.get("raw_consumed", 0)),
				"units_total": int(q.get("units_total", 0)),
				"units_completed": int(q.get("units_completed", 0)),
				"sec_per_unit": float(q.get("sec_per_unit", 1.0)),
				"progress_sec": float(q.get("progress_sec", 0.0)),
				"total_sec": float(q.get("total_sec", 0.0)),
			})
		refineries[String(rid)] = {
			"id": String(r.get("id", rid)),
			"hex_coord": _parse_vec2i(r.get("hex_coord", [0, 0])),
			"stockpile": _resolve_stockpile_on_load(r, restored_sps),
			"queues": q_list,
		}

	var facs_in: Dictionary = data.get("factories", {})
	for fid in facs_in.keys():
		var fac: Dictionary = facs_in[fid]
		var lines_out: Dictionary = {}
		var lines_in: Dictionary = fac.get("queues_by_line", {})
		for lk in lines_in.keys():
			var line_arr: Array = []
			for raw_o in (lines_in[lk] as Array):
				var o: Dictionary = raw_o
				line_arr.append({
					"order_id": String(o.get("order_id", "")),
					"factory_id": String(o.get("factory_id", fid)),
					"item_id": String(o.get("item_id", "")),
					"factory_line": String(o.get("factory_line", lk)),
					"faction": String(o.get("faction", "")),
					"crate_count": int(o.get("crate_count", 0)),
					"crates_delivered": int(o.get("crates_delivered", 0)),
					"is_mpf": bool(o.get("is_mpf", false)),
					"discount_rate": float(o.get("discount_rate", 0.0)),
					"cost_paid": _cast_int_dict(o.get("cost_paid", {}) as Dictionary),
					"progress_sec": float(o.get("progress_sec", 0.0)),
					"total_sec": float(o.get("total_sec", 0.0)),
					"blocked_full": bool(o.get("blocked_full", false)),
				})
			lines_out[String(lk)] = line_arr
		factories[String(fid)] = {
			"id": String(fac.get("id", fid)),
			"hex_coord": _parse_vec2i(fac.get("hex_coord", [0, 0])),
			"is_mpf": bool(fac.get("is_mpf", false)),
			"stockpile": _resolve_stockpile_on_load(fac, restored_sps),
			"queues_by_line": lines_out,
			"vehicle_queue": _deserialize_vehicle_queue(fac.get("vehicle_queue", []) as Array),
		}

	var gars_in: Dictionary = data.get("garages", {})
	for gid in gars_in.keys():
		var gar: Dictionary = gars_in[gid]
		garages[String(gid)] = {
			"id": String(gar.get("id", gid)),
			"hex_coord": _parse_vec2i(gar.get("hex_coord", [0, 0])),
			"stockpile": _resolve_stockpile_on_load(gar, restored_sps),
			"vehicle_queue": _deserialize_vehicle_queue(gar.get("vehicle_queue", []) as Array),
		}

	var deps_in: Dictionary = data.get("depots", {})
	for did in deps_in.keys():
		var dep: Dictionary = deps_in[did]
		depots[String(did)] = {
			"id": String(dep.get("id", did)),
			"hex_coord": _parse_vec2i(dep.get("hex_coord", [0, 0])),
			"faction": String(dep.get("faction", "")),
			"is_frontline": bool(dep.get("is_frontline", false)),
			"stockpile": _resolve_stockpile_on_load(dep, restored_sps),
		}

	var convoys_in: Dictionary = data.get("convoys", {})
	for cid in convoys_in.keys():
		var c: Dictionary = convoys_in[cid]
		convoys[String(cid)] = {
			"id": String(c.get("id", cid)),
			"from_id": String(c.get("from_id", "")),
			"to_id": String(c.get("to_id", "")),
			"faction": String(c.get("faction", "")),
			"crates": _cast_int_dict(c.get("crates", {}) as Dictionary),
			"materials": _cast_int_dict(c.get("materials", {}) as Dictionary),
			"distance_m": float(c.get("distance_m", 0.0)),
			"traveled_m": float(c.get("traveled_m", 0.0)),
			"speed_mps": maxf(0.1, float(c.get("speed_mps", 10.0))),
			"hp": float(c.get("hp", 100.0)),
			"max_hp": maxf(1.0, float(c.get("max_hp", 100.0))),
			"status": String(c.get("status", "in_transit")),
		}

	var vehs_in: Array = data.get("completed_vehicles", [])
	for raw_v in vehs_in:
		var v: Dictionary = raw_v
		completed_vehicles.append({
			"entity_id": String(v.get("entity_id", "")),
			"vehicle_id": String(v.get("vehicle_id", "")),
			"garage_id": String(v.get("garage_id", "")),
			"hex_coord": _parse_vec2i(v.get("hex_coord", [0, 0])),
			"faction": String(v.get("faction", "")),
			"hp": float(v.get("hp", 1000.0)),
			"max_hp": float(v.get("max_hp", 1000.0)),
			"fuel": float(v.get("fuel", 0.0)),
			"fuel_cap": float(v.get("fuel_cap", 0.0)),
			"fuel_type": String(v.get("fuel_type", "")),
			"cargo_slots": int(v.get("cargo_slots", 0)),
		})


# ==============================================================================
# Internal Helpers
# ==============================================================================

func _next_id(prefix: String) -> String:
	var out: String = "%s_%d" % [prefix, _next_seq]
	_next_seq += 1
	return out


func _get_stockpile(facility_id: String) -> Stockpile:
	if depots.has(facility_id):
		return depots[facility_id]["stockpile"] as Stockpile
	if factories.has(facility_id):
		return factories[facility_id]["stockpile"] as Stockpile
	if refineries.has(facility_id):
		return refineries[facility_id]["stockpile"] as Stockpile
	if garages.has(facility_id):
		return garages[facility_id]["stockpile"] as Stockpile
	return null


static func _apply_cargo_loss(cargo: Dictionary, loss_ratio: float) -> Dictionary:
	var lost: Dictionary = {}
	for key in cargo.keys().duplicate():
		var id: String = String(key)
		var qty: int = int(cargo[key])
		var drop: int = mini(qty, floori(float(qty) * loss_ratio))
		if drop > 0:
			lost[id] = drop
			var remain: int = qty - drop
			if remain > 0:
				cargo[id] = remain
			else:
				cargo.erase(id)
	return lost


static func _compare_source_distance(a: Dictionary, b: Dictionary) -> bool:
	var ha: int = int(a["hops"])
	var hb: int = int(b["hops"])
	if ha != hb:
		return ha < hb
	return String(a["id"]) < String(b["id"])


static func _register_stockpile_for_save(sp: Stockpile, sp_ids: Dictionary, sp_store: Dictionary) -> String:
	var iid: int = sp.get_instance_id()
	if sp_ids.has(iid):
		return String(sp_ids[iid])
	var ref_key: String = "sp_%d" % sp_ids.size()
	sp_ids[iid] = ref_key
	sp_store[ref_key] = sp.serialize()
	return ref_key


static func _resolve_stockpile_on_load(entry: Dictionary, restored_sps: Dictionary) -> Stockpile:
	var ref_key: String = String(entry.get("stockpile_ref", ""))
	if not ref_key.is_empty() and restored_sps.has(ref_key):
		return restored_sps[ref_key] as Stockpile
	if entry.has("stockpile") and entry["stockpile"] is Dictionary:
		return Stockpile.from_dict(entry["stockpile"] as Dictionary)
	return Stockpile.new()


static func _deserialize_vehicle_queue(raw_arr: Array) -> Array:
	var out: Array = []
	for raw_v in raw_arr:
		var o: Dictionary = raw_v
		out.append({
			"order_id": String(o.get("order_id", "")),
			"garage_id": String(o.get("garage_id", "")),
			"vehicle_id": String(o.get("vehicle_id", "")),
			"faction": String(o.get("faction", "")),
			"cost_paid": _cast_int_dict(o.get("cost_paid", {}) as Dictionary),
			"progress_sec": float(o.get("progress_sec", 0.0)),
			"total_sec": float(o.get("total_sec", 0.0)),
		})
	return out


static func _cast_int_dict(src: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in src.keys():
		var v: int = int(src[key])
		if v > 0:
			out[String(key)] = v
	return out


static func _parse_vec2i(val: Variant) -> Vector2i:
	if val is Vector2i:
		return val
	if val is Array and (val as Array).size() >= 2:
		var a: Array = val
		return Vector2i(int(a[0]), int(a[1]))
	if val is Dictionary:
		var d: Dictionary = val
		if d.has("q") and d.has("r"):
			return Vector2i(int(d["q"]), int(d["r"]))
		return Vector2i(int(d.get("x", 0)), int(d.get("y", 0)))
	return Vector2i.ZERO


static func _parse_vec3(val: Variant) -> Vector3:
	if val is Vector3:
		return val
	if val is Array and (val as Array).size() >= 3:
		var a: Array = val
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO


@warning_ignore("integer_division")
static func _idiv(a: int, b: int) -> int:
	return a / b
