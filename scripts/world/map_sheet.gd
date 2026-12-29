class_name MapSheet
extends RefCounted
## Paper map of the tactical area, painted once from the terrain, roads, hedges and buildings.
## The dugout table and the Map Table screen share it.

static var AREA: Rect2: # metres, x and z
	get: return SectorLayout.SHEET
static var PIXELS: Vector2i:
	get: return Vector2i(1800, 990) if SectorLayout.WORLD == null else Vector2i(3600, 1980)

const WATER := Color(0.50, 0.60, 0.62)

static var _texture: ImageTexture
static var _painted_id: String = ""
static var _job: int = -1
static var _job_image: Image

static func texture() -> ImageTexture:
	if _texture == null or _painted_id != SectorLayout.ID:
		if _job < 0:
			prepare()
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1
		_painted_id = SectorLayout.ID
		_texture = ImageTexture.create_from_image(_job_image)
	return _texture

## Starts painting on a worker thread. The terrain must not change until ready() is true.
static func prepare() -> void:
	if _job < 0 and _painted_id != SectorLayout.ID:
		_job = WorkerThreadPool.add_task(func() -> void: _job_image = _paint())

static func ready() -> bool:
	return _job < 0 or WorkerThreadPool.is_task_completed(_job)

static func to_uv(p: Vector2) -> Vector2:
	return (p - AREA.position) / AREA.size

static func from_uv(uv: Vector2) -> Vector2:
	return AREA.position + uv * AREA.size

static func _px(p: Vector2) -> Vector2:
	return to_uv(p) * Vector2(PIXELS)

static func _paint() -> Image:
	var t := SectorSim.terrain
	var whole := SectorLayout.WORLD != null
	var pixels := PIXELS
	# Base tone, contours and woods at a fraction of full size, then scaled up smoothly
	var small := pixels / (4 if whole else 3)
	var step := 4.0 if whole else 2.0
	var contour := 5.0 if whole else 2.0
	var img := Image.create_empty(small.x, small.y, false, Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.03
	var paper := Color(0.80, 0.74, 0.59)
	for y in range(small.y):
		for x in range(small.x):
			var p := from_uv(Vector2(x + 0.5, y + 0.5) / Vector2(small))
			var c := paper * (1.0 + noise.get_noise_2d(x, y) * 0.07)
			var h := t.base_height_at(p.x, p.y)
			var hx := t.base_height_at(p.x + step, p.y)
			var hy := t.base_height_at(p.x, p.y + step)
			c = c * (1.0 + clampf((h - hx) * 0.10 + (h - hy) * 0.06, -0.10, 0.10))
			if floorf(h / contour) != floorf(hx / contour) or floorf(h / contour) != floorf(hy / contour):
				c = c.lerp(Color(0.55, 0.36, 0.20), 0.45)
			if t.obstacle_at(p.x, p.y) == SectorTerrain.Obstacle.WOOD:
				c = c.lerp(Color(0.38, 0.48, 0.28), 0.62)
			if whole and t.surface_at(p.x, p.y) == SectorTerrain.Surface.WATER:
				c = WATER * (1.0 + noise.get_noise_2d(x, y) * 0.05)
			img.set_pixel(x, y, c)
	img.resize(pixels.x, pixels.y, Image.INTERPOLATE_CUBIC)
	for h in t.hedges:
		_line(img, h[0], h[1], 1, Color(0.27, 0.37, 0.18), true)
	_path(img, SectorLayout.SUNKEN_LANE, 2, Color(0.42, 0.32, 0.20))
	for line in SectorLayout.SIDE_ROADS:
		_path(img, SectorLayout._points(line), 2, Color(0.42, 0.31, 0.20))
		_path(img, SectorLayout._points(line), 1, Color(0.84, 0.74, 0.54))
	_path(img, SectorLayout.MAIN_ROAD, 4, Color(0.36, 0.25, 0.16))
	_path(img, SectorLayout.MAIN_ROAD, 2, Color(0.88, 0.76, 0.52))
	var scale := pixels.x / AREA.size.x
	var reach := ceili(15.0 * scale)
	for b in SectorLayout.BUILDINGS:
		var half: Vector2 = b["s"] * 0.5
		var yaw := deg_to_rad(float(b["yaw"]))
		var c: Vector2 = _px(b["c"])
		for x in range(-reach, reach):
			for y in range(-reach, reach):
				var local := (Vector2(x, y) / scale).rotated(yaw)
				if absf(local.x) <= half.x and absf(local.y) <= half.y:
					_dot(img, c + Vector2(x, y), 0, Color(0.30, 0.16, 0.12))
	return img

static func _path(img: Image, line: Array[Vector2], r: int, color: Color) -> void:
	for i in range(line.size() - 1):
		_line(img, line[i], line[i + 1], r, color, false)

static func _line(img: Image, a: Vector2, b: Vector2, r: int, color: Color, broken: bool) -> void:
	var pa := _px(a)
	var pb := _px(b)
	var n := maxi(1, int(pa.distance_to(pb)))
	for i in range(n + 1):
		var k := float(i) / n
		if broken and (i % 9 > 6 or not SectorSim.terrain.hedge_allowed(a.lerp(b, k))):
			continue
		_dot(img, pa.lerp(pb, k), r, color)

static func _dot(img: Image, p: Vector2, r: int, color: Color) -> void:
	for x in range(-r, r + 1):
		for y in range(-r, r + 1):
			if x * x + y * y <= r * r + 1:
				var q := Vector2i(int(p.x) + x, int(p.y) + y)
				if q.x >= 0 and q.y >= 0 and q.x < img.get_width() and q.y < img.get_height():
					img.set_pixel(q.x, q.y, color)
