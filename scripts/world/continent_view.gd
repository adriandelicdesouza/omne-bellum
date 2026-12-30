class_name ContinentView
extends Node3D
## The whole country as a model you look down on: land, woods, fields, roads and villages, with the
## bases, trucks, men and fighting of CountryWar standing on it. It draws records and decides nothing.
## The other side is drawn only as far as `viewer` has been told about it (D12).

const HEX_R: float = 60.0 ## Size of a hexagon in this model, whatever it measures in the world.
const SCALE: float = 0.24 ## Metres in a base to model units. Bases are drawn larger than the country round them.
const VEHICLE_SCALE: float = 0.34
const CELL: float = 15.0 ## Size of a field.
const HASH_SIZE: int = 64
const SIDE_COLORS: Array[Color] = [Color(0.27, 0.45, 0.62), Color(0.66, 0.27, 0.2)] ## the player, the enemy
const SIDE_MATS: Array[String] = ["armor_olive", "armor_feldgrau"]
## terrain -> [height, roughness of the ground, fields, wood, rock, marsh]
const GROUND: Dictionary = {
	"plains": [1.6, 1.2, 1.0, 0.05, 0.0, 0.0], "coast": [1.2, 0.9, 0.8, 0.06, 0.0, 0.1],
	"forest": [2.4, 2.2, 0.25, 0.85, 0.0, 0.0], "hills": [5.0, 6.0, 0.55, 0.3, 0.15, 0.0],
	"pass": [6.0, 7.0, 0.15, 0.35, 0.5, 0.0], "mountain": [11.0, 13.0, 0.0, 0.3, 1.0, 0.0],
	"marsh": [0.7, 0.5, 0.2, 0.15, 0.0, 0.9], "ocean": [-5.0, 0.6, 0.0, 0.0, 0.0, 0.0],
}

var war: CountryWar
var viewer: String = "west"

var _ground: Dictionary = {} # coord -> [height, roughness, fields, wood, rock, marsh, centre]
var _origin: Vector2
var _step: float = 2.0
var _w: int = 0
var _h: int = 0
var _heights: Array[PackedFloat32Array] = []
var _tints: Array[PackedColorArray] = []
var _noise := FastNoiseLite.new()
var _hash: Image
var _roads: Dictionary = {} # "a|b" with a before b -> PackedVector3Array from a to b
var _trees_by_hex: Dictionary = {}
var _base_nodes: Dictionary = {} # structure id -> [signature, Node3D]
var _known_nodes: Dictionary = {} # coord -> Node3D for bases of the other side
var _movers: Dictionary = {} # id -> Node3D
var _paths: Dictionary = {} # id -> PackedVector3Array
var _men: MultiMeshInstance3D
var _land: Array[MeshInstance3D] = []
var _plants: Array[MultiMeshInstance3D] = []
var _broad: Array[Mesh] = [] ## The full tree, and a light one for weak graphics.
var daylight: float = 1.0: ## Smoke has no light of its own to go by, so it is told.
	set(v):
		daylight = v
		var tone: float = lerpf(0.3, 1.0, v)
		_smoke_mat.albedo_color = Color(tone, tone, tone * lerpf(1.2, 1.0, v))
var _smoke_mat := StandardMaterial3D.new()
var _land_mat: ShaderMaterial
var _ghost: Node3D
var _ghost_sig: String = ""
var _arrows: MeshInstance3D
var _smoke: Dictionary = {} # battle key -> Node3D
var _slow: float = 0.0
var _flash: float = 0.0
var _border_sig: String = ""


func build(p_war: CountryWar, p_viewer: String) -> void:
	war = p_war
	viewer = p_viewer
	_noise.seed = war.world.world_seed
	_noise.frequency = 0.011
	_noise.fractal_octaves = 4
	_make_hash()
	_read_regions()
	_build_land()
	_build_sea()
	_build_roads()
	_build_plants()
	_build_villages()
	_men = MultiMeshInstance3D.new()
	add_child(_men)
	_arrows = MeshInstance3D.new()
	add_child(_arrows)
	refresh()


# ------------------------------------------------------------------ places

func centre_of(coord: Vector2i) -> Vector3:
	var p: Vector2 = HexMath.to_world_2d(coord, HEX_R)
	return Vector3(p.x, ground(p.x, p.y), p.y)


func hex_at(p: Vector3) -> Vector2i:
	return HexMath.from_world_2d(Vector2(p.x, p.z), HEX_R)


## Height of the land as it is drawn.
func ground(x: float, z: float) -> float:
	var fx: float = clampf((x - _origin.x) / _step, 0.0, float(_w) - 1.001)
	var fz: float = clampf((z - _origin.y) / _step, 0.0, float(_h) - 1.001)
	var ix: int = int(fx)
	var iz: int = int(fz)
	var a: PackedFloat32Array = _heights[iz]
	var b: PackedFloat32Array = _heights[iz + 1]
	return lerpf(lerpf(a[ix], a[ix + 1], fx - ix), lerpf(b[ix], b[ix + 1], fx - ix), fz - iz)


## Where a ray from the camera meets the land. INF when it misses.
func pick(from: Vector3, dir: Vector3) -> Vector3:
	var p: Vector3 = from
	for _i in range(400):
		var above: float = p.y - maxf(0.0, ground(p.x, p.z))
		if above < 0.15:
			return p
		p += dir * maxf(0.2, above * 0.6)
		if p.distance_squared_to(from) > 4.0e6:
			break
	return Vector3.INF


func structure_pos(s: Dictionary) -> Vector3:
	var c: Vector2 = HexMath.to_world_2d(s["hex_coord"], HEX_R)
	var at: Vector3 = s["pos"]
	if BaseCatalog.is_linear(s["def_id"]) and s["end_pos"] != Vector3.ZERO:
		at = (at + s["end_pos"]) * 0.5
	var x: float = c.x + at.x * SCALE
	var z: float = c.y + at.z * SCALE
	return Vector3(x, ground(x, z), z)


## The building of the viewer's own side nearest to a point, or nothing.
func structure_at(p: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var nearest: float = 3.2
	for s in war.buildings(hex_at(p), "", false):
		var d: float = structure_pos(s).distance_to(p)
		if s["faction"] == viewer and d < nearest:
			nearest = d
			best = s
	return best


func size() -> float:
	return HEX_R * 1.75 * float(war.world.radius + 1)


# ------------------------------------------------------------------ land

func _make_hash() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = war.world.world_seed
	_hash = Image.create(HASH_SIZE, HASH_SIZE, false, Image.FORMAT_RGBA8)
	for y in range(HASH_SIZE):
		for x in range(HASH_SIZE):
			_hash.set_pixel(x, y, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))


func _read_regions() -> void:
	for coord in war.world.ordered_coords:
		var reg: Dictionary = war.world.get_region(coord)
		var g: Array = (GROUND.get("ocean" if reg["is_water"] else reg["terrain"], GROUND["plains"]) as Array).duplicate()
		g.append(HexMath.to_world_2d(coord, HEX_R))
		_ground[coord] = g


## [height, fields, wood, rock, marsh] of the land before the mesh is made, blended over the hexagons around.
func _shape_at(x: float, z: float) -> Array:
	var warp := Vector2(_noise.get_noise_2d(x * 2.0, z * 2.0), _noise.get_noise_2d(z * 2.0 + 700.0, x * 2.0)) * 26.0
	var at := Vector2(x, z)
	var coord: Vector2i = HexMath.from_world_2d(at + warp, HEX_R)
	var sum: float = 0.0
	var v: Array = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var near: Array[Vector2i] = [coord]
	near.append_array(HexMath.neighbors(coord))
	for c in near:
		var g: Array = _ground.get(c, [])
		var centre: Vector2 = g[6] if not g.is_empty() else HexMath.to_world_2d(c, HEX_R)
		var w: float = pow(maxf(0.0, 1.0 - centre.distance_to(at + warp) / (HEX_R * 1.75)), 3.0)
		if g.is_empty():
			g = GROUND["ocean"]
		for i in range(6):
			v[i] += float(g[i]) * w
		sum += w
	for i in range(6):
		v[i] /= maxf(0.0001, sum)
	var n: float = _noise.get_noise_2d(x, z)
	var ridge: float = 1.0 - absf(_noise.get_noise_2d(x * 1.7 + 90.0, z * 1.7)) * 2.0
	var y: float = v[0] + n * v[1] * 1.3 + maxf(0.0, ridge) * maxf(0.0, v[1] - 4.0) * 0.9
	# A base needs level ground.
	var home: Vector2i = HexMath.from_world_2d(at, HEX_R)
	var own: Array = _ground.get(home, [])
	if not own.is_empty() and own[0] > 0.0:
		var level: float = maxf(1.0, float(own[0]) + _noise.get_noise_2d(own[6].x, own[6].y) * float(own[1]))
		var rough: bool = float(own[1]) > 8.0
		var t: float = smoothstep(46.0 if rough else 36.0, 15.0 if rough else 21.0, at.distance_to(own[6]) + n * 12.0)
		y = lerpf(y, level, t)
		v[3] *= 1.0 - t
		v[4] *= 1.0 - t
	return [y, v[2], v[3], v[4], v[5]]


func _build_land() -> void:
	var edge: float = size() + 60.0
	_step = maxf(2.0, edge * 2.0 / 460.0)
	_w = int(edge * 2.0 / _step) + 1
	_h = _w
	_origin = Vector2(-edge, -edge)
	_heights.resize(_h)
	_tints.resize(_h)
	# Rows are worked out side by side; each task writes only its own.
	var rows: Array = []
	rows.resize(_h)
	var task: int = WorkerThreadPool.add_group_task(func(iz: int) -> void:
		var hs := PackedFloat32Array()
		var cs := PackedColorArray()
		hs.resize(_w)
		cs.resize(_w)
		for ix in range(_w):
			var s: Array = _shape_at(_origin.x + ix * _step, _origin.y + iz * _step)
			hs[ix] = s[0]
			cs[ix] = Color(clampf(s[1], 0.0, 1.0), clampf(s[2], 0.0, 1.0), clampf(s[3], 0.0, 1.0), clampf(s[4], 0.0, 1.0))
		rows[iz] = [hs, cs], _h)
	WorkerThreadPool.wait_for_group_task_completion(task)
	for iz in range(_h):
		_heights[iz] = rows[iz][0]
		_tints[iz] = rows[iz][1]
	var mat := ShaderMaterial.new()
	_land_mat = mat
	mat.shader = Shader.new()
	mat.shader.code = LAND_SHADER
	mat.set_shader_parameter("hex_r", HEX_R)
	mat.set_shader_parameter("ours", SIDE_COLORS[0])
	mat.set_shader_parameter("theirs", SIDE_COLORS[1])
	mat.set_shader_parameter("cells", ImageTexture.create_from_image(_hash))
	mat.set_shader_parameter("cell_size", CELL)
	var grain := NoiseTexture2D.new()
	grain.noise = FastNoiseLite.new()
	grain.noise.frequency = 0.03
	grain.seamless = true
	grain.generate_mipmaps = true
	mat.set_shader_parameter("grain", grain)
	# Pieces, so what is out of sight is not drawn.
	var piece: int = 58
	for z0 in range(0, _h - 1, piece):
		for x0 in range(0, _w - 1, piece):
			var mi := MeshInstance3D.new()
			mi.mesh = _land_piece(x0, z0, mini(piece, _w - 1 - x0), mini(piece, _h - 1 - z0))
			mi.material_override = mat
			add_child(mi)
			_land.append(mi)


func _land_piece(x0: int, z0: int, nx: int, nz: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for iz in range(z0, z0 + nz + 1):
		var row: PackedFloat32Array = _heights[iz]
		var up: PackedFloat32Array = _heights[maxi(0, iz - 1)]
		var down: PackedFloat32Array = _heights[mini(_h - 1, iz + 1)]
		for ix in range(x0, x0 + nx + 1):
			verts.append(Vector3(_origin.x + ix * _step, row[ix], _origin.y + iz * _step))
			norms.append(Vector3(row[maxi(0, ix - 1)] - row[mini(_w - 1, ix + 1)], 2.0 * _step, up[ix] - down[ix]).normalized())
			cols.append(_tints[iz][ix])
	for iz in range(nz):
		for ix in range(nx):
			var a: int = iz * (nx + 1) + ix
			var b: int = a + nx + 1
			idx.append_array([a, a + 1, b, a + 1, b + 1, b])
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


func _build_sea() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * (size() + 60.0) * 8.0
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = SEA_SHADER
	var waves := NoiseTexture2D.new()
	waves.noise = FastNoiseLite.new()
	waves.noise.frequency = 0.02
	waves.seamless = true
	waves.as_normal_map = true
	waves.generate_mipmaps = true
	mat.set_shader_parameter("waves", waves)
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = mat
	add_child(mi)


func _build_roads() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for a in war.world.ordered_coords:
		for d in range(3):
			var b: Vector2i = HexMath.neighbor(a, d)
			if not war.world.has_hex(b) or war.world.get_region(a)["is_water"] or war.world.get_region(b)["is_water"]:
				continue
			var line: PackedVector3Array = _make_way(a, b)
			_roads[_pair(a, b)] = line
			if war.world.has_road_between(a, b):
				_ribbon(st, line, 0.75, 0.14, Color.WHITE)
	var mesh: ArrayMesh = st.commit()
	if mesh.get_surface_count() == 0:
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.47, 0.41, 0.31)
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _pair(a: Vector2i, b: Vector2i) -> String:
	return "%s|%s" % ([a, b] if a < b else [b, a])


## A gently winding way between two centres, always listed from the smaller coordinate to the larger.
func _make_way(p: Vector2i, q: Vector2i) -> PackedVector3Array:
	var a: Vector2 = HexMath.to_world_2d(p if p < q else q, HEX_R)
	var b: Vector2 = HexMath.to_world_2d(q if p < q else p, HEX_R)
	var side: Vector2 = (b - a).orthogonal().normalized()
	var bend: float = _noise.get_noise_2d((a.x + b.x) * 3.0, (a.y + b.y) * 3.0) * 26.0
	var out := PackedVector3Array()
	for i in range(81):
		var t: float = float(i) / 80.0
		var at: Vector2 = a.lerp(b, t) + side * (sin(t * PI) * bend + sin(t * TAU * 2.0) * 1.6 * sin(t * PI))
		out.append(Vector3(at.x, ground(at.x, at.y), at.y))
	return out


func _ribbon(st: SurfaceTool, line: PackedVector3Array, half: float, lift: float, color: Color) -> void:
	for i in range(line.size() - 1):
		if ground(line[i].x, line[i].z) < 0.2 and ground(line[i + 1].x, line[i + 1].z) < 0.2:
			continue # not over open water
		var quad: Array[Vector3] = []
		for k in [i, i + 1]:
			var dir: Vector3 = line[mini(k + 1, line.size() - 1)] - line[maxi(k - 1, 0)]
			var side: Vector3 = Vector3(-dir.z, 0.0, dir.x).normalized() * half
			for s in [-1.0, 1.0]:
				var p: Vector3 = line[k] + side * s
				p.y = maxf(0.05, ground(p.x, p.z)) + lift
				quad.append(p)
		for k in [0, 2, 1, 1, 2, 3]:
			st.set_color(color)
			st.set_normal(Vector3.UP)
			st.add_vertex(quad[k])


# ------------------------------------------------------------------ plants and villages

## The same fields the shader draws: how close a point is to a hedge (0 is on it).
func _hedge(x: float, z: float) -> float:
	var p := Vector2(x, z) / CELL
	var cell := Vector2i(p.floor())
	var first: float = 9.0
	var second: float = 9.0
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var c := cell + Vector2i(dx, dz)
			var h: Color = _hash.get_pixel(posmod(c.x, HASH_SIZE), posmod(c.y, HASH_SIZE))
			var d: float = (Vector2(c) + Vector2(h.r, h.g) * 0.8 + Vector2(0.1, 0.1)).distance_to(p)
			if d < first:
				second = first
				first = d
			elif d < second:
				second = d
	return second - first


func _near_road(p: Vector3, coord: Vector2i, gap: float) -> bool:
	for n in HexMath.neighbors(coord):
		if war.world.has_hex(n) and war.world.has_road_between(coord, n):
			var line: PackedVector3Array = _roads.get(_pair(coord, n), PackedVector3Array())
			for i in range(0, line.size(), 2):
				if absf(line[i].x - p.x) < gap and absf(line[i].z - p.z) < gap:
					return true
	return false


func _build_plants() -> void:
	var land: Array[Vector2i] = []
	for coord in war.world.ordered_coords:
		if not war.world.get_region(coord)["is_water"]:
			land.append(coord)
	var found: Array = []
	found.resize(land.size())
	var task: int = WorkerThreadPool.add_group_task(func(i: int) -> void: found[i] = _plants_in(land[i]), land.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	_broad = [_broadleaf(false), _broadleaf(true)]
	var kinds: Array[Mesh] = [_broad[0], _conifer()]
	for i in range(land.size()):
		for k in range(2):
			var spots: Array = found[i][k]
			if spots.is_empty():
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = kinds[k]
			mm.instance_count = spots.size()
			for j in range(spots.size()):
				mm.set_instance_transform(j, spots[j])
				var shade: float = 0.75 + 0.4 * fposmod(spots[j].origin.x * 7.31 + spots[j].origin.z * 3.17, 1.0)
				mm.set_instance_color(j, Color(shade, shade, shade * 0.95))
			var node := MultiMeshInstance3D.new()
			node.multimesh = mm
			add_child(node)
			_plants.append(node)


## Leaves out what costs most on weak graphics: the shadows of the hills, and on low some of the trees.
func set_detail(look: Dictionary) -> void:
	var full: bool = look["ssao"]
	for mi in _land:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if full else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for node in _plants:
		if _broad.has(node.multimesh.mesh):
			node.multimesh.mesh = _broad[0 if full else 1]
		node.multimesh.visible_instance_count = -1 if look["grass"] >= 0.5 else node.multimesh.instance_count / 2


func _plants_in(coord: Vector2i) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(coord) ^ war.world.world_seed
	var out: Array = [[], []]
	var c: Vector2 = HexMath.to_world_2d(coord, HEX_R)
	var gap: float = 2.2
	for iz in range(int(-HEX_R / gap), int(HEX_R / gap) + 1):
		for ix in range(int(-HEX_R / gap), int(HEX_R / gap) + 1):
			var x: float = c.x + (float(ix) + rng.randf()) * gap
			var z: float = c.y + (float(iz) + rng.randf()) * gap
			if HexMath.from_world_2d(Vector2(x, z), HEX_R) != coord:
				continue
			var y: float = ground(x, z)
			if y < 0.45 or y > 23.0:
				continue
			var tint: Color = _tints[clampi(int((z - _origin.y) / _step), 0, _h - 1)][clampi(int((x - _origin.x) / _step), 0, _w - 1)]
			var wood: float = tint.g * (0.55 + 1.1 * _noise.get_noise_2d(x * 3.0, z * 3.0))
			var centre: float = c.distance_to(Vector2(x, z))
			if centre < 26.0:
				wood *= 0.05
			var grows: bool = rng.randf() < wood * 2.4
			if not grows and tint.r > 0.15 and centre > 21.0:
				grows = _hedge(x, z) < 0.13 and rng.randf() < 0.8 * tint.r
			if not grows or centre < 20.0 or _near_road(Vector3(x, y, z), coord, 1.7):
				continue
			var kind: int = 1 if y > 9.0 or rng.randf() < tint.b + 0.12 * tint.g else 0
			var tall: float = rng.randf_range(0.75, 1.35)
			out[kind].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(tall, tall * rng.randf_range(0.85, 1.2), tall)), Vector3(x, y - 0.1, z)))
	for spots in out: # every other tree first, so half of them still covers the whole tile
		var first: Array = []
		var second: Array = []
		for i in range(spots.size()):
			(first if i % 2 == 0 else second).append(spots[i])
		spots.assign(first + second)
	return out


func _broadleaf(light: bool) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if light:
		_blob(st, Vector3(0.0, 1.4, 0.0), Vector3(1.05, 1.05, 1.05), Color(0.19, 0.29, 0.10), 5, 5, 2)
		_blob(st, Vector3(0.5, 1.05, 0.2), Vector3(0.7, 0.65, 0.7), Color(0.17, 0.26, 0.09), 9, 5, 2)
		return _painted(st)
	_blob(st, Vector3(0.0, 0.45, 0.0), Vector3(0.14, 0.6, 0.14), Color(0.24, 0.18, 0.12), 1)
	_blob(st, Vector3(0.0, 1.55, 0.0), Vector3(0.95, 0.85, 0.95), Color(0.19, 0.29, 0.10), 5)
	_blob(st, Vector3(0.55, 1.25, 0.25), Vector3(0.62, 0.55, 0.62), Color(0.16, 0.25, 0.09), 9)
	_blob(st, Vector3(-0.45, 1.3, -0.35), Vector3(0.66, 0.6, 0.66), Color(0.22, 0.32, 0.11), 14)
	return _painted(st)


func _conifer() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tier in range(3):
		var r: float = 0.85 - 0.22 * tier
		var y: float = 0.45 + 0.75 * tier
		for i in range(7):
			var a: float = TAU * i / 7.0
			var b: float = TAU * (i + 1) / 7.0
			var pa := Vector3(cos(a) * r, y, sin(a) * r)
			var pb := Vector3(cos(b) * r, y, sin(b) * r)
			var top := Vector3(0.0, y + 1.25, 0.0)
			var n: Vector3 = (pb - top).cross(pa - top).normalized()
			for p in [pa, pb, top]:
				st.set_color(Color(0.09, 0.17, 0.09) * (1.0 + 0.25 * tier))
				st.set_normal(n if n.y > 0.0 else -n)
				st.add_vertex(p)
	return _painted(st)


## A lumpy ball.
func _blob(st: SurfaceTool, at: Vector3, r: Vector3, color: Color, salt: int, sides: int = 7, rings: int = 4) -> void:
	var ball := SphereMesh.new()
	ball.radial_segments = sides
	ball.rings = rings
	ball.radius = 1.0
	ball.height = 2.0
	var arr: Array = ball.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in arr[Mesh.ARRAY_INDEX]:
		var v: Vector3 = verts[i]
		var lump: float = 1.0 + 0.16 * sin(v.x * 5.0 + salt) * cos(v.z * 4.0 + salt * 2.0)
		st.set_color(color * (0.72 + 0.38 * (v.y * 0.5 + 0.5)))
		st.set_normal(v.normalized())
		st.add_vertex(at + v * r * lump)


func _painted(st: SurfaceTool) -> Mesh:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 1.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(mat)
	return st.commit()


func _build_villages() -> void:
	var houses: Array[Transform3D] = []
	var churches: Array[Transform3D] = []
	for coord in war.world.ordered_coords:
		var reg: Dictionary = war.world.get_region(coord)
		if reg["is_water"] or reg["terrain"] == "mountain":
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(coord) + war.world.world_seed
		var many: int = 26 if reg["is_capital"] else (20 if reg["is_victory_town"] else 9)
		var c: Vector3 = centre_of(coord)
		var placed: Array[Vector3] = []
		for _try in range(many * 7):
			if placed.size() >= many:
				break
			var a: float = rng.randf() * TAU
			var far: float = rng.randf_range(21.0, 24.0 + many * 0.42)
			var p := Vector3(c.x + sin(a) * far, 0.0, c.z + cos(a) * far)
			p.y = ground(p.x, p.z)
			if p.y < 0.5 or absf(p.y - c.y) > 3.0 or _near_road(p, coord, 1.9) or placed.any(func(o: Vector3) -> bool: return o.distance_to(p) < 3.1):
				continue
			placed.append(p)
			var turn := Basis(Vector3.UP, roundf(a / (PI / 4.0)) * PI / 4.0 + rng.randf_range(-0.12, 0.12))
			if placed.size() == 1 and many >= 20:
				churches.append(Transform3D(turn, p))
			else:
				houses.append(Transform3D(turn.scaled(Vector3(rng.randf_range(0.85, 1.25), rng.randf_range(0.85, 1.2), rng.randf_range(0.9, 1.5))), p))
	for pair in [[_house(false), houses], [_house(true), churches]]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = pair[0]
		mm.instance_count = pair[1].size()
		for i in range(pair[1].size()):
			mm.set_instance_transform(i, pair[1][i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		add_child(node)


func _house(church: bool) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stone := Color(0.63, 0.57, 0.46)
	var roof := Color(0.36, 0.19, 0.13)
	if church:
		_gabled(st, Vector3.ZERO, Vector3(1.9, 1.7, 3.6), 1.3, stone, Color(0.27, 0.27, 0.29))
		_box(st, Vector3(0.0, 1.9, -2.3), Vector3(1.2, 3.8, 1.2), stone)
		_spire(st, Vector3(0.0, 3.8, -2.3), 0.75, 2.3, Color(0.24, 0.25, 0.28))
	else:
		_gabled(st, Vector3.ZERO, Vector3(1.5, 1.0, 1.9), 0.75, stone, roof)
		_box(st, Vector3(0.45, 1.7, 0.55), Vector3(0.22, 0.7, 0.22), Color(0.4, 0.26, 0.2))
		for z in [-0.45, 0.45]:
			for x in [-0.76, 0.76]:
				_box(st, Vector3(x, 0.55, z), Vector3(0.04, 0.34, 0.26), Color(0.1, 0.1, 0.11))
	return _painted(st)


func _face(st: SurfaceTool, pts: Array, color: Color) -> void:
	var n: Vector3 = (pts[2] - pts[0]).cross(pts[1] - pts[0]).normalized()
	for i in range(1, pts.size() - 1):
		for p in [pts[0], pts[i], pts[i + 1]]:
			st.set_color(color)
			st.set_normal(n)
			st.add_vertex(p)


func _box(st: SurfaceTool, at: Vector3, s: Vector3, color: Color) -> void:
	var h: Vector3 = s * 0.5
	for axis in range(3):
		for side in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = side
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			var v: Vector3 = n.cross(u)
			var pts: Array = []
			for k in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
				pts.append(at + (n + u * k[0] + v * k[1]) * h)
			_face(st, [pts[0], pts[3], pts[2], pts[1]], color)


func _gabled(st: SurfaceTool, at: Vector3, s: Vector3, rise: float, wall: Color, roof: Color) -> void:
	_box(st, at + Vector3(0.0, s.y * 0.5, 0.0), s, wall)
	var x: float = s.x * 0.5
	var z: float = s.z * 0.5
	var o: float = 0.16
	var top: float = s.y + rise
	for e in [-1.0, 1.0]:
		var tri: Array = [at + Vector3(-x, s.y, z * e), at + Vector3(0.0, top, z * e), at + Vector3(x, s.y, z * e)]
		if e < 0.0:
			tri.reverse()
		_face(st, tri, wall * 0.93)
		var low: float = s.y - rise * o / x
		var a: Array = [at + Vector3((x + o) * e, low, -z - o), at + Vector3((x + o) * e, low, z + o), at + Vector3(0.0, top + 0.03, z + o), at + Vector3(0.0, top + 0.03, -z - o)]
		if e > 0.0:
			a.reverse()
		_face(st, a, roof)


func _spire(st: SurfaceTool, at: Vector3, r: float, tall: float, color: Color) -> void:
	for i in range(4):
		var a: float = TAU * (i + 0.5) / 4.0
		var b: float = TAU * (i + 1.5) / 4.0
		_face(st, [at + Vector3(cos(a), 0.0, sin(a)) * r * 1.25, at + Vector3(cos(b), 0.0, sin(b)) * r * 1.25, at + Vector3(0.0, tall, 0.0)], color)


# ------------------------------------------------------------------ the war

func _process(delta: float) -> void:
	if war == null:
		return
	_slow -= delta
	if _slow <= 0.0:
		_slow = 0.4
		refresh()
	_move_things()
	_flash -= delta
	if _flash <= 0.0 and not _smoke.is_empty() and GameState.time_speed > 0.0:
		_flash = randf_range(0.05, 0.25)
		_show_flash(_smoke.values().pick_random())


func refresh() -> void:
	_sync_buildings()
	_sync_known()
	_sync_men()
	_sync_borders()
	_sync_battles()


func side_of(faction: String) -> int:
	return 0 if faction == viewer else 1


func _sync_buildings() -> void:
	var seen: Dictionary = {}
	for coord in war.towns_of(viewer, true):
		for s in war.buildings(coord, "", false):
			var sig: String = "%s|%d|%d" % [s["state"], int(s["tier"]), int(float(s["build_progress"]) * 8.0)]
			seen[s["id"]] = true
			if _base_nodes.has(s["id"]) and _base_nodes[s["id"]][0] == sig:
				continue
			if _base_nodes.has(s["id"]):
				_base_nodes[s["id"]][1].queue_free()
			_base_nodes[s["id"]] = [sig, _stand(s, float(s["build_progress"]))]
	for id in _base_nodes.keys():
		if not seen.has(id):
			_base_nodes[id][1].queue_free()
			_base_nodes.erase(id)


func _stand(s: Dictionary, progress: float) -> Node3D:
	var node: Node3D = BuildingModels.build_structure_node(s["def_id"], maxi(1, int(s["tier"])), s["state"], progress, _length(s["def_id"], s["pos"], s["end_pos"]), SIDE_MATS[side_of(s["faction"])])
	_no_bodies(node)
	node.scale = Vector3.ONE * SCALE
	add_child(node)
	_pose(node, s["def_id"], s["hex_coord"], s["pos"], float(s["yaw_rad"]), s["end_pos"])
	return node


func _length(def_id: String, at: Vector3, end: Vector3) -> float:
	return at.distance_to(end) if end != Vector3.ZERO else (BaseCatalog.get_def(def_id)["footprint_m"] as Vector2).y


## Stands something on the ground. A line leans with the slope from one end to the other.
func _pose(node: Node3D, def_id: String, coord: Vector2i, at: Vector3, yaw: float, end: Vector3) -> void:
	var c: Vector2 = HexMath.to_world_2d(coord, HEX_R)
	if BaseCatalog.is_linear(def_id) and end != Vector3.ZERO:
		var a: Vector3 = _on_ground(c, at)
		var b: Vector3 = _on_ground(c, end)
		node.look_at_from_position((a + b) * 0.5, b)
		node.scale = Vector3.ONE * SCALE
	else:
		node.position = _on_ground(c, at)
		node.rotation.y = yaw


func _on_ground(c: Vector2, at: Vector3) -> Vector3:
	var x: float = c.x + at.x * SCALE
	var z: float = c.y + at.z * SCALE
	return Vector3(x, ground(x, z), z)


## A point on the land as metres from the middle of a base.
func base_metres(p: Vector3, coord: Vector2i) -> Vector3:
	var c: Vector2 = HexMath.to_world_2d(coord, HEX_R)
	return Vector3((p.x - c.x) / SCALE, 0.0, (p.z - c.y) / SCALE)


## Shows where something would stand: green where it may, red where it may not.
func show_ghost(def_id: String, coord: Vector2i, at: Vector3, yaw: float, end: Vector3, fits: bool) -> void:
	var long: float = clampf(_length(def_id, at, end), 1.5, 48.0)
	var sig: String = "%s|%d" % [def_id, int(long * 2.0)]
	if sig != _ghost_sig:
		hide_ghost()
		_ghost_sig = sig
		_ghost = BuildingModels.build_structure_node(def_id, 1, "blueprint", 1.0, long)
		_no_bodies(_ghost)
		_ghost.scale = Vector3.ONE * SCALE
		add_child(_ghost)
	var paint: Material = PBRMaterials.get_mat("blueprint_ghost_valid" if fits else "blueprint_ghost_invalid")
	for mi in _ghost.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = paint
	_pose(_ghost, def_id, coord, at, yaw, end)


func hide_ghost() -> void:
	if _ghost != null:
		_ghost.queue_free()
	_ghost = null
	_ghost_sig = ""


## This model is looked at, not walked in.
func _no_bodies(node: Node) -> void:
	for child in node.get_children():
		if child is CollisionObject3D or child is Light3D or child is Label3D:
			node.remove_child(child)
			child.queue_free()
		else:
			_no_bodies(child)


## A base of the other side stands where it was last reported, as a plain headquarters.
func _sync_known() -> void:
	for coord in war.world.ordered_coords:
		var known: Dictionary = war.world.get_intel_for(viewer, coord)
		var there: bool = known["spotted"] and known["owner"] == war.enemy_of(viewer) and war.town(coord).get("faction", "") != viewer
		if there and not _known_nodes.has(coord):
			var node: Node3D = BuildingModels.build_structure_node("town_hall" if war.world.get_region(coord)["is_capital"] else "fob", 1, "built", 1.0, 6.0, SIDE_MATS[1])
			_no_bodies(node)
			node.scale = Vector3.ONE * SCALE
			add_child(node)
			node.position = centre_of(coord)
			_known_nodes[coord] = node
		elif not there and _known_nodes.has(coord):
			_known_nodes[coord].queue_free()
			_known_nodes.erase(coord)


func _sync_men() -> void:
	var at: Array[Transform3D] = []
	var tint: Array[Color] = []
	for coord in war.world.ordered_coords:
		var side: int = 0
		var men: int = war.men_in(coord, viewer)
		if _known_nodes.has(coord):
			side = 1
			men = int(war.world.get_intel_for(viewer, coord)["force_estimate"])
		var figures: int = mini(48, ceili(float(men) / 2.0)) # one figure for two men
		if figures <= 0:
			continue
		var toward: float = _facing(coord, side)
		var c: Vector3 = centre_of(coord)
		for i in range(figures):
			var a: float = toward + (float(i % 12) - 5.5) * 0.075
			var far: float = 13.0 + 1.25 * float(i / 12)
			var p := Vector3(c.x + sin(a) * far, 0.0, c.z + cos(a) * far)
			p.y = ground(p.x, p.z)
			at.append(Transform3D(Basis(Vector3.UP, a), p))
			tint.append(SIDE_COLORS[side].lerp(Color(0.42, 0.42, 0.34), 0.35))
	for m in war.marches:
		if m["kind"] == "squad" and m["faction"] == viewer and _paths.has(m["id"]):
			for i in range(5):
				var spot: Array = _along(_paths[m["id"]], 1.0 - float(m["left"]) / float(m["total"]) - 0.012 * i)
				at.append(Transform3D(Basis(Vector3.UP, spot[1]), spot[0]))
				tint.append(SIDE_COLORS[0].lerp(Color(0.42, 0.42, 0.34), 0.35))
	if _men.multimesh == null:
		_men.multimesh = MultiMesh.new()
		_men.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		_men.multimesh.use_colors = true
		_men.multimesh.mesh = _figure()
	_men.multimesh.instance_count = at.size()
	for i in range(at.size()):
		_men.multimesh.set_instance_transform(i, at[i])
		_men.multimesh.set_instance_color(i, tint[i])


## The way a garrison looks: at the nearest base of the other side it knows of.
func _facing(coord: Vector2i, side: int) -> float:
	for n in HexMath.neighbors(coord):
		var other: bool = _known_nodes.has(n) if side == 0 else war.town(n).get("faction", "") == viewer
		if other:
			var d: Vector2 = HexMath.to_world_2d(n, 1.0) - HexMath.to_world_2d(coord, 1.0)
			return atan2(d.x, d.y)
	return 0.5


func _figure() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cloth := Color(1.0, 1.0, 1.0)
	_box(st, Vector3(-0.08, 0.16, 0.0), Vector3(0.12, 0.34, 0.14), cloth * 0.7)
	_box(st, Vector3(0.08, 0.16, 0.0), Vector3(0.12, 0.34, 0.14), cloth * 0.7)
	_box(st, Vector3(0.0, 0.48, 0.0), Vector3(0.32, 0.34, 0.2), cloth)
	_box(st, Vector3(0.0, 0.46, -0.15), Vector3(0.24, 0.26, 0.12), cloth * 0.6)
	_box(st, Vector3(0.0, 0.72, 0.01), Vector3(0.14, 0.14, 0.14), Color(0.9, 0.7, 0.55))
	_box(st, Vector3(0.0, 0.81, 0.0), Vector3(0.24, 0.1, 0.26), cloth * 0.65)
	_box(st, Vector3(0.14, 0.5, 0.2), Vector3(0.05, 0.06, 0.62), Color(0.2, 0.15, 0.1))
	return _painted(st)


## Who holds what goes to the land's own shader as a small picture, one dot for each hexagon.
func _sync_borders() -> void:
	var sig: String = ""
	var r: int = war.world.radius + 1
	var img := Image.create(2 * r + 1, 2 * r + 1, false, Image.FORMAT_R8)
	for coord in war.world.ordered_coords:
		var held: int = 0
		if war.town(coord).get("faction", "") == viewer:
			held = 1
		elif _known_nodes.has(coord):
			held = 2
		sig += str(held)
		img.set_pixel(coord.x + r, coord.y + r, Color(held / 4.0, 0.0, 0.0))
	if sig == _border_sig:
		return
	_border_sig = sig
	_land_mat.set_shader_parameter("held", ImageTexture.create_from_image(img))
	_land_mat.set_shader_parameter("reach", r)


func _flat() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


# ------------------------------------------------------------------ things on the road

## Way over the viewer's own bases, as points on the ground.
func _way(from: Vector2i, to: Vector2i, faction: String) -> PackedVector3Array:
	var back: Dictionary = {from: from}
	var queue: Array[Vector2i] = [from]
	while not queue.is_empty() and not back.has(to):
		var at: Vector2i = queue.pop_front()
		for n in HexMath.neighbors(at):
			if not back.has(n) and war.town(n).get("faction", "") == faction:
				back[n] = at
				queue.append(n)
	if not back.has(to):
		return PackedVector3Array([centre_of(from), centre_of(to)])
	var steps: Array[Vector2i] = [to]
	while steps[0] != from:
		steps.push_front(back[steps[0]])
	var out := PackedVector3Array()
	for i in range(steps.size() - 1):
		var line: PackedVector3Array = _roads.get(_pair(steps[i], steps[i + 1]), PackedVector3Array([centre_of(steps[i]), centre_of(steps[i + 1])])).duplicate()
		if not steps[i] < steps[i + 1]:
			line.reverse()
		out.append_array(line)
	return out


## [place, heading] a part of the way along.
func _along(line: PackedVector3Array, part: float) -> Array:
	var f: float = clampf(part, 0.0, 0.9999) * float(line.size() - 1)
	var i: int = int(f)
	var p: Vector3 = line[i].lerp(line[i + 1], f - i)
	p.y = ground(p.x, p.z) + 0.12
	var dir: Vector3 = line[mini(i + 1, line.size() - 1)] - line[i]
	return [p, atan2(dir.x, dir.z)]


func _move_things() -> void:
	var seen: Dictionary = {}
	for c in war.economy.convoys.values():
		if c["faction"] != viewer:
			continue
		var id: String = c["id"]
		if not _paths.has(id):
			_paths[id] = _way(_town_at(c["from_id"]), _town_at(c["to_id"]), viewer)
		seen[id] = true
		_put(id, "logi_truck", _along(_paths[id], float(c["traveled_m"]) / maxf(1.0, float(c["distance_m"]))))
	for m in war.marches:
		if m["faction"] != viewer:
			continue
		if not _paths.has(m["id"]):
			_paths[m["id"]] = _way(m["from"], m["to"], viewer)
		seen[m["id"]] = true
		if m["kind"] == "vehicle":
			_put(m["id"], war.vehicles.get_vehicle(m["id"])["blueprint_id"], _along(_paths[m["id"]], 1.0 - float(m["left"]) / float(m["total"])))
	for coord in war.towns_of(viewer):
		var i: int = 0
		for v in war.vehicles_in(coord, viewer):
			if v["blueprint_id"] == "logi_truck":
				continue
			seen[v["id"]] = true
			var a: float = _facing(coord, 0) + 0.62 + 0.22 * i
			var c: Vector3 = centre_of(coord)
			var p := Vector3(c.x + sin(a) * 18.0, 0.0, c.z + cos(a) * 18.0)
			p.y = ground(p.x, p.z)
			_put(v["id"], v["blueprint_id"], [p, a])
			_paths.erase(v["id"])
			i += 1
	for id in _movers.keys():
		if not seen.has(id):
			_movers[id].queue_free()
			_movers.erase(id)
	for id in _paths.keys():
		if not seen.has(id):
			_paths.erase(id)


func _town_at(depot_id: String) -> Vector2i:
	return HexMath.parse_coord_key(depot_id.trim_prefix(CountryWar.TOWN_PREFIX))


func _put(id: String, blueprint: String, spot: Array) -> void:
	if not _movers.has(id):
		var rig: Node3D = VehicleModels.build_vehicle_rig(blueprint, SIDE_MATS[0])
		_no_bodies(rig)
		rig.scale = Vector3.ONE * VEHICLE_SCALE
		add_child(rig)
		_movers[id] = rig
	_movers[id].position = spot[0]
	_movers[id].rotation.y = float(spot[1]) + PI # the models look along -Z


# ------------------------------------------------------------------ fighting

func _sync_battles() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any: bool = false
	for key in war.battles:
		var b: Dictionary = war.battles[key]
		var line: PackedVector3Array = _roads.get(_pair(b["from"], b["to"]), PackedVector3Array())
		if line.is_empty():
			continue
		line = line.duplicate()
		if not Vector2i(b["from"]) < Vector2i(b["to"]):
			line.reverse()
		_arrow(st, line.slice(26, 54), SIDE_COLORS[side_of(b["faction"])].lightened(0.2))
		any = true
		if not _smoke.has(key):
			_smoke[key] = _make_smoke(line[60])
	_arrows.mesh = st.commit() if any else null
	_arrows.material_override = _flat()
	_arrows.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for key in _smoke.keys():
		if not war.battles.has(key):
			_smoke[key].queue_free()
			_smoke.erase(key)


func _arrow(st: SurfaceTool, line: PackedVector3Array, color: Color) -> void:
	_ribbon(st, line, 1.0, 0.45, Color(color, 0.8))
	var tip: Vector3 = line[line.size() - 1]
	var dir: Vector3 = (tip - line[line.size() - 3]).normalized()
	var side := Vector3(-dir.z, 0.0, dir.x)
	for p in [tip + side * 2.4, tip - side * 2.4, tip + dir * 4.2]:
		p.y = maxf(0.0, ground(p.x, p.z)) + 0.5
		st.set_color(Color(color, 0.8))
		st.set_normal(Vector3.UP)
		st.add_vertex(p)


func _make_smoke(at: Vector3) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	root.position = at
	var smoke := CPUParticles3D.new()
	smoke.amount = 46
	smoke.lifetime = 6.0
	smoke.preprocess = 4.0
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	smoke.emission_box_extents = Vector3(11.0, 0.2, 7.0)
	smoke.direction = Vector3(0.3, 1.0, 0.1)
	smoke.spread = 12.0
	smoke.gravity = Vector3(0.15, 0.05, 0.0)
	smoke.initial_velocity_min = 0.6
	smoke.initial_velocity_max = 1.6
	smoke.scale_amount_min = 3.5
	smoke.scale_amount_max = 8.0
	var fade := Gradient.new()
	fade.set_color(0, Color(0.32, 0.3, 0.27, 0.0))
	fade.set_color(1, Color(0.5, 0.49, 0.47, 0.0))
	fade.add_point(0.15, Color(0.34, 0.32, 0.29, 0.42))
	smoke.color_ramp = fade
	var quad := QuadMesh.new()
	var mat: StandardMaterial3D = _smoke_mat
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	var puff := GradientTexture2D.new()
	puff.fill = GradientTexture2D.FILL_RADIAL
	puff.fill_from = Vector2(0.5, 0.5)
	puff.fill_to = Vector2(0.5, 0.0)
	puff.gradient = Gradient.new()
	puff.gradient.set_color(0, Color.WHITE)
	puff.gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	mat.albedo_texture = puff
	mat.billboard_keep_scale = true
	quad.material = mat
	smoke.mesh = quad
	root.add_child(smoke)
	var light := OmniLight3D.new()
	light.omni_range = 9.0
	light.light_color = Color(1.0, 0.72, 0.35)
	light.light_energy = 0.0
	root.add_child(light)
	return root


func _show_flash(root: Node3D) -> void:
	var light := root.get_child(1) as OmniLight3D
	light.position = Vector3(randf_range(-10.0, 10.0), 1.0, randf_range(-6.0, 6.0))
	light.light_energy = 7.0
	create_tween().tween_property(light, "light_energy", 0.0, 0.12)


const LAND_SHADER: String = """
shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform sampler2D cells : filter_nearest, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform float cell_size = 15.0;
uniform sampler2D held : filter_nearest;
uniform int reach = 1;
uniform float hex_r = 60.0;
uniform vec3 ours : source_color;
uniform vec3 theirs : source_color;
int holder(vec2 h) {
	ivec2 at_cell = ivec2(h) + reach;
	if (min(at_cell.x, at_cell.y) < 0 || max(at_cell.x, at_cell.y) > 2 * reach) return 0;
	return int(texelFetch(held, at_cell, 0).r * 4.0 + 0.5);
}
varying vec3 at;
void vertex() { at = VERTEX; }
void fragment() {
	vec2 p = at.xz / cell_size;
	ivec2 cell = ivec2(floor(p));
	float first = 9.0, second = 9.0;
	vec4 who = vec4(0.0);
	for (int z = -1; z <= 1; z++) {
		for (int x = -1; x <= 1; x++) {
			ivec2 c = cell + ivec2(x, z);
			vec4 h = texelFetch(cells, (c % 64 + 64) % 64, 0);
			float d = distance(vec2(c) + h.rg * 0.8 + 0.1, p);
			if (d < first) { second = first; first = d; who = h; }
			else if (d < second) { second = d; }
		}
	}
	float fine = texture(grain, at.xz * 0.045).r;
	float broad = texture(grain, at.xz * 0.006).r;
	vec3 grass = mix(vec3(0.115, 0.165, 0.055), vec3(0.19, 0.225, 0.085), broad);
	vec3 crop = grass;
	if (who.b > 0.80) crop = vec3(0.42, 0.345, 0.155);
	else if (who.b > 0.64) crop = vec3(0.23, 0.165, 0.105);
	else if (who.b > 0.46) crop = vec3(0.27, 0.30, 0.115);
	else if (who.b > 0.30) crop = vec3(0.155, 0.225, 0.07);
	float turn = who.a * 6.283;
	float rows = sin(dot(at.xz, vec2(cos(turn), sin(turn))) * 5.5);
	float fade = 1.0 - smoothstep(60.0, 220.0, length(VERTEX));
	crop *= 1.0 + rows * 0.09 * fade * step(0.30, who.b);
	float hedge = smoothstep(0.035, 0.075, second - first);
	crop = mix(vec3(0.075, 0.105, 0.035), crop, hedge);
	vec3 col = mix(grass, crop, smoothstep(0.12, 0.4, COLOR.r));
	col = mix(col, vec3(0.075, 0.11, 0.04), smoothstep(0.25, 0.8, COLOR.g) * 0.75);
	col = mix(col, vec3(0.13, 0.15, 0.085), COLOR.a * 0.8);
	float steep = 1.0 - normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
	vec3 rock = mix(vec3(0.24, 0.225, 0.2), vec3(0.36, 0.345, 0.32), fine);
	col = mix(col, rock, clamp(smoothstep(0.10, 0.3, steep) + COLOR.b * smoothstep(8.0, 15.0, at.y), 0.0, 1.0));
	col = mix(col, vec3(0.74, 0.76, 0.79), smoothstep(23.0, 28.0, at.y + fine * 5.0) * (1.0 - steep));
	col = mix(vec3(0.44, 0.38, 0.26), col, smoothstep(0.25, 0.8, at.y + fine * 0.3));
	col = mix(vec3(0.10, 0.15, 0.14), col, smoothstep(-2.5, 0.0, at.y));
	col *= 0.80 + 0.4 * fine;
	// Borders: the hexagon this point is in, and the nearest one beside it.
	float q = (0.57735 * at.x - 0.33333 * at.z) / hex_r;
	float r = 0.66667 * at.z / hex_r;
	vec3 cube = vec3(q, r, -q - r);
	vec3 whole = round(cube);
	vec3 off = abs(whole - cube);
	if (off.x > off.y && off.x > off.z) whole.x = -whole.y - whole.z;
	else if (off.y > off.z) whole.y = -whole.x - whole.z;
	vec2 mid = hex_r * vec2(1.73205 * whole.x + 0.866025 * whole.y, 1.5 * whole.y);
	const vec2 ways[6] = vec2[](vec2(1, 0), vec2(1, -1), vec2(0, -1), vec2(-1, 0), vec2(-1, 1), vec2(0, 1));
	int mine = holder(whole.xy);
	float rim = 1000.0, seam = 1000.0;
	for (int i = 0; i < 6; i++) {
		vec2 to = normalize(vec2(1.73205 * ways[i].x + 0.866025 * ways[i].y, 1.5 * ways[i].y));
		float gap = hex_r * 0.866025 - dot(at.xz - mid, to);
		seam = min(seam, gap);
		if (holder(whole.xy + ways[i]) != mine) rim = min(rim, gap);
	}
	float wide = clamp(length(VERTEX) * 0.006, 0.25, 1.6);
	if (at.y > 0.05) {
		if (mine > 0) {
			vec3 flag = mine == 1 ? ours : theirs;
			col = mix(col, flag, 0.16 * (1.0 - smoothstep(0.0, 14.0, rim)));
			col = mix(col, flag * 1.35, 0.8 * (1.0 - smoothstep(wide, wide * 1.5, rim)));
		}
		col = mix(col, vec3(0.7, 0.68, 0.55), 0.13 * (1.0 - smoothstep(wide * 0.2, wide * 0.4, seam)));
	}
	ALBEDO = col;
	ROUGHNESS = 1.0;
}
"""

const SEA_SHADER: String = """
shader_type spatial;
uniform sampler2D waves : hint_normal, filter_linear_mipmap, repeat_enable;
varying vec3 at;
void vertex() { at = VERTEX; }
void fragment() {
	NORMAL_MAP = mix(texture(waves, at.xz * 0.012 + TIME * 0.004).rgb, texture(waves, at.zx * 0.021 - TIME * 0.005).rgb, 0.5);
	NORMAL_MAP_DEPTH = 0.35;
	ALBEDO = vec3(0.045, 0.095, 0.115);
	ROUGHNESS = 0.22;
	SPECULAR = 0.5;
	ALPHA = 0.88;
}
"""
