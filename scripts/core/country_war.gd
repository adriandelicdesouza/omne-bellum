class_name CountryWar
extends RefCounted
## The country level of the war (D7, D10, D11, D12). Both sides start with one home town, a few
## materials and two trucks: no soldiers, no front, nothing decided. Everything after that is built.
## Supply, numbers, equipment and fieldworks decide battles here; nobody is positioned by hand.
##
## Nothing is counted twice. Men are DeploymentManager soldiers, trucks and tanks are VehicleRegistry
## vehicles, buildings are BaseBuilder structures and goods sit in LogisticsEconomy stockpiles, so the
## hexagon and soldier levels look at the same records. Both sides use only the orders below.

signal report(faction: String, text: String, priority: String, coord: Vector2i)
signal country_changed()

const VERSION: int = 2 ## 2 added maintenance supplies, ruins and garrisons.
const TOWN_PREFIX: String = "town_"

# assumption: every number in this block is a first tuning value, not a sourced one
const START_MATERIALS: Dictionary = {"bmats": 900, "rmats": 100}
const START_TRUCKS: int = 2
const SEC_PER_HOUR: float = 180.0 ## Same as WarDirector.REAL_SEC_PER_GAME_HOUR.
const CREW_WORK_PER_SEC: float = 3.0 ## Building work a town's own people do.
const SOLDIER_WORK_PER_SEC: float = 0.08 ## Every soldier in a base digs and carries as well.
const HAND_RATE_PER_SEC: float = 2.0 ## Raw goods picked by hand from one field.
const MINE_RATE_PER_SEC: float = 4.0 ## Added by each resource mine.
const RAW_CAP: int = 2000
const HAND_SORT_PER_SEC: float = 0.25 ## Materials a town without a refinery sorts out of salvage.
const REFINE_BATCH: int = 200
const FACTORY_KEEP: Dictionary = {"bmats": 400, "rmats": 60, "emats": 160} ## What trucks keep at a factory.
const SWEEP_SEC: float = 10.0
const INTEL_SEC: float = 30.0
const BATTLE_STEP_SEC: float = 5.0
const AMMO_A_MAN: int = 2 ## Rounds of supply each man needs before the staff attacks: eight minutes of fighting.
const LATE_SEC: float = 6.0 ## Every so many seconds a base waits for a truck make it a point more urgent.
const TRUCK_MATERIALS: int = 400
const TRUCK_CRATES: int = 15
const TRUCK_SPEED_MPS: float = 14.5 ## Same as the logi_truck blueprint.
const MARCH_SPEED_MPS: float = 4.0 ## Men ride part of the way.
const MEALS_A_DAY: float = 3.0 ## Rations one soldier eats. This is what limits an army.
const DAY_SEC: float = 4320.0
const CANS_LAST: float = 0.75 ## What canned food leaves of that.
const HUNGRY_POWER: float = 0.5 ## How hard men fight with nothing left to live on,
const HUNGRY_LEAVE: float = 0.01 ## and the part of them that goes home every sweep.
const HOME_WATCH: int = 8 ## Men the staff keeps in a home or victory town that sees no enemy.
const LINE_WATCH: int = 10 ## And next to an enemy base, on top of half of what is there.
const RECRUIT_BATCH: int = 10
const BARRACKS_BATCH: int = 20
const GUARD_MAX: float = 6.0 ## Townspeople who defend a base with no soldiers in it.
const GUARD_REGEN_PER_SEC: float = 0.01
const ATTACK_ODDS: float = 1.5 ## How much stronger than the reported defenders an attack should be.
const KILL_RATE: float = 0.0022 ## Men put out of action each second by one supplied man.
const DEFENDER_COVER: float = 1.3
const NO_AMMO_FACTOR: float = 0.15
const SEC_PER_ROUND: float = 240.0 ## One unit of rifle ammunition lasts a fighting man this long.
const BREAK_OFF_RATIO: float = 0.3
const TERRAIN_COVER: Dictionary = {"plains": 1.0, "coast": 1.0, "marsh": 1.15, "forest": 1.25, "hills": 1.3, "pass": 1.4, "mountain": 1.6}
const TANK_POWER: Dictionary = {"armored_car": 5.0, "halftrack_apc": 5.0, "light_tank": 10.0, "medium_tank": 18.0}
const GUN_SEC_PER_SHELL: float = 10.0
const GUN_MEN_PER_SHELL: float = 0.25
const MORALE_PER_DEATH: float = 0.0004
const MORALE_PER_BASE: float = 0.04
const MORALE_REGEN_PER_SEC: float = 0.00001

const VOLUNTEERS_PER_HOUR: float = 2.0 ## New men a side can call up each hour,
const VOLUNTEERS_PER_TOWN: float = 0.7 ## and what each base adds.
const MAX_SITES: int = 2 ## New bases under construction per side, so nobody wins by land grab.
const VICTORY_GARRISON: int = 1 ## A victory town counts only with somebody in it.
const BUILD_RESERVE_MAX: int = 400 ## Materials kept back from the factory while something waits to be built.
const WEARY_AFTER_SEC: float = 25920.0 ## 6 days at 180 s an hour. From here on fewer victory towns are needed,
const WEARY_EVERY_SEC: float = 4320.0 ## one less every day.

## What each piece of defence is worth, standing between the base and the attack. Lines count by length, per 8 m.
const DEFENCE_WORTH: Dictionary = {
	"trench": 0.5, "trench_connector": 0.15, "sap": 0.1, "rifle_pit": 0.2, "dugout": 0.2, "sandbag_wall": 0.25, "barbed_wire": 0.25, "tank_traps": 0.1, "minefield": 0.4,
	"rifle_pillbox": 0.6, "mg_pillbox": 1.0, "at_pillbox": 0.4, "rifle_garrison": 1.0, "mg_garrison": 1.5,
	"at_garrison": 0.6, "howitzer_garrison": 0.4, "observation_bunker": 0.4, "bunker_square": 0.5, "bunker_corner": 0.5,
}
const STOPS_TANKS: Dictionary = {"tank_traps": 0.5, "minefield": 0.4, "at_pillbox": 1.0, "at_garrison": 1.6}
## Foxhole's rules, from https://foxhole.wiki.gg (Maintenance Supplies, Bunker Base, Bunker, Town Base, Artillery
## Garrison, Mass Production Factory, Storage Depot). Its hours are used as hours of the game's clock.
const UPKEEP_AN_HOUR: float = 1.0 ## Maintenance supplies each structure the army built uses in an hour.
const UPKEEP_STORE_H: float = 24.0 ## assumption: hours of them the staff keeps.
const DECAY_AFTER_H: Array[float] = [30.0, 30.0, 75.0] ## Hours without them before a structure starts to fall apart, by tier,
const DECAY_TAKES_H: Array[float] = [31.0, 31.0, 45.0] ## and how long that takes.
const UPKEEP_MENDS_AN_HOUR: float = 0.01 ## Part of its strength a looked-after structure gets back.
const SMALL_GARRISON_H: float = 14.5 ## Hours a base must be held for tier 2,
const LARGE_GARRISON_H: float = 60.0 ## and for tier 3.
const GARRISON_MEN: float = 30.0 ## assumption: this many soldiers make a garrison settle in twice as fast.
const LOOT_LEFT: float = 0.25 ## What a rebuilt enemy base still has in store. Kits and maintenance supplies are always lost.
const TIER_WORTH: Array[float] = [1.0, 1.5, 2.2] ## assumption: what a stronger piece counts for
const GUARD_TIER: float = 0.5 ## assumption: what each tier of the base adds to its townspeople
const FIRE_ARC_COS: float = 0.5 ## An artillery garrison covers 120 degrees.
const WRECK_PER_SHELL: float = 0.002 ## assumption: how much of a town one shell knocks down
const GARRISON_GUN_SEC: Array[float] = [15.0, 13.0, 10.0] ## Seconds between the shells of an artillery garrison, by tier.
const DEPOT_HAUL: float = 1.5 ## assumption: trucks loaded at a storage depot carry this much more.
const KEEP_NO_DEPOT: int = 40 ## assumption: crates of one thing a base can keep without a storage depot
const BATCH_MIN: int = 3 ## Mass production makes 3 to 9 crates at a time, at the discount LogisticsEconomy gives.
const BATCH_SLOWER: float = 1.5 ## assumption: Foxhole's factory for it is ten times slower alone and 1.3 times faster when its queue is full.
const COVER_MOST: float = 1.4 ## What endless digging would add to a base's cover.
const COVER_HALFWAY: float = 5.0
const DEFENCES_MAX: int = 80
const PIECE_LEAST: float = 0.25 ## assumption: the shortest piece still takes this part of a full one's work.
const TRENCH_COUNTS_M: float = 24.0 ## assumption: this much trench counts as one of them.
const REACH_M: float = 200.0 ## How far from its middle a base can build.
## What can be built from the country level.
const BUILDABLE: Array[String] = ["refinery", "factory", "vehicle_garage", "resource_mine", "storage_depot", "barracks", "field_hospital", "watchtower"]
const ONE_PER_TOWN: Array[String] = ["refinery", "factory", "vehicle_garage", "storage_depot", "barracks", "field_hospital", "watchtower"]
const FACTORY_ITEMS: Array[String] = ["rations", "soldier_supplies", "bolt_rifle", "ammo_rifle", "garrison_supplies", "bandage", "lmg", "ammo_mg", "rpg_launcher", "rocket_at", "shell_tank_75", "shell_arty_105"]
const KEEP_MATERIALS: Array[String] = ["bmats", "rmats", "emats"] ## These can be kept in store as well, by the hundred.
const KEEP_MOST: int = 200 ## Crates of one thing, or hundreds of a material times ten.
const SAVED_BY_HOSPITAL: float = 0.4
const LMG_POWER: float = 1.2
const ROCKETS_LEAVE: float = 0.66 ## What enemy tanks still count for.
const STORM_MINDS: float = 0.66 ## What defences still count for against assault troops.
const GARAGE_ITEMS: Array[String] = ["logi_truck", "armored_car", "light_tank", "medium_tank", "towed_howitzer"]

var world: HexWorld
var economy: LogisticsEconomy
var builder: BaseBuilder
var deployment: DeploymentManager
var vehicles: VehicleRegistry

var objectives: Dictionary = {} ## faction -> {Vector2i: "take" or "hold"}
var tech: Dictionary = {} ## faction -> TechTree
var towns: Dictionary = {} ## Vector2i -> town record
var marches: Array[Dictionary] = [] ## {kind, id, faction, from, to, left, total}
var truck_returns: Array[Dictionary] = [] ## {faction, left}
var battles: Dictionary = {} ## "from>to" -> {from, to, faction, start_men, elapsed}
var clock_sec: float = 0.0

var _rng := RandomNumberGenerator.new()
var _sweep_accum: float = 0.0
var _intel_accum: float = 0.0
var _battle_accum: float = 0.0
var _losses: Dictionary = {} ## "coord|faction" -> part of a man not yet lost
var _next_order: int = 1
var _by_hex: Dictionary = {} ## Vector2i -> structures there, rebuilt when buildings come or go.
var _indexed: int = -1
var _men_dirty: bool = true ## Set when soldiers move, join or are looked at afresh.
var _squads_at: Dictionary = {} ## faction -> Vector2i -> squads that are there and not on the road
var _alive: Dictionary = {} ## squad id -> ids of its living men


func bind(p_world: HexWorld, p_economy: LogisticsEconomy, p_builder: BaseBuilder, p_deployment: DeploymentManager, p_vehicles: VehicleRegistry) -> void:
	world = p_world
	economy = p_economy
	builder = p_builder
	builder.link_trenches = false
	deployment = p_deployment
	vehicles = p_vehicles
	world.victory_garrison = VICTORY_GARRISON
	tech = {world.west_faction: TechTree.new(), world.east_faction: TechTree.new()}


## Gives each side its home town. Nothing else belongs to anybody.
func begin() -> void:
	_rng.seed = maxi(1, world.world_seed)
	for coord in world.ordered_coords:
		_register_fields(coord)
	for pair in [[world.west_faction, world.west_capital], [world.east_faction, world.east_capital]]:
		var faction: String = pair[0]
		var home: Vector2i = pair[1]
		_add_home_fields(home)
		_new_town(home, faction)
		var sid: String = _place("town_hall", faction, home, Vector3.ZERO, 0.0)
		builder.work_structure(sid, BaseCatalog.work_for_tier("town_hall", 1), BaseCatalog.upgrade_cost("town_hall", 1))
		var sp: Stockpile = stock(home)
		for mat in START_MATERIALS:
			sp.add_material(mat, START_MATERIALS[mat])
		for _i in range(START_TRUCKS):
			vehicles.spawn_vehicle("logi_truck", faction, home, Vector3(24.0, 0.0, 24.0), 0.0, 1.0)
		towns[home]["site"] = false
		towns[home]["guard"] = guard_most(home)
		towns[home]["held_sec"] = SMALL_GARRISON_H * SEC_PER_HOUR
	_publish_strengths()
	_refresh_intel(true)


# ------------------------------------------------------------------ questions

func town(coord: Vector2i) -> Dictionary:
	return towns.get(coord, {})


func stock(coord: Vector2i) -> Stockpile:
	var dep: Dictionary = economy.depots.get(town_id(coord), {})
	return dep.get("stockpile") as Stockpile


static func town_id(coord: Vector2i) -> String:
	return TOWN_PREFIX + HexMath.coord_key(coord)


func enemy_of(faction: String) -> String:
	return world.east_faction if faction == world.west_faction else world.west_faction


## Finished bases of one side, in a fixed order.
func towns_of(faction: String, with_sites: bool = false) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for coord in world.ordered_coords:
		var t: Dictionary = towns.get(coord, {})
		if not t.is_empty() and t["faction"] == faction and (with_sites or not t["site"]):
			out.append(coord)
	return out


func home_of(faction: String) -> Vector2i:
	return world.west_capital if faction == world.west_faction else world.east_capital


func squads_in(coord: Vector2i, faction: String) -> Array[Dictionary]:
	if _men_dirty:
		_men_dirty = false
		_squads_at.clear()
		_alive.clear()
		var away: Dictionary = {}
		for m in marches:
			away[m["id"]] = true
		for sid in deployment.squads:
			var sq: Dictionary = deployment.squads[sid]
			if not away.has(sid) and not _living(sq).is_empty():
				((_squads_at.get_or_add(sq["faction"], {}) as Dictionary).get_or_add(Vector2i(sq["hex_coord"]), []) as Array).append(sq)
	var out: Array[Dictionary] = []
	out.assign(_squads_at.get(faction, {}).get(coord, []))
	return out


func men_in(coord: Vector2i, faction: String) -> int:
	var n: int = 0
	for sq in squads_in(coord, faction):
		n += _living(sq).size()
	return n


func men_coming(coord: Vector2i, faction: String) -> int:
	var n: int = 0
	for m in marches:
		if m["kind"] == "squad" and m["to"] == coord and m["faction"] == faction and deployment.squads.has(m["id"]):
			n += _living(deployment.squads[m["id"]]).size()
	return n


func vehicles_in(coord: Vector2i, faction: String, blueprint: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for v in vehicles.vehicles_for_faction(faction):
		if Vector2i(v["hex_coord"]) == coord and (blueprint.is_empty() or v["blueprint_id"] == blueprint) and not _is_marching(v["id"]):
			out.append(v)
	return out


func trucks_total(faction: String) -> int:
	var n: int = 0
	for v in vehicles.vehicles_for_faction(faction):
		if v["blueprint_id"] == "logi_truck":
			n += 1
	return n


func trucks_free(faction: String) -> int:
	var busy: int = 0
	for c in economy.convoys.values():
		if c["faction"] == faction:
			busy += 1
	for r in truck_returns:
		if r["faction"] == faction:
			busy += 1
	return maxi(0, trucks_total(faction) - busy)


func buildings(coord: Vector2i, def_id: String = "", built_only: bool = true) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s in _structures(coord):
		if s["state"] == "ruined" or (built_only and s["state"] != "built") or (not def_id.is_empty() and s["def_id"] != def_id):
			continue
		out.append(s)
	return out


## The middle of a base: its town hall or forward base.
func core_of(coord: Vector2i) -> Dictionary:
	for s in _structures(coord):
		if s["def_id"] in ["town_hall", "fob"] and s["state"] != "ruined":
			return s
	return {}


func base_tier(coord: Vector2i) -> int:
	return int(core_of(coord).get("tier", 1))


## 0 a provisional garrison, 1 a small one, 2 a large one.
func garrison_level(coord: Vector2i) -> int:
	var hours: float = float(towns.get(coord, {}).get("held_sec", 0.0)) / SEC_PER_HOUR
	return 2 if hours >= LARGE_GARRISON_H else (1 if hours >= SMALL_GARRISON_H else 0)


func guard_most(coord: Vector2i) -> float:
	return GUARD_MAX * (1.0 + GUARD_TIER * float(base_tier(coord) - 1)) + float(int(towns.get(coord, {}).get("posts", 0)) * CountryTrenches.POST_GUARD)


## New bases under construction. Ruins being put up again do not count.
func new_sites(faction: String) -> int:
	var n: int = 0
	for coord in towns_of(faction, true):
		n += 1 if towns[coord]["site"] and not towns[coord].get("ruin", false) else 0
	return n


## What needs maintenance supplies: everything the army put up itself. Town halls and industry do not, and a
## trench that is only earth is kept up by digging.
func upkept_in(coord: Vector2i) -> Array[Dictionary]:
	return buildings(coord, "", false).filter(func(s: Dictionary) -> bool: return s["state"] != "blueprint" and not ((CountryTrenches.is_trench(s) or s["def_id"] == "rifle_pit") and int(s["tier"]) == 1) and (DEFENCE_WORTH.has(s["def_id"]) or s["def_id"] in ["fob", "watchtower"]))


## Hours until the first structure here starts to fall apart, or -1 when they are looked after.
func hours_to_decay(coord: Vector2i) -> float:
	var bare: float = float(towns[coord].get("bare_sec", 0.0)) / SEC_PER_HOUR
	return -1.0 if bare <= 0.0 else maxf(0.0, DECAY_AFTER_H[0] - bare)


## Whether one structure can be made a tier stronger now.
func can_upgrade(faction: String, coord: Vector2i, id: String) -> Dictionary:
	var t: Dictionary = towns.get(coord, {})
	var s: Dictionary = builder.structures.get(id, {})
	if t.is_empty() or t["faction"] != faction or t["site"] or s.is_empty() or Vector2i(s["hex_coord"]) != coord:
		return _no("You need a finished base here first.")
	var to: int = int(s["tier"]) + 1
	var is_base: bool = s["def_id"] in ["town_hall", "fob"]
	var def: Dictionary = BaseCatalog.get_def(s["def_id"])
	if not (is_base or DEFENCE_WORTH.has(s["def_id"])) or to > int(def["max_tier"]):
		return _no("This cannot be made any stronger.")
	if s["state"] != "built":
		return _no("It is still being worked on.")
	if float(s["dry_sec"]) > 0.0:
		return _no("The concrete is still drying.")
	if not knows(faction, "braced" if to == 2 else "concrete"):
		return _no("That needs %s from technology." % String(TechTree.STEPS["braced" if to == 2 else "concrete"]["name"]).to_lower())
	if garrison_level(coord) < to - 1:
		return _no("That needs a %s garrison: hold this base %d more hours." % ["small" if to == 2 else "large", ceili((SMALL_GARRISON_H if to == 2 else LARGE_GARRISON_H) - float(t.get("held_sec", 0.0)) / SEC_PER_HOUR)])
	if not is_base and base_tier(coord) < mini(to, int(BaseCatalog.get_def(core_of(coord)["def_id"])["max_tier"])):
		return _no("Make the base itself stronger first.")
	return {"ok": true, "reason": ""}


func upgrade(faction: String, coord: Vector2i, id: String) -> Dictionary:
	var check: Dictionary = can_upgrade(faction, coord, id)
	if check["ok"]:
		check = builder.start_upgrade(id, int(builder.structures[id]["tier"]) + 1)
		country_changed.emit()
	return check


func knows(faction: String, step: String) -> bool:
	return (tech[faction] as TechTree).has(step)


func _needs_step(faction: String, id: String) -> Dictionary:
	if (tech[faction] as TechTree).can_make(id):
		return {"ok": true, "reason": ""}
	return _no("That needs %s from technology." % String(TechTree.STEPS[TechTree.step_for(id)]["name"]).to_lower())


## How many defences a base looks after. Trenches count by length, however many pieces they are drawn in.
func works_in(coord: Vector2i) -> int:
	var n: int = 0
	var dug: float = 0.0
	for s in buildings(coord):
		if CountryTrenches.is_trench(s):
			dug += CountryTrenches.length(s)
		elif DEFENCE_WORTH.has(s["def_id"]):
			n += 1
	return n + ceili(dug / TRENCH_COUNTS_M)


## Adds up a table of worths over the defences of a base. Given where the attack comes from, a piece on that
## side counts in full and one on the far side for a quarter.
func _worth(coord: Vector2i, table: Dictionary, from: Variant) -> float:
	var sum: float = 0.0
	var toward := Vector2.ZERO
	if from != null:
		toward = (HexMath.to_world_2d(from, 1.0) - HexMath.to_world_2d(coord, 1.0)).normalized()
	var trenches: Dictionary = {}
	if table.has("trench"):
		trenches = CountryTrenches.worths(_structures(coord), toward, float(men_in(coord, towns[coord]["faction"])) + float(towns[coord]["guard"]) if towns.has(coord) else 0.0)
	for s in buildings(coord, "", false):
		if s["state"] == "blueprint" or not table.has(s["def_id"]):
			continue
		var worth: float = float(table[s["def_id"]]) * TIER_WORTH[clampi(int(s["tier"]), 1, 3) - 1] * float(s["hp"]) / maxf(1.0, float(s["max_hp"]))
		var at := Vector2(s["pos"].x, s["pos"].z)
		var end := Vector2(s["end_pos"].x, s["end_pos"].z)
		if BaseCatalog.is_linear(s["def_id"]) and end != Vector2.ZERO:
			worth *= at.distance_to(end) / 8.0
			at = (at + end) * 0.5
		if from != null and at.length() > 1.0:
			worth *= 0.25 + 0.75 * maxf(0.0, at.normalized().dot(toward))
		sum += worth * float(trenches.get(s["id"], 1.0))
	return sum


## Whether an artillery garrison can fire that way.
func _faces(s: Dictionary, toward: Vector2) -> bool:
	return Vector2(sin(float(s["yaw_rad"])), cos(float(s["yaw_rad"]))).dot(toward) >= FIRE_ARC_COS - 0.001


## How much harder a defender in this hexagon is to hit than a man in an open field.
func cover_of(coord: Vector2i, from: Variant = null, storm: bool = false) -> float:
	var ground: float = float(TERRAIN_COVER.get(world.get_region(coord).get("terrain", "plains"), 1.0))
	var works: float = _worth(coord, DEFENCE_WORTH, from) * (STORM_MINDS if storm else 1.0)
	return DEFENDER_COVER * ground * (1.0 + COVER_MOST * (1.0 - exp(-works / COVER_HALFWAY)))


## Whole crates plus loose items, counted in single items.
func items_in(coord: Vector2i, item: String) -> int:
	var sp: Stockpile = stock(coord)
	return 0 if sp == null else sp.get_unboxed(item) + sp.get_crates(item) * ItemCatalog.crate_size(item)


func can_claim(faction: String, coord: Vector2i) -> Dictionary:
	if not world.has_hex(coord) or world.get_region(coord)["is_water"]:
		return _no("That is open water.")
	if towns.has(coord):
		return _no("There is already a base here.")
	if new_sites(faction) >= MAX_SITES:
		return _no("Your crews are already building %d new bases." % MAX_SITES)
	for n in HexMath.neighbors(coord):
		if towns.has(n) and towns[n]["faction"] == faction and not towns[n]["site"]:
			return {"ok": true, "reason": ""}
	return _no("Only ground next to one of your bases can be claimed.")


## Whether a side has the technology for something, whatever else it lacks.
func knows_how(faction: String, def_id: String) -> bool:
	return _needs_step(faction, def_id)["ok"]


func can_build(faction: String, coord: Vector2i, def_id: String) -> Dictionary:
	var t: Dictionary = towns.get(coord, {})
	if t.is_empty() or t["faction"] != faction or t["site"]:
		return _no("You need a finished base here first.")
	if not BUILDABLE.has(def_id) and not DEFENCE_WORTH.has(def_id):
		return _no("That cannot be built from here.")
	var learned: Dictionary = _needs_step(faction, def_id)
	if not learned["ok"]:
		return learned
	if ONE_PER_TOWN.has(def_id) and not buildings(coord, def_id, false).is_empty():
		return _no("This base already has one.")
	var fields: int = world.get_region(coord)["resource_fields"].size()
	if def_id == "resource_mine" and buildings(coord, def_id, false).size() >= fields:
		return _no("Every field here already has a mine." if fields > 0 else "There is nothing to mine here.")
	if DEFENCE_WORTH.has(def_id) and works_in(coord) >= DEFENCES_MAX:
		return _no("This base cannot look after any more defences.")
	return {"ok": true, "reason": ""}


# ------------------------------------------------------------------ orders

## Marks out a new base on free ground. Trucks bring the materials and the crew builds it.
func claim(faction: String, coord: Vector2i) -> Dictionary:
	var check: Dictionary = can_claim(faction, coord)
	if not check["ok"]:
		return check
	_new_town(coord, faction)
	_place("fob", faction, coord, Vector3.ZERO, 0.0)
	country_changed.emit()
	return {"ok": true, "reason": ""}


## Builds in the next free place; defences go on the side of `toward`. place() takes an exact spot instead.
func build(faction: String, coord: Vector2i, def_id: String, toward: Variant = null) -> Dictionary:
	var check: Dictionary = can_build(faction, coord, def_id)
	if not check["ok"]:
		return check
	var at: Vector3 = _free_slot(coord, def_id, faction, toward)
	if at == Vector3.INF:
		return _no("There is no room left.")
	return place(faction, coord, def_id, at, atan2(at.x, at.z))


## Whether a building may stand exactly here, in metres from the middle of the base.
func can_place(faction: String, coord: Vector2i, def_id: String, at: Vector3, yaw: float, end: Vector3 = Vector3.ZERO) -> Dictionary:
	var check: Dictionary = can_build(faction, coord, def_id)
	if not check["ok"]:
		return check
	if maxf(Vector2(at.x, at.z).length(), Vector2(end.x, end.z).length()) > REACH_M:
		return _no("Too far from the base.")
	check = builder.validate_placement(def_id, at, yaw, end, faction, 0.0, 0.0, coord)
	return check if check["ok"] else _no("Something is in the way." if String(check["reason"]).begins_with("Overlaps") else check["reason"])


func place(faction: String, coord: Vector2i, def_id: String, at: Vector3, yaw: float, end: Vector3 = Vector3.ZERO) -> Dictionary:
	var check: Dictionary = can_place(faction, coord, def_id, at, yaw, end)
	if not check["ok"]:
		return check
	_place(def_id, faction, coord, at, yaw, end)
	country_changed.emit()
	return {"ok": true, "reason": ""}


## What becomes of a line drawn from corner to corner: [{from, to, ok, reason}] for each straight piece.
func check_line(faction: String, coord: Vector2i, def_id: String, line: PackedVector2Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(line.size() - 1):
		var a := Vector3(line[i].x, 0.0, line[i].y)
		var b := Vector3(line[i + 1].x, 0.0, line[i + 1].y)
		var check: Dictionary = can_place(faction, coord, def_id, a, 0.0, b)
		out.append({"from": a, "to": b, "ok": check["ok"], "reason": check["reason"]})
	return out


## Marks out a line, leaving out the pieces that have no room. `yaw` is the way it faces, 0 for every side.
## Returns {ok, reason, ids}.
func place_line(faction: String, coord: Vector2i, def_id: String, line: PackedVector2Array, yaw: float = 0.0) -> Dictionary:
	var ids: Array[String] = []
	var why: String = "There is nothing to dig."
	builder.placing_many = true
	for i in range(line.size() - 1):
		var a := Vector3(line[i].x, 0.0, line[i].y)
		var b := Vector3(line[i + 1].x, 0.0, line[i + 1].y)
		var check: Dictionary = can_place(faction, coord, def_id, a, yaw, b)
		if check["ok"]:
			ids.append(_place(def_id, faction, coord, a, yaw, b))
		else:
			why = check["reason"]
	builder.placing_many = false
	builder.recompute_networks()
	if not ids.is_empty():
		country_changed.emit()
	return {"ok": not ids.is_empty(), "reason": "" if not ids.is_empty() else why, "ids": ids}


## Whether something can be taken away again: a plan nobody has finished, or anything that is only earth.
func can_take_back(faction: String, coord: Vector2i, id: String) -> bool:
	var s: Dictionary = builder.structures.get(id, {})
	if s.is_empty() or s["faction"] != faction or Vector2i(s["hex_coord"]) != coord or towns.get(coord, {}).get("faction", "") != faction:
		return false
	if s["def_id"] in ["town_hall", "fob"]:
		return false
	return s["state"] == "blueprint" or (s["state"] == "built" and int(s["tier"]) == 1 and CountryTrenches.DUG.has(s["def_id"]))


## Takes plans and earthworks away and puts what went into them back in store. Returns how many.
func take_back(faction: String, coord: Vector2i, ids: Array) -> int:
	var n: int = 0
	for id in ids:
		if not can_take_back(faction, coord, id):
			continue
		var spent: Dictionary = builder.take_down(id)
		for mat in spent:
			if mat != "shovel_work":
				stock(coord).add_material(mat, int(spent[mat]))
		n += 1
	_indexed = -1
	if n > 0:
		country_changed.emit()
	return n


## Adds `count` crates (or vehicles) of one thing to a base's order list. Repeating orders start again.
func order(faction: String, coord: Vector2i, item: String, count: int, repeat: bool = false) -> Dictionary:
	var t: Dictionary = towns.get(coord, {})
	if t.is_empty() or t["faction"] != faction or t["site"]:
		return _no("You need a finished base here first.")
	if count <= 0 or not (FACTORY_ITEMS.has(item) or GARAGE_ITEMS.has(item)):
		return _no("That cannot be made here.")
	var learned: Dictionary = _needs_step(faction, item)
	if not learned["ok"]:
		return learned
	var needs: String = "vehicle_garage" if GARAGE_ITEMS.has(item) else "factory"
	if buildings(coord, needs).is_empty():
		return _no("Build a garage here first." if needs == "vehicle_garage" else "Build a factory here first.")
	for o in t["orders"]:
		if o["item"] == item:
			o["count"] = int(o["count"]) + count
			o["repeat"] = repeat or o["repeat"]
			return {"ok": true, "reason": ""}
	t["orders"].append({"id": _next_order, "item": item, "count": count, "done": 0, "repeat": repeat})
	_next_order += 1
	return {"ok": true, "reason": ""}


## Takes `count` off an order. Work that has started is finished.
func reduce_order(faction: String, coord: Vector2i, item: String, count: int = 1) -> bool:
	var t: Dictionary = towns.get(coord, {})
	if t.is_empty() or t["faction"] != faction:
		return false
	for o in t["orders"]:
		if o["item"] == item:
			o["count"] = int(o["count"]) - count
			if int(o["count"]) <= int(o["done"]):
				t["orders"].erase(o)
			return true
	return false


## How much of one thing a base should have in store: crates, or units of a material. Less than nothing
## leaves it to the staff again. The rations it keeps decide how many soldiers can live there.
func set_keep(faction: String, coord: Vector2i, good: String, amount: int) -> Dictionary:
	var t: Dictionary = towns.get(coord, {})
	if t.is_empty() or t["faction"] != faction or t["site"]:
		return _no("You need a finished base here first.")
	if not FACTORY_ITEMS.has(good) and not KEEP_MATERIALS.has(good):
		return _no("That cannot be kept in store.")
	if amount < 0:
		t["keep"].erase(good)
	else:
		t["keep"][good] = mini(amount, KEEP_MOST * 10 if KEEP_MATERIALS.has(good) else keep_most(coord))
	return {"ok": true, "reason": ""}


func keep_most(coord: Vector2i) -> int:
	return KEEP_NO_DEPOT if buildings(coord, "storage_depot").is_empty() else KEEP_MOST


## What a base should have in store: what the player set, and the staff's own idea of the rest.
func keep_of(coord: Vector2i) -> Dictionary:
	var t: Dictionary = towns[coord]
	var faction: String = t["faction"]
	var wanted: int = int(t["men_wanted"])
	var men: int = men_in(coord, faction)
	var out: Dictionary = {}
	if wanted > 0 or men > 0:
		out["rations"] = ceili(float(maxi(men, wanted)) * meals_a_day(faction) * 1.25 / _crate("rations")) # a day, and what is eaten meanwhile
	if wanted > 0:
		var short: int = maxi(0, wanted - men - men_coming(coord, faction))
		out["soldier_supplies"] = ceili(float(short) / _crate("soldier_supplies"))
		out["bolt_rifle"] = ceili(float(short) / _crate("bolt_rifle"))
		var fights: bool = _touches_enemy(coord, faction)
		out["ammo_rifle"] = ceili(float(wanted) * (AMMO_A_MAN * 2.0 if fights else 1.0) / _crate("ammo_rifle"))
		if fights:
			for item in ["lmg", "rpg_launcher"]:
				if short > 0 and tech[faction].can_make(item):
					out[item] = 1
			if knows(faction, "lmg"):
				out["ammo_mg"] = ceili(float(wanted) / 60.0)
			if knows(faction, "rockets"):
				out["rocket_at"] = 1
		if not buildings(coord, "field_hospital").is_empty():
			out["bandage"] = ceili(float(wanted) / 50.0)
	for v in vehicles_in(coord, faction):
		if v["blueprint_id"] == "towed_howitzer":
			out["shell_arty_105"] = int(out.get("shell_arty_105", 0)) + 4
		elif TANK_POWER.has(v["blueprint_id"]):
			out["shell_tank_75"] = int(out.get("shell_tank_75", 0)) + 2
	var kept_up: int = upkept_in(coord).size()
	if kept_up > 0:
		out["garrison_supplies"] = ceili(float(kept_up) * UPKEEP_AN_HOUR * UPKEEP_STORE_H / _crate("garrison_supplies"))
	out.merge(t["keep"], true)
	return out


static func _crate(item: String) -> float:
	return float(ItemCatalog.crate_size(item))


func meals_a_day(faction: String) -> float:
	return MEALS_A_DAY * (CANS_LAST if knows(faction, "cans") else 1.0)


## Soldiers the rations a base is meant to keep would feed for a day.
func room_for(coord: Vector2i, crates: int) -> int:
	return int(float(crates) * _crate("rations") / meals_a_day(towns[coord]["faction"]))


## Crates of one thing that bases still ask for, beyond what they hold and what is on the road.
func asked_for(faction: String, item: String) -> int:
	return int(all_asked_for(faction).get(item, 0))


## The same for everything at once: item -> crates.
func all_asked_for(faction: String) -> Dictionary:
	var coming: Dictionary = _on_the_road(faction)
	var out: Dictionary = {}
	for coord in towns_of(faction):
		var keep: Dictionary = keep_of(coord)
		var due: Dictionary = coming.get(town_id(coord), {})
		var sp: Stockpile = stock(coord)
		for item in keep:
			var short: int = int(keep[item]) - sp.get_crates(item) - int(due.get(item, 0))
			if short > 0:
				out[item] = int(out.get(item, 0)) + short
	return out


## Marks a base to take, or one of your own to hold. Men, ammunition and trucks go by these marks.
func set_objective(faction: String, coord: Vector2i, on: bool = true) -> Dictionary:
	var marks: Dictionary = objectives.get_or_add(faction, {})
	if not on:
		marks.erase(coord)
		for key in battles.keys():
			if battles[key]["to"] == coord and battles[key]["faction"] == faction:
				battles.erase(key)
		country_changed.emit()
		return {"ok": true, "reason": ""}
	var mine: bool = towns.get(coord, {}).get("faction", "") == faction
	if not mine:
		var known: Dictionary = world.get_intel_for(faction, coord)
		if not known["spotted"] or known["owner"] != enemy_of(faction):
			return _no("Nobody has seen an enemy base there.")
	marks[coord] = "hold" if mine else "take"
	country_changed.emit()
	return {"ok": true, "reason": ""}


func objective_at(faction: String, coord: Vector2i) -> String:
	return objectives.get(faction, {}).get(coord, "")


## Men needed next to an enemy base before the staff goes in, going by the last report.
func men_needed(faction: String, coord: Vector2i) -> int:
	var known: Dictionary = world.get_intel_for(faction, coord)
	var ground: float = DEFENDER_COVER * float(TERRAIN_COVER.get(world.get_region(coord)["terrain"], 1.0))
	return ceili((maxf(0.0, float(known["force_estimate"])) + GUARD_MAX) * ATTACK_ODDS * sqrt(ground)) + 4


## Sends the men at `from` against a neighbouring enemy base.
func attack(faction: String, from: Vector2i, to: Vector2i) -> Dictionary:
	var a: Dictionary = towns.get(from, {})
	var d: Dictionary = towns.get(to, {})
	if a.is_empty() or a["faction"] != faction or a["site"]:
		return _no("You need a finished base to attack from.")
	if HexMath.distance(from, to) != 1:
		return _no("They are too far away.")
	if d.is_empty() or d["faction"] == faction:
		return _no("There is no enemy base there.")
	var men: int = men_in(from, faction)
	if men <= 0:
		return _no("There are no soldiers here.")
	stop_attack(faction, from)
	battles[_battle_key(from, to)] = {"from": from, "to": to, "faction": faction, "start_men": men, "elapsed": 0.0}
	report.emit(faction, "%d men are attacking %s from %s." % [men, _name(to), _name(from)], "high", to)
	report.emit(d["faction"], "%s is under attack." % _name(to), "critical", to)
	country_changed.emit()
	return {"ok": true, "reason": ""}


func stop_attack(faction: String, from: Vector2i) -> bool:
	for key in battles.keys():
		if battles[key]["from"] == from and battles[key]["faction"] == faction:
			battles.erase(key)
			country_changed.emit()
			return true
	return false


func attack_from(from: Vector2i) -> Dictionary:
	for b in battles.values():
		if b["from"] == from:
			return b
	return {}


# ------------------------------------------------------------------ time

func step(dt: float) -> void:
	if dt <= 0.0 or world == null:
		return
	# Long steps are cut up, so fast-forward gives the same war as normal speed.
	var left: float = dt
	while left > 0.0001:
		var part: float = minf(left, BATTLE_STEP_SEC)
		_step_part(part)
		left -= part


func _step_part(dt: float) -> void:
	clock_sec += dt
	_indexed = -1
	_men_dirty = true
	_set_weariness()
	_tick_gathering(dt)
	_tick_building(dt)
	_tick_marches(dt)
	for r in truck_returns:
		r["left"] = float(r["left"]) - dt
	truck_returns = truck_returns.filter(func(r: Dictionary) -> bool: return r["left"] > 0.0)
	for t in towns.values():
		if not t["site"]:
			t["guard"] = minf(guard_most(t["coord"]), float(t["guard"]) + GUARD_REGEN_PER_SEC * dt)
			t["held_sec"] = float(t.get("held_sec", 0.0)) + dt * (1.0 + float(men_in(t["coord"], t["faction"])) / GARRISON_MEN)
	for f in [world.west_faction, world.east_faction]:
		var hourly: float = VOLUNTEERS_PER_HOUR + VOLUNTEERS_PER_TOWN * float(towns_of(f).size())
		world.manpower[f] = float(world.manpower[f]) + hourly * dt / SEC_PER_HOUR
	for f in world.morale:
		world.morale[f] = minf(1.0, float(world.morale[f]) + MORALE_REGEN_PER_SEC * dt)
	_battle_accum += dt
	if _battle_accum >= BATTLE_STEP_SEC - 0.0001:
		_tick_battles(_battle_accum)
		_battle_accum = 0.0
	_sweep_accum += dt
	if _sweep_accum >= SWEEP_SEC - 0.0001:
		_sweep_accum = 0.0
		var sides: Array[String] = [world.west_faction, world.east_faction]
		if _rng.randf() < 0.5:
			sides.reverse() # always going first would be an advantage
		for faction in sides:
			_tick_refineries(faction)
			_tick_tech(faction)
			_tick_orders(faction)
			_tick_rations(faction)
			_tick_upkeep(faction)
			_tick_staff(faction)
			_tick_people(faction)
			_tick_armour(faction)
			_tick_trucks(faction)
	_publish_strengths()
	_intel_accum += dt
	if _intel_accum >= INTEL_SEC - 0.0001:
		_intel_accum = 0.0
		_refresh_intel(false)


## The truck that brought a delivery has to drive back before it can go out again.
func on_convoy_delivered(convoy: Dictionary) -> void:
	truck_returns.append({"faction": convoy["faction"], "left": float(convoy["distance_m"]) / TRUCK_SPEED_MPS})


func _tick_gathering(dt: float) -> void:
	for coord in towns:
		var t: Dictionary = towns[coord]
		if t["site"]:
			continue
		var sp: Stockpile = stock(coord)
		var mines: int = buildings(coord, "resource_mine").size()
		for f in world.get_region(coord)["resource_fields"]:
			var res: String = f["type"]
			if res == "crude_oil":
				continue # nothing burns fuel at this level yet
			if sp.get_raw(res) >= RAW_CAP:
				continue
			var rate: float = HAND_RATE_PER_SEC
			if mines > 0:
				rate += MINE_RATE_PER_SEC
				if knows(t["faction"], "diggers"):
					rate *= 1.5
				mines -= 1
			var due: float = float(t["carry"].get(f["id"], 0.0)) + rate * dt
			var whole: int = int(due)
			t["carry"][f["id"]] = due - float(whole)
			if whole > 0:
				sp.add_raw(res, economy.harvest(f["id"], whole))
		if buildings(coord, "refinery").is_empty() and sp.get_raw("salvage") >= 2:
			var sorted_due: float = float(t["carry"].get("sorting", 0.0)) + HAND_SORT_PER_SEC * dt
			var made: int = mini(int(sorted_due), sp.get_raw("salvage") / 2)
			t["carry"]["sorting"] = sorted_due - float(made)
			if made > 0:
				sp.take_raw("salvage", made * 2)
				sp.add_material("bmats", made)


## What the crew of a base is at work on: the oldest thing not finished, or else something shot up that it mends.
## Nothing when there is neither.
func worksite(coord: Vector2i) -> Dictionary:
	var t: Dictionary = towns.get(coord, {})
	if t.is_empty():
		return {}
	var hurt: Dictionary = {}
	for s in _structures(coord, t["faction"]):
		if s["state"] == "blueprint" or s["state"] == "upgrading":
			return s
		if s["state"] == "built" and float(s["hp"]) < float(s["max_hp"]) - 0.5:
			hurt = s
	return {} if t.get("decaying", false) else hurt


## Whether the work on something has stopped because a material it needs has run out.
func lacks_materials(coord: Vector2i, s: Dictionary) -> bool:
	if s["state"] == "built":
		return false
	var cost: Dictionary = BaseCatalog.upgrade_cost(s["def_id"], int(s["target_tier"]))
	for mat in cost:
		if mat == "shovel_work" or int(cost[mat]) <= 0 or stock(coord).get_material(mat) > 0:
			continue
		if float(s["materials_spent"].get(mat, 0)) / float(cost[mat]) <= float(s["build_progress"]) + 0.001 and int(s["materials_spent"].get(mat, 0)) < int(cost[mat]):
			return true
	return false


func _tick_building(dt: float) -> void:
	for coord in towns.keys():
		var t: Dictionary = towns[coord]
		var sp: Stockpile = stock(coord)
		var work: float = (CREW_WORK_PER_SEC + SOLDIER_WORK_PER_SEC * float(men_in(coord, t["faction"]))) * dt * (1.5 if knows(t["faction"], "engineers") else 1.0)
		var site: Dictionary = worksite(coord) # one crew, one building at a time
		if not site.is_empty() and site["state"] != "built":
			var s: Dictionary = site
			var have: Dictionary = sp.materials.duplicate()
			var res: Dictionary = builder.work_structure(s["id"], work / _digging(s), have)
			for mat in res["consumed"]:
				sp.take_material(mat, res["consumed"][mat])
			if res["completed"]:
				_on_built(coord, s)
			site = {}
		t["mending"] = float(t.get("mending", 0.0)) + dt
		if not site.is_empty() and float(t["mending"]) >= SWEEP_SEC:
			var have: Dictionary = sp.materials.duplicate()
			var res: Dictionary = builder.repair_structure(site["id"], work / dt * float(t["mending"]) / _digging(site), have)
			for mat in res["consumed"]:
				sp.take_material(mat, res["consumed"][mat])
		if float(t["mending"]) >= SWEEP_SEC:
			t["mending"] = 0.0


## Work soldiers put in at a base outside the country's own clock: `man_seconds` of it, while a battle was
## played on the ground.
func lend_hands(coord: Vector2i, man_seconds: float) -> void:
	var s: Dictionary = worksite(coord)
	if man_seconds <= 0.0 or s.is_empty() or s["state"] == "built":
		return
	var res: Dictionary = builder.work_structure(s["id"], man_seconds * SOLDIER_WORK_PER_SEC / _digging(s), stock(coord).materials.duplicate())
	for mat in res["consumed"]:
		stock(coord).take_material(mat, res["consumed"][mat])
	if res["completed"]:
		_on_built(coord, s)


## A trench takes as long as it is: the catalogue's work digs 8 m.
func _digging(s: Dictionary) -> float:
	if not CountryTrenches.is_trench(s):
		return 1.0
	return maxf(PIECE_LEAST, CountryTrenches.length(s) / 8.0) * float(CountryTrenches.QUICK.get(s["def_id"], 1.0))


func _on_built(coord: Vector2i, s: Dictionary) -> void:
	var t: Dictionary = towns[coord]
	var sp: Stockpile = stock(coord)
	match String(s["def_id"]):
		"refinery":
			economy.register_refinery(s["id"], coord, sp)
		"factory":
			economy.register_factory(s["id"], coord, false, sp)
		"vehicle_garage":
			economy.register_garage(s["id"], coord, sp)
		"watchtower":
			world.get_region(coord)["watchtower_coverage"] = 1.0
	if t["site"]:
		t["site"] = false
		t["ruin"] = false
		t["guard"] = guard_most(coord)
		world.set_hex_owner(coord, t["faction"])
		report.emit(t["faction"], "The base at %s stands." % _name(coord), "high", coord)
	else:
		var grade: String = "" if int(s["tier"]) == 1 else ", tier %d," % int(s["tier"])
		report.emit(t["faction"], "%s%s finished at %s." % [BaseCatalog.get_def(s["def_id"])["name"], grade, _name(coord)], "normal", coord)
	country_changed.emit()


func _tick_refineries(faction: String) -> void:
	var concrete: int = int(_waiting(faction).get("concrete", 0)) if knows(faction, "concrete") else 0
	for coord in towns_of(faction) if concrete > 0 else []:
		concrete -= stock(coord).get_material("concrete")
	for coord in towns_of(faction):
		var sp: Stockpile = stock(coord)
		for s in buildings(coord, "refinery"):
			var busy: Dictionary = {}
			for o in economy.refineries[s["id"]]["queues"]:
				busy[o["input_id"]] = true
			for res in ItemCatalog.RAW_RESOURCE_IDS:
				if busy.has(res) or sp.get_raw(res) <= 0:
					continue
				var recipe: String = {"salvage": "salvage_to_bmats", "coal": "coal_to_bmats", "components": "components_to_rmats", "sulfur": "sulfur_to_hemats", "crude_oil": "crude_oil_to_petrol"}[res]
				if res == "salvage" and sp.get_material("bmats") > 200 and sp.get_material("emats") < 200:
					recipe = "salvage_to_emats"
				if res == "components" and concrete > 0:
					recipe = "components_to_concrete"
				if economy.queue_refine(s["id"], recipe, REFINE_BATCH, faction)["ok"] and knows(faction, "furnaces"):
					economy.refineries[s["id"]]["queues"].back()["sec_per_unit"] *= 0.75


## Building materials that sites still lack and that nobody is bringing yet.
func _waiting(faction: String) -> Dictionary:
	var coming: Dictionary = _on_the_road(faction)
	var waiting: Dictionary = {}
	for coord in towns_of(faction, true):
		var build: Dictionary = _build_needs(coord)
		for mat in build:
			waiting[mat] = int(waiting.get(mat, 0)) + maxi(0, int(build[mat]) - int(coming.get(town_id(coord), {}).get(mat, 0)))
	return waiting


## The home town pays for technology out of what building work leaves over.
func _tick_tech(faction: String) -> void:
	var home: Vector2i = home_of(faction)
	if towns.get(home, {}).get("faction", "") != faction:
		return
	var tree: TechTree = tech[faction]
	var step: String = tree.pay(stock(home), _waiting(faction))
	if step.is_empty():
		return
	report.emit(faction, "We have learned %s. %s" % [String(TechTree.STEPS[step]["name"]).to_lower(), TechTree.STEPS[step]["does"]], "high", home)
	if tree.queue.is_empty():
		report.emit(faction, "Nothing is being developed. Choose the next technology.", "high", home)
	country_changed.emit()


## Building comes before making: a factory leaves alone what its own base and the bases it feeds still need.
func _tick_orders(faction: String) -> void:
	var waiting: Dictionary = _waiting(faction)
	for coord in towns_of(faction):
		var t: Dictionary = towns[coord]
		var sp: Stockpile = stock(coord)
		for o in t["orders"].duplicate():
			var item: String = o["item"]
			var started: bool = false
			var batch: int = 1
			var cost: Dictionary = _craft_cost(item)
			if cost.keys().any(func(mat: String) -> bool: return sp.get_material(mat) - int(cost[mat]) < mini(BUILD_RESERVE_MAX, int(waiting.get(mat, 0)))):
				continue
			if GARAGE_ITEMS.has(item):
				for s in buildings(coord, "vehicle_garage"):
					if (economy.garages[s["id"]]["vehicle_queue"] as Array).is_empty():
						started = economy.queue_vehicle(s["id"], item, faction)["ok"]
						if started and knows(faction, "assembly"):
							economy.garages[s["id"]]["vehicle_queue"].back()["total_sec"] *= 0.75
						break
			else:
				var line: String = ItemCatalog.get_item(item)["factory_line"]
				for s in buildings(coord, "factory"):
					if (economy.factories[s["id"]]["queues_by_line"].get(line, []) as Array).is_empty():
						batch = _batch(faction, sp, o, waiting)
						economy.factories[s["id"]]["is_mpf"] = batch >= BATCH_MIN
						started = economy.queue_production(s["id"], item, batch, faction)["ok"]
						if started and batch > 1:
							economy.factories[s["id"]]["queues_by_line"][line].back()["total_sec"] *= BATCH_SLOWER
						if started and knows(faction, "assembly"):
							economy.factories[s["id"]]["queues_by_line"][line].back()["total_sec"] *= 0.75
						break
			if not started:
				continue
			o["done"] = int(o["done"]) + batch
			if int(o["done"]) >= int(o["count"]):
				t["orders"].erase(o)
				if o["repeat"]:
					o["done"] = 0
					t["orders"].append(o)


## How many crates of an order to make in one go: 3 to 9 at a lower price with mass production, or else one.
func _batch(faction: String, sp: Stockpile, o: Dictionary, waiting: Dictionary) -> int:
	var n: int = mini(int(o["count"]) - int(o["done"]), LogisticsEconomy.MPF_MAX_CRATES) if knows(faction, "mass") else 1
	while n >= BATCH_MIN:
		var cost: Dictionary = LogisticsEconomy.compute_production_cost(o["item"], n, true)
		if cost.keys().all(func(mat: String) -> bool: return sp.get_material(mat) - int(cost[mat]) >= mini(BUILD_RESERVE_MAX, int(waiting.get(mat, 0)))):
			return n
		n -= 1
	return 1


## What the army built uses maintenance supplies, which also mend it slowly. Without them it falls apart in the end.
func _tick_upkeep(faction: String) -> void:
	var hours: float = SWEEP_SEC / SEC_PER_HOUR
	for coord in towns_of(faction):
		var t: Dictionary = towns[coord]
		var here: Array[Dictionary] = upkept_in(coord)
		t["posts"] = CountryTrenches.posts_joined(_structures(coord))
		if here.is_empty():
			t["bare_sec"] = 0.0
			continue
		var due: float = float(t["carry"].get("garrison_supplies", 0.0)) + float(here.size()) * UPKEEP_AN_HOUR * hours
		var whole: int = int(due)
		var got: int = _take_items(coord, "garrison_supplies", whole)
		t["carry"]["garrison_supplies"] = due - float(whole)
		if got < whole:
			t["bare_sec"] = float(t.get("bare_sec", 0.0)) + SWEEP_SEC * float(whole) / (float(here.size()) * UPKEEP_AN_HOUR * hours)
		elif whole > 0 or items_in(coord, "garrison_supplies") > 0:
			t["bare_sec"] = 0.0
		var bare: float = float(t.get("bare_sec", 0.0)) / SEC_PER_HOUR
		if bare > DECAY_AFTER_H[0] and not t.get("decaying", false):
			report.emit(faction, "The defences at %s are falling apart. They need maintenance supplies." % _name(coord), "critical", coord)
		t["decaying"] = bare > DECAY_AFTER_H[0]
		for s in here:
			var tier: int = clampi(int(s["tier"]), 1, 3) - 1
			if bare <= 0.0:
				s["hp"] = minf(float(s["max_hp"]), float(s["hp"]) + float(s["max_hp"]) * UPKEEP_MENDS_AN_HOUR * hours)
			elif bare > DECAY_AFTER_H[tier]:
				if s["def_id"] == "fob": # assumption: the base itself is never lost to neglect, only worn down
					s["hp"] = maxf(float(s["max_hp"]) * 0.25, float(s["hp"]) - float(s["max_hp"]) * hours / DECAY_TAKES_H[tier])
				elif builder.damage_structure(s["id"], float(s["max_hp"]) * hours / DECAY_TAKES_H[tier], 1.0)["destroyed"]:
					builder.remove_ruined(s["id"])
					_indexed = -1


## Soldiers live on what is brought to them.
func _tick_rations(faction: String) -> void:
	for coord in towns_of(faction):
		var t: Dictionary = towns[coord]
		var men: int = men_in(coord, faction)
		var due: float = float(t["carry"].get("rations", 0.0)) + float(men) * meals_a_day(faction) * SWEEP_SEC / DAY_SEC
		var whole: int = int(due)
		var got: int = _take_items(coord, "rations", whole)
		t["carry"]["rations"] = due - float(whole)
		var hungry: bool = got < whole
		if hungry and not t.get("hungry", false):
			report.emit(faction, "The men at %s have nothing left to eat." % _name(coord), "critical", coord)
		if whole > 0 or men == 0:
			t["hungry"] = hungry
		if t.get("hungry", false):
			_lose(coord, faction, float(men) * HUNGRY_LEAVE, true)


## The staff turns marks and reports into where men should be, and goes in when a marked base can be taken.
func _tick_staff(faction: String) -> void:
	var marks: Dictionary = objectives.get_or_add(faction, {})
	for coord in marks.keys():
		var mine: bool = towns.get(coord, {}).get("faction", "") == faction
		if (marks[coord] == "take") == mine: # it was taken, or lost
			marks.erase(coord)
	var ready: Dictionary = {}
	for coord in towns_of(faction):
		var t: Dictionary = towns[coord]
		var wanted: int = HOME_WATCH if coord == home_of(faction) or world.get_region(coord)["is_victory_town"] else 0
		for n in HexMath.neighbors(coord):
			var known: Dictionary = world.get_intel_for(faction, n)
			if not known["spotted"] or known["owner"] != enemy_of(faction):
				continue
			wanted = maxi(wanted, LINE_WATCH + int(float(known["force_estimate"]) * 0.5))
			if marks.get(n, "") == "take":
				wanted = maxi(wanted, ceili(men_needed(faction, n) * 1.25))
				if items_in(coord, "ammo_rifle") >= men_in(coord, faction) * AMMO_A_MAN:
					(ready.get_or_add(n, []) as Array).append(coord)
		t["men_wanted"] = wanted * 2 + 20 if marks.get(coord, "") == "hold" else wanted
		if t["keep"].has("rations"):
			t["men_wanted"] = room_for(coord, t["keep"]["rations"]) # whoever sets the rations sets the men
	for target in ready:
		var men: int = 0
		for from in ready[target]:
			men += men_in(from, faction)
		if men < men_needed(faction, target):
			continue
		for from in ready[target]:
			if attack_from(from).is_empty() and men_in(from, faction) >= 8:
				attack(faction, from, target)


## Which bases come first: next to a mark, then facing the enemy.
func _weight(coord: Vector2i, faction: String) -> int:
	var marks: Dictionary = objectives.get(faction, {})
	var w: int = 100 if marks.has(coord) else 0
	for n in HexMath.neighbors(coord):
		if marks.get(n, "") == "take":
			w = 100
	return w + (30 if _touches_enemy(coord, faction) else 0)


## Fills bases up to the number of men wanted: first with men to spare elsewhere, then with recruits.
func _tick_people(faction: String) -> void:
	var own: Array[Vector2i] = towns_of(faction)
	own.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _weight(a, faction) > _weight(b, faction))
	for coord in own:
		var t: Dictionary = towns[coord]
		var short: int = int(t["men_wanted"]) - men_in(coord, faction) - men_coming(coord, faction)
		if short <= 0:
			continue
		var hops: Dictionary = _hops_from(coord, faction)
		for other in own:
			if short <= 0:
				break
			if other == coord or not hops.has(other) or not attack_from(other).is_empty():
				continue
			var spare: int = men_in(other, faction) - int(towns[other]["men_wanted"])
			for sq in squads_in(other, faction):
				var n: int = _living(sq).size()
				if n > 0 and n <= spare and short > 0:
					_march("squad", sq["id"], faction, other, coord, hops[other])
					spare -= n
					short -= n
		if short > 0:
			_recruit(coord, faction, short)


func _recruit(coord: Vector2i, faction: String, short: int) -> void:
	var sp: Stockpile = stock(coord)
	var batch: int = RECRUIT_BATCH if buildings(coord, "barracks").is_empty() else BARRACKS_BATCH
	var n: int = mini(short, batch)
	n = mini(n, mini(items_in(coord, "soldier_supplies"), items_in(coord, "bolt_rifle")))
	n = mini(n, int(float(items_in(coord, "rations")) / meals_a_day(faction)) - men_in(coord, faction)) # a day's food for everyone
	n = mini(n, int(world.manpower[faction]) - deployment.living_count(faction))
	if n <= 0:
		return
	var kits: Array[String] = []
	var guns: int = mini(items_in(coord, "lmg"), n / 6)
	var tubes: int = mini(items_in(coord, "rpg_launcher"), n / 8)
	for i in range(n):
		kits.append("auto_rifleman" if i < guns else ("at_specialist" if i < guns + tubes else "rifleman"))
	_men_dirty = true
	deployment.deploy_squad(faction, coord, Vector3(0.0, 0.0, 30.0), sp, "%s, %d" % [_name(coord), deployment.squads.size() + 1], "infantry", kits)


## Tanks and guns go where the fighting is, or failing that to the bases that touch the enemy.
func _tick_armour(faction: String) -> void:
	var wanted: Array[Vector2i] = []
	for coord in towns_of(faction):
		if not attack_from(coord).is_empty() or _touches_enemy(coord, faction):
			wanted.append(coord)
	if wanted.is_empty():
		return
	for v in vehicles.vehicles_for_faction(faction):
		var at: Vector2i = v["hex_coord"]
		if v["blueprint_id"] == "logi_truck" or wanted.has(at) or _is_marching(v["id"]):
			continue
		var hops: Dictionary = _hops_from(at, faction)
		var best: Vector2i = at
		var fewest: int = 1 << 30
		for w in wanted:
			if hops.has(w):
				var there: int = vehicles_in(w, faction).size() * 4 + int(hops[w]) - _weight(w, faction) / 20
				if there < fewest:
					fewest = there
					best = w
		if best != at:
			_march("vehicle", v["id"], faction, at, best, hops[best])


## What a base still has to be sent, after what it holds and what is already on the road.
func needs_of(coord: Vector2i) -> Dictionary:
	var t: Dictionary = towns[coord]
	var build: Dictionary = _build_needs(coord)
	var mats: Dictionary = build.duplicate()
	for o in t["orders"]:
		var craft: Dictionary = _craft_cost(o["item"])
		for mat in craft:
			mats[mat] = int(mats.get(mat, 0)) + int(craft[mat])
	if not t["orders"].is_empty():
		for mat in FACTORY_KEEP:
			mats[mat] = maxi(int(mats.get(mat, 0)), int(FACTORY_KEEP[mat]))
	if coord == home_of(t["faction"]) and not tech[t["faction"]].queue.is_empty():
		var step: Dictionary = tech[t["faction"]].left_to_pay(tech[t["faction"]].queue[0])
		for mat in step:
			mats[mat] = int(mats.get(mat, 0)) + int(step[mat])
	var crates: Dictionary = keep_of(coord) if not t["site"] else {}
	for mat in KEEP_MATERIALS:
		if crates.has(mat):
			mats[mat] = maxi(int(mats.get(mat, 0)), int(crates[mat]))
			crates.erase(mat)
	return {"materials": mats, "build": build, "crates": crates}


func _build_needs(coord: Vector2i) -> Dictionary:
	var mats: Dictionary = {}
	for s in _structures(coord, towns[coord]["faction"]):
		if s["state"] == "blueprint" or s["state"] == "upgrading":
			var cost: Dictionary = BaseCatalog.upgrade_cost(s["def_id"], int(s["target_tier"]))
			for mat in cost:
				if mat != "shovel_work":
					mats[mat] = int(mats.get(mat, 0)) + int(cost[mat]) - int(s["materials_spent"].get(mat, 0))
	return mats


static func _craft_cost(item: String) -> Dictionary:
	return ItemCatalog.get_vehicle(item)["craft_cost"] if GARAGE_ITEMS.has(item) else ItemCatalog.get_item(item)["craft_cost"]


## What is already being driven to each base: depot id -> {goods: amount}.
func _on_the_road(faction: String) -> Dictionary:
	var out: Dictionary = {}
	for c in economy.convoys.values():
		if c["faction"] != faction:
			continue
		var sums: Dictionary = out.get_or_add(c["to_id"], {})
		for kind in ["materials", "crates"]:
			for k in c[kind]:
				sums[k] = int(sums.get(k, 0)) + int(c[kind][k])
	return out


func _tick_trucks(faction: String) -> void:
	var free: int = trucks_free(faction)
	if free <= 0:
		return
	var coming: Dictionary = _on_the_road(faction)
	var own: Array[Vector2i] = towns_of(faction, true)
	var needs: Dictionary = {}
	for coord in own:
		needs[coord] = needs_of(coord)
		towns[coord]["late"] = float(towns[coord]["late"]) + SWEEP_SEC
	var sorted: Array[Vector2i] = own.duplicate()
	sorted.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _urgency(a) > _urgency(b))
	for coord in sorted:
		if free <= 0:
			return
		var hops: Dictionary = _hops_from(coord, faction)
		var on_road: Dictionary = coming.get(town_id(coord), {})
		var best: Vector2i = coord
		var best_load: Dictionary = {}
		var best_score: float = 0.0
		for src in own:
			if src == coord or towns[src]["site"] or not hops.has(src):
				continue
			var load: Dictionary = _load_from(src, needs[src], coord, needs[coord], on_road)
			var score: float = float(load["worth"]) / float(1 + int(hops[src]))
			if score > best_score:
				best_score = score
				best = src
				best_load = load
		if best_load.is_empty():
			if not lacking(coord, needs[coord], on_road):
				towns[coord]["late"] = 0.0
			continue
		var id: String = economy.dispatch_convoy(town_id(best), town_id(coord), faction, best_load["crates"], best_load["materials"], float(hops[best]) * HexMath.SQRT3 * world.hex_radius_m, TRUCK_SPEED_MPS)
		if not id.is_empty():
			free -= 1
			towns[coord]["late"] = 0.0


## Whether a base is still short of anything that is not already on its way.
func lacking(coord: Vector2i, needs: Dictionary, on_road: Dictionary) -> bool:
	var sp: Stockpile = stock(coord)
	for item in needs["crates"]:
		if int(needs["crates"][item]) > sp.get_crates(item) + int(on_road.get(item, 0)):
			return true
	for mat in needs["materials"]:
		if int(needs["materials"][mat]) > sp.get_material(mat) + int(on_road.get(mat, 0)):
			return true
	return false


func _load_from(src: Vector2i, src_needs: Dictionary, dst: Vector2i, dst_needs: Dictionary, on_road: Dictionary) -> Dictionary:
	var from_sp: Stockpile = stock(src)
	var to_sp: Stockpile = stock(dst)
	var out: Dictionary = {"materials": {}, "crates": {}, "worth": 0.0}
	var bigger: float = 1.4 if knows(towns[src]["faction"], "haul") else 1.0
	if not buildings(src, "storage_depot").is_empty():
		bigger *= DEPOT_HAUL
	var room: int = int(TRUCK_CRATES * bigger)
	for item in dst_needs["crates"]:
		var short: int = int(dst_needs["crates"][item]) - to_sp.get_crates(item) - int(on_road.get(item, 0))
		var n: int = mini(mini(short, from_sp.get_crates(item) - int(src_needs["crates"].get(item, 0))), room)
		if n > 0:
			out["crates"][item] = n
			room -= n
			out["worth"] += float(n) * 40.0
	var weight: int = TRUCK_MATERIALS * room / TRUCK_CRATES # room already counts the bigger trucks
	for mat in dst_needs["materials"]:
		var short: int = int(dst_needs["materials"][mat]) - to_sp.get_material(mat) - int(on_road.get(mat, 0))
		var have: int = from_sp.get_material(mat)
		# For building work a base gives up everything but its own building work. A factory's working stock can wait.
		var to_build: int = mini(int(dst_needs["build"].get(mat, 0)) - to_sp.get_material(mat) - int(on_road.get(mat, 0)), have - int(src_needs["build"].get(mat, 0)))
		var n: int = mini(maxi(to_build, mini(short, have - int(src_needs["materials"].get(mat, 0)))), weight)
		if n < mini(short, 60):
			continue # not worth the drive yet
		if n > 0:
			out["materials"][mat] = n
			weight -= n
			out["worth"] += float(n)
	return out


func _urgency(coord: Vector2i) -> int:
	var t: Dictionary = towns[coord]
	return _weight(coord, t["faction"]) + (20 if t["site"] else 0) + int(float(t["late"]) / LATE_SEC)


# ------------------------------------------------------------------ moving

func _march(kind: String, id: String, faction: String, from: Vector2i, to: Vector2i, hops: int) -> void:
	var speed: float = MARCH_SPEED_MPS * (2.0 if knows(faction, "lifts") else 1.0) if kind == "squad" else float(ItemCatalog.get_vehicle(vehicles.get_vehicle(id)["blueprint_id"])["max_speed_mps"])
	var sec: float = float(hops) * HexMath.SQRT3 * world.hex_radius_m / maxf(1.0, speed)
	_men_dirty = true
	marches.append({"kind": kind, "id": id, "faction": faction, "from": from, "to": to, "left": sec, "total": sec})


func _tick_marches(dt: float) -> void:
	var still: Array[Dictionary] = []
	for m in marches:
		m["left"] = float(m["left"]) - dt
		if m["left"] > 0.0:
			still.append(m)
			continue
		var to: Vector2i = m["to"]
		if towns.get(to, {}).get("faction", "") != m["faction"]:
			to = _nearest_own(to, m["faction"]) # it fell while they were on the road
		if m["kind"] == "squad" and deployment.squads.has(m["id"]):
			deployment.squads[m["id"]]["hex_coord"] = to
		elif m["kind"] == "vehicle" and not vehicles.get_vehicle(m["id"]).is_empty():
			vehicles.get_vehicle(m["id"])["hex_coord"] = to
	marches = still
	_men_dirty = true


func _is_marching(id: String) -> bool:
	for m in marches:
		if m["id"] == id:
			return true
	return false


## Steps over a side's own bases. A base cut off from the rest is simply missing.
func _hops_from(coord: Vector2i, faction: String) -> Dictionary:
	var out: Dictionary = {coord: 0}
	var queue: Array[Vector2i] = [coord]
	while not queue.is_empty():
		var at: Vector2i = queue.pop_front()
		for n in HexMath.neighbors(at):
			var t: Dictionary = towns.get(n, {})
			if out.has(n) or t.is_empty() or t["faction"] != faction:
				continue
			out[n] = int(out[at]) + 1
			if not t["site"]:
				queue.append(n)
	return out


func _nearest_own(coord: Vector2i, faction: String) -> Vector2i:
	var best: Vector2i = home_of(faction)
	var nearest: int = 1 << 30
	for own in towns_of(faction):
		var d: int = HexMath.distance(coord, own)
		if d < nearest:
			nearest = d
			best = own
	return best


func _touches_enemy(coord: Vector2i, faction: String) -> bool:
	for n in HexMath.neighbors(coord):
		if towns.has(n) and towns[n]["faction"] != faction:
			return true
	return false


# ------------------------------------------------------------------ fighting

func _tick_battles(dt: float) -> void:
	var by_target: Dictionary = {}
	for key in battles.keys():
		var b: Dictionary = battles[key]
		if towns.get(b["from"], {}).get("faction", "") != b["faction"] or towns.get(b["to"], {}).get("faction", b["faction"]) == b["faction"]:
			battles.erase(key)
			continue
		b["elapsed"] = float(b["elapsed"]) + dt
		(by_target.get_or_add(b["to"], []) as Array).append(b)
	for to in by_target:
		_fight(to, by_target[to], dt)


func _fight(to: Vector2i, attackers: Array, dt: float) -> void:
	var holder: String = towns[to]["faction"]
	var defence: float = _power(to, holder, dt, true, _rockets(attackers[0]["from"], attackers[0]["faction"], to, holder, dt))
	var forces: Array[float] = []
	var total: float = 0.0
	for b in attackers:
		var p: float = _power(b["from"], b["faction"], dt, false, _rockets(to, holder, b["from"], b["faction"], dt) / (1.0 + _worth(to, STOPS_TANKS, b["from"])))
		forces.append(p)
		total += p
		_lose(to, holder, p * KILL_RATE / cover_of(to, b["from"], knows(b["faction"], "storm")) * dt)
		_shell(b["from"], b["faction"], to, dt)
	_shell_back(to, holder, attackers, dt)
	_hurt_tanks(to, holder, total, dt)
	for i in range(attackers.size()):
		var b: Dictionary = attackers[i]
		var share: float = forces[i] / total if total > 0.0 else 1.0 / float(attackers.size())
		var way: Vector2 = (HexMath.to_world_2d(to, 1.0) - HexMath.to_world_2d(b["from"], 1.0)).normalized()
		_lose(b["from"], b["faction"], defence * KILL_RATE * share * dt * (1.0 - CountryTrenches.sapped(_structures(b["from"]), way)))
		_hurt_tanks(b["from"], b["faction"], defence * share, dt)
	if men_in(to, holder) == 0 and float(towns[to]["guard"]) <= 0.0:
		_capture(to, attackers)
		return
	for b in attackers:
		var men: int = men_in(b["from"], b["faction"])
		if men == 0 or float(men) < float(b["start_men"]) * BREAK_OFF_RATIO:
			battles.erase(_battle_key(b["from"], b["to"]))
			report.emit(b["faction"], "The attack on %s has failed. %d of %d men are left at %s." % [_name(to), men, b["start_men"], _name(b["from"])], "critical", to)
			report.emit(holder, "%s has held." % _name(to), "high", to)
			country_changed.emit()


## What the tanks at `there` count for against the men at `here`, who may have rockets.
func _rockets(here: Vector2i, faction: String, there: Vector2i, foe: String, dt: float) -> float:
	if not knows(faction, "rockets") or items_in(here, "rocket_at") <= 0:
		return 1.0
	if not vehicles_in(there, foe).any(func(v: Dictionary) -> bool: return TANK_POWER.has(v["blueprint_id"])):
		return 1.0
	_ammo_factor(here, "rocket_at", dt / 60.0)
	return ROCKETS_LEAVE


## Fighting strength in supplied men. Uses up ammunition as it goes.
func _power(coord: Vector2i, faction: String, dt: float, holds: bool, tanks_pass: float = 1.0) -> float:
	var t: Dictionary = towns[coord]
	var men: float = float(men_in(coord, faction))
	if t.get("hungry", false):
		men *= HUNGRY_POWER
	var p: float = men * _ammo_factor(coord, "ammo_rifle", men * dt / SEC_PER_ROUND)
	if knows(faction, "lmg") and men >= 1.0 and items_in(coord, "ammo_mg") > 0:
		_ammo_factor(coord, "ammo_mg", men * dt / (SEC_PER_ROUND * 2.0))
		p *= LMG_POWER
	var tanks: float = 0.0
	var count: int = 0
	for v in vehicles_in(coord, faction):
		if TANK_POWER.has(v["blueprint_id"]):
			tanks += float(TANK_POWER[v["blueprint_id"]])
			count += 1
	if count > 0:
		p += tanks_pass * tanks * maxf(0.4, _ammo_factor(coord, "shell_tank_75", float(count) * dt / 15.0)) # machine guns still fire
	if holds:
		p += float(t["guard"]) * 0.6
	return p * (0.6 + 0.4 * float(world.morale.get(faction, 1.0)))


func _ammo_factor(coord: Vector2i, item: String, use: float) -> float:
	if use <= 0.0:
		return 1.0
	var t: Dictionary = towns[coord]
	var due: float = float(t["carry"].get(item, 0.0)) + use
	var whole: int = int(due)
	var got: int = _take_items(coord, item, whole)
	t["carry"][item] = due - float(whole)
	if whole == 0:
		return 1.0 if items_in(coord, item) > 0 else NO_AMMO_FACTOR
	return lerpf(NO_AMMO_FACTOR, 1.0, float(got) / float(whole))


## Takes single items out of the stores, opening crates as needed. Returns how many there were.
func _take_items(coord: Vector2i, item: String, count: int) -> int:
	if count <= 0:
		return 0
	var sp: Stockpile = stock(coord)
	while sp.get_unboxed(item) < count and sp.get_crates(item) > 0:
		sp.unbox_crates(item, 1)
	return sp.take_unboxed(item, count)


func _shell(from: Vector2i, faction: String, to: Vector2i, dt: float) -> void:
	var guns: int = vehicles_in(from, faction, "towed_howitzer").size()
	if guns == 0 or items_in(from, "shell_arty_105") <= 0:
		return
	var shells: float = float(guns) * dt / GUN_SEC_PER_SHELL
	_ammo_factor(from, "shell_arty_105", shells)
	_shells_land(faction, to, shells)


func _shells_land(faction: String, to: Vector2i, shells: float) -> void:
	if knows(faction, "ranging"):
		shells *= 1.33 # more of them land where they should
	var hidden: float = CountryTrenches.shelter(_structures(to), float(men_in(to, towns[to]["faction"])) + float(towns[to]["guard"]))
	_lose(to, towns[to]["faction"], shells * GUN_MEN_PER_SHELL * (1.0 - hidden * CountryTrenches.DUGOUT_SAVES))
	towns[to]["wreck"] = minf(1.0, float(towns[to].get("wreck", 0.0)) + shells * WRECK_PER_SHELL)
	var targets: Array[Dictionary] = buildings(to, "", false).filter(func(s: Dictionary) -> bool: return s["state"] != "blueprint" and DEFENCE_WORTH.has(s["def_id"]))
	if not targets.is_empty():
		var hit: Dictionary = targets[_rng.randi_range(0, targets.size() - 1)]
		var blast: float = 60.0 * shells * (2.0 if knows(faction, "fuzes") else 1.0)
		if not CountryTrenches.is_trench(hit):
			builder.damage_structure(hit["id"], blast, 1.0)
			return
		_cave_in(to, hit, blast)
		for s in CountryTrenches.in_line(_structures(to), hit):
			_cave_in(to, s, blast * CountryTrenches.BLAST_ALONG)


## Shells fill a trench in. Below a point it is cut, until the men there have dug it out again.
func _cave_in(coord: Vector2i, s: Dictionary, blast: float) -> void:
	var was_open: bool = CountryTrenches.is_open(s)
	var left: float = float(s["hp"]) - float(s["max_hp"]) * CountryTrenches.CAVED_IN
	if left > 0.0:
		builder.damage_structure(s["id"], minf(blast, left / BaseBuilder.WET_CONCRETE_DAMAGE_MULT), 1.0)
	if was_open and not CountryTrenches.is_open(s):
		report.emit(towns[coord]["faction"], "Shells have cut a trench at %s." % _name(coord), "normal", coord)


## The defenders' artillery answers whoever attacks: garrisons by themselves, field howitzers while shells last.
func _shell_back(to: Vector2i, holder: String, attackers: Array, dt: float) -> void:
	for b in attackers:
		var toward: Vector2 = (HexMath.to_world_2d(b["from"], 1.0) - HexMath.to_world_2d(to, 1.0)).normalized()
		var shells: float = 0.0
		for s in buildings(to, "howitzer_garrison", false):
			if s["state"] != "blueprint" and _faces(s, toward):
				shells += dt / GARRISON_GUN_SEC[clampi(int(s["tier"]), 1, 3) - 1]
		if shells > 0.0:
			_shells_land(holder, b["from"], shells / float(attackers.size()))
	_shell(to, holder, attackers[0]["from"], dt)


## Takes whole men off a side as the losses add up. Townspeople stand in front of nobody: soldiers first.
func _lose(coord: Vector2i, faction: String, men: float, leave: bool = false) -> void:
	var key: String = "%s|%s" % [HexMath.coord_key(coord), faction]
	var due: float = float(_losses.get(key, 0.0)) + men
	while due >= 1.0:
		due -= 1.0
		var alive: Array[String] = []
		for sq in squads_in(coord, faction):
			alive.append_array(_living(sq))
		if alive.is_empty():
			var t: Dictionary = towns[coord]
			t["guard"] = maxf(0.0, float(t["guard"]) - 1.0)
			continue
		if not leave and items_in(coord, "bandage") > 0 and not buildings(coord, "field_hospital").is_empty() and _rng.randf() < SAVED_BY_HOSPITAL:
			_take_items(coord, "bandage", 1)
			continue
		_men_dirty = true
		deployment.record_casualty(alive[_rng.randi_range(0, alive.size() - 1)], ("left %s hungry" if leave else "battle at %s") % _name(coord), clock_sec)
		world.manpower[faction] = maxf(0.0, float(world.manpower[faction]) - 1.0)
		world.morale[faction] = maxf(0.0, float(world.morale[faction]) - MORALE_PER_DEATH)
	_losses[key] = due


func _hurt_tanks(coord: Vector2i, faction: String, against: float, dt: float) -> void:
	for v in vehicles_in(coord, faction):
		if TANK_POWER.has(v["blueprint_id"]):
			vehicles.resolve_hit(v["id"], Vector3.FORWARD, against * 0.06 * dt, 200.0, "ap")
			return


func _capture(to: Vector2i, attackers: Array) -> void:
	var t: Dictionary = towns[to]
	var loser: String = t["faction"]
	var winner: String = attackers[0]["faction"]
	var moved: int = 0
	for b in attackers:
		var squads: Array[Dictionary] = squads_in(b["from"], winner)
		var half: int = ceili(float(men_in(b["from"], winner)) / 2.0)
		var gone: int = 0
		for sq in squads:
			if gone >= half:
				break
			gone += _living(sq).size()
			sq["hex_coord"] = to
		_men_dirty = true
		moved += gone
		battles.erase(_battle_key(b["from"], to))
	stop_attack(loser, to)
	for v in vehicles_in(to, loser):
		v["faction"] = winner
	var ends_it: bool = to == home_of(loser)
	for s in _structures(to):
		if s["def_id"] in ["fob", "town_hall"] and s["state"] != "blueprint" and not ends_it:
			builder.damage_structure(s["id"], 1.0e6, 1.0) # it falls with its defenders and has to be built again
			builder.remove_ruined(s["id"])
			_indexed = -1
			continue
		var works: bool = DEFENCE_WORTH.has(s["def_id"])
		if works and s["state"] == "built" and BaseCatalog.is_linear(s["def_id"]):
			s["hp"] = float(s["hp"]) * 0.5 # whoever takes a trench can use it
		elif works or (s["state"] == "blueprint" and s["def_id"] != "fob"):
			builder.damage_structure(s["id"], 1.0e6, 1.0)
			builder.remove_ruined(s["id"])
			_indexed = -1
			continue
		s["faction"] = winner
		if economy.garages.has(s["id"]):
			economy.garages[s["id"]]["vehicle_queue"].clear()
		if economy.factories.has(s["id"]):
			economy.factories[s["id"]]["queues_by_line"].clear()
	var sp: Stockpile = stock(to)
	for item in ["soldier_supplies", "garrison_supplies"]:
		sp.crates.erase(item)
		sp.unboxed.erase(item)
	for goods in [sp.raw, sp.materials, sp.crates, sp.unboxed]:
		for k in goods.keys():
			goods[k] = int(float(goods[k]) * LOOT_LEFT)
			if goods[k] == 0:
				goods.erase(k)
	economy.depots[town_id(to)]["faction"] = winner
	t.merge({"faction": winner, "orders": [], "men_wanted": moved, "guard": 0.0, "carry": {}, "keep": {}, "late": 0.0, "held_sec": 0.0, "bare_sec": 0.0, "wreck": minf(1.0, float(t.get("wreck", 0.0)) + 0.35)}, true)
	if ends_it:
		world.set_hex_owner(to, winner)
	else:
		if core_of(to).is_empty():
			t["ruin"] = true
			_place("fob", winner, to, Vector3.ZERO, 0.0)
		t["site"] = true
		world.set_hex_owner(to, "neutral") # whoever puts the base up again holds the ground
	var drop: float = MORALE_PER_BASE * (2.0 if world.get_region(to)["is_victory_town"] else 1.0)
	world.morale[loser] = maxf(0.0, float(world.morale[loser]) - drop)
	world.morale[winner] = minf(1.0, float(world.morale[winner]) + drop * 0.5)
	report.emit(winner, ("We have taken %s." if ends_it else "We have taken %s. Its base is a ruin and must be built again.") % _name(to), "critical", to)
	report.emit(loser, "%s has fallen." % _name(to), "critical", to)
	country_changed.emit()


# ------------------------------------------------------------------ what each side knows (D12)

func _publish_strengths() -> void:
	for coord in world.ordered_coords:
		var t: Dictionary = towns.get(coord, {})
		world.get_region(coord)["garrison_strength"] = 0.0 if t.is_empty() else float(men_in(coord, t["faction"]))


## Each side sees its own bases now. Enemy bases next to its own (two steps from a watchtower) arrive as
## reports, after the era's delay, with the number of men rounded to the nearest five.
func _refresh_intel(at_once: bool) -> void:
	var delay: float = 0.0 if at_once else EraLoader.get_comms_latency_sec()
	for faction in [world.west_faction, world.east_faction]:
		var seen: Dictionary = {}
		for coord in towns_of(faction, true):
			world.spot_hex(faction, coord, "own_territory")
			if towns[coord]["site"]:
				continue
			var reach: int = 1 if buildings(coord, "watchtower").is_empty() else 2
			for n in HexMath.spiral(coord, reach):
				if world.has_hex(n) and not world.get_region(n)["is_water"] and towns.get(n, {}).get("faction", "") != faction:
					seen[n] = true
		for n in seen:
			var t: Dictionary = towns.get(n, {})
			var men: int = 0 if t.is_empty() else men_in(n, t["faction"])
			world.report_intel(faction, n, "neutral" if t.is_empty() else t["faction"], roundf(float(men) / 5.0) * 5.0, 0.0, "scouts", delay)


# ------------------------------------------------------------------ saving (D20)

func serialize() -> Dictionary:
	var towns_out: Array = []
	for coord in towns:
		var t: Dictionary = towns[coord].duplicate(true)
		t["coord"] = [coord.x, coord.y]
		towns_out.append(t)
	var marches_out: Array = []
	for m in marches:
		var c: Dictionary = m.duplicate()
		c["from"] = [m["from"].x, m["from"].y]
		c["to"] = [m["to"].x, m["to"].y]
		marches_out.append(c)
	var battles_out: Array = []
	for b in battles.values():
		var c: Dictionary = b.duplicate()
		c["from"] = [b["from"].x, b["from"].y]
		c["to"] = [b["to"].x, b["to"].y]
		battles_out.append(c)
	var marks_out: Dictionary = {}
	for f in objectives:
		marks_out[f] = {}
		for c in objectives[f]:
			marks_out[f][HexMath.coord_key(c)] = objectives[f][c]
	return {
		"version": VERSION, "objectives": marks_out, "tech": {world.west_faction: tech[world.west_faction].serialize(), world.east_faction: tech[world.east_faction].serialize()}, "towns": towns_out, "marches": marches_out, "battles": battles_out,
		"truck_returns": truck_returns.duplicate(true), "clock_sec": clock_sec, "losses": _losses.duplicate(),
		"accum": [_sweep_accum, _intel_accum, _battle_accum], "next_order": _next_order,
		"rng": [str(_rng.seed), str(_rng.state)], # as text: JSON numbers cannot hold 64 bits
	}


func deserialize(data: Dictionary) -> void:
	var clock_sec_in: float = float(data.get("clock_sec", 0.0))
	towns.clear()
	for raw in data.get("towns", []):
		var t: Dictionary = (raw as Dictionary).duplicate(true)
		t["coord"] = _coord(t["coord"])
		t["men_wanted"] = int(t["men_wanted"])
		t["late"] = float(t.get("late", 0.0))
		t["keep"] = t.get("keep", {})
		if int(data.get("version", 1)) < 2: # a war from before upkeep: garrisons have settled in, and nothing falls apart at once
			t["held_sec"] = clock_sec_in * 0.5
		for good in t["keep"]:
			t["keep"][good] = int(t["keep"][good])
		for o in t["orders"]:
			for key in ["id", "count", "done"]:
				o[key] = int(o[key])
		towns[t["coord"]] = t
	objectives.clear()
	var marks_in: Dictionary = data.get("objectives", {})
	for f in marks_in:
		objectives[f] = {}
		for key in marks_in[f]:
			objectives[f][HexMath.parse_coord_key(key)] = marks_in[f][key]
	marches.clear()
	for raw in data.get("marches", []):
		var m: Dictionary = (raw as Dictionary).duplicate()
		m["from"] = _coord(m["from"])
		m["to"] = _coord(m["to"])
		marches.append(m)
	battles.clear()
	for raw in data.get("battles", []):
		var b: Dictionary = (raw as Dictionary).duplicate()
		b["from"] = _coord(b["from"])
		b["to"] = _coord(b["to"])
		b["start_men"] = int(b["start_men"])
		battles[_battle_key(b["from"], b["to"])] = b
	truck_returns.clear()
	for raw in data.get("truck_returns", []):
		truck_returns.append((raw as Dictionary).duplicate())
	clock_sec = float(data.get("clock_sec", 0.0))
	for f in tech:
		tech[f] = TechTree.new()
		if data.has("tech"):
			tech[f].deserialize(data["tech"].get(f, {}))
			continue
		# A war saved before there was technology or food: nobody loses what they had.
		tech[f].learn_all()
		for coord in towns_of(f):
			stock(coord).add_crates("rations", 2 + ceili(float(men_in(coord, f)) * MEALS_A_DAY / _crate("rations")))
	_set_weariness()
	_losses = (data.get("losses", {}) as Dictionary).duplicate()
	var accum: Array = data.get("accum", [0.0, 0.0, 0.0])
	_sweep_accum = accum[0]
	_intel_accum = accum[1]
	_battle_accum = accum[2]
	_next_order = int(data.get("next_order", 1))
	var rng: Array = data.get("rng", [])
	if rng.size() == 2:
		_rng.seed = String(rng[0]).to_int()
		_rng.state = String(rng[1]).to_int()


# ------------------------------------------------------------------ small helpers

func _set_weariness() -> void:
	world.victory_relief = 0 if clock_sec < WEARY_AFTER_SEC else 1 + int((clock_sec - WEARY_AFTER_SEC) / WEARY_EVERY_SEC)


func _structures(coord: Vector2i, faction: String = "") -> Array:
	if _indexed != builder.structures.size():
		_by_hex.clear()
		var ids: Array = builder.structures.keys()
		ids.sort_custom(func(a: String, b: String) -> bool: return a < b if a.length() == b.length() else a.length() < b.length()) # the tenth comes after the ninth
		for id in ids:
			var s: Dictionary = builder.structures[id]
			(_by_hex.get_or_add(Vector2i(s["hex_coord"]), []) as Array).append(s)
		_indexed = builder.structures.size()
	var here: Array = _by_hex.get(coord, [])
	return here.duplicate() if faction.is_empty() else here.filter(func(s: Dictionary) -> bool: return s["faction"] == faction)


func _new_town(coord: Vector2i, faction: String) -> void:
	economy.register_depot(town_id(coord), coord, faction, Stockpile.new(town_id(coord), 2000), false)
	towns[coord] = {"coord": coord, "faction": faction, "site": true, "men_wanted": 0, "orders": [], "guard": 0.0, "carry": {}, "keep": {}, "late": 0.0}


func _place(def_id: String, faction: String, coord: Vector2i, at: Vector3, yaw: float, end: Vector3 = Vector3.ZERO) -> String:
	_indexed = -1
	return builder.place_blueprint(def_id, faction, coord, at, yaw, end)["id"]


## Buildings stand in two rings round the middle, defences further out, nearest to `toward` first.
func _free_slot(coord: Vector2i, def_id: String, faction: String, toward: Variant = null) -> Vector3:
	var rings: Array = [[62.0, 24], [70.0, 24]] if DEFENCE_WORTH.has(def_id) else [[26.0, 6], [47.0, 12]]
	var spots: Array[Vector3] = []
	for ring in rings:
		for i in range(ring[1]):
			var a: float = TAU * (float(i) + 0.5) / float(ring[1])
			spots.append(Vector3(sin(a) * ring[0], 0.0, cos(a) * ring[0]))
	if toward != null:
		var d: Vector2 = HexMath.to_world_2d(toward, 1.0) - HexMath.to_world_2d(coord, 1.0)
		var way := Vector3(d.x, 0.0, d.y).normalized()
		spots.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.normalized().dot(way) > b.normalized().dot(way))
	for at in spots:
		if builder.validate_placement(def_id, at, atan2(at.x, at.z), Vector3.ZERO, faction, 0.0, 0.0, coord)["ok"]:
			return at
	return Vector3.INF


func _register_fields(coord: Vector2i) -> void:
	for f in world.get_region(coord)["resource_fields"]:
		if not economy.resource_fields.has(f["id"]):
			var lp: Vector2 = f["local_pos"]
			economy.register_field(f["id"], coord, Vector3(lp.x, 0.0, lp.y), f["type"], int(f["max_yield"]), float(f["regen_per_sec"]) * 60.0)


## Both homes can always make materials and parts, whatever the map gave them.
func _add_home_fields(home: Vector2i) -> void:
	var fields: Array = world.get_region(home)["resource_fields"]
	for i in range(2):
		var res: String = ["salvage", "components"][i]
		if fields.any(func(f: Dictionary) -> bool: return f["type"] == res):
			continue
		var spec: Dictionary = HexWorld.RESOURCE_SPECS[res]
		fields.append({"id": "%s_%s_home" % [HexMath.coord_key(home), res], "type": res, "local_pos": Vector2(260.0, -200.0 + 400.0 * i), "yield_remaining": spec["max_yield"], "max_yield": spec["max_yield"], "regen_per_sec": spec["regen_per_sec"], "mineable": true})
	_register_fields(home)


func _living(sq: Dictionary) -> Array[String]:
	if _alive.has(sq["id"]):
		return _alive[sq["id"]]
	var out: Array[String] = []
	for id in sq["member_ids"]:
		if deployment.soldiers.has(id) and deployment.soldiers[id]["alive"]:
			out.append(id)
	_alive[sq["id"]] = out
	return out


func _name(coord: Vector2i) -> String:
	return world.get_region(coord)["name"]


static func _battle_key(from: Vector2i, to: Vector2i) -> String:
	return "%s>%s" % [HexMath.coord_key(from), HexMath.coord_key(to)]


static func _coord(raw: Variant) -> Vector2i:
	return raw if raw is Vector2i else Vector2i(int(raw[0]), int(raw[1]))


static func _no(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
