class_name OfflineWar
extends RefCounted
## The war while the game was closed (D6, docs/03). Nothing runs in the background: when a save is opened
## with offline persistence on, Tier 2 and Tier 3 are stepped through the time that has passed, up to a
## cap, with our side holding and the Commander safe. Then a Morning Sitrep says what changed.

const CAP_HOURS: float = 48.0 # D6: between 24 and 72 hours
const SLICE_HOURS: float = 0.5
const MIN_HOURS: float = 0.25

## Hours of war to catch up on. A clock that was set back counts as no time at all.
static func hours_away(saved_utc: int, now_utc: int, cap: float = CAP_HOURS) -> float:
	return clampf(float(now_utc - saved_utc) / 3600.0, 0.0, clampf(cap, 24.0, 72.0))

## What the sitrep compares, before and after.
static func measure(sim: Node) -> Dictionary:
	var th: TheatreSim = sim.theatre
	var out := {"clock": GameState.get_formatted_clock(), "owners": {}, "men": {}, "crates": {}, "ledger": sim.people.ledger.size(), "notes": th.chronicle.size(), "letters": sim.people._next_id, "seconds": GameState.sim_seconds}
	for id in th.sectors:
		var rec: Dictionary = th.sectors[id]
		out["owners"][id] = rec["owner"]
		if rec["owner"] == "contested":
			out["men"][id] = sim.count_fit("friendly") if id == th.active_id else TacticalSim.fit_men(rec["state"], "friendly").size()
			out["crates"][id] = _dump(sim, id)
	return out

static func _dump(sim: Node, id: String) -> int:
	var stock: Dictionary = GameState.forward if id == sim.theatre.active_id else sim.theatre.sectors[id]["state"]["front"]
	return int(stock["small_arms"])

## One slice of catching up. The caller has already packed headquarters with SectorSim.leave_sector().
static func step(sim: Node, hours: float) -> void:
	sim.theatre.cautious = true
	sim.travel_step(hours)
	sim.theatre.cautious = false

## All at once, for tests and for machines quick enough not to need a progress picture.
static func catch_up(sim: Node, hours: float) -> Dictionary:
	var before := measure(sim)
	var home: String = sim.theatre.active_id
	var group: Dictionary = sim.leave_sector()
	var left := hours
	while left > 0.0001 and sim.theatre.result.is_empty():
		step(sim, minf(left, SLICE_HOURS))
		left -= SLICE_HOURS
	return finish(sim, home, group, before)

static func finish(sim: Node, home: String, group: Dictionary, before: Dictionary) -> Dictionary:
	if sim.theatre.result.is_empty():
		sim.enter_sector(home if sim.theatre.sectors.has(home) else sim.theatre.start_id(), group)
		sim.settling_sec = 0.0 # nobody has moved unless the old place was lost
		var commander: Dictionary = sim.entities["hq_commander"]
		commander["weary"] = 0.0 # time away counts as sleep
		commander["fatigue"] = 0.1
	var report := sitrep(sim, home, before)
	sim.sitreps.push_front(report)
	while sim.sitreps.size() > 20:
		sim.sitreps.pop_back()
	return report

## {"clock", "from", "sections": [[heading, [lines]]]}
static func sitrep(sim: Node, home: String, before: Dictionary) -> Dictionary:
	var th: TheatreSim = sim.theatre
	var after := measure(sim)
	var ground: PackedStringArray = []
	for id in after["owners"]:
		var was: String = before["owners"][id]
		var now: String = after["owners"][id]
		if was == now:
			continue
		var place: String = th.sectors[id]["name"]
		ground.append("%s is ours." % place if now == "friendly" else ("%s has fallen." % place if now == "enemy" else "There is fighting for %s." % place))
	if ground.is_empty():
		ground.append("The front has not moved.")
	if not th.active_id.is_empty() and th.active_id != home:
		ground.append("Headquarters had to move to %s." % th.sectors[th.active_id]["name"])
	var dead: Array = sim.people.ledger.slice(int(before["ledger"]))
	var losses: PackedStringArray = ["Nobody was killed."] if dead.is_empty() else ["%d killed%s" % [dead.size(), ": %s." % ", ".join(dead.slice(0, 6).map(func(e: Dictionary) -> String: return e["person"])) if dead.size() <= 6 else "."]]
	var urgent: PackedStringArray = []
	var supply: PackedStringArray = []
	for id in after["men"]:
		var place: String = th.sectors[id]["name"]
		supply.append("%s: %d men fit, %d crates of ammunition forward." % [place, after["men"][id], after["crates"][id]])
		if int(after["men"][id]) <= 6:
			urgent.append("%s is held by %d men." % [place, after["men"][id]])
		if int(after["crates"][id]) <= 3:
			urgent.append("%s is almost out of ammunition." % place)
	var mail: int = sim.people._next_id - int(before["letters"])
	var sections: Array = [["Ground", ground], ["Losses", losses], ["Supply", supply]]
	if not urgent.is_empty():
		sections.append(["Needs you now", urgent])
	if GameState.human_layer_enabled:
		sections.append(["Mail", ["%d letter%s on the desk." % [mail, "" if mail == 1 else "s"] if mail > 0 else "No post."]])
	return {"clock": after["clock"], "from": before["clock"], "sections": sections}
