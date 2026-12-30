class_name SoldierLoadout
extends RefCounted
## Shared Player & AI soldier inventory model (D3, D10, D11).
## Pure data + Armory / combat operations strictly inside scripts/core/.
## All mass values are in kg; slot items and backpack items map to ItemCatalog IDs.

const VALID_SLOTS: Array[String] = [
	"primary",
	"secondary",
	"tool",
	"grenade",
	"medical",
]

const GRENADE_PRIORITY: Array[String] = [
	"frag_grenade",
	"smoke_grenade",
	"at_grenade",
	"satchel_charge",
]

const MEDICAL_PRIORITY: Array[String] = [
	"bandage",
	"first_aid_kit",
	"trauma_kit",
	"blood_plasma",
]

const MAX_CARRY_WEIGHT_KG: float = 35.0 # assumption: reference combat load denominator for encumbrance_ratio()
const FREE_MOVE_WEIGHT_KG: float = 18.0 # assumption: full 1.0x move speed up to 18 kg
const HEAVY_MOVE_WEIGHT_KG: float = 40.0 # assumption: floor 0.55x move speed at 40+ kg
const MIN_MOVE_SPEED_MULT: float = 0.55 # assumption: minimum movement speed multiplier when heavily encumbered
const MEDIC_WEIGHT_MULT: float = 0.65 # assumption: uniform_medic carries medical items at 0.65x weight
const ENGINEER_WEIGHT_MULT: float = 0.70 # assumption: uniform_engineer carries tools/materials at 0.70x weight

var primary_id: String = ""
var primary_mag_rounds: int = 0
var secondary_id: String = ""
var secondary_mag_rounds: int = 0
var tool_id: String = ""
var uniform_id: String = "uniform_infantry"
var has_gas_mask: bool = false
var backpack: Dictionary = {} ## item_id: String -> int (qty > 0)
var active_slot: String = "primary"

## Tracks whether the currently worn uniform was physically drawn from a Stockpile
## so return_all_to() never duplicates the default starting uniform out of thin air.
var _uniform_owned: bool = false


# ==============================================================================
# Weight & Encumbrance
# ==============================================================================

func total_weight_kg() -> float:
	var weight: float = 0.0
	if not uniform_id.is_empty():
		weight += _effective_item_weight(uniform_id)
	if not primary_id.is_empty():
		weight += _effective_item_weight(primary_id)
		weight += _loaded_mag_weight_kg(primary_id, primary_mag_rounds)
	if not secondary_id.is_empty():
		weight += _effective_item_weight(secondary_id)
		weight += _loaded_mag_weight_kg(secondary_id, secondary_mag_rounds)
	if not tool_id.is_empty():
		weight += _effective_item_weight(tool_id)
	if has_gas_mask:
		weight += _effective_item_weight("gas_mask")

	for key in backpack.keys():
		var item_id: String = String(key)
		var qty: int = _safe_int(backpack[key], 0)
		if qty > 0:
			weight += _effective_item_weight(item_id) * float(qty)
	return weight


func encumbrance_ratio() -> float:
	return total_weight_kg() / MAX_CARRY_WEIGHT_KG


## Smooth linear ramp from 1.0x at <= 18 kg down to 0.55x at >= 40 kg.
func move_speed_multiplier() -> float:
	var w: float = total_weight_kg()
	if w <= FREE_MOVE_WEIGHT_KG:
		return 1.0
	if w >= HEAVY_MOVE_WEIGHT_KG:
		return MIN_MOVE_SPEED_MULT
	var t: float = (w - FREE_MOVE_WEIGHT_KG) / (HEAVY_MOVE_WEIGHT_KG - FREE_MOVE_WEIGHT_KG)
	return lerpf(1.0, MIN_MOVE_SPEED_MULT, t)


# ==============================================================================
# Armory Stockpile Operations
# ==============================================================================

## Returns any currently carried gear to `stockpile`, pulls a preset kit via
## `stockpile.pull_kit(kit_id)`, populates equipment slots, and loads initial mags.
func equip_from_stockpile(stockpile: Stockpile, kit_id: String) -> Dictionary:
	if stockpile == null:
		return {
			"ok": false,
			"complete": false,
			"kit_id": kit_id,
			"pulled": {},
			"missing": {},
			"reason": "No stockpile available.",
		}
	if not ItemCatalog.has_kit(kit_id):
		return {
			"ok": false,
			"complete": false,
			"kit_id": kit_id,
			"pulled": {},
			"missing": {},
			"reason": "Unknown Armory kit: %s" % kit_id,
		}

	return_all_to(stockpile)

	var pull_res: Dictionary = stockpile.pull_kit(kit_id)
	var pulled: Dictionary = {}
	var missing: Dictionary = {}
	var raw_pulled: Variant = pull_res.get("pulled", null)
	if raw_pulled is Dictionary:
		pulled = (raw_pulled as Dictionary).duplicate(true)
	var raw_missing: Variant = pull_res.get("missing", null)
	if raw_missing is Dictionary:
		missing = (raw_missing as Dictionary).duplicate(true)

	for key in pulled.keys():
		var item_id: String = String(key)
		var qty: int = _safe_int(pulled[key], 0)
		if qty > 0:
			_store_item(item_id, qty)

	_load_initial_magazine("primary")
	_load_initial_magazine("secondary")

	if not primary_id.is_empty():
		active_slot = "primary"
	elif not secondary_id.is_empty():
		active_slot = "secondary"
	elif not tool_id.is_empty():
		active_slot = "tool"
	else:
		active_slot = "primary"

	return {
		"ok": true,
		"complete": missing.is_empty(),
		"kit_id": kit_id,
		"pulled": pulled,
		"missing": missing,
		"reason": "",
	}


## Pulls up to `qty` individual units from `stockpile` into this loadout.
## Auto-unboxes 1 sealed crate if unboxed/material stock is currently 0.
func pull_item(stockpile: Stockpile, item_id: String, qty: int = 1) -> int:
	if stockpile == null or qty <= 0 or item_id.is_empty():
		return 0

	if ItemCatalog.has_item(item_id):
		if stockpile.get_unboxed(item_id) <= 0 and stockpile.get_crates(item_id) > 0:
			stockpile.unbox_crates(item_id, 1)
		var taken_item: int = stockpile.take_unboxed(item_id, qty)
		if taken_item > 0:
			_store_item(item_id, taken_item)
		return taken_item

	if ItemCatalog.has_material(item_id):
		if stockpile.get_material(item_id) <= 0 and stockpile.get_crates(item_id) > 0:
			stockpile.unbox_crates(item_id, 1)
		var taken_mat: int = stockpile.take_material(item_id, qty)
		if taken_mat > 0:
			_add_to_backpack(item_id, taken_mat)
		return taken_mat

	if ItemCatalog.has_raw(item_id):
		var taken_raw: int = stockpile.take_raw(item_id, qty)
		if taken_raw > 0:
			_add_to_backpack(item_id, taken_raw)
		return taken_raw

	return 0


## Returns every physically carried item back to `stockpile` and clears the loadout
## with zero duplication. Full chambered weapon magazines are returned as 1 ammo pack;
## partially spent magazines are discarded to prevent free-ammo exploits.
func return_all_to(stockpile: Stockpile) -> int:
	if stockpile == null:
		return 0
	var returned: int = 0

	if not primary_id.is_empty():
		returned += _return_loaded_full_mag(stockpile, primary_id, primary_mag_rounds)
		if ItemCatalog.has_item(primary_id):
			returned += stockpile.add_unboxed(primary_id, 1)
		primary_id = ""
		primary_mag_rounds = 0

	if not secondary_id.is_empty():
		returned += _return_loaded_full_mag(stockpile, secondary_id, secondary_mag_rounds)
		if ItemCatalog.has_item(secondary_id):
			returned += stockpile.add_unboxed(secondary_id, 1)
		secondary_id = ""
		secondary_mag_rounds = 0

	if not tool_id.is_empty():
		if ItemCatalog.has_item(tool_id):
			returned += stockpile.add_unboxed(tool_id, 1)
		tool_id = ""

	if _uniform_owned and not uniform_id.is_empty():
		if ItemCatalog.has_item(uniform_id):
			returned += stockpile.add_unboxed(uniform_id, 1)
	uniform_id = "uniform_infantry"
	_uniform_owned = false

	if has_gas_mask:
		if ItemCatalog.has_item("gas_mask"):
			returned += stockpile.add_unboxed("gas_mask", 1)
		has_gas_mask = false

	for key in backpack.keys():
		var item_id: String = String(key)
		var qty: int = _safe_int(backpack[key], 0)
		if qty <= 0:
			continue
		if ItemCatalog.has_item(item_id):
			returned += stockpile.add_unboxed(item_id, qty)
		elif ItemCatalog.has_material(item_id):
			returned += stockpile.add_material(item_id, qty)
		elif ItemCatalog.has_raw(item_id):
			returned += stockpile.add_raw(item_id, qty)

	backpack.clear()
	active_slot = "primary"
	return returned


# ==============================================================================
# Combat & Tool Operations
# ==============================================================================

func set_active_slot(slot: String) -> bool:
	if not VALID_SLOTS.has(slot):
		return false
	active_slot = slot
	return true


func get_active_weapon_def() -> Dictionary:
	match active_slot:
		"primary":
			return ItemCatalog.get_item(primary_id) if not primary_id.is_empty() else {}
		"secondary":
			return ItemCatalog.get_item(secondary_id) if not secondary_id.is_empty() else {}
		"tool":
			return ItemCatalog.get_item(tool_id) if not tool_id.is_empty() else {}
		"grenade":
			var gren_id: String = _find_backpack_item_by_category("explosive", GRENADE_PRIORITY)
			return ItemCatalog.get_item(gren_id) if not gren_id.is_empty() else {}
		"medical":
			var med_id: String = _find_backpack_item_by_category("medical", MEDICAL_PRIORITY)
			return ItemCatalog.get_item(med_id) if not med_id.is_empty() else {}
	return {}


func can_fire() -> bool:
	match active_slot:
		"primary":
			return not primary_id.is_empty() and ItemCatalog.has_item(primary_id) and primary_mag_rounds > 0
		"secondary":
			return not secondary_id.is_empty() and ItemCatalog.has_item(secondary_id) and secondary_mag_rounds > 0
		"grenade":
			return not _find_backpack_item_by_category("explosive", GRENADE_PRIORITY).is_empty()
	return false


func consume_round() -> bool:
	match active_slot:
		"primary":
			if primary_id.is_empty() or not ItemCatalog.has_item(primary_id) or primary_mag_rounds <= 0:
				return false
			primary_mag_rounds -= 1
			return true
		"secondary":
			if secondary_id.is_empty() or not ItemCatalog.has_item(secondary_id) or secondary_mag_rounds <= 0:
				return false
			secondary_mag_rounds -= 1
			return true
		"grenade":
			var gren_id: String = _find_backpack_item_by_category("explosive", GRENADE_PRIORITY)
			if gren_id.is_empty():
				return false
			return consume_backpack_item(gren_id, 1)
	return false


## Consumes 1 spare magazine of the active weapon's `ammo_id` from `backpack` and
## loads a full magazine (`mag_size`). Returns rounds loaded, or 0 if unable/already full.
func reload_active() -> int:
	var weapon_id: String = ""
	var cur_rounds: int = 0
	if active_slot == "primary":
		weapon_id = primary_id
		cur_rounds = primary_mag_rounds
	elif active_slot == "secondary":
		weapon_id = secondary_id
		cur_rounds = secondary_mag_rounds
	else:
		return 0

	if weapon_id.is_empty():
		return 0
	var weapon_def: Dictionary = ItemCatalog.get_item(weapon_id)
	if weapon_def.is_empty():
		return 0
	var mag_size: int = int(weapon_def.get("mag_size", 0))
	var ammo_id: String = String(weapon_def.get("ammo_id", ""))
	if mag_size <= 0 or ammo_id.is_empty():
		return 0
	if cur_rounds >= mag_size:
		return 0
	if not consume_backpack_item(ammo_id, 1):
		return 0

	if active_slot == "primary":
		primary_mag_rounds = mag_size
	else:
		secondary_mag_rounds = mag_size
	return mag_size


func has_tool(p_tool_id: String) -> bool:
	if p_tool_id.is_empty():
		return false
	if tool_id == p_tool_id:
		return true
	return _safe_int(backpack.get(p_tool_id, 0), 0) > 0


func consume_backpack_item(item_id: String, qty: int = 1) -> bool:
	if item_id.is_empty() or qty <= 0:
		return false
	var have: int = _safe_int(backpack.get(item_id, 0), 0)
	if have < qty:
		return false
	var left: int = have - qty
	if left > 0:
		backpack[item_id] = left
	else:
		backpack.erase(item_id)
	return true


func count_item(item_id: String) -> int:
	if item_id.is_empty():
		return 0
	var total: int = _safe_int(backpack.get(item_id, 0), 0)
	if primary_id == item_id:
		total += 1
	if secondary_id == item_id:
		total += 1
	if tool_id == item_id:
		total += 1
	if uniform_id == item_id and not uniform_id.is_empty():
		total += 1
	if has_gas_mask and item_id == "gas_mask":
		total += 1
	return total


# ==============================================================================
# Serialization (D10, D20)
# ==============================================================================

func serialize() -> Dictionary:
	var bp_out: Dictionary = {}
	for key in backpack.keys():
		var item_id: String = String(key)
		var qty: int = _safe_int(backpack[key], 0)
		if not item_id.is_empty() and qty > 0:
			bp_out[item_id] = qty
	return {
		"primary_id": primary_id,
		"primary_mag_rounds": primary_mag_rounds,
		"secondary_id": secondary_id,
		"secondary_mag_rounds": secondary_mag_rounds,
		"tool_id": tool_id,
		"uniform_id": uniform_id,
		"uniform_owned": _uniform_owned,
		"has_gas_mask": has_gas_mask,
		"backpack": bp_out,
		"active_slot": active_slot,
	}


func deserialize(data: Dictionary) -> void:
	primary_id = ""
	primary_mag_rounds = 0
	secondary_id = ""
	secondary_mag_rounds = 0
	tool_id = ""
	uniform_id = "uniform_infantry"
	_uniform_owned = false
	has_gas_mask = false
	backpack = {}
	active_slot = "primary"

	if data.is_empty():
		return

	var raw_primary: String = _safe_string(data.get("primary_id", ""), "")
	if not raw_primary.is_empty() and ItemCatalog.has_item(raw_primary):
		primary_id = raw_primary
		var p_max: int = int(ItemCatalog.get_item(primary_id).get("mag_size", 0))
		var p_rounds: int = maxi(0, _safe_int(data.get("primary_mag_rounds", 0), 0))
		primary_mag_rounds = mini(p_rounds, p_max) if p_max > 0 else 0

	var raw_secondary: String = _safe_string(data.get("secondary_id", ""), "")
	if not raw_secondary.is_empty() and ItemCatalog.has_item(raw_secondary):
		secondary_id = raw_secondary
		var s_max: int = int(ItemCatalog.get_item(secondary_id).get("mag_size", 0))
		var s_rounds: int = maxi(0, _safe_int(data.get("secondary_mag_rounds", 0), 0))
		secondary_mag_rounds = mini(s_rounds, s_max) if s_max > 0 else 0

	var raw_tool: String = _safe_string(data.get("tool_id", ""), "")
	if not raw_tool.is_empty() and ItemCatalog.has_item(raw_tool):
		tool_id = raw_tool

	var raw_uniform: String = _safe_string(data.get("uniform_id", ""), "")
	if not raw_uniform.is_empty() and ItemCatalog.has_item(raw_uniform):
		uniform_id = raw_uniform
	else:
		uniform_id = "uniform_infantry"

	if data.has("uniform_owned"):
		_uniform_owned = _safe_bool(data.get("uniform_owned", false), false)
	else:
		_uniform_owned = (not raw_uniform.is_empty() and ItemCatalog.has_item(raw_uniform))

	has_gas_mask = _safe_bool(data.get("has_gas_mask", false), false)

	var raw_bp: Variant = data.get("backpack", null)
	if raw_bp is Dictionary:
		var bp_dict: Dictionary = raw_bp
		for key in bp_dict.keys():
			if not (key is String or key is StringName):
				continue
			var item_id: String = String(key)
			if item_id.is_empty():
				continue
			var qty: int = _safe_int(bp_dict[key], 0)
			if qty > 0:
				backpack[item_id] = qty

	var raw_slot: String = _safe_string(data.get("active_slot", "primary"), "primary")
	active_slot = raw_slot if VALID_SLOTS.has(raw_slot) else "primary"


static func from_dict(data: Dictionary) -> SoldierLoadout:
	var lo := SoldierLoadout.new()
	lo.deserialize(data)
	return lo


# ==============================================================================
# Internal Helpers
# ==============================================================================

func _effective_item_weight(item_id: String) -> float:
	if item_id.is_empty():
		return 0.0
	var base_w: float = ItemCatalog.item_weight(item_id)
	if base_w <= 0.0:
		return 0.0
	if uniform_id == "uniform_medic":
		var med_def: Dictionary = ItemCatalog.get_item(item_id)
		if String(med_def.get("category", "")) == "medical":
			return base_w * MEDIC_WEIGHT_MULT
	elif uniform_id == "uniform_engineer":
		if ItemCatalog.has_material(item_id):
			return base_w * ENGINEER_WEIGHT_MULT
		var eng_def: Dictionary = ItemCatalog.get_item(item_id)
		if String(eng_def.get("category", "")) == "tool":
			return base_w * ENGINEER_WEIGHT_MULT
	return base_w


func _loaded_mag_weight_kg(weapon_id: String, rounds: int) -> float:
	if weapon_id.is_empty() or rounds <= 0:
		return 0.0
	var w_def: Dictionary = ItemCatalog.get_item(weapon_id)
	var mag_size: int = int(w_def.get("mag_size", 0))
	var ammo_id: String = String(w_def.get("ammo_id", ""))
	if mag_size <= 0 or ammo_id.is_empty():
		return 0.0
	var clamped_rounds: int = mini(rounds, mag_size)
	return _effective_item_weight(ammo_id) * (float(clamped_rounds) / float(mag_size))


func _store_item(item_id: String, qty: int) -> void:
	var remaining: int = qty
	if remaining <= 0 or item_id.is_empty():
		return

	var item_def: Dictionary = ItemCatalog.get_item(item_id)
	var slot_name: String = String(item_def.get("slot", ""))
	match slot_name:
		"primary":
			if primary_id.is_empty():
				primary_id = item_id
				primary_mag_rounds = 0
				remaining -= 1
		"secondary":
			if secondary_id.is_empty():
				secondary_id = item_id
				secondary_mag_rounds = 0
				remaining -= 1
		"tool":
			if tool_id.is_empty():
				tool_id = item_id
				remaining -= 1
		"uniform":
			if not _uniform_owned:
				uniform_id = item_id
				_uniform_owned = true
				remaining -= 1
			elif uniform_id != item_id:
				if not uniform_id.is_empty():
					_add_to_backpack(uniform_id, 1)
				uniform_id = item_id
				_uniform_owned = true
				remaining -= 1
		"head":
			if item_id == "gas_mask" and not has_gas_mask:
				has_gas_mask = true
				remaining -= 1

	if remaining > 0:
		_add_to_backpack(item_id, remaining)


func _add_to_backpack(item_id: String, qty: int) -> void:
	if item_id.is_empty() or qty <= 0:
		return
	backpack[item_id] = _safe_int(backpack.get(item_id, 0), 0) + qty


func _load_initial_magazine(slot_name: String) -> void:
	var weapon_id: String = primary_id if slot_name == "primary" else secondary_id
	if weapon_id.is_empty():
		return
	var w_def: Dictionary = ItemCatalog.get_item(weapon_id)
	var mag_size: int = int(w_def.get("mag_size", 0))
	var ammo_id: String = String(w_def.get("ammo_id", ""))
	if mag_size <= 0 or ammo_id.is_empty():
		return
	if consume_backpack_item(ammo_id, 1):
		if slot_name == "primary":
			primary_mag_rounds = mag_size
		else:
			secondary_mag_rounds = mag_size


func _return_loaded_full_mag(stockpile: Stockpile, weapon_id: String, rounds: int) -> int:
	if weapon_id.is_empty() or rounds <= 0:
		return 0
	var w_def: Dictionary = ItemCatalog.get_item(weapon_id)
	var mag_size: int = int(w_def.get("mag_size", 0))
	var ammo_id: String = String(w_def.get("ammo_id", ""))
	if mag_size <= 0 or ammo_id.is_empty():
		return 0
	if rounds >= mag_size and ItemCatalog.has_item(ammo_id):
		return stockpile.add_unboxed(ammo_id, 1)
	return 0


func _find_backpack_item_by_category(cat: String, priority: Array[String]) -> String:
	for p_id in priority:
		if _safe_int(backpack.get(p_id, 0), 0) > 0:
			return p_id
	var keys: Array[String] = []
	for k in backpack.keys():
		keys.append(String(k))
	keys.sort()
	for k in keys:
		if _safe_int(backpack.get(k, 0), 0) <= 0:
			continue
		var item_def: Dictionary = ItemCatalog.get_item(k)
		if String(item_def.get("category", "")) == cat:
			return k
	return ""


static func _safe_string(val: Variant, default_val: String = "") -> String:
	if val is String or val is StringName:
		return String(val)
	return default_val


static func _safe_int(val: Variant, default_val: int = 0) -> int:
	if val is int:
		return val
	if val is float:
		var f: float = val
		if is_nan(f) or is_inf(f) or f < -9.0e18 or f > 9.0e18:
			return default_val
		return int(f)
	if val is String:
		var s: String = val
		if s.is_valid_int():
			return int(s)
	return default_val


static func _safe_bool(val: Variant, default_val: bool = false) -> bool:
	if val is bool:
		return val
	return default_val
