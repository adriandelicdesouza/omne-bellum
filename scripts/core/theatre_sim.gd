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

const COLS: int = 5
const ROWS: int = 3
const FLOW_SEC: float = 45.0 # D10: 30-60 s strategic tick
const PLAN_SEC: float = 60.0
const CONVOY_LEG_SEC: float = 75.0
const TRAVEL_CLOCK_HOURS: float = 2.0
# assumption: a captured town takes most of a day to dig in, bring up guns and feel out the next one
const CONSOLIDATE_SEC: float = 2400.0
const COUNTER_ATTACK_SEC: float = 5760.0 # a side driven out of a whole row comes back a day later
const CONVOY_CRATES: int = 20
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
const KIND_LABELS: Dictionary = {"mine": "Mine", "capital": "Capital and factory", "refinery": "Refinery", "railhead": "Railhead", "town": "Town"}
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
var biome: String = "europe_farmland"
var sectors: Dictionary = {}
var front_col: Array[int] = [2, 2, 2]
var active_id: String = ""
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
var _next_convoy: int = 1
var _t2_accum: float = 0.0
var _flow_accum: float = 0.0
var _plan_accum: float = 0.0
var _noise_accum: float = 0.0
var _news: Array[Dictionary] = []

func _init(owner_sim: Node) -> void:
	sim = owner_sim

## Adds to the war's running totals. Keys are free: a save from before one existed starts it at 0.
func count(what: String, n: int = 1) -> void:
	tally[what] = int(tally.get(what, 0)) + n

static func sector_id(col: int, row: int) -> String:
	return "c%dr%d" % [col, row]

# ------------------------------------------------------------------ opening a campaign

func open(new_seed: int, new_biome: String) -> void:
	campaign_seed = new_seed
	biome = new_biome if SectorGenerator.known(new_biome) else "europe_farmland"
	rng.seed = new_seed
	var names: Array = SectorGenerator.NAMES[biome].duplicate()
	for i in range(names.size() - 1, 0, -1): # Fisher-Yates with the campaign's own generator
		var k := rng.randi() % (i + 1)
		var swap: String = names[i]
		names[i] = names[k]
		names[k] = swap
	for row in range(ROWS):
		for col in range(COLS):
			var id := sector_id(col, row)
			sectors[id] = {
				"id": id, "col": col, "row": row, "name": names[row * COLS + col], "kind": SECTOR_KINDS[row][col],
				"owner": "friendly" if col < 2 else ("enemy" if col > 2 else "contested"),
				"layout": id, "seed": campaign_seed * 31 + row * 100 + col, "state": {}
			}
			orders[id] = "HOLD"
	if biome == "europe_farmland":
		sectors["c2r1"]["layout"] = SectorLayout.NORMANDY["id"]
		sectors["c2r1"]["name"] = SectorLayout.NORMANDY["name"]
	for side in TacticalSim.SIDES:
		industry[side] = {"ore": 18.0, "oil": 9.0, "focus": "", "yard": Stores.from({"small_arms": 30, "heavy": 6, "shells": 14, "medical": 8, "construction": 14, "fuel": 12, "rations": 12})}
		manpower[side] = START_MANPOWER
		morale[side] = 0.75
	active_id = "c2r1"
	SectorLayout.use(layout_of(active_id))
	GameState.reset_stocks()
	sim.reset_vertical_slice_state()
	sim.infantry.rng.seed = campaign_seed * 131 + 1944 # or every war's first battle would go the same way
	for row in [0, 2]:
		var rec: Dictionary = sectors[sector_id(2, row)]
		var snap := _blank_contest()
		for i in range(2):
			_raise_squad(snap, SQUAD_NAMES[row * 2 + i], "friendly")
			_raise_squad(snap, ENEMY_SQUADS[row * 2 + i], "enemy")
		rec["state"] = snap
	_note("The front opens at %s." % ", ".join([sectors["c2r0"]["name"], sectors["c2r1"]["name"], sectors["c2r2"]["name"]]))
	changed.emit()

func layout_of(id: String) -> Dictionary:
	var rec: Dictionary = sectors[id]
	return SectorGenerator.make(rec["layout"], rec["name"], biome, rec["seed"])

func _blank_contest() -> Dictionary:
	return {
		"entities": {}, "squads": {}, "sector_time": time, "craters": [], "trenches": {}, "enemy_mortar_bombs": sim.START_MORTAR_BOMBS,
		"enemy_rear": Stores.START_REAR.duplicate(), "enemy_forward": Stores.START_FORWARD.duplicate(),
		"rear": Stores.START_REAR.duplicate(), "front": Stores.START_FORWARD.duplicate(), "pit_shells": Stores.START_PIT_SHELLS,
		"reserves": sim.START_RESERVES.duplicate(), "losses": {"friendly": 0, "enemy": 0}, "tier2": TacticalSim.fresh_tier2(time)
	}

func _raise_squad(snap: Dictionary, title: Array, faction: String) -> void:
	var squad: Dictionary = sim.make_squad(title[0], title[1], faction, Vector2.ZERO)
	snap["squads"][title[0]] = squad
	for ent in sim.make_squad_members(squad):
		snap["entities"][ent["id"]] = ent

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
	for row in range(ROWS):
		if front_col[row] >= 0 and front_col[row] < COLS:
			out.append(sector_id(front_col[row], row))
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
	_tick_convoys(dt)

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
	var pos := Vector3(
		(int(there["col"]) - int(here["col"])) * SectorLayout.SIZE_M + 440.0 + rng.randfn(0.0, 160.0), 0.0,
		(int(there["row"]) - int(here["row"])) * SectorLayout.SIZE_M + rng.randfn(0.0, 260.0)
	)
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
			if t2["stance"][side] == "ATTACK" or float(snap["sector_time"]) < float(t2["rest_until"][side]):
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
			for squad_id in sim.squad_ids("enemy"):
				strength += int(sim.squad_reports.get(squad_id, {}).get("strength", InfantrySim.SQUAD_SIZE))
			if strength / 12.0 < worst:
				worst = strength / 12.0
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
	morale[side] = minf(1.0, float(morale[side]) + 0.08)
	morale[loser] = maxf(0.0, float(morale[loser]) - 0.10)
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
	if next_col < 0 or next_col >= COLS:
		_stand_down(old)
	else:
		var next: Dictionary = sectors[sector_id(next_col, row)]
		next["state"] = _follow_up(old, next["state"], side)
		next["owner"] = "contested"
	rec["state"] = _leave_behind(old)
	if id == active_id: # its men are on the books of the next sector now (D10)
		active_id = ""
	if (next_col < 0 or next_col >= COLS) and result.is_empty():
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
		front_col[row] = clampi(front_col[row], 0, COLS - 1)
		var rec: Dictionary = sectors[sector_id(front_col[row], row)]
		var ground: Dictionary = rec["state"]
		var snap := _blank_contest()
		snap["craters"] = ground.get("craters", [])
		snap["trenches"] = ground.get("trenches", {})
		for i in range(2):
			for pair in [[SQUAD_NAMES[row * 2 + i], "friendly"], [ENEMY_SQUADS[row * 2 + i], "enemy"]]:
				var side: String = pair[1]
				var squad: Dictionary = sim.make_squad(pair[0][0], pair[0][1], side, Vector2.ZERO)
				squad["next_number"] = _highest_number(pair[0][0])
				snap["squads"][pair[0][0]] = squad
				for _n in range(InfantrySim.SQUAD_SIZE):
					if float(manpower[side]) >= 1.0:
						manpower[side] = float(manpower[side]) - 1.0
						_recruit(snap, squad)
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
func _follow_up(old: Dictionary, ground: Dictionary, winner: String) -> Dictionary:
	var snap := _blank_contest()
	snap["craters"] = ground.get("craters", [])
	snap["trenches"] = ground.get("trenches", {})
	snap["squads"] = old["squads"]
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
		var want := InfantrySim.SQUAD_SIZE if side != winner else InfantrySim.SQUAD_SIZE - 2
		var n := 0
		for ent in snap["entities"].values():
			if ent["squad"] == squad["id"]:
				n += 1
		while n < want and float(manpower[side]) >= 1.0:
			manpower[side] = float(manpower[side]) - 1.0
			_recruit(snap, squad)
			n += 1
		squad["suppress_until"] = 0.0
		squad["cache_rounds"] = maxi(int(squad["cache_rounds"]), InfantrySim.CACHE_CRATE_ROUNDS)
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
	return {"craters": old["craters"], "trenches": old["trenches"]}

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
			if sim.entities[id]["kind"] == "truck":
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
		id = sector_id(clampi(front_col[row], 0, COLS - 1), row)
		if sectors[id]["owner"] != "contested":
			id = contested_ids()[0]
	active_id = id
	var rec: Dictionary = sectors[id]
	var snap: Dictionary = rec["state"]
	SectorLayout.use(layout_of(id))
	TacticalSim.place_squads(snap)
	for unit in group.values():
		snap["entities"][unit["id"]] = unit
	var orders_kept: Dictionary = sim.supply.policy
	var running: bool = sim.supply.enabled
	sim.restore_state(snap)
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
		if rec["kind"] == kind and int(rec["col"]) == (0 if side == "friendly" else COLS - 1):
			return rec["owner"] != TacticalSim.other(side)
	return false

func _flow() -> void:
	for side in TacticalSim.SIDES:
		var ind: Dictionary = industry[side]
		var yard: Dictionary = ind["yard"]
		ind["ore"] = minf(90.0, float(ind["ore"]) + (MINE_ORE if owns(side, "mine") else SCRAP_ORE))
		ind["oil"] = minf(60.0, float(ind["oil"]) + (WELL_OIL if owns(side, "refinery") else 1.0))
		var made := mini(FACTORY_CRATES, int(ind["ore"]))
		var endless := Stores.empty()
		for kind in YARD_POLICY:
			endless[kind] = 999
		var plan := YARD_POLICY.duplicate()
		if plan.has(ind["focus"]): # the player's production priority counts as a standing shortage
			plan[ind["focus"]] = Vector2i(plan[ind["focus"]].y * 2, plan[ind["focus"]].y * 2)
		var batch := Stores.plan_load(yard, plan, endless, made)
		Stores.add(yard, batch)
		ind["ore"] = float(ind["ore"]) - Stores.total(batch)
		var barrels := mini(2, int(float(ind["oil"]) / 2.0))
		if int(yard["fuel"]) < 40:
			yard["fuel"] = int(yard["fuel"]) + barrels
			ind["oil"] = float(ind["oil"]) - barrels * 2.0
		manpower[side] = float(manpower[side]) + RECRUITS_PER_FLOW * recruiting()
		if time >= RECRUITS_END_SEC:
			manpower[side] = maxf(0.0, float(manpower[side]) - SPENT_PER_FLOW)
		_send_men(side)
		_send_convoys(side)
		morale[side] = move_toward(float(morale[side]), will_to_fight(side), HEART_PER_FLOW)
	for at in [RECRUITS_THIN_SEC, RECRUITS_END_SEC]:
		if time >= at and time < at + FLOW_SEC:
			report("Division", "Fewer recruits are coming in, for them as well as for us." if at == RECRUITS_THIN_SEC else "There are no more recruits. The men in the depots are the last, on both sides.", "SITREP")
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

## Sectors taken from the other side since the war began, less those lost. Contested ones count half.
func ground_gained(side: String) -> float:
	var net := 0
	for rec in sectors.values():
		net += int(rec["owner"] == side) - int(rec["owner"] == TacticalSim.other(side))
	return net * 0.5

## An army short of recruits only attacks where it is clearly stronger.
func saves_men(side: String) -> bool:
	return float(manpower[side]) < SAVE_MEN_BELOW

## Share of the usual recruits that still come forward.
func recruiting() -> float:
	return 1.0 - clampf((time - RECRUITS_THIN_SEC) / (RECRUITS_END_SEC - RECRUITS_THIN_SEC), 0.0, 1.0)

func _reserves_of(id: String) -> Dictionary:
	return sim.reserves if id == active_id else sectors[id]["state"]["reserves"]

func _send_men(side: String) -> void:
	for id in _feeding_order(side):
		var reserves := _reserves_of(id)
		if int(reserves[side]) < RESERVE_LEVEL + (PRIORITY_RESERVES if has_priority(side, id) else 0) and float(manpower[side]) >= 1.0:
			manpower[side] = float(manpower[side]) - 1.0
			reserves[side] = int(reserves[side]) + 1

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
		var load := Stores.plan_load(have, wanted, yard, CONVOY_CRATES)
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
	var home := 0 if side == "friendly" else COLS - 1
	var step := 1 if side == "friendly" else -1
	var path: Array[String] = [sector_id(home, CAPITAL_ROW)]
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

## Escorts are men taken out of the pool for as long as the order stands.
func set_escort(side: String, on: bool) -> void:
	industry[side]["escort"] = on
	changed.emit()

func _tick_convoys(dt: float) -> void:
	if convoys.is_empty():
		return
	var rolling: Array[Dictionary] = []
	for c in convoys:
		c["progress"] = float(c["progress"]) + dt / CONVOY_LEG_SEC * (1.0 if c["fuelled"] else 0.45)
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

func _convoy_arrives(c: Dictionary) -> void:
	var id: String = c["to"]
	var side: String = c["side"]
	if sectors[id]["owner"] != "contested": # the front moved while it was on the road
		if sectors[id]["owner"] != side:
			_note("A convoy bound for %s is lost with the town." % sectors[id]["name"])
			return
		id = sector_id(clampi(front_col[sectors[id]["row"]], 0, COLS - 1), sectors[id]["row"])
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
		for id in contested_ids():
			left += int(_reserves_of(id)[side])
			left += sim.count_fit(side) if id == active_id else TacticalSim.fit_men(sectors[id]["state"], side).size()
		if left <= 8 or float(morale[side]) <= BROKEN_MORALE:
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
	"campaign_seed", "biome", "sectors", "front_col", "active_id", "convoys", "industry", "manpower", "morale", "orders",
	"chronicle", "result", "reason", "time", "lost_rows", "squad_numbers", "priority", "tally", "_next_convoy", "_t2_accum", "_flow_accum", "_plan_accum", "_news"
]

func capture_theatre() -> Dictionary:
	var out := {"rng_state": rng.state}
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
