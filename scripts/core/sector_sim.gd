extends Node
## Authoritative sector simulation & persistent 3-tier entity state (D3, D8, D10, D11, D12, D14, D17).
## Pure core layer (D21): never imports UI, Player, HQ, or World scene scripts.
## Infantry stepping lives in InfantrySim, ground in SectorTerrain, fire maths in CombatModel.

signal possession_changed(previous_id: String, current_id: String)
signal trench_updated(trench_id: String, blueprint: Dictionary)
signal crater_added(crater: Dictionary)
signal intel_updated(contact: Dictionary)
signal logistics_updated()
## AI brains plan on this signal, so they run at the simulation's pace, asleep or awake.
signal sim_stepped(dt: float)
signal sector_reset()
signal shot_fired(shot: Dictionary)
signal bullet_impact(pos: Vector3, kind: String)
signal shell_fired(shell: Dictionary)
signal shell_incoming(shell: Dictionary)
signal explosion(blast: Dictionary)
signal smoke_added(smoke: Dictionary)
signal soldier_hit(id: String, amount: float)
signal soldier_down(id: String, dead: bool)
signal soldier_joined(id: String)
signal player_fell(id: String, text: String)
signal support_requested(request: Dictionary)
signal squad_order_changed(squad_id: String)
signal sector_decided(result: String, reason: String)

const HANDOFF_GRACE_SEC: float = 5.0 # D3: 5-second Hold/Resume grace window on exit
const BACKLINE_DEPOT_POS: Vector3 = Vector3(SectorLayout.BACKLINE_DEPOT.x, 0.0, SectorLayout.BACKLINE_DEPOT.y)
const FORWARD_DEPOT_POS: Vector3 = Vector3(SectorLayout.FORWARD_DEPOT.x, 0.0, SectorLayout.FORWARD_DEPOT.y)
const TRUCK_YARD_POS: Vector3 = Vector3(SectorLayout.TRUCK_YARD.x, 0.0, SectorLayout.TRUCK_YARD.y)
# assumption: distances, times and stocks below without a D-number are gameplay tuning values
const DEPOT_INTERACT_RADIUS_M: float = 14.0
const SHELL_BLAST_SUPPRESS_RADIUS_M: float = 22.0
const TRUCK_SPEED_MPS: float = 7.5
const INFANTRY_SPEED_MPS: float = 2.6 # assumption: cautious jog with full kit over muddy farmland
const ORDER_ARRIVE_RADIUS_M: float = 0.35
const SUPPRESSED_THRESHOLD: float = 0.35 # assumption: suppression level that pins infantry in place
const REST_STEP_SEC: float = 5.0 # D10: upper bound of the 1-5 s Tier 2 tick
const DIG_MPS_PER_MAN: float = 0.02 # assumption: hasty trench, sped up about 10x to suit the 15x clock
const DIG_REACH_M: float = 3.0
const TRENCH_MAX_M: float = 36.0
const GUN_MIN_RANGE_M: float = 35.0
const GUN_MAX_RANGE_M: float = 900.0
# assumption: which point the crew registered on. It must never be derived from an enemy position,
# or the gun itself leaks unspotted intel (D12).
# The battery is registered on the bend of the main road at (440, 0), in the open ground between
# the lines: offset (412, -38) from the pit, so atan2(412, 38) = 84.7 deg and hypot = 413.7 m.
const GUN_REGISTRATION_AZIMUTH_DEG: float = 84.7
const GUN_REGISTRATION_RANGE_M: float = 414.0
const MISSION_ROUNDS: int = 3
const MISSION_INTERVAL_SEC: float = 9.0
const MISSION_SPREAD_M: float = 11.0 # assumption: battery dispersion after the first round
const MORTAR_FLIGHT_SEC: float = 9.0
const MORTAR_SCALE: float = 0.55 # assumption: 81 mm bomb danger area relative to 105 mm HE
const MORTAR_SPREAD_M: float = 20.0
const OBSERVE_SPLASH_M: float = 330.0
const SMOKE_SEC: float = 45.0
const CONTACT_MEMORY_CLOCK_SEC: float = 3600.0 * 1.5
const CAPTURE_SEC: float = 40.0
const START_RESERVES: Dictionary = {"friendly": 10, "enemy": 12}
const START_MORTAR_BOMBS: int = 36
const ENEMY_START_CRATES: Vector2i = Vector2i(60, 12) # rear and forward, the same as the player's
const ENEMY_CONVOY_SEC: float = 240.0 # assumption: round trip of the enemy's own supply lorry
const ENEMY_CONVOY_CRATES: int = 10
const GUN_SLEW_DEG_SEC: float = 9.0 # assumption: speed of a crew working the hand wheels
const GUN_SLEW_RANGE_MPS: float = 60.0
const CORRECTION_REACH_M: float = 250.0

## Persistent entity records keyed by stable EntityID (D10)
var entities: Dictionary = {}
var squads: Dictionary = {}
var possessed_entity_id: String = "hq_commander"
var terrain: SectorTerrain
var infantry: InfantrySim
var sector_time: float = 0.0
## True while sleeping. Nobody is watching, so shots and blasts are simulated but not announced.
var resting: bool = false

## Standing-order logistics policy (D11)
var standing_order_enabled: bool = false
var forward_target_ammo: int = 40
var _attrition_accum_sec: float = 0.0
var _acting_cmd_accum_sec: float = 0.0

## Trench blueprints & excavation progress (D17)
var trenches: Dictionary = {}

## Persistent artillery craters & in-flight shells (D10, D14, D17)
var craters: Array[Dictionary] = []
var smokes: Array[Dictionary] = []
var _inflight_shells: Array[Dictionary] = []
var _fire_missions: Array[Dictionary] = []
## Reported misses of the last shells, in metres long and right of the target, for the plotting board.
var fall_of_shot: Array[Dictionary] = []
var enemy_mortar_bombs: int = START_MORTAR_BOMBS
var enemy_rear_crates: int = ENEMY_START_CRATES.x
var enemy_forward_crates: int = ENEMY_START_CRATES.y
var _enemy_convoy_accum: float = 0.0

## Symmetric fog-of-war (D12): each side knows only what its own men reported, after comms latency.
var perceived_contacts: Dictionary = {}
var enemy_perceived_contacts: Dictionary = {}
var squad_reports: Dictionary = {}
var _pending_intel: Array[Dictionary] = []
var _pending_reports: Array[Dictionary] = []
var _pending_orders: Array[Dictionary] = []

## Radio Desk queue
var support_requests: Array[Dictionary] = []
var _next_request_id: int = 1

## Objective and exhaustion (D7)
var reserves: Dictionary = {}
var losses: Dictionary = {}
var village_hold_sec: float = 0.0
var hq_threat_sec: float = 0.0
var sector_result: String = ""
var sector_reason: String = ""

func _ready() -> void:
	reset_vertical_slice_state()

func reset_vertical_slice_state() -> void:
	terrain = SectorTerrain.shared()
	terrain.clear_works()
	infantry = InfantrySim.new(self)
	possessed_entity_id = "hq_commander"
	sector_time = 0.0
	resting = false
	standing_order_enabled = false
	forward_target_ammo = 40
	_attrition_accum_sec = 0.0
	_acting_cmd_accum_sec = 0.0
	trenches.clear()
	craters.clear()
	smokes.clear()
	_inflight_shells.clear()
	_fire_missions.clear()
	fall_of_shot.clear()
	enemy_mortar_bombs = START_MORTAR_BOMBS
	enemy_rear_crates = ENEMY_START_CRATES.x
	enemy_forward_crates = ENEMY_START_CRATES.y
	_enemy_convoy_accum = 0.0
	_pending_intel.clear()
	_pending_reports.clear()
	_pending_orders.clear()
	perceived_contacts.clear()
	enemy_perceived_contacts.clear()
	squad_reports.clear()
	support_requests.clear()
	reserves = START_RESERVES.duplicate()
	losses = {"friendly": 0, "enemy": 0}
	village_hold_sec = 0.0
	hq_threat_sec = 0.0
	sector_result = ""
	sector_reason = ""
	entities = {}
	squads = {}

	var commander := infantry.make_soldier("hq_commander", "", "friendly", "Commander", "HQ Commander", Vector2(1.5, 1.6))
	commander["controller"] = "PLAYER"
	commander["order"] = "COMMAND"
	commander["yaw_rad"] = 0.0
	commander["stance"] = 0
	entities["hq_commander"] = commander
	entities["logi_truck_1"] = {
		"id": "logi_truck_1",
		"display_name": "Logi Truck 2.5t",
		"role": "Logistics Driver",
		"kind": "truck",
		"faction": "friendly",
		"pos": Vector3(TRUCK_YARD_POS.x, terrain.height_at(TRUCK_YARD_POS.x, TRUCK_YARD_POS.z), TRUCK_YARD_POS.z),
		"yaw_rad": -PI * 0.5,
		"controller": "AI",
		"handoff_grace_sec": 0.0,
		"cargo_crates": 0,
		"cargo_capacity": 10,
		"order": "PARKED",
		"order_target": TRUCK_YARD_POS
	}
	entities["gun_105mm_1"] = {
		"id": "gun_105mm_1",
		"display_name": "105mm Howitzer #1",
		"role": "Artillery Gunner",
		"kind": "artillery",
		"faction": "friendly",
		"pos": Vector3(SectorLayout.GUN_PIT.x, terrain.height_at(SectorLayout.GUN_PIT.x, SectorLayout.GUN_PIT.y), SectorLayout.GUN_PIT.y),
		"yaw_rad": -deg_to_rad(GUN_REGISTRATION_AZIMUTH_DEG),
		"controller": "AI",
		"handoff_grace_sec": 0.0,
		"azimuth_deg": GUN_REGISTRATION_AZIMUTH_DEG,
		"range_m": GUN_REGISTRATION_RANGE_M,
		"elevation_mil": Ballistics.elevation_for(GUN_REGISTRATION_RANGE_M, 1),
		"charge": 1,
		"breech_loaded": false,
		"shells_fired": 0
	}
	_add_squad("alpha", "Alpha", "friendly", SectorLayout.ALPHA_START)
	_add_squad("bravo", "Bravo", "friendly", SectorLayout.BRAVO_START)
	_add_squad("east_1", "East-1", "enemy", SectorLayout.EAST_1_START)
	_add_squad("east_2", "East-2", "enemy", SectorLayout.EAST_2_START)
	sector_reset.emit()

func _add_squad(squad_id: String, squad_name: String, faction: String, at: Vector2) -> void:
	squads[squad_id] = {
		"id": squad_id, "name": squad_name, "faction": faction, "order": "HOLD", "target": at,
		"facing": Vector2.RIGHT if faction == "friendly" else Vector2.LEFT,
		"cache_rounds": 260, "smoke": 2, "next_number": InfantrySim.SQUAD_SIZE, "ammo_warned": false
	}
	var roles := [
		["sl", "Squad Leader"], ["mg", "Machine Gunner"], ["medic", "Medic"],
		["scout" if faction == "enemy" else "eng", "Rifleman" if faction == "enemy" else "Engineer"],
		["rfl", "Rifleman"], ["rfl", "Rifleman"]
	]
	for i in range(roles.size()):
		var id := "%s_%d_%s" % [squad_id, i + 1, roles[i][0]]
		var role: String = roles[i][1]
		entities[id] = infantry.make_soldier(id, squad_id, faction, role, "%s-%d %s" % [squad_name, i + 1, role], at)
	assign_slots(squads[squad_id])
	for ent in get_squad_members(squad_id):
		ent["pos"] = ent["order_target"]

## Starts the sector again from the opening situation, stocks included.
func start_new_sector() -> void:
	GameState.reset_stocks()
	reset_vertical_slice_state()
	GameState.set_mode(GameState.Mode.HQ_ON_FOOT)
	possession_changed.emit("", "hq_commander")

func _process(delta: float) -> void:
	var scaled_delta := delta * GameState.time_speed
	if scaled_delta <= 0.0 or not sector_result.is_empty():
		return
	step_simulation(scaled_delta)

## Deterministic simulation step (callable directly in headless unit tests).
func step_simulation(scaled_delta: float) -> void:
	sector_time += scaled_delta
	_tick_handoff_grace_and_suppression(scaled_delta)
	_tick_acting_ai_commander(scaled_delta)
	_tick_ai_logistics_truck(scaled_delta)
	_tick_pending_orders(scaled_delta)
	_tick_gun_crew(scaled_delta)
	sim_stepped.emit(scaled_delta)
	infantry.tick_orders_and_movement(scaled_delta)
	_tick_trench_excavation(scaled_delta)
	_tick_pending_reports(scaled_delta) # before shells land, so a new report waits its full latency
	_tick_fire_missions(scaled_delta)
	_tick_inflight_shells(scaled_delta)
	infantry.tick_projectiles(scaled_delta)
	infantry.tick_fire(scaled_delta)
	_tick_pending_intel(scaled_delta)
	infantry.tick_cover_and_spotting(scaled_delta)
	infantry.tick_squads(scaled_delta)
	_tick_requests_and_smoke(scaled_delta)
	_tick_enemy_supply(scaled_delta)
	_tick_frontline_attrition(scaled_delta)
	_tick_objective(scaled_delta)

## Sleep / rest fast-forward (D4). Advances the campaign clock and the whole sector together in
## Tier 2 sized steps. Refused outside the Map Table or Bunk.
func advance_rest(clock_hours: float) -> bool:
	if clock_hours <= 0.0 or not GameState.can_adjust_time_speed():
		return false
	resting = true
	var remaining_sec := clock_hours * 3600.0 / GameState.CLOCK_SEC_PER_SECTOR_SEC
	while remaining_sec > 0.0:
		var step := minf(REST_STEP_SEC, remaining_sec)
		remaining_sec -= step
		GameState.sim_seconds += step * GameState.CLOCK_SEC_PER_SECTOR_SEC
		step_simulation(step)
	resting = false
	return true

## Godot yaw that points a node's -Z forward axis along a world direction.
func yaw_from_direction(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)

func get_entity(entity_id: String) -> Dictionary:
	return entities.get(entity_id, {})

func is_player_controlling(entity_id: String) -> bool:
	return possessed_entity_id == entity_id

func get_playable_roster() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ent in entities.values():
		if ent["faction"] == "friendly" and ent.get("status", "ok") == "ok":
			out.append(ent)
	return out

func get_squad_members(squad_id: String, only_fit: bool = true) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if squad_id.is_empty():
		return out
	for ent in entities.values():
		if ent.get("squad", "") == squad_id and (not only_fit or ent["status"] == "ok"):
			out.append(ent)
	return out

## The man in charge right now. When a squad leader falls, the next fit man takes over.
func get_squad_leader(squad_id: String) -> Dictionary:
	var members := get_squad_members(squad_id)
	for ent in members:
		if ent["role"] == "Squad Leader":
			return ent
	if members.is_empty():
		return {}
	members[0]["role"] = "Squad Leader"
	return members[0]

## Where the squad keeps its ammunition: just behind the line it was told to hold.
func cache_position(squad_id: String) -> Vector2:
	var squad: Dictionary = squads[squad_id]
	return squad["target"] - (squad["facing"] as Vector2) * 2.5

func count_fit(faction: String) -> int:
	var n := 0
	for ent in entities.values():
		if ent.get("kind") == "infantry" and ent["faction"] == faction and ent["status"] == "ok" and ent["id"] != "hq_commander":
			n += 1
	return n

func squad_center(squad_id: String) -> Vector2:
	var sum := Vector2.ZERO
	var members := get_squad_members(squad_id)
	for ent in members:
		sum += Vector2(ent["pos"].x, ent["pos"].z)
	return sum / members.size() if not members.is_empty() else squads[squad_id]["target"]

## Seamless role swap (D3) + time-speed clamp enforcement via GameState.set_mode (D4).
func swap_to_entity(target_id: String) -> bool:
	if not entities.has(target_id):
		return false
	var target: Dictionary = entities[target_id]
	if target.get("faction") != "friendly" or target.get("status", "ok") != "ok":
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
	if target["kind"] == "infantry":
		target["activity"] = {}
		target.erase("move_to")
		target["fire_target"] = ""

	if target_id == "hq_commander":
		GameState.set_mode(GameState.Mode.HQ_ON_FOOT)
	else:
		GameState.set_mode(GameState.Mode.FIELD_PERSONA)

	possession_changed.emit(prev_id, target_id)
	return true

func return_to_hq() -> bool:
	return swap_to_entity("hq_commander")

# ------------------------------------------------------------------ squad orders

## Sends an order to a squad. From HQ it travels at era comms latency, on both sides (D12).
func issue_squad_order(squad_id: String, order: String, target: Vector2, by_voice: bool = false) -> void:
	if not squads.has(squad_id):
		return
	for i in range(_pending_orders.size() - 1, -1, -1):
		if _pending_orders[i]["squad"] == squad_id:
			_pending_orders.remove_at(i)
	if by_voice:
		_apply_order(squad_id, order, target)
		return
	_pending_orders.append({"squad": squad_id, "order": order, "target": target, "deliver_in_sec": EraLoader.get_comms_latency_sec()})
	if squads[squad_id]["faction"] == "friendly":
		GameState.post_radio("Command", "%s, %s at %s." % [squads[squad_id]["name"], ORDER_WORDS.get(order, order.to_lower()), SectorLayout.grid_ref(target)], "ORDER", SectorLayout.grid_ref(target))

const ORDER_WORDS: Dictionary = {"HOLD": "hold", "ADVANCE": "attack", "FALLBACK": "pull back and hold", "EXCAVATE": "dig in", "FOLLOW": "follow me"}

## Keeps a squad in a loose wedge behind its leader while he moves.
func update_follow(squad: Dictionary) -> void:
	var leader := get_squad_leader(squad["id"])
	if leader.is_empty():
		return
	var at := Vector2(leader["pos"].x, leader["pos"].z)
	var yaw := float(leader["yaw_rad"])
	var ahead := Vector2(-sin(yaw), -cos(yaw))
	squad["target"] = at
	var i := 0
	for ent in get_squad_members(squad["id"]):
		if ent["id"] == leader["id"]:
			continue
		var side := 1.0 if i % 2 == 0 else -1.0
		var rank := float(i / 2 + 1)
		ent["order_target"] = infantry.ground_pos(at - ahead * rank * 3.5 + ahead.orthogonal() * side * rank * 3.5)
		i += 1

## Nobody has reported or seen an enemy close to this man lately.
func in_quiet(ent: Dictionary) -> bool:
	if not (ent["visible"] as Array).is_empty():
		return false
	return absf(float(ent["pos"].x)) < 280.0 or squads.get(ent["squad"], {}).get("order", "") == "FOLLOW"

## Shouted by the squad leader on the spot: everyone fires on a place for a while.
func order_suppress(squad_id: String, point: Vector2, seconds: float = 25.0) -> void:
	squads[squad_id]["suppress_point"] = point
	squads[squad_id]["suppress_until"] = sector_time + seconds
	squads[squad_id]["hold_fire"] = false

func toggle_hold_fire(squad_id: String) -> bool:
	var squad: Dictionary = squads[squad_id]
	squad["hold_fire"] = not bool(squad.get("hold_fire", false))
	squad["suppress_until"] = 0.0
	return squad["hold_fire"]

func get_pending_order(squad_id: String) -> Dictionary:
	for o in _pending_orders:
		if o["squad"] == squad_id:
			return o
	return {}

func _tick_pending_orders(scaled_delta: float) -> void:
	if _pending_orders.is_empty():
		return
	var waiting: Array[Dictionary] = []
	for o in _pending_orders:
		o["deliver_in_sec"] = float(o["deliver_in_sec"]) - scaled_delta
		if float(o["deliver_in_sec"]) > 0.0:
			waiting.append(o)
		else:
			_apply_order(o["squad"], o["order"], o["target"])
			var squad: Dictionary = squads[o["squad"]]
			if squad["faction"] == "friendly" and not get_squad_members(o["squad"]).is_empty():
				GameState.post_radio(squad["name"], "Order received. Moving to %s." % SectorLayout.grid_ref(o["target"]), "SITREP", SectorLayout.grid_ref(o["target"]))
	_pending_orders = waiting

func _apply_order(squad_id: String, order: String, target: Vector2) -> void:
	var squad: Dictionary = squads[squad_id]
	squad["order"] = order
	squad["target"] = target
	assign_slots(squad)
	squad_order_changed.emit(squad_id)

## Gives each man a covered spot along the squad's front, or a stretch of trench to dig.
func assign_slots(squad: Dictionary) -> void:
	var members := get_squad_members(squad["id"])
	var center: Vector2 = squad["target"]
	var contacts: Dictionary = perceived_contacts if squad["faction"] == "friendly" else enemy_perceived_contacts
	var facing := Vector2.RIGHT if squad["faction"] == "friendly" else Vector2.LEFT
	var nearest := 260.0
	for rep in contacts.values():
		var off := Vector2(rep["reported_pos"].x, rep["reported_pos"].z) - center
		if off.length() < nearest and off.length() > 5.0:
			nearest = off.length()
			facing = off.normalized()
	squad["facing"] = facing
	var trench := _trench_near(center, 14.0)
	var across := facing.orthogonal()
	var taken: Array[Vector2] = []
	for i in range(members.size()):
		var slot: Vector2
		if not trench.is_empty():
			var a: Vector2 = trench["a"]
			var b: Vector2 = trench["b"]
			slot = a.lerp(b, (i + 0.5) / members.size())
		else:
			slot = terrain.find_cover(center + across * (i - (members.size() - 1) * 0.5) * 6.0, facing)
			for other in taken:
				if slot.distance_to(other) < 2.0:
					slot += across * 3.0
		taken.append(slot)
		members[i]["order"] = squad["order"]
		members[i]["order_target"] = infantry.ground_pos(slot)

# ------------------------------------------------------------------ contacts and squad reports

## Called when a soldier sees an enemy. His side's HQ learns about it only after comms latency.
func report_contact(spotter: Dictionary, seen: Dictionary) -> void:
	_queue_intel_observation(seen["id"], seen["display_name"], seen["pos"], spotter["display_name"], EraLoader.get_comms_latency_sec(), spotter["faction"])

func _queue_intel_observation(enemy_id: String, enemy_name: String, pos: Vector3, spotter: String, latency_sec: float, for_faction: String = "friendly") -> void:
	for existing in _pending_intel:
		if existing["entity_id"] == enemy_id and existing["for_faction"] == for_faction:
			return
	_pending_intel.append({
		"entity_id": enemy_id,
		"for_faction": for_faction,
		"display_name": enemy_name,
		"reported_pos": pos,
		"spotter": spotter,
		"reported_clock": GameState.get_formatted_clock(),
		"observed_sim_sec": GameState.sim_seconds,
		"deliver_in_sec": maxf(0.0, latency_sec)
	})

func _tick_pending_intel(scaled_delta: float) -> void:
	if _pending_intel.is_empty():
		return
	var still_waiting: Array[Dictionary] = []
	for rep in _pending_intel:
		rep["deliver_in_sec"] = float(rep["deliver_in_sec"]) - scaled_delta
		if float(rep["deliver_in_sec"]) > 0.0:
			still_waiting.append(rep)
			continue
		if rep["for_faction"] == "enemy":
			enemy_perceived_contacts[rep["entity_id"]] = rep
			continue
		var is_new := not perceived_contacts.has(rep["entity_id"])
		perceived_contacts[rep["entity_id"]] = rep
		if is_new:
			var p := Vector2(rep["reported_pos"].x, rep["reported_pos"].z)
			GameState.post_radio(rep["spotter"], "Contact, %s." % SectorLayout.grid_ref(p), "CONTACT", SectorLayout.grid_ref(p))
		intel_updated.emit(rep)
	_pending_intel = still_waiting
	for book in [perceived_contacts, enemy_perceived_contacts]:
		for id in book.keys():
			if GameState.sim_seconds - float(book[id]["observed_sim_sec"]) > CONTACT_MEMORY_CLOCK_SEC:
				book.erase(id)

## Squads tell their own HQ where they are and how they are doing, also at comms latency (D12).
func queue_squad_status(squad: Dictionary) -> void:
	var members := get_squad_members(squad["id"])
	var supp := 0.0
	var rounds := 0
	for ent in members:
		supp += float(ent["suppression"])
		rounds += int(ent["rounds"])
	_pending_reports.append({
		"kind": "status", "deliver_in_sec": maxf(0.0, EraLoader.get_comms_latency_sec()),
		"status": {
			"squad": squad["id"], "pos": squad_center(squad["id"]), "strength": members.size(),
			"suppression": supp / maxf(1.0, members.size()), "rounds": rounds,
			"order": squad["order"], "clock": GameState.get_formatted_clock(), "sector_time": sector_time
		}
	})

## Observer corrections and squad status reach HQ only after era comms latency (D12).
func _tick_pending_reports(scaled_delta: float) -> void:
	if _pending_reports.is_empty():
		return
	var still_waiting: Array[Dictionary] = []
	for rep in _pending_reports:
		rep["deliver_in_sec"] = float(rep["deliver_in_sec"]) - scaled_delta
		if float(rep["deliver_in_sec"]) > 0.0:
			still_waiting.append(rep)
		elif rep["kind"] == "status":
			squad_reports[rep["status"]["squad"]] = rep["status"]
		else:
			craters[int(rep["crater_index"])]["reported"] = true
			if rep.has("miss"):
				fall_of_shot.append(rep["miss"])
				if fall_of_shot.size() > 6:
					fall_of_shot.pop_front()
			GameState.post_radio(rep["sender"], rep["text"], "FIRE", rep["grid"])
	_pending_reports = still_waiting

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
			SectorLayout.grid_ref(SectorLayout.FORWARD_DEPOT)
		)
	logistics_updated.emit()

## Craters HQ has been told about. The Map Table must not count unreported ones (D12).
func get_reported_crater_count() -> int:
	var count := 0
	for crater in craters:
		if bool(crater.get("reported", false)):
			count += 1
	return count

# ------------------------------------------------------------------ supply

## Manual or AI truck crate transfer at Backline or Forward Depot (D11).
func transfer_truck_cargo(entity_id: String = "logi_truck_1") -> String:
	if not entities.has(entity_id):
		return "No logistics truck found."
	var truck: Dictionary = entities[entity_id]
	var cargo: int = int(truck.get("cargo_crates", 0))
	var cap: int = int(truck.get("cargo_capacity", 10))
	var d_back := depot_distance(BACKLINE_DEPOT_POS)
	var d_fwd := depot_distance(FORWARD_DEPOT_POS)

	if d_back <= DEPOT_INTERACT_RADIUS_M:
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

	if d_fwd <= DEPOT_INTERACT_RADIUS_M:
		if cargo <= 0:
			return "Truck bed empty. Load crates at the Backline Depot, west along the road."
		GameState.forward_ammo_crates += cargo
		truck["cargo_crates"] = 0
		var grid := SectorLayout.grid_ref(SectorLayout.FORWARD_DEPOT)
		GameState.post_radio("Forward Depot", "Delivered %d ammo crates. Forward stock now %d crates." % [cargo, GameState.forward_ammo_crates], "LOGI", grid)
		logistics_updated.emit()
		return "Unloaded %d crates at Forward Depot (stock: %d)." % [cargo, GameState.forward_ammo_crates]

	return "Too far from depots (Backline %.0fm | Forward %.0fm)." % [d_back, d_fwd]

func depot_distance(depot: Vector3, entity_id: String = "logi_truck_1") -> float:
	var pos: Vector3 = entities[entity_id]["pos"]
	return Vector2(pos.x - depot.x, pos.z - depot.z).length()

## One crate from a side's forward stock into a squad cache. The enemy runs on his own finite stock.
func take_supply_crate(squad: Dictionary) -> bool:
	if squad["faction"] == "enemy":
		if enemy_forward_crates <= 0:
			return false
		enemy_forward_crates -= 1
		return true
	if GameState.forward_ammo_crates > 0:
		GameState.forward_ammo_crates -= 1
		squad["ammo_warned"] = false
		logistics_updated.emit()
		return true
	if not bool(squad["ammo_warned"]):
		squad["ammo_warned"] = true
		GameState.post_radio(squad["name"], "Forward Depot is dry. We need a truck up here.", "LOGI", SectorLayout.grid_ref(squad["target"]))
	return false

# ------------------------------------------------------------------ trenches

func place_trench_blueprint(trench_id: String, label: String, center_pos: Vector3, length_m: float = 10.0) -> Dictionary:
	var half := Vector2(0.0, length_m * 0.5)
	var center := Vector2(center_pos.x, center_pos.z)
	return _add_trench(trench_id, label, center - half, center + half)

## Trench line sketched on the Map Table. Returns an empty record when the line is too short.
func place_trench_line(a: Vector2, b: Vector2) -> Dictionary:
	if a.distance_to(b) < 4.0:
		return {}
	b = a + (b - a).limit_length(TRENCH_MAX_M)
	var id := "trench_%d" % (trenches.size() + 1)
	return _add_trench(id, "Trench %d" % (trenches.size() + 1), a, b)

func _add_trench(trench_id: String, label: String, a: Vector2, b: Vector2) -> Dictionary:
	if trenches.has(trench_id):
		return trenches[trench_id]
	var mid := (a + b) * 0.5
	var bp := {
		"id": trench_id, "label": label, "a": a, "b": b,
		"center": Vector3(mid.x, 0.0, mid.y), "length_m": a.distance_to(b),
		"progress": 0.0, "excavated": false
	}
	trenches[trench_id] = bp
	terrain.add_trench(bp)
	GameState.post_radio("Command", "Trench line marked at %s." % SectorLayout.grid_ref(mid), "ORDER", SectorLayout.grid_ref(mid))
	trench_updated.emit(trench_id, bp)
	return bp

func get_active_unexcavated_trench() -> Dictionary:
	for bp in trenches.values():
		if not bool(bp["excavated"]):
			return bp
	return {}

func _trench_near(p: Vector2, radius: float) -> Dictionary:
	var best: Dictionary = {}
	var best_dist := radius
	for bp in trenches.values():
		var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, bp["a"], bp["b"]))
		if d < best_dist:
			best_dist = d
			best = bp
	return best

## Unfinished trench this soldier can dig from where he stands.
func diggable_trench(ent: Dictionary) -> Dictionary:
	var p := Vector2(ent["pos"].x, ent["pos"].z)
	for bp in trenches.values():
		if not bool(bp["excavated"]) and p.distance_to(Geometry2D.get_closest_point_to_segment(p, bp["a"], bp["b"])) <= DIG_REACH_M:
			return bp
	return {}

func _tick_trench_excavation(scaled_delta: float) -> void:
	if get_active_unexcavated_trench().is_empty():
		return
	var men: Dictionary = {}
	for ent in entities.values():
		if ent.get("kind") != "infantry" or ent["status"] != "ok" or ent["faction"] != "friendly":
			continue
		var digging: bool = bool(ent.get("digging", false))
		if ent["controller"] == "AI":
			digging = ent["order"] in ["HOLD", "EXCAVATE"] and not ent["moving"] and String(ent["fire_target"]).is_empty() and float(ent["suppression"]) < SUPPRESSED_THRESHOLD
		if not digging:
			continue
		var bp := diggable_trench(ent)
		if not bp.is_empty():
			men[bp["id"]] = int(men.get(bp["id"], 0)) + 1
	for tid in men:
		var bp: Dictionary = trenches[tid]
		bp["progress"] = clampf(float(bp["progress"]) + DIG_MPS_PER_MAN * float(men[tid]) * scaled_delta / float(bp["length_m"]), 0.0, 1.0)
		if float(bp["progress"]) >= 1.0:
			bp["excavated"] = true
			var grid := SectorLayout.grid_ref(Vector2(bp["center"].x, bp["center"].z))
			GameState.post_radio("Engineers", "%s finished at %s." % [bp["label"], grid], "SITREP", grid)
		trench_updated.emit(tid, bp)

# ------------------------------------------------------------------ artillery

## Tactile 105mm artillery controls (D14, D17).
func adjust_gun_aim(delta_azimuth_deg: float, delta_range_m: float, gun_id: String = "gun_105mm_1") -> void:
	if not entities.has(gun_id):
		return
	var gun: Dictionary = entities[gun_id]
	_lay_gun(
		gun,
		float(gun.get("azimuth_deg", GUN_REGISTRATION_AZIMUTH_DEG)) + delta_azimuth_deg,
		float(gun.get("range_m", GUN_REGISTRATION_RANGE_M)) + delta_range_m
	)

func _lay_gun(gun: Dictionary, azimuth_deg: float, range_m: float) -> void:
	gun["azimuth_deg"] = fposmod(azimuth_deg, 360.0)
	gun["range_m"] = clampf(range_m, GUN_MIN_RANGE_M, GUN_MAX_RANGE_M)
	gun["elevation_mil"] = Ballistics.elevation_for(float(gun["range_m"]), int(gun.get("charge", 1)))
	# Compass bearings run clockwise and Godot yaw runs counter-clockwise.
	gun["yaw_rad"] = -deg_to_rad(float(gun["azimuth_deg"]))

## Manual and full simulation steps (D17): the player turns the sight and elevation dials in mils.
func adjust_gun_dials(delta_azimuth_mil: float, delta_elevation_mil: float, gun_id: String = "gun_105mm_1") -> void:
	var gun: Dictionary = entities.get(gun_id, {})
	if gun.is_empty():
		return
	gun["azimuth_deg"] = fposmod(float(gun["azimuth_deg"]) + delta_azimuth_mil / Ballistics.MILS_PER_DEG, 360.0)
	gun["yaw_rad"] = -deg_to_rad(float(gun["azimuth_deg"]))
	gun["elevation_mil"] = clampf(float(gun["elevation_mil"]) + delta_elevation_mil, Ballistics.MIN_ELEVATION_MIL, Ballistics.MAX_ELEVATION_MIL)
	gun["target"] = Vector2.INF

func set_gun_charge(charge: int, gun_id: String = "gun_105mm_1") -> String:
	var gun: Dictionary = entities.get(gun_id, {})
	if gun.is_empty():
		return "Artillery piece unavailable."
	if bool(gun["breech_loaded"]):
		return "The charge is already in the breech."
	gun["charge"] = clampi(charge, 1, Ballistics.CHARGE_MPS.size())
	if not gun_is_manual(gun):
		_lay_gun(gun, float(gun["azimuth_deg"]), float(gun["range_m"]))
	return "Charge %d." % int(gun["charge"])

## Only a player on the two harder steps has to do the crew's sums himself. The gun is the same gun.
func gun_is_manual(gun: Dictionary) -> bool:
	return gun.get("controller", "AI") == "PLAYER" and GameState.artillery_difficulty >= 2

## Assisted step: pick a target and the crew turns the gun onto it at the speed of the hand wheels.
func set_gun_target(target: Vector2, gun_id: String = "gun_105mm_1") -> String:
	var gun: Dictionary = entities.get(gun_id, {})
	if gun.is_empty():
		return "Artillery piece unavailable."
	var reach := target.distance_to(Vector2(gun["pos"].x, gun["pos"].z))
	if reach < GUN_MIN_RANGE_M or reach > GUN_MAX_RANGE_M:
		return "Target is outside 105mm range (%.0f m)." % reach
	gun["target"] = target
	return "Laying on %s, %.0f m." % [SectorLayout.grid_ref(target), reach]

func gun_is_laying(gun_id: String = "gun_105mm_1") -> bool:
	return entities.get(gun_id, {}).get("target", Vector2.INF) != Vector2.INF

func _tick_gun_crew(scaled_delta: float) -> void:
	for gun in entities.values():
		if gun.get("kind") != "artillery" or gun.get("target", Vector2.INF) == Vector2.INF:
			continue
		var off: Vector2 = gun["target"] - Vector2(gun["pos"].x, gun["pos"].z)
		var turn := wrapf(rad_to_deg(atan2(off.x, -off.y)) - float(gun["azimuth_deg"]), -180.0, 180.0)
		var reach := off.length() - float(gun["range_m"])
		var turned := clampf(turn, -GUN_SLEW_DEG_SEC * scaled_delta, GUN_SLEW_DEG_SEC * scaled_delta)
		var moved := clampf(reach, -GUN_SLEW_RANGE_MPS * scaled_delta, GUN_SLEW_RANGE_MPS * scaled_delta)
		_lay_gun(gun, float(gun["azimuth_deg"]) + turned, float(gun["range_m"]) + moved)
		if is_equal_approx(turned, turn) and is_equal_approx(moved, reach):
			gun["target"] = Vector2.INF

## Bearing and range from the gun to each *reported* contact, for the firing card (D12, D17).
func get_reported_fire_solutions(gun_id: String = "gun_105mm_1") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not entities.has(gun_id):
		return out
	var gun_pos: Vector3 = entities[gun_id]["pos"]
	for rep in perceived_contacts.values():
		var target: Vector3 = rep["reported_pos"]
		var offset := Vector2(target.x - gun_pos.x, target.z - gun_pos.z)
		out.append({
			"display_name": rep["display_name"],
			"reported_clock": rep["reported_clock"],
			"observed_sim_sec": rep["observed_sim_sec"],
			"azimuth_deg": fposmod(rad_to_deg(atan2(offset.x, -offset.y)), 360.0),
			"range_m": offset.length(),
			"pos": Vector2(target.x, target.z),
			"height_m": terrain.base_height_at(target.x, target.z) - gun_pos.y # read off the map's contours
		})
	return out

## Radio Desk fire mission on the newest reported contact: one ranging round, then the rest follow.
func order_fire_mission(gun_id: String = "gun_105mm_1") -> String:
	var newest: Dictionary = {}
	for rep in perceived_contacts.values():
		if newest.is_empty() or float(rep["observed_sim_sec"]) > float(newest["observed_sim_sec"]):
			newest = rep
	if newest.is_empty():
		return "No reported target for a fire mission."
	return order_fire_mission_at(Vector2(newest["reported_pos"].x, newest["reported_pos"].z), gun_id)

func order_fire_mission_at(target: Vector2, gun_id: String = "gun_105mm_1") -> String:
	if not entities.has(gun_id):
		return "Artillery piece unavailable."
	var gun: Dictionary = entities[gun_id]
	var rng := target.distance_to(Vector2(gun["pos"].x, gun["pos"].z))
	if rng < GUN_MIN_RANGE_M or rng > GUN_MAX_RANGE_M:
		return "Target is outside 105mm range (%.0fm)." % rng
	if not bool(gun.get("breech_loaded", false)) and GameState.artillery_shell_crates <= 0:
		return "No 105mm shells remaining at gun pit."
	_lay_gun_on(gun, target)
	load_gun_shell(gun_id)
	var answer := fire_gun(gun_id)
	_fire_missions.append({"faction": "friendly", "target": target, "rounds": MISSION_ROUNDS - 1, "timer": MISSION_INTERVAL_SEC, "gun": gun_id})
	return answer

func _lay_gun_on(gun: Dictionary, target: Vector2) -> void:
	var off := target - Vector2(gun["pos"].x, gun["pos"].z)
	_lay_gun(gun, rad_to_deg(atan2(off.x, -off.y)), off.length())

## Enemy mortars fire on what the enemy commander has been told, never on true positions (D12).
func order_mortar_mission(target: Vector2, rounds: int) -> void:
	_fire_missions.append({"faction": "enemy", "target": target, "rounds": mini(rounds, enemy_mortar_bombs), "timer": 1.0, "gun": ""})

func _tick_fire_missions(scaled_delta: float) -> void:
	if _fire_missions.is_empty():
		return
	var active: Array[Dictionary] = []
	for m in _fire_missions:
		m["timer"] = float(m["timer"]) - scaled_delta
		if float(m["timer"]) > 0.0:
			active.append(m)
			continue
		if int(m["rounds"]) <= 0:
			continue
		m["rounds"] = int(m["rounds"]) - 1
		var spread := Vector2.from_angle(infantry.rng.randf() * TAU) * sqrt(infantry.rng.randf())
		if m["faction"] == "friendly":
			var gun: Dictionary = entities[m["gun"]]
			if gun["controller"] != "AI" or GameState.artillery_shell_crates <= 0:
				continue
			_lay_gun_on(gun, m["target"] + spread * MISSION_SPREAD_M)
			load_gun_shell(m["gun"])
			fire_gun(m["gun"])
			m["timer"] = MISSION_INTERVAL_SEC
		else:
			enemy_mortar_bombs -= 1
			var hit: Vector2 = m["target"] + spread * MORTAR_SPREAD_M
			_launch({"impact_pos": Vector3(hit.x, 0.0, hit.y), "flight_remaining": MORTAR_FLIGHT_SEC, "faction": "enemy", "scale": MORTAR_SCALE, "kind": "81mm"})
			m["timer"] = infantry.rng.randf_range(2.5, 4.5)
		if int(m["rounds"]) > 0:
			active.append(m)
	_fire_missions = active

func _launch(shell: Dictionary) -> void:
	shell["announced"] = false
	_inflight_shells.append(shell)
	if not resting:
		shell_fired.emit(shell)

func compute_gun_impact_point(gun_id: String = "gun_105mm_1") -> Vector3:
	var gun: Dictionary = entities.get(gun_id, {})
	if gun_is_manual(gun):
		var at: Vector3 = _fly_gun(gun)["pos"]
		return Vector3(at.x, 0.0, at.z)
	var origin: Vector3 = gun.get("pos", Vector3.ZERO)
	var az_rad := deg_to_rad(float(gun.get("azimuth_deg", GUN_REGISTRATION_AZIMUTH_DEG)))
	var rng := float(gun.get("range_m", GUN_REGISTRATION_RANGE_M))
	# Compass bearing: 0 deg = North (-Z), 90 deg = East (+X), 180 deg = South (+Z)
	var dir := Vector3(sin(az_rad), 0.0, -cos(az_rad))
	return Vector3(origin.x + dir.x * rng, 0.0, origin.z + dir.z * rng)

## The player's own lay, flown over the real ground: it can clip the ridge, and at full simulation the
## wind moves it. A crew has already allowed for ridge, height and wind before it calls "ready".
func _fly_gun(gun: Dictionary) -> Dictionary:
	var from: Vector3 = (gun["pos"] as Vector3) + Vector3(0.0, Ballistics.MUZZLE_HEIGHT_M, 0.0)
	var wind := WeatherModel.wind(GameState.sim_seconds) if GameState.artillery_difficulty >= 3 else Vector2.ZERO
	return Ballistics.fly(from, float(gun["azimuth_deg"]), float(gun["elevation_mil"]), int(gun.get("charge", 1)), wind, terrain.base_height_at)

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
		return "Breech empty. Press [R] to load a 105mm shell."

	gun["breech_loaded"] = false
	gun["shells_fired"] = int(gun.get("shells_fired", 0)) + 1
	var rng := float(gun.get("range_m", GUN_REGISTRATION_RANGE_M))
	var impact := compute_gun_impact_point(gun_id)
	var flight_sec := 0.0
	var aim := Vector2(impact.x, impact.z)
	if gun_is_manual(gun):
		flight_sec = float(_fly_gun(gun)["time"])
		aim = gun.get("aim_point", Vector2.INF)
	else:
		flight_sec = Ballistics.flight_time(rng, int(gun.get("charge", 1)))
	if not resting:
		AudioAcoustics.queue_world_sound("105mm_muzzle", gun["pos"], 1.0)
	_launch({"impact_pos": impact, "flight_remaining": flight_sec, "faction": "friendly", "scale": 1.0, "kind": "105mm", "aim": aim, "gun_pos": gun["pos"]})
	if gun_is_manual(gun):
		return "Shot out. %.0f mils, elevation %.0f, charge %d." % [float(gun["azimuth_deg"]) * Ballistics.MILS_PER_DEG, float(gun["elevation_mil"]), int(gun["charge"])]
	return "Shot out. Bearing %03.0f°, range %.0f m, %.0f seconds to impact." % [float(gun["azimuth_deg"]), rng, flight_sec]

func _tick_inflight_shells(scaled_delta: float) -> void:
	if _inflight_shells.is_empty():
		return
	var landing: Array[Dictionary] = []
	var remaining: Array[Dictionary] = []
	for sh in _inflight_shells:
		sh["flight_remaining"] = float(sh["flight_remaining"]) - scaled_delta
		if float(sh["flight_remaining"]) <= 0.0:
			landing.append(sh)
			continue
		if float(sh["flight_remaining"]) < 1.9 and not bool(sh["announced"]):
			sh["announced"] = true
			if not resting:
				shell_incoming.emit(sh)
		remaining.append(sh)
	_inflight_shells = remaining
	for sh in landing:
		_resolve_shell_impact(sh)

func _resolve_shell_impact(shell: Dictionary) -> void:
	var impact_pos: Vector3 = shell["impact_pos"]
	var at := Vector2(impact_pos.x, impact_pos.z)
	var scale: float = shell["scale"]
	var crater := {
		"pos": impact_pos, "radius_m": 2.4 * scale, "sim_time": GameState.sim_seconds,
		"reported": false, "faction": shell["faction"]
	}
	craters.append(crater)
	terrain.add_crater(at, 2.4 * scale, 0.95 * scale)
	crater_added.emit(crater)
	var ground := Vector3(at.x, terrain.base_height_at(at.x, at.y), at.y)
	if not resting:
		explosion.emit({"pos": ground, "scale": scale, "kind": shell["kind"]})
		# D14: Speed-of-sound propagation back to listener
		AudioAcoustics.queue_world_sound("%s_impact" % shell["kind"], ground, scale)

	for ent in entities.values():
		if ent.get("kind") != "infantry" or ent["status"] == "dead" or infantry.in_dugout(ent):
			continue
		var p := Vector2(ent["pos"].x, ent["pos"].z)
		var dist := p.distance_to(at)
		if dist <= SHELL_BLAST_SUPPRESS_RADIUS_M * scale:
			ent["suppression"] = 1.0
		elif dist <= SHELL_BLAST_SUPPRESS_RADIUS_M * scale * 2.2:
			ent["suppression"] = minf(1.0, float(ent["suppression"]) + 0.45)
		if dist < CombatModel.BLAST_REACH_M * scale:
			var toward := (at - p).normalized() if dist > 0.5 else Vector2.ZERO
			var exposed := CombatModel.stance_exposure(int(ent["stance"])) * (1.0 - terrain.cover_at(p, toward))
			infantry.damage(ent, CombatModel.blast_damage(dist, exposed, scale))

	if shell["faction"] != "friendly":
		return
	# Comms-delayed correction from the nearest man who can observe the splash (D12)
	var observer: Dictionary = {}
	var nearest := OBSERVE_SPLASH_M
	for ent in entities.values():
		if ent["faction"] == "friendly" and infantry.is_fit(ent) and ent["id"] != "hq_commander":
			var d := Vector2(ent["pos"].x, ent["pos"].z).distance_to(at)
			if d < nearest:
				nearest = d
				observer = ent
	if not observer.is_empty():
		var miss := _measure_miss(shell, at)
		var report := {
			"kind": "splash", "sender": observer["display_name"], "grid": SectorLayout.grid_ref(at),
			"text": "105mm splash observed at %s. %s" % [SectorLayout.grid_ref(at), _correction_words(miss)],
			"crater_index": craters.size() - 1, "deliver_in_sec": maxf(0.0, EraLoader.get_comms_latency_sec())
		}
		if not miss.is_empty():
			report["miss"] = miss
		_pending_reports.append(report)

## How far a shell fell long and right of its target, along the line from the gun. The observer measures
## from the nearest reported enemy, or from the point aimed at, never from an unseen man (D12).
func _measure_miss(shell: Dictionary, at: Vector2) -> Dictionary:
	var target: Vector2 = shell.get("aim", Vector2.INF)
	var nearest := CORRECTION_REACH_M
	for rep in perceived_contacts.values():
		var p := Vector2(rep["reported_pos"].x, rep["reported_pos"].z)
		if p.distance_to(at) < nearest:
			nearest = p.distance_to(at)
			target = p
	if target == Vector2.INF or not shell.has("gun_pos"):
		return {}
	var gun_at := Vector2(shell["gun_pos"].x, shell["gun_pos"].z)
	var line := (target - gun_at).normalized()
	# assumption: an observer judges distance to the nearest 10 m
	return {"long": snappedf((at - target).dot(line), 10.0), "right": snappedf((at - target).dot(Vector2(-line.y, line.x)), 10.0)}

## The same in the words of a fire correction: a shell that fell short needs "add".
func _correction_words(miss: Dictionary) -> String:
	if miss.is_empty():
		return "Nothing seen near it."
	var add := -float(miss["long"])
	var right := -float(miss["right"])
	if absf(add) < 10.0 and absf(right) < 10.0:
		return "On target. Fire for effect."
	var words: PackedStringArray = []
	if absf(add) >= 10.0:
		words.append("%s %.0f" % ["Add" if add > 0.0 else "Drop", absf(add)])
	if absf(right) >= 10.0:
		words.append("%s %.0f" % ["right" if right > 0.0 else "left", absf(right)])
	var said := ", ".join(words)
	return said[0].to_upper() + said.substr(1) + "."

# ------------------------------------------------------------------ announcements, requests, smoke

func announce_shot(shooter: Dictionary, from: Vector3, to: Vector3, rounds: int, hit: bool) -> void:
	if resting:
		return
	shot_fired.emit({"shooter": shooter["id"], "faction": shooter["faction"], "weapon": shooter["weapon"], "from": from, "to": to, "rounds": rounds, "hit": hit})
	AudioAcoustics.queue_world_sound("mg_burst" if rounds > 1 else "rifle", from, 0.8)
	# assumption: a round that misses flies on about 60 m before it hits something
	var past := (to - from).normalized() * (0.0 if hit else 60.0)
	var speed := float(CombatModel.weapon(shooter["weapon"], EraLoader.active_era)["muzzle_velocity_mps"])
	AudioAcoustics.queue_bullet_crack(from, to + past, speed, rounds)

func pop_smoke(ent: Dictionary, at: Vector2) -> bool:
	var squad: Dictionary = squads.get(ent.get("squad", ""), {})
	if squad.is_empty() or int(squad["smoke"]) <= 0:
		return false
	squad["smoke"] = int(squad["smoke"]) - 1
	var smoke := {"c": at, "radius": 9.0, "expires": sector_time + SMOKE_SEC}
	smokes.append(smoke)
	smoke_added.emit(smoke)
	return true

## A squad asks HQ for help. The call waits at the Radio Desk until it is answered or goes stale.
func post_support_request(squad_id: String, kind: String, target: Vector2, text: String) -> void:
	for r in support_requests:
		if r["squad"] == squad_id:
			return
	var req := {
		"id": _next_request_id, "squad": squad_id, "kind": kind, "target": target, "text": text,
		"clock": GameState.get_formatted_clock(), "expires": sector_time + 90.0
	}
	_next_request_id += 1
	support_requests.append(req)
	GameState.post_radio(squads[squad_id]["name"], text, "URGENT", SectorLayout.grid_ref(target))
	support_requested.emit(req)

func answer_support_request(request_id: int, approve: bool) -> String:
	for i in range(support_requests.size()):
		var req := support_requests[i]
		if int(req["id"]) != request_id:
			continue
		support_requests.remove_at(i)
		var name: String = squads[req["squad"]]["name"]
		if not approve:
			GameState.post_radio("Command", "%s, negative. Hold what you have." % name, "ORDER", SectorLayout.grid_ref(req["target"]))
			return "Request denied."
		if req["kind"] == "fire":
			var answer := order_fire_mission_at(req["target"])
			GameState.post_radio("Battery 1", answer, "FIRE", SectorLayout.grid_ref(req["target"]))
			return answer
		issue_squad_order(req["squad"], "FALLBACK", req["target"])
		return "%s ordered to pull back." % name
	return "That request is no longer active."

func _tick_requests_and_smoke(_scaled_delta: float) -> void:
	support_requests = support_requests.filter(func(r: Dictionary) -> bool: return float(r["expires"]) > sector_time)
	smokes = smokes.filter(func(s: Dictionary) -> bool: return float(s["expires"]) > sector_time)

# ------------------------------------------------------------------ losses and the objective

func on_soldier_lost(ent: Dictionary) -> void:
	losses[ent["faction"]] = int(losses[ent["faction"]]) + 1
	if ent["faction"] == "friendly" and ent["id"] != "hq_commander" and not resting:
		var squad: Dictionary = squads[ent["squad"]]
		GameState.post_radio(squad["name"], "%s is hit. We have %d fit." % [ent["person"], get_squad_members(ent["squad"]).size()], "CASUALTY", SectorLayout.grid_ref(Vector2(ent["pos"].x, ent["pos"].z)))
	if ent["id"] != possessed_entity_id:
		return
	if ent["id"] != "hq_commander":
		# Commander-bound rule (D6): the soldier falls, the player wakes up at HQ.
		var text := "%s (%s) is down." % [ent["person"], ent["display_name"]]
		ent["controller"] = "AI"
		swap_to_entity("hq_commander")
		player_fell.emit(ent["id"], text)
	elif GameState.permadeath_enabled:
		_decide("defeat", "The Commander is dead.")
	else:
		ent["status"] = "ok"
		ent["health"] = 100.0
		ent["suppression"] = 0.0
		ent["pos"] = infantry.ground_pos(Vector2(1.5, 1.6))
		possession_changed.emit("", "hq_commander")
		player_fell.emit("hq_commander", "You were hit and carried back to the dugout.")

func _tick_objective(scaled_delta: float) -> void:
	if not sector_result.is_empty():
		return
	var ours_in_village := _count_near("friendly", SectorLayout.VILLAGE, 60.0)
	var theirs_in_village := _count_near("enemy", SectorLayout.VILLAGE, 90.0)
	if ours_in_village >= 3 and theirs_in_village == 0:
		village_hold_sec += scaled_delta
	else:
		village_hold_sec = maxf(0.0, village_hold_sec - scaled_delta * 0.5)
	if _count_near("enemy", SectorLayout.HQ, 45.0) >= 2 and _count_near("friendly", SectorLayout.HQ, 60.0) == 0:
		hq_threat_sec += scaled_delta
	else:
		hq_threat_sec = maxf(0.0, hq_threat_sec - scaled_delta)
	if village_hold_sec >= CAPTURE_SEC:
		_decide("victory", "%s is ours." % SectorLayout.VILLAGE_NAME)
	elif hq_threat_sec >= CAPTURE_SEC:
		_decide("defeat", "The enemy has overrun the headquarters.")
	elif count_fit("enemy") == 0 and int(reserves["enemy"]) == 0:
		_decide("victory", "The enemy has no men left to hold the sector.")
	elif count_fit("friendly") == 0 and int(reserves["friendly"]) == 0:
		_decide("defeat", "There is nobody left to hold the ridge.")

func _count_near(faction: String, at: Vector2, radius: float) -> int:
	var n := 0
	for ent in entities.values():
		if ent["faction"] == faction and infantry.is_fit(ent) and ent["id"] != "hq_commander" and Vector2(ent["pos"].x, ent["pos"].z).distance_to(at) <= radius:
			n += 1
	return n

func _decide(result: String, reason: String) -> void:
	sector_result = result
	sector_reason = reason
	sector_decided.emit(result, reason)

# ------------------------------------------------------------------ background ticks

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
	# Routine fire support, but only while the pit keeps a reserve for the player.
	for req in support_requests:
		if req["kind"] == "fire" and float(req["expires"]) - sector_time < 65.0 and GameState.artillery_shell_crates >= 6:
			answer_support_request(int(req["id"]), true)
			break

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

	var arrive := 9.0 if truck["order"] != "PARKED" else 1.2
	var p := Vector2(truck["pos"].x, truck["pos"].z)
	var goal := Vector2(dest.x, dest.z)
	var budget := TRUCK_SPEED_MPS * scaled_delta
	var heading := Vector2.ZERO
	while budget > 0.001 and p.distance_to(goal) > arrive:
		var aim := _road_waypoint(p, goal)
		var stride := minf(minf(budget, 2.0), p.distance_to(aim))
		if stride < 0.001:
			break
		heading = (aim - p).normalized()
		p += heading * stride
		budget -= stride
	if heading != Vector2.ZERO:
		truck["pos"] = Vector3(p.x, terrain.height_at(p.x, p.y), p.y)
		truck["speed"] = TRUCK_SPEED_MPS
		truck["yaw_rad"] = yaw_from_direction(Vector3(heading.x, 0.0, heading.y))
	elif truck["order"] == "FETCH_BACKLINE" or truck["order"] == "HAUL_FORWARD":
		transfer_truck_cargo("logi_truck_1")

const TRUCK_ROAD_MPS: float = 12.5 # assumption: about 45 km/h on a rutted farm road
const TRUCK_FIELD_MPS: float = 5.5 # assumption: about 20 km/h over wet pasture
const TRUCK_WHEELBASE_M: float = 3.6 # assumption: matches the model, not a named vehicle

## Player at the wheel. Hedges, walls and woods stop a truck. Returns how hard it just hit something.
func drive_truck(throttle: float, steer: float, dt: float) -> float:
	var truck: Dictionary = entities["logi_truck_1"]
	var p := Vector2(truck["pos"].x, truck["pos"].z)
	var speed := float(truck.get("speed", 0.0))
	var top := TRUCK_ROAD_MPS if terrain.surface_at(p.x, p.y) != SectorTerrain.Surface.FIELD else TRUCK_FIELD_MPS * (1.0 - 0.35 * WeatherModel.rain(GameState.sim_seconds))
	var wanted := throttle * (top if throttle >= 0.0 else 3.0)
	var braking := signf(throttle) != signf(speed) and absf(speed) > 0.3
	speed = move_toward(speed, wanted, dt * (6.5 if braking else (2.6 if absf(throttle) > 0.05 else 1.6)))
	truck["steer"] = move_toward(float(truck.get("steer", 0.0)), steer * 0.55 / (1.0 + absf(speed) * 0.09), dt * 1.4)
	var yaw := float(truck["yaw_rad"]) + speed * tan(float(truck["steer"])) / TRUCK_WHEELBASE_M * dt
	var ahead := Vector2(-sin(yaw), -cos(yaw))
	var next := p + ahead * speed * dt
	var nose := next + ahead * signf(speed) * 3.0
	var hit := 0.0
	if terrain.obstacle_at(nose.x, nose.y) != SectorTerrain.Obstacle.NONE and terrain.obstacle_at(p.x, p.y) == SectorTerrain.Obstacle.NONE:
		hit = absf(speed)
		speed = 0.0
		next = p
	truck["speed"] = speed
	truck["yaw_rad"] = yaw
	truck["pos"] = Vector3(next.x, terrain.height_at(next.x, next.y), next.y)
	return hit

## Where a truck at p should steer to reach goal by road: join the road, follow it, then turn off.
func _road_waypoint(p: Vector2, goal: Vector2) -> Vector2:
	var s := SectorLayout.road_project(p)
	var s_goal := SectorLayout.road_project(goal)
	if absf(s_goal - s) < 16.0:
		return goal
	return SectorLayout.road_point(s + signf(s_goal - s) * 14.0)

## The enemy lives on finite crates too: his lorry brings some forward while his rear stock lasts (D11).
func _tick_enemy_supply(scaled_delta: float) -> void:
	_enemy_convoy_accum += scaled_delta
	if _enemy_convoy_accum < ENEMY_CONVOY_SEC:
		return
	_enemy_convoy_accum -= ENEMY_CONVOY_SEC
	var load := mini(ENEMY_CONVOY_CRATES, enemy_rear_crates)
	enemy_rear_crates -= load
	enemy_forward_crates += load

func _tick_frontline_attrition(scaled_delta: float) -> void:
	# Ongoing skirmish ammo consumption scales cleanly during Map Table / Bunk fast-forward (D4, D11).
	_attrition_accum_sec += scaled_delta
	if _attrition_accum_sec < 45.0:
		return
	_attrition_accum_sec -= 45.0
	enemy_forward_crates = maxi(0, enemy_forward_crates - 1)
	if GameState.forward_ammo_crates > 0:
		GameState.forward_ammo_crates -= 1
		logistics_updated.emit()
		if GameState.forward_ammo_crates == 4:
			GameState.post_radio(
				"Forward Depot",
				"Forward ammo down to 4 crates — requesting resupply truck.",
				"LOGI",
				SectorLayout.grid_ref(SectorLayout.FORWARD_DEPOT)
			)
