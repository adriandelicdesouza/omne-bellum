class_name PaintKit
extends RefCounted
## Puts houses, bunkers, trucks and men together from simple shapes, in metres. Every surface carries a
## number for what it is made of, and one shader paints stone, tiles, planks and rust from that number,
## so everything in the country can be drawn with a single material and without picture files.

const PLAIN: int = 0
const STONE: int = 1
const BRICK: int = 2
const TILES: int = 3
const PLANKS: int = 4
const SHEET: int = 5
const CONCRETE: int = 6
const CLOTH: int = 7
const RUST: int = 8
const GLASS: int = 9
const TEAM: int = 10 ## Painted in the colour of its side.
const FLAG: int = 11
const EARTH: int = 12
const SUNK: int = 13 ## Below the ground, seen through its mouth. UV is the middle of the mouth along x, and half its width.
const PLASTER: int = 14
const ROOF: int = 15 ## Flat roofs: tar and grit.

static var _mats: Array[ShaderMaterial] = []

var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _u := PackedVector2Array()
var _c := PackedColorArray()
var _at := Transform3D.IDENTITY


## Where the next shapes stand.
func at(x: float, y: float, z: float, turn: float = 0.0, scale: float = 1.0) -> PaintKit:
	_at = Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * scale), Vector3(x, y, z))
	return self


func is_empty() -> bool:
	return _v.is_empty()


## Corners run anticlockwise as seen from outside.
func tri(a: Vector3, b: Vector3, c: Vector3, color: Color, kind: int, ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	var p: Vector3 = _at * a
	var q: Vector3 = _at * b
	var r: Vector3 = _at * c
	var n: Vector3 = (q - p).cross(r - p).normalized()
	var paint := Color(color, float(kind) / 15.0)
	_v.push_back(p); _v.push_back(r); _v.push_back(q)
	_u.push_back(ua); _u.push_back(uc); _u.push_back(ub)
	for _i in range(3):
		_n.push_back(n)
		_c.push_back(paint)


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, kind: int = PLAIN) -> void:
	var w: float = a.distance_to(b)
	var h: float = a.distance_to(d)
	tri(a, b, c, color, kind, Vector2.ZERO, Vector2(w, 0.0), Vector2(w, h))
	tri(a, c, d, color, kind, Vector2.ZERO, Vector2(w, h), Vector2(0.0, h))


## A box standing on `y`. o: rx, ry, rz lean and turn, top = size of its top compared with the bottom.
func box(x: float, y: float, z: float, w: float, h: float, d: float, color: Color, kind: int = PLAIN, o: Dictionary = {}) -> void:
	var t: float = o.get("top", 1.0)
	var e := Transform3D(Basis.from_euler(Vector3(o.get("rx", 0.0), o.get("ry", 0.0), o.get("rz", 0.0))), Vector3(x, y, z))
	var hw: float = w / 2.0
	var hd: float = d / 2.0
	var p: Array[Vector3] = [
		e * Vector3(-hw, 0.0, hd), e * Vector3(hw, 0.0, hd), e * Vector3(hw, 0.0, -hd), e * Vector3(-hw, 0.0, -hd),
		e * Vector3(-hw * t, h, hd * t), e * Vector3(hw * t, h, hd * t), e * Vector3(hw * t, h, -hd * t), e * Vector3(-hw * t, h, -hd * t)]
	quad(p[0], p[1], p[5], p[4], color, kind)
	quad(p[1], p[2], p[6], p[5], color, kind)
	quad(p[2], p[3], p[7], p[6], color, kind)
	quad(p[3], p[0], p[4], p[7], color, kind)
	quad(p[4], p[5], p[6], p[7], color, kind)


## A flat panel on a wall: a window, a door, a shutter. `s` is the way it looks, along z, or along x for `side`.
func pane(x: float, y: float, z: float, w: float, h: float, s: float, color: Color, kind: int, side: bool = false) -> void:
	var o: Vector3 = Vector3(0.0, 0.0, -s * w / 2.0) if side else Vector3(s * w / 2.0, 0.0, 0.0)
	var p := Vector3(x, y, z)
	var up := Vector3(0.0, h, 0.0)
	quad(p - o, p + o, p + o + up, p - o + up, color, kind)


## A pitched roof along x, with its end walls.
func roof(x: float, y: float, z: float, w: float, h: float, d: float, color: Color, kind: int, wall: Color, wall_kind: int, over: float = 0.35) -> void:
	var o := Vector3(x, y, z)
	var hw: float = w / 2.0 + over
	var hd: float = d / 2.0 + over
	var low: float = -h * over / (d / 2.0)
	var dark := Color("3c3428")
	for s in [1.0, -1.0]:
		quad(o + Vector3(-hw * s, low, hd * s), o + Vector3(hw * s, low, hd * s), o + Vector3(hw * s, h, 0.0), o + Vector3(-hw * s, h, 0.0), color, kind)
		quad(o + Vector3(-hw * s, low - 0.16, hd * s), o + Vector3(hw * s, low - 0.16, hd * s), o + Vector3(hw * s, low, hd * s), o + Vector3(-hw * s, low, hd * s), dark)
		var e: float = s * w / 2.0
		tri(o + Vector3(e, 0.0, s * d / 2.0), o + Vector3(e, 0.0, -s * d / 2.0), o + Vector3(e, h, 0.0), wall, wall_kind, Vector2.ZERO, Vector2(d, 0.0), Vector2(d / 2.0, h))
	box(x, y + h - 0.06, z, w + 2.0 * over, 0.16, 0.3, Color("4a3d33"))


## A post, tank or barrel. o: n sides, r2 the radius at the top, end to close the bottom, tc another colour on top.
func cyl(x: float, y: float, z: float, r: float, h: float, color: Color, kind: int = PLAIN, o: Dictionary = {}) -> void:
	var n: int = o.get("n", 8)
	var r2: float = o.get("r2", r)
	var e := Transform3D(Basis.from_euler(Vector3(o.get("rx", 0.0), o.get("ry", 0.0), o.get("rz", 0.0))), Vector3(x, y, z))
	var top: Vector3 = e * Vector3(0.0, h, 0.0)
	var foot: Vector3 = e.origin
	var lid: Color = o.get("tc", color)
	for i in range(n):
		var a := Vector3(cos(TAU * i / n), 0.0, -sin(TAU * i / n))
		var b := Vector3(cos(TAU * (i + 1) / n), 0.0, -sin(TAU * (i + 1) / n))
		var up := Vector3(0.0, h, 0.0)
		quad(e * (a * r), e * (b * r), e * (b * r2 + up), e * (a * r2 + up), color, kind)
		if r2 > 0.02:
			tri(e * (a * r2 + up), e * (b * r2 + up), top, lid, kind, Vector2.ZERO, Vector2(r2, 0.0), Vector2(0.0, r2))
		if o.get("end", false):
			tri(e * (b * r), e * (a * r), foot, color, kind, Vector2.ZERO, Vector2(r, 0.0), Vector2(0.0, r))


## Half a barrel lying along x: huts, dugouts, truck covers.
func arch(x: float, y: float, z: float, w: float, r: float, color: Color, kind: int, end: Color, end_kind: int = PLAIN, n: int = 7) -> void:
	var o := Vector3(x, y, z)
	for i in range(n):
		var a := Vector3(0.0, sin(PI * i / n), cos(PI * i / n)) * r
		var b := Vector3(0.0, sin(PI * (i + 1) / n), cos(PI * (i + 1) / n)) * r
		var half := Vector3(w / 2.0, 0.0, 0.0)
		quad(o - half + a, o + half + a, o + half + b, o - half + b, color, kind)
		tri(o + half, o + half + b, o + half + a, end, end_kind, Vector2.ZERO, Vector2(1.0, 0.0), Vector2(0.0, 1.0))
		tri(o - half, o - half + a, o - half + b, end, end_kind, Vector2.ZERO, Vector2(1.0, 0.0), Vector2(0.0, 1.0))


## A rough lump: rock, earth, rubble.
func lump(x: float, y: float, z: float, a: float, b: float, c: float, color: Color, kind: int = PLAIN, salt: float = 1.0, n: int = 6) -> void:
	var first: int = _v.size()
	var p: Callable = func(i: int, j: int) -> Vector3:
		var t: float = TAU * i / n
		var f: float = PI / 2.0 * j / 3.0
		var w: float = 1.0 + 0.22 * sin((i % n) * 7.3 + j * 3.1 + salt * 5.7)
		return Vector3(x + cos(t) * cos(f) * a * w, y + sin(f) * b * (1.0 if j == 3 else w), z - sin(t) * cos(f) * c * w)
	for i in range(n):
		for j in range(2):
			quad(p.call(i, j), p.call(i + 1, j), p.call(i + 1, j + 1), p.call(i, j + 1), color, kind)
		tri(p.call(i, 2), p.call(i + 1, 2), p.call(0, 3), color, kind, Vector2(i, 0.0), Vector2(i + 1, 0.0), Vector2(i, 1.0))
	if kind == EARTH: # heaped earth is round, broken stone is not
		var back: Transform3D = _at.affine_inverse()
		for i in range(first, _v.size()):
			var o: Vector3 = back * _v[i] - Vector3(x, y, z)
			_n[i] = (_n[i] * 0.35 + (_at.basis * Vector3(o.x / (a * a), o.y / (b * b), o.z / (c * c)).normalized()).normalized()).normalized()


## One face of something dug into the ground. Its mouth lies at y = 0, `half` wide on both sides of `middle`.
func sunk(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, middle: float, half: float) -> void:
	var u := Vector2(middle, half)
	tri(a, b, c, color, SUNK, u, u, u)
	tri(a, c, d, color, SUNK, u, u, u)


func mesh() -> ArrayMesh:
	var out := ArrayMesh.new()
	if _v.is_empty():
		return out
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = _v
	arr[Mesh.ARRAY_NORMAL] = _n
	arr[Mesh.ARRAY_TEX_UV] = _u
	arr[Mesh.ARRAY_COLOR] = _c
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return out


## The one paint for everything. What moves takes its stains along with it; what stands gets them from the place.
static func paint(moves: bool = false) -> ShaderMaterial:
	if _mats.is_empty():
		var shader := Shader.new()
		shader.code = PAINT
		for still in [1.0, 0.0]:
			var mat := ShaderMaterial.new()
			mat.shader = shader
			mat.set_shader_parameter("still", still)
			Surfaces.dress(mat)
			_mats.append(mat)
	return _mats[1 if moves else 0]


## Tells the paint about a new country's snow and sand.
static func redress() -> void:
	for mat in _mats:
		Surfaces.dress(mat)


## A node that shows a mesh in this paint, in the colour of a side.
static func stand(shape: Mesh, team: Color = Color.WHITE, moves: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = shape
	mi.material_override = paint(moves)
	mi.set_instance_shader_parameter("team", Vector3(team.r, team.g, team.b))
	return mi


const PAINT: String = """
shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
uniform float still = 1.0;
instance uniform vec3 team = vec3(1.0);
varying flat float kind;
varying vec3 at;
varying vec3 place;
varying vec3 here;
varying float deep;
varying flat vec3 side;
""" + Surfaces.SHADER + """
float h1(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float n1(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h1(i), h1(i + vec2(1, 0)), f.x), mix(h1(i + vec2(0, 1)), h1(i + vec2(1, 1)), f.x), f.y);
}
void vertex() {
	kind = floor(COLOR.a * 15.0 + 0.5);
	side = INSTANCE_CUSTOM.a > 0.5 ? INSTANCE_CUSTOM.rgb : team;
	if (kind == 11.0) VERTEX.z += sin(TIME * 4.0 + UV.x * 1.6) * 0.1 * UV.x;
	at = VERTEX + MODEL_MATRIX[3].xyz * 4.0 * still;
	deep = VERTEX.y;
	if (kind == 13.0) {
		// Drawn where the eye sees it through the mouth, just above the land that would hide it.
		vec3 eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
		VERTEX = mix(VERTEX, eye, clamp((0.3 - VERTEX.y) / max(eye.y - VERTEX.y, 0.01), 0.0, 1.0));
		if (IN_SHADOW_PASS) VERTEX = vec3(0.0);
	}
	here = VERTEX;
	place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float k = floor(kind + 0.5);
	vec2 q = UV;
	vec3 c = COLOR.rgb;
	if (k == 10.0 || k == 11.0) c *= side;
	c = pow(c, vec3(2.2));
	float rough = 0.92;
	float up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y;
	float big = n1(at.xz * 0.5 + at.y * 0.7), mid = n1(q * 3.0 + at.xz * 0.3);
	vec2 b = vec2(0.0);
	int n = -1;
	vec2 s = q;
	if (k == 1.0) { n = 11; s = q / 2.6; }
	else if (k == 2.0) { n = 10; s = q / 1.7; }
	else if (k == 3.0) { n = 12; s = q / 2.4; rough = 0.8; }
	else if (k == 4.0) { n = 14; s = q / 1.5; }
	else if (k == 5.0) { n = 13; s = q / 2.2; rough = 0.6; }
	else if (k == 6.0) { n = 15; s = q / 3.4; }
	else if (k == 14.0) { n = big > 0.5 ? 9 : 17; s = q / 4.2; }
	else if (k == 15.0) { n = 16; s = q / 3.0; }
	else if (k == 12.0) { n = 3; s = at.xz / 5.0; }
	if (n >= 0) {
		vec3 t = pic(s, n);
		c *= mix(vec3(1.0), t, k == 14.0 ? 0.6 : 0.85);
		if (k != 12.0) b = bump(s, n);
	}
	c *= 0.82 + 0.36 * mix(big, mid, 0.4);
	if (k == 3.0) c = mix(c, vec3(0.13, 0.15, 0.07), 0.4 * smoothstep(0.6, 0.85, big));
	else if (k == 5.0) c = mix(c, vec3(0.2, 0.1, 0.055), 0.7 * smoothstep(0.5, 0.75, mid * 0.6 + big * 0.5));
	else if (k == 7.0) c *= 0.85 + 0.3 * n1(q * 9.0);
	else if (k == 8.0) { c = mix(c, vec3(0.2, 0.09, 0.045), 0.8 * smoothstep(0.35, 0.7, mid)); rough = 0.7; }
	else if (k == 9.0) {
		vec2 f = fract(q / vec2(0.5, 0.55));
		c *= mix(2.2, 1.0, smoothstep(0.02, 0.09, min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y))));
		rough = 0.18;
	}
	if (k == 13.0) {
		if (abs(here.x - UV.x) > UV.y) discard;
		c *= mix(vec3(1.0), pic(at.xz / 4.0 + at.y * 0.3, 3), 0.7) * (0.8 + 0.4 * n1(vec2(at.y * 7.0, at.z * 0.4)));
		c *= mix(0.22, 1.0, smoothstep(-1.7, 0.1, deep));
	} else if (k > 0.5 && k < 15.0 && k != 3.0 && k != 9.0 && k < 9.5 || k == 14.0) c *= 0.66 + 0.34 * smoothstep(0.0, 1.3, q.y + 0.3 * mid);
	vec2 sky = weather_at(place.xz) * still;
	if (sky.x > 0.01 && k != 11.0 && k != 13.0) {
		float lies = smoothstep(0.45, 0.7, up) * smoothstep(0.3, 0.62, sky.x) * smoothstep(0.25, 0.42, n1(at.xz * 0.45) * 0.6 + n1(at.xz * 2.1) * 0.4);
		if (k == 12.0) lies *= 0.45; // dug since it last snowed
		c = mix(c, vec3(0.72, 0.76, 0.84), lies * 0.95);
		b *= 1.0 - lies;
	}
	c = mix(c, c * vec3(1.25, 1.06, 0.82) + vec3(0.03, 0.02, 0.008), sky.y * 0.6 * step(k, 15.5) * step(0.5, k));
	if (k == 12.0) c = mix(c, vec3(0.37, 0.255, 0.15) * (0.55 + 0.6 * big), sky.y * 0.8);
	if (n >= 0 && dot(b, b) > 0.0001) {
		vec3 px = dFdx(VERTEX), py = dFdy(VERTEX);
		vec2 ux = dFdx(UV), uy = dFdy(UV);
		float d = sign(ux.x * uy.y - uy.x * ux.y);
		vec3 along = (px * uy.y - py * ux.y) * d, rising = (py * ux.x - px * uy.x) * d;
		NORMAL = normalize(NORMAL + along / max(length(along), 1e-9) * b.x * 0.9 - rising / max(length(rising), 1e-9) * b.y * 0.9);
	}
	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = k == 9.0 ? 0.5 : 0.2;
}
"""
