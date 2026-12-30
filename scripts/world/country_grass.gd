class_name CountryGrass
extends Node3D
## Grass, stubble and standing crops round the place you look at, for PCs that can carry it. It grows in
## squares, worked out beside the game, and is gone again when you look elsewhere or go further up.

const SQUARE: float = 8.0
const REACH: int = 5 ## squares each way
const THICK: float = 9.0 ## tufts on a square unit of land
const HIGHEST: float = 46.0 ## Seen from further off than this it would only shimmer.
const AT_ONCE: int = 3

var on: bool = false
var view: ContinentView

var _squares: Dictionary = {} # square -> MultiMeshInstance3D, or null where nothing grows
var _busy: Dictionary = {} # square -> [task, result holder]
static var _tuft: ArrayMesh


func follow(focus: Vector3, zoom: float) -> void:
	visible = on and zoom < HIGHEST
	for at in _busy.keys():
		var job: Array = _busy[at]
		if WorkerThreadPool.is_task_completed(job[0]):
			WorkerThreadPool.wait_for_task_completion(job[0])
			_busy.erase(at)
			if not job[2]:
				_squares[at] = _show(job[1][0])
	if not visible or view.worn == null:
		return
	var here := Vector2i(floori(focus.x / SQUARE), floori(focus.z / SQUARE))
	for at in _squares.keys():
		if absi(at.x - here.x) > REACH + 1 or absi(at.y - here.y) > REACH + 1:
			_drop(at)
	for ring in range(REACH + 1): # the nearest first
		for dz in range(-ring, ring + 1):
			for dx in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dz)) != ring:
					continue
				if _busy.size() >= AT_ONCE:
					return
				var at: Vector2i = here + Vector2i(dx, dz)
				if not _squares.has(at) and not _busy.has(at):
					_begin(at)


## Whatever grew near a new building is worked out again.
func trample(p: Vector3) -> void:
	for at in _squares.keys():
		if Rect2(Vector2(at) * SQUARE, Vector2.ONE * SQUARE).grow(4.0).has_point(Vector2(p.x, p.z)):
			_drop(at)
	for at in _busy:
		_busy[at][2] = true


func _begin(at: Vector2i) -> void:
	var stands: Array[Vector2] = []
	var middle := Vector3((at.x + 0.5) * SQUARE, 0.0, (at.y + 0.5) * SQUARE)
	for s in view.war.buildings(view.hex_at(middle), "", false):
		var p: Vector3 = view.structure_pos(s)
		stands.append(Vector2(p.x, p.z))
	var out: Array = [null]
	_busy[at] = [WorkerThreadPool.add_task(func() -> void: out[0] = _grow(at, stands)), out, false]


func _exit_tree() -> void:
	for job in _busy.values():
		WorkerThreadPool.wait_for_task_completion(job[0])
	_busy.clear()


func _drop(at: Vector2i) -> void:
	if _squares[at] != null:
		_squares[at].queue_free()
	_squares.erase(at)


## The buffer of a MultiMesh: twelve numbers of place and four of colour for each tuft.
func _grow(at: Vector2i, stands: Array[Vector2]) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(at)
	var out := PackedFloat32Array()
	for _i in range(int(THICK * SQUARE * SQUARE)):
		var p := Vector2(at) * SQUARE + Vector2(rng.randf(), rng.randf()) * SQUARE
		var y: float = view.ground(p.x, p.y)
		if y < 0.7 or y > 9.0 or view.worn_at(p) > 0.22 or view.rivers.beside(p.x, p.y) < 0.6 or stands.any(func(o: Vector2) -> bool: return o.distance_squared_to(p) < 9.0):
			continue
		var sky: Vector2 = view._climate_at(p.x, p.y)
		if rng.randf() < maxf(smoothstep(0.35, 0.6, sky.x) * 0.86, smoothstep(0.35, 0.6, sky.y) * 0.95):
			continue
		var land: Color = view._tint_at(p.x, p.y)
		var tall: float = 0.11
		var color := Color("8b7f48")
		if land.r > 0.3:
			var kind: Array = view._fields.crop_at(p)
			color = (kind[0] as Color).lerp(Color("a08a4a"), 0.6)
			tall = kind[1]
		if tall <= 0.0:
			continue
		color = (color * rng.randf_range(0.72, 1.12)).srgb_to_linear()
		var turn: float = rng.randf() * TAU
		var wide: float = rng.randf_range(0.8, 1.3)
		tall *= rng.randf_range(0.6, 1.25)
		var c: float = cos(turn) * wide
		var s: float = sin(turn) * wide
		out.append_array([c, 0.0, s, p.x, 0.0, tall, 0.0, y - 0.01, -s, 0.0, c, p.y, color.r, color.g, color.b, 1.0])
	return out


func _show(buffer: PackedFloat32Array) -> MultiMeshInstance3D:
	if buffer.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = blades()
	mm.instance_count = buffer.size() / 16
	mm.buffer = buffer
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


## Seven blades, one unit tall.
static func blades() -> ArrayMesh:
	if _tuft != null:
		return _tuft
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(7):
		var a: float = i * 2.4
		var foot := Vector3(cos(a), 0.0, sin(a)) * 0.022 * float(i)
		var side := Vector3(-sin(a * 1.7), 0.0, cos(a * 1.7)) * 0.014
		var tip: Vector3 = foot * 1.7 + Vector3(0.0, 0.7 + 0.3 * absf(sin(i * 1.9)), 0.0)
		for v in [foot - side, tip, foot + side]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = BLADES
	st.set_material(mat)
	_tuft = st.commit()
	return _tuft


const BLADES: String = """
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
varying float up;
void vertex() {
	up = VERTEX.y;
	vec3 o = MODEL_MATRIX[3].xyz;
	VERTEX.x += (sin(TIME * 1.7 + o.x * 0.9 + o.z * 0.6) + 0.5 * sin(TIME * 3.9 + o.z * 3.0)) * 0.03 * up;
	NORMAL = vec3(0.0, 1.0, 0.0);
}
void fragment() {
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ALBEDO = COLOR.rgb * mix(0.45, 1.05, up);
	ROUGHNESS = 1.0;
}
"""
