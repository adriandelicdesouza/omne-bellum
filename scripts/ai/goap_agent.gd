class_name GoapAgent
extends RefCounted
## One soldier's brain (D3, D10, D12, D19). Reads his SectorSim record, picks the most urgent goal he
## can reach, plans for it and writes the first step back as intent. It never touches scene nodes, so
## it runs the same whether the player is watching, away or asleep.

# assumption: thresholds that make soldiers cautious without freezing them
const LOW_AMMO_SHARE: float = 0.2
const BOUND_SEC: float = 7.0
const COVER_ENOUGH: float = 0.35

var entity_id: String = ""
var active_goal: String = "HoldSector"
var active_plan: Array[String] = []
var plan_cost: float = 0.0
var blocked_preconditions: Array[String] = []
var facts: Dictionary = {}
var think_timer: float = 0.0
var _cover_spot: Vector2 = Vector2.INF
var _cover_spot_until: float = -1.0

func _init(id: String = "") -> void:
	entity_id = id

func think() -> void:
	var ent: Dictionary = SectorSim.entities.get(entity_id, {})
	if ent.is_empty() or ent["status"] != "ok":
		_show("OutOfAction", ["AwaitMedic" if not ent.is_empty() and ent["status"] == "down" else "None"])
		return
	if ent["controller"] == "PLAYER":
		_show("PlayerPossessed", ["DirectPlayerControl"])
		return
	if float(ent["handoff_grace_sec"]) > 0.0:
		_show("HandoffGraceHold", ["HoldPosition", "ResumeSquadTask"])
		blocked_preconditions = ["handoff_grace_expired"]
		return
	if not (ent["activity"] as Dictionary).is_empty():
		return
	facts = observe(ent)
	blocked_preconditions = []
	for goal in goals_for(ent, facts):
		var result := GoapPlanner.plan(facts, goal["want"])
		if (result["plan"] as Array).is_empty() and not GoapPlanner.unmet(facts, goal["want"]).is_empty():
			for fact in result["blocked"]:
				blocked_preconditions.append("%s: %s" % [goal["name"], fact])
			continue
		active_goal = goal["name"]
		active_plan = result["plan"]
		plan_cost = result["cost"]
		break
	_carry_out(ent, active_plan[0] if not active_plan.is_empty() else "")

func _show(goal: String, plan: Array[String]) -> void:
	active_goal = goal
	active_plan = plan
	plan_cost = 0.0
	blocked_preconditions = []

# ------------------------------------------------------------------ sensing

func observe(ent: Dictionary) -> Dictionary:
	var squad: Dictionary = SectorSim.squads.get(ent["squad"], {})
	var weapon := CombatModel.weapon(ent["weapon"], EraLoader.active_era)
	var pos := _flat(ent["pos"])
	var visible: Array = ent["visible"]
	var in_contact := not visible.is_empty() or float(ent["suppression"]) > 0.15
	var phase := int(SectorSim.sector_time / BOUND_SEC) % 2
	var team := int(String(entity_id).get_slice("_", entity_id.get_slice_count("_") - 2)) % 2
	var trench := SectorSim.diggable_trench(ent) if ent["faction"] == "friendly" else {}
	return {
		"under_fire": float(ent["suppression"]) >= SectorSim.SUPPRESSED_THRESHOLD,
		"in_cover": float(ent["cover"]) >= COVER_ENOUGH,
		"cover_nearby": _find_cover_spot(ent) != Vector2.INF,
		"has_smoke": ent["role"] == "Squad Leader" and int(squad.get("smoke", 0)) > 0,
		"wounded": (float(ent["health"]) < 60.0 and GameState.medical_realism_level < MedicalModel.ELABORATE) or MedicalModel.bleeding(ent) > 0.0,
		"limb_bleeding": GameState.medical_realism_level == MedicalModel.ELABORATE and not MedicalModel.worst(ent, true).is_empty(),
		"has_bandage": int(ent["bandages"]) > 0,
		"casualty_waiting": ent["role"] == "Medic" and not _casualty(ent).is_empty(),
		"at_casualty": ent["role"] == "Medic" and _at_casualty(ent),
		"has_rounds": int(ent["rounds"]) > 0,
		"has_ammo": float(ent["rounds"]) >= LOW_AMMO_SHARE * float(weapon["carried_rounds"]),
		"cache_has_ammo": int(squad.get("cache_rounds", 0)) > 0,
		"at_cache": pos.distance_to(squad.get("target", pos)) < 25.0,
		"enemy_visible": not visible.is_empty(),
		"in_contact": in_contact,
		"squad_covering": phase == team or not in_contact,
		"trench_waiting": not trench.is_empty(),
		"at_trench": not trench.is_empty(),
		"at_post": pos.distance_to(_flat(ent["order_target"])) <= SectorSim.ORDER_ARRIVE_RADIUS_M + 0.4
	}

func _find_cover_spot(ent: Dictionary) -> Vector2:
	if SectorSim.sector_time < _cover_spot_until:
		return _cover_spot
	_cover_spot_until = SectorSim.sector_time + 6.0
	var here := _flat(ent["pos"])
	if float(ent["cover"]) >= COVER_ENOUGH:
		_cover_spot = here
	elif float(ent["suppression"]) < 0.2 and (ent["visible"] as Array).is_empty():
		_cover_spot_until = SectorSim.sector_time + 0.5 # not needed yet, so do not search for it
		_cover_spot = Vector2.INF
	else:
		var threat := SectorSim.infantry.threat_direction(ent)
		var spot := SectorSim.terrain.find_cover(here, threat, 12.0)
		_cover_spot = spot if SectorSim.terrain.cover_at(spot, threat) >= COVER_ENOUGH else Vector2.INF
	return _cover_spot

func _casualty(ent: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var nearest := 45.0
	for mate in SectorSim.get_squad_members(ent["squad"], false):
		if mate["status"] == "down" and not bool(mate["stable"]):
			var d := _flat(mate["pos"]).distance_to(_flat(ent["pos"]))
			if d < nearest:
				nearest = d
				best = mate
	return best

func _at_casualty(ent: Dictionary) -> bool:
	var mate := _casualty(ent)
	return not mate.is_empty() and _flat(mate["pos"]).distance_to(_flat(ent["pos"])) < 1.8

# ------------------------------------------------------------------ choosing

## Most urgent first. The brain takes the first goal that has a workable plan.
static func goals_for(ent: Dictionary, f: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var order := String(ent["order"])
	if f["under_fire"]:
		out.append({"name": "SurviveSuppression", "want": {"under_fire": false}})
	if f["wounded"]:
		out.append({"name": "TreatWound", "want": {"wounded": false}})
	if f["casualty_waiting"]:
		out.append({"name": "SaveSquadmate", "want": {"casualty_waiting": false}})
	if not f["has_ammo"]:
		out.append({"name": "ResupplySquad", "want": {"has_ammo": true}})
	var on_the_move: bool = order in ["ADVANCE", "FALLBACK", "FOLLOW"] and not f["at_post"]
	if on_the_move and (f["squad_covering"] or order != "ADVANCE"):
		out.append({"name": "ExecuteOrder:" + order, "want": {"at_post": true}})
	if f["enemy_visible"]:
		out.append({"name": "EngageEnemy", "want": {"enemy_engaged": true}})
	if not f["at_post"]:
		out.append({"name": "ExecuteOrder:" + order, "want": {"at_post": true}})
	if f["trench_waiting"] and order in ["HOLD", "EXCAVATE"]:
		out.append({"name": "ExcavatePosition", "want": {"trench_waiting": false}})
	out.append({"name": "HoldSector", "want": {"watching": true}})
	return out

# ------------------------------------------------------------------ acting

func _carry_out(ent: Dictionary, action: String) -> void:
	var here: Vector3 = ent["pos"]
	var contact: bool = facts.get("in_contact", false)
	ent["rush"] = false
	ent["fire_target"] = ""
	ent["move_to"] = here
	ent["stance"] = _resting_stance(ent)
	match action:
		"SeekCover":
			ent["move_to"] = SectorSim.infantry.ground_pos(_cover_spot)
			ent["stance"] = 1
		"HugGround", "CrawlClear":
			ent["stance"] = 2
			if action == "CrawlClear":
				var away := -SectorSim.infantry.threat_direction(ent) * 8.0
				ent["move_to"] = SectorSim.infantry.ground_pos(_flat(here) + away)
		"PopSmoke":
			SectorSim.pop_smoke(ent, _flat(here) + SectorSim.infantry.threat_direction(ent) * 14.0)
			ent["stance"] = 2
		"BandageWound", "BandageInOpen":
			ent["stance"] = 2 if action == "BandageInOpen" else 1
			SectorSim.infantry.start_activity(ent, "bandage")
		"TieTourniquet":
			ent["stance"] = 2
			SectorSim.infantry.start_activity(ent, "tourniquet")
		"ReachCasualty":
			var mate := _casualty(ent)
			if not mate.is_empty():
				ent["move_to"] = mate["pos"]
				ent["stance"] = 1
		"TreatCasualty":
			var hurt := _casualty(ent)
			if not hurt.is_empty():
				ent["stance"] = 1
				SectorSim.infantry.start_activity(ent, "treat", hurt["id"])
		"ReachAmmoCache":
			ent["move_to"] = SectorSim.infantry.ground_pos(SectorSim.squads[ent["squad"]]["target"])
			ent["stance"] = 1 if contact else 0
		"RearmFromCache":
			SectorSim.infantry.start_activity(ent, "rearm")
		"FireFromCover", "FireFromOpen", "CoverBound":
			_pick_target(ent)
			if action == "FireFromOpen":
				ent["stance"] = 2 if ent["order"] != "FOLLOW" else 1
		"MoveToWaypoint", "BoundForward", "CrawlForward":
			ent["move_to"] = ent["order_target"]
			ent["stance"] = 2 if action == "CrawlForward" else 0
			ent["rush"] = contact or ent["order"] == "FOLLOW"
			_pick_target(ent, 45.0)
	if active_goal in ["HoldSector", "ExcavatePosition"]:
		_pick_target(ent)

## Men stand in a finished trench, kneel behind a hedge and lie down in the open under fire.
func _resting_stance(ent: Dictionary) -> int:
	if float(ent["cover"]) > 0.7 or (float(ent["suppression"]) < 0.05 and SectorSim.in_quiet(ent)):
		return 0
	return 2 if float(ent["cover"]) < COVER_ENOUGH and bool(facts.get("in_contact", false)) else 1

func _pick_target(ent: Dictionary, max_range: float = INF) -> void:
	if bool(SectorSim.squads[ent["squad"]].get("hold_fire", false)):
		return
	var best := max_range
	for id in ent["visible"]:
		var foe: Dictionary = SectorSim.entities.get(id, {})
		if foe.is_empty() or foe["status"] != "ok":
			continue
		var d := (foe["pos"] as Vector3).distance_to(ent["pos"])
		if d < best:
			best = d
			ent["fire_target"] = id

static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)

# ------------------------------------------------------------------ F3 inspector (D19)

func get_debug_summary() -> String:
	var ent: Dictionary = SectorSim.entities.get(entity_id, {})
	if ent.is_empty():
		return "[%s] no record" % entity_id
	var ctrl := String(ent["controller"])
	if ctrl == "AI" and float(ent["handoff_grace_sec"]) > 0.0:
		ctrl = "AI, grace %.1fs" % float(ent["handoff_grace_sec"])
	var job: Dictionary = ent.get("job", {})
	return "[%s | %s] Order: %s%s | Goal: %s\n  Plan: %s (cost %.0f) | Blocked: %s\n  hp %d  supp %.2f  cover %.2f  rounds %d" % [
		ent["display_name"], ctrl, ent["order"], "" if job.is_empty() else " | Job: %s %s" % [job["do"], job.get("at", "")], active_goal,
		" -> ".join(active_plan) if not active_plan.is_empty() else "none", plan_cost if plan_cost < 1000.0 else 0.0,
		"none" if blocked_preconditions.is_empty() else ", ".join(blocked_preconditions),
		int(ent["health"]), float(ent["suppression"]), float(ent["cover"]), int(ent["rounds"])
	]
