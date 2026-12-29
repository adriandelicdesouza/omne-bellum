class_name ArmorSim
extends RefCounted
## One light armoured vehicle a side, where the era has an `armor` block (D8). It follows a squad,
## shells men in cover with a small cannon, shrugs off rifle fire, and is stopped by launchers, strike
## drones and artillery. It draws its shells and its replacement from real crates (D11).

const SIDES: Array[String] = ["friendly", "enemy"]
const EYE_M: float = 2.2
const HOLD_BACK_M: float = 45.0 # assumption: far enough behind a squad in the line to stay out of rocket range
const HURT: float = 40.0 # below this the crew pulls back to patch it up
const REPAIR_SEC: float = 0.25 # strength regained per second behind the line
# assumption: a direct hit from a field gun wrecks a light carrier; a near miss breaks tracks and optics
const DIRECT_M: float = 3.5
const DIRECT_DAMAGE: float = 85.0
const NEAR_M: float = 11.0
const NEAR_DAMAGE: float = 22.0
const CHARGE_M: float = 2.8 # a shaped charge has to land this close to count
const MAX_WRECKS: int = 12

var sim: Node
var vehicles: Dictionary = {} # side -> record
var wrecks: Array[Dictionary] = []

func _init(owner_sim: Node) -> void:
	sim = owner_sim

func capture() -> Dictionary:
	return {"vehicles": vehicles.duplicate(true), "wrecks": wrecks.duplicate(true)}

func restore(d: Dictionary) -> void:
	vehicles = d.get("vehicles", {}).duplicate(true)
	wrecks.assign((d.get("wrecks", []) as Array).duplicate(true))

## A side's running vehicle, or {} when it has none at the moment.
func vehicle_of(side: String) -> Dictionary:
	var v: Dictionary = vehicles.get(side, {})
	return v if not v.is_empty() and v["status"] == "ok" else {}

func tick(dt: float) -> void:
	var spec := EraLoader.armor()
	if spec.is_empty():
		return
	for side in SIDES:
		if sim.squad_ids(side).is_empty():
			continue
		if not vehicles.has(side):
			vehicles[side] = _make(side, spec, _post(_escorted(side), HOLD_BACK_M))
		var v: Dictionary = vehicles[side]
		if v["status"] != "ok":
			v["replace_in"] = float(v["replace_in"]) - dt
			if float(v["replace_in"]) <= 0.0:
				if sim.draw_crate(side, "fuel"):
					vehicles[side] = _make(side, spec, SectorLayout.road_point(0.0 if side == "friendly" else SectorLayout.road_length()))
				else:
					v["replace_in"] = 30.0
			continue
		_drive(v, spec, dt)
		_shoot(v, spec, dt)
		_be_seen(v, dt)

func _make(side: String, spec: Dictionary, at: Vector2) -> Dictionary:
	return {
		"id": "armor_" + side, "display_name": spec["display_name"], "faction": side, "status": "ok", "health": 100.0,
		"pos": Vector3(at.x, sim.terrain.height_at(at.x, at.y), at.y), "yaw_rad": PI * (-0.5 if side == "friendly" else 0.5),
		"aim_rad": PI * (-0.5 if side == "friendly" else 0.5), "rounds": int(spec["rounds"]), "wait": 5.0, "replace_in": 0.0, "seen_in": 0.0, "moving": false
	}

# ------------------------------------------------------------------ driving

## The squad it keeps to: one that is attacking, otherwise the first.
func _escorted(side: String) -> String:
	var ids: Array[String] = sim.squad_ids(side)
	for id in ids:
		if sim.squads[id]["order"] == "ADVANCE" and not sim.get_squad_members(id).is_empty():
			return id
	return ids[0]

func _post(squad_id: String, behind: float) -> Vector2:
	var squad: Dictionary = sim.squads[squad_id]
	return sim.squad_center(squad_id) - (squad["facing"] as Vector2) * behind

func _drive(v: Dictionary, spec: Dictionary, dt: float) -> void:
	var side: String = v["faction"]
	var escorted := _escorted(side)
	var goal := _post(escorted, 24.0 if sim.squads[escorted]["order"] == "ADVANCE" else HOLD_BACK_M)
	if float(v["health"]) < HURT or v.get("mending", false):
		goal = AirSim.base(side)
		v["mending"] = float(v["health"]) < 75.0
	var p := Vector2(v["pos"].x, v["pos"].z)
	v["moving"] = false
	if p.distance_to(goal) < 14.0:
		if v.get("mending", false):
			v["health"] = float(v["health"]) + REPAIR_SEC * dt
		return
	var budget := float(spec["speed_mps"]) * SeasonModel.going(GameState.sim_seconds) * dt
	var heading := Vector2.ZERO
	while budget > 0.01 and p.distance_to(goal) >= 12.0:
		heading = sim.infantry._steer(p, (goal - p).normalized())
		var stride := minf(budget, 2.0)
		var slow: float = 0.4 if sim.terrain.obstacle_at(p.x, p.y) == SectorTerrain.Obstacle.WOOD else 1.0
		p += heading * stride * slow
		budget -= stride
	if heading == Vector2.ZERO:
		return
	v["pos"] = Vector3(p.x, sim.terrain.height_at(p.x, p.y), p.y)
	v["yaw_rad"] = sim.yaw_from_direction(Vector3(heading.x, 0.0, heading.y))
	v["moving"] = true

# ------------------------------------------------------------------ fighting

func eye(v: Dictionary) -> Vector3:
	return (v["pos"] as Vector3) + Vector3(0.0, EYE_M, 0.0)

func _shoot(v: Dictionary, spec: Dictionary, dt: float) -> void:
	v["wait"] = float(v["wait"]) - dt
	if float(v["wait"]) > 0.0:
		return
	v["wait"] = 1.0
	if int(v["rounds"]) <= 0:
		if sim.draw_crate(v["faction"], "heavy"):
			v["rounds"] = int(spec["rounds"])
		v["wait"] = 25.0
		return
	var target := _target(v, spec)
	if target.is_empty():
		return
	var rng: RandomNumberGenerator = sim.infantry.rng
	var from := eye(v)
	var to: Vector3 = target["pos"]
	var range_m := from.distance_to(to)
	v["rounds"] = int(v["rounds"]) - 1
	v["wait"] = float(spec["interval_sec"]) * rng.randf_range(0.8, 1.3)
	v["aim_rad"] = sim.yaw_from_direction(to - from)
	v["fired_at"] = sim.sector_time
	var off := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * range_m * 0.013 # assumption: burst from a short halt
	var vehicle: bool = String(target["id"]).begins_with("armor_")
	sim._launch({
		"impact_pos": Vector3(to.x + off.x, 0.0, to.z + off.y), "from": from, "flight_remaining": range_m / 900.0, "faction": v["faction"],
		"scale": float(spec["gun_scale"]), "kind": "grenade", "anti_armor": 12.0 if vehicle else 0.0
	})
	if not sim.resting:
		AudioAcoustics.queue_world_sound("mg_burst", from, 1.3)

## What the gunner fires at: the other vehicle first, then the nearest man his own infantry can see.
func _target(v: Dictionary, spec: Dictionary) -> Dictionary:
	var from := eye(v)
	var foe := vehicle_of("enemy" if v["faction"] == "friendly" else "friendly")
	if not foe.is_empty() and can_see_vehicle(from, foe, float(spec["range_m"])):
		return foe
	var pointed_out: Dictionary = {}
	for ent in sim.entities.values():
		if ent["kind"] == "infantry" and ent["faction"] == v["faction"] and ent["status"] == "ok":
			for id in ent["visible"]:
				pointed_out[id] = true
	var best: Dictionary = {}
	var nearest := float(spec["range_m"])
	for id in pointed_out:
		var other: Dictionary = sim.entities.get(id, {})
		if other.is_empty() or other["status"] != "ok":
			continue
		var d := from.distance_to(other["pos"])
		if d < nearest and d > 12.0 and sim.terrain.has_line_of_sight(from, sim.infantry.eye_pos(other), sim.smokes):
			nearest = d
			best = other
	return best

func can_see_vehicle(from: Vector3, v: Dictionary, range_m: float) -> bool:
	return from.distance_to(v["pos"]) <= range_m and sim.terrain.has_line_of_sight(from, eye(v), sim.smokes)

## Squad leaders on the other side report a vehicle in view, at comms latency like any contact (D12).
func _be_seen(v: Dictionary, dt: float) -> void:
	v["seen_in"] = float(v["seen_in"]) - dt
	if float(v["seen_in"]) > 0.0:
		return
	v["seen_in"] = 3.0
	var reach := 420.0 * lerpf(0.35, 1.0, EraLoader.sight(GameState.sim_seconds))
	for id in sim.squad_ids("enemy" if v["faction"] == "friendly" else "friendly"):
		var leader: Dictionary = sim.get_squad_leader(id)
		if not leader.is_empty() and can_see_vehicle(sim.infantry.eye_pos(leader), v, reach):
			sim.report_contact(leader, v)
			return

## The crew tells its own headquarters where it is, at comms latency like the squads (D12).
func report() -> void:
	if EraLoader.armor().is_empty():
		return
	var v := vehicle_of("friendly")
	var status := {"squad": "armor_friendly", "running": not v.is_empty(), "strength": 0, "suppression": 0.0}
	if not v.is_empty():
		status["pos"] = Vector2(v["pos"].x, v["pos"].z)
		status["health"] = float(v["health"])
	sim._pending_reports.append({"kind": "status", "deliver_in_sec": maxf(0.0, sim.comms_latency_sec()), "status": status})

## Called for every burst in the sector.
func on_blast(at: Vector2, shell: Dictionary) -> void:
	for side in SIDES:
		var v := vehicle_of(side)
		if v.is_empty():
			continue
		var d := Vector2(v["pos"].x, v["pos"].z).distance_to(at)
		if shell["kind"] == "grenade":
			if d <= CHARGE_M and shell["faction"] != side:
				hurt(v, float(shell.get("anti_armor", 0.0)))
			continue
		var scale := float(shell["scale"])
		if d <= DIRECT_M * scale:
			hurt(v, DIRECT_DAMAGE * scale)
		elif d <= NEAR_M * scale:
			hurt(v, NEAR_DAMAGE * scale)

func hurt(v: Dictionary, amount: float) -> void:
	v["health"] = float(v["health"]) - amount
	if float(v["health"]) > 0.0:
		return
	v["status"] = "wreck"
	v["replace_in"] = float(EraLoader.armor().get("replace_sec", 1200.0))
	wrecks.append({"pos": v["pos"], "yaw_rad": v["yaw_rad"], "tracked": bool(EraLoader.armor().get("tracked", true)), "side": v["faction"], "at_sec": sim.sector_time})
	if wrecks.size() > MAX_WRECKS:
		wrecks.pop_front()
	var at := Vector2(v["pos"].x, v["pos"].z)
	if not sim.resting:
		sim.explosion.emit({"pos": v["pos"], "scale": 0.7, "kind": "81mm"})
		AudioAcoustics.queue_world_sound("81mm_impact", v["pos"], 0.8)
	if v["faction"] == "friendly":
		GameState.post_radio("Command", "Our %s is burning." % String(v["display_name"]).to_lower(), "CASUALTY", SectorLayout.grid_ref(at))
	elif sim.perceived_contacts.has(v["id"]):
		GameState.post_radio("Command", "Enemy %s destroyed." % String(v["display_name"]).to_lower(), "CONTACT", SectorLayout.grid_ref(at))
	sim.perceived_contacts.erase(v["id"])
	sim.enemy_perceived_contacts.erase(v["id"])
