class_name InfantrySim
extends RefCounted
## Infantry on both sides: movement, spotting, fire, wounds, ammunition and replacements (D3, D10-D12).
## Friend and enemy run through exactly the same code. SectorSim owns the records; this class only
## steps them. AI brains choose what to do by writing `move_to`, `fire_target` and `stance`.

const BODY_CENTER_M: float = 0.9
# assumption: every speed and time below is a gameplay tuning value with no cited source yet
const RUN_MPS: float = 3.6 # assumption: short rush with rifle and kit
const CROUCH_MPS: float = 1.6
const CRAWL_MPS: float = 0.7
const HEDGE_SPEED: float = 0.4 # pushing through a bocage hedge
const BLEED_OUT_SEC: float = 150.0
const BANDAGE_SEC: float = 5.0
const TREAT_SEC: float = 8.0
const REARM_SEC: float = 5.0
const CACHE_CRATE_ROUNDS: int = 260 # assumption: rounds a squad draws from one ammo crate
const CACHE_RUNNER_SEC: float = 40.0
const REPLACEMENT_SEC: float = 150.0
const STATUS_REPORT_SEC: float = 15.0
const SQUAD_SIZE: int = 6
const SETTLED_SEC: float = 90.0 # assumption: time to scrape a hole and clear a loophole behind cover
const SETTLED_SHARE: float = 0.25 # assumption: share of what still shows that this hides, set by simulated attacks
const SETTLED_MOST: float = 0.7 # above this men stand up to fire, as in a trench (GoapAgent)
const START_MORALE: float = 0.75 # assumption: at this level a man fights exactly as the base numbers say

const NAMES: Array[String] = [
	"Hale", "Whitlock", "Danvers", "Moss", "Pryor", "Tully", "Aldous", "Reeve", "Garrick", "Fenn",
	"Ostler", "Brandt", "Colby", "Ives", "Marlow", "Stroud", "Kemble", "Voss", "Harker", "Lyle",
	"Penrose", "Quill", "Sayer", "Thorne", "Unwin", "Wick", "Yardley", "Arden", "Boyle", "Crane"
]

const BLANK_SOLDIER: Dictionary = {
	"controller": "AI", "handoff_grace_sec": 0.0, "status": "ok", "health": 100.0, "bleed_sec": 0.0, "bandages": 2,
	"suppression": 0.0, "fatigue": 0.1, "morale": START_MORALE, "stance": 1, "cover": 0.0, "moving": false,
	"weapon": "bolt_rifle", "mag": 5, "rounds": 60, "cooldown": 1.0, "last_shot_sec": -999.0, "visible": [],
	"spot_timer": 0.5, "fire_target": "", "activity": {}, "kills": 0, "order": "HOLD", "yaw_rad": 0.0,
	"wounds": [], "stable": false, "evac_sec": 0.0, "weary": 0.0, "joined_sec": 7.0 * 3600.0, "saved": 0, "medals": [], "carrying": "",
	"still_sec": SETTLED_SEC # men who begin a battle in a position have prepared it
}

var sim: Node
var rng := RandomNumberGenerator.new()
var projectiles: Array[Dictionary] = []
var _carried_off: Array[Dictionary] = []
var _name_index: int = 0
var _pending_cache: Array[Dictionary] = []
var _supply_accum: float = 0.0
var _status_accum: float = STATUS_REPORT_SEC
var _replacement_accum: Dictionary = {"friendly": 0.0, "enemy": 0.0}
var aid_station: Array[Dictionary] = [] # men carried to the rear: {"man": record, "back_at": campaign clock}

func _init(owner_sim: Node) -> void:
	sim = owner_sim
	rng.seed = 1944

func capture() -> Dictionary:
	return {
		"rng_state": rng.state, "name_index": _name_index, "pending_cache": _pending_cache.duplicate(true),
		"supply_accum": _supply_accum, "status_accum": _status_accum, "replacement_accum": _replacement_accum.duplicate(),
		"aid_station": aid_station.duplicate(true)
	}

func restore(d: Dictionary) -> void:
	rng.state = d.get("rng_state", rng.state)
	_name_index = d.get("name_index", 0)
	_pending_cache.assign(d.get("pending_cache", []))
	_supply_accum = d.get("supply_accum", 0.0)
	_status_accum = d.get("status_accum", STATUS_REPORT_SEC)
	_replacement_accum = d.get("replacement_accum", {"friendly": 0.0, "enemy": 0.0}).duplicate()
	aid_station.assign((d.get("aid_station", []) as Array).duplicate(true))

# ------------------------------------------------------------------ records

## Fields added after a save was written get the value a fresh soldier has (D20).
func fill_defaults(ent: Dictionary) -> void:
	ent.merge(BLANK_SOLDIER.duplicate(true), false)
	if not ent.has("order_target"):
		ent["order_target"] = ent["pos"]

func make_soldier(id: String, squad_id: String, faction: String, role: String, label: String, p: Vector2) -> Dictionary:
	var weapon_id := EraLoader.weapon_for(faction, role)
	var weapon := CombatModel.weapon(weapon_id, EraLoader.active_era)
	var pos := ground_pos(p)
	_name_index += 1
	return {
		"id": id, "display_name": label, "person": NAMES[_name_index % NAMES.size()], "role": role,
		"kind": "infantry", "faction": faction, "squad": squad_id,
		"pos": pos, "yaw_rad": -PI * 0.5 if faction == "friendly" else PI * 0.5,
		"controller": "AI", "handoff_grace_sec": 0.0,
		"status": "ok", "health": 100.0, "bleed_sec": 0.0, "bandages": 2,
		"suppression": 0.0, "fatigue": 0.1, "morale": START_MORALE, "stance": 1, "cover": 0.0, "moving": false,
		"weapon": weapon_id, "mag": int(weapon["magazine_rounds"]), "rounds": int(weapon["carried_rounds"]),
		"cooldown": rng.randf_range(0.5, 3.0), "last_shot_sec": -999.0,
		"visible": [], "spot_timer": rng.randf(), "fire_target": "", "activity": {},
		"kills": 0, "order": "HOLD", "order_target": pos,
		"wounds": [], "stable": false, "evac_sec": 0.0, "weary": 0.0, "joined_sec": GameState.sim_seconds, "saved": 0, "medals": [], "carrying": "", "still_sec": SETTLED_SEC
	}

func ground_pos(p: Vector2) -> Vector3:
	return Vector3(p.x, sim.terrain.height_at(p.x, p.y) + BODY_CENTER_M, p.y)

func eye_pos(ent: Dictionary) -> Vector3:
	return (ent["pos"] as Vector3) + Vector3(0.0, [0.75, 0.2, -0.5][int(ent.get("stance", 1))], 0.0)

func is_fit(ent: Dictionary) -> bool:
	return ent.get("kind") == "infantry" and ent.get("status", "ok") == "ok"

## Commander sitting in the dugout is out of the fight: he neither spots nor gets spotted.
func in_dugout(ent: Dictionary) -> bool:
	var pos: Vector3 = ent["pos"]
	return absf(pos.x) < 5.2 and absf(pos.z) < 4.2

# ------------------------------------------------------------------ stepping

func tick_orders_and_movement(dt: float) -> void:
	for ent in sim.entities.values():
		if ent.get("kind") != "infantry":
			continue
		_tick_activity(ent, dt)
		if ent["status"] == "ok" and MedicalModel.bleed(ent, dt, GameState.medical_realism_level):
			_go_down(ent, false)
			continue
		if ent["status"] == "down":
			if bool(ent["stable"]): # a medic has him; he waits for the stretcher
				ent["evac_sec"] = float(ent["evac_sec"]) - dt
				if float(ent["evac_sec"]) <= 0.0:
					_carried_off.append(ent)
				continue
			ent["bleed_sec"] = float(ent["bleed_sec"]) - dt
			if float(ent["bleed_sec"]) <= 0.0:
				_die(ent, "bled out before a medic reached him")
			continue
		if ent["controller"] != "AI" or ent["status"] != "ok":
			continue
		ent["moving"] = false
		# The Commander's empty body stays exactly where the player left it (D3).
		if ent["id"] == "hq_commander" or float(ent["handoff_grace_sec"]) > 0.0 or not (ent["activity"] as Dictionary).is_empty():
			continue
		_move_ai(ent, dt)
	for ent in _carried_off:
		_evacuate(ent)
	_carried_off.clear()

func _move_ai(ent: Dictionary, dt: float) -> void:
	var has_intent: bool = ent.has("move_to")
	var pinned: bool = float(ent["suppression"]) >= sim.SUPPRESSED_THRESHOLD
	if pinned and not has_intent:
		return
	var goal: Vector3 = ent["move_to"] if has_intent else ent["order_target"]
	var speed: float = sim.INFANTRY_SPEED_MPS
	if has_intent:
		match int(ent["stance"]):
			0: speed = RUN_MPS if bool(ent.get("rush", false)) else sim.INFANTRY_SPEED_MPS
			1: speed = CROUCH_MPS
			2: speed = CRAWL_MPS
	if pinned:
		speed = CRAWL_MPS
	speed *= 1.0 - 0.8 * maxf(0.0, float(ent["fatigue"]) - 0.5)
	if not String(ent.get("carrying", "")).is_empty():
		speed *= SupplySim.CARRY_SPEED
	speed *= MedicalModel.speed_factor(ent) * SeasonModel.going(GameState.sim_seconds)

	var pos: Vector3 = ent["pos"]
	var p := Vector2(pos.x, pos.z)
	var target := Vector2(goal.x, goal.z)
	if p.distance_to(target) <= sim.ORDER_ARRIVE_RADIUS_M:
		return
	var budget := dt
	var heading := Vector2.ZERO
	while budget > 0.0001:
		var left := p.distance_to(target)
		if left < 0.001:
			break
		var dir := _steer(p, (target - p) / left)
		if dir == Vector2.ZERO:
			break
		var here: float = speed * sim.terrain.speed_at(p)
		var stride := minf(minf(left, 2.0), here * budget)
		p += dir * stride
		budget -= stride / here
		heading = dir
	if heading == Vector2.ZERO:
		return
	ent["pos"] = ground_pos(p)
	ent["yaw_rad"] = sim.yaw_from_direction(Vector3(heading.x, 0.0, heading.y))
	ent["moving"] = true
	ent["fatigue"] = minf(1.0, float(ent["fatigue"]) + dt * 0.0006)

## Heads for the goal and slides around buildings.
func _steer(p: Vector2, wanted: Vector2) -> Vector2:
	for turn in [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, 2.3, -2.3]:
		var dir := wanted.rotated(turn)
		var probe := p + dir * 2.2
		if sim.terrain.obstacle_at(probe.x, probe.y) != SectorTerrain.Obstacle.BUILDING:
			return dir
	return wanted

func tick_cover_and_spotting(dt: float) -> void:
	var visibility := EraLoader.sight(GameState.sim_seconds)
	for ent in sim.entities.values():
		if not is_fit(ent):
			continue
		ent["spot_timer"] = float(ent["spot_timer"]) - dt
		if float(ent["spot_timer"]) > 0.0:
			continue
		ent["spot_timer"] = 1.0
		var pos: Vector3 = ent["pos"]
		ent["cover"] = settled_cover(ent, sim.terrain.cover_at(Vector2(pos.x, pos.z), threat_direction(ent)))
		if ent["moving"] or float(ent["suppression"]) > 0.1:
			ent["fatigue"] = clampf(float(ent["fatigue"]) + 0.0003, 0.0, 1.0)
		else:
			ent["fatigue"] = maxf(float(ent["weary"]), float(ent["fatigue"]) - 0.0004)
		ent["visible"] = _look(ent, visibility)

## Men who have stayed behind cover for a while have improved it. Called once a second for each man, on
## both sides alike, so an attacker needs shells, smoke or numbers and not only courage.
static func settled_cover(ent: Dictionary, cover: float) -> float:
	ent["still_sec"] = 0.0 if ent["moving"] else minf(SETTLED_SEC, float(ent["still_sec"]) + 1.0)
	if cover <= 0.0 or float(ent["still_sec"]) < SETTLED_SEC:
		return cover
	return maxf(cover, minf(SETTLED_MOST, cover + (1.0 - cover) * SETTLED_SHARE))

func _look(ent: Dictionary, visibility: float) -> Array:
	var seen: Array = []
	if in_dugout(ent):
		return seen
	var eye := eye_pos(ent)
	for other in sim.entities.values():
		if not is_fit(other) or other["faction"] == ent["faction"] or in_dugout(other):
			continue
		var dist := (other["pos"] as Vector3).distance_to(ent["pos"])
		var fired: bool = sim.sector_time - float(other["last_shot_sec"]) < 4.0
		var limit := CombatModel.detection_range(int(other["stance"]), float(other["cover"]), bool(other["moving"]), fired, visibility)
		if sim.terrain.netted(Vector2(other["pos"].x, other["pos"].z)):
			limit *= Fieldworks.NET_DETECTION
		if dist > limit or not sim.terrain.has_line_of_sight(eye, eye_pos(other), sim.smokes):
			continue
		seen.append(other["id"])
		sim.report_contact(ent, other)
	return seen

## Direction the soldier expects fire from: his nearest visible enemy, otherwise his squad's front.
func threat_direction(ent: Dictionary) -> Vector2:
	var pos: Vector3 = ent["pos"]
	var best := INF
	var out := Vector2.ZERO
	for id in ent["visible"]:
		var other: Dictionary = sim.entities.get(id, {})
		if other.is_empty():
			continue
		var off := Vector2(other["pos"].x - pos.x, other["pos"].z - pos.z)
		if off.length() < best and off.length() > 0.1:
			best = off.length()
			out = off.normalized()
	if out != Vector2.ZERO:
		return out
	var squad: Dictionary = sim.squads.get(ent.get("squad", ""), {})
	return squad.get("facing", Vector2.RIGHT if ent["faction"] == "friendly" else Vector2.LEFT)

# ------------------------------------------------------------------ fire

func tick_fire(dt: float) -> void:
	for ent in sim.entities.values():
		if not is_fit(ent):
			continue
		ent["cooldown"] = maxf(0.0, float(ent["cooldown"]) - dt)
		if ent["controller"] != "AI" or float(ent["handoff_grace_sec"]) > 0.0:
			continue
		if String(ent["fire_target"]).is_empty():
			_area_fire(ent)
			continue
		var target: Dictionary = sim.entities.get(ent["fire_target"], {})
		if target.is_empty() or not is_fit(target) or not (ent["visible"] as Array).has(target["id"]):
			ent["fire_target"] = ""
			continue
		if float(ent["cooldown"]) <= 0.0 and int(ent["rounds"]) > 0 and (ent["activity"] as Dictionary).is_empty() and float(ent["suppression"]) < 0.75:
			_ai_shoot(ent, target)

func _ai_shoot(ent: Dictionary, target: Dictionary) -> void:
	var weapon := CombatModel.weapon(ent["weapon"], EraLoader.active_era)
	var burst := mini(int(weapon["burst"]), int(ent["rounds"]))
	ent["rounds"] = int(ent["rounds"]) - burst
	# Low on ammunition, men slow down and pick their shots (D11).
	var low := float(ent["rounds"]) < 0.3 * float(weapon["carried_rounds"])
	ent["cooldown"] = float(weapon["ai_interval_sec"]) * rng.randf_range(0.7, 1.4) * (1.0 + float(ent["suppression"])) * (1.7 if low else 1.0) * weariness_factor(ent) / morale_factor(ent)
	ent["last_shot_sec"] = sim.sector_time
	var from := eye_pos(ent)
	var to := eye_pos(target)
	ent["yaw_rad"] = sim.yaw_from_direction(to - from)
	var dist := from.distance_to(to)
	var exposed := CombatModel.stance_exposure(int(target["stance"])) * (1.0 - float(target["cover"]))
	var p := CombatModel.hit_probability(dist, float(weapon["dispersion_mrad"]) * weariness_factor(ent) * MedicalModel.aim_factor(ent), exposed, float(ent["suppression"]), bool(ent["moving"]))
	var hits := 0
	for _i in range(burst):
		if rng.randf() < p:
			hits += 1
	suppress_around(target["pos"], 5.0, 0.07 + 0.035 * burst, target["faction"])
	sim.announce_shot(ent, from, to, burst, hits > 0)
	for _i in range(hits):
		if is_fit(target):
			damage(target, float(weapon["damage"]) * rng.randf_range(0.6, 1.4), ent)

## Ordered suppressing fire at a place, whether or not anyone can be seen there.
func _area_fire(ent: Dictionary) -> void:
	var squad: Dictionary = sim.squads.get(ent["squad"], {})
	if float(squad.get("suppress_until", 0.0)) <= sim.sector_time or float(ent["cooldown"]) > 0.0 or ent["moving"]:
		return
	var weapon := CombatModel.weapon(ent["weapon"], EraLoader.active_era)
	if float(ent["rounds"]) < 0.3 * float(weapon["carried_rounds"]) or float(ent["suppression"]) >= 0.75:
		return
	var burst := int(weapon["burst"])
	ent["rounds"] = int(ent["rounds"]) - burst
	ent["cooldown"] = float(weapon["ai_interval_sec"]) * rng.randf_range(0.7, 1.4)
	ent["last_shot_sec"] = sim.sector_time
	var p: Vector2 = squad["suppress_point"] + Vector2.from_angle(rng.randf() * TAU) * rng.randf() * 6.0
	var to := ground_pos(p)
	var from := eye_pos(ent)
	ent["yaw_rad"] = sim.yaw_from_direction(to - from)
	suppress_around(to, 8.0, 0.05 + 0.03 * burst, "enemy" if ent["faction"] == "friendly" else "friendly")
	sim.announce_shot(ent, from, to, burst, false)

func suppress_around(pos: Vector3, radius: float, amount: float, faction: String) -> void:
	for other in sim.entities.values():
		if other.get("kind") == "infantry" and other["faction"] == faction and (other["pos"] as Vector3).distance_to(pos) <= radius:
			other["suppression"] = minf(1.0, float(other["suppression"]) + amount * (1.0 - 0.5 * float(other["cover"])))

## Player trigger pull. The round is a real projectile with travel time and drop.
func fire_player_round(shooter_id: String, origin: Vector3, direction: Vector3) -> bool:
	var ent: Dictionary = sim.entities.get(shooter_id, {})
	if ent.is_empty() or not is_fit(ent) or int(ent["mag"]) <= 0:
		return false
	var weapon := CombatModel.weapon(ent["weapon"], EraLoader.active_era)
	ent["mag"] = int(ent["mag"]) - 1
	ent["last_shot_sec"] = sim.sector_time
	projectiles.append({
		"pos": origin, "vel": direction.normalized() * float(weapon["muzzle_velocity_mps"]),
		"shooter": shooter_id, "faction": ent["faction"], "damage": float(weapon["damage"]), "age": 0.0, "near": {}
	})
	sim.announce_shot(ent, origin, origin + direction.normalized() * 300.0, 1, false)
	return true

## Moves rounds from the soldier's pouches into the weapon. Returns how many were loaded.
func reload_player_weapon(shooter_id: String) -> int:
	var ent: Dictionary = sim.entities.get(shooter_id, {})
	if ent.is_empty():
		return 0
	var weapon := CombatModel.weapon(ent["weapon"], EraLoader.active_era)
	var take := mini(int(weapon["magazine_rounds"]) - int(ent["mag"]), int(ent["rounds"]))
	ent["mag"] = int(ent["mag"]) + take
	ent["rounds"] = int(ent["rounds"]) - take
	return take

func tick_projectiles(dt: float) -> void:
	if projectiles.is_empty():
		return
	var alive: Array[Dictionary] = []
	for pr in projectiles:
		var left := dt
		var done := false
		while left > 0.0 and not done:
			var step := minf(left, 1.0 / 120.0)
			left -= step
			var from: Vector3 = pr["pos"]
			var fall := Vector3.DOWN * CombatModel.GRAVITY_MPS2 * step
			var to: Vector3 = from + ((pr["vel"] as Vector3) + fall * 0.5) * step # exact for constant gravity
			pr["vel"] = (pr["vel"] as Vector3) + fall
			done = _sweep_round(pr, from, to)
			pr["pos"] = to
			pr["age"] = float(pr["age"]) + step
		if not done and float(pr["age"]) < 2.5:
			alive.append(pr)
	projectiles = alive

func _sweep_round(pr: Dictionary, from: Vector3, to: Vector3) -> bool:
	var stop := 2.0
	var kind := ""
	for i in range(1, 5):
		var q := from.lerp(to, i / 4.0)
		var ground: float = sim.terrain.height_at(q.x, q.z)
		var obs: int = sim.terrain.obstacle_at(q.x, q.z)
		if q.y <= ground:
			stop = i / 4.0
			kind = "dirt"
			break
		if (obs == SectorTerrain.Obstacle.BUILDING or obs == SectorTerrain.Obstacle.WALL) and q.y < ground + SectorTerrain.OBSTACLE_HEIGHT_M[obs]:
			stop = i / 4.0
			kind = "stone"
			break
		if sim.terrain.sandbags_stop(q, ground):
			stop = i / 4.0
			kind = "dirt"
			break
	var victim: Dictionary = {}
	var head := false
	for ent in sim.entities.values():
		if ent.get("kind") != "infantry" or ent["id"] == pr["shooter"] or ent["status"] != "ok":
			continue
		var feet: Vector3 = (ent["pos"] as Vector3) - Vector3(0.0, BODY_CENTER_M, 0.0)
		var top := feet + Vector3(0.0, [1.75, 1.15, 0.45][int(ent["stance"])], 0.0)
		var pts := Geometry3D.get_closest_points_between_segments(from, to, feet, top)
		var gap := pts[0].distance_to(pts[1])
		if gap < 0.28:
			var t := from.distance_to(pts[0]) / maxf(0.001, from.distance_to(to))
			if t < stop:
				stop = t
				victim = ent
				head = pts[1].y > top.y - 0.3
		elif gap < 3.0 and ent["faction"] != pr["faction"] and not pr["near"].has(ent["id"]):
			pr["near"][ent["id"]] = true
			ent["suppression"] = minf(1.0, float(ent["suppression"]) + 0.22)
	if stop > 1.0:
		return false
	var where := from.lerp(to, stop)
	if victim.is_empty():
		sim.bullet_impact.emit(where, kind)
	else:
		sim.bullet_impact.emit(where, "body")
		damage(victim, float(pr["damage"]) * (2.2 if head else 1.0), sim.entities.get(pr["shooter"], {}))
	return true

# ------------------------------------------------------------------ wounds

func damage(ent: Dictionary, amount: float, attacker: Dictionary = {}, cause: String = "") -> void:
	if not is_fit(ent) or amount <= 0.0:
		return
	ent["health"] = float(ent["health"]) - amount
	ent["suppression"] = minf(1.0, float(ent["suppression"]) + 0.4)
	MedicalModel.add_wound(ent, amount, rng.randf(), GameState.medical_realism_level)
	sim.soldier_hit.emit(ent["id"], amount)
	if float(ent["health"]) > 0.0:
		return
	if not attacker.is_empty() and attacker["faction"] != ent["faction"]:
		attacker["kills"] = int(attacker.get("kills", 0)) + 1
	# D6: with permadeath on, a body the player is wearing gets no second chance
	var final: bool = GameState.permadeath_enabled and ent["id"] == sim.possessed_entity_id
	_go_down(ent, final or float(ent["health"]) < -35.0 or rng.randf() < 0.4, cause if not cause.is_empty() else ("killed by small-arms fire" if not attacker.is_empty() else "killed by shellfire"))

func _go_down(ent: Dictionary, dead: bool, cause: String = "") -> void:
	ent["fire_target"] = ""
	ent["activity"] = {}
	ent["moving"] = false
	if ent["faction"] == "friendly":
		sim.supply.hand_back(ent)
	if dead:
		_die(ent, cause)
	else:
		ent["status"] = "down"
		ent["bleed_sec"] = BLEED_OUT_SEC
		ent["stable"] = false
		ent["stance"] = 2
		sim.soldier_down.emit(ent["id"], false)
	for mate in sim.get_squad_members(ent.get("squad", "")):
		mate["suppression"] = minf(1.0, float(mate["suppression"]) + 0.15)
	sim.on_soldier_lost(ent)

func _die(ent: Dictionary, cause: String = "") -> void:
	ent["status"] = "dead"
	ent["cause"] = cause
	ent["stance"] = 2
	ent["fire_target"] = ""
	sim.soldier_down.emit(ent["id"], true)

## Stretcher bearers take a stabilised man to the rear. He keeps his record and can come back.
func _evacuate(ent: Dictionary) -> void:
	sim.entities.erase(ent["id"])
	ent["stable"] = false
	if ent["faction"] == "friendly":
		var here: bool = sim.base.admit()
		var away := rng.randf_range(BaseSim.HOSPITAL_CLOCK_HOURS.x, BaseSim.HOSPITAL_CLOCK_HOURS.y) * 3600.0 if here else rng.randf_range(MedicalModel.HOSPITAL_DAYS.x, MedicalModel.HOSPITAL_DAYS.y) * 86400.0
		aid_station.append({"man": ent, "back_at": GameState.sim_seconds + away, "here": here})
		GameState.post_radio("Aid post", ("%s is in our own hospital." if here else "%s is on his way to the rear. He should pull through.") % ent["person"], "SITREP")
	else:
		sim.reserves["enemy"] = int(sim.reserves["enemy"]) + (1 if rng.randf() < 0.5 else 0)
	sim.soldier_left.emit(ent["id"])

func _tick_aid_station() -> void:
	var waiting: Array[Dictionary] = []
	for bed in aid_station:
		if GameState.sim_seconds < float(bed["back_at"]):
			waiting.append(bed)
			continue
		var man: Dictionary = bed["man"]
		if sim.base.active:
			sim.base.take_back(man)
		var squad: Dictionary = sim.squads.get(man["squad"], {})
		if not sim.base.active and (squad.is_empty() or sim.get_squad_members(man["squad"]).size() >= SQUAD_SIZE or sim.entities.has(man["id"])):
			sim.reserves["friendly"] = int(sim.reserves["friendly"]) + 1
			continue
		man.merge({"status": "ok", "health": 100.0, "wounds": [], "suppression": 0.0, "fatigue": 0.1, "weary": 0.0, "bandages": 2, "controller": "AI", "stance": 1, "activity": {}, "visible": []}, true)
		if man["role"] == "Squad Leader" and sim.get_squad_members(man["squad"]).any(func(m: Dictionary) -> bool: return m["role"] == "Squad Leader"):
			man["role"] = "Rifleman" # someone else has the squad now
		var ward: Dictionary = sim.base.hospital()
		man["pos"] = ground_pos(SectorLayout.FRIENDLY_REPLACEMENTS if ward.is_empty() else BaseCrews.slot(ward, 0))
		sim.entities[man["id"]] = man
		sim.assign_slots(squad)
		sim.soldier_joined.emit(man["id"])
		GameState.post_radio(squad["name"], "%s is back from hospital." % man["person"], "SITREP")
	aid_station = waiting

# ------------------------------------------------------------------ timed activities

func start_activity(ent: Dictionary, kind: String, target_id: String = "") -> void:
	var seconds: float = {"bandage": BANDAGE_SEC, "tourniquet": 2.5, "treat": TREAT_SEC, "rearm": REARM_SEC}.get(kind, 3.0)
	ent["activity"] = {"kind": kind, "target": target_id, "remaining": seconds, "total": seconds}

func _tick_activity(ent: Dictionary, dt: float) -> void:
	var act: Dictionary = ent["activity"]
	if act.is_empty():
		return
	act["remaining"] = float(act["remaining"]) - dt
	if float(act["remaining"]) > 0.0:
		return
	ent["activity"] = {}
	match String(act["kind"]):
		"bandage":
			if int(ent["bandages"]) > 0:
				ent["bandages"] = int(ent["bandages"]) - 1
				MedicalModel.dress(ent, GameState.medical_realism_level)
		"tourniquet":
			MedicalModel.tourniquet(ent)
		"treat":
			var other: Dictionary = sim.entities.get(act["target"], {})
			if not other.is_empty() and other["status"] == "down":
				# Without a dressing from the squad's stock a medic can only stop the worst of it
				var dressed := use_dressing(ent)
				var level := GameState.medical_realism_level
				ent["saved"] = int(ent.get("saved", 0)) + 1
				for w in MedicalModel.wounds_of(other):
					w["bleed"] = 0.0
				if level == MedicalModel.ELABORATE and MedicalModel.needs_hospital(other):
					other["stable"] = true
					other["evac_sec"] = MedicalModel.EVAC_SEC
				else:
					other["status"] = "ok"
					other["health"] = (100.0 if level == MedicalModel.BASIC else 45.0) if dressed else 25.0
					other["suppression"] = 0.3
		"rearm":
			rearm_from_cache(ent)

## Morale runs from 0 to 1. Shaken men recover from fire more slowly and shoot less often.
func shift_morale(ent: Dictionary, amount: float) -> void:
	ent["morale"] = clampf(float(ent.get("morale", START_MORALE)) + amount, 0.0, 1.0)

## 1.0 at ordinary morale, down to 0.7 for a man who has lost heart and up to 1.1 for a confident one.
static func morale_factor(ent: Dictionary) -> float:
	return 0.7 + 0.4 * float(ent.get("morale", START_MORALE))

## 1.0 for a rested man. Tired men are slower and shoot wide (docs/06).
static func weariness_factor(ent: Dictionary) -> float:
	return 1.0 + 0.6 * maxf(0.0, float(ent["fatigue"]) - 0.3)

## Tires a soldier (positive) or lets him recover (negative).
func exert(ent: Dictionary, amount: float) -> void:
	ent["fatigue"] = clampf(float(ent["fatigue"]) + amount, float(ent["weary"]), 1.0)

func rearm_from_cache(ent: Dictionary) -> int:
	var squad: Dictionary = sim.squads.get(ent.get("squad", ""), {})
	if squad.is_empty():
		return 0
	var weapon := CombatModel.weapon(ent["weapon"], EraLoader.active_era)
	var take := mini(int(weapon["carried_rounds"]) - int(ent["rounds"]), int(squad["cache_rounds"]))
	ent["rounds"] = int(ent["rounds"]) + take
	squad["cache_rounds"] = int(squad["cache_rounds"]) - take
	return take

## One dressing out of the squad's bag, refilled from the forward stock when it runs low.
func use_dressing(ent: Dictionary) -> bool:
	var squad: Dictionary = sim.squads.get(ent.get("squad", ""), {})
	if squad.is_empty():
		return true
	if int(squad["dressings"]) <= 2 and sim.draw_crate(squad["faction"], "medical", squad["target"]):
		squad["dressings"] = int(squad["dressings"]) + sim.DRESSINGS_PER_CRATE
	if int(squad["dressings"]) <= 0:
		return false
	squad["dressings"] = int(squad["dressings"]) - 1
	return true

# ------------------------------------------------------------------ supply, reports, replacements

func tick_squads(dt: float) -> void:
	_tick_cache_supply(dt)
	_status_accum += dt
	if _status_accum >= EraLoader.status_report_sec():
		_status_accum = 0.0
		_tick_aid_station()
		for squad in sim.squads.values():
			sim.queue_squad_status(squad)
		sim.armor.report()
	for faction in ["friendly", "enemy"]:
		_replacement_accum[faction] = float(_replacement_accum[faction]) + dt
		if float(_replacement_accum[faction]) >= REPLACEMENT_SEC:
			_replacement_accum[faction] = 0.0
			_send_replacement(faction)

## Ammo crates leave the Forward Depot only when a squad cache needs them, and take time to carry up.
func _tick_cache_supply(dt: float) -> void:
	var waiting: Array[Dictionary] = []
	for run in _pending_cache:
		run["remaining"] = float(run["remaining"]) - dt
		if float(run["remaining"]) > 0.0:
			waiting.append(run)
		else:
			var squad: Dictionary = sim.squads[run["squad"]]
			squad["cache_rounds"] = int(squad["cache_rounds"]) + CACHE_CRATE_ROUNDS
	_pending_cache = waiting
	_supply_accum += dt
	if _supply_accum < 10.0:
		return
	_supply_accum = 0.0
	for squad in sim.squads.values():
		var on_the_way := _pending_cache.any(func(run: Dictionary) -> bool: return run["squad"] == squad["id"])
		if int(squad["cache_rounds"]) >= CACHE_CRATE_ROUNDS or on_the_way:
			continue
		var walk: float = sim.base.runner_sec(squad) if sim.base.active and squad["faction"] == "friendly" else CACHE_RUNNER_SEC
		if sim.take_supply_crate(squad):
			_pending_cache.append({"squad": squad["id"], "remaining": walk})

func forget_squad(squad_id: String) -> void:
	_pending_cache = _pending_cache.filter(func(run: Dictionary) -> bool: return run["squad"] != squad_id)

func _send_replacement(faction: String) -> void:
	if int(sim.reserves[faction]) <= 0 or (faction == "friendly" and sim.base.active): # our own men come out of camp
		return
	var weakest: Dictionary = {}
	var fewest := 1.0
	for squad in sim.squads.values():
		var n: float = sim.get_squad_members(squad["id"]).size() / maxf(1.0, float(squad.get("want", SQUAD_SIZE)))
		if squad["faction"] == faction and n < fewest:
			fewest = n
			weakest = squad
	if weakest.is_empty():
		return
	sim.reserves[faction] = int(sim.reserves[faction]) - 1
	weakest["next_number"] = int(weakest["next_number"]) + 1
	var number := int(weakest["next_number"])
	var id := "%s_%d_rfl" % [weakest["id"], number]
	var spawn := SectorLayout.FRIENDLY_REPLACEMENTS if faction == "friendly" else SectorLayout.ENEMY_REPLACEMENTS
	var has_gunner: bool = sim.get_squad_members(weakest["id"]).any(func(m: Dictionary) -> bool: return m["role"] == "Machine Gunner")
	var role := "Rifleman" if has_gunner else "Machine Gunner"
	var ent := make_soldier(id, weakest["id"], faction, role, "%s-%d %s" % [weakest["name"], number, role], spawn)
	sim.entities[id] = ent
	sim.assign_slots(weakest)
	sim.soldier_joined.emit(id)
