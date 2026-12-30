class_name DeploymentManager
extends RefCounted
## Custom Arma Reforger-style Troop Deployment & Squad Roster Manager (A5, D3, D10, D11, docs/11).
## Zero fixed armies, zero assumed squad sizes: every soldier is deployed from real
## Soldier Supplies ("Shirts") and equipped from local Armory Stockpiles.
## Strictly inside scripts/core/ (depends only on ItemCatalog, Stockpile, SoldierLoadout).

signal squad_deployed(squad_id: String)
signal squad_updated(squad_id: String)
signal squad_disbanded(squad_id: String)
signal soldier_killed(soldier_id: String)

const ROLES: Array[String] = [
	"infantry",
	"fire_support",
	"at_hunter",
	"engineer",
	"logistics",
	"artillery",
	"armor",
	"recon",
	"medic",
]

const SHIRT_ITEM_ID: String = "soldier_supplies"
const HANDOFF_GRACE_SEC: float = 5.0 ## D3: 5.0 s AI Hold/Resume grace window after player handoff
const SERIALIZATION_VERSION: int = 1
const FORMATION_SPACING_M: float = 2.0 # assumption: lateral spawn spacing between deployed squad members

const _FIRST_NAMES: Array[String] = [
	"Arthur", "Thomas", "Walter", "Edward", "Henry", "Martin",
	"Victor", "Albert", "Joseph", "Ernest", "George", "Robert",
	"Daniel", "Samuel", "Peter", "Frank", "Louis", "Charles",
]

const _LAST_NAMES: Array[String] = [
	"Miller", "Ward", "Brooks", "Grant", "Reed", "Hayes",
	"Carter", "Shaw", "Stone", "Clarke", "Bates", "Turner",
	"Hale", "Marsh", "Cross", "Vance", "Fowler", "Kerr",
]

var soldiers: Dictionary = {} ## soldier_id: String -> Dictionary
var squads: Dictionary = {} ## squad_id: String -> Dictionary
var casualties: Array[Dictionary] = []

var _next_squad_seq: int = 1
var _next_soldier_seq: int = 1


# ==============================================================================
# Squad Deployment, Reinforcement, Disbandment & Roster Ops
# ==============================================================================

## Deploys a custom squad of any size >= 1 from `stockpile`.
## Auto-unboxes `soldier_supplies` crates if needed, deducts 1 shirt per soldier,
## equips each soldier's `SoldierLoadout` from `stockpile`, and assigns the first
## soldier as `leader_id`.
func deploy_squad(
	faction: String,
	hex_coord: Vector2i,
	spawn_pos: Vector3,
	stockpile: Stockpile,
	squad_name: String,
	role: String,
	member_kits: Array[String],
	vehicle_id: String = ""
) -> Dictionary:
	var clean_faction: String = faction.strip_edges()
	if clean_faction.is_empty():
		return _deploy_fail("Faction must not be empty.")
	if stockpile == null:
		return _deploy_fail("No stockpile available for deployment.")
	if member_kits.size() < 1:
		return _deploy_fail("At least one soldier kit is required to deploy a squad.")
	if not spawn_pos.is_finite():
		return _deploy_fail("Spawn position must be finite.")

	var resolved_role: String = role.strip_edges()
	if resolved_role.is_empty():
		resolved_role = "infantry"
	if not ROLES.has(resolved_role):
		return _deploy_fail("Unknown squad role: %s" % resolved_role)

	for kit_id in member_kits:
		if not ItemCatalog.has_kit(kit_id):
			return _deploy_fail("Unknown Armory kit: %s" % kit_id)

	var need_shirts: int = member_kits.size()
	var avail_shirts: int = _available_shirts(stockpile)
	if avail_shirts < need_shirts:
		return {
			"ok": false,
			"squad_id": "",
			"deployed": 0,
			"missing_gear": {SHIRT_ITEM_ID: need_shirts - avail_shirts},
			"reason": "Insufficient Soldier Supplies (need %d, have %d)." % [need_shirts, avail_shirts],
		}

	if not _consume_shirts(stockpile, need_shirts):
		return {
			"ok": false,
			"squad_id": "",
			"deployed": 0,
			"missing_gear": {SHIRT_ITEM_ID: need_shirts},
			"reason": "Failed to deduct Soldier Supplies from stockpile.",
		}

	var sq_seq: int = _next_squad_seq
	var squad_id: String = _alloc_squad_id()
	var resolved_name: String = squad_name.strip_edges()
	if resolved_name.is_empty():
		resolved_name = "Squad %d" % sq_seq

	var member_ids: Array[String] = []
	var missing_gear: Dictionary = {}
	for i in range(member_kits.size()):
		var kit_id: String = member_kits[i]
		var member_pos: Vector3 = spawn_pos + Vector3(float(i) * FORMATION_SPACING_M, 0.0, 0.0)
		var spawned: Dictionary = _spawn_soldier(
			clean_faction,
			squad_id,
			resolved_role,
			kit_id,
			member_pos,
			vehicle_id,
			stockpile
		)
		var sid: String = String(spawned["soldier_id"])
		member_ids.append(sid)
		_merge_missing(missing_gear, spawned["missing"] as Dictionary)

	var leader_id: String = member_ids[0]
	squads[squad_id] = {
		"id": squad_id,
		"name": resolved_name,
		"faction": clean_faction,
		"role": resolved_role,
		"hex_coord": hex_coord,
		"spawn_pos": spawn_pos,
		"member_ids": member_ids,
		"leader_id": leader_id,
		"vehicle_id": vehicle_id,
		"order_type": "HOLD",
		"order_target_pos": spawn_pos,
		"order_target_hex": hex_coord,
		"active": true,
	}

	squad_deployed.emit(squad_id)
	return {
		"ok": true,
		"squad_id": squad_id,
		"deployed": member_ids.size(),
		"missing_gear": missing_gear,
		"reason": "",
	}


## Reinforces an existing squad with additional soldiers using shirts + Armory kits from `stockpile`.
func reinforce_squad(squad_id: String, stockpile: Stockpile, kits: Array[String]) -> Dictionary:
	if not squads.has(squad_id):
		return {
			"ok": false,
			"squad_id": squad_id,
			"deployed": 0,
			"added_ids": [],
			"missing_gear": {},
			"reason": "Unknown squad: %s" % squad_id,
		}
	if stockpile == null:
		return {
			"ok": false,
			"squad_id": squad_id,
			"deployed": 0,
			"added_ids": [],
			"missing_gear": {},
			"reason": "No stockpile available for reinforcement.",
		}
	if kits.size() < 1:
		return {
			"ok": false,
			"squad_id": squad_id,
			"deployed": 0,
			"added_ids": [],
			"missing_gear": {},
			"reason": "At least one kit is required to reinforce a squad.",
		}
	for kit_id in kits:
		if not ItemCatalog.has_kit(kit_id):
			return {
				"ok": false,
				"squad_id": squad_id,
				"deployed": 0,
				"added_ids": [],
				"missing_gear": {},
				"reason": "Unknown Armory kit: %s" % kit_id,
			}

	var need_shirts: int = kits.size()
	var avail_shirts: int = _available_shirts(stockpile)
	if avail_shirts < need_shirts:
		return {
			"ok": false,
			"squad_id": squad_id,
			"deployed": 0,
			"added_ids": [],
			"missing_gear": {SHIRT_ITEM_ID: need_shirts - avail_shirts},
			"reason": "Insufficient Soldier Supplies (need %d, have %d)." % [need_shirts, avail_shirts],
		}

	if not _consume_shirts(stockpile, need_shirts):
		return {
			"ok": false,
			"squad_id": squad_id,
			"deployed": 0,
			"added_ids": [],
			"missing_gear": {SHIRT_ITEM_ID: need_shirts},
			"reason": "Failed to deduct Soldier Supplies from stockpile.",
		}

	var sq: Dictionary = squads[squad_id]
	var faction: String = String(sq["faction"])
	var role: String = String(sq["role"])
	var vehicle_id: String = String(sq.get("vehicle_id", ""))
	var base_pos: Vector3 = _safe_vec3(sq.get("spawn_pos", null), Vector3.ZERO)
	var members: Array = sq["member_ids"] as Array
	var existing_count: int = members.size()

	var added_ids: Array[String] = []
	var missing_gear: Dictionary = {}
	for i in range(kits.size()):
		var kit_id: String = kits[i]
		var member_pos: Vector3 = base_pos + Vector3(float(existing_count + i) * FORMATION_SPACING_M, 0.0, 0.0)
		var spawned: Dictionary = _spawn_soldier(
			faction,
			squad_id,
			role,
			kit_id,
			member_pos,
			vehicle_id,
			stockpile
		)
		var sid: String = String(spawned["soldier_id"])
		members.append(sid)
		added_ids.append(sid)
		_merge_missing(missing_gear, spawned["missing"] as Dictionary)

	var cur_leader: String = String(sq.get("leader_id", ""))
	if cur_leader.is_empty() or not _is_soldier_alive(cur_leader):
		sq["leader_id"] = _find_next_living_member(sq)

	squad_updated.emit(squad_id)
	return {
		"ok": true,
		"squad_id": squad_id,
		"deployed": added_ids.size(),
		"added_ids": added_ids,
		"missing_gear": missing_gear,
		"reason": "",
	}


## Disbands `squad_id`. When `stockpile` is provided, every surviving member returns
## their entire carried loadout AND 1 Soldier Supply ("Shirt") back to `stockpile`.
## KIA members do not return gear or shirts.
func disband_squad(squad_id: String, stockpile: Stockpile = null) -> Dictionary:
	if not squads.has(squad_id):
		return {
			"ok": false,
			"squad_id": squad_id,
			"survivors": 0,
			"shirts_returned": 0,
			"items_returned": 0,
			"reason": "Unknown squad: %s" % squad_id,
		}

	var sq: Dictionary = squads[squad_id]
	var raw_members: Variant = sq.get("member_ids", null)
	var members: Array = (raw_members as Array).duplicate() if raw_members is Array else []
	var survivors: int = 0
	var shirts_returned: int = 0
	var items_returned: int = 0

	for raw_sid in members:
		var sid: String = String(raw_sid)
		if not soldiers.has(sid):
			continue
		var sol: Dictionary = soldiers[sid]
		if bool(sol.get("alive", false)):
			survivors += 1
			if stockpile != null:
				var raw_lo: Variant = sol.get("loadout", null)
				if raw_lo is SoldierLoadout:
					items_returned += (raw_lo as SoldierLoadout).return_all_to(stockpile)
				shirts_returned += stockpile.add_unboxed(SHIRT_ITEM_ID, 1)
		soldiers.erase(sid)

	squads.erase(squad_id)
	squad_disbanded.emit(squad_id)
	return {
		"ok": true,
		"squad_id": squad_id,
		"survivors": survivors,
		"shirts_returned": shirts_returned,
		"items_returned": items_returned,
		"reason": "",
	}


## Transfers a living soldier to another squad of the same faction.
func transfer_soldier(soldier_id: String, target_squad_id: String) -> bool:
	if not soldiers.has(soldier_id) or not squads.has(target_squad_id):
		return false
	var sol: Dictionary = soldiers[soldier_id]
	if not bool(sol.get("alive", false)):
		return false

	var target_sq: Dictionary = squads[target_squad_id]
	if String(sol.get("faction", "")) != String(target_sq.get("faction", "")):
		return false

	var old_squad_id: String = String(sol.get("squad_id", ""))
	if old_squad_id == target_squad_id:
		return false

	if squads.has(old_squad_id):
		var old_sq: Dictionary = squads[old_squad_id]
		var old_members: Array = old_sq["member_ids"] as Array
		old_members.erase(soldier_id)
		if String(old_sq.get("leader_id", "")) == soldier_id:
			old_sq["leader_id"] = _find_next_living_member(old_sq)
		squad_updated.emit(old_squad_id)

	var target_members: Array = target_sq["member_ids"] as Array
	if not target_members.has(soldier_id):
		target_members.append(soldier_id)
	sol["squad_id"] = target_squad_id
	sol["role"] = String(target_sq.get("role", sol.get("role", "infantry")))

	var target_leader: String = String(target_sq.get("leader_id", ""))
	if target_leader.is_empty() or not _is_soldier_alive(target_leader):
		target_sq["leader_id"] = soldier_id

	squad_updated.emit(target_squad_id)
	return true


## Assigns a tactical order to `squad_id`.
func set_squad_order(
	squad_id: String,
	order_type: String,
	target_pos: Vector3,
	target_hex: Vector2i = Vector2i.ZERO
) -> bool:
	if not squads.has(squad_id):
		return false
	var clean_order: String = order_type.strip_edges()
	if clean_order.is_empty():
		return false
	if not target_pos.is_finite():
		return false

	var sq: Dictionary = squads[squad_id]
	sq["order_type"] = clean_order
	sq["order_target_pos"] = target_pos
	sq["order_target_hex"] = target_hex
	squad_updated.emit(squad_id)
	return true


## Marks `soldier_id` dead, promotes the next surviving squad member to `leader_id`
## if the leader fell, and appends a persistent entry to `casualties`.
func record_casualty(soldier_id: String, cause: String, sim_time_sec: float) -> void:
	if not soldiers.has(soldier_id):
		return
	var sol: Dictionary = soldiers[soldier_id]
	if not bool(sol.get("alive", false)):
		return

	sol["alive"] = false
	sol["downed"] = false
	sol["hp"] = 0.0
	sol["bleeding"] = 0.0
	sol["controller"] = "AI"
	sol["grace_hold_sec"] = 0.0

	var safe_time: float = sim_time_sec if (not is_nan(sim_time_sec) and not is_inf(sim_time_sec)) else 0.0
	var pos_val: Vector3 = _safe_vec3(sol.get("pos", null), Vector3.ZERO)
	var sq_id: String = String(sol.get("squad_id", ""))

	casualties.append({
		"soldier_id": soldier_id,
		"name": String(sol.get("name", "")),
		"faction": String(sol.get("faction", "")),
		"squad_id": sq_id,
		"role": String(sol.get("role", "")),
		"kit_id": String(sol.get("kit_id", "")),
		"cause": cause,
		"sim_time_sec": safe_time,
		"pos": pos_val,
	})

	if squads.has(sq_id):
		var sq: Dictionary = squads[sq_id]
		if String(sq.get("leader_id", "")) == soldier_id:
			sq["leader_id"] = _find_next_living_member(sq)
		squad_updated.emit(sq_id)

	soldier_killed.emit(soldier_id)


## Switches a living soldier's controller between `"PLAYER"` and `"AI"`.
## Switching to `"AI"` initializes the exact 5.0 s D3 Hold/Resume grace window.
func set_controller(soldier_id: String, controller: String) -> bool:
	if not soldiers.has(soldier_id):
		return false
	if controller != "PLAYER" and controller != "AI":
		return false
	var sol: Dictionary = soldiers[soldier_id]
	if not bool(sol.get("alive", false)):
		return false

	if controller == "PLAYER":
		for other_id in soldiers.keys():
			var oid: String = String(other_id)
			if oid == soldier_id:
				continue
			var other: Dictionary = soldiers[oid]
			if bool(other.get("alive", false)) and String(other.get("controller", "AI")) == "PLAYER":
				other["controller"] = "AI"
				other["grace_hold_sec"] = HANDOFF_GRACE_SEC
		sol["controller"] = "PLAYER"
		sol["grace_hold_sec"] = 0.0
	else:
		sol["controller"] = "AI"
		sol["grace_hold_sec"] = HANDOFF_GRACE_SEC
	return true


## Advances simulation timers scaled by `dt_sim` (delta * GameState.time_speed).
## Rejects non-finite and non-positive steps so D4 pause (`0.0`) freezes timers cleanly.
func tick(dt_sim: float) -> void:
	if is_nan(dt_sim) or is_inf(dt_sim) or dt_sim <= 0.0:
		return
	for sid in soldiers.keys():
		var sol: Dictionary = soldiers[sid]
		var grace: float = _safe_float(sol.get("grace_hold_sec", 0.0), 0.0)
		if grace > 0.0:
			sol["grace_hold_sec"] = maxf(0.0, grace - dt_sim)


# ==============================================================================
# Queries
# ==============================================================================

func squads_for_faction(faction: String) -> Array[Dictionary]:
	var keys: Array[String] = _sorted_keys(squads)
	var out: Array[Dictionary] = []
	for sq_id in keys:
		var sq: Dictionary = squads[sq_id]
		if String(sq.get("faction", "")) == faction:
			out.append(sq)
	return out


func soldiers_in_squad(squad_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not squads.has(squad_id):
		return out
	var sq: Dictionary = squads[squad_id]
	var raw_members: Variant = sq.get("member_ids", null)
	if not (raw_members is Array):
		return out
	for raw_sid in raw_members as Array:
		var sid: String = String(raw_sid)
		if soldiers.has(sid):
			out.append(soldiers[sid] as Dictionary)
	return out


func living_count(faction: String) -> int:
	var total: int = 0
	for sid in soldiers.keys():
		var sol: Dictionary = soldiers[sid]
		if String(sol.get("faction", "")) == faction and bool(sol.get("alive", false)):
			total += 1
	return total


func find_soldier(soldier_id: String) -> Dictionary:
	if not soldiers.has(soldier_id):
		return {}
	return soldiers[soldier_id] as Dictionary


# ==============================================================================
# Serialization (D10, D20)
# ==============================================================================

func serialize() -> Dictionary:
	var soldiers_out: Dictionary = {}
	for sid in _sorted_keys(soldiers):
		var sol: Dictionary = soldiers[sid]
		var pos: Vector3 = _safe_vec3(sol.get("pos", null), Vector3.ZERO)
		var raw_lo: Variant = sol.get("loadout", null)
		var lo_dict: Dictionary = (raw_lo as SoldierLoadout).serialize() if raw_lo is SoldierLoadout else SoldierLoadout.new().serialize()
		soldiers_out[sid] = {
			"id": String(sol.get("id", sid)),
			"name": String(sol.get("name", "")),
			"faction": String(sol.get("faction", "")),
			"squad_id": String(sol.get("squad_id", "")),
			"role": String(sol.get("role", "infantry")),
			"kit_id": String(sol.get("kit_id", "")),
			"pos": [pos.x, pos.y, pos.z],
			"hp": _safe_float(sol.get("hp", 100.0), 100.0),
			"stamina": _safe_float(sol.get("stamina", 100.0), 100.0),
			"suppression": _safe_float(sol.get("suppression", 0.0), 0.0),
			"morale": _safe_float(sol.get("morale", 1.0), 1.0),
			"bleeding": _safe_float(sol.get("bleeding", 0.0), 0.0),
			"downed": _safe_bool(sol.get("downed", false), false),
			"alive": _safe_bool(sol.get("alive", true), true),
			"controller": String(sol.get("controller", "AI")),
			"grace_hold_sec": _safe_float(sol.get("grace_hold_sec", 0.0), 0.0),
			"vehicle_id": String(sol.get("vehicle_id", "")),
			"seat_idx": _safe_int(sol.get("seat_idx", -1), -1),
			"loadout": lo_dict,
		}

	var squads_out: Dictionary = {}
	for sq_id in _sorted_keys(squads):
		var sq: Dictionary = squads[sq_id]
		var hc: Vector2i = _safe_vec2i(sq.get("hex_coord", null), Vector2i.ZERO)
		var sp: Vector3 = _safe_vec3(sq.get("spawn_pos", null), Vector3.ZERO)
		var op: Vector3 = _safe_vec3(sq.get("order_target_pos", null), sp)
		var oh: Vector2i = _safe_vec2i(sq.get("order_target_hex", null), hc)
		var mids: Array = []
		var raw_mids: Variant = sq.get("member_ids", null)
		if raw_mids is Array:
			for m in raw_mids as Array:
				mids.append(String(m))
		squads_out[sq_id] = {
			"id": String(sq.get("id", sq_id)),
			"name": String(sq.get("name", "")),
			"faction": String(sq.get("faction", "")),
			"role": String(sq.get("role", "infantry")),
			"hex_coord": [hc.x, hc.y],
			"spawn_pos": [sp.x, sp.y, sp.z],
			"member_ids": mids,
			"leader_id": String(sq.get("leader_id", "")),
			"vehicle_id": String(sq.get("vehicle_id", "")),
			"order_type": String(sq.get("order_type", "HOLD")),
			"order_target_pos": [op.x, op.y, op.z],
			"order_target_hex": [oh.x, oh.y],
			"active": _safe_bool(sq.get("active", true), true),
		}

	var casualties_out: Array = []
	for cas in casualties:
		var cpos: Vector3 = _safe_vec3(cas.get("pos", null), Vector3.ZERO)
		casualties_out.append({
			"soldier_id": String(cas.get("soldier_id", "")),
			"name": String(cas.get("name", "")),
			"faction": String(cas.get("faction", "")),
			"squad_id": String(cas.get("squad_id", "")),
			"role": String(cas.get("role", "")),
			"kit_id": String(cas.get("kit_id", "")),
			"cause": String(cas.get("cause", "")),
			"sim_time_sec": _safe_float(cas.get("sim_time_sec", 0.0), 0.0),
			"pos": [cpos.x, cpos.y, cpos.z],
		})

	return {
		"version": SERIALIZATION_VERSION,
		"next_squad_seq": _next_squad_seq,
		"next_soldier_seq": _next_soldier_seq,
		"soldiers": soldiers_out,
		"squads": squads_out,
		"casualties": casualties_out,
	}


func deserialize(data: Dictionary) -> void:
	soldiers.clear()
	squads.clear()
	casualties.clear()
	_next_squad_seq = 1
	_next_soldier_seq = 1

	if data.is_empty():
		return

	_next_squad_seq = maxi(1, _safe_int(data.get("next_squad_seq", 1), 1))
	_next_soldier_seq = maxi(1, _safe_int(data.get("next_soldier_seq", 1), 1))

	# 1. Restore soldiers defensively (accepts Dictionary or Array of Dictionaries).
	var raw_soldiers: Variant = data.get("soldiers", null)
	var sol_entries: Array = _collect_dict_entries(raw_soldiers)
	for entry in sol_entries:
		var d: Dictionary = entry
		var sid: String = _safe_string(d.get("id", ""), "").strip_edges()
		if sid.is_empty():
			continue

		var lo := SoldierLoadout.new()
		var raw_lo: Variant = d.get("loadout", null)
		if raw_lo is Dictionary:
			lo.deserialize(raw_lo as Dictionary)

		var raw_role: String = _safe_string(d.get("role", "infantry"), "infantry")
		var clean_role: String = raw_role if ROLES.has(raw_role) else "infantry"
		var raw_ctrl: String = _safe_string(d.get("controller", "AI"), "AI")
		var clean_ctrl: String = "PLAYER" if raw_ctrl == "PLAYER" else "AI"
		var is_alive: bool = _safe_bool(d.get("alive", true), true)
		var clean_hp: float = clampf(_safe_float(d.get("hp", 100.0), 100.0), 0.0, 100.0)
		if not is_alive:
			clean_hp = 0.0
			clean_ctrl = "AI"

		soldiers[sid] = {
			"id": sid,
			"name": _safe_string(d.get("name", ""), ""),
			"faction": _safe_string(d.get("faction", ""), ""),
			"squad_id": _safe_string(d.get("squad_id", ""), ""),
			"role": clean_role,
			"kit_id": _safe_string(d.get("kit_id", ""), ""),
			"pos": _safe_vec3(d.get("pos", null), Vector3.ZERO),
			"hp": clean_hp,
			"stamina": clampf(_safe_float(d.get("stamina", 100.0), 100.0), 0.0, 100.0),
			"suppression": clampf(_safe_float(d.get("suppression", 0.0), 0.0), 0.0, 1.0),
			"morale": clampf(_safe_float(d.get("morale", 1.0), 1.0), 0.0, 1.0),
			"bleeding": maxf(0.0, _safe_float(d.get("bleeding", 0.0), 0.0)),
			"downed": _safe_bool(d.get("downed", false), false) if is_alive else false,
			"alive": is_alive,
			"controller": clean_ctrl,
			"grace_hold_sec": maxf(0.0, _safe_float(d.get("grace_hold_sec", 0.0), 0.0)) if is_alive else 0.0,
			"vehicle_id": _safe_string(d.get("vehicle_id", ""), ""),
			"seat_idx": _safe_int(d.get("seat_idx", -1), -1),
			"loadout": lo,
		}
		var sol_num: int = _extract_trailing_int(sid)
		if sol_num >= 0:
			_next_soldier_seq = maxi(_next_soldier_seq, sol_num + 1)

	# 2. Restore squads defensively (accepts Dictionary or Array of Dictionaries).
	var raw_squads: Variant = data.get("squads", null)
	var sq_entries: Array = _collect_dict_entries(raw_squads)
	for entry in sq_entries:
		var d: Dictionary = entry
		var sq_id: String = _safe_string(d.get("id", ""), "").strip_edges()
		if sq_id.is_empty():
			continue

		var raw_role: String = _safe_string(d.get("role", "infantry"), "infantry")
		var clean_role: String = raw_role if ROLES.has(raw_role) else "infantry"
		var hc: Vector2i = _safe_vec2i(d.get("hex_coord", null), Vector2i.ZERO)
		var sp: Vector3 = _safe_vec3(d.get("spawn_pos", null), Vector3.ZERO)
		var op: Vector3 = _safe_vec3(d.get("order_target_pos", null), sp)
		var oh: Vector2i = _safe_vec2i(d.get("order_target_hex", null), hc)

		var clean_members: Array[String] = []
		var seen: Dictionary = {}
		var raw_mids: Variant = d.get("member_ids", null)
		if raw_mids is Array:
			for raw_m in raw_mids as Array:
				var mid: String = _safe_string(raw_m, "").strip_edges()
				if mid.is_empty() or seen.has(mid) or not soldiers.has(mid):
					continue
				seen[mid] = true
				clean_members.append(mid)

		var leader_id: String = _safe_string(d.get("leader_id", ""), "").strip_edges()
		if leader_id.is_empty() or not clean_members.has(leader_id) or not _is_soldier_alive(leader_id):
			leader_id = _find_next_living_member_from_ids(clean_members)

		var order_type: String = _safe_string(d.get("order_type", "HOLD"), "HOLD").strip_edges()
		if order_type.is_empty():
			order_type = "HOLD"

		squads[sq_id] = {
			"id": sq_id,
			"name": _safe_string(d.get("name", sq_id), sq_id),
			"faction": _safe_string(d.get("faction", ""), ""),
			"role": clean_role,
			"hex_coord": hc,
			"spawn_pos": sp,
			"member_ids": clean_members,
			"leader_id": leader_id,
			"vehicle_id": _safe_string(d.get("vehicle_id", ""), ""),
			"order_type": order_type,
			"order_target_pos": op,
			"order_target_hex": oh,
			"active": _safe_bool(d.get("active", true), true),
		}
		var sq_num: int = _extract_trailing_int(sq_id)
		if sq_num >= 0:
			_next_squad_seq = maxi(_next_squad_seq, sq_num + 1)

	# 3. Restore casualty ledger defensively and advance soldier ID counter past KIA IDs too.
	var raw_cas: Variant = data.get("casualties", null)
	if raw_cas is Array:
		for raw_c in raw_cas as Array:
			if not (raw_c is Dictionary):
				continue
			var c: Dictionary = raw_c
			var c_sid: String = _safe_string(c.get("soldier_id", ""), "").strip_edges()
			if c_sid.is_empty():
				continue
			casualties.append({
				"soldier_id": c_sid,
				"name": _safe_string(c.get("name", ""), ""),
				"faction": _safe_string(c.get("faction", ""), ""),
				"squad_id": _safe_string(c.get("squad_id", ""), ""),
				"role": _safe_string(c.get("role", ""), ""),
				"kit_id": _safe_string(c.get("kit_id", ""), ""),
				"cause": _safe_string(c.get("cause", ""), ""),
				"sim_time_sec": maxf(0.0, _safe_float(c.get("sim_time_sec", 0.0), 0.0)),
				"pos": _safe_vec3(c.get("pos", null), Vector3.ZERO),
			})
			var cas_num: int = _extract_trailing_int(c_sid)
			if cas_num >= 0:
				_next_soldier_seq = maxi(_next_soldier_seq, cas_num + 1)


# ==============================================================================
# Internal Helpers
# ==============================================================================

func _spawn_soldier(
	faction: String,
	squad_id: String,
	role: String,
	kit_id: String,
	pos: Vector3,
	vehicle_id: String,
	stockpile: Stockpile
) -> Dictionary:
	var seq_num: int = _next_soldier_seq
	var sid: String = _alloc_soldier_id()
	var sname: String = _generate_soldier_name(seq_num)

	var loadout := SoldierLoadout.new()
	var eq_res: Dictionary = loadout.equip_from_stockpile(stockpile, kit_id)
	var missing: Dictionary = {}
	var raw_missing: Variant = eq_res.get("missing", null)
	if raw_missing is Dictionary:
		missing = raw_missing as Dictionary

	soldiers[sid] = {
		"id": sid,
		"name": sname,
		"faction": faction,
		"squad_id": squad_id,
		"role": role,
		"kit_id": kit_id,
		"pos": pos,
		"hp": 100.0,
		"stamina": 100.0,
		"suppression": 0.0,
		"morale": 1.0,
		"bleeding": 0.0,
		"downed": false,
		"alive": true,
		"controller": "AI",
		"grace_hold_sec": 0.0,
		"vehicle_id": vehicle_id,
		"seat_idx": -1,
		"loadout": loadout,
	}
	return {"soldier_id": sid, "missing": missing}


func _alloc_squad_id() -> String:
	var out: String = "sq_%d" % _next_squad_seq
	_next_squad_seq += 1
	return out


func _alloc_soldier_id() -> String:
	var out: String = "sol_%d" % _next_soldier_seq
	_next_soldier_seq += 1
	return out


func _is_soldier_alive(soldier_id: String) -> bool:
	if not soldiers.has(soldier_id):
		return false
	return bool((soldiers[soldier_id] as Dictionary).get("alive", false))


func _find_next_living_member(sq: Dictionary) -> String:
	var raw_mids: Variant = sq.get("member_ids", null)
	if not (raw_mids is Array):
		return ""
	var ids: Array[String] = []
	for m in raw_mids as Array:
		ids.append(String(m))
	return _find_next_living_member_from_ids(ids)


func _find_next_living_member_from_ids(member_ids: Array[String]) -> String:
	for mid in member_ids:
		if _is_soldier_alive(mid):
			return mid
	return ""


static func _available_shirts(stockpile: Stockpile) -> int:
	var unboxed_qty: int = stockpile.get_unboxed(SHIRT_ITEM_ID)
	var crate_qty: int = stockpile.get_crates(SHIRT_ITEM_ID)
	var per_crate: int = ItemCatalog.crate_size(SHIRT_ITEM_ID)
	return unboxed_qty + crate_qty * per_crate


static func _consume_shirts(stockpile: Stockpile, count: int) -> bool:
	if count <= 0:
		return false
	while stockpile.get_unboxed(SHIRT_ITEM_ID) < count and stockpile.get_crates(SHIRT_ITEM_ID) > 0:
		if stockpile.unbox_crates(SHIRT_ITEM_ID, 1) <= 0:
			break
	if stockpile.get_unboxed(SHIRT_ITEM_ID) < count:
		return false
	return stockpile.take_unboxed(SHIRT_ITEM_ID, count) == count


static func _merge_missing(target: Dictionary, addition: Dictionary) -> void:
	for key in addition.keys():
		var k: String = String(key)
		var q: int = _safe_int(addition[key], 0)
		if q > 0:
			target[k] = _safe_int(target.get(k, 0), 0) + q


static func _deploy_fail(reason: String) -> Dictionary:
	return {
		"ok": false,
		"squad_id": "",
		"deployed": 0,
		"missing_gear": {},
		"reason": reason,
	}


static func _generate_soldier_name(seq_num: int) -> String:
	var idx: int = maxi(0, seq_num - 1)
	var first_idx: int = idx % _FIRST_NAMES.size()
	@warning_ignore("integer_division")
	var last_idx: int = (idx + idx / _FIRST_NAMES.size()) % _LAST_NAMES.size()
	return "%s %s" % [_FIRST_NAMES[first_idx], _LAST_NAMES[last_idx]]


static func _sorted_keys(dict: Dictionary) -> Array[String]:
	var keys: Array[String] = []
	for k in dict.keys():
		keys.append(String(k))
	keys.sort()
	return keys


static func _collect_dict_entries(raw: Variant) -> Array:
	var out: Array = []
	if raw is Dictionary:
		var d: Dictionary = raw
		for key in d.keys():
			var val: Variant = d[key]
			if val is Dictionary:
				var entry: Dictionary = (val as Dictionary).duplicate(false)
				if not entry.has("id") and (key is String or key is StringName):
					entry["id"] = String(key)
				out.append(entry)
	elif raw is Array:
		for item in raw as Array:
			if item is Dictionary:
				out.append(item)
	return out


static func _extract_trailing_int(id_str: String) -> int:
	var idx: int = id_str.rfind("_")
	if idx < 0 or idx >= id_str.length() - 1:
		return -1
	var suffix: String = id_str.substr(idx + 1)
	if suffix.is_valid_int():
		return int(suffix)
	return -1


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


static func _safe_float(val: Variant, default_val: float = 0.0) -> float:
	if val is float:
		var f: float = val
		if is_nan(f) or is_inf(f):
			return default_val
		return f
	if val is int:
		return float(val)
	if val is String:
		var s: String = val
		if s.is_valid_float():
			var parsed: float = float(s)
			if is_nan(parsed) or is_inf(parsed):
				return default_val
			return parsed
	return default_val


static func _safe_bool(val: Variant, default_val: bool = false) -> bool:
	if val is bool:
		return val
	return default_val


static func _safe_vec3(val: Variant, default_val: Vector3 = Vector3.ZERO) -> Vector3:
	if val is Vector3:
		var v: Vector3 = val
		return v if v.is_finite() else default_val
	if val is Array:
		var arr: Array = val
		if arr.size() >= 3:
			var out := Vector3(
				_safe_float(arr[0], default_val.x),
				_safe_float(arr[1], default_val.y),
				_safe_float(arr[2], default_val.z)
			)
			return out if out.is_finite() else default_val
	if val is Dictionary:
		var d: Dictionary = val
		var out := Vector3(
			_safe_float(d.get("x", default_val.x), default_val.x),
			_safe_float(d.get("y", default_val.y), default_val.y),
			_safe_float(d.get("z", default_val.z), default_val.z)
		)
		return out if out.is_finite() else default_val
	return default_val


static func _safe_vec2i(val: Variant, default_val: Vector2i = Vector2i.ZERO) -> Vector2i:
	if val is Vector2i:
		return val
	if val is Vector2:
		var v2: Vector2 = val
		if v2.is_finite():
			return Vector2i(int(v2.x), int(v2.y))
		return default_val
	if val is Array:
		var arr: Array = val
		if arr.size() >= 2:
			return Vector2i(_safe_int(arr[0], default_val.x), _safe_int(arr[1], default_val.y))
	if val is Dictionary:
		var d: Dictionary = val
		if d.has("q") and d.has("r"):
			return Vector2i(_safe_int(d["q"], default_val.x), _safe_int(d["r"], default_val.y))
		return Vector2i(_safe_int(d.get("x", default_val.x), default_val.x), _safe_int(d.get("y", default_val.y), default_val.y))
	return default_val
