class_name Buildings
extends RefCounted
## What an army can put up behind and along its line. Every kind has a price in crates of building
## materials, an amount of labour, and a job to do once it stands. BaseSim owns the records; this is only
## the catalogue and the sums that depend on nothing else.

## size: metres along and across. crates and labour: what it costs, labour in man-seconds. staff: trade and
## number of men it needs to work. The rest is what it gives: beds, room for crates, units whose orders it handles.
# assumption: prices, labour and effects are tuning values; four engineers put up a hut in about an hour on the clock
const KINDS: Dictionary = {
	"tent": {"label": "Tents", "group": "people", "size": Vector2(9, 6), "crates": 2, "labour": 110.0, "beds": 6,
		"about": "6 beds. Quick to put up."},
	"barracks": {"label": "Barracks", "group": "people", "size": Vector2(16, 7), "crates": 7, "labour": 800.0, "beds": 20, "solid": true,
		"about": "20 beds under a roof."},
	"training": {"label": "Training ground", "group": "people", "size": Vector2(18, 12), "crates": 3, "labour": 260.0,
		"about": "Recruits are ready in half the time, 12 at once."},
	"hospital": {"label": "Field hospital", "group": "people", "size": Vector2(13, 8), "crates": 5, "labour": 520.0, "solid": true, "patients": 6, "staff": ["medical", 1],
		"about": "Treats 6 wounded, who come back within a day. Needs medics."},
	"depot": {"label": "Supply depot", "group": "supply", "size": Vector2(9, 8), "crates": 3, "labour": 240.0, "store": 40,
		"about": "A dump of its own. Squads nearby draw from it, and lorries fill it."},
	"warehouse": {"label": "Warehouse", "group": "supply", "size": Vector2(15, 9), "crates": 6, "labour": 640.0, "room": 90, "solid": true,
		"about": "Room for 90 more crates at the rear depot, so bigger convoys come."},
	"workshop": {"label": "Workshop", "group": "supply", "size": Vector2(12, 8), "crates": 5, "labour": 600.0, "solid": true, "staff": ["mechanics", 1],
		"about": "Turns materials into heavy weapon crates and mends lorries. Needs mechanics."},
	"garage": {"label": "Vehicle garage", "group": "supply", "size": Vector2(13, 9), "crates": 5, "labour": 560.0, "vehicles": 2, "solid": true,
		"about": "Room for two more lorries."},
	"road": {"label": "Road", "group": "supply", "line": true, "min": 12.0, "max": 160.0, "crate_m": 40.0, "labour_m": 3.0, "size": Vector2(4, 4),
		"about": "Lorries and men move faster along it. Drag a line."},
	"command": {"label": "Command post", "group": "command", "size": Vector2(9, 7), "crates": 4, "labour": 420.0, "squads": 3, "solid": true,
		"about": "Keeps orders to 3 more units or platoons quick, and leads a platoon."},
	"signals": {"label": "Signals post", "group": "command", "size": Vector2(6, 5), "crates": 3, "labour": 300.0,
		"about": "Orders and reports get through a quarter faster."},
	"watchtower": {"label": "Watchtower", "group": "command", "size": Vector2(4, 4), "crates": 3, "labour": 280.0, "guards": 1,
		"about": "A guard on top sees far and reports what comes."},
	"gun_position": {"label": "Gun position", "group": "command", "size": Vector2(11, 11), "crates": 4, "labour": 420.0,
		"about": "Room for one more howitzer and its crew."},
	"ammo_store": {"label": "Ammunition store", "group": "command", "size": Vector2(9, 7), "crates": 4, "labour": 460.0, "shells": 24, "solid": true,
		"about": "Earth-covered. Room for 24 more shells at the gun pit."}
}
const GROUPS: Array = [
	["people", "Quarters and care"], ["supply", "Supply and transport"], ["command", "Command and guns"]
]
const START_SHELL_ROOM: int = 30
const REAR_ROOM: int = 200 # assumption: crates the rear depot holds before anyone builds a warehouse
const HQ_BEDS: int = 16
const HQ_SQUADS: int = 2 # assumption: units or platoons headquarters can direct without orders piling up; there is no limit on having more

static func of_group(group: String) -> Array[String]:
	var out: Array[String] = []
	for kind in KINDS:
		if KINDS[kind]["group"] == group:
			out.append(kind)
	return out

static func is_line(kind: String) -> bool:
	return bool(KINDS[kind].get("line", false))

static func crates_for(kind: String, length_m: float = 0.0) -> int:
	return ceili(length_m / float(KINDS[kind]["crate_m"])) if is_line(kind) else int(KINDS[kind]["crates"])

static func labour_for(kind: String, length_m: float = 0.0) -> float:
	return length_m * float(KINDS[kind]["labour_m"]) if is_line(kind) else float(KINDS[kind]["labour"])

## Half the length of the longer side: how far from the middle a man can still touch it.
static func reach(kind: String) -> float:
	var s: Vector2 = KINDS[kind]["size"]
	return maxf(s.x, s.y) * 0.5

static func standing(b: Dictionary) -> bool:
	return bool(b["built"]) and float(b["integrity"]) > 0.25

## Sum of one thing over every standing building, such as beds or room.
static func total(buildings: Dictionary, what: String) -> int:
	var n := 0
	for b in buildings.values():
		if standing(b):
			n += int(KINDS[b["kind"]].get(what, 0))
	return n

static func count(buildings: Dictionary, kind: String) -> int:
	var n := 0
	for b in buildings.values():
		if b["kind"] == kind and standing(b):
			n += 1
	return n

## How far a point is from a building's outline, 0 inside it.
static func distance(b: Dictionary, p: Vector2) -> float:
	if is_line(b["kind"]):
		return p.distance_to(Geometry2D.get_closest_point_to_segment(p, b["a"], b["b"]))
	var local := (p - (b["pos"] as Vector2)).rotated(float(b["yaw"]))
	var half: Vector2 = KINDS[b["kind"]]["size"] * 0.5
	return Vector2(maxf(0.0, absf(local.x) - half.x), maxf(0.0, absf(local.y) - half.y)).length()
