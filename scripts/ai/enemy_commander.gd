class_name EnemyCommander
extends RefCounted
## Runs the enemy side the way the player runs his: orders squads and mortars from delayed reports
## only (D12). It never reads friendly records. Terrain is fair game, since both sides own a map.

enum Phase { DEFEND, PROBE, ASSAULT, EXPLOIT, REGROUP }

const PHASE_NAMES: Array[String] = ["Defend", "Probe", "Assault", "Exploit", "Regroup"]
# assumption: tempo of the enemy's plan, set by play-testing in simulated wars
const FIRST_PROBE_SEC: float = 100.0
const MORTAR_EVERY_SEC: float = 80.0
const RIDGE_NORTH: Vector2 = Vector2(323.0, -60.0)
const RIDGE_SOUTH: Vector2 = Vector2(324.0, 44.0)

var phase: Phase = Phase.DEFEND
var phase_since: float = 0.0
var assault_strength: int = 0
var probes_done: int = 0
var _next_move: float = FIRST_PROBE_SEC
var _next_mortar: float = 45.0
var _accum: float = 0.0

func tick(dt: float) -> void:
	_accum += dt
	if _accum < 3.0:
		return
	_accum = 0.0
	_mortars()
	var now := SectorSim.sector_time
	var strength := _strength("east_1") + _strength("east_2")
	match phase:
		Phase.DEFEND:
			if _threat_near(SectorLayout.VILLAGE, 110.0):
				return # stay and fight for the village
			if now >= _next_move and strength >= 6:
				if probes_done == 0 or (probes_done < 3 and strength < 10):
					_enter(Phase.PROBE)
					_order("east_2", "ADVANCE", Vector2(441.0, 74.0) if probes_done % 2 == 0 else Vector2(440.0, -96.0))
				else:
					assault_strength = strength
					_enter(Phase.ASSAULT)
					_order("east_1", "ADVANCE", Vector2(440.0, -100.0))
					_order("east_2", "ADVANCE", Vector2(441.0, 74.0))
		Phase.PROBE:
			var lost := _strength("east_2") <= 3
			if lost or now - phase_since > 150.0:
				probes_done += 1
				_order("east_2", "FALLBACK", SectorLayout.EAST_2_START)
				_rest(80.0 if not lost else 130.0)
		Phase.ASSAULT:
			if strength <= maxi(4, int(assault_strength * 0.5)):
				_pull_back(150.0)
			elif now - phase_since > 95.0:
				_order_once("east_1", "ADVANCE", RIDGE_NORTH)
				_order_once("east_2", "ADVANCE", RIDGE_SOUTH)
				if now - phase_since > 330.0 and not _threat_near(Vector2(323.0, 0.0), 120.0):
					_enter(Phase.EXPLOIT)
				elif now - phase_since > 420.0:
					_pull_back(120.0)
		Phase.EXPLOIT:
			if strength <= 4:
				_pull_back(180.0)
			elif now - phase_since < 90.0:
				_order_once("east_1", "ADVANCE", SectorLayout.FORWARD_DEPOT)
				_order_once("east_2", "ADVANCE", SectorLayout.FORWARD_DEPOT + Vector2(0.0, 30.0))
			else:
				_order_once("east_1", "ADVANCE", SectorLayout.HQ + Vector2(18.0, -6.0))
				_order_once("east_2", "ADVANCE", SectorLayout.HQ + Vector2(18.0, 14.0))
		Phase.REGROUP:
			if now >= _next_move:
				_enter(Phase.DEFEND)

func _enter(p: Phase) -> void:
	phase = p
	phase_since = SectorSim.sector_time

func _rest(seconds: float) -> void:
	_next_move = SectorSim.sector_time + seconds
	_enter(Phase.REGROUP)

func _pull_back(rest_sec: float) -> void:
	_order("east_1", "FALLBACK", SectorLayout.EAST_1_START)
	_order("east_2", "FALLBACK", SectorLayout.EAST_2_START)
	_rest(rest_sec)

func _order(squad_id: String, order: String, target: Vector2) -> void:
	SectorSim.issue_squad_order(squad_id, order, target)

func _order_once(squad_id: String, order: String, target: Vector2) -> void:
	var pending := SectorSim.get_pending_order(squad_id)
	var current: Vector2 = pending["target"] if not pending.is_empty() else SectorSim.squads[squad_id]["target"]
	if current.distance_to(target) > 1.0:
		_order(squad_id, order, target)

## Strength from the squad's last delivered status report.
func _strength(squad_id: String) -> int:
	return int(SectorSim.squad_reports.get(squad_id, {}).get("strength", InfantrySim.SQUAD_SIZE))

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
	for squad_id in ["east_1", "east_2"]:
		var rep: Dictionary = SectorSim.squad_reports.get(squad_id, {})
		if not rep.is_empty() and (rep["pos"] as Vector2).distance_to(p) < 55.0:
			return true
	return false
