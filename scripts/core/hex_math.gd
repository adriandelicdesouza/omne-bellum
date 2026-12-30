class_name HexMath
extends RefCounted
## Pure pointy-top axial (q, r) / cube (q, r, s) hexagon math for Omne Bellum (A3, D21).
## Coordinate convention (D15): +X east, +Y south (+Z in 3D), -Y north (-Z in 3D).
## All distances are in meters; hex_radius_m is the circumradius (center to vertex).

const SQRT3: float = 1.7320508075688772
const SQRT3_HALF: float = 0.8660254037844386
const SQRT3_THIRD: float = 0.5773502691896258
const TWO_THIRDS: float = 0.6666666666666666
const ONE_THIRD: float = 0.3333333333333333

## Six pointy-top axial directions in counter-clockwise geographic order:
## 0: E, 1: NE, 2: NW, 3: W, 4: SW, 5: SE.
const DIRS: Array[Vector2i] = [
	Vector2i(1, 0),   # 0: E
	Vector2i(1, -1),  # 1: NE
	Vector2i(0, -1),  # 2: NW
	Vector2i(-1, 0),  # 3: W
	Vector2i(-1, 1),  # 4: SW
	Vector2i(0, 1),   # 5: SE
]

const DIR_NAMES: Array[String] = ["E", "NE", "NW", "W", "SW", "SE"]

const MAX_SEARCH_NODES: int = 65536


## Converts axial (q, r) to cube (q, r, s) with q + r + s == 0.
static func axial_to_cube(coord: Vector2i) -> Vector3i:
	return Vector3i(coord.x, coord.y, -coord.x - coord.y)


## Converts cube (q, r, s) to axial (q, r).
static func cube_to_axial(cube: Vector3i) -> Vector2i:
	return Vector2i(cube.x, cube.y)


## Hex grid step distance between two axial coordinates.
static func distance(a: Vector2i, b: Vector2i) -> int:
	var dq: int = a.x - b.x
	var dr: int = a.y - b.y
	var ds: int = -dq - dr
	return (absi(dq) + absi(dr) + absi(ds)) >> 1


## Returns the single neighbor of coord in direction dir_idx (wrapped mod 6).
static func neighbor(coord: Vector2i, dir_idx: int) -> Vector2i:
	return coord + DIRS[posmod(dir_idx, 6)]


## Returns all 6 axial neighbors of coord in DIRS order (E, NE, NW, W, SW, SE).
static func neighbors(coord: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	out.resize(6)
	for i in range(6):
		out[i] = coord + DIRS[i]
	return out


## Returns the opposite direction index in 0..5 (E<->W, NE<->SW, NW<->SE).
static func opposite_dir(dir_idx: int) -> int:
	return (posmod(dir_idx, 6) + 3) % 6


## Returns the direction index 0..5 from a to b if they are adjacent, or -1 otherwise.
static func dir_index(from_coord: Vector2i, to_coord: Vector2i) -> int:
	var delta: Vector2i = to_coord - from_coord
	for i in range(6):
		if DIRS[i] == delta:
			return i
	return -1


## Returns all axial coordinates at exact hex distance `radius` from `center`.
static func ring(center: Vector2i, radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if radius < 0:
		return out
	if radius == 0:
		out.append(center)
		return out
	var cur: Vector2i = center + DIRS[4] * radius
	for dir_idx in range(6):
		var step: Vector2i = DIRS[dir_idx]
		for _step_i in range(radius):
			out.append(cur)
			cur += step
	return out


## Returns all axial coordinates within `max_radius` of `center`, ring by ring.
## Exact element count is 1 + 3 * max_radius * (max_radius + 1) for max_radius >= 0.
static func spiral(center: Vector2i, max_radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if max_radius < 0:
		return out
	out.append(center)
	for r in range(1, max_radius + 1):
		out.append_array(ring(center, r))
	return out


## Projects axial (q, r) to 2D world coordinates in meters (+X east, +Y south).
## `hex_radius_m` is the circumradius (center to pointy corner).
static func to_world_2d(coord: Vector2i, hex_radius_m: float) -> Vector2:
	var x: float = hex_radius_m * (SQRT3 * float(coord.x) + SQRT3_HALF * float(coord.y))
	var y: float = hex_radius_m * (1.5 * float(coord.y))
	return Vector2(x, y)


## Projects a 2D world position in meters back to the containing axial hex using cube rounding.
static func from_world_2d(pos: Vector2, hex_radius_m: float) -> Vector2i:
	if hex_radius_m <= 0.0:
		return Vector2i.ZERO
	var qf: float = (SQRT3_THIRD * pos.x - ONE_THIRD * pos.y) / hex_radius_m
	var rf: float = (TWO_THIRDS * pos.y) / hex_radius_m
	return _cube_round(qf, rf, -qf - rf)


## Exact midpoint of hex edge `dir_idx` in local meter coordinates relative to hex center.
## Guarantees to_world_2d(A, R) + gate_local_pos(d, R) == to_world_2d(B, R) + gate_local_pos(opposite_dir(d), R)
## for adjacent hexes A and B = A + DIRS[d].
static func gate_local_pos(dir_idx: int, hex_radius_m: float) -> Vector2:
	var d: int = posmod(dir_idx, 6)
	return to_world_2d(DIRS[d], hex_radius_m) * 0.5


## Returns the 6 pointy-top corner positions in local meter coordinates relative to hex center.
## Vertex k lies at angle (30 - 60*k) degrees in (+X east, +Y south) screen/XZ coordinates.
static func corners_local(hex_radius_m: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(6)
	for k in range(6):
		var angle_rad: float = deg_to_rad(30.0 - 60.0 * float(k))
		out[k] = Vector2(cos(angle_rad) * hex_radius_m, sin(angle_rad) * hex_radius_m)
	return out


## Returns the hexes along a straight line from `a` to `b` (inclusive) via cube lerp + rounding.
static func line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var n: int = distance(a, b)
	if n == 0:
		out.append(a)
		return out
	var aq: float = float(a.x) + 1e-6
	var ar: float = float(a.y) + 2e-6
	var as_val: float = float(-a.x - a.y) - 3e-6
	var bq: float = float(b.x) + 1e-6
	var br: float = float(b.y) + 2e-6
	var bs_val: float = float(-b.x - b.y) - 3e-6
	for i in range(n + 1):
		var t: float = float(i) / float(n)
		out.append(_cube_round(lerpf(aq, bq, t), lerpf(ar, br, t), lerpf(as_val, bs_val, t)))
	return out


## Stable string key for serialization ("q,r").
static func coord_key(coord: Vector2i) -> String:
	return "%d,%d" % [coord.x, coord.y]


## Parses a serialized "q,r" key strictly, rejecting malformed or non-integer strings.
## Returns {"ok": bool, "coord": Vector2i}.
static func try_parse_coord_key(key: String) -> Dictionary:
	var parts: PackedStringArray = key.split(",")
	if parts.size() != 2:
		return {"ok": false, "coord": Vector2i.ZERO}
	var qs: String = parts[0].strip_edges()
	var rs: String = parts[1].strip_edges()
	if not qs.is_valid_int() or not rs.is_valid_int():
		return {"ok": false, "coord": Vector2i.ZERO}
	return {"ok": true, "coord": Vector2i(qs.to_int(), rs.to_int())}


## Parses a serialized "q,r" key back to Vector2i (returns Vector2i.ZERO on malformed input).
static func parse_coord_key(key: String) -> Vector2i:
	return try_parse_coord_key(key)["coord"]


## Deterministic A* pathfinding over axial hexes.
## - `passable_fn`: Callable(coord: Vector2i) -> bool OR Callable(from: Vector2i, to: Vector2i) -> bool.
##   For 2-arg transition predicates (e.g. world.has_road_between), self-loops (a, a) are never queried.
## - `cost_fn`: Callable(from: Vector2i, to: Vector2i) -> float OR Callable(coord: Vector2i) -> float.
## - `min_step_cost`: lower bound on per-step movement cost (> 0.0) used to scale the heuristic
##   admissibly (h = distance * min_step_cost) and clamp step costs for guaranteed optimality.
## Returns the inclusive path [start, ..., goal], or an empty Array[Vector2i] if unreachable.
static func astar(
	start: Vector2i,
	goal: Vector2i,
	passable_fn: Callable,
	cost_fn: Callable = Callable(),
	min_step_cost: float = 1.0
) -> Array[Vector2i]:
	var empty: Array[Vector2i] = []
	var floor_cost: float = maxf(0.001, min_step_cost)
	var has_pass: bool = passable_fn.is_valid()
	var pass_two_arg: bool = has_pass and passable_fn.get_argument_count() >= 2
	var has_cost: bool = cost_fn.is_valid()
	var cost_two_arg: bool = has_cost and cost_fn.get_argument_count() >= 2

	# Only check node passability upfront for 1-arg node predicates; never query (a, a) self-loops on 2-arg edge predicates.
	if has_pass and not pass_two_arg:
		if not bool(passable_fn.call(start)) or not bool(passable_fn.call(goal)):
			return empty

	if start == goal:
		var single: Array[Vector2i] = [start]
		return single

	# Min-heap entries: [f_score: float, h_score: float, q: int, r: int, g_score: float]
	var heap: Array = []
	var came_from: Dictionary = {}
	var g_scores: Dictionary = {start: 0.0}
	var closed: Dictionary = {}

	var h0: float = float(distance(start, goal)) * floor_cost
	_heap_push(heap, [h0, h0, start.x, start.y, 0.0])

	var expanded: int = 0
	while not heap.is_empty() and expanded < MAX_SEARCH_NODES:
		var top: Array = _heap_pop(heap)
		var cur := Vector2i(int(top[2]), int(top[3]))
		var popped_g: float = float(top[4])

		if closed.has(cur):
			continue
		if popped_g > float(g_scores.get(cur, INF)):
			continue

		if cur == goal:
			return _reconstruct_path(came_from, goal)

		closed[cur] = true
		expanded += 1

		for i in range(6):
			var nxt: Vector2i = cur + DIRS[i]
			if closed.has(nxt):
				continue
			if has_pass:
				var ok: bool = bool(passable_fn.call(cur, nxt)) if pass_two_arg else bool(passable_fn.call(nxt))
				if not ok:
					continue

			var step_cost: float = maxf(floor_cost, 1.0)
			if has_cost:
				var raw_cost: float = float(cost_fn.call(cur, nxt)) if cost_two_arg else float(cost_fn.call(nxt))
				step_cost = maxf(floor_cost, raw_cost)

			var tentative_g: float = popped_g + step_cost
			if tentative_g < float(g_scores.get(nxt, INF)) - 1e-9:
				g_scores[nxt] = tentative_g
				came_from[nxt] = cur
				var h: float = float(distance(nxt, goal)) * floor_cost
				_heap_push(heap, [tentative_g + h, h, nxt.x, nxt.y, tentative_g])

	return empty


## BFS flood-fill from `source_coords` over passable hexes for encirclement / supply-line cutoff detection.
## - `passable_fn`: Callable(coord: Vector2i) -> bool OR Callable(from: Vector2i, to: Vector2i) -> bool.
##   For 2-arg transition predicates, sources are seeded at distance 0 without testing (src, src) self-loops.
## Returns a Dictionary mapping every supplied Vector2i -> true.
static func find_supplied_hexes(source_coords: Array[Vector2i], passable_fn: Callable) -> Dictionary:
	var dists: Dictionary = find_supply_distances(source_coords, passable_fn)
	var supplied: Dictionary = {}
	for coord in dists.keys():
		supplied[coord] = true
	return supplied


## BFS flood-fill returning Dictionary mapping every reachable Vector2i -> int hop distance from nearest source.
static func find_supply_distances(source_coords: Array[Vector2i], passable_fn: Callable) -> Dictionary:
	var dists: Dictionary = {}
	var has_pass: bool = passable_fn.is_valid()
	var pass_two_arg: bool = has_pass and passable_fn.get_argument_count() >= 2

	var queue: Array[Vector2i] = []
	for src in source_coords:
		if dists.has(src):
			continue
		if has_pass and not pass_two_arg:
			if not bool(passable_fn.call(src)):
				continue
		dists[src] = 0
		queue.append(src)

	if not has_pass:
		return dists

	var head: int = 0
	while head < queue.size() and dists.size() < MAX_SEARCH_NODES:
		var cur: Vector2i = queue[head]
		head += 1
		var next_dist: int = int(dists[cur]) + 1
		for i in range(6):
			var nxt: Vector2i = cur + DIRS[i]
			if dists.has(nxt):
				continue
			var ok: bool = bool(passable_fn.call(cur, nxt)) if pass_two_arg else bool(passable_fn.call(nxt))
			if not ok:
				continue
			dists[nxt] = next_dist
			queue.append(nxt)

	return dists


static func _cube_round(qf: float, rf: float, sf: float) -> Vector2i:
	var rq: int = roundi(qf)
	var rr: int = roundi(rf)
	var rs: int = roundi(sf)
	var dq: float = absf(float(rq) - qf)
	var dr: float = absf(float(rr) - rf)
	var ds: float = absf(float(rs) - sf)
	if dq > dr and dq > ds:
		rq = -rr - rs
	elif dr > ds:
		rr = -rq - rs
	return Vector2i(rq, rr)


static func _reconstruct_path(came_from: Dictionary, goal: Vector2i) -> Array[Vector2i]:
	var rev: Array[Vector2i] = []
	var cur: Vector2i = goal
	rev.append(cur)
	while came_from.has(cur):
		cur = came_from[cur]
		rev.append(cur)
	rev.reverse()
	return rev


static func _heap_less(a: Array, b: Array) -> bool:
	var fa: float = float(a[0])
	var fb: float = float(b[0])
	if fa != fb:
		return fa < fb
	var ha: float = float(a[1])
	var hb: float = float(b[1])
	if ha != hb:
		return ha < hb
	if int(a[2]) != int(b[2]):
		return int(a[2]) < int(b[2])
	return int(a[3]) < int(b[3])


static func _heap_push(heap: Array, item: Array) -> void:
	heap.append(item)
	var idx: int = heap.size() - 1
	while idx > 0:
		var parent: int = (idx - 1) >> 1
		if _heap_less(heap[idx], heap[parent]):
			var tmp: Array = heap[parent]
			heap[parent] = heap[idx]
			heap[idx] = tmp
			idx = parent
		else:
			break


static func _heap_pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if not heap.is_empty():
		heap[0] = last
		var idx: int = 0
		var n: int = heap.size()
		while true:
			var left: int = (idx << 1) + 1
			var right: int = left + 1
			var smallest: int = idx
			if left < n and _heap_less(heap[left], heap[smallest]):
				smallest = left
			if right < n and _heap_less(heap[right], heap[smallest]):
				smallest = right
			if smallest != idx:
				var tmp: Array = heap[idx]
				heap[idx] = heap[smallest]
				heap[smallest] = tmp
				idx = smallest
			else:
				break
	return top
