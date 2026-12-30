class_name CountryPlants
extends RefCounted
## Trees and hedge bushes made of leaf cards. The picture of the leaves is painted here, once, in code.

const OAK: int = 0
const PINE: int = 1
const BUSH: int = 2
const POPLAR: int = 3
## kind -> [middle height, radius across, radius up, cards, card size, green, cone]
const SHAPES: Array = [
	[5.6, 2.7, 2.6, 24, 1.75, Color(0.30, 0.36, 0.17), 0.0],
	[5.6, 2.3, 5.0, 22, 1.5, Color(0.19, 0.27, 0.16), 0.85],
	[0.85, 1.5, 0.75, 7, 1.05, Color(0.30, 0.34, 0.16), 0.0],
	[6.6, 1.15, 5.2, 18, 1.25, Color(0.33, 0.38, 0.17), 0.0],
]

static var _mat: ShaderMaterial
static var _kept: Dictionary = {}


## One plant in metres. A light one has half the cards, a little larger.
static func plant(kind: int, light: bool = false) -> ArrayMesh:
	var key: int = kind * 2 + int(light)
	if _kept.has(key):
		return _kept[key]
	var s: Array = SHAPES[kind]
	var rng := RandomNumberGenerator.new()
	rng.seed = kind * 31 + 4
	var middle := Vector3(0.0, s[0], 0.0)
	var r := Vector3(s[1], s[2], s[1])
	var cards: int = s[3] / 2 if light else s[3]
	var wide: float = s[4] * (1.3 if light else 1.0)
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
		var q: float = sqrt(maxf(0.0, 1.0 - y * y)) * 0.78
		if float(s[6]) > 0.0:
			q = float(s[6]) * f
		var at: Vector3 = middle + Vector3(cos(a) * q * r.x, y * r.y * 0.8, sin(a) * q * r.z)
		var out := Vector3(cos(a) * q, y + 0.35, sin(a) * q).normalized()
		var n: Vector3 = (out * 0.7 + Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)).normalized() * 0.75).normalized()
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
	st.set_material(_paint())
	_kept[key] = st.commit()
	return _kept[key]


static func _paint() -> ShaderMaterial:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = Shader.new()
		_mat.shader.code = LEAVES
		_mat.set_shader_parameter("leaves", ImageTexture.create_from_image(_picture()))
	return _mat


static func _picture() -> Image:
	var size: int = 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.6, 0.6, 0.6, 0.0)) # grey under the clear parts, so edges do not go dark
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for _i in range(560):
		var a: float = rng.randf() * TAU
		var d: float = sqrt(rng.randf()) * 52.0
		var at := Vector2(64.0 + cos(a) * d, 66.0 + sin(a) * d * 0.95)
		var v: float = (rng.randf_range(120.0, 250.0) - d * 0.7) / 255.0
		var turn: float = rng.randf() * TAU
		var long: float = rng.randf_range(3.0, 6.0)
		var thin: float = rng.randf_range(1.6, 2.8)
		for y in range(maxi(0, int(at.y - long)), mini(size, int(at.y + long) + 2)):
			for x in range(maxi(0, int(at.x - long)), mini(size, int(at.x + long) + 2)):
				var p: Vector2 = (Vector2(x, y) - at).rotated(turn)
				if (p / Vector2(long, thin)).length_squared() < 1.0:
					img.set_pixel(x, y, Color(v, v, v, 1.0))
	img.fill_rect(Rect2i(0, 120, 8, 8), Color("6b5846"))
	img.generate_mipmaps()
	return img


const LEAVES: String = """
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
uniform sampler2D leaves : source_color, filter_linear_mipmap;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	VERTEX.x += sin(TIME * 1.3 + o.x * 0.8 + VERTEX.y) * 0.035 * VERTEX.y;
}
void fragment() {
	vec4 t = texture(leaves, UV);
	NORMAL = normalize(FRONT_FACING ? NORMAL : -NORMAL);
	ALBEDO = t.rgb * COLOR.rgb * vec3(0.64, 0.68, 0.62);
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.38;
	ROUGHNESS = 1.0;
	BACKLIGHT = COLOR.rgb * 0.12;
}
"""
