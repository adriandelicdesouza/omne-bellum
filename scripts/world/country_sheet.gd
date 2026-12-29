class_name CountrySheet
extends RefCounted
## Small-scale map of a whole generated country (docs/12): relief, forest, water and the roads between
## towns, painted once on worker threads from the same WorldMap the regions are cut from.

const M_PER_PIXEL: float = 40.0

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

static func _road(img: Image, world: WorldMap, a: Vector2, b: Vector2, r: int) -> void:
	var steps := int(a.distance_to(b) / M_PER_PIXEL * 1.5)
	for i in range(steps + 1):
		var p := a.lerp(b, i / float(maxi(1, steps)))
		if world.inland(p.x, p.y) > 100.0:
			_dot(img, p / M_PER_PIXEL, r, Color(0.42, 0.31, 0.20) if r == 0 or i % 2 == 0 else Color(0.50, 0.38, 0.24))

static func _dot(img: Image, p: Vector2, r: int, color: Color) -> void:
	for x in range(int(p.x), int(p.x) + r + 1):
		for y in range(int(p.y), int(p.y) + r + 1):
			if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
				img.set_pixel(x, y, color)
