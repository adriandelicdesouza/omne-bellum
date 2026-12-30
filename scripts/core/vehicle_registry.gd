class_name VehicleRegistry
extends RefCounted
## Authoritative Multi-Crew Vehicle Registry, Driving/Gunnery Physics & Sloped Armor
## Ballistics Core (A5, D3, D4, D10, D11, D15, D20, D21).
## Strictly inside scripts/core/ (depends only on ItemCatalog and Stockpile).
## Units: distances in meters (m), speeds in m/s, armor & penetration in mm,
## angles in radians (slope constants in degrees), time in seconds (s).
## Right-handed Godot coordinates: +Y up, -Z forward (north), +X right (east).

signal vehicle_spawned(veh_id: String)
signal vehicle_damaged(veh_id: String, damage: float, penetrated: bool)
signal vehicle_destroyed(veh_id: String)
signal vehicle_seat_changed(veh_id: String, seat_idx: int, actor_id: String)
signal vehicle_fired(veh_id: String, weapon_id: String, muzzle_pos: Vector3, dir: Vector3, shell_id: String)

const SERIALIZATION_VERSION: int = 1
const HANDOFF_GRACE_SEC: float = 5.0 ## D3 Hold/Resume grace window on player exit.

# assumption: front glacis slope angles in degrees for armored hulls (WW2/Foxhole-grounded profiles)
const GLACIS_SLOPE_DEG: Dictionary = {
	"logi_truck": 0.0,
	"flatbed_truck": 0.0,
	"harvester": 0.0,
	"armored_car": 15.0,
	"halftrack_apc": 15.0,
	"light_tank": 25.0,
	"medium_tank": 35.0,
	"towed_howitzer": 0.0,
}

# assumption: armor thresholds, crit multiplier, and subsystem damage ratios
const MIN_COS_OBLIQUITY: float = 0.25
const REAR_TOP_CRIT_MULT: float = 1.35
const HEAVY_ARMOR_SPLASH_THRESHOLD_MM: float = 25.0
const HE_HEAVY_ARMOR_SPLASH_MULT: float = 0.25
const BALLISTIC_BOUNCE_ARMOR_MM: float = 15.0
const SUBSYS_DIRECT_DMG_RATIO: float = 0.20
const SUBSYS_SPALL_DMG_RATIO: float = 0.10
const SUBSYS_FRONT_SPALL_RATIO: float = 0.05
const HE_TRACKS_DMG_RATIO: float = 0.20
const HE_HEAVY_SUBSYS_RATIO: float = 0.08
const BALLISTIC_SUBSYS_RATIO: float = 0.15

const SOFT_VEHICLE_IDS: Array[String] = [
	"logi_truck",
	"flatbed_truck",
	"harvester",
]

const TRACKED_VEHICLE_IDS: Array[String] = [
	"harvester",
	"light_tank",
	"medium_tank",
]

const VALID_SEAT_ROLES: Array[String] = [
	"DRIVER",
	"GUNNER",
	"COMMANDER",
	"PASSENGER",
]

# assumption: vehicle driving dynamics (acceleration in m/s^2, turn rate in rad/s, fuel burn in units/s)
const ACCEL_MPS2: Dictionary = {
	"logi_truck": 4.0,
	"flatbed_truck": 3.0,
	"harvester": 2.5,
	"armored_car": 4.5,
	"halftrack_apc": 3.5,
	"light_tank": 3.0,
	"medium_tank": 2.5,
	"towed_howitzer": 1.0,
}

const TURN_RATE_RAD_S: Dictionary = {
	"logi_truck": 1.20,
	"flatbed_truck": 0.90,
	"harvester": 0.85,
	"armored_car": 1.30,
	"halftrack_apc": 1.00,
	"light_tank": 1.10,
	"medium_tank": 0.85,
	"towed_howitzer": 0.50,
}

const FUEL_BURN_RATE_PER_SEC: Dictionary = {
	"logi_truck": 0.10,
	"flatbed_truck": 0.14,
	"harvester": 0.16,
	"armored_car": 0.12,
	"halftrack_apc": 0.15,
	"light_tank": 0.20,
	"medium_tank": 0.25,
	"towed_howitzer": 0.0,
}

const BRAKE_DECEL_MPS2: float = 8.0
const COAST_DECEL_MPS2: float = 2.0
const REVERSE_SPEED_RATIO: float = 0.45
const WHEELED_STEER_SPEED_REF_MPS: float = 2.0

# assumption: turret traverse (rad/s), elevation speed, pitch limits [min_rad, max_rad], and muzzle offsets (m)
const TURRET_TRAVERSE_RAD_S: Dictionary = {
	"armored_car": 1.20,
	"halftrack_apc": 1.50,
	"light_tank": 0.60,
	"medium_tank": 0.40,
	"towed_howitzer": 0.25,
}

const BARREL_PITCH_RAD_S: float = 0.50

const BARREL_PITCH_LIMITS_RAD: Dictionary = {
	"armored_car": Vector2(-0.174533, 0.523599),    # -10 deg .. +30 deg
	"halftrack_apc": Vector2(-0.174533, 0.698132),  # -10 deg .. +40 deg
	"light_tank": Vector2(-0.174533, 0.349066),     # -10 deg .. +20 deg
	"medium_tank": Vector2(-0.139626, 0.349066),    # -8 deg  .. +20 deg
	"towed_howitzer": Vector2(-0.087266, 1.134464), # -5 deg  .. +65 deg
}

const TURRET_HEIGHT_M: Dictionary = {
	"armored_car": 2.0,
	"halftrack_apc": 2.1,
	"light_tank": 1.9,
	"medium_tank": 2.2,
	"towed_howitzer": 1.2,
}

const BARREL_LENGTH_M: Dictionary = {
	"armored_car": 1.2,
	"halftrack_apc": 1.1,
	"light_tank": 2.8,
	"medium_tank": 3.5,
	"towed_howitzer": 3.0,
}

# assumption: field repair conversion (1 work point = 20 hull HP + 5 subsystem HP per damaged part, 1 bmat/work)
const REPAIR_HP_PER_WORK: float = 20.0
const REPAIR_SUBSYS_PER_WORK: float = 5.0
const REPAIR_BMATS_PER_WORK: float = 1.0

var vehicles: Dictionary = {} ## veh_id: String -> vehicle record Dictionary
var _next_id: int = 1


# ==============================================================================
# Lifecycle & Queries
# ==============================================================================

func clear() -> void:
	vehicles.clear()
	_next_id = 1


func spawn_vehicle(
	blueprint_id: String,
	faction: String,
	hex_coord: Vector2i,
	pos: Vector3,
	yaw_rad: float = 0.0,
	initial_fuel_ratio: float = 1.0
) -> String:
	if not ItemCatalog.has_vehicle(blueprint_id):
		return ""
	if faction.strip_edges().is_empty():
		return ""
	if not _is_finite_vec3(pos) or not _is_finite_float(yaw_rad):
		return ""

	var bp: Dictionary = ItemCatalog.get_vehicle(blueprint_id)
	var veh_id: String = "veh_%d" % _next_id
	_next_id += 1

	var fuel_ratio: float = clampf(initial_fuel_ratio, 0.0, 1.0) if _is_finite_float(initial_fuel_ratio) else 0.0
	var fuel_cap: float = maxf(0.0, float(bp.get("fuel_cap", 0.0)))
	var max_hp: float = maxf(1.0, float(bp.get("hp", 1000.0)))
	var cargo_slots: int = maxi(0, int(bp.get("cargo_slots", 0)))

	var seats: Array[Dictionary] = _build_empty_seats(bp)
	var weapons: Array = bp.get("weapons", [])
	var selected_ammo: String = ""
	var reload_duration_sec: float = 0.0
	if not weapons.is_empty():
		var w0: Dictionary = weapons[0]
		selected_ammo = String(w0.get("ammo_id", ""))
		reload_duration_sec = _weapon_reload_sec(w0)

	var record: Dictionary = {
		"id": veh_id,
		"blueprint_id": blueprint_id,
		"faction": faction,
		"hex_coord": hex_coord,
		"pos": pos,
		"yaw_rad": wrapf(yaw_rad, -PI, PI),
		"speed_mps": 0.0,
		"turret_yaw_rad": 0.0,
		"barrel_pitch_rad": 0.0,
		"hp": max_hp,
		"max_hp": max_hp,
		"destroyed": false,
		"engine_hp": 100.0,
		"tracks_hp": 100.0,
		"turret_hp": 100.0,
		"fuel": fuel_cap * fuel_ratio,
		"fuel_cap": fuel_cap,
		"fuel_type": String(bp.get("fuel_type", "")),
		"stockpile": Stockpile.new(veh_id, cargo_slots),
		"seats": seats,
		"selected_ammo": selected_ammo,
		"reload_timer_sec": 0.0,
		"reload_duration_sec": reload_duration_sec,
		"driver_throttle": 0.0,
		"driver_steer": 0.0,
		"driver_brake": 0.0,
		"gunner_target_yaw": 0.0,
		"gunner_target_pitch": 0.0,
		"gunner_fire_pressed": false,
		"grace_hold_sec": 0.0,
	}

	vehicles[veh_id] = record
	vehicle_spawned.emit(veh_id)
	return veh_id


func get_vehicle(veh_id: String) -> Dictionary:
	return vehicles.get(veh_id, {})


func vehicles_for_faction(faction: String, include_destroyed: bool = false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in _sorted_vehicle_ids():
		var v: Dictionary = vehicles[id]
		if String(v["faction"]) != faction:
			continue
		if not include_destroyed and bool(v["destroyed"]):
			continue
		out.append(v)
	return out


func find_actor_vehicle(actor_id: String) -> String:
	if actor_id.is_empty():
		return ""
	for id in _sorted_vehicle_ids():
		var v: Dictionary = vehicles[id]
		if _find_seat_index(v, actor_id) >= 0:
			return id
	return ""


func find_actor_seat(veh_id: String, actor_id: String) -> int:
	if not vehicles.has(veh_id) or actor_id.is_empty():
		return -1
	return _find_seat_index(vehicles[veh_id], actor_id)


# ==============================================================================
# Multi-Crew Seat Management (D3)
# ==============================================================================

func enter_seat(
	veh_id: String,
	actor_id: String,
	preferred_role: String = "",
	is_player: bool = false,
	actor_faction: String = ""
) -> int:
	if not vehicles.has(veh_id) or actor_id.strip_edges().is_empty():
		return -1
	var veh: Dictionary = vehicles[veh_id]
	if bool(veh["destroyed"]):
		return -1

	var existing_idx: int = _find_seat_index(veh, actor_id)
	if existing_idx >= 0:
		return existing_idx

	var clean_faction: String = actor_faction.strip_edges()
	var veh_faction: String = String(veh["faction"])
	var occupied: bool = _has_any_occupant(veh)
	if not clean_faction.is_empty() and not veh_faction.is_empty() and clean_faction != veh_faction:
		if occupied:
			return -1

	var seats: Array = veh["seats"]
	var wanted_role: String = preferred_role.strip_edges().to_upper()
	var chosen_idx: int = -1
	if not wanted_role.is_empty():
		for i in range(seats.size()):
			var s: Dictionary = seats[i]
			if String(s["role"]) == wanted_role and String(s["occupant_id"]).is_empty():
				chosen_idx = i
				break
	if chosen_idx < 0:
		for i in range(seats.size()):
			var s: Dictionary = seats[i]
			if String(s["occupant_id"]).is_empty():
				chosen_idx = i
				break
	if chosen_idx < 0:
		return -1

	# Ensure actor is not seated in two vehicles at once.
	var prev_veh: String = find_actor_vehicle(actor_id)
	if not prev_veh.is_empty() and prev_veh != veh_id:
		exit_seat(prev_veh, actor_id)

	# Unoccupied vehicle entered by another faction is captured cleanly.
	if not clean_faction.is_empty() and (veh_faction.is_empty() or (not occupied and clean_faction != veh_faction)):
		veh["faction"] = clean_faction

	var target_seat: Dictionary = seats[chosen_idx]
	target_seat["occupant_id"] = actor_id
	target_seat["is_player"] = is_player

	if is_player:
		veh["grace_hold_sec"] = 0.0

	vehicle_seat_changed.emit(veh_id, chosen_idx, actor_id)
	return chosen_idx


func exit_seat(veh_id: String, actor_id: String) -> bool:
	if not vehicles.has(veh_id) or actor_id.is_empty():
		return false
	var veh: Dictionary = vehicles[veh_id]
	var seat_idx: int = _find_seat_index(veh, actor_id)
	if seat_idx < 0:
		return false

	var seats: Array = veh["seats"]
	var seat: Dictionary = seats[seat_idx]
	var role: String = String(seat["role"])
	var was_player: bool = bool(seat["is_player"])

	seat["occupant_id"] = ""
	seat["is_player"] = false

	if role == "DRIVER" and not _has_role_occupant(veh, "DRIVER"):
		veh["driver_throttle"] = 0.0
		veh["driver_steer"] = 0.0
		veh["driver_brake"] = 1.0
	if role == "GUNNER" and not _has_role_occupant(veh, "GUNNER"):
		veh["gunner_fire_pressed"] = false

	if was_player:
		veh["grace_hold_sec"] = HANDOFF_GRACE_SEC
		veh["driver_throttle"] = 0.0
		veh["driver_steer"] = 0.0
		veh["driver_brake"] = 1.0
		veh["gunner_fire_pressed"] = false

	vehicle_seat_changed.emit(veh_id, seat_idx, "")
	return true


func switch_seat(veh_id: String, actor_id: String, target_seat_idx: int) -> bool:
	if not vehicles.has(veh_id) or actor_id.is_empty():
		return false
	var veh: Dictionary = vehicles[veh_id]
	if bool(veh["destroyed"]):
		return false

	var seats: Array = veh["seats"]
	if target_seat_idx < 0 or target_seat_idx >= seats.size():
		return false

	var cur_idx: int = _find_seat_index(veh, actor_id)
	if cur_idx < 0:
		return false
	if cur_idx == target_seat_idx:
		return true

	var dest_seat: Dictionary = seats[target_seat_idx]
	if not String(dest_seat["occupant_id"]).is_empty():
		return false

	var src_seat: Dictionary = seats[cur_idx]
	var old_role: String = String(src_seat["role"])
	var was_player: bool = bool(src_seat["is_player"])

	src_seat["occupant_id"] = ""
	src_seat["is_player"] = false
	dest_seat["occupant_id"] = actor_id
	dest_seat["is_player"] = was_player

	if old_role == "DRIVER" and not _has_role_occupant(veh, "DRIVER"):
		veh["driver_throttle"] = 0.0
		veh["driver_steer"] = 0.0
	if old_role == "GUNNER" and not _has_role_occupant(veh, "GUNNER"):
		veh["gunner_fire_pressed"] = false

	vehicle_seat_changed.emit(veh_id, cur_idx, "")
	vehicle_seat_changed.emit(veh_id, target_seat_idx, actor_id)
	return true


# ==============================================================================
# Driver & Gunner Control Inputs
# ==============================================================================

func set_driver_input(veh_id: String, throttle: float, steer: float, brake: float) -> bool:
	if not vehicles.has(veh_id):
		return false
	var veh: Dictionary = vehicles[veh_id]
	if bool(veh["destroyed"]):
		return false
	if not (_is_finite_float(throttle) and _is_finite_float(steer) and _is_finite_float(brake)):
		return false

	veh["driver_throttle"] = clampf(throttle, -1.0, 1.0)
	veh["driver_steer"] = clampf(steer, -1.0, 1.0)
	veh["driver_brake"] = clampf(brake, 0.0, 1.0)
	return true


func set_gunner_input(
	veh_id: String,
	target_yaw: float,
	target_pitch: float,
	fire: bool,
	ammo_id: String = ""
) -> bool:
	if not vehicles.has(veh_id):
		return false
	var veh: Dictionary = vehicles[veh_id]
	if bool(veh["destroyed"]):
		return false
	if not (_is_finite_float(target_yaw) and _is_finite_float(target_pitch)):
		return false

	var bp_id: String = String(veh["blueprint_id"])
	var limits: Vector2 = _pitch_limits(bp_id)
	veh["gunner_target_yaw"] = wrapf(target_yaw, -PI, PI)
	veh["gunner_target_pitch"] = clampf(target_pitch, limits.x, limits.y)
	veh["gunner_fire_pressed"] = fire

	if not ammo_id.is_empty():
		var bp: Dictionary = ItemCatalog.get_vehicle(bp_id)
		var matched: Dictionary = _find_weapon_for_selector(bp, ammo_id)
		if not matched.is_empty():
			var resolved_ammo: String = String(matched.get("ammo_id", ""))
			var new_reload: float = _weapon_reload_sec(matched)
			veh["selected_ammo"] = resolved_ammo
			veh["reload_duration_sec"] = new_reload
			veh["reload_timer_sec"] = minf(float(veh["reload_timer_sec"]), new_reload)

	return true


# ==============================================================================
# Sloped Armor Penetration & Damage Resolution
# ==============================================================================

func resolve_hit(
	veh_id: String,
	incoming_dir_world: Vector3,
	raw_damage: float,
	pen_mm: float,
	shell_kind: String = "ap",
	hit_subsystem: String = "hull"
) -> Dictionary:
	if not vehicles.has(veh_id):
		return _reject_hit(veh_id, "Vehicle not found", false)
	var veh: Dictionary = vehicles[veh_id]
	if bool(veh["destroyed"]):
		return _reject_hit(veh_id, "Vehicle already destroyed", true)
	if not _is_finite_float(raw_damage) or raw_damage <= 0.0:
		return _reject_hit(veh_id, "Invalid damage", false)
	if not _is_finite_float(pen_mm) or pen_mm < 0.0:
		return _reject_hit(veh_id, "Invalid penetration", false)
	if not _is_finite_vec3(incoming_dir_world):
		return _reject_hit(veh_id, "Invalid incoming direction", false)

	var bp_id: String = String(veh["blueprint_id"])
	var bp: Dictionary = ItemCatalog.get_vehicle(bp_id)
	var armor_map: Dictionary = bp.get("armor_mm", {})

	# Transform incoming projectile travel vector into vehicle local space (-Z forward, +X right, +Y up).
	var world_dir: Vector3 = incoming_dir_world
	if world_dir.length_squared() < 1e-8:
		world_dir = Basis(Vector3.UP, float(veh["yaw_rad"])) * Vector3.BACK # dead-on frontal hit
	else:
		world_dir = world_dir.normalized()

	var hull_basis := Basis(Vector3.UP, float(veh["yaw_rad"]))
	var local_dir: Vector3 = (hull_basis.inverse() * world_dir).normalized()
	var to_attacker: Vector3 = -local_dir

	var face: String = _classify_hit_face(to_attacker)
	var plate_normal: Vector3 = _plate_outward_normal(bp_id, face, to_attacker)
	var cos_raw: float = clampf(plate_normal.dot(to_attacker), 0.0, 1.0)
	var cos_eff: float = maxf(MIN_COS_OBLIQUITY, cos_raw)
	var angle_deg: float = rad_to_deg(acos(clampf(cos_raw, -1.0, 1.0)))

	var nominal_mm: float = maxf(0.0, float(armor_map.get(face, 0.0)))
	var effective_armor_mm: float = nominal_mm / cos_eff

	var kind: String = shell_kind.strip_edges().to_lower()
	var subsys: String = hit_subsystem.strip_edges().to_lower()
	if not (subsys == "hull" or subsys == "tracks" or subsys == "engine" or subsys == "turret"):
		subsys = "hull"

	var penetrated: bool = false
	var damage_applied: float = 0.0
	var is_crit: bool = false
	var damaged_subsys: String = ""
	var subsys_dmg: float = 0.0

	if kind == "he" or kind == "explosive":
		var is_heavy_armor: bool = nominal_mm >= HEAVY_ARMOR_SPLASH_THRESHOLD_MM
		if is_heavy_armor:
			penetrated = false
			damage_applied = raw_damage * HE_HEAVY_ARMOR_SPLASH_MULT
		else:
			penetrated = true
			damage_applied = raw_damage

		# HE/explosive blast always damages tracks/running gear.
		var tracks_dmg: float = raw_damage * HE_TRACKS_DMG_RATIO
		veh["tracks_hp"] = maxf(0.0, float(veh["tracks_hp"]) - tracks_dmg)
		damaged_subsys = "tracks"
		subsys_dmg = tracks_dmg

		if subsys == "engine":
			var eng_dmg: float = raw_damage * (HE_HEAVY_SUBSYS_RATIO if is_heavy_armor else SUBSYS_DIRECT_DMG_RATIO)
			veh["engine_hp"] = maxf(0.0, float(veh["engine_hp"]) - eng_dmg)
			damaged_subsys = "engine"
			subsys_dmg = eng_dmg
		elif subsys == "turret":
			var tur_dmg: float = raw_damage * (HE_HEAVY_SUBSYS_RATIO if is_heavy_armor else SUBSYS_DIRECT_DMG_RATIO)
			veh["turret_hp"] = maxf(0.0, float(veh["turret_hp"]) - tur_dmg)
			damaged_subsys = "turret"
			subsys_dmg = tur_dmg

	elif kind == "ballistic":
		var is_soft: bool = SOFT_VEHICLE_IDS.has(bp_id)
		if is_soft or (effective_armor_mm < BALLISTIC_BOUNCE_ARMOR_MM and pen_mm >= effective_armor_mm):
			penetrated = true
			damage_applied = raw_damage
			if subsys == "tracks":
				subsys_dmg = raw_damage * BALLISTIC_SUBSYS_RATIO
				veh["tracks_hp"] = maxf(0.0, float(veh["tracks_hp"]) - subsys_dmg)
				damaged_subsys = "tracks"
			elif subsys == "engine":
				subsys_dmg = raw_damage * BALLISTIC_SUBSYS_RATIO
				veh["engine_hp"] = maxf(0.0, float(veh["engine_hp"]) - subsys_dmg)
				damaged_subsys = "engine"
			elif subsys == "turret":
				subsys_dmg = raw_damage * BALLISTIC_SUBSYS_RATIO
				veh["turret_hp"] = maxf(0.0, float(veh["turret_hp"]) - subsys_dmg)
				damaged_subsys = "turret"
		else:
			penetrated = false
			damage_applied = 0.0

	else:
		# Default kinetic / anti-tank ("ap", "at", or custom AP variants).
		if pen_mm >= effective_armor_mm:
			penetrated = true
			is_crit = (face == "rear" or face == "top")
			var mult: float = REAR_TOP_CRIT_MULT if is_crit else 1.0
			damage_applied = raw_damage * mult

			if subsys == "tracks":
				subsys_dmg = raw_damage * SUBSYS_DIRECT_DMG_RATIO
				veh["tracks_hp"] = maxf(0.0, float(veh["tracks_hp"]) - subsys_dmg)
				damaged_subsys = "tracks"
			elif subsys == "engine":
				subsys_dmg = raw_damage * SUBSYS_DIRECT_DMG_RATIO
				veh["engine_hp"] = maxf(0.0, float(veh["engine_hp"]) - subsys_dmg)
				damaged_subsys = "engine"
			elif subsys == "turret":
				subsys_dmg = raw_damage * SUBSYS_DIRECT_DMG_RATIO
				veh["turret_hp"] = maxf(0.0, float(veh["turret_hp"]) - subsys_dmg)
				damaged_subsys = "turret"
			else:
				if face == "rear":
					subsys_dmg = raw_damage * SUBSYS_SPALL_DMG_RATIO
					veh["engine_hp"] = maxf(0.0, float(veh["engine_hp"]) - subsys_dmg)
					damaged_subsys = "engine"
				elif face == "top":
					subsys_dmg = raw_damage * SUBSYS_SPALL_DMG_RATIO
					veh["turret_hp"] = maxf(0.0, float(veh["turret_hp"]) - subsys_dmg)
					damaged_subsys = "turret"
				elif face == "side":
					subsys_dmg = raw_damage * SUBSYS_SPALL_DMG_RATIO
					veh["tracks_hp"] = maxf(0.0, float(veh["tracks_hp"]) - subsys_dmg)
					damaged_subsys = "tracks"
				else:
					subsys_dmg = raw_damage * SUBSYS_FRONT_SPALL_RATIO
					veh["turret_hp"] = maxf(0.0, float(veh["turret_hp"]) - subsys_dmg)
					damaged_subsys = "turret"
		else:
			penetrated = false
			damage_applied = 0.0

	if damage_applied > 0.0:
		veh["hp"] = maxf(0.0, float(veh["hp"]) - damage_applied)

	vehicle_damaged.emit(veh_id, damage_applied, penetrated)

	var destroyed_now: bool = false
	if float(veh["hp"]) <= 0.0:
		_destroy_vehicle(veh_id, veh)
		destroyed_now = true

	return {
		"ok": true,
		"veh_id": veh_id,
		"face": face,
		"nominal_armor_mm": nominal_mm,
		"effective_armor_mm": effective_armor_mm,
		"angle_deg": angle_deg,
		"penetrated": penetrated,
		"damage_applied": damage_applied,
		"crit": is_crit,
		"hp_remaining": float(veh["hp"]),
		"destroyed": destroyed_now,
		"subsystem": damaged_subsys,
		"subsystem_damage": subsys_dmg,
		"reason": "",
	}


# ==============================================================================
# Simulation Tick (D4 Scaled Time Contract)
# ==============================================================================

func tick(dt_sim: float) -> void:
	if not _is_finite_float(dt_sim) or dt_sim <= 0.0:
		return

	for veh_id in _sorted_vehicle_ids():
		var veh: Dictionary = vehicles[veh_id]
		if bool(veh["destroyed"]):
			continue

		# 1. D3 Handoff grace window: hold vehicle stationary until player returns or grace expires.
		var eff_dt: float = dt_sim
		var grace: float = float(veh["grace_hold_sec"])
		if grace > 0.0:
			if _has_player_occupant(veh):
				veh["grace_hold_sec"] = 0.0
			else:
				var hold_dt: float = minf(grace, dt_sim)
				veh["grace_hold_sec"] = maxf(0.0, grace - hold_dt)
				eff_dt = dt_sim - hold_dt
				if hold_dt > 0.0:
					veh["speed_mps"] = move_toward(float(veh["speed_mps"]), 0.0, BRAKE_DECEL_MPS2 * hold_dt)
				if eff_dt <= 1e-7:
					continue

		var bp_id: String = String(veh["blueprint_id"])
		var bp: Dictionary = ItemCatalog.get_vehicle(bp_id)
		if bp.is_empty():
			continue

		# 2. Driving kinematics, fuel consumption & mobility subsystems.
		_tick_driving(veh, bp_id, bp, eff_dt)

		# 3. Turret traverse, barrel elevation, reload & weapon firing.
		_tick_gunnery(veh_id, veh, bp_id, bp, eff_dt)


func _tick_driving(veh: Dictionary, bp_id: String, bp: Dictionary, dt: float) -> void:
	var tracks_hp: float = float(veh["tracks_hp"])
	if tracks_hp <= 0.0:
		veh["speed_mps"] = 0.0
		return

	var has_driver: bool = _has_role_occupant(veh, "DRIVER")
	var engine_hp: float = float(veh["engine_hp"])
	var engine_mult: float = clampf(engine_hp / 100.0, 0.0, 1.0)
	var base_max_speed: float = maxf(0.0, float(bp.get("max_speed_mps", 0.0)))
	var max_fwd: float = base_max_speed * engine_mult
	var max_rev: float = max_fwd * REVERSE_SPEED_RATIO

	var fuel_cap: float = float(veh["fuel_cap"])
	var fuel_type: String = String(veh["fuel_type"])
	var uses_fuel: bool = fuel_cap > 0.0 and not fuel_type.is_empty()
	var fuel: float = float(veh["fuel"])
	var has_fuel: bool = (not uses_fuel) or fuel > 0.0

	var throttle: float = float(veh["driver_throttle"])
	var steer: float = float(veh["driver_steer"])
	var brake: float = float(veh["driver_brake"])
	var accel: float = float(ACCEL_MPS2.get(bp_id, 3.0))
	var turn_rate: float = float(TURN_RATE_RAD_S.get(bp_id, 1.0))
	var burn_rate: float = float(FUEL_BURN_RATE_PER_SEC.get(bp_id, 0.10))
	var is_tracked: bool = TRACKED_VEHICLE_IDS.has(bp_id)

	var can_power: bool = has_driver and engine_hp > 0.0 and has_fuel and brake <= 0.0
	var drive_dt: float = dt
	var coast_dt: float = 0.0

	if can_power and absf(throttle) > 1e-4 and uses_fuel and burn_rate > 0.0:
		var burn_per_sec: float = burn_rate * absf(throttle)
		var fuel_needed: float = burn_per_sec * dt
		if fuel_needed > fuel:
			drive_dt = fuel / burn_per_sec
			coast_dt = maxf(0.0, dt - drive_dt)
			veh["fuel"] = 0.0
		else:
			veh["fuel"] = maxf(0.0, fuel - fuel_needed)

	var speed: float = float(veh["speed_mps"])
	var yaw: float = float(veh["yaw_rad"])
	var pos: Vector3 = veh["pos"]

	# Phase A: powered or primary driving interval
	if drive_dt > 0.0:
		var step_a: Dictionary = _integrate_motion_segment(
			pos, yaw, speed, throttle, steer, brake, can_power,
			max_fwd, max_rev, accel, turn_rate, is_tracked, drive_dt
		)
		pos = step_a["pos"]
		yaw = float(step_a["yaw"])
		speed = float(step_a["speed"])

	# Phase B: coasting interval if fuel ran dry mid-tick
	if coast_dt > 1e-7:
		var step_b: Dictionary = _integrate_motion_segment(
			pos, yaw, speed, 0.0, steer, brake, false,
			max_fwd, max_rev, accel, turn_rate, is_tracked, coast_dt
		)
		pos = step_b["pos"]
		yaw = float(step_b["yaw"])
		speed = float(step_b["speed"])

	veh["pos"] = pos
	veh["yaw_rad"] = wrapf(yaw, -PI, PI)
	veh["speed_mps"] = speed


func _integrate_motion_segment(
	pos: Vector3,
	yaw: float,
	speed: float,
	throttle: float,
	steer: float,
	brake: float,
	can_power: bool,
	max_fwd: float,
	max_rev: float,
	accel: float,
	turn_rate: float,
	is_tracked: bool,
	dt: float
) -> Dictionary:
	var target_speed: float = 0.0
	var rate: float = COAST_DECEL_MPS2

	if not can_power:
		target_speed = 0.0
		rate = (BRAKE_DECEL_MPS2 * brake + COAST_DECEL_MPS2) if brake > 0.0 else COAST_DECEL_MPS2
	elif absf(throttle) > 1e-4:
		target_speed = (throttle * max_fwd) if throttle > 0.0 else (throttle * max_rev)
		var opposing: bool = (speed > 0.0 and target_speed < 0.0) or (speed < 0.0 and target_speed > 0.0)
		var over_cap: bool = (speed > max_fwd and target_speed <= max_fwd) or (speed < -max_rev and target_speed >= -max_rev)
		rate = BRAKE_DECEL_MPS2 if (opposing or over_cap) else accel
	else:
		target_speed = 0.0
		rate = COAST_DECEL_MPS2

	# Exact piecewise-linear velocity integration (frame-rate independent).
	var delta_v: float = target_speed - speed
	var t_change: float = minf(dt, absf(delta_v) / maxf(0.01, rate))
	var t_steady: float = maxf(0.0, dt - t_change)
	var new_speed: float = move_toward(speed, target_speed, rate * dt)
	var dist: float = 0.5 * (speed + new_speed) * t_change + new_speed * t_steady

	# Apply steering: +steer turns right (-Y yaw in Godot right-handed coords).
	var new_yaw: float = yaw
	var avg_speed: float = dist / maxf(1e-6, dt)
	if absf(steer) > 1e-4:
		if is_tracked and can_power:
			new_yaw = wrapf(yaw - steer * turn_rate * dt, -PI, PI)
		elif absf(avg_speed) > 1e-4:
			var steer_factor: float = clampf(absf(avg_speed) / WHEELED_STEER_SPEED_REF_MPS, 0.0, 1.0)
			var dir_sign: float = 1.0 if avg_speed >= 0.0 else -1.0
			new_yaw = wrapf(yaw - steer * dir_sign * turn_rate * steer_factor * dt, -PI, PI)

	var mid_yaw: float = yaw + angle_difference(yaw, new_yaw) * 0.5
	var fwd: Vector3 = Basis(Vector3.UP, mid_yaw) * Vector3.FORWARD
	var new_pos: Vector3 = pos + fwd * dist

	return {
		"pos": new_pos,
		"yaw": new_yaw,
		"speed": new_speed,
	}


func _tick_gunnery(veh_id: String, veh: Dictionary, bp_id: String, bp: Dictionary, dt: float) -> void:
	var weapons: Array = bp.get("weapons", [])
	if weapons.is_empty():
		return

	var has_gunner: bool = _has_role_occupant(veh, "GUNNER")
	var turret_hp: float = float(veh["turret_hp"])

	# Reload timer counts down while gunner is present.
	var reload_rem: float = float(veh["reload_timer_sec"])
	if has_gunner and reload_rem > 0.0:
		reload_rem = maxf(0.0, reload_rem - dt)
		veh["reload_timer_sec"] = reload_rem

	# Turret traverse & barrel elevation require an operational turret ring and a gunner.
	if has_gunner and turret_hp > 0.0:
		var turret_scale: float = clampf(turret_hp / 100.0, 0.0, 1.0)
		var yaw_rate: float = float(TURRET_TRAVERSE_RAD_S.get(bp_id, 0.5)) * turret_scale
		var pitch_rate: float = BARREL_PITCH_RAD_S * turret_scale

		var cur_yaw: float = float(veh["turret_yaw_rad"])
		var tgt_yaw: float = float(veh["gunner_target_yaw"])
		var yaw_diff: float = angle_difference(cur_yaw, tgt_yaw)
		var max_yaw_step: float = yaw_rate * dt
		veh["turret_yaw_rad"] = wrapf(cur_yaw + clampf(yaw_diff, -max_yaw_step, max_yaw_step), -PI, PI)

		var limits: Vector2 = _pitch_limits(bp_id)
		var tgt_pitch: float = clampf(float(veh["gunner_target_pitch"]), limits.x, limits.y)
		veh["barrel_pitch_rad"] = move_toward(float(veh["barrel_pitch_rad"]), tgt_pitch, pitch_rate * dt)

	# Weapon firing: requires gunner, operational turret, trigger held, reload complete, and 1 physical round.
	if not (has_gunner and bool(veh["gunner_fire_pressed"]) and turret_hp > 0.0):
		return
	if float(veh["reload_timer_sec"]) > 0.0:
		return

	var active_weapon: Dictionary = _resolve_active_weapon(veh, bp)
	if active_weapon.is_empty():
		return

	var shell_id: String = String(active_weapon.get("ammo_id", ""))
	if shell_id.is_empty():
		return

	var sp: Stockpile = veh["stockpile"]
	if sp == null:
		return
	if sp.get_unboxed(shell_id) < 1 and sp.get_crates(shell_id) > 0:
		sp.unbox_crates(shell_id, 1)
	if sp.take_unboxed(shell_id, 1) != 1:
		return

	var reload_dur: float = _weapon_reload_sec(active_weapon)
	veh["selected_ammo"] = shell_id
	veh["reload_duration_sec"] = reload_dur
	veh["reload_timer_sec"] = reload_dur

	var world_yaw: float = wrapf(float(veh["yaw_rad"]) + float(veh["turret_yaw_rad"]), -PI, PI)
	var pitch: float = float(veh["barrel_pitch_rad"])
	var aim_basis: Basis = Basis(Vector3.UP, world_yaw) * Basis(Vector3.RIGHT, pitch)
	var fire_dir: Vector3 = (aim_basis * Vector3.FORWARD).normalized()

	var turret_h: float = float(TURRET_HEIGHT_M.get(bp_id, 1.8))
	var barrel_l: float = float(BARREL_LENGTH_M.get(bp_id, 2.0))
	var muzzle_pos: Vector3 = (veh["pos"] as Vector3) + Vector3(0.0, turret_h, 0.0) + fire_dir * barrel_l

	vehicle_fired.emit(veh_id, String(active_weapon["id"]), muzzle_pos, fire_dir, shell_id)


# ==============================================================================
# Logistics Maintenance: Refuel & Field Repair (D11)
# ==============================================================================

func refuel_vehicle(veh_id: String, amount: float) -> float:
	if not vehicles.has(veh_id) or not _is_finite_float(amount) or amount <= 0.0:
		return 0.0
	var veh: Dictionary = vehicles[veh_id]
	if bool(veh["destroyed"]):
		return 0.0

	var fuel_cap: float = float(veh["fuel_cap"])
	if fuel_cap <= 0.0:
		return 0.0

	var cur_fuel: float = float(veh["fuel"])
	var space: float = maxf(0.0, fuel_cap - cur_fuel)
	var added: float = minf(amount, space)
	veh["fuel"] = cur_fuel + added
	return added


func repair_vehicle(veh_id: String, work_points: float, available_materials: Dictionary) -> Dictionary:
	if not vehicles.has(veh_id):
		return {
			"ok": false,
			"reason": "Vehicle not found",
			"hp": 0.0,
			"max_hp": 0.0,
			"hp_repaired": 0.0,
			"engine_hp": 0.0,
			"tracks_hp": 0.0,
			"turret_hp": 0.0,
			"subsystems_repaired": {},
			"consumed": {},
		}

	var veh: Dictionary = vehicles[veh_id]
	if bool(veh["destroyed"]):
		return {
			"ok": false,
			"reason": "Cannot repair destroyed vehicle",
			"hp": 0.0,
			"max_hp": float(veh["max_hp"]),
			"hp_repaired": 0.0,
			"engine_hp": float(veh["engine_hp"]),
			"tracks_hp": float(veh["tracks_hp"]),
			"turret_hp": float(veh["turret_hp"]),
			"subsystems_repaired": {},
			"consumed": {},
		}

	if not _is_finite_float(work_points) or work_points <= 0.0:
		return {
			"ok": false,
			"reason": "Work points must be positive",
			"hp": float(veh["hp"]),
			"max_hp": float(veh["max_hp"]),
			"hp_repaired": 0.0,
			"engine_hp": float(veh["engine_hp"]),
			"tracks_hp": float(veh["tracks_hp"]),
			"turret_hp": float(veh["turret_hp"]),
			"subsystems_repaired": {},
			"consumed": {},
		}

	var cur_hp: float = float(veh["hp"])
	var max_hp: float = maxf(1.0, float(veh["max_hp"]))
	var missing_hp: float = maxf(0.0, max_hp - cur_hp)
	var missing_engine: float = maxf(0.0, 100.0 - float(veh["engine_hp"]))
	var missing_tracks: float = maxf(0.0, 100.0 - float(veh["tracks_hp"]))
	var missing_turret: float = maxf(0.0, 100.0 - float(veh["turret_hp"]))
	var max_missing_subsys: float = maxf(missing_engine, maxf(missing_tracks, missing_turret))

	if missing_hp <= 1e-6 and max_missing_subsys <= 1e-6:
		return {
			"ok": true,
			"reason": "",
			"hp": max_hp,
			"max_hp": max_hp,
			"hp_repaired": 0.0,
			"engine_hp": 100.0,
			"tracks_hp": 100.0,
			"turret_hp": 100.0,
			"subsystems_repaired": {},
			"consumed": {},
		}

	var work_for_hull: float = missing_hp / REPAIR_HP_PER_WORK
	var work_for_subsys: float = max_missing_subsys / REPAIR_SUBSYS_PER_WORK
	var needed_work: float = maxf(work_for_hull, work_for_subsys)
	var desired_work: float = minf(work_points, needed_work)

	var avail_bmats: int = maxi(0, _safe_int(available_materials.get("bmats", 0), 0))
	var max_work_from_mats: float = float(avail_bmats) / REPAIR_BMATS_PER_WORK
	var actual_work: float = minf(desired_work, max_work_from_mats)
	if actual_work <= 1e-7 or avail_bmats <= 0:
		return {
			"ok": false,
			"reason": "Insufficient bmats for repair",
			"hp": cur_hp,
			"max_hp": max_hp,
			"hp_repaired": 0.0,
			"engine_hp": float(veh["engine_hp"]),
			"tracks_hp": float(veh["tracks_hp"]),
			"turret_hp": float(veh["turret_hp"]),
			"subsystems_repaired": {},
			"consumed": {},
		}

	var bmats_used: int = mini(avail_bmats, maxi(1, ceili(actual_work * REPAIR_BMATS_PER_WORK - 1e-6)))
	available_materials["bmats"] = avail_bmats - bmats_used

	var hp_gain: float = minf(missing_hp, actual_work * REPAIR_HP_PER_WORK)
	var eng_gain: float = minf(missing_engine, actual_work * REPAIR_SUBSYS_PER_WORK)
	var trk_gain: float = minf(missing_tracks, actual_work * REPAIR_SUBSYS_PER_WORK)
	var tur_gain: float = minf(missing_turret, actual_work * REPAIR_SUBSYS_PER_WORK)

	veh["hp"] = minf(max_hp, cur_hp + hp_gain)
	veh["engine_hp"] = minf(100.0, float(veh["engine_hp"]) + eng_gain)
	veh["tracks_hp"] = minf(100.0, float(veh["tracks_hp"]) + trk_gain)
	veh["turret_hp"] = minf(100.0, float(veh["turret_hp"]) + tur_gain)

	var subsys_rep: Dictionary = {}
	if eng_gain > 0.0:
		subsys_rep["engine"] = eng_gain
	if trk_gain > 0.0:
		subsys_rep["tracks"] = trk_gain
	if tur_gain > 0.0:
		subsys_rep["turret"] = tur_gain

	return {
		"ok": true,
		"reason": "",
		"hp": float(veh["hp"]),
		"max_hp": max_hp,
		"hp_repaired": hp_gain,
		"engine_hp": float(veh["engine_hp"]),
		"tracks_hp": float(veh["tracks_hp"]),
		"turret_hp": float(veh["turret_hp"]),
		"subsystems_repaired": subsys_rep,
		"consumed": {"bmats": bmats_used},
	}


# ==============================================================================
# Serialization / Deserialization (D10, D20)
# ==============================================================================

func serialize() -> Dictionary:
	var list: Array = []
	for id in _sorted_vehicle_ids():
		var v: Dictionary = vehicles[id]
		var hc: Vector2i = v["hex_coord"]
		var p: Vector3 = v["pos"]
		var seats_out: Array = []
		for raw_seat in (v["seats"] as Array):
			var s: Dictionary = raw_seat
			seats_out.append({
				"role": String(s["role"]),
				"occupant_id": String(s["occupant_id"]),
				"is_player": bool(s["is_player"]),
			})
		var sp: Stockpile = v["stockpile"]
		list.append({
			"id": String(v["id"]),
			"blueprint_id": String(v["blueprint_id"]),
			"faction": String(v["faction"]),
			"hex_coord": [hc.x, hc.y],
			"pos": [p.x, p.y, p.z],
			"yaw_rad": float(v["yaw_rad"]),
			"speed_mps": float(v["speed_mps"]),
			"turret_yaw_rad": float(v["turret_yaw_rad"]),
			"barrel_pitch_rad": float(v["barrel_pitch_rad"]),
			"hp": float(v["hp"]),
			"max_hp": float(v["max_hp"]),
			"destroyed": bool(v["destroyed"]),
			"engine_hp": float(v["engine_hp"]),
			"tracks_hp": float(v["tracks_hp"]),
			"turret_hp": float(v["turret_hp"]),
			"fuel": float(v["fuel"]),
			"fuel_cap": float(v["fuel_cap"]),
			"fuel_type": String(v["fuel_type"]),
			"stockpile": sp.serialize() if sp != null else Stockpile.new(String(v["id"]), 0).serialize(),
			"seats": seats_out,
			"selected_ammo": String(v["selected_ammo"]),
			"reload_timer_sec": float(v["reload_timer_sec"]),
			"reload_duration_sec": float(v["reload_duration_sec"]),
			"driver_throttle": float(v["driver_throttle"]),
			"driver_steer": float(v["driver_steer"]),
			"driver_brake": float(v["driver_brake"]),
			"gunner_target_yaw": float(v["gunner_target_yaw"]),
			"gunner_target_pitch": float(v["gunner_target_pitch"]),
			"gunner_fire_pressed": bool(v["gunner_fire_pressed"]),
			"grace_hold_sec": float(v["grace_hold_sec"]),
		})
	return {
		"version": SERIALIZATION_VERSION,
		"next_id": _next_id,
		"vehicles": list,
	}


func deserialize(data: Variant) -> void:
	vehicles.clear()
	_next_id = 1
	if not (data is Dictionary):
		return
	var root: Dictionary = data
	if root.is_empty():
		return

	_next_id = maxi(1, _safe_int(root.get("next_id", 1), 1))

	var raw_vehicles: Variant = root.get("vehicles", [])
	var entries: Array = []
	if raw_vehicles is Array:
		entries = raw_vehicles
	elif raw_vehicles is Dictionary:
		entries = (raw_vehicles as Dictionary).values()

	for raw_entry in entries:
		if not (raw_entry is Dictionary):
			continue
		var d: Dictionary = raw_entry
		var bp_id: String = _safe_string(d.get("blueprint_id", ""), "")
		if not ItemCatalog.has_vehicle(bp_id):
			continue

		var bp: Dictionary = ItemCatalog.get_vehicle(bp_id)
		var veh_id: String = _safe_string(d.get("id", ""), "")
		if veh_id.strip_edges().is_empty() or vehicles.has(veh_id):
			veh_id = "veh_%d" % _next_id
			_next_id += 1
		else:
			_advance_next_id_past(veh_id)

		var faction: String = _safe_string(d.get("faction", "friendly"), "friendly")
		if faction.strip_edges().is_empty():
			faction = "friendly"

		var bp_max_hp: float = maxf(1.0, float(bp.get("hp", 1000.0)))
		var max_hp: float = maxf(1.0, _safe_float(d.get("max_hp", bp_max_hp), bp_max_hp))
		var destroyed: bool = _safe_bool(d.get("destroyed", false), false)
		var hp: float = clampf(_safe_float(d.get("hp", max_hp), max_hp), 0.0, max_hp)
		if destroyed or hp <= 0.0:
			destroyed = true
			hp = 0.0

		var bp_fuel_cap: float = maxf(0.0, float(bp.get("fuel_cap", 0.0)))
		var fuel_cap: float = maxf(0.0, _safe_float(d.get("fuel_cap", bp_fuel_cap), bp_fuel_cap))
		var fuel: float = clampf(_safe_float(d.get("fuel", fuel_cap), fuel_cap), 0.0, fuel_cap)
		var bp_fuel_type: String = String(bp.get("fuel_type", ""))
		var fuel_type: String = _safe_string(d.get("fuel_type", bp_fuel_type), bp_fuel_type)

		var cargo_slots: int = maxi(0, int(bp.get("cargo_slots", 0)))
		var sp: Stockpile = _deserialize_stockpile(d.get("stockpile", null), veh_id, cargo_slots)
		var seats: Array[Dictionary] = _deserialize_seats(d.get("seats", null), bp, destroyed)

		var weapons: Array = bp.get("weapons", [])
		var default_ammo: String = ""
		var default_reload: float = 0.0
		if not weapons.is_empty():
			var w0: Dictionary = weapons[0]
			default_ammo = String(w0.get("ammo_id", ""))
			default_reload = _weapon_reload_sec(w0)

		var loaded_ammo: String = _safe_string(d.get("selected_ammo", default_ammo), default_ammo)
		var matched_w: Dictionary = _find_weapon_for_selector(bp, loaded_ammo)
		if matched_w.is_empty():
			loaded_ammo = default_ammo
		else:
			default_reload = _weapon_reload_sec(matched_w)

		var reload_dur: float = maxf(0.0, _safe_float(d.get("reload_duration_sec", default_reload), default_reload))
		var reload_rem: float = clampf(_safe_float(d.get("reload_timer_sec", 0.0), 0.0), 0.0, maxf(reload_dur, 600.0))
		var limits: Vector2 = _pitch_limits(bp_id)

		vehicles[veh_id] = {
			"id": veh_id,
			"blueprint_id": bp_id,
			"faction": faction,
			"hex_coord": _decode_vec2i(d.get("hex_coord", null)),
			"pos": _decode_vec3(d.get("pos", null)),
			"yaw_rad": wrapf(_safe_float(d.get("yaw_rad", 0.0), 0.0), -PI, PI),
			"speed_mps": 0.0 if destroyed else _safe_float(d.get("speed_mps", 0.0), 0.0),
			"turret_yaw_rad": wrapf(_safe_float(d.get("turret_yaw_rad", 0.0), 0.0), -PI, PI),
			"barrel_pitch_rad": clampf(_safe_float(d.get("barrel_pitch_rad", 0.0), 0.0), limits.x, limits.y),
			"hp": hp,
			"max_hp": max_hp,
			"destroyed": destroyed,
			"engine_hp": clampf(_safe_float(d.get("engine_hp", 100.0), 100.0), 0.0, 100.0),
			"tracks_hp": clampf(_safe_float(d.get("tracks_hp", 100.0), 100.0), 0.0, 100.0),
			"turret_hp": clampf(_safe_float(d.get("turret_hp", 100.0), 100.0), 0.0, 100.0),
			"fuel": fuel,
			"fuel_cap": fuel_cap,
			"fuel_type": fuel_type,
			"stockpile": sp,
			"seats": seats,
			"selected_ammo": loaded_ammo,
			"reload_timer_sec": reload_rem,
			"reload_duration_sec": reload_dur,
			"driver_throttle": 0.0 if destroyed else clampf(_safe_float(d.get("driver_throttle", 0.0), 0.0), -1.0, 1.0),
			"driver_steer": 0.0 if destroyed else clampf(_safe_float(d.get("driver_steer", 0.0), 0.0), -1.0, 1.0),
			"driver_brake": 1.0 if destroyed else clampf(_safe_float(d.get("driver_brake", 0.0), 0.0), 0.0, 1.0),
			"gunner_target_yaw": wrapf(_safe_float(d.get("gunner_target_yaw", 0.0), 0.0), -PI, PI),
			"gunner_target_pitch": clampf(_safe_float(d.get("gunner_target_pitch", 0.0), 0.0), limits.x, limits.y),
			"gunner_fire_pressed": false if destroyed else _safe_bool(d.get("gunner_fire_pressed", false), false),
			"grace_hold_sec": 0.0 if destroyed else maxf(0.0, _safe_float(d.get("grace_hold_sec", 0.0), 0.0)),
		}


# ==============================================================================
# Internal Helpers
# ==============================================================================

func _destroy_vehicle(veh_id: String, veh: Dictionary) -> void:
	veh["hp"] = 0.0
	veh["destroyed"] = true
	veh["speed_mps"] = 0.0
	veh["driver_throttle"] = 0.0
	veh["driver_steer"] = 0.0
	veh["driver_brake"] = 1.0
	veh["gunner_fire_pressed"] = false
	veh["grace_hold_sec"] = 0.0

	var seats: Array = veh["seats"]
	for i in range(seats.size()):
		var seat: Dictionary = seats[i]
		if not String(seat["occupant_id"]).is_empty():
			seat["occupant_id"] = ""
			seat["is_player"] = false
			vehicle_seat_changed.emit(veh_id, i, "")

	vehicle_destroyed.emit(veh_id)


func _sorted_vehicle_ids() -> Array[String]:
	var ids: Array[String] = []
	for k in vehicles.keys():
		ids.append(String(k))
	ids.sort()
	return ids


func _advance_next_id_past(veh_id: String) -> void:
	if veh_id.begins_with("veh_"):
		var num_str: String = veh_id.trim_prefix("veh_")
		if num_str.is_valid_int() and num_str.length() <= 15:
			var parsed: int = int(num_str)
			if parsed >= 0:
				_next_id = maxi(_next_id, parsed + 1)


func _build_empty_seats(bp: Dictionary) -> Array[Dictionary]:
	var seats: Array[Dictionary] = []
	for raw_role in (bp.get("crew_seats", []) as Array):
		var role: String = String(raw_role).to_upper()
		if not VALID_SEAT_ROLES.has(role):
			role = "PASSENGER"
		seats.append({
			"role": role,
			"occupant_id": "",
			"is_player": false,
		})
	return seats


func _find_seat_index(veh: Dictionary, actor_id: String) -> int:
	var seats: Array = veh["seats"]
	for i in range(seats.size()):
		var s: Dictionary = seats[i]
		if String(s["occupant_id"]) == actor_id:
			return i
	return -1


func _has_any_occupant(veh: Dictionary) -> bool:
	var seats: Array = veh["seats"]
	for raw_s in seats:
		var s: Dictionary = raw_s
		if not String(s["occupant_id"]).is_empty():
			return true
	return false


func _has_role_occupant(veh: Dictionary, role: String) -> bool:
	var seats: Array = veh["seats"]
	for raw_s in seats:
		var s: Dictionary = raw_s
		if String(s["role"]) == role and not String(s["occupant_id"]).is_empty():
			return true
	return false


func _has_player_occupant(veh: Dictionary) -> bool:
	var seats: Array = veh["seats"]
	for raw_s in seats:
		var s: Dictionary = raw_s
		if bool(s["is_player"]) and not String(s["occupant_id"]).is_empty():
			return true
	return false


func _resolve_active_weapon(veh: Dictionary, bp: Dictionary) -> Dictionary:
	var weapons: Array = bp.get("weapons", [])
	if weapons.is_empty():
		return {}
	var sel: String = String(veh.get("selected_ammo", ""))
	if not sel.is_empty():
		var found: Dictionary = _find_weapon_for_selector(bp, sel)
		if not found.is_empty():
			return found
	return weapons[0]


func _find_weapon_for_selector(bp: Dictionary, selector: String) -> Dictionary:
	if selector.is_empty():
		return {}
	var weapons: Array = bp.get("weapons", [])
	for raw_w in weapons:
		var w: Dictionary = raw_w
		if String(w.get("ammo_id", "")) == selector:
			return w
	for raw_w in weapons:
		var w: Dictionary = raw_w
		if String(w.get("id", "")) == selector:
			return w
	return {}


func _weapon_reload_sec(weapon: Dictionary) -> float:
	var rpm: float = maxf(0.1, float(weapon.get("rpm", 10.0)))
	return 60.0 / rpm


func _pitch_limits(bp_id: String) -> Vector2:
	if BARREL_PITCH_LIMITS_RAD.has(bp_id):
		return BARREL_PITCH_LIMITS_RAD[bp_id]
	return Vector2(-0.174533, 0.349066)


## Classifies hit face from unit vector pointing from impact back toward attacker in local hull space
## (-Z forward/front, +Z rear, +/-X side, +Y top).
static func _classify_hit_face(to_attacker: Vector3) -> String:
	var ax: float = absf(to_attacker.x)
	var az: float = absf(to_attacker.z)
	if to_attacker.y > 0.0 and to_attacker.y >= ax and to_attacker.y >= az:
		return "top"
	if az >= ax:
		return "front" if to_attacker.z <= 0.0 else "rear"
	return "side"


## Outward surface normal of the struck armor plate in local hull space.
## Front glacis plates tilt backward by GLACIS_SLOPE_DEG so outward normal pitches upward toward +Y.
static func _plate_outward_normal(bp_id: String, face: String, to_attacker: Vector3) -> Vector3:
	if face == "front":
		var slope_rad: float = deg_to_rad(float(GLACIS_SLOPE_DEG.get(bp_id, 0.0)))
		return Vector3(0.0, sin(slope_rad), -cos(slope_rad)).normalized()
	if face == "rear":
		return Vector3(0.0, 0.0, 1.0)
	if face == "top":
		return Vector3(0.0, 1.0, 0.0)
	return Vector3(1.0 if to_attacker.x >= 0.0 else -1.0, 0.0, 0.0)


static func _reject_hit(veh_id: String, reason: String, is_destroyed: bool) -> Dictionary:
	return {
		"ok": false,
		"veh_id": veh_id,
		"face": "",
		"nominal_armor_mm": 0.0,
		"effective_armor_mm": 0.0,
		"angle_deg": 0.0,
		"penetrated": false,
		"damage_applied": 0.0,
		"crit": false,
		"hp_remaining": 0.0,
		"destroyed": is_destroyed,
		"subsystem": "",
		"subsystem_damage": 0.0,
		"reason": reason,
	}


func _deserialize_seats(raw_seats: Variant, bp: Dictionary, destroyed: bool) -> Array[Dictionary]:
	var seats: Array[Dictionary] = _build_empty_seats(bp)
	if destroyed or not (raw_seats is Array):
		return seats
	var src: Array = raw_seats
	var limit: int = mini(seats.size(), src.size())
	for i in range(limit):
		if not (src[i] is Dictionary):
			continue
		var entry: Dictionary = src[i]
		var occ: String = _safe_string(entry.get("occupant_id", ""), "")
		var is_pl: bool = _safe_bool(entry.get("is_player", false), false) if not occ.is_empty() else false
		seats[i]["occupant_id"] = occ
		seats[i]["is_player"] = is_pl
	return seats


func _deserialize_stockpile(raw_sp: Variant, veh_id: String, capacity_slots: int) -> Stockpile:
	var sp := Stockpile.new(veh_id, capacity_slots)
	if not (raw_sp is Dictionary):
		return sp
	var d: Dictionary = raw_sp
	var clean: Dictionary = {
		"owner_id": _safe_string(d.get("owner_id", veh_id), veh_id),
		"capacity_crates": capacity_slots,
		"raw": _sanitize_positive_int_dict(d.get("raw", null)),
		"materials": _sanitize_positive_int_dict(d.get("materials", null)),
		"crates": _sanitize_positive_int_dict(d.get("crates", null)),
		"unboxed": _sanitize_positive_int_dict(d.get("unboxed", null)),
		"standing_orders": _sanitize_orders_dict(d.get("standing_orders", null)),
	}
	sp.deserialize(clean)
	return sp


static func _sanitize_positive_int_dict(raw: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (raw is Dictionary):
		return out
	var d: Dictionary = raw
	for key in d.keys():
		var val: int = _safe_int(d[key], 0)
		if val > 0:
			out[String(key)] = val
	return out


static func _sanitize_orders_dict(raw: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (raw is Dictionary):
		return out
	var d: Dictionary = raw
	for key in d.keys():
		if not (d[key] is Dictionary):
			continue
		var entry: Dictionary = d[key]
		var min_v: int = maxi(0, _safe_int(entry.get("min", 0), 0))
		var tgt_v: int = maxi(min_v, _safe_int(entry.get("target", min_v), min_v))
		if min_v > 0 or tgt_v > 0:
			out[String(key)] = {"min": min_v, "target": tgt_v}
	return out


static func _decode_vec2i(raw: Variant) -> Vector2i:
	if raw is Vector2i:
		return raw
	if raw is Vector2:
		var v: Vector2 = raw
		return Vector2i(_safe_int(v.x, 0), _safe_int(v.y, 0))
	if raw is Array and (raw as Array).size() >= 2:
		var arr: Array = raw
		return Vector2i(_safe_int(arr[0], 0), _safe_int(arr[1], 0))
	if raw is Dictionary:
		var d: Dictionary = raw
		if d.has("q") and d.has("r"):
			return Vector2i(_safe_int(d["q"], 0), _safe_int(d["r"], 0))
		return Vector2i(_safe_int(d.get("x", 0), 0), _safe_int(d.get("y", 0), 0))
	return Vector2i.ZERO


static func _decode_vec3(raw: Variant) -> Vector3:
	if raw is Vector3:
		return raw if _is_finite_vec3(raw) else Vector3.ZERO
	if raw is Array and (raw as Array).size() >= 3:
		var arr: Array = raw
		return Vector3(
			_safe_float(arr[0], 0.0),
			_safe_float(arr[1], 0.0),
			_safe_float(arr[2], 0.0)
		)
	if raw is Dictionary:
		var d: Dictionary = raw
		return Vector3(
			_safe_float(d.get("x", 0.0), 0.0),
			_safe_float(d.get("y", 0.0), 0.0),
			_safe_float(d.get("z", 0.0), 0.0)
		)
	return Vector3.ZERO


static func _is_finite_float(v: float) -> bool:
	return not is_nan(v) and not is_inf(v)


static func _is_finite_vec3(v: Vector3) -> bool:
	return _is_finite_float(v.x) and _is_finite_float(v.y) and _is_finite_float(v.z)


static func _safe_float(val: Variant, fallback: float) -> float:
	if val is float or val is int:
		var f: float = float(val)
		if _is_finite_float(f):
			return f
	return fallback


static func _safe_int(val: Variant, fallback: int) -> int:
	if val is int:
		return val
	if val is float:
		var f: float = val
		if _is_finite_float(f) and f >= -9.0e18 and f <= 9.0e18:
			return int(f)
	return fallback


static func _safe_string(val: Variant, fallback: String) -> String:
	if val is String:
		return val
	if val is StringName:
		return String(val)
	return fallback


static func _safe_bool(val: Variant, fallback: bool) -> bool:
	if val is bool:
		return val
	return fallback
