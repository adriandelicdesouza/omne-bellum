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
	if not is_finite(regen_per_min) or regen_per_min < 0.0 or not pos.is_finite():
		return {}
	var capped_max: int = maxi(1, max_yield)
	var field: Dictionary = {
		"id": id,
		"hex_coord": hex_coord,
		"pos": pos,
		"resource_id": resource_id,
		"max_yield": capped_max,
		"remaining": capped_max,
		"regen_per_min": regen_per_min,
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

	if raw_amount < input_ratio:
		return {
			"ok": false,
			"error": "Requested %s amount (%d) is below minimum batch ratio (%d)" % [input_id, raw_amount, input_ratio],
		}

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
	if from_id == to_id or not is_finite(distance_m) or distance_m < 0.0 or not is_finite(speed_mps) or speed_mps <= 0.0:
		return ""
	var from_sp: Stockpile = _get_stockpile(from_id)
	var to_sp: Stockpile = _get_stockpile(to_id)
	if from_sp == null or to_sp == null or from_sp == to_sp:
		return ""

	var actual_crates: Dictionary = {}
	for key in payload_crates.keys():
		var item_id: String = String(key)
		var want: int = _safe_int(payload_crates[key], 0)
		var taken: int = from_sp.take_crates(item_id, want)
		if taken > 0:
			actual_crates[item_id] = int(actual_crates.get(item_id, 0)) + taken

	var actual_materials: Dictionary = {}
	for key in payload_materials.keys():
		var mat_id: String = String(key)
		var want: int = _safe_int(payload_materials[key], 0)
		var taken: int = from_sp.take_material(mat_id, want)
		if taken > 0:
			actual_materials[mat_id] = int(actual_materials.get(mat_id, 0)) + taken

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
		"delivered_crates": {},
		"delivered_materials": {},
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
	if not is_finite(damage) or damage <= 0.0:
		var cur_hp: float = float((convoys[convoy_id] as Dictionary)["hp"]) if convoys.has(convoy_id) else 0.0
		return {"ok": false, "destroyed": false, "remaining_hp": cur_hp, "lost_crates": {}, "lost_materials": {}}
	if not convoys.has(convoy_id):
		return {"ok": false, "destroyed": false, "remaining_hp": 0.0, "lost_crates": {}, "lost_materials": {}}
	var c: Dictionary = convoys[convoy_id]
	if String(c["status"]) != "in_transit":
		return {"ok": false, "destroyed": false, "remaining_hp": float(c["hp"]), "lost_crates": {}, "lost_materials": {}}

	var dmg: float = damage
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
	else:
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
	if not is_finite(hex_distance_m) or hex_distance_m < 0.0 or not is_finite(truck_speed_mps) or truck_speed_mps <= 0.0:
		return dispatched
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
			if src_sp == dest_sp:
				continue
			var hops: int = maxi(1, int(src_entry["hops"]))
			var dist_m: float = float(hops) * hex_distance_m
			if not is_finite(dist_m):
				continue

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
						var reserve: int = _safe_int(_safe_dict(src_sp.standing_orders.get(id, {})).get("min", 0), 0)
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
						var reserve: int = _safe_int(_safe_dict(src_sp.standing_orders.get(id, {})).get("min", 0), 0)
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
	if not is_finite(dt_sim) or dt_sim <= 0.0:
		return
	sim_time_sec += dt_sim
	var ref_events: Array[Dictionary] = []
	var prod_events: Array[Dictionary] = []
	var veh_events: Array[Dictionary] = []
	var cnv_events: Array[Dictionary] = []
	_tick_fields(dt_sim)
	_tick_refineries(dt_sim, ref_events)
	_tick_factories(dt_sim, prod_events, veh_events)
	_tick_garages(dt_sim, veh_events)
	_tick_convoys(dt_sim, cnv_events)
	for ev in ref_events:
		refine_completed.emit(ev)
	for ev in prod_events:
		production_completed.emit(ev)
	for ev in veh_events:
		vehicle_completed.emit(ev)
	for ev in cnv_events:
		convoy_delivered.emit(ev)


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


func _tick_refineries(dt_sim: float, out_events: Variant = null) -> void:
	var completed: Array[Dictionary] = []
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
				completed.append(order.duplicate(true))
			else:
				keep.append(order)
		ref["queues"] = keep

	if out_events is Array:
		(out_events as Array).append_array(completed)
	else:
		for ev in completed:
			refine_completed.emit(ev)


func _tick_factories(dt_sim: float, out_prod_events: Variant = null, out_veh_events: Variant = null) -> void:
	var completed_prod: Array[Dictionary] = []
	var completed_veh: Array[Dictionary] = []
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
						completed_prod.append(order.duplicate(true))
						if rem_dt <= 0.0:
							break
					else:
						order["blocked_full"] = true
						break
				else:
					order["progress_sec"] = prog + rem_dt
					break
		_tick_vehicle_queue(fac, dt_sim, completed_veh)

	if out_prod_events is Array:
		(out_prod_events as Array).append_array(completed_prod)
	else:
		for ev in completed_prod:
			production_completed.emit(ev)

	if out_veh_events is Array:
		(out_veh_events as Array).append_array(completed_veh)
	else:
		for ev in completed_veh:
			vehicle_completed.emit(ev)


func _tick_garages(dt_sim: float, out_veh_events: Variant = null) -> void:
	var completed_veh: Array[Dictionary] = []
	for gid in garages.keys():
		_tick_vehicle_queue(garages[gid], dt_sim, completed_veh)
	if out_veh_events is Array:
		(out_veh_events as Array).append_array(completed_veh)
	else:
		for ev in completed_veh:
			vehicle_completed.emit(ev)


func _tick_vehicle_queue(facility: Dictionary, dt_sim: float, out_events: Variant = null) -> void:
	var queue: Array = facility["vehicle_queue"]
	var rem_dt: float = dt_sim
	var completed: Array[Dictionary] = []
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
			completed.append(record.duplicate(true))
		else:
			order["progress_sec"] = prog + rem_dt
			break

	if out_events is Array:
		(out_events as Array).append_array(completed)
	else:
		for ev in completed:
			vehicle_completed.emit(ev)


func _tick_convoys(dt_sim: float, out_events: Variant = null) -> void:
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
			if not (c.get("delivered_materials") is Dictionary):
				c["delivered_materials"] = {}
			if not (c.get("delivered_crates") is Dictionary):
				c["delivered_crates"] = {}
			var deliv_mats: Dictionary = c["delivered_materials"]
			var deliv_crates: Dictionary = c["delivered_crates"]

			# Deliver materials first (unbounded by crate slots).
			var mats: Dictionary = c["materials"]
			for mk in mats.keys():
				var mat_id: String = String(mk)
				var qty: int = int(mats[mk])
				var added: int = to_sp.add_material(mat_id, qty)
				if added > 0:
					deliv_mats[mat_id] = int(deliv_mats.get(mat_id, 0)) + added
				var left: int = qty - added
				if left > 0:
					mats[mk] = left
				else:
					mats.erase(mk)
			# Deliver crates up to destination capacity; hold overflow rather than losing mass.
			var crt: Dictionary = c["crates"]
			for ik in crt.keys():
				var item_id: String = String(ik)
				var qty: int = int(crt[ik])
				var added: int = to_sp.add_crates(item_id, qty)
				if added > 0:
					deliv_crates[item_id] = int(deliv_crates.get(item_id, 0)) + added
				var left: int = qty - added
				if left > 0:
					crt[ik] = left
				else:
					crt.erase(ik)

			if mats.is_empty() and crt.is_empty():
				c["status"] = "delivered"
				finished_ids.append(String(cid))

	var delivered_events: Array[Dictionary] = []
	for cid in finished_ids:
		var done_convoy: Dictionary = convoys[cid]
		convoys.erase(cid)
		var ev: Dictionary = done_convoy.duplicate(true)
		ev["crates"] = (ev.get("delivered_crates", {}) as Dictionary).duplicate(true)
		ev["materials"] = (ev.get("delivered_materials", {}) as Dictionary).duplicate(true)
		delivered_events.append(ev)

	if out_events is Array:
		(out_events as Array).append_array(delivered_events)
	else:
		for ev in delivered_events:
			convoy_delivered.emit(ev)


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
	sim_time_sec = maxf(0.0, _safe_float(data.get("sim_time_sec", 0.0), 0.0))
	_next_seq = maxi(1, _safe_int(data.get("next_seq", 1), 1))
	resource_fields = {}
	refineries = {}
	factories = {}
	garages = {}
	depots = {}
	convoys = {}
	completed_vehicles = []

	var restored_sps: Dictionary = {}
	var sp_store: Dictionary = _safe_dict(data.get("stockpiles", {}))
	for ref_key in sp_store.keys():
		var ref_key_str: String = _safe_str(ref_key)
		if ref_key_str.is_empty():
			continue
		restored_sps[ref_key_str] = Stockpile.from_dict(_safe_dict(sp_store[ref_key]))

	var fields_in: Dictionary = _safe_dict(data.get("resource_fields", {}))
	for fid in fields_in.keys():
		var fid_str: String = _safe_str(fid)
		if fid_str.is_empty():
			continue
		var raw_f: Variant = fields_in[fid]
		if not (raw_f is Dictionary):
			continue
		var f: Dictionary = raw_f
		var res_id: String = _safe_str(f.get("resource_id", ""))
		if not ItemCatalog.has_raw(res_id):
			continue
		var resolved_fid: String = _safe_str(f.get("id", fid_str), fid_str)
		if resolved_fid.is_empty():
			resolved_fid = fid_str
		var max_y: int = maxi(1, _safe_int(f.get("max_yield", 1), 1))
		var rem: int = clampi(_safe_int(f.get("remaining", 0), 0), 0, max_y)
		var regen_accum: float = maxf(0.0, _safe_float(f.get("regen_accum", 0.0), 0.0))
		if rem >= max_y:
			regen_accum = 0.0
		resource_fields[fid_str] = {
			"id": resolved_fid,
			"hex_coord": _parse_vec2i(f.get("hex_coord", [0, 0])),
			"pos": _parse_vec3(f.get("pos", [0.0, 0.0, 0.0])),
			"resource_id": res_id,
			"max_yield": max_y,
			"remaining": rem,
			"regen_per_min": maxf(0.0, _safe_float(f.get("regen_per_min", 0.0), 0.0)),
			"regen_accum": regen_accum,
		}

	var refs_in: Dictionary = _safe_dict(data.get("refineries", {}))
	for rid in refs_in.keys():
		var rid_str: String = _safe_str(rid)
		if rid_str.is_empty():
			continue
		var raw_r: Variant = refs_in[rid]
		if not (raw_r is Dictionary):
			continue
		var r: Dictionary = raw_r
		var resolved_rid: String = _safe_str(r.get("id", rid_str), rid_str)
		if resolved_rid.is_empty():
			resolved_rid = rid_str
		var q_list: Array = []
		for raw_q in _safe_array(r.get("queues", [])):
			if not (raw_q is Dictionary):
				continue
			var q: Dictionary = raw_q
			var order_id: String = _safe_str(q.get("order_id", ""))
			_bump_seq_from_id(order_id)
			var recipe_id: String = _safe_str(q.get("recipe_id", ""))
			var recipe: Dictionary = {}
			if not recipe_id.is_empty():
				recipe = ItemCatalog.get_recipe(recipe_id)
				if recipe.is_empty():
					continue
			var input_id: String = _safe_str(q.get("input_id", ""))
			var output_id: String = _safe_str(q.get("output_id", ""))
			if input_id.is_empty() and not recipe.is_empty():
				input_id = String(recipe["input_id"])
			if output_id.is_empty() and not recipe.is_empty():
				output_id = String(recipe["output_id"])
			if not ItemCatalog.has_material(output_id):
				continue
			if not input_id.is_empty() and not ItemCatalog.has_raw(input_id):
				continue
			var units_total: int = _safe_int(q.get("units_total", 0), 0)
			if units_total <= 0:
				continue
			var units_completed: int = clampi(_safe_int(q.get("units_completed", 0), 0), 0, units_total)
			var default_spu: float = float(recipe.get("sec_per_unit", 1.0)) if not recipe.is_empty() else 1.0
			var sec_per_unit: float = maxf(0.001, _safe_float(q.get("sec_per_unit", default_spu), default_spu))
			var default_total_sec: float = float(units_total) * sec_per_unit
			var total_sec: float = maxf(0.0, _safe_float(q.get("total_sec", default_total_sec), default_total_sec))
			var ref_id_field: String = _safe_str(q.get("refinery_id", rid_str), rid_str)
			if ref_id_field.is_empty():
				ref_id_field = rid_str
			q_list.append({
				"order_id": order_id,
				"refinery_id": ref_id_field,
				"recipe_id": recipe_id,
				"input_id": input_id,
				"output_id": output_id,
				"faction": _safe_str(q.get("faction", "")),
				"raw_consumed": maxi(0, _safe_int(q.get("raw_consumed", 0), 0)),
				"units_total": units_total,
				"units_completed": units_completed,
				"sec_per_unit": sec_per_unit,
				"progress_sec": maxf(0.0, _safe_float(q.get("progress_sec", 0.0), 0.0)),
				"total_sec": total_sec,
			})
		refineries[rid_str] = {
			"id": resolved_rid,
			"hex_coord": _parse_vec2i(r.get("hex_coord", [0, 0])),
			"stockpile": _resolve_stockpile_on_load(r, restored_sps),
			"queues": q_list,
		}

	var facs_in: Dictionary = _safe_dict(data.get("factories", {}))
	for fid in facs_in.keys():
		var fid_str: String = _safe_str(fid)
		if fid_str.is_empty():
			continue
		var raw_fac: Variant = facs_in[fid]
		if not (raw_fac is Dictionary):
			continue
		var fac: Dictionary = raw_fac
		var resolved_fid: String = _safe_str(fac.get("id", fid_str), fid_str)
		if resolved_fid.is_empty():
			resolved_fid = fid_str
		var lines_out: Dictionary = {}
		var lines_in: Dictionary = _safe_dict(fac.get("queues_by_line", {}))
		for lk in lines_in.keys():
			var lk_str: String = _safe_str(lk)
			if lk_str.is_empty():
				continue
			var line_arr: Array = []
			for raw_o in _safe_array(lines_in[lk]):
				if not (raw_o is Dictionary):
					continue
				var o: Dictionary = raw_o
				var order_id: String = _safe_str(o.get("order_id", ""))
				_bump_seq_from_id(order_id)
				var item_id: String = _safe_str(o.get("item_id", ""))
				if not ItemCatalog.has_item(item_id):
					continue
				var crate_count: int = _safe_int(o.get("crate_count", 0), 0)
				if crate_count <= 0:
					continue
				var crates_delivered: int = clampi(_safe_int(o.get("crates_delivered", 0), 0), 0, crate_count)
				var item_info: Dictionary = ItemCatalog.get_item(item_id)
				var default_total_sec: float = float(item_info.get("craft_sec", 0.0)) * float(crate_count)
				var total_sec: float = maxf(0.0, _safe_float(o.get("total_sec", default_total_sec), default_total_sec))
				var progress_sec: float = clampf(_safe_float(o.get("progress_sec", 0.0), 0.0), 0.0, total_sec)
				var fac_id_field: String = _safe_str(o.get("factory_id", fid_str), fid_str)
				if fac_id_field.is_empty():
					fac_id_field = fid_str
				var line_field: String = _safe_str(o.get("factory_line", lk_str), lk_str)
				if line_field.is_empty():
					line_field = lk_str
				line_arr.append({
					"order_id": order_id,
					"factory_id": fac_id_field,
					"item_id": item_id,
					"factory_line": line_field,
					"faction": _safe_str(o.get("faction", "")),
					"crate_count": crate_count,
					"crates_delivered": crates_delivered,
					"is_mpf": _safe_bool(o.get("is_mpf", false), false),
					"discount_rate": clampf(_safe_float(o.get("discount_rate", 0.0), 0.0), 0.0, 1.0),
					"cost_paid": _cast_int_dict(_safe_dict(o.get("cost_paid", {}))),
					"progress_sec": progress_sec,
					"total_sec": total_sec,
					"blocked_full": _safe_bool(o.get("blocked_full", false), false),
				})
			if not line_arr.is_empty():
				lines_out[lk_str] = line_arr
		factories[fid_str] = {
			"id": resolved_fid,
			"hex_coord": _parse_vec2i(fac.get("hex_coord", [0, 0])),
			"is_mpf": _safe_bool(fac.get("is_mpf", false), false),
			"stockpile": _resolve_stockpile_on_load(fac, restored_sps),
			"queues_by_line": lines_out,
			"vehicle_queue": _deserialize_vehicle_queue(_safe_array(fac.get("vehicle_queue", [])), fid_str),
		}

	var gars_in: Dictionary = _safe_dict(data.get("garages", {}))
	for gid in gars_in.keys():
		var gid_str: String = _safe_str(gid)
		if gid_str.is_empty():
			continue
		var raw_gar: Variant = gars_in[gid]
		if not (raw_gar is Dictionary):
			continue
		var gar: Dictionary = raw_gar
		var resolved_gid: String = _safe_str(gar.get("id", gid_str), gid_str)
		if resolved_gid.is_empty():
			resolved_gid = gid_str
		garages[gid_str] = {
			"id": resolved_gid,
			"hex_coord": _parse_vec2i(gar.get("hex_coord", [0, 0])),
			"stockpile": _resolve_stockpile_on_load(gar, restored_sps),
			"vehicle_queue": _deserialize_vehicle_queue(_safe_array(gar.get("vehicle_queue", [])), gid_str),
		}

	var deps_in: Dictionary = _safe_dict(data.get("depots", {}))
	for did in deps_in.keys():
		var did_str: String = _safe_str(did)
		if did_str.is_empty():
			continue
		var raw_dep: Variant = deps_in[did]
		if not (raw_dep is Dictionary):
			continue
		var dep: Dictionary = raw_dep
		var resolved_did: String = _safe_str(dep.get("id", did_str), did_str)
		if resolved_did.is_empty():
			resolved_did = did_str
		depots[did_str] = {
			"id": resolved_did,
			"hex_coord": _parse_vec2i(dep.get("hex_coord", [0, 0])),
			"faction": _safe_str(dep.get("faction", "")),
			"is_frontline": _safe_bool(dep.get("is_frontline", false), false),
			"stockpile": _resolve_stockpile_on_load(dep, restored_sps),
		}

	var convoys_in: Dictionary = _safe_dict(data.get("convoys", {}))
	for cid in convoys_in.keys():
		var cid_str: String = _safe_str(cid)
		if cid_str.is_empty():
			continue
		var raw_c: Variant = convoys_in[cid]
		if not (raw_c is Dictionary):
			continue
		var c: Dictionary = raw_c
		var convoy_id: String = _safe_str(c.get("id", cid_str), cid_str)
		if convoy_id.is_empty():
			convoy_id = cid_str
		_bump_seq_from_id(cid_str)
		_bump_seq_from_id(convoy_id)
		var dist_m: float = maxf(0.0, _safe_float(c.get("distance_m", 0.0), 0.0))
		var traveled_m: float = clampf(_safe_float(c.get("traveled_m", 0.0), 0.0), 0.0, dist_m)
		var max_hp: float = maxf(1.0, _safe_float(c.get("max_hp", 100.0), 100.0))
		var hp: float = clampf(_safe_float(c.get("hp", max_hp), max_hp), 0.0, max_hp)
		var status: String = _safe_str(c.get("status", "in_transit"), "in_transit")
		if status.is_empty():
			status = "in_transit"
		convoys[cid_str] = {
			"id": convoy_id,
			"from_id": _safe_str(c.get("from_id", "")),
			"to_id": _safe_str(c.get("to_id", "")),
			"faction": _safe_str(c.get("faction", "")),
			"crates": _filter_crate_dict(_safe_dict(c.get("crates", {}))),
			"materials": _filter_material_dict(_safe_dict(c.get("materials", {}))),
			"delivered_crates": _filter_crate_dict(_safe_dict(c.get("delivered_crates", {}))),
			"delivered_materials": _filter_material_dict(_safe_dict(c.get("delivered_materials", {}))),
			"distance_m": dist_m,
			"traveled_m": traveled_m,
			"speed_mps": maxf(0.1, _safe_float(c.get("speed_mps", 10.0), 10.0)),
			"hp": hp,
			"max_hp": max_hp,
			"status": status,
		}

	var vehs_in: Array = _safe_array(data.get("completed_vehicles", []))
	for raw_v in vehs_in:
		if not (raw_v is Dictionary):
			continue
		var v: Dictionary = raw_v
		var entity_id: String = _safe_str(v.get("entity_id", ""))
		_bump_seq_from_id(entity_id)
		var vehicle_id: String = _safe_str(v.get("vehicle_id", ""))
		if not ItemCatalog.has_vehicle(vehicle_id):
			continue
		var max_hp: float = maxf(1.0, _safe_float(v.get("max_hp", 1000.0), 1000.0))
		var hp: float = clampf(_safe_float(v.get("hp", max_hp), max_hp), 0.0, max_hp)
		var fuel_cap: float = maxf(0.0, _safe_float(v.get("fuel_cap", 0.0), 0.0))
		var fuel: float = clampf(_safe_float(v.get("fuel", 0.0), 0.0), 0.0, fuel_cap)
		completed_vehicles.append({
			"entity_id": entity_id,
			"vehicle_id": vehicle_id,
			"garage_id": _safe_str(v.get("garage_id", "")),
			"hex_coord": _parse_vec2i(v.get("hex_coord", [0, 0])),
			"faction": _safe_str(v.get("faction", "")),
			"hp": hp,
			"max_hp": max_hp,
			"fuel": fuel,
			"fuel_cap": fuel_cap,
			"fuel_type": _safe_str(v.get("fuel_type", "")),
			"cargo_slots": maxi(0, _safe_int(v.get("cargo_slots", 0), 0)),
		})


# ==============================================================================
# Internal Helpers
# ==============================================================================

func _next_id(prefix: String) -> String:
	var out: String = "%s_%d" % [prefix, _next_seq]
	_next_seq += 1
	return out


func _bump_seq_from_id(id_str: String) -> void:
	var idx: int = id_str.rfind("_")
	if idx < 0 or idx + 1 >= id_str.length():
		return
	var suffix: String = id_str.substr(idx + 1)
	if suffix.length() > 15 or not suffix.is_valid_int():
		return
	var n: int = suffix.to_int()
	if n >= _next_seq:
		_next_seq = n + 1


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
	for key in cargo.keys():
		var id: String = String(key)
		var qty: int = int(cargo[key])
		var drop: int = mini(qty, floori(float(qty) * loss_ratio))
		if drop > 0:
			lost[id] = drop
			var remain: int = qty - drop
			if remain > 0:
				cargo[key] = remain
			else:
				cargo.erase(key)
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
	var ref_key: String = _safe_str(entry.get("stockpile_ref", ""))
	if not ref_key.is_empty() and restored_sps.has(ref_key):
		return restored_sps[ref_key] as Stockpile
	if entry.has("stockpile") and entry["stockpile"] is Dictionary:
		return Stockpile.from_dict(entry["stockpile"] as Dictionary)
	return Stockpile.new()


func _deserialize_vehicle_queue(raw_arr: Array, default_garage_id: String = "") -> Array:
	var out: Array = []
	for raw_v in raw_arr:
		if not (raw_v is Dictionary):
			continue
		var o: Dictionary = raw_v
		var order_id: String = _safe_str(o.get("order_id", ""))
		_bump_seq_from_id(order_id)
		var vehicle_id: String = _safe_str(o.get("vehicle_id", ""))
		if not ItemCatalog.has_vehicle(vehicle_id):
			continue
		var bp: Dictionary = ItemCatalog.get_vehicle(vehicle_id)
		var default_total_sec: float = float(bp.get("craft_sec", 0.0))
		var total_sec: float = maxf(0.0, _safe_float(o.get("total_sec", default_total_sec), default_total_sec))
		var progress_sec: float = clampf(_safe_float(o.get("progress_sec", 0.0), 0.0), 0.0, total_sec)
		var garage_id: String = _safe_str(o.get("garage_id", default_garage_id), default_garage_id)
		if garage_id.is_empty():
			garage_id = default_garage_id
		out.append({
			"order_id": order_id,
			"garage_id": garage_id,
			"vehicle_id": vehicle_id,
			"faction": _safe_str(o.get("faction", "")),
			"cost_paid": _cast_int_dict(_safe_dict(o.get("cost_paid", {}))),
			"progress_sec": progress_sec,
			"total_sec": total_sec,
		})
	return out


static func _cast_int_dict(src: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in src.keys():
		var id: String = _safe_str(key)
		var v: int = _safe_int(src[key], 0)
		if not id.is_empty() and v > 0:
			out[id] = int(out.get(id, 0)) + v
	return out


static func _filter_crate_dict(src: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in src.keys():
		var id: String = _safe_str(key)
		var v: int = _safe_int(src[key], 0)
		if not id.is_empty() and v > 0 and (ItemCatalog.has_item(id) or ItemCatalog.has_material(id)):
			out[id] = int(out.get(id, 0)) + v
	return out


static func _filter_material_dict(src: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in src.keys():
		var id: String = _safe_str(key)
		var v: int = _safe_int(src[key], 0)
		if not id.is_empty() and v > 0 and ItemCatalog.has_material(id):
			out[id] = int(out.get(id, 0)) + v
	return out


static func _parse_vec2i(val: Variant) -> Vector2i:
	if val is Vector2i:
		return val
	if val is Array and (val as Array).size() >= 2:
		var a: Array = val
		return Vector2i(_safe_int(a[0], 0), _safe_int(a[1], 0))
	if val is Dictionary:
		var d: Dictionary = val
		if d.has("q") and d.has("r"):
			return Vector2i(_safe_int(d["q"], 0), _safe_int(d["r"], 0))
		return Vector2i(_safe_int(d.get("x", 0), 0), _safe_int(d.get("y", 0), 0))
	return Vector2i.ZERO


static func _parse_vec3(val: Variant) -> Vector3:
	if val is Vector3:
		var v: Vector3 = val
		return Vector3(
			v.x if is_finite(v.x) else 0.0,
			v.y if is_finite(v.y) else 0.0,
			v.z if is_finite(v.z) else 0.0
		)
	if val is Array and (val as Array).size() >= 3:
		var a: Array = val
		return Vector3(_safe_float(a[0], 0.0), _safe_float(a[1], 0.0), _safe_float(a[2], 0.0))
	return Vector3.ZERO


static func _safe_dict(val: Variant) -> Dictionary:
	return val if val is Dictionary else {}


static func _safe_array(val: Variant) -> Array:
	return val if val is Array else []


static func _safe_int(val: Variant, default_val: int = 0) -> int:
	if val is int:
		return val
	if val is float:
		var f: float = val
		if is_finite(f) and f >= -9.0e18 and f <= 9.0e18:
			return int(f)
	return default_val


static func _safe_float(val: Variant, default_val: float = 0.0) -> float:
	if val is float:
		var f: float = val
		return f if is_finite(f) else default_val
	if val is int:
		return float(val)
	return default_val


static func _safe_str(val: Variant, default_val: String = "") -> String:
	if val is String:
		return val
	if val is StringName:
		return String(val)
	return default_val


static func _safe_bool(val: Variant, default_val: bool = false) -> bool:
	if val is bool:
		return val
	return default_val


@warning_ignore("integer_division")
static func _idiv(a: int, b: int) -> int:
	return a / b
