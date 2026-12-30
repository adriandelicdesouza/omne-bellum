class_name TownModels
extends RefCounted
## Bigger and more particular buildings for towns: desert houses in walled yards, blocks of flats, factory
## halls, sheds and fences, and houses that have lost their roof so you look down into the rooms.

const SAND_WALLS: Array[String] = ["c2a27a", "b8966c", "cdb491", "c9b8a0", "ae8a60"]
const FLOORS: Array[String] = ["6e5138", "7d7668", "5b4a3a", "8a7a62", "4e5a58"]


## Four walls without a roof, rooms inside, and what fell down lying about.
static func opened(k: PaintKit, w: float, d: float, h: float, rng: RandomNumberGenerator, c: Color, kind: int) -> void:
	var t: float = 0.32
	k.box(0.0, -0.6, 0.0, w, 0.7, d, Color("4f473b"), PaintKit.CONCRETE)
	var split: float = rng.randf_range(-0.15, 0.2) * w
	var inner := Color("b7ad98") if rng.randf() < 0.5 else Color("8fa098")
	for side in [[-w / 2.0, split], [split, w / 2.0]]:
		k.box((side[0] + side[1]) / 2.0, 0.1, 0.0, side[1] - side[0] - 0.2, 0.05, d - 0.4, Color(FLOORS[rng.randi() % FLOORS.size()]), PaintKit.PLANKS)
	var piece: float = 1.3
	for s in [-1.0, 1.0]:
		var n: int = maxi(3, roundi(w / piece))
		for i in range(n): # long walls, with gaps for windows and what shells took
			var high: float = h * (rng.randf_range(0.25, 0.7) if rng.randf() < 0.28 else rng.randf_range(0.88, 1.0))
			var x: float = (i + 0.5) * w / n - w / 2.0
			if i % 2 == 1 and high > h * 0.8:
				k.box(x, 0.0, s * (d - t) / 2.0, w / n, 0.9, t, c, kind)
				k.box(x, 2.1, s * (d - t) / 2.0, w / n, high - 2.1, t, c, kind)
			else:
				k.box(x, 0.0, s * (d - t) / 2.0, w / n, high, t, c, kind)
		n = maxi(3, roundi(d / piece))
		for i in range(n):
			k.box(s * (w - t) / 2.0, 0.0, (i + 0.5) * d / n - d / 2.0, t, h * (rng.randf_range(0.3, 0.75) if rng.randf() < 0.25 else rng.randf_range(0.9, 1.1)), d / n, c, kind)
	k.box(split, 0.1, d * 0.2, 0.2, h * 0.9, d * 0.55, inner, PaintKit.PLASTER)
	k.box((split + w / 2.0) / 2.0 + 0.5, 0.1, -d * 0.05, (w / 2.0 - split) * 0.55, h * 0.85, 0.2, inner, PaintKit.PLASTER)
	for i in range(6): # what stood in the rooms
		k.box(rng.randf_range(-w, w) * 0.4, 0.14, rng.randf_range(-d, d) * 0.36, rng.randf_range(0.5, 1.7), rng.randf_range(0.35, 0.9), rng.randf_range(0.5, 1.0), Color(["7d5a3a", "4e6470", "8a4038", "a99f86", "5c4632"][rng.randi() % 5]), PaintKit.CLOTH if i % 2 else PaintKit.PLANKS, {"ry": rng.randf_range(-0.3, 0.3)})
	rubble(k, w, d, rng, c.darkened(0.12), 14)
	for i in range(4):
		k.box(rng.randf_range(-w, w) * 0.4, 0.3, rng.randf_range(-d, d) * 0.4, 0.16, rng.randf_range(1.6, 3.2), 0.16, Color("2b231b"), PaintKit.PLANKS, {"rz": rng.randf_range(-1.3, 1.3), "rx": rng.randf_range(-0.9, 0.9)})


static func rubble(k: PaintKit, w: float, d: float, rng: RandomNumberGenerator, c: Color, many: int) -> void:
	for i in range(many):
		var a: float = rng.randf() * TAU
		var big: float = rng.randf_range(0.12, 0.6)
		k.box(cos(a) * w * rng.randf_range(0.35, 0.8), -0.05, sin(a) * d * rng.randf_range(0.4, 0.95), big * 1.5, big, big * 1.2, c if i % 3 else Color("6a4a3a"), PaintKit.STONE, {"ry": a * 3.0, "rx": rng.randf_range(-0.5, 0.5), "top": 0.8})


## A flat roof behind a parapet, with the things people keep on roofs.
static func desert_house(k: PaintKit, w: float, d: float, h: float, rng: RandomNumberGenerator, broken: bool, yard_too: bool = true) -> void:
	var c := Color(SAND_WALLS[rng.randi() % SAND_WALLS.size()])
	var yard: Vector2 = Vector2(w + rng.randf_range(4.0, 7.0), d + rng.randf_range(4.5, 8.0))
	if yard_too:
		yard_wall(k, yard.x, yard.y, d * 0.5 + 0.6, rng, c.darkened(0.1), broken)
	if broken:
		opened(k, w, d, h, rng, c, PaintKit.PLASTER)
		return
	k.box(0.0, -1.2, 0.0, w, h + 1.2, d, c, PaintKit.PLASTER)
	_flat_roof(k, 0.0, h, 0.0, w, d, c, Color("8f8d86") if rng.randf() < 0.6 else Color("a58c6a"))
	if rng.randf() < 0.55: # a second storey over a part
		var up: float = w * rng.randf_range(0.4, 0.6)
		var x: float = (w - up) / 2.0 * (1.0 if rng.randf() < 0.5 else -1.0)
		k.box(x, h, 0.0, up, 2.6, d, c, PaintKit.PLASTER)
		_flat_roof(k, x, h + 2.6, 0.0, up, d, c, Color("8f8d86"))
		_holes(k, x, h + 0.7, up, d, rng, 1)
	else:
		k.box(w * 0.28, h, -d * 0.2, 1.7, 1.9, 1.9, c, PaintKit.PLASTER)
		k.pane(w * 0.28, h, -d * 0.2 + 0.98, 0.8, 1.6, 1.0, Color("4a3a28"), PaintKit.PLANKS)
	k.cyl(-w * 0.32, h + 0.1, -d * 0.25, 0.5, 1.1, Color("d8d4c8") if rng.randf() < 0.6 else Color("2f4a6a"), PaintKit.PLAIN, {"n": 10})
	for i in range(5):
		k.box(rng.randf_range(-w, w) * 0.38, h + 0.08, rng.randf_range(-d, d) * 0.36, rng.randf_range(0.3, 1.1), rng.randf_range(0.2, 0.6), rng.randf_range(0.3, 0.9), Color(["6a5a44", "3d4a50", "9a8c74", "70483a"][i % 4]), PaintKit.CLOTH if i % 2 else PaintKit.RUST, {"ry": rng.randf() * 3.0})
	_holes(k, 0.0, 0.0, w, d, rng, maxi(1, int(h / 2.6)))
	if rng.randf() < 0.45: # an awning on poles
		var x: float = rng.randf_range(-0.2, 0.2) * w
		var z: float = d / 2.0 + 1.5
		k.quad(Vector3(x - 1.6, 1.9, z + 1.2), Vector3(x + 1.6, 1.9, z + 1.2), Vector3(x + 1.6, 2.4, z - 1.2), Vector3(x - 1.6, 2.4, z - 1.2), Color(["9c3a34", "b58a3a", "c8c0ae", "5a7284"][rng.randi() % 4]), PaintKit.CLOTH)
		for q in [-1.5, 1.5]:
			k.box(x + q, 0.0, z + 1.1, 0.08, 1.9, 0.08, Color("5b472d"))


static func _flat_roof(k: PaintKit, x: float, y: float, z: float, w: float, d: float, wall: Color, top: Color) -> void:
	k.box(x, y - 0.1, z, w - 0.3, 0.16, d - 0.3, top, PaintKit.ROOF)
	for s in [-1.0, 1.0]:
		k.box(x, y, z + s * (d - 0.24) / 2.0, w, 0.62, 0.24, wall, PaintKit.PLASTER)
		k.box(x + s * (w - 0.24) / 2.0, y, z, 0.24, 0.62, d - 0.4, wall, PaintKit.PLASTER)


static func _holes(k: PaintKit, x: float, y: float, w: float, d: float, rng: RandomNumberGenerator, floors: int) -> void:
	var glass := Color("161c20")
	for s in [-1.0, 1.0]:
		for f in range(floors):
			var n: int = maxi(2, roundi(w / 2.4))
			for i in range(n):
				var at: float = x + (i - (n - 1) / 2.0) * w / n
				if s > 0.0 and f == 0 and y < 0.1 and i == n / 2:
					k.pane(at, 0.0, s * (d / 2.0 + 0.04), 1.1, 2.1, s, Color("3b4a4c") if rng.randf() < 0.5 else Color("5a3f28"), PaintKit.PLANKS)
				elif rng.randf() < 0.8:
					k.pane(at, y + 1.0 + f * 2.7, s * (d / 2.0 + 0.04), 0.9, 1.15, s, glass, PaintKit.GLASS)
			for q in [-0.25, 0.25]:
				k.pane(x + s * (w / 2.0 + 0.04), y + 1.0 + f * 2.7, q * d, 0.85, 1.1, s, glass, PaintKit.GLASS, true)


## A wall round a yard, crumbling here and there. `back` is how far the house reaches behind the middle.
static func yard_wall(k: PaintKit, w: float, d: float, back: float, rng: RandomNumberGenerator, c: Color, broken: bool) -> void:
	var from := Vector2(-w / 2.0, -back)
	for side in [[Vector2(1, 0), w, Vector2.ZERO], [Vector2(0, 1), d, Vector2(w, 0.0)], [Vector2(1, 0), w, Vector2(0.0, d)], [Vector2(0, 1), d, Vector2.ZERO]]:
		var n: int = maxi(2, roundi(side[1] / 1.5))
		for i in range(n):
			var dice: float = rng.randf()
			if dice < (0.3 if broken else 0.09):
				continue
			var p: Vector2 = from + side[2] + side[0] * (i + 0.5) * side[1] / n
			var high: float = 1.7 if dice > (0.6 if broken else 0.3) else rng.randf_range(0.5, 1.4)
			var long: float = side[1] / n + 0.02
			k.box(p.x, -0.8, p.y, long if side[0].x > 0.0 else 0.34, high + 0.8, long if side[0].y > 0.0 else 0.34, c, PaintKit.STONE, {"top": 0.98})


## What stands beside a farmhouse: a shed, a fence, stacked wood.
static func farmyard(k: PaintKit, w: float, d: float, rng: RandomNumberGenerator) -> void:
	var wood := Color("6f6252") if rng.randf() < 0.5 else Color("8a8272")
	var x: float = (w / 2.0 + rng.randf_range(2.6, 4.0)) * (1.0 if rng.randf() < 0.5 else -1.0)
	var z: float = -rng.randf_range(1.0, 4.0)
	if rng.randf() < 0.7:
		k.box(x, -0.8, z, 2.6, 2.9, 3.4, wood, PaintKit.PLANKS)
		k.roof(x, 2.1, z, 2.6, 0.9, 3.4, Color("5f6062") if rng.randf() < 0.6 else Color("7a4334"), PaintKit.SHEET, wood, PaintKit.PLANKS, 0.25)
		k.pane(x, 0.0, z + 1.74, 1.1, 1.8, 1.0, Color("3a2f24"), PaintKit.PLANKS)
	for i in range(6):
		k.cyl(-x * 0.8 - 0.9, 0.1 + 0.26 * (i / 3), -d / 2.0 - 1.2 - 0.3 * (i % 3), 0.15, 1.9, Color("7d6244"), PaintKit.PLANKS, {"n": 6, "rz": -PI / 2.0, "end": true})
	var wide: float = w / 2.0 + 4.4
	var deep: float = d / 2.0 + 5.0
	for side in [[Vector3(-wide, 0.0, -deep), Vector3(wide, 0.0, -deep)], [Vector3(-wide, 0.0, -deep), Vector3(-wide, 0.0, 1.0)], [Vector3(wide, 0.0, -deep), Vector3(wide, 0.0, 1.0)]]:
		var a: Vector3 = side[0]
		var b: Vector3 = side[1]
		var n: int = maxi(1, roundi(a.distance_to(b) / 1.9))
		for i in range(n):
			if rng.randf() < 0.12:
				continue
			var p: Vector3 = a.lerp(b, (i + 0.5) / n)
			var turn: float = 0.0 if absf(b.x - a.x) > 0.1 else PI / 2.0
			k.box(p.x, -0.4, p.z, a.distance_to(b) / n, 1.5, 0.07, wood.darkened(0.12), PaintKit.PLANKS, {"ry": turn})


## Flats of four or five storeys, stained panels and small balconies.
static func flats(k: PaintKit, rng: RandomNumberGenerator, broken: bool, desert: bool) -> void:
	var floors: int = rng.randi_range(4, 5)
	var w: float = 26.0
	var d: float = 9.0
	var c := Color(["b0a88f", "a7a49a", "b59a6a", "9a9486"][rng.randi() % 4]) if not desert else Color("b9ab93")
	var split: float = w * (0.68 if broken else 1.0)
	var h: float = floors * 2.8
	var left: float = -w / 2.0
	k.box(left + split / 2.0, -1.5, 0.0, split, h + 1.5, d, c, PaintKit.CONCRETE)
	_flat_roof(k, left + split / 2.0, h, 0.0, split, d, c.darkened(0.08), Color("77756f"))
	if broken: # one end has come down and shows its floors
		for f in range(floors):
			var reach: float = (w - split) * rng.randf_range(0.2, 0.95)
			k.box(left + split + reach / 2.0, f * 2.8, 0.0, reach, 0.25, d * rng.randf_range(0.6, 0.95), Color("7c776c"), PaintKit.CONCRETE)
		for i in range(26):
			var big: float = rng.randf_range(0.4, 1.8)
			k.box(left + split + rng.randf_range(0.0, w - split + 3.0), -0.1, rng.randf_range(-d, d) * 0.7, big * 1.4, big * 0.7, big, c.darkened(rng.randf_range(0.1, 0.4)), PaintKit.CONCRETE, {"ry": rng.randf() * 3.0, "rx": rng.randf_range(-0.6, 0.6)})
	for i in range(3 if not broken else 2):
		var x: float = left + split * (i + 0.5) / (3.0 if not broken else 2.0)
		k.box(x, h, -1.0, 3.0, 2.3, 3.0, c.darkened(0.05), PaintKit.CONCRETE)
		k.box(x, h + 2.3, -1.0, 3.3, 0.18, 3.3, Color("6a6862"), PaintKit.ROOF)
		for j in range(3):
			k.box(x + 2.4 + j * 0.9, h, 2.0 - j * 1.3, 0.6, 1.2, 0.6, Color("8c8778"), PaintKit.CONCRETE)
		k.pane(x, 0.0, d / 2.0 + 0.06, 1.7, 2.3, 1.0, Color("40342a"), PaintKit.PLANKS)
		k.box(x, 2.5, d / 2.0 + 0.7, 2.6, 0.16, 1.5, Color("7c776c"), PaintKit.CONCRETE)
	var n: int = roundi(split / 2.15)
	for s in [-1.0, 1.0]:
		for f in range(floors):
			for i in range(n):
				var x: float = left + (i + 0.5) * split / n
				var y: float = f * 2.8 + 0.9
				if s > 0.0 and f == 0 and i % 4 == 2:
					continue
				k.pane(x, y, s * (d / 2.0 + 0.05), 1.25, 1.35, s, Color("1b2226") if rng.randf() < 0.85 else Color("0a0a0a"), PaintKit.GLASS)
				if f > 0 and i % 4 == 1:
					k.box(x + 1.0, y - 0.9, s * (d / 2.0 + 0.5), 2.7, 0.14, 1.0, Color("7c776c"), PaintKit.CONCRETE)
					k.box(x + 1.0, y - 0.8, s * (d / 2.0 + 0.98), 2.7, 0.85, 0.07, Color(["8a8f86", "7d6a55", "97907c"][rng.randi() % 3]), PaintKit.SHEET)
				elif rng.randf() < 0.05:
					k.pane(x, y + 1.2, s * (d / 2.0 + 0.07), 1.6, 1.2, s, Color("221d18"), PaintKit.PLAIN) # soot over a burnt-out room
	for s in [-1.0, 1.0]:
		if s > 0.0 and broken:
			continue
		for f in range(floors):
			k.pane(left + split / 2.0 + s * (split / 2.0 + 0.05), f * 2.8 + 0.9, 0.0, 1.2, 1.35, s, Color("1b2226"), PaintKit.GLASS, true)


## A long works hall under a rusty roof.
static func hall(k: PaintKit, rng: RandomNumberGenerator, broken: bool) -> void:
	var w: float = 24.0
	var d: float = 10.0
	var h: float = 5.0
	var c := Color("8d6844") if rng.randf() < 0.6 else Color("7d5646")
	k.box(0.0, -1.2, 0.0, w, h + 1.2, d, c, PaintKit.BRICK)
	var roof := Color("6f625a")
	for i in range(8): # sheets of the roof, some of them gone
		var x: float = (i - 3.5) * w / 8.0
		for s in [1.0, -1.0]:
			var gone: bool = broken and rng.randf() < 0.4
			k.quad(Vector3(x - 1.5 * s, h - 0.15, (d / 2.0 + 0.4) * s), Vector3(x + 1.5 * s, h - 0.15, (d / 2.0 + 0.4) * s), Vector3(x + 1.5 * s, h + 1.9, 0.0), Vector3(x - 1.5 * s, h + 1.9, 0.0), Color("2e261f") if gone else roof.lerp(Color("5a3b2a"), rng.randf() * 0.7), PaintKit.PLAIN if gone else PaintKit.SHEET)
			if gone: # the bare rafters and a purlin
				var tilt: float = atan2(2.05, d / 2.0 + 0.4) * s
				for r in range(4):
					k.box(x - 1.2 + r * 0.8, h + 0.85, (d / 4.0 + 0.2) * s, 0.14, 0.16, d / 2.0 + 0.6, Color("6a5238"), PaintKit.PLANKS, {"rx": tilt})
				k.box(x, h + 1.0, (d / 4.0 + 0.2) * s, 3.0, 0.14, 0.16, Color("5d4830"), PaintKit.PLANKS)
		if i % 2 == 0:
			k.box(x, h + 1.7, 0.0, 1.9, 0.55, 1.2, Color("59564e"), PaintKit.SHEET)
	for s in [-1.0, 1.0]:
		var e: float = s * w / 2.0
		k.tri(Vector3(e, h, s * d / 2.0), Vector3(e, h, -s * d / 2.0), Vector3(e, h + 1.9, 0.0), c, PaintKit.BRICK, Vector2.ZERO, Vector2(d, 0.0), Vector2(d / 2.0, 1.9))
		for i in range(9):
			k.box((i - 4) * w / 9.0, 0.0, s * d / 2.0, 0.45, h, 0.35, c.darkened(0.15), PaintKit.BRICK)
			if i < 8:
				k.pane((i - 3.5) * w / 9.0, 1.3, s * (d / 2.0 + 0.06), 1.7, 2.6, s, Color("20282a"), PaintKit.GLASS)
		k.box(e, 0.0, 0.0, 0.2, 3.6, 3.4, Color("3e3a32"), PaintKit.PLANKS)
	for i in range(5): # a pipe on posts along the yard
		k.box(-10.0 + i * 5.0, 0.0, d / 2.0 + 2.4, 0.2, 3.2, 0.2, Color("5a4a3a"), PaintKit.RUST)
	k.cyl(-11.0, 3.2, d / 2.0 + 2.4, 0.3, 22.0, Color("9a7a3a"), PaintKit.RUST, {"n": 8, "rz": -PI / 2.0, "end": true})
	k.cyl(w / 2.0 + 2.6, 0.0, -2.0, 1.0, 15.0, Color("7a4c3c"), PaintKit.BRICK, {"n": 10, "r2": 0.7, "tc": Color("15120f")})
	if broken:
		rubble(k, w * 0.8, d, rng, c, 22)
