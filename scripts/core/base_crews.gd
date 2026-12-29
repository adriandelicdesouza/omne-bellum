class_name BaseCrews
extends RefCounted
## What every man behind the line does all day (docs/11). Engineers and carriers take the next project,
## walk to a dump, bring the materials and build; medics go out for wounded, mechanics and guards stand at
## their posts, and recruits report, train and wait about the camp. A man's job is written in his own
## record as `job` and he walks there like any soldier, so it can be watched, interrupted and saved.

const TICK_SEC: float = 0.5
const PER_SITE: int = 4
const CARRY_M: float = 150.0
const REACH_M: float = 3.2
const LOAD_REACH_M: float = 7.0
const HALF_HAND: float = 0.5 # assumption: a carrier or a mechanic builds half as fast as an engineer
const CASUALTY_M: float = 700.0
const STROLL_SEC: Vector2 = Vector2(35.0, 90.0)

var base: BaseSim
var _accum: float = 0.0

func _init(owner: BaseSim) -> void:
	base = owner

func tick(dt: float) -> void:
	_accum += dt
	if _accum < TICK_SEC:
		return
	var step := _accum
	_accum = 0.0
	var sim: Node = base.sim
	var hands: Array[Dictionary] = []
	var carriers: Array[Dictionary] = []
	var spare: Array[Dictionary] = []
	for squad in sim.squads.values():
		if squad["faction"] != "friendly" or Formations.is_line(squad):
			continue
		var men: Array[Dictionary] = Formations.men_of(sim.entities, squad["id"])
		for i in range(men.size()):
			var man := men[i]
			if man["controller"] == "PLAYER":
				man.erase("job")
				continue
			man["order"] = "HOLD"
			man["digging"] = false
			if not _free(man):
				continue
			match Formations.branch(squad):
				"engineers": hands.append(man)
				"supply": carriers.append(man)
				"medical": _medic(man, i)
				"mechanics": _at_building(man, i, "workshop")
				"gunners": _gunner(man, i, squad)
				"camp":
					if String(man.get("stage", "ready")) == "ready" and man.get("job", {}).get("do", "") != "watch":
						spare.append(man)
					else:
						_recruit(man, i)
	# Before there are engineers or carriers, whoever is in camp lends a hand, slower than men who know how
	if hands.is_empty() and carriers.is_empty():
		carriers = spare
	else:
		for i in range(spare.size()):
			if not String(spare[i]["carrying"]).is_empty():
				carriers.append(spare[i]) # he finishes the trip he is on
			else:
				_recruit(spare[i], i)
	_guards(carriers)
	_build(hands, carriers, step)

## A man under fire, treating somebody or with an enemy in view looks after that first.
func _free(man: Dictionary) -> bool:
	return (man["visible"] as Array).is_empty() and float(man["suppression"]) < 0.3 and (man["activity"] as Dictionary).is_empty() and float(man["handoff_grace_sec"]) <= 0.0

static func at(man: Dictionary) -> Vector2:
	return Vector2(man["pos"].x, man["pos"].z)

func _go(man: Dictionary, to: Vector2) -> void:
	man["order_target"] = base.sim.infantry.ground_pos(to)

# ------------------------------------------------------------------ building

## Projects compete for the same hands: the first on the list gets up to four, the next what is left.
func _build(hands: Array[Dictionary], carriers: Array[Dictionary], dt: float) -> void:
	var sites := base.sites()
	var on_the_way := _on_the_way(sites)
	var crew: Dictionary = {}
	var effort: Dictionary = {}
	for man in hands:
		var site := _site_for(man, sites, crew, on_the_way)
		if site.is_empty():
			if not _dig_works(man):
				_drop_job(man)
				_idle(man)
			continue
		crew[site["id"]] = int(crew.get(site["id"], 0)) + 1
		_work_site(man, site, on_the_way, effort, int(crew[site["id"]]), 1.0)
	var builders := hands.size()
	for man in carriers:
		var site: Dictionary = {}
		for s in sites:
			if man.get("job", {}).get("at", "") == s["id"] or BaseSim.wants(s) > int(on_the_way.get(s["id"], 0)):
				site = s
				break
		if site.is_empty() and builders == 0 and not sites.is_empty():
			site = sites[0]
		if site.is_empty():
			_drop_job(man)
			_idle(man)
			continue
		if builders > 0 and String(man["carrying"]).is_empty() and BaseSim.wants(site) <= int(on_the_way.get(site["id"], 0)) and man.get("job", {}).get("do", "") != "fetch":
			man.erase("job")
			_idle(man)
			continue
		_work_site(man, site, on_the_way, effort, 5 + int(man["id"].hash() % 4), HALF_HAND)
	for site in sites:
		if effort.has(site["id"]):
			site["held"] = ""
			base.work_on(site, float(effort[site["id"]]) * dt)
		else:
			_say_why(site, crew, on_the_way)

func _on_the_way(sites: Array[Dictionary]) -> Dictionary:
	var out: Dictionary = {}
	for ent in base.sim.entities.values():
		var job: Dictionary = ent.get("job", {})
		if job.get("do", "") in ["fetch", "carry"] and ent["status"] == "ok":
			out[job["at"]] = int(out.get(job["at"], 0)) + 1
		var errand: Dictionary = ent.get("errand", {})
		if not errand.is_empty() and ent["kind"] == "truck":
			out[errand["to"]] = int(out.get(errand["to"], 0)) + maxi(1, int(errand.get("materials", 0)))
	return out

func _site_for(man: Dictionary, sites: Array[Dictionary], crew: Dictionary, on_the_way: Dictionary) -> Dictionary:
	var job: Dictionary = man.get("job", {})
	if not String(man["carrying"]).is_empty(): # finish the trip he is on
		for s in sites:
			if s["id"] == job.get("at", ""):
				return s
	var second: Dictionary = {}
	for s in sites:
		if int(crew.get(s["id"], 0)) >= PER_SITE:
			continue
		if BaseSim.workable(s) or job.get("do", "") == "fetch" and job["at"] == s["id"] or BaseSim.wants(s) > int(on_the_way.get(s["id"], 0)) and not _source(man, s).is_empty():
			return s
		if second.is_empty():
			second = s # nothing to do there until the materials come
	return second

func _work_site(man: Dictionary, site: Dictionary, on_the_way: Dictionary, effort: Dictionary, place: int, skill: float) -> void:
	var job: Dictionary = man.get("job", {})
	if job.get("at", "") != site["id"]:
		if not String(man["carrying"]).is_empty():
			job = {"do": "carry", "at": site["id"]} # the materials do as well here
		else:
			job = {}
	if not String(man["carrying"]).is_empty():
		job["do"] = "carry"
		_go(man, slot(site, place))
		if Buildings.distance(site, at(man)) < REACH_M:
			man["carrying"] = ""
			base.deliver(site)
			job = {}
	elif job.get("do", "") == "fetch":
		_fetch(man, job, site)
	elif BaseSim.workable(site) and not (skill < 1.0 and BaseSim.wants(site) > int(on_the_way.get(site["id"], 0)) and base.materials() > 0):
		job = {"do": "build", "at": site["id"]}
		var post := slot(site, place)
		_go(man, post)
		if Buildings.distance(site, at(man)) < REACH_M and at(man).distance_to(post) < 6.0:
			man["digging"] = true
			effort[site["id"]] = float(effort.get(site["id"], 0.0)) + skill * (1.0 - 0.6 * maxf(0.0, float(man["fatigue"]) - 0.2))
	elif BaseSim.wants(site) > int(on_the_way.get(site["id"], 0)):
		var from := _source(man, site)
		if from.is_empty():
			job = {"do": "wait", "at": site["id"]}
			_go(man, slot(site, place))
		else:
			job = {"do": "fetch", "at": site["id"], "from": from["id"]}
			on_the_way[site["id"]] = int(on_the_way.get(site["id"], 0)) + 1
			_go(man, _dump_spot(from, man))
	else:
		job = {"do": "wait", "at": site["id"]}
		_go(man, slot(site, place))
	if job.is_empty():
		man.erase("job")
	else:
		man["job"] = job

func _fetch(man: Dictionary, job: Dictionary, site: Dictionary) -> void:
	for d in base.dumps():
		if d["id"] != job["from"]:
			continue
		if int(d["stock"].get("construction", 0)) <= 0:
			break
		_go(man, _dump_spot(d, man))
		if at(man).distance_to(d["pos"]) < LOAD_REACH_M:
			d["stock"]["construction"] = int(d["stock"]["construction"]) - 1
			man["carrying"] = "construction"
			job["do"] = "carry"
			base.sim.logistics_updated.emit()
			_go(man, slot(site, 0))
		return
	job.clear() # the dump has gone, or somebody took the last crate

func _dump_spot(d: Dictionary, man: Dictionary) -> Vector2:
	return (d["pos"] as Vector2) + Vector2.from_angle(float(String(man["id"]).hash() % 628) * 0.01) * 5.2

## Nearest dump with materials. What lies further off than CARRY_M is left to the lorries, if any run.
func _source(man: Dictionary, site: Dictionary) -> Dictionary:
	var by_lorry: bool = int(GameState.backline["construction"]) > 0 and not base.lorries().is_empty() and not base.sim.bombs.road_closed()
	var best: Dictionary = {}
	var shortest := INF
	for d in base.dumps():
		if int(d["stock"].get("construction", 0)) <= 0:
			continue
		var way := at(man).distance_to(d["pos"]) + (d["pos"] as Vector2).distance_to(site["pos"])
		if by_lorry and (d["pos"] as Vector2).distance_to(site["pos"]) > CARRY_M:
			continue
		if way < shortest:
			shortest = way
			best = d
	return best

## Standing places round the edge of a site.
static func slot(site: Dictionary, i: int) -> Vector2:
	if Buildings.is_line(site["kind"]):
		var along := (site["a"] as Vector2).lerp(site["b"], clampf(float(site["progress"]) + 0.03 * (i % 4), 0.0, 1.0))
		return along + ((site["b"] as Vector2) - site["a"]).normalized().orthogonal() * (1.2 if i % 2 == 0 else -1.2)
	var half: Vector2 = Buildings.KINDS[site["kind"]]["size"] * 0.5 + Vector2.ONE * 1.2
	var spots: Array[Vector2] = [
		Vector2(-0.5 * half.x, half.y), Vector2(half.x, 0.3 * half.y), Vector2(0.5 * half.x, -half.y), Vector2(-half.x, -0.3 * half.y),
		Vector2(0.5 * half.x, half.y), Vector2(half.x, -0.6 * half.y), Vector2(-0.4 * half.x, -half.y), Vector2(-half.x, 0.6 * half.y)
	]
	return (site["pos"] as Vector2) + spots[i % spots.size()].rotated(-float(site["yaw"]))

func _say_why(site: Dictionary, crew: Dictionary, on_the_way: Dictionary) -> void:
	var why := ""
	if base.trade("engineers").is_empty() and base.trade("supply").is_empty():
		why = "nobody to build it"
	elif BaseSim.wants(site) > 0 and not BaseSim.workable(site):
		why = "materials on the way" if int(on_the_way.get(site["id"], 0)) > 0 else ("waiting for materials" if base.materials() == 0 else "")
	elif int(crew.get(site["id"], 0)) == 0:
		why = "waiting for a crew"
	if why == "waiting for materials" and site["held"] != why:
		var grid := SectorLayout.grid_ref(site["pos"])
		GameState.post_radio("Engineers", "We've run out of materials for the %s at %s." % [String(site["label"]).to_lower(), grid], "LOGI", grid)
	site["held"] = why

## With nothing to build, engineers finish any fieldwork that no squad is digging.
func _dig_works(man: Dictionary) -> bool:
	for bp in base.sim.trenches.values():
		if bool(bp["excavated"]):
			continue
		var mid := Vector2(bp["center"].x, bp["center"].z)
		var taken := false
		for squad in base.sim.squads.values():
			taken = taken or (squad["order"] == "EXCAVATE" and (squad["target"] as Vector2).distance_to(mid) < 14.0)
		if taken:
			continue
		man["job"] = {"do": "dig", "at": bp["id"]}
		var share := fposmod(float(String(man["id"]).hash() % 100) * 0.01, 1.0)
		_go(man, (bp["a"] as Vector2).lerp(bp["b"], 0.1 + share * 0.8))
		return true
	return false

func _drop_job(man: Dictionary) -> void:
	man.erase("job")
	base.sim.supply.hand_back(man)

# ------------------------------------------------------------------ the other trades

func _guards(spare: Array[Dictionary]) -> void:
	var ready: Array = Formations.waiting(base.sim.entities).filter(func(m: Dictionary) -> bool: return m["controller"] == "AI" and _free(m))
	for b in base.buildings.values():
		if not Buildings.KINDS[b["kind"]].has("guards") or not Buildings.standing(b):
			continue
		var man: Dictionary = {}
		for ent in base.sim.entities.values():
			if ent.get("job", {}).get("do", "") == "watch" and ent["job"]["at"] == b["id"] and ent["status"] == "ok" and ent["controller"] == "AI":
				man = ent
				break
		if man.is_empty():
			for m in ready:
				if m.get("job", {}).get("do", "") != "watch":
					man = m
					break
		if man.is_empty() and not spare.is_empty():
			man = spare[-1]
		if man.is_empty():
			continue
		spare.erase(man)
		man["job"] = {"do": "watch", "at": b["id"]}
		_go(man, b["pos"])

func _at_building(man: Dictionary, i: int, kind: String) -> void:
	for b in base.buildings.values():
		if b["kind"] == kind and Buildings.standing(b):
			man["job"] = {"do": "work", "at": b["id"]}
			var post := slot(b, i)
			_go(man, post)
			man["digging"] = kind == "workshop" and at(man).distance_to(post) < 2.0
			return
	_drop_job(man)
	_idle(man)

func _medic(man: Dictionary, i: int) -> void:
	var hurt := _casualty_for(man)
	if hurt.is_empty():
		_at_building(man, i, "hospital")
		return
	man["job"] = {"do": "rescue", "at": hurt["id"]}
	_go(man, at(hurt))
	if at(man).distance_to(at(hurt)) < 1.8:
		base.sim.infantry.start_activity(man, "treat", hurt["id"])

func _casualty_for(man: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var nearest := CASUALTY_M
	for ent in base.sim.entities.values():
		if ent["kind"] != "infantry" or ent["faction"] != "friendly" or ent["status"] != "down" or bool(ent["stable"]):
			continue
		var d := at(man).distance_to(at(ent))
		if d >= nearest:
			continue
		var spoken_for := false
		for other in base.trade("medical"):
			spoken_for = spoken_for or (other["id"] != man["id"] and other.get("job", {}).get("at", "") == ent["id"])
		if not spoken_for:
			nearest = d
			best = ent
	return best

func _gunner(man: Dictionary, i: int, squad: Dictionary) -> void:
	var gun: Dictionary = base.sim.entities.get(squad.get("gun", ""), {})
	if gun.is_empty():
		_idle(man)
		return
	var yaw := float(gun["yaw_rad"])
	_go(man, Vector2(gun["pos"].x, gun["pos"].z) + [Vector2(1.4, 1.6), Vector2(-1.5, 1.8), Vector2(0.8, 3.4)][i % 3].rotated(-yaw))

# ------------------------------------------------------------------ recruits and men off duty

## Where a recruit has to be: the tent by the dugout to sign on, then the training ground.
func stage_spot(stage: String, _i: int) -> Vector2:
	if stage == "training":
		for b in base.buildings.values():
			if b["kind"] == "training" and Buildings.standing(b):
				return b["pos"]
		return SectorLayout.HQ + Vector2(-26.0, 24.0)
	return SectorLayout.HQ + Vector2(-9.0, -9.0)

func _recruit(man: Dictionary, i: int) -> void:
	if man.get("job", {}).get("do", "") == "watch":
		return
	var stage := String(man.get("stage", "ready"))
	if stage == "ready":
		man.erase("job")
		_idle(man)
		return
	man["job"] = {"do": "sign on" if stage == "arriving" else "train", "at": ""}
	var spot := stage_spot(stage, i)
	# In a queue at the desk; in ranks on the ground, running a lap now and then
	if stage == "arriving":
		_go(man, spot + Vector2(-1.3 * i, -0.4 * (i % 2)))
		return
	var lap := int(base.sim.sector_time / 25.0) % 4
	var rank := Vector2((i % 6) * 2.0 - 5.0, floorf(i / 6.0) * 2.4 - 1.5)
	_go(man, spot + (rank if lap % 2 == 0 else rank + Vector2(0.0, 5.0 if lap == 1 else -5.0)))

## Nothing to do: a while by the tents, a while by the stores, a while by the dugout.
func _idle(man: Dictionary) -> void:
	var now: float = base.sim.sector_time
	if now < float(man.get("stroll_at", 0.0)):
		return
	var rng: RandomNumberGenerator = base.sim.infantry.rng
	man["stroll_at"] = now + rng.randf_range(STROLL_SEC.x, STROLL_SEC.y)
	var places: Array[Vector2] = [SectorLayout.HQ + Vector2(-14.0, 12.0), SectorLayout.TRUCK_YARD + Vector2(-6.0, 9.0)]
	for b in base.buildings.values():
		if Buildings.standing(b) and b["kind"] in ["tent", "barracks", "depot", "hospital"] and (b["pos"] as Vector2).length() < 200.0:
			places.append(slot(b, rng.randi() % 8))
	var to := places[rng.randi() % places.size()] + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.5, 3.0)
	if base.sim.terrain.obstacle_at(to.x, to.y) != SectorTerrain.Obstacle.BUILDING:
		_go(man, to)

# ------------------------------------------------------------------ lorries

## What an idle lorry should do for the base: {"to": building id, "load": {kind: crates}, "materials": n} or {}.
## Lorries take what is too far to carry, and keep the depots filled.
func errand_for(_truck: Dictionary) -> Dictionary:
	var sites := base.sites()
	var on_the_way := _on_the_way(sites)
	for site in sites:
		var short := BaseSim.wants(site) - int(on_the_way.get(site["id"], 0))
		var near := base.nearest_dump("construction", site["pos"])
		if short >= 1 and int(GameState.backline["construction"]) >= 1 and (near.is_empty() or (near["pos"] as Vector2).distance_to(site["pos"]) > CARRY_M):
			var n := mini(short, int(GameState.backline["construction"]))
			return {"to": site["id"], "load": {"construction": n}, "materials": n}
	for b in base.buildings.values():
		if not Buildings.standing(b) or not Buildings.KINDS[b["kind"]].has("store") or int(on_the_way.get(b["id"], 0)) > 0:
			continue
		var room := int(Buildings.KINDS[b["kind"]]["store"]) - Stores.total(b["stock"])
		var load := Stores.plan_load(b["stock"], BaseSim.DEPOT_WANTS, GameState.backline, mini(10, room))
		var urgent := false
		for kind in load:
			urgent = urgent or int(b["stock"].get(kind, 0)) < (BaseSim.DEPOT_WANTS[kind] as Vector2i).x
		if urgent or Stores.total(load) >= 8:
			return {"to": b["id"], "load": load, "materials": 0}
	return {}

## A lorry has reached the place it was sent to.
func unload(truck: Dictionary, b: Dictionary) -> void:
	var cargo: Dictionary = truck["cargo"]
	var said := Stores.describe(cargo)
	while BaseSim.wants(b) > 0 and int(cargo.get("construction", 0)) > 0:
		cargo["construction"] = int(cargo["construction"]) - 1
		base.deliver(b)
	if Buildings.KINDS[b["kind"]].has("store") and bool(b["built"]):
		Stores.add(b["stock"], cargo)
		cargo.clear()
	if said != "nothing":
		GameState.post_radio(b["label"], "Lorry unloaded: %s." % said, "LOGI", SectorLayout.grid_ref(b["pos"]))
	base.sim.logistics_updated.emit()
