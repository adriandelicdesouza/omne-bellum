class_name CountrySheet
extends RefCounted
## Small-scale map of a whole generated country (docs/12): relief, forest, water and the roads between
## towns, painted once on worker threads from the same WorldMap the regions are cut from.

const M_PER_PIXEL: float = 40.0
const HEX_M_PER_PIXEL: float = 80.0 # a country of hexagons is up to 100 km across

# By WorldMap.Style: fields are green and patched, crossroads pale, towns and cities built over
const GROUND: Array[Color] = [Color(0.80, 0.77, 0.58), Color(0.87, 0.81, 0.66), Color(0.80, 0.70, 0.57), Color(0.73, 0.61, 0.52)]
const PATCHWORK: Array[float] = [0.30, 0.12, 0.10, 0.04]
const WOODED: Array[float] = [0.42, 0.20, 0.14, 0.05]

static var _texture: ImageTexture
static var _painted: WorldMap
static var _job: int = -1
static var _image: Image

## The painted sheet, or null while it is still being painted.
static func texture(world: WorldMap) -> ImageTexture:
	if _painted == world and _texture != null:
		return _texture
	if _job < 0:
		_painted = world
		_texture = null
		_job = WorkerThreadPool.add_task(func() -> void: _image = _paint(world))
	if WorkerThreadPool.is_task_completed(_job):
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1
		if _painted == world:
			_texture = ImageTexture.create_from_image(_image)
	return _texture

static func _paint(world: WorldMap) -> Image:
	if world.hex:
		return _paint_hexagons(world)
	var n := Vector2i(world.size / M_PER_PIXEL)
	var img := Image.create_empty(n.x, n.y, false, Image.FORMAT_RGB8)
	var paper := Color(0.80, 0.74, 0.59)
	var above := PackedFloat32Array()
	above.resize(n.x)
	for y in range(n.y):
		var z := (y + 0.5) * M_PER_PIXEL
		var before := 0.0
		for x in range(n.x):
			var wx := (x + 0.5) * M_PER_PIXEL
			var h := world._raw_height(wx, z)
			var c := paper
			if h < 0.0:
				c = MapSheet.WATER
			else:
				c = c.lerp(Color(0.66, 0.50, 0.34), clampf((h - 40.0) / 220.0, 0.0, 0.7))
				if world.forest(wx, z) > 0.0:
					c = c.lerp(Color(0.40, 0.50, 0.30), 0.55)
				if x > 0 and y > 0:
					c *= 1.0 + clampf(((h - before) + (h - above[x])) * 0.022, -0.20, 0.20)
			before = h
			above[x] = h
			img.set_pixel(x, y, c)
	if not bool(world.land["dry"]):
		for r in world.rivers:
			var wide := float(r["half"]) > 7.0
			for i in range(r["pos"].size()):
				_dot(img, world.river_point(r, i) / M_PER_PIXEL, 1 if wide else 0, MapSheet.WATER.darkened(0.12))
	for row in range(world.rows):
		for col in range(world.cols):
			var origin := WorldMap.origin_of(col, row)
			var town: Vector2 = origin + CountryLayout.frame(world, col, row)["goal"]
			var west := Vector2(col * WorldMap.REGION_M, world.road_gate(col, row))
			var east := Vector2((col + 1) * WorldMap.REGION_M, world.road_gate(col + 1, row))
			for leg in [[west, origin], [origin, town], [town, east]]:
				_road(img, world, leg[0], leg[1], 1)
			for gate in [Vector2(world.cross_gate(col, row), row * WorldMap.REGION_M), Vector2(world.cross_gate(col, row + 1), (row + 1) * WorldMap.REGION_M)]:
				_road(img, world, town, gate, 0)
	return img

## The same land for a country of hexagons: highways stand out, and cities and towns show as the dark
## patches of houses they are.
static func _paint_hexagons(world: WorldMap) -> Image:
	var n := Vector2i(world.size / HEX_M_PER_PIXEL)
	var lines: Array[PackedByteArray] = []
	lines.resize(n.y)
	var work := func(y: int) -> void:
		var line := PackedByteArray()
		line.resize(n.x * 3)
		var z := (y + 0.5) * HEX_M_PER_PIXEL
		var before := world._raw_height(-0.5 * HEX_M_PER_PIXEL, z)
		for x in range(n.x):
			var wx := (x + 0.5) * HEX_M_PER_PIXEL
			var h := world._raw_height(wx, z)
			var row := clampi(int(z / WorldMap.HEX_ROW_M), 0, world.rows - 1) # the tile, or the one above it near its top corners
			var col := clampi(int((wx - world.left_of(row)) / WorldMap.REGION_M), 0, world.cols - 1)
			if row > 0 and WorldMap.inside_hex(Vector2(wx, z) - world.centre(col, row)) < 0.0:
				row -= 1
				col = clampi(int((wx - world.left_of(row)) / WorldMap.REGION_M), 0, world.cols - 1)
			var style := world.style_of(col, row)
			var c := GROUND[style]
			if h < 0.0:
				c = MapSheet.WATER
			else:
				c = c.lerp(Color(0.66, 0.50, 0.34), clampf((h - 40.0) / 220.0, 0.0, 0.7))
				if world.enclosed(wx, z): # parcelled land, a patchwork even from this high up
					var patch := fposmod(sin(floorf(wx / 320.0) * 12.9898 + floorf(z / 240.0) * 78.233) * 43758.5, 1.0)
					c = c.lerp(MapSheet.CROPS[1 + int(patch * 5.0)], PATCHWORK[style])
				if world.forest(wx, z) > 0.0:
					c = c.lerp(Color(0.38, 0.49, 0.28), WOODED[style])
				c *= 1.0 + clampf((h - before) * 0.022, -0.18, 0.18)
			before = h
			line[x * 3] = clampi(roundi(c.r * 255.0), 0, 255)
			line[x * 3 + 1] = clampi(roundi(c.g * 255.0), 0, 255)
			line[x * 3 + 2] = clampi(roundi(c.b * 255.0), 0, 255)
		lines[y] = line
	if OS.get_processor_count() < 4: # as in MapSheet._paint()
		for y in range(n.y):
			work.call(y)
	else:
		WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(work, n.y, -1, true))
	var bytes := PackedByteArray()
	for line in lines:
		bytes.append_array(line)
	var img := Image.create_from_data(n.x, n.y, false, Image.FORMAT_RGB8, bytes)
	if not bool(world.land["dry"]):
		for r in world.rivers:
			for i in range(r["pos"].size()):
				_dot(img, world.river_point(r, i) / HEX_M_PER_PIXEL, 1 if float(r["half"]) > 7.0 else 0, MapSheet.WATER.darkened(0.12))
	for highways in [false, true]: # so the small roads never run over the big ones
		for row in range(world.rows):
			for col in range(world.cols):
				var home := world.home(col, row)
				var town := home + (CountryLayout.frame(world, col, row)["goal"] as Vector2)
				for gate in world.gates(col, row):
					if gate["highway"] == highways:
						var legs: Array = [[gate["at"], home], [home, town]] if gate["side"] == 3 else [[town, gate["at"]]]
						for leg in legs:
							_road(img, world, leg[0], leg[1], 1 if highways else 0, HEX_M_PER_PIXEL)
	var rng := world.dice("roofs")
	for row in range(world.rows):
		for col in range(world.cols):
			var style := world.style_of(col, row)
			var town := world.home(col, row) + (CountryLayout.frame(world, col, row)["goal"] as Vector2)
			var big: float = [90.0, 170.0, 420.0, 760.0][style]
			for _i in range([2, 5, 34, 120][style]):
				_dot(img, (town + Vector2(rng.randfn(), rng.randfn()) * big * 0.5) / HEX_M_PER_PIXEL, 0, Color(0.33, 0.18, 0.13))
	return img

static func _road(img: Image, world: WorldMap, a: Vector2, b: Vector2, r: int, scale: float = M_PER_PIXEL) -> void:
	var steps := int(a.distance_to(b) / scale * 1.5)
	for i in range(steps + 1):
		var p := a.lerp(b, i / float(maxi(1, steps)))
		if world.inland(p.x, p.y) > 100.0:
			_dot(img, p / scale, r, Color(0.42, 0.31, 0.20) if r == 0 or i % 2 == 0 else Color(0.50, 0.38, 0.24))

static func _dot(img: Image, p: Vector2, r: int, color: Color) -> void:
	for x in range(int(p.x), int(p.x) + r + 1):
		for y in range(int(p.y), int(p.y) + r + 1):
			if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
				img.set_pixel(x, y, color)
