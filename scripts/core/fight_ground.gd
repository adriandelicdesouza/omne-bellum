class_name FightGround
extends RefCounted
## The piece of country a fight is fought on: heights, hedgerows, walls, houses, trees, trenches. Made
## from a seed, and read by bullets, eyes, feet and the picture alike, so what stops a bullet is what
## you see standing there (D10). x runs east, z south; the attackers come from the south.

const HALF: float = 180.0
const N: int = 361 ## Height posts along one side, a metre apart.
const CELL: float = 6.0
const TRENCH_DEPTH: float = 1.25
const TRENCH_HALF: float = 0.75
const BAY_M: float = 9.0 ## A trench turns this often, so that one burst or one rifle does not reach along it.
# assumption: how far out of his way a man goes to stay in a trench
const OPEN_COST: float = 1.6
const STEP_UP: float = 0.45
const BODY_R: float = 0.32
const DRIFT_SEC: float = 2.0 ## assumption: a smoke grenade keeps feeding its cloud, so the cloud only leans downwind
const LEAF_PER_M: float = 1.5 ## How fast a hedge swallows the view.
const ROUGH: Dictionary = {"plains": 2.2, "coast": 2.0, "marsh": 1.2, "forest": 4.0, "hills": 8.0, "pass": 9.0, "mountain": 11.0}
const WOODED: Dictionary = {"plains": 0.12, "coast": 0.08, "marsh": 0.15, "forest": 0.65, "hills": 0.25, "pass": 0.3, "mountain": 0.25}

var heights := PackedFloat32Array()
var marks := PackedByteArray() ## 0 field, 1 road, 2 yard, 3 trench
var boxes: Array[Dictionary] = [] ## {c, half, yaw, sin, cos, mat, kind, thin}
var trees: Array[Dictionary] = [] ## {pos, size, conifer}
var houses: Array[Dictionary] = [] ## {pos, size, yaw, tall}
var trenches: Array = [] ## [Vector2, Vector2, depth]
var posts: Array[Dictionary] = [] ## Places worth defending from: {pos, stance, face}
var cover: Array[Vector3] = [] ## Places a man on the move can stop behind.
var hedge_x: Array[float] = []
var hedge_z: Array[float] = []
var smokes: Array[Dictionary] = [] ## {pos, r, left}
var terrain: String = "plains"
var air: FightAir
var middle := Vector3.ZERO ## What the fight is about.
var works_here: FightWorks ## Dugouts, and what is still being built.
var _near: Dictionary = {}
var _nav := AStarGrid2D.new()
var _rng := RandomNumberGenerator.new()

## `works` runs from 0 for an open village to 1 for one that is dug in all round. `lines` are the works
## that stand there in the country war, [{kind, a, b}]; with null the ground makes up its own.
func _init(seed_value: int, p_terrain: String = "plains", works: float = 0.4, wreck: float = 0.0, lines: Variant = null, hour: String = "") -> void:
	_rng.seed = seed_value
	air = FightAir.new(seed_value, hour)
	terrain = p_terrain if ROUGH.has(p_terrain) else "plains"
	marks.resize(N * N)
	works_here = FightWorks.new(self)
	_raise()
	_hamlet(wreck)
	if lines == null:
		_dig(works)
	else:
		_dig_known(lines)
	_cut()
	works_here.hollow()
	_lay_road()
	_hedgerows()
	_plant()
	_stops()
	works_here.set_out()
	_map_paths()
	works_here.open_ways(_nav)

# ------------------------------------------------------------------ ground

func _raise() -> void:
	var f := FastNoiseLite.new()
	f.seed = _rng.randi() & 0xffff
	f.frequency = 0.006
	f.fractal_octaves = 3
	var tall: float = ROUGH[terrain]
	heights.resize(N * N)
	for iz in range(N):
		for ix in range(N):
			var x := ix - HALF
			var z := iz - HALF
			heights[iz * N + ix] = f.get_noise_2d(x, z) * tall * lerpf(0.35, 1.0, smoothstep(30.0, 90.0, Vector2(x, z + 40.0).length()))
	middle = Vector3(0.0, 0.0, -40.0)
	middle.y = height(0.0, -40.0)

func height(x: float, z: float) -> float:
	var u := clampf(x + HALF, 0.0, N - 1.001)
	var v := clampf(z + HALF, 0.0, N - 1.001)
	var i := int(u)
	var j := int(v)
	u -= i
	v -= j
	var at := j * N + i
	# The same two triangles the picture draws
	if u + v < 1.0:
		return heights[at] + (heights[at + 1] - heights[at]) * u + (heights[at + N] - heights[at]) * v
	return heights[at + N + 1] + (heights[at + N] - heights[at + N + 1]) * (1.0 - u) + (heights[at + 1] - heights[at + N + 1]) * (1.0 - v)

func on(p: Vector2) -> Vector3:
	return Vector3(p.x, height(p.x, p.y), p.y)

func normal(x: float, z: float) -> Vector3:
	return Vector3(height(x - 0.6, z) - height(x + 0.6, z), 1.2, height(x, z - 0.6) - height(x, z + 0.6)).normalized()

func mark(x: float, z: float) -> int:
	return marks[clampi(roundi(z + HALF), 0, N - 1) * N + clampi(roundi(x + HALF), 0, N - 1)]

func _paint(p: Vector2, r: float, kind: int) -> void:
	for iz in range(maxi(0, int(p.y - r + HALF)), mini(N, int(p.y + r + HALF) + 2)):
		for ix in range(maxi(0, int(p.x - r + HALF)), mini(N, int(p.x + r + HALF) + 2)):
			if Vector2(ix - HALF, iz - HALF).distance_to(p) <= r and marks[iz * N + ix] < kind:
				marks[iz * N + ix] = kind

# ------------------------------------------------------------------ things that stand on it

## `at` is the middle of its foot. `thin` is what a bullet meets of it, for hollow things.
func add_box(at: Vector3, size: Vector3, yaw: float, mat: String, kind: String) -> Dictionary:
	var b := {"c": at + Vector3(0.0, size.y * 0.5, 0.0), "half": size * 0.5, "yaw": yaw, "sin": sin(yaw), "cos": cos(yaw), "mat": mat, "kind": kind}
	var index := boxes.size()
	boxes.append(b)
	var r := Vector2(size.x, size.z).length() * 0.5
	var from := Vector2i(floori((at.x - r) / CELL), floori((at.z - r) / CELL))
	var to := Vector2i(floori((at.x + r) / CELL), floori((at.z + r) / CELL))
	for cz in range(from.y, to.y + 1):
		for cx in range(from.x, to.x + 1):
			(_near.get_or_add(Vector2i(cx, cz), []) as Array).append(index)
	return b

func _free(p: Vector2, r: float) -> bool:
	for h in houses:
		if Vector2(h["pos"].x, h["pos"].z).distance_to(p) < r + Vector2(h["size"].x, h["size"].z).length() * 0.5:
			return false
	for t in trenches:
		if Geometry2D.get_closest_point_to_segment(p, t[0], t[1]).distance_to(p) < r + 1.5:
			return false
	for d in works_here.dugouts:
		if p.distance_to(d["at"]) < r + 4.5:
			return false
	return true

func _hamlet(wreck: float) -> void:
	var many := _rng.randi_range(4, 7)
	for _try in range(80):
		if houses.size() >= many:
			break
		var a := _rng.randf() * TAU
		var p := Vector2(0.0, -40.0) + Vector2.from_angle(a) * _rng.randf_range(12.0, 34.0)
		if absf(p.x) < 8.5 or not _free(p, 9.0):
			continue
		_house(p, roundf(_rng.randf() * 4.0) * PI * 0.5 + _rng.randf_range(-0.12, 0.12), wreck)
	for _i in range(7):
		var p := Vector2(0.0, -40.0) + Vector2(_rng.randf_range(-28.0, 28.0), _rng.randf_range(-22.0, 26.0))
		if absf(p.x) > 4.5 and _free(p, 1.5):
			var size := Vector3(1.2, 1.0, 1.2) if _rng.randf() < 0.6 else Vector3(2.2, 1.7, 2.2)
			add_box(on(p), size, _rng.randf() * PI, "wood" if size.y < 1.2 else "earth", "crate" if size.y < 1.2 else "hay")
	# Low stone walls along the lane
	for side in [-1.0, 1.0]:
		var z := -78.0
		while z < -4.0:
			if _rng.randf() < 0.62 and _free(Vector2(side * 6.2, z), 2.2):
				add_box(on(Vector2(side * 6.2, z)) - Vector3(0.0, 0.3, 0.0), Vector3(0.45, 1.35, 4.02), 0.0, "stone", "wall")
			z += 4.0

func _house(p: Vector2, yaw: float, wreck: float) -> void:
	var size := Vector3(_rng.randf_range(6.0, 8.0), 2.9, _rng.randf_range(7.0, 10.5))
	var base := on(p)
	# Level the floor
	var turn := Basis(Vector3.UP, yaw)
	var r := Vector2(size.x, size.z).length() * 0.5 + 1.0
	for iz in range(maxi(0, int(p.y - r - 3.0 + HALF)), mini(N, int(p.y + r + 4.0 + HALF))):
		for ix in range(maxi(0, int(p.x - r - 3.0 + HALF)), mini(N, int(p.x + r + 4.0 + HALF))):
			var off := Vector2(ix - HALF, iz - HALF).distance_to(p)
			heights[iz * N + ix] = lerpf(base.y, heights[iz * N + ix], smoothstep(r, r + 3.0, off))
	_paint(p, r, 2)
	houses.append({"pos": base, "size": size, "yaw": yaw, "roof": _rng.randf() > wreck * 0.8, "tint": _rng.randf()})
	const T: float = 0.38
	for side in range(4):
		var long := size.z if side % 2 == 1 else size.x
		var out := size.x * 0.5 if side % 2 == 1 else size.z * 0.5
		var wall := turn * Basis(Vector3.UP, side * PI * 0.5)
		var holes: Array = [] # [where along the wall, width, sill, top]
		if side % 2 == 0:
			holes.append([_rng.randf_range(-0.8, 0.8), 1.25, -1.0, 2.15])
		else:
			holes.append([-long * 0.25, 1.1, 0.95, 2.05])
			holes.append([long * 0.25, 1.1, 0.95, 2.05])
		var at := -long * 0.5
		for h in holes:
			_wall_piece(base, wall, at, h[0] - h[1] * 0.5, 0.0, size.y, out, T, wreck)
			if h[2] > 0.0:
				_wall_piece(base, wall, h[0] - h[1] * 0.5, h[0] + h[1] * 0.5, 0.0, h[2], out, T, 0.0)
				var inside: Vector3 = base + wall * Vector3(h[0], 0.0, -(out - 0.95))
				posts.append({"pos": inside, "stance": 0.62, "face": wall * Vector3(0.0, 0.0, 1.0), "worth": 1.0})
			_wall_piece(base, wall, h[0] - h[1] * 0.5, h[0] + h[1] * 0.5, h[3], size.y, out, T, wreck)
			at = h[0] + h[1] * 0.5
		_wall_piece(base, wall, at, long * 0.5, 0.0, size.y, out, T, wreck)
	if houses[-1]["roof"]:
		add_box(base + Vector3(0.0, size.y, 0.0), Vector3(size.x, 0.12, size.z), yaw, "wood", "ceiling")

func _wall_piece(base: Vector3, wall: Basis, from: float, to: float, low: float, high: float, out: float, thick: float, wreck: float) -> void:
	if to - from < 0.05:
		return
	if wreck > 0.0 and _rng.randf() < wreck * 0.6:
		if low > 0.5:
			return
		high = lerpf(high, 0.6, _rng.randf_range(0.3, 1.0))
	var foot: Vector3 = base + wall * Vector3((from + to) * 0.5, 0.0, out - thick * 0.5) + Vector3(0.0, low - (0.3 if low <= 0.0 else 0.0), 0.0)
	add_box(foot, Vector3(to - from, high - low + (0.3 if low <= 0.0 else 0.0), thick), wall.get_euler().y, "stone", "house")

## Trenches in front of the village and sandbags in its lanes, as many as the defences are worth.
func _dig(works: float) -> void:
	var lines := roundi(works * 5.0)
	for i in range(lines):
		var side := -1.0 if i % 2 == 0 else 1.0
		var x := side * _rng.randf_range(12.0, 24.0) * (1.0 + 0.8 * floorf(i / 2.0))
		var z := -2.0 + _rng.randf_range(-4.0, 6.0) - 4.0 * floorf(i / 2.0)
		var long := _rng.randf_range(13.0, 20.0)
		var a := Vector2(x - long * 0.5, z + _rng.randf_range(-3.0, 3.0))
		var b := Vector2(x + long * 0.5, z + _rng.randf_range(-3.0, 3.0))
		if not _free((a + b) * 0.5, 7.0):
			continue
		_trench(a, b, Vector2(x * 0.45, -20.0))
		if i == 1: # assumption: a place with two lines has had time for a dugout
			works_here.dig(a.lerp(b, 0.8) + Vector2(0.0, -3.0), Vector2(0.0, 1.0))
	for i in range(2 + roundi(works * 6.0)):
		var p := Vector2(_rng.randf_range(-34.0, 34.0), _rng.randf_range(-26.0, 0.0))
		if absf(p.x) < 2.6 or not _free(p, 2.4):
			continue
		_bags(p, _rng.randf_range(-0.35, 0.35))

## A trench that turns every few metres, and a second one from its middle to `back`, if that is given.
func _trench(a: Vector2, b: Vector2, back: Vector2 = Vector2.INF, depth: float = TRENCH_DEPTH) -> void:
	var bays := maxi(1, roundi(a.distance_to(b) / BAY_M))
	var across := (b - a).orthogonal().normalized()
	var line: Array[Vector2] = [a]
	for i in range(1, bays):
		line.append(a.lerp(b, float(i) / bays) + across * (1.5 if i % 2 == 0 else -1.5))
	line.append(b)
	var from: Vector2 = line[line.size() / 2]
	var joined := back != Vector2.INF and from.distance_to(back) > 8.0
	for i in range(5): # it may not run through a house
		joined = joined and _free(from.lerp(back, (i + 1) / 5.0), 1.6)
	var legs: Array = []
	for i in range(line.size() - 1):
		legs.append([line[i], line[i + 1], depth])
	if joined:
		var knee := from.lerp(back, 0.5) + (back - from).orthogonal().normalized() * 2.0
		legs.append([from, knee, depth])
		legs.append([knee, back, depth])
	trenches.append_array(legs)
	var face := Vector3(across.x, 0.0, across.y)
	if face.z < 0.0:
		face = -face
	for i in range(line.size() - 1):
		var n := maxi(1, int(line[i].distance_to(line[i + 1]) / 3.2))
		for k in range(n):
			posts.append({"pos": on(line[i].lerp(line[i + 1], (k + 0.5) / n)), "stance": 1.0, "face": face, "worth": 2.0})

## Takes the earth out along all trenches together, so that they run into each other and no corner is dug twice.
func _cut() -> void:
	var near := PackedFloat32Array()
	near.resize(N * N)
	near.fill(INF)
	var deep := PackedFloat32Array()
	deep.resize(N * N)
	for leg in trenches:
		var from := (leg[0] as Vector2).min(leg[1])
		var to := (leg[0] as Vector2).max(leg[1])
		for iz in range(maxi(0, int(from.y - 4.0 + HALF)), mini(N, int(to.y + 5.0 + HALF))):
			for ix in range(maxi(0, int(from.x - 4.0 + HALF)), mini(N, int(to.x + 5.0 + HALF))):
				var p := Vector2(ix - HALF, iz - HALF)
				var at := iz * N + ix
				var d := Geometry2D.get_closest_point_to_segment(p, leg[0], leg[1]).distance_to(p)
				near[at] = minf(near[at], d)
				deep[at] = maxf(deep[at], float(leg[2]) * (1.0 - smoothstep(TRENCH_HALF, TRENCH_HALF + 0.95, d)))
	for at in range(N * N):
		var d := near[at]
		if d < 3.4:
			heights[at] += 0.28 * smoothstep(TRENCH_HALF + 0.6, 2.0, d) * (1.0 - smoothstep(2.2, 3.4, d))
			heights[at] -= deep[at]
			if d < 2.9:
				marks[at] = 3
	for post in posts:
		post["pos"].y = height(post["pos"].x, post["pos"].z)

## The works the player's own crews put up, each where it stands in the country.
func _dig_known(lines: Array) -> void:
	# Trenches first: a dugout opens into one, and levels the ground round it before anything stands there
	lines = lines.filter(func(w: Dictionary) -> bool: return w["kind"] == "trench") + lines.filter(func(w: Dictionary) -> bool: return w["kind"] == "dugout") + lines.filter(func(w: Dictionary) -> bool: return not w["kind"] in ["trench", "dugout"])
	for w in lines:
		var a: Vector2 = w["a"]
		var b: Vector2 = w["b"]
		if maxf(maxf(absf(a.x), absf(a.y)), maxf(absf(b.x), absf(b.y))) > HALF - 8.0:
			continue
		if w.has("done"):
			works_here.begin(w["kind"], a, b, w["done"], w["at_work"])
			continue
		match w["kind"]:
			"dugout": works_here.dig(a, (b - a).normalized())
			"trench": _trench(a, b, Vector2.INF, TRENCH_DEPTH * (0.4 if w.get("shelled", false) else 1.0))
			"sandbags":
				var n := maxi(1, roundi(a.distance_to(b) / 3.2))
				for i in range(n):
					_bags(a.lerp(b, (i + 0.5) / n), -(b - a).angle())
			"nest": # bags on three sides of a weapon
				var way := (b - a).normalized()
				_bags(a + way * 1.6, PI * 0.5 - way.angle())
				for side in [1.0, -1.0]:
					add_box(on(a + way.orthogonal() * side * 1.75) - Vector3(0.0, 0.1, 0.0), Vector3(2.6, 1.12, 0.6), -way.angle(), "earth", "sandbags")

## A waist-high length of sandbags and the place behind it.
func _bags(p: Vector2, yaw: float) -> void:
	add_box(on(p) - Vector3(0.0, 0.1, 0.0), Vector3(3.2, 1.12, 0.6), yaw, "earth", "sandbags")
	var back := Basis(Vector3.UP, yaw) * Vector3(0.0, 0.0, -0.95)
	if back.z > 0.0: # away from where the attack comes from
		back = -back
	posts.append({"pos": on(p + Vector2(back.x, back.z)), "stance": 0.62, "face": -back.normalized(), "worth": 1.6})

func _lay_road() -> void:
	for i in range(N):
		_paint(Vector2(sin(i * 0.02) * 0.6, i - HALF), 2.6, 1)

## A bank of earth with a hedge on it, round every field, with gates in it.
func _hedgerows() -> void:
	hedge_x = [-HALF - 9.0]
	while hedge_x[-1] < HALF:
		hedge_x.append(hedge_x[-1] + _rng.randf_range(48.0, 72.0))
	hedge_z = [-HALF - 9.0]
	while hedge_z[-1] < HALF:
		hedge_z.append(hedge_z[-1] + _rng.randf_range(38.0, 58.0))
	const LONG: float = 3.6
	for along_x in [true, false]:
		for line in (hedge_z if along_x else hedge_x):
			var gate := _rng.randf_range(6.0, 30.0)
			var s := -HALF + LONG * 0.5
			while s < HALF:
				var p := Vector2(s, line) if along_x else Vector2(line, s)
				s += LONG
				gate -= LONG
				if gate < 0.0:
					gate = _rng.randf_range(22.0, 44.0)
					continue
				if absf(p.x) < 5.5 or absf(p.x) > HALF - 1.0 or absf(p.y) > HALF - 1.0 or p.distance_to(Vector2(0.0, -40.0)) < 38.0 or not _free(p, 3.5):
					continue
				var yaw := (0.0 if along_x else PI * 0.5) + _rng.randf_range(-0.05, 0.05)
				var low := minf(height(p.x - (1.6 if along_x else 0.0), p.y - (0.0 if along_x else 1.6)), height(p.x + (1.6 if along_x else 0.0), p.y + (0.0 if along_x else 1.6)))
				var foot := Vector3(p.x, minf(low, height(p.x, p.y)) - 0.2, p.y)
				add_box(foot, Vector3(LONG + 0.1, 0.85, 1.3), yaw, "earth", "bank")
				add_box(foot + Vector3(0.0, 0.85, 0.0), Vector3(LONG + 0.1, _rng.randf_range(1.1, 1.75), 1.5), yaw, "leaf", "hedge")
				if _rng.randf() < 0.16:
					_tree(p, _rng.randf_range(0.8, 1.25), false)

func _tree(p: Vector2, size: float, conifer: bool) -> void:
	var at := on(p)
	trees.append({"pos": at, "size": size, "conifer": conifer})
	add_box(at - Vector3(0.0, 0.3, 0.0), Vector3(0.46, 4.2, 0.46) * size, _rng.randf() * PI, "wood", "trunk")

func _plant() -> void:
	var f := FastNoiseLite.new()
	f.seed = _rng.randi() & 0xffff
	f.frequency = 0.018
	var share: float = WOODED[terrain]
	for iz in range(-24, 25):
		for ix in range(-24, 25):
			var p := Vector2(ix, iz) * 7.2 + Vector2(_rng.randf_range(-2.6, 2.6), _rng.randf_range(-2.6, 2.6))
			if absf(p.x) < 6.0 or absf(p.x) > HALF - 2.0 or absf(p.y) > HALF - 2.0 or p.distance_to(Vector2(0.0, -40.0)) < 48.0 or not _free(p, 3.0):
				continue
			if f.get_noise_2d(p.x, p.y) * 0.5 + 0.5 < share * 0.75 + 0.12 and _rng.randf() < 0.75:
				_tree(p, _rng.randf_range(0.75, 1.35), terrain in ["mountain", "pass", "hills"] or _rng.randf() < 0.18)

## Where a man can break his advance: behind banks, trunks, walls and bags, on the side away from the enemy.
func _stops() -> void:
	for b in boxes:
		if b["kind"] in ["ceiling", "hedge", "house", "dugout"] or b["kind"] == "trunk" and b["half"].x < 0.2:
			continue
		var c: Vector3 = b["c"]
		var out: float = absf(b["half"].z * b["cos"]) + absf(b["half"].x * b["sin"]) + 0.6
		for side in [1.0, -1.0]:
			var p := Vector2(c.x, c.z + side * out)
			if absf(p.x) < HALF - 3.0 and absf(p.y) < HALF - 3.0 and fits(on(p), 1.7):
				cover.append(on(p))
	for t in trenches:
		cover.append(on((t[0] as Vector2).lerp(t[1], 0.5)))
	cover.append_array(works_here.shelters())

# ------------------------------------------------------------------ rays

func _boxes_along(from: Vector3, to: Vector3) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	var flat := Vector2(to.x - from.x, to.z - from.z)
	var n := ceili(flat.length() / (CELL * 0.5)) + 1
	for i in range(n + 1):
		var k := float(i) / n
		var key := Vector2i(floori((from.x + flat.x * k) / CELL), floori((from.z + flat.y * k) / CELL))
		if seen.has(key):
			continue
		seen[key] = true
		for j in _near.get(key, []):
			if not seen.has(j):
				seen[j] = true
				out.append(boxes[j])
	return out

## Where a segment enters and leaves a box, as [enter, leave] shares of its length, or [] when it misses.
static func cut(b: Dictionary, from: Vector3, to: Vector3) -> Array:
	var o: Vector3 = from - b["c"]
	var d: Vector3 = to - from
	var s: float = b["sin"]
	var c: float = b["cos"]
	o = Vector3(o.x * c - o.z * s, o.y, o.x * s + o.z * c)
	d = Vector3(d.x * c - d.z * s, d.y, d.x * s + d.z * c)
	var h: Vector3 = b["half"]
	var enter := 0.0
	var leave := 1.0
	for axis in range(3):
		if absf(d[axis]) < 0.000001:
			if absf(o[axis]) > h[axis]:
				return []
			continue
		var a := (-h[axis] - o[axis]) / d[axis]
		var e := (h[axis] - o[axis]) / d[axis]
		enter = maxf(enter, minf(a, e))
		leave = minf(leave, maxf(a, e))
		if enter >= leave:
			return []
	return [enter, leave]

## The first thing a segment meets: {t, pos, normal, mat, kind, thick}, or {}. Leaves are passed over.
func trace(from: Vector3, to: Vector3) -> Dictionary:
	var best := 2.0
	var thing: Dictionary = {}
	var thick := 0.0
	var length := from.distance_to(to)
	for b in _boxes_along(from, to):
		if b["mat"] == "leaf":
			continue
		var span := cut(b, from, to)
		if not span.is_empty() and span[0] < best and (span[0] > 0.0 or length < 0.001):
			best = span[0]
			thick = (span[1] - span[0]) * length
			if span[1] >= 1.0: # it ends beyond this step, so measure it whole
				var whole := cut(b, from, from + (to - from) * (1.0 + 6.0 / maxf(length, 0.01)))
				thick = (whole[1] - whole[0]) * (length + 6.0) if not whole.is_empty() else thick
			thing = b
	var earth := _meets_ground(from, to, minf(best, 1.0))
	if earth >= 0.0 and earth <= best:
		var p := from.lerp(to, earth)
		return {"t": earth, "pos": p, "normal": normal(p.x, p.z), "mat": "earth", "kind": "ground", "thick": 100.0}
	if thing.is_empty():
		return {}
	var at := from.lerp(to, best)
	return {"t": best, "pos": at, "normal": _face(thing, at), "mat": thing["mat"], "kind": thing["kind"], "thick": thick}

static func _face(b: Dictionary, at: Vector3) -> Vector3:
	var o: Vector3 = at - b["c"]
	var p: Vector3 = Vector3(o.x * b["cos"] - o.z * b["sin"], o.y, o.x * b["sin"] + o.z * b["cos"]) / b["half"]
	var axis: int = p.abs().max_axis_index()
	var n := Vector3.ZERO
	n[axis] = signf(p[axis])
	return Basis(Vector3.UP, b["yaw"]) * n

func _meets_ground(from: Vector3, to: Vector3, most: float) -> float:
	var length := from.distance_to(to)
	var t := 0.0
	var gap := from.y - height(from.x, from.z)
	if gap < 0.0:
		return 0.0
	var clear := 0.35
	while t < most:
		var ahead := minf(most, t + maxf(clear, gap * 0.7) / maxf(length, 0.001))
		var p := from.lerp(to, ahead)
		var g := p.y - height(p.x, p.z)
		if g < 0.0:
			return lerpf(t, ahead, gap / (gap - g))
		if ahead >= most:
			return -1.0
		t = ahead
		gap = g
	return -1.0

## How much of the view gets through between two points: 1 is clear, 0 is blocked. Smoke and leaves dim it.
func sight(from: Vector3, to: Vector3) -> float:
	var clear := 1.0
	var length := from.distance_to(to)
	for b in _boxes_along(from, to):
		var span := cut(b, from, to)
		if span.is_empty():
			continue
		if b["mat"] != "leaf":
			return 0.0
		# A man right behind a hedge parts the leaves
		var deep: float = (span[1] - span[0]) * length
		if span[0] * length < 1.6:
			deep *= 0.12
		clear *= exp(-deep * LEAF_PER_M)
	for s in smokes:
		var q := Geometry3D.get_closest_point_to_segment(s["pos"], from, to)
		var off := q.distance_to(s["pos"]) / maxf(0.1, float(s["r"]))
		if off < 1.0:
			clear *= exp(-(1.0 - off * off) * float(s["r"]) * 1.1)
	if clear < 0.03 or _meets_ground(from, to, 1.0) >= 0.0:
		return 0.0
	return clear

# ------------------------------------------------------------------ feet

## True when a man of this height can stand here.
func fits(p: Vector3, tall: float) -> bool:
	for j in _near.get(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), []):
		var b: Dictionary = boxes[j]
		var c: Vector3 = b["c"]
		if c.y + b["half"].y < p.y + STEP_UP or c.y - b["half"].y > p.y + tall:
			continue
		var o := p - c
		var x: float = absf(o.x * b["cos"] - o.z * b["sin"])
		var z: float = absf(o.x * b["sin"] + o.z * b["cos"])
		if x < b["half"].x + BODY_R - 0.04 and z < b["half"].z + BODY_R - 0.04:
			return false
	return true

## Pushes a man out of whatever he has walked into. `tall` is how high he is, so he can crawl under things.
func push_out(p: Vector3, tall: float) -> Vector3:
	for _pass in range(2):
		for j in _near.get(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), []):
			var b: Dictionary = boxes[j]
			var c: Vector3 = b["c"]
			if c.y + b["half"].y < p.y + STEP_UP or c.y - b["half"].y > p.y + tall:
				continue
			var o := p - c
			var x: float = o.x * b["cos"] - o.z * b["sin"]
			var z: float = o.x * b["sin"] + o.z * b["cos"]
			var hx: float = b["half"].x
			var hz: float = b["half"].z
			var qx := clampf(x, -hx, hx)
			var qz := clampf(z, -hz, hz)
			var out := Vector2(x - qx, z - qz)
			var far := out.length()
			if far >= BODY_R:
				continue
			if far > 0.0001:
				x = qx + out.x / far * BODY_R
				z = qz + out.y / far * BODY_R
			elif hx - absf(x) < hz - absf(z):
				x = (hx + BODY_R) * (1.0 if x >= 0.0 else -1.0)
			else:
				z = (hz + BODY_R) * (1.0 if z >= 0.0 else -1.0)
			p.x = c.x + x * b["cos"] + z * b["sin"]
			p.z = c.z - x * b["sin"] + z * b["cos"]
	p.x = clampf(p.x, -HALF + 2.0, HALF - 2.0)
	p.z = clampf(p.z, -HALF + 2.0, HALF - 2.0)
	return p

## The highest floor under a man: the ground, or a low thing he has stepped onto.
func floor_at(p: Vector3) -> float:
	var y := height(p.x, p.z)
	for j in _near.get(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), []):
		var b: Dictionary = boxes[j]
		var top: float = b["c"].y + b["half"].y
		if top <= y or top > p.y + STEP_UP or b["mat"] == "leaf":
			continue
		var o: Vector3 = p - b["c"]
		if absf(o.x * b["cos"] - o.z * b["sin"]) < b["half"].x + 0.1 and absf(o.x * b["sin"] + o.z * b["cos"]) < b["half"].z + 0.1:
			y = top
	return y

## Where a man ends up who climbs what is in front of him: the far side, or its top. INF when he can't.
func climb_from(p: Vector3, facing: Vector3) -> Vector3:
	var ahead := Vector3(facing.x, 0.0, facing.z).normalized()
	var top := -INF
	for reach in [0.5, 0.8]:
		var q: Vector3 = p + ahead * reach
		for j in _near.get(Vector2i(floori(q.x / CELL), floori(q.z / CELL)), []):
			var b: Dictionary = boxes[j]
			var span := cut(b, Vector3(q.x, p.y + 1.55, q.z), Vector3(q.x, p.y + 0.3, q.z))
			if not span.is_empty() and b["kind"] != "hedge":
				if span[0] <= 0.0:
					return Vector3.INF
				top = maxf(top, b["c"].y + b["half"].y)
		var g := height(q.x, q.z)
		if g > p.y + STEP_UP:
			top = maxf(top, g)
	if top == -INF or top > p.y + 1.5:
		return Vector3.INF
	for reach in [1.3, 1.7, 2.1, 2.5]:
		var q: Vector3 = p + ahead * reach
		q.y = top
		q.y = floor_at(q)
		if absf(q.y - top) < 2.3 and fits(q, 1.2):
			return q
	return Vector3.INF

# ------------------------------------------------------------------ ways

func _map_paths() -> void:
	_nav.region = Rect2i(0, 0, N, N)
	_nav.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_nav.update()
	for iz in range(N): # men move along a trench where there is one
		for ix in range(N):
			if marks[iz * N + ix] != 3:
				_nav.set_point_weight_scale(Vector2i(ix, iz), OPEN_COST)
	for b in boxes:
		if b["kind"] == "ceiling" or b["c"].y - b["half"].y > height(b["c"].x, b["c"].z) + 1.7:
			continue
		var r := Vector2(b["half"].x, b["half"].z).length() + 1.0
		for iz in range(maxi(0, int(b["c"].z - r + HALF)), mini(N, int(b["c"].z + r + HALF) + 2)):
			for ix in range(maxi(0, int(b["c"].x - r + HALF)), mini(N, int(b["c"].x + r + HALF) + 2)):
				var o := Vector2(ix - HALF - b["c"].x, iz - HALF - b["c"].z)
				if absf(o.x * b["cos"] - o.y * b["sin"]) < b["half"].x + 0.34 and absf(o.x * b["sin"] + o.y * b["cos"]) < b["half"].z + 0.34:
					_nav.set_point_solid(Vector2i(ix, iz), true)

func _open_cell(p: Vector3) -> Vector2i:
	var c := Vector2i(clampi(roundi(p.x + HALF), 2, N - 3), clampi(roundi(p.z + HALF), 2, N - 3))
	for r in range(6):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) == r and _nav.is_in_boundsv(c + Vector2i(dx, dz)) and not _nav.is_point_solid(c + Vector2i(dx, dz)):
					return c + Vector2i(dx, dz)
	return c

func way(from: Vector3, to: Vector3) -> PackedVector2Array:
	var out := PackedVector2Array()
	var cells := _nav.get_id_path(_open_cell(from), _open_cell(to), true)
	for i in range(1, cells.size()):
		if i < cells.size() - 1 and cells[i] - cells[i - 1] == cells[i + 1] - cells[i]:
			continue
		out.append(Vector2(cells[i]) - Vector2(HALF, HALF))
	if not cells.is_empty() and cells[-1] == _open_cell(to):
		out.append(Vector2(to.x, to.z))
	return out

func step(dt: float) -> void:
	for s in smokes:
		s["left"] = float(s["left"]) - dt
		s["r"] = float(s["full"]) * clampf(minf(float(s["age"]) / float(s["grow"]), float(s["left"]) / float(s["fade"])), 0.05, 1.0)
		s["pos"] = (s["pos"] as Vector3) + air.wind * FightAir.NEAR_GROUND * dt * exp(-float(s["age"]) / DRIFT_SEC)
		s["age"] = float(s["age"]) + dt
	smokes = smokes.filter(func(s: Dictionary) -> bool: return float(s["left"]) > 0.0)

## A cloud that takes `grow` seconds to spread and `fade` to thin out. The wind pushes it off its source.
func add_smoke(at: Vector3, radius: float, lasts: float, grow: float = 4.0, fade: float = 8.0) -> void:
	smokes.append({"pos": at + Vector3(0.0, 1.4, 0.0), "r": 0.3, "full": radius, "left": lasts, "age": 0.0, "grow": grow, "fade": fade})
