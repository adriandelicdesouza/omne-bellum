class_name VegetationView
extends Node3D
## Hedgerows, trees and grass. Placement follows the simulation's hedge lines and tree list, so what
## blocks sight on screen is what blocks sight for the AI.

const CELL_M: float = 200.0
const SIMPLE_FROM_M: float = 420.0 # beyond this a generated country draws plants with fewer leaves
const GRASS_COUNT: int = 48000
const GRASS_PATCH_M: float = 76.0

var foliage_material: ShaderMaterial
var grass_material: ShaderMaterial
var _works_accum: float = 1.0

func build(terrain_view: TerrainView) -> void:
	foliage_material = ShaderMaterial.new()
	foliage_material.shader = load("res://shaders/foliage.gdshader")
	foliage_material.set_shader_parameter("leaf_tex", _leaf_texture())
	_build_hedges()
	_build_walls()
	_build_trees()
	_build_grass(terrain_view)
	LandLook.dress(foliage_material)
	LandLook.dress(grass_material)

func set_weather(wind: float, wetness: float) -> void:
	foliage_material.set_shader_parameter("wind", wind)
	foliage_material.set_shader_parameter("wetness", wetness)
	grass_material.set_shader_parameter("wind", wind)
	LandLook.season(foliage_material)
	LandLook.season(grass_material)

## A spray of small leaves and twigs, painted once at start-up.
static func _leaf_texture() -> ImageTexture:
	var size := 256
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.30, 0.28, 0.12, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var mid := Vector2(size * 0.5, size * 0.5)
	for _i in range(30):
		var from := mid + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 34.0)
		var out := Vector2.from_angle(rng.randf() * TAU)
		var reach := rng.randf_range(50.0, 116.0)
		var bend := rng.randf_range(-0.9, 0.9)
		for s in range(70):
			var k := s / 70.0
			var p := from + out.rotated(bend * k) * reach * k
			_dab(img, p, 0.8, 0.8, 0.0, Color(0.13, 0.095, 0.06))
			if k > 0.12 and rng.randf() < 0.92:
				var leaf := p + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(1.0, 9.0) * (1.15 - k * 0.6)
				if leaf.distance_to(mid) > 122.0:
					continue
				var c := Color(0.215, 0.265, 0.095).lerp(Color(0.36, 0.345, 0.125), rng.randf())
				if rng.randf() < 0.13:
					c = Color(0.40, 0.255, 0.10).lerp(Color(0.31, 0.175, 0.075), rng.randf())
				_dab(img, leaf, rng.randf_range(2.8, 4.8), rng.randf_range(1.5, 2.5), rng.randf() * PI, c * rng.randf_range(0.6, 1.15))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _dab(img: Image, c: Vector2, rx: float, ry: float, ang: float, color: Color) -> void:
	var reach := int(maxf(rx, ry)) + 1
	for x in range(maxi(0, int(c.x) - reach), mini(img.get_width(), int(c.x) + reach + 1)):
		for y in range(maxi(0, int(c.y) - reach), mini(img.get_height(), int(c.y) + reach + 1)):
			var d := (Vector2(x, y) - c).rotated(ang)
			var e := (d.x * d.x) / (rx * rx) + (d.y * d.y) / (ry * ry)
			if e <= 1.0:
				var k := 1.0 - 0.35 * absf(d.y) / ry
				img.set_pixel(x, y, Color(color.r * k, color.g * k, color.b * k, 1.0))

## Leaf cards scattered through an ellipsoid, lit as if they were one rounded mass.
func _crown_mesh(cards: int, radii: Vector3, center: Vector3, card_m: float, seed_value: int, trunk: MeshKit = null) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	for _i in range(cards):
		var dir := Vector3(rng.randfn(), rng.randfn() * 0.8, rng.randfn()).normalized()
		var pos := center + dir * radii * pow(rng.randf(), 0.45)
		var u := Vector3(rng.randfn(), rng.randfn() * 0.35, rng.randfn()).normalized()
		var v := u.cross(dir if absf(u.dot(dir)) < 0.9 else Vector3.UP).normalized()
		if v.y < 0.0:
			v = -v
		v = (v + Vector3.UP * 0.5).normalized()
		var s := card_m * rng.randf_range(0.75, 1.25) * 0.5
		var depth := (pos - center) / radii
		var n := (depth.normalized() + Vector3.UP * 0.45).normalized()
		var lum := lerpf(0.42, 1.06, clampf(depth.length() * 0.75 + depth.y * 0.35, 0.0, 1.0)) * rng.randf_range(0.88, 1.1)
		var corners: Array = [[-u * s - v * s, Vector2(0, 1)], [u * s - v * s, Vector2(1, 1)], [u * s + v * s, Vector2(1, 0)], [-u * s + v * s, Vector2(0, 0)]]
		for k in [0, 1, 2, 0, 2, 3]:
			verts.append(pos + (corners[k][0] as Vector3))
			uvs.append(corners[k][1])
			normals.append(n)
			colors.append(Color(lum, lum, lum))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := trunk.commit(true) if trunk != null else ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, foliage_material)
	return mesh

## Splits instances into 200 m cells so whole fields can be culled.
func _scatter(mesh: Mesh, items: Array, node_name: String, far: float, shadows: bool = true, simple: Mesh = null) -> void:
	var cells: Dictionary = {}
	for it in items:
		var o: Vector3 = (it[0] as Transform3D).origin
		var key := Vector2i(floori(o.x / CELL_M), floori(o.z / CELL_M))
		if not cells.has(key):
			cells[key] = []
		cells[key].append(it)
	for key in cells:
		var center := Vector3((key.x + 0.5) * CELL_M, 0.0, (key.y + 0.5) * CELL_M)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = mesh
		mm.instance_count = cells[key].size()
		for i in range(mm.instance_count):
			var t: Transform3D = cells[key][i][0]
			t.origin -= center
			mm.set_instance_transform(i, t)
			mm.set_instance_custom_data(i, cells[key][i][1])
		var node := MultiMeshInstance3D.new()
		node.name = "%s_%d_%d" % [node_name, key.x, key.y]
		node.multimesh = mm
		node.position = center
		node.visibility_range_end = far
		if simple != null: # the same plants with fewer leaves once they are far away
			var mm2 := MultiMesh.new()
			mm2.transform_format = MultiMesh.TRANSFORM_3D
			mm2.use_custom_data = true
			mm2.mesh = simple
			mm2.instance_count = mm.instance_count
			mm2.buffer = mm.buffer
			var away := MultiMeshInstance3D.new()
			away.name = node.name + "_far"
			away.multimesh = mm2
			away.position = center
			away.visibility_range_begin = SIMPLE_FROM_M
			away.visibility_range_end = far
			away.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(away)
			node.visibility_range_end = SIMPLE_FROM_M
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)

func _tint(rng: RandomNumberGenerator, turning: float) -> Color:
	var c := Color(0.42, 0.47, 0.34).lerp(Color(0.56, 0.47, 0.30), clampf(turning + rng.randf_range(-0.25, 0.25), 0.0, 1.0))
	return c * rng.randf_range(0.82, 1.12)

func _build_hedges() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var near_mesh := _crown_mesh(44, Vector3(1.35, 1.40, 1.15), Vector3(0.0, 1.45, 0.0), 1.25, 31)
	var bank := MeshKit.new()
	bank.ball(Vector3(0.0, -0.25, 0.0), Vector3(1.75, 1.05, 1.55), MeshKit.EARTH, 4, 8, 0.0, 95.0)
	var bank_mesh := bank.commit(true)
	var bushes: Array = []
	var banks: Array = []
	var saplings: Array = []
	for h in SectorSim.terrain.hedges:
		var a: Vector2 = h[0]
		var b: Vector2 = h[1]
		var length := a.distance_to(b)
		var along := (b - a) / length
		var turning := rng.randf_range(0.1, 0.75)
		var s := 0.0
		while s < length:
			var p := a + along * s + along.orthogonal() * rng.randf_range(-0.45, 0.45)
			s += rng.randf_range(1.25, 1.75)
			if not SectorSim.terrain.hedge_allowed(p):
				continue
			var y := SectorSim.terrain.base_height_at(p.x, p.y)
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(rng.randf_range(0.9, 1.25), rng.randf_range(0.72, 1.2), rng.randf_range(0.9, 1.25)))
			bushes.append([Transform3D(basis, Vector3(p.x, y + 0.15, p.y)), _tint(rng, turning)])
			banks.append([Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(p.x, y, p.y)), Color.WHITE])
			if rng.randf() < 0.045:
				saplings.append(Vector3(p.x, rng.randf_range(0.5, 0.85), p.y))
	_scatter(near_mesh, bushes, "Hedge", 1100.0, true, _crown_mesh(11, Vector3(1.35, 1.40, 1.15), Vector3(0.0, 1.45, 0.0), 2.3, 31) if SectorLayout.WORLD != null else null)
	_scatter(bank_mesh, banks, "Bank", 420.0, false)
	_add_trees(saplings, 77)

## Dry stone, mud or brick walls around the lots of a town and, in some countries, the fields.
func _build_walls() -> void:
	if SectorSim.terrain.walls.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 6
	var color := {"compound": MeshKit.shade(Color(0.47, 0.37, 0.25, 0.97), 0.95), "block": MeshKit.shade(MeshKit.STONE, 0.72)}.get(SectorGenerator.BIOMES[SectorLayout.BIOME]["kind"], MeshKit.shade(MeshKit.STONE, 0.88)) as Color
	var kit := MeshKit.new()
	kit.pattern = MeshKit.Pattern.MASONRY
	kit.box(Vector3(0.0, 0.35, 0.0), Vector3(2.04, 1.7, 0.42), color)
	kit.box(Vector3(0.0, 1.24, 0.0), Vector3(2.04, 0.12, 0.54), MeshKit.shade(color, 1.1))
	var pieces: Array = []
	for w in SectorSim.terrain.walls:
		var a: Vector2 = w[0]
		var length := a.distance_to(w[1])
		var along: Vector2 = ((w[1] as Vector2) - a) / maxf(0.01, length)
		for i in range(int(length / 2.0)):
			var p := a + along * (i * 2.0 + 1.0)
			if rng.randf() < 0.035 or not SectorSim.terrain.hedge_allowed(p):
				continue
			var fall := SectorSim.terrain.base_height_at(p.x + along.x, p.y + along.y) - SectorSim.terrain.base_height_at(p.x - along.x, p.y - along.y)
			var basis := Basis(Vector3.UP, atan2(-along.y, along.x)) * Basis(Vector3.BACK, atan2(fall, 2.0))
			pieces.append([Transform3D(basis, Vector3(p.x, SectorSim.terrain.base_height_at(p.x, p.y), p.y)), Color.WHITE])
	_scatter(kit.commit(true), pieces, "Wall", 1400.0)

func _build_trees() -> void:
	_add_trees(SectorSim.terrain.trees, 9)

func _add_trees(list: Array, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var variants: Array = []
	for v in range(3):
		var trunk := MeshKit.new()
		var bark := Color(0.125, 0.105, 0.080, 0.96)
		var lean := Vector3(rng.randf_range(-0.4, 0.4), 0.0, rng.randf_range(-0.4, 0.4))
		trunk.tube(Vector3(0, -0.5, 0), Vector3(0, 3.6, 0) + lean, 0.30, 0.20, bark, 8, false)
		trunk.tube(Vector3(0, 3.5, 0) + lean, Vector3(0, 7.2, 0) + lean * 1.8, 0.20, 0.07, bark, 7, false)
		for _b in range(6):
			var y := rng.randf_range(2.9, 5.8)
			var out := Vector3(rng.randfn(), 0.0, rng.randfn()).normalized() * rng.randf_range(1.3, 2.4)
			trunk.tube(Vector3(0, y, 0) + lean, Vector3(out.x, y + rng.randf_range(0.8, 1.9), out.z) + lean, 0.09, 0.03, bark, 5, false)
		variants.append([_crown_mesh(84 if v != 1 else 46, Vector3(2.7, 2.6, 2.7), Vector3(0, 6.0, 0) + lean * 1.4, 2.0, 100 + v, trunk), [], _crown_mesh(20 if v != 1 else 12, Vector3(2.7, 2.6, 2.7), Vector3(0, 6.0, 0) + lean * 1.4, 4.0, 100 + v, trunk) if SectorLayout.WORLD != null else null])
	for t in list:
		var p := Vector2(t.x, t.z)
		var k: float = t.y
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(k, k * rng.randf_range(0.9, 1.15), k))
		variants[rng.randi() % 3][1].append([Transform3D(basis, Vector3(p.x, SectorSim.terrain.base_height_at(p.x, p.y), p.y)), _tint(rng, 0.65)])
	for v in range(3):
		_scatter(variants[v][0], variants[v][1], "Tree%d_%d" % [seed_value, v], 1600.0 if SectorLayout.WORLD == null else 2600.0, true, variants[v][2])

# ------------------------------------------------------------------ grass around the camera

func _build_grass(terrain_view: TerrainView) -> void:
	grass_material = ShaderMaterial.new()
	grass_material.shader = load("res://shaders/grass.gdshader")
	grass_material.set_shader_parameter("world_min", Vector2(SectorLayout.MIN_X, SectorLayout.MIN_Z))
	grass_material.set_shader_parameter("grid_n", float(SectorTerrain.GRID_N))
	grass_material.set_shader_parameter("height_tex", terrain_view.height_tex)
	grass_material.set_shader_parameter("surface_tex", terrain_view.surface_tex)
	grass_material.set_shader_parameter("noise_tex", MeshKit.noise())
	grass_material.set_shader_parameter("patch_m", GRASS_PATCH_M)
	TerrainView.show_fields(grass_material)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	for _i in range(17):
		var root := Vector3(rng.randf_range(-0.25, 0.25), 0.0, rng.randf_range(-0.25, 0.25))
		var side := Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU) * rng.randf_range(0.0028, 0.0055)
		var tip := root + Vector3(rng.randf_range(-0.12, 0.12), rng.randf_range(0.10, 0.27), rng.randf_range(-0.12, 0.12))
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
	mesh.surface_set_material(0, grass_material)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = GRASS_COUNT
	for i in range(GRASS_COUNT):
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.75, 1.5))
		mm.set_instance_transform(i, Transform3D(basis, Vector3(rng.randf() * GRASS_PATCH_M, 0.0, rng.randf() * GRASS_PATCH_M)))
	var node := MultiMeshInstance3D.new()
	node.name = "Grass"
	node.multimesh = mm
	node.custom_aabb = AABB(Vector3(-3000, -200, -3000), Vector3(6000, 900, 6000))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)

func _process(delta: float) -> void:
	if grass_material == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var at := Vector2(cam.global_position.x, cam.global_position.z)
	grass_material.set_shader_parameter("focus", at)
	_works_accum += delta
	if _works_accum > 0.5:
		_works_accum = 0.0
		_update_works(at)

## Tells the grass shader where the ground has been dug or shelled near the camera.
func _update_works(at: Vector2) -> void:
	var near: Array = []
	for bp in SectorSim.trenches.values():
		if float(bp["progress"]) > 0.05:
			var q := Geometry2D.get_closest_point_to_segment(at, bp["a"], bp["b"])
			near.append([at.distance_to(q), Vector4(bp["a"].x, bp["a"].y, bp["b"].x, bp["b"].y), 2.4])
	for c in SectorSim.craters:
		var p := Vector2(c["pos"].x, c["pos"].z)
		near.append([at.distance_to(p), Vector4(p.x, p.y, p.x, p.y), float(c["radius_m"]) * 1.5])
	near = near.filter(func(w: Array) -> bool: return float(w[0]) < 60.0)
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var lines: Array[Vector4] = []
	var radii: Array[float] = []
	for i in range(24):
		lines.append(near[i][1] if i < near.size() else Vector4.ZERO)
		radii.append(near[i][2] if i < near.size() else 0.0)
	grass_material.set_shader_parameter("works", lines)
	grass_material.set_shader_parameter("work_radius", radii)
	grass_material.set_shader_parameter("work_count", mini(24, near.size()))
