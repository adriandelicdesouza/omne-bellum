class_name CountryFields
extends RefCounted
## Where the fields of the country lie: long strips with crooked cross hedges, bent so that nothing is quite
## straight. The land's shader draws the same fields from the same sums (SHADER), so hedges stand on their edges.

const STRIP: float = 17.0 ## How wide a strip of fields is,
const LONG: float = 13.0 ## and how long a field in it.
const SEGMENT: float = 18.0
const HASH: int = 64

var hash_image: Image


func _init(seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	hash_image = Image.create(HASH, HASH, false, Image.FORMAT_RGBA8)
	for y in range(HASH):
		for x in range(HASH):
			hash_image.set_pixel(x, y, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))


func _dice(x: int, y: int) -> Color:
	return hash_image.get_pixel(posmod(x, HASH), posmod(y, HASH))


static func bend(p: Vector2) -> Vector2:
	return p + Vector2(5.0 * sin(p.y * 0.021 + 1.3) + 1.6 * sin(p.y * 0.053), 5.0 * sin(p.x * 0.019) + 1.6 * sin(p.x * 0.047 + 2.0))


static func unbend(q: Vector2) -> Vector2:
	var p: Vector2 = q
	for _i in range(6):
		p = q - (bend(p) - p)
	return p


func _side(i: int) -> float:
	return STRIP * (float(i) + 0.5 * (_dice(i, 7).g - 0.5))


func _cross(i: int, j: int) -> float:
	return LONG * (float(j) + 0.5 * (_dice(i + 31, j).b - 0.5))


## Every place along the hedges of one strip, a step apart.
func hedges(i: int, from: float, to: float, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var y: float = from
	while y < to:
		if _dice(i * 3 + 11, floori(y / SEGMENT)).r > 0.45:
			out.append(unbend(Vector2(_side(i), y)))
		y += step
	var lean: float = (_dice(i, 3).r - 0.5) * 0.5
	var shift: float = _dice(i, 5).a * LONG
	var end: float = _side(i + 1)
	for j in range(floori(from / LONG) - 1, ceili(to / LONG) + 2):
		if _dice(i * 5 + 17, j).g <= 0.5:
			continue
		var x: float = _side(i) + step
		while x < end:
			out.append(unbend(Vector2(x, _cross(i, j) - shift - lean * (x - STRIP * (float(i) + 0.5)))))
			x += step
	return out


## [colour, height] of what grows at a point, the same field the shader paints there. Height 0 is bare soil.
func crop_at(p: Vector2) -> Array:
	var b: Vector2 = bend(p)
	var i: int = floori(b.x / STRIP)
	if b.x < _side(i):
		i -= 1
	elif b.x >= _side(i + 1):
		i += 1
	var y: float = b.y + (_dice(i, 3).r - 0.5) * 0.5 * (b.x - STRIP * (float(i) + 0.5)) + _dice(i, 5).a * LONG
	var j: int = floori(y / LONG)
	if y < _cross(i, j):
		j -= 1
	elif y >= _cross(i, j + 1):
		j += 1
	var who: Color = _dice(i * 7 + 3, j)
	if who.r < 0.42:
		return [Color("5d6142") if who.g < 0.5 else Color("585f40"), 0.13]
	if who.r < 0.62:
		return [Color.BLACK, 0.0]
	if who.r < 0.80:
		return [Color("90835a"), 0.1]
	return [Color("515c38") if who.g < 0.66 else Color("4b5535"), 0.24]


## vec4 of the field's own dice, and in `gap` how far the nearest hedge line is.
const SHADER: String = """
uniform sampler2D cells : filter_nearest, repeat_enable;
vec4 dice(int x, int y) { return texelFetch(cells, (ivec2(x, y) % 64 + 64) % 64, 0); }
float strip_side(int i) { return 17.0 * (float(i) + 0.5 * (dice(i, 7).g - 0.5)); }
float strip_cross(int i, int j) { return 13.0 * (float(j) + 0.5 * (dice(i + 31, j).b - 0.5)); }
vec4 field(vec2 p, out float gap, out float hedge) {
	vec2 b = p + vec2(5.0 * sin(p.y * 0.021 + 1.3) + 1.6 * sin(p.y * 0.053), 5.0 * sin(p.x * 0.019) + 1.6 * sin(p.x * 0.047 + 2.0));
	int i = int(floor(b.x / 17.0));
	if (b.x < strip_side(i)) i--;
	else if (b.x >= strip_side(i + 1)) i++;
	float y = b.y + (dice(i, 3).r - 0.5) * 0.5 * (b.x - 17.0 * (float(i) + 0.5)) + dice(i, 5).a * 13.0;
	int j = int(floor(y / 13.0));
	if (y < strip_cross(i, j)) j--;
	else if (y >= strip_cross(i, j + 1)) j++;
	float l = b.x - strip_side(i), r = strip_side(i + 1) - b.x, u = y - strip_cross(i, j), d = strip_cross(i, j + 1) - y;
	int s = int(floor(b.y / 18.0));
	gap = min(min(l, r), min(u, d));
	hedge = 99.0;
	if (dice(i * 3 + 11, s).r > 0.45) hedge = min(hedge, l);
	if (dice((i + 1) * 3 + 11, s).r > 0.45) hedge = min(hedge, r);
	if (dice(i * 5 + 17, j).g > 0.5) hedge = min(hedge, u);
	if (dice(i * 5 + 17, j + 1).g > 0.5) hedge = min(hedge, d);
	return dice(i * 7 + 3, j);
}
"""
