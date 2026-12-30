class_name BattleMarks
extends MultiMeshInstance3D
## Craters. Each is a bowl below the ground, seen through its mouth, with thrown-out earth round it. The
## oldest makes room for the newest.

const MOST: int = 1400

var _next: int = 0
static var _bowl: ArrayMesh
static var _mat: ShaderMaterial


func _init() -> void:
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = _shape()
	multimesh.instance_count = MOST
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Surfaces.dress(_mat)


func add(at: Vector3, up: Vector3, r: float) -> void:
	var side: Vector3 = up.cross(Vector3(sin(at.x * 9.0), 0.0, cos(at.z * 7.0))).normalized()
	var turned := Basis(side, up, side.cross(up)).scaled_local(Vector3(r, r, r))
	multimesh.set_instance_transform(_next, Transform3D(turned, at))
	multimesh.set_instance_custom_data(_next, Color(randf(), randf(), 0.0, 0.0))
	_next = (_next + 1) % MOST
	multimesh.visible_instance_count = maxi(multimesh.visible_instance_count, _next)


static func _shape() -> ArrayMesh:
	if _bowl != null:
		return _bowl
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array[Vector2] = [Vector2(0.0, -0.5), Vector2(0.3, -0.46), Vector2(0.6, -0.3), Vector2(0.85, -0.08), Vector2(1.0, 0.1), Vector2(1.2, 0.1), Vector2(1.5, 0.05), Vector2(2.6, 0.04)]
	var n: int = 20
	var at: Callable = func(j: int, i: int) -> Vector3:
		var a: float = TAU * (i % n) / n
		var wild: float = 1.0 + 0.09 * sin((i % n) * 2.7) * minf(1.0, rings[j].x)
		return Vector3(cos(a) * rings[j].x * wild, rings[j].y, sin(a) * rings[j].x * wild)
	for j in range(rings.size() - 1):
		var fall: Vector2 = (rings[j + 1] - rings[j]).normalized()
		for i in range(n):
			for c in [[j, i], [j + 1, i], [j + 1, i + 1], [j, i], [j + 1, i + 1], [j, i + 1]]:
				var p: Vector3 = at.call(c[0], c[1])
				var out: Vector3 = Vector3(p.x, 0.0, p.z).normalized() if c[0] > 0 else Vector3.ZERO
				st.set_normal((Vector3.UP * fall.x - out * fall.y).normalized())
				st.set_uv(Vector2(p.x, p.z))
				st.add_vertex(p)
	_mat = ShaderMaterial.new()
	_mat.shader = Shader.new()
	_mat.shader.code = CRATER
	_mat.render_priority = -10
	st.set_material(_mat)
	_bowl = st.commit()
	return _bowl


const CRATER: String = """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled, depth_draw_never;
varying vec3 here;
varying float deep;
varying flat float salt;
varying vec3 place;
""" + Surfaces.SHADER + """
float h1(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float n1(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h1(i), h1(i + vec2(1, 0)), f.x), mix(h1(i + vec2(0, 1)), h1(i + vec2(1, 1)), f.x), f.y);
}
void vertex() {
	salt = INSTANCE_CUSTOM.r;
	deep = VERTEX.y;
	vec3 eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	float lid = 0.1 + 0.1 / length(MODEL_MATRIX[1].xyz);
	if (VERTEX.y < lid) VERTEX = mix(VERTEX, eye, clamp((lid - VERTEX.y) / max(eye.y - VERTEX.y, 0.01), 0.0, 1.0));
	here = VERTEX;
	place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float r = length(UV), mouth = length(here.xz);
	if (deep < 0.05 && r < 1.0 && mouth > 1.06) discard;
	float turn = atan(UV.y, UV.x);
	float rays = n1(vec2(turn * 4.5 + salt * 40.0, r * 0.7)) * 0.65 + n1(UV * 5.0 + salt * 90.0) * 0.45;
	vec3 c = vec3(0.115, 0.082, 0.052) * pic(place.xz / 1.7, 3) * (0.6 + 0.8 * n1(UV * 9.0 + salt * 70.0));
	vec2 sky = weather_at(place.xz);
	c = mix(c, c * vec3(2.6, 2.3, 1.9), sky.y);
	c *= mix(0.32, 1.0, smoothstep(-0.45, 0.02, deep));
	c = mix(c, vec3(0.02), 0.55 * smoothstep(1.7, 0.2, r));
	ALBEDO = c;
	ROUGHNESS = 1.0;
	ALPHA = r < 1.0 ? 1.0 : smoothstep(0.28, 0.75, rays + 0.62 - (r - 1.0) * 0.78);
	vec2 b = bump(place.xz / 1.7, 3);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(b.x, 0.0, -b.y, 0.0)).xyz);
}
"""
