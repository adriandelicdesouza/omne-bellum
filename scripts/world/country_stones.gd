class_name CountryStones
extends RefCounted
## What lies and grows on rough ground: boulders, slabs of rock on cliffs, and reeds along water.

const SEEN: float = 720.0 ## Further off they are not drawn.

static var _kept: Dictionary = {}


## Everything of one hexagon, safe to work out beside the game: [three kinds of rock, then reeds].
static func in_hex(view: ContinentView, coord: Vector2i) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([coord, view.war.world.world_seed, "stones"])
	var out: Array = [[], [], [], []]
	var c: Vector2 = HexMath.to_world_2d(coord, ContinentView.HEX_R)
	for _i in range(2600):
		var p := c + Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * ContinentView.HEX_R
		if p.distance_to(c) < 22.0 or HexMath.from_world_2d(p, ContinentView.HEX_R) != coord:
			continue
		var y: float = view.ground(p.x, p.y)
		var land: Color = view._tint_at(p.x, p.y)
		var bank: float = view.rivers.beside(p.x, p.y)
		var dice: float = rng.randf()
		if (bank > -0.5 and bank < 1.1 and dice < 0.7) or (land.a > 0.35 and y > -0.35 and y < 0.4 and dice < 0.6):
			if not view._near_road(Vector3(p.x, 0.0, p.y), coord, 1.8):
				out[3].append(_put(rng, p, y - 0.03, rng.randf_range(0.8, 1.6), rng.randf_range(0.42, 0.8)))
			continue
		var steep: float = Vector2(view.ground(p.x + 1.5, p.y) - y, view.ground(p.x, p.y + 1.5) - y).length() / 1.5
		var likely: float = 0.16 * land.b * smoothstep(4.0, 11.0, y) + 0.5 * smoothstep(0.75, 1.5, steep) + (0.12 if bank < 2.2 and bank > 0.2 else 0.0) + 0.0015
		if y < 0.4 or dice > likely or view._near_road(Vector3(p.x, 0.0, p.y), coord, 2.2):
			continue
		var big: float = rng.randf_range(0.25, 0.6) + (rng.randf_range(0.3, 1.0) if rng.randf() < 0.25 and steep > 0.5 else 0.0)
		out[2 if steep > 0.8 else rng.randi() % 2].append(_put(rng, p, y - big * 0.15, big, big * rng.randf_range(0.7, 1.2)))
	return out


static func _put(rng: RandomNumberGenerator, p: Vector2, y: float, wide: float, tall: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(wide, tall, wide)), Vector3(p.x, y, p.y))


static func shape(kind: int) -> ArrayMesh:
	if _kept.has(kind):
		return _kept[kind]
	var k := PaintKit.new()
	var greys: Array[Color] = [Color("56544c"), Color("4b4a44"), Color("605c52")]
	match kind:
		0:
			k.lump(0.0, -0.2, 0.0, 1.0, 0.85, 0.8, greys[0], PaintKit.EARTH, 1.0, 9)
			k.lump(0.8, -0.2, 0.45, 0.5, 0.5, 0.42, greys[1], PaintKit.EARTH, 4.0, 7)
			k.lump(-0.75, -0.2, -0.5, 0.35, 0.3, 0.4, greys[2], PaintKit.EARTH, 6.0, 6)
		1:
			k.lump(0.0, -0.2, 0.0, 1.2, 0.55, 0.85, greys[2], PaintKit.EARTH, 2.0, 9)
			k.lump(-0.9, -0.2, 0.55, 0.4, 0.35, 0.35, greys[0], PaintKit.EARTH, 5.0, 6)
		2: # a broken outcrop, for where the ground falls away
			for i in range(7):
				var a: float = i * 2.4
				k.lump(cos(a) * 0.28 * i * 0.6, -0.5, sin(a) * 0.24 * i * 0.6, 0.62 - i * 0.04, 1.35 - i * 0.12, 0.5, greys[i % 3], PaintKit.EARTH, i * 1.3, 6)
	_kept[kind] = k.mesh()
	return _kept[kind]
