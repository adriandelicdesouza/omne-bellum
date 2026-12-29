class_name RoadBombs
extends RefCounted
## Bombs the enemy buries in our supply road, where the era's pack has them (D8). A lorry that drives
## over one loses half its load and stands until it is repaired. Men on foot and the watcher overhead
## may notice one; engineers then lift it. Sweeping the whole road finds them all but closes it.

const TRIGGER_M: float = 2.6
const REPAIR_SEC: float = 60.0 # assumption: a quarter of an hour on the clock to change wheels and go on
const CLEAR_SEC: float = 60.0
const SWEEP_SEC: float = 120.0 # assumption: half an hour to walk the road with detectors
const SPOT_M: float = 10.0
const SPOT_CHANCE: float = 0.12 # assumption: per second and man walking close by
const CLEAR_OF_DEPOT_M: float = 45.0

var sim: Node
var bombs: Array[Dictionary] = [] # {p, found, left}
var sweep_left: float = 0.0
var _laid: bool = false
var _relay: float = 0.0

func _init(owner_sim: Node) -> void:
	sim = owner_sim

func capture() -> Dictionary:
	return {"bombs": bombs.duplicate(true), "sweep_left": sweep_left, "laid": _laid, "relay": _relay}

func restore(d: Dictionary) -> void:
	bombs.assign((d.get("bombs", []) as Array).duplicate(true))
	sweep_left = d.get("sweep_left", 0.0)
	_laid = d.get("laid", false)
	_relay = d.get("relay", 0.0)

func tick(dt: float) -> void:
	var spec := EraLoader.road_bombs()
	if spec.is_empty():
		return
	if not _laid:
		_laid = true
		for _i in range(int(spec["count"])):
			_lay()
	_relay += dt
	if _relay >= float(spec["relay_sec"]):
		_relay = 0.0
		if bombs.size() < int(spec["count"]) and sweep_left <= 0.0:
			_lay()
	if sweep_left > 0.0:
		sweep_left -= dt
		if sweep_left <= 0.0:
			GameState.post_radio("Engineers", "Road swept. %d lifted. It is open again." % bombs.size() if not bombs.is_empty() else "Road swept. Nothing found. It is open again.", "LOGI", SectorLayout.grid_ref(SectorLayout.FORWARD_DEPOT))
			bombs.clear()
	var kept: Array[Dictionary] = []
	for b in bombs:
		if b["found"]:
			b["left"] = float(b["left"]) - dt
			if float(b["left"]) <= 0.0:
				GameState.post_radio("Engineers", "Bomb lifted.", "LOGI", SectorLayout.grid_ref(b["p"]))
				continue
		else:
			_notice(b, dt)
		kept.append(b)
	bombs = kept

func _lay() -> void:
	var a := SectorLayout.road_project(SectorLayout.BACKLINE_DEPOT) + CLEAR_OF_DEPOT_M
	var b := SectorLayout.road_project(SectorLayout.FORWARD_DEPOT) - CLEAR_OF_DEPOT_M
	bombs.append({"p": SectorLayout.road_point(sim.infantry.rng.randf_range(minf(a, b), maxf(a, b))), "found": false, "left": CLEAR_SEC})

func _notice(bomb: Dictionary, dt: float) -> void:
	for ent in sim.entities.values():
		if ent["kind"] == "infantry" and ent["faction"] == "friendly" and ent["status"] == "ok" and not sim.infantry.in_dugout(ent):
			if Vector2(ent["pos"].x, ent["pos"].z).distance_to(bomb["p"]) < SPOT_M and sim.infantry.rng.randf() < SPOT_CHANCE * dt:
				_found(bomb)
				return

func _found(bomb: Dictionary) -> void:
	bomb["found"] = true
	GameState.post_radio("Engineers", "Bomb in the road at %s. Lifting it now." % SectorLayout.grid_ref(bomb["p"]), "LOGI", SectorLayout.grid_ref(bomb["p"]))

## Freshly dug earth shows from the air now and then.
func seen_from_above(center: Vector2, radius: float) -> void:
	for b in bombs:
		if not b["found"] and (b["p"] as Vector2).distance_to(center) < radius and sim.infantry.rng.randf() < 0.05:
			_found(b)

func road_closed() -> bool:
	return sweep_left > 0.0

func order_sweep() -> String:
	if EraLoader.road_bombs().is_empty():
		return "Nobody mines this road."
	if road_closed():
		return "The engineers are already on the road."
	sweep_left = SWEEP_SEC
	return "Engineers are sweeping the road. It is closed for %.0f minutes." % (SWEEP_SEC * GameState.CLOCK_SEC_PER_SECTOR_SEC / 60.0)

## A lorry has driven from one point to another. Sets off a bomb nobody has marked.
func driven_over(truck: Dictionary, from: Vector2, to: Vector2) -> void:
	for i in range(bombs.size()):
		var p: Vector2 = bombs[i]["p"]
		if bombs[i]["found"] or p.distance_to(Geometry2D.get_closest_point_to_segment(p, from, to)) > TRIGGER_M:
			continue
		bombs.remove_at(i)
		var lost := 0
		for kind in truck["cargo"]:
			var gone := ceili(int(truck["cargo"][kind]) * 0.5)
			truck["cargo"][kind] = int(truck["cargo"][kind]) - gone
			lost += gone
		truck["cargo_crates"] = Stores.total(truck["cargo"])
		truck["stopped_sec"] = REPAIR_SEC
		truck["speed"] = 0.0
		sim._launch({"impact_pos": SectorLayout.flat3(p), "flight_remaining": 0.0, "faction": "enemy", "scale": 0.4, "kind": "81mm"})
		GameState.post_radio(truck["display_name"], "We've hit a bomb. %s" % ("%d crate%s gone. " % [lost, "" if lost == 1 else "s"] if lost > 0 else "") + "Making repairs.", "URGENT", SectorLayout.grid_ref(p))
		sim.logistics_updated.emit()
		return
