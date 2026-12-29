class_name Fieldworks
extends RefCounted
## The full set of field fortifications (D17, docs/04). Each is a sketched line with a kind, a price in
## crates of building materials and an amount of digging, and shares one record format with trenches,
## so orders, saves, repair and collapse work the same for all of them.

## crate_m: metres one crate covers. effort: digging per metre, with an open trench as 1.
# assumption: costs, efforts and protection are tuning values that keep each work worth its price
const KINDS: Dictionary = {
	"trench": {"label": "Trench", "crate_m": 12.0, "effort": 1.0, "min": 4.0, "max": 36.0, "about": "Deep cover for a squad. Slow to dig."},
	"sandbags": {"label": "Sandbag wall", "crate_m": 8.0, "effort": 0.45, "min": 3.0, "max": 24.0, "about": "Quick cover from the front. Shells knock it down."},
	"wire": {"label": "Wire belt", "crate_m": 15.0, "effort": 0.30, "min": 6.0, "max": 48.0, "about": "Holds up anyone who crosses it, ours too."},
	"pit": {"label": "Weapon pit", "crate_m": 4.0, "effort": 1.1, "min": 4.0, "max": 4.0, "about": "A round pit for a machine gun and its crew."},
	"bunker": {"label": "Bunker", "crate_m": 1.0, "effort": 3.0, "min": 5.0, "max": 5.0, "about": "Timber and earth overhead. Stops splinters and all but a direct hit."},
	"netting": {"label": "Camouflage netting", "crate_m": 12.0, "effort": 0.25, "min": 4.0, "max": 24.0, "about": "Hides men below from sight and from the air."}
}
const ORDER: Array[String] = ["trench", "sandbags", "wire", "pit", "bunker", "netting"]
const REPAIR_PER_CRATE: float = 0.5
const COLLAPSE_DAMAGE: float = 60.0
const WIRE_SPEED: float = 0.18
const WALL_SPEED: float = 0.45
const NET_DETECTION: float = 0.6
## Integrity lost to a 105 mm shell bursting on the work; falls off to nothing at `reach` metres.
# assumption: two or three direct hits ruin a trench bay, one ruins netting
const HIT: Dictionary = {
	"trench": Vector2(0.35, 4.5), "sandbags": Vector2(0.60, 5.0), "wire": Vector2(0.45, 5.0),
	"pit": Vector2(0.50, 4.0), "bunker": Vector2(0.40, 3.5), "netting": Vector2(1.0, 9.0)
}

static func kind_of(bp: Dictionary) -> String:
	return String(bp.get("kind", "trench")) # saves from before the other works existed hold only trenches

static func spec(bp: Dictionary) -> Dictionary:
	return KINDS[kind_of(bp)]

static func integrity(bp: Dictionary) -> float:
	return float(bp.get("integrity", 1.0))

static func is_spot(kind: String) -> bool:
	return float(KINDS[kind]["min"]) == float(KINDS[kind]["max"])

static func crates_for(kind: String, length_m: float) -> int:
	return ceili(length_m / float(KINDS[kind]["crate_m"]))

## What a shell does to a work `distance_m` from its centre line. Returns the integrity lost.
static func shell_wear(kind: String, distance_m: float, scale: float) -> float:
	var hit: Vector2 = HIT[kind]
	return hit.x * scale * maxf(0.0, 1.0 - distance_m / (hit.y * scale))

## Protection from direct fire for a man at p facing fire from `threat`, before wear.
static func cover(w: Dictionary, p: Vector2, threat: Vector2) -> float:
	var k: float = w["progress"]
	if k <= 0.2:
		return 0.0
	var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, w["a"], w["b"]))
	var sound := lerpf(0.55, 1.0, integrity(w))
	match kind_of(w):
		"trench":
			return (0.35 + 0.5 * k) * sound if d < 1.2 else 0.0
		"sandbags": # only from the far side of the wall
			var on_wall := Geometry2D.get_closest_point_to_segment(p, w["a"], w["b"])
			return 0.72 * k * sound if d < 2.4 and (threat == Vector2.ZERO or (on_wall - p).dot(threat) > 0.0) else 0.0
		"pit":
			return 0.78 * k * sound if p.distance_to((w["a"] + w["b"]) * 0.5) < 2.0 else 0.0
		"bunker":
			return 0.93 * k * sound if p.distance_to((w["a"] + w["b"]) * 0.5) < 2.4 else 0.0
	return 0.0

## Share of a blast's splinters stopped from above.
static func overhead(w: Dictionary, p: Vector2) -> float:
	if kind_of(w) != "bunker" or not bool(w["excavated"]):
		return 0.0
	return 0.95 * integrity(w) if p.distance_to((w["a"] + w["b"]) * 0.5) < 2.4 else 0.0

## Ground cut away (x) and heaped up (y) at p. Only trenches, pits and bunkers move earth.
static func earth(w: Dictionary, p: Vector2) -> Vector2:
	var k: float = w["progress"]
	if k <= 0.0:
		return Vector2.ZERO
	match kind_of(w):
		"pit":
			var d := p.distance_to((w["a"] + w["b"]) * 0.5)
			return Vector2(0.85 * k * (1.0 - smoothstep(1.3, 1.9, d)), 0.45 * k * maxf(0.0, 1.0 - absf(d - 2.3) / 0.8))
		"bunker":
			var d := p.distance_to((w["a"] + w["b"]) * 0.5)
			return Vector2(0.95 * k * (1.0 - smoothstep(1.7, 2.3, d)), 0.7 * k * maxf(0.0, 1.0 - absf(d - 3.1) / 1.2))
	return Vector2.ZERO
