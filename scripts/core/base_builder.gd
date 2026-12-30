class_name BaseBuilder
extends RefCounted
## Authoritative modular base construction, bunker network, power distribution,
## Garrison AI activation, upkeep/decay, damage, repair, and voxel carving engine (D10, A5).
## Strictly scripts/core/ (depends only on BaseCatalog and VoxelWorldData).
## Simulation clock contract (D4): tick(dt_sim) expects caller-scaled delta (delta * time_speed).

signal structure_placed(id: String)
signal structure_updated(id: String)
signal structure_destroyed(id: String)
signal networks_recomputed()

const SERIALIZATION_VERSION: int = 1

# assumption: placement limits and modular bunker link tuning in meters / degrees
const MAX_WATER_DEPTH_M: float = 0.3
const MAX_SLOPE_DEG: float = 32.0
const MIN_LINEAR_LENGTH_M: float = 2.0
const MAX_LINEAR_LENGTH_M: float = 48.0
const SNAP_LINK_RANGE_M: float = 7.5
const SNAP_CONTACT_EPS_M: float = 0.05
const TRENCH_JOINT_EPS_M: float = 0.75
const TRENCH_CROSS_SIN: float = 0.42 ## assumption: 25 degrees. Flatter than that two trenches lie on top of each other.
const POWER_CONDUIT_RANGE_M: float = 25.0

# assumption: Foxhole-style structural integrity floor, wet concrete vulnerability, decay and repair ratios
const MIN_STRUCTURAL_INTEGRITY: float = 0.25
const WET_CONCRETE_DAMAGE_MULT: float = 1.75
const DECAY_FRAC_PER_HOUR: float = 0.04
const REPAIR_WORK_RATIO: float = 0.50
const UNPOWERED_GARRISON_MULT: float = 0.65

## Whether trenches count as pieces of a bunker, which weakens it with every piece. The country war draws a trench
## as many short pieces and works out for itself what they join (CountryTrenches), so it turns this off.
var link_trenches: bool = true
var placing_many: bool = false ## Whoever places a whole row sets this, and calls recompute_networks() once at the end.
var structures: Dictionary = {}
var networks: Dictionary = {}
var faction_tech_tier: Dictionary = {}
var network_tech_tier: Dictionary = {}

var _next_id: int = 1
var _voxel_world: VoxelWorldData = null
var _voxel_hex: Variant = null ## Hexagon the bound ground belongs to, or null when there is only one.


## Binds an optional 3D volumetric voxel terrain core for automatic trench, bunker, pit, and pad carving.
## With a hexagon given, only buildings in that hexagon dig into it, and any put up while it was out of
## sight are dug in now.
func bind_voxel_world(voxel_world: VoxelWorldData, hex_coord: Variant = null) -> void:
	_voxel_world = voxel_world
	_voxel_hex = hex_coord
	if voxel_world == null or hex_coord == null:
		return
	for s in structures_in_hex(Vector2i(hex_coord)):
		var def: Dictionary = BaseCatalog.get_def(String(s["def_id"]))
		if s["state"] == "built" and not bool(s["voxel_carved"]) and String(def["voxel_carve"]) != "none":
			_apply_voxel_carve(s, def)
			s["voxel_carved"] = true


## Resets all structures, networks, and counters while preserving any bound voxel world reference.
func clear() -> void:
	structures.clear()
	networks.clear()
	faction_tech_tier.clear()
	network_tech_tier.clear()
	_next_id = 1
	networks_recomputed.emit()


## Sets unlocked Bunker Base Tech tier (1..3) for a faction. Defaults to 3 if unset.
func set_faction_tech_tier(faction: String, tech_tier: int) -> void:
	faction_tech_tier[faction] = clampi(tech_tier, 1, 3)


func get_faction_tech_tier(faction: String) -> int:
	return clampi(int(faction_tech_tier.get(faction, 3)), 1, 3)


## Sets an optional per-network Bunker Base Tech cap (1..3). Defaults to 3 if unset.
func set_network_tech_tier(network_id: String, tech_tier: int) -> void:
	network_tech_tier[network_id] = clampi(tech_tier, 1, 3)


func get_effective_tech_tier(struct_id: String) -> int:
	if not structures.has(struct_id):
		return 1
	var s: Dictionary = structures[struct_id]
	var fac_tier: int = get_faction_tech_tier(String(s["faction"]))
	var net_id: String = String(s.get("network_id", ""))
	if net_id != "" and network_tech_tier.has(net_id):
		return mini(fac_tier, clampi(int(network_tech_tier[net_id]), 1, 3))
	return fac_tier


func get_structure(struct_id: String) -> Dictionary:
	return structures.get(struct_id, {})


func get_network(network_id: String) -> Dictionary:
	return networks.get(network_id, {})


func structures_in_hex(hex_coord: Vector2i, faction: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in _sorted_structure_ids():
		var s: Dictionary = structures[id]
		if Vector2i(s["hex_coord"]) != hex_coord:
			continue
		if faction != "" and String(s["faction"]) != faction:
			continue
		out.append(s)
	return out


# ------------------------------------------------------------------ placement & validation

func validate_placement(
	def_id: String,
	pos: Vector3,
	yaw_rad: float,
	end_pos: Vector3,
	faction: String,
	terrain_slope_deg: float = 0.0,
	water_depth_m: float = 0.0,
	hex_coord: Vector2i = Vector2i.ZERO
) -> Dictionary:
	if not BaseCatalog.has_def(def_id):
		return {"ok": false, "reason": "Unknown structure definition: %s" % def_id}
	if faction.strip_edges().is_empty():
		return {"ok": false, "reason": "Faction is required"}
	if water_depth_m > MAX_WATER_DEPTH_M:
		return {
			"ok": false,
			"reason": "Water depth %.2f m exceeds %.2f m maximum" % [water_depth_m, MAX_WATER_DEPTH_M],
		}
	if terrain_slope_deg > MAX_SLOPE_DEG:
		return {
			"ok": false,
			"reason": "Terrain slope %.1f deg exceeds %.1f deg maximum" % [terrain_slope_deg, MAX_SLOPE_DEG],
		}

	var def: Dictionary = BaseCatalog.get_def(def_id)
	var is_lin: bool = bool(def["is_linear"])
	var has_explicit_end: bool = is_lin and end_pos != Vector3.ZERO and not end_pos.is_equal_approx(pos)
	if has_explicit_end:
		var seg_len: float = Vector2(end_pos.x - pos.x, end_pos.z - pos.z).length()
		if seg_len < MIN_LINEAR_LENGTH_M:
			return {
				"ok": false,
				"reason": "Span %.1f m is shorter than %.1f m minimum" % [seg_len, MIN_LINEAR_LENGTH_M],
			}
		if seg_len > MAX_LINEAR_LENGTH_M:
			return {
				"ok": false,
				"reason": "Span %.1f m exceeds %.1f m maximum" % [seg_len, MAX_LINEAR_LENGTH_M],
			}

	var cand_obb: Dictionary = _build_obb_2d(def, pos, yaw_rad, end_pos)
	var cand_bunker: bool = bool(def["is_bunker_module"])
	var around: Vector3 = _around(def, pos, end_pos)

	for existing_id in structures:
		var other: Dictionary = structures[existing_id]
		if String(other["state"]) == "ruined":
			continue
		if Vector2i(other["hex_coord"]) != hex_coord:
			continue
		var other_def: Dictionary = BaseCatalog.peek(String(other["def_id"]))
		if other_def.is_empty():
			continue
		var there: Vector3 = _around(other_def, other["pos"], other["end_pos"])
		if Vector2(around.x - there.x, around.y - there.y).length() > around.z + there.z:
			continue
		var other_obb: Dictionary = _build_obb_2d(
			other_def,
			other["pos"] as Vector3,
			float(other["yaw_rad"]),
			other["end_pos"] as Vector3
		)
		if BaseCatalog.is_dug_line(def_id) and BaseCatalog.is_dug_line(String(other["def_id"])) and String(other["faction"]) == faction:
			if absf((cand_obb["uz"] as Vector2).cross(other_obb["uz"] as Vector2)) >= TRENCH_CROSS_SIN:
				continue # trenches may bend, branch and cross
		var eps: float = SNAP_CONTACT_EPS_M
		if (
			cand_bunker
			and bool(other_def["is_bunker_module"])
			and String(other["faction"]) == faction
			and (is_lin or bool(other_def["is_linear"]))
			and (cand_obb["center"] as Vector2).distance_to(other_obb["center"] as Vector2) >= 2.5
		):
			eps = TRENCH_JOINT_EPS_M
		if _obbs_overlap_2d(cand_obb, other_obb, eps):
			return {
				"ok": false,
				"reason": "Overlaps existing %s (%s)" % [String(other_def["name"]), String(existing_id)],
			}

	return {"ok": true, "reason": ""}


## A circle that surely holds a whole structure, as (x, z, radius), to skip whatever is far away.
static func _around(def: Dictionary, pos: Vector3, end_pos: Vector3) -> Vector3:
	var a := Vector2(pos.x, pos.z)
	var b: Vector2 = Vector2(end_pos.x, end_pos.z) if end_pos != Vector3.ZERO else a
	var mid: Vector2 = (a + b) * 0.5
	return Vector3(mid.x, mid.y, a.distance_to(b) * 0.5 + (def["footprint_m"] as Vector2).length() + 1.0)


func place_blueprint(
	def_id: String,
	faction: String,
	hex_coord: Vector2i,
	pos: Vector3,
	yaw_rad: float,
	end_pos: Vector3 = Vector3.ZERO,
	terrain_slope_deg: float = 0.0,
	water_depth_m: float = 0.0
) -> Dictionary:
	var check: Dictionary = validate_placement(
		def_id, pos, yaw_rad, end_pos, faction, terrain_slope_deg, water_depth_m, hex_coord
	)
	if not bool(check["ok"]):
		return {"ok": false, "id": "", "reason": String(check["reason"])}

	var def: Dictionary = BaseCatalog.get_def(def_id)
	var id: String = "struct_%d" % _next_id
	_next_id += 1

	var base_max_hp: float = BaseCatalog.max_hp(def_id, 1)
	var stockpile_id: String = ("stockpile_%s" % id) if bool(def["provides_stockpile"]) else ""
	var stored_end: Vector3 = end_pos if bool(def["is_linear"]) else Vector3.ZERO

	structures[id] = {
		"id": id,
		"def_id": def_id,
		"faction": faction,
		"hex_coord": hex_coord,
		"pos": pos,
		"yaw_rad": yaw_rad,
		"end_pos": stored_end,
		"tier": 1,
		"target_tier": 1,
		"state": "blueprint",
		"build_progress": 0.0,
		"hp": maxf(1.0, base_max_hp * 0.10),
		"max_hp": base_max_hp,
		"structural_integrity": 1.0,
		"network_id": "",
		"is_powered": false,
		"has_garrison_ai": false,
		"gsup_protected": true,
		"dry_sec": 0.0,
		"stockpile_id": stockpile_id,
		"materials_spent": {},
		"gsup_accum": 0.0,
		"voxel_carved": false,
	}

	if not placing_many:
		recompute_networks()
	structure_placed.emit(id)
	return {"ok": true, "id": id, "reason": ""}


# ------------------------------------------------------------------ construction & upgrades

func work_structure(struct_id: String, work_points: float, available_materials: Dictionary) -> Dictionary:
	if not structures.has(struct_id):
		return {"ok": false, "reason": "Structure not found", "progress": 0.0, "completed": false, "consumed": {}}
	if work_points <= 0.0:
		return {
			"ok": false,
			"reason": "Work points must be positive",
			"progress": float(structures[struct_id]["build_progress"]),
			"completed": false,
			"consumed": {},
		}

	var s: Dictionary = structures[struct_id]
	var cur_state: String = String(s["state"])
	if cur_state != "blueprint" and cur_state != "upgrading":
		return {
			"ok": false,
			"reason": "Structure is not under construction (state: %s)" % cur_state,
			"progress": float(s["build_progress"]),
			"completed": false,
			"consumed": {},
		}

	var def_id: String = String(s["def_id"])
	var def: Dictionary = BaseCatalog.get_def(def_id)
	var stage_tier: int = int(s.get("target_tier", 1))
	var total_cost: Dictionary = BaseCatalog.upgrade_cost(def_id, stage_tier)
	var total_work: float = maxf(1.0, BaseCatalog.work_for_tier(def_id, stage_tier))

	var old_progress: float = clampf(float(s["build_progress"]), 0.0, 1.0)
	var desired_progress: float = minf(1.0, old_progress + work_points / total_work)
	var spent_map: Dictionary = s["materials_spent"]

	# Determine the maximum progress achievable given available physical materials.
	var actual_progress: float = desired_progress
	var limiting_mat: String = ""
	for mat_key_raw in total_cost:
		var mat_key: String = String(mat_key_raw)
		if mat_key == "shovel_work":
			continue
		var total_req: int = int(total_cost[mat_key_raw])
		if total_req <= 0:
			continue
		var already_spent: int = int(spent_map.get(mat_key, 0))
		var avail: int = maxi(0, int(available_materials.get(mat_key, 0)))
		var max_with_avail: float = minf(1.0, float(already_spent + avail) / float(total_req))
		if max_with_avail < actual_progress:
			actual_progress = max_with_avail
			limiting_mat = mat_key

	if actual_progress <= old_progress + 1e-7:
		var reason: String = (
			"Insufficient %s" % limiting_mat if limiting_mat != "" else "No construction progress possible"
		)
		return {
			"ok": false,
			"reason": reason,
			"progress": old_progress,
			"completed": false,
			"consumed": {},
		}

	if actual_progress >= 1.0 - 1e-6:
		actual_progress = 1.0

	var consumed: Dictionary = {}
	for mat_key_raw in total_cost:
		var mat_key: String = String(mat_key_raw)
		if mat_key == "shovel_work":
			continue
		var total_req: int = int(total_cost[mat_key_raw])
		if total_req <= 0:
			continue
		var already_spent: int = int(spent_map.get(mat_key, 0))
		var target_spent: int = total_req if actual_progress >= 1.0 else mini(
			total_req,
			roundi(float(total_req) * actual_progress)
		)
		var avail: int = maxi(0, int(available_materials.get(mat_key, 0)))
		var delta_mat: int = clampi(target_spent - already_spent, 0, avail)
		if delta_mat > 0:
			available_materials[mat_key] = avail - delta_mat
			spent_map[mat_key] = already_spent + delta_mat
			consumed[mat_key] = delta_mat

	s["build_progress"] = actual_progress
	if cur_state == "blueprint":
		var base_max: float = float(s["max_hp"])
		s["hp"] = lerpf(maxf(1.0, base_max * 0.10), base_max, actual_progress)

	var completed: bool = actual_progress >= 1.0
	if completed:
		s["tier"] = stage_tier
		s["target_tier"] = stage_tier
		s["state"] = "built"
		s["build_progress"] = 1.0
		s["materials_spent"] = {}
		var new_base_hp: float = BaseCatalog.max_hp(def_id, stage_tier)
		s["max_hp"] = new_base_hp
		s["hp"] = new_base_hp
		if stage_tier >= 3 or total_cost.has("concrete"):
			s["dry_sec"] = float(def["concrete_cure_sec"])
		if not bool(s["voxel_carved"]) and String(def["voxel_carve"]) != "none" and _on_bound_ground(s):
			_apply_voxel_carve(s, def)
			s["voxel_carved"] = true
		recompute_networks()

	structure_updated.emit(struct_id)
	return {
		"ok": true,
		"reason": "",
		"progress": actual_progress,
		"completed": completed,
		"consumed": consumed,
	}


func start_upgrade(struct_id: String, target_tier: int) -> Dictionary:
	if not structures.has(struct_id):
		return {"ok": false, "reason": "Structure not found"}

	var s: Dictionary = structures[struct_id]
	var cur_state: String = String(s["state"])
	if cur_state != "built":
		return {"ok": false, "reason": "Structure must be built before upgrading (state: %s)" % cur_state}

	var def_id: String = String(s["def_id"])
	var def: Dictionary = BaseCatalog.get_def(def_id)
	var cur_tier: int = int(s["tier"])
	var max_t: int = int(def["max_tier"])

	if target_tier != cur_tier + 1:
		return {
			"ok": false,
			"reason": "Must upgrade sequentially from Tier %d to Tier %d" % [cur_tier, cur_tier + 1],
		}
	if target_tier > max_t:
		return {
			"ok": false,
			"reason": "%s cannot upgrade past Tier %d" % [String(def["name"]), max_t],
		}
	if float(s["dry_sec"]) > 0.0:
		return {"ok": false, "reason": "Cannot upgrade while concrete is still curing"}

	var unlocked_tech: int = get_effective_tech_tier(struct_id)
	if unlocked_tech < target_tier:
		return {
			"ok": false,
			"reason": "Requires Bunker Base Tech Tier %d (current: Tier %d)" % [target_tier, unlocked_tech],
		}

	s["state"] = "upgrading"
	s["target_tier"] = target_tier
	s["build_progress"] = 0.0
	s["materials_spent"] = {}

	structure_updated.emit(struct_id)
	return {
		"ok": true,
		"reason": "",
		"target_tier": target_tier,
		"cost": BaseCatalog.upgrade_cost(def_id, target_tier),
		"work_required": BaseCatalog.work_for_tier(def_id, target_tier),
	}


# ------------------------------------------------------------------ damage & repair

func damage_structure(struct_id: String, damage: float, explosive_mult: float = 1.0) -> Dictionary:
	if not structures.has(struct_id):
		return {
			"ok": false,
			"reason": "Structure not found",
			"damage_applied": 0.0,
			"hp": 0.0,
			"max_hp": 0.0,
			"state": "",
			"destroyed": false,
			"structural_integrity": 1.0,
		}
	var s: Dictionary = structures[struct_id]
	if String(s["state"]) == "ruined":
		return {
			"ok": false,
			"reason": "Structure is already ruined",
			"damage_applied": 0.0,
			"hp": 0.0,
			"max_hp": float(s["max_hp"]),
			"state": "ruined",
			"destroyed": false,
			"structural_integrity": float(s.get("structural_integrity", 1.0)),
		}
	if damage <= 0.0 or explosive_mult <= 0.0:
		return {
			"ok": true,
			"reason": "",
			"damage_applied": 0.0,
			"hp": float(s["hp"]),
			"max_hp": float(s["max_hp"]),
			"state": String(s["state"]),
			"destroyed": false,
			"structural_integrity": float(s.get("structural_integrity", 1.0)),
		}

	var integrity: float = float(s.get("structural_integrity", 1.0))
	var wet_mult: float = WET_CONCRETE_DAMAGE_MULT if float(s["dry_sec"]) > 0.0 else 1.0
	# max_hp already reflects bunker structural_integrity scaling; wet concrete adds vulnerability until cured.
	var applied: float = damage * explosive_mult * wet_mult
	var new_hp: float = maxf(0.0, float(s["hp"]) - applied)
	s["hp"] = new_hp

	if new_hp <= 0.0:
		_mark_ruined(s)
		recompute_networks()
		structure_destroyed.emit(struct_id)
		structure_updated.emit(struct_id)
		return {
			"ok": true,
			"reason": "",
			"damage_applied": applied,
			"hp": 0.0,
			"max_hp": float(s["max_hp"]),
			"state": "ruined",
			"destroyed": true,
			"structural_integrity": integrity,
		}

	structure_updated.emit(struct_id)
	return {
		"ok": true,
		"reason": "",
		"damage_applied": applied,
		"hp": new_hp,
		"max_hp": float(s["max_hp"]),
		"state": String(s["state"]),
		"destroyed": false,
		"structural_integrity": integrity,
	}


func repair_structure(struct_id: String, work_points: float, available_materials: Dictionary) -> Dictionary:
	if not structures.has(struct_id):
		return {"ok": false, "reason": "Structure not found", "hp": 0.0, "max_hp": 0.0, "repaired": 0.0, "consumed": {}}
	var s: Dictionary = structures[struct_id]
	var cur_state: String = String(s["state"])
	if cur_state == "blueprint" or cur_state == "ruined":
		return {
			"ok": false,
			"reason": "Cannot repair structure in state: %s" % cur_state,
			"hp": float(s["hp"]),
			"max_hp": float(s["max_hp"]),
			"repaired": 0.0,
			"consumed": {},
		}
	if work_points <= 0.0:
		return {
			"ok": false,
			"reason": "Work points must be positive",
			"hp": float(s["hp"]),
			"max_hp": float(s["max_hp"]),
			"repaired": 0.0,
			"consumed": {},
		}

	var cur_hp: float = float(s["hp"])
	var max_hp_val: float = maxf(1.0, float(s["max_hp"]))
	var missing_hp: float = maxf(0.0, max_hp_val - cur_hp)
	if missing_hp <= 1e-6:
		return {
			"ok": true,
			"reason": "",
			"hp": max_hp_val,
			"max_hp": max_hp_val,
			"repaired": 0.0,
			"consumed": {},
		}

	var def_id: String = String(s["def_id"])
	var tier: int = int(s["tier"])
	var full_repair_work: float = maxf(1.0, BaseCatalog.work_for_tier(def_id, tier) * REPAIR_WORK_RATIO)
	var desired_frac: float = minf(missing_hp / max_hp_val, work_points / full_repair_work)
	var full_cost: Dictionary = BaseCatalog.repair_cost(def_id, tier)

	var actual_frac: float = desired_frac
	var limiting_mat: String = ""
	for mat_key_raw in full_cost:
		var mat_key: String = String(mat_key_raw)
		var full_qty: int = int(full_cost[mat_key_raw])
		if full_qty <= 0:
			continue
		var avail: int = maxi(0, int(available_materials.get(mat_key, 0)))
		var max_frac: float = float(avail) / float(full_qty)
		if max_frac < actual_frac:
			actual_frac = max_frac
			limiting_mat = mat_key

	if actual_frac <= 1e-7:
		return {
			"ok": false,
			"reason": "Insufficient %s for repair" % limiting_mat if limiting_mat != "" else "Unable to repair",
			"hp": cur_hp,
			"max_hp": max_hp_val,
			"repaired": 0.0,
			"consumed": {},
		}

	var consumed: Dictionary = {}
	for mat_key_raw in full_cost:
		var mat_key: String = String(mat_key_raw)
		var full_qty: int = int(full_cost[mat_key_raw])
		if full_qty <= 0:
			continue
		var avail: int = maxi(0, int(available_materials.get(mat_key, 0)))
		var need: int = mini(avail, maxi(1, ceili(float(full_qty) * actual_frac - 1e-6)))
		if need > 0:
			available_materials[mat_key] = avail - need
			consumed[mat_key] = need

	var hp_gain: float = minf(missing_hp, max_hp_val * actual_frac)
	s["hp"] = minf(max_hp_val, cur_hp + hp_gain)
	structure_updated.emit(struct_id)
	return {
		"ok": true,
		"reason": "",
		"hp": float(s["hp"]),
		"max_hp": max_hp_val,
		"repaired": hp_gain,
		"consumed": consumed,
	}


## Takes something down again, whatever state it is in. Returns the materials that went into it.
func take_down(struct_id: String) -> Dictionary:
	var spent: Dictionary = (structures.get(struct_id, {}) as Dictionary).get("materials_spent", {})
	if structures.erase(struct_id):
		recompute_networks()
	return spent


## Removes a ruined structure record so the footprint can be reused cleanly.
func remove_ruined(struct_id: String) -> bool:
	if not structures.has(struct_id):
		return false
	if String(structures[struct_id]["state"]) != "ruined":
		return false
	structures.erase(struct_id)
	recompute_networks()
	return true


# ------------------------------------------------------------------ bunker networks, power & Garrison AI

func recompute_networks() -> void:
	networks.clear()
	var sorted_ids: Array[String] = _sorted_structure_ids()

	for id in sorted_ids:
		var s: Dictionary = structures[id]
		s["network_id"] = ""
		s["is_powered"] = false
		s["has_garrison_ai"] = false
		s["structural_integrity"] = 1.0

	# 1. BFS over non-ruined modular bunker pieces within SNAP_LINK_RANGE_M.
	var bunker_ids: Array[String] = []
	for id in sorted_ids:
		var s: Dictionary = structures[id]
		if String(s["state"]) == "ruined":
			continue
		if BaseCatalog.is_dug_line(String(s["def_id"])) and not link_trenches:
			var whole: float = BaseCatalog.max_hp(String(s["def_id"]), int(s["tier"]))
			s["hp"] = whole * clampf(float(s["hp"]) / maxf(1.0, float(s["max_hp"])), 0.0, 1.0)
			s["max_hp"] = whole
		elif BaseCatalog.is_bunker_module(String(s["def_id"])):
			bunker_ids.append(id)

	var visited: Dictionary = {}
	for start_id in bunker_ids:
		if visited.has(start_id):
			continue
		var comp_ids: Array[String] = []
		var queue: Array[String] = [start_id]
		visited[start_id] = true

		while not queue.is_empty():
			var cur_id: String = queue.pop_front()
			comp_ids.append(cur_id)
			var cur_s: Dictionary = structures[cur_id]
			for other_id in bunker_ids:
				if visited.has(other_id):
					continue
				var other_s: Dictionary = structures[other_id]
				if String(cur_s["faction"]) != String(other_s["faction"]):
					continue
				if Vector2i(cur_s["hex_coord"]) != Vector2i(other_s["hex_coord"]):
					continue
				if _structure_distance_2d(cur_s, other_s) <= SNAP_LINK_RANGE_M:
					visited[other_id] = true
					queue.append(other_id)

		comp_ids.sort()
		var net_id: String = "net_%s" % comp_ids[0]
		var active_ids: Array[String] = []
		var core_ids: Array[String] = []
		var total_gen: float = 0.0
		var total_draw: float = 0.0
		var integrity_sum: float = 0.0

		for mid in comp_ids:
			var ms: Dictionary = structures[mid]
			ms["network_id"] = net_id
			if _is_active_structure(ms):
				active_ids.append(mid)
				var mdef: Dictionary = BaseCatalog.get_def(String(ms["def_id"]))
				total_gen += float(mdef["power_gen_mw"])
				total_draw += float(mdef["power_draw_mw"])
				integrity_sum += float(mdef["integrity_mult"])
				if bool(mdef["provides_garrison_ai"]):
					core_ids.append(mid)

		var integrity: float = 1.0
		if active_ids.size() > 1:
			var avg_mult: float = integrity_sum / float(active_ids.size())
			integrity = clampf(pow(avg_mult, float(active_ids.size() - 1)), MIN_STRUCTURAL_INTEGRITY, 1.0)

		var net_powered: bool = total_gen > 0.0 and total_gen >= total_draw
		for mid in active_ids:
			var ms: Dictionary = structures[mid]
			ms["is_powered"] = net_powered
			ms["structural_integrity"] = integrity
			var old_max: float = maxf(1.0, float(ms["max_hp"]))
			var new_max: float = BaseCatalog.max_hp(String(ms["def_id"]), int(ms["tier"])) * integrity
			var hp_ratio: float = clampf(float(ms["hp"]) / old_max, 0.0, 1.0)
			ms["max_hp"] = new_max
			ms["hp"] = new_max * hp_ratio

		var first_s: Dictionary = structures[comp_ids[0]]
		networks[net_id] = {
			"id": net_id,
			"faction": String(first_s["faction"]),
			"hex_coord": Vector2i(first_s["hex_coord"]),
			"member_ids": comp_ids,
			"active_ids": active_ids,
			"piece_count": active_ids.size(),
			"power_gen_mw": total_gen,
			"power_draw_mw": total_draw,
			"is_powered": net_powered,
			"structural_integrity": integrity,
			"has_core": not core_ids.is_empty(),
			"core_ids": core_ids,
		}

	# 2. Distribute power from active non-bunker power generators (e.g. power_generator)
	#    to nearby unpowered bunker networks and industrial/support facilities.
	var gen_remaining: Dictionary = {}
	var gen_ids: Array[String] = []
	for id in sorted_ids:
		var s: Dictionary = structures[id]
		if not _is_active_structure(s):
			continue
		var def: Dictionary = BaseCatalog.get_def(String(s["def_id"]))
		if not bool(def["is_bunker_module"]) and float(def["power_gen_mw"]) > 0.0:
			gen_ids.append(id)
			gen_remaining[id] = float(def["power_gen_mw"])
			s["is_powered"] = true

	if not gen_ids.is_empty():
		var net_keys: Array[String] = []
		for nk in networks.keys():
			net_keys.append(String(nk))
		net_keys.sort()
		for nk in net_keys:
			var net: Dictionary = networks[nk]
			if bool(net["is_powered"]):
				continue
			var net_active_ids: Array = net["active_ids"]
			if net_active_ids.is_empty():
				continue
			var deficit: float = maxf(0.0, float(net["power_draw_mw"]) - float(net["power_gen_mw"]))
			if deficit <= 0.0:
				continue
			for gid in gen_ids:
				var gs: Dictionary = structures[gid]
				if String(gs["faction"]) != String(net["faction"]):
					continue
				if Vector2i(gs["hex_coord"]) != Vector2i(net["hex_coord"]):
					continue
				if float(gen_remaining[gid]) < deficit:
					continue
				if _is_near_any_structure(gs, net_active_ids, POWER_CONDUIT_RANGE_M):
					gen_remaining[gid] = float(gen_remaining[gid]) - deficit
					net["power_gen_mw"] = float(net["power_gen_mw"]) + deficit
					net["is_powered"] = true
					for mid in net_active_ids:
						structures[mid]["is_powered"] = true
					break

		for id in sorted_ids:
			var s: Dictionary = structures[id]
			if not _is_active_structure(s):
				continue
			var def: Dictionary = BaseCatalog.get_def(String(s["def_id"]))
			if bool(def["is_bunker_module"]):
				continue
			var draw: float = float(def["power_draw_mw"])
			if draw <= 0.0:
				continue
			var best_gid: String = ""
			var best_dist: float = INF
			for gid in gen_ids:
				var gs: Dictionary = structures[gid]
				if String(gs["faction"]) != String(s["faction"]):
					continue
				if Vector2i(gs["hex_coord"]) != Vector2i(s["hex_coord"]):
					continue
				if float(gen_remaining[gid]) < draw:
					continue
				var d: float = _structure_distance_2d(s, gs)
				if d <= POWER_CONDUIT_RANGE_M and d < best_dist:
					best_dist = d
					best_gid = gid
			if best_gid != "":
				gen_remaining[best_gid] = float(gen_remaining[best_gid]) - draw
				s["is_powered"] = true

	# 3. Activate Garrison AI for active structures within garrison_range_m of a friendly built Core/Town Hall/Relic/FOB.
	var ai_providers: Array[Dictionary] = []
	for id in sorted_ids:
		var s: Dictionary = structures[id]
		if not _is_active_structure(s):
			continue
		if BaseCatalog.provides_garrison_ai(String(s["def_id"])):
			ai_providers.append(s)

	for id in sorted_ids:
		var s: Dictionary = structures[id]
		if not _is_active_structure(s):
			continue
		var ai_on: bool = false
		var s_net: String = String(s["network_id"])
		for p in ai_providers:
			if String(p["faction"]) != String(s["faction"]):
				continue
			if Vector2i(p["hex_coord"]) != Vector2i(s["hex_coord"]):
				continue
			if String(p["id"]) == id:
				ai_on = true
				break
			if s_net != "" and s_net == String(p["network_id"]):
				ai_on = true
				break
			var p_def: Dictionary = BaseCatalog.get_def(String(p["def_id"]))
			if _structure_distance_2d(s, p) <= float(p_def["garrison_range_m"]):
				ai_on = true
				break
		s["has_garrison_ai"] = ai_on

	networks_recomputed.emit()


# ------------------------------------------------------------------ simulation tick & tactical queries

func tick(dt_sim: float, supply_provider: Callable = Callable()) -> void:
	if dt_sim <= 0.0:
		return

	var any_destroyed: bool = false
	for id in _sorted_structure_ids():
		var s: Dictionary = structures[id]
		if not _is_active_structure(s):
			continue

		var def: Dictionary = BaseCatalog.get_def(String(s["def_id"]))
		var dirty: bool = false

		# Concrete curing timer for T3 / concrete structures
		var dry_before: float = float(s["dry_sec"])
		if dry_before > 0.0:
			var dry_after: float = maxf(0.0, dry_before - dt_sim)
			s["dry_sec"] = dry_after
			if dry_after == 0.0:
				dirty = true

		# Garrison Supply consumption and unsupplied decay
		var gsup_rate_per_sec: float = float(def["gsup_per_hour"]) / 3600.0
		if gsup_rate_per_sec > 0.0:
			var accum: float = float(s.get("gsup_accum", 0.0)) + gsup_rate_per_sec * dt_sim
			if accum >= 1.0 - 1e-6:
				var units_due: int = maxi(1, floori(accum + 1e-6))
				accum = maxf(0.0, accum - float(units_due))
				var supplied: bool = _request_gsup(supply_provider, s, units_due)
				if bool(s["gsup_protected"]) != supplied:
					s["gsup_protected"] = supplied
					dirty = true
			s["gsup_accum"] = accum

			if not bool(s["gsup_protected"]):
				var decay_dmg: float = float(s["max_hp"]) * DECAY_FRAC_PER_HOUR * (dt_sim / 3600.0)
				if decay_dmg > 0.0:
					s["hp"] = maxf(0.0, float(s["hp"]) - decay_dmg)
					dirty = true
					if float(s["hp"]) <= 0.0:
						_mark_ruined(s)
						any_destroyed = true
						structure_destroyed.emit(id)

		if dirty:
			structure_updated.emit(id)

	if any_destroyed:
		recompute_networks()


func active_garrisons(faction: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in _sorted_structure_ids():
		var s: Dictionary = structures[id]
		if String(s["faction"]) != faction or not _is_active_structure(s):
			continue
		if not bool(s["has_garrison_ai"]):
			continue
		var def: Dictionary = BaseCatalog.get_def(String(s["def_id"]))
		var base_dps: float = float(def["garrison_fire_dps"])
		if base_dps <= 0.0:
			continue
		var powered: bool = bool(s["is_powered"])
		if bool(def["requires_power"]) and not powered:
			continue
		var tier: int = int(s["tier"])
		var tier_mult: float = 1.0 + 0.25 * float(tier - 1)
		var power_mult: float = 1.0 if (powered or float(def["power_draw_mw"]) <= 0.0) else UNPOWERED_GARRISON_MULT
		out.append({
			"id": id,
			"def_id": String(s["def_id"]),
			"faction": faction,
			"hex_coord": Vector2i(s["hex_coord"]),
			"pos": s["pos"] as Vector3,
			"yaw_rad": float(s["yaw_rad"]),
			"tier": tier,
			"range_m": float(def["garrison_range_m"]) * (1.0 if power_mult >= 1.0 else 0.75),
			"fire_dps": base_dps * tier_mult * power_mult,
			"at_pen_mm": float(def["garrison_at_pen_mm"]) * tier_mult,
			"is_powered": powered,
			"gsup_protected": bool(s["gsup_protected"]),
			"network_id": String(s["network_id"]),
		})
	return out


func watchtower_circles(faction: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in _sorted_structure_ids():
		var s: Dictionary = structures[id]
		if String(s["faction"]) != faction or not _is_active_structure(s):
			continue
		var def: Dictionary = BaseCatalog.get_def(String(s["def_id"]))
		var radius_m: float = float(def["intel_radius_m"])
		if radius_m <= 0.0:
			continue
		var powered: bool = bool(s["is_powered"])
		if bool(def["requires_power"]) and not powered:
			continue
		out.append({
			"id": id,
			"def_id": String(s["def_id"]),
			"faction": faction,
			"hex_coord": Vector2i(s["hex_coord"]),
			"pos": s["pos"] as Vector3,
			"radius_m": radius_m,
			"is_powered": powered,
			"tier": int(s["tier"]),
		})
	return out


# ------------------------------------------------------------------ serialization (D10, D20)

func serialize() -> Dictionary:
	var struct_list: Array = []
	for id in _sorted_structure_ids():
		var s: Dictionary = structures[id]
		var p: Vector3 = s["pos"]
		var ep: Vector3 = s["end_pos"]
		var hc: Vector2i = s["hex_coord"]
		struct_list.append({
			"id": String(s["id"]),
			"def_id": String(s["def_id"]),
			"faction": String(s["faction"]),
			"hex_coord": [hc.x, hc.y],
			"pos": [p.x, p.y, p.z],
			"yaw_rad": float(s["yaw_rad"]),
			"end_pos": [ep.x, ep.y, ep.z],
			"tier": int(s["tier"]),
			"target_tier": int(s.get("target_tier", s["tier"])),
			"state": String(s["state"]),
			"build_progress": float(s["build_progress"]),
			"hp": float(s["hp"]),
			"max_hp": float(s["max_hp"]),
			"structural_integrity": float(s.get("structural_integrity", 1.0)),
			"network_id": String(s["network_id"]),
			"is_powered": bool(s["is_powered"]),
			"has_garrison_ai": bool(s["has_garrison_ai"]),
			"gsup_protected": bool(s["gsup_protected"]),
			"dry_sec": float(s["dry_sec"]),
			"stockpile_id": String(s["stockpile_id"]),
			"materials_spent": (s["materials_spent"] as Dictionary).duplicate(true),
			"gsup_accum": float(s.get("gsup_accum", 0.0)),
			"voxel_carved": bool(s.get("voxel_carved", false)),
		})
	return {
		"version": SERIALIZATION_VERSION,
		"next_id": _next_id,
		"faction_tech_tier": faction_tech_tier.duplicate(true),
		"network_tech_tier": network_tech_tier.duplicate(true),
		"structures": struct_list,
	}


func deserialize(data: Dictionary) -> void:
	structures.clear()
	networks.clear()
	faction_tech_tier.clear()
	network_tech_tier.clear()

	_next_id = maxi(1, int(data.get("next_id", 1)))

	var raw_fac_tech: Variant = data.get("faction_tech_tier", {})
	if raw_fac_tech is Dictionary:
		for k in raw_fac_tech:
			faction_tech_tier[String(k)] = clampi(int(raw_fac_tech[k]), 1, 3)

	var raw_net_tech: Variant = data.get("network_tech_tier", {})
	if raw_net_tech is Dictionary:
		for k in raw_net_tech:
			network_tech_tier[String(k)] = clampi(int(raw_net_tech[k]), 1, 3)

	var raw_structs: Variant = data.get("structures", [])
	var items: Array = []
	if raw_structs is Array:
		items = raw_structs
	elif raw_structs is Dictionary:
		items = (raw_structs as Dictionary).values()

	for item in items:
		if not (item is Dictionary):
			continue
		var d: Dictionary = item
		var def_id: String = String(d.get("def_id", ""))
		if not BaseCatalog.has_def(def_id):
			continue
		var id: String = String(d.get("id", "struct_%d" % _next_id))
		var tier: int = clampi(int(d.get("tier", 1)), 1, int(BaseCatalog.get_def(def_id)["max_tier"]))
		var fallback_hp: float = BaseCatalog.max_hp(def_id, tier)
		var loaded_max_hp: float = maxf(1.0, float(d.get("max_hp", fallback_hp)))
		var spent_copy: Dictionary = {}
		var raw_spent: Variant = d.get("materials_spent", {})
		if raw_spent is Dictionary:
			for mk in raw_spent:
				spent_copy[String(mk)] = int(raw_spent[mk])

		structures[id] = {
			"id": id,
			"def_id": def_id,
			"faction": String(d.get("faction", "friendly")),
			"hex_coord": _decode_vec2i(d.get("hex_coord", [0, 0])),
			"pos": _decode_vec3(d.get("pos", [0.0, 0.0, 0.0])),
			"yaw_rad": float(d.get("yaw_rad", 0.0)),
			"end_pos": _decode_vec3(d.get("end_pos", [0.0, 0.0, 0.0])),
			"tier": tier,
			"target_tier": int(d.get("target_tier", tier)),
			"state": String(d.get("state", "built")),
			"build_progress": clampf(float(d.get("build_progress", 1.0)), 0.0, 1.0),
			"hp": clampf(float(d.get("hp", loaded_max_hp)), 0.0, loaded_max_hp),
			"max_hp": loaded_max_hp,
			"structural_integrity": float(d.get("structural_integrity", 1.0)),
			"network_id": String(d.get("network_id", "")),
			"is_powered": bool(d.get("is_powered", false)),
			"has_garrison_ai": bool(d.get("has_garrison_ai", false)),
			"gsup_protected": bool(d.get("gsup_protected", true)),
			"dry_sec": maxf(0.0, float(d.get("dry_sec", 0.0))),
			"stockpile_id": String(d.get("stockpile_id", "")),
			"materials_spent": spent_copy,
			"gsup_accum": maxf(0.0, float(d.get("gsup_accum", 0.0))),
			"voxel_carved": bool(d.get("voxel_carved", false)),
		}
		if id.begins_with("struct_"):
			var num_str: String = id.trim_prefix("struct_")
			if num_str.is_valid_int():
				_next_id = maxi(_next_id, int(num_str) + 1)

	recompute_networks()


# ------------------------------------------------------------------ internal helpers

func _is_active_structure(s: Dictionary) -> bool:
	var st: String = String(s["state"])
	return st == "built" or st == "upgrading"


func _mark_ruined(s: Dictionary) -> void:
	s["hp"] = 0.0
	s["state"] = "ruined"
	s["is_powered"] = false
	s["has_garrison_ai"] = false
	s["dry_sec"] = 0.0
	s["network_id"] = ""


func _sorted_structure_ids() -> Array[String]:
	var keys: Array[String] = []
	for k in structures.keys():
		keys.append(String(k))
	keys.sort()
	return keys


func _request_gsup(supply_provider: Callable, s: Dictionary, units_due: int) -> bool:
	if not supply_provider.is_valid():
		return false
	var argc: int = supply_provider.get_argument_count()
	var res: Variant = false
	if argc <= 0:
		res = supply_provider.call()
	elif argc == 1:
		res = supply_provider.call(float(units_due))
	elif argc == 2:
		res = supply_provider.call(s, float(units_due))
	elif argc == 3:
		res = supply_provider.call(String(s["faction"]), Vector2i(s["hex_coord"]), float(units_due))
	else:
		res = supply_provider.call(String(s["faction"]), Vector2i(s["hex_coord"]), float(units_due), String(s["id"]))
	if res is bool:
		return bool(res)
	if res is int or res is float:
		return float(res) >= float(units_due) - 1e-6
	return bool(res)


## Only the hexagon being looked at has ground in memory. Digging anywhere else waits until it is.
func _on_bound_ground(s: Dictionary) -> bool:
	return _voxel_hex == null or Vector2i(s["hex_coord"]) == Vector2i(_voxel_hex)


func _apply_voxel_carve(s: Dictionary, def: Dictionary) -> void:
	if _voxel_world == null:
		return
	var carve_kind: String = String(def["voxel_carve"])
	if carve_kind == "none":
		return

	var pos: Vector3 = s["pos"]
	var end_pos: Vector3 = s["end_pos"]
	var yaw_rad: float = float(s["yaw_rad"])
	var fp: Vector2 = def["footprint_m"]
	var ground_y: float = _resolve_ground_y(pos.x, pos.y, pos.z)

	match carve_kind:
		"trench":
			var a_pt: Vector3
			var b_pt: Vector3
			if end_pos != Vector3.ZERO and Vector2(end_pos.x - pos.x, end_pos.z - pos.z).length_squared() >= 0.01:
				a_pt = Vector3(pos.x, ground_y, pos.z)
				b_pt = Vector3(end_pos.x, _resolve_ground_y(end_pos.x, end_pos.y, end_pos.z), end_pos.z)
			else:
				var fwd_trench: Vector3 = Basis(Vector3.UP, yaw_rad) * Vector3.FORWARD
				var half_l: float = fp.y * 0.5
				var pa: Vector3 = pos - fwd_trench * half_l
				var pb: Vector3 = pos + fwd_trench * half_l
				a_pt = Vector3(pa.x, _resolve_ground_y(pa.x, pos.y, pa.z), pa.z)
				b_pt = Vector3(pb.x, _resolve_ground_y(pb.x, pos.y, pb.z), pb.z)
			var width_m: float = maxf(fp.x, 1.4)
			var depth_m: float = maxf(float(def["height_m"]) * 0.9, 1.35)
			_voxel_world.carve_trench_capsule(a_pt, b_pt, width_m, depth_m, 0.45)
		"bunker_room":
			var half_ext := Vector3(maxf(fp.x * 0.44, 1.2), 1.35, maxf(fp.y * 0.44, 1.2))
			var room_center := Vector3(pos.x, ground_y - 1.2, pos.z)
			var fwd_bunker: Vector3 = Basis(Vector3.UP, yaw_rad) * Vector3.FORWARD
			var doorway_dir := Vector3(fwd_bunker.x, 0.25, fwd_bunker.z)
			_voxel_world.carve_bunker_room(room_center, half_ext, yaw_rad, doorway_dir)
		"pit":
			var pit_radius: float = maxf(minf(fp.x, fp.y) * 0.42, 1.8)
			_voxel_world.carve_sphere(Vector3(pos.x, ground_y + 0.35, pos.z), pit_radius, 0.55)
		"pad":
			var pad_radius: float = maxf(fp.x, fp.y) * 0.55
			var mat_id: int = VoxelWorldData.MAT_CONCRETE if int(s["tier"]) >= 3 else VoxelWorldData.MAT_MUD
			_voxel_world.flatten_pad(Vector3(pos.x, ground_y, pos.z), pad_radius, ground_y, mat_id)


func _resolve_ground_y(x: float, y: float, z: float) -> float:
	if _voxel_world == null:
		return y
	var surf_y: float = _voxel_world.surface_y(x, z)
	if absf(y) < 1e-4 and absf(surf_y) > 0.05:
		return surf_y
	return y


func _is_near_any_structure(source: Dictionary, target_ids: Array, max_dist_m: float) -> bool:
	for tid in target_ids:
		if _structure_distance_2d(source, structures[tid]) <= max_dist_m:
			return true
	return false


func _structure_distance_2d(a: Dictionary, b: Dictionary) -> float:
	var seg_a: Array[Vector2] = _structure_segment_2d(a)
	var seg_b: Array[Vector2] = _structure_segment_2d(b)
	return _segment_to_segment_distance_2d(seg_a[0], seg_a[1], seg_b[0], seg_b[1])


func _structure_segment_2d(s: Dictionary) -> Array[Vector2]:
	var p0 := Vector2((s["pos"] as Vector3).x, (s["pos"] as Vector3).z)
	var seg: Array[Vector2] = [p0, p0]
	if BaseCatalog.is_linear(String(s["def_id"])):
		var ep: Vector3 = s["end_pos"]
		if ep != Vector3.ZERO and not ep.is_equal_approx(s["pos"] as Vector3):
			seg[1] = Vector2(ep.x, ep.z)
	return seg


func _segment_to_segment_distance_2d(a0: Vector2, a1: Vector2, b0: Vector2, b1: Vector2) -> float:
	var a_point: bool = a0.distance_squared_to(a1) < 1e-6
	var b_point: bool = b0.distance_squared_to(b1) < 1e-6
	if a_point and b_point:
		return a0.distance_to(b0)
	if a_point:
		return a0.distance_to(Geometry2D.get_closest_point_to_segment(a0, b0, b1))
	if b_point:
		return b0.distance_to(Geometry2D.get_closest_point_to_segment(b0, a0, a1))
	if Geometry2D.segment_intersects_segment(a0, a1, b0, b1) != null:
		return 0.0
	var d0: float = a0.distance_to(Geometry2D.get_closest_point_to_segment(a0, b0, b1))
	var d1: float = a1.distance_to(Geometry2D.get_closest_point_to_segment(a1, b0, b1))
	var d2: float = b0.distance_to(Geometry2D.get_closest_point_to_segment(b0, a0, a1))
	var d3: float = b1.distance_to(Geometry2D.get_closest_point_to_segment(b1, a0, a1))
	return minf(minf(d0, d1), minf(d2, d3))


func _build_obb_2d(def: Dictionary, pos: Vector3, yaw_rad: float, end_pos: Vector3) -> Dictionary:
	var fp: Vector2 = def["footprint_m"]
	var is_lin: bool = bool(def["is_linear"])
	if is_lin and end_pos != Vector3.ZERO and not end_pos.is_equal_approx(pos):
		var p0 := Vector2(pos.x, pos.z)
		var p1 := Vector2(end_pos.x, end_pos.z)
		var seg: Vector2 = p1 - p0
		var seg_len: float = seg.length()
		if seg_len >= 0.01:
			var uz: Vector2 = seg / seg_len
			var ux := Vector2(-uz.y, uz.x)
			return {
				"center": (p0 + p1) * 0.5,
				"ux": ux,
				"uz": uz,
				"hx": fp.x * 0.5,
				"hz": seg_len * 0.5,
			}
	var c: float = cos(yaw_rad)
	var sn: float = sin(yaw_rad)
	# Godot Basis(Vector3.UP, yaw): right = (cos, 0, -sin), forward = (-sin, 0, -cos)
	return {
		"center": Vector2(pos.x, pos.z),
		"ux": Vector2(c, -sn),
		"uz": Vector2(-sn, -c),
		"hx": fp.x * 0.5,
		"hz": fp.y * 0.5,
	}


func _obbs_overlap_2d(a: Dictionary, b: Dictionary, eps: float) -> bool:
	var d: Vector2 = (b["center"] as Vector2) - (a["center"] as Vector2)
	var ux_a: Vector2 = a["ux"]
	var uz_a: Vector2 = a["uz"]
	var ux_b: Vector2 = b["ux"]
	var uz_b: Vector2 = b["uz"]
	var ahx: float = maxf(0.05, float(a["hx"]) - eps)
	var ahz: float = maxf(0.05, float(a["hz"]) - eps)
	var bhx: float = maxf(0.05, float(b["hx"]) - eps)
	var bhz: float = maxf(0.05, float(b["hz"]) - eps)

	var axes: Array[Vector2] = [ux_a, uz_a, ux_b, uz_b]
	for axis in axes:
		var proj_d: float = absf(d.dot(axis))
		var proj_a: float = ahx * absf(ux_a.dot(axis)) + ahz * absf(uz_a.dot(axis))
		var proj_b: float = bhx * absf(ux_b.dot(axis)) + bhz * absf(uz_b.dot(axis))
		if proj_d >= proj_a + proj_b:
			return false
	return true


func _decode_vec3(raw: Variant) -> Vector3:
	if raw is Vector3:
		return raw
	if raw is Array and (raw as Array).size() >= 3:
		return Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
	return Vector3.ZERO


func _decode_vec2i(raw: Variant) -> Vector2i:
	if raw is Vector2i:
		return raw
	if raw is Vector2:
		return Vector2i(int((raw as Vector2).x), int((raw as Vector2).y))
	if raw is Array and (raw as Array).size() >= 2:
		return Vector2i(int(raw[0]), int(raw[1]))
	return Vector2i.ZERO
