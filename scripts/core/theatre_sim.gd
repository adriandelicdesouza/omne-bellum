class_name TheatreSim
extends RefCounted
## The whole war (D7, D10, D11): fifteen sectors in three rows, our capital in the west and theirs in
## the east. One sector is live (Tier 1, SectorSim). The other contested ones run as Tier 2 battles on
## their own snapshots, and mines, refinery, factory, convoys and recruits run as a Tier 3 flow graph.
## SectorSim owns this object and steps it on its own clock.

signal changed()
signal campaign_decided(result: String, reason: String)
## Fighting elsewhere, placed where it would be heard from the live sector (D14).
signal battle_heard(kind: String, pos: Vector3, strength: float)
signal soldier_died(ent: Dictionary, sector_name: String)

const COLS: int = 5 # of a war without a generated country; ask `cols` and `rows` for this war's
const ROWS: int = 3
const MOST_COLS: int = 25 # hexagons 4 km across: 100 by 100 km
const MOST_ROWS: int = 29
const FLOW_SEC: float = 45.0 # D10: 30-60 s strategic tick
const PLAN_SEC: float = 60.0
const CONVOY_LEG_SEC: float = 75.0
const TRAVEL_CLOCK_HOURS: float = 2.0
# assumption: a captured town takes most of a day to dig in, bring up guns and feel out the next one
const CONSOLIDATE_SEC: float = 2400.0
const COUNTER_ATTACK_SEC: float = 5760.0 # a side driven out of a whole row comes back a day later
const CONVOY_CRATES: int = 20
const OUTPOST_MANPOWER: float = 230.0 # assumption: an army that is still to be built needs more men behind it
const OUTPOST_RESERVES: Dictionary = {"friendly": 0, "enemy": 0}
const CAPITAL_ROW: int = 1
const RESERVE_LEVEL: int = 8
const BROKEN_MORALE: float = 0.2 # assumption: below this an army gives up even with men still in the line
const PRIORITY_RESERVES: int = 4 # assumption: how many more men wait behind the front that comes first
# assumption: production and manpower, set so that three quiet fronts are kept supplied and three
# busy ones are not
const MINE_ORE: float = 4.0
const SCRAP_ORE: float = 1.5
const WELL_OIL: float = 4.0
const FACTORY_CRATES: int = 5
const START_MANPOWER: float = 150.0
const RECRUITS_PER_FLOW: float = 0.3
# assumption: a country gives its last recruits over the third and fourth day, so no war lasts for ever
const RECRUITS_THIN_SEC: float = 48.0 * 240.0 # 48 h on the clock
const RECRUITS_END_SEC: float = 96.0 * 240.0
const SPENT_PER_FLOW: float = 0.8 # assumption: men the depots lose to sickness and other duties once nobody replaces them
const SAVE_MEN_BELOW: float = 30.0 # assumption: with fewer recruits waiting the enemy stops trying his luck
const HEART_PER_FLOW: float = 0.004 # assumption: from steady to broken in about a day
const HEART_PER_SECTOR: float = 0.05 # assumption: what a sector gained or lost does to an army's resolve
const SECTOR_KINDS: Array = [ # by row, west to east
	["mine", "town", "town", "town", "mine"],
	["capital", "railhead", "town", "railhead", "capital"],
	["refinery", "town", "town", "town", "refinery"]
]
## What a region in the middle of a generated country gives whoever holds all of it, per flow.
# assumption: about half of what an army's own mine or refinery gives
const HELD_ORE: Dictionary = {"mine": 2.0, "port": 1.5}
const HELD_OIL: Dictionary = {"refinery": 2.0, "port": 1.0}
const KIND_LABELS: Dictionary = {"port": "Port", "mine": "Mine", "capital": "Capital and factory", "refinery": "Refinery", "railhead": "Railhead", "town": "Town"}
const REAR_POLICY: Dictionary = {
	"small_arms": Vector2i(30, 70), "heavy": Vector2i(4, 10), "shells": Vector2i(8, 20), "medical": Vector2i(6, 16),
	"construction": Vector2i(12, 40), "fuel": Vector2i(8, 20), "rations": Vector2i(10, 30)
}
const YARD_POLICY: Dictionary = {
	"small_arms": Vector2i(20, 90), "heavy": Vector2i(6, 24), "shells": Vector2i(12, 50), "medical": Vector2i(6, 24),
	"construction": Vector2i(10, 45), "rations": Vector2i(8, 36)
}
const SQUAD_NAMES: Array = [["charlie", "Charlie"], ["delta", "Delta"], ["alpha", "Alpha"], ["bravo", "Bravo"], ["echo", "Echo"], ["foxtrot", "Foxtrot"]]
const ENEMY_SQUADS: Array = [["north_1", "North-1"], ["north_2", "North-2"], ["east_1", "East-1"], ["east_2", "East-2"], ["south_1", "South-1"], ["south_2", "South-2"]]
const HQ_GROUP: Array[String] = ["hq_commander", "logi_truck_1", "gun_105mm_1"]

var sim: Node
var rng := RandomNumberGenerator.new()
var campaign_seed: int = 0
var cols: int = COLS
var rows: int = ROWS
var generated: bool = false # the regions are windows on a WorldMap (docs/12)
var hex: bool = false # its regions are hexagons of four styles; older wars have square ones
var capital_row: int = CAPITAL_ROW
var biome: String = "europe_farmland"
var sectors: Dictionary = {}
var front_col: Array[int] = [2, 2, 2]
var active_id: String = ""
var left_row: int = -1 # the row headquarters was last in when its sector was decided
var convoys: Array[Dictionary] = []
var industry: Dictionary = {}
var manpower: Dictionary = {}
var morale: Dictionary = {}
var orders: Dictionary = {} # sector id -> HOLD or ATTACK, set by the player for the other fronts
var chronicle: Array[Dictionary] = []
var result: String = ""
var reason: String = ""
var time: float = 0.0
var cautious: bool = false # offline catch-up: nobody starts anything (D6)
var squad_numbers: Dictionary = {}
var lost_rows: Dictionary = {} # row -> when its last sector fell
var priority: Dictionary = {"friendly": "", "enemy": ""} # the front each side feeds first
var tally: Dictionary = {} # what the war has cost and moved so far, for the last report
var lots := RandomNumberGenerator.new() # draws what the enemy has, apart from the dice of the war itself
var opening: String = "" # "outpost" when both sides began with a handful of men and had to build up
var enemy_camps: Dictionary = {} # sector id -> what the enemy has put up behind his line there
var marches: Array[Dictionary] = [] # squads on the road from one front to another
var _next_convoy: int = 1
var _t2_accum: float = 0.0
var _flow_accum: float = 0.0
var _plan_accum: float = 0.0
var _noise_accum: float = 0.0
var _flowing: bool = false
var _bases_due: Array = [] # fronts whose camps are still to be looked after for this flow
var _shares: Dictionary = {}
var _news: Array[Dictionary] = []

func _init(owner_sim: Node) -> void:
	sim = owner_sim

## Adds to the war's running totals. Keys are free: a save from before one existed starts it at 0.
func count(what: String, n: int = 1) -> void:
	tally[what] = int(tally.get(what, 0)) + n

static func sector_id(col: int, row: int) -> String:
	return "c%dr%d" % [col, row]

# ------------------------------------------------------------------ opening a campaign

## `setup`: {"opening": "outpost" or "", "tension": clock hours before the enemy usually stirs, drawn anew for
## every front, or "quiet_hours": exactly that long, "lift": what the player loaded, see Deployment, "country": Vector2i(columns, rows) for a generated
## country of that size, "hex": true for one of hexagons}.
func open(new_seed: int, new_biome: String, setup: Dictionary = {}) -> void:
	opening = String(setup.get("opening", ""))
	var small := opening == "outpost"
	var until := func() -> float:
		var hours := EnemyForce.first_move_hours(lots, float(setup["tension"])) if setup.has("tension") else float(setup.get("quiet_hours", 0.0))
		return hours * 3600.0 / GameState.CLOCK_SEC_PER_SECTOR_SEC
	campaign_seed = new_seed
	biome = new_biome if SectorGenerator.known(new_biome) else "europe_farmland"
	rng.seed = new_seed
	lots.seed = new_seed * 977 + 5
	_lay_out_sectors(setup.get("country", Vector2i.ZERO), bool(setup.get("hex", false)))
	for side in TacticalSim.SIDES:
		industry[side] = {"ore": 18.0, "oil": 9.0, "focus": "", "yard": Stores.from({"small_arms": 30, "heavy": 6, "shells": 14, "medical": 8, "construction": 14, "fuel": 12, "rations": 12})}
		for kind in industry[side]["yard"]:
			industry[side]["yard"][kind] = roundi(int(industry[side]["yard"][kind]) * breadth())
		manpower[side] = (OUTPOST_MANPOWER if small else START_MANPOWER) * breadth() * people()
		morale[side] = 0.75
	active_id = start_id()
	SectorLayout.use(layout_of(active_id))
	GameState.reset_stocks()
	sim.reset_vertical_slice_state(true, sim.NO_SQUADS if small else sim.SLICE_SQUADS, _set_down.bind(setup.get("lift", Deployment.USUAL), until.call()))
	if small:
		sim.supply.enabled = true
	sim.infantry.rng.seed = campaign_seed * 131 + 1944 # or every war's first battle would go the same way
	for row in range(rows):
		if row == capital_row:
			continue
		var rec: Dictionary = sectors[sector_id(cols / 2, row)]
		var snap := _blank_contest()
		if not small:
			for i in range(2):
				_raise_squad(snap, squad_title("friendly", row, i), "friendly")
				_raise_squad(snap, squad_title("enemy", row, i), "enemy")
		else: # each front has a commander of its own, who loaded his lorries as he saw fit
			var ours := Deployment.draw(lots, "")
			_open_camp(snap, row, int(ours["hands"]), int(ours["held"]))
			for men in ours["groups"]:
				_raise_squad(snap, _our_title(snap), "friendly", men)
			snap["rear"] = Stores.from(ours["stock"])
			snap["front"] = Stores.empty()
			var temper := EnemyForce.temper(lots)
			var force := Deployment.draw(lots, temper)
			for men in force["groups"]:
				_raise_squad(snap, _enemy_title(row), "enemy", men)
			snap["reserves"]["enemy"] = force["held"]
			snap["enemy_rear"] = Stores.from(force["stock"])
			snap["enemy_forward"] = Stores.empty()
			_open_enemy_camp(rec["id"], force, temper)
			var quiet: float = until.call()
			snap["quiet_until"] = quiet
			snap["tier2"]["met"] = false
			snap["tier2"]["estimate"] = {"friendly": lots.randi_range(4, 30), "enemy": lots.randi_range(4, 30)} # guesses, and nobody says so aloud
			snap["tier2"]["rest_until"] = {"friendly": 0.0, "enemy": quiet}
		rec["state"] = snap
	var where: Array = contested_ids().map(func(id: String) -> String: return sectors[id]["name"])
	_note("The front opens at %s." % ", ".join(where) if where.size() <= 7 else "The front opens along %d sectors, from %s to %s." % [where.size(), where[0], where[-1]])
	changed.emit()

## Every sector's record. A generated country has as many regions as were asked for; without one the war
## has the fifteen sectors of older campaigns, and saves of those keep their ground.
func _lay_out_sectors(size: Vector2i, hexagons: bool = false) -> void:
	generated = size.x > 0 and size.y > 0
	hex = generated and hexagons
	if generated:
		cols = clampi(size.x | 1, 3, MOST_COLS if hex else 11) # odd, so there is a middle for the war to begin in
		rows = clampi(size.y | 1, 1, MOST_ROWS if hex else 7)
		capital_row = rows / 2
	front_col.assign(range(rows).map(func(_row: int) -> int: return cols / 2))
	var names: Array = SectorGenerator.NAMES[biome].duplicate()
	if hex:
		names = CountryLayout.tile_names(WorldMap.of(campaign_seed, biome, cols, rows, hex), names)
	elif generated:
		names = WorldMap.of(campaign_seed, biome, cols, rows, hex).names(cols * rows, names)
	else:
		for i in range(names.size() - 1, 0, -1): # Fisher-Yates with the campaign's own generator
			var k := rng.randi() % (i + 1)
			var swap: String = names[i]
			names[i] = names[k]
			names[k] = swap
	var middle := cols / 2
	for row in range(rows):
		for col in range(cols):
			var id := sector_id(col, row)
			sectors[id] = {
				"id": id, "col": col, "row": row, "name": names[row * cols + col], "kind": _region_kind(col, row) if generated else SECTOR_KINDS[row][col],
				"owner": "friendly" if col < middle else ("enemy" if col > middle else "contested"),
				"layout": "%s@%d" % [id, campaign_seed] if generated else id, "seed": campaign_seed * 31 + row * 100 + col, "state": {}
			}
			orders[id] = "HOLD"
	if biome == "europe_farmland" and not generated:
		sectors["c2r1"]["layout"] = SectorLayout.NORMANDY["id"]
		sectors["c2r1"]["name"] = SectorLayout.NORMANDY["name"]

## What a region is good for. The capitals face each other along the middle row with the industry of each
## side behind it; what lies between depends on the land.
func _region_kind(col: int, row: int) -> String:
	var home := col == 0 or col == cols - 1
	if row == capital_row:
		return "capital" if home else ("railhead" if absi(col - cols / 2) == 1 else "town")
	if home:
		return "mine" if (row < capital_row) == ((capital_row - row) % 2 != 0) else "refinery"
	var world := WorldMap.of(campaign_seed, biome, cols, rows, hex)
	if col == cols / 2:
		return "town"
	if world.coast_side != 0 and (not hex or world.style_of(col, row) >= WorldMap.Style.TOWN) and row == (rows - 1 if world.coast_side > 0 else 0) and world.dice("port/%d" % col).randf() < 0.5:
		return "port"
	var chance := world.dice("kind/%d/%d" % [col, row]).randf()
	return "mine" if chance < 0.2 else ("refinery" if chance < 0.34 else "town")

## The sector the war begins in.
func start_id() -> String:
	return sector_id(cols / 2, capital_row)

## How much more a broad country produces and drafts than one with three fronts.
func breadth() -> float:
	return rows / float(ROWS)

## How much longer a deep country takes to cross, and so how long its people go on.
func depth() -> float:
	return maxf(1.0, cols / float(COLS))

## A country of hexagons has its people in every tile, so a deep one has more men to give than a shallow one.
# assumption: men to call up grow in step with the depth of the country
func people() -> float:
	return depth() if hex else 1.0

## What one sector means to an army: in a country with three times as many, a third.
func weight() -> float:
	return minf(1.0, COLS * ROWS / float(cols * rows))

## What a tile means to the people at home: losing a city hurts more than losing a few fields.
# assumption: chosen so that a whole country of hexagons adds up to about one for each tile
const STYLE_WORTH: Array[float] = [0.8, 0.9, 1.5, 3.0]

func worth(rec: Dictionary) -> float:
	return STYLE_WORTH[style_of(rec)] if hex else 1.0

func style_of(rec: Dictionary) -> int:
	return WorldMap.of(campaign_seed, biome, cols, rows, hex).style_of(rec["col"], rec["row"])

## What a sector is, in words for the map.
func kind_words(rec: Dictionary) -> String:
	if not hex or rec["kind"] != "town":
		return KIND_LABELS[rec["kind"]]
	return STYLE_WORDS[style_of(rec)]

const STYLE_WORDS: Array[String] = ["Open fields and farms", "Crossroads and supply yard", "Town", "City"]

static func squad_title(side: String, row: int, i: int) -> Array:
	if row < ROWS:
		return (SQUAD_NAMES if side == "friendly" else ENEMY_SQUADS)[row * 2 + i]
	var n := (row - ROWS) * 2 + i
	var called: String = Formations.NAMES[(SQUAD_NAMES.size() + n) % Formations.NAMES.size()] if side == "friendly" else "%s-%d" % [_quarter(row), n % 2 + 3]
	return [called.to_lower().replace("-", "_"), called]

static func _quarter(row: int) -> String:
	return ["North", "East", "South", "West", "Centre", "Reserve", "Coast"][row % 7]

## The first trip to the sector headquarters opens in: the player's own load, and the enemy who is there.
func _set_down(lift: Dictionary, quiet: float) -> void:
	if opening != "outpost":
		return
	sim.base.lift = lift
	var temper := EnemyForce.temper(lots)
	var force := Deployment.draw(lots, temper)
	var sites: Array = layout_of(active_id).get("sites", [])
	for men in force["groups"]:
		sim.post_enemy(_enemy_title(int(sectors[active_id]["row"])), EnemyForce.home(lots, EnemyForce.homes_of(sim.squads), sites), men)
	sim.reserves = {"friendly": 0, "enemy": force["held"]}
	sim.enemy_rear = Stores.from(force["stock"])
	sim.enemy_forward = Stores.empty()
	sim.quiet_until = quiet
	sim.enemy_plan = {"temper": temper, "next_move": quiet, "next_mortar": quiet, "since": 0.0}
	_open_enemy_camp(active_id, force, temper)

## His beds follow from the men he brought, and his builders and carriers sleep in them too.
func _open_enemy_camp(id: String, force: Dictionary, temper: String) -> void:
	var all: int = int(force["hands"]) + int(force["held"])
	for men in force["groups"]:
		all += men
	enemy_camps[id] = {"beds": maxi(Buildings.HQ_BEDS, all), "hands": force["hands"], "work": 0.0, "raised_at": time, "temper": temper}

func _our_title(snap: Dictionary) -> Array:
	var used := squad_names()
	for squads in [snap["squads"], sim.squads]:
		used.append_array(squads.values().map(func(s: Dictionary) -> String: return s["name"]))
	var title := Formations.free_name(used, true) # Alpha and Bravo are left for the units the player forms
	return [Formations.id_of(title), title]

func _enemy_title(row: int) -> Array:
	var called := _enemy_name(row)
	return [called.to_lower().replace("-", "_"), called]

func layout_of(id: String) -> Dictionary:
	var rec: Dictionary = sectors[id]
	if generated:
		return CountryLayout.make(rec["layout"], rec["name"], {"seed": campaign_seed, "biome": biome, "cols": cols, "rows": rows, "hex": hex, "col": rec["col"], "row": rec["row"]}, rec["kind"])
	return SectorGenerator.make(rec["layout"], rec["name"], biome, rec["seed"])

func _blank_contest() -> Dictionary:
	return {
		"base": BaseSim.fresh(opening == "outpost"),
		"entities": {}, "squads": {}, "sector_time": time, "craters": [], "trenches": {}, "enemy_mortar_bombs": sim.START_MORTAR_BOMBS,
		"enemy_rear": Stores.START_REAR.duplicate(), "enemy_forward": Stores.START_FORWARD.duplicate(),
		"rear": Stores.START_REAR.duplicate(), "front": Stores.START_FORWARD.duplicate(), "pit_shells": Stores.START_PIT_SHELLS,
		"reserves": (OUTPOST_RESERVES if opening == "outpost" else sim.START_RESERVES).duplicate(), "losses": {"friendly": 0, "enemy": 0}, "tier2": TacticalSim.fresh_tier2(time)
	}

func _raise_squad(snap: Dictionary, title: Array, faction: String, men: int = InfantrySim.SQUAD_SIZE) -> void:
	var squad: Dictionary = sim.make_squad(title[0], title[1], faction, Vector2.ZERO)
	snap["squads"][title[0]] = squad
	for ent in sim.make_squad_members(squad, men):
		snap["entities"][ent["id"]] = ent

## A camp on another front: men who build, men who wait for a posting, and what its commander wants put up.
func _open_camp(snap: Dictionary, row: int, hands: int, waiting: int) -> void:
	for spec in [[Formations.CAMP, "Camp", "camp", waiting], ["engineers_%d" % (row + 2), "%s Engineers" % Formations.ordinal(row + 2), "engineers", hands]]:
		if snap["squads"].has(spec[0]):
			continue
		var squad: Dictionary = sim.make_squad(spec[0], spec[1], "friendly", Vector2.ZERO)
		squad["branch"] = spec[2]
		squad["next_number"] = 0
		squad["want"] = maxi(1, int(spec[3]))
		snap["squads"][spec[0]] = squad
		for _i in range(int(spec[3])):
			var man: Dictionary = sim.base.new_man(Vector2.ZERO)
			if spec[0] != Formations.CAMP:
				Formations.post(man, snap["entities"], squad)
			snap["entities"][man["id"]] = man
	for kind in ["tent", "tent", "tent", "command"]: # a front nobody visits builds what it needs by itself
		plan_afar(snap["base"], kind)

## Adds a project to a base elsewhere. Its place is settled when headquarters gets there.
func plan_afar(state: Dictionary, kind: String) -> void:
	var id := "b%d" % int(state["next_building"])
	var n := int(state["next_building"])
	state["next_building"] = n + 1
	state["buildings"][id] = {
		"id": id, "kind": kind, "label": "%s %d" % [Buildings.KINDS[kind]["label"], n], "pos": Vector2(-60.0 - 18.0 * (n % 3), -70.0 + 24.0 * (n / 3)), "yaw": 0.0, "progress": 0.0, "built": false,
		"integrity": 1.0, "crates_in": 0, "patch": 0.0, "stock": {}, "since": GameState.sim_seconds, "held": "", "work": 0.0,
		"crates_need": Buildings.crates_for(kind), "labour": Buildings.labour_for(kind), "unplaced": true
	}

## Names of every squad outside the live sector, so that no two share one.
func squad_names() -> Array:
	var out: Array = marches.map(func(m: Dictionary) -> String: return m["squad"]["name"])
	for rec in sectors.values():
		for squad in rec["state"].get("squads", {}).values():
			out.append(squad["name"])
	return out

func _recruit(snap: Dictionary, squad: Dictionary) -> void:
	var gunner := false
	for ent in snap["entities"].values():
		gunner = gunner or (ent["kind"] == "infantry" and ent["squad"] == squad["id"] and ent["status"] == "ok" and ent["role"] == "Machine Gunner")
	squad["next_number"] = int(squad["next_number"]) + 1
	var role := "Rifleman" if gunner else "Machine Gunner"
	var id := "%s_%d_rfl" % [squad["id"], int(squad["next_number"])]
	snap["entities"][id] = sim.infantry.make_soldier(id, squad["id"], squad["faction"], role, "%s-%d %s" % [squad["name"], int(squad["next_number"]), role], Vector2.ZERO)

# ------------------------------------------------------------------ stepping

func contested_ids() -> Array[String]:
	var out: Array[String] = []
	for row in range(rows):
		if front_col[row] >= 0 and front_col[row] < cols:
			out.append(sector_id(front_col[row], row))
	return out

## The same fronts, the ones closest to a row first.
func fronts_near(row: int) -> Array[String]:
	var out := contested_ids()
	out.sort_custom(func(a: String, b: String) -> bool:
		var da := absi(int(sectors[a]["row"]) - row)
		var db := absi(int(sectors[b]["row"]) - row)
		return da < db if da != db else int(sectors[a]["row"]) < int(sectors[b]["row"]))
	return out

func tick(dt: float) -> void:
	if not result.is_empty():
		return
	time += dt
	_deliver_news(dt)
	_plan_accum += dt
	if _plan_accum >= PLAN_SEC:
		_plan_accum -= PLAN_SEC
		_plan()
	_t2_accum += dt
	while _t2_accum >= TacticalSim.TICK_SEC:
		_t2_accum -= TacticalSim.TICK_SEC
		_tick_battles(TacticalSim.TICK_SEC)
	_flow_accum += dt
	while _flow_accum >= FLOW_SEC:
		_flow_accum -= FLOW_SEC
		_flow()
	_keep_bases_due(BASES_AT_ONCE)
	_tick_convoys(dt)
	_tick_marches(dt)

func _tick_battles(dt: float) -> void:
	var ctx := {
		"rng": rng, "era": EraLoader.active_era, "visibility": EraLoader.sight(GameState.sim_seconds),
		"clock": GameState.get_formatted_clock(), "sim_seconds": GameState.sim_seconds, "cautious": cautious, "recruit": _recruit, "policy": sim.supply.policy
	}
	for id in contested_ids():
		if id == active_id:
			continue
		var rec: Dictionary = sectors[id]
		var out := TacticalSim.tick(rec["state"], dt, ctx)
		for side in TacticalSim.SIDES:
			count("%s_losses" % side, int(out["lost"][side]))
		for ent in out.get("dead", []):
			soldier_died.emit(ent, rec["name"])
		_prune_dead(rec["state"])
		for shell in out["shells"]:
			_announce_noise(id, "distant_artillery", float(shell["scale"]))
		if not String(out["taken"]).is_empty():
			capture(id, out["taken"])
			return
	_noise_accum += dt
	if _noise_accum >= 9.0:
		_noise_accum = 0.0
		for id in contested_ids():
			if id != active_id and rng.randf() < float(sectors[id]["state"]["tier2"]["heat"]) * 1.6:
				_announce_noise(id, "distant_battle", 0.8)

## The live sector hears its neighbours from their real direction and distance.
func _announce_noise(id: String, kind: String, strength: float) -> void:
	if active_id.is_empty() or sim.resting:
		return
	var here: Dictionary = sectors[active_id]
	var there: Dictionary = sectors[id]
	var off := Vector2(int(there["col"]) - int(here["col"]), int(there["row"]) - int(here["row"])) * SectorLayout.SIZE_M
	if hex:
		var world := WorldMap.of(campaign_seed, biome, cols, rows, hex)
		off = world.home(there["col"], there["row"]) - world.home(here["col"], here["row"])
	var pos := Vector3(off.x + 440.0 + rng.randfn(0.0, 160.0), 0.0, off.y + rng.randfn(0.0, 260.0))
	battle_heard.emit(kind, pos, strength)
	AudioAcoustics.queue_world_sound(kind, pos, strength)

const MAX_DEAD_KEPT: int = 24

func _prune_dead(snap: Dictionary) -> void:
	var dead: Array[String] = []
	for ent in snap["entities"].values():
		if ent["kind"] == "infantry" and ent["status"] == "dead":
			dead.append(ent["id"])
	for i in range(dead.size() - MAX_DEAD_KEPT):
		snap["entities"].erase(dead[i])

# ------------------------------------------------------------------ plans for the other fronts

## Both sides decide by the same rule from what they know: their own strength and stores exactly, the
## other side only from its last estimate (D12). Our fronts attack only when the player orders it.
func _plan() -> void:
	if cautious:
		return
	_choose_enemy_priority()
	for id in contested_ids():
		if id == active_id:
			continue
		var snap: Dictionary = sectors[id]["state"]
		var t2: Dictionary = snap["tier2"]
		for side in TacticalSim.SIDES:
			if float(snap["sector_time"]) < float(snap.get("quiet_until", 0.0)) or t2["stance"][side] == "ATTACK" or float(snap["sector_time"]) < float(t2["rest_until"][side]):
				continue
			var own := TacticalSim.fit_men(snap, side).size()
			var stock: Dictionary = snap["front"] if side == "friendly" else snap["enemy_forward"]
			var seems := int(t2["estimate"][side])
			# The enemy looks for a weak spot, and now and then tries his luck without one
			var wants: bool = orders[id] == "ATTACK" if side == "friendly" else (own >= seems * 1.2 or (not saves_men("enemy") and rng.randf() < 0.03))
			if wants and own >= 8 and int(stock["small_arms"]) >= 5:
				TacticalSim.order_attack(snap, side)
				if side == "friendly":
					report("%s" % sectors[id]["name"], "We are going in at %s." % sectors[id]["name"], "SITREP")
				else:
					report("%s" % sectors[id]["name"], "Enemy attacking at %s." % sectors[id]["name"], "URGENT")

## The front that gets men and convoys before the others. Choosing it again spreads them evenly.
func set_priority(side: String, id: String) -> void:
	priority[side] = "" if priority[side] == id else id
	changed.emit()

func has_priority(side: String, id: String) -> bool:
	return not id.is_empty() and priority[side] == id

## The enemy feeds the front where he believes he is weakest, judged by his own counts (D12).
func _choose_enemy_priority() -> void:
	var worst := 1.0
	var chosen := ""
	for id in contested_ids():
		if id == active_id: # what he makes of the live sector is in his delayed reports
			var strength := 0
			var full := 1.0
			for squad_id in sim.squad_ids("enemy"):
				var meant := Formations.full_strength(sim.squads[squad_id])
				strength += int(sim.squad_reports.get(squad_id, {}).get("strength", meant))
				full += meant
			if strength / full < worst:
				worst = strength / full
				chosen = id
			continue
		var snap: Dictionary = sectors[id]["state"]
		var ratio := TacticalSim.fit_men(snap, "enemy").size() / maxf(1.0, float(snap["tier2"]["estimate"]["enemy"]))
		if ratio < worst:
			worst = ratio
			chosen = id
	priority["enemy"] = chosen

## The contested sectors in the order a side feeds them.
func _feeding_order(side: String) -> Array[String]:
	var out := contested_ids()
	if out.has(priority[side]):
		out.erase(priority[side])
		out.push_front(priority[side])
	return out

func set_order(id: String, order: String) -> void:
	orders[id] = order
	if order == "HOLD" and id != active_id and not sectors[id]["state"].is_empty():
		sectors[id]["state"]["tier2"]["stance"]["friendly"] = "HOLD"
	changed.emit()

# ------------------------------------------------------------------ the front moves

## A side has won a sector. Its squads follow the retreating enemy into the next one in the row.
func capture(id: String, side: String) -> void:
	var rec: Dictionary = sectors[id]
	var row: int = rec["row"]
	var loser := TacticalSim.other(side)
	var old: Dictionary = sim.capture_state() if id == active_id else rec["state"]
	rec["owner"] = side
	orders[id] = "HOLD"
	count("sectors_won" if side == "friendly" else "sectors_lost")
	morale[side] = minf(1.0, float(morale[side]) + 0.08 * weight() * worth(rec))
	morale[loser] = maxf(0.0, float(morale[loser]) - 0.10 * weight() * worth(rec))
	for ent in old["entities"].values():
		if ent["kind"] == "infantry":
			ent["morale"] = clampf(float(ent["morale"]) + (0.06 if ent["faction"] == side else -0.08), 0.0, 1.0)
	_note("%s falls to %s." % [rec["name"], "us" if side == "friendly" else "the enemy"])
	if side == "friendly":
		report("Division", "%s is ours." % rec["name"], "SITREP")
	else:
		report("Division", "We have lost %s." % rec["name"], "URGENT")
	front_col[row] += 1 if side == "friendly" else -1
	if rec["kind"] == "capital":
		_finish("victory" if side == "friendly" else "defeat", "%s, %s capital, has fallen." % [rec["name"], "the enemy's" if side == "friendly" else "our"])
	var next_col: int = front_col[row]
	if next_col < 0 or next_col >= cols:
		_stand_down(old)
	else:
		var next: Dictionary = sectors[sector_id(next_col, row)]
		next["state"] = _follow_up(old, next["state"], side, row)
		next["owner"] = "contested"
	rec["state"] = _leave_behind(old)
	enemy_camps.erase(id)
	if id == active_id: # its men are on the books of the next sector now (D10)
		left_row = row
		active_id = ""
	if (next_col < 0 or next_col >= cols) and result.is_empty():
		lost_rows[row] = time
	changed.emit()

## A side pushed off the end of a row raises two new squads and comes back for the last sector.
func _counter_attacks() -> void:
	for row in lost_rows.keys():
		if time - float(lost_rows[row]) < COUNTER_ATTACK_SEC:
			continue
		var loser := "friendly" if front_col[row] < 0 else "enemy"
		if float(manpower[loser]) < InfantrySim.SQUAD_SIZE * 2 or float(manpower[TacticalSim.other(loser)]) < 4.0:
			continue
		lost_rows.erase(row)
		front_col[row] = clampi(front_col[row], 0, cols - 1)
		var rec: Dictionary = sectors[sector_id(front_col[row], row)]
		var ground: Dictionary = rec["state"]
		var snap := _blank_contest()
		snap["craters"] = ground.get("craters", [])
		snap["trenches"] = ground.get("trenches", {})
		for i in range(2 if opening != "outpost" else 0):
			for pair in [[squad_title("friendly", row, i), "friendly"], [squad_title("enemy", row, i), "enemy"]]:
				var side: String = pair[1]
				var squad: Dictionary = sim.make_squad(pair[0][0], pair[0][1], side, Vector2.ZERO)
				squad["next_number"] = _highest_number(pair[0][0])
				snap["squads"][pair[0][0]] = squad
				for _n in range(InfantrySim.SQUAD_SIZE):
					if float(manpower[side]) >= 1.0:
						manpower[side] = float(manpower[side]) - 1.0
						_recruit(snap, squad)
		if opening == "outpost":
			if ground.has("base"):
				snap["base"] = ground["base"]
			_open_camp(snap, row, 0, 0)
			for side in TacticalSim.SIDES:
				_call_up(snap, side, front_col[row], row)
		snap["tier2"]["rest_until"] = {"friendly": time + 300.0, "enemy": time + 300.0}
		rec["state"] = snap
		rec["owner"] = "contested"
		_note("%s back into %s." % ["We fight our way" if loser == "friendly" else "The enemy fights his way", rec["name"]])
		report("Division", "%s is in the fight again." % rec["name"], "SITREP")
		changed.emit()

## Numbers are never handed out twice, so a new man can't share an id with one who fell earlier.
func _highest_number(squad_id: String) -> int:
	return int(squad_numbers.get(squad_id, InfantrySim.SQUAD_SIZE))

## Men who can walk go on to the next sector, wounded go back to the depots, and the beaten side finds
## a fresh garrison there. Half of what the loser left in his dumps changes hands.
func _follow_up(old: Dictionary, ground: Dictionary, winner: String, row: int) -> Dictionary:
	var snap := _blank_contest()
	snap["craters"] = ground.get("craters", [])
	snap["trenches"] = ground.get("trenches", {})
	snap["squads"] = old["squads"]
	if opening == "outpost":
		_carry_base_on(snap, old, ground)
	for unit in old["entities"].values(): # lorries and guns that belong to the army move with it
		manpower["friendly"] = float(manpower["friendly"]) + int(unit.get("draft", 0))
		if unit.has("home"):
			snap["entities"][unit["id"]] = unit
			unit.erase("errand")
	for id in old["entities"].keys():
		var ent: Dictionary = old["entities"][id]
		if ent["kind"] != "infantry" or String(ent["squad"]).is_empty() or ent["status"] == "dead":
			continue
		if ent["status"] == "down":
			manpower[ent["faction"]] = float(manpower[ent["faction"]]) + 0.5
			old["entities"].erase(id)
			continue
		old["entities"].erase(id)
		ent["suppression"] = 0.0
		ent["fire_target"] = ""
		ent["visible"] = []
		ent["activity"] = {}
		ent.erase("move_to")
		snap["entities"][id] = ent
	for squad in snap["squads"].values():
		var side: String = squad["faction"]
		var full := Formations.full_strength(squad)
		var want := full if side != winner else full * 2 / 3
		if not Formations.is_line(squad) or (opening == "outpost" and side == "friendly"): # ours come through the camp
			want = 0
		var n := 0
		for ent in snap["entities"].values():
			if ent.get("squad", "") == squad["id"]:
				n += 1
		while n < want and float(manpower[side]) >= 1.0:
			manpower[side] = float(manpower[side]) - 1.0
			_recruit(snap, squad)
			n += 1
		squad["suppress_until"] = 0.0
		squad["cache_rounds"] = maxi(int(squad["cache_rounds"]), InfantrySim.CACHE_CRATE_ROUNDS)
	if opening == "outpost":
		_call_up(snap, TacticalSim.other(winner), front_col[row], row)
	var mine := ["rear", "front"] if winner == "friendly" else ["enemy_rear", "enemy_forward"]
	var his := ["enemy_rear", "enemy_forward"] if winner == "friendly" else ["rear", "front"]
	snap[mine[0]] = Stores.from(old[mine[0]])
	snap[mine[1]] = Stores.from(old[mine[1]])
	for key in his:
		for kind in Stores.KINDS:
			snap[mine[0]][kind] = int(snap[mine[0]][kind]) + int(old[key].get(kind, 0)) / 2
	snap["reserves"][winner] = int(old["reserves"][winner])
	snap["tier2"]["rest_until"] = {"friendly": time + CONSOLIDATE_SEC, "enemy": time + CONSOLIDATE_SEC}
	snap["sector_time"] = time
	if winner == "friendly":
		snap["pit_shells"] = int(old["pit_shells"])
	return snap

## What stays on the ground of a sector the war has passed over: the scars, not the men.
func _leave_behind(old: Dictionary) -> Dictionary:
	var out := {"craters": old["craters"], "trenches": old["trenches"]}
	if opening == "outpost" and old.has("base"):
		out["base"] = old["base"]
	return out

## The camp's rules and its people go with the army. What was built stays where it stands, and is still
## there when the front comes back over it.
func _carry_base_on(snap: Dictionary, old: Dictionary, ground: Dictionary) -> void:
	var state: Dictionary = (ground["base"] as Dictionary).duplicate(true) if ground.has("base") else BaseSim.fresh(true)
	for key in ["ask", "auto_post", "drafted"]:
		state[key] = old.get("base", state).get(key, state[key])
	snap["base"] = state
	snap["quiet_until"] = time + SETTLE_IN_SEC * lots.randf_range(0.4, 1.8)
	for squad in snap["squads"].values():
		squad.erase("home") # a new place in new country
	snap["enemy_plan"] = {"temper": EnemyForce.temper(lots), "next_move": time + SETTLE_IN_SEC, "next_mortar": time + SETTLE_IN_SEC * 0.5, "since": time}

const SETTLE_IN_SEC: float = 480.0 # assumption: two hours before either side is ready to go on
## The deeper an army is pushed, the more of the men left at home take up arms there. Ours wait in camp for
## the player to sort them; the enemy's commander splits his as he likes.
# assumption: a seventh or so of the depots for a town, twice that for a capital
func _call_up(snap: Dictionary, side: String, col: int, row: int) -> void:
	var deep := 2 if col == (cols - 1 if side == "enemy" else 0) else 1
	var share := lots.randf_range(0.12, 0.2) * deep
	if hex: # the men of one stretch of the front, not of a hundred kilometres of it, and more from a city
		share *= STYLE_WORTH[WorldMap.of(campaign_seed, biome, cols, rows, hex).style_of(clampi(col, 0, cols - 1), row)] / (breadth() * people())
	var men := int(float(manpower[side]) * minf(share, 0.4))
	manpower[side] = float(manpower[side]) - men
	if side == "friendly":
		for _i in range(men):
			var man: Dictionary = sim.base.new_man(Vector2.ZERO)
			man["display_name"] = "Rifleman %s" % man["person"]
			snap["entities"][man["id"]] = man
		return
	for n in Deployment.split(lots, men):
		_raise_squad(snap, _enemy_title(1), side, n)

## Squads of his that come with a sector find places of their own, further forward where he has been winning.
func _scatter_enemy(snap: Dictionary, id: String) -> void:
	var plan: Dictionary = snap.get_or_add("enemy_plan", {})
	if not plan.has("temper"):
		plan["temper"] = enemy_camps.get(id, {}).get("temper", "wary")
	var pushed := maxf(0.0, -float(snap.get("tier2", {}).get("front", 0.0)))
	for squad in snap["squads"].values():
		if squad["faction"] != "enemy" or squad.has("home"):
			continue
		var taken: Array[Vector2] = []
		for other in snap["squads"].values():
			if other.has("home"):
				taken.append(other["home"])
		squad["home"] = EnemyForce.home(lots, taken, layout_of(id).get("sites", []))
		if pushed < 0.2:
			squad["target"] = squad["home"]

func _enemy_name(row: int) -> String:
	tally["enemy_squads"] = int(tally.get("enemy_squads", 0 if opening == "outpost" else 6)) + 1
	return "%s-%d" % [_quarter(row), int(tally["enemy_squads"])]

func _stand_down(old: Dictionary) -> void:
	for squad in old["squads"].values():
		squad_numbers[squad["id"]] = int(squad["next_number"])
	for ent in old["entities"].values():
		if ent["kind"] == "infantry" and ent["status"] == "ok" and not String(ent["squad"]).is_empty():
			manpower[ent["faction"]] = float(manpower[ent["faction"]]) + 1.0

func end_war(outcome: String, why: String) -> void:
	_finish(outcome, why)

func _finish(outcome: String, why: String) -> void:
	if not result.is_empty():
		return
	result = outcome
	reason = why
	_note(why)
	campaign_decided.emit(outcome, why)

# ------------------------------------------------------------------ moving headquarters

## Takes the live sector out of 3D. Its men fight on as a Tier 2 battle; the commander, his truck and
## his gun travel with him.
func pack_headquarters() -> Dictionary:
	var group: Dictionary = {}
	for id in HQ_GROUP:
		if sim.entities.has(id):
			group[id] = sim.entities[id]
			sim.entities.erase(id)
	if active_id.is_empty(): # the sector was decided, and capture() has already taken it over
		return group
	var rec: Dictionary = sectors[active_id]
	if rec["owner"] == "contested":
		for id in sim.entities.keys(): # convoy lorries still on the road finish their run on paper
			if sim.entities[id].has("draft"): # recruits who never got here go back to the depots
				manpower["friendly"] = float(manpower["friendly"]) + int(sim.entities[id]["draft"])
			if sim.entities[id]["kind"] == "truck" and not sim.entities[id].has("home"):
				Stores.add(GameState.backline, sim.entities[id]["cargo"])
				sim.entities.erase(id)
		sim.air.land_all()
		var snap: Dictionary = sim.capture_state()
		snap["tier2"] = TacticalSim.fresh_tier2(sim.sector_time)
		snap["tier2"]["front"] = TacticalSim.front_from_live(snap)
		rec["state"] = snap
	active_id = ""
	return group

## Makes a contested sector the live one, with the headquarters group in it. Returns its id, which can
## differ from the one asked for when the front has moved on in the meantime.
func arrive(wanted: String, group: Dictionary) -> String:
	var id := wanted
	if sectors.get(id, {}).get("owner", "") != "contested":
		var row: int = sectors[wanted]["row"]
		id = sector_id(clampi(front_col[row], 0, cols - 1), row)
		if sectors[id]["owner"] != "contested":
			id = contested_ids()[0]
	active_id = id
	var rec: Dictionary = sectors[id]
	var snap: Dictionary = rec["state"]
	SectorLayout.use(layout_of(id))
	TacticalSim.place_squads(snap)
	if opening == "outpost":
		_scatter_enemy(snap, id)
	for unit in group.values():
		snap["entities"][unit["id"]] = unit
	var orders_kept: Dictionary = sim.supply.policy
	var running: bool = sim.supply.enabled
	sim.restore_state(snap)
	sim.base.settle_plans()
	if not snap.get("infantry", {}).has("rng_state"): # never fought in full before
		sim.infantry.rng.seed = rng.randi()
	sim.supply.policy = orders_kept # standing orders belong to the commander, not to the ground
	sim.supply.enabled = running
	sim.settle_after_move()
	rec["state"] = {} # the live sector is now the only copy (D10)
	changed.emit()
	return id

# ------------------------------------------------------------------ Tier 3: mines, factories, convoys, men

func owns(side: String, kind: String) -> bool:
	for rec in sectors.values():
		if rec["kind"] == kind and int(rec["col"]) == (0 if side == "friendly" else cols - 1) and rec["owner"] != TacticalSim.other(side):
			return true
	return false

## What regions beyond a side's own rear add, by the table given.
func held(side: String, worth: Dictionary) -> float:
	var sum := 0.0
	for rec in sectors.values():
		if generated and rec["owner"] == side and int(rec["col"]) != (0 if side == "friendly" else cols - 1):
			sum += float(worth.get(rec["kind"], 0.0))
	return sum

func _flow() -> void:
	_flowing = true
	for side in TacticalSim.SIDES:
		var ind: Dictionary = industry[side]
		var yard: Dictionary = ind["yard"]
		ind["ore"] = minf(90.0 * breadth(), float(ind["ore"]) + (MINE_ORE if owns(side, "mine") else SCRAP_ORE) * breadth() + held(side, HELD_ORE))
		ind["oil"] = minf(60.0 * breadth(), float(ind["oil"]) + (WELL_OIL if owns(side, "refinery") else 1.0) * breadth() + held(side, HELD_OIL))
		var made := mini(roundi(FACTORY_CRATES * breadth()), int(ind["ore"]))
		var endless := Stores.empty()
		for kind in YARD_POLICY:
			endless[kind] = 999
		var plan := YARD_POLICY.duplicate()
		if plan.has(ind["focus"]): # the player's production priority counts as a standing shortage
			plan[ind["focus"]] = Vector2i(plan[ind["focus"]].y * 2, plan[ind["focus"]].y * 2)
		var batch := Stores.plan_load(yard, plan, endless, made)
		Stores.add(yard, batch)
		ind["ore"] = float(ind["ore"]) - Stores.total(batch)
		var barrels := mini(roundi(2.0 * breadth()), int(float(ind["oil"]) / 2.0))
		if int(yard["fuel"]) < 40.0 * breadth():
			yard["fuel"] = int(yard["fuel"]) + barrels
			ind["oil"] = float(ind["oil"]) - barrels * 2.0
		manpower[side] = float(manpower[side]) + RECRUITS_PER_FLOW * breadth() * recruiting()
		if time >= RECRUITS_END_SEC * depth():
			manpower[side] = maxf(0.0, float(manpower[side]) - SPENT_PER_FLOW * breadth())
		if side == "enemy" and opening == "outpost":
			_grow_enemy()
		_send_men(side)
		_send_convoys(side)
		morale[side] = move_toward(float(morale[side]), will_to_fight(side), HEART_PER_FLOW)
	for at in [RECRUITS_THIN_SEC, RECRUITS_END_SEC]:
		if time >= at * depth() and time < at * depth() + FLOW_SEC:
			report("Division", "Fewer recruits are coming in, for them as well as for us." if at == RECRUITS_THIN_SEC else "There are no more recruits. The men in the depots are the last, on both sides.", "SITREP")
	if opening == "outpost":
		_keep_bases_due(_bases_due.size()) # whatever is left from the flow before
		_shares.erase("friendly")
		_bases_due = _feeding_order("friendly")
		if not hex: # few enough to do at once
			_keep_bases_due(_bases_due.size())
	_flowing = false
	_shares.erase("enemy")
	_check_exhaustion()
	if not cautious:
		_counter_attacks()
	changed.emit()

## Where an army's spirits settle. With depots full of men that is 0.7; as the last recruits go to the
## front it sinks, and an army with nobody left to send loses heart within about a day (D7). Ground
## counts too: the side that has been driven back gives up first, so sitting still doesn't win a war.
## assumption: the level, and that 40 waiting recruits are enough for people to feel safe
func will_to_fight(side: String) -> float:
	return clampf(lerpf(0.15, 0.7, clampf(float(manpower[side]) / 40.0, 0.0, 1.0)) + HEART_PER_SECTOR * ground_gained(side), 0.0, 1.0)

## Sectors taken from the other side since the war began, less those lost. Contested ones count half,
## and in a big country each one weighs less.
func ground_gained(side: String) -> float:
	var net := 0.0
	for rec in sectors.values():
		net += (int(rec["owner"] == side) - int(rec["owner"] == TacticalSim.other(side))) * worth(rec)
	return net * 0.5 * weight()

## An army short of recruits only attacks where it is clearly stronger.
func saves_men(side: String) -> bool:
	return float(manpower[side]) < SAVE_MEN_BELOW

## Share of the usual recruits that still come forward.
func recruiting() -> float:
	return 1.0 - clampf((time / depth() - RECRUITS_THIN_SEC) / (RECRUITS_END_SEC - RECRUITS_THIN_SEC), 0.0, 1.0)

func _reserves_of(id: String) -> Dictionary:
	return sim.reserves if id == active_id else sectors[id]["state"]["reserves"]

## Our bases in sectors we are not in go on building and taking men in, and every base still has the use
## of what stands in the sector behind it.
## A country with 29 fronts looks after a few camps with every step, or the game would stutter each time.
const BASES_AT_ONCE: int = 3

func _keep_bases_due(most: int) -> void:
	if _bases_due.is_empty():
		return
	var before := _flowing
	_flowing = true # so afar_share() counts everybody once, not once for each front
	for id in _bases_due.slice(0, most):
		if sectors[id]["owner"] == "contested": # still
			_keep_base(id)
	_bases_due = _bases_due.slice(most)
	_flowing = before
	if _bases_due.is_empty():
		_shares.erase("friendly")

func _keep_base(id: String) -> void:
	var row: int = sectors[id]["row"]
	var ours: Array = []
	for col in range(int(sectors[id]["col"])):
		var back: Dictionary = sectors[sector_id(col, row)]
		if back["owner"] == "friendly" and back["state"].has("base"):
			ours.append(back["state"]["base"]["buildings"])
	if id == active_id:
		sim.base.st["rear"] = BaseSim.behind(ours)
		return
	var snap: Dictionary = sectors[id]["state"]
	if snap.has("base"):
		snap["base"]["rear"] = BaseSim.behind(ours)
		BaseSim.tick_afar(snap, FLOW_SEC, self)
		_run_front_afar(snap)

## The most men a front the player is not at may gather: an even share of everybody we have or could still
## call up, so that no commander empties the depots before the others, or the player, get theirs.
func afar_share(side: String = "friendly") -> int:
	if _shares.has(side): # counted already in this flow; sending men out does not change the sum
		return _shares[side]
	var all := float(manpower[side])
	var fronts := contested_ids()
	for id in fronts:
		all += _enemy_men(id) if side == "enemy" else BaseSim.men_on_strength(sim.entities if id == active_id else sectors[id]["state"]["entities"])
	var share := int(all * (HELD_AT_HOME if side == "enemy" else 1.0) / maxi(1, fronts.size()))
	if _flowing:
		_shares[side] = share
	return share

const HELD_AT_HOME: float = 0.8 # assumption: the enemy keeps a fifth of his men back, where the player decides for himself

## He also goes on building, one thing after another: beds while his are full, then a post for the units he
## has too many of. The enemy does the same behind his line.
func _plan_front_afar(snap: Dictionary, state: Dictionary) -> void:
	for b in state["buildings"].values():
		if not bool(b["built"]):
			return
	var lines := 0
	for squad in snap["squads"].values():
		lines += int(squad["faction"] == "friendly" and Formations.is_line(squad))
	var men := BaseSim.men_on_strength(snap["entities"])
	if men + 2 >= BaseSim.beds_of(state) and men < afar_share():
		plan_afar(state, "barracks" if int(snap["rear"]["construction"]) + int(snap["front"]["construction"]) >= Buildings.crates_for("barracks") else "tent")
	elif lines > Buildings.HQ_SQUADS + BaseSim.total(state, "squads"):
		plan_afar(state, "command")

## The commander of a front the player is not at sorts his own men: somebody to build, then units of
## whatever size he has gathered. When he has more of them than his posts can direct he makes them larger.
func _run_front_afar(snap: Dictionary) -> void:
	var state: Dictionary = snap["base"]
	_plan_front_afar(snap, state)
	var ready := Formations.waiting(snap["entities"])
	if ready.is_empty():
		return
	var fit := TacticalSim.fit_men(snap, "friendly").size()
	var lines: Array = []
	for squad in snap["squads"].values():
		if squad["faction"] == "friendly" and Formations.is_line(squad):
			lines.append(squad)
		elif Formations.branch(squad) == "engineers" and Formations.men_of(snap["entities"], squad["id"]).is_empty():
			squad["want"] = ceili(ready.size() * lots.randf_range(0.15, 0.4))
			for man in ready.slice(0, int(squad["want"])):
				Formations.post(man, snap["entities"], squad)
			return
	if ready.size() < int(state.get_or_add("next", Deployment.next_group(lots, fit + ready.size()))):
		return
	state.erase("next")
	if lines.size() >= Buildings.HQ_SQUADS + BaseSim.total(state, "squads"):
		var grow: Dictionary = lines[lots.randi() % lines.size()]
		grow["want"] = Formations.men_of(snap["entities"], grow["id"]).size() + ready.size()
		for man in ready:
			Formations.post(man, snap["entities"], grow)
		return
	var kit: Dictionary = {}
	for role in ["Machine Gunner", "Medic"]: # as far as his stores and his men go
		if ready.size() > kit.size() + 1 and BaseSim._draw_afar(snap, Formations.KIT[role]):
			kit[role] = 1
	var title := _our_title(snap)
	var squad: Dictionary = sim.make_squad(title[0], title[1], "friendly", Vector2.ZERO)
	Formations.equip_new(squad, ready.size(), kit, int(sim.DRESSINGS_PER_CRATE))
	snap["squads"][title[0]] = squad
	for man in ready:
		Formations.post(man, snap["entities"], squad)
	count("formations")

# assumption: the enemy pays the same for a bed as we do for tents
const ENEMY_BEDS: int = Buildings.HQ_BEDS
const ENEMY_BED_CRATES: int = 2
const ENEMY_BUILD_SEC: float = 270.0 # for four men
const ENEMY_RAISE_SEC: float = 420.0 # assumption: an hour and three quarters to train and gather one more group

## His army grows by the same rule as ours: beds first, paid for in materials, then men, then groups of whatever
## size he settles on. He
## has no visible camp, because it lies behind his line where nobody has seen it (D12).
func _grow_enemy() -> void:
	for id in contested_ids():
		var camp: Dictionary = enemy_camps.get_or_add(id, {"beds": ENEMY_BEDS, "work": 0.0, "raised_at": time})
		var live := id == active_id
		var squads: Dictionary = sim.squads if live else sectors[id]["state"]["squads"]
		var reserves := _reserves_of(id)
		var stock := rear_stock(id, "enemy")
		var lines: Array = squads.values().filter(func(s: Dictionary) -> bool: return s["faction"] == "enemy")
		var men := _enemy_men(id)
		if men + 2 >= int(camp["beds"]) and float(camp["work"]) <= 0.0 and int(stock["construction"]) >= ENEMY_BED_CRATES:
			stock["construction"] = int(stock["construction"]) - ENEMY_BED_CRATES
			camp["work"] = ENEMY_BUILD_SEC
		elif float(camp["work"]) > 0.0:
			camp["work"] = float(camp["work"]) - FLOW_SEC * maxf(1.0, float(camp.get("hands", 4))) / 4.0
			if float(camp["work"]) <= 0.0:
				camp["beds"] = int(camp["beds"]) + 6
		var men_next := int(camp.get_or_add("next", Deployment.next_group(lots, men)))
		# More groups are more to direct, so each further one takes him longer
		var wait: float = ENEMY_RAISE_SEC * lerpf(1.0, float(EnemyForce.TEMPERS[camp.get("temper", "wary")]["pace"]), 0.5) * (0.6 + 0.15 * lines.size())
		var rifles := ceili(men_next / float(BaseSim.MEN_PER_RIFLE_CRATE))
		if time - float(camp["raised_at"]) < wait or int(reserves["enemy"]) < men_next or int(stock["small_arms"]) < rifles:
			continue
		camp["raised_at"] = time
		camp.erase("next")
		men_next = maxi(men_next, int(int(reserves["enemy"]) * lots.randf_range(0.3, 1.0))) # men who only wait are of no use to him
		rifles = mini(int(stock["small_arms"]), ceili(men_next / float(BaseSim.MEN_PER_RIFLE_CRATE)))
		stock["small_arms"] = int(stock["small_arms"]) - rifles
		if not lines.is_empty() and lots.randf() < 0.1 * lines.size(): # or he makes a group he has larger; the men walk up to it
			var grow: Dictionary = lines[lots.randi() % lines.size()]
			grow["want"] = Formations.full_strength(grow) + men_next
			continue
		reserves["enemy"] = int(reserves["enemy"]) - men_next
		var title := _enemy_title(int(sectors[id]["row"]))
		if live:
			sim.reinforce_enemy(title, EnemyForce.home(lots, EnemyForce.homes_of(sim.squads), SectorLayout.SITES), men_next)
		else:
			_raise_squad(sectors[id]["state"], title, "enemy", men_next)

func _send_men(side: String) -> void:
	for id in _feeding_order(side):
		if side == "friendly" and opening == "outpost": # they come through the camp, as recruits (BaseSim)
			return
		var reserves := _reserves_of(id)
		if side == "enemy" and opening == "outpost": # a lorry an hour like ours, and only men he can house, feed and arm
			var men := _enemy_men(id)
			var forward: Dictionary = sim.enemy_forward if id == active_id else sectors[id]["state"]["enemy_forward"]
			var rear := rear_stock(id, side)
			var n := mini(int(enemy_camps.get(id, {"beds": ENEMY_BEDS})["beds"]) - men, BaseSim.keepable(int(rear["rations"]) + int(forward["rations"]), int(rear["small_arms"]) + int(forward["small_arms"]), 0, men))
			n = mini(n, afar_share("enemy") - men)
			n = mini(mini(n, roundi(Deployment.SEATS * FLOW_SEC / BaseSim.DRAFT_SEC)), int(manpower[side]))
			if n > 0:
				manpower[side] = float(manpower[side]) - n
				reserves[side] = int(reserves[side]) + n
			continue
		if int(reserves[side]) < RESERVE_LEVEL + (PRIORITY_RESERVES if has_priority(side, id) else 0) and float(manpower[side]) >= 1.0:
			manpower[side] = float(manpower[side]) - 1.0
			reserves[side] = int(reserves[side]) + 1

func _enemy_men(id: String) -> int:
	return int(_reserves_of(id)["enemy"]) + int(enemy_camps.get(id, {}).get("hands", 0)) + (sim.count_fit("enemy") if id == active_id else TacticalSim.fit_men(sectors[id]["state"], "enemy").size())

## The rear depot of a contested sector, wherever that sector is being simulated.
func rear_stock(id: String, side: String) -> Dictionary:
	if id == active_id:
		return GameState.backline if side == "friendly" else sim.enemy_rear
	return sectors[id]["state"]["rear" if side == "friendly" else "enemy_rear"]

func inbound(id: String, side: String) -> Dictionary:
	var out := Stores.empty()
	for c in convoys:
		if c["side"] == side and c["to"] == id:
			Stores.add(out, c["cargo"])
	if id == active_id and side == "friendly": # lorries already driving in on the live map
		for ent in sim.entities.values():
			if ent.has("convoy"):
				Stores.add(out, ent["cargo"])
	return out

func _send_convoys(side: String) -> void:
	var yard: Dictionary = industry[side]["yard"]
	for id in _feeding_order(side):
		var on_the_way := 0
		for c in convoys:
			if c["side"] == side and c["to"] == id:
				on_the_way += 1
		if on_the_way >= (3 if has_priority(side, id) else 2):
			continue
		var have := rear_stock(id, side).duplicate()
		Stores.add(have, inbound(id, side))
		var wanted := REAR_POLICY
		if has_priority(side, id):
			wanted = {}
			for kind in REAR_POLICY:
				wanted[kind] = Vector2i((REAR_POLICY[kind] as Vector2i) * 1.5)
		var room := CONVOY_CRATES
		if side == "friendly" and opening == "outpost": # no more than the rear depot can take in
			var state: Dictionary = sim.base.st if id == active_id else sectors[id]["state"]["base"]
			var extra := BaseSim.total(state, "room")
			room = clampi(Buildings.REAR_ROOM + extra - Stores.total(have), 0, CONVOY_CRATES + extra / 9)
			if extra > 0:
				var more: Dictionary = {}
				for kind in wanted:
					more[kind] = Vector2i((wanted[kind] as Vector2i) * (1.0 + extra / 180.0))
				wanted = more
		var load := Stores.plan_load(have, wanted, yard, room)
		if Stores.total(load) < 8:
			continue
		for kind in load:
			yard[kind] = int(yard[kind]) - int(load[kind])
		var fuelled := int(yard["fuel"]) > 0
		if fuelled:
			yard["fuel"] = int(yard["fuel"]) - 1
		convoys.append({
			"id": "%s_convoy_%d" % [side, _next_convoy], "side": side, "to": id, "path": path_to(side, id), "leg": 0,
			"progress": 0.0, "cargo": load, "fuelled": fuelled, "escort": bool(industry[side].get("escort", false))
		})
		_next_convoy += 1

## Sectors a convoy passes through: out of the capital, then along the row to the front.
func path_to(side: String, id: String) -> Array[String]:
	var rec: Dictionary = sectors[id]
	var home := 0 if side == "friendly" else cols - 1
	var step := 1 if side == "friendly" else -1
	var path: Array[String] = [sector_id(home, capital_row)]
	var col := home
	while col != int(rec["col"]):
		col += step
		path.append(sector_id(col, rec["row"]))
	return path

## Chance that the last stretch, close behind the front, is hit. Escorts cut it to a third.
func ambush_risk(side: String, id: String) -> float:
	var risk := EraLoader.interdiction_risk()
	if id != active_id and not sectors[id]["state"].is_empty():
		risk *= 1.0 + float(sectors[id]["state"]["tier2"]["heat"])
	return clampf(risk * (0.35 if bool(industry[side].get("escort", false)) else 1.0), 0.0, 0.9)

# ------------------------------------------------------------------ squads sent to another front

const MARCH_SEC: float = 480.0 # assumption: two hours on the clock behind the line from one front to the next

## Sends a rifle squad from the live sector to another front. It is gone from here at once and there later.
func send_squad(squad_id: String, to: String) -> String:
	if not sim.squads.has(squad_id) or not contested_ids().has(to) or to == active_id:
		return "They can only be sent to another part of the front."
	if sim.squad_ids("friendly").size() <= 1:
		return "Somebody has to stay here."
	if sim.entities.get(sim.possessed_entity_id, {}).get("squad", "") == squad_id:
		return "You are with them. Go back to headquarters first."
	var men: Array[Dictionary] = sim.get_squad_members(squad_id)
	if men.is_empty():
		return "Nobody is left to send."
	var squad: Dictionary = sim.squads[squad_id]
	squad["platoon"] = 0
	for man in men:
		sim.entities.erase(man["id"])
		sim.soldier_left.emit(man["id"])
	for man in sim.get_squad_members(squad_id, false): # the wounded stay with the camp
		man["squad"] = Formations.CAMP if sim.squads.has(Formations.CAMP) else ""
	sim.forget_squad(squad_id)
	marches.append({"squad": squad, "men": men, "to": to, "left": MARCH_SEC})
	report("Adjutant", "%s is marching to %s." % [squad["name"], sectors[to]["name"]], "ORDER")
	changed.emit()
	return "%s will be at %s in two hours." % [squad["name"], sectors[to]["name"]]

func _tick_marches(dt: float) -> void:
	if marches.is_empty():
		return
	var walking: Array[Dictionary] = []
	for m in marches:
		m["left"] = float(m["left"]) - dt
		if float(m["left"]) > 0.0:
			walking.append(m)
			continue
		var id: String = m["to"]
		if sectors[id]["owner"] != "contested": # the front has moved; they catch up with it
			id = sector_id(clampi(front_col[sectors[id]["row"]], 0, cols - 1), sectors[id]["row"])
		if sectors[id]["owner"] != "contested":
			id = contested_ids()[0]
		if id == active_id:
			sim.receive_squad(m["squad"], m["men"])
		else:
			var snap: Dictionary = sectors[id]["state"]
			snap["squads"][m["squad"]["id"]] = m["squad"]
			for man in m["men"]:
				snap["entities"][man["id"]] = man
		report("Adjutant", "%s has reached %s." % [m["squad"]["name"], sectors[id]["name"]], "SITREP")
	marches = walking

## Escorts are men taken out of the pool for as long as the order stands.
func set_escort(side: String, on: bool) -> void:
	industry[side]["escort"] = on
	changed.emit()

func _tick_convoys(dt: float) -> void:
	if convoys.is_empty():
		return
	var rolling: Array[Dictionary] = []
	for c in convoys:
		c["progress"] = float(c["progress"]) + dt / _leg_sec(c) * (1.0 if c["fuelled"] else 0.45)
		if float(c["progress"]) < 1.0:
			rolling.append(c)
			continue
		c["progress"] = 0.0
		c["leg"] = int(c["leg"]) + 1
		if int(c["leg"]) < (c["path"] as Array).size() - 1:
			rolling.append(c)
			continue
		_convoy_arrives(c)
	convoys = rolling

## Lorries make good time on a highway, queue in a city and crawl along farm tracks.
# assumption: shares of the usual time for one leg, by the style of the tile that is crossed
const LEG_SHARE: Array[float] = [1.25, 0.7, 0.95, 1.1]

func _leg_sec(c: Dictionary) -> float:
	return CONVOY_LEG_SEC * (LEG_SHARE[style_of(sectors[c["path"][mini(int(c["leg"]) + 1, c["path"].size() - 1)]])] if hex else 1.0)

func _convoy_arrives(c: Dictionary) -> void:
	var id: String = c["to"]
	var side: String = c["side"]
	if sectors[id]["owner"] != "contested": # the front moved while it was on the road
		if sectors[id]["owner"] != side:
			_note("A convoy bound for %s is lost with the town." % sectors[id]["name"])
			return
		id = sector_id(clampi(front_col[sectors[id]["row"]], 0, cols - 1), sectors[id]["row"])
		if sectors[id]["owner"] != "contested":
			Stores.add(industry[side]["yard"], c["cargo"])
			return
	if bool(c["escort"]):
		manpower[side] = maxf(0.0, float(manpower[side]) - 0.15) # assumption: what escort duty costs a side
	if rng.randf() < ambush_risk(side, id):
		var share := rng.randf_range(0.3, 0.7)
		for kind in c["cargo"]:
			c["cargo"][kind] = int(ceilf(float(c["cargo"][kind]) * (1.0 - share)))
		if side == "friendly":
			report("Transport", "Convoy hit on the road to %s. %d%% of the load is gone." % [sectors[id]["name"], roundi(share * 100.0)], "URGENT")
	if id == active_id and side == "friendly":
		sim.supply.bring_in_convoy(c["cargo"])
	else:
		Stores.add(rear_stock(id, side), c["cargo"])

## D7: a side that has no men left to send and no will to go on gives up the war.
func _check_exhaustion() -> void:
	var order: Array = TacticalSim.SIDES.duplicate()
	order.sort_custom(func(a: String, b: String) -> bool: return float(morale[a]) < float(morale[b])) # the weaker heart gives up first
	for side in order:
		if float(manpower[side]) >= 1.0 or float(morale[side]) > 0.45:
			continue
		var left := 0
		var facing := 0
		for id in contested_ids():
			facing += sim.count_fit(TacticalSim.other(side)) if id == active_id else TacticalSim.fit_men(sectors[id]["state"], TacticalSim.other(side)).size()
			left += int(_reserves_of(id)[side])
			left += sim.count_fit(side) if id == active_id else TacticalSim.fit_men(sectors[id]["state"], side).size()
		# In a war that was built up from a camp, empty depots alone don't beat an army that is still in the field
		if left <= 8 or (float(morale[side]) <= BROKEN_MORALE and (opening != "outpost" or left * 2 < facing)):
			_finish("defeat" if side == "friendly" else "victory", "%s army has no men left to send and no will to go on." % ("Our" if side == "friendly" else "The enemy"))
			return

# ------------------------------------------------------------------ news

## Word from another front travels at the era's pace, like everything else (D12).
func report(sender: String, text: String, priority: String = "SITREP") -> void:
	_news.append({"in": sim.comms_latency_sec(), "sender": sender, "text": text, "priority": priority})

func _deliver_news(dt: float) -> void:
	if _news.is_empty():
		return
	var waiting: Array[Dictionary] = []
	for n in _news:
		n["in"] = float(n["in"]) - dt
		if float(n["in"]) > 0.0:
			waiting.append(n)
		else:
			GameState.post_radio(n["sender"], n["text"], n["priority"], "Theatre")
	_news = waiting

func _note(text: String) -> void:
	chronicle.append({"clock": GameState.get_formatted_clock(), "sim_seconds": GameState.sim_seconds, "text": text})
	if chronicle.size() > 200:
		chronicle.pop_front()

## Every living or fallen unit id in the theatre, for the no-ghosts check (docs/03, invariant 3).
func all_entity_ids() -> Array[String]:
	var out: Array[String] = []
	for id in sectors:
		var pool: Dictionary = sim.entities if id == active_id else sectors[id]["state"].get("entities", {})
		for eid in pool:
			out.append(eid)
	return out

# ------------------------------------------------------------------ snapshots

const SAVED: Array[String] = [
	"campaign_seed", "biome", "cols", "rows", "generated", "hex", "capital_row", "sectors", "front_col", "active_id", "left_row", "convoys", "industry", "manpower", "morale", "orders",
	"chronicle", "result", "reason", "time", "lost_rows", "squad_numbers", "priority", "tally", "opening", "enemy_camps", "marches", "_next_convoy", "_t2_accum", "_flow_accum", "_plan_accum", "_news"
]

func capture_theatre() -> Dictionary:
	_keep_bases_due(_bases_due.size())
	var out := {"rng_state": rng.state, "lots_state": lots.state}
	for key in SAVED:
		var v: Variant = get(key)
		out[key] = v.duplicate(true) if v is Dictionary or v is Array else v
	return out

func restore_theatre(d: Dictionary) -> void:
	for key in SAVED:
		if not d.has(key):
			continue
		var mine: Variant = get(key)
		if mine is Array:
			mine.assign((d[key] as Array).duplicate(true))
		else:
			set(key, d[key].duplicate(true) if d[key] is Dictionary else d[key])
	rng.state = d.get("rng_state", rng.state)
	lots.state = d.get("lots_state", hash(campaign_seed))
