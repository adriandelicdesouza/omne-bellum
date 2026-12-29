extends Node
## Owns every soldier's brain and the enemy commander, and runs them on the simulation clock (D3, D10).

const THINK_SEC: float = 0.9
const MAX_THINKS_PER_TICK: int = 4 # keeps a frame short when a whole squad reacts at once
const REQUEST_COOLDOWN_SEC: float = 110.0

var enabled: bool = true
var brains: Dictionary = {}
var enemy_commander := EnemyCommander.new()
var acting_commander := ActingCommander.new()
var _request_ready_at: Dictionary = {}
var _follow_accum: float = 0.0

func _ready() -> void:
	SectorSim.sim_stepped.connect(tick)
	SectorSim.sector_reset.connect(reset)

func reset() -> void:
	brains.clear()
	enemy_commander = EnemyCommander.new()
	acting_commander = ActingCommander.new()
	_request_ready_at.clear()

func brain(id: String) -> GoapAgent:
	if not brains.has(id):
		var b := GoapAgent.new(id)
		b.think_timer = fmod(brains.size() * 0.137, THINK_SEC)
		brains[id] = b
	return brains[id]

func tick(dt: float) -> void:
	if not enabled:
		return
	enemy_commander.tick(dt)
	acting_commander.tick()
	_follow_accum += dt
	if _follow_accum > 1.0:
		_follow_accum = 0.0
		for squad in SectorSim.squads.values():
			if squad["order"] == "FOLLOW":
				SectorSim.update_follow(squad)
	var thinks_left := MAX_THINKS_PER_TICK if dt < 0.5 else 1000
	for ent in SectorSim.entities.values():
		if ent.get("kind") != "infantry" or ent["id"] == "hq_commander" or ent["status"] == "dead":
			continue
		var b := brain(ent["id"])
		b.think_timer -= dt
		# A man who has just come under fire reacts at once.
		var shaken: bool = float(ent["suppression"]) >= SectorSim.SUPPRESSED_THRESHOLD and not bool(b.facts.get("under_fire", false))
		if thinks_left > 0 and (b.think_timer <= 0.0 or shaken):
			thinks_left -= 1
			b.think_timer = THINK_SEC
			b.think()
	_consider_requests()

## Squad leaders call for help when they are pinned or nearly gone.
func _consider_requests() -> void:
	for squad in SectorSim.squads.values():
		if squad["faction"] != "friendly" or not Formations.is_line(squad) or SectorSim.sector_time < float(_request_ready_at.get(squad["id"], 20.0)):
			continue
		var members := SectorSim.get_squad_members(squad["id"])
		if members.is_empty():
			continue
		var pinned := 0
		for ent in members:
			if float(ent["suppression"]) >= SectorSim.SUPPRESSED_THRESHOLD:
				pinned += 1
		var center := SectorSim.squad_center(squad["id"])
		if members.size() <= 2 and squad["order"] != "FALLBACK":
			_request_ready_at[squad["id"]] = SectorSim.sector_time + REQUEST_COOLDOWN_SEC
			SectorSim.post_support_request(squad["id"], "fallback", Vector2(maxf(center.x - 80.0, 60.0), center.y),
				"Only %d of us left. Permission to pull back?" % members.size())
		elif pinned >= 2:
			var seen := _threat_seen_by(members)
			if seen == Vector2.INF:
				continue
			_request_ready_at[squad["id"]] = SectorSim.sector_time + REQUEST_COOLDOWN_SEC
			SectorSim.post_support_request(squad["id"], "fire", seen,
				"Pinned down, enemy at %s. Requesting artillery." % SectorLayout.grid_ref(seen))

func _threat_seen_by(members: Array[Dictionary]) -> Vector2:
	var sum := Vector2.ZERO
	var n := 0
	for ent in members:
		for id in ent["visible"]:
			var foe: Dictionary = SectorSim.entities.get(id, {})
			if not foe.is_empty():
				sum += Vector2(foe["pos"].x, foe["pos"].z)
				n += 1
	if n == 0 or (sum / n).distance_to(Vector2(members[0]["pos"].x, members[0]["pos"].z)) < 60.0:
		return Vector2.INF # nothing to aim at, or too close to our own men
	return sum / n

func get_summaries(limit: int = 9) -> PackedStringArray:
	var out: PackedStringArray = ["Enemy commander: %s (probes %d)" % [EnemyCommander.PHASE_NAMES[enemy_commander.phase], enemy_commander.probes_done]]
	var me: Vector3 = SectorSim.get_entity(SectorSim.possessed_entity_id).get("pos", Vector3.ZERO)
	var ids := brains.keys()
	ids.sort_custom(func(a: String, b: String) -> bool:
		return SectorSim.entities[a]["pos"].distance_squared_to(me) < SectorSim.entities[b]["pos"].distance_squared_to(me))
	for id in ids:
		if out.size() > limit:
			break
		if SectorSim.entities[id]["status"] != "dead":
			out.append(brains[id].get_debug_summary())
	return out
