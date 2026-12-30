class_name CountryCommander
extends RefCounted
## Runs one side of the country war (D3, D12). It gives the same orders a player can give, looks at its
## own bases directly, and knows the other side only from HexWorld.get_intel_for().

const THINK_SEC: float = 20.0
# assumption: how much stronger than the reported defenders it wants to be before it attacks
const ODDS: Dictionary = {"methodical": 1.7, "aggressive": 1.3, "fortress": 2.2, "maneuver": 1.5}
const HOME_CHAIN: Array[String] = ["refinery", "factory", "vehicle_garage", "resource_mine", "barracks", "storage_depot"]
const STORE: Dictionary = {"rations": 8, "soldier_supplies": 8, "bolt_rifle": 8, "ammo_rifle": 20, "garrison_supplies": 2, "bandage": 2, "lmg": 2, "ammo_mg": 3, "rpg_launcher": 1, "rocket_at": 2, "shell_tank_75": 4, "shell_arty_105": 4} ## Crates at a factory, on top of what the bases ask for.
## What it learns, in this order. Each doctrine starts with its own favourites.
const LEARNS: Dictionary = {
	"methodical": ["wire", "cans", "lmg", "posts", "howitzers", "medics", "diggers", "bunkers", "braced", "furnaces", "assembly", "mass"],
	"aggressive": ["lmg", "cars", "medics", "storm", "haul", "light_tanks", "cans", "furnaces", "assembly", "mass"],
	"fortress": ["wire", "posts", "bunkers", "cans", "braced", "obstacles", "at_guns", "concrete", "lmg", "casemates"],
	"maneuver": ["cars", "haul", "lmg", "lifts", "light_tanks", "cans", "medics", "braced"],
}
const LINE: Array[String] = ["mg_garrison", "rifle_garrison", "barbed_wire", "barbed_wire"]
const FORTRESS_LINE: Array[String] = ["mg_garrison", "rifle_garrison", "barbed_wire", "barbed_wire", "at_pillbox", "mg_garrison", "tank_traps", "tank_traps", "minefield", "mg_pillbox", "howitzer_garrison"]
const DUGOUTS: int = 2
const SAP_TO_M: float = 150.0
const BASES_PER_FACTORY: int = 7
const PATIENCE_SEC: float = 9000.0 ## Seconds of quiet that lower the odds it asks for by 1.

var faction: String
var doctrine: String
var _wait: float = 0.0
var _last_attack_sec: float = -1.0


func _init(p_faction: String, p_doctrine: String = "methodical") -> void:
	faction = p_faction
	doctrine = p_doctrine if ODDS.has(p_doctrine) else "methodical"


func step(dt: float, war: CountryWar) -> void:
	_wait -= dt
	if _wait > 0.0:
		return
	_wait = THINK_SEC
	if _last_attack_sec < 0.0:
		_last_attack_sec = war.clock_sec
	var own: Array[Vector2i] = war.towns_of(faction)
	if own.is_empty():
		return
	_plan_learning(war)
	_plan_building(war, own)
	_plan_orders(war, own)
	_plan_claims(war, own)
	_plan_army(war, own)


func _plan_learning(war: CountryWar) -> void:
	var tree: TechTree = war.tech[faction]
	if not tree.queue.is_empty() or war.buildings(war.home_of(faction), "vehicle_garage").is_empty():
		return # industry first
	for step in LEARNS[doctrine] + TechTree.STEPS.keys():
		if tree.want(step):
			return


## Marks out the next piece of a joined trench line towards an enemy, if one is missing.
func _dig(war: CountryWar, coord: Vector2i, toward: Vector2i) -> bool:
	var dug: Array = war.buildings(coord, "", false).filter(CountryTrenches.is_trench)
	var way: Vector2 = HexMath.to_world_2d(toward - coord, 1.0).normalized()
	var pieces: Array[Array] = CountryTrenches.plan(way)
	for i in range(pieces.size()):
		var piece: Array = pieces[i]
		if dug.any(func(s: Dictionary) -> bool: return (s["pos"] as Vector3).distance_to(piece[0]) < 1.0 and (s["end_pos"] as Vector3).distance_to(piece[1]) < 1.0):
			continue
		if war.place(faction, coord, "trench_connector" if i < CountryTrenches.WAY_UP.size() - 1 else "trench", piece[0], 0.0, piece[1])["ok"]:
			return true
	return false


## Behind a finished line: a dugout against shells, and a sap towards a base that is to be taken.
func _dig_more(war: CountryWar, coord: Vector2i, toward: Vector2i) -> bool:
	var here: Array[Dictionary] = war.buildings(coord, "", false)
	var way: Vector2 = HexMath.to_world_2d(toward - coord, 1.0).normalized()
	var right := Vector2(-way.y, way.x)
	if war.buildings(coord, "dugout", false).size() < DUGOUTS and war.stock(coord).get_material("bmats") >= 100:
		for side in [1.0, -1.0]:
			var at: Vector2 = way * 78.0 + right * 21.0 * side
			var spot: Array = CountryTrenches.dugout_spot(here, Vector3(at.x, 0.0, at.y))
			if war.place(faction, coord, "dugout", spot[0], spot[1])["ok"]:
				return true
	if war.objective_at(faction, toward) == "take" and war.buildings(coord, "sap", false).is_empty():
		var from: Vector2 = way * CountryTrenches.FIRE_LINE[0].x
		return war.place_line(faction, coord, "sap", TrenchShapes.lay("sawtooth", from, way * SAP_TO_M, right))["ok"]
	return false


## The next piece of the line it can already make, or "" when the line stands.
func _next_work(war: CountryWar, coord: Vector2i) -> String:
	var tally: Dictionary = {}
	for def_id in FORTRESS_LINE if doctrine == "fortress" else LINE:
		tally[def_id] = int(tally.get(def_id, 0)) + 1
		if war.tech[faction].can_make(def_id) and war.buildings(coord, def_id, false).size() < tally[def_id]:
			return def_id
	return ""


## Raises the base and then its defences a tier, one at a time.
func _strengthen(war: CountryWar, coord: Vector2i) -> bool:
	if war.stock(coord).get_material("bmats") < 100:
		return false
	for s in [war.core_of(coord)] + war.buildings(coord):
		if war.upgrade(faction, coord, s["id"])["ok"]:
			return true
	return false


func _plan_building(war: CountryWar, own: Array[Vector2i]) -> void:
	var centre: Vector2i = war.home_of(faction) if own.has(war.home_of(faction)) else own[0]
	var factories: int = 0
	for coord in own:
		factories += war.buildings(coord, "factory", false).size()
	for coord in own:
		if war.buildings(coord, "", false).size() != war.buildings(coord).size():
			continue # finish what is started
		if coord == centre:
			for def_id in HOME_CHAIN:
				if war.buildings(coord, def_id, false).is_empty() and war.build(faction, coord, def_id)["ok"]:
					break
			continue
		if war.buildings(centre, "vehicle_garage").is_empty():
			continue
		var facing: Array[Dictionary] = enemy_next_to(war, coord)
		if not facing.is_empty():
			var next: String = _next_work(war, coord)
			if next != LINE[0] and _dig(war, coord, facing[0]["coord"]):
				continue # a gun first, then the trench
			if next.is_empty() and _dig_more(war, coord, facing[0]["coord"]):
				continue
			if not next.is_empty():
				war.build(faction, coord, next, facing[0]["coord"])
				continue
			if war.build(faction, coord, "field_hospital")["ok"] or _strengthen(war, coord):
				continue
		elif factories * BASES_PER_FACTORY < own.size() and HexMath.distance(coord, centre) <= 2 and not war.buildings(coord, "refinery").is_empty():
			if war.build(faction, coord, "factory")["ok"]:
				factories += 1
				continue
		var fields: Array = war.world.get_region(coord)["resource_fields"]
		if fields.any(func(f: Dictionary) -> bool: return f["type"] in ["salvage", "coal", "components"]):
			if not war.build(faction, coord, "refinery")["ok"]:
				war.build(faction, coord, "resource_mine")


## Orders whatever is scarcest compared with what it likes to have in store.
func _plan_orders(war: CountryWar, own: Array[Vector2i]) -> void:
	var asked: Dictionary = war.all_asked_for(faction)
	for coord in own:
		var listed: Dictionary = {}
		for o in war.town(coord)["orders"]:
			listed[o["item"]] = true
		var sp: Stockpile = war.stock(coord)
		if not war.buildings(coord, "factory").is_empty():
			var aim: Dictionary = {}
			for item in STORE:
				if war.tech[faction].can_make(item):
					aim[item] = float(int(STORE[item]) + int(asked.get(item, 0)))
			var kinds: Array = aim.keys()
			kinds.sort_custom(func(a: String, b: String) -> bool: return float(sp.get_crates(a)) / aim[a] < float(sp.get_crates(b)) / aim[b])
			for item in kinds:
				if listed.size() >= 4 or sp.get_crates(item) >= int(aim[item]):
					break
				if not listed.has(item) and _has_parts(sp, item):
					war.order(faction, coord, item, clampi(int(aim[item]) - sp.get_crates(item), 1, 5) if war.knows(faction, "mass") else 1)
					listed[item] = true
		if not war.buildings(coord, "vehicle_garage").is_empty():
			if war.trucks_total(faction) < 2 + own.size():
				if not listed.has("logi_truck"):
					war.order(faction, coord, "logi_truck", 1)
			else:
				_plan_armour(war, coord, listed)


## The heaviest tank it can make, and a howitzer for every two.
func _plan_armour(war: CountryWar, coord: Vector2i, listed: Dictionary) -> void:
	var guns: int = 0
	var tanks: int = 0
	for v in war.vehicles.vehicles_for_faction(faction):
		guns += 1 if v["blueprint_id"] == "towed_howitzer" else 0
		tanks += 1 if CountryWar.TANK_POWER.has(v["blueprint_id"]) else 0
	var pick: String = ""
	for id in ["towed_howitzer"] if guns * 2 <= tanks else ["medium_tank", "light_tank", "armored_car"]:
		if pick.is_empty() and war.tech[faction].can_make(id):
			pick = id
	if pick.is_empty() or listed.has(pick):
		return
	if war.stock(coord).get_material("rmats") >= int(ItemCatalog.get_vehicle(pick)["craft_cost"]["rmats"]) + 60:
		war.order(faction, coord, pick, 1)


## A factory cannot start something for which the special materials are missing altogether.
func _has_parts(sp: Stockpile, item: String) -> bool:
	var cost: Dictionary = ItemCatalog.get_item(item)["craft_cost"]
	return cost.keys().all(func(mat: String) -> bool: return mat == "bmats" or sp.get_material(mat) >= int(cost[mat]))


func _plan_claims(war: CountryWar, own: Array[Vector2i]) -> void:
	if war.buildings(war.home_of(faction), "factory").is_empty() and own.size() == 1:
		return # industry first
	if war.new_sites(faction) >= CountryWar.MAX_SITES:
		return
	var best: Vector2i = own[0]
	var best_score: float = -INF
	for coord in own:
		for n in HexMath.neighbors(coord):
			if not war.can_claim(faction, n)["ok"]:
				continue
			var reg: Dictionary = war.world.get_region(n)
			var score: float = 3.0 if reg["is_victory_town"] else 0.0
			score += float((reg["resource_fields"] as Array).size())
			score -= 0.4 * float(HexMath.distance(n, war.home_of(faction)))
			if score > best_score:
				best_score = score
				best = n
	if best_score > -INF:
		war.claim(faction, best)


## Marks what it wants taken; its staff does the rest, as the player's does.
func _plan_army(war: CountryWar, own: Array[Vector2i]) -> void:
	# A long lull makes it accept worse odds.
	var boldness: float = float(ODDS[doctrine]) - (war.clock_sec - _last_attack_sec) / PATIENCE_SEC
	if not war.battles.values().filter(func(b: Dictionary) -> bool: return b["faction"] == faction).is_empty():
		_last_attack_sec = war.clock_sec
	var weakest: Vector2i = own[0]
	var least: float = INF
	for coord in own:
		for known in enemy_next_to(war, coord):
			var men: float = float(known["force_estimate"]) - (15.0 if war.world.get_region(known["coord"])["is_victory_town"] else 0.0)
			if men < least:
				least = men
				weakest = known["coord"]
	var marks: Dictionary = war.objectives.get(faction, {})
	if least == INF or marks.size() >= 2 or marks.has(weakest):
		return
	if float(war.men_needed(faction, weakest)) * boldness / CountryWar.ATTACK_ODDS <= float(war.deployment.living_count(faction)):
		war.set_objective(faction, weakest)


## Enemy bases it has been told about next to this one.
func enemy_next_to(war: CountryWar, coord: Vector2i) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for n in HexMath.neighbors(coord):
		var known: Dictionary = war.world.get_intel_for(faction, n)
		if known["spotted"] and known["owner"] == war.enemy_of(faction):
			out.append(known)
	return out
