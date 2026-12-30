class_name FightLandView
extends Node3D
## Draws a FightGround: the fields and lanes, hedgerows, houses, trenches and trees it is made of, the
## country beyond its edge, and the sky over it. What stands here is what the simulation knows about.

const CHUNKS: int = 8
const FAR_M: Array[float] = [0.0, 5.0, 14.0, 30.0, 60.0, 110.0, 190.0, 320.0, 520.0, 800.0, 1200.0]
const TILE_M: float = 10.0
const TILES: int = 10
const TUFTS: int = 900
## How each hour of FightAir looks, in the same order: [colour of the sun, strength, horizon, zenith, cloud]
const SKIES: Array = [
	[Color(1.0, 0.80, 0.60), 1.65, Color(0.70, 0.63, 0.56), Color(0.33, 0.40, 0.50), 0.45],
	[Color(1.0, 0.95, 0.86), 1.75, Color(0.62, 0.66, 0.69), Color(0.30, 0.39, 0.51), 0.50],
	[Color(1.0, 0.91, 0.79), 1.55, Color(0.63, 0.65, 0.65), Color(0.34, 0.40, 0.48), 0.68],
	[Color(0.92, 0.94, 1.0), 0.95, Color(0.56, 0.59, 0.61), Color(0.38, 0.42, 0.46), 0.98],
	[Color(1.0, 0.72, 0.48), 1.65, Color(0.72, 0.61, 0.50), Color(0.31, 0.38, 0.49), 0.55],
	[Color(0.94, 0.94, 0.92), 0.45, Color(0.60, 0.61, 0.60), Color(0.50, 0.52, 0.53), 1.0],
	[Color(1.0, 0.56, 0.36), 0.55, Color(0.38, 0.30, 0.29), Color(0.11, 0.14, 0.21), 0.60]
]

var ground: FightGround
var environment: Environment
var sun: DirectionalLight3D
var _grass: Array[MultiMeshInstance3D] = []
var _grass_paint: ShaderMaterial
var _grass_at := Vector2.INF
var _plants: VegetationView
var _rng := RandomNumberGenerator.new()
var _beyond := FastNoiseLite.new()

func build(p_ground: FightGround, seed_value: int) -> void:
	ground = p_ground
	_rng.seed = seed_value
	_beyond.seed = seed_value & 0xffff
	_beyond.frequency = 0.0032
	_sky(SKIES[ground.air.hour])
	var paint := ShaderMaterial.new()
	paint.shader = load("res://shaders/fight_land.gdshader")
	_grass_paint = ShaderMaterial.new()
	_grass_paint.shader = load("res://shaders/fight_grass.gdshader")
	for m in [paint, _grass_paint]:
		m.set_shader_parameter("fields_tex", _fields())
		m.set_shader_parameter("marks_tex", _marks())
		m.set_shader_parameter("noise_tex", MeshKit.noise())
	var blows := ground.air.wind
	_grass_paint.set_shader_parameter("wind", clampf(blows.length() / 6.0, 0.08, 1.2))
	_grass_paint.set_shader_parameter("wind_way", Vector2(blows.x, blows.z).normalized() * 1.1)
	_land(paint)
	_country_beyond(paint)
	_plants = VegetationView.new() # only for its leaves
	_plants.foliage_material = ShaderMaterial.new()
	_plants.foliage_material.shader = load("res://shaders/foliage.gdshader")
	_plants.foliage_material.set_shader_parameter("leaf_tex", VegetationView._leaf_texture())
	_plants.foliage_material.set_shader_parameter("part_m", 1.7)
	_plants.foliage_material.set_shader_parameter("wetness", 0.25)
	_plants.foliage_material.set_shader_parameter("wind", clampf(blows.length() / 6.0, 0.08, 1.2))
	_hedges()
	_trees()
	_houses()
	_things()
	_trenches()
	var works := FightWorksView.new()
	add_child(works)
	works.build(ground.works_here, seed_value)
	_lay_lawn()
	_plants.free()
	_plants = null
	add_to_group("picture_detail")
	set_detail(PictureDetail.look())

# ------------------------------------------------------------------ light

func _sky(s: Array) -> void:
	var we := WorldEnvironment.new()
	environment = Environment.new()
	we.environment = environment
	add_child(we)
	var paint := ShaderMaterial.new()
	paint.shader = load("res://shaders/sky.gdshader")
	paint.set_shader_parameter("noise_tex", MeshKit.noise())
	paint.set_shader_parameter("horizon_color", s[2])
	paint.set_shader_parameter("zenith_color", s[3])
	paint.set_shader_parameter("cloud_cover", s[4])
	var toward := ground.air.toward_sun
	paint.set_shader_parameter("sun_dir", toward)
	paint.set_shader_parameter("glow_color", s[0])
	var sky := Sky.new()
	sky.sky_material = paint
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 1.25
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.28
	environment.tonemap_white = 4.0
	environment.ssao_radius = 1.2
	environment.ssao_intensity = 2.4
	environment.glow_enabled = true
	environment.glow_intensity = 0.4
	environment.glow_bloom = 0.02
	environment.fog_enabled = true
	environment.fog_light_color = (s[2] as Color) * 0.95
	environment.fog_density = ground.air.haze() # what the enemy's eyes are dimmed by
	environment.fog_aerial_perspective = 0.5
	environment.fog_sky_affect = 0.2
	environment.adjustment_enabled = true
	environment.adjustment_saturation = 0.94
	environment.adjustment_contrast = 1.07
	sun = DirectionalLight3D.new()
	sun.light_color = s[0]
	sun.light_energy = s[1]
	sun.shadow_enabled = true
	sun.shadow_blur = 1.2
	sun.directional_shadow_blend_splits = true
	sun.light_angular_distance = 0.6
	add_child(sun)
	sun.look_at_from_position(toward * 100.0, Vector3.ZERO)

func set_detail(look: Dictionary) -> void:
	environment.ssao_enabled = look["ssao"]
	sun.directional_shadow_max_distance = look["shadow_m"]
	sun.directional_shadow_mode = look["splits"]
	for node in _grass:
		node.multimesh.visible_instance_count = int(TUFTS * float(look["grass"]))

# ------------------------------------------------------------------ ground

func _fields() -> ImageTexture:
	var n := FightGround.N
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGB8)
	var paints: Dictionary = {}
	for iz in range(n):
		var row := 0
		while row < ground.hedge_z.size() and ground.hedge_z[row] < iz - FightGround.HALF:
			row += 1
		var col := 0
		for ix in range(n):
			while col < ground.hedge_x.size() and ground.hedge_x[col] < ix - FightGround.HALF:
				col += 1
			var key := Vector2i(col, row)
			if not paints.has(key):
				var roll := _rng.randf()
				var crop := 0 if roll < 0.40 else (1 if roll < 0.58 else (2 if roll < 0.68 else (3 if roll < 0.82 else 4)))
				if ground.terrain in ["mountain", "pass", "forest", "marsh"] and roll > 0.30:
					crop = 0 if roll < 0.7 else 4
				paints[key] = Color(crop / 255.0, roundf(_rng.randf() * 2.0) * 0.5 + _rng.randf_range(-0.03, 0.03), _rng.randf())
			img.set_pixel(ix, iz, paints[key])
	return ImageTexture.create_from_image(img)

func _marks() -> ImageTexture:
	var n := FightGround.N
	var data := PackedByteArray()
	data.resize(n * n * 3)
	for i in range(n * n):
		var kind := ground.marks[i]
		if kind > 0:
			data[i * 3 + kind - 1] = 255
	return ImageTexture.create_from_image(Image.create_from_data(n, n, false, Image.FORMAT_RGB8, data))

func _land(paint: Material) -> void:
	var n := FightGround.N
	var size := (n - 1) / CHUNKS
	for cz in range(CHUNKS):
		for cx in range(CHUNKS):
			var verts := PackedVector3Array()
			var norms := PackedVector3Array()
			var idx := PackedInt32Array()
			for iz in range(cz * size, (cz + 1) * size + 1):
				for ix in range(cx * size, (cx + 1) * size + 1):
					var x := ix - FightGround.HALF
					var z := iz - FightGround.HALF
					verts.append(Vector3(x, ground.heights[iz * n + ix], z))
					norms.append(Vector3(ground.heights[iz * n + maxi(0, ix - 1)] - ground.heights[iz * n + mini(n - 1, ix + 1)], 2.0, ground.heights[maxi(0, iz - 1) * n + ix] - ground.heights[mini(n - 1, iz + 1) * n + ix]).normalized())
			for iz in range(size):
				for ix in range(size):
					var a := iz * (size + 1) + ix
					var b := a + size + 1
					idx.append_array([a, a + 1, b, a + 1, b + 1, b])
			_add_land(verts, norms, idx, paint)

func _add_land(verts: PackedVector3Array, norms: PackedVector3Array, idx: PackedInt32Array, paint: Material) -> void:
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = paint
	add_child(mi)

## Height of the country, also where nobody can go.
func far_height(x: float, z: float) -> float:
	var past := maxf(absf(x), absf(z)) - FightGround.HALF
	var edge := ground.height(clampf(x, -FightGround.HALF, FightGround.HALF), clampf(z, -FightGround.HALF, FightGround.HALF))
	if past <= 0.0:
		return edge
	var rise: float = FightGround.ROUGH[ground.terrain]
	return lerpf(edge, _beyond.get_noise_2d(x, z) * rise * (2.4 + past * 0.004) + past * 0.004 * rise, smoothstep(0.0, 160.0, past))

func _country_beyond(paint: Material) -> void:
	var rim: Array[Vector2] = []
	var h := FightGround.HALF
	for side in range(4):
		for i in range(60):
			var s := -h + i * 6.0
			rim.append([Vector2(s, -h), Vector2(h, s), Vector2(-s, h), Vector2(-h, -s)][side])
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	# The rim has a corner every six metres, the field one every metre: a skirt hides the difference
	for ring in range(FAR_M.size()):
		for p in rim:
			var q := p * (1.0 + FAR_M[ring] / h)
			var y := far_height(q.x, q.y) - (0.25 if ring == 0 else 0.0)
			verts.append(Vector3(q.x, y, q.y))
			norms.append(Vector3(far_height(q.x - 4.0, q.y) - far_height(q.x + 4.0, q.y), 8.0, far_height(q.x, q.y - 4.0) - far_height(q.x, q.y + 4.0)).normalized())
	var n := rim.size()
	for ring in range(FAR_M.size() - 1):
		for i in range(n):
			var a := ring * n + i
			var b := ring * n + (i + 1) % n
			idx.append_array([a, a + n, b, b, a + n, b + n])
	_add_land(verts, norms, idx, paint)

# ------------------------------------------------------------------ plants

## Many copies of one thing, in cells that can be left out when they are out of sight.
func _scatter(mesh: Mesh, items: Array, cell: float, far: float, shadows: bool = true) -> void:
	var cells: Dictionary = {}
	for it in items:
		var o: Vector3 = (it[0] as Transform3D).origin
		(cells.get_or_add(Vector2i(floori(o.x / cell), floori(o.z / cell)), []) as Array).append(it)
	for key in cells:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = mesh
		mm.instance_count = cells[key].size()
		var middle: Vector3 = (cells[key][0][0] as Transform3D).origin
		for i in range(mm.instance_count):
			var t: Transform3D = cells[key][i][0]
			t.origin -= middle
			mm.set_instance_transform(i, t)
			mm.set_instance_custom_data(i, cells[key][i][1])
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.position = middle
		node.visibility_range_end = far
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)

func _hedges() -> void:
	var bank := MeshKit.new()
	bank.pattern = MeshKit.Pattern.GRASSY
	bank.push(Transform3D(Basis.from_scale(Vector3(1.0, 0.95, 0.98)), Vector3.ZERO))
	bank.tube(Vector3(-2.1, -0.30, 0.0), Vector3(2.1, -0.30, 0.0), 0.98, 0.98, MeshKit.EARTH, 14, true)
	bank.pop()
	var banks: Array = []
	var leaves: Array = []
	var far_leaves: Array = []
	for b in ground.boxes:
		if b["kind"] == "bank":
			var foot: Vector3 = b["c"] - Vector3(0.0, b["half"].y, 0.0)
			banks.append([Transform3D(Basis(Vector3.UP, b["yaw"]).scaled(Vector3(1.0, _rng.randf_range(0.96, 1.06), 1.0)), foot + Vector3(0.0, 0.24, 0.0)), Color.WHITE])
		elif b["kind"] == "hedge":
			var turning := _rng.randf_range(0.0, 0.55)
			var along := Basis(Vector3.UP, b["yaw"])
			var tall: float = b["half"].y * 2.0
			for i in range(4):
				var p: Vector3 = b["c"] + along * Vector3(-1.35 + i * 0.9 + _rng.randf_range(-0.2, 0.2), -b["half"].y, _rng.randf_range(-0.15, 0.15))
				var t := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(1.0, tall / 1.45 * _rng.randf_range(0.92, 1.12), 1.0)), p)
				leaves.append([t, _plants._tint(_rng, turning)])
			for m in _mirrored(b["c"]):
				far_leaves.append([Transform3D(Basis(Vector3.UP, b["yaw"]).scaled(Vector3(1.5, 1.5, 1.2)), m - Vector3(0.0, 0.2, 0.0)), _plants._tint(_rng, turning)])
	_scatter(bank.commit(true), banks, 60.0, 400.0)
	_scatter(_plants._crown_mesh(58, Vector3(0.80, 0.78, 0.72), Vector3(0.0, 0.66, 0.0), 0.78, 31), leaves, 45.0, 600.0)
	_scatter(_plants._crown_mesh(9, Vector3(1.3, 0.8, 0.7), Vector3(0.0, 0.9, 0.0), 1.9, 32), far_leaves, 180.0, 1200.0, false)

## The same place in the eight mirrored pieces of country round this one.
func _mirrored(p: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var h := FightGround.HALF * 2.0
	for kz in range(-1, 2):
		for kx in range(-1, 2):
			if kx == 0 and kz == 0:
				continue
			var x := p.x if kx == 0 else kx * h - p.x
			var z := p.z if kz == 0 else kz * h - p.z
			out.append(Vector3(x, far_height(x, z), z))
	return out

func _trees() -> void:
	var bark := Color(0.125, 0.105, 0.080, 0.96)
	var kinds: Array = []
	for v in range(4):
		var trunk := MeshKit.new()
		var lean := Vector3(_rng.randf_range(-0.35, 0.35), 0.0, _rng.randf_range(-0.35, 0.35))
		if v < 3:
			trunk.tube(Vector3(0, -0.5, 0), Vector3(0, 3.4, 0) + lean, 0.28, 0.19, bark, 10, false)
			trunk.tube(Vector3(0, 3.3, 0) + lean, Vector3(0, 7.4, 0) + lean * 1.8, 0.19, 0.06, bark, 8, false)
			for _b in range(7):
				var y := _rng.randf_range(2.8, 5.8)
				var out := Vector3(_rng.randfn(), 0.0, _rng.randfn()).normalized() * _rng.randf_range(1.3, 2.4)
				trunk.tube(Vector3(0, y, 0) + lean, Vector3(out.x, y + _rng.randf_range(0.8, 1.9), out.z) + lean, 0.09, 0.03, bark, 6, false)
			kinds.append(_plants._crown_mesh([170, 120, 200][v], Vector3(2.7, 2.6, 2.7), Vector3(0, 6.0, 0) + lean * 1.4, 1.55, 100 + v, trunk))
		else:
			trunk.tube(Vector3(0, -0.5, 0), Vector3(0, 9.4, 0), 0.24, 0.03, bark, 9, false)
			kinds.append(_plants._crown_mesh(210, Vector3(1.55, 4.3, 1.55), Vector3(0, 5.6, 0), 1.25, 140, trunk))
	var simple := [_plants._crown_mesh(16, Vector3(2.7, 2.6, 2.7), Vector3(0, 5.6, 0), 3.9, 101), _plants._crown_mesh(16, Vector3(1.3, 4.2, 1.3), Vector3(0, 5.0, 0), 3.0, 141)]
	var places: Array = [[], [], [], []]
	var far: Array = [[], []]
	for t in ground.trees:
		var k: float = t["size"]
		var turn := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(k, k * _rng.randf_range(0.9, 1.15), k))
		var tint := _plants._tint(_rng, 0.30) if not t["conifer"] else Color(0.30, 0.40, 0.31) * _rng.randf_range(0.85, 1.1)
		places[3 if t["conifer"] else _rng.randi() % 3].append([Transform3D(turn, t["pos"]), tint])
		for m in _mirrored(t["pos"]):
			far[1 if t["conifer"] else 0].append([Transform3D(turn, m), tint])
	for v in range(4):
		_scatter(kinds[v], places[v], 90.0, 900.0)
	for v in range(2):
		_scatter(simple[v], far[v], 180.0, 1400.0, false)

# ------------------------------------------------------------------ what people built

func _houses() -> void:
	const WALLS: Array[Color] = [Color(0.44, 0.40, 0.32, 0.94), Color(0.40, 0.35, 0.27, 0.94), Color(0.47, 0.43, 0.36, 0.94), Color(0.36, 0.33, 0.28, 0.94)]
	const ROOFS: Array[Color] = [Color(0.155, 0.155, 0.165, 0.75), Color(0.275, 0.130, 0.085, 0.85), Color(0.235, 0.120, 0.085, 0.85)]
	for h in ground.houses:
		var base: Vector3 = h["pos"]
		var size: Vector3 = h["size"]
		var home := Transform3D(Basis(Vector3.UP, h["yaw"]), base)
		var back := home.affine_inverse()
		var pick := int(float(h["tint"]) * 997.0)
		var wall: Color = WALLS[pick % 4]
		var k := MeshKit.new()
		for b in ground.boxes:
			if not (b["kind"] in ["house", "ceiling"]) or absf(b["c"].x - base.x) > 8.0 or absf(b["c"].z - base.z) > 8.0:
				continue
			var at: Vector3 = back * (b["c"] as Vector3)
			if absf(at.x) > size.x * 0.5 + 0.2 or absf(at.z) > size.z * 0.5 + 0.2:
				continue
			if b["kind"] == "ceiling":
				k.pattern = MeshKit.Pattern.PLAIN
				k.box(at, b["half"] * 2.0, MeshKit.shade(MeshKit.PLANK, 0.75))
				for i in range(5): # beams
					k.box(at + Vector3(0.0, -0.12, size.z * (-0.4 + 0.2 * i)), Vector3(size.x - 0.7, 0.16, 0.16), MeshKit.shade(MeshKit.TIMBER, 0.8))
				continue
			k.pattern = MeshKit.Pattern.MASONRY if pick % 3 != 1 else MeshKit.Pattern.PLAIN
			k.box(at, b["half"] * 2.0, wall, wrapf(float(b["yaw"]) - float(h["yaw"]), -PI, PI))
		k.pattern = MeshKit.Pattern.PLAIN
		_frames(k, h, back)
		k.block(Vector3(0.0, -0.02, 0.0), Vector3(size.x - 0.5, 0.10, size.z - 0.5), MeshKit.shade(MeshKit.PLANK, 0.62), 0.01) # floor boards
		var tall := size.x * 0.42
		if h["roof"]:
			k.push_at(Vector3(0.0, size.y + 0.06, 0.0))
			k.pattern = MeshKit.Pattern.SLATES
			k.gable(Vector3(size.x, tall, size.z), 0.38, ROOFS[pick % 3])
			k.pattern = MeshKit.Pattern.MASONRY if pick % 3 != 1 else MeshKit.Pattern.PLAIN
			for side in [-1.0, 1.0]:
				var z: float = side * (size.z * 0.5 - 0.02)
				k._facing(Vector3(-size.x * 0.5, 0.0, z), Vector3(size.x * 0.5, 0.0, z), Vector3(0.0, tall, z), Vector3(0, 0, side), wall)
				k._facing(Vector3(-size.x * 0.5, 0.0, z * 0.98), Vector3(size.x * 0.5, 0.0, z * 0.98), Vector3(0.0, tall, z * 0.98), Vector3(0, 0, -side), wall)
			k.box(Vector3(size.x * 0.12, tall * 0.92, size.z * 0.36), Vector3(0.62, 1.5, 0.62), MeshKit.shade(wall, 0.8))
			k.pop()
		else: # what is left of the rafters, and the stones that came down
			k.pattern = MeshKit.Pattern.PLAIN
			for i in range(6):
				var a := Vector3(_rng.randf_range(-0.45, 0.45) * size.x, _rng.randf_range(1.2, 2.9), _rng.randf_range(-0.45, 0.45) * size.z)
				k.tube(a, Vector3(_rng.randf_range(-0.4, 0.4) * size.x, 0.1, _rng.randf_range(-0.4, 0.4) * size.z), 0.09, 0.07, MeshKit.shade(MeshKit.TIMBER, 0.5), 6)
			for i in range(46):
				var s := _rng.randf_range(0.12, 0.42)
				k.box(Vector3(_rng.randf_range(-0.6, 0.6) * size.x, s * 0.25, _rng.randf_range(-0.6, 0.6) * size.z), Vector3(s, s * 0.6, s * 0.8), MeshKit.shade(wall, _rng.randf_range(0.7, 1.0)), _rng.randf() * PI, 0.15)
		var mi := MeshInstance3D.new()
		mi.mesh = k.commit(true)
		mi.transform = home
		add_child(mi)

## Lintels, sills and shutters round the openings, taken from the pieces of wall over them.
func _frames(k: MeshKit, h: Dictionary, back: Transform3D) -> void:
	var size: Vector3 = h["size"]
	var paint: Color = [Color(0.12, 0.17, 0.16, 0.8), Color(0.20, 0.15, 0.10, 0.85), Color(0.17, 0.11, 0.08, 0.85)][int(float(h["tint"]) * 31.0) % 3]
	for b in ground.boxes:
		if b["kind"] != "house" or absf(b["c"].x - h["pos"].x) > 8.0 or absf(b["c"].z - h["pos"].z) > 8.0:
			continue
		var half: Vector3 = b["half"]
		var foot: float = b["c"].y - half.y - h["pos"].y
		if foot < 1.5 or half.x > 0.8:
			continue
		var at: Vector3 = back * (b["c"] as Vector3)
		if absf(at.x) > size.x * 0.5 or absf(at.z) > size.z * 0.5:
			continue
		var turn := wrapf(float(b["yaw"]) - float(h["yaw"]), -PI, PI)
		k.push_at(Vector3(at.x, 0.0, at.z), turn)
		k.box(Vector3(0.0, foot + 0.07, 0.0), Vector3(half.x * 2.0 + 0.3, 0.16, half.z * 2.0 + 0.05), MeshKit.shade(MeshKit.TIMBER, 0.9))
		if half.x < 0.58:
			k.box(Vector3(0.0, 0.93, half.z + 0.03), Vector3(half.x * 2.0 + 0.2, 0.07, 0.22), MeshKit.shade(MeshKit.STONE, 0.95))
			for side in [-1.0, 1.0]:
				if _rng.randf() < 0.72:
					k.box(Vector3(side * (half.x + half.x * 0.5 + 0.03), 1.50, half.z + 0.035), Vector3(half.x, 1.08, 0.045), paint)
		k.pop()

func _things() -> void:
	var wall := MeshKit.new()
	wall.pattern = MeshKit.Pattern.MASONRY
	wall.box(Vector3(0.0, 0.62, 0.0), Vector3(4.02, 1.24, 0.42), MeshKit.shade(MeshKit.STONE, 0.9))
	wall.box(Vector3(0.0, 1.29, 0.0), Vector3(4.04, 0.12, 0.52), MeshKit.shade(MeshKit.STONE, 1.05))
	var walls: Array = []
	var others := MeshKit.new()
	for b in ground.boxes:
		var c: Vector3 = b["c"]
		var half: Vector3 = b["half"]
		var foot := c - Vector3(0.0, half.y, 0.0)
		match b["kind"]:
			"wall": walls.append([Transform3D(Basis(Vector3.UP, b["yaw"]), foot), Color.WHITE])
			"crate":
				others.crate(foot, half * 2.0, b["yaw"], MeshKit.shade(MeshKit.PLANK, _rng.randf_range(0.75, 1.0)))
			"hay":
				var straw := Color(0.36, 0.29, 0.13, 0.98)
				for i in range(3):
					for j in range(2):
						others.push_at(foot + Vector3(0.0, 0.29 + i * 0.56, 0.0), float(b["yaw"]) + (PI * 0.5 if i % 2 == 1 else 0.0))
						others.block(Vector3(0.0, 0.0, -0.54 + j * 1.08), Vector3(2.1, 0.54, 1.04), MeshKit.shade(straw, _rng.randf_range(0.8, 1.05)), 0.07)
						others.pop()
			"sandbags":
				var along := Basis(Vector3.UP, b["yaw"])
				for row in [-0.16, 0.16]:
					others.sandbags(foot + along * Vector3(-half.x + 0.2, 0.0, row), foot + along * Vector3(half.x - 0.25, 0.0, row), 5, _rng)
				others.sandbags(foot + along * Vector3(-half.x + 0.35, 0.94, 0.0), foot + along * Vector3(half.x - 0.45, 0.94, 0.0), 1, _rng)
	_scatter(wall.commit(true), walls, 60.0, 700.0)
	if not others.is_empty():
		var mi := MeshInstance3D.new()
		mi.mesh = others.commit(true)
		add_child(mi)

func _opens(own: Array, p: Vector2) -> bool:
	return ground.trenches.any(func(t: Array) -> bool: return t != own and Geometry2D.get_closest_point_to_segment(p, t[0], t[1]).distance_to(p) < 0.85)

## Boards underfoot, stakes and planks along the sides.
func _trenches() -> void:
	var k := MeshKit.new()
	for t in ground.trenches:
		var a: Vector2 = t[0]
		var b: Vector2 = t[1]
		if t[2] < FightGround.TRENCH_DEPTH: # shelled in: no boards left
			continue
		var along := (b - a).normalized()
		var yaw := atan2(-along.y, along.x)
		var s := 0.5
		while s < a.distance_to(b) - 0.4:
			var p := ground.on(a + along * s)
			k.push_at(p + Vector3(0.0, 0.04, 0.0), yaw)
			k.box(Vector3.ZERO, Vector3(0.13, 0.035, 0.72), MeshKit.shade(MeshKit.PLANK, _rng.randf_range(0.5, 0.8)), _rng.randf_range(-0.06, 0.06))
			k.pop()
			s += 0.2
		for side in [-1.0, 1.0]:
			s = 0.8
			while s < a.distance_to(b) - 0.6:
				var foot := ground.on(a + along * s)
				if _opens(t, a + along * (s + 0.75) + along.orthogonal() * -side): # another trench or a dugout begins here
					s += 1.6
					continue
				k.push_at(foot, yaw)
				k.tube(Vector3(0.0, -0.2, side * 0.93), Vector3(0.0, 1.22, side * 1.20), 0.045, 0.04, MeshKit.shade(MeshKit.TIMBER, 0.8), 7)
				for y in [0.38, 0.62, 0.86]:
					k.push_at(Vector3(0.75, y, side * (0.97 + y * 0.19)), 0.0, side * 0.19)
					k.box(Vector3.ZERO, Vector3(1.62, 0.20, 0.03), MeshKit.shade(MeshKit.PLANK, _rng.randf_range(0.45, 0.7)))
					k.pop()
				k.pop()
				s += 1.6
	if not k.is_empty():
		var mi := MeshInstance3D.new()
		mi.mesh = k.commit(true)
		add_child(mi)

# ------------------------------------------------------------------ grass

func _lay_lawn() -> void:
	_grass_paint.set_shader_parameter("height_tex", ImageTexture.create_from_image(Image.create_from_data(FightGround.N, FightGround.N, false, Image.FORMAT_RF, ground.heights.to_byte_array())))
	_grass_paint.set_shader_parameter("patch_m", TILE_M * (TILES - 1))
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	for _i in range(19):
		var root := Vector3(_rng.randf_range(-0.25, 0.25), 0.0, _rng.randf_range(-0.25, 0.25))
		var side := Vector3.RIGHT.rotated(Vector3.UP, _rng.randf() * TAU) * _rng.randf_range(0.003, 0.006)
		var tip := root + Vector3(_rng.randf_range(-0.12, 0.12), _rng.randf_range(0.12, 0.30), _rng.randf_range(-0.12, 0.12))
		var mid := root.lerp(tip, 0.55) + Vector3(0.0, 0.03, 0.0)
		for p in [[root - side, 0.0], [root + side, 0.0], [mid + side * 0.7, 0.55], [root - side, 0.0], [mid + side * 0.7, 0.55], [mid - side * 0.7, 0.55], [mid - side * 0.7, 0.55], [mid + side * 0.7, 0.55], [tip, 1.0]]:
			verts.append(p[0])
			uvs.append(Vector2(0.0, p[1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _grass_paint)
	for i in range(TILES * TILES):
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = TUFTS
		for j in range(TUFTS):
			mm.set_instance_transform(j, Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.75, 1.5)), Vector3(_rng.randf() - 0.5, 0.0, _rng.randf() - 0.5) * TILE_M))
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.position = Vector3(i % TILES, 0.0, i / TILES) * TILE_M
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.custom_aabb = AABB(Vector3(-TILE_M * 0.5 - 0.6, -30.0, -TILE_M * 0.5 - 0.6), Vector3(TILE_M + 1.2, 60.0, TILE_M + 1.2))
		add_child(node)
		_grass.append(node)

func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _grass.is_empty():
		return
	var at := Vector2(cam.global_position.x, cam.global_position.z)
	if at.distance_to(_grass_at) < 0.25:
		return
	_grass_at = at
	_grass_paint.set_shader_parameter("focus", at)
	var round_m := TILE_M * TILES
	for node in _grass:
		var p := Vector2(node.position.x, node.position.z)
		var here := at + (p - at + Vector2.ONE * round_m * 0.5).posmod(round_m) - Vector2.ONE * round_m * 0.5
		node.position = Vector3(here.x, 0.0, here.y)
		var low := ground.height(here.x, here.y)
		node.custom_aabb.position.y = low - 6.0
		node.custom_aabb.size.y = 12.0
