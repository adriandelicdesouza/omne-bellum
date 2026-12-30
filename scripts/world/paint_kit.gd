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
	var p: Callable = func(i: int, j: int) -> Vector3:
		var t: float = TAU * i / n
		var f: float = PI / 2.0 * j / 3.0
		var w: float = 1.0 + 0.22 * sin((i % n) * 7.3 + j * 3.1 + salt * 5.7)
		return Vector3(x + cos(t) * cos(f) * a * w, y + sin(f) * b * (1.0 if j == 3 else w), z - sin(t) * cos(f) * c * w)
	for i in range(n):
		for j in range(2):
			quad(p.call(i, j), p.call(i + 1, j), p.call(i + 1, j + 1), p.call(i, j + 1), color, kind)
		tri(p.call(i, 2), p.call(i + 1, 2), p.call(0, 3), color, kind, Vector2(i, 0.0), Vector2(i + 1, 0.0), Vector2(i, 1.0))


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
			_mats.append(mat)
	return _mats[1 if moves else 0]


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
varying flat vec3 side;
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
}
void fragment() {
	float k = floor(kind + 0.5);
	vec2 q = UV;
	vec3 c = COLOR.rgb;
	if (k == 10.0 || k == 11.0) c *= side;
	c = pow(c, vec3(2.2));
	float rough = 0.92;
	float px = max(fwidth(q.x), fwidth(q.y));
	float fine = 1.0 - smoothstep(0.12, 0.5, px);
	float big = n1(at.xz * 0.5 + at.y * 0.7), mid = n1(q * 3.0 + at.xz * 0.3);
	c *= 0.8 + 0.42 * mix(big, mid, 0.5 * fine);
	if (k == 1.0 || k == 2.0) {
		vec2 s = k == 1.0 ? vec2(0.8, 0.42) : vec2(0.5, 0.2);
		vec2 g = q / s;
		float r = floor(g.y);
		g.x += 0.5 * mod(r, 2.0) + h1(vec2(r, 3.0)) * 0.3;
		vec2 f = fract(g);
		vec2 e = min(f, 1.0 - f) * s;
		float j = smoothstep(0.015, 0.05, min(e.x, e.y));
		c *= mix(1.0, mix(0.62, 0.82 + 0.38 * h1(floor(g)), j), fine);
	} else if (k == 3.0) {
		vec2 g = q / vec2(0.42, 0.5);
		float r = floor(g.y);
		g.x += 0.5 * mod(r, 2.0);
		vec2 f = fract(g);
		c *= mix(1.0, (0.72 + 0.5 * h1(floor(g))) * mix(0.55, 1.08, smoothstep(0.0, 0.4, f.y)) * mix(0.8, 1.0, smoothstep(0.0, 0.12, min(f.x, 1.0 - f.x))), fine);
		c = mix(c, vec3(0.13, 0.15, 0.07), 0.5 * smoothstep(0.55, 0.85, big));
		rough = 0.8;
	} else if (k == 4.0) {
		float g = q.y / 0.3;
		c *= mix(1.0, (0.75 + 0.45 * h1(vec2(floor(g), 1.0))) * mix(0.5, 1.0, smoothstep(0.0, 0.1, fract(g))) * (0.85 + 0.3 * n1(q * vec2(2.0, 22.0))), fine);
	} else if (k == 5.0) {
		c *= mix(1.0, 0.92 + 0.2 * sin(q.x * 14.0), fine);
		c = mix(c, vec3(0.22, 0.11, 0.06), 0.65 * smoothstep(0.5, 0.8, mid * 0.6 + big * 0.5));
		rough = 0.6;
	} else if (k == 6.0) {
		c *= 1.0 - 0.3 * smoothstep(0.45, 0.9, n1(vec2(q.x * 2.2, q.y * 0.3)));
		vec2 f = abs(fract(q / vec2(2.4, 1.2)) - 0.5);
		c *= mix(1.0, 0.86 + 0.14 * smoothstep(0.0, 0.03, 0.5 - max(f.x, f.y)), fine);
	} else if (k == 7.0) {
		c *= 0.85 + 0.3 * n1(q * 9.0);
	} else if (k == 8.0) {
		c = mix(c, vec3(0.2, 0.09, 0.045), 0.8 * smoothstep(0.35, 0.7, mid));
		rough = 0.7;
	} else if (k == 9.0) {
		vec2 f = fract(q / vec2(0.5, 0.55));
		c *= mix(1.8, 1.0, smoothstep(0.02, 0.09, min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y))));
		rough = 0.18;
	} else if (k == 12.0) {
		c *= 0.7 + 0.6 * n1(at.xz * 3.0);
	}
	if (k > 0.5 && k < 6.5 && k != 3.0) c *= 0.72 + 0.28 * smoothstep(0.0, 1.3, q.y + 0.3 * mid);
	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = k == 9.0 ? 0.5 : 0.25;
}
"""
