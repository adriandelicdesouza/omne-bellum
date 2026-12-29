class_name EnemyForce
extends RefCounted
## What the enemy's commander in a sector is like and where his men lie (docs/11). How many he has follows
## from what he brought up (Deployment). It is drawn anew for every sector of every war, and nobody on our
## side is told any of it: headquarters learns only what somebody has seen (D12).

## pace: how long he waits between moves. nerve: sixths of the strength he set for his groups that he
## wants to have before he attacks in earnest. feelers: how often he looks round first. raids: how often he goes for the rear instead of the
## line. shifts: how often a group changes its place.
# assumption: four characters far enough apart to be told from each other in play
const TEMPERS: Dictionary = {
	"wary": {"pace": 1.5, "nerve": 5.2, "feelers": 5, "raids": 0.10, "shifts": 0.35},
	"bold": {"pace": 0.7, "nerve": 3.4, "feelers": 1, "raids": 0.20, "shifts": 0.15},
	"raider": {"pace": 0.8, "nerve": 4.6, "feelers": 6, "raids": 0.65, "shifts": 0.50},
	"patient": {"pace": 1.9, "nerve": 5.0, "feelers": 2, "raids": 0.05, "shifts": 0.10}
}
const APART_M: float = 55.0

static func temper(rng: RandomNumberGenerator) -> String:
	return TEMPERS.keys()[rng.randi() % TEMPERS.size()]

## Places a sensible officer might hold: in the town, along the hedges in front of it, in the wrecked farm
## between the lines, out on a flank, or back along the road. `sites` are the ones a layout names itself.
static func places(rng: RandomNumberGenerator, sites: Array) -> Array[Vector2]:
	var line := (SectorLayout.EAST_1_START + SectorLayout.EAST_2_START) * 0.5
	var out: Array[Vector2] = []
	for site in sites:
		var p: Vector2 = site["pos"]
		if p.x > SectorLayout.MID_NORTH.x - 20.0 and p.x < SectorLayout.VILLAGE.x + 160.0 and absf(p.y - line.y) < 320.0:
			out.append(p)
	out.append_array([
		SectorLayout.VILLAGE, SectorLayout.VILLAGE + Vector2(40.0, -30.0), SectorLayout.EAST_1_START, SectorLayout.EAST_2_START,
		line + Vector2(rng.randf_range(-70.0, -30.0), 0.0),
		SectorLayout.MID_NORTH + Vector2(rng.randf_range(15.0, 60.0), 0.0), SectorLayout.MID_SOUTH + Vector2(rng.randf_range(15.0, 60.0), 0.0),
		line + Vector2(rng.randf_range(-40.0, 40.0), -rng.randf_range(120.0, 210.0)), line + Vector2(rng.randf_range(-40.0, 40.0), rng.randf_range(120.0, 210.0)),
		SectorLayout.VILLAGE + Vector2(rng.randf_range(70.0, 130.0), rng.randf_range(-60.0, 60.0))
	])
	for i in range(out.size() - 1, 0, -1): # Fisher-Yates
		var k := rng.randi() % (i + 1)
		var swap := out[i]
		out[i] = out[k]
		out[k] = swap
	return out

## One more place, apart from those already held. The town is the likeliest, but never certain.
static func home(rng: RandomNumberGenerator, taken: Array[Vector2], sites: Array = []) -> Vector2:
	var choice := places(rng, sites)
	if rng.randf() < 0.45:
		choice.push_front(SectorLayout.VILLAGE)
	for p in choice:
		var at := p + Vector2(rng.randf_range(-12.0, 12.0), rng.randf_range(-12.0, 12.0))
		if taken.all(func(t: Vector2) -> bool: return t.distance_to(at) > APART_M) and SectorTerrain.shared().obstacle_at(at.x, at.y) != SectorTerrain.Obstacle.BUILDING and SectorTerrain.shared().depth_at(at) <= 0.0:
			return at
	return choice[0] + Vector2(30.0 * taken.size(), 20.0)

static func homes_of(squads: Dictionary) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for squad in squads.values():
		if squad["faction"] == "enemy":
			out.append(squad.get("home", squad["target"]))
	return out

## Hours on the clock before he first does something, around what the player chose. It can come almost at
## once or long after everybody has stopped waiting for it.
static func first_move_hours(rng: RandomNumberGenerator, usual: float) -> float:
	return usual * rng.randf_range(0.15, 2.1)
