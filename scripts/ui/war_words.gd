class_name WarWords
extends RefCounted
## The state of the war in plain words, for the watch, the operation order and the last report. Built
## from delivered reports and our own books only (D12).

static func objective() -> String:
	var town := SectorLayout.VILLAGE_NAME
	var left := maxi(1, ceili((SectorSim.CAPTURE_SEC - SectorSim.village_hold_sec) * GameState.CLOCK_SEC_PER_SECTOR_SEC / 60.0))
	match SectorSim.objective_phase():
		"THREAT": return "The enemy is at our headquarters. Clear them out."
		"HOLDING": return "We hold %s. %d more minute%s." % [town, left, "" if left == 1 else "s"]
		"CONTESTED": return "Our men are in %s. Clear out the last of the enemy." % town
	return "Take %s: get three men into it and clear the enemy out." % town

static func squad(id: String) -> String:
	var rep: Dictionary = SectorSim.squad_reports.get(id, {})
	var title: String = SectorSim.squads[id]["name"]
	if rep.is_empty():
		return "%s: no report yet" % title
	var mood := "pinned" if float(rep["suppression"]) > SectorSim.SUPPRESSED_THRESHOLD else ("under fire" if float(rep["suppression"]) > 0.08 else "quiet")
	return "%s: %d men, %s" % [title, int(rep["strength"]), mood]

## The camp in one breath: who sleeps there, who is coming, and why nobody is.
static func camp() -> String:
	var base: BaseSim = SectorSim.base
	var ready := Formations.waiting(SectorSim.entities).size()
	var training := Formations.men_of(SectorSim.entities, Formations.CAMP).size() - ready
	var problem := base.recruit_problem()
	return "Beds: %d of %d taken. In camp: %d ready, %d in training. %s" % [BaseSim.men_on_strength(SectorSim.entities), base.beds(), ready, training, problem if not problem.is_empty() else "Recruits are coming in."]

## What a lorry or a gun is doing.
static func vehicle(ent: Dictionary) -> String:
	if ent["controller"] == "PLAYER":
		return "you have it"
	if ent["kind"] == "artillery":
		return "ready" if SectorSim.base.gun_is_crewed(ent["id"]) else "no crew left"
	return {
		"PARKED": "waiting in the yard", "FETCH_BACKLINE": "on the way to the rear depot", "HAUL_FORWARD": "bringing crates to the Forward Depot",
		"HAUL_SHELLS": "bringing shells to the gun pit", "HAUL_SITE": "bringing crates to our own buildings", "REPAIRING": "broken down", "HOLD_GRACE": "waiting"
	}.get(ent["order"], "on the road")

## Which of the roads across the country a front is on, counted from the main road.
static func road(row: int) -> String:
	var th := SectorSim.theatre
	var off := row - th.capital_row
	if off == 0:
		return "the main road"
	var last := th.capital_row if off < 0 else th.rows - 1 - th.capital_row
	var side := "north" if off < 0 else "south"
	if absi(off) == last:
		return "the %sern front" % side if last == 1 else "the far %s" % side
	if absi(off) > 4:
		return "%d km %s of the main road" % [roundi(absi(off) * (WorldMap.HEX_ROW_M if th.hex else WorldMap.REGION_M) / 1000.0), side]
	return "the %s road %s of the main one" % [["first", "second", "third", "fourth"][absi(off) - 1], side]

## One line for a front, whichever tier it is being fought in.
static func front(id: String) -> String:
	var th := SectorSim.theatre
	var rec: Dictionary = th.sectors[id]
	if id == th.active_id:
		return "%s, %s: headquarters is here" % [rec["name"], road(int(rec["row"]))]
	var snap: Dictionary = rec["state"]
	return "%s, %s: %d of ours, %s" % [rec["name"], road(int(rec["row"])), TacticalSim.fit_men(snap, "friendly").size(), theirs(snap)]

## What a front away from headquarters believes it is facing.
static func theirs(snap: Dictionary) -> String:
	return "about %d of theirs" % int(snap["tier2"]["estimate"]["friendly"]) if bool(snap["tier2"].get("met", true)) else "nobody knows how many of theirs"

## How far we are from their capital and they from ours.
static func ground() -> String:
	var ours := 0
	var theirs := 0
	for rec in SectorSim.theatre.sectors.values():
		ours += 1 if rec["owner"] == "friendly" else 0
		theirs += 1 if rec["owner"] == "enemy" else 0
	return "We hold %d of %d sectors, they hold %d." % [ours, SectorSim.theatre.sectors.size(), theirs]

## The whole war in figures, one line each.
static func totals() -> PackedStringArray:
	var t: Dictionary = SectorSim.theatre.tally
	var n := func(key: String) -> int: return int(t.get(key, 0))
	var days := int(GameState.sim_seconds / 86400.0) + 1
	return [
		"%d day%s of fighting. Sectors won: %d. Sectors lost: %d." % [days, "" if days == 1 else "s", n.call("sectors_won"), n.call("sectors_lost")],
		"Men lost: %d of ours, %d of theirs." % [n.call("friendly_losses"), n.call("enemy_losses")],
		"Shells fired: %d. Crates brought to the front by lorry: %d, by your own hands: %d." % [n.call("shells"), n.call("crates_forward"), n.call("carried")]
	]
