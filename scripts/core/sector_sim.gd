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
signal soldier_left(id: String)
signal player_fell(id: String, text: String)
signal support_requested(request: Dictionary)
signal squad_order_changed(squad_id: String)
signal sector_decided(result: String, reason: String)
signal vehicle_joined(id: String)
signal vehicle_left(id: String)
## Another sector of the theatre has become the live one; the 3D world has to be laid out again.
signal sector_changed(id: String)
signal campaign_started()

const HANDOFF_GRACE_SEC: float = 5.0 # D3: 5-second Hold/Resume grace window on exit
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
const MAX_STEP_SEC: float = 0.25
const CAPTURE_MEN: int = 3
const START_RESERVES: Dictionary = {"friendly": 10, "enemy": 12}
const START_MORTAR_BOMBS: int = 36
const ENEMY_CONVOY_SEC: float = 240.0 # assumption: round trip of the enemy's own supply lorry
const ENEMY_CONVOY_CRATES: int = 10
const GUN_SLEW_DEG_SEC: float = 9.0 # assumption: speed of a crew working the hand wheels
const GUN_SLEW_RANGE_MPS: float = 60.0
const CORRECTION_REACH_M: float = 250.0
const MORTAR_BOMBS_PER_CRATE: int = 6 # assumption
const DRESSINGS_PER_CRATE: int = 12 # assumption
const BARE_DIG_SPEED: float = 0.35 # assumption: digging on without timber or sandbags
const CRATER_DEPTH_SHARE: float = 0.95 / 2.4 # depth of a crater against its radius
const PACK_UP_SEC: float = 80.0 # assumption: 20 minutes on the clock to strike the sets and load a lorry
const SETTLE_SEC: float = 120.0
const PACKING_LATENCY: float = 2.5
const SETTLING_LATENCY: float = 1.6
const GARBLED_ORDER_M: float = 28.0 # assumption: how far off a grid reference can be while on the move
const MAX_CRATERS: int = 500 # the oldest are forgotten so that a long war stays quick to simulate

## Persistent entity records keyed by stable EntityID (D10)
var entities: Dictionary = {}
var squads: Dictionary = {}
var possessed_entity_id: String = "hq_commander"
var terrain: SectorTerrain
var infantry: InfantrySim
var supply: SupplySim
var air: AirSim
var armor: ArmorSim
var bombs: RoadBombs
## What stands behind the line, who lives there and how the army grows (docs/11).
var base: BaseSim
var next_man: int = 0 # recruits are numbered through the whole war
## The war around this sector. Null when only a single sector is played (tests, slice mode).
var theatre: TheatreSim = null
## Headquarters on the move (docs/02): where to, and how long the packing still takes.
var relocation: Dictionary = {}
var settling_sec: float = 0.0
var people: HumanLayer
var sitreps: Array[Dictionary] = []
var in_transit: bool = false # between two sectors: only the theatre runs
var BACKLINE_DEPOT_POS: Vector3:
	get: return SectorLayout.flat3(SectorLayout.BACKLINE_DEPOT)
var FORWARD_DEPOT_POS: Vector3:
	get: return SectorLayout.flat3(SectorLayout.FORWARD_DEPOT)
var sector_time: float = 0.0
## True while sleeping. Nobody is watching, so shots and blasts are simulated but not announced.
var resting: bool = false
var fire_missions_ordered: int = 0 # since the sector was entered; only the first-day notes ask

## Standing-order logistics policy (D11), kept by SupplySim
var standing_order_enabled: bool:
	get: return supply.enabled
	set(value): supply.enabled = value
var forward_target_ammo: int:
	get: return supply.policy["small_arms"].y
	set(value): supply.policy["small_arms"] = Vector2i(mini(supply.policy["small_arms"].x, value), value)
var _attrition_accum_sec: float = 0.0
var quiet_until: float = 0.0 # sector time before which nobody starts anything: the build-up
var _acting_cmd_accum_sec: float = 0.0
var _launcher_accum: float = 0.0
var _repair_accum: float = 0.0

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
var enemy_rear: Dictionary = Stores.START_REAR.duplicate()
var enemy_forward: Dictionary = Stores.START_FORWARD.duplicate()
var enemy_rear_crates: int:
	get: return enemy_rear["small_arms"]
	set(value): enemy_rear["small_arms"] = value
var enemy_forward_crates: int:
	get: return enemy_forward["small_arms"]
	set(value): enemy_forward["small_arms"] = value
var _enemy_convoy_accum: float = 0.0
## The enemy commander's plan. His brain lives in the AI layer, but what he has decided is war state.
var enemy_plan: Dictionary = {}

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
var last_man_fell: bool = false # the last fit man of ours went down in the fighting, and nobody has come since
var _said_phase: String = "" # how the fight for the objective stood when it was last reported

func _ready() -> void:
	reset_vertical_slice_state()

## The opening of the vertical slice: [id, name, side]. A campaign can open with fewer.
const SLICE_SQUADS: Array = [["alpha", "Alpha", "friendly"], ["bravo", "Bravo", "friendly"], ["east_1", "East-1", "enemy"], ["east_2", "East-2", "enemy"]]
const NO_SQUADS: Array = [] # a camp with some men in it, and an enemy TheatreSim draws by lot

## `fill` puts in whatever else the sector opens with, when no squads are given.
func reset_vertical_slice_state(with_units: bool = true, opening: Array = SLICE_SQUADS, fill: Callable = Callable()) -> void:
	if people == null:
		people = HumanLayer.new(self)
		soldier_down.connect(func(id: String, dead: bool) -> void:
			if dead and entities.has(id):
				people.on_death(entities[id], SectorLayout.VILLAGE_NAME, id == possessed_entity_id))
	terrain = SectorTerrain.shared()
	terrain.clear_works()
	infantry = InfantrySim.new(self)
	supply = SupplySim.new(self)
	air = AirSim.new(self)
	armor = ArmorSim.new(self)
	bombs = RoadBombs.new(self)
	base = BaseSim.new(self)
	possessed_entity_id = "hq_commander"
	sector_time = 0.0
	resting = false
	fire_missions_ordered = 0
	quiet_until = 0.0
	_attrition_accum_sec = 0.0
	_acting_cmd_accum_sec = 0.0
	trenches.clear()
	craters.clear()
	smokes.clear()
	_inflight_shells.clear()
	_fire_missions.clear()
	fall_of_shot.clear()
	enemy_mortar_bombs = START_MORTAR_BOMBS
	enemy_rear = Stores.START_REAR.duplicate()
	enemy_forward = Stores.START_FORWARD.duplicate()
	_enemy_convoy_accum = 0.0
	_pending_intel.clear()
	_pending_reports.clear()
	_pending_orders.clear()
	perceived_contacts.clear()
	enemy_perceived_contacts.clear()
	squad_reports.clear()
	_contact_said.clear()
	support_requests.clear()
	reserves = START_RESERVES.duplicate()
	losses = {"friendly": 0, "enemy": 0}
	village_hold_sec = 0.0
	hq_threat_sec = 0.0
	sector_result = ""
	sector_reason = ""
	last_man_fell = false
	_said_phase = ""
	entities = {}
	squads = {}
	enemy_plan = {}
	_next_request_id = 1
	if not with_units:
		return

	var commander := infantry.make_soldier("hq_commander", "", "friendly", "Commander", "HQ Commander", Vector2(1.5, 1.6))
	commander["controller"] = "PLAYER"
	commander["order"] = "COMMAND"
	commander["yaw_rad"] = 0.0
	commander["stance"] = 0
	entities["hq_commander"] = commander
	var yard := SectorLayout.TRUCK_YARD
	entities["logi_truck_1"] = SupplySim.make_truck("logi_truck_1", EraLoader.truck_name(), yard, terrain.height_at(yard.x, yard.y))
	entities["gun_105mm_1"] = make_gun("gun_105mm_1", SectorLayout.GUN_PIT)
	var starts := {"friendly": [SectorLayout.ALPHA_START, SectorLayout.BRAVO_START], "enemy": [SectorLayout.EAST_1_START, SectorLayout.EAST_2_START]}
	for row in opening:
		var side: Array = starts[row[2]]
		var alone := opening.filter(func(r: Array) -> bool: return r[2] == row[2]).size() == 1
		_add_squad(row[0], row[1], row[2], ((side[0] as Vector2) + side[1]) * 0.5 if alone else side[squad_ids(row[2]).size()])
	if opening.is_empty():
		if fill.is_valid():
			fill.call()
		base.open_outpost()
	sector_reset.emit() # last, so that the views and the enemy commander find everybody in place

func make_gun(gun_id: String, at: Vector2) -> Dictionary:
	return {
		"id": gun_id,
		"display_name": "Howitzer",
		"role": "Artillery Gunner",
		"kind": "artillery",
		"faction": "friendly",
		"pos": Vector3(at.x, terrain.height_at(at.x, at.y), at.y),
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

func _add_squad(squad_id: String, squad_name: String, faction: String, at: Vector2, men: int = InfantrySim.SQUAD_SIZE) -> void:
	squads[squad_id] = make_squad(squad_id, squad_name, faction, at)
	for ent in make_squad_members(squads[squad_id], men):
		entities[ent["id"]] = ent
	assign_slots(squads[squad_id])
	for ent in get_squad_members(squad_id):
		ent["pos"] = ent["order_target"]

## An enemy group that was there before we came, in the place it holds.
func post_enemy(title: Array, at: Vector2, men: int) -> void:
	_add_squad(title[0], title[1], "enemy", at, men)
	squads[title[0]]["home"] = at

## Where an enemy squad belongs when it is not going anywhere.
func enemy_home(squad_id: String, place: int) -> Vector2:
	return squads[squad_id].get("home", line_post("enemy", place))

## A fresh enemy squad comes up from his rear. It walks to its place like his replacements do.
func reinforce_enemy(title: Array, home: Vector2 = Vector2.INF, men: int = InfantrySim.SQUAD_SIZE) -> void:
	var at := SectorLayout.ENEMY_REPLACEMENTS
	var place := squad_ids("enemy").size()
	_add_squad(title[0], title[1], "enemy", at, men)
	if home != Vector2.INF:
		squads[title[0]]["home"] = home
	for ent in get_squad_members(title[0]):
		soldier_joined.emit(ent["id"])
	squads[title[0]]["target"] = enemy_home(title[0], place)
	assign_slots(squads[title[0]])

## A squad of ours arriving from another front.
func receive_squad(squad: Dictionary, men: Array) -> void:
	squads[squad["id"]] = squad
	squad["target"] = base.muster_point()
	squad["order"] = "HOLD"
	for man in men:
		man["pos"] = infantry.ground_pos(SectorLayout.road_point(SectorLayout.road_project(Vector2(-200.0, 0.0))))
		man["visible"] = []
		entities[man["id"]] = man
		soldier_joined.emit(man["id"])
	assign_slots(squad)

## Where the n-th squad of a side holds the line: the two old posts first, then outward on both flanks and
## in a second line behind, as far as the ground has been prepared.
static func line_post(side: String, n: int) -> Vector2:
	var pair: Array = [SectorLayout.ALPHA_START, SectorLayout.BRAVO_START] if side == "friendly" else [SectorLayout.EAST_1_START, SectorLayout.EAST_2_START]
	if n < 2:
		return pair[n]
	var middle: Vector2 = (pair[0] + pair[1]) * 0.5
	var back := Vector2(-1.0 if side == "friendly" else 1.0, 0.0)
	match (n - 2) % 5:
		0: return middle + back * 45.0
		1: return pair[0] + Vector2(0.0, -75.0) + back * 6.0
		2: return pair[1] + Vector2(0.0, 75.0) + back * 6.0
		3: return pair[0] + back * 60.0
	return pair[1] + back * 60.0

func make_squad(squad_id: String, squad_name: String, faction: String, at: Vector2) -> Dictionary:
	return {
		"id": squad_id, "name": squad_name, "faction": faction, "order": "HOLD", "target": at,
		"facing": Vector2.RIGHT if faction == "friendly" else Vector2.LEFT,
		"cache_rounds": 260, "smoke": 2, "next_number": InfantrySim.SQUAD_SIZE, "ammo_warned": false,
		"heavy_rounds": 3, "dressings": 6, "meals": 12
	}

func make_squad_members(squad: Dictionary, men: int = InfantrySim.SQUAD_SIZE) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var squad_id: String = squad["id"]
	var faction: String = squad["faction"]
	var roles := [
		["sl", "Squad Leader"], ["mg", "Machine Gunner"], ["medic", "Medic"],
		["scout" if faction == "enemy" else "eng", "Rifleman" if faction == "enemy" else "Engineer"],
		["rfl", "Rifleman"], ["rfl", "Rifleman"]
	]
	while roles.size() < men:
		# assumption: he brings a machine gun for every eight men
		roles.append(["mg", "Machine Gunner"] if roles.size() % 8 == 1 else ["rfl", "Rifleman"])
	if men != InfantrySim.SQUAD_SIZE:
		squad["want"] = men
		squad["next_number"] = maxi(men, InfantrySim.SQUAD_SIZE)
	for i in range(men):
		var id := "%s_%d_%s" % [squad_id, i + 1, roles[i][0]]
		var role: String = roles[i][1]
		out.append(infantry.make_soldier(id, squad_id, faction, role, "%s-%d %s" % [squad["name"], i + 1, role], squad["target"]))
	return out

## Ids of a side's rifle squads in this sector, in the order they were raised. Camp and the trades are
## formations too, but nobody orders them into the line: see BaseSim.formations().
func squad_ids(faction: String) -> Array[String]:
	var out: Array[String] = []
	for squad in squads.values():
		if squad["faction"] == faction and Formations.is_line(squad):
			out.append(squad["id"])
	return out

## Strikes a formation off the books: nobody belongs to it any more.
func forget_squad(squad_id: String) -> void:
	squads.erase(squad_id)
	squad_reports.erase(squad_id)
	infantry.forget_squad(squad_id)
	_pending_orders = _pending_orders.filter(func(o: Dictionary) -> bool: return o["squad"] != squad_id)
	_pending_reports = _pending_reports.filter(func(r: Dictionary) -> bool: return r["kind"] != "status" or r["status"]["squad"] != squad_id)
	support_requests = support_requests.filter(func(r: Dictionary) -> bool: return r["squad"] != squad_id)

# ------------------------------------------------------------------ whole-sector snapshots

## Everything that makes up one sector's situation. A snapshot of these is what a sector is while the
## player is elsewhere, and what a save file holds (D10, D20). Missing entries keep their fresh value.
const SNAPSHOT_KEYS: Array[String] = [
	"entities", "squads", "sector_time", "trenches", "craters", "smokes", "_inflight_shells", "_fire_missions",
	"fall_of_shot", "enemy_mortar_bombs", "enemy_rear", "enemy_forward", "_enemy_convoy_accum", "perceived_contacts",
	"enemy_perceived_contacts", "squad_reports", "_pending_intel", "_pending_reports", "_pending_orders",
	"support_requests", "_next_request_id", "reserves", "losses", "village_hold_sec", "hq_threat_sec",
	"sector_result", "sector_reason", "last_man_fell", "_attrition_accum_sec", "_acting_cmd_accum_sec", "enemy_plan", "quiet_until"
]

static func _copy(value: Variant) -> Variant:
	return value.duplicate(true) if value is Dictionary or value is Array else value

func capture_state() -> Dictionary:
	var snap: Dictionary = {}
	for key in SNAPSHOT_KEYS:
		snap[key] = _copy(get(key))
	snap["layout"] = SectorLayout.ID
	snap["supply"] = supply.capture()
	snap["infantry"] = infantry.capture()
	snap["air"] = air.capture()
	snap["armor"] = armor.capture()
	snap["bombs"] = bombs.capture()
	snap["base"] = base.capture()
	snap["rear"] = GameState.backline.duplicate()
	snap["front"] = GameState.forward.duplicate()
	snap["pit_shells"] = GameState.artillery_shell_crates
	return snap

## Makes a snapshot the live sector. The caller has already chosen the layout with SectorLayout.use().
func restore_state(snap: Dictionary) -> void:
	reset_vertical_slice_state(false)
	for key in SNAPSHOT_KEYS:
		if not snap.has(key):
			continue
		var mine: Variant = get(key)
		if mine is Array:
			mine.assign(_copy(snap[key])) # keeps the array's declared element type
		else:
			set(key, _copy(snap[key]))
	supply.restore(snap.get("supply", {}))
	infantry.restore(snap.get("infantry", {}))
	air.restore(snap.get("air", {}))
	armor.restore(snap.get("armor", {}))
	bombs.restore(snap.get("bombs", {}))
	GameState.backline = Stores.from(snap.get("rear", Stores.START_REAR))
	GameState.forward = Stores.from(snap.get("front", Stores.START_FORWARD))
	GameState.artillery_shell_crates = int(snap.get("pit_shells", Stores.START_PIT_SHELLS))
	for bp in trenches.values():
		terrain.add_trench(bp)
	for c in craters:
		terrain.add_crater(Vector2(c["pos"].x, c["pos"].z), float(c["radius_m"]), float(c["radius_m"]) * CRATER_DEPTH_SHARE)
	base.restore(snap.get("base", {}))
	for ent in entities.values():
		if ent["kind"] == "infantry":
			infantry.fill_defaults(ent)
	sector_reset.emit()

# ------------------------------------------------------------------ campaign and headquarters

## Opens a new war. Toggles are read from GameState, which the campaign menu has already set (D5).
## `setup` is what TheatreSim.open() takes: {} is an established front with two squads a side, the way
## saves from before v0.3 began; {"opening": "outpost"} is a camp with a handful of men, to be built up.
func start_campaign(campaign_seed: int, biome: String = "europe_farmland", setup: Dictionary = {}) -> void:
	next_man = 0
	GameState.sim_seconds = 7.0 * 3600.0
	GameState.radio_queue.clear()
	relocation = {}
	settling_sec = 0.0
	in_transit = false
	sitreps.clear()
	theatre = TheatreSim.new(self)
	theatre.open(campaign_seed, biome, setup)
	watch_theatre()
	people.open(campaign_seed)
	GameState.set_mode(GameState.Mode.HQ_ON_FOOT)
	sector_changed.emit(theatre.active_id)
	possession_changed.emit("", "hq_commander")
	campaign_started.emit()

## Connects the parts that follow the whole war. Also called after loading a save.
func watch_theatre() -> void:
	theatre.soldier_died.connect(func(ent: Dictionary, sector_name: String) -> void: people.on_death(ent, sector_name, false))

## Orders headquarters to pack up. Until the lorry is loaded, and for a while after arrival, messages
## take longer and orders get garbled (docs/02).
func order_relocation(to_id: String) -> String:
	if theatre == null or not relocation.is_empty():
		return "Headquarters is already packing."
	if to_id == theatre.active_id or theatre.sectors.get(to_id, {}).get("owner", "") != "contested":
		return "Headquarters can only move to another part of the front."
	relocation = {"to": to_id, "remaining": PACK_UP_SEC}
	GameState.post_radio("Command", "Headquarters is packing up for %s." % theatre.sectors[to_id]["name"], "ORDER", SectorLayout.grid_ref(SectorLayout.HQ))
	return "Packing up. The lorry leaves in %.0f minutes." % (PACK_UP_SEC * GameState.CLOCK_SEC_PER_SECTOR_SEC / 60.0)

func cancel_relocation() -> void:
	relocation = {}

func relocation_ready() -> bool:
	return not relocation.is_empty() and float(relocation["remaining"]) <= 0.0 and possessed_entity_id == "hq_commander"

## First half of a move: the live sector goes back to being a Tier 2 battle.
func leave_sector() -> Dictionary:
	if possessed_entity_id != "hq_commander":
		entities[possessed_entity_id]["controller"] = "AI"
		possessed_entity_id = "hq_commander"
	in_transit = true
	var group := theatre.pack_headquarters()
	entities = group.duplicate() # the player keeps his body; everyone else is on the theatre's books
	squads = {}
	return group

## The war while headquarters is on the road. Call in slices, so the screen never freezes.
func travel_step(clock_hours: float) -> void:
	resting = true
	var seconds := clock_hours * 3600.0 / GameState.CLOCK_SEC_PER_SECTOR_SEC
	while seconds > 0.0:
		var step := minf(REST_STEP_SEC, seconds)
		seconds -= step
		GameState.sim_seconds += step * GameState.CLOCK_SEC_PER_SECTOR_SEC
		theatre.tick(step)
		people.tick(step)
	resting = false

## Second half: the destination becomes the live sector.
func enter_sector(to_id: String, group: Dictionary) -> String:
	var id := theatre.arrive(to_id, group)
	in_transit = false
	relocation = {}
	settling_sec = SETTLE_SEC
	sector_changed.emit(id)
	possession_changed.emit("", "hq_commander")
	return id

## Puts the headquarters group in its place and every man on his slot after a sector becomes live.
func settle_after_move() -> void:
	possessed_entity_id = "hq_commander"
	sector_result = ""
	sector_reason = ""
	village_hold_sec = 0.0
	hq_threat_sec = 0.0
	var commander: Dictionary = entities.get("hq_commander", {})
	if not commander.is_empty():
		commander["pos"] = infantry.ground_pos(Vector2(1.5, 1.6))
		commander["order_target"] = commander["pos"]
		commander["yaw_rad"] = 0.0
		commander["controller"] = "PLAYER"
	for spot in [["logi_truck_1", SectorLayout.TRUCK_YARD], ["gun_105mm_1", SectorLayout.GUN_PIT]]:
		if entities.has(spot[0]):
			entities[spot[0]]["pos"] = Vector3(spot[1].x, terrain.height_at(spot[1].x, spot[1].y), spot[1].y)
	base.park_vehicles()
	if entities.has("gun_105mm_1"):
		entities["gun_105mm_1"]["target"] = Vector2.INF
		_lay_gun(entities["gun_105mm_1"], GUN_REGISTRATION_AZIMUTH_DEG, GUN_REGISTRATION_RANGE_M)
	if entities.has("logi_truck_1"):
		entities["logi_truck_1"]["yaw_rad"] = -PI * 0.5
	for squad in squads.values():
		assign_slots(squad)
	var scatter := RandomNumberGenerator.new()
	scatter.seed = squads.size() * 7919 + entities.size()
	for ent in entities.values():
		if ent["kind"] != "infantry" or ent["id"] == "hq_commander":
			continue
		ent["last_shot_sec"] = -999.0
		if ent["status"] == "ok":
			ent["pos"] = ent["order_target"]
		else: # those who fell in the abstract battle lie between the lines
			ent["pos"] = infantry.ground_pos(Vector2(
				scatter.randf_range(SectorLayout.ALPHA_START.x + 20.0, SectorLayout.EAST_1_START.x - 20.0),
				SectorLayout.road_point(SectorLayout.road_project(SectorLayout.MID_NORTH)).y + scatter.randf_range(-90.0, 90.0)))

## How long a message to or from headquarters takes right now.
func comms_latency_sec() -> float:
	var usual := EraLoader.get_comms_latency_sec() * base.comms_factor()
	if not relocation.is_empty():
		return usual * PACKING_LATENCY
	return usual * (SETTLING_LATENCY if settling_sec > 0.0 else 1.0)

func _tick_headquarters(dt: float) -> void:
	settling_sec = maxf(0.0, settling_sec - dt)
	if not relocation.is_empty():
		relocation["remaining"] = float(relocation["remaining"]) - dt

## Starts the sector again from the opening situation, stocks included.
func start_new_sector() -> void:
	GameState.reset_stocks()
	reset_vertical_slice_state()
	GameState.set_mode(GameState.Mode.HQ_ON_FOOT)
	possession_changed.emit("", "hq_commander")

## Nothing moves any more: the sector is decided and headquarters has yet to leave, or the war is over.
func stands_still() -> bool:
	return not sector_result.is_empty() or (theatre != null and not theatre.result.is_empty())

func _process(delta: float) -> void:
	var scaled_delta := delta * GameState.time_speed
	if scaled_delta <= 0.0 or in_transit or stands_still():
		return
	while scaled_delta > 0.0 and not stands_still(): # a slow frame at 4x must not become one long step
		var step := minf(scaled_delta, MAX_STEP_SEC)
		step_simulation(step)
		scaled_delta -= step

## Deterministic simulation step (callable directly in headless unit tests).
func step_simulation(scaled_delta: float) -> void:
	sector_time += scaled_delta
	_tick_handoff_grace_and_suppression(scaled_delta)
	_tick_acting_ai_commander(scaled_delta)
	supply.tick(scaled_delta)
	base.tick(scaled_delta)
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
	_launcher_accum += scaled_delta
	if _launcher_accum >= 1.0:
		LauncherSim.tick(self, _launcher_accum)
		_launcher_accum = 0.0
	air.tick(scaled_delta)
	armor.tick(scaled_delta)
	bombs.tick(scaled_delta)
	_tick_pending_intel(scaled_delta)
	infantry.tick_cover_and_spotting(scaled_delta)
	infantry.tick_squads(scaled_delta)
	_tick_requests_and_smoke(scaled_delta)
	_tick_enemy_supply(scaled_delta)
	_tick_frontline_attrition(scaled_delta)
	people.tick(scaled_delta)
	_tick_objective(scaled_delta)
	_tick_headquarters(scaled_delta)
	if theatre != null:
		theatre.tick(scaled_delta)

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
		supply.hand_back(prev)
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
	var ours: bool = squads[squad_id]["faction"] == "friendly"
	if ours and theatre != null:
		theatre.count("orders")
	if ours and not relocation.is_empty():
		target += Vector2.from_angle(infantry.rng.randf() * TAU) * infantry.rng.randf() * GARBLED_ORDER_M
	_pending_orders.append({"squad": squad_id, "order": order, "target": target, "deliver_in_sec": comms_latency_sec() if ours else EraLoader.get_comms_latency_sec()})
	if ours:
		GameState.post_radio("Command", "%s, %s at %s." % [squads[squad_id]["name"], ORDER_WORDS.get(order, order.to_lower()), SectorLayout.grid_ref(target)], "ORDER", SectorLayout.grid_ref(target))

const ORDER_WORDS: Dictionary = {"HOLD": "hold", "ADVANCE": "attack", "FALLBACK": "pull back and hold", "EXCAVATE": "dig in", "FOLLOW": "follow me", "REST": "come off the line and get some rest"}
const REST_AREA := Vector2(-24.0, 22.0) # behind the headquarters dugout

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
	return absf(float(ent["pos"].x)) < SectorLayout.FORWARD_DEPOT.x + 48.0 or squads.get(ent["squad"], {}).get("order", "") == "FOLLOW"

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
	squad["off_line"] = order == "REST"
	squad["order"] = "FALLBACK" if order == "REST" else order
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
	var trench := _post_near(center, 14.0, String(squad["order"]) == "EXCAVATE")
	var across := facing.orthogonal()
	var taken: Array[Vector2] = []
	for i in range(members.size()):
		var slot: Vector2
		if not trench.is_empty():
			var a: Vector2 = trench["a"]
			var b: Vector2 = trench["b"]
			slot = a.lerp(b, (i + 0.5) / members.size())
			if Fieldworks.kind_of(trench) == "sandbags":
				slot -= facing * 1.1 # behind the wall, not on it
		else:
			slot = terrain.find_cover(center + across * (i - (members.size() - 1) * 0.5) * 6.0 * EraLoader.spread_factor(), facing)
			for other in taken:
				if slot.distance_to(other) < 2.0:
					slot += across * 3.0
		taken.append(slot)
		members[i]["order"] = squad["order"]
		members[i]["order_target"] = infantry.ground_pos(slot)

# ------------------------------------------------------------------ contacts and squad reports

## Called when a soldier sees an enemy. His side's HQ learns about it only after comms latency.
func report_contact(spotter: Dictionary, seen: Dictionary) -> void:
	_queue_intel_observation(seen["id"], seen["display_name"], seen["pos"], spotter["display_name"], comms_latency_sec() if spotter["faction"] == "friendly" else EraLoader.get_comms_latency_sec(), spotter["faction"])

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

const CONTACT_REPEAT_SEC: float = 20.0 # five minutes on the clock
var _contact_said: Dictionary = {} # [spotter, grid] -> sector time of the last message

func _tick_pending_intel(scaled_delta: float) -> void:
	if _pending_intel.is_empty():
		return
	var still_waiting: Array[Dictionary] = []
	var fresh: Dictionary = {} # [spotter, grid] -> how many new men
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
			var what := [rep["spotter"], SectorLayout.grid_ref(p)]
			fresh[what] = int(fresh.get(what, 0)) + 1
		intel_updated.emit(rep)
	_pending_intel = still_waiting
	for what in fresh:
		if sector_time - float(_contact_said.get(what, -INF)) >= CONTACT_REPEAT_SEC: # one message, however many come into view
			_contact_said[what] = sector_time
			GameState.post_radio(what[0], "Contact, %s.%s" % [what[1], "" if fresh[what] == 1 else " %d men." % fresh[what]], "CONTACT", what[1])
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
		"kind": "status", "deliver_in_sec": maxf(0.0, comms_latency_sec() if squad["faction"] == "friendly" else EraLoader.get_comms_latency_sec()),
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

## Manual truck crate transfer at a depot (D11). `only` names one kind of crate to load; empty means
## whatever the front lacks most.
func transfer_truck_cargo(entity_id: String = "logi_truck_1", only: String = "small_arms") -> String:
	return supply.transfer(entity_id, only)

func depot_distance(depot: Vector3, entity_id: String = "logi_truck_1") -> float:
	return supply.distance(Vector2(depot.x, depot.z), entity_id)

## One crate from a side's forward stock. Both sides live on finite stocks. Where we have built depots of
## our own, the nearest one to `near` that has the crate gives it.
func draw_crate(faction: String, kind: String, near: Vector2 = Vector2.INF) -> bool:
	var stock: Dictionary = GameState.forward if faction == "friendly" else enemy_forward
	if faction == "friendly" and base.active and (near != Vector2.INF or int(stock[kind]) <= 0):
		var dump := base.nearest_dump(kind, near if near != Vector2.INF else SectorLayout.HQ)
		if not dump.is_empty():
			stock = dump["stock"]
	if int(stock[kind]) <= 0:
		return false
	stock[kind] = int(stock[kind]) - 1
	if faction == "friendly":
		logistics_updated.emit()
	return true

## One crate of ammunition from a side's forward stock into a squad cache.
func take_supply_crate(squad: Dictionary) -> bool:
	if draw_crate(squad["faction"], "small_arms", squad["target"]):
		squad["ammo_warned"] = false
		return true
	if squad["faction"] == "friendly" and not bool(squad["ammo_warned"]):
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
	return place_work("trench", a, b)

## Why nothing can be built from a to b, in plain words, or "" when it can.
func work_problem(kind: String, a: Vector2, b: Vector2) -> String:
	var spec: Dictionary = Fieldworks.KINDS[kind]
	if not EraLoader.allows_work(kind):
		return "This army has no %s." % String(spec["label"]).to_lower()
	if not Fieldworks.is_spot(kind) and a.distance_to(b) < float(spec["min"]):
		return "Too short. Draw at least %d m." % int(spec["min"])
	b = a + (b - a).limit_length(float(spec["max"]))
	for i in range(ceili(a.distance_to(b)) + 1):
		var p := a.move_toward(b, i)
		if terrain.obstacle_at(p.x, p.y) == SectorTerrain.Obstacle.BUILDING:
			return "There is a building in the way."
	return ""

## Any fieldwork sketched on the Map Table or called for on the ground. Pits and bunkers are spots: they
## take their place from the middle of the line. Empty when work_problem() has something to say.
func place_work(kind: String, a: Vector2, b: Vector2) -> Dictionary:
	var spec: Dictionary = Fieldworks.KINDS[kind]
	if not work_problem(kind, a, b).is_empty():
		return {}
	if Fieldworks.is_spot(kind):
		var half := ((b - a).normalized() if a.distance_to(b) > 0.5 else Vector2.DOWN) * float(spec["max"]) * 0.5
		var mid := (a + b) * 0.5
		a = mid - half
		b = mid + half
	else:
		b = a + (b - a).limit_length(float(spec["max"]))
	var number := 1
	for bp in trenches.values():
		if Fieldworks.kind_of(bp) == kind:
			number += 1
	return _add_trench("%s_%d" % [kind, trenches.size() + 1], "%s %d" % [spec["label"], number], a, b, kind)

func _add_trench(trench_id: String, label: String, a: Vector2, b: Vector2, kind: String = "trench") -> Dictionary:
	if trenches.has(trench_id):
		return trenches[trench_id]
	var mid := (a + b) * 0.5
	var bp := {
		"id": trench_id, "label": label, "kind": kind, "integrity": 1.0, "a": a, "b": b,
		"center": Vector3(mid.x, 0.0, mid.y), "length_m": a.distance_to(b),
		"progress": 0.0, "excavated": false, "crates_owed": Fieldworks.crates_for(kind, a.distance_to(b))
	}
	trenches[trench_id] = bp
	terrain.add_trench(bp)
	GameState.post_radio("Command", "%s marked at %s." % ["Trench line" if kind == "trench" else String(Fieldworks.KINDS[kind]["label"]), SectorLayout.grid_ref(mid)], "ORDER", SectorLayout.grid_ref(mid))
	trench_updated.emit(trench_id, bp)
	return bp

func get_active_unexcavated_trench() -> Dictionary:
	for bp in trenches.values():
		if not bool(bp["excavated"]):
			return bp
	return {}

## Nearest work to man or, with `any`, to build. Nobody is posted in the wire.
func _post_near(p: Vector2, radius: float, any: bool) -> Dictionary:
	var best: Dictionary = {}
	var best_dist := radius
	for bp in trenches.values():
		if Fieldworks.kind_of(bp) in ["wire", "netting"] and (bool(bp["excavated"]) or not any):
			continue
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
	_repair_accum += scaled_delta
	if _repair_accum >= 10.0:
		_repair_accum = 0.0
		_repair_works()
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
			# Digging is hard work: a tired man gets through half as much (docs/04)
			men[bp["id"]] = float(men.get(bp["id"], 0.0)) + 1.0 - 0.6 * maxf(0.0, float(ent["fatigue"]) - 0.2)
			infantry.exert(ent, scaled_delta * 0.0004)
	for tid in men:
		var bp: Dictionary = trenches[tid]
		while int(bp["crates_owed"]) > 0 and draw_crate("friendly", "construction", Vector2(bp["center"].x, bp["center"].z)):
			bp["crates_owed"] = int(bp["crates_owed"]) - 1
		var pace := DIG_MPS_PER_MAN * float(men[tid]) * (1.0 if int(bp["crates_owed"]) == 0 else BARE_DIG_SPEED) / float(Fieldworks.spec(bp)["effort"])
		bp["progress"] = clampf(float(bp["progress"]) + pace * scaled_delta / float(bp["length_m"]), 0.0, 1.0)
		if float(bp["progress"]) >= 1.0:
			bp["excavated"] = true
			var grid := SectorLayout.grid_ref(Vector2(bp["center"].x, bp["center"].z))
			GameState.post_radio("Engineers", "%s finished at %s." % [bp["label"], grid], "SITREP", grid)
			for squad in squads.values():
				var mid := Vector2(bp["center"].x, bp["center"].z)
				if squad["order"] == "EXCAVATE" and (squad["target"] as Vector2).distance_to(mid) < 14.0:
					if Fieldworks.kind_of(bp) == "wire": # step back from the belt before manning the line
						squad["target"] = mid - (squad["facing"] as Vector2) * 16.0
					assign_slots(squad)
		trench_updated.emit(tid, bp)

## Two or more men resting beside a damaged work mend it. One crate of materials restores half its strength.
func _repair_works() -> void:
	for bp in trenches.values():
		if not bool(bp["excavated"]) or Fieldworks.integrity(bp) > 0.75:
			continue
		var hands := 0
		for ent in entities.values():
			if ent["kind"] == "infantry" and ent["faction"] == "friendly" and infantry.is_fit(ent) and not ent["moving"] and float(ent["suppression"]) < 0.1:
				var p := Vector2(ent["pos"].x, ent["pos"].z)
				if p.distance_to(Geometry2D.get_closest_point_to_segment(p, bp["a"], bp["b"])) < 6.0:
					hands += 1
		if hands >= 2 and draw_crate("friendly", "construction", Vector2(bp["center"].x, bp["center"].z)):
			bp["integrity"] = minf(1.0, Fieldworks.integrity(bp) + Fieldworks.REPAIR_PER_CRATE)
			trench_updated.emit(bp["id"], bp)

## Shells wear works down and in the end bring them in on whoever is inside.
func _wear_works(at: Vector2, scale: float) -> void:
	for bp in trenches.values():
		if float(bp["progress"]) <= 0.0:
			continue
		var loss := Fieldworks.shell_wear(Fieldworks.kind_of(bp), at.distance_to(Geometry2D.get_closest_point_to_segment(at, bp["a"], bp["b"])), scale)
		if loss <= 0.0:
			continue
		bp["integrity"] = Fieldworks.integrity(bp) - loss
		if float(bp["integrity"]) <= 0.0:
			_collapse(bp)
		trench_updated.emit(bp["id"], bp)

func _collapse(bp: Dictionary) -> void:
	var mid := ((bp["a"] as Vector2) + (bp["b"] as Vector2)) * 0.5
	if Fieldworks.kind_of(bp) == "bunker" and bool(bp["excavated"]):
		for ent in entities.values():
			if ent["kind"] == "infantry" and ent["status"] == "ok" and Vector2(ent["pos"].x, ent["pos"].z).distance_to(mid) < 2.4:
				infantry.damage(ent, Fieldworks.COLLAPSE_DAMAGE, {}, "buried when the bunker came in")
	bp["integrity"] = 1.0
	bp["excavated"] = false
	bp["progress"] = 0.3 if Fieldworks.kind_of(bp) in ["trench", "pit", "bunker"] else 0.0 # the hole is still there
	bp["crates_owed"] = ceili(Fieldworks.crates_for(Fieldworks.kind_of(bp), float(bp["length_m"])) * 0.5)
	bp["collapses"] = int(bp.get("collapses", 0)) + 1
	var grid := SectorLayout.grid_ref(mid)
	GameState.post_radio("Engineers", "%s at %s has come down. It can be rebuilt." % [bp["label"], grid], "URGENT", grid)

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
		return "Target is outside the gun's range (%.0f m)." % reach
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
		return "Target is outside the gun's range (%.0f m)." % rng
	if not bool(gun.get("breech_loaded", false)) and GameState.artillery_shell_crates <= 0:
		return "No shells left at the gun pit."
	_lay_gun_on(gun, target)
	load_gun_shell(gun_id)
	var answer := fire_gun(gun_id)
	fire_missions_ordered += 1
	_fire_missions.append({"faction": "friendly", "target": target, "rounds": MISSION_ROUNDS - 1, "timer": mission_interval_sec(), "gun": gun_id})
	for other in entities.values(): # every other gun that is manned and in reach joins in
		if other["kind"] != "artillery" or other["id"] == gun_id or other["controller"] != "AI" or not base.gun_is_crewed(other["id"]):
			continue
		var reach := target.distance_to(Vector2(other["pos"].x, other["pos"].z))
		if reach >= GUN_MIN_RANGE_M and reach <= GUN_MAX_RANGE_M:
			_fire_missions.append({"faction": "friendly", "target": target, "rounds": MISSION_ROUNDS, "timer": 1.5, "gun": other["id"]})
	return answer

func mission_interval_sec() -> float:
	return MISSION_INTERVAL_SEC / EraLoader.bracketing_factor()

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
			var gun: Dictionary = entities.get(m["gun"], {})
			if gun.is_empty() or gun["controller"] != "AI" or GameState.artillery_shell_crates <= 0:
				continue
			_lay_gun_on(gun, m["target"] + spread * MISSION_SPREAD_M)
			load_gun_shell(m["gun"])
			fire_gun(m["gun"])
			m["timer"] = mission_interval_sec()
		else:
			enemy_mortar_bombs -= 1
			if enemy_mortar_bombs < 12 and draw_crate("enemy", "shells"):
				enemy_mortar_bombs += MORTAR_BOMBS_PER_CRATE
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
		return "The breech is already loaded."
	if GameState.artillery_shell_crates <= 0:
		return "No shells left at the gun pit."
	GameState.artillery_shell_crates -= 1
	gun["breech_loaded"] = true
	logistics_updated.emit()
	return "Loaded a shell (%d left)." % GameState.artillery_shell_crates

func fire_gun(gun_id: String = "gun_105mm_1") -> String:
	if not entities.has(gun_id):
		return "Artillery piece unavailable."
	var gun: Dictionary = entities[gun_id]
	if not bool(gun.get("breech_loaded", false)):
		return "Breech empty. Press [R] to load a shell."

	gun["breech_loaded"] = false
	gun["shells_fired"] = int(gun.get("shells_fired", 0)) + 1
	if theatre != null:
		theatre.count("shells")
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
	_launch({"impact_pos": impact, "flight_remaining": flight_sec, "faction": "friendly", "scale": EraLoader.gun_scale(), "kind": "105mm", "aim": aim, "gun_pos": gun["pos"]})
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
	if shell["kind"] != "grenade": # too small to leave a hole worth keeping
		var crater := {
			"pos": impact_pos, "radius_m": 2.4 * scale, "sim_time": GameState.sim_seconds,
			"reported": false, "faction": shell["faction"]
		}
		craters.append(crater)
		if craters.size() > MAX_CRATERS:
			_forget_oldest_crater()
		terrain.add_crater(at, 2.4 * scale, 0.95 * scale)
		crater_added.emit(crater)
	var ground := Vector3(at.x, terrain.base_height_at(at.x, at.y), at.y)
	if not resting:
		explosion.emit({"pos": ground, "scale": scale, "kind": shell["kind"]})
		# D14: Speed-of-sound propagation back to listener
		AudioAcoustics.queue_world_sound("%s_impact" % shell["kind"], ground, scale)

	for ent in entities.values():
		if ent["kind"] != "infantry" or ent["status"] == "dead" or infantry.in_dugout(ent):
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
			infantry.damage(ent, CombatModel.blast_damage(dist, exposed, scale) * (1.0 - terrain.overhead_at(p)))
	_wear_works(at, scale)
	base.on_blast(at, scale)
	armor.on_blast(at, shell)

	if shell["faction"] != "friendly" or shell["kind"] == "grenade":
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
			"text": "Shell splash observed at %s. %s" % [SectorLayout.grid_ref(at), _correction_words(miss)],
			"crater_index": craters.size() - 1, "deliver_in_sec": maxf(0.0, comms_latency_sec())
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

## Reports still on their way name craters by position in the list, so they move down one.
func _forget_oldest_crater() -> void:
	craters.pop_front()
	for rep in _pending_reports:
		if rep.has("crater_index"):
			rep["crater_index"] = maxi(0, int(rep["crater_index"]) - 1)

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
	if theatre != null:
		theatre.count("%s_losses" % ent["faction"])
	if ent["faction"] == "friendly" and ent["id"] != "hq_commander" and count_fit("friendly") == 0:
		last_man_fell = true
	if ent["faction"] == "friendly" and ent["id"] != "hq_commander" and not resting and squads.has(ent["squad"]):
		var squad: Dictionary = squads[ent["squad"]]
		var words := "%s is hit. We have %d fit." % [ent["person"], get_squad_members(ent["squad"]).size()] if Formations.is_line(squad) else "%s is hit." % ent["person"]
		GameState.post_radio(squad["name"], words, "CASUALTY", SectorLayout.grid_ref(Vector2(ent["pos"].x, ent["pos"].z)))
	if ent["id"] != possessed_entity_id:
		return
	if ent["id"] != "hq_commander":
		# Commander-bound rule (D6): the soldier falls, the player wakes up at HQ.
		var text := "%s (%s) is down." % [ent["person"], ent["display_name"]]
		ent["controller"] = "AI"
		swap_to_entity("hq_commander")
		player_fell.emit(ent["id"], text)
	elif GameState.permadeath_enabled:
		if theatre != null: # D6: this one death ends the campaign
			theatre.end_war("defeat", "The Commander was killed at %s. The campaign ends with them." % SectorLayout.VILLAGE_NAME)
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
	if ours_in_village >= CAPTURE_MEN and theirs_in_village == 0:
		village_hold_sec += scaled_delta
	else:
		village_hold_sec = maxf(0.0, village_hold_sec - scaled_delta * 0.5)
	if _count_near("enemy", SectorLayout.HQ, 45.0) >= 2 and _count_near("friendly", SectorLayout.HQ, 60.0) == 0:
		hq_threat_sec += scaled_delta
	else:
		hq_threat_sec = maxf(0.0, hq_threat_sec - scaled_delta)
	_report_objective()
	if village_hold_sec >= CAPTURE_SEC:
		_decide("victory", "%s is ours." % SectorLayout.VILLAGE_NAME)
	elif hq_threat_sec >= CAPTURE_SEC:
		_decide("defeat", "The enemy has overrun the headquarters.")
	elif count_fit("enemy") == 0 and int(reserves["enemy"]) == 0:
		_decide("victory", "The enemy has no men left to hold the sector.")
	elif count_fit("friendly") > 0:
		last_man_fell = false
	elif int(reserves["friendly"]) == 0 and _is_wiped_out():
		_decide("defeat", "There is nobody left to hold the ridge.")

## A camp without men is not beaten: recruits can come, and the enemy has to walk in first. It is lost
## when the last man in it falls and nobody is on the road there (docs/11).
func _is_wiped_out() -> bool:
	return not base.active or (last_man_fell and base.on_the_road() == 0)

## How the fight for the sector stands: TAKE, HOLDING, CONTESTED (our men are in, so are theirs) or THREAT.
func objective_phase() -> String:
	if hq_threat_sec > 0.0:
		return "THREAT"
	var inside := _count_near("friendly", SectorLayout.VILLAGE, 60.0)
	if inside >= CAPTURE_MEN:
		return "HOLDING" if _count_near("enemy", SectorLayout.VILLAGE, 90.0) == 0 else "CONTESTED"
	return "TAKE"

## The men on the spot call in each turn of the fight once.
func _report_objective() -> void:
	var phase := objective_phase()
	if phase == _said_phase or resting:
		return
	var before := _said_phase
	_said_phase = phase
	var town := SectorLayout.VILLAGE_NAME
	match phase:
		"HOLDING":
			GameState.post_radio(_nearest_squad_name(SectorLayout.VILLAGE), "We're in %s and it's clear. Ten minutes and we'll have it nailed down." % town, "SITREP", SectorLayout.grid_ref(SectorLayout.VILLAGE))
		"CONTESTED":
			GameState.post_radio(_nearest_squad_name(SectorLayout.VILLAGE), "We're in %s, but they still have men here." % town, "CONTACT", SectorLayout.grid_ref(SectorLayout.VILLAGE))
		"THREAT":
			GameState.post_radio("Sentry", "They're at the headquarters! We need men back here now.", "URGENT", SectorLayout.grid_ref(SectorLayout.HQ))
		"TAKE":
			if before in ["HOLDING", "CONTESTED"]:
				GameState.post_radio("Command", "We no longer have enough men in %s to hold it." % town, "URGENT", SectorLayout.grid_ref(SectorLayout.VILLAGE))

func _nearest_squad_name(at: Vector2) -> String:
	var best := ""
	for id in squad_ids("friendly"):
		if not get_squad_members(id).is_empty() and (best.is_empty() or squad_center(id).distance_to(at) < squad_center(best).distance_to(at)):
			best = id
	return squads[best]["name"] if not best.is_empty() else "Command"

func _count_near(faction: String, at: Vector2, radius: float) -> int:
	var n := 0
	for ent in entities.values():
		if ent["faction"] == faction and infantry.is_fit(ent) and ent["id"] != "hq_commander" and Vector2(ent["pos"].x, ent["pos"].z).distance_to(at) <= radius:
			n += 1
	return n

func _decide(result: String, reason: String) -> void:
	sector_result = result
	sector_reason = reason
	if theatre != null and not (result == "defeat" and entities.get("hq_commander", {}).get("status", "ok") != "ok"):
		theatre.capture(theatre.active_id, "friendly" if result == "victory" else "enemy")
	# From here on the live sector is only the picture behind the sitrep; its men have moved on
	sector_decided.emit(result, reason)

# ------------------------------------------------------------------ background ticks

func _tick_handoff_grace_and_suppression(scaled_delta: float) -> void:
	for ent in entities.values():
		var grace := float(ent.get("handoff_grace_sec", 0.0))
		if grace > 0.0:
			ent["handoff_grace_sec"] = maxf(0.0, grace - scaled_delta)
		var supp := float(ent.get("suppression", 0.0))
		if supp > 0.0:
			ent["suppression"] = maxf(0.0, supp - scaled_delta * 0.12 * (InfantrySim.morale_factor(ent) if ent["kind"] == "infantry" else 1.0))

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

const TRUCK_ROAD_MPS: float = 12.5 # assumption: about 45 km/h on a rutted farm road
const TRUCK_FIELD_MPS: float = 5.5 # assumption: about 20 km/h over wet pasture
const TRUCK_FORD_M: float = 0.75 # assumption: deeper water than this drowns the engine
const TRUCK_WHEELBASE_M: float = 3.6 # assumption: matches the model, not a named vehicle

## Player at the wheel. Hedges, walls, woods and deep water stop a truck. Returns how hard it just hit something.
func drive_truck(throttle: float, steer: float, dt: float, truck_id: String = "logi_truck_1") -> float:
	var truck: Dictionary = entities[truck_id]
	if supply.under_repair(truck, dt):
		return 0.0
	var p := Vector2(truck["pos"].x, truck["pos"].z)
	var speed := float(truck.get("speed", 0.0))
	var firm: bool = not (terrain.surface_at(p.x, p.y) in [SectorTerrain.Surface.FIELD, SectorTerrain.Surface.WATER])
	var top := TRUCK_ROAD_MPS if firm else TRUCK_FIELD_MPS * (1.0 - 0.35 * WeatherModel.rain(GameState.sim_seconds))
	if float(truck["fuel"]) <= 0.0:
		top *= SupplySim.EMPTY_TANK_SPEED
	var wanted := throttle * (top if throttle >= 0.0 else 3.0)
	var braking := signf(throttle) != signf(speed) and absf(speed) > 0.3
	speed = move_toward(speed, wanted, dt * (6.5 if braking else (2.6 if absf(throttle) > 0.05 else 1.6)))
	truck["steer"] = move_toward(float(truck.get("steer", 0.0)), steer * 0.55 / (1.0 + absf(speed) * 0.09), dt * 1.4)
	var yaw := float(truck["yaw_rad"]) + speed * tan(float(truck["steer"])) / TRUCK_WHEELBASE_M * dt
	var ahead := Vector2(-sin(yaw), -cos(yaw))
	var next := p + ahead * speed * dt
	var nose := next + ahead * signf(speed) * 3.0
	var hit := 0.0
	var blocked := terrain.obstacle_at(nose.x, nose.y) != SectorTerrain.Obstacle.NONE and terrain.obstacle_at(p.x, p.y) == SectorTerrain.Obstacle.NONE
	if blocked or terrain.depth_at(nose) > maxf(TRUCK_FORD_M, terrain.depth_at(p)):
		hit = absf(speed)
		speed = 0.0
		next = p
	truck["speed"] = speed
	truck["yaw_rad"] = yaw
	truck["pos"] = Vector3(next.x, terrain.height_at(next.x, next.y), next.y)
	supply.burn_fuel(truck, speed * dt)
	bombs.driven_over(truck, p, next)
	return hit

## The enemy lives on finite crates too: his lorry brings some forward while his rear stock lasts (D11).
func _tick_enemy_supply(scaled_delta: float) -> void:
	_enemy_convoy_accum += scaled_delta
	if _enemy_convoy_accum < ENEMY_CONVOY_SEC:
		return
	_enemy_convoy_accum -= ENEMY_CONVOY_SEC
	Stores.move(enemy_rear, enemy_forward, "small_arms", ENEMY_CONVOY_CRATES)
	var others := SupplySim.DEFAULT_POLICY.duplicate()
	others.erase("small_arms")
	var load := Stores.plan_load(enemy_forward, others, enemy_rear, 5)
	for kind in load:
		Stores.move(enemy_rear, enemy_forward, kind, int(load[kind]))

func _tick_frontline_attrition(scaled_delta: float) -> void:
	# Ongoing skirmish ammo consumption scales cleanly during Map Table / Bunk fast-forward (D4, D11).
	# Two squads' worth of patrols and sentries use a crate each 45 seconds; more squads use more.
	if sector_time < quiet_until:
		return
	_attrition_accum_sec += scaled_delta * (maxf(0.5, squad_ids("friendly").size() * 0.5) if base.active else 1.0)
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
