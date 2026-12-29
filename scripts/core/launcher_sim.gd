class_name LauncherSim
extends RefCounted
## The squad's own explosive weapon (D8): a rifle grenade in 1944, a rocket or grenade launcher later.
## Both sides use it on men in cover they can see, and both draw its rounds from real crates.
## `scatter_m` is the spread at the longest range and shrinks in step with the distance. The rocket
## launchers' 5.9 m at 300 m puts 22% of rounds within ArmorSim.CHARGE_M there and 50% at 200 m; the
## published first-round chances against a standing tank are 22% and 51% (RPG-7, after TRADOC Bulletin 3).

# assumption: an M9A1-style grenade from a rifle launcher: about 50 m/s, aimed fire out to 180 m, and
# roughly a third of the danger radius of a 105 mm shell
const DEFAULT: Dictionary = {
	"display_name": "Rifle grenade", "min_range_m": 40.0, "max_range_m": 180.0, "speed_mps": 50.0,
	"scale": 0.3, "interval_sec": 14.0, "scatter_m": 4.0, "rounds_per_crate": 4, "anti_armor": 25.0
}
const COVER_WORTH_IT: float = 0.35 # nobody spends one on a man in the open
# assumption: nor on one man when it may land further off than this; at long range they are for vehicles
const SCATTER_WORTH_IT_M: float = 4.0
const ROLE: String = "Rifleman"

static func spec(era: Dictionary) -> Dictionary:
	var out := DEFAULT.duplicate()
	out.merge(era.get("launcher", {}), true)
	return out

## Fires at most one round per ready squad. Call about once a second.
static func tick(sim: Node, dt: float) -> void:
	var launcher := spec(EraLoader.active_era)
	for squad in sim.squads.values():
		if not Formations.is_line(squad):
			continue
		var tank: Dictionary = sim.armor.vehicle_of("enemy" if squad["faction"] == "friendly" else "friendly")
		squad["launcher_wait"] = maxf(0.0, float(squad.get("launcher_wait", 0.0)) - dt)
		if float(squad["launcher_wait"]) > 0.0 or bool(squad.get("hold_fire", false)):
			continue
		if int(squad["heavy_rounds"]) <= 0:
			squad["launcher_wait"] = 10.0
			if sim.draw_crate(squad["faction"], "heavy"):
				squad["heavy_rounds"] = int(launcher["rounds_per_crate"])
			continue
		for ent in sim.get_squad_members(squad["id"]):
			if not _ready(ent):
				continue
			if not tank.is_empty() and _reaches(ent, tank, launcher) and sim.armor.can_see_vehicle(sim.infantry.eye_pos(ent), tank, float(launcher["max_range_m"])):
				_fire(sim, ent, squad, launcher, tank)
				break
			if _worth_it(sim, ent, launcher):
				_fire(sim, ent, squad, launcher, sim.entities[ent["fire_target"]])
				break

static func scatter(launcher: Dictionary, range_m: float) -> float:
	return float(launcher["scatter_m"]) * range_m / float(launcher["max_range_m"])

static func _ready(ent: Dictionary) -> bool:
	return ent["role"] == ROLE and ent["controller"] == "AI" and not ent["moving"] and float(ent["handoff_grace_sec"]) <= 0.0 and float(ent["suppression"]) <= 0.5

static func _reaches(ent: Dictionary, target: Dictionary, launcher: Dictionary) -> bool:
	var range_m := (ent["pos"] as Vector3).distance_to(target["pos"])
	return range_m >= float(launcher["min_range_m"]) and range_m <= float(launcher["max_range_m"])

## A man in cover is worth a round; a man in the open is left to the rifles.
static func _worth_it(sim: Node, ent: Dictionary, launcher: Dictionary) -> bool:
	var target: Dictionary = sim.entities.get(ent["fire_target"], {})
	if target.is_empty() or target["status"] != "ok" or not (ent["visible"] as Array).has(target["id"]) or float(target["cover"]) < COVER_WORTH_IT:
		return false
	return _reaches(ent, target, launcher) and scatter(launcher, (ent["pos"] as Vector3).distance_to(target["pos"])) <= SCATTER_WORTH_IT_M

static func _fire(sim: Node, ent: Dictionary, squad: Dictionary, launcher: Dictionary, target: Dictionary) -> void:
	var rng: RandomNumberGenerator = sim.infantry.rng
	squad["heavy_rounds"] = int(squad["heavy_rounds"]) - 1
	squad["launcher_wait"] = float(launcher["interval_sec"]) * rng.randf_range(0.8, 1.6)
	ent["last_shot_sec"] = sim.sector_time
	ent["cooldown"] = 3.0
	var range_m := (ent["pos"] as Vector3).distance_to(target["pos"])
	var off := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * scatter(launcher, range_m) * (1.0 + float(ent["suppression"]))
	sim._launch({
		"impact_pos": Vector3(target["pos"].x + off.x, 0.0, target["pos"].z + off.y), "from": sim.infantry.eye_pos(ent),
		"flight_remaining": range_m / float(launcher["speed_mps"]), "faction": ent["faction"], "scale": float(launcher["scale"]), "kind": "grenade", "anti_armor": float(launcher["anti_armor"])
	})
	if not sim.resting:
		AudioAcoustics.queue_world_sound("launcher", ent["pos"], 0.8)
