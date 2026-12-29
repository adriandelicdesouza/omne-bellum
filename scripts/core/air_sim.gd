class_name AirSim
extends RefCounted
## Aircraft over the live sector (D8): a watcher (quadcopter, spotter plane or surveillance drone),
## strike drones, and transport helicopters. Both sides fly whatever the era's `air` block gives them
## under the same rules. A watcher only sends reports, at comms latency, and strikes go only to places
## that have been reported (D12). SectorSim owns one of these and steps it.

const SIDES: Array[String] = ["friendly", "enemy"]
const LOOK_SEC: float = 2.0
const LAND_SEC: float = 14.0
const FRESH_SEC: float = 60.0 # older reports aren't worth a strike
const SEEK_M: float = 30.0 # how far a strike pilot can look around the reported place
const NEW_WATCHER: int = 4 # a lost watcher takes this many normal gaps to replace
# assumption: nobody flies light aircraft in heavy rain, and rifle fire brings down few drones
const MAX_RAIN: float = 0.55
const RIFLE_CHANCE: float = 0.0002 # per second and man, straight below
const JAM_CHANCE: float = 0.001 # per second at full susceptibility
const JAM_COST: float = 0.4 # share of strike drones that full jamming takes on top of ordinary failures
## Aircraft come and go over the edge of the live sector.
static func edge_x(side: String) -> float:
	return SectorLayout.MIN_X + 10.0 if side == "friendly" else SectorLayout.MIN_X + SectorLayout.SIZE_M - 10.0

var sim: Node
var flights: Array[Dictionary] = []
var spot: Dictionary = {"friendly": Vector2.INF, "enemy": Vector2.INF} # where headquarters sends the watcher
var at_will: Dictionary = {"friendly": true, "enemy": true} # strikes on any fresh report, or only on order
var _wait: Dictionary = {} # "kind:side" -> seconds
var _strikes: Dictionary = {"friendly": 0, "enemy": 0} # drones left of the opened crate

func _init(owner_sim: Node) -> void:
	sim = owner_sim

func capture() -> Dictionary:
	return {"flights": flights.duplicate(true), "spot": spot.duplicate(), "at_will": at_will.duplicate(), "wait": _wait.duplicate(), "strikes": _strikes.duplicate()}

func restore(d: Dictionary) -> void:
	flights.assign((d.get("flights", []) as Array).duplicate(true))
	spot.merge(d.get("spot", {}), true)
	at_will.merge(d.get("at_will", {}), true)
	_wait = d.get("wait", {}).duplicate()
	_strikes.merge(d.get("strikes", {}), true)

static func base(side: String) -> Vector2:
	return SectorLayout.FORWARD_DEPOT if side == "friendly" else SectorLayout.VILLAGE + Vector2(60.0, 0.0)

static func grounded() -> bool:
	return WeatherModel.rain(GameState.sim_seconds) > MAX_RAIN

static func too_dark(spec: Dictionary) -> bool:
	return not bool(spec.get("sees_at_night", true)) and WeatherModel.daylight(GameState.sim_seconds) < 0.25

func flight(kind: String, side: String) -> Dictionary:
	for f in flights:
		if f["kind"] == kind and f["side"] == side:
			return f
	return {}

func tick(dt: float) -> void:
	if EraLoader.active_era.get("air", {}).is_empty():
		flights.clear()
		return
	for side in SIDES:
		for kind in ["recon", "strike", "lift"]:
			var key := "%s:%s" % [kind, side]
			_wait[key] = maxf(0.0, float(_wait.get(key, _first_wait(kind))) - dt)
			if float(_wait[key]) <= 0.0 and not EraLoader.air(kind).is_empty():
				call("_launch_" + kind, side, EraLoader.air(kind))
	var aloft: Array[Dictionary] = []
	for f in flights:
		if call("_fly_" + String(f["kind"]), f, EraLoader.air(f["kind"]), dt):
			aloft.append(f)
	flights = aloft

static func _first_wait(kind: String) -> float:
	return {"recon": 20.0, "strike": 90.0, "lift": 150.0}[kind]

func _latency(side: String) -> float:
	return sim.comms_latency_sec() if side == "friendly" else EraLoader.get_comms_latency_sec()

func _tell(side: String, text: String, at: Vector2, kind: String = "AIR") -> void:
	if side == "friendly" and not sim.resting:
		GameState.post_radio("Air", text, kind, SectorLayout.grid_ref(at))

func _put(kind: String, side: String, from: Vector2, more: Dictionary) -> void:
	var f := {"kind": kind, "side": side, "pos": SectorLayout.flat3(from), "yaw_rad": 0.0}
	f.merge(more)
	flights.append(f)

## Moves a flight towards a point at its own speed and turns it that way. Returns metres left.
func _move(f: Dictionary, goal: Vector2, speed: float, height: float, dt: float) -> float:
	var p := Vector2(f["pos"].x, f["pos"].z)
	var left := p.distance_to(goal)
	if left > 0.01:
		f["yaw_rad"] = sim.yaw_from_direction(Vector3(goal.x - p.x, 0.0, goal.y - p.y))
	p = p.move_toward(goal, speed * dt)
	f["pos"] = Vector3(p.x, sim.terrain.height_at(p.x, p.y) + height, p.y)
	return maxf(0.0, left - speed * dt)

# ------------------------------------------------------------------ watching

## Newest fresh report a side holds: {} when there is none.
func newest_report(side: String, within_sec: float) -> Dictionary:
	var best: Dictionary = {}
	for rep in (sim.perceived_contacts if side == "friendly" else sim.enemy_perceived_contacts).values():
		var age := (GameState.sim_seconds - float(rep["observed_sim_sec"])) / GameState.CLOCK_SEC_PER_SECTOR_SEC
		if age <= within_sec and (best.is_empty() or float(rep["observed_sim_sec"]) > float(best["observed_sim_sec"])):
			best = rep
	return best

func _watch_point(side: String) -> Vector2:
	if spot[side] != Vector2.INF:
		return spot[side]
	var rep := newest_report(side, 120.0)
	if not rep.is_empty():
		return Vector2(rep["reported_pos"].x, rep["reported_pos"].z)
	# Both armies own a map, so both know where the other's line has to run
	return SectorLayout.VILLAGE if side == "friendly" else (SectorLayout.ALPHA_START + SectorLayout.BRAVO_START) * 0.5

func _launch_recon(side: String, spec: Dictionary) -> void:
	if grounded() or too_dark(spec) or not flight("recon", side).is_empty():
		return
	var from := base(side) if spec["kind"] == "quad" else Vector2(edge_x(side), 0.0)
	_put("recon", side, from, {"center": _watch_point(side), "angle": 0.0, "left": float(spec["endurance_sec"]), "look": 0.0})

func on_station(f: Dictionary, spec: Dictionary) -> bool:
	return Vector2(f["pos"].x, f["pos"].z).distance_to(f["center"]) <= float(spec["orbit_m"]) * 1.6

func _fly_recon(f: Dictionary, spec: Dictionary, dt: float) -> bool:
	var side: String = f["side"]
	f["left"] = float(f["left"]) - dt
	var home := base(side) if spec["kind"] == "quad" else Vector2(edge_x(side), 0.0)
	if float(f["left"]) <= 0.0 or grounded() or too_dark(spec):
		if _move(f, home, float(spec["speed_mps"]), float(spec["altitude_m"]), dt) <= 1.0:
			_wait["recon:" + side] = float(spec["gap_sec"])
			return false
		return true
	var speed := float(spec["speed_mps"])
	var orbit := float(spec["orbit_m"])
	if on_station(f, spec):
		f["angle"] = fposmod(float(f["angle"]) + speed * dt / orbit, TAU)
	_move(f, (f["center"] as Vector2) + Vector2.from_angle(float(f["angle"]) + 0.2) * orbit, speed, float(spec["altitude_m"]), dt)
	if _lost(f, spec, dt):
		_wait["recon:" + side] = float(spec["gap_sec"]) * NEW_WATCHER
		_tell(side, "%s lost. Another in %.0f minutes." % [spec["display_name"], float(_wait["recon:" + side]) * GameState.CLOCK_SEC_PER_SECTOR_SEC / 60.0], f["center"])
		return false
	f["look"] = float(f["look"]) + dt
	if float(f["look"]) >= LOOK_SEC:
		f["look"] = 0.0
		f["center"] = _watch_point(side) if spot[side] != Vector2.INF or float(f["left"]) < float(spec["endurance_sec"]) * 0.5 else f["center"]
		if on_station(f, spec):
			_look_down(f, spec)
	return true

## Rifles from below and radio jamming.
func _lost(f: Dictionary, spec: Dictionary, dt: float) -> bool:
	var below := 0
	var p := Vector2(f["pos"].x, f["pos"].z)
	for ent in sim.entities.values():
		if ent["kind"] == "infantry" and ent["faction"] != f["side"] and sim.infantry.is_fit(ent) and Vector2(ent["pos"].x, ent["pos"].z).distance_to(p) < 130.0:
			below += 1
	var chance := RIFLE_CHANCE * below * maxf(0.0, 1.0 - float(spec["altitude_m"]) / 260.0) + (JAM_CHANCE * EraLoader.jamming() if spec["kind"] == "quad" else 0.0)
	return sim.infantry.rng.randf() < chance * dt

## Woods, roofs, netting and smoke hide men from above. A trench does not.
func hidden_from_above(p: Vector2) -> bool:
	if sim.terrain.netted(p) or sim.terrain.overhead_at(p) > 0.3 or sim.terrain.obstacle_at(p.x, p.y) == SectorTerrain.Obstacle.WOOD:
		return true
	for s in sim.smokes:
		if p.distance_to(s["c"]) < float(s["radius"]):
			return true
	return false

func _look_down(f: Dictionary, spec: Dictionary) -> void:
	var clear := 1.0 - 0.6 * WeatherModel.rain(GameState.sim_seconds)
	for ent in sim.entities.values():
		if ent["kind"] != "infantry" or ent["faction"] == f["side"] or ent["status"] != "ok" or sim.infantry.in_dugout(ent):
			continue
		var p := Vector2(ent["pos"].x, ent["pos"].z)
		if p.distance_to(f["center"]) > float(spec["view_m"]) or hidden_from_above(p):
			continue
		# assumption: chance of picking out one man in a two-second look
		var chance: float = 0.5 if bool(ent["moving"]) else [0.30, 0.20, 0.10][int(ent["stance"])]
		if sim.sector_time - float(ent["last_shot_sec"]) < 4.0:
			chance = 0.6
		if sim.infantry.rng.randf() < chance * clear:
			sim._queue_intel_observation(ent["id"], ent["display_name"], ent["pos"], spec["display_name"], _latency(f["side"]), f["side"])
	var tank: Dictionary = sim.armor.vehicle_of("enemy" if f["side"] == "friendly" else "friendly")
	if not tank.is_empty():
		var p := Vector2(tank["pos"].x, tank["pos"].z)
		if p.distance_to(f["center"]) <= float(spec["view_m"]) and not hidden_from_above(p):
			sim._queue_intel_observation(tank["id"], tank["display_name"], tank["pos"], spec["display_name"], _latency(f["side"]), f["side"])
	if f["side"] == "friendly":
		sim.bombs.seen_from_above(f["center"], float(spec["view_m"]))

## Headquarters points the watcher somewhere, or lets it look for itself (Vector2.INF).
func send_watcher(side: String, at: Vector2) -> String:
	var spec := EraLoader.air("recon")
	if spec.is_empty():
		return "There are no aircraft to send."
	spot[side] = at
	if at == Vector2.INF:
		return "%s is looking for itself." % spec["display_name"]
	if grounded():
		return "%s will go to %s when the rain stops." % [spec["display_name"], SectorLayout.grid_ref(at)]
	if too_dark(spec):
		return "%s will go to %s at first light." % [spec["display_name"], SectorLayout.grid_ref(at)]
	return "%s on its way to %s." % [spec["display_name"], SectorLayout.grid_ref(at)] if not flight("recon", side).is_empty() else "%s goes to %s when the next one is ready." % [spec["display_name"], SectorLayout.grid_ref(at)]

# ------------------------------------------------------------------ strikes

func _launch_strike(side: String, _spec: Dictionary) -> void:
	if not bool(at_will[side]) or grounded():
		return
	var rep := newest_report(side, FRESH_SEC)
	if not rep.is_empty():
		_send_strike(side, Vector2(rep["reported_pos"].x, rep["reported_pos"].z), rep["entity_id"])

func strike_problem(side: String) -> String:
	if EraLoader.air("strike").is_empty():
		return "There are no strike drones."
	if grounded():
		return "Too wet to fly."
	var wait := float(_wait.get("strike:" + side, 0.0))
	if wait > 0.0:
		return "The next one is ready in %.0f minutes." % ceilf(wait * GameState.CLOCK_SEC_PER_SECTOR_SEC / 60.0)
	var stock: Dictionary = GameState.forward if side == "friendly" else sim.enemy_forward
	if int(_strikes[side]) <= 0 and int(stock["heavy"]) <= 0:
		return "No heavy weapon crates forward."
	return ""

## A strike on a marked place. Returns what happened, in words for the map table.
func strike_at(side: String, at: Vector2) -> String:
	var problem := strike_problem(side)
	if not problem.is_empty():
		return problem
	_send_strike(side, at, "")
	return "%s off to %s." % [EraLoader.air("strike")["display_name"], SectorLayout.grid_ref(at)]

func _send_strike(side: String, at: Vector2, target_id: String) -> void:
	if int(_strikes[side]) <= 0:
		if not sim.draw_crate(side, "heavy"):
			_wait["strike:" + side] = 20.0
			return
		_strikes[side] = int(EraLoader.air("strike")["per_crate"])
	_strikes[side] = int(_strikes[side]) - 1
	_wait["strike:" + side] = float(EraLoader.air("strike")["interval_sec"]) * sim.infantry.rng.randf_range(0.8, 1.4)
	var works: bool = sim.infantry.rng.randf() < float(EraLoader.air("strike")["success"]) * (1.0 - JAM_COST * EraLoader.jamming())
	var from := base(side)
	# One that fails drops somewhere on the second half of its way
	var fails_at: float = 0.0 if works else from.distance_to(at) * sim.infantry.rng.randf_range(0.05, 0.5)
	_put("strike", side, from, {"target": at, "target_id": target_id, "fails_at": fails_at})

func _fly_strike(f: Dictionary, spec: Dictionary, dt: float) -> bool:
	var target: Vector2 = f["target"]
	var here := Vector2(f["pos"].x, f["pos"].z)
	var height := clampf(here.distance_to(target) * 0.35, 1.5, 25.0)
	var left := _move(f, target, float(spec["speed_mps"]), height, dt)
	if float(f["fails_at"]) > 0.0 and left <= float(f["fails_at"]):
		return false
	if left > 0.5:
		return true
	_strike_home(f, spec)
	return false

func _strike_home(f: Dictionary, spec: Dictionary) -> void:
	var at: Vector2 = f["target"]
	var tank: Dictionary = sim.armor.vehicle_of("enemy" if f["side"] == "friendly" else "friendly")
	var victim: Dictionary = {}
	if not tank.is_empty() and Vector2(tank["pos"].x, tank["pos"].z).distance_to(at) <= SEEK_M:
		victim = tank
	else:
		var nearest := SEEK_M
		for ent in sim.entities.values():
			if ent["kind"] != "infantry" or ent["faction"] == f["side"] or ent["status"] != "ok" or sim.infantry.in_dugout(ent):
				continue
			var d: float = 0.0 if ent["id"] == f["target_id"] else Vector2(ent["pos"].x, ent["pos"].z).distance_to(at)
			if d < nearest and Vector2(ent["pos"].x, ent["pos"].z).distance_to(at) <= SEEK_M:
				nearest = d
				victim = ent
	if not victim.is_empty():
		var p := Vector2(victim["pos"].x, victim["pos"].z)
		# assumption: netting sets the charge off early or tangles the drone a few metres short
		var miss: float = 5.5 if sim.terrain.netted(p) else 1.2
		at = p + Vector2.from_angle(sim.infantry.rng.randf() * TAU) * miss * sim.infantry.rng.randf_range(0.7, 1.0)
	sim._launch({"impact_pos": SectorLayout.flat3(at), "from": f["pos"], "flight_remaining": 0.0, "faction": f["side"], "scale": float(spec["scale"]), "kind": "grenade", "anti_armor": float(spec["anti_armor"])})

# ------------------------------------------------------------------ helicopters

func _launch_lift(side: String, spec: Dictionary) -> void:
	if grounded() or not flight("lift", side).is_empty():
		return
	_wait["lift:" + side] = float(spec["every_sec"])
	var rear: Dictionary = GameState.backline if side == "friendly" else sim.enemy_rear
	var front: Dictionary = GameState.forward if side == "friendly" else sim.enemy_forward
	var wants: Dictionary = (sim.supply.policy if side == "friendly" else SupplySim.DEFAULT_POLICY).duplicate()
	wants.erase("shells") # those go to the guns by road
	var cargo: Dictionary = {}
	var load := Stores.plan_load(front, wants, rear, int(spec["crates"]))
	for kind in load:
		Stores.move(rear, cargo, kind, int(load[kind]))
	if not cargo.is_empty():
		_put("lift", side, Vector2(edge_x(side), base(side).y - 40.0), {"cargo": cargo, "phase": "in", "stay": LAND_SEC})

static func landing_ground(side: String) -> Vector2:
	return base(side) + Vector2(-16.0 if side == "friendly" else 16.0, -22.0)

func _fly_lift(f: Dictionary, spec: Dictionary, dt: float) -> bool:
	var side: String = f["side"]
	var goal := landing_ground(side)
	var here := Vector2(f["pos"].x, f["pos"].z)
	match String(f["phase"]):
		"in":
			var left := here.distance_to(goal)
			if left < 200.0 and sim._count_near("enemy" if side == "friendly" else "friendly", goal, 140.0) > 0:
				_tell(side, "Landing ground under fire. Turning back.", goal)
				f["phase"] = "out"
				return true
			_move(f, goal, float(spec["speed_mps"]) * clampf(left / 160.0, 0.12, 1.0), clampf(left * 0.3, 0.0, 45.0), dt)
			if left < 1.5:
				f["phase"] = "down"
		"down":
			f["stay"] = float(f["stay"]) - dt
			if float(f["stay"]) <= 0.0:
				Stores.add(GameState.forward if side == "friendly" else sim.enemy_forward, f["cargo"])
				_tell(side, "%s has landed: %s." % [spec["display_name"], Stores.describe(f["cargo"])], goal, "LOGI")
				f["cargo"] = {}
				f["phase"] = "out"
				if side == "friendly":
					sim.logistics_updated.emit()
		"out":
			var gone := here.distance_to(goal)
			if _move(f, Vector2(edge_x(side), goal.y), float(spec["speed_mps"]) * clampf(gone / 160.0, 0.12, 1.0), clampf(gone * 0.3, 0.5, 45.0), dt) <= 1.0:
				_give_back(f)
				return false
	return true

func _give_back(f: Dictionary) -> void:
	Stores.add(GameState.backline if f["side"] == "friendly" else sim.enemy_rear, f.get("cargo", {}))
	f["cargo"] = {}

## Headquarters is leaving the sector: whatever is still in the air returns to the rear depot.
func land_all() -> void:
	for f in flights:
		_give_back(f)
	flights.clear()
