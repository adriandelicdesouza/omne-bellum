class_name SectorTerrain
extends RefCounted
## Authoritative ground for the sector (D10, D17, decision O2: built-in height grid, no add-on).
## Holds the base height grid, the obstacle grid (hedges, buildings, woods) and the earthworks that
## trenches and shells cut into it. Movement, line of sight, cover and rendering all read this, so
## the picture can never disagree with the simulation.

enum Obstacle { NONE, HEDGE, BUILDING, WALL, WOOD }
enum Surface { FIELD, ROAD, YARD, WATER }

const GRID_M: float = 4.0
const OBS_M: float = 2.0
const WORK_TILE_M: float = 32.0

const TRENCH_DEPTH_M: float = 1.2 # assumption: depth at the fire step, so a standing man fires over the parapet
const TRENCH_FLOOR_HALF_M: float = 0.7
const TRENCH_WALL_M: float = 0.4
const PARAPET_M: float = 0.4
const TRACK_SPEED: float = 1.25 # assumption: a firm road against wet pasture
const WADE_M: float = 1.5 # assumption: deeper than this a loaded man can't stand
const WADE_SPEED: float = 0.32 # assumption: waist deep with a rifle over his head
const COARSE_M: float = 16.0 # a generated country is worked out on this grid, then drawn finer
const LOS_STEP_M: float = 2.5
const OBSTACLE_HEIGHT_M: Array[float] = [0.0, 3.2, 7.0, 1.4, 6.0]

## The base grid of a sector never changes, so every reset shares one copy.
static var _shared: SectorTerrain = null
static var _shared_id: String = ""

static var GRID_N: int = 501 # points across the live sector, and cells of the obstacle grid
static var OBS_N: int = 1000

var hedges: Array = []
var walls: Array = [] # drawn as masonry: around lots and churchyards, each [from, to]
var fields: Fields = null # how the open ground is parcelled, on a hexagon
var trees: Array[Vector3] = [] # x, scale, z
var _heights := PackedFloat32Array()
var _obstacles := PackedByteArray()
var _surface := PackedByteArray()
var _works: Dictionary = {} # Vector2i tile -> Array of earthworks
var _covered: Dictionary = {} # obstacle cell -> what was there before we built on it
var datum: float = 0.0 # height of headquarters above the sea; sector heights count from there
var _has_water: bool = false
var _tracks: Array = [] # roads laid by engineers, as [from, to]

static func shared() -> SectorTerrain:
	if _shared == null or _shared_id != SectorLayout.ID:
		GRID_N = int(SectorLayout.SIZE_M / GRID_M) + 1
		OBS_N = int(SectorLayout.SIZE_M / OBS_M)
		_shared = SectorTerrain.new()
		_shared._build()
		_shared_id = SectorLayout.ID
	return _shared

# ------------------------------------------------------------------ queries

func height_at(x: float, z: float) -> float:
	var h := base_height_at(x, z)
	if _works.is_empty():
		return h
	var key := Vector2i(floori(x / WORK_TILE_M), floori(z / WORK_TILE_M))
	if not _works.has(key):
		return h
	var carve := 0.0
	var bump := 0.0
	var p := Vector2(x, z)
	for w in _works[key]:
		if w["type"] == "trench":
			var k: float = w["progress"]
			if k <= 0.0:
				continue
			var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, w["a"], w["b"]))
			carve = maxf(carve, TRENCH_DEPTH_M * k * (1.0 - smoothstep(TRENCH_FLOOR_HALF_M, TRENCH_FLOOR_HALF_M + TRENCH_WALL_M, d)))
			bump = maxf(bump, PARAPET_M * k * maxf(0.0, 1.0 - absf(d - 1.75) / 0.75))
		elif w["type"] != "crater":
			var moved := Fieldworks.earth(w, p)
			carve = maxf(carve, moved.x)
			bump = maxf(bump, moved.y)
		else:
			var r: float = w["radius"]
			var d := p.distance_to(w["c"]) / r
			if d < 1.0:
				carve = maxf(carve, float(w["depth"]) * (1.0 - d * d))
			elif d < 1.7:
				bump = maxf(bump, float(w["depth"]) * 0.28 * (1.0 - absf(d - 1.2) / 0.5))
	return h - carve + (bump if carve < 0.05 else 0.0)

func base_height_at(x: float, z: float) -> float:
	var gx := clampf((x - SectorLayout.MIN_X) / GRID_M, 0.0, float(GRID_N) - 1.001)
	var gz := clampf((z - SectorLayout.MIN_Z) / GRID_M, 0.0, float(GRID_N) - 1.001)
	var ix := int(gx)
	var iz := int(gz)
	var fx := gx - ix
	var fz := gz - iz
	var i := iz * GRID_N + ix
	return lerpf(
		lerpf(_heights[i], _heights[i + 1], fx),
		lerpf(_heights[i + GRID_N], _heights[i + GRID_N + 1], fx),
		fz
	)

func normal_at(x: float, z: float, span: float = 1.0) -> Vector3:
	return Vector3(
		height_at(x - span, z) - height_at(x + span, z),
		2.0 * span,
		height_at(x, z - span) - height_at(x, z + span)
	).normalized()

func obstacle_at(x: float, z: float) -> int:
	var i := _obs_index(x, z)
	return _obstacles[i] if i >= 0 else Obstacle.NONE

func surface_at(x: float, z: float) -> int:
	var i := _obs_index(x, z)
	return _surface[i] if i >= 0 else Surface.FIELD

## How deep the water is at p, 0 on dry ground.
func depth_at(p: Vector2) -> float:
	if not _has_water or surface_at(p.x, p.y) != Surface.WATER:
		return 0.0
	return maxf(0.0, SectorLayout.WORLD.water_level(SectorLayout.ORIGIN + p) - datum - height_at(p.x, p.y))

## Read-only copies of the grids for the renderer.
func height_grid() -> PackedFloat32Array:
	return _heights

func surface_grid() -> PackedByteArray:
	return _surface

func obstacle_grid() -> PackedByteArray:
	return _obstacles

func has_works_in_tile(key: Vector2i) -> bool:
	return _works.has(key)

## True when an eye at `from` can see a point at `to`. A soldier lining a hedge sees through it, so
## hedge within 6 m of either end does not block. Buildings, ground and smoke always do.
func has_line_of_sight(from: Vector3, to: Vector3, smokes: Array[Dictionary] = []) -> bool:
	var a := Vector2(from.x, from.z)
	var b := Vector2(to.x, to.z)
	for s in smokes:
		var c: Vector2 = s["c"]
		if c.distance_to(Geometry2D.get_closest_point_to_segment(c, a, b)) < float(s["radius"]):
			return false
	var dist := a.distance_to(b)
	var steps := int(dist / LOS_STEP_M)
	for i in range(1, steps):
		var t := float(i) / float(steps)
		var x := lerpf(a.x, b.x, t)
		var z := lerpf(a.y, b.y, t)
		var ray_y := lerpf(from.y, to.y, t)
		var ground := height_at(x, z)
		if ray_y < ground:
			return false
		var obs := obstacle_at(x, z)
		if obs == Obstacle.NONE or ray_y > ground + OBSTACLE_HEIGHT_M[obs]:
			continue
		var along := dist * t
		if obs == Obstacle.BUILDING:
			return false
		if minf(along, dist - along) > 6.0:
			return false
	return true

## Fraction of a soldier hidden from fire coming from `threat_dir` (0 open, 0.85 finished trench).
func cover_at(p: Vector2, threat_dir: Vector2) -> float:
	var best := 0.0
	var key := Vector2i(floori(p.x / WORK_TILE_M), floori(p.y / WORK_TILE_M))
	if _works.has(key):
		for w in _works[key]:
			if w["type"] != "crater":
				best = maxf(best, Fieldworks.cover(w, p, threat_dir))
			elif p.distance_to(w["c"]) < float(w["radius"]):
				best = maxf(best, 0.5)
	for d in [1.5, 3.0]:
		var q: Vector2 = p + threat_dir * float(d)
		match obstacle_at(q.x, q.y):
			Obstacle.BUILDING:
				best = maxf(best, 0.8)
			Obstacle.WALL:
				best = maxf(best, 0.7)
			Obstacle.HEDGE:
				best = maxf(best, 0.6)
			Obstacle.WOOD:
				best = maxf(best, 0.4)
	return best

func _works_at(p: Vector2) -> Array:
	return _works.get(Vector2i(floori(p.x / WORK_TILE_M), floori(p.y / WORK_TILE_M)), [])

## Share of a shell's splinters that a roof over p keeps off.
func overhead_at(p: Vector2) -> float:
	var best := 0.0
	for w in _works_at(p):
		if w["type"] == "bunker":
			best = maxf(best, Fieldworks.overhead(w, p))
	return best

func netted(p: Vector2) -> bool:
	for w in _works_at(p):
		if w["type"] == "netting" and bool(w["excavated"]) and p.distance_to(Geometry2D.get_closest_point_to_segment(p, w["a"], w["b"])) < 3.2:
			return true
	return false

## How fast a man gets on at p, as a share of his speed in the open: hedges, wire and walls hold him up.
func speed_at(p: Vector2) -> float:
	var k := InfantrySim.HEDGE_SPEED if obstacle_at(p.x, p.y) == Obstacle.HEDGE else (TRACK_SPEED if not _tracks.is_empty() and on_track(p) else 1.0)
	if _has_water and surface_at(p.x, p.y) == Surface.WATER:
		k *= lerpf(1.0, WADE_SPEED, smoothstep(0.15, 1.0, depth_at(p)))
	for w in _works_at(p):
		if (w["type"] == "wire" or w["type"] == "sandbags") and float(w["progress"]) > 0.3:
			var wire: bool = w["type"] == "wire"
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p, w["a"], w["b"])) < (1.6 if wire else 0.5):
				k = minf(k, lerpf(1.0, Fieldworks.WIRE_SPEED if wire else Fieldworks.WALL_SPEED, float(w["progress"]) * Fieldworks.integrity(w)))
	return k

## True where a round at q meets a sandbag wall about chest high.
func sandbags_stop(q: Vector3, ground: float) -> bool:
	if q.y > ground + 1.1:
		return false
	var p := Vector2(q.x, q.z)
	for w in _works_at(p):
		if w["type"] == "sandbags" and q.y < ground + 1.1 * float(w["progress"]) and p.distance_to(Geometry2D.get_closest_point_to_segment(p, w["a"], w["b"])) < 0.35:
			return true
	return false

## Best covered standing spot near `desired` against fire from `threat_dir`.
func find_cover(desired: Vector2, threat_dir: Vector2, radius: float = 9.0) -> Vector2:
	var best := desired
	var best_score := -INF
	var n := int(radius / OBS_M)
	for ix in range(-n, n + 1):
		for iz in range(-n, n + 1):
			var p := desired + Vector2(ix, iz) * OBS_M
			var off := p.distance_to(desired)
			if off > radius or obstacle_at(p.x, p.y) == Obstacle.BUILDING:
				continue
			var score := cover_at(p, threat_dir) - off * 0.03
			if score > best_score:
				best_score = score
				best = p
	return best

# ------------------------------------------------------------------ earthworks

func clear_works() -> void:
	_works.clear()
	clear_structures()

## Buildings put up during the war block sight and movement like any house. The ground under them comes
## back when they go.
func stamp_structure(center: Vector2, size: Vector2, yaw: float) -> void:
	var half := size * 0.5
	var n := ceili(half.length() / OBS_M)
	for ix in range(-n, n + 1):
		for iz in range(-n, n + 1):
			var off := Vector2(ix, iz) * OBS_M
			var local := off.rotated(yaw)
			var i := _obs_index(center.x + off.x, center.y + off.y)
			if i >= 0 and absf(local.x) <= half.x and absf(local.y) <= half.y:
				if not _covered.has(i):
					_covered[i] = _obstacles[i]
				_obstacles[i] = Obstacle.BUILDING

func clear_structures() -> void:
	for i in _covered:
		_obstacles[i] = _covered[i]
	_covered.clear()
	_tracks.clear()

func add_track(a: Vector2, b: Vector2) -> void:
	_tracks.append([a, b])

func on_track(p: Vector2) -> bool:
	for t in _tracks:
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p, t[0], t[1])) < 5.0:
			return true
	return false

## Registers a trench or other fieldwork. The dictionary is kept by reference, so digging and damage show
## up here.
func add_trench(work: Dictionary) -> void:
	work["type"] = Fieldworks.kind_of(work)
	_index_work(work, (work["a"] as Vector2).min(work["b"]), (work["a"] as Vector2).max(work["b"]), 4.5)

func add_crater(center: Vector2, radius: float, depth: float) -> void:
	_index_work({"type": "crater", "c": center, "radius": radius, "depth": depth}, center, center, radius * 1.8)

func _index_work(work: Dictionary, lo: Vector2, hi: Vector2, margin: float) -> void:
	for tx in range(floori((lo.x - margin) / WORK_TILE_M), floori((hi.x + margin) / WORK_TILE_M) + 1):
		for tz in range(floori((lo.y - margin) / WORK_TILE_M), floori((hi.y + margin) / WORK_TILE_M) + 1):
			var key := Vector2i(tx, tz)
			if not _works.has(key):
				_works[key] = []
			_works[key].append(work)

# ------------------------------------------------------------------ building the base sector

func _obs_index(x: float, z: float) -> int:
	var ix := floori((x - SectorLayout.MIN_X) / OBS_M)
	var iz := floori((z - SectorLayout.MIN_Z) / OBS_M)
	if ix < 0 or iz < 0 or ix >= OBS_N or iz >= OBS_N:
		return -1
	return iz * OBS_N + ix

func _build() -> void:
	_heights.resize(GRID_N * GRID_N)
	_obstacles.resize(OBS_N * OBS_N)
	_surface.resize(OBS_N * OBS_N)
	if SectorLayout.WORLD != null:
		_build_country()
		_cut_rivers()
		_flood()
		for place in SectorLayout.SITES:
			if place["kind"] == "farm" or place["kind"] == "village":
				_stamp_pad(place["pos"], 30.0, 75.0)
			elif place["kind"] == "strongpoint":
				_stamp_pad(place["pos"], 24.0, 60.0)
	else:
		_build_hills()
	_stamp_pad(SectorLayout.VILLAGE, 40.0, 95.0)
	_stamp_pad(SectorLayout.BACKLINE_DEPOT, 22.0, 45.0)
	_stamp_pad(SectorLayout.FORWARD_DEPOT, 14.0, 30.0)
	_stamp_road(SectorLayout.SUNKEN_LANE, 2.0, -1.7, 7.0, false)
	for line in SectorLayout.SIDE_ROADS:
		_stamp_road(SectorLayout._points(line), 2.6, -0.1, 7.0, true)
	_stamp_road(SectorLayout.MAIN_ROAD, 4.0, -0.15, 9.0, true)
	_stamp_pad(SectorLayout.HQ, 26.0, 46.0, 0.0)
	_stamp_pad(SectorLayout.GUN_PIT, 9.0, 20.0)
	for y in SectorLayout.YARDS:
		if y["kind"] == "supply":
			_stamp_rect(_surface, y["c"], y["s"], deg_to_rad(float(y["yaw"])), Surface.YARD)
	for yard in [[SectorLayout.HQ, 15.0], [SectorLayout.GUN_PIT, 8.0], [SectorLayout.BACKLINE_DEPOT, 17.0], [SectorLayout.FORWARD_DEPOT, 11.0], [SectorLayout.TRUCK_YARD, 9.0]]:
		_stamp_disc(_surface, yard[0], yard[1], Surface.YARD)
	_stamp_buildings()
	_stamp_woods()
	_stamp_hedges()

# ------------------------------------------------------------------ a window on a generated country

## The land itself. Worked out every 16 m on all cores and smoothed to the 4 m grid, because asking the
## country a million times over would keep the player waiting.
func _build_country() -> void:
	var world := SectorLayout.WORLD
	var origin := SectorLayout.ORIGIN
	datum = world.height(origin.x, origin.y)
	var corner := origin + Vector2(SectorLayout.MIN_X, SectorLayout.MIN_Z)
	var among := world.rivers_in(Rect2(corner, Vector2.ONE * SectorLayout.SIZE_M))
	var n := int(SectorLayout.SIZE_M / COARSE_M) + 5
	var ratio := int(COARSE_M / GRID_M)
	var inset := COARSE_M * 0.5 - GRID_M * 0.5 # lines the finer picture's points up with the grid
	var lines: Array[PackedFloat32Array] = []
	lines.resize(n)
	var work := func(iz: int) -> void:
		var line := PackedFloat32Array()
		line.resize(n)
		var z := corner.y + (iz - 2) * COARSE_M + inset
		for ix in range(n):
			line[ix] = world.height(corner.x + (ix - 2) * COARSE_M + inset, z, among) - datum
		lines[iz] = line
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(work, n, -1, true))
	var all := PackedFloat32Array()
	for line in lines:
		all.append_array(line)
	var img := Image.create_from_data(n, n, false, Image.FORMAT_RF, all.to_byte_array())
	img.resize(n * ratio, n * ratio, Image.INTERPOLATE_CUBIC)
	_heights = img.get_region(Rect2i(2 * ratio, 2 * ratio, GRID_N, GRID_N)).get_data().to_float32_array()
	for r in SectorLayout.RIDGES: # both lines stand a little higher than what lies between them
		var reach := float(r[2]) * 2.6
		var middle := Vector2(r[0], r[3])
		var lo := _grid_cell(middle - Vector2(reach, 420.0))
		var hi := _grid_cell(middle + Vector2(reach, 420.0))
		for iz in range(lo.y, hi.y + 1):
			var fade := float(r[1]) * (1.0 - smoothstep(150.0, 400.0, absf(SectorLayout.MIN_Z + iz * GRID_M - middle.y)))
			for ix in range(lo.x, hi.x + 1):
				_heights[iz * GRID_N + ix] += fade * exp(-pow((SectorLayout.MIN_X + ix * GRID_M - middle.x) / float(r[2]), 2.0))

## Beds and banks. A river can be waded at a walk through deep mud; a bridge is the quick way over.
func _cut_rivers() -> void:
	var world := SectorLayout.WORLD
	var origin := SectorLayout.ORIGIN
	var dry := bool(world.land["dry"])
	for r in world.rivers_in(Rect2(origin + Vector2(SectorLayout.MIN_X, SectorLayout.MIN_Z), Vector2.ONE * SectorLayout.SIZE_M)):
		var half: float = r["half"]
		var bed := minf(1.15, half * 0.16) # assumption: a stream is knee deep, a river chest deep
		for c in _river_cells(r, half + 14.0, GRID_M, GRID_N, 0.0):
			var level := float(c.z) - datum
			var floor_y := level - (2.0 if dry else bed) * (1.0 - 0.45 * pow(minf(1.0, c.y / half), 2.0))
			var i := int(c.x)
			_heights[i] = lerpf(minf(floor_y, _heights[i]), _heights[i], smoothstep(half - 1.0, half + 11.0, c.y))
		if not dry:
			_has_water = true
			for c in _river_cells(r, half + 6.0, OBS_M, OBS_N, 0.5):
				var ix := int(c.x) % OBS_N
				var iz := int(c.x) / OBS_N
				if base_height_at(SectorLayout.MIN_X + (ix + 0.5) * OBS_M, SectorLayout.MIN_Z + (iz + 0.5) * OBS_M) < float(c.z) - datum - 0.05:
					_surface[int(c.x)] = Surface.WATER

## Cells of a grid within `reach` of a river's middle, as [index, distance, water level above the sea].
func _river_cells(r: Dictionary, reach: float, cell: float, n: int, half_cell: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var world := SectorLayout.WORLD
	var corner := SectorLayout.ORIGIN + Vector2(SectorLayout.MIN_X, SectorLayout.MIN_Z)
	var vertical := int(r["axis"]) == 1
	for k in range(n):
		var along := (corner.y if vertical else corner.x) + (k + half_cell) * cell
		var here := world.near_river(r, corner.x if vertical else along, along if vertical else corner.y).z
		var across := (here - (corner.x if vertical else corner.y)) / cell - half_cell
		var spread := ceili(reach * 2.4 / cell)
		for m in range(maxi(0, int(across) - spread), mini(n, int(across) + spread + 1)):
			var p := Vector2((m + half_cell) * cell, (k + half_cell) * cell) if vertical else Vector2((k + half_cell) * cell, (m + half_cell) * cell)
			var near := world.near_river(r, corner.x + p.x, corner.y + p.y)
			if near.x < reach:
				out.append(Vector3(k * n + m if vertical else m * n + k, near.x, near.y))
	return out

## Everything below sea level near the coast is sea.
func _flood() -> void:
	var world := SectorLayout.WORLD
	if world.coast_side == 0:
		return
	var origin := SectorLayout.ORIGIN
	var by := GRID_N / 8
	var shore := false
	for i in range(9):
		var x := origin.x + SectorLayout.MIN_X + i * SectorLayout.SIZE_M / 8.0
		shore = shore or minf(world.inland(x, origin.y + SectorLayout.MIN_Z), world.inland(x, origin.y + SectorLayout.MIN_Z + SectorLayout.SIZE_M)) < 200.0
	if not shore or by == 0:
		return
	_has_water = true
	for iz in range(GRID_N - 1):
		for ix in range(GRID_N - 1):
			if _heights[iz * GRID_N + ix] < -datum:
				var c := iz * 2 * OBS_N + ix * 2
				for k in [c, c + 1, c + OBS_N, c + OBS_N + 1]:
					_surface[k] = Surface.WATER

func _build_hills() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = SectorLayout.NOISE_SEED
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 1.0 / 430.0
	noise.fractal_octaves = 3
	noise.fractal_gain = 0.38
	var hills := SectorLayout.HILLS_M
	var origin := noise.get_noise_2d(0.0, 0.0) * hills
	var ridge := PackedFloat32Array()
	ridge.resize(GRID_N)
	for ix in range(GRID_N):
		var x := SectorLayout.MIN_X + ix * GRID_M
		var rise := 0.0
		for r in SectorLayout.RIDGES:
			rise += float(r[1]) * exp(-pow((x - float(r[0])) / float(r[2]), 2.0))
		ridge[ix] = rise
	for iz in range(GRID_N):
		var z := SectorLayout.MIN_Z + iz * GRID_M
		var fade := 1.0 - smoothstep(320.0, 620.0, absf(z))
		var valley := SectorLayout.VALLEY_M * smoothstep(300.0, 900.0, absf(z))
		var row := iz * GRID_N
		for ix in range(GRID_N):
			_heights[row + ix] = noise.get_noise_2d(SectorLayout.MIN_X + ix * GRID_M, z) * hills - origin + ridge[ix] * fade + valley

## Levels ground around a site. Without an explicit height it settles at the site's own ground level.
func _stamp_pad(center: Vector2, inner: float, outer: float, level: float = INF) -> void:
	var target := base_height_at(center.x, center.y) if level == INF else level
	var lo := _grid_cell(center - Vector2(outer, outer))
	var hi := _grid_cell(center + Vector2(outer, outer))
	for iz in range(lo.y, hi.y + 1):
		for ix in range(lo.x, hi.x + 1):
			var d := center.distance_to(Vector2(SectorLayout.MIN_X + ix * GRID_M, SectorLayout.MIN_Z + iz * GRID_M))
			if d < outer:
				var i := iz * GRID_N + ix
				_heights[i] = lerpf(target, _heights[i], smoothstep(inner, outer, d))

func _grid_cell(p: Vector2) -> Vector2i:
	return Vector2i(
		clampi(roundi((p.x - SectorLayout.MIN_X) / GRID_M), 0, GRID_N - 1),
		clampi(roundi((p.y - SectorLayout.MIN_Z) / GRID_M), 0, GRID_N - 1)
	)

## Presses a road into the ground: level across its width, following smoothed ground along its length.
func _stamp_road(line: Array[Vector2], half_width: float, offset: float, outer: float, paint: bool) -> void:
	var points: Array[Vector2] = []
	for i in range(line.size() - 1):
		var n := maxi(1, int(line[i].distance_to(line[i + 1]) / 3.0))
		for k in range(n):
			points.append(line[i].lerp(line[i + 1], float(k) / n))
	var levels := PackedFloat32Array()
	for p in points:
		var over := _deck_at(p) if not SectorLayout.BRIDGES.is_empty() else -INF
		levels.append(over if over > -INF else base_height_at(p.x, p.y))
	var best: Dictionary = {} # cell index -> [distance, level]
	for i in range(points.size()):
		var smooth_level := 0.0
		var count := 0
		for k in range(maxi(0, i - 6), mini(points.size(), i + 7)):
			smooth_level += levels[k]
			count += 1
		smooth_level /= count
		var deck := _deck_at(points[i]) if not SectorLayout.BRIDGES.is_empty() else -INF
		if deck > -INF:
			smooth_level = deck - offset
		var lo := _grid_cell(points[i] - Vector2(outer, outer))
		var hi := _grid_cell(points[i] + Vector2(outer, outer))
		for iz in range(lo.y, hi.y + 1):
			for ix in range(lo.x, hi.x + 1):
				var d := points[i].distance_to(Vector2(SectorLayout.MIN_X + ix * GRID_M, SectorLayout.MIN_Z + iz * GRID_M))
				var c := iz * GRID_N + ix
				if d < outer and (not best.has(c) or d < best[c][0]):
					best[c] = [d, smooth_level + offset]
		if paint:
			_stamp_disc(_surface, points[i], half_width, Surface.ROAD)
		else:
			_stamp_disc(_surface, points[i], half_width, Surface.YARD)
	for c in best:
		_heights[c] = lerpf(best[c][1], _heights[c], smoothstep(half_width, outer, best[c][0]))

const DECK_OVER_WATER_M: float = 1.5

## Height of the bridge at p, or -INF where there is none.
func _deck_at(p: Vector2) -> float:
	for b in SectorLayout.BRIDGES:
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p, b["a"], b["b"])) < 1.5:
			return float(b["water"]) - datum + DECK_OVER_WATER_M
	return -INF

func _stamp_disc(grid: PackedByteArray, center: Vector2, radius: float, value: int) -> void:
	var n := ceili(radius / OBS_M)
	for ix in range(-n, n + 1):
		for iz in range(-n, n + 1):
			if Vector2(ix, iz).length() * OBS_M <= radius:
				var i := _obs_index(center.x + ix * OBS_M, center.y + iz * OBS_M)
				if i >= 0:
					grid[i] = value

func _stamp_rect(grid: PackedByteArray, center: Vector2, size: Vector2, yaw: float, value: int) -> void:
	var n := ceili(size.length() * 0.5 / OBS_M)
	for ix in range(-n, n + 1):
		for iz in range(-n, n + 1):
			var off := Vector2(ix, iz) * OBS_M
			var local := off.rotated(yaw)
			if absf(local.x) <= size.x * 0.5 and absf(local.y) <= size.y * 0.5:
				var i := _obs_index(center.x + off.x, center.y + off.y)
				if i >= 0:
					grid[i] = value

func _stamp_buildings() -> void:
	for b in SectorLayout.BUILDINGS:
		var half: Vector2 = b["s"] * 0.5
		var yaw := deg_to_rad(float(b["yaw"]))
		var reach := half.length()
		var center: Vector2 = b["c"]
		var n := ceili(reach / OBS_M)
		for ix in range(-n, n + 1):
			for iz in range(-n, n + 1):
				var off := Vector2(ix, iz) * OBS_M
				var local := off.rotated(yaw)
				if absf(local.x) <= half.x and absf(local.y) <= half.y:
					var i := _obs_index(center.x + off.x, center.y + off.y)
					if i >= 0:
						# A badly shelled house is walls and rubble: cover, but you can see over it.
						_obstacles[i] = Obstacle.WALL if float(b["dmg"]) > 0.65 else Obstacle.BUILDING

func _stamp_woods() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SectorLayout.TREE_SEED
	for w in SectorLayout.WOODS:
		var c: Vector2 = w[0]
		var r: float = w[1]
		for _i in range(int(r * r * (0.05 if SectorLayout.WORLD == null else 0.03))):
			var p := c + Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * r
			_add_tree(p, rng.randf_range(0.85, 1.35))
		_stamp_disc(_obstacles, c, r * 0.9, Obstacle.WOOD)
	for o in SectorLayout.ORCHARDS:
		for ix in range(int(o[2])):
			for iz in range(int(o[3])):
				if rng.randf() < 0.9:
					_add_tree((o[0] as Vector2) + (Vector2(ix, iz) * float(o[4])).rotated(o[1]), rng.randf_range(0.42, 0.55))
	for lot in SectorLayout.LOTS: # and a few in people's gardens
		if rng.randf() < 0.4:
			var side: Vector2 = ((lot[1] as Vector2) - lot[0]).normalized().orthogonal()
			_add_tree((lot[0] as Vector2).lerp(lot[1], rng.randf_range(0.35, 1.0)) + side * rng.randf_range(2.0, 7.0), rng.randf_range(0.4, 0.95))
	if SectorLayout.ORCHARD.is_empty():
		return
	var o: Vector2 = SectorLayout.ORCHARD[0]
	for ix in range(int(SectorLayout.ORCHARD[1])):
		for iz in range(int(SectorLayout.ORCHARD[2])):
			if rng.randf() < 0.85:
				_add_tree(o + Vector2(ix, iz) * float(SectorLayout.ORCHARD[3]), rng.randf_range(0.42, 0.55))

func _add_tree(p: Vector2, scale: float) -> void:
	if SectorLayout.contains(p) and surface_at(p.x, p.y) == Surface.FIELD and obstacle_at(p.x, p.y) != Obstacle.BUILDING:
		trees.append(Vector3(p.x, scale, p.y))

func _stamp_hedges() -> void:
	for pair in SectorLayout.FRONT_HEDGES:
		hedges.append([pair[0], pair[1]])
	if not SectorLayout.PARCELS.is_empty():
		_stamp_parcels()
		return
	# Small irregular bocage fields everywhere else.
	var rng := RandomNumberGenerator.new()
	rng.seed = SectorLayout.HEDGE_SEED
	var spacing := 142.0
	var count := int(SectorLayout.SIZE_M / spacing) + 1
	var world := SectorLayout.WORLD
	var nodes: Dictionary = {}
	for ix in range(count):
		for iz in range(count):
			nodes[Vector2i(ix, iz)] = Vector2(
				SectorLayout.MIN_X + ix * spacing + rng.randf_range(-32.0, 32.0),
				SectorLayout.MIN_Z + iz * spacing + rng.randf_range(-32.0, 32.0)
			)
	for key in nodes:
		for step in [Vector2i(1, 0), Vector2i(0, 1)]:
			if not nodes.has(key + step) or rng.randf() > SectorLayout.FIELD_CHANCE:
				continue
			var a: Vector2 = nodes[key]
			var b: Vector2 = nodes[key + step]
			if world != null and not world.enclosed(SectorLayout.ORIGIN.x + a.x, SectorLayout.ORIGIN.y + a.y):
				continue # open country
			if not _in_front_area(a) and not _in_front_area(b) and not _in_front_area((a + b) * 0.5):
				hedges.append([a, b])
	_stamp_lines(hedges, Obstacle.WALL if SectorLayout.BOUNDARY == "wall" else Obstacle.HEDGE)

func _stamp_lines(lines: Array, kind: int, step: float = 1.0) -> void:
	for h in lines:
		var a: Vector2 = h[0]
		var b: Vector2 = h[1]
		var n := maxi(1, int(a.distance_to(b) / step))
		for i in range(n + 1):
			var p := a.lerp(b, float(i) / n)
			if hedge_allowed(p):
				for off in [Vector2.ZERO, Vector2(OBS_M, 0.0), Vector2(0.0, OBS_M)]:
					var c := _obs_index(p.x + off.x - 1.0, p.y + off.y - 1.0)
					if c >= 0 and _obstacles[c] == Obstacle.NONE:
						_obstacles[c] = kind

## The fields, lots and churchyards of a hexagon. Lots in the middle of a town have walls, those further out
## hedges; where the country has no hedges everything is walled.
func _stamp_parcels() -> void:
	fields = Fields.new(SectorLayout.PARCELS, SectorLayout.FIELD_CHANCE)
	var stone := SectorLayout.BOUNDARY == "wall"
	(walls if stone else hedges).append_array(fields.edges)
	var core: float = SectorLayout.PARCELS["reach"] * 0.6
	for lot in SectorLayout.LOTS:
		(walls if stone or (lot[0] as Vector2).distance_to(SectorLayout.PARCELS["town"]) < core else hedges).append(lot)
	for y in SectorLayout.YARDS:
		if y["kind"] == "cemetery":
			var half: Vector2 = y["s"] * 0.5
			var ring: Array = [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1)].map(func(k: Vector2) -> Vector2: return y["c"] + (half * k).rotated(-deg_to_rad(float(y["yaw"]))))
			for i in range(4):
				walls.append([ring[i], ring[i + 1]])
	_stamp_lines(hedges, Obstacle.HEDGE, 1.8)
	_stamp_lines(walls, Obstacle.WALL, 1.8)

## Hedges leave gaps for roads, yards and houses.
func hedge_allowed(p: Vector2) -> bool:
	var ix := floori((p.x - SectorLayout.MIN_X) / OBS_M)
	var iz := floori((p.y - SectorLayout.MIN_Z) / OBS_M)
	if ix < 2 or iz < 2 or ix >= OBS_N - 2 or iz >= OBS_N - 2:
		return true # nothing stands along the very edge
	var i := iz * OBS_N + ix
	if _surface[i] != 0 or _surface[i - 2] != 0 or _surface[i + 2] != 0 or _surface[i - 2 * OBS_N] != 0 or _surface[i + 2 * OBS_N] != 0: # 0 is open field
		return false
	const HOUSE := Obstacle.BUILDING
	if _obstacles[i] == HOUSE or _obstacles[i - 2] == HOUSE or _obstacles[i + 2] == HOUSE or _obstacles[i - 2 * OBS_N] == HOUSE or _obstacles[i + 2 * OBS_N] == HOUSE:
		return false
	return p.distance_to(SectorLayout.HQ) > 40.0 and p.distance_to(SectorLayout.GUN_PIT) > 26.0

func _in_front_area(p: Vector2) -> bool:
	return SectorLayout.FRONT_AREA.has_point(p)
