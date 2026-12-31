class_name BaScene
extends RefCounted
## What stands about and can be heard: solid boxes (walls, buildings, rocks), trees, and the ground's
## height. A game fills this from its own world; the sandbox from presets. Nothing here is a "reverb
## preset": the echo and the muffling come out of these shapes.
##
## Sources:
## Barrier: Maekawa, 10 log10(3 + 20 N) with N = 2 x path difference / wavelength, capped at 24 dB.
## Foliage: ISO 9613-2 table A.1, dB a metre through dense leaves, per octave from 63 Hz.

const FOLIAGE_DB_M: Array[float] = [0.02, 0.03, 0.04, 0.05, 0.06, 0.08, 0.09, 0.12]
## How much of a sound each material sends back (pressure), and what it takes of the high end of it.
## assumption: ordinary handbook absorption turned into one number each.
const SURFACES: Dictionary = {
	"earth": {"reflect": 0.45, "lp_hz": 3500.0, "soft": true},
	"grass": {"reflect": 0.35, "lp_hz": 2500.0, "soft": true},
	"snow": {"reflect": 0.15, "lp_hz": 1500.0, "soft": true},
	"sand": {"reflect": 0.35, "lp_hz": 2000.0, "soft": true},
	"stone": {"reflect": 0.90, "lp_hz": 9000.0, "soft": false},
	"brick": {"reflect": 0.85, "lp_hz": 7000.0, "soft": false},
	"wood": {"reflect": 0.65, "lp_hz": 5000.0, "soft": false},
	"steel": {"reflect": 0.92, "lp_hz": 11000.0, "soft": false},
	"water": {"reflect": 0.95, "lp_hz": 12000.0, "soft": false},
	"leaf": {"reflect": 0.20, "lp_hz": 2500.0, "soft": true},
}

var boxes: Array[Dictionary] = [] ## {c, half, yaw, mat}
var trees: Array[Dictionary] = [] ## {pos (foot), size (height, m)}
var ground_mat: String = "grass"
var height_of: Callable = Callable() ## (x, z) -> height; flat at 0 without one.
var reflect_scale: float = 1.0 ## Turns every echo up or down.
var tail_db: float = 0.0 ## Turns the late answer up or down.

const CELL_M: float = 16.0

var _probe_at := Vector3.INF
var _probe: Dictionary = {}
## Which boxes and trees stand in which square of ground, so that a game's thousands of them are not all
## looked at for every shot.
var _box_cells: Dictionary = {}
var _tree_cells: Dictionary = {}
var _indexed := Vector2i.ZERO

func add_box(centre: Vector3, size: Vector3, yaw: float = 0.0, mat: String = "brick") -> void:
	boxes.append({"c": centre, "half": size * 0.5, "yaw": yaw, "mat": mat})
	_probe_at = Vector3.INF

func add_tree(foot: Vector3, size: float) -> void:
	trees.append({"pos": foot, "size": size})
	_probe_at = Vector3.INF

func clear() -> void:
	boxes.clear()
	trees.clear()
	_box_cells.clear()
	_tree_cells.clear()
	_indexed = Vector2i.ZERO
	_probe_at = Vector3.INF

func height(x: float, z: float) -> float:
	return height_of.call(x, z) if height_of.is_valid() else 0.0

static func _file(cells: Dictionary, at: Vector3, r: float, i: int) -> void:
	for x in range(floori((at.x - r) / CELL_M), floori((at.x + r) / CELL_M) + 1):
		for z in range(floori((at.z - r) / CELL_M), floori((at.z + r) / CELL_M) + 1):
			var key := Vector2i(x, z)
			if not cells.has(key):
				cells[key] = PackedInt32Array()
			var list: PackedInt32Array = cells[key]
			list.append(i)
			cells[key] = list

## Takes in what was added since the last look; the arrays may be appended to directly.
func _index() -> void:
	if _indexed.x == boxes.size() and _indexed.y == trees.size():
		return
	if _indexed.x > boxes.size() or _indexed.y > trees.size():
		_box_cells.clear()
		_tree_cells.clear()
		_indexed = Vector2i.ZERO
	for i in range(_indexed.x, boxes.size()):
		var half: Vector3 = boxes[i]["half"]
		_file(_box_cells, boxes[i]["c"], Vector2(half.x, half.z).length() + 0.1, i)
	for i in range(_indexed.y, trees.size()):
		_file(_tree_cells, trees[i]["pos"], float(trees[i]["size"]) * 0.3 + 0.1, i)
	_indexed = Vector2i(boxes.size(), trees.size())
	_probe_at = Vector3.INF

## The squares of ground a segment crosses, in turn.
static func _cells_along(from: Vector3, to: Vector3) -> Array[Vector2i]:
	var cell := Vector2i(floori(from.x / CELL_M), floori(from.z / CELL_M))
	var last := Vector2i(floori(to.x / CELL_M), floori(to.z / CELL_M))
	var out: Array[Vector2i] = [cell]
	var d := Vector2(to.x - from.x, to.z - from.z)
	var way := Vector2i(1 if d.x > 0.0 else -1, 1 if d.y > 0.0 else -1)
	var each := Vector2(CELL_M / maxf(0.000001, absf(d.x)), CELL_M / maxf(0.000001, absf(d.y))) # share of the segment a square takes
	var next := Vector2(((cell.x + (1 if way.x > 0 else 0)) * CELL_M - from.x) / d.x if absf(d.x) > 0.000001 else INF,
		((cell.y + (1 if way.y > 0 else 0)) * CELL_M - from.z) / d.y if absf(d.y) > 0.000001 else INF)
	for _i in range(absi(last.x - cell.x) + absi(last.y - cell.y)):
		if next.x < next.y:
			cell.x += way.x
			next.x += each.x
		else:
			cell.y += way.y
			next.y += each.y
		out.append(cell)
	return out

static func _gather(cells: Dictionary, keys: Array[Vector2i], all: Array[Dictionary]) -> Array[Dictionary]:
	var seen: Dictionary = {}
	var out: Array[Dictionary] = []
	for key in keys:
		if not cells.has(key):
			continue
		for i: int in cells[key]:
			if not seen.has(i):
				seen[i] = true
				out.append(all[i])
	return out

static func _cells_about(at: Vector3, r: float) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for x in range(floori((at.x - r) / CELL_M), floori((at.x + r) / CELL_M) + 1):
		for z in range(floori((at.z - r) / CELL_M), floori((at.z + r) / CELL_M) + 1):
			out.append(Vector2i(x, z))
	return out

func boxes_along(from: Vector3, to: Vector3) -> Array[Dictionary]:
	_index()
	return _gather(_box_cells, _cells_along(from, to), boxes)

func trees_along(from: Vector3, to: Vector3) -> Array[Dictionary]:
	_index()
	return _gather(_tree_cells, _cells_along(from, to), trees)

## Every box within `r` metres of a place, and some a little further.
func boxes_about(at: Vector3, r: float) -> Array[Dictionary]:
	_index()
	return _gather(_box_cells, _cells_about(at, r), boxes)

func trees_about(at: Vector3, r: float) -> Array[Dictionary]:
	_index()
	return _gather(_tree_cells, _cells_about(at, r), trees)

static func surface(mat: String) -> Dictionary:
	return SURFACES.get(mat, SURFACES["earth"])

## Where the segment first enters a box, {pos, mat, normal, box}, or {}.
func hit_box(from: Vector3, to: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var nearest := 2.0
	for box in boxes_along(from, to):
		if box["mat"] == "leaf":
			continue
		var span := _span(box, from, to)
		if span.x < nearest and span.x > 0.0005:
			nearest = span.x
			best = {"pos": from.lerp(to, span.x), "mat": box["mat"], "box": box}
	return best

## Also stops at the ground, sampled along the way.
func trace(from: Vector3, to: Vector3) -> Dictionary:
	var best := hit_box(from, to)
	var most := from.distance_to(best["pos"]) if not best.is_empty() else from.distance_to(to)
	var steps := clampi(int(most / 4.0), 2, 160)
	for i in range(1, steps + 1):
		var p := from.lerp(to, i / float(steps) * most / maxf(0.001, from.distance_to(to)))
		if p.y < height(p.x, p.z) - 0.02:
			return {"pos": p, "mat": ground_mat}
	return best

## The upright faces within 40 m: [point on it, outward normal, box]
func _faces(near: Vector3) -> Array:
	var out: Array = []
	for box in boxes_about(near, 48.0):
		var c: Vector3 = box["c"]
		var half: Vector3 = box["half"]
		if half.y < 0.5 or c.distance_squared_to(near) > 1600.0 + half.length_squared():
			continue
		var turn := Basis(Vector3.UP, float(box["yaw"]))
		for side: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
			var on: Vector3 = c + turn * (side * half)
			if (near - on).dot(turn * side) > 0.0:
				out.append([on, turn * side, box])
	out.sort_custom(func(a: Array, b: Array) -> bool: return (a[0] as Vector3).distance_squared_to(near) < (b[0] as Vector3).distance_squared_to(near))
	return out.slice(0, 10)

## Sound thrown from one wall to another and then to the ear: the slap of a street or a room.
func _second_bounces(out: Array, from: Vector3, ear: Vector3, c: float, direct: float) -> void:
	var faces := _faces(ear)
	for first: Array in faces:
		var n1: Vector3 = first[1]
		var d1 := (from - (first[0] as Vector3)).dot(n1)
		if d1 <= 0.0:
			continue
		var image1 := from - n1 * 2.0 * d1
		for second: Array in faces:
			var n2: Vector3 = second[1]
			var d2 := (image1 - (second[0] as Vector3)).dot(n2)
			if n1.dot(n2) > -0.5 or d2 <= 0.0: # only walls that face each other
				continue
			var image2 := image1 - n2 * 2.0 * d2
			var on2: Variant = _on_face(second, image2, ear)
			if on2 == null or _on_face(first, image1, on2) == null:
				continue
			var way := image2.distance_to(ear)
			var gain := float(surface(first[2]["mat"])["reflect"]) * float(surface(second[2]["mat"])["reflect"]) * direct / way
			if gain > 0.02 and way - direct > 0.3:
				out.append({"late": (way - direct) / c, "gain": minf(0.6, gain), "lp_hz": float(surface(second[2]["mat"])["lp_hz"]) * 0.7, "at": on2})

## Where the line from an image source to `to` crosses a face, or null if it misses it.
func _on_face(face: Array, image: Vector3, to: Vector3) -> Variant:
	var on: Vector3 = face[0]
	var n: Vector3 = face[1]
	var a := (image - on).dot(n)
	var b := (to - on).dot(n)
	if a >= 0.0 or b <= 0.0:
		return null
	var at := image.lerp(to, a / (a - b))
	var box: Dictionary = face[2]
	var local: Vector3 = Basis(Vector3.UP, -float(box["yaw"])) * (at - (box["c"] as Vector3))
	var half: Vector3 = (box["half"] as Vector3) + Vector3.ONE * 0.05
	return at if absf(local.x) <= half.x and absf(local.y) <= half.y and absf(local.z) <= half.z else null

## The share of the segment, [enter, leave], that lies inside a box; [2, 2] if none.
static func _span(box: Dictionary, from: Vector3, to: Vector3) -> Vector2:
	var turn := Basis(Vector3.UP, -float(box["yaw"]))
	var a: Vector3 = turn * (from - (box["c"] as Vector3))
	var d: Vector3 = turn * (to - from)
	var half: Vector3 = box["half"]
	var enter := 0.0
	var leave := 1.0
	for k in range(3):
		if absf(d[k]) < 0.000001:
			if absf(a[k]) > half[k]:
				return Vector2(2.0, 2.0)
			continue
		var t0 := (-half[k] - a[k]) / d[k]
		var t1 := (half[k] - a[k]) / d[k]
		enter = maxf(enter, minf(t0, t1))
		leave = minf(leave, maxf(t0, t1))
		if enter > leave:
			return Vector2(2.0, 2.0)
	return Vector2(enter, leave)

## Loss in each of BaAtmosphere.BANDS for what stands between two places: walls and rising ground (sound
## bends round them, low notes far better than high) and leaves. {db, delta, blocked, leaves_m}
func obstruction(from: Vector3, to: Vector3, c: float) -> Dictionary:
	var db := PackedFloat32Array()
	db.resize(8)
	var delta := 0.0 # how much longer the way round is than the way through
	var direct := from.distance_to(to)
	var edge := to.lerp(from, 0.5) # the place the sound bends round, when something is in the way
	var hedges := 0.0
	for box in boxes_along(from, to):
		var span := _span(box, from, to)
		if span.x > 1.0 or span.y - span.x < 0.00001:
			continue
		if box["mat"] == "leaf": # a hedge muffles as leaves do, it is no wall
			hedges += (span.y - span.x) * direct
			continue
		var round_it := _detour(box, from, to, from.lerp(to, (span.x + span.y) * 0.5))
		if float(round_it[0]) - direct > delta:
			delta = float(round_it[0]) - direct
			edge = round_it[1]
	if height_of.is_valid():
		var steps := clampi(int(direct / 8.0), 3, 100)
		for i in range(1, steps):
			var p := from.lerp(to, i / float(steps))
			var over := height(p.x, p.z) - p.y
			if over > 0.05:
				var top := Vector3(p.x, p.y + over, p.z)
				var longer := from.distance_to(top) + top.distance_to(to) - direct
				if longer > delta:
					delta = longer
					edge = top
	if delta > 0.0005:
		for i in range(8):
			var n := 2.0 * delta * BaAtmosphere.BANDS[i] / c
			db[i] = minf(24.0, 10.0 * log(3.0 + 20.0 * n) / log(10.0))
	var leaves := _leaves(from, to) + hedges
	if leaves > 0.0:
		for i in range(8):
			db[i] += FOLIAGE_DB_M[i] * minf(leaves, 200.0)
	return {"db": db, "delta": delta, "blocked": delta > 0.0005, "leaves_m": leaves, "edge": edge}

## The shortest way over the top or round either side of a box: [its length, the edge it bends at].
static func _detour(box: Dictionary, from: Vector3, to: Vector3, mid: Vector3) -> Array:
	var half: Vector3 = box["half"]
	var c: Vector3 = box["c"]
	var turn := Basis(Vector3.UP, float(box["yaw"]))
	var local: Vector3 = turn.inverse() * (mid - c)
	var best := INF
	var top := c + turn * Vector3(local.x, half.y, local.z)
	best = from.distance_to(top) + top.distance_to(to)
	var at := top
	for sx: float in [-1.0, 1.0]: # round one of the four upright corners, a hair outside it
		for sz: float in [-1.0, 1.0]:
			var corner := c + turn * Vector3(sx * (half.x + 0.02), local.y, sz * (half.z + 0.02))
			var way := from.distance_to(corner) + corner.distance_to(to)
			if way < best and _inside_m(box, from, corner) < 0.01 and _inside_m(box, corner, to) < 0.01:
				best = way
				at = corner
	return [best, at]

static func _inside_m(box: Dictionary, a: Vector3, b: Vector3) -> float:
	var span := _span(box, a, b)
	return 0.0 if span.x > 1.0 else (span.y - span.x) * a.distance_to(b)

## Metres of the segment that run through tree crowns.
func _leaves(from: Vector3, to: Vector3) -> float:
	var ab := to - from
	var total := 0.0
	var flat := Vector2(ab.x, ab.z)
	var flat2 := maxf(0.000001, flat.length_squared())
	for tree in trees_along(from, to): # a crown as an upright drum, from low branches to the top
		var size: float = tree["size"]
		var foot: Vector3 = tree["pos"]
		var r := size * 0.3
		var k := clampf(Vector2(foot.x - from.x, foot.z - from.z).dot(flat) / flat2, 0.0, 1.0)
		var at := from + ab * k
		var off := Vector2(foot.x - at.x, foot.z - at.z).length()
		if off < r and at.y > foot.y + size * 0.08 and at.y < foot.y + size:
			total += 2.0 * sqrt(r * r - off * off) * 0.7 # assumption: a crown is not all leaf
	return total

## What the listener is in: rays cast round and up. {closed: share that meet something within 40 m,
## path: the mean way to it, reflect: the mean the surfaces send back, roof: something overhead}
func surroundings(ear: Vector3) -> Dictionary:
	if ear.distance_squared_to(_probe_at) < 4.0:
		return _probe
	var hits := 0
	var path := 0.0
	var reflect := 0.0
	var rays := 0
	for up: float in [0.05, 0.35, 0.9]:
		for i in range(12):
			var yaw := TAU * (i + up) / 12.0
			var dir := Vector3(cos(yaw), up, sin(yaw)).normalized()
			rays += 1
			var hit := hit_box(ear, ear + dir * 40.0)
			if not hit.is_empty():
				hits += 1
				path += ear.distance_to(hit["pos"])
				reflect += float(surface(hit["mat"])["reflect"])
	var roof := not hit_box(ear, ear + Vector3.UP * 8.0).is_empty()
	var leafy := 0
	for tree in trees_about(ear, 30.0):
		if Vector2(tree["pos"].x - ear.x, tree["pos"].z - ear.z).length_squared() < 900.0:
			leafy += 1
	_probe_at = ear
	_probe = {"closed": hits / float(rays), "path": path / hits if hits > 0 else 40.0, "reflect": reflect / hits if hits > 0 else 0.0, "roof": roof, "trees": leafy}
	return _probe

## First-order echoes of a sound made at `from` and heard at `ear`: off wall faces (the mirror image),
## scattered off trunks, and off high ground round about. [{late (s after the direct sound), gain (share of
## the direct sound's strength), lp_hz, at}] strongest first.
## `detail` 0 is everything; 1 leaves out wall-to-wall bounces and scatter; 2 only high ground, which is
## what still carries from far off.
func echoes(from: Vector3, ear: Vector3, c: float, most: int = 14, detail: int = 0) -> Array:
	var out: Array = []
	var direct := maxf(1.0, from.distance_to(ear))
	var around := boxes_about(ear, 120.0)
	var theirs := boxes_about(from, 120.0).filter(func(b: Dictionary) -> bool: return (b["c"] as Vector3).distance_squared_to(ear) > 14400.0)
	for box: Dictionary in (around + theirs if detail < 2 else []):
		var centre: Vector3 = box["c"]
		var half: Vector3 = box["half"]
		if centre.distance_squared_to(ear) > 14400.0 and centre.distance_squared_to(from) > 14400.0:
			continue
		var turn := Basis(Vector3.UP, float(box["yaw"]))
		var a: Vector3 = turn.inverse() * (from - centre)
		var b: Vector3 = turn.inverse() * (ear - centre)
		for k: int in [0, 2]:
			for side: float in [-1.0, 1.0]:
				var face: float = side * half[k]
				var da: float = (a[k] - face) * side
				var db: float = (b[k] - face) * side
				if da <= 0.01 or db <= 0.01: # both must be in front of the face
					continue
				var mirror := a
				mirror[k] = 2.0 * face - a[k]
				var at := mirror.lerp(b, (face - mirror[k]) / (b[k] - mirror[k]))
				var other := 2 - k
				if absf(at[other]) > half[other] or absf(at.y) > half.y:
					continue
				var way := mirror.distance_to(b)
				var surf := surface(box["mat"])
				# a small face sends back only part of the wave
				var size := minf(1.0, sqrt(4.0 * half[other] * half.y) / sqrt(0.5 * way + 0.001))
				var gain := float(surf["reflect"]) * size * direct / way
				if gain > 0.015:
					out.append({"late": (way - direct) / c, "gain": minf(0.9, gain), "lp_hz": float(surf["lp_hz"]), "at": centre + turn * at})
	if detail == 0:
		_second_bounces(out, from, ear, c, direct)
	for box: Dictionary in (boxes_about(ear, 80.0) if detail == 0 else []): # windows, ledges and rubble scatter a little from any face, mirror or not
		var half: Vector3 = box["half"]
		var at: Vector3 = box["c"]
		var near := at.distance_to(ear)
		if near > 80.0 or half.y < 0.5:
			continue
		var reach := sqrt(half.x * half.z + maxf(half.x, half.z) * half.y) * 0.25
		var way := from.distance_to(at) + near
		var gain := float(surface(box["mat"])["reflect"]) * reach / (reach + near) * direct / way
		if gain > 0.015 and way - direct > 1.0:
			out.append({"late": (way - direct) / c, "gain": minf(0.3, gain), "lp_hz": 2500.0, "at": at})
	for tree: Dictionary in (trees_about(ear, 60.0) if detail < 2 else []):
		var at: Vector3 = tree["pos"] + Vector3.UP * float(tree["size"]) * 0.4
		var near := at.distance_to(ear)
		if near > 60.0:
			continue
		var way := from.distance_to(at) + near
		var reach := float(tree["size"]) * 0.12
		var gain := reach / (reach + near) * direct / way * 1.4
		if gain > 0.015 and way - direct > 0.5:
			out.append({"late": (way - direct) / c, "gain": minf(0.4, gain), "lp_hz": 3000.0, "at": at})
	if height_of.is_valid():
		for i in range(16):
			var yaw := TAU * i / 16.0
			var dir := Vector3(cos(yaw), 0.0, sin(yaw))
			for step: int in range(2, 24):
				var p := ear + dir * step * 40.0
				p.y = height(p.x, p.z)
				if p.y > ear.y + step * 4.0: # a slope that stands up and faces us
					var way := from.distance_to(p) + p.distance_to(ear)
					var gain := 0.6 * direct / way * clampf((p.y - ear.y) / 80.0, 0.2, 1.0)
					if gain > 0.008 and way - direct > 30.0:
						out.append({"late": (way - direct) / c, "gain": minf(0.3, gain), "lp_hz": 1400.0, "at": p})
					break
	for e: Dictionary in out:
		e["gain"] = float(e["gain"]) * reflect_scale
	out = out.filter(func(e: Dictionary) -> bool: return e["gain"] > 0.008)
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x["gain"] > y["gain"])
	return out.slice(0, most)
