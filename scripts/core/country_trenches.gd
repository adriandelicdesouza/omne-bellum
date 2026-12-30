class_name CountryTrenches
extends RefCounted
## How trenches work at a base, after the strategy game Defilade (https://en.namu.wiki/w/Defilade): digging costs
## only work, posts are joined to the base by trench, and cover depends on where the fire comes from.
##
## A trench is stored as straight pieces, each an ordinary BaseBuilder structure from `pos` to `end_pos` in metres
## from the middle of its base. Nothing else is stored: what joins what, what is shot up and who fits in is worked
## out here from those records, so a save, the country and a fight in the hexagon can never disagree.

# assumption: every number here is a first tuning value, not a sourced one
const EDGE_M: float = 45.0 ## A trench that comes this close to the middle of a base starts among its houses.
const JOIN_M: float = 2.6 ## Two pieces this close are one trench: the width of a trench.
const POST_M: float = 5.0 ## And a post this close to a trench is reached through it.
const CUT: float = 0.35 ## Below this part of its strength a piece has caved in and nobody gets through.
const CAVED_IN: float = 0.1 ## Shells fill a trench in but never take the ditch away.
const M_A_MAN: float = 1.5 ## Trench one man needs.
const JOINED_WORTH: float = 1.5 ## Men reach a joined trench, and are relieved and supplied in it, under cover.
const ALONG_WORTH: float = 0.25 ## What is left of a trench the enemy fires straight along.
const STRAIGHT_COS: float = 0.94 ## Pieces that bend less than 20 degrees let a blast run on into the next.
const BLAST_ALONG: float = 0.5 ## How much of it.
const POST_GUARD: int = 2 ## Defenders of its own a joined post has,
const POSTS_MOST: int = 6 ## for so many posts.
const POSTS: Array[String] = ["rifle_pillbox", "mg_pillbox", "at_pillbox", "rifle_garrison", "mg_garrison", "at_garrison", "observation_bunker"]
const SNAP_M: float = 4.0
const LINES: Array[String] = ["trench", "trench_connector", "sap"] ## A fire trench, a communication trench and a sap.
const DUG: Array[String] = ["trench", "trench_connector", "sap", "rifle_pit", "dugout"] ## Everything the drawing tool digs.
const ROOM: Dictionary = {"trench": 1.0, "trench_connector": 0.4, "sap": 0.25} ## Part of its length men can fight from.
const QUICK: Dictionary = {"trench_connector": 0.5} ## A way up is narrow and quicker to dig than the catalogue says.
const PIT_MEN: int = 3
const DUGOUT_MEN: int = 10 ## Men who sit out shelling in one dugout,
const DUGOUT_SAVES: float = 0.7 ## and how many of the shells' dead that spares among them.
const SAP_SAVES: float = 0.35 ## Fewer dead among our attackers when a sap reaches as far as a base can build.
const FACING_AHEAD: float = 1.25 ## A trench built to face one way is better within 60 degrees of it,
const FACING_BEHIND: float = 0.6 ## and worse against whoever comes from behind.

## A line the staff digs, as [metres towards the enemy, metres to the right]: a fire trench with bends, and a way up to it.
const FIRE_LINE: Array[Vector2] = [Vector2(84, 0), Vector2(78, 14), Vector2(82, 28), Vector2(74, 42)]
const WAY_UP: Array[Vector2] = [Vector2(44, -2), Vector2(56, 3), Vector2(68, -3), Vector2(84, 0)]


static func is_trench(s: Dictionary) -> bool:
	return LINES.has(s["def_id"])


## Which way a piece was told to face, or nothing when its men look to every side. An angle of exactly 0 is nothing.
static func facing(s: Dictionary) -> Vector2:
	var yaw: float = float(s["yaw_rad"])
	return Vector2(sin(yaw), cos(yaw)) if yaw != 0.0 and s["end_pos"] != Vector3.ZERO else Vector2.ZERO


## The side of a piece its parapet is on: where it faces, or away from the middle of the base.
static func front(s: Dictionary) -> Vector2:
	var e: Array[Vector2] = ends(s)
	var side: Vector2 = (e[1] - e[0]).orthogonal().normalized()
	var way: Vector2 = facing(s)
	if absf(side.dot(way)) < 0.05: # not told, or told to look along itself
		way = (e[0] + e[1]) * 0.5
	return side if side.dot(way) >= 0.0 else -side


## Both ends of a piece. One placed without an end lies along its angle.
static func ends(s: Dictionary) -> Array[Vector2]:
	var a := Vector2(s["pos"].x, s["pos"].z)
	if s["end_pos"] != Vector3.ZERO:
		return [a, Vector2(s["end_pos"].x, s["end_pos"].z)]
	var way := Vector2(sin(float(s["yaw_rad"])), cos(float(s["yaw_rad"]))) * 4.0
	return [a - way, a + way]


static func length(s: Dictionary) -> float:
	var e: Array[Vector2] = ends(s)
	return e[0].distance_to(e[1])


static func is_open(s: Dictionary) -> bool:
	return s["state"] in ["built", "upgrading"] and float(s["hp"]) >= float(s["max_hp"]) * CUT


static func gap(a: Array[Vector2], b: Array[Vector2]) -> float:
	if Geometry2D.segment_intersects_segment(a[0], a[1], b[0], b[1]) != null:
		return 0.0
	var near: PackedVector2Array = Geometry2D.get_closest_points_between_segments(a[0], a[1], b[0], b[1])
	return near[0].distance_to(near[1])


## The ids of every trench piece and post that can be reached from the base under cover. With `planned`, as if
## everything marked out were dug.
static func joined(here: Array, planned: bool = false) -> Dictionary:
	var lines: Array = here.filter(func(s: Dictionary) -> bool: return is_trench(s) and (is_open(s) or (planned and s["state"] != "ruined")))
	var posts: Array = here.filter(func(s: Dictionary) -> bool: return POSTS.has(s["def_id"]) and (s["state"] in ["built", "upgrading"] or (planned and s["state"] != "ruined")))
	var out: Dictionary = {}
	var queue: Array = []
	for s in lines:
		var e: Array[Vector2] = ends(s)
		if Geometry2D.get_closest_point_to_segment(Vector2.ZERO, e[0], e[1]).length() <= EDGE_M:
			out[s["id"]] = true
			queue.append(s)
	while not queue.is_empty():
		var from: Dictionary = queue.pop_back()
		for s in lines + (posts if is_trench(from) else []):
			if not out.has(s["id"]) and _touch(from, s):
				out[s["id"]] = true
				queue.append(s)
	return out


static func _touch(a: Dictionary, b: Dictionary) -> bool:
	if is_trench(a) and is_trench(b):
		return gap(ends(a), ends(b)) <= JOIN_M
	var line: Array[Vector2] = ends(a if is_trench(a) else b)
	var post: Dictionary = b if is_trench(a) else a
	var p := Vector2(post["pos"].x, post["pos"].z)
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, line[0], line[1])) <= POST_M


## 1 when fire comes in square to a line, down to ALONG_WORTH when it comes straight along it.
static func against(a: Vector2, b: Vector2, toward: Vector2) -> float:
	return lerpf(ALONG_WORTH, 1.0, absf((b - a).normalized().cross(toward)))


## Men who find room in the trenches here.
static func room(here: Array) -> int:
	var m: float = 0.0
	for s in here:
		if is_trench(s) and is_open(s):
			m += length(s) * float(ROOM[s["def_id"]])
		elif s["def_id"] == "rifle_pit" and s["state"] == "built":
			m += PIT_MEN * M_A_MAN
	return int(m / M_A_MAN + 0.001)


## The part of the men here who sit out shelling in dugouts that open into a trench.
static func shelter(here: Array, men: float) -> float:
	var lines: Array = here.filter(func(s: Dictionary) -> bool: return is_trench(s) and is_open(s))
	var n: int = here.filter(func(s: Dictionary) -> bool: return s["def_id"] == "dugout" and s["state"] == "built" and lines.any(func(l: Dictionary) -> bool: return _touch(l, s))).size()
	return minf(1.0, float(n * DUGOUT_MEN) / maxf(1.0, men))


## What saps save of the men who attack that way: more, the closer a joined one gets to the enemy.
static func sapped(here: Array, toward: Vector2) -> float:
	var saps: Array = here.filter(func(s: Dictionary) -> bool: return s["def_id"] == "sap" and is_open(s))
	if saps.is_empty():
		return 0.0
	var net: Dictionary = joined(here)
	var far: float = 0.0
	for s in saps:
		if net.has(s["id"]):
			for e in ends(s):
				far = maxf(far, e.dot(toward))
	return SAP_SAVES * clampf(inverse_lerp(FIRE_LINE[0].x, CountryWar.REACH_M, far), 0.0, 1.0)


## What to multiply the worth of each trench piece by: id -> factor. `men` have to fit in all of them together.
static func worths(here: Array, toward: Vector2, men: float) -> Dictionary:
	var out: Dictionary = {}
	var lines: Array = here.filter(is_trench)
	if lines.is_empty():
		return out
	var net: Dictionary = joined(here)
	var fit: float = minf(1.0, float(room(here)) / maxf(1.0, men))
	for s in lines:
		var k: float = fit * (JOINED_WORTH if net.has(s["id"]) else 1.0)
		if toward != Vector2.ZERO and s["end_pos"] != Vector3.ZERO:
			var e: Array[Vector2] = ends(s)
			k *= against(e[0], e[1], toward)
			var way: float = facing(s).dot(toward)
			if way < -0.001:
				k *= FACING_BEHIND
			elif way >= 0.5:
				k *= FACING_AHEAD
		out[s["id"]] = k
	return out


## Posts that have a trench to the base, as far as they count.
static func posts_joined(here: Array) -> int:
	var net: Dictionary = joined(here)
	return mini(POSTS_MOST, here.filter(func(s: Dictionary) -> bool: return POSTS.has(s["def_id"]) and net.has(s["id"])).size())


## The pieces a blast in `hit` runs on into: those that go on from it without a bend.
static func in_line(here: Array, hit: Dictionary) -> Array:
	var e: Array[Vector2] = ends(hit)
	var way: Vector2 = (e[1] - e[0]).normalized()
	return here.filter(func(s: Dictionary) -> bool:
		if s["id"] == hit["id"] or not is_trench(s) or not s["state"] in ["built", "upgrading"]:
			return false
		var o: Array[Vector2] = ends(s)
		return absf((o[1] - o[0]).normalized().dot(way)) >= STRAIGHT_COS and gap(e, o) <= JOIN_M)


## Where a line in hand catches on: the end of a trench, a trench, or the wall of a post.
static func snap(here: Array, at: Vector3) -> Vector3:
	var p := Vector2(at.x, at.z)
	var best: Vector2 = p
	var near: float = SNAP_M
	for s in here:
		if is_trench(s):
			for q in ends(s):
				if p.distance_to(q) < near:
					near = p.distance_to(q)
					best = q
	if near < SNAP_M:
		return Vector3(best.x, 0.0, best.y)
	for s in here:
		var q: Vector2 = p
		if is_trench(s):
			var e: Array[Vector2] = ends(s)
			q = Geometry2D.get_closest_point_to_segment(p, e[0], e[1])
		elif POSTS.has(s["def_id"]):
			var mid := Vector2(s["pos"].x, s["pos"].z)
			if p.distance_to(mid) > SNAP_M + 2.0:
				continue
			var half: float = (BaseCatalog.get_def(s["def_id"])["footprint_m"] as Vector2).x * 0.5
			var side: Vector2 = (p - mid).rotated(float(s["yaw_rad"]))
			side = Vector2(signf(side.x), 0.0) if absf(side.x) > absf(side.y) else Vector2(0.0, signf(side.y) if side.y != 0.0 else 1.0)
			q = mid + (side * half).rotated(-float(s["yaw_rad"]))
		else:
			continue
		if p.distance_to(q) < near:
			near = p.distance_to(q)
			best = q
	return Vector3(best.x, 0.0, best.y)


## Where a dugout goes that is put down near a trench: dug into its back wall, turned to it. Returns [place, angle].
static func dugout_spot(here: Array, at: Vector3) -> Array:
	var p := Vector2(at.x, at.z)
	var near: float = 9.0
	var out: Array = [at, atan2(at.x, at.z)]
	for s in here:
		if not is_trench(s) or length(s) < 4.0:
			continue
		var e: Array[Vector2] = ends(s)
		var q: Vector2 = Geometry2D.get_closest_point_to_segment(p, e[0], e[1])
		if p.distance_to(q) < near:
			near = p.distance_to(q)
			var side: Vector2 = -front(s)
			var spot: Vector2 = q + side * (float((BaseCatalog.peek(s["def_id"])["footprint_m"] as Vector2).x) * 0.5 + 2.0)
			out = [Vector3(spot.x, 0.0, spot.y), atan2(-side.x, -side.y)]
	return out


## The pieces of a full line towards an enemy, the way up to it first, as [from, to].
static func plan(toward: Vector2) -> Array[Array]:
	var right := Vector2(-toward.y, toward.x)
	var out: Array[Array] = []
	var put: Callable = func(line: Array[Vector2], side: float) -> void:
		for i in range(line.size() - 1):
			var a: Vector2 = toward * line[i].x + right * line[i].y * side
			var b: Vector2 = toward * line[i + 1].x + right * line[i + 1].y * side
			out.append([Vector3(a.x, 0.0, a.y), Vector3(b.x, 0.0, b.y)])
	put.call(WAY_UP, 1.0)
	put.call(FIRE_LINE, 1.0)
	put.call(FIRE_LINE, -1.0)
	return out


## What a piece would be worth if it were dug: {joined, men, along}. `along` holds the names of the enemy bases
## `faction` knows of that could fire down its length.
static func outlook(war: CountryWar, faction: String, coord: Vector2i, from: Vector3, to: Vector3) -> Dictionary:
	return outlook_line(war, faction, coord, "trench", PackedVector2Array([Vector2(from.x, from.z), Vector2(to.x, to.z)]))


## The same for a whole line of any kind, given by its corners. It counts as open to fire along it when most of it is.
static func outlook_line(war: CountryWar, faction: String, coord: Vector2i, def_id: String, line: PackedVector2Array) -> Dictionary:
	var planned: Array = []
	var far: float = 0.0
	for i in range(line.size() - 1):
		far += line[i].distance_to(line[i + 1])
		planned.append({"id": "new%d" % i, "def_id": def_id, "pos": Vector3(line[i].x, 0.0, line[i].y), "end_pos": Vector3(line[i + 1].x, 0.0, line[i + 1].y), "yaw_rad": 0.0, "state": "blueprint", "hp": 1.0, "max_hp": 1.0})
	var along: Array[String] = []
	for n in HexMath.neighbors(coord):
		var known: Dictionary = war.world.get_intel_for(faction, n)
		if not known["spotted"] or known["owner"] != war.enemy_of(faction):
			continue
		var worth: float = 0.0
		for i in range(line.size() - 1):
			worth += against(line[i], line[i + 1], HexMath.to_world_2d(n - coord, 1.0).normalized()) * line[i].distance_to(line[i + 1])
		if worth < 0.55 * far:
			along.append(String(war.world.get_region(n)["name"]))
	var net: Dictionary = joined(war.buildings(coord, "", false) + planned, true)
	return {"joined": planned.any(func(s: Dictionary) -> bool: return net.has(s["id"])), "men": int(far * float(ROOM[def_id]) / M_A_MAN + 0.001), "along": along}
