class_name StrategicAI
extends RefCounted
## Strict Fog-of-War Grand Strategy Commander & Acting Friendly Commander (A3, A4, A5, D3, D4, D11, D12, D20).
## Drives BOTH:
##   - Enemy Grand Strategy Commander (`is_acting_commander = false`)
##   - Acting Friendly Commander (`is_acting_commander = true`, strictly preserves all player blueprints per D3)
##
## STRICT D12 SYMMETRIC FOG-OF-WAR CONTRACT:
## Reads ONLY `hex_world.get_intel_for(faction, coord)` and its own faction's owned hexes,
## stockpiles, and structures. NEVER inspects raw unspotted enemy hex ownership or strength.
## Layer: scripts/ai/ (depends only on scripts/core/ and scripts/ai/).

const SERIALIZATION_VERSION: int = 1
const MAX_DECISION_LOG: int = 64

const DIR_DEFEND: String = "DEFEND"
const DIR_REINFORCE_ENCIRCLED: String = "REINFORCE_ENCIRCLED"
const DIR_PROBE_UNSPOTTED: String = "PROBE_UNSPOTTED"
const DIR_ASSAULT_WEAK_HEX: String = "ASSAULT_WEAK_HEX"
const DIR_HOLD_ECONOMY: String = "HOLD_ECONOMY"

const ALL_DIRECTIVES: Array[String] = [
	DIR_DEFEND,
	DIR_REINFORCE_ENCIRCLED,
	DIR_PROBE_UNSPOTTED,
	DIR_ASSAULT_WEAK_HEX,
	DIR_HOLD_ECONOMY,
]

const DOCTRINES: Array[String] = [
	"methodical",
	"aggressive",
	"fortress",
	"maneuver",
]

# assumption: doctrine posture tuning for operational risk, fortifications, and recon tempo
const DOCTRINE_PROFILES: Dictionary = {
	"methodical": {
		"assault_max_enemy_force": 50.0,
		"defend_force_bias": 1.0,
		"fortify_budget_per_tick": 2,
		"target_garrisons_per_front_hex": 2,
		"probe_weight": 0.85,
		"max_probes": 3,
	},
	"aggressive": {
		"assault_max_enemy_force": 75.0,
		"defend_force_bias": 0.75,
		"fortify_budget_per_tick": 1,
		"target_garrisons_per_front_hex": 1,
		"probe_weight": 0.95,
		"max_probes": 4,
	},
	"fortress": {
		"assault_max_enemy_force": 30.0,
		"defend_force_bias": 1.35,
		"fortify_budget_per_tick": 3,
		"target_garrisons_per_front_hex": 3,
		"probe_weight": 0.60,
		"max_probes": 2,
	},
	"maneuver": {
		"assault_max_enemy_force": 60.0,
		"defend_force_bias": 0.90,
		"fortify_budget_per_tick": 2,
		"target_garrisons_per_front_hex": 1,
		"probe_weight": 1.15,
		"max_probes": 4,
	},
}

const MAX_REFINERY_QUEUES_PER_FACILITY: int = 4
const MAX_REFINE_ORDERS_PER_TICK: int = 3
const REFINE_BATCH_RAW_CAP: int = 200
const MAX_FACTORY_LINE_QUEUE: int = 3
const NORMAL_FACTORY_BATCH_CAP: int = 5
const GARRISON_DEF_CYCLE: Array[String] = ["rifle_garrison", "mg_garrison", "at_garrison"]

const CORE_DEF_IDS: Array[String] = ["bunker_core", "fob", "town_hall", "relic_base"]
const GARRISON_DEF_IDS: Array[String] = [
	"rifle_garrison",
	"mg_garrison",
	"at_garrison",
	"rifle_pillbox",
	"mg_pillbox",
	"at_pillbox",
]

var doctrine: String = "methodical":
	set(value):
		var clean: String = value.strip_edges().to_lower()
		doctrine = clean if DOCTRINES.has(clean) else "methodical"

var is_acting_commander: bool = false
var rng_seed: int = 1944
var sim_time_sec: float = 0.0
var tick_count: int = 0
var decision_log: Array[Dictionary] = []
var last_directives: Array[Dictionary] = []
var built_struct_ids: Array[String] = []

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init(
	p_doctrine: String = "methodical",
	p_is_acting_commander: bool = false,
	p_seed: int = 1944
) -> void:
	doctrine = p_doctrine
	is_acting_commander = p_is_acting_commander
	rng_seed = p_seed & 0x7fffffff
	_rng.seed = maxi(1, rng_seed)


func get_doctrine_profile() -> Dictionary:
	return (DOCTRINE_PROFILES.get(doctrine, DOCTRINE_PROFILES["methodical"]) as Dictionary).duplicate(true)


# ==============================================================================
# Main Strategic Planning Tick (D3, D4, D11, D12)
# ==============================================================================

## Advances strategic AI by `dt_sim` (caller-scaled by delta * GameState.time_speed).
## Strictly reads ONLY `hex_world.get_intel_for(faction, coord)` and own faction's assets.
## When `is_acting_commander == true`, strictly preserves all existing player blueprints.
func plan_tick(
	faction: String,
	hex_world: HexWorld,
	economy: LogisticsEconomy,
	base_builder: BaseBuilder,
	dt_sim: float
) -> Dictionary:
	var clean_faction: String = faction.strip_edges()
	var empty_econ: Dictionary = {
		"refined": [] as Array[Dictionary],
		"produced": [] as Array[Dictionary],
		"convoys_dispatched": [] as Array[String],
	}
	var empty_builds: Array[Dictionary] = []

	# D4: paused simulation (dt_sim <= 0.0) performs zero mutations
	if dt_sim <= 0.0 or clean_faction.is_empty():
		return {
			"faction": clean_faction,
			"doctrine": doctrine,
			"is_acting_commander": is_acting_commander,
			"sim_time_sec": sim_time_sec,
			"paused": dt_sim <= 0.0,
			"known_threats": [] as Array[Dictionary],
			"known_threat_count": 0,
			"own_hex_count": 0,
			"encircled_hexes": [] as Array[Vector2i],
			"unspotted_border_hexes": [] as Array[Vector2i],
			"directives": last_directives.duplicate(true),
			"economy_actions": empty_econ,
			"build_actions": empty_builds,
			"decision_log": decision_log.duplicate(true),
		}

	sim_time_sec += dt_sim
	tick_count += 1
	_rng.seed = _derive_tick_seed(rng_seed, tick_count)

	var profile: Dictionary = DOCTRINE_PROFILES.get(doctrine, DOCTRINE_PROFILES["methodical"])

	# 1. Strict D12 Perception: inspect ONLY faction-filtered intel + own owned hexes
	var perception: Dictionary = _perceive_theater(clean_faction, hex_world)
	var own_hex_set: Dictionary = perception["own_hex_set"]
	var own_hexes: Array[Vector2i] = perception["own_hexes"]
	var encircled_hexes: Array[Vector2i] = perception["encircled_hexes"]
	var frontline_hexes: Array[Vector2i] = perception["frontline_hexes"]
	var threatened_frontline: Array[Dictionary] = perception["threatened_frontline"]
	var unspotted_border_hexes: Array[Vector2i] = perception["unspotted_border_hexes"]
	var spotted_threats: Array[Dictionary] = perception["spotted_threats"]

	# 2. Logistics Economy Automation (Refinery -> Factory -> Standing-Order Convoys)
	var economy_actions: Dictionary = _plan_economy(clean_faction, hex_world, economy, own_hex_set)

	# 3. Fortification & Base Building (strictly non-destructive; preserves player blueprints per D3)
	var build_actions: Array[Dictionary] = _plan_fortifications(
		clean_faction,
		hex_world,
		base_builder,
		threatened_frontline,
		frontline_hexes,
		profile
	)

	# 4. Operational Hex Directives
	var directives: Array[Dictionary] = _plan_operational_directives(
		clean_faction,
		hex_world,
		perception,
		profile
	)
	last_directives = directives.duplicate(true)

	if not directives.is_empty():
		var top: Dictionary = directives[0]
		_log_decision(
			clean_faction,
			"operations",
			"Top order %s at %s -> %s (%s)" % [
				String(top["directive"]),
				HexMath.coord_key(top["hex_coord"] as Vector2i),
				HexMath.coord_key(top["target_coord"] as Vector2i),
				String(top["reason"]),
			],
			top["hex_coord"] as Vector2i
		)

	return {
		"faction": clean_faction,
		"doctrine": doctrine,
		"is_acting_commander": is_acting_commander,
		"sim_time_sec": sim_time_sec,
		"paused": false,
		"known_threats": spotted_threats,
		"known_threat_count": spotted_threats.size(),
		"own_hex_count": own_hexes.size(),
		"encircled_hexes": encircled_hexes,
		"unspotted_border_hexes": unspotted_border_hexes,
		"directives": directives,
		"economy_actions": economy_actions,
		"build_actions": build_actions,
		"decision_log": decision_log.duplicate(true),
	}


# ==============================================================================
# Step 1: Strict D12 Fog-of-War Theater Perception
# ==============================================================================

func _perceive_theater(faction: String, hex_world: HexWorld) -> Dictionary:
	var own_hex_set: Dictionary = {}
	var own_hexes: Array[Vector2i] = []
	var encircled_hexes: Array[Vector2i] = []
	var frontline_hexes: Array[Vector2i] = []
	var threatened_frontline: Array[Dictionary] = []
	var unspotted_border_set: Dictionary = {}
	var unspotted_border_hexes: Array[Vector2i] = []
	var spotted_threats: Array[Dictionary] = []
	var spotted_threat_map: Dictionary = {}

	if hex_world == null:
		return {
			"own_hex_set": own_hex_set,
			"own_hexes": own_hexes,
			"encircled_hexes": encircled_hexes,
			"frontline_hexes": frontline_hexes,
			"threatened_frontline": threatened_frontline,
			"unspotted_border_hexes": unspotted_border_hexes,
			"spotted_threats": spotted_threats,
			"spotted_threat_map": spotted_threat_map,
		}

	# First pass: strictly read hex_world.get_intel_for(faction, coord) ONLY.
	for coord in hex_world.ordered_coords:
		var intel: Dictionary = hex_world.get_intel_for(faction, coord)
		if not bool(intel.get("spotted", false)):
			continue
		var seen_owner: String = String(intel.get("owner", "unknown"))
		if seen_owner == faction:
			# Verify own hex still belongs to us without reading any enemy fields
			var own_reg: Dictionary = hex_world.get_region(coord)
			if own_reg.is_empty() or bool(own_reg.get("is_water", false)):
				continue
			if String(own_reg.get("owner", "")) != faction:
				continue
			own_hex_set[coord] = true
			own_hexes.append(coord)
			if bool(own_reg.get("is_encircled", false)):
				encircled_hexes.append(coord)
		elif seen_owner != "neutral" and seen_owner != "unknown" and not seen_owner.is_empty():
			var threat_rec: Dictionary = {
				"coord": coord,
				"owner": seen_owner,
				"force_estimate": float(intel.get("force_estimate", 0.0)),
				"watchtower_coverage": float(intel.get("watchtower_coverage", 0.0)),
				"is_contested": bool(intel.get("is_contested", false)),
				"is_encircled": bool(intel.get("is_encircled", false)),
				"reported_at_sec": float(intel.get("reported_at_sec", -1.0)),
				"age_sec": maxf(0.0, hex_world.sim_time_sec - float(intel.get("reported_at_sec", hex_world.sim_time_sec))),
				"source": String(intel.get("source", "recon")),
			}
			spotted_threats.append(threat_rec)
			spotted_threat_map[coord] = threat_rec

	# Second pass: classify our own frontline borders, adjacent spotted threats, and unspotted neighbors.
	for coord in own_hexes:
		var borders_non_own: bool = false
		var adj_threat_force: float = 0.0
		var adj_max_threat: float = 0.0
		var primary_threat_coord: Vector2i = coord
		var has_adj_threat: bool = false

		for n in HexMath.neighbors(coord):
			if not hex_world.has_hex(n):
				continue
			# Static paper-map geography only (is_water); NEVER read unspotted owner/strength.
			var geo: Dictionary = hex_world.get_region(n)
			if bool(geo.get("is_water", false)):
				continue
			if own_hex_set.has(n):
				continue

			borders_non_own = true
			var n_intel: Dictionary = hex_world.get_intel_for(faction, n)
			if not bool(n_intel.get("spotted", false)):
				if not unspotted_border_set.has(n):
					unspotted_border_set[n] = true
					unspotted_border_hexes.append(n)
			elif spotted_threat_map.has(n):
				var tr: Dictionary = spotted_threat_map[n]
				var f_est: float = maxf(0.0, float(tr["force_estimate"]))
				adj_threat_force += f_est
				if not has_adj_threat or f_est > adj_max_threat:
					adj_max_threat = f_est
					primary_threat_coord = n
					has_adj_threat = true

		if borders_non_own:
			frontline_hexes.append(coord)
		if has_adj_threat:
			var own_reg: Dictionary = hex_world.get_region(coord)
			var is_vt: bool = bool(own_reg.get("is_victory_town", false))
			var is_cap: bool = bool(own_reg.get("is_capital", false))
			threatened_frontline.append({
				"coord": coord,
				"threat_coord": primary_threat_coord,
				"adj_threat_force": adj_threat_force,
				"max_threat_force": adj_max_threat,
				"own_strength": float(own_reg.get("garrison_strength", 60.0)),
				"is_victory_town": is_vt,
				"is_capital": is_cap,
				"urgency": adj_threat_force + (30.0 if is_cap else (15.0 if is_vt else 0.0)),
			})

	threatened_frontline.sort_custom(_compare_threatened_frontline)

	return {
		"own_hex_set": own_hex_set,
		"own_hexes": own_hexes,
		"encircled_hexes": encircled_hexes,
		"frontline_hexes": frontline_hexes,
		"threatened_frontline": threatened_frontline,
		"unspotted_border_hexes": unspotted_border_hexes,
		"spotted_threats": spotted_threats,
		"spotted_threat_map": spotted_threat_map,
	}


# ==============================================================================
# Step 2: Logistics Economy Automation (Refinery, Factory, Standing Orders)
# ==============================================================================

func _plan_economy(
	faction: String,
	hex_world: HexWorld,
	economy: LogisticsEconomy,
	own_hex_set: Dictionary
) -> Dictionary:
	var refined: Array[Dictionary] = []
	var produced: Array[Dictionary] = []
	var dispatched: Array[String] = []

	if economy == null:
		return {
			"refined": refined,
			"produced": produced,
			"convoys_dispatched": dispatched,
		}

	# Gather all deficits across this faction's depots
	var crate_deficits: Dictionary = {} # item_id -> {"needed": int, "urgency": float}
	var mat_needs: Dictionary = {} # mat_id -> int

	var dep_ids: Array[String] = _sorted_keys(economy.depots)
	for dep_id in dep_ids:
		var dep: Dictionary = economy.depots[dep_id]
		if String(dep.get("faction", "")) != faction:
			continue
		var sp: Stockpile = dep["stockpile"]
		var defs: Dictionary = sp.deficits()
		for k in defs.keys():
			var item_or_mat: String = String(k)
			var info: Dictionary = defs[k]
			var kind: String = String(info.get("kind", ""))
			var need: int = int(info.get("needed", 0))
			var urg: float = float(info.get("urgency", 0.0))
			if need <= 0:
				continue
			if kind == "material":
				mat_needs[item_or_mat] = int(mat_needs.get(item_or_mat, 0)) + need
			elif kind == "crate":
				if crate_deficits.has(item_or_mat):
					var prev: Dictionary = crate_deficits[item_or_mat]
					prev["needed"] = int(prev["needed"]) + need
					prev["urgency"] = maxf(float(prev["urgency"]), urg)
				else:
					crate_deficits[item_or_mat] = {"needed": need, "urgency": urg}
				# Propagate crate craft costs back to material demand for refineries
				var item_def: Dictionary = ItemCatalog.get_item(item_or_mat)
				var craft_cost: Dictionary = item_def.get("craft_cost", {})
				for mk in craft_cost.keys():
					var mat_id: String = String(mk)
					mat_needs[mat_id] = int(mat_needs.get(mat_id, 0)) + int(craft_cost[mk]) * need

	# Subtract crates already in transit to faction depots or queued in friendly factories
	var queued_crates: Dictionary = {}
	for cid in _sorted_keys(economy.convoys):
		var c: Dictionary = economy.convoys[cid]
		if String(c.get("faction", "")) != faction or String(c.get("status", "")) != "in_transit":
			continue
		var c_crates: Dictionary = c.get("crates", {})
		for ck in c_crates.keys():
			var cid_item: String = String(ck)
			queued_crates[cid_item] = int(queued_crates.get(cid_item, 0)) + int(c_crates[ck])

	var fac_ids: Array[String] = _sorted_keys(economy.factories)
	for fid in fac_ids:
		var fac: Dictionary = economy.factories[fid]
		if not _facility_owned_by_faction(fac, hex_world, own_hex_set):
			continue
		var lines_map: Dictionary = fac.get("queues_by_line", {})
		for lk in lines_map.keys():
			for raw_o in (lines_map[lk] as Array):
				var o: Dictionary = raw_o
				if String(o.get("faction", "")) != faction:
					continue
				var oid: String = String(o.get("item_id", ""))
				var rem: int = maxi(0, int(o.get("crate_count", 0)) - int(o.get("crates_delivered", 0)))
				queued_crates[oid] = int(queued_crates.get(oid, 0)) + rem

	# A. Queue refining orders at friendly refineries
	var ref_ids: Array[String] = _sorted_keys(economy.refineries)
	var priority_mats: Array[String] = _rank_material_needs(mat_needs)
	for base_mat in ["bmats", "emats", "rmats", "diesel", "concrete", "petrol", "hemats"]:
		if not priority_mats.has(base_mat):
			priority_mats.append(base_mat)

	for rid in ref_ids:
		var ref: Dictionary = economy.refineries[rid]
		if not _facility_owned_by_faction(ref, hex_world, own_hex_set):
			continue
		var sp: Stockpile = ref["stockpile"]
		var ref_queues: Array = ref["queues"]
		var orders_added: int = 0

		for mat_id in priority_mats:
			if orders_added >= MAX_REFINE_ORDERS_PER_TICK or ref_queues.size() >= MAX_REFINERY_QUEUES_PER_FACILITY:
				break
			var recipes: Array[Dictionary] = ItemCatalog.recipes_for_output(mat_id)
			for rec in recipes:
				var rec_id: String = String(rec["id"])
				var input_id: String = String(rec["input_id"])
				var ratio: int = maxi(1, int(rec["input_ratio"]))
				var avail_raw: int = sp.get_raw(input_id)
				if avail_raw < ratio:
					continue
				var target_mat: int = int(mat_needs.get(mat_id, 0))
				var want_raw: int = maxi(ratio * 10, target_mat * ratio) if target_mat > 0 else mini(avail_raw, REFINE_BATCH_RAW_CAP)
				var batch_raw: int = mini(avail_raw, mini(want_raw, REFINE_BATCH_RAW_CAP))
				if batch_raw < ratio:
					continue
				var res: Dictionary = economy.queue_refine(rid, rec_id, batch_raw, faction)
				if bool(res.get("ok", false)):
					orders_added += 1
					refined.append(res)
					_log_decision(
						faction,
						"economy",
						"Queued refine %s (%d raw -> %d %s) at %s" % [
							rec_id,
							int(res["raw_consumed"]),
							int(res["units_total"]),
							mat_id,
							rid,
						],
						ref["hex_coord"] as Vector2i
					)
					break

	# B. Queue factory / MPF crate production for depot deficits
	var deficit_rows: Array[Dictionary] = []
	for item_id_raw in crate_deficits.keys():
		var item_id: String = String(item_id_raw)
		var entry: Dictionary = crate_deficits[item_id_raw]
		var net_need: int = int(entry["needed"]) - int(queued_crates.get(item_id, 0))
		if net_need <= 0:
			continue
		deficit_rows.append({
			"item_id": item_id,
			"needed": net_need,
			"urgency": float(entry["urgency"]),
		})
	deficit_rows.sort_custom(_compare_crate_deficit_row)

	for row in deficit_rows:
		var item_id: String = String(row["item_id"])
		var rem_need: int = int(row["needed"])
		var item_def: Dictionary = ItemCatalog.get_item(item_id)
		if item_def.is_empty():
			continue
		var line: String = String(item_def["factory_line"])

		for fid in fac_ids:
			if rem_need <= 0:
				break
			var fac: Dictionary = economy.factories[fid]
			if not _facility_owned_by_faction(fac, hex_world, own_hex_set):
				continue
			var lines_map: Dictionary = fac["queues_by_line"]
			var cur_line_q: Array = lines_map.get(line, [])
			if cur_line_q.size() >= MAX_FACTORY_LINE_QUEUE:
				continue
			var is_mpf: bool = bool(fac["is_mpf"])
			var sp: Stockpile = fac["stockpile"]
			var max_batch: int = LogisticsEconomy.MPF_MAX_CRATES if is_mpf else NORMAL_FACTORY_BATCH_CAP
			var try_qty: int = mini(rem_need, max_batch)

			while try_qty > 0:
				var cost: Dictionary = LogisticsEconomy.compute_production_cost(item_id, try_qty, is_mpf)
				if sp.can_afford(cost):
					var prod_res: Dictionary = economy.queue_production(fid, item_id, try_qty, faction)
					if bool(prod_res.get("ok", false)):
						produced.append(prod_res)
						rem_need -= try_qty
						_log_decision(
							faction,
							"economy",
							"Queued %d crate(s) of %s at %s" % [try_qty, item_id, fid],
							fac["hex_coord"] as Vector2i
						)
					break
				try_qty -= 1

	# C. Standing-order convoy dispatch from backline depots to frontline deficits
	dispatched = economy.auto_dispatch_standing_orders(faction)
	if not dispatched.is_empty():
		_log_decision(
			faction,
			"logistics",
			"Dispatched %d standing-order convoy(s)" % dispatched.size(),
			Vector2i.ZERO
		)

	return {
		"refined": refined,
		"produced": produced,
		"convoys_dispatched": dispatched,
	}


# ==============================================================================
# Step 3: Base Building & Fortifications (D3 Player-Blueprint Safe)
# ==============================================================================

func _plan_fortifications(
	faction: String,
	hex_world: HexWorld,
	base_builder: BaseBuilder,
	threatened_frontline: Array[Dictionary],
	frontline_hexes: Array[Vector2i],
	profile: Dictionary
) -> Array[Dictionary]:
	var build_actions: Array[Dictionary] = []
	if base_builder == null:
		return build_actions

	var budget: int = int(profile.get("fortify_budget_per_tick", 2))
	if is_acting_commander:
		# Acting commander supports defense conservatively and NEVER alters player blueprints (D3).
		budget = mini(budget, 2)
	var target_garrisons: int = int(profile.get("target_garrisons_per_front_hex", 2))

	var build_targets: Array[Dictionary] = []
	var seen_hex: Dictionary = {}
	for tf in threatened_frontline:
		var hc: Vector2i = tf["coord"]
		seen_hex[hc] = true
		build_targets.append({
			"hex_coord": hc,
			"threat_coord": tf["threat_coord"] as Vector2i,
			"threatened": true,
		})

	# Enemy commander (or acting commander when frontline hexes lack watchtower/core) fortifies border hexes
	for fc in frontline_hexes:
		if seen_hex.has(fc):
			continue
		seen_hex[fc] = true
		build_targets.append({
			"hex_coord": fc,
			"threat_coord": fc,
			"threatened": false,
		})

	for entry in build_targets:
		if build_actions.size() >= budget:
			break
		var hc: Vector2i = entry["hex_coord"]
		var threat_hc: Vector2i = entry["threat_coord"]
		var is_threatened: bool = bool(entry["threatened"])
		if is_acting_commander and not is_threatened:
			continue

		var existing: Array[Dictionary] = base_builder.structures_in_hex(hc, faction)
		var wt_count: int = 0
		var core_count: int = 0
		var garrison_count: int = 0
		var armory_count: int = 0
		var core_pos := Vector3.ZERO
		var has_core_pos: bool = false

		for s in existing:
			if String(s.get("state", "")) == "ruined":
				continue
			var did: String = String(s.get("def_id", ""))
			if did == "watchtower":
				wt_count += 1
			if CORE_DEF_IDS.has(did):
				core_count += 1
				if not has_core_pos:
					core_pos = s["pos"] as Vector3
					has_core_pos = true
			if GARRISON_DEF_IDS.has(did):
				garrison_count += 1
			if did == "armory":
				armory_count += 1

		# Choose highest-priority missing defense structure
		var chosen_def: String = ""
		if wt_count == 0:
			chosen_def = "watchtower"
		elif core_count == 0:
			chosen_def = "bunker_core"
		elif garrison_count < target_garrisons:
			chosen_def = GARRISON_DEF_CYCLE[garrison_count % GARRISON_DEF_CYCLE.size()]
		elif armory_count == 0:
			chosen_def = "armory"
		else:
			continue

		var yaw_rad: float = _yaw_between_hexes(hex_world, hc, threat_hc)
		var anchor: Vector3 = core_pos if (has_core_pos and GARRISON_DEF_IDS.has(chosen_def)) else Vector3.ZERO
		var placement: Dictionary = _find_clear_blueprint_slot(base_builder, chosen_def, faction, hc, anchor, yaw_rad)
		if not bool(placement["ok"]):
			continue

		var place_pos: Vector3 = placement["pos"]
		var res: Dictionary = base_builder.place_blueprint(chosen_def, faction, hc, place_pos, yaw_rad)
		if bool(res.get("ok", false)):
			var new_id: String = String(res["id"])
			built_struct_ids.append(new_id)
			var action_rec: Dictionary = {
				"id": new_id,
				"def_id": chosen_def,
				"hex_coord": hc,
				"pos": place_pos,
				"yaw_rad": yaw_rad,
			}
			build_actions.append(action_rec)
			_log_decision(
				faction,
				"construction",
				"Placed %s blueprint (%s) in hex %s" % [chosen_def, new_id, HexMath.coord_key(hc)],
				hc
			)

	return build_actions


# ==============================================================================
# Step 4: Operational Hex Directives
# ==============================================================================

func _plan_operational_directives(
	faction: String,
	hex_world: HexWorld,
	perception: Dictionary,
	profile: Dictionary
) -> Array[Dictionary]:
	var directives: Array[Dictionary] = []
	if hex_world == null:
		directives.append({
			"directive": DIR_HOLD_ECONOMY,
			"hex_coord": Vector2i.ZERO,
			"target_coord": Vector2i.ZERO,
			"priority": 10.0,
			"reason": "No theater map bound; consolidating rear economy",
		})
		return directives

	var own_hex_set: Dictionary = perception["own_hex_set"]
	var own_hexes: Array[Vector2i] = perception["own_hexes"]
	var encircled_hexes: Array[Vector2i] = perception["encircled_hexes"]
	var threatened_frontline: Array[Dictionary] = perception["threatened_frontline"]
	var unspotted_border_hexes: Array[Vector2i] = perception["unspotted_border_hexes"]
	var spotted_threats: Array[Dictionary] = perception["spotted_threats"]

	var assault_cap: float = float(profile.get("assault_max_enemy_force", 50.0))
	var defend_bias: float = float(profile.get("defend_force_bias", 1.0))
	var probe_weight: float = float(profile.get("probe_weight", 0.85))
	var max_probes: int = int(profile.get("max_probes", 3))

	# 1. REINFORCE_ENCIRCLED — highest operational priority
	for enc in encircled_hexes:
		var reg: Dictionary = hex_world.get_region(enc)
		var rescue_from: Vector2i = _nearest_supplied_own_hex(enc, own_hexes, hex_world)
		var vt_bonus: float = 20.0 if bool(reg.get("is_victory_town", false)) else 0.0
		directives.append({
			"directive": DIR_REINFORCE_ENCIRCLED,
			"hex_coord": rescue_from,
			"target_coord": enc,
			"priority": 120.0 + vt_bonus,
			"reason": "Break encirclement and relieve isolated hex %s" % HexMath.coord_key(enc),
		})

	# 2. DEFEND — threatened frontline hexes facing spotted enemies
	for tf in threatened_frontline:
		var hc: Vector2i = tf["coord"]
		var tc: Vector2i = tf["threat_coord"]
		var adj_force: float = float(tf["adj_threat_force"])
		var own_str: float = float(tf["own_strength"])
		if adj_force * defend_bias >= own_str * 0.45 or bool(tf["is_capital"]) or bool(tf["is_victory_town"]):
			var prio: float = 75.0 + adj_force * 0.25 + (20.0 if bool(tf["is_capital"]) else (12.0 if bool(tf["is_victory_town"]) else 0.0))
			directives.append({
				"directive": DIR_DEFEND,
				"hex_coord": hc,
				"target_coord": tc,
				"priority": prio,
				"reason": "Defend frontline %s against spotted force %.0f at %s" % [
					HexMath.coord_key(hc),
					adj_force,
					HexMath.coord_key(tc),
				],
			})

	# 3. ASSAULT_WEAK_HEX — spotted enemy hexes adjacent to a supplied own hex below doctrine threshold
	for tr in spotted_threats:
		var enemy_coord: Vector2i = tr["coord"]
		var force_est: float = float(tr["force_estimate"])
		if force_est < 0.0:
			continue
		var enemy_encircled: bool = bool(tr.get("is_encircled", false))
		var effective_cap: float = assault_cap * (1.25 if (doctrine == "maneuver" and enemy_encircled) else 1.0)
		if force_est > effective_cap:
			continue
		var staging: Dictionary = _best_supplied_adjacent_own_hex(enemy_coord, own_hex_set, hex_world)
		if not bool(staging["ok"]):
			continue
		var from_coord: Vector2i = staging["coord"]
		var geo: Dictionary = hex_world.get_region(enemy_coord)
		var vt_bonus: float = 15.0 if bool(geo.get("is_victory_town", false)) else (8.0 if bool(geo.get("is_relic_base", false)) else 0.0)
		directives.append({
			"directive": DIR_ASSAULT_WEAK_HEX,
			"hex_coord": from_coord,
			"target_coord": enemy_coord,
			"priority": 65.0 + maxf(0.0, effective_cap - force_est) * 0.4 + vt_bonus,
			"reason": "Exploit weak spotted hex %s (force %.0f <= %.0f) from %s" % [
				HexMath.coord_key(enemy_coord),
				force_est,
				effective_cap,
				HexMath.coord_key(from_coord),
			],
		})

	# 4. PROBE_UNSPOTTED — recon bordering unspotted hexes (strict D12 behavior)
	var probe_candidates: Array[Dictionary] = []
	for u_coord in unspotted_border_hexes:
		var staging: Dictionary = _best_supplied_adjacent_own_hex(u_coord, own_hex_set, hex_world)
		var from_c: Vector2i = staging["coord"] if bool(staging["ok"]) else _first_adjacent_own_hex(u_coord, own_hex_set)
		var geo: Dictionary = hex_world.get_region(u_coord)
		var val_bonus: float = (12.0 if bool(geo.get("is_victory_town", false)) else 0.0) + (8.0 if bool(geo.get("is_relic_base", false)) else 0.0)
		var road_bonus: float = 5.0 if hex_world.has_road_between(from_c, u_coord) else 0.0
		probe_candidates.append({
			"from": from_c,
			"target": u_coord,
			"score": 45.0 * probe_weight + val_bonus + road_bonus + _rng.randf_range(0.0, 1.5),
		})
	probe_candidates.sort_custom(_compare_probe_candidate)
	var probe_limit: int = mini(max_probes, probe_candidates.size())
	for i in range(probe_limit):
		var pc: Dictionary = probe_candidates[i]
		directives.append({
			"directive": DIR_PROBE_UNSPOTTED,
			"hex_coord": pc["from"] as Vector2i,
			"target_coord": pc["target"] as Vector2i,
			"priority": float(pc["score"]),
			"reason": "Send recon probe into unspotted border hex %s" % HexMath.coord_key(pc["target"] as Vector2i),
		})

	# 5. HOLD_ECONOMY — fallback or rear industrial buildup when no active offensive/crisis dominates
	if directives.is_empty():
		var anchor: Vector2i = own_hexes[0] if not own_hexes.is_empty() else Vector2i.ZERO
		directives.append({
			"directive": DIR_HOLD_ECONOMY,
			"hex_coord": anchor,
			"target_coord": anchor,
			"priority": 20.0,
			"reason": "Consolidate logistics, refining, and stockpile reserves",
		})

	directives.sort_custom(_compare_directives)
	return directives


# ==============================================================================
# Serialization / Persistence (D20 — 100% JSON/SQLite safe + defensive defaults)
# ==============================================================================

func serialize() -> Dictionary:
	var ser_dirs: Array = []
	for d in last_directives:
		var hc: Vector2i = _decode_vec2i(d.get("hex_coord", Vector2i.ZERO))
		var tc: Vector2i = _decode_vec2i(d.get("target_coord", Vector2i.ZERO))
		ser_dirs.append({
			"directive": String(d.get("directive", DIR_HOLD_ECONOMY)),
			"hex_coord": [hc.x, hc.y],
			"target_coord": [tc.x, tc.y],
			"priority": float(d.get("priority", 0.0)),
			"reason": String(d.get("reason", "")),
		})

	var ser_log: Array = []
	for entry in decision_log:
		var hc: Vector2i = _decode_vec2i(entry.get("hex", [0, 0]))
		ser_log.append({
			"time_sec": float(entry.get("time_sec", 0.0)),
			"faction": String(entry.get("faction", "")),
			"category": String(entry.get("category", "")),
			"summary": String(entry.get("summary", "")),
			"hex": [hc.x, hc.y],
		})

	var ser_built: Array = []
	for sid in built_struct_ids:
		ser_built.append(sid)

	return {
		"version": SERIALIZATION_VERSION,
		"doctrine": doctrine,
		"is_acting_commander": is_acting_commander,
		"rng_seed": rng_seed,
		"sim_time_sec": sim_time_sec,
		"tick_count": tick_count,
		"decision_log": ser_log,
		"last_directives": ser_dirs,
		"built_struct_ids": ser_built,
	}


func deserialize(data: Dictionary) -> void:
	doctrine = _safe_str(data.get("doctrine", "methodical"), "methodical")
	is_acting_commander = _safe_bool(data.get("is_acting_commander", false), false)
	rng_seed = _safe_int(data.get("rng_seed", 1944), 1944) & 0x7fffffff
	sim_time_sec = maxf(0.0, _safe_float(data.get("sim_time_sec", 0.0), 0.0))
	tick_count = maxi(0, _safe_int(data.get("tick_count", 0), 0))
	_rng.seed = _derive_tick_seed(rng_seed, tick_count)

	decision_log.clear()
	var raw_log: Variant = data.get("decision_log", [])
	if raw_log is Array:
		for raw_item in (raw_log as Array):
			if not (raw_item is Dictionary):
				continue
			var item: Dictionary = raw_item
			var hc: Vector2i = _decode_vec2i(item.get("hex", [0, 0]))
			decision_log.append({
				"time_sec": maxf(0.0, _safe_float(item.get("time_sec", 0.0), 0.0)),
				"faction": _safe_str(item.get("faction", ""), ""),
				"category": _safe_str(item.get("category", ""), ""),
				"summary": _safe_str(item.get("summary", ""), ""),
				"hex": [hc.x, hc.y],
			})
		while decision_log.size() > MAX_DECISION_LOG:
			decision_log.pop_front()

	last_directives.clear()
	var raw_dirs: Variant = data.get("last_directives", [])
	if raw_dirs is Array:
		for raw_d in (raw_dirs as Array):
			if not (raw_d is Dictionary):
				continue
			var d: Dictionary = raw_d
			var d_name: String = _safe_str(d.get("directive", DIR_HOLD_ECONOMY), DIR_HOLD_ECONOMY)
			if not ALL_DIRECTIVES.has(d_name):
				d_name = DIR_HOLD_ECONOMY
			last_directives.append({
				"directive": d_name,
				"hex_coord": _decode_vec2i(d.get("hex_coord", [0, 0])),
				"target_coord": _decode_vec2i(d.get("target_coord", [0, 0])),
				"priority": _safe_float(d.get("priority", 0.0), 0.0),
				"reason": _safe_str(d.get("reason", ""), ""),
			})

	built_struct_ids.clear()
	var raw_built: Variant = data.get("built_struct_ids", [])
	if raw_built is Array:
		for raw_id in (raw_built as Array):
			var sid: String = _safe_str(raw_id, "").strip_edges()
			if not sid.is_empty():
				built_struct_ids.append(sid)


# ==============================================================================
# Internal Helpers
# ==============================================================================

func _log_decision(faction: String, category: String, summary: String, hex_coord: Vector2i) -> void:
	decision_log.append({
		"time_sec": sim_time_sec,
		"faction": faction,
		"category": category,
		"summary": summary,
		"hex": [hex_coord.x, hex_coord.y],
	})
	while decision_log.size() > MAX_DECISION_LOG:
		decision_log.pop_front()


func _find_clear_blueprint_slot(
	base_builder: BaseBuilder,
	def_id: String,
	faction: String,
	hex_coord: Vector2i,
	anchor: Vector3,
	yaw_rad: float
) -> Dictionary:
	var fwd: Vector3 = Basis(Vector3.UP, yaw_rad) * Vector3.FORWARD
	var right: Vector3 = Basis(Vector3.UP, yaw_rad) * Vector3.RIGHT
	var candidates: Array[Vector3] = []

	if def_id == "watchtower":
		candidates.append(anchor + right * 20.0 + fwd * 14.0)
		candidates.append(anchor - right * 20.0 + fwd * 14.0)
		candidates.append(anchor + fwd * 26.0)
	elif def_id == "bunker_core":
		candidates.append(anchor)
		candidates.append(anchor - fwd * 12.0)
		candidates.append(anchor + right * 14.0)
	elif GARRISON_DEF_IDS.has(def_id):
		# Snap/cluster garrisons close to core within BaseBuilder.SNAP_LINK_RANGE_M (7.5 m) and garrison range
		candidates.append(anchor + fwd * 5.0)
		candidates.append(anchor + right * 5.0)
		candidates.append(anchor - right * 5.0)
		candidates.append(anchor + fwd * 7.2)
		candidates.append(anchor + right * 7.2)
		candidates.append(anchor - right * 7.2)
		candidates.append(anchor + fwd * 10.0 + right * 6.0)
		candidates.append(anchor + fwd * 10.0 - right * 6.0)
	elif def_id == "armory":
		candidates.append(anchor - fwd * 18.0)
		candidates.append(anchor - fwd * 18.0 + right * 14.0)
		candidates.append(anchor - fwd * 18.0 - right * 14.0)

	# Expanding deterministic ring search fallback guarantees non-overlap around player blueprints
	var angle_offset: float = _rng.randf_range(0.0, TAU)
	for radius_m in [14.0, 26.0, 40.0, 56.0]:
		for k in range(8):
			var ang: float = angle_offset + float(k) * (TAU / 8.0)
			candidates.append(anchor + Vector3(cos(ang) * radius_m, 0.0, sin(ang) * radius_m))

	for cand in candidates:
		var check: Dictionary = base_builder.validate_placement(
			def_id, cand, yaw_rad, Vector3.ZERO, faction, 0.0, 0.0, hex_coord
		)
		if bool(check.get("ok", false)):
			return {"ok": true, "pos": cand}

	return {"ok": false, "pos": anchor}


static func _yaw_between_hexes(hex_world: HexWorld, from_coord: Vector2i, to_coord: Vector2i) -> float:
	if hex_world == null or from_coord == to_coord:
		return 0.0
	var p_from: Vector2 = HexMath.to_world_2d(from_coord, hex_world.hex_radius_m)
	var p_to: Vector2 = HexMath.to_world_2d(to_coord, hex_world.hex_radius_m)
	var d: Vector2 = p_to - p_from
	if d.length_squared() < 1e-6:
		return 0.0
	# HexMath 2D: +X east, +Y south (+Z in 3D). Godot forward is -Z -> yaw = atan2(-dx, -dz).
	return atan2(-d.x, -d.y)


static func _facility_owned_by_faction(fac: Dictionary, hex_world: HexWorld, own_hex_set: Dictionary) -> bool:
	if hex_world == null:
		return true
	var hc: Vector2i = fac["hex_coord"]
	return own_hex_set.has(hc)


static func _nearest_supplied_own_hex(target: Vector2i, own_hexes: Array[Vector2i], hex_world: HexWorld) -> Vector2i:
	var best: Vector2i = target
	var best_d: int = 999999
	for c in own_hexes:
		if c == target:
			continue
		var reg: Dictionary = hex_world.get_region(c)
		if not bool(reg.get("is_supplied", false)):
			continue
		var d: int = HexMath.distance(c, target)
		if d < best_d:
			best_d = d
			best = c
	return best


static func _best_supplied_adjacent_own_hex(target: Vector2i, own_hex_set: Dictionary, hex_world: HexWorld) -> Dictionary:
	var best: Vector2i = Vector2i.ZERO
	var found: bool = false
	var best_str: float = -1.0
	for n in HexMath.neighbors(target):
		if not own_hex_set.has(n):
			continue
		var reg: Dictionary = hex_world.get_region(n)
		if not bool(reg.get("is_supplied", false)):
			continue
		var g_str: float = float(reg.get("garrison_strength", 0.0))
		if not found or g_str > best_str:
			found = true
			best_str = g_str
			best = n
	return {"ok": found, "coord": best}


static func _first_adjacent_own_hex(target: Vector2i, own_hex_set: Dictionary) -> Vector2i:
	for n in HexMath.neighbors(target):
		if own_hex_set.has(n):
			return n
	return target


static func _sorted_keys(d: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for k in d.keys():
		out.append(String(k))
	out.sort()
	return out


static func _rank_material_needs(mat_needs: Dictionary) -> Array[String]:
	var rows: Array[Dictionary] = []
	for k in mat_needs.keys():
		var mat_id: String = String(k)
		var qty: int = int(mat_needs[k])
		if qty > 0:
			rows.append({"id": mat_id, "qty": qty})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var qa: int = int(a["qty"])
		var qb: int = int(b["qty"])
		if qa != qb:
			return qa > qb
		return String(a["id"]) < String(b["id"])
	)
	var out: Array[String] = []
	for r in rows:
		out.append(String(r["id"]))
	return out


static func _compare_threatened_frontline(a: Dictionary, b: Dictionary) -> bool:
	var ua: float = float(a["urgency"])
	var ub: float = float(b["urgency"])
	if absf(ua - ub) > 1e-6:
		return ua > ub
	var ca: Vector2i = a["coord"]
	var cb: Vector2i = b["coord"]
	if ca.x != cb.x:
		return ca.x < cb.x
	return ca.y < cb.y


static func _compare_crate_deficit_row(a: Dictionary, b: Dictionary) -> bool:
	var ua: float = float(a["urgency"])
	var ub: float = float(b["urgency"])
	if absf(ua - ub) > 1e-6:
		return ua > ub
	var na: int = int(a["needed"])
	var nb: int = int(b["needed"])
	if na != nb:
		return na > nb
	return String(a["item_id"]) < String(b["item_id"])


static func _compare_probe_candidate(a: Dictionary, b: Dictionary) -> bool:
	var sa: float = float(a["score"])
	var sb: float = float(b["score"])
	if absf(sa - sb) > 1e-6:
		return sa > sb
	var ta: Vector2i = a["target"]
	var tb: Vector2i = b["target"]
	if ta.x != tb.x:
		return ta.x < tb.x
	return ta.y < tb.y


static func _compare_directives(a: Dictionary, b: Dictionary) -> bool:
	var pa: float = float(a["priority"])
	var pb: float = float(b["priority"])
	if absf(pa - pb) > 1e-6:
		return pa > pb
	var ha: Vector2i = a["hex_coord"]
	var hb: Vector2i = b["hex_coord"]
	if ha.x != hb.x:
		return ha.x < hb.x
	if ha.y != hb.y:
		return ha.y < hb.y
	return String(a["directive"]) < String(b["directive"])


static func _derive_tick_seed(base_seed: int, step: int) -> int:
	var s: int = base_seed & 0x7fffffff
	var mixed: int = (s * 1103515245 + step * 12345 + 987654321) & 0x7fffffff
	mixed = ((mixed ^ (mixed >> 15)) * 2246822519) & 0x7fffffff
	return maxi(1, mixed)


static func _decode_vec2i(raw: Variant) -> Vector2i:
	if raw is Vector2i:
		return raw
	if raw is Vector2:
		var v: Vector2 = raw
		return Vector2i(int(v.x), int(v.y))
	if raw is Array and (raw as Array).size() >= 2:
		var arr: Array = raw
		return Vector2i(_safe_int(arr[0], 0), _safe_int(arr[1], 0))
	return Vector2i.ZERO


static func _safe_int(v: Variant, fallback: int) -> int:
	if v is int:
		return int(v)
	if v is float:
		return int(v)
	if v is String and (v as String).strip_edges().is_valid_int():
		return (v as String).strip_edges().to_int()
	return fallback


static func _safe_float(v: Variant, fallback: float) -> float:
	if v is float or v is int:
		return float(v)
	if v is String and (v as String).strip_edges().is_valid_float():
		return (v as String).strip_edges().to_float()
	return fallback


static func _safe_bool(v: Variant, fallback: bool) -> bool:
	if v is bool:
		return bool(v)
	if v is int:
		return int(v) != 0
	return fallback


static func _safe_str(v: Variant, fallback: String) -> String:
	if v is String:
		return String(v)
	return fallback
