class_name CountryPlants
extends RefCounted
## Trees and hedge bushes made of leaf cards. The picture of the leaves is painted here, once, in code.

const OAK: int = 0
const PINE: int = 1
const BUSH: int = 2
const POPLAR: int = 3
const PALM: int = 4
## kind -> [middle height, radius across, radius up, cards, card size, green, cone]
const SHAPES: Array = [
	[5.6, 2.7, 2.6, 96, 0.78, Color(0.30, 0.36, 0.17), 0.0],
	[5.6, 2.3, 5.0, 84, 0.74, Color(0.19, 0.27, 0.16), 0.85],
	[0.85, 1.5, 0.75, 18, 0.62, Color(0.30, 0.34, 0.16), 0.0],
	[6.6, 1.15, 5.2, 48, 0.68, Color(0.33, 0.38, 0.17), 0.0],
]

static var _mats: Dictionary = {}
static var _kept: Dictionary = {}


## One plant in metres. A light one has half the cards, a little larger.
static func plant(kind: int, light: bool = false) -> ArrayMesh:
	var key: int = kind * 2 + int(light)
	if _kept.has(key):
		return _kept[key]
	if kind == PALM:
		_kept[key] = _palm(light)
		return _kept[key]
	var s: Array = SHAPES[kind]
	var rng := RandomNumberGenerator.new()
	rng.seed = kind * 31 + 4
	var middle := Vector3(0.0, s[0], 0.0)
	var r := Vector3(s[1], s[2], s[1])
	var cards: int = s[3] / 2 if light else s[3]
	var wide: float = s[4] * (1.42 if light else 1.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if kind != BUSH:
		for i in range(2 if light else 3):
			var x := Vector3(cos(i * 1.05), 0.0, sin(i * 1.05)) * 0.26
			var up := Vector3(0.0, middle.y / 2.0 + 0.6, 0.0)
			for k in [[-1, 0], [1, 0], [1, 2], [-1, 0], [1, 2], [-1, 2]]:
				st.set_normal(Vector3(0.0, 0.4, 0.9).normalized())
				st.set_color(Color.WHITE)
				st.set_uv(Vector2(0.02, 0.975))
				st.add_vertex(x * k[0] + up * k[1] - Vector3(0.0, 1.2, 0.0))
	for i in range(cards):
		var f: float = (i + 0.5) / cards
		var y: float = 1.0 - 1.7 * f
		var a: float = i * 2.4
		var q: float = sqrt(maxf(0.0, 1.0 - y * y)) * 0.95
		if float(s[6]) > 0.0:
			q = float(s[6]) * f
		var bulge: float = rng.randf_range(0.72, 1.18)
		var at: Vector3 = middle + Vector3(cos(a) * q * r.x, y * r.y * 0.8, sin(a) * q * r.z) * Vector3(bulge, rng.randf_range(0.85, 1.12), bulge)
		var out := Vector3(cos(a) * q, y + 0.35, sin(a) * q).normalized()
		var n: Vector3 = (out * 0.45 + Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)).normalized() * 0.9).normalized()
		var x: Vector3 = Vector3(0.0, 1.0, 0.01).cross(n).normalized() * wide * rng.randf_range(0.85, 1.2)
		var up: Vector3 = n.cross(x).normalized() * wide * rng.randf_range(0.85, 1.15)
		for k in [[-1, -1, 0.02, 0.1], [1, -1, 0.98, 0.1], [1, 1, 0.98, 0.98], [-1, -1, 0.02, 0.1], [1, 1, 0.98, 0.98], [-1, 1, 0.02, 0.98]]:
			var v: Vector3 = at + x * k[0] + up * k[1]
			var way: Vector3 = (v - middle) / r
			var glow: float = minf(1.25, 0.5 + 0.5 * (way.y * 0.5 + 0.5) + 0.3 * way.length())
			st.set_normal((way + Vector3(0.0, 0.35, 0.0)).normalized())
			st.set_color((s[5] as Color) * glow)
			st.set_uv(Vector2(k[2], 1.0 - k[3]))
			st.add_vertex(v)
	st.set_material(_paint(kind))
	_kept[key] = st.commit()
	return _kept[key]


## A leaning trunk and a crown of drooping fronds.
static func _palm(light: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var put: Callable = func(a: Vector3, b: Vector3, c: Vector3, n: Vector3, color: Color) -> void:
		for v in [a, b, c]:
			st.set_normal(n)
			st.set_color(color)
			st.set_uv(Vector2(0.98, 0.98))
			st.add_vertex(v)
	var lean: Callable = func(h: float) -> Vector3: return Vector3(0.012 * h * h, h, 0.05 * sin(h * 0.8))
	for j in range(4):
		var low: Vector3 = lean.call(j * 1.75 - 0.8)
		var high: Vector3 = lean.call(j * 1.75 + 0.95)
		for i in range(5):
			var a := Vector3(cos(TAU * i / 5.0), 0.0, sin(TAU * i / 5.0))
			var b := Vector3(cos(TAU * (i + 1) / 5.0), 0.0, sin(TAU * (i + 1) / 5.0))
			var bark := Color(0.16, 0.115, 0.07) * (0.8 + 0.3 * (j % 2))
			put.call(low + a * 0.2, high + a * 0.24, high + b * 0.24, (a + b).normalized(), bark)
			put.call(low + a * 0.2, high + b * 0.24, low + b * 0.17, (a + b).normalized(), bark)
	var top: Vector3 = lean.call(6.2)
	var fronds: int = 9 if light else 15
	for i in range(fronds):
		var a: float = i * 2.4
		var out := Vector3(cos(a), 0.0, sin(a))
		var side := Vector3(-out.z, 0.0, out.x)
		var rise: float = 1.5 - 2.3 * float(i) / fronds
		var pairs: int = 7 if light else 11
		var spine: Callable = func(t: float) -> Vector3: return top + out * (3.3 * t) + Vector3.UP * (rise * t * 1.5 - 2.9 * t * t)
		for p in range(pairs):
			var t: float = (p + 0.6) / pairs
			var root: Vector3 = spine.call(t)
			var next: Vector3 = spine.call(minf(1.0, t + 1.25 / pairs))
			var long: float = 1.15 * sin(PI * (0.18 + 0.78 * t))
			for q in [-1.0, 1.0]:
				var tip: Vector3 = root + (side * q + out * 0.75).normalized() * long - Vector3.UP * long * 0.42
				put.call(root, next, tip, (Vector3.UP + side * q * 0.5 + out * 0.2).normalized(), Color(0.10, 0.145, 0.04) * (0.75 + 0.5 * t))
	st.set_material(_paint(PALM))
	return st.commit()


static func _paint(kind: int) -> ShaderMaterial:
	if not _mats.has(kind):
		var mat := ShaderMaterial.new()
		mat.shader = Shader.new()
		mat.shader.code = LEAVES
		mat.set_shader_parameter("leaves", ImageTexture.create_from_image(_picture()))
		mat.set_shader_parameter("turns", 0.0 if kind in [PINE, PALM] else 1.0)
		mat.set_shader_parameter("plain", 1.0 if kind == PALM else 0.0)
		Surfaces.dress(mat)
		_mats[kind] = mat
	return _mats[kind]


## Tells the leaves about a new country's snow and sand.
static func redress() -> void:
	for mat in _mats.values():
		Surfaces.dress(mat)


static var _leaves: Image

static func _picture() -> Image:
	if _leaves != null:
		return _leaves
	var size: int = 256
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.6, 0.6, 0.6, 0.0)) # grey under the clear parts, so edges do not go dark
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for _i in range(420):
		var a: float = rng.randf() * TAU
		var d: float = sqrt(rng.randf()) * 108.0
		var at := Vector2(128.0 + cos(a) * d, 130.0 + sin(a) * d * 0.95)
		var v: float = (rng.randf_range(95.0, 255.0) - d * 0.3) / 255.0
		var turn: float = rng.randf() * TAU
		var long: float = rng.randf_range(4.5, 9.0)
		var thin: float = rng.randf_range(2.2, 4.0)
		for y in range(maxi(0, int(at.y - long)), mini(size, int(at.y + long) + 2)):
			for x in range(maxi(0, int(at.x - long)), mini(size, int(at.x + long) + 2)):
				var p: Vector2 = (Vector2(x, y) - at).rotated(turn)
				if (p / Vector2(long, thin)).length_squared() < 1.0:
					img.set_pixel(x, y, Color(v, v, v, 1.0))
	img.fill_rect(Rect2i(0, 240, 16, 16), Color("6b5846"))
	img.generate_mipmaps()
	_leaves = img
	return img


const LEAVES: String = """
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
uniform sampler2D leaves : source_color, filter_linear_mipmap;
uniform float turns = 1.0; // whether the leaves change colour in autumn
uniform float plain = 0.0;
varying flat vec2 sky;
varying flat float dice;
varying vec3 way;
""" + Surfaces.SHADER + """
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	VERTEX.x += sin(TIME * 1.3 + o.x * 0.8 + VERTEX.y) * 0.035 * VERTEX.y * (1.0 - 0.7 * plain);
	sky = weather_at(o.xz);
	dice = fract(sin(dot(o.xz, vec2(12.9898, 78.233))) * 43758.5453);
	way = NORMAL;
}
void fragment() {
	vec4 t = mix(texture(leaves, UV), vec4(1.0), plain);
	bool bark = plain < 0.5 && UV.x < 0.06 && UV.y > 0.94;
	vec3 c = COLOR.rgb;
	float lum = dot(c, vec3(0.33));
	if (!bark) {
		if (turns > 0.5) {
			vec3 fall = dice < 0.34 ? vec3(0.30, 0.34, 0.11) : dice < 0.56 ? vec3(0.42, 0.38, 0.13) : dice < 0.76 ? vec3(0.60, 0.38, 0.08) : dice < 0.91 ? vec3(0.52, 0.24, 0.06) : vec3(0.36, 0.22, 0.09);
			c = mix(c, fall * lum / 0.26, 0.92 * (1.0 - sky.y));
		}
		float frost = smoothstep(0.35, 0.65, sky.x);
		float lies = turns > 0.5 ? 0.82 : smoothstep(0.1, 0.65, way.y + (t.g - 0.5) * 0.9) * 0.9;
		c = mix(c, vec3(0.98, 1.02, 1.1) * (0.5 + 0.5 * smoothstep(0.1, 0.36, lum)), frost * lies * (1.0 - plain));
	}
	NORMAL = normalize(FRONT_FACING ? NORMAL : -NORMAL);
	ALBEDO = t.rgb * c * mix(vec3(0.78, 0.80, 0.74), vec3(1.0), plain);
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	ROUGHNESS = 1.0;
	BACKLIGHT = c * 0.16;
}
"""
