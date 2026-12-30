class_name BattleShow
extends Node3D
## Fire, smoke and flying earth over a battle. All of it is only to look at: nothing here is counted by the
## war. While the clock stands still everything hangs in the air.

const WIND := Vector3(0.55, 0.0, 0.22)

var view: ContinentView
var most: int = 5 ## Blasts at one time.

var _going: Array[Array] = [] # [node, seconds left, seconds in all, kind]
var _shots: Array[Array] = [] # [node, from, to, how far, delay]
var _blasts: int = 0
var _still: bool = false
static var _mats: Dictionary = {}
static var _noise: NoiseTexture2D
static var _day: float = 1.0
static var _sun := Vector3(0.5, 0.7, 0.3)


static func light(day: float, sun_way: Vector3) -> void:
	_day = day
	_sun = sun_way
	for mat in _mats.values():
		if mat is ShaderMaterial:
			mat.set_shader_parameter("day", day)
			mat.set_shader_parameter("sun_way", sun_way)


func has_room() -> bool:
	return _blasts < most


func _process(delta: float) -> void:
	var stop: bool = GameState.time_speed <= 0.0
	if stop != _still:
		_still = stop
		for p in view.find_children("*", "CPUParticles3D", true, false):
			p.speed_scale = 0.0 if stop else 1.0
	if stop:
		return
	for i in range(_going.size() - 1, -1, -1):
		var g: Array = _going[i]
		g[1] -= delta
		if g[1] <= 0.0:
			g[0].queue_free()
			if g[3] == "blast":
				_blasts -= 1
			_going.remove_at(i)
			continue
		var gone: float = 1.0 - g[1] / g[2]
		match g[3]:
			"light": g[0].light_energy = 9.0 * pow(1.0 - gone, 2.0)
			"fade": g[0].set_instance_shader_parameter("age", gone)
	for i in range(_shots.size() - 1, -1, -1):
		var s: Array = _shots[i]
		s[4] -= delta
		if s[4] > 0.0:
			continue
		if s[3] == 0.0:
			s[0].visible = true
		s[3] += delta / 0.15
		s[0].position = (s[1] as Vector3).lerp(s[2], s[3])
		if s[3] >= 1.0:
			s[0].queue_free()
			_shots.remove_at(i)


func _keep(node: Node3D, sec: float, kind: String = "") -> void:
	_going.append([node, sec, sec, kind])


# ------------------------------------------------------------------ what is seen

## A shell strikes: a flash, fire, a fountain of earth, bits of it raining down, and smoke that drifts off.
func blast(at: Vector3, big: float) -> void:
	_blasts += 1
	var root := Node3D.new()
	add_child(root)
	root.position = at
	_keep(root, 9.0, "blast")
	var sky: Vector2 = view._climate_at(at.x, at.z)
	var earth: Color = Color(0.17, 0.12, 0.08).lerp(Color(0.46, 0.33, 0.21), smoothstep(0.35, 0.65, sky.y))
	var flash: CPUParticles3D = _burst(root, 2, 0.14, _paint("flash"), Vector2(3.4, 4.4) * big)
	flash.color = Color(1.0, 0.86, 0.6)
	# earth thrown up in jets
	var jets: CPUParticles3D = _burst(root, 34, 1.15, _paint("jet"), Vector2(0.55, 1.25) * big, _jet())
	jets.particle_flag_align_y = true
	_throw(jets, 58.0, 6.0 * big, 12.5 * big, -13.0)
	jets.color = earth
	# fire
	var fire: CPUParticles3D = _burst(root, 22, 0.85, _paint("fire"), Vector2(1.1, 2.5) * big)
	_throw(fire, 70.0, 1.0 * big, 5.0 * big, 1.5)
	fire.damping_min = 5.0
	fire.damping_max = 8.0
	fire.color = Color(0.20, 0.16, 0.13)
	# the dark column, and what is left of it
	var dirt: CPUParticles3D = _burst(root, 26, 3.4, _paint("smoke"), Vector2(1.2, 2.7) * big)
	_throw(dirt, 32.0, 1.5 * big, 7.5 * big, -0.6)
	dirt.damping_min = 3.6
	dirt.damping_max = 5.4
	dirt.color = earth.lightened(0.06)
	dirt.scale_amount_curve = _grow(0.45, 1.25)
	var smoke: CPUParticles3D = _burst(root, 12, 8.5, _paint("smoke"), Vector2(2.2, 4.2) * big)
	_throw(smoke, 60.0, 0.3, 1.6 * big, 0.12)
	smoke.gravity = Vector3(0.1, 0.09, 0.05)
	smoke.color = Color(0.50, 0.47, 0.44).lerp(earth.lightened(0.2), 0.35)
	smoke.color.a = 0.7
	smoke.scale_amount_curve = _grow(0.3, 1.5)
	# clods and sparks
	var bits: CPUParticles3D = _burst(root, 46, 1.7, null, Vector2(0.4, 1.5), _clod(earth))
	_throw(bits, 62.0, 4.0 * big, 12.0 * big, -12.0)
	bits.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var sparks: CPUParticles3D = _burst(root, 26, 0.7, _paint("spark"), Vector2(0.5, 1.2), _needle())
	sparks.particle_flag_align_y = true
	_throw(sparks, 75.0, 6.0 * big, 17.0 * big, -9.0)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.68, 0.34)
	lamp.omni_range = 15.0 * big
	lamp.light_energy = 9.0
	add_child(lamp)
	lamp.position = at + Vector3.UP * 1.6
	_keep(lamp, 0.5, "light")
	# smoke has a shadow too
	var shade := MeshInstance3D.new()
	var quad := PlaneMesh.new()
	quad.size = Vector2(7.0, 11.0) * big
	quad.material = _paint("shade")
	shade.mesh = quad
	add_child(shade)
	var way := Vector3(-_sun.x, 0.0, -_sun.z).normalized()
	shade.look_at_from_position(at + way * 3.6 * big + Vector3.UP * 0.16, at + way * 9.0 * big + Vector3.UP * 0.16)
	_keep(shade, 6.5, "fade")


## What hangs over a front line all the time: a fire or two with black smoke, and white banks.
func burn(root: Node3D, across: Vector3) -> void:
	for i in range(2):
		var at: Vector3 = across * (-6.5 if i == 0 else 7.5) + Vector3(randf_range(-2.0, 2.0), 0.1, randf_range(-2.0, 2.0))
		at.y = view.ground(root.position.x + at.x, root.position.z + at.z) - root.position.y + 0.1
		var fire: CPUParticles3D = _burst(root, 12, 0.9, _paint("fire"), Vector2(0.35, 0.8), null, false)
		fire.position = at
		_throw(fire, 14.0, 0.8, 1.9, 0.8)
		fire.color = Color(0.1, 0.08, 0.07)
		var black: CPUParticles3D = _burst(root, 34, 6.5, _paint("smoke"), Vector2(0.9, 1.7), null, false)
		black.position = at + Vector3.UP * 0.5
		_throw(black, 7.0, 1.3, 2.0, 0.0)
		black.gravity = WIND * 0.5
		black.color = Color(0.085, 0.08, 0.078)
		black.scale_amount_curve = _grow(0.4, 2.3)
	for i in range(3):
		var white: CPUParticles3D = _burst(root, 9, 7.0, _paint("smoke"), Vector2(1.5, 2.9), null, false)
		white.position = across * (float(i) - 1.0) * 6.2 + Vector3(randf_range(-1.5, 1.5), 0.7, randf_range(-1.5, 1.5))
		white.emission_sphere_radius = 1.1
		_throw(white, 40.0, 0.1, 0.45, 0.0)
		white.gravity = WIND * 0.13 + Vector3.UP * 0.05
		white.color = Color(0.80, 0.80, 0.80, 0.8)
		white.scale_amount_curve = _grow(0.35, 1.4)


## A burst of tracer from one side to the other.
func tracers(from: Vector3, to: Vector3) -> void:
	if _shots.size() > 60:
		return
	var puff: CPUParticles3D = _burst(self, 1, 0.09, _paint("flash"), Vector2(0.7, 1.0))
	puff.position = from
	puff.color = Color(1.0, 0.8, 0.5)
	_keep(puff, 0.3)
	for i in range(randi_range(1, 5)):
		var streak := MeshInstance3D.new()
		streak.mesh = _streak()
		streak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		streak.visible = false
		add_child(streak)
		var end: Vector3 = to + Vector3(randf_range(-0.6, 0.6), randf_range(0.0, 0.4), randf_range(-0.6, 0.6))
		streak.look_at_from_position(from, end)
		_shots.append([streak, from, end, 0.0, i * 0.07])


## The white trail of a rocket.
func trail(from: Vector3, to: Vector3) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var long: float = from.distance_to(to)
	var dir: Vector3 = (to - from).normalized()
	var n: int = 20
	for i in range(n):
		for c in [[i, -1.0], [i + 1, -1.0], [i + 1, 1.0], [i, -1.0], [i + 1, 1.0], [i, 1.0]]:
			var f: float = float(c[0]) / n
			st.set_normal(dir)
			st.set_uv(Vector2(f * long, c[1]))
			st.set_uv2(Vector2(f, 0.0))
			st.add_vertex(from.lerp(to, f) + Vector3.UP * sin(f * PI) * long * 0.05)
	var node := MeshInstance3D.new()
	node.mesh = st.commit()
	node.material_override = _paint("trail")
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	_keep(node, 4.5, "fade")


# ------------------------------------------------------------------ how it is made

func _burst(root: Node3D, many: int, sec: float, mat: Material, size: Vector2, shape: Mesh = null, once: bool = true) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = many
	p.lifetime = sec
	p.one_shot = once
	p.explosiveness = 0.96 if once else 0.0
	p.preprocess = 0.0 if once else sec
	p.speed_scale = 0.0 if GameState.time_speed <= 0.0 else 1.0
	p.direction = Vector3.UP
	p.gravity = Vector3.ZERO
	p.initial_velocity_max = 0.0
	p.scale_amount_min = size.x
	p.scale_amount_max = size.y
	p.anim_offset_max = 1.0
	p.lifetime_randomness = 0.35 if once else 0.2
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if shape == null:
		p.angle_max = 360.0
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = 0.12 * size.x
		shape = QuadMesh.new()
	p.mesh = shape
	if mat != null:
		p.material_override = mat
	root.add_child(p)
	return p


static func _throw(p: CPUParticles3D, spread: float, slow: float, fast: float, pull: float) -> void:
	p.spread = spread
	p.initial_velocity_min = slow
	p.initial_velocity_max = fast
	p.gravity = Vector3(0.0, pull, 0.0)


static func _grow(from: float, to: float) -> Curve:
	var c := Curve.new()
	c.max_value = 3.0
	c.add_point(Vector2(0.0, from), 0.0, (to - from) * 2.2)
	c.add_point(Vector2(1.0, to))
	return c


static var _shapes: Dictionary = {}

static func _jet() -> Mesh:
	if not _shapes.has("jet"):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for side in [Vector3.RIGHT, Vector3.BACK]:
			for c in [[-1, 0], [1, 0], [1, 1], [-1, 0], [1, 1], [-1, 1]]:
				st.set_uv(Vector2(c[0] * 0.5 + 0.5, 1.0 - c[1]))
				st.add_vertex(side * c[0] * 0.2 + Vector3.UP * (c[1] - 0.6) * 2.3)
		_shapes["jet"] = st.commit()
	return _shapes["jet"]


static func _needle() -> Mesh:
	if not _shapes.has("needle"):
		var b := BoxMesh.new()
		b.size = Vector3(0.035, 0.5, 0.035)
		_shapes["needle"] = b
	return _shapes["needle"]


static func _clod(color: Color) -> Mesh:
	var key: String = color.to_html()
	if not _shapes.has(key):
		var b := BoxMesh.new()
		b.size = Vector3(0.13, 0.09, 0.11)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color.darkened(0.25).linear_to_srgb()
		b.material = mat
		_shapes[key] = b
	return _shapes[key]


static func _streak() -> Mesh:
	if not _shapes.has("streak"):
		var b := BoxMesh.new()
		b.size = Vector3(0.045, 0.045, 1.5)
		b.material = _paint("spark")
		_shapes["streak"] = b
	return _shapes["streak"]


static func _paint(what: String) -> Material:
	if _mats.has(what):
		return _mats[what]
	if _noise == null:
		_noise = NoiseTexture2D.new()
		_noise.noise = FastNoiseLite.new()
		(_noise.noise as FastNoiseLite).frequency = 0.018
		(_noise.noise as FastNoiseLite).fractal_octaves = 3
		_noise.width = 256
		_noise.height = 256
		_noise.seamless = true
		_noise.generate_mipmaps = true
	var mat: Material
	match what:
		"flash", "spark":
			var plain := StandardMaterial3D.new()
			plain.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			if what == "spark":
				plain.albedo_color = Color(2.6, 1.5, 0.6)
			else:
				plain.albedo_color = Color(2.6, 2.3, 1.9)
				plain.vertex_color_use_as_albedo = true
				plain.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				plain.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
				plain.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
				plain.billboard_keep_scale = true
				plain.no_depth_test = true
				var glow := GradientTexture2D.new()
				glow.fill = GradientTexture2D.FILL_RADIAL
				glow.fill_from = Vector2(0.5, 0.5)
				glow.fill_to = Vector2(0.5, 0.0)
				glow.gradient = Gradient.new()
				glow.gradient.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
				glow.gradient.colors = PackedColorArray([Color.WHITE, Color(1.0, 0.8, 0.5, 0.45), Color(1.0, 0.5, 0.2, 0.0)])
				plain.albedo_texture = glow
			mat = plain
		_:
			var made := ShaderMaterial.new()
			made.shader = Shader.new()
			made.shader.code = {"smoke": PUFF, "fire": PUFF, "jet": JET, "shade": SHADE, "trail": TRAIL}[what]
			made.set_shader_parameter("grain", _noise)
			made.set_shader_parameter("day", _day)
			made.set_shader_parameter("sun_way", _sun)
			if what == "fire":
				made.set_shader_parameter("heat", 1.0)
				made.render_priority = 2
			mat = made
	_mats[what] = mat
	return mat


const PUFF: String = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform vec3 sun_way = vec3(0.5, 0.7, 0.3);
uniform float day = 1.0;
uniform float heat = 0.0;
varying flat float angle;
varying flat float age;
varying flat vec2 salt;
void vertex() {
	angle = INSTANCE_CUSTOM.x;
	age = INSTANCE_CUSTOM.y;
	salt = vec2(INSTANCE_CUSTOM.z * 7.31, INSTANCE_CUSTOM.z * 3.17);
	float big = length(MODEL_MATRIX[0].xyz);
	vec3 middle = MODEL_MATRIX[3].xyz;
	middle += normalize(CAMERA_POSITION_WORLD - middle) * big * 0.6; // clear of the ground it rises from
	mat4 face = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), vec4(middle, 1.0));
	float c = cos(angle), s = sin(angle);
	VERTEX.xy = mat2(vec2(c, s), vec2(-s, c)) * VERTEX.xy * big;
	MODELVIEW_MATRIX = VIEW_MATRIX * face;
}
float high(vec2 uv) {
	vec2 c = uv * 2.0 - 1.0;
	float n = texture(grain, uv * 0.5 + salt).r * 0.62 + texture(grain, uv * 1.15 + salt * 1.9 + vec2(0.0, age * 0.15)).r * 0.38;
	return 1.0 - dot(c, c) * 1.25 + (n - 0.5) * 1.7;
}
void fragment() {
	float h = high(UV);
	float e = 0.035;
	vec2 slope = vec2(high(UV + vec2(e, 0.0)) - h, high(UV + vec2(0.0, e)) - h) / e;
	vec3 n = normalize(vec3(-slope.x, slope.y, 4.0));
	float c = cos(angle), s = sin(angle);
	n.xy = mat2(vec2(c, s), vec2(-s, c)) * n.xy;
	vec3 sun = normalize((VIEW_MATRIX * vec4(sun_way, 0.0)).xyz);
	float lit = clamp(dot(n, sun) * 0.62 + 0.38, 0.0, 1.0);
	vec3 above = mix(vec3(0.10, 0.12, 0.19), vec3(0.46, 0.52, 0.62), day);
	vec3 warm = mix(vec3(0.12, 0.15, 0.24), vec3(1.55, 1.42, 1.22), day);
	vec3 col = COLOR.rgb * (above * (0.75 + 0.25 * n.y) + warm * lit * lit);
	float hot = heat * (1.35 - age * 1.9 + (h - 0.75) * 0.85);
	vec3 fire = vec3(1.9, 0.52, 0.07) * smoothstep(0.05, 0.6, hot) + vec3(2.0, 1.55, 0.6) * smoothstep(0.6, 1.3, hot);
	ALBEDO = mix(col, fire, smoothstep(0.0, 0.35, hot));
	float soft = mix(0.55, 1.1, age) * mix(1.0, 0.6, heat);
	float worn = mix(0.02, 0.8, age * age);
	ALPHA = COLOR.a * smoothstep(worn, worn + soft, h) * smoothstep(0.0, 0.04, age) * (1.0 - smoothstep(0.72, 1.0, age)) * smoothstep(1.0, 0.86, length(UV * 2.0 - 1.0));
}
"""

const JET: String = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform vec3 sun_way = vec3(0.5, 0.7, 0.3);
uniform float day = 1.0;
varying flat float age;
varying flat float salt;
void vertex() { age = INSTANCE_CUSTOM.y; salt = INSTANCE_CUSTOM.z * 9.7; }
void fragment() {
	float n = texture(grain, vec2(UV.x * 0.5 + salt, UV.y * 0.32 + salt * 0.7)).r * 0.6 + texture(grain, UV * vec2(1.3, 1.1) + salt).r * 0.4;
	float wide = mix(0.34, 0.95, UV.y);
	float body = 1.0 - abs(UV.x * 2.0 - 1.0) / wide;
	ALBEDO = COLOR.rgb * mix(vec3(0.16, 0.2, 0.3), vec3(1.5, 1.38, 1.2), day) * (0.35 + 1.1 * smoothstep(0.3, 0.75, n)) + vec3(1.6, 0.55, 0.12) * smoothstep(0.16, 0.0, age) * UV.y;
	ALPHA = 0.9 * smoothstep(0.0, 0.75, body + (n - 0.5) * 2.4 - 0.15 - age * 0.8) * smoothstep(0.0, 0.12, UV.y) * smoothstep(1.0, 0.8, UV.y) * (1.0 - age * age);
}
"""

const SHADE: String = """
shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform float day = 1.0;
instance uniform float age = 0.0;
varying vec3 at;
void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float h = 1.0 - dot(c, c) + (texture(grain, at.xz * 0.06).r - 0.5) * 1.3;
	ALBEDO = vec3(0.01, 0.012, 0.02);
	ALPHA = 0.5 * day * smoothstep(0.1, 0.9, h) * smoothstep(1.0, 0.8, length(c)) * smoothstep(0.0, 0.06, age) * (1.0 - age);
}
"""

const TRAIL: String = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform vec3 sun_way = vec3(0.5, 0.7, 0.3);
uniform float day = 1.0;
instance uniform float age = 0.0;
void vertex() {
	vec3 look = normalize(CAMERA_POSITION_WORLD - VERTEX);
	VERTEX += normalize(cross(NORMAL, look)) * UV.y * (0.16 + 0.5 * sqrt(age)) + vec3(0.55, 0.25, 0.22) * age * 1.2;
}
void fragment() {
	float n = texture(grain, vec2(UV.x * 0.11, UV.y * 0.16 + 0.3)).r * 0.6 + texture(grain, vec2(UV.x * 0.3, UV.y * 0.3)).r * 0.4;
	float body = 1.0 - UV.y * UV.y - 1.4 * (1.0 - smoothstep(0.0, 0.12, UV2.x) * smoothstep(0.0, 0.08, 1.0 - UV2.x));
	ALBEDO = mix(vec3(0.2, 0.24, 0.34), vec3(0.98, 0.95, 0.92), day) * (0.6 + 0.5 * smoothstep(-0.8, 0.8, UV.y + (n - 0.5) * 2.0));
	ALPHA = 0.85 * smoothstep(0.15 + age, 0.6 + age, body + (n - 0.5) * 1.6) * step(UV2.x, age * 28.0) * (1.0 - age);
}
"""
