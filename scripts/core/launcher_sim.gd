class_name LauncherSim
extends RefCounted
## The squad's own explosive weapon (D8): a rifle grenade in 1944, a rocket or grenade launcher later.
## Both sides use it on men in cover they can see, and both draw its rounds from real crates.

# assumption: an M9A1-style grenade from a rifle launcher: about 50 m/s, aimed fire out to 180 m, and
# roughly a third of the danger radius of a 105 mm shell
const DEFAULT: Dictionary = {
	"display_name": "Rifle grenade", "min_range_m": 40.0, "max_range_m": 180.0, "speed_mps": 50.0,
	"scale": 0.3, "interval_sec": 14.0, "scatter_m": 4.0, "rounds_per_crate": 4
}
const COVER_WORTH_IT: float = 0.35 # nobody spends one on a man in the open
const ROLE: String = "Rifleman"

static func spec(era: Dictionary) -> Dictionary:
	var out := DEFAULT.duplicate()
	out.merge(era.get("launcher", {}), true)
	return out

## Fires at most one round per ready squad. Call about once a second.
static func tick(sim: Node, dt: float) -> void:
	var launcher := spec(EraLoader.active_era)
	for squad in sim.squads.values():
		squad["launcher_wait"] = maxf(0.0, float(squad.get("launcher_wait", 0.0)) - dt)
		if float(squad["launcher_wait"]) > 0.0 or bool(squad.get("hold_fire", false)):
			continue
		if int(squad["heavy_rounds"]) <= 0:
			squad["launcher_wait"] = 10.0
			if sim.draw_crate(squad["faction"], "heavy"):
				squad["heavy_rounds"] = int(launcher["rounds_per_crate"])
			continue
		for ent in sim.get_squad_members(squad["id"]):
			if _may_fire(sim, ent, launcher):
				_fire(sim, ent, squad, launcher)
				break

static func _may_fire(sim: Node, ent: Dictionary, launcher: Dictionary) -> bool:
	if ent["role"] != ROLE or ent["controller"] != "AI" or ent["moving"] or float(ent["handoff_grace_sec"]) > 0.0 or float(ent["suppression"]) > 0.5:
		return false
	var target: Dictionary = sim.entities.get(ent["fire_target"], {})
	if target.is_empty() or target["status"] != "ok" or not (ent["visible"] as Array).has(target["id"]) or float(target["cover"]) < COVER_WORTH_IT:
		return false
	var range_m := (ent["pos"] as Vector3).distance_to(target["pos"])
	return range_m >= float(launcher["min_range_m"]) and range_m <= float(launcher["max_range_m"])

static func _fire(sim: Node, ent: Dictionary, squad: Dictionary, launcher: Dictionary) -> void:
	var rng: RandomNumberGenerator = sim.infantry.rng
	var target: Dictionary = sim.entities[ent["fire_target"]]
	squad["heavy_rounds"] = int(squad["heavy_rounds"]) - 1
	squad["launcher_wait"] = float(launcher["interval_sec"]) * rng.randf_range(0.8, 1.6)
	ent["last_shot_sec"] = sim.sector_time
	ent["cooldown"] = 3.0
	var off := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * float(launcher["scatter_m"]) * (1.0 + float(ent["suppression"]))
	var range_m := (ent["pos"] as Vector3).distance_to(target["pos"])
	sim._launch({
		"impact_pos": Vector3(target["pos"].x + off.x, 0.0, target["pos"].z + off.y), "from": sim.infantry.eye_pos(ent),
		"flight_remaining": range_m / float(launcher["speed_mps"]), "faction": ent["faction"], "scale": float(launcher["scale"]), "kind": "grenade"
	})
	if not sim.resting:
		AudioAcoustics.queue_world_sound("launcher", ent["pos"], 0.8)
