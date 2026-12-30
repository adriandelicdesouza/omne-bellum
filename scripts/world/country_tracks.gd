class_name CountryTracks
extends RefCounted
## Roads with their ruts, and the tracks that lorries and tanks leave across open ground: strips laid on
## the land, painted by a shader that knows how far across and along it is.

const HALF: float = 1.25


## Adds one strip. `kind` 0 is a road, 1 the double track of wheels or tracks over a field.
static func lay(st: SurfaceTool, view: ContinentView, line: PackedVector3Array, half: float, kind: float) -> void:
	var walked: float = 0.0
	var before: Array[Vector3] = []
	var was: float = 0.0
	for i in range(line.size()):
		var dir: Vector3 = line[mini(i + 1, line.size() - 1)] - line[maxi(i - 1, 0)]
		var side: Vector3 = Vector3(-dir.z, 0.0, dir.x).normalized()
		if i > 0:
			walked += line[i].distance_to(line[i - 1])
		var row: Array[Vector3] = []
		var wet: bool = view.rivers.beside(line[i].x, line[i].z) < 0.9 or view.ground(line[i].x, line[i].z) < 0.3
		for k in range(5):
			var p: Vector3 = line[i] + side * half * (k / 2.0 - 1.0)
			p.y = view.ground(p.x, p.z) + 0.045
			row.append(p)
		if not wet and not before.is_empty():
			for k in range(4):
				for c in [[before, k, was], [row, k, walked], [before, k + 1, was], [before, k + 1, was], [row, k, walked], [row, k + 1, walked]]:
					st.set_color(Color(kind, clampf(minf(i, line.size() - 1 - i) / 4.0, 0.0, 1.0) if kind > 0.5 else 1.0, 0.0))
					st.set_uv(Vector2(half * (c[1] / 2.0 - 1.0), c[2]))
					st.set_normal(Vector3.UP)
					st.add_vertex(c[0][c[1]])
		before = [] as Array[Vector3] if wet else row
		was = walked


static func paint() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = ROAD
	mat.render_priority = -20
	Surfaces.dress(mat)
	return mat


## Ways across the fields of one hexagon, wandering from near one place to near another.
static func wander(view: ContinentView, coord: Vector2i) -> Array[PackedVector3Array]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([coord, "tracks"])
	var c: Vector2 = HexMath.to_world_2d(coord, ContinentView.HEX_R)
	var out: Array[PackedVector3Array] = []
	for _i in range(9):
		var a: float = rng.randf() * TAU
		var p: Vector2 = c + Vector2(cos(a), sin(a)) * rng.randf_range(15.0, 34.0)
		var way: float = rng.randf() * TAU
		var bend: float = rng.randf_range(-0.05, 0.05)
		var line := PackedVector3Array()
		for _s in range(rng.randi_range(20, 60)):
			var land: Color = view._tint_at(p.x, p.y)
			if land.g > 0.3 or land.b > 0.4 or view.ground(p.x, p.y) < 0.5 or HexMath.from_world_2d(p, ContinentView.HEX_R) != coord or _houses_near(view, coord, p):
				break
			line.append(Vector3(p.x, 0.0, p.y))
			way += bend + rng.randf_range(-0.03, 0.03)
			p += Vector2(cos(way), sin(way)) * 0.8
		if line.size() > 9:
			out.append(line)
	return out


static func _houses_near(view: ContinentView, coord: Vector2i, p: Vector2) -> bool:
	if view._houses.has(coord):
		for o in view._houses[coord][1]:
			if Vector2(o[0].x - p.x, o[0].z - p.y).length() < (4.0 if o[2] < 0.0 else 2.0):
				return true
	return false


const ROAD: String = """
shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx, depth_draw_never;
varying vec3 place;
""" + Surfaces.SHADER + """
float h1(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float n1(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h1(i), h1(i + vec2(1, 0)), f.x), mix(h1(i + vec2(0, 1)), h1(i + vec2(1, 1)), f.x), f.y);
}
void vertex() { place = VERTEX; }
float rut(float x, float at, float wide) { float d = (x - at) / wide; return exp(-d * d); }
void fragment() {
	float x = UV.x, y = UV.y;
	float px = length(fwidth(UV));
	float fine = 1.0 - smoothstep(0.03, 0.2, px);
	float sway = (n1(vec2(y * 0.12, 3.0)) - 0.5) * 0.5;
	vec2 sky = weather_at(place.xz);
	float snow = smoothstep(0.35, 0.65, sky.x), sand = smoothstep(0.35, 0.65, sky.y);
	float grain = n1(place.xz * 2.2) * 0.6 + n1(place.xz * 7.0) * 0.4;
	if (COLOR.r > 0.5) {
		float a = max(smoothstep(0.075, 0.05, abs(abs(x) - 0.27)), 0.0);
		float tread = 0.55 + 0.45 * smoothstep(0.3, 0.6, abs(fract(y * 7.0 + abs(x) * 2.0) - 0.5) * 2.0);
		ALBEDO = mix(vec3(0.075, 0.055, 0.036), mix(vec3(0.30, 0.31, 0.35), vec3(0.27, 0.175, 0.10), sand), max(snow, sand)) * mix(1.0, tread, fine);
		ALPHA = a * 0.72 * smoothstep(0.15, 0.55, grain + 0.15) * COLOR.g;
		NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(sin(y * 44.0) * 0.4 * fine, 0.0, 0.0, 0.0)).xyz);
	} else {
		vec2 uv = vec2(x, y) / 3.2;
		vec3 t = mix(pic(uv, 3), pic(place.zx / 11.0, 3), 0.35);
		vec3 c = mix(vec3(0.185, 0.135, 0.088), vec3(0.44, 0.305, 0.185), sand) * t;
		float ruts = 0.0, slope = 0.0;
		for (int i = 0; i < 4; i++) {
			float mid = (float(i) - 1.5) * 0.44 + sway * (i % 2 == 0 ? 1.0 : 0.6);
			float g = rut(x, mid, 0.075) * (i == 0 || i == 3 ? 0.62 : 1.0) * smoothstep(0.1, 0.7, n1(vec2(y * 0.35, float(i) * 9.0 + 0.5)) * 0.7 + n1(place.xz * 3.0) * 0.4);
			ruts += g;
			slope += g * (x - mid) * 26.0;
		}
		ruts = min(ruts, 1.0);
		c *= 1.0 - 0.45 * ruts;
		c *= 1.0 - 0.12 * fine * ruts * step(0.5, fract(y * 8.0));
		float packed = snow * smoothstep(0.85, 0.05, ruts + (grain - 0.5) * 1.5);
		c = mix(c, vec3(0.60, 0.63, 0.70), packed * 0.92);
		float grass = (1.0 - max(snow, sand)) * smoothstep(0.55, 0.8, grain + 0.25 - abs(x) * 0.9 - ruts);
		c = mix(c, vec3(0.16, 0.145, 0.055) * pic(place.xz / 5.0, 0), grass * 0.7);
		ALBEDO = c;
		vec2 b = bump(uv, 3);
		NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(b.x * 0.8 , 0.0, -b.y * 0.8, 0.0)).xyz + TANGENT * 0.0 + normalize(dFdx(VERTEX) * dFdx(UV.x) + dFdy(VERTEX) * dFdy(UV.x)) * slope * 0.35 * fine);
		ALPHA = smoothstep(0.0, 0.45, 1.12 - abs(x) + (grain - 0.55) * 0.8);
	}
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
}
"""
