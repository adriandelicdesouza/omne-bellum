class_name TrenchShapes
extends RefCounted
## Turns a stroke of the mouse into the corners of a trench. Every shape runs from where the stroke starts to where
## it ends, so strokes can be joined, and comes out as straight pieces that BaseBuilder keeps like any other.

const SHAPES: Array[String] = ["zigzag", "sawtooth", "square", "snake", "bays", "drawn", "straight", "ring"]
const NAMES: Dictionary = {"zigzag": "Zig-zag", "sawtooth": "Sawtooth", "square": "Square", "snake": "Snake", "bays": "Bays", "drawn": "As drawn", "straight": "Straight", "ring": "Ring"}
# assumption: how long and how deep one repeat of each shape is, in metres
## [length of one repeat, its corners as (along, towards the front)]
const REPEATS: Dictionary = {
	"zigzag": [24.0, [Vector2(0, 0), Vector2(8, 0), Vector2(12, 5), Vector2(20, 5)]],
	"sawtooth": [14.0, [Vector2(0, 0), Vector2(7, 6)]],
	"square": [16.0, [Vector2(0, 0), Vector2(8, 0), Vector2(8, 6), Vector2(16, 6)]],
	"bays": [20.0, [Vector2(0, 0), Vector2(5, 0), Vector2(7, 5), Vector2(18, 5)]],
	"snake": [32.0, [Vector2(0, 0), Vector2(4, 3.2), Vector2(8, 4.5), Vector2(12, 3.2), Vector2(16, 0), Vector2(20, -3.2), Vector2(24, -4.5), Vector2(28, -3.2)]],
}
const PIECE_MIN: float = 4.0 ## Shorter pieces than this are left out of a line drawn by hand.
const PIECE_MAX: float = 24.0
const LINE_MAX: float = 160.0 ## The longest single stroke.
const RING_MIN: float = 6.0
const RING_MAX: float = 45.0
const HAND_M: float = 1.2 ## How far a line drawn by hand is smoothed.


## The corners of a shape laid from a to b. `front` is the side its bulges point to.
static func lay(shape: String, a: Vector2, b: Vector2, front: Vector2 = Vector2.ZERO) -> PackedVector2Array:
	if shape == "ring":
		return _ring(a, clampf(a.distance_to(b), RING_MIN, RING_MAX))
	if a.distance_to(b) > LINE_MAX:
		b = a + (b - a).normalized() * LINE_MAX
	var out := PackedVector2Array()
	var far: float = a.distance_to(b)
	if REPEATS.has(shape):
		var one: float = REPEATS[shape][0]
		var n: int = maxi(1, roundi(far / one))
		var fit: float = far / (n * one)
		if fit >= 0.6: # a shorter stroke has no room for a bend
			var way: Vector2 = (b - a) / far
			var side := Vector2(-way.y, way.x)
			if side.dot(front) < 0.0:
				side = -side
			for i in range(n):
				for c in REPEATS[shape][1]:
					out.append(a + way * (i * one + c.x) * fit + side * c.y)
	if out.is_empty():
		out.append(a)
	out.append(b)
	return _pieces(out)


## A line drawn by hand, given as every point the pointer went through.
static func by_hand(path: PackedVector2Array) -> PackedVector2Array:
	if path.size() < 2:
		return path
	var smooth: PackedVector2Array = _simplify(path, 0, path.size() - 1)
	smooth.append(path[path.size() - 1])
	var out := PackedVector2Array([smooth[0]])
	for i in range(1, smooth.size()):
		if out[out.size() - 1].distance_to(smooth[i]) >= PIECE_MIN:
			out.append(smooth[i])
		elif i == smooth.size() - 1 and out.size() > 1:
			out[out.size() - 1] = smooth[i]
	return _pieces(out)


static func _simplify(path: PackedVector2Array, from: int, to: int) -> PackedVector2Array:
	var worst: float = 0.0
	var at: int = -1
	for i in range(from + 1, to):
		var off: float = path[i].distance_to(Geometry2D.get_closest_point_to_segment(path[i], path[from], path[to]))
		if off > worst:
			worst = off
			at = i
	if worst <= HAND_M:
		return PackedVector2Array([path[from]])
	var out: PackedVector2Array = _simplify(path, from, at)
	out.append_array(_simplify(path, at, to))
	return out


static func _ring(middle: Vector2, r: float) -> PackedVector2Array:
	var n: int = clampi(roundi(TAU * r / 8.0), 6, 24)
	var out := PackedVector2Array()
	for i in range(n + 1):
		out.append(middle + Vector2.from_angle(TAU * float(i % n) / n) * r)
	return out


## Joins what goes on straight and cuts what is too long.
static func _pieces(line: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in line:
		if not out.is_empty() and out[out.size() - 1].distance_to(p) < 0.05:
			continue
		if out.size() >= 2 and (out[out.size() - 1] - out[out.size() - 2]).normalized().dot((p - out[out.size() - 1]).normalized()) > 0.9999:
			out[out.size() - 1] = p
		else:
			out.append(p)
	var cut := PackedVector2Array()
	for i in range(out.size()):
		if i > 0:
			var parts: int = ceili(out[i - 1].distance_to(out[i]) / PIECE_MAX - 0.001)
			for k in range(1, parts):
				cut.append(out[i - 1].lerp(out[i], float(k) / parts))
		cut.append(out[i])
	return cut
