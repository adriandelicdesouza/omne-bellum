extends Node
## Authoritative sector simulation & persistent 3-tier entity state (D3, D8, D10, D11, D12, D14, D17).
## Pure core layer (D21): never imports UI, Player, HQ, or World scene scripts.

signal possession_changed(previous_id: String, current_id: String)
signal trench_updated(trench_id: String, blueprint: Dictionary)
signal crater_added(crater: Dictionary)
signal intel_updated(contact: Dictionary)
signal logistics_updated()

const HANDOFF_GRACE_SEC: float = 5.0 # D3: 5-second Hold/Resume grace window on exit
const BACKLINE_DEPOT_POS: Vector3 = Vector3(-18.0, 1.1, -6.0)
const FORWARD_DEPOT_POS: Vector3 = Vector3(34.0, 1.1, -6.0)
const TRUCK_YARD_POS: Vector3 = Vector3(14.0, 1.1, -6.0)
const DEPOT_INTERACT_RADIUS_M: float = 8.0
const SPOT_RANGE_M: float = 40.0 # assumption: dense Normandy bocage hedgerow spotting distance without optics
const SHELL_BLAST_SUPPRESS_RADIUS_M: float = 22.0
const TRUCK_SPEED_MPS: float = 7.5

## Persistent entity records keyed by stable EntityID (D10)
var entities: Dictionary = {}
var possessed_entity_id: String = "hq_commander"

## Standing-order logistics policy (D11)
var standing_order_enabled: bool = false
var forward_target_ammo: int = 40
var _attrition_accum_sec: float = 0.0
var _acting_cmd_accum_sec: float = 0.0
var _spotting_accum_sec: float = 0.0

## Trench blueprints & excavation progress (D17)
var trenches: Dictionary = {}

## Persistent artillery craters & in-flight shells (D10, D14, D17)
var craters: Array[Dictionary] = []
var _inflight_shells: Array[Dictionary] = []

## Symmetric fog-of-war delayed intel queue & known contacts (D12)
var _pending_intel: Array[Dictionary] = []
var perceived_contacts: Dictionary = {}

func _ready() -> void:
	reset_vertical_slice_state()

func reset_vertical_slice_state() -> void:
	possessed_entity_id = "hq_commander"
	standing_order_enabled = false
	forward_target_ammo = 40
	_attrition_accum_sec = 0.0
	_acting_cmd_accum_sec = 0.0
	_spotting_accum_sec = 0.0
	trenches.clear()
	craters.clear()
	_inflight_shells.clear()
	_pending_intel.clear()
	perceived_contacts.clear()

	entities = {
		"hq_commander": {
			"id": "hq_commander",
			"display_name": "HQ Commander",
			"role": "Commander",
			"kind": "infantry",
			"faction": "friendly",
			"pos": Vector3(1.5, 1.0, 1.6),
			"yaw_rad": 0.0,
			"controller": "PLAYER",
			"handoff_grace_sec": 0.0,
			"suppression": 0.0,
			"fatigue": 0.05,
			"order": "COMMAND",
			"order_target": Vector3(1.5, 1.0, 1.6)
		},
		"alpha_1_sl": {
			"id": "alpha_1_sl",
			"display_name": "Alpha-1 SL",
			"role": "Squad Leader",
			"kind": "infantry",
			"faction": "friendly",
			"pos": Vector3(43.0, 0.9, -4.0),
			"yaw_rad": -PI * 0.5,
			"controller": "AI",
			"handoff_grace_sec": 0.0,
			"suppression": 0.0,
			"fatigue": 0.12,
			"order": "HOLD",
			"order_target": Vector3(43.0, 0.9, -4.0)
		},
		"alpha_2_mg": {
			"id": "alpha_2_mg",
			"display_name": "Alpha-2 MG",
			"role": "Machine Gunner",
			"kind": "infantry",
			"faction": "friendly",
			"pos": Vector3(43.0, 0.9, 3.0),
			"yaw_rad": -PI * 0.5,
			"controller": "AI",
			"handoff_grace_sec": 0.0,
			"suppression": 0.0,
			"fatigue": 0.15,
			"order": "HOLD",
			"order_target": Vector3(43.0, 0.9, 3.0)
		},
		"logi_truck_1": {
			"id": "logi_truck_1",
			"display_name": "Logi Truck 2.5t",
			"role": "Logistics Driver",
			"kind": "truck",
			"faction": "friendly",
			"pos": TRUCK_YARD_POS,
			"yaw_rad": 0.0,
			"controller": "AI",
			"handoff_grace_sec": 0.0,
			"cargo_crates": 0,
			"cargo_capacity": 10,
			"order": "PARKED",
			"order_target": TRUCK_YARD_POS
		},
		"gun_105mm_1": {
			"id": "gun_105mm_1",
			"display_name": "105mm Howitzer #1",
			"role": "Artillery Gunner",
			"kind": "artillery",
			"faction": "friendly",
			"pos": Vector3(20.0, 0.85, 8.0),
			"yaw_rad": deg_to_rad(85.0),
			"controller": "AI",
			"handoff_grace_sec": 0.0,
			"azimuth_deg": 85.0,
			"range_m": 68.0,
			"breech_loaded": false,
			"shells_fired": 0
		},
		"east_1_scout": {
			"id": "east_1_scout",
			"display_name": "East-1 Scout",
			"role": "Rifleman",
			"kind": "infantry",
			"faction": "enemy",
			"pos": Vector3(88.0, 0.9, 2.0),
			"yaw_rad": PI * 0.5,
			"controller": "AI",
			"handoff_grace_sec": 0.0,
			"suppression": 0.0,
			"fatigue": 0.1,
			"order": "HOLD",
			"order_target": Vector3(88.0, 0.9, 2.0)
		}
	}

func _process(delta: float) -> void:
	var scaled_delta := delta * GameState.time_speed
	if scaled_delta <= 0.0:
		return
	step_simulation(scaled_delta)

## Deterministic simulation step (callable directly in headless unit tests).
func step_simulation(scaled_delta: float) -> void:
	_tick_handoff_grace_and_suppression(scaled_delta)
	_tick_acting_ai_commander(scaled_delta)
	_tick_ai_logistics_truck(scaled_delta)
	_tick_trench_excavation(scaled_delta)
	_tick_inflight_shells(scaled_delta)
	_tick_spotting_and_intel(scaled_delta)
	_tick_frontline_attrition(scaled_delta)

func get_entity(entity_id: String) -> Dictionary:
	return entities.get(entity_id, {})

func is_player_controlling(entity_id: String) -> bool:
	return possessed_entity_id == entity_id

func get_playable_roster() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in ["hq_commander", "alpha_1_sl", "alpha_2_mg", "logi_truck_1", "gun_105mm_1"]:
		if entities.has(id):
			out.append(entities[id])
	return out

## Seamless role swap (D3) + time-speed clamp enforcement via GameState.set_mode (D4).
func swap_to_entity(target_id: String) -> bool:
	if not entities.has(target_id):
		return false
	var target: Dictionary = entities[target_id]
	if target.get("faction") != "friendly":
		return false
	if possessed_entity_id == target_id:
		return true

	var prev_id := possessed_entity_id
	if entities.has(prev_id):
		var prev: Dictionary = entities[prev_id]
		prev["controller"] = "AI"
		prev["handoff_grace_sec"] = 0.0 if prev_id == "hq_commander" else HANDOFF_GRACE_SEC

	possessed_entity_id = target_id
	target["controller"] = "PLAYER"
	target["handoff_grace_sec"] = 0.0

	if target_id == "hq_commander":
		GameState.set_mode(GameState.Mode.HQ_ON_FOOT)
	else:
		GameState.set_mode(GameState.Mode.FIELD_PERSONA)

	possession_changed.emit(prev_id, target_id)
	return true

func return_to_hq() -> bool:
	return swap_to_entity("hq_commander")

func sync_entity_transform(entity_id: String, world_pos: Vector3, yaw_rad: float) -> void:
	if not entities.has(entity_id):
		return
	var ent: Dictionary = entities[entity_id]
	ent["pos"] = world_pos
	ent["yaw_rad"] = yaw_rad

func set_standing_logistics_order(enabled: bool, target_ammo: int = 40) -> void:
	standing_order_enabled = enabled
	forward_target_ammo = maxi(5, target_ammo)
	if enabled:
		GameState.post_radio(
			"Quartermaster",
			"Standing order active: maintaining Forward Depot at %d ammo crates." % forward_target_ammo,
			"LOGI",
			"B3"
		)
	logistics_updated.emit()

## Manual or AI truck crate transfer at Backline or Forward Depot (D11).
func transfer_truck_cargo(entity_id: String = "logi_truck_1") -> String:
	if not entities.has(entity_id):
		return "No logistics truck found."
	var truck: Dictionary = entities[entity_id]
	var pos: Vector3 = truck["pos"]
	var cargo: int = int(truck.get("cargo_crates", 0))
	var cap: int = int(truck.get("cargo_capacity", 10))

	if pos.distance_to(BACKLINE_DEPOT_POS) <= DEPOT_INTERACT_RADIUS_M:
		var space := cap - cargo
		if space <= 0:
			return "Truck bed full (%d/%d crates)." % [cargo, cap]
		var take := mini(space, GameState.backline_ammo_crates)
		if take <= 0:
			return "Backline Depot has no ammo crates remaining."
		GameState.backline_ammo_crates -= take
		truck["cargo_crates"] = cargo + take
		logistics_updated.emit()
		return "Loaded %d ammo crates (%d/%d on truck)." % [take, int(truck["cargo_crates"]), cap]

	if pos.distance_to(FORWARD_DEPOT_POS) <= DEPOT_INTERACT_RADIUS_M:
		if cargo <= 0:
			return "Truck bed empty — load crates at Backline Depot (-18m West)."
		GameState.forward_ammo_crates += cargo
		truck["cargo_crates"] = 0
		GameState.post_radio(
			"Forward Depot",
			"Delivered %d ammo crates. Forward stock now %d crates." % [cargo, GameState.forward_ammo_crates],
			"LOGI",
			"B3"
		)
		logistics_updated.emit()
		return "Unloaded %d crates at Forward Depot (stock: %d)." % [cargo, GameState.forward_ammo_crates]

	var d_back := pos.distance_to(BACKLINE_DEPOT_POS)
	var d_fwd := pos.distance_to(FORWARD_DEPOT_POS)
	return "Too far from depots (Backline %.0fm | Forward %.0fm)." % [d_back, d_fwd]

## Place a trench blueprint at one of the sector ridge slots (D17).
func place_trench_blueprint(trench_id: String, label: String, center_pos: Vector3, length_m: float = 10.0) -> Dictionary:
	if trenches.has(trench_id):
		return trenches[trench_id]
	var bp := {
		"id": trench_id,
		"label": label,
		"center": Vector3(center_pos.x, 0.0, center_pos.z),
		"length_m": length_m,
		"progress": 0.0,
		"excavated": false
	}
	trenches[trench_id] = bp
	GameState.post_radio("Command", "Trench blueprint marked: %s." % label, "ORDER", "C4")
	trench_updated.emit(trench_id, bp)
	return bp

func get_active_unexcavated_trench() -> Dictionary:
	for tid in trenches.keys():
		var bp: Dictionary = trenches[tid]
		if not bool(bp.get("excavated", false)):
			return bp
	return {}

## Tactile 105mm artillery controls (D14, D17).
func adjust_gun_aim(delta_azimuth_deg: float, delta_range_m: float, gun_id: String = "gun_105mm_1") -> void:
	if not entities.has(gun_id):
		return
	var gun: Dictionary = entities[gun_id]
	gun["azimuth_deg"] = fposmod(float(gun.get("azimuth_deg", 85.0)) + delta_azimuth_deg, 360.0)
	gun["range_m"] = clampf(float(gun.get("range_m", 68.0)) + delta_range_m, 35.0, 900.0)
	gun["yaw_rad"] = deg_to_rad(float(gun["azimuth_deg"]))

func compute_gun_impact_point(gun_id: String = "gun_105mm_1") -> Vector3:
	var gun: Dictionary = entities.get(gun_id, {})
	var origin: Vector3 = gun.get("pos", Vector3(20.0, 0.85, 8.0))
	var az_rad := deg_to_rad(float(gun.get("azimuth_deg", 85.0)))
	var rng := float(gun.get("range_m", 68.0))
	# Compass bearing: 0 deg = North (-Z), 90 deg = East (+X), 180 deg = South (+Z)
	var dir := Vector3(sin(az_rad), 0.0, -cos(az_rad))
	return Vector3(origin.x + dir.x * rng, 0.0, origin.z + dir.z * rng)

func load_gun_shell(gun_id: String = "gun_105mm_1") -> String:
	if not entities.has(gun_id):
		return "Artillery piece unavailable."
	var gun: Dictionary = entities[gun_id]
	if bool(gun.get("breech_loaded", false)):
		return "105mm breech already loaded."
	if GameState.artillery_shell_crates <= 0:
		return "No 105mm shells remaining at gun pit."
	GameState.artillery_shell_crates -= 1
	gun["breech_loaded"] = true
	logistics_updated.emit()
	return "Loaded 105mm HE shell (%d shells left)." % GameState.artillery_shell_crates

func fire_gun(gun_id: String = "gun_105mm_1") -> String:
	if not entities.has(gun_id):
		return "Artillery piece unavailable."
	var gun: Dictionary = entities[gun_id]
	if not bool(gun.get("breech_loaded", false)):
		return "Breech empty — press [R] to load a 105mm shell."

	gun["breech_loaded"] = false
	gun["shells_fired"] = int(gun.get("shells_fired", 0)) + 1
	var gun_pos: Vector3 = gun["pos"]
	var impact_pos := compute_gun_impact_point(gun_id)
	var rng := float(gun.get("range_m", 68.0))
	# assumption: low-charge 105mm howitzer horizontal time-of-flight ~180 m/s
	var flight_sec := clampf(rng / 180.0, 1.1, 7.5)

	AudioAcoustics.queue_world_sound("105mm_muzzle", gun_pos, 1.0)
	_inflight_shells.append({
		"impact_pos": impact_pos,
		"flight_remaining": flight_sec,
		"azimuth_deg": float(gun.get("azimuth_deg", 85.0)),
		"range_m": rng
	})
	return "105mm fired (Az %03.0f° | Range %.0fm | TOF %.1fs)." % [
		float(gun["azimuth_deg"]),
		rng,
		flight_sec
	]

func _tick_handoff_grace_and_suppression(scaled_delta: float) -> void:
	for ent in entities.values():
		var grace := float(ent.get("handoff_grace_sec", 0.0))
		if grace > 0.0:
			ent["handoff_grace_sec"] = maxf(0.0, grace - scaled_delta)
		var supp := float(ent.get("suppression", 0.0))
		if supp > 0.0:
			ent["suppression"] = maxf(0.0, supp - scaled_delta * 0.12)

func _tick_acting_ai_commander(scaled_delta: float) -> void:
	# D3: When player leaves HQ, Acting AI Commander maintains routine supply within policy
	# and never erases drawn trench blueprints.
	if possessed_entity_id == "hq_commander":
		return
	_acting_cmd_accum_sec += scaled_delta
	if _acting_cmd_accum_sec < 8.0:
		return
	_acting_cmd_accum_sec = 0.0
	if not standing_order_enabled and GameState.forward_ammo_crates < 15 and GameState.backline_ammo_crates > 0:
		set_standing_logistics_order(true, 40)

func _tick_ai_logistics_truck(scaled_delta: float) -> void:
	if not entities.has("logi_truck_1"):
		return
	var truck: Dictionary = entities["logi_truck_1"]
	if truck.get("controller") != "AI":
		return
	if float(truck.get("handoff_grace_sec", 0.0)) > 0.0:
		truck["order"] = "HOLD_GRACE"
		return

	var cargo := int(truck.get("cargo_crates", 0))
	var needs_haul := standing_order_enabled and GameState.forward_ammo_crates < forward_target_ammo
	var dest := TRUCK_YARD_POS
	if cargo > 0:
		dest = FORWARD_DEPOT_POS
		truck["order"] = "HAUL_FORWARD"
	elif needs_haul and GameState.backline_ammo_crates > 0:
		dest = BACKLINE_DEPOT_POS
		truck["order"] = "FETCH_BACKLINE"
	else:
		truck["order"] = "PARKED"

	truck["order_target"] = dest
	var pos: Vector3 = truck["pos"]
	var to_dest := Vector3(dest.x - pos.x, 0.0, dest.z - pos.z)
	var dist := to_dest.length()
	if dist > 1.2:
		var dir := to_dest / dist
		truck["pos"] = pos + dir * minf(dist, TRUCK_SPEED_MPS * scaled_delta)
		truck["yaw_rad"] = atan2(dir.x, -dir.z)
	else:
		if truck["order"] == "FETCH_BACKLINE" or truck["order"] == "HAUL_FORWARD":
			transfer_truck_cargo("logi_truck_1")

func _tick_trench_excavation(scaled_delta: float) -> void:
	var bp := get_active_unexcavated_trench()
	if bp.is_empty():
		return
	var center: Vector3 = bp["center"]
	var diggers := 0
	for id in ["alpha_1_sl", "alpha_2_mg"]:
		var ent: Dictionary = entities.get(id, {})
		if ent.is_empty():
			continue
		var p: Vector3 = ent["pos"]
		if Vector2(p.x, p.z).distance_to(Vector2(center.x, center.z)) <= 7.5:
			diggers += 1
	if diggers <= 0:
		return

	bp["progress"] = clampf(float(bp["progress"]) + 0.08 * float(diggers) * scaled_delta, 0.0, 1.0)
	var tid: String = bp["id"]
	if float(bp["progress"]) >= 1.0 and not bool(bp["excavated"]):
		bp["excavated"] = true
		GameState.post_radio(
			"Alpha-1 (Ridge)",
			"%s excavated and revetted with timber." % String(bp["label"]),
			"SITREP",
			"C4"
		)
	trench_updated.emit(tid, bp)

func _tick_inflight_shells(scaled_delta: float) -> void:
	if _inflight_shells.is_empty():
		return
	var remaining: Array[Dictionary] = []
	for sh in _inflight_shells:
		sh["flight_remaining"] = float(sh["flight_remaining"]) - scaled_delta
		if float(sh["flight_remaining"]) <= 0.0:
			_resolve_shell_impact(sh)
		else:
			remaining.append(sh)
	_inflight_shells = remaining

func _resolve_shell_impact(shell: Dictionary) -> void:
	var impact_pos: Vector3 = shell["impact_pos"]
	var crater := {
		"pos": impact_pos,
		"radius_m": 2.4,
		"sim_time": GameState.sim_seconds
	}
	craters.append(crater)
	crater_added.emit(crater)

	# D14: Speed-of-sound propagation back to listener
	AudioAcoustics.queue_world_sound("105mm_impact", impact_pos, 1.0)

	# Suppress nearby units
	for ent in entities.values():
		var ep: Vector3 = ent.get("pos", Vector3.ZERO)
		if Vector2(ep.x, ep.z).distance_to(Vector2(impact_pos.x, impact_pos.z)) <= SHELL_BLAST_SUPPRESS_RADIUS_M:
			ent["suppression"] = 1.0

	# Queue comms-delayed observer correction if any friendly infantry can observe impact (D12)
	for fid in ["alpha_1_sl", "alpha_2_mg"]:
		var fent: Dictionary = entities.get(fid, {})
		var fp: Vector3 = fent.get("pos", Vector3.ZERO)
		if fp.distance_to(impact_pos) <= 95.0:
			GameState.post_radio(
				"Alpha-1 FO",
				"105mm splash observed at (%.0fm E, %.0fm S). Crater confirmed." % [impact_pos.x, impact_pos.z],
				"FIRE",
				"C4"
			)
			break

func _tick_spotting_and_intel(scaled_delta: float) -> void:
	# Deliver matured intel reports after era comms latency (D12)
	if not _pending_intel.is_empty():
		var still_waiting: Array[Dictionary] = []
		for rep in _pending_intel:
			rep["deliver_in_sec"] = float(rep["deliver_in_sec"]) - scaled_delta
			if float(rep["deliver_in_sec"]) <= 0.0:
				var cid: String = rep["entity_id"]
				perceived_contacts[cid] = rep
				intel_updated.emit(rep)
			else:
				still_waiting.append(rep)
		_pending_intel = still_waiting

	_spotting_accum_sec += scaled_delta
	if _spotting_accum_sec < 1.0:
		return
	_spotting_accum_sec = 0.0

	var latency := EraLoader.get_comms_latency_sec()
	for enemy in entities.values():
		if enemy.get("faction") != "enemy":
			continue
		var eid: String = enemy["id"]
		var epos: Vector3 = enemy["pos"]
		for friend_ent in entities.values():
			if friend_ent.get("faction") != "friendly" or friend_ent.get("kind") != "infantry":
				continue
			if String(friend_ent.get("id")) == "hq_commander" and GameState.is_inside_hq:
				continue
			var fpos: Vector3 = friend_ent["pos"]
			if fpos.distance_to(epos) <= SPOT_RANGE_M:
				_queue_intel_observation(eid, String(enemy["display_name"]), epos, String(friend_ent["display_name"]), latency)
				break

func _queue_intel_observation(enemy_id: String, enemy_name: String, pos: Vector3, spotter: String, latency_sec: float) -> void:
	for existing in _pending_intel:
		if existing.get("entity_id") == enemy_id:
			return
	_pending_intel.append({
		"entity_id": enemy_id,
		"display_name": enemy_name,
		"reported_pos": pos,
		"spotter": spotter,
		"reported_clock": GameState.get_formatted_clock(),
		"deliver_in_sec": maxf(0.0, latency_sec)
	})

func _tick_frontline_attrition(scaled_delta: float) -> void:
	# Ongoing skirmish ammo consumption scales cleanly during Map Table / Bunk fast-forward (D4, D11).
	_attrition_accum_sec += scaled_delta
	if _attrition_accum_sec < 45.0:
		return
	_attrition_accum_sec -= 45.0
	if GameState.forward_ammo_crates > 0:
		GameState.forward_ammo_crates -= 1
		logistics_updated.emit()
		if GameState.forward_ammo_crates == 4:
			GameState.post_radio(
				"Alpha-1 (Ridge)",
				"Forward ammo down to 4 crates — requesting resupply truck.",
				"LOGI",
				"B3"
			)
