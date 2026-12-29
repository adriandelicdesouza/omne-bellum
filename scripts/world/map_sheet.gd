class_name MapSheet
extends RefCounted
## Paper map of the tactical area, painted once from the terrain, roads, hedges and buildings.
## The dugout table and the Map Table screen share it.

static var AREA: Rect2: # metres, x and z
	get: return SectorLayout.SHEET
static var PIXELS: Vector2i:
	get: return Vector2i(1800, 990) if SectorLayout.WORLD == null else Vector2i(3600, 1980)

const CROPS: Array[Color] = [ # as in Fields.Crop
	Color.WHITE, Color(0.70, 0.73, 0.48), Color(0.87, 0.77, 0.50), Color(0.70, 0.56, 0.41), Color(0.58, 0.68, 0.40), Color(0.81, 0.78, 0.48), Color(0.66, 0.68, 0.46)
]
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
	var noise := FastNoiseLite.new()
	noise.frequency = 0.03
	var paper := Color(0.80, 0.74, 0.59)
	var ink := 0.38 if t.fields != null and bool(SectorLayout.WORLD.land["dry"]) else 0.62 # how strongly crops are coloured
	var lines: Array[PackedByteArray] = []
	lines.resize(small.y)
	var work := func(y: int) -> void:
		var line := PackedByteArray()
		line.resize(small.x * 3)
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
			if t.fields != null:
				var field := t.fields.at(p)
				c = c.lerp(CROPS[int(field.x)] * (0.92 + 0.16 * field.y), 0.0 if field.x < 1.0 else ink)
			if t.obstacle_at(p.x, p.y) == SectorTerrain.Obstacle.WOOD and t.fields != null:
				c = c.lerp(Color(0.33, 0.44, 0.25), 0.72)
			if whole and t.surface_at(p.x, p.y) == SectorTerrain.Surface.WATER:
				c = WATER * (1.0 + noise.get_noise_2d(x, y) * 0.05)
			line[x * 3] = clampi(roundi(c.r * 255.0), 0, 255)
			line[x * 3 + 1] = clampi(roundi(c.g * 255.0), 0, 255)
			line[x * 3 + 2] = clampi(roundi(c.b * 255.0), 0, 255)
		lines[y] = line
	if OS.get_processor_count() < 4: # this is a pool task already, and must not wait for threads that aren't there
		for y in range(small.y):
			work.call(y)
	else:
		WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(work, small.y, -1, true))
	var bytes := PackedByteArray()
	for line in lines:
		bytes.append_array(line)
	var img := Image.create_from_data(small.x, small.y, false, Image.FORMAT_RGB8, bytes)
	img.resize(pixels.x, pixels.y, Image.INTERPOLATE_CUBIC)
	for h in t.hedges:
		_line(img, h[0], h[1], 1, Color(0.27, 0.37, 0.18), true)
	for w in t.walls:
		_line(img, w[0], w[1], 0, Color(0.42, 0.34, 0.26), false, true)
	_path(img, SectorLayout.SUNKEN_LANE, 2, Color(0.42, 0.32, 0.20))
	for line in SectorLayout.SIDE_ROADS:
		_path(img, SectorLayout._points(line), 2, Color(0.42, 0.31, 0.20))
		_path(img, SectorLayout._points(line), 1, Color(0.84, 0.74, 0.54))
	_path(img, SectorLayout.MAIN_ROAD, 4, Color(0.36, 0.25, 0.16))
	_path(img, SectorLayout.MAIN_ROAD, 2, Color(0.88, 0.76, 0.52))
	var scale := pixels.x / AREA.size.x
	for b in SectorLayout.BUILDINGS:
		var half: Vector2 = b["s"] * 0.5
		var reach := ceili((half.length() if t.fields != null else 15.0) * scale)
		var yaw := deg_to_rad(float(b["yaw"]))
		var c: Vector2 = _px(b["c"])
		for x in range(-reach, reach):
			for y in range(-reach, reach):
				var local := (Vector2(x, y) / scale).rotated(yaw)
				if absf(local.x) <= half.x and absf(local.y) <= half.y:
					_dot(img, c + Vector2(x, y), 0, Color(0.30, 0.16, 0.12))
	for y in SectorLayout.YARDS:
		if y["kind"] == "cemetery":
			for x in range(-3, 4):
				for z in range(-2, 3):
					var c: Vector2 = _px((y["c"] as Vector2) + Vector2(x * 7.0, z * 7.0).rotated(-deg_to_rad(float(y["yaw"]))))
					for k in range(-1, 3):
						_dot(img, c + Vector2(0, k), 0, Color(0.28, 0.24, 0.20))
					for k in [-1, 1]:
						_dot(img, c + Vector2(k, 0), 0, Color(0.28, 0.24, 0.20))
	return img

static func _path(img: Image, line: Array[Vector2], r: int, color: Color) -> void:
	for i in range(line.size() - 1):
		_line(img, line[i], line[i + 1], r, color, false)

static func _line(img: Image, a: Vector2, b: Vector2, r: int, color: Color, broken: bool, gaps: bool = false) -> void:
	var pa := _px(a)
	var pb := _px(b)
	var n := maxi(1, int(pa.distance_to(pb)))
	for i in range(n + 1):
		var k := float(i) / n
		if broken and i % 9 > 6 or (broken or gaps) and (not SectorSim.terrain.hedge_allowed(a.lerp(b, k))):
			continue
		_dot(img, pa.lerp(pb, k), r, color)

static func _dot(img: Image, p: Vector2, r: int, color: Color) -> void:
	if r <= 2: # the same shape as below, in one or two strokes
		var at := Vector2i(int(p.x), int(p.y))
		var flat := mini(r, 1)
		img.fill_rect(Rect2i(at.x - r, at.y - flat, r * 2 + 1, flat * 2 + 1), color)
		if r == 2:
			img.fill_rect(Rect2i(at.x - 1, at.y - 2, 3, 5), color)
		return
	for x in range(-r, r + 1):
		for y in range(-r, r + 1):
			if x * x + y * y <= r * r + 1:
				var q := Vector2i(int(p.x) + x, int(p.y) + y)
				if q.x >= 0 and q.y >= 0 and q.x < img.get_width() and q.y < img.get_height():
					img.set_pixel(q.x, q.y, color)
