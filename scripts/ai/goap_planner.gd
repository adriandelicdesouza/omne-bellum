class_name GoapPlanner
extends RefCounted
## Goal-oriented action planner (D3, D19): a uniform-cost search over true/false facts.
## Each action has preconditions, effects and a cost; the cheapest chain that reaches the goal wins.

const ACTIONS: Array[Dictionary] = [
	{"name": "SeekCover", "cost": 2.0, "pre": {"cover_nearby": true}, "eff": {"in_cover": true}},
	{"name": "HugGround", "cost": 7.0, "pre": {}, "eff": {"under_fire": false}},
	{"name": "WaitForLull", "cost": 1.0, "pre": {"in_cover": true}, "eff": {"under_fire": false}},
	{"name": "PopSmoke", "cost": 1.0, "pre": {"has_smoke": true, "in_cover": false}, "eff": {"screened": true}},
	{"name": "CrawlClear", "cost": 2.0, "pre": {"screened": true}, "eff": {"under_fire": false}},
	{"name": "BandageWound", "cost": 2.0, "pre": {"has_bandage": true, "in_cover": true}, "eff": {"wounded": false}},
	{"name": "BandageInOpen", "cost": 8.0, "pre": {"has_bandage": true}, "eff": {"wounded": false}},
	{"name": "TieTourniquet", "cost": 3.0, "pre": {"limb_bleeding": true, "has_bandage": false}, "eff": {"wounded": false}},
	{"name": "ReachCasualty", "cost": 2.0, "pre": {}, "eff": {"at_casualty": true}},
	{"name": "TreatCasualty", "cost": 2.0, "pre": {"at_casualty": true}, "eff": {"casualty_waiting": false}},
	{"name": "ReachAmmoCache", "cost": 2.0, "pre": {}, "eff": {"at_cache": true}},
	{"name": "RearmFromCache", "cost": 1.0, "pre": {"at_cache": true, "cache_has_ammo": true}, "eff": {"has_ammo": true}},
	{"name": "FireFromCover", "cost": 1.0, "pre": {"has_rounds": true, "enemy_visible": true, "in_cover": true}, "eff": {"enemy_engaged": true}},
	{"name": "FireFromOpen", "cost": 5.0, "pre": {"has_rounds": true, "enemy_visible": true}, "eff": {"enemy_engaged": true}},
	{"name": "MoveToBlueprint", "cost": 2.0, "pre": {}, "eff": {"at_trench": true}},
	{"name": "DigTrench", "cost": 3.0, "pre": {"at_trench": true}, "eff": {"trench_waiting": false}},
	{"name": "MoveToWaypoint", "cost": 1.0, "pre": {"in_contact": false}, "eff": {"at_post": true}},
	{"name": "CoverBound", "cost": 1.0, "pre": {"has_rounds": true}, "eff": {"squad_covering": true}},
	{"name": "BoundForward", "cost": 2.0, "pre": {"squad_covering": true}, "eff": {"at_post": true}},
	{"name": "CrawlForward", "cost": 9.0, "pre": {}, "eff": {"at_post": true}},
	{"name": "ObserveFront", "cost": 1.0, "pre": {"in_cover": true}, "eff": {"watching": true}},
	{"name": "KeepWatch", "cost": 5.0, "pre": {}, "eff": {"watching": true}}
]

const MAX_EXPANSIONS: int = 200

static var _cache: Dictionary = {}

## Returns {"plan": Array[String], "cost": float, "blocked": Array[String]}.
## An empty plan with entries in `blocked` means the goal is out of reach and names the facts at fault.
static func plan(state: Dictionary, goal: Dictionary) -> Dictionary:
	var key := hash([state, goal])
	if _cache.has(key):
		return _cache[key]
	var result := _search(state, goal)
	if _cache.size() > 4000:
		_cache.clear()
	_cache[key] = result
	return result

static func _search(start: Dictionary, goal: Dictionary) -> Dictionary:
	var useful := _useful_actions(goal)
	var frontier: Array[Dictionary] = [{"state": start, "cost": 0.0, "plan": [] as Array[String]}]
	var done: Dictionary = {}
	var expansions := 0
	while not frontier.is_empty() and expansions < MAX_EXPANSIONS:
		var best := 0
		for i in range(1, frontier.size()):
			if float(frontier[i]["cost"]) < float(frontier[best]["cost"]):
				best = i
		var node: Dictionary = frontier.pop_at(best)
		var state: Dictionary = node["state"]
		if unmet(state, goal).is_empty():
			return {"plan": node["plan"], "cost": node["cost"], "blocked": [] as Array[String]}
		var id := hash(state)
		if done.has(id):
			continue
		done[id] = true
		expansions += 1
		for action in useful:
			if not unmet(state, action["pre"]).is_empty() or unmet(state, action["eff"]).is_empty():
				continue
			var next := state.duplicate()
			next.merge(action["eff"], true)
			var steps: Array[String] = (node["plan"] as Array[String]).duplicate()
			steps.append(action["name"])
			frontier.append({"state": next, "cost": float(node["cost"]) + float(action["cost"]), "plan": steps})
	return {"plan": [] as Array[String], "cost": INF, "blocked": _root_causes(start, goal)}

static func unmet(state: Dictionary, wanted: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for fact in wanted:
		if bool(state.get(fact, false)) != bool(wanted[fact]):
			out.append(fact)
	return out

## Actions that set a fact the goal needs, or a fact another useful action needs. Any other action only
## adds cost, so leaving it out never changes the best plan. It keeps a search well under a millisecond.
static func _useful_actions(goal: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var wanted: Array[Dictionary] = [goal]
	while not wanted.is_empty():
		var facts: Dictionary = wanted.pop_back()
		for action in ACTIONS:
			if out.has(action):
				continue
			for fact in facts:
				if action["eff"].has(fact) and bool(action["eff"][fact]) == bool(facts[fact]):
					out.append(action)
					wanted.append(action["pre"])
					break
	return out

## Facts that no action can change and that every route to the goal needs.
static func _root_causes(state: Dictionary, goal: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var open := unmet(state, goal)
	var seen: Dictionary = {}
	while not open.is_empty():
		var fact: String = open.pop_back()
		if seen.has(fact):
			continue
		seen[fact] = true
		var makers := ACTIONS.filter(func(a: Dictionary) -> bool: return a["eff"].has(fact) and bool(a["eff"][fact]) != bool(state.get(fact, false)))
		if makers.is_empty():
			out.append(fact)
		for a in makers:
			open.append_array(unmet(state, a["pre"]))
	return out
