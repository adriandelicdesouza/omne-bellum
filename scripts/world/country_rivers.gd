class_name CountryRivers
extends RefCounted
## The rivers of the generated country (HexWorld river_mask), drawn. They run round the outside of a
## hexagon, never through the base in its middle, and cut their own valleys. Only the picture is made here.

const CELL: float = 12.0
const RING: float = 47.5 ## How far from the middle of a hexagon a river keeps.
const OFF_ROAD: float = 18.0 ## How far from the road it crosses into the next one.
const STEP: float = 1.5
const LOWEST: float = 0.12

var lines: Array = [] ## [places with the water's height as y, half widths]

var _near: Dictionary = {} # cell -> [Vector4(x, z, water's height, half width)]
var _r: float


## `height` gives the land before any river cut into it.
func trace(world: HexWorld, hex_r: float, noise: FastNoiseLite, height: Callable) -> void:
	_r = hex_r
	var been: Dictionary = {}
	for spring in world.ordered_coords:
		if int(world.get_region(spring)["river_mask"]) == 0 or world.get_region(spring)["is_water"] or not _from(world, spring).is_empty():
			continue
		var course := PackedVector2Array()
		var c: Vector2i = spring
		var joins: bool = false
		while true:
			var reg: Dictionary = world.get_region(c)
			var middle: Vector2 = HexMath.to_world_2d(c, _r)
			var out: int = -1 if reg["is_water"] else int(reg["river_flow_out_dir"])
			var last: Vector2 = _gate(c, c + HexMath.DIRS[out]) if out >= 0 else _way_out(world, c, middle)
			var first: Vector2 = middle + Vector2.from_angle((last - middle).angle() + 2.3) * (RING - 3.0) if course.is_empty() else course[-1]
			course.append_array(_run(middle, first, last, reg["is_water"], noise))
			joins = been.has(c)
			been[c] = true
			if joins or out < 0 or not world.has_hex(c + HexMath.DIRS[out]):
				break
			c += HexMath.DIRS[out]
		for _pass in range(14): # no corners where it goes from one hexagon into the next
			var was: PackedVector2Array = course.duplicate()
			for i in range(1, course.size() - 1):
				course[i] = was[i] * 0.5 + (was[i - 1] + was[i + 1]) * 0.25
		_settle(course, joins, height)


## Gives a course its water: downhill all the way, wider as it goes, and into the river it meets.
func _settle(course: PackedVector2Array, joins: bool, height: Callable) -> void:
	var pts := PackedVector3Array()
	var halves := PackedFloat32Array()
	var level: float = 1000.0
	var half: float = 0.75
	var low: float = LOWEST
	if joins:
		for i in range(course.size()):
			var met: Array = _closest(course[i].x, course[i].y)
			if not met.is_empty() and met[0] < -met[1].w * 0.5:
				course = course.slice(0, i + 1)
				low = met[1].z
				break
	for p in course:
		level = maxf(low, minf(level, float(height.call(p.x, p.y)) - 0.35))
		half = minf(2.7, half + 0.007)
		pts.append(Vector3(p.x, level, p.y))
		halves.append(half)
	for i in range(pts.size()): # the last stretch comes down to the river it joins
		pts[i].y = lerpf(pts[i].y, minf(pts[i].y, low), smoothstep(float(pts.size() - 14), float(pts.size() - 2), float(i))) if joins else pts[i].y
	lines.append([pts, halves])
	_note(lines[-1])


## The land at a point once the river has cut its bed and banks.
func carve(x: float, z: float, y: float) -> float:
	var at: Array = _closest(x, z)
	if at.is_empty():
		return y
	var level: float = at[1].z
	var out: float = at[0]
	if out < 0.0:
		return level - 0.9 * minf(1.0, -out / at[1].w * 1.6) - 0.1
	y = maxf(y, level + 0.3 - maxf(0.0, out - 1.6) * 0.5) if out > 0.5 else level + 0.1 # no water above its banks
	return minf(y, level + 0.1 + out * 0.45 + out * out * 0.13)


## Distance from a point to the nearest water's edge, below 0 in the water. INF when there is none about.
func beside(x: float, z: float) -> float:
	var at: Array = _closest(x, z)
	return INF if at.is_empty() else at[0]


## The height of the water nearest to a point.
func level_at(x: float, z: float) -> float:
	var at: Array = _closest(x, z)
	return -INF if at.is_empty() else at[1].z


func water() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for line in lines:
		var pts: PackedVector3Array = line[0]
		var gone: float = 0.0
		for i in range(pts.size() - 1):
			var far: float = gone + pts[i].distance_to(pts[i + 1])
			var quad: Array = []
			for k in [i, i + 1]:
				var dir: Vector3 = pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]
				var side: Vector3 = Vector3(-dir.z, 0.0, dir.x).normalized() * (line[1][k] + 0.35)
				for s in [-1.0, 1.0]:
					quad.append([pts[k] + side * s, Vector2(s, gone if k == i else far)])
			for k in [0, 2, 1, 1, 2, 3]:
				st.set_normal(Vector3.UP)
				st.set_uv(quad[k][1])
				st.add_vertex(quad[k][0])
			gone = far
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = WATER
	var grain := NoiseTexture2D.new()
	grain.noise = FastNoiseLite.new()
	grain.noise.frequency = 0.03
	grain.seamless = true
	grain.generate_mipmaps = true
	mat.set_shader_parameter("grain", grain)
	st.set_material(mat)
	return st.commit()


## Lifts a road over every river it meets and builds the bridge there. Gives the road back.
func bridge(k: PaintKit, road: PackedVector3Array, ground: Callable) -> PackedVector3Array:
	var i: int = 0
	while i < road.size():
		if beside(road[i].x, road[i].z) > 0.35:
			i += 1
			continue
		var a: int = i
		while i < road.size() and beside(road[i].x, road[i].z) <= 0.35:
			i += 1
		var b: int = i
		if a < 3 or b > road.size() - 4 or level_at(road[a].x, road[a].z) < LOWEST + 0.02:
			continue # the mouth of a river, where the sea begins
		a -= 2
		b += 1
		var deck: float = maxf(level_at(road[a + 2].x, road[a + 2].z) + 0.75, maxf(road[a].y, road[b].y) - 0.5)
		for j in range(a, b + 1):
			var t: float = float(j - a) / float(b - a)
			road[j].y = maxf(lerpf(road[a].y, road[b].y, t), deck)
		_span(k, road.slice(a, b + 1), ground)
	return road


func _span(k: PaintKit, line: PackedVector3Array, ground: Callable) -> void:
	var stone := Color("767063")
	var edges: Array = []
	for i in range(line.size()):
		var dir: Vector3 = line[mini(i + 1, line.size() - 1)] - line[maxi(i - 1, 0)]
		edges.append(Vector3(-dir.z, 0.0, dir.x).normalized())
	for i in range(line.size() - 1):
		var p: Vector3 = line[i] + Vector3(0.0, 0.03, 0.0)
		var q: Vector3 = line[i + 1] + Vector3(0.0, 0.03, 0.0)
		k.quad(p - edges[i], p + edges[i], q + edges[i + 1], q - edges[i + 1], Color("575143"), PaintKit.EARTH)
		for s in [-1.0, 1.0]:
			var walls: Array = []
			for w in [[p, edges[i]], [q, edges[i + 1]]]:
				var inner: Vector3 = w[0] + w[1] * s
				var outer: Vector3 = w[0] + w[1] * s * 1.18
				walls.append([inner, inner + Vector3(0.0, 0.26, 0.0), outer + Vector3(0.0, 0.26, 0.0), outer - Vector3(0.0, 0.4, 0.0)])
			for f in range(3):
				var ring: Array = [walls[0][f], walls[1][f], walls[1][f + 1], walls[0][f + 1]]
				if s > 0.0:
					ring.reverse()
				k.quad(ring[0], ring[1], ring[2], ring[3], stone, PaintKit.STONE)
	for i in range(1, line.size() - 1, 2): # piers
		var foot: float = minf(ground.call(line[i].x, line[i].z), line[i].y) - 0.4
		var turn: float = atan2(edges[i].x, edges[i].z)
		k.box(line[i].x, foot, line[i].z, 0.5, line[i].y - foot, 2.1, stone, PaintKit.STONE, {"ry": turn})


func _from(world: HexWorld, c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d in range(6):
		var n: Vector2i = c + HexMath.DIRS[d]
		if (int(world.get_region(c)["river_mask"]) & (1 << d)) != 0 and world.has_hex(n) and int(world.get_region(n)["river_flow_out_dir"]) == HexMath.opposite_dir(d):
			out.append(n)
	return out


## Where a river goes from one hexagon into another, the same place seen from both.
func _gate(a: Vector2i, b: Vector2i) -> Vector2:
	var p: Vector2 = HexMath.to_world_2d(a if a < b else b, _r)
	var q: Vector2 = HexMath.to_world_2d(b if a < b else a, _r)
	var side: float = 1.0 if hash([mini(a.x, b.x), maxi(a.x, b.x), mini(a.y, b.y), maxi(a.y, b.y)]) % 2 == 0 else -1.0
	return (p + q) * 0.5 + (q - p).orthogonal().normalized() * OFF_ROAD * side


## The last hexagon of a river: on into the sea.
func _way_out(world: HexWorld, c: Vector2i, middle: Vector2) -> Vector2:
	if world.get_region(c)["is_water"]:
		return middle
	for d in range(6):
		var n: Vector2i = c + HexMath.DIRS[d]
		if not world.has_hex(n) or world.get_region(n)["is_water"]:
			return middle + HexMath.to_world_2d(HexMath.DIRS[d], _r) * 0.8
	return middle + Vector2(0.0, RING)


func _run(middle: Vector2, from: Vector2, to: Vector2, sea: bool, noise: FastNoiseLite) -> PackedVector2Array:
	var a: Vector2 = from - middle
	var b: Vector2 = to - middle
	var sweep: float = 0.0 if sea else angle_difference(a.angle(), b.angle())
	var many: int = maxi(6, ceili((absf(sweep) * RING + absf(a.length() - b.length())) / STEP))
	var out := PackedVector2Array()
	for i in range(many + 1):
		var t: float = float(i) / many
		var p: Vector2 = from.lerp(to, t)
		if not sea:
			var bow: float = minf(1.0, sin(t * PI) * minf(1.6, absf(sweep) * 1.3))
			p = middle + Vector2.from_angle(a.angle() + sweep * t) * lerpf(lerpf(a.length(), b.length(), t), RING, bow)
			p += (p - middle).normalized() * (noise.get_noise_2d(p.x * 4.0, p.y * 4.0) * 7.0 + sin(sweep * t * 13.0) * 1.5) * bow
		out.append(p)
	return out


func _note(line: Array) -> void:
	for i in range(line[0].size()):
		var p: Vector3 = line[0][i]
		var mark := Vector4(p.x, p.z, p.y, line[1][i])
		var here := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				(_near.get_or_add(here + Vector2i(dx, dz), []) as Array).append(mark)


## [distance to the water's edge, the place in the river] or nothing.
func _closest(x: float, z: float) -> Array:
	var best: float = INF
	var at := Vector4()
	for m: Vector4 in _near.get(Vector2i(floori(x / CELL), floori(z / CELL)), []):
		var d: float = sqrt((m.x - x) * (m.x - x) + (m.y - z) * (m.y - z)) - m.w
		if d < best:
			best = d
			at = m
	return [] if best == INF else [best, at]


const WATER: String = """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
void fragment() {
	float a = texture(grain, vec2(UV.x * 0.12, UV.y * 0.03 - TIME * 0.022)).r;
	float b = texture(grain, vec2(UV.x * 0.2 + 0.4, UV.y * 0.055 - TIME * 0.035)).r;
	float near_bank = smoothstep(0.55, 1.0, abs(UV.x));
	vec3 deep = vec3(0.030, 0.050, 0.046), shoal = vec3(0.105, 0.105, 0.072);
	ALBEDO = mix(deep, shoal, near_bank * 0.8) + vec3(0.10) * smoothstep(0.62, 0.78, a * 0.5 + b * 0.5 + near_bank * 0.08);
	NORMAL = normalize(NORMAL + 0.22 * vec3(a - 0.5, 0.0, b - 0.5));
	ROUGHNESS = 0.14;
	SPECULAR = 0.5;
	ALPHA = mix(0.93, 0.6, near_bank);
}
"""
