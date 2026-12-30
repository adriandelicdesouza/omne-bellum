class_name CountryCommander
extends RefCounted
## Runs one side of the country war (D3, D12). It gives the same orders a player can give, looks at its
## own bases directly, and knows the other side only from HexWorld.get_intel_for().

const THINK_SEC: float = 20.0
# assumption: how much stronger than the reported defenders it wants to be before it attacks
const ODDS: Dictionary = {"methodical": 1.7, "aggressive": 1.3, "fortress": 2.2, "maneuver": 1.5}
const HOME_CHAIN: Array[String] = ["refinery", "factory", "vehicle_garage", "resource_mine", "barracks"]
const STORE: Dictionary = {"soldier_supplies": 8, "bolt_rifle": 8, "ammo_rifle": 24, "lmg": 2, "rpg_launcher": 2, "shell_tank_75": 6} ## Crates.
const MEN_PER_BASE: int = 90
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
	_plan_building(war, own)
	_plan_orders(war, own)
	_plan_claims(war, own)
	_plan_army(war, own)


func _plan_building(war: CountryWar, own: Array[Vector2i]) -> void:
	var centre: Vector2i = war.home_of(faction) if own.has(war.home_of(faction)) else own[0]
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
		if not enemy_next_to(war, coord).is_empty():
			var works: int = 4 if doctrine == "fortress" else 2
			if war.works_in(coord) < works:
				war.build(faction, coord, "mg_garrison" if war.works_in(coord) % 2 == 0 else "rifle_garrison")
				continue
		var fields: Array = war.world.get_region(coord)["resource_fields"]
		if fields.any(func(f: Dictionary) -> bool: return f["type"] in ["salvage", "coal", "components"]):
			if not war.build(faction, coord, "refinery")["ok"]:
				war.build(faction, coord, "resource_mine")


## Orders whatever is scarcest compared with what it likes to have in store.
func _plan_orders(war: CountryWar, own: Array[Vector2i]) -> void:
	for coord in own:
		var listed: Dictionary = {}
		for o in war.town(coord)["orders"]:
			listed[o["item"]] = true
		var sp: Stockpile = war.stock(coord)
		if not war.buildings(coord, "factory").is_empty():
			var kinds: Array = STORE.keys()
			kinds.sort_custom(func(a: String, b: String) -> bool: return float(sp.get_crates(a)) / STORE[a] < float(sp.get_crates(b)) / STORE[b])
			for item in kinds:
				if listed.size() >= 3 or sp.get_crates(item) >= int(STORE[item]):
					break
				if not listed.has(item) and _has_parts(sp, item):
					war.order(faction, coord, item, 1)
					listed[item] = true
		if not war.buildings(coord, "vehicle_garage").is_empty():
			if war.trucks_total(faction) < 2 + own.size():
				if not listed.has("logi_truck"):
					war.order(faction, coord, "logi_truck", 1)
			elif sp.get_material("rmats") >= 200 and not listed.has("light_tank"):
				war.order(faction, coord, "light_tank", 1)


## A factory cannot start something for which the special materials are missing altogether.
func _has_parts(sp: Stockpile, item: String) -> bool:
	var cost: Dictionary = ItemCatalog.get_item(item)["craft_cost"]
	return cost.keys().all(func(mat: String) -> bool: return mat == "bmats" or sp.get_material(mat) >= int(cost[mat]))


func _plan_claims(war: CountryWar, own: Array[Vector2i]) -> void:
	if war.buildings(war.home_of(faction), "factory").is_empty() and own.size() == 1:
		return # industry first
	var sites: int = war.towns_of(faction, true).size() - own.size()
	if sites >= CountryWar.MAX_SITES:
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


func _plan_army(war: CountryWar, own: Array[Vector2i]) -> void:
	# A long lull makes it accept worse odds, down to an even fight.
	var odds: float = maxf(1.0, float(ODDS[doctrine]) - (war.clock_sec - _last_attack_sec) / PATIENCE_SEC)
	var targets: Dictionary = {} # enemy base -> {men needed, own bases next to it}
	for coord in own:
		var facing: Array[Dictionary] = enemy_next_to(war, coord)
		if facing.is_empty():
			var holds: bool = coord == war.home_of(faction) or war.world.get_region(coord)["is_victory_town"]
			war.set_men_wanted(faction, coord, CountryWar.VICTORY_GARRISON if holds else 0)
			war.set_priority(faction, coord, 1)
			continue
		var most: int = 0
		var least: int = 1 << 30
		for known in facing:
			var cover: float = CountryWar.DEFENDER_COVER * float(CountryWar.TERRAIN_COVER.get(war.world.get_region(known["coord"])["terrain"], 1.0))
			var needed: int = ceili((float(known["force_estimate"]) + CountryWar.GUARD_MAX) * odds * sqrt(cover)) + 4
			least = mini(least, needed)
			most = maxi(most, int(known["force_estimate"]))
			var goal: Dictionary = targets.get_or_add(known["coord"], {"needed": needed, "from": []})
			goal["from"].append(coord)
		war.set_men_wanted(faction, coord, clampi(maxi(least, most), 12, MEN_PER_BASE))
		war.set_priority(faction, coord, 2)
	for to in targets:
		var men: int = 0
		var ready: Array[Vector2i] = []
		for from in targets[to]["from"]:
			var here: int = war.men_in(from, faction)
			if war.attack_from(from).is_empty() and here >= 8 and war.items_in(from, "ammo_rifle") >= here * 2:
				ready.append(from)
				men += here
		if men < int(targets[to]["needed"]):
			continue
		for from in ready:
			war.attack(faction, from, to)
		_last_attack_sec = war.clock_sec


## Enemy bases it has been told about next to this one.
func enemy_next_to(war: CountryWar, coord: Vector2i) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for n in HexMath.neighbors(coord):
		var known: Dictionary = war.world.get_intel_for(faction, n)
		if known["spotted"] and known["owner"] == war.enemy_of(faction):
			out.append(known)
	return out
