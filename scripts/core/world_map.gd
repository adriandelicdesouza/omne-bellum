class_name WorldMap
extends RefCounted
## The generated country a war is fought over (D8, D10, docs/12). One continuous piece of land, grown from
## the campaign's seed: hills, rivers that run to the sea, coast, forest and open fields, and the places
## where roads cross from one region into the next. Regions are windows on it, so a river that leaves one
## region enters its neighbour at the same spot. Nothing here is stored: the seed gives it all back.
##
## World metres: x east and z south from the north-west corner of region (0, 0). Height 0 is the sea.

const REGION_M: float = 4000.0
## Where a region's headquarters stands, from the region's north-west corner. Sector coordinates start here.
const HQ_IN_REGION: Vector2 = Vector2(1400.0, 2000.0)
const RIVER_STEP_M: float = 50.0
const BEYOND_M: float = 5000.0 # rivers and land go on past the last regions, so no edge is ever seen
const VALLEY_M: float = 650.0

# assumption: all shapes are chosen by eye for each kind of country. Heights and widths in metres.
const LANDS: Dictionary = {
	"europe_farmland": {"broad": 16.0, "mid": 11.0, "hills": 8.0, "peaks": 22.0, "river": 12.0, "stream": 4.5, "coast": 0.7, "forest": 0.16, "fields": 0.70, "dry": false},
	"mountain_valley": {"broad": 24.0, "mid": 16.0, "hills": 9.0, "peaks": 210.0, "river": 9.0, "stream": 4.0, "coast": 0.0, "forest": 0.30, "fields": 0.30, "dry": false},
	"desert_highway": {"broad": 14.0, "mid": 10.0, "hills": 4.0, "peaks": 46.0, "river": 13.0, "stream": 6.0, "coast": 0.35, "forest": 0.62, "fields": 0.08, "dry": true},
	"urban_ruins": {"broad": 11.0, "mid": 7.0, "hills": 3.0, "peaks": 14.0, "river": 20.0, "stream": 5.0, "coast": 0.6, "forest": 0.42, "fields": 0.35, "dry": false},
	"winter_steppe": {"broad": 13.0, "mid": 9.0, "hills": 5.0, "peaks": 8.0, "river": 11.0, "stream": 4.5, "coast": 0.25, "forest": 0.28, "fields": 0.28, "dry": false}
}
const NAME_PARTS: Dictionary = {
	"europe_farmland": [["Mont", "Val", "Bois", "Pont", "Clair", "Haute", "Belle", "Roche", "Vieux-", "Grand-"], ["mare", "court", "ville", "fosse", "bray", "lande", "croix", "mesnil", "orme", "rive"]],
	"mountain_valley": [["Dara ", "Tor ", "Shin ", "Ghar ", "Spin ", "Loy ", "Pul-e-", "Sang ", "Bala ", "Kuz "], ["Zarin", "Wardak", "Nawur", "Kamar", "Lashta", "Mirzan", "Sarobi", "Tangi", "Kalay", "Barmal"]],
	"desert_highway": [["Bir ", "Wadi ", "Tel ", "Qasr ", "Ain ", "Umm ", "Jebel ", "Abu ", "Khirbet ", "Ras "], ["Sahra", "Nakhl", "Hamra", "Rimal", "Zarqa", "Jadid", "Safir", "Melh", "Faris", "Dawar"]],
	"urban_ruins": [["North ", "South ", "Upper ", "Lower ", "Old ", "New ", "East ", "West ", "Outer ", "Mill "], ["Docks", "Yards", "Terraces", "Works", "Heights", "Bridge", "Gardens", "Barracks", "Exchange", "Embankment"]],
	"winter_steppe": [["Novo", "Staro", "Verkhne", "Nizhne", "Krasno", "Bilo", "Sukho", "Vysoko", "Chorno", "Dalne"], ["polye", "pillya", "hirsk", "vodne", "kamyanka", "lyman", "sillya", "balka", "dolyna", "stavy"]]
}

static var _latest: WorldMap = null

var world_seed: int
var biome: String
var cols: int
var rows: int
var size: Vector2
var land: Dictionary
var coast_side: int = 0 # -1 sea to the north, 1 to the south, 0 none
var rivers: Array[Dictionary] = []
var _broad := FastNoiseLite.new()
var _mid := FastNoiseLite.new()
var _hills := FastNoiseLite.new()
var _peaks := FastNoiseLite.new()
var _woods := FastNoiseLite.new()
var _fields := FastNoiseLite.new()
var _bend := FastNoiseLite.new()

## The country for a war. Asking again for the same one costs nothing.
static func of(new_seed: int, new_biome: String, new_cols: int, new_rows: int) -> WorldMap:
	if _latest == null or _latest.world_seed != new_seed or _latest.biome != new_biome or _latest.cols != new_cols or _latest.rows != new_rows:
		_latest = WorldMap.new(new_seed, new_biome, new_cols, new_rows)
	return _latest

func _init(new_seed: int, new_biome: String, new_cols: int, new_rows: int) -> void:
	world_seed = new_seed
	biome = new_biome if LANDS.has(new_biome) else "europe_farmland"
	cols = new_cols
	rows = new_rows
	size = Vector2(cols, rows) * REGION_M
	land = LANDS[biome]
	_noise(_broad, 1, 7000.0, 2)
	_noise(_mid, 2, 1500.0, 2)
	_noise(_hills, 3, 430.0, 3)
	_hills.fractal_gain = 0.38 # as in SectorTerrain, so slopes a man meets are the same as before
	_noise(_peaks, 4, 2400.0, 3)
	_peaks.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_noise(_woods, 5, 900.0, 2)
	_noise(_fields, 6, 2600.0, 1)
	_noise(_bend, 7, 1000.0, 1)
	var rng := dice("country")
	if rng.randf() < float(land["coast"]):
		coast_side = 1 if rng.randf() < 0.5 else -1
	_run_rivers(rng)

func _noise(n: FastNoiseLite, salt: int, wave_m: float, octaves: int) -> void:
	n.seed = (world_seed * 7 + salt * 1013) & 0x7fffffff
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 1.0 / wave_m
	n.fractal_octaves = octaves

## A generator of its own for each thing that is decided by chance, so adding one never moves another.
func dice(what: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("%d/%s/%s" % [world_seed, biome, what]).hash()
	return rng

# ------------------------------------------------------------------ regions

static func origin_of(col: int, row: int) -> Vector2:
	return Vector2(col, row) * REGION_M + HQ_IN_REGION

## Where the W-E road of a row crosses the border on the west side of a column, as world z.
func road_gate(col: int, row: int) -> float:
	return (row + 0.5) * REGION_M + dice("gate/%d/%d" % [col, row]).randf_range(-520.0, 520.0)

## Where the N-S road of a column crosses the border on the north side of a row, as world x. Looks for dry land.
func cross_gate(col: int, row: int) -> float:
	var rng := dice("cross/%d/%d" % [col, row])
	var best := 0.0
	var room := -INF
	for _i in range(6):
		var x := col * REGION_M + HQ_IN_REGION.x + rng.randf_range(350.0, 1500.0)
		var free := river_distance(Vector2(x, row * REGION_M))
		if free > room:
			room = free
			best = x
		if room > 160.0:
			break
	return best

## Made-up names for the country's places, all different.
func names(count: int, first: Array) -> Array:
	var out: Array = first.duplicate()
	var parts: Array = NAME_PARTS[biome]
	for a in parts[0]:
		for b in parts[1]:
			out.append(String(a) + String(b))
	var rng := dice("names")
	for i in range(out.size() - 1, 0, -1): # Fisher-Yates
		var k := rng.randi() % (i + 1)
		var swap: String = out[i]
		out[i] = out[k]
		out[k] = swap
	while out.size() < count:
		out.append("%s %d" % [out[out.size() % 100], out.size()])
	return out.slice(0, count)

# ------------------------------------------------------------------ the land

## Metres to the shore: positive inland, negative at sea.
func inland(x: float, z: float) -> float:
	if coast_side == 0:
		return INF
	var edge := 900.0 + _bend.get_noise_2d(x * 0.35, 500.0) * 650.0 + _bend.get_noise_2d(x * 1.3, 900.0) * 130.0
	return (size.y - edge - z) if coast_side > 0 else (z - edge)

## Height of the ground above the sea before rivers have cut into it.
func _raw_height(x: float, z: float) -> float:
	var h := 30.0 + _broad.get_noise_2d(x, z) * float(land["broad"]) + _mid.get_noise_2d(x, z) * float(land["mid"]) + _hills.get_noise_2d(x, z) * float(land["hills"])
	# High ground stands between the rows, so every row has a valley an army can move along
	var off := absf(fposmod(z, REGION_M) - REGION_M * 0.5)
	h += maxf(0.0, _peaks.get_noise_2d(x, z) + 0.25) * float(land["peaks"]) * smoothstep(560.0, 1500.0, off)
	h = maxf(h, 3.0)
	if coast_side != 0:
		var d := inland(x, z)
		if d < 800.0:
			h = lerpf(-9.0, h, smoothstep(-260.0, 800.0, d))
	return h

## Height above the sea, with broad river valleys but without the river beds (SectorTerrain cuts those).
func height(x: float, z: float, among: Array[Dictionary] = rivers) -> float:
	var h := _raw_height(x, z)
	for r in among:
		var near := near_river(r, x, z)
		if near.x < VALLEY_M and h > 0.0:
			h = lerpf(near.y + 1.0, h, smoothstep(float(r["half"]) + 8.0, VALLEY_M, near.x))
	return h

## How wooded the country is here, above 0 inside a forest.
func forest(x: float, z: float) -> float:
	return _woods.get_noise_2d(x, z) - float(land["forest"])

## True where the land is parcelled in small fields, false in open country.
func enclosed(x: float, z: float) -> bool:
	return _fields.get_noise_2d(x, z) > -0.12

# ------------------------------------------------------------------ rivers

## Great rivers run north to south, one for about every three columns, and streams join them from the
## side. A river is a list of positions across its own direction, one every RIVER_STEP_M.
func _run_rivers(rng: RandomNumberGenerator) -> void:
	var great := maxi(1, roundi(cols / 3.0))
	for i in range(great):
		var middle := size.x * (i + 0.5 + rng.randf_range(-0.28, 0.28)) / great
		var salt := 3000.0 + i * 700.0
		var r := {"axis": 1, "from": -BEYOND_M, "half": float(land["river"]), "pos": PackedFloat32Array(), "level": PackedFloat32Array(), "south": coast_side >= 0}
		var steps := int((size.y + BEYOND_M * 2.0) / RIVER_STEP_M) + 1
		var course := func(z: float) -> float: return middle + _bend.get_noise_2d(z * 0.22, salt) * 1900.0 + _bend.get_noise_2d(z * 0.9, salt + 200.0) * 330.0
		var stretches: Array = range(rows).map(func(row: int) -> Vector2: return _free_stretch(course.call((row + 0.5) * REGION_M)))
		for k in range(steps):
			var z := -BEYOND_M + k * RIVER_STEP_M
			var x: float = course.call(z)
			var row := clampi(floori(z / REGION_M), 0, rows - 1)
			var pull := 1.0 - smoothstep(600.0, 1600.0, absf(z - (row + 0.5) * REGION_M))
			r["pos"].append(lerpf(x, clampf(x, stretches[row].x, stretches[row].y), pull))
		_level(r, bool(r["south"]), -INF)
		_box(r)
		rivers.append(r)
	for row in range(rows + 1):
		for i in range(great):
			for side in [-1.0, 1.0]:
				if rng.randf() < 0.45:
					_run_stream(rng, rivers[i], row, side)

func _run_stream(rng: RandomNumberGenerator, main: Dictionary, row: int, side: float) -> void:
	var about := row * REGION_M + rng.randf_range(-600.0, 600.0) # between two rows of headquarters
	var mouth := near_river(main, 0.0, about).z
	var length := rng.randf_range(2600.0, 6500.0)
	var salt := 9000.0 + row * 310.0 + side * 77.0 + float(rivers.size()) * 41.0
	var r := {"axis": 0, "from": minf(mouth, mouth + side * length), "half": float(land["stream"]), "pos": PackedFloat32Array(), "level": PackedFloat32Array()}
	var steps := int(length / RIVER_STEP_M) + 1
	var at_mouth := _bend.get_noise_2d(mouth * 0.8, salt) * 420.0
	for k in range(steps):
		var x := float(r["from"]) + k * RIVER_STEP_M
		r["pos"].append(about + _bend.get_noise_2d(x * 0.8, salt) * 420.0 - at_mouth)
	_level(r, side < 0.0, near_river(main, mouth, about).y)
	_box(r)
	rivers.append(r)

func _box(r: Dictionary) -> void:
	var box := Rect2(river_point(r, 0), Vector2.ZERO)
	for i in range(1, r["pos"].size()):
		box = box.expand(river_point(r, i))
	r["box"] = box.grow(VALLEY_M)

## The rivers that matter within an area. Pass them to height() when asking about many points there.
func rivers_in(area: Rect2) -> Array[Dictionary]:
	return rivers.filter(func(r: Dictionary) -> bool: return (r["box"] as Rect2).intersects(area))

## A camp, its depot and the first line never lie in a river: beside each row of headquarters it keeps to
## the ground behind them, between the lines or beyond the enemy. Returns that stretch as world x.
func _free_stretch(x: float) -> Vector2:
	var col := floori(x / REGION_M)
	var local := x - col * REGION_M - HQ_IN_REGION.x
	var best := Vector2.ZERO
	var least := INF
	for free in [Vector2(1100.0 - REGION_M, -620.0), Vector2(450.0, 540.0), Vector2(1100.0, REGION_M - 620.0)]:
		var off := absf(clampf(local, free.x, free.y) - local)
		if off < least:
			least = off
			best = free
	return best + Vector2.ONE * (x - local)

## Water never runs uphill: from the source down, the level only falls.
func _level(r: Dictionary, down_the_list: bool, mouth: float) -> void:
	var n: int = r["pos"].size()
	var levels := PackedFloat32Array()
	levels.resize(n)
	var now := INF
	for k in range(n):
		var i := k if down_the_list else n - 1 - k
		var p := river_point(r, i)
		now = maxf(0.0, minf(now, _raw_height(p.x, p.y) - 2.0))
		if mouth > -INF: # a stream comes in level with the river it joins
			now = maxf(now, mouth)
			levels[i] = lerpf(now, mouth, smoothstep(0.55, 1.0, k / float(n - 1)))
		else:
			levels[i] = now
	r["level"] = levels

func river_point(r: Dictionary, i: int) -> Vector2:
	var along := float(r["from"]) + i * RIVER_STEP_M
	return Vector2(r["pos"][i], along) if int(r["axis"]) == 1 else Vector2(along, r["pos"][i])

## Distance to a river's middle, the height of its water there, and its position across its own direction.
func near_river(r: Dictionary, x: float, z: float) -> Vector3:
	var vertical := int(r["axis"]) == 1
	var along := ((z if vertical else x) - float(r["from"])) / RIVER_STEP_M
	var pos: PackedFloat32Array = r["pos"]
	var last := pos.size() - 1
	var past := maxf(-along, along - last) * RIVER_STEP_M
	var i := clampi(int(along), 0, last - 1)
	var k := clampf(along - i, 0.0, 1.0)
	# The slope of the course runs on smoothly from one stretch to the next. With one slope for each
	# stretch the distance would jump at every joint, and the valley sides with it.
	var before := pos[i + 1] - pos[maxi(0, i - 1)] if i > 0 else (pos[1] - pos[0]) * 2.0
	var after := pos[i + 2] - pos[i] if i + 2 <= last else (pos[last] - pos[last - 1]) * 2.0
	var bend := lerpf(before, after, k) / (RIVER_STEP_M * 2.0)
	var here := lerpf(pos[i], pos[i + 1], k)
	var d := absf((x if vertical else z) - here) / sqrt(1.0 + bend * bend)
	if past > 0.0:
		d = Vector2(d, past).length()
	var levels: PackedFloat32Array = r["level"]
	return Vector3(d, lerpf(levels[i], levels[i + 1], k), here)

## Metres from a point to the nearest bank, below 0 in the water.
func river_distance(p: Vector2) -> float:
	var best := INF
	for r in rivers:
		best = minf(best, near_river(r, p.x, p.y).x - float(r["half"]))
	return best

## Level of the water at a point, or -INF on dry land. The sea is at 0.
func water_level(p: Vector2) -> float:
	if bool(land["dry"]):
		return 0.0 if inland(p.x, p.y) < 0.0 else -INF
	for r in rivers:
		var near := near_river(r, p.x, p.y)
		if near.x < float(r["half"]) + 5.0:
			return near.y
	return 0.0 if inland(p.x, p.y) < 400.0 else -INF
