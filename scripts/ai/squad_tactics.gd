class_name SquadTactics
extends RefCounted
## Arma Reforger-style tactical squad & vehicle combat AI (A5, D4, D12, D19).
## Operates purely on plain state Dictionaries + core simulation data (VoxelWorldData,
## BaseBuilder, BaseCatalog, Stockpile) with zero fixed squad-size assumptions (1..16+ men)
## and strict symmetric fog-of-war (reads ONLY perceived_threats).
## Layer: scripts/ai/ (depends only on scripts/core/ and scripts/ai/).

const HOLD_COVER: String = "HOLD_COVER"
const BOUNDING_ADVANCE: String = "BOUNDING_ADVANCE"
const SUPPRESS_AND_FLANK: String = "SUPPRESS_AND_FLANK"
const GARRISON_BUILDING: String = "GARRISON_BUILDING"
const ASSAULT: String = "ASSAULT"
const FALLBACK_RESUPPLY: String = "FALLBACK_RESUPPLY"
const MEDIC_TRIAGE: String = "MEDIC_TRIAGE"
const ENGINEER_BUILD: String = "ENGINEER_BUILD"
const LOGI_HAUL: String = "LOGI_HAUL"
const ARMOR_ENGAGE: String = "ARMOR_ENGAGE"

const ALL_STATES: Array[String] = [
	HOLD_COVER,
	BOUNDING_ADVANCE,
	SUPPRESS_AND_FLANK,
	GARRISON_BUILDING,
	ASSAULT,
	FALLBACK_RESUPPLY,
	MEDIC_TRIAGE,
	ENGINEER_BUILD,
	LOGI_HAUL,
	ARMOR_ENGAGE,
]

# assumption: tactical thresholds grounded in Arma Reforger / Squad infantry & armor doctrine
const BOUND_PHASE_SEC: float = 8.0
const SMOKE_SUPPRESSION_THRESHOLD: float = 0.55
const FLANK_OFFSET_DEG: float = 50.0
const FLANK_MIN_BOUND_M: float = 18.0
const FLANK_MAX_BOUND_M: float = 45.0
const COVER_SEARCH_RADIUS_M: float = 12.0
const ARMOR_AP_THRESHOLD_MM: float = 15.0
const VEHICLE_WITHDRAW_HP_RATIO: float = 0.35
const VEHICLE_WITHDRAW_TRACKS_HP: float = 40.0
const LOW_SUPPLY_RATIO: float = 0.45
const CRITICAL_SUPPLY_RATIO: float = 0.20
const GARRISON_SEARCH_RADIUS_M: float = 55.0
const MEDIC_REVIVE_RANGE_M: float = 3.0
const ENGINEER_WORK_RANGE_M: float = 4.5
const STAND_EYE_HEIGHT_M: float = 1.65
const CROUCH_EYE_HEIGHT_M: float = 1.00

const FIRE_SUPPORT_ROLES: Array[String] = [
	"mg",
	"lmg",
	"hmg",
	"machine_gunner",
	"machinegunner",
	"auto_rifleman",
	"automatic_rifleman",
	"fire_support",
	"support",
	"gunner",
]

const OVERWATCH_SUPPORT_ROLES: Array[String] = [
	"at",
	"anti_tank",
	"at_specialist",
	"sniper",
	"scout_sniper",
	"marksman",
	"heavy",
	"heavy_weapons",
	"artillery",
	"artillery_crew",
]

const COMMAND_UTILITY_ROLES: Array[String] = [
	"squad_leader",
	"sl",
	"leader",
	"officer",
	"medic",
	"combat_medic",
	"engineer",
	"combat_engineer",
	"logistics",
	"logi_driver",
]

const MEDIC_ROLES: Array[String] = ["medic", "combat_medic", "corpsman"]
const ENGINEER_ROLES: Array[String] = ["engineer", "combat_engineer", "sapper", "builder"]
const LOGI_ROLES: Array[String] = ["logistics", "logi_driver", "hauler", "supply_driver"]
const AT_ROLES: Array[String] = ["at", "anti_tank", "at_specialist", "anti_armor"]
const AT_WEAPONS: Array[String] = ["rpg_launcher", "atgm_launcher", "at_rifle"]

const ARMORED_THREAT_TYPES: Array[String] = [
	"tank",
	"light_tank",
	"medium_tank",
	"armor",
	"armored",
	"apc",
	"halftrack",
	"halftrack_apc",
	"armored_car",
]

const STRUCTURE_THREAT_TYPES: Array[String] = [
	"structure",
	"bunker",
	"building",
	"pillbox",
	"garrison",
	"fortification",
	"trench",
	"emplacement",
]

const NON_BALLISTIC_COVER_DEFS: Array[String] = [
	"barbed_wire",
	"minefield",
]

const GARRISONABLE_DEF_IDS: Array[String] = [
	"town_hall",
	"relic_base",
	"fob",
	"bunker_core",
	"command_post",
	"bunker_square",
	"bunker_corner",
	"rifle_garrison",
	"mg_garrison",
	"at_garrison",
	"observation_bunker",
	"rifle_pillbox",
	"mg_pillbox",
	"at_pillbox",
	"barracks",
	"armory",
	"field_hospital",
]

## Per-squad bounding overwatch timers keyed by squad_id (seconds of simulated time, D4).
var _bounding_timers: Dictionary = {}


func reset() -> void:
	_bounding_timers.clear()


# ==============================================================================
# Fireteam Splitting (1..16+ arbitrary custom squad size)
# ==============================================================================

## Splits any custom squad (N >= 0) into base_of_fire and maneuver fireteams.
## Prioritizes MG / fire_support roles into base_of_fire and guarantees N == 1 works cleanly.
func split_fireteams(member_ids: Array[String], member_roles: Dictionary) -> Dictionary:
	var base_of_fire: Array[String] = []
	var maneuver: Array[String] = []

	var clean_ids: Array[String] = []
	var seen: Dictionary = {}
	for raw_id in member_ids:
		var sid: String = raw_id.strip_edges()
		if sid.is_empty() or seen.has(sid):
			continue
		seen[sid] = true
		clean_ids.append(sid)

	var n: int = clean_ids.size()
	if n == 0:
		return {"base_of_fire": base_of_fire, "maneuver": maneuver}
	if n == 1:
		base_of_fire.append(clean_ids[0])
		return {"base_of_fire": base_of_fire, "maneuver": maneuver}

	var scored: Array[Dictionary] = []
	var fire_support_count: int = 0
	for i in range(n):
		var sid: String = clean_ids[i]
		var role_str: String = String(member_roles.get(sid, "rifleman")).strip_edges().to_lower()
		var prio: int = _base_of_fire_priority(role_str)
		if prio >= 4:
			fire_support_count += 1
		scored.append({
			"id": sid,
			"prio": prio,
			"idx": i,
		})

	scored.sort_custom(_compare_fireteam_candidate)

	# Half the squad anchors base-of-fire; ensure all MGs fit while leaving >= 1 maneuver soldier.
	var half_count: int = n >> 1
	var base_target: int = clampi(maxi(half_count, fire_support_count), 1, n - 1)

	for i in range(n):
		var sid: String = String(scored[i]["id"])
		if i < base_target:
			base_of_fire.append(sid)
		else:
			maneuver.append(sid)

	return {
		"base_of_fire": base_of_fire,
		"maneuver": maneuver,
	}


# ==============================================================================
# 3D Voxel & Modular Structure Cover Scoring
# ==============================================================================

## Scores tactical cover at `pos` against `threat_pos` using VoxelWorldData (underground
## bunkers, recessed trenches/craters, terrain defilade LOS) and BaseBuilder structures
## (built bunkers, garrisons, pillboxes, sandbag walls, concrete gates). Null-safe.
func score_cover_point(
	pos: Vector3,
	threat_pos: Vector3,
	voxel_world: VoxelWorldData,
	base_builder: BaseBuilder,
	friendly_faction: String = ""
) -> float:
	var score: float = 0.0
	var has_hard_cover: bool = false
	var is_habitable_underground: bool = false
	var effective_y: float = pos.y

	var to_threat_2d := Vector2(threat_pos.x - pos.x, threat_pos.z - pos.z)
	var threat_dist_2d: float = to_threat_2d.length()
	var threat_dir_2d: Vector2 = to_threat_2d / threat_dist_2d if threat_dist_2d > 1e-4 else Vector2(0.0, -1.0)

	# 1. Volumetric 3D voxel terrain assessment
	if voxel_world != null:
		var base_h: float = voxel_world.base_height_at(pos.x, pos.z)
		var surf_y: float = voxel_world.surface_y(pos.x, pos.z)
		var density_here: float = voxel_world.density_at(pos)
		var density_torso: float = voxel_world.density_at(pos + Vector3(0.0, 0.8, 0.0))
		var density_head: float = voxel_world.density_at(pos + Vector3(0.0, 1.3, 0.0))

		# Underground dugout / carved bunker room with habitable air cavity overhead
		if voxel_world.is_underground(pos) and (density_here > -0.25 or density_torso > -0.25):
			is_habitable_underground = true
			has_hard_cover = true
			effective_y = pos.y
			score += 4.5
		else:
			effective_y = surf_y
			# Penalize completely buried impassable coordinates only when solidly encased
			if pos.y < surf_y - 0.5 and density_torso < -0.35 and density_head < -0.35:
				score -= 3.0
			# Recessed voxel trench / crater / foxhole below natural base terrain height
			var recess_m: float = maxf(0.0, base_h - minf(surf_y, pos.y))
			if recess_m >= 0.35:
				score += minf(recess_m, 2.2) * 1.8
				has_hard_cover = true

			# Immediate forward parapet / berm breastwork on the threat-facing lip (1.0..2.4 m)
			if threat_dist_2d > 2.5:
				var best_lip_rise: float = 0.0
				for d_lip in [1.1, 1.6, 2.2]:
					var lx: float = pos.x + threat_dir_2d.x * d_lip
					var lz: float = pos.z + threat_dir_2d.y * d_lip
					var lip_rise: float = voxel_world.surface_y(lx, lz) - effective_y
					if lip_rise > best_lip_rise:
						best_lip_rise = lip_rise
				if best_lip_rise >= 0.55:
					score += minf(best_lip_rise, 1.8) * 0.75
					has_hard_cover = true

		# Terrain defilade raymarch checking LOS from crouched & standing heights toward threat
		if threat_dist_2d > 1.5:
			var threat_ground_y: float = voxel_world.surface_y(threat_pos.x, threat_pos.z)
			var threat_eye_y: float = maxf(threat_pos.y, threat_ground_y) + 1.5
			var threat_eye := Vector3(threat_pos.x, threat_eye_y, threat_pos.z)
			var crouch_eye := Vector3(pos.x, effective_y + (0.45 if is_habitable_underground else CROUCH_EYE_HEIGHT_M), pos.z)
			var stand_eye := Vector3(pos.x, effective_y + (0.85 if is_habitable_underground else STAND_EYE_HEIGHT_M), pos.z)

			var crouch_blocked: bool = _voxel_los_blocked(voxel_world, crouch_eye, threat_eye)
			var stand_blocked: bool = _voxel_los_blocked(voxel_world, stand_eye, threat_eye)
			if crouch_blocked:
				score += 2.2
				has_hard_cover = true
				if stand_blocked:
					score += 0.8 # Full terrain defilade / reverse slope / bunker wall
				else:
					score += 0.4 # Firestep / hull-down ridge: crouched hard cover with standing fire lane

	# 2. Built BaseBuilder fortifications & cover walls
	if base_builder != null and not base_builder.structures.is_empty():
		var best_occupy_bonus: float = 0.0
		var best_wall_bonus: float = 0.0
		var pos_2d := Vector2(pos.x, pos.z)
		var threat_2d := Vector2(threat_pos.x, threat_pos.z)

		for sid_raw in base_builder.structures.keys():
			var s: Dictionary = base_builder.structures[sid_raw]
			var st: String = String(s.get("state", ""))
			if st != "built" and st != "upgrading":
				continue
			var def_id: String = String(s.get("def_id", ""))
			if NON_BALLISTIC_COVER_DEFS.has(def_id):
				continue
			var def: Dictionary = BaseCatalog.get_def(def_id)
			if def.is_empty():
				continue
			var s_faction: String = String(s.get("faction", ""))
			var is_friendly: bool = friendly_faction.is_empty() or s_faction == friendly_faction
			var tier: int = maxi(1, int(s.get("tier", 1)))
			var height_m: float = float(def.get("height_m", 0.0))
			if height_m < 0.9:
				continue

			var obb: Dictionary = _build_struct_obb_2d(def, s)
			var dist_to_obb: float = _point_to_obb_distance_2d(pos_2d, obb)

			# Occupying an enterable friendly bunker, garrison, pillbox, trench, or fortified building
			var is_enterable: bool = (
				def_id == "trench"
				or def_id == "trench_connector"
				or def_id == "artillery_pit"
				or bool(def.get("is_bunker_module", false))
				or GARRISONABLE_DEF_IDS.has(def_id)
			)
			if is_friendly and is_enterable and dist_to_obb <= 0.75:
				var occ_bonus: float = 0.0
				if def_id == "trench" or def_id == "trench_connector" or def_id == "artillery_pit":
					occ_bonus = 2.8 + 0.4 * float(tier - 1)
				else:
					occ_bonus = 4.0 + 0.5 * float(tier - 1)
				if occ_bonus > best_occupy_bonus:
					best_occupy_bonus = occ_bonus

			# Hard structure / sandbag wall / concrete wall interposing between soldier and threat
			if threat_dist_2d > 1.0 and _segment_intersects_obb_2d(pos_2d, threat_2d, obb):
				var wall_base: float = 3.5 if (bool(def.get("is_bunker_module", false)) or def_id == "concrete_gate" or height_m >= 2.2) else 2.6
				var wall_bonus: float = wall_base if dist_to_obb <= 3.5 else (wall_base * 0.55)
				if not is_friendly:
					wall_bonus *= 0.65
				if wall_bonus > best_wall_bonus:
					best_wall_bonus = wall_bonus

		if best_occupy_bonus > 0.0 or best_wall_bonus > 0.0:
			score += maxf(best_occupy_bonus, best_wall_bonus) + minf(best_occupy_bonus, best_wall_bonus) * 0.25
			has_hard_cover = true

	# 3. Exposed flat ground penalty & standoff sanity
	if not has_hard_cover:
		score -= 2.0
		if threat_dist_2d > 0.1 and threat_dist_2d < 20.0:
			score -= (20.0 - threat_dist_2d) * 0.05

	return score


# ==============================================================================
# Squad Tactical Evaluation (Arma Reforger Fireteam AI + D19 F3 Inspector)
# ==============================================================================

## Evaluates a custom squad of ANY size using ONLY `perceived_threats` (D12) and returns
## per-soldier directives plus a full F3 tactical inspector summary (D19).
func evaluate_squad(
	squad_state: Dictionary,
	perceived_threats: Array[Dictionary],
	friendly_structures: Array[Dictionary],
	voxel_world: VoxelWorldData,
	base_builder: BaseBuilder,
	dt_sim: float
) -> Dictionary:
	var squad_id: String = String(squad_state.get("id", squad_state.get("squad_id", "squad")))
	var faction: String = String(squad_state.get("faction", "west"))
	var order: String = String(squad_state.get("order", "")).strip_edges().to_upper()
	var has_hex_filter: bool = squad_state.has("hex_coord")
	var hex_coord: Vector2i = _read_vec2i(squad_state.get("hex_coord", Vector2i.ZERO))

	# Advance D4-scaled bounding overwatch timer
	var prev_timer: float = maxf(0.0, float(squad_state.get("bounding_timer", _bounding_timers.get(squad_id, 0.0))))
	var new_timer: float = prev_timer + maxf(0.0, dt_sim)
	_bounding_timers[squad_id] = new_timer
	var bounding_phase: int = posmod(int(squad_state.get("bounding_phase", floori(new_timer / BOUND_PHASE_SEC) % 2)), 2)

	# Parse squad members (any count 0..16+)
	var raw_members: Variant = squad_state.get("members", [])
	var members_by_id: Dictionary = {}
	var active_ids: Array[String] = []
	var member_roles: Dictionary = {}
	var casualties: Array[Dictionary] = []
	var medics: Array[String] = []
	var engineers: Array[String] = []
	var logis: Array[String] = []
	var at_members: Array[String] = []

	var centroid_sum := Vector3.ZERO
	var centroid_count: int = 0
	var supp_sum: float = 0.0
	var supply_sum: float = 0.0
	var active_count: int = 0

	if raw_members is Array:
		for raw_m in (raw_members as Array):
			if not (raw_m is Dictionary):
				continue
			var m: Dictionary = raw_m
			var sid: String = String(m.get("id", "")).strip_edges()
			if sid.is_empty():
				continue
			var status: String = String(m.get("status", "ok")).strip_edges().to_lower()
			if status == "dead" or status == "kia":
				continue
			var pos: Vector3 = _read_vec3(m.get("pos", Vector3.ZERO))
			var role: String = String(m.get("role", "rifleman")).strip_edges().to_lower()
			var hp: float = float(m.get("hp", m.get("health", 100.0)))
			var bleeding: float = _read_bleeding(m.get("bleeding", 0.0))
			var is_downed: bool = bool(m.get("downed", m.get("is_downed", false))) or status == "down" or status == "downed" or hp <= 0.0
			var supp: float = clampf(float(m.get("suppression", 0.0)), 0.0, 1.0)
			var ammo_ratio: float = clampf(float(m.get("ammo_ratio", 1.0)), 0.0, 1.0)

			members_by_id[sid] = m
			member_roles[sid] = role
			centroid_sum += pos
			centroid_count += 1

			if is_downed or bleeding > 0.0 or hp < 35.0:
				casualties.append({
					"id": sid,
					"pos": pos,
					"downed": is_downed,
					"bleeding": bleeding,
					"hp": hp,
				})

			if not is_downed:
				active_ids.append(sid)
				active_count += 1
				supp_sum += supp
				supply_sum += ammo_ratio
				if MEDIC_ROLES.has(role):
					medics.append(sid)
				if ENGINEER_ROLES.has(role):
					engineers.append(sid)
				if LOGI_ROLES.has(role):
					logis.append(sid)
				if _member_has_at(m, role):
					at_members.append(sid)

	var squad_center: Vector3 = centroid_sum / float(centroid_count) if centroid_count > 0 else _read_vec3(squad_state.get("pos", Vector3.ZERO))
	var objective_pos: Vector3 = _read_vec3(squad_state.get("objective_pos", squad_state.get("order_target", squad_center)), squad_center)
	var rally_pos: Vector3 = _read_vec3(squad_state.get("rally_pos", squad_state.get("resupply_pos", squad_center)), squad_center)
	var suppression_avg: float = supp_sum / float(active_count) if active_count > 0 else 0.0
	var avg_supply: float = float(squad_state.get("supply_ratio", supply_sum / float(active_count) if active_count > 0 else 1.0))
	var supply_status: String = "CRITICAL" if avg_supply < CRITICAL_SUPPLY_RATIO else ("LOW" if avg_supply < LOW_SUPPLY_RATIO else "GREEN")

	# Strict D12: filter threats to spotted entries only
	var spotted_threats: Array[Dictionary] = _filter_spotted_threats(perceived_threats)
	var primary_threat: Dictionary = _select_primary_squad_threat(squad_center, spotted_threats)
	var has_threats: bool = not spotted_threats.is_empty()
	var threat_pos: Vector3 = _read_vec3(primary_threat.get("pos", objective_pos), objective_pos) if has_threats else objective_pos
	var armored_threat: Dictionary = _select_armored_threat(squad_center, spotted_threats)
	var has_armored_threat: bool = not armored_threat.is_empty()

	# Collect friendly structures from both explicit list and BaseBuilder
	var all_friendly_structs: Array[Dictionary] = _collect_friendly_structures(faction, has_hex_filter, hex_coord, friendly_structures, base_builder)
	var best_work_struct: Dictionary = _find_nearest_engineer_work(squad_center, all_friendly_structs)
	var best_garrison: Dictionary = _find_best_garrison_structure(squad_center, objective_pos, threat_pos, has_threats, all_friendly_structs)
	var nearest_armory: Dictionary = _find_nearest_armory_or_depot(squad_center, all_friendly_structs)
	var urgent_deficit: Dictionary = _find_most_urgent_deficit(squad_state)

	# Fireteam split (works for 0..16+ active members)
	var split: Dictionary = split_fireteams(active_ids, member_roles)
	var base_of_fire_ids: Array[String] = split["base_of_fire"]
	var maneuver_ids: Array[String] = split["maneuver"]

	# Determine squad-level tactic (all 10 states reachable & grounded)
	var active_tactic: String = _choose_squad_tactic(
		order,
		supply_status,
		suppression_avg,
		has_threats,
		has_armored_threat,
		squad_center,
		threat_pos,
		casualties,
		medics,
		engineers,
		logis,
		at_members,
		active_ids.size(),
		best_work_struct,
		best_garrison,
		urgent_deficit,
		squad_state
	)

	# Generate individual directives
	var directives: Dictionary = {}
	var pop_smoke_squad: bool = has_threats and suppression_avg > SMOKE_SUPPRESSION_THRESHOLD

	# Downed members await medic stabilization
	for cas in casualties:
		if bool(cas["downed"]):
			var cid: String = String(cas["id"])
			var cpos: Vector3 = cas["pos"]
			directives[cid] = _make_directive(
				"await_medic",
				cpos,
				threat_pos,
				"prone",
				false,
				"",
				"",
				"Downed and awaiting combat medic triage"
			)

	# Precompute off-axis ~50 deg flanking axis for bounding overwatch
	var flank_info: Dictionary = _compute_flank_anchor(squad_center, threat_pos, voxel_world, base_builder, faction)
	var flank_anchor: Vector3 = flank_info["pos"]
	var flank_right: Vector3 = flank_info["right"]
	var base_of_fire_set: Dictionary = {}
	for bid in base_of_fire_ids:
		base_of_fire_set[bid] = true

	var bof_index: int = 0
	var man_index: int = 0

	for sid in active_ids:
		var m: Dictionary = members_by_id[sid]
		var mpos: Vector3 = _read_vec3(m.get("pos", squad_center), squad_center)
		var role: String = String(member_roles.get(sid, "rifleman"))
		var m_supp: float = clampf(float(m.get("suppression", 0.0)), 0.0, 1.0)
		var can_smoke: bool = _member_has_smoke(m)
		var ammo_def: String = _default_ammo_for_member(m, role)

		# Role-specific priority 1: Medics triage downed/bleeding squadmates
		if MEDIC_ROLES.has(role) and not casualties.is_empty() and active_tactic != FALLBACK_RESUPPLY:
			var target_cas: Dictionary = _pick_priority_casualty(mpos, casualties, sid)
			if not target_cas.is_empty():
				var cas_pos: Vector3 = target_cas["pos"]
				var dist_cas: float = Vector2(cas_pos.x - mpos.x, cas_pos.z - mpos.z).length()
				var medic_action: String = "revive_casualty" if dist_cas <= MEDIC_REVIVE_RANGE_M else "move_to_casualty"
				var medic_smoke: bool = can_smoke and (has_threats or suppression_avg > 0.25 or m_supp > 0.25)
				var medic_stance: String = "prone" if (has_threats or m_supp > 0.35) else "crouch"
				directives[sid] = _make_directive(
					medic_action,
					cas_pos,
					threat_pos if has_threats else cas_pos,
					medic_stance,
					medic_smoke,
					"trauma_kit" if bool(target_cas["downed"]) else "bandage",
					"",
					"Triage %s squadmate %s%s" % [
						"downed" if bool(target_cas["downed"]) else "bleeding",
						String(target_cas["id"]),
						" under smoke screen" if medic_smoke else "",
					]
				)
				continue

		# Role-specific priority 2: Engineers construct/repair nearest friendly blueprint or damaged structure
		if ENGINEER_ROLES.has(role) and not best_work_struct.is_empty() and (active_tactic == ENGINEER_BUILD or (not has_threats and active_tactic != FALLBACK_RESUPPLY)):
			var work_s: Dictionary = _find_nearest_engineer_work(mpos, all_friendly_structs)
			if work_s.is_empty():
				work_s = best_work_struct
			var wpos: Vector3 = _read_vec3(work_s.get("pos", mpos), mpos)
			var wid: String = String(work_s.get("id", ""))
			var wstate: String = String(work_s.get("state", "blueprint"))
			var wdef: String = String(work_s.get("def_id", "structure"))
			var eng_action: String = "build_structure" if (wstate == "blueprint" or wstate == "upgrading") else "repair_structure"
			directives[sid] = _make_directive(
				eng_action,
				wpos,
				wpos,
				"crouch",
				false,
				"hammer",
				wid,
				"%s friendly %s (%s)" % ["Construct" if eng_action == "build_structure" else "Repair", wdef, wid]
			)
			continue

		# Role-specific priority 3: Logistics units haul most urgent Stockpile.deficits() item
		if LOGI_ROLES.has(role) and not urgent_deficit.is_empty() and (active_tactic == LOGI_HAUL or not has_threats):
			var def_item: String = String(urgent_deficit.get("item_id", ""))
			var def_depot_id: String = String(urgent_deficit.get("depot_id", ""))
			var def_pos: Vector3 = _read_vec3(urgent_deficit.get("pos", objective_pos), objective_pos)
			var def_needed: int = int(urgent_deficit.get("needed", 1))
			directives[sid] = _make_directive(
				"haul_supply",
				def_pos,
				def_pos,
				"stand",
				false,
				def_item,
				def_depot_id,
				"Haul urgent deficit %s (need %d) to %s" % [def_item, def_needed, def_depot_id]
			)
			continue

		# Squad-tactic execution
		var in_bof: bool = base_of_fire_set.has(sid)
		match active_tactic:
			FALLBACK_RESUPPLY:
				var fb_pos: Vector3 = _read_vec3(nearest_armory.get("pos", rally_pos), rally_pos) if not nearest_armory.is_empty() else rally_pos
				var fb_id: String = String(nearest_armory.get("id", ""))
				directives[sid] = _make_directive(
					"fallback_resupply",
					fb_pos,
					threat_pos,
					"crouch",
					can_smoke and has_threats,
					ammo_def,
					fb_id,
					"Break contact and resupply (supply %s)" % supply_status
				)

			MEDIC_TRIAGE:
				var sec_cover: Vector3 = _find_best_cover_near(mpos, threat_pos, COVER_SEARCH_RADIUS_M, voxel_world, base_builder, faction)
				directives[sid] = _make_directive(
					"cover_medic",
					sec_cover,
					threat_pos,
					"prone" if m_supp > 0.5 else "crouch",
					can_smoke and has_threats and suppression_avg > 0.40,
					ammo_def,
					"",
					"Provide security while medic treats casualties"
				)

			ENGINEER_BUILD:
				var guard_cover: Vector3 = _find_best_cover_near(mpos, threat_pos, COVER_SEARCH_RADIUS_M, voxel_world, base_builder, faction)
				var work_id: String = String(best_work_struct.get("id", ""))
				directives[sid] = _make_directive(
					"guard_engineers",
					guard_cover,
					threat_pos,
					"crouch",
					false,
					ammo_def,
					work_id,
					"Pull security for engineering site %s" % work_id
				)

			LOGI_HAUL:
				var haul_item: String = String(urgent_deficit.get("item_id", "soldier_supplies"))
				var haul_depot: String = String(urgent_deficit.get("depot_id", ""))
				var haul_pos: Vector3 = _read_vec3(urgent_deficit.get("pos", objective_pos), objective_pos)
				directives[sid] = _make_directive(
					"haul_supply",
					haul_pos,
					haul_pos,
					"stand",
					false,
					haul_item,
					haul_depot,
					"Escort/haul urgent supply %s to %s" % [haul_item, haul_depot]
				)

			ARMOR_ENGAGE:
				var armor_pos: Vector3 = _read_vec3(armored_threat.get("pos", threat_pos), threat_pos)
				var armor_mm: float = float(armored_threat.get("armor_mm", 35.0))
				if at_members.has(sid):
					var at_flank: Vector3 = _find_best_cover_near(flank_anchor, armor_pos, 10.0, voxel_world, base_builder, faction)
					directives[sid] = _make_directive(
						"engage_armor",
						at_flank,
						armor_pos,
						"crouch",
						false,
						_at_ammo_for_member(m),
						"",
						"Engage %.0fmm armored target from flanking cover" % armor_mm
					)
				else:
					var hard_cov: Vector3 = _find_best_cover_near(mpos, armor_pos, COVER_SEARCH_RADIUS_M, voxel_world, base_builder, faction)
					directives[sid] = _make_directive(
						"suppress_escort",
						hard_cov,
						armor_pos,
						"prone" if m_supp > 0.45 else "crouch",
						can_smoke and (pop_smoke_squad or armor_pos.distance_to(mpos) < 80.0),
						ammo_def,
						"",
						"Take hard cover from armor and screen AT element"
					)

			GARRISON_BUILDING:
				var g_pos: Vector3 = _read_vec3(best_garrison.get("pos", squad_center), squad_center)
				var g_id: String = String(best_garrison.get("id", ""))
				var g_def: String = String(best_garrison.get("def_id", "fortification"))
				directives[sid] = _make_directive(
					"garrison",
					g_pos,
					threat_pos,
					"crouch",
					can_smoke and pop_smoke_squad,
					ammo_def,
					g_id,
					"Garrison friendly %s (%s)" % [g_def, g_id]
				)

			ASSAULT:
				if in_bof and not maneuver_ids.is_empty():
					var sup_cov: Vector3 = _find_best_cover_near(mpos, threat_pos, COVER_SEARCH_RADIUS_M, voxel_world, base_builder, faction)
					directives[sid] = _make_directive(
						"suppress",
						sup_cov,
						threat_pos,
						"prone" if (m_supp > 0.45 or pop_smoke_squad) else "crouch",
						can_smoke and (pop_smoke_squad or suppression_avg > 0.45),
						ammo_def,
						"",
						"Lay heavy base-of-fire for squad assault"
					)
					bof_index += 1
				else:
					var spread_off: float = _lateral_slot_offset(man_index, maxi(1, maneuver_ids.size()), 3.0)
					var push_pos: Vector3 = threat_pos.lerp(squad_center, 0.25) + flank_right * spread_off
					directives[sid] = _make_directive(
						"assault_push",
						push_pos,
						threat_pos,
						"crouch" if m_supp > 0.35 else "stand",
						can_smoke and suppression_avg > 0.45,
						ammo_def,
						"",
						"Close and clear objective under base-of-fire"
					)
					man_index += 1

			SUPPRESS_AND_FLANK:
				if maneuver_ids.is_empty():
					# N == 1 lone soldier adapts between suppressive cover and short flank bound
					var solo_pos: Vector3 = _find_best_cover_near(mpos, threat_pos, COVER_SEARCH_RADIUS_M, voxel_world, base_builder, faction) if bounding_phase == 0 else flank_anchor
					directives[sid] = _make_directive(
						"suppress" if bounding_phase == 0 else "flank_bound",
						solo_pos,
						threat_pos,
						"prone" if (m_supp > 0.45 or pop_smoke_squad) else "crouch",
						can_smoke and pop_smoke_squad,
						ammo_def,
						"",
						"Solo bounding engagement (phase %d)" % bounding_phase
					)
				elif bounding_phase == 0:
					if in_bof:
						var bof_slot: Vector3 = mpos + flank_right * _lateral_slot_offset(bof_index, base_of_fire_ids.size(), 2.5)
						var bof_cov: Vector3 = _find_best_cover_near(bof_slot, threat_pos, COVER_SEARCH_RADIUS_M, voxel_world, base_builder, faction)
						directives[sid] = _make_directive(
							"suppress",
							bof_cov,
							threat_pos,
							"prone" if (m_supp > 0.45 or pop_smoke_squad) else "crouch",
							can_smoke and pop_smoke_squad,
							ammo_def,
							"",
							"Base-of-fire fixing threat while maneuver team flanks"
						)
						bof_index += 1
					else:
						var man_slot: Vector3 = flank_anchor + flank_right * _lateral_slot_offset(man_index, maneuver_ids.size(), 3.0)
						var man_cov: Vector3 = _find_best_cover_near(man_slot, threat_pos, 6.0, voxel_world, base_builder, faction)
						directives[sid] = _make_directive(
							"flank_bound",
							man_cov,
							threat_pos,
							"crouch" if m_supp > 0.35 else "stand",
							can_smoke and pop_smoke_squad,
							ammo_def,
							"",
							"Maneuver team bounding %.0f deg off threat axis" % FLANK_OFFSET_DEG
						)
						man_index += 1
				else:
					# Phase 1: maneuver team sets overwatch/suppress while base-of-fire bounds up
					if in_bof:
						var shift_anchor: Vector3 = squad_center.lerp(flank_anchor, 0.55) + flank_right * _lateral_slot_offset(bof_index, base_of_fire_ids.size(), 3.0)
						var shift_cov: Vector3 = _find_best_cover_near(shift_anchor, threat_pos, 8.0, voxel_world, base_builder, faction)
						directives[sid] = _make_directive(
							"bound_up",
							shift_cov,
							threat_pos,
							"crouch",
							can_smoke and pop_smoke_squad,
							ammo_def,
							"",
							"Base-of-fire bounding forward under maneuver overwatch"
						)
						bof_index += 1
					else:
						var ow_cov: Vector3 = _find_best_cover_near(mpos, threat_pos, COVER_SEARCH_RADIUS_M, voxel_world, base_builder, faction)
						directives[sid] = _make_directive(
							"suppress",
							ow_cov,
							threat_pos,
							"prone" if (m_supp > 0.45 or pop_smoke_squad) else "crouch",
							can_smoke and pop_smoke_squad,
							ammo_def,
							"",
							"Maneuver team suppressing from flank while base-of-fire bounds"
						)
						man_index += 1

			BOUNDING_ADVANCE:
				var adv_dir: Vector3 = objective_pos - squad_center
				adv_dir.y = 0.0
				var adv_dist: float = adv_dir.length()
				var adv_fwd: Vector3 = adv_dir / adv_dist if adv_dist > 0.1 else Vector3.FORWARD
				var adv_right := Vector3(-adv_fwd.z, 0.0, adv_fwd.x)
				var step_m: float = minf(adv_dist, 30.0)
				var moving_team: bool = (not in_bof) if bounding_phase == 0 else in_bof
				if maneuver_ids.is_empty():
					moving_team = true

				if moving_team:
					var slot_idx: int = man_index if not in_bof else bof_index
					var slot_tot: int = maneuver_ids.size() if not in_bof else base_of_fire_ids.size()
					var raw_bound: Vector3 = mpos + adv_fwd * step_m + adv_right * _lateral_slot_offset(slot_idx, maxi(1, slot_tot), 3.5)
					var bound_cov: Vector3 = _find_best_cover_near(raw_bound, objective_pos, 8.0, voxel_world, base_builder, faction)
					directives[sid] = _make_directive(
						"bound_advance",
						bound_cov,
						threat_pos if has_threats else objective_pos,
						"crouch" if has_threats else "stand",
						can_smoke and pop_smoke_squad,
						ammo_def,
						"",
						"Bounding forward toward objective (phase %d)" % bounding_phase
					)
				else:
					var hold_cov: Vector3 = _find_best_cover_near(mpos, objective_pos, COVER_SEARCH_RADIUS_M, voxel_world, base_builder, faction)
					directives[sid] = _make_directive(
						"overwatch",
						hold_cov,
						threat_pos if has_threats else objective_pos,
						"crouch",
						can_smoke and pop_smoke_squad,
						ammo_def,
						"",
						"Covering bounding element from overwatch (phase %d)" % bounding_phase
					)
				if in_bof:
					bof_index += 1
				else:
					man_index += 1

			_: # HOLD_COVER
				var hold_pt: Vector3 = _find_best_cover_near(mpos, threat_pos, COVER_SEARCH_RADIUS_M, voxel_world, base_builder, faction)
				directives[sid] = _make_directive(
					"hold_cover",
					hold_pt,
					threat_pos,
					"prone" if (m_supp > 0.50 or pop_smoke_squad) else "crouch",
					can_smoke and pop_smoke_squad,
					ammo_def,
					"",
					"Hold covered firing position"
				)

	return {
		"directives": directives,
		"inspector": {
			"active_tactic": active_tactic,
			"bounding_phase": bounding_phase,
			"base_of_fire_ids": base_of_fire_ids,
			"maneuver_ids": maneuver_ids,
			"threat_count": spotted_threats.size(),
			"suppression_avg": suppression_avg,
			"supply_status": supply_status,
		},
	}


# ==============================================================================
# Armored / Crewed Vehicle Tactics
# ==============================================================================

## Computes hull orientation (facing thick frontal armor at strongest AT/armor threat),
## AP ("shell_tank_75") vs HE/coax ammo choice, and damage/track withdrawal behavior.
func choose_vehicle_tactics(vehicle: Dictionary, threats: Array[Dictionary]) -> Dictionary:
	var v_pos: Vector3 = _read_vec3(vehicle.get("pos", Vector3.ZERO))
	var cur_yaw: float = float(vehicle.get("yaw_rad", 0.0))
	var hp: float = float(vehicle.get("hp", 1000.0))
	var max_hp: float = maxf(1.0, float(vehicle.get("max_hp", hp)))
	var hp_ratio: float = clampf(hp / max_hp, 0.0, 1.0)
	var tracks_hp: float = _read_tracks_hp(vehicle)

	var spotted: Array[Dictionary] = _filter_spotted_threats(threats)
	var best_threat: Dictionary = {}
	var best_score: float = -INF

	for th in spotted:
		var t_pos: Vector3 = _read_vec3(th.get("pos", th.get("reported_pos", Vector3.ZERO)))
		var t_armor: float = float(th.get("armor_mm", 0.0))
		var t_type: String = String(th.get("type", th.get("kind", "infantry"))).strip_edges().to_lower()
		var t_has_at: bool = bool(th.get("has_at", false)) or t_type.contains("at") or ARMORED_THREAT_TYPES.has(t_type)
		var t_strength: float = maxf(0.1, float(th.get("threat_level", th.get("strength", 1.0))))
		var dist_m: float = maxf(1.0, Vector2(t_pos.x - v_pos.x, t_pos.z - v_pos.z).length())

		var score: float = t_strength * 10.0 + (30.0 / maxf(1.0, dist_m / 60.0))
		if t_armor >= ARMOR_AP_THRESHOLD_MM:
			score += 60.0 + t_armor * 0.6
		if t_has_at:
			score += 50.0
		if STRUCTURE_THREAT_TYPES.has(t_type):
			score += 12.0

		if score > best_score:
			best_score = score
			best_threat = th

	var should_withdraw: bool = hp_ratio < VEHICLE_WITHDRAW_HP_RATIO or tracks_hp < VEHICLE_WITHDRAW_TRACKS_HP
	var desired_yaw: float = cur_yaw
	var aim_target: Vector3 = v_pos + (Basis(Vector3.UP, cur_yaw) * Vector3.FORWARD) * 50.0
	var target_id: String = ""
	var ammo_choice: String = ""
	var ammo_mode: String = "NONE"
	var weapon_choice: String = ""
	var target_pos: Vector3 = v_pos
	var action: String = "hold_overwatch"
	var use_smoke: bool = false
	var reverse: bool = false
	var reason: String = "No spotted threats; holding overwatch"

	if not best_threat.is_empty():
		aim_target = _read_vec3(best_threat.get("pos", best_threat.get("reported_pos", v_pos)), v_pos)
		target_id = String(best_threat.get("id", ""))
		var delta := Vector3(aim_target.x - v_pos.x, 0.0, aim_target.z - v_pos.z)
		if delta.length_squared() > 1e-6:
			# Godot right-handed forward is -Z: Basis(UP, yaw) * FORWARD == (-sin(yaw), 0, -cos(yaw))
			desired_yaw = atan2(-delta.x, -delta.z)

		var t_armor: float = float(best_threat.get("armor_mm", 0.0))
		var t_type: String = String(best_threat.get("type", best_threat.get("kind", "infantry"))).strip_edges().to_lower()
		var has_main_gun: bool = _vehicle_has_cannon(vehicle)

		if t_armor >= ARMOR_AP_THRESHOLD_MM and has_main_gun:
			ammo_choice = "shell_tank_75"
			ammo_mode = "AP"
			weapon_choice = "main_cannon_75"
		elif STRUCTURE_THREAT_TYPES.has(t_type) and has_main_gun:
			ammo_choice = "he"
			ammo_mode = "HE"
			weapon_choice = "main_cannon_75"
		else:
			ammo_choice = "ammo_mg"
			ammo_mode = "COAX"
			weapon_choice = "coax_mg"

		action = "engage"
		target_pos = v_pos
		reason = "Present frontal armor toward %s and engage with %s (%s)" % [
			target_id if not target_id.is_empty() else t_type,
			ammo_mode,
			ammo_choice,
		]

	if should_withdraw:
		action = "withdraw_repair"
		reverse = true
		use_smoke = true
		if vehicle.has("repair_pos"):
			target_pos = _read_vec3(vehicle["repair_pos"], v_pos)
		else:
			var front_dir: Vector3 = Basis(Vector3.UP, desired_yaw) * Vector3.FORWARD
			target_pos = v_pos - front_dir * 60.0
		var cause: String = "hull HP %.0f%% (<35%%)" % (hp_ratio * 100.0) if hp_ratio < VEHICLE_WITHDRAW_HP_RATIO else "tracks HP %.0f (<40)" % tracks_hp
		reason = "Reverse-withdraw under smoke for repair due to %s while keeping frontal armor angled" % cause

	return {
		"action": action,
		"should_withdraw": should_withdraw,
		"reverse": reverse,
		"desired_yaw_rad": desired_yaw,
		"turret_yaw_rad": desired_yaw,
		"target_id": target_id,
		"aim_target": aim_target,
		"target_pos": target_pos,
		"ammo_choice": ammo_choice,
		"ammo_mode": ammo_mode,
		"weapon_choice": weapon_choice,
		"use_smoke": use_smoke,
		"hp_ratio": hp_ratio,
		"tracks_hp": tracks_hp,
		"reason": reason,
	}


# ==============================================================================
# Internal Helpers
# ==============================================================================

func _choose_squad_tactic(
	order: String,
	supply_status: String,
	suppression_avg: float,
	has_threats: bool,
	has_armored_threat: bool,
	squad_center: Vector3,
	threat_pos: Vector3,
	casualties: Array[Dictionary],
	medics: Array[String],
	engineers: Array[String],
	logis: Array[String],
	at_members: Array[String],
	active_count: int,
	best_work_struct: Dictionary,
	best_garrison: Dictionary,
	urgent_deficit: Dictionary,
	squad_state: Dictionary
) -> String:
	if supply_status == "CRITICAL" or order == "FALLBACK" or order == "RESUPPLY" or order == FALLBACK_RESUPPLY:
		return FALLBACK_RESUPPLY

	if not logis.is_empty() and (order == "LOGI" or order == "HAUL" or order == LOGI_HAUL or (not urgent_deficit.is_empty() and (not has_threats or logis.size() == active_count))):
		return LOGI_HAUL

	var downed_count: int = 0
	for c in casualties:
		if bool(c["downed"]):
			downed_count += 1
	var casualty_crisis: bool = not casualties.is_empty() and not medics.is_empty() and (
		order == MEDIC_TRIAGE
		or not has_threats
		or medics.size() == active_count
		or (active_count > 0 and float(downed_count) / float(active_count + downed_count) >= 0.35)
	)
	if casualty_crisis:
		return MEDIC_TRIAGE

	if not engineers.is_empty() and not best_work_struct.is_empty() and (
		order == "BUILD" or order == "REPAIR" or order == "EXCAVATE" or order == ENGINEER_BUILD or not has_threats
	):
		return ENGINEER_BUILD

	var has_squad_vehicle: bool = squad_state.get("vehicle", null) is Dictionary and not (squad_state["vehicle"] as Dictionary).is_empty()
	if has_armored_threat and (order == ARMOR_ENGAGE or not at_members.is_empty() or has_squad_vehicle):
		return ARMOR_ENGAGE

	var garrison_dist: float = INF
	if not best_garrison.is_empty():
		var gp: Vector3 = _read_vec3(best_garrison.get("pos", squad_center), squad_center)
		garrison_dist = Vector2(gp.x - squad_center.x, gp.z - squad_center.z).length()

	if order == "GARRISON" or order == GARRISON_BUILDING:
		if not best_garrison.is_empty():
			return GARRISON_BUILDING

	if order == ASSAULT and has_threats and suppression_avg <= SMOKE_SUPPRESSION_THRESHOLD:
		return ASSAULT

	if has_threats:
		if order == "HOLD" or order == HOLD_COVER or suppression_avg >= 0.78:
			return HOLD_COVER
		var dist_threat: float = Vector2(threat_pos.x - squad_center.x, threat_pos.z - squad_center.z).length()
		if (order == "ADVANCE" or order == BOUNDING_ADVANCE) and dist_threat > 120.0:
			return BOUNDING_ADVANCE
		return SUPPRESS_AND_FLANK

	if order == "ADVANCE" or order == "ASSAULT" or order == "FLANK" or order == BOUNDING_ADVANCE:
		return BOUNDING_ADVANCE

	if not best_garrison.is_empty() and garrison_dist <= 35.0:
		return GARRISON_BUILDING

	return HOLD_COVER


func _compute_flank_anchor(
	squad_center: Vector3,
	threat_pos: Vector3,
	voxel_world: VoxelWorldData,
	base_builder: BaseBuilder,
	faction: String
) -> Dictionary:
	var to_threat := Vector3(threat_pos.x - squad_center.x, 0.0, threat_pos.z - squad_center.z)
	var dist: float = to_threat.length()
	var fwd: Vector3 = to_threat / dist if dist > 0.1 else Vector3.FORWARD
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var bound_dist: float = clampf(dist * 0.35, FLANK_MIN_BOUND_M, FLANK_MAX_BOUND_M) if dist > 1.0 else FLANK_MIN_BOUND_M
	var angle_rad: float = deg_to_rad(FLANK_OFFSET_DEG)

	var left_dir: Vector3 = fwd.rotated(Vector3.UP, angle_rad)
	var right_dir: Vector3 = fwd.rotated(Vector3.UP, -angle_rad)
	var left_cand: Vector3 = _snap_ground_y(squad_center + left_dir * bound_dist, voxel_world)
	var right_cand: Vector3 = _snap_ground_y(squad_center + right_dir * bound_dist, voxel_world)

	var left_score: float = score_cover_point(left_cand, threat_pos, voxel_world, base_builder, faction)
	var right_score: float = score_cover_point(right_cand, threat_pos, voxel_world, base_builder, faction)

	var chosen: Vector3 = right_cand if right_score > left_score + 0.05 else left_cand
	return {
		"pos": chosen,
		"fwd": fwd,
		"right": right,
	}


func _find_best_cover_near(
	origin: Vector3,
	threat_pos: Vector3,
	search_radius_m: float,
	voxel_world: VoxelWorldData,
	base_builder: BaseBuilder,
	faction: String
) -> Vector3:
	if voxel_world == null and (base_builder == null or base_builder.structures.is_empty()):
		return origin

	var best_pos: Vector3 = _snap_ground_y(origin, voxel_world)
	var best_score: float = score_cover_point(best_pos, threat_pos, voxel_world, base_builder, faction)

	var rings: Array[float] = [search_radius_m * 0.45, search_radius_m * 0.90]
	for r in rings:
		if r < 1.0:
			continue
		for k in range(8):
			var ang: float = float(k) * (TAU / 8.0)
			var cand := Vector3(origin.x + cos(ang) * r, origin.y, origin.z + sin(ang) * r)
			cand = _snap_ground_y(cand, voxel_world)
			var sc: float = score_cover_point(cand, threat_pos, voxel_world, base_builder, faction)
			if sc > best_score + 0.05:
				best_score = sc
				best_pos = cand

	return best_pos


func _snap_ground_y(pos: Vector3, voxel_world: VoxelWorldData) -> Vector3:
	if voxel_world == null:
		return pos
	if voxel_world.is_underground(pos) and voxel_world.density_at(pos) > -0.2:
		return pos
	return Vector3(pos.x, voxel_world.surface_y(pos.x, pos.z), pos.z)


func _voxel_los_blocked(voxel_world: VoxelWorldData, from_pt: Vector3, to_pt: Vector3) -> bool:
	var seg: Vector3 = to_pt - from_pt
	var total_len: float = seg.length()
	if total_len < 0.5:
		return false
	var dir: Vector3 = seg / total_len

	# Near-field checks catch immediate trench walls, berms, crater rims, and bunker casings.
	for near_d in [0.9, 1.6, 2.5, 4.0]:
		if near_d < total_len - 0.5:
			if voxel_world.density_at(from_pt + dir * near_d) < -0.05:
				return true

	# Mid-field samples catch hills and reverse-slope terrain defilade.
	var steps: int = 10
	for i in range(1, steps):
		var t: float = float(i) / float(steps)
		if voxel_world.density_at(from_pt.lerp(to_pt, t)) < -0.05:
			return true
	return false


func _filter_spotted_threats(threats: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for th in threats:
		if not bool(th.get("spotted", true)):
			continue
		out.append(th)
	return out


func _select_primary_squad_threat(origin: Vector3, threats: Array[Dictionary]) -> Dictionary:
	var best: Dictionary = {}
	var best_score: float = -INF
	for th in threats:
		var tpos: Vector3 = _read_vec3(th.get("pos", th.get("reported_pos", origin)), origin)
		var dist_m: float = maxf(1.0, Vector2(tpos.x - origin.x, tpos.z - origin.z).length())
		var weight: float = maxf(0.1, float(th.get("threat_level", th.get("strength", 1.0))))
		var armor_bonus: float = 1.6 if float(th.get("armor_mm", 0.0)) >= ARMOR_AP_THRESHOLD_MM else 1.0
		var score: float = (weight * armor_bonus * 100.0) / dist_m
		if score > best_score:
			best_score = score
			best = th
	return best


func _select_armored_threat(origin: Vector3, threats: Array[Dictionary]) -> Dictionary:
	var best: Dictionary = {}
	var best_dist: float = INF
	for th in threats:
		var armor_mm: float = float(th.get("armor_mm", 0.0))
		var t_type: String = String(th.get("type", th.get("kind", ""))).strip_edges().to_lower()
		if armor_mm < ARMOR_AP_THRESHOLD_MM and not ARMORED_THREAT_TYPES.has(t_type):
			continue
		var tpos: Vector3 = _read_vec3(th.get("pos", th.get("reported_pos", origin)), origin)
		var d: float = Vector2(tpos.x - origin.x, tpos.z - origin.z).length()
		if d < best_dist:
			best_dist = d
			best = th
	return best


func _collect_friendly_structures(
	faction: String,
	has_hex_filter: bool,
	hex_coord: Vector2i,
	friendly_structures: Array[Dictionary],
	base_builder: BaseBuilder
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}

	for fs in friendly_structures:
		var sid: String = String(fs.get("id", ""))
		var sf: String = String(fs.get("faction", faction))
		if not faction.is_empty() and not sf.is_empty() and sf != faction:
			continue
		if not sid.is_empty():
			seen[sid] = true
		out.append(fs)

	if base_builder != null:
		var ids: Array[String] = []
		for k in base_builder.structures.keys():
			ids.append(String(k))
		ids.sort()
		for sid in ids:
			if seen.has(sid):
				continue
			var s: Dictionary = base_builder.structures[sid]
			if not faction.is_empty() and String(s.get("faction", "")) != faction:
				continue
			if has_hex_filter and _read_vec2i(s.get("hex_coord", Vector2i.ZERO)) != hex_coord:
				continue
			out.append(s)

	return out


func _find_nearest_engineer_work(origin: Vector3, structs: Array[Dictionary]) -> Dictionary:
	var best: Dictionary = {}
	var best_score: float = INF
	for s in structs:
		var st: String = String(s.get("state", ""))
		if st == "ruined":
			continue
		var is_bp: bool = st == "blueprint" or st == "upgrading"
		var hp: float = float(s.get("hp", 100.0))
		var max_hp: float = maxf(1.0, float(s.get("max_hp", hp)))
		var is_damaged: bool = st == "built" and hp < max_hp * 0.95
		if not is_bp and not is_damaged:
			continue
		var sp: Vector3 = _read_vec3(s.get("pos", origin), origin)
		var dist_m: float = Vector2(sp.x - origin.x, sp.z - origin.z).length()
		# Slightly favor blueprints and critically damaged cores while staying distance-driven
		var score: float = dist_m * (0.95 if is_bp else 1.0)
		if score < best_score:
			best_score = score
			best = s
	return best


func _find_best_garrison_structure(
	origin: Vector3,
	objective_pos: Vector3,
	threat_pos: Vector3,
	has_threats: bool,
	structs: Array[Dictionary]
) -> Dictionary:
	var best: Dictionary = {}
	var best_score: float = -INF
	var anchor: Vector3 = origin.lerp(objective_pos, 0.35)
	for s in structs:
		var st: String = String(s.get("state", ""))
		if st != "built" and st != "upgrading":
			continue
		var def_id: String = String(s.get("def_id", ""))
		if not GARRISONABLE_DEF_IDS.has(def_id):
			continue
		var sp: Vector3 = _read_vec3(s.get("pos", origin), origin)
		var d_origin: float = Vector2(sp.x - origin.x, sp.z - origin.z).length()
		if d_origin > GARRISON_SEARCH_RADIUS_M:
			continue
		var d_anchor: float = Vector2(sp.x - anchor.x, sp.z - anchor.z).length()
		var score: float = 50.0 - d_anchor * 0.75 + float(int(s.get("tier", 1))) * 5.0
		if has_threats:
			var d_threat: float = Vector2(sp.x - threat_pos.x, sp.z - threat_pos.z).length()
			if d_threat > 15.0 and d_threat < 180.0:
				score += 10.0
		if score > best_score:
			best_score = score
			best = s
	return best


func _find_nearest_armory_or_depot(origin: Vector3, structs: Array[Dictionary]) -> Dictionary:
	var best: Dictionary = {}
	var best_dist: float = INF
	for s in structs:
		var st: String = String(s.get("state", ""))
		if st != "built" and st != "upgrading":
			continue
		var def_id: String = String(s.get("def_id", ""))
		var def: Dictionary = BaseCatalog.get_def(def_id)
		if def.is_empty():
			continue
		if not (bool(def.get("provides_armory", false)) or bool(def.get("provides_stockpile", false))):
			continue
		var sp: Vector3 = _read_vec3(s.get("pos", origin), origin)
		var d: float = Vector2(sp.x - origin.x, sp.z - origin.z).length()
		if d < best_dist:
			best_dist = d
			best = s
	return best


func _find_most_urgent_deficit(squad_state: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var best_urgency: float = -1.0
	var best_needed: int = -1
	var best_id: String = ""

	# Check explicit Stockpile instance on squad_state
	var single_sp: Variant = squad_state.get("stockpile", null)
	if single_sp is Stockpile:
		var sp: Stockpile = single_sp
		var defs: Dictionary = sp.deficits()
		for k in defs.keys():
			var item_id: String = String(k)
			var info: Dictionary = defs[k]
			var urg: float = float(info.get("urgency", 0.0))
			var need: int = int(info.get("needed", 0))
			if _is_more_urgent(urg, need, item_id, best_urgency, best_needed, best_id):
				best_urgency = urg
				best_needed = need
				best_id = item_id
				best = {
					"item_id": item_id,
					"kind": String(info.get("kind", "crate")),
					"needed": need,
					"urgency": urg,
					"depot_id": sp.owner_id,
					"pos": _read_vec3(squad_state.get("objective_pos", Vector3.ZERO)),
				}

	# Check list of depot records: {"id", "pos", "stockpile": Stockpile} or {"id", "pos", "deficits": Dict}
	var raw_depots: Variant = squad_state.get("depots", [])
	if raw_depots is Array:
		for raw_d in (raw_depots as Array):
			if not (raw_d is Dictionary):
				continue
			var dep: Dictionary = raw_d
			var dep_id: String = String(dep.get("id", ""))
			var dep_pos: Vector3 = _read_vec3(dep.get("pos", Vector3.ZERO))
			var defs: Dictionary = {}
			var dep_sp: Variant = dep.get("stockpile", null)
			if dep_sp is Stockpile:
				defs = (dep_sp as Stockpile).deficits()
				if dep_id.is_empty():
					dep_id = (dep_sp as Stockpile).owner_id
			elif dep.get("deficits", null) is Dictionary:
				defs = dep["deficits"] as Dictionary
			for k in defs.keys():
				var item_id: String = String(k)
				var info: Dictionary = defs[k]
				var urg: float = float(info.get("urgency", 0.0))
				var need: int = int(info.get("needed", 0))
				if _is_more_urgent(urg, need, item_id, best_urgency, best_needed, best_id):
					best_urgency = urg
					best_needed = need
					best_id = item_id
					best = {
						"item_id": item_id,
						"kind": String(info.get("kind", "crate")),
						"needed": need,
						"urgency": urg,
						"depot_id": dep_id,
						"pos": dep_pos,
					}

	return best


func _pick_priority_casualty(medic_pos: Vector3, casualties: Array[Dictionary], medic_id: String) -> Dictionary:
	var best: Dictionary = {}
	var best_score: float = -INF
	for cas in casualties:
		var cid: String = String(cas["id"])
		if cid == medic_id and casualties.size() > 1:
			continue
		var cpos: Vector3 = cas["pos"]
		var d: float = Vector2(cpos.x - medic_pos.x, cpos.z - medic_pos.z).length()
		var score: float = (100.0 if bool(cas["downed"]) else 40.0) + float(cas["bleeding"]) * 35.0 + (100.0 - float(cas["hp"])) * 0.4 - d * 0.8
		if score > best_score:
			best_score = score
			best = cas
	return best


static func _base_of_fire_priority(role_str: String) -> int:
	if FIRE_SUPPORT_ROLES.has(role_str) or role_str.contains("mg") or role_str.contains("fire_support"):
		return 4
	if OVERWATCH_SUPPORT_ROLES.has(role_str):
		return 3
	if COMMAND_UTILITY_ROLES.has(role_str):
		return 2
	return 1


static func _compare_fireteam_candidate(a: Dictionary, b: Dictionary) -> bool:
	var pa: int = int(a["prio"])
	var pb: int = int(b["prio"])
	if pa != pb:
		return pa > pb
	return int(a["idx"]) < int(b["idx"])


static func _is_more_urgent(u: float, n: int, id: String, bu: float, bn: int, bid: String) -> bool:
	if u > bu + 1e-6:
		return true
	if absf(u - bu) <= 1e-6:
		if n != bn:
			return n > bn
		return bid.is_empty() or id < bid
	return false


static func _member_has_smoke(m: Dictionary) -> bool:
	if m.has("smoke_count"):
		return int(m["smoke_count"]) > 0
	if m.has("has_smoke"):
		return bool(m["has_smoke"])
	return true


static func _member_has_at(m: Dictionary, role: String) -> bool:
	if AT_ROLES.has(role):
		return true
	if bool(m.get("has_at", false)):
		return true
	var pw: String = String(m.get("primary_weapon", "")).strip_edges().to_lower()
	var sw: String = String(m.get("secondary_weapon", "")).strip_edges().to_lower()
	return AT_WEAPONS.has(pw) or AT_WEAPONS.has(sw)


static func _default_ammo_for_member(m: Dictionary, role: String) -> String:
	if m.has("ammo_id") and not String(m["ammo_id"]).is_empty():
		return String(m["ammo_id"])
	if FIRE_SUPPORT_ROLES.has(role):
		return "ammo_mg"
	if AT_ROLES.has(role):
		return "rocket_at"
	if role == "sniper" or role == "scout_sniper":
		return "ammo_sniper"
	return "ammo_rifle"


static func _at_ammo_for_member(m: Dictionary) -> String:
	var pw: String = String(m.get("primary_weapon", "")).strip_edges().to_lower()
	if pw == "atgm_launcher":
		return "missile_atgm"
	if pw == "at_rifle":
		return "ammo_at_rifle"
	return "rocket_at"


static func _vehicle_has_cannon(vehicle: Dictionary) -> bool:
	var v_type: String = String(vehicle.get("vehicle_id", vehicle.get("type", "medium_tank"))).strip_edges().to_lower()
	if v_type == "logi_truck" or v_type == "flatbed_truck" or v_type == "harvester":
		return false
	if v_type == "armored_car" or v_type == "halftrack_apc":
		return false
	var raw_weapons: Variant = vehicle.get("weapons", null)
	if raw_weapons is Array and not (raw_weapons as Array).is_empty():
		for w_raw in (raw_weapons as Array):
			if w_raw is Dictionary:
				var w: Dictionary = w_raw
				var wid: String = String(w.get("id", "")).to_lower()
				var aid: String = String(w.get("ammo_id", "")).to_lower()
				if wid.contains("cannon") or wid.contains("howitzer") or aid.contains("shell"):
					return true
		return false
	return true


static func _read_tracks_hp(vehicle: Dictionary) -> float:
	if vehicle.has("tracks_hp"):
		return float(vehicle["tracks_hp"])
	var subs: Variant = vehicle.get("subsystems", null)
	if subs is Dictionary:
		var sd: Dictionary = subs
		if sd.has("tracks_hp"):
			return float(sd["tracks_hp"])
		if sd.has("tracks"):
			return float(sd["tracks"])
	return 100.0


static func _read_bleeding(raw: Variant) -> float:
	if raw is bool:
		return 1.0 if bool(raw) else 0.0
	if raw is float or raw is int:
		return maxf(0.0, float(raw))
	return 0.0


static func _lateral_slot_offset(slot_idx: int, total: int, spacing_m: float) -> float:
	if total <= 1:
		return 0.0
	return (float(slot_idx) - 0.5 * float(total - 1)) * spacing_m


static func _make_directive(
	action: String,
	target_pos: Vector3,
	aim_target: Vector3,
	stance: String,
	use_smoke: bool,
	ammo_choice: String,
	target_struct_id: String,
	reason: String
) -> Dictionary:
	return {
		"action": action,
		"target_pos": target_pos,
		"aim_target": aim_target,
		"stance": stance,
		"use_smoke": use_smoke,
		"ammo_choice": ammo_choice,
		"target_struct_id": target_struct_id,
		"reason": reason,
	}


# ==============================================================================
# 2D OBB Geometry Helpers (matches BaseBuilder footprint convention)
# ==============================================================================

static func _build_struct_obb_2d(def: Dictionary, s: Dictionary) -> Dictionary:
	var pos: Vector3 = _read_vec3(s.get("pos", Vector3.ZERO))
	var end_pos: Vector3 = _read_vec3(s.get("end_pos", Vector3.ZERO))
	var yaw_rad: float = float(s.get("yaw_rad", 0.0))
	var fp: Vector2 = def.get("footprint_m", Vector2(4.0, 4.0))
	var is_lin: bool = bool(def.get("is_linear", false))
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
	return {
		"center": Vector2(pos.x, pos.z),
		"ux": Vector2(c, -sn),
		"uz": Vector2(-sn, -c),
		"hx": fp.x * 0.5,
		"hz": fp.y * 0.5,
	}


static func _point_to_obb_distance_2d(p: Vector2, obb: Dictionary) -> float:
	var d: Vector2 = p - (obb["center"] as Vector2)
	var lx: float = d.dot(obb["ux"] as Vector2)
	var lz: float = d.dot(obb["uz"] as Vector2)
	var dx: float = maxf(0.0, absf(lx) - float(obb["hx"]))
	var dz: float = maxf(0.0, absf(lz) - float(obb["hz"]))
	return sqrt(dx * dx + dz * dz)


static func _segment_intersects_obb_2d(a: Vector2, b: Vector2, obb: Dictionary) -> bool:
	var center: Vector2 = obb["center"]
	var ux: Vector2 = obb["ux"]
	var uz: Vector2 = obb["uz"]
	var hx: float = float(obb["hx"])
	var hz: float = float(obb["hz"])

	var da: Vector2 = a - center
	var db: Vector2 = b - center
	var p0 := Vector2(da.dot(ux), da.dot(uz))
	var p1 := Vector2(db.dot(ux), db.dot(uz))
	var dir: Vector2 = p1 - p0

	var t_min: float = 0.0
	var t_max: float = 1.0

	# Slab test on local X
	if absf(dir.x) < 1e-8:
		if p0.x < -hx or p0.x > hx:
			return false
	else:
		var inv_x: float = 1.0 / dir.x
		var tx1: float = (-hx - p0.x) * inv_x
		var tx2: float = (hx - p0.x) * inv_x
		t_min = maxf(t_min, minf(tx1, tx2))
		t_max = minf(t_max, maxf(tx1, tx2))
		if t_min > t_max:
			return false

	# Slab test on local Z
	if absf(dir.y) < 1e-8:
		if p0.y < -hz or p0.y > hz:
			return false
	else:
		var inv_y: float = 1.0 / dir.y
		var ty1: float = (-hz - p0.y) * inv_y
		var ty2: float = (hz - p0.y) * inv_y
		t_min = maxf(t_min, minf(ty1, ty2))
		t_max = minf(t_max, maxf(ty1, ty2))
		if t_min > t_max:
			return false

	return t_max >= 0.0 and t_min <= 1.0


static func _read_vec3(raw: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if raw is Vector3:
		return raw
	if raw is Vector2:
		var v2: Vector2 = raw
		return Vector3(v2.x, 0.0, v2.y)
	if raw is Array and (raw as Array).size() >= 3:
		var arr: Array = raw
		return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	return fallback


static func _read_vec2i(raw: Variant, fallback: Vector2i = Vector2i.ZERO) -> Vector2i:
	if raw is Vector2i:
		return raw
	if raw is Vector2:
		var v2: Vector2 = raw
		return Vector2i(int(v2.x), int(v2.y))
	if raw is Array and (raw as Array).size() >= 2:
		var arr: Array = raw
		return Vector2i(int(arr[0]), int(arr[1]))
	return fallback
