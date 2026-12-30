class_name ContinentView
extends Node3D
## The whole country as a model you look down on: land, woods, fields, roads and villages, with the
## bases, trucks, men and fighting of CountryWar standing on it. It draws records and decides nothing.
## The other side is drawn only as far as `viewer` has been told about it (D12).

signal flashed(at: Vector3) ## a shot in a battle
signal finished(at: Vector3) ## a building of the viewer's stands

const HEX_R: float = 60.0 ## Size of a hexagon in this model, whatever it measures in the world.
const SCALE: float = 0.24 ## Metres in a base to model units. Bases are drawn larger than the country round them.
const DUG: float = 0.2 ## How much of a man is below the edge of his trench.
const VEHICLE_SCALE: float = 0.34
const MAN_SCALE: float = 0.38
const SIDE_COLORS: Array[Color] = [Color(0.30, 0.48, 0.72), Color(0.72, 0.32, 0.22)] ## the player, the enemy
const PAPER: Array[int] = [3072, 6144] ## Dots across the picture of where the ground is mud or in shade: usual, and on high.
const SCARS: int = 512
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
var _fields: CountryFields
var rivers := CountryRivers.new()
var _cut: bool = false # whether the rivers have been traced, and the land gives way to them
var _wild: Array[MultiMeshInstance3D] = [] ## Rocks and reeds.
var _roads: Dictionary = {} # "a|b" with a before b -> PackedVector3Array from a to b
var _trees_by_hex: Dictionary = {}
var _base_nodes: Dictionary = {} # structure id -> [signature, Node3D]
var _known_nodes: Dictionary = {} # coord -> Node3D for bases of the other side
var _movers: Dictionary = {} # id -> Node3D
var _paths: Dictionary = {} # id -> PackedVector3Array
var _men: Array[MultiMeshInstance3D] = [] ## One for each pose.
var _land: Array[MeshInstance3D] = []
var _plants: Array[MultiMeshInstance3D] = []
var _houses: Dictionary = {} # coord -> [node, places, how much of it is shot down, houses pulled down for what was built, how much was built]
var _pits: Dictionary = {} # coord -> places of its resource fields
var _shade: Array[Vector3] = [] # x, z and size of what darkens the ground around it
var _churned: Array[Vector3] = [] # the same for bare earth
var worn: Image ## That picture once it is made. Red is bare earth, green is shade.
var _grass: CountryGrass
var _scar: Image
var _scar_tex: ImageTexture
var _scar_new: bool = false
var daylight: float = 1.0: ## Smoke has no light of its own to go by, so it is told.
	set(v):
		daylight = v
		BattleShow.light(v, sun_way)
var sun_way := Vector3(0.5, 0.7, 0.3) ## Towards the sun.
var _land_mat: ShaderMaterial
var unbuilt: Dictionary = {} ## coord -> how many things there are marked out and not finished
var crews: CountryCrews
var _plan_paint: StandardMaterial3D
var _plan_time: float = 0.0
var _line_ghosts: Array[MeshInstance3D] = []
var _ghost: Node3D
var _ghost_sig: String = ""
var _arrows: MeshInstance3D
var _smoke: Dictionary = {} # battle key -> Node3D
var _marks: BattleMarks
var show: BattleShow ## Fire, smoke and flying earth.
var _slow: float = 0.0
var _flash: float = 0.0
var _border_sig: String = ""
var _spare: bool = false
var _lean: bool = false


func battle_places() -> Dictionary:
	var out: Dictionary = {}
	for key in _smoke:
		if war.battles.has(key):
			out[key] = _smoke[key].position
	return out


func build(p_war: CountryWar, p_viewer: String) -> void:
	war = p_war
	viewer = p_viewer
	_noise.seed = war.world.world_seed
	_noise.frequency = 0.011
	_noise.fractal_octaves = 4
	_fields = CountryFields.new(war.world.world_seed)
	_read_regions()
	rivers.trace(war.world, HEX_R, _noise, func(x: float, z: float) -> float: return _shape_at(x, z)[0])
	_cut = true
	Surfaces.chart(size() + 60.0, _climate_at)
	PaintKit.redress()
	CountryPlants.redress()
	_build_land()
	_build_sea()
	_build_roads()
	_build_pits()
	_build_villages()
	_build_tracks()
	_marks = BattleMarks.new()
	add_child(_marks)
	show = BattleShow.new()
	show.view = self
	add_child(show)
	_build_plants()
	_build_wild()
	_build_poles()
	_paint_ground()
	_grass = CountryGrass.new()
	_grass.view = self
	add_child(_grass)
	for _i in range(3):
		var men := MultiMeshInstance3D.new()
		add_child(men)
		_men.append(men)
	_arrows = MeshInstance3D.new()
	add_child(_arrows)
	crews = CountryCrews.new()
	add_child(crews)
	crews.setup(self)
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


## Where something stands: on the land, or on the water where a river runs.
func _footing(x: float, z: float) -> float:
	return rivers.level_at(x, z) if rivers.beside(x, z) < 0.0 else ground(x, z)


func structure_pos(s: Dictionary) -> Vector3:
	var c: Vector2 = HexMath.to_world_2d(s["hex_coord"], HEX_R)
	var at: Vector3 = s["pos"]
	if BaseCatalog.is_linear(s["def_id"]) and s["end_pos"] != Vector3.ZERO:
		at = (at + s["end_pos"]) * 0.5
	var x: float = c.x + at.x * SCALE
	var z: float = c.y + at.z * SCALE
	return Vector3(x, _footing(x, z), z)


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

func _read_regions() -> void:
	for coord in war.world.ordered_coords:
		var reg: Dictionary = war.world.get_region(coord)
		var g: Array = (GROUND.get("ocean" if reg["is_water"] else reg["terrain"], GROUND["plains"]) as Array).duplicate()
		g.append(HexMath.to_world_2d(coord, HEX_R))
		_ground[coord] = g


## What kind of country a hexagon is: snow, desert.
func _weather_of(coord: Vector2i) -> Vector2:
	match String(war.world.get_region(coord).get("biome", "")):
		"winter": return Vector2(1.0, 0.0)
		"alpine": return Vector2(0.42, 0.0)
		"arid": return Vector2(0.0, 1.0)
	return Vector2.ZERO


func _climate_at(x: float, z: float) -> Vector2:
	var at := Vector2(x, z) + Vector2(_noise.get_noise_2d(x * 2.0, z * 2.0), _noise.get_noise_2d(z * 2.0 + 700.0, x * 2.0)) * 26.0
	var coord: Vector2i = HexMath.from_world_2d(at, HEX_R)
	var near: Array[Vector2i] = [coord]
	near.append_array(HexMath.neighbors(coord))
	var out := Vector2.ZERO
	var sum: float = 0.0
	for c in near:
		if war.world.has_hex(c):
			var w: float = pow(maxf(0.0, 1.0 - HexMath.to_world_2d(c, HEX_R).distance_to(at) / (HEX_R * 1.75)), 3.0) * (0.02 if war.world.get_region(c)["is_water"] else 1.0)
			out += _weather_of(c) * w
			sum += w
	return out / maxf(sum, 0.0001)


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
		var t: float = smoothstep(42.0 if rough else 36.0, 15.0 if rough else 21.0, at.distance_to(own[6]) + n * (26.0 if rough else 12.0))
		if v[1] > 4.0: # rain has cut gullies into the high ground
			y -= maxf(0.0, 1.0 - absf(_noise.get_noise_2d(x * 5.5, z * 5.5 + 300.0)) * 5.0) * minf(1.6, (v[1] - 4.0) * 0.3)
		if v[5] > 0.25:
			var pool: float = smoothstep(0.08, 0.2, _noise.get_noise_2d(x * 5.0 + 300.0, z * 5.0)) * smoothstep(0.25, 0.6, v[5])
			if pool > 0.0:
				y -= pool * 1.5 * smoothstep(2.2, 4.5, _road_gap(home, at))
		y = lerpf(y, level, t)
		v[3] *= 1.0 - t
		v[4] *= 1.0 - 0.6 * t
	if _cut:
		y = rivers.carve(x, z, y)
	return [y, v[2], v[3], v[4], v[5]]


## How far the nearest road out of a hexagon is, before there is any land to lay it on.
func _road_gap(coord: Vector2i, at: Vector2) -> float:
	var gap: float = INF
	for n in HexMath.neighbors(coord):
		if war.world.has_hex(n) and war.world.has_road_between(coord, n):
			var a: Vector2 = HexMath.to_world_2d(coord if coord < n else n, HEX_R)
			var b: Vector2 = HexMath.to_world_2d(n if coord < n else coord, HEX_R)
			gap = minf(gap, at.distance_to(_way_at(a, b, clampf((at - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0))))
	return gap


## A road from a to b bends a little.
func _way_at(a: Vector2, b: Vector2, t: float) -> Vector2:
	var bend: float = _noise.get_noise_2d((a.x + b.x) * 3.0, (a.y + b.y) * 3.0) * 26.0
	return a.lerp(b, t) + (b - a).orthogonal().normalized() * (sin(t * PI) * bend + sin(t * TAU * 2.0) * 1.6 * sin(t * PI))


func _build_land() -> void:
	var edge: float = size() + 60.0
	var fine: bool = PictureDetail.look()["grass"] >= 1.0 # banks and gullies need more corners than fields do
	_step = maxf(1.3 if fine else 2.0, edge * 2.0 / (640.0 if fine else 460.0))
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
	mat.set_shader_parameter("cells", ImageTexture.create_from_image(_fields.hash_image))
	mat.set_shader_parameter("edge", edge)
	mat.set_shader_parameter("turf", _grain(0.045, 5))
	mat.set_shader_parameter("mud", _grain(0.02, 5))
	_scar = Image.create(SCARS, SCARS, false, Image.FORMAT_R8)
	_scar_tex = ImageTexture.create_from_image(_scar)
	mat.set_shader_parameter("scar", _scar_tex)
	Surfaces.dress(mat)
	# Pieces, so what is out of sight is not drawn.
	var piece: int = 58
	for z0 in range(0, _h - 1, piece):
		for x0 in range(0, _w - 1, piece):
			var mi := MeshInstance3D.new()
			mi.mesh = _land_piece(x0, z0, mini(piece, _w - 1 - x0), mini(piece, _h - 1 - z0))
			mi.material_override = mat
			add_child(mi)
			_land.append(mi)


func _grain(often: float, rough: int) -> NoiseTexture2D:
	var out := NoiseTexture2D.new()
	var noise := FastNoiseLite.new()
	noise.frequency = often
	noise.fractal_octaves = rough
	out.noise = noise
	out.seamless = true
	out.generate_mipmaps = true
	return out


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
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_roads() -> void:
	var k := PaintKit.new() # the bridges
	for a in war.world.ordered_coords:
		for d in range(3):
			var b: Vector2i = HexMath.neighbor(a, d)
			if not war.world.has_hex(b) or war.world.get_region(a)["is_water"] or war.world.get_region(b)["is_water"]:
				continue
			var way: PackedVector3Array = _make_way(a, b)
			if war.world.has_road_between(a, b):
				way = rivers.bridge(k, way, ground)
			_roads[_pair(a, b)] = way
	if not rivers.lines.is_empty():
		var water := MeshInstance3D.new()
		water.mesh = rivers.water()
		water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(water)
	if not k.is_empty():
		add_child(PaintKit.stand(k.mesh()))


## The roads themselves, and what drove across the fields.
func _build_tracks() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for a in war.world.ordered_coords:
		for d in range(3):
			var b: Vector2i = HexMath.neighbor(a, d)
			if _roads.has(_pair(a, b)) and war.world.has_road_between(a, b):
				CountryTracks.lay(st, self, _roads[_pair(a, b)], CountryTracks.HALF, 0.0)
		if not war.world.get_region(a)["is_water"]:
			for line in CountryTracks.wander(self, a):
				CountryTracks.lay(st, self, line, 0.42, 1.0)
	var node := MeshInstance3D.new()
	node.mesh = st.commit()
	node.material_override = CountryTracks.paint()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


## A shell hole, lying with the slope.
func crater(at: Vector3, r: float) -> void:
	if _marks == null or rivers.beside(at.x, at.z) < 0.5 or ground(at.x, at.z) < 0.3:
		return
	var up := Vector3(ground(at.x - 0.6, at.z) - ground(at.x + 0.6, at.z), 1.2, ground(at.x, at.z - 0.6) - ground(at.x, at.z + 0.6)).normalized()
	_marks.add(Vector3(at.x, ground(at.x, at.z) + 0.02, at.z), up, r)


func _pair(a: Vector2i, b: Vector2i) -> String:
	return "%s|%s" % ([a, b] if a < b else [b, a])


## A gently winding way between two centres, always listed from the smaller coordinate to the larger.
func _make_way(p: Vector2i, q: Vector2i) -> PackedVector3Array:
	var a: Vector2 = HexMath.to_world_2d(p if p < q else q, HEX_R)
	var b: Vector2 = HexMath.to_world_2d(q if p < q else p, HEX_R)
	var out := PackedVector3Array()
	for i in range(81):
		var at: Vector2 = _way_at(a, b, float(i) / 80.0)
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

func _near_road(p: Vector3, coord: Vector2i, gap: float) -> bool:
	for n in HexMath.neighbors(coord):
		if war.world.has_hex(n) and war.world.has_road_between(coord, n):
			var line: PackedVector3Array = _roads.get(_pair(coord, n), PackedVector3Array())
			for i in range(0, line.size(), 2):
				if absf(line[i].x - p.x) < gap and absf(line[i].z - p.z) < gap:
					return true
	return false


## Which way out of a hexagon has the most room between the roads, starting from a wanted angle.
func _clear_angle(coord: Vector2i, wanted: float) -> float:
	var best: float = wanted
	var most: float = -1.0
	for i in range(12):
		var a: float = wanted + TAU * i / 12.0
		var room: float = PI
		for n in HexMath.neighbors(coord):
			if war.world.has_hex(n) and war.world.has_road_between(coord, n):
				var d: Vector2 = HexMath.to_world_2d(n, 1.0) - HexMath.to_world_2d(coord, 1.0)
				room = minf(room, absf(angle_difference(a, atan2(d.x, d.y))))
		for other in _pits.get(coord, []):
			var c: Vector2 = HexMath.to_world_2d(coord, HEX_R)
			room = minf(room, absf(angle_difference(a, atan2(other.x - c.x, other.z - c.y))) * 0.7)
		if room > most + 0.12:
			most = room
			best = a
	return best


## The fields that raw goods come from, each beside the town it belongs to.
func _build_pits() -> void:
	for coord in war.world.ordered_coords:
		var c: Vector2 = HexMath.to_world_2d(coord, HEX_R)
		for f in war.world.get_region(coord)["resource_fields"]:
			var from: Vector2 = f["local_pos"]
			var a: float = _clear_angle(coord, atan2(from.x, from.y))
			var at := Vector3(c.x + sin(a) * 28.0, 0.0, c.y + cos(a) * 28.0)
			at.y = ground(at.x, at.z)
			if at.y < 0.4:
				continue
			_pits.get_or_add(coord, []).append(at)
			var rng := RandomNumberGenerator.new()
			rng.seed = hash(f["id"])
			var k := PaintKit.new()
			CountryModels.field(k, f["type"], rng)
			var node: MeshInstance3D = PaintKit.stand(k.mesh())
			node.scale = Vector3.ONE * SCALE
			node.position = at
			add_child(node)
			_churned.append(Vector3(at.x, at.z, 5.0))


## Houses stand along the roads first, then around. Each town is drawn as one piece.
func _build_villages() -> void:
	for coord in war.world.ordered_coords:
		var reg: Dictionary = war.world.get_region(coord)
		if reg["is_water"] or reg["terrain"] == "mountain":
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(coord) + war.world.world_seed
		var many: int = 46 if reg["is_capital"] else (34 if reg["is_victory_town"] else 17)
		var c: Vector3 = centre_of(coord)
		var placed: Array[Array] = [] # [place, turn, chance]
		var fits: Callable = func(p: Vector3, gap: float) -> bool:
			if p.y < 0.5 or absf(p.y - c.y) > 3.0:
				return false
			for o in placed:
				if (o[0] as Vector3).distance_to(p) < gap:
					return false
			for pit in _pits.get(coord, []):
				if (pit as Vector3).distance_to(p) < 5.2:
					return false
			return true
		for n in HexMath.neighbors(coord):
			if not war.world.has_hex(n) or not war.world.has_road_between(coord, n):
				continue
			var line: PackedVector3Array = _roads[_pair(coord, n)]
			var walked: float = 0.0
			for i in range(1, line.size() - 1):
				var j: int = i if coord < n else line.size() - 1 - i
				var out: Vector3 = (line[j + 1] - line[j - 1]) * (1.0 if coord < n else -1.0)
				walked += line[j].distance_to(line[j - 1])
				var far: float = Vector2(line[j].x - c.x, line[j].z - c.z).length()
				if far < 19.5 or far > minf(34.0, 21.0 + many * 0.55) or walked < 2.1:
					continue
				walked = 0.0
				for side in [-1.0, 1.0]:
					if placed.size() >= many * 0.75 or rng.randf() < 0.25:
						continue
					var across: Vector3 = Vector3(-out.z, 0.0, out.x).normalized() * side
					var p: Vector3 = line[j] + across * rng.randf_range(1.75, 2.1)
					p.y = ground(p.x, p.z)
					if fits.call(p, 1.8):
						placed.append([p, atan2(-across.x, -across.z), rng.randf()])
		for _try in range(many * 7):
			if placed.size() >= many:
				break
			var a: float = rng.randf() * TAU
			var far: float = rng.randf_range(20.5, minf(35.0, 24.0 + many * 0.42))
			var p := Vector3(c.x + sin(a) * far, 0.0, c.z + cos(a) * far)
			p.y = ground(p.x, p.z)
			if fits.call(p, 3.0) and not _near_road(p, coord, 1.9):
				placed.append([p, roundf(a / (PI / 4.0)) * PI / 4.0 + rng.randf_range(-0.12, 0.12), rng.randf()])
		if many >= 20:
			for _try in range(60):
				var a: float = rng.randf() * TAU
				var p := Vector3(c.x + sin(a) * 23.0, 0.0, c.z + cos(a) * 23.0)
				p.y = ground(p.x, p.z)
				if fits.call(p, 4.6) and not _near_road(p, coord, 3.2):
					placed.append([p, a, -1.0]) # the church
					break
			var blocks: int = 0
			for _try in range(160): # flats and works halls on the edge of bigger towns
				var a: float = rng.randf() * TAU
				var far: float = rng.randf_range(25.0, 34.0)
				var p := Vector3(c.x + sin(a) * far, 0.0, c.z + cos(a) * far)
				p.y = ground(p.x, p.z)
				if blocks < (7 if reg["is_capital"] else 5) and fits.call(p, 5.0) and not _near_road(p, coord, 3.6):
					placed.append([p, roundf(a / (PI / 2.0)) * PI / 2.0 + 0.3, -2.0 if blocks % 3 < 2 else -3.0])
					blocks += 1
		if placed.is_empty():
			continue
		var node: MeshInstance3D = PaintKit.stand(_town_mesh(coord, placed, 0.0))
		node.position = c
		add_child(node)
		_houses[coord] = [node, placed, 0, {}, 0]
		for o in placed:
			_shade.append(Vector3(o[0].x, o[0].z, 2.6 if o[2] < 0.0 else 1.5))
			_churned.append(Vector3(o[0].x, o[0].z, 2.0))
		_churned.append(Vector3(c.x, c.z, 15.0))


## wreck: how many of the houses are shot down, 0 to 1. gone: numbers of the houses that had to make way.
func _town_mesh(coord: Vector2i, placed: Array[Array], wreck: float, gone: Dictionary = {}) -> ArrayMesh:
	var k := PaintKit.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(coord)
	var c: Vector3 = centre_of(coord)
	var desert: bool = _weather_of(coord).y > 0.5
	for i in range(placed.size()):
		var o: Array = placed[i]
		var p: Vector3 = o[0] - c
		k.at(p.x, p.y - 0.03, p.z, o[1], SCALE)
		var own := RandomNumberGenerator.new()
		own.seed = rng.randi()
		if o[2] < 0.0:
			if gone.has(i):
				continue
			if o[2] < -1.5:
				var hit: bool = own.randf() < wreck * 0.85
				if o[2] < -2.5:
					TownModels.hall(k, own, hit)
				else:
					TownModels.flats(k, own, hit, desert)
			elif not desert:
				CountryModels.church(k)
			continue
		var size := Vector3(rng.randf_range(5.6, 7.8), rng.randf_range(4.2, 5.2), 5.3 if rng.randf() < 0.45 else 2.9)
		if not gone.has(i):
			if desert:
				TownModels.desert_house(k, size.x + 1.2, size.y + 1.0, 3.2 if size.z < 4.0 else 5.6, own, o[2] < wreck * 0.85, not _near_road(o[0], coord, 2.9))
			else:
				CountryModels.house(k, size.x, size.y, size.z, own, o[2] < wreck * 0.85)
				if own.randf() < 0.6:
					TownModels.farmyard(k, size.x, size.y, own)
	return k.mesh()


## Houses that stand where the army has built.
func _in_the_way(coord: Vector2i) -> Dictionary:
	var out: Dictionary = {}
	var c: Vector3 = centre_of(coord)
	for s in war.buildings(coord, "", false):
		var a := Vector2(s["pos"].x, s["pos"].z)
		var b: Vector2 = Vector2(s["end_pos"].x, s["end_pos"].z) if s["end_pos"] != Vector3.ZERO else a
		for i in range(_houses[coord][1].size()):
			var o: Array = _houses[coord][1][i]
			var p: Vector2 = Vector2(o[0].x - c.x, o[0].z - c.z) / SCALE
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) < (9.0 if o[2] < 0.0 else 6.0):
				out[i] = true
	return out


## The scars of a town show on its houses.
func _sync_wrecks() -> void:
	for coord in _houses:
		var kept: Array = _houses[coord]
		var now: int = int(float(war.town(coord).get("wreck", 0.0)) * 6.0) if war.town(coord).get("faction", "") == viewer or _known_nodes.has(coord) else kept[2]
		var built: int = war.buildings(coord, "", false).size() if war.town(coord).get("faction", "") == viewer else kept[4]
		if built != kept[4]:
			kept[4] = built
			var gone: Dictionary = _in_the_way(coord)
			gone.merge(kept[3])
			if gone.size() != kept[3].size():
				kept[3] = gone
				(kept[0] as MeshInstance3D).mesh = _town_mesh(coord, kept[1], kept[2] / 6.0, gone)
		if now != kept[2]:
			kept[2] = now
			(kept[0] as MeshInstance3D).mesh = _town_mesh(coord, kept[1], now / 6.0, kept[3])
			var c: Vector3 = centre_of(coord)
			for _i in range(now * 6):
				var a: float = randf() * TAU
				var hole: Vector3 = c + Vector3(sin(a), 0.0, cos(a)) * randf_range(8.0, 30.0)
				_churn(hole, randf_range(1.5, 4.0), 0.5)
				crater(hole, randf_range(0.3, 0.75))


func _build_poles() -> void:
	var k := PaintKit.new()
	CountryModels.telegraph_pole(k)
	var at: Array[Transform3D] = []
	for a in war.world.ordered_coords:
		for d in range(3):
			var b: Vector2i = HexMath.neighbor(a, d)
			if not _roads.has(_pair(a, b)) or not war.world.has_road_between(a, b):
				continue
			var line: PackedVector3Array = _roads[_pair(a, b)]
			for i in range(16, line.size() - 16, 5):
				var way: Vector3 = (line[i + 1] - line[i - 1]).normalized()
				var p: Vector3 = line[i] + Vector3(-way.z, 0.0, way.x) * 1.35
				p.y = ground(p.x, p.z) - 0.05
				if p.y > 0.3 and rivers.beside(p.x, p.z) > 0.8:
					at.append(Transform3D(Basis(Vector3.UP, atan2(way.x, way.z) + PI / 2.0).scaled(Vector3.ONE * SCALE), p))
	if at.is_empty():
		return
	var node := MultiMeshInstance3D.new()
	node.multimesh = _crowd(k.mesh(), at)
	node.material_override = PaintKit.paint()
	add_child(node)


func _crowd(mesh: Mesh, at: Array, tint: Color = Color.WHITE) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = tint != Color.WHITE
	mm.mesh = mesh
	mm.instance_count = at.size()
	for i in range(at.size()):
		mm.set_instance_transform(i, at[i])
		if mm.use_colors:
			mm.set_instance_color(i, (tint * (0.8 + 0.4 * absf(sin(i * 1.7)))).srgb_to_linear())
	return mm


## Roads, yards and shadows are drawn once from above into a picture that the land's shader reads.
func _paint_ground() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var edge: float = -_origin.x
	var paper: int = PAPER[1 if PictureDetail.look()["grass"] >= 1.0 else 0]
	var k: float = paper / (2.0 * edge)
	var port := SubViewport.new()
	port.size = Vector2i(paper, paper)
	port.disable_3d = true
	port.render_target_update_mode = SubViewport.UPDATE_ONCE
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.size = Vector2(paper, paper)
	port.add_child(black)
	var blob := GradientTexture2D.new()
	blob.fill = GradientTexture2D.FILL_RADIAL
	blob.fill_from = Vector2(0.5, 0.5)
	blob.fill_to = Vector2(0.5, 0.0)
	blob.gradient = Gradient.new()
	blob.gradient.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	blob.gradient.colors = PackedColorArray([Color.WHITE, Color.WHITE, Color.BLACK])
	var sheet := Node2D.new()
	sheet.material = CanvasItemMaterial.new()
	(sheet.material as CanvasItemMaterial).blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	sheet.draw.connect(func() -> void:
		for a in war.world.ordered_coords:
			for d in range(3):
				var b: Vector2i = HexMath.neighbor(a, d)
				if not _roads.has(_pair(a, b)) or not war.world.has_road_between(a, b):
					continue
				var pts := PackedVector2Array()
				for p in _roads[_pair(a, b)]:
					pts.append((Vector2(p.x, p.z) + Vector2(edge, edge)) * k)
				for w in [[2.3, 0.31], [1.8, 0.24], [1.35, 0.29]]:
					sheet.draw_polyline(pts, Color(w[1], 0.0, 0.0), w[0] * k)
		for line in rivers.lines: # mud and gravel along the water
			for i in range(line[0].size()):
				var p: Vector3 = line[0][i]
				var r: float = (line[1][i] + 1.5) * k
				sheet.draw_texture_rect(blob, Rect2((p.x + edge) * k - r, (p.z + edge) * k - r, 2.0 * r, 2.0 * r), false, Color(0.26, 0.0, 0.0))
		for list in [[_churned, Color(0.62, 0.0, 0.0)], [_shade, Color(0.0, 0.6, 0.0)]]:
			for o in list[0]:
				var r: float = o.z * k
				sheet.draw_texture_rect(blob, Rect2((o.x + edge) * k - r, (o.y + edge) * k - r, 2.0 * r, 2.0 * r), false, list[1]))
	port.add_child(sheet)
	add_child(port)
	await RenderingServer.frame_post_draw
	var img: Image = port.get_texture().get_image()
	port.queue_free()
	if img == null or img.is_empty():
		return
	img.convert(Image.FORMAT_RG8)
	worn = img.duplicate()
	img.generate_mipmaps()
	_land_mat.set_shader_parameter("worn", ImageTexture.create_from_image(img))


## How bare the ground is worn at a point, 0 to 1.
func worn_at(p: Vector2) -> float:
	var at: Vector2 = (p - _origin) / (-2.0 * _origin.x) * worn.get_width()
	return worn.get_pixel(clampi(int(at.x), 0, worn.get_width() - 1), clampi(int(at.y), 0, worn.get_height() - 1)).r


## Where the player looks, and from how far.
func look_at_place(focus: Vector3, zoom: float) -> void:
	_grass.follow(focus, zoom)
	var lean: bool = _spare or zoom > 95.0 # from high up nobody counts leaves
	if lean != _lean:
		_lean = lean
		for node in _plants:
			node.multimesh.mesh = CountryPlants.plant(node.get_meta("kind"), lean)


## Shells turn the ground over.
func _churn(at: Vector3, r: float, much: float) -> void:
	var k: float = SCARS / (-2.0 * _origin.x)
	var c := Vector2(at.x - _origin.x, at.z - _origin.y) * k
	var far: float = maxf(1.0, r * k)
	for y in range(maxi(0, int(c.y - far)), mini(SCARS, int(c.y + far) + 2)):
		for x in range(maxi(0, int(c.x - far)), mini(SCARS, int(c.x + far) + 2)):
			var d: float = Vector2(x, y).distance_to(c) / far
			if d < 1.0:
				_scar.set_pixel(x, y, Color(minf(0.92, _scar.get_pixel(x, y).r + much * (1.0 - d)), 0.0, 0.0))
	_scar_new = true


func _build_wild() -> void:
	var land: Array[Vector2i] = []
	for coord in war.world.ordered_coords:
		if not war.world.get_region(coord)["is_water"]:
			land.append(coord)
	var found: Array = []
	found.resize(land.size())
	var task: int = WorkerThreadPool.add_group_task(func(i: int) -> void: found[i] = CountryStones.in_hex(self, land[i]), land.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	for i in range(land.size()):
		for kind in range(4):
			if found[i][kind].is_empty():
				continue
			var node := MultiMeshInstance3D.new()
			node.multimesh = _crowd(CountryGrass.blades() if kind == 3 else CountryStones.shape(kind), found[i][kind], Color("7a6f3c") if kind == 3 else Color.WHITE)
			if kind < 3:
				node.material_override = PaintKit.paint()
			else:
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.visibility_range_end = CountryStones.SEEN
			node.visibility_range_end_margin = 30.0
			add_child(node)
			_wild.append(node)


func _build_plants() -> void:
	var land: Array[Vector2i] = []
	for coord in war.world.ordered_coords:
		if not war.world.get_region(coord)["is_water"]:
			land.append(coord)
	var found: Array = []
	found.resize(land.size())
	var task: int = WorkerThreadPool.add_group_task(func(i: int) -> void: found[i] = _plants_in(land[i]), land.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	for i in range(land.size()):
		for kind in range(5):
			var spots: Array = found[i][kind]
			if spots.is_empty():
				continue
			var node := MultiMeshInstance3D.new()
			node.multimesh = _crowd(CountryPlants.plant(kind), spots)
			node.set_meta("kind", kind)
			if kind == CountryPlants.BUSH:
				node.visibility_range_end = 800.0
				node.visibility_range_end_margin = 30.0
			add_child(node)
			_plants.append(node)
			for spot: Transform3D in spots:
				if kind != CountryPlants.BUSH:
					_shade.append(Vector3(spot.origin.x, spot.origin.z, 1.3))


## Leaves out what costs most on weak graphics: the shadows of the hills, half of the leaves, and on low some of the trees.
func set_detail(look: Dictionary) -> void:
	var full: bool = look["ssao"]
	_spare = not full
	show.most = 5 if full else 3
	_grass.on = look["grass"] >= 1.0
	for mi in _land:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if full else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for node in _wild:
		node.multimesh.visible_instance_count = -1 if look["grass"] >= 1.0 else int(node.multimesh.instance_count * 0.6)
	for node in _plants:
		node.multimesh.mesh = CountryPlants.plant(node.get_meta("kind"), _lean or not full)
		node.multimesh.visible_instance_count = -1 if look["grass"] >= 0.5 else node.multimesh.instance_count / 2


## Places of oaks, pines, hedge bushes and poplars in one hexagon.
func _plants_in(coord: Vector2i) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(coord) ^ war.world.world_seed
	var out: Array = [[], [], [], [], []]
	var dry: bool = _weather_of(coord).y > 0.5
	var c: Vector2 = HexMath.to_world_2d(coord, HEX_R)
	var gap: float = 1.9
	var open: Callable = func(x: float, z: float, road: float) -> bool:
		if c.distance_to(Vector2(x, z)) < 20.0 or rivers.beside(x, z) < 0.7 or _near_road(Vector3(x, 0.0, z), coord, road):
			return false
		for pit in _pits.get(coord, []):
			if Vector2(pit.x - x, pit.z - z).length() < 4.0:
				return false
		if _houses.has(coord):
			for o in _houses[coord][1]:
				if Vector2(o[0].x - x, o[0].z - z).length() < 1.7:
					return false
		return true
	var put: Callable = func(kind: int, x: float, y: float, z: float, tall: float) -> void:
		out[kind].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(tall, tall * rng.randf_range(0.85, 1.2), tall)), Vector3(x, y - 0.05, z)))
	for iz in range(int(-HEX_R / gap), int(HEX_R / gap) + 1):
		for ix in range(int(-HEX_R / gap), int(HEX_R / gap) + 1):
			var x: float = c.x + (float(ix) + rng.randf()) * gap
			var z: float = c.y + (float(iz) + rng.randf()) * gap
			if HexMath.from_world_2d(Vector2(x, z), HEX_R) != coord:
				continue
			var y: float = ground(x, z)
			if y < 0.45 or y > 23.0:
				continue
			var tint: Color = _tint_at(x, z)
			var wood: float = tint.g * (0.55 + 1.1 * _noise.get_noise_2d(x * 3.0, z * 3.0))
			if c.distance_to(Vector2(x, z)) < 26.0:
				wood *= 0.05
			if dry:
				wood = wood * 0.22 + 0.01 * smoothstep(38.0, 20.0, c.distance_to(Vector2(x, z)))
			if rng.randf() < maxf(wood * 2.4, 0.004) and open.call(x, z, 1.8):
				if dry:
					put.call(CountryPlants.PALM if rng.randf() < 0.75 else CountryPlants.BUSH, x, y, z, rng.randf_range(0.2, 0.32))
					continue
				put.call(CountryPlants.PINE if y > 9.0 or rng.randf() < tint.b + 0.2 * tint.g else CountryPlants.OAK, x, y, z, rng.randf_range(0.2, 0.31))
	var reach: float = HEX_R + 8.0
	for i in range(floori((c.x - reach) / CountryFields.STRIP), ceili((c.x + reach) / CountryFields.STRIP) + 1):
		for p in _fields.hedges(i, c.y - reach, c.y + reach, 0.85):
			var x: float = p.x + rng.randf_range(-0.12, 0.12)
			var z: float = p.y + rng.randf_range(-0.12, 0.12)
			if HexMath.from_world_2d(p, HEX_R) != coord or rng.randf() < 0.06:
				continue
			var y: float = ground(x, z)
			if y < 0.5 or y > 12.0 or (dry and rng.randf() < 0.9) or _tint_at(x, z).r < 0.3 or not open.call(x, z, 1.5):
				continue
			var dice: float = rng.randf()
			if dry:
				put.call(CountryPlants.PALM if dice < 0.4 else CountryPlants.BUSH, x, y, z, rng.randf_range(0.2, 0.32))
			elif dice < 0.045:
				put.call(CountryPlants.OAK, x, y, z, rng.randf_range(0.2, 0.28))
			elif dice < 0.055:
				put.call(CountryPlants.POPLAR, x, y, z, rng.randf_range(0.24, 0.32))
			else:
				put.call(CountryPlants.BUSH, x, y, z, rng.randf_range(0.36, 0.52))
	for spots in out: # every other plant first, so half of them still covers the whole tile
		var first: Array = []
		var second: Array = []
		for i in range(spots.size()):
			(first if i % 2 == 0 else second).append(spots[i])
		spots.assign(first + second)
	return out


## Fields, wood, rock and marsh at a point.
func _tint_at(x: float, z: float) -> Color:
	return _tints[clampi(int((z - _origin.y) / _step), 0, _h - 1)][clampi(int((x - _origin.x) / _step), 0, _w - 1)]


# ------------------------------------------------------------------ the war

func _process(delta: float) -> void:
	if war == null:
		return
	_slow -= delta
	if _slow <= 0.0:
		_slow = 0.4
		refresh()
	_plan_time += delta
	if _plan_paint != null: # what waits to be built glows, slowly brighter and darker
		_plan_paint.albedo_color.a = 0.5 + 0.16 * sin(_plan_time * 3.0)
	_move_things()
	crews.step(delta * GameState.time_speed)
	_flash -= delta
	if _flash <= 0.0 and not _smoke.is_empty() and GameState.time_speed > 0.0:
		_flash = randf_range(0.05, 0.25)
		_show_flash(_smoke.values().pick_random())


func refresh() -> void:
	_sync_buildings()
	_sync_known()
	crews.look()
	_sync_men()
	_sync_borders()
	_sync_battles()
	_sync_wrecks()
	if _scar_new:
		_scar_new = false
		_scar_tex.update(_scar)


func side_of(faction: String) -> int:
	return 0 if faction == viewer else 1


func _sync_buildings() -> void:
	var seen: Dictionary = {}
	unbuilt.clear()
	for coord in war.towns_of(viewer, true):
		for s in war.buildings(coord, "", false):
			if s["state"] == "blueprint":
				unbuilt[coord] = int(unbuilt.get(coord, 0)) + 1
			var sig: String = ("begun|" if float(s["build_progress"]) > 0.0 else "") + "%s|%d|%d|%d" % [s["state"], int(s["tier"]), int(float(s["build_progress"]) * 8.0), int(_hurt(s) * 3.0)]
			seen[s["id"]] = true
			if _base_nodes.has(s["id"]) and _base_nodes[s["id"]][0] == sig:
				continue
			if _base_nodes.has(s["id"]):
				if s["state"] == "built" and not String(_base_nodes[s["id"]][0]).begins_with("built"):
					finished.emit(structure_pos(s))
				_base_nodes[s["id"]][1].queue_free()
			else:
				_grass.trample(structure_pos(s))
			_base_nodes[s["id"]] = [sig, _stand(s, float(s["build_progress"]))]
	for id in _base_nodes.keys():
		if not seen.has(id):
			_base_nodes[id][1].queue_free()
			_base_nodes.erase(id)


func _stand(s: Dictionary, progress: float) -> Node3D:
	var node: Node3D = PaintKit.stand(CountryModels.building(s["def_id"], maxi(1, int(s["tier"])), s["state"], progress, _length(s["def_id"], s["pos"], s["end_pos"]), _hurt(s)), SIDE_COLORS[side_of(s["faction"])])
	node.scale = Vector3.ONE * SCALE
	add_child(node)
	_pose(node, s["def_id"], s["hex_coord"], s["pos"], float(s["yaw_rad"]), s["end_pos"])
	if s["state"] == "blueprint":
		_mark_plan(node, s)
	return node


## Shows what a plan will be, glowing, in a bright frame on the ground, so it is found from far above.
func _mark_plan(node: Node3D, s: Dictionary) -> void:
	if _plan_paint == null:
		_plan_paint = StandardMaterial3D.new()
		_plan_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_plan_paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_plan_paint.albedo_color = Color(1.0, 0.76, 0.28, 0.5)
		_plan_paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	var foot: Vector2 = BaseCatalog.peek(s["def_id"])["footprint_m"]
	var long: float = _length(s["def_id"], s["pos"], s["end_pos"])
	var k := PaintKit.new()
	var half := Vector2(foot.x * 0.5 + 0.9, (long if BaseCatalog.is_linear(s["def_id"]) else foot.y) * 0.5 + 0.5)
	for q in [-1.0, 1.0]:
		k.box(q * half.x, 0.25, 0.0, 0.5, 0.35, half.y * 2.0 + 0.5, Color.WHITE)
		k.box(0.0, 0.25, q * half.y, half.x * 2.0, 0.35, 0.5, Color.WHITE)
	var shapes: Array[Mesh] = [k.mesh()]
	if float(s["build_progress"]) <= 0.0: # once work begins the frame is enough, and the people show
		shapes.append(CountryModels.building(s["def_id"], 1, "built", 1.0, long))
	for shape in shapes:
		var glow := MeshInstance3D.new()
		glow.mesh = shape
		glow.material_override = _plan_paint
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(glow)


## How badly a finished building is shot up, 0 to 1.
func _hurt(s: Dictionary) -> float:
	return clampf(1.0 - float(s["hp"]) / maxf(1.0, float(s["max_hp"])), 0.0, 1.0) if s["state"] == "built" else 0.0


func _length(def_id: String, at: Vector3, end: Vector3) -> float:
	return at.distance_to(end) if end != Vector3.ZERO else (BaseCatalog.get_def(def_id)["footprint_m"] as Vector2).y


## Stands something on the ground. A line leans with the slope from one end to the other and turns its front
## away from the middle of the base.
func _pose(node: Node3D, def_id: String, coord: Vector2i, at: Vector3, yaw: float, end: Vector3) -> void:
	var c: Vector2 = HexMath.to_world_2d(coord, HEX_R)
	if BaseCatalog.is_linear(def_id):
		var way := Vector3(sin(yaw), 0.0, cos(yaw)) * 0.5
		var a: Vector3 = _on_ground(c, at if end != Vector3.ZERO else at - way)
		var b: Vector3 = _on_ground(c, end if end != Vector3.ZERO else at + way)
		if a.distance_squared_to(b) < 0.0001:
			b = a + way
		var mid: Vector3 = (a + b) * 0.5
		var right: Vector3 = (b - a).cross(Vector3.UP)
		var out: Vector3 = mid - Vector3(c.x, mid.y, c.y)
		if CountryTrenches.LINES.has(def_id) and end != Vector3.ZERO:
			var side: Vector2 = CountryTrenches.front({"def_id": def_id, "pos": at, "end_pos": end, "yaw_rad": yaw})
			out = Vector3(side.x, 0.0, side.y)
		node.look_at_from_position(mid, b if right.dot(out) >= 0.0 else a)
		node.scale = Vector3.ONE * SCALE
	else:
		node.position = _on_ground(c, at)
		node.rotation.y = yaw


func _on_ground(c: Vector2, at: Vector3) -> Vector3:
	var x: float = c.x + at.x * SCALE
	var z: float = c.y + at.z * SCALE
	return Vector3(x, _footing(x, z), z)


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
		_ghost = PaintKit.stand(CountryModels.building(def_id, 1, "built", 1.0, long))
		_ghost.scale = Vector3.ONE * SCALE
		add_child(_ghost)
	var paint: Material = PBRMaterials.get_mat("blueprint_ghost_valid" if fits else "blueprint_ghost_invalid")
	(_ghost as MeshInstance3D).material_override = paint
	_pose(_ghost, def_id, coord, at, yaw, end)


## Whether a place at a base is above water.
func is_dry(at: Vector2, coord: Vector2i) -> bool:
	var c: Vector2 = HexMath.to_world_2d(coord, HEX_R) + at * SCALE
	return ground(c.x, c.y) >= 0.3


## Shows a whole line the way it would be dug, the pieces with no room in red.
func show_line(def_id: String, coord: Vector2i, pieces: Array[Dictionary], yaw: float) -> void:
	hide_ghost()
	for i in range(pieces.size()):
		if i == _line_ghosts.size():
			_line_ghosts.append(MeshInstance3D.new())
			_line_ghosts[i].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(_line_ghosts[i])
		var g: MeshInstance3D = _line_ghosts[i]
		var p: Dictionary = pieces[i]
		g.mesh = CountryModels.building(def_id, 1, "built", 1.0, (p["from"] as Vector3).distance_to(p["to"]))
		g.material_override = PBRMaterials.get_mat("blueprint_ghost_valid" if p["ok"] else "blueprint_ghost_invalid")
		g.scale = Vector3.ONE * SCALE
		_pose(g, def_id, coord, p["from"], yaw, p["to"])
		g.visible = true


func hide_ghost() -> void:
	for g in _line_ghosts:
		g.visible = false
	if _ghost != null:
		_ghost.queue_free()
	_ghost = null
	_ghost_sig = ""


## A base of the other side stands where it was last reported, as a plain headquarters.
func _sync_known() -> void:
	for coord in war.world.ordered_coords:
		var known: Dictionary = war.world.get_intel_for(viewer, coord)
		var there: bool = known["spotted"] and known["owner"] == war.enemy_of(viewer) and war.town(coord).get("faction", "") != viewer
		if there and not _known_nodes.has(coord):
			var node: Node3D = PaintKit.stand(CountryModels.building("town_hall" if war.world.get_region(coord)["is_capital"] else "fob"), SIDE_COLORS[1])
			node.scale = Vector3.ONE * SCALE
			add_child(node)
			node.position = centre_of(coord)
			_known_nodes[coord] = node
		elif not there and _known_nodes.has(coord):
			_known_nodes[coord].queue_free()
			_known_nodes.erase(coord)


## Where men stand in the trenches of a base: the front first, and all along it before anyone doubles up.
func _trench_spots(coord: Vector2i) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var c: Vector2 = HexMath.to_world_2d(coord, HEX_R)
	var pieces: Array[Dictionary] = war.buildings(coord).filter(func(s: Dictionary) -> bool: return s["def_id"] == "trench")
	var middle: Callable = func(s: Dictionary) -> float:
		var e: Array[Vector2] = CountryTrenches.ends(s)
		return ((e[0] + e[1]) * 0.5).length()
	pieces.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return middle.call(a) > middle.call(b))
	for start in [1.5, 3.0]:
		for s in pieces:
			if not CountryTrenches.is_open(s):
				continue
			var e: Array[Vector2] = CountryTrenches.ends(s)
			var far: float = e[0].distance_to(e[1])
			var m: float = start
			while m < far:
				var q: Vector2 = e[0].lerp(e[1], m / far)
				out.append(_on_ground(c, Vector3(q.x, 0.0, q.y)) - Vector3(0.0, DUG, 0.0))
				m += 3.0
	return out


func _sync_men() -> void:
	var at: Array[Array] = [[], [], []]
	var tint: Array[Array] = [[], [], []]
	for coord in war.world.ordered_coords:
		var side: int = 0
		var men: int = war.men_in(coord, viewer) - crews.helpers_at(coord)
		if _known_nodes.has(coord):
			side = 1
			men = int(war.world.get_intel_for(viewer, coord)["force_estimate"])
		var figures: int = mini(96, men)
		if figures <= 0:
			continue
		var toward: float = _facing(coord, side)
		var c: Vector3 = centre_of(coord)
		var dug: Array[Vector3] = []
		if side == 0:
			dug = _trench_spots(coord)
		for i in range(mini(figures, dug.size())):
			var way: float = atan2(dug[i].x - c.x, dug[i].z - c.z)
			at[i % 2].append(Transform3D(Basis(Vector3.UP, way + 0.3 * sin(i * 3.3)).scaled(Vector3.ONE * MAN_SCALE), dug[i]))
			tint[i % 2].append(SIDE_COLORS[side])
		for i in range(maxi(0, figures - dug.size())):
			var a: float = toward + (float(i % 12) - 5.5) * 0.07 + 0.03 * sin(i * 5.1)
			var far: float = 13.0 + 1.25 * float(i / 12) + 0.35 * sin(i * 2.7)
			var p := Vector3(c.x + sin(a) * far, 0.0, c.z + cos(a) * far)
			p.y = ground(p.x, p.z)
			var pose: int = 1 if i % 3 == 0 else 0
			at[pose].append(Transform3D(Basis(Vector3.UP, a + 0.4 * sin(i * 3.3)).scaled(Vector3.ONE * MAN_SCALE), p))
			tint[pose].append(SIDE_COLORS[side])
	for m in war.marches:
		if m["kind"] == "squad" and m["faction"] == viewer and _paths.has(m["id"]):
			for i in range(5):
				var spot: Array = _along(_paths[m["id"]], 1.0 - float(m["left"]) / float(m["total"]) - 0.012 * i)
				at[2].append(Transform3D(Basis(Vector3.UP, spot[1]).scaled(Vector3.ONE * MAN_SCALE), spot[0]))
				tint[2].append(SIDE_COLORS[0])
	for key in _smoke:
		for f in _smoke[key].get_meta("men"):
			at[f[0]].append(f[1])
			tint[f[0]].append(f[2])
	for pose in range(3):
		var mm: MultiMesh = _men[pose].multimesh
		if mm == null:
			mm = MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = CountryModels.man(pose)
			_men[pose].multimesh = mm
			_men[pose].material_override = PaintKit.paint(true)
		mm.instance_count = at[pose].size()
		for i in range(at[pose].size()):
			mm.set_instance_transform(i, at[pose][i])
			mm.set_instance_custom_data(i, Color((tint[pose][i] as Color).lerp(Color("6b6750"), 0.45), 1.0))


## The way a garrison looks: at the nearest base of the other side it knows of.
func _facing(coord: Vector2i, side: int) -> float:
	for n in HexMath.neighbors(coord):
		var other: bool = _known_nodes.has(n) if side == 0 else war.town(n).get("faction", "") == viewer
		if other:
			var d: Vector2 = HexMath.to_world_2d(n, 1.0) - HexMath.to_world_2d(coord, 1.0)
			return atan2(d.x, d.y)
	return 0.5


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
		var rig: Node3D = PaintKit.stand(CountryModels.vehicle(blueprint), SIDE_COLORS[0], true)
		rig.scale = Vector3.ONE * VEHICLE_SCALE
		add_child(rig)
		_movers[id] = rig
	_movers[id].position = spot[0]
	_movers[id].rotation.y = float(spot[1])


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
		_arrow(st, line.slice(17, 39), SIDE_COLORS[side_of(b["faction"])])
		any = true
		if not _smoke.has(key):
			_smoke[key] = _make_smoke(line[49], line[51] - line[47], Vector2i(b["to"]), side_of(b["faction"]))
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


## The place where two sides meet: trenches facing each other over broken ground, men in them, and smoke.
func _make_smoke(at: Vector3, along: Vector3, _to: Vector2i, side: int) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	root.position = at
	var dir: Vector3 = Vector3(along.x, 0.0, along.z).normalized()
	var across := Vector3(-dir.z, 0.0, dir.x)
	root.set_meta("dir", dir)
	root.set_meta("side", side)
	var men: Array = []
	for who in [0, 1]:
		var face: Vector3 = dir if who == 0 else -dir
		var color: Color = SIDE_COLORS[side if who == 0 else 1 - side]
		for piece in range(3):
			var mid: Vector3 = at - face * (3.6 + 0.5 * sin(piece * 2.0 + who)) + across * (float(piece) - 1.0) * 5.2
			mid.y = ground(mid.x, mid.z)
			if mid.y < 0.3:
				continue
			var trench: MeshInstance3D = PaintKit.stand(CountryModels.building("trench", 1, "built", 1.0, 16.0), color)
			root.add_child(trench)
			var ahead: Vector3 = Vector3(face.z, 0.0, -face.x) # right of this is the way it faces
			trench.look_at_from_position(mid, mid + ahead)
			trench.scale = Vector3.ONE * SCALE
			_churn(mid, 3.4, 0.5)
			for i in range(5):
				var p: Vector3 = mid + across * (float(i) - 2.0) * 0.75 + face * (0.1 if i % 2 else -0.06)
				p.y = ground(p.x, p.z) - DUG
				men.append([1 if i % 2 else 0, Transform3D(Basis(Vector3.UP, atan2(face.x, face.z)).scaled(Vector3.ONE * MAN_SCALE), p), color])
	for i in range(26):
		var hole: Vector3 = at + across * randf_range(-10.0, 10.0) + dir * randf_range(-3.0, 3.0) * (1.0 if i < 14 else 2.6)
		_churn(hole, randf_range(0.8, 2.0), 0.4)
		crater(hole, randf_range(0.16, 0.42) if i % 4 else randf_range(0.5, 0.8))
	root.set_meta("men", men)
	show.burn(root, across)
	return root


## A shell or a burst of fire somewhere along the line.
func _show_flash(root: Node3D) -> void:
	var dir: Vector3 = root.get_meta("dir")
	var across := Vector3(-dir.z, 0.0, dir.x)
	var forth: bool = randf() < 0.5
	var from: Vector3 = root.position + across * randf_range(-7.0, 7.0) - dir * (3.0 if forth else -3.0)
	var to: Vector3 = root.position + across * randf_range(-7.0, 7.0) + dir * (3.4 if forth else -3.4)
	from.y = ground(from.x, from.z) + 0.4
	to.y = ground(to.x, to.z) + 0.3
	show.tracers(from, to)
	flashed.emit(from)
	if randf() < 0.13 and show.has_room():
		var spot: Vector3 = root.position + across * randf_range(-9.0, 9.0) + dir * randf_range(-4.0, 4.0)
		spot.y = ground(spot.x, spot.z)
		var big: float = randf_range(0.55, 1.0) if randf() < 0.75 else randf_range(1.2, 1.7)
		if randf() < 0.35:
			show.trail(from, spot + Vector3.UP * 0.2)
		show.blast(spot, big)
		_churn(spot, 1.6 * big, 0.4)
		crater(spot, 0.5 * big)


const LAND_SHADER: String = """
shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
uniform sampler2D turf : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D worn : filter_linear_mipmap, repeat_disable, hint_default_black;
uniform sampler2D scar : filter_linear, repeat_disable, hint_default_black;
uniform float edge = 300.0;
uniform sampler2D held : filter_nearest;
uniform int reach = 1;
uniform float hex_r = 60.0;
uniform vec3 ours : source_color;
uniform vec3 theirs : source_color;
""" + CountryFields.SHADER + Surfaces.SHADER + """
int holder(vec2 h) {
	ivec2 at_cell = ivec2(h) + reach;
	if (min(at_cell.x, at_cell.y) < 0 || max(at_cell.x, at_cell.y) > 2 * reach) return 0;
	return int(texelFetch(held, at_cell, 0).r * 4.0 + 0.5);
}
vec3 paint(float r, float g, float b) { return pow(vec3(r, g, b) / 255.0, vec3(2.2)); }
varying vec3 at;
void vertex() { at = VERTEX; }
void fragment() {
	vec2 p = at.xz;
	float far = length(VERTEX) * 3.732 / PROJECTION_MATRIX[1][1]; // as if through a lens of 30 degrees
	float px = max(length(dFdx(p)), length(dFdy(p)));
	float fine = 1.0 - smoothstep(0.05, 0.4, px);
	float t1 = texture(turf, p / 7.0).r, t2 = texture(turf, p.yx / 34.0 + 0.3).r;
	float m1 = texture(mud, p / 9.0).r, m2 = texture(mud, p.yx / 47.0 + 0.1).r, broad = texture(mud, p / 230.0).r;
	vec2 sky = weather_at(p);
	float snow = smoothstep(0.32, 0.62, sky.x + (m2 - 0.5) * 0.35), sand = smoothstep(0.35, 0.65, sky.y + (m2 - 0.5) * 0.3);
	float steep = 1.0 - normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
	float gap, hedge;
	vec4 who = field(p + (vec2(t1, m1) - 0.5) * 0.9, gap, hedge);
	float tilled = smoothstep(0.15, 0.4, COLOR.r) * (1.0 - sand);
	vec3 wild = mix(paint(122, 112, 62), paint(150, 128, 74), broad);
	vec3 crop;
	float rows = 0.0, soil = 0.0;
	if (who.r < 0.42) crop = who.g < 0.25 ? paint(132, 121, 62) : who.g < 0.5 ? paint(152, 131, 68) : who.g < 0.75 ? paint(116, 114, 58) : paint(160, 137, 74);
	else if (who.r < 0.62) { crop = who.g < 0.33 ? paint(100, 83, 64) : who.g < 0.66 ? paint(88, 73, 56) : paint(112, 94, 72); rows = 1.0; soil = 1.0; }
	else if (who.r < 0.80) { crop = who.g < 0.33 ? paint(178, 152, 92) : who.g < 0.66 ? paint(166, 141, 82) : paint(186, 162, 104); rows = 0.5; }
	else { crop = who.g < 0.33 ? paint(100, 110, 56) : who.g < 0.66 ? paint(110, 116, 58) : paint(92, 102, 54); rows = 0.7; }
	float margin = smoothstep(0.05, 0.4, gap + (t1 - 0.5) * 0.5);
	crop = mix(paint(128, 116, 64), crop, margin);
	soil *= tilled * margin;
	vec3 base = mix(wild, crop, tilled);
	base = mix(base, paint(76, 72, 38), 0.5 * tilled * (1.0 - smoothstep(0.15, 0.6, hedge)));
	float wood = smoothstep(0.25, 0.8, COLOR.g) * (1.0 - sand);
	base = mix(base, paint(104, 82, 48), wood * 0.75);
	base = mix(base, paint(88, 84, 52), COLOR.a * 0.8);
	float turn = who.b * 3.14159;
	vec2 across = vec2(cos(turn), sin(turn)), along = vec2(-across.y, across.x);
	float row = sin(dot(p, across) * 19.0 + (m1 - 0.5) * 1.6) * 0.5 + 0.5;
	rows *= smoothstep(0.3, 0.8, at.y) * tilled * smoothstep(0.2, 0.5, gap) * (1.0 - smoothstep(0.03, 0.15, px));
	vec2 u1 = p / 4.6, u2 = p.yx / 15.0 + 0.37, u3 = vec2(dot(p, along), dot(p, across)) / 4.0;
	vec3 grass = mix(pic(u1, 0), pic(u2, 1), 0.45);
	vec3 g = base * mix(mix(grass, pic(u3, 2), soil), pic(p / 3.6, 8), wood * 0.7);
	g *= 0.62 + 0.5 * t2 + 0.28 * t1;
	g = mix(g, g * vec3(1.16, 1.02, 0.74), smoothstep(0.5, 0.72, t2));
	g = mix(g, g * vec3(0.72, 0.86, 0.62), smoothstep(0.5, 0.36, m2) * 0.8 * (1.0 - soil));
	g *= 1.0 - 0.26 * rows * (1.0 - row);
	vec2 bend1 = mix(bump(u1, 0), vec2(along * bump(u3, 2).x + across * bump(u3, 2).y), soil);
	// Desert: pale sand, darker crusts, scattered scrub.
	vec3 dune = mix(paint(176, 137, 95), paint(203, 165, 119), smoothstep(0.35, 0.65, m2)) * mix(pic(p / 8.0, 6), vec3(1.0), 0.35);
	dune *= mix(vec3(1.0), pic(p.yx / 21.0, 3), 0.42);
	dune = mix(dune, paint(140, 112, 74) * pic(u1, 0), 0.55 * smoothstep(0.56, 0.68, t2 * 0.6 + t1 * 0.4));
	g = mix(g, dune, sand);
	bend1 = mix(bend1, bump(p / 8.0, 6) * 1.4 + bump(p.yx / 21.0, 3).yx * 0.7, sand);
	vec2 q = (p + edge) / (2.0 * edge);
	vec2 used = texture(worn, q).rg;
	float hit = texture(scar, q).r;
	float bare = smoothstep(0.36, 0.72, max(used.r * 0.9, hit * 0.95) + (mix(m1, m2, 0.4) - 0.5) * 0.8);
	float wet = smoothstep(0.43, 0.33, m2 + 0.25 * (m1 - 0.5)) * smoothstep(0.65, 0.98, bare) * step(0.4, at.y) * (1.0 - max(snow, sand)) * 0.7;
	vec3 d = mix(vec3(0.115, 0.083, 0.054), vec3(0.23, 0.172, 0.112), smoothstep(0.25, 0.75, m1 * 0.7 + m2 * 0.3));
	d = mix(d, vec3(0.42, 0.30, 0.185), sand) * mix(pic(p / 5.0, 3), pic(p.yx / 3.1, 2), 0.35);
	d = mix(d, d * vec3(0.42, 0.44, 0.48), smoothstep(0.4, 0.9, hit));
	d = mix(d, vec3(0.03, 0.029, 0.025), wet * 0.8);
	vec3 col = mix(g, d, bare * 0.93);
	bend1 = mix(bend1, bump(p / 5.0, 3), bare);
	float stony = clamp(smoothstep(0.10, 0.3, steep) + COLOR.b * smoothstep(8.0, 15.0, at.y + (m2 - 0.5) * 16.0), 0.0, 1.0);
	vec3 rock = mix(mix(vec3(0.135, 0.125, 0.108), vec3(0.25, 0.235, 0.21), m1), vec3(0.36, 0.25, 0.16), sand) * mix(pic(p / 7.0, 7), pic(p.yx / 23.0, 7), 0.4);
	rock *= mix(1.0, 0.72 + 0.5 * smoothstep(0.3, 0.7, sin(at.y * 5.5 + m2 * 7.0 + p.x * 0.12) * 0.5 + 0.5), smoothstep(0.2, 0.5, steep) * fine);
	col = mix(col, rock, stony);
	bend1 = mix(bend1, bump(p / 7.0, 7) * 1.3, stony);
	col = mix(vec3(0.24, 0.195, 0.13) * (0.7 + 0.6 * t1), col, smoothstep(0.25, 0.8, at.y + m1 * 0.4));
	// Snow lies on what is flat and undisturbed. Stubble, ruts and shell holes come through.
	float peaks = smoothstep(23.0, 28.0, at.y + t1 * 5.0);
	float lies = max(snow, peaks) * smoothstep(0.25, 0.6, 1.02 + (m1 - 0.5) * 0.7 - steep * 2.2 - rows * (1.0 - row) * 0.62 - bare * 0.72 - wood * 0.18 - (1.0 - smoothstep(0.1, 0.4, hedge)) * 0.3 * tilled);
	lies *= smoothstep(0.05, 0.3, at.y + m1 * 0.1);
	vec3 white = mix(vec3(0.66, 0.69, 0.76), vec3(0.80, 0.82, 0.86), smoothstep(0.3, 0.7, m2)) * mix(vec3(1.0), pic(p / 6.0, 4), 0.7);
	col = mix(mix(col, col * vec3(0.72, 0.72, 0.75), snow), white, lies);
	bend1 = mix(bend1, bump(p / 6.0, 4) * 1.6 + bump(p.yx / 19.0, 5) * 0.35, lies);
	col = mix(vec3(0.05, 0.06, 0.05), col, smoothstep(-2.5, 0.0, at.y));
	col *= 1.0 - 0.42 * used.g;
	col *= 0.9 + 0.16 * smoothstep(0.4, 0.56, texture(mud, p / 260.0 + TIME * vec2(0.0016, 0.0007)).r);
	// Borders: the hexagon this point is in, and the nearest one beside it.
	float hq = (0.57735 * p.x - 0.33333 * p.y) / hex_r;
	float hr = 0.66667 * p.y / hex_r;
	vec3 cube = vec3(hq, hr, -hq - hr);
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
		float room = hex_r * 0.866025 - dot(p - mid, to);
		seam = min(seam, room);
		if (holder(whole.xy + ways[i]) != mine) rim = min(rim, room);
	}
	float wide = clamp(far * 0.003, 0.12, 1.3);
	float high = smoothstep(120.0, 420.0, far);
	if (at.y > 0.05) {
		if (mine > 0) {
			vec3 flag = mine == 1 ? ours : theirs;
			float light = dot(col, vec3(0.4));
			col = mix(col, flag * (0.35 + 2.2 * light), high * 0.26 + 0.1 * smoothstep(40.0, 90.0, far) * (1.0 - smoothstep(0.0, 9.0, rim)));
			col = mix(col, flag * 1.2, 0.75 * smoothstep(25.0, 60.0, far) * (1.0 - smoothstep(wide, wide * 1.6, rim)));
		}
		col = mix(col, vec3(0.6, 0.58, 0.48), 0.13 * smoothstep(60.0, 120.0, far) * (1.0 - smoothstep(wide * 0.3, wide * 0.6, seam)));
	}
	ALBEDO = col;
	ROUGHNESS = mix(1.0, 0.24, smoothstep(0.5, 1.0, wet));
	SPECULAR = mix(0.12, 0.5, smoothstep(0.5, 1.0, wet));
	vec2 rise = (bend1 * vec2(1.0, -1.0) * 0.85 + rows * 0.55 * cos(dot(p, across) * 19.0) * across * (1.0 - 0.5 * lies)) * (1.0 - wet) * (1.0 - smoothstep(0.1, 0.5, px));
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(rise.x, 0.0, rise.y, 0.0)).xyz);
}
"""

const SEA_SHADER: String = """
shader_type spatial;
uniform sampler2D waves : hint_normal, filter_linear_mipmap, repeat_enable;
varying vec3 at;
void vertex() { at = VERTEX; }
void fragment() {
	NORMAL_MAP = mix(texture(waves, at.xz * 0.012 + TIME * 0.004).rgb, texture(waves, at.zx * 0.031 - TIME * 0.006).rgb, 0.5);
	NORMAL_MAP_DEPTH = 0.4;
	ALBEDO = vec3(0.028, 0.042, 0.036);
	ROUGHNESS = 0.16;
	SPECULAR = 0.5;
	ALPHA = 0.9;
}
"""
