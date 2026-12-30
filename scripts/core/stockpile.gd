class_name Stockpile
extends RefCounted
## Authoritative inventory component (D10, D11) attached to bases, armories, depots,
## factories, refineries, and vehicles. Tracks raw resources, refined materials,
## sealed logistics crates, unboxed Armory items, and automated standing orders.

var owner_id: String = ""
var capacity_crates: int = 500 ## Negative value means unlimited crate storage.
var raw: Dictionary = {} ## res_id: String -> int
var materials: Dictionary = {} ## mat_id: String -> int
var crates: Dictionary = {} ## item_or_mat_id: String -> int (sealed crates)
var unboxed: Dictionary = {} ## item_id: String -> int (individual armory items)
var standing_orders: Dictionary = {} ## item_or_mat_id: String -> {"min": int, "target": int}


func _init(p_owner_id: String = "", p_capacity_crates: int = 500) -> void:
	owner_id = p_owner_id
	capacity_crates = p_capacity_crates


func get_raw(res_id: String) -> int:
	return int(raw.get(res_id, 0))


func get_material(mat_id: String) -> int:
	return int(materials.get(mat_id, 0))


func get_crates(item_id: String) -> int:
	return int(crates.get(item_id, 0))


func get_unboxed(item_id: String) -> int:
	return int(unboxed.get(item_id, 0))


func add_raw(res_id: String, amount: int) -> int:
	if amount <= 0 or not ItemCatalog.has_raw(res_id):
		return 0
	raw[res_id] = int(raw.get(res_id, 0)) + amount
	return amount


func take_raw(res_id: String, amount: int) -> int:
	if amount <= 0:
		return 0
	var have: int = int(raw.get(res_id, 0))
	var taken: int = mini(have, amount)
	if taken <= 0:
		return 0
	var left: int = have - taken
	if left > 0:
		raw[res_id] = left
	else:
		raw.erase(res_id)
	return taken


func add_material(mat_id: String, amount: int) -> int:
	if amount <= 0 or not ItemCatalog.has_material(mat_id):
		return 0
	materials[mat_id] = int(materials.get(mat_id, 0)) + amount
	return amount


func take_material(mat_id: String, amount: int) -> int:
	if amount <= 0:
		return 0
	var have: int = int(materials.get(mat_id, 0))
	var taken: int = mini(have, amount)
	if taken <= 0:
		return 0
	var left: int = have - taken
	if left > 0:
		materials[mat_id] = left
	else:
		materials.erase(mat_id)
	return taken


## Checks whether all material (or raw/unboxed) costs in `cost` are present in stock.
func can_afford(cost: Dictionary) -> bool:
	var totals: Dictionary = {}
	for key in cost.keys():
		var raw_val: Variant = cost[key]
		if raw_val is float and (not is_finite(raw_val) or raw_val > 9.0e18):
			return false
		var need: int = _safe_int(raw_val, 0)
		if need <= 0:
			continue
		var res_id: String = String(key)
		totals[res_id] = int(totals.get(res_id, 0)) + need
	for res_key in totals.keys():
		var res_id: String = String(res_key)
		var need: int = int(totals[res_key])
		if ItemCatalog.has_material(res_id):
			if int(materials.get(res_id, 0)) < need:
				return false
		elif ItemCatalog.has_raw(res_id):
			if int(raw.get(res_id, 0)) < need:
				return false
		elif ItemCatalog.has_item(res_id):
			if int(unboxed.get(res_id, 0)) < need:
				return false
		else:
			return false
	return true


## Atomically deducts `cost` from stock. Returns false without modifying stock if unaffordable.
func spend(cost: Dictionary) -> bool:
	if not can_afford(cost):
		return false
	var totals: Dictionary = {}
	for key in cost.keys():
		var need: int = _safe_int(cost[key], 0)
		if need <= 0:
			continue
		var res_id: String = String(key)
		totals[res_id] = int(totals.get(res_id, 0)) + need
	for res_key in totals.keys():
		var res_id: String = String(res_key)
		var need: int = int(totals[res_key])
		if ItemCatalog.has_material(res_id):
			take_material(res_id, need)
		elif ItemCatalog.has_raw(res_id):
			take_raw(res_id, need)
		elif ItemCatalog.has_item(res_id):
			take_unboxed(res_id, need)
	return true


func total_crates() -> int:
	var total: int = 0
	for key in crates.keys():
		total += int(crates[key])
	return total


func free_crate_capacity() -> int:
	if capacity_crates < 0:
		return 2147483647
	return maxi(0, capacity_crates - total_crates())


## Stores up to `count` sealed crates respecting `capacity_crates`. Returns crates actually added.
func add_crates(item_id: String, count: int) -> int:
	if count <= 0:
		return 0
	if not (ItemCatalog.has_item(item_id) or ItemCatalog.has_material(item_id)):
		return 0
	var space: int = free_crate_capacity()
	var added: int = mini(count, space)
	if added <= 0:
		return 0
	crates[item_id] = int(crates.get(item_id, 0)) + added
	return added


## Removes up to `count` sealed crates. Returns crates actually taken.
func take_crates(item_id: String, count: int) -> int:
	if count <= 0:
		return 0
	var have: int = int(crates.get(item_id, 0))
	var taken: int = mini(have, count)
	if taken <= 0:
		return 0
	var left: int = have - taken
	if left > 0:
		crates[item_id] = left
	else:
		crates.erase(item_id)
	return taken


## Converts up to `count` sealed crates into `opened * ItemCatalog.crate_size(item_id)` unboxed Armory items
## (or refined material units for material crates). Returns total individual items/units produced.
func unbox_crates(item_id: String, count: int) -> int:
	if count <= 0:
		return 0
	var per_crate: int = ItemCatalog.crate_size(item_id)
	if per_crate <= 0:
		return 0
	var opened: int = take_crates(item_id, count)
	if opened <= 0:
		return 0
	var yielded: int = opened * per_crate
	if ItemCatalog.has_item(item_id):
		add_unboxed(item_id, yielded)
	elif ItemCatalog.has_material(item_id):
		add_material(item_id, yielded)
	return yielded


func add_unboxed(item_id: String, qty: int) -> int:
	if qty <= 0 or not ItemCatalog.has_item(item_id):
		return 0
	unboxed[item_id] = int(unboxed.get(item_id, 0)) + qty
	return qty


func take_unboxed(item_id: String, qty: int) -> int:
	if qty <= 0:
		return 0
	var have: int = int(unboxed.get(item_id, 0))
	var taken: int = mini(have, qty)
	if taken <= 0:
		return 0
	var left: int = have - taken
	if left > 0:
		unboxed[item_id] = left
	else:
		unboxed.erase(item_id)
	return taken


func has_unboxed(item_id: String, qty: int = 1) -> bool:
	if qty <= 0:
		return true
	return int(unboxed.get(item_id, 0)) >= qty


## Pulls available items for a preset Armory kit from unboxed stock, auto-unboxing sealed crates
## when unboxed stock cannot satisfy an item's requirement. Returns {"ok": bool, "pulled": Dict, "missing": Dict}.
func pull_kit(kit_id: String) -> Dictionary:
	var pulled: Dictionary = {}
	var missing: Dictionary = {}
	var kit: Dictionary = ItemCatalog.get_kit(kit_id)
	if kit.is_empty():
		return {"ok": false, "pulled": pulled, "missing": missing}

	var req_items: Dictionary = kit.get("items", {})
	for key in req_items.keys():
		var item_id: String = String(key)
		var need: int = int(req_items[key])
		if need <= 0:
			continue
		while int(unboxed.get(item_id, 0)) < need and int(crates.get(item_id, 0)) > 0:
			if unbox_crates(item_id, 1) <= 0:
				break
		var got: int = take_unboxed(item_id, need)
		if got > 0:
			pulled[item_id] = got
		if got < need:
			missing[item_id] = need - got

	return {"ok": true, "pulled": pulled, "missing": missing}


func set_standing_order(item_or_mat_id: String, min_qty: int, target_qty: int) -> void:
	if min_qty <= 0 and target_qty <= 0:
		standing_orders.erase(item_or_mat_id)
		return
	var clamped_min: int = maxi(0, min_qty)
	var clamped_target: int = maxi(clamped_min, target_qty)
	standing_orders[item_or_mat_id] = {"min": clamped_min, "target": clamped_target}


## Returns items/materials currently below their standing_orders minimum, ordered from most urgent
## to least urgent. Each entry maps id -> {"kind", "have", "min", "target", "needed", "urgency"}.
func deficits() -> Dictionary:
	var rows: Array[Dictionary] = []
	for key in standing_orders.keys():
		var id: String = String(key)
		var order: Dictionary = standing_orders[key]
		var min_val: int = maxi(0, int(order.get("min", 0)))
		var target_val: int = maxi(min_val, int(order.get("target", min_val)))
		if min_val <= 0:
			continue

		var kind: String = ""
		var have: int = 0
		if ItemCatalog.has_material(id):
			kind = "material"
			have = get_material(id)
		elif ItemCatalog.has_raw(id):
			kind = "raw"
			have = get_raw(id)
		elif ItemCatalog.has_item(id):
			kind = "crate"
			have = get_crates(id)
		else:
			continue

		if have < min_val:
			var needed: int = maxi(1, target_val - have)
			var urgency: float = 1.0 - (float(have) / float(min_val))
			rows.append({
				"id": id,
				"kind": kind,
				"have": have,
				"min": min_val,
				"target": target_val,
				"needed": needed,
				"urgency": urgency,
			})

	rows.sort_custom(_compare_deficit_urgency)

	var out: Dictionary = {}
	for row in rows:
		var id: String = String(row["id"])
		out[id] = {
			"kind": String(row["kind"]),
			"have": int(row["have"]),
			"min": int(row["min"]),
			"target": int(row["target"]),
			"needed": int(row["needed"]),
			"urgency": float(row["urgency"]),
		}
	return out


func serialize() -> Dictionary:
	var orders_out: Dictionary = {}
	for key in standing_orders.keys():
		var id: String = String(key)
		var o: Dictionary = standing_orders[key]
		orders_out[id] = {
			"min": int(o.get("min", 0)),
			"target": int(o.get("target", 0)),
		}
	return {
		"owner_id": owner_id,
		"capacity_crates": capacity_crates,
		"raw": _copy_positive_ints(raw),
		"materials": _copy_positive_ints(materials),
		"crates": _copy_positive_ints(crates),
		"unboxed": _copy_positive_ints(unboxed),
		"standing_orders": orders_out,
	}


func deserialize(data: Dictionary) -> void:
	owner_id = _safe_str(data.get("owner_id", ""), "")
	capacity_crates = _safe_int(data.get("capacity_crates", 500), 500)

	raw = {}
	var raw_in: Dictionary = _safe_dict(data.get("raw", {}))
	for key in raw_in.keys():
		var id: String = _safe_str(key)
		if not id.is_empty():
			add_raw(id, _safe_int(raw_in[key], 0))

	materials = {}
	var mats_in: Dictionary = _safe_dict(data.get("materials", {}))
	for key in mats_in.keys():
		var id: String = _safe_str(key)
		if not id.is_empty():
			add_material(id, _safe_int(mats_in[key], 0))

	crates = {}
	var crates_in: Dictionary = _safe_dict(data.get("crates", {}))
	for key in crates_in.keys():
		var id: String = _safe_str(key)
		if not id.is_empty():
			add_crates(id, _safe_int(crates_in[key], 0))

	unboxed = {}
	var unboxed_in: Dictionary = _safe_dict(data.get("unboxed", {}))
	for key in unboxed_in.keys():
		var id: String = _safe_str(key)
		if not id.is_empty():
			add_unboxed(id, _safe_int(unboxed_in[key], 0))

	standing_orders = {}
	var raw_orders: Dictionary = _safe_dict(data.get("standing_orders", {}))
	for key in raw_orders.keys():
		var id: String = _safe_str(key)
		if id.is_empty():
			continue
		if not (ItemCatalog.has_item(id) or ItemCatalog.has_material(id) or ItemCatalog.has_raw(id)):
			continue
		var raw_entry: Variant = raw_orders[key]
		if not (raw_entry is Dictionary):
			continue
		var entry: Dictionary = raw_entry
		set_standing_order(id, _safe_int(entry.get("min", 0), 0), _safe_int(entry.get("target", 0), 0))


static func from_dict(data: Dictionary) -> Stockpile:
	var sp := Stockpile.new()
	sp.deserialize(data)
	return sp


static func _compare_deficit_urgency(a: Dictionary, b: Dictionary) -> bool:
	var ua: float = float(a["urgency"])
	var ub: float = float(b["urgency"])
	if absf(ua - ub) > 1e-6:
		return ua > ub
	var na: int = int(a["needed"])
	var nb: int = int(b["needed"])
	if na != nb:
		return na > nb
	return String(a["id"]) < String(b["id"])


static func _copy_positive_ints(src: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in src.keys():
		var id: String = _safe_str(key)
		var v: int = _safe_int(src[key], 0)
		if not id.is_empty() and v > 0:
			out[id] = int(out.get(id, 0)) + v
	return out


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
