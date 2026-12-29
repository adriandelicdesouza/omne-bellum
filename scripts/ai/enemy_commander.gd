class_name EnemyCommander
extends RefCounted
## Runs the enemy side the way the player runs his: orders squads and mortars from delayed reports
## only (D12). It never reads friendly records. Terrain is fair game, since both sides own a map.

enum Phase { DEFEND, PROBE, ASSAULT, EXPLOIT, REGROUP }

const PHASE_NAMES: Array[String] = ["Defend", "Probe", "Assault", "Exploit", "Regroup"]
# assumption: tempo of the enemy's plan, set by play-testing in simulated wars
const FIRST_PROBE_SEC: float = 100.0
const MORTAR_EVERY_SEC: float = 80.0

var phase: Phase = Phase.DEFEND
var phase_since: float = 0.0
var assault_strength: int = 0
var probes_done: int = 0
var _next_move: float = FIRST_PROBE_SEC
var _next_mortar: float = 45.0
var _accum: float = 0.0
var temper: Dictionary = {} # one of EnemyForce.TEMPERS; empty in wars begun with two squads a side
var _temper_name: String = ""
var _scout: String = ""
var _aim: Vector2 = Vector2.INF # where the attack is meant to end up
var _bend: float = 0.0 # how far off the straight way it goes round

## The plan is stored with the sector, so it survives saves and moving headquarters. A sector that has
## been fought over for hours opens with the same breathing space as a new one.
func _init() -> void:
	var plan: Dictionary = SectorSim.enemy_plan
	var now := SectorSim.sector_time
	phase = plan.get("phase", Phase.DEFEND)
	phase_since = plan.get("since", now)
	assault_strength = plan.get("strength", 0)
	probes_done = plan.get("probes", 0)
	_next_move = plan.get("next_move", now + FIRST_PROBE_SEC)
	_next_mortar = plan.get("next_mortar", now + 45.0)
	_temper_name = plan.get("temper", "")
	temper = EnemyForce.TEMPERS.get(_temper_name, {})
	_scout = plan.get("scout", "")
	_aim = plan.get("aim", Vector2.INF)
	_bend = plan.get("bend", 0.0)

func _remember() -> void:
	SectorSim.enemy_plan = {"phase": phase, "since": phase_since, "strength": assault_strength, "probes": probes_done, "next_move": _next_move, "next_mortar": _next_mortar}
	if not temper.is_empty():
		SectorSim.enemy_plan.merge({"temper": _temper_name, "scout": _scout, "aim": _aim, "bend": _bend})

func tick(dt: float) -> void:
	_accum += dt
	if _accum < 3.0:
		return
	_accum = 0.0
	_decide()
	_remember()

func _decide() -> void:
	var now := SectorSim.sector_time
	if now < SectorSim.quiet_until and not _threat_near(SectorLayout.VILLAGE, 160.0):
		_next_move = maxf(_next_move, SectorSim.quiet_until)
		return # the build-up, unless we come for him first
	_mortars()
	var mine := SectorSim.squad_ids("enemy")
	if mine.is_empty():
		return
	if not temper.is_empty():
		_decide_freely(mine)
		return
	# Every figure below was set for two squads and grows with the army he has
	var n := maxi(1, mine.size())
	var scout: String = mine[mini(1, n - 1)]
	var strength := 0
	for id in mine:
		strength += _strength(id)
	match phase:
		Phase.DEFEND:
			if _threat_near(SectorLayout.VILLAGE, 110.0):
				return # stay and fight for the village
			# an army running out of men waits until both squads are full
			var short: bool = SectorSim.theatre != null and SectorSim.theatre.saves_men("enemy")
			if now >= _next_move and strength >= (6 * n if short else 3 * n):
				# D8: an army that masses attacks early; one that doesn't keeps feeling its way forward
				var patience := clampi(roundi(3.0 / maxf(0.2, EraLoader.massing_factor())), 2, 9)
				if probes_done == 0 or (probes_done < patience and strength < (5 * n if patience <= 3 else 6 * n)):
					_enter(Phase.PROBE)
					_order(scout, "ADVANCE", SectorLayout.MID_SOUTH if probes_done % 2 == 0 else SectorLayout.MID_NORTH + Vector2(0.0, 4.0))
				else:
					assault_strength = strength
					_enter(Phase.ASSAULT)
					_advance(mine, SectorLayout.MID_NORTH, SectorLayout.MID_SOUTH)
		Phase.PROBE:
			var lost := _strength(scout) <= 3
			if lost or now - phase_since > 150.0:
				probes_done += 1
				_order(scout, "FALLBACK", SectorSim.line_post("enemy", mini(1, n - 1)))
				_rest(80.0 if not lost else 130.0)
		Phase.ASSAULT:
			if strength <= maxi(2 * n, int(assault_strength * 0.5)):
				_pull_back(150.0)
			elif now - phase_since > 95.0:
				_advance(mine, SectorLayout.ALPHA_START + Vector2(0.0, -14.0), SectorLayout.BRAVO_START + Vector2(0.0, -2.0))
				if now - phase_since > 330.0 and not _threat_near((SectorLayout.ALPHA_START + SectorLayout.BRAVO_START) * 0.5, 120.0):
					_enter(Phase.EXPLOIT)
				elif now - phase_since > 420.0:
					_pull_back(120.0)
		Phase.EXPLOIT:
			if strength <= 2 * n:
				_pull_back(180.0)
			elif now - phase_since < 90.0:
				_advance(mine, SectorLayout.FORWARD_DEPOT, SectorLayout.FORWARD_DEPOT + Vector2(0.0, 30.0))
			else:
				_advance(mine, SectorLayout.HQ + Vector2(18.0, -6.0), SectorLayout.HQ + Vector2(18.0, 14.0))
		Phase.REGROUP:
			if now >= _next_move:
				_enter(Phase.DEFEND)

## An enemy drawn by lot. He knows the ground and his own men, and of us only what his men have reported.
## What he does next depends on his temper and on chance, so no two wars go by the same timetable.
func _decide_freely(mine: Array[String]) -> void:
	var now := SectorSim.sector_time
	var strength := 0
	var full := 0
	for id in mine:
		strength += _strength(id)
		full += _full(id)
	var share := strength / maxf(1.0, float(full))
	match phase:
		Phase.DEFEND:
			if now < _next_move or _threat_near(SectorLayout.VILLAGE, 110.0):
				return
			var short: bool = SectorSim.theatre != null and SectorSim.theatre.saves_men("enemy")
			if share < (0.95 if short else 0.45):
				_next_move = now + _pause(40.0)
				return
			if _dice().randf() < float(temper["shifts"]):
				_shift(mine)
			_scout = mine[_dice().randi() % mine.size()]
			var ready := strength >= 6 and share * 6.0 >= float(temper["nerve"])
			if ready and probes_done >= int(temper["feelers"]) and mine.size() > 1:
				_plan_attack()
				assault_strength = strength
				_enter(Phase.ASSAULT)
				_advance(mine, _stage(-1.0), _stage(1.0))
				return
			_enter(Phase.PROBE)
			_order(_scout, "ADVANCE", _raid_spot() if _dice().randf() < float(temper["raids"]) and _strength(_scout) >= 4 else _look_spot())
		Phase.PROBE:
			var gone := not mine.has(_scout)
			var hurt := gone or _strength(_scout) <= _full(_scout) / 2
			if hurt or now - phase_since > 190.0:
				probes_done += 1
				if not gone:
					_order(_scout, "FALLBACK", SectorSim.enemy_home(_scout, mine.find(_scout)))
				_rest(_pause(130.0 if hurt else 80.0))
		Phase.ASSAULT:
			if share <= 0.4 or strength <= int(assault_strength * 0.5):
				_pull_back(_pause(150.0))
			elif now - phase_since > 95.0:
				_advance(mine, _aim + Vector2(0.0, -30.0), _aim + Vector2(0.0, 30.0))
				if now - phase_since > 300.0 and not _threat_near(_aim, 120.0):
					_enter(Phase.EXPLOIT)
				elif now - phase_since > 460.0:
					_pull_back(_pause(120.0))
		Phase.EXPLOIT:
			if share <= 0.35:
				_pull_back(_pause(180.0))
			elif now - phase_since < 90.0:
				_advance(mine, SectorLayout.FORWARD_DEPOT, SectorLayout.FORWARD_DEPOT + Vector2(0.0, 30.0))
			else:
				_advance(mine, SectorLayout.HQ + Vector2(18.0, -6.0), SectorLayout.HQ + Vector2(18.0, 14.0))
		Phase.REGROUP:
			if now >= _next_move:
				_enter(Phase.DEFEND)

func _dice() -> RandomNumberGenerator:
	return SectorSim.infantry.rng

func _pause(seconds: float) -> float:
	return seconds * float(temper["pace"]) * _dice().randf_range(0.5, 1.8)

## Somewhere out in front that he would like to know more about.
func _look_spot() -> Vector2:
	var near := [SectorLayout.MID_NORTH, SectorLayout.MID_SOUTH, SectorLayout.ALPHA_START, SectorLayout.BRAVO_START]
	return (near[_dice().randi() % near.size()] as Vector2) + Vector2(_dice().randf_range(0.0, 50.0), _dice().randf_range(-110.0, 110.0))

## Behind the place where a line would be, where the lorries go.
func _raid_spot() -> Vector2:
	return SectorLayout.FORWARD_DEPOT.lerp(SectorLayout.HQ, _dice().randf_range(0.0, 0.55)) + Vector2(0.0, _dice().randf_range(-60.0, 60.0))

## He goes for where we were last seen in numbers. If nobody has seen us, he goes for the road.
func _plan_attack() -> void:
	var best := 0
	_aim = SectorLayout.FORWARD_DEPOT + Vector2(20.0, 0.0)
	for rep in SectorSim.enemy_perceived_contacts.values():
		var at := Vector2(rep["reported_pos"].x, rep["reported_pos"].z)
		var near := 0
		for other in SectorSim.enemy_perceived_contacts.values():
			near += int(at.distance_to(Vector2(other["reported_pos"].x, other["reported_pos"].z)) < 60.0)
		if near > best:
			best = near
			_aim = at
	_bend = _dice().randf_range(-130.0, 130.0)

func _stage(side: float) -> Vector2:
	return ((SectorLayout.MID_NORTH + SectorLayout.MID_SOUTH) * 0.5) + Vector2(30.0, _bend + 45.0 * side)

## One group moves to another place, so an old sighting of it is worth less than it looks.
func _shift(mine: Array[String]) -> void:
	var id: String = mine[_dice().randi() % mine.size()]
	SectorSim.squads[id]["home"] = EnemyForce.home(_dice(), EnemyForce.homes_of(SectorSim.squads))
	_order(id, "HOLD", SectorSim.squads[id]["home"])

func _full(squad_id: String) -> int:
	return Formations.full_strength(SectorSim.squads[squad_id])

func _enter(p: Phase) -> void:
	phase = p
	phase_since = SectorSim.sector_time

func _rest(seconds: float) -> void:
	_next_move = SectorSim.sector_time + seconds
	_enter(Phase.REGROUP)

func _pull_back(rest_sec: float) -> void:
	var mine := SectorSim.squad_ids("enemy")
	for i in range(mine.size()):
		_order(mine[i], "FALLBACK", SectorSim.enemy_home(mine[i], i))
	_rest(rest_sec)

## Two columns, however many squads there are: the first two lead and the others follow outside them.
func _advance(mine: Array[String], north: Vector2, south: Vector2) -> void:
	for i in range(mine.size()):
		var out := 24.0 * (i / 2)
		_order_once(mine[i], "ADVANCE", (north + Vector2(out * 0.6, -out)) if i % 2 == 0 else (south + Vector2(out * 0.6, out)))

func _order(squad_id: String, order: String, target: Vector2) -> void:
	SectorSim.issue_squad_order(squad_id, order, target)

func _order_once(squad_id: String, order: String, target: Vector2) -> void:
	var pending := SectorSim.get_pending_order(squad_id)
	var current: Vector2 = pending["target"] if not pending.is_empty() else SectorSim.squads[squad_id]["target"]
	if current.distance_to(target) > 1.0:
		_order(squad_id, order, target)

## Strength from the squad's last delivered status report.
func _strength(squad_id: String) -> int:
	return int(SectorSim.squad_reports.get(squad_id, {}).get("strength", _full(squad_id)))

func _threat_near(p: Vector2, radius: float) -> bool:
	for rep in SectorSim.enemy_perceived_contacts.values():
		if Vector2(rep["reported_pos"].x, rep["reported_pos"].z).distance_to(p) < radius and _age_sec(rep) < 90.0:
			return true
	return false

func _age_sec(rep: Dictionary) -> float:
	return (GameState.sim_seconds - float(rep["observed_sim_sec"])) / GameState.CLOCK_SEC_PER_SECTOR_SEC

func _mortars() -> void:
	if SectorSim.sector_time < _next_mortar or SectorSim.enemy_mortar_bombs <= 0:
		return
	var best := Vector2.ZERO
	var best_count := 0
	var fresh: Array[Vector2] = []
	for rep in SectorSim.enemy_perceived_contacts.values():
		if _age_sec(rep) < 60.0:
			fresh.append(Vector2(rep["reported_pos"].x, rep["reported_pos"].z))
	for p in fresh:
		var near := 0
		for q in fresh:
			if p.distance_to(q) < 25.0:
				near += 1
		if near > best_count and not _own_men_near(p):
			best_count = near
			best = p
	if best_count == 0:
		return
	_next_mortar = SectorSim.sector_time + MORTAR_EVERY_SEC
	SectorSim.order_mortar_mission(best, 4 if phase == Phase.ASSAULT else 2)

func _own_men_near(p: Vector2) -> bool:
	for squad_id in SectorSim.squad_ids("enemy"):
		var rep: Dictionary = SectorSim.squad_reports.get(squad_id, {})
		if not rep.is_empty() and (rep["pos"] as Vector2).distance_to(p) < 55.0:
			return true
	return false
