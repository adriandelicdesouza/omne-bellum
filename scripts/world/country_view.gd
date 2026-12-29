class_name CountryView
extends Node3D
## What a generated country adds to a sector (docs/12): its water and bridges, and the land beyond the
## border, so the regions next door are seen on the horizon where they really are. It draws WorldMap and
## SectorLayout and decides nothing.

const FAR_M: float = 4400.0 # how far past the border the land is drawn
const FAR_STEP_M: float = 80.0
const TREE_TOPS_M: float = 7.0
const SPIRES: int = 14 # houses that stand for a town seen from afar

var _water: Array[ShaderMaterial] = []
var _far: ShaderMaterial

func build() -> void:
	var world := SectorLayout.WORLD
	if world == null:
		return
	_build_water(world)
	_build_bridges()
	_build_far_land(world)
	_build_far_towns(world)

func set_weather(wind: float, wetness: float) -> void:
	if _far != null:
		_far.set_shader_parameter("wetness", wetness)
		LandLook.season(_far)
	for mat in _water:
		mat.set_shader_parameter("wind", wind)
		mat.set_shader_parameter("snow", SeasonModel.snow(GameState.sim_seconds))

func _water_material(swell: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/water.gdshader")
	mat.set_shader_parameter("noise_tex", MeshKit.noise())
	mat.set_shader_parameter("swell", swell)
	_water.append(mat)
	return mat

func _add(mesh: Mesh, called: String, at: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = called
	mi.mesh = mesh
	mi.position = at
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

# ------------------------------------------------------------------ water

func _build_water(world: WorldMap) -> void:
	var datum := SectorSim.terrain.datum
	var origin := SectorLayout.ORIGIN
	if world.coast_side != 0:
		var reach := SectorLayout.SIZE_M + 14000.0
		if world.inland(origin.x, origin.y) < 9000.0:
			var sea := PlaneMesh.new()
			sea.size = Vector2(reach, 14000.0)
			sea.material = _water_material(1.0)
			# The plane begins at the furthest point inland the shore can reach, never under a river valley
			var shore := (world.size.y - 1750.0 if world.coast_side > 0 else 1750.0) - origin.y
			_add(sea, "Sea", Vector3(600.0, -datum, shore + 7000.0 * world.coast_side))
	if bool(world.land["dry"]):
		return
	var mat := _water_material(0.0)
	var seen := Rect2(origin + Vector2(SectorLayout.MIN_X, SectorLayout.MIN_Z), Vector2.ONE * SectorLayout.SIZE_M).grow(FAR_M)
	for r in world.rivers_in(seen):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		var n: int = r["pos"].size()
		var wide := float(r["half"]) + 5.0
		var drawn := 0
		for i in range(n):
			var p := world.river_point(r, i)
			if not seen.has_point(p):
				continue
			var along := (world.river_point(r, mini(i + 1, n - 1)) - world.river_point(r, maxi(i - 1, 0))).normalized()
			var side := along.orthogonal() * wide
			for k in [-1.0, 1.0]:
				var q: Vector2 = p + side * k - origin
				st.set_uv(Vector2(0.5 + 0.5 * k, i))
				st.set_normal(Vector3.UP)
				st.add_vertex(Vector3(q.x, float(r["level"][i]) - datum, q.y))
			drawn += 1
		if drawn > 1:
			var mesh := st.commit()
			mesh.surface_set_material(0, mat)
			_add(mesh, "River")

# ------------------------------------------------------------------ bridges

func _build_bridges() -> void:
	for b in SectorLayout.BRIDGES:
		var a: Vector2 = b["a"]
		var z: Vector2 = b["b"]
		var span := a.distance_to(z)
		if span < 1.0:
			continue
		var along := (z - a) / span
		a -= along * 5.0
		span += 10.0
		var level := float(b["water"]) - SectorSim.terrain.datum
		var deck := level + SectorTerrain.DECK_OVER_WATER_M
		var half := float(b["half"])
		var stone := MeshKit.shade(MeshKit.STONE, 0.92)
		var kit := MeshKit.new()
		kit.pattern = MeshKit.Pattern.MASONRY
		# Local x runs along the bridge, z across it
		kit.push_at(Vector3(a.x, 0.0, a.y), atan2(-along.y, along.x))
		var arches := maxi(1, roundi((span - 6.0) / 8.0))
		var bay := (span - 4.0) / arches
		for side in [-1.0, 1.0]:
			var off: float = side * (half + 0.45)
			kit.box(Vector3(span * 0.5, deck - 0.9, off), Vector3(span, 2.9, 0.8), stone)
			kit.box(Vector3(span * 0.5, deck + 0.72, off), Vector3(span, 0.62, 0.42), stone)
			kit.box(Vector3(span * 0.5, deck + 1.07, off), Vector3(span + 0.2, 0.12, 0.60), MeshKit.shade(stone, 1.12))
			for i in range(arches): # dark openings with a ring of stones
				var x := 2.0 + bay * (i + 0.5)
				var r := minf(1.35, bay * 0.36)
				for k in range(9):
					var t := PI * (k + 0.5) / 9.0
					kit.box(Vector3(x + cos(t) * r, level - 0.15 + sin(t) * r, off + side * 0.42), Vector3(r * 0.36, 0.26, 0.10), MeshKit.shade(stone, 1.2), 0.0)
				for k in range(5):
					var w := 2.0 * r * sqrt(maxf(0.05, 1.0 - pow((k + 0.5) / 5.0, 2.0))) * 0.92
					kit.box(Vector3(x, level - 0.15 + r * (k + 0.5) / 5.0, off + side * 0.40), Vector3(w, r / 5.0 + 0.01, 0.06), MeshKit.DARK)
			for i in range(arches + 1): # piers with cutwaters
				kit.box(Vector3(2.0 + bay * i, deck - 1.2, off + side * 0.65), Vector3(1.1, 2.4, 0.8), MeshKit.shade(stone, 0.86))
		kit.pop()
		kit.instance(self, "Bridge")

# ------------------------------------------------------------------ beyond the border

## Ground past the border on a wide grid. It starts a little inside and below the real ground, which
## hides the seam. Forest is drawn as a darker, higher canopy.
func _build_far_land(world: WorldMap) -> void:
	var origin := SectorLayout.ORIGIN
	var datum := SectorSim.terrain.datum
	var n := int((SectorLayout.SIZE_M + FAR_M * 2.0) / FAR_STEP_M) + 1
	var corner := Vector2(SectorLayout.MIN_X, SectorLayout.MIN_Z) - Vector2.ONE * FAR_M
	var inner := Rect2(SectorLayout.MIN_X, SectorLayout.MIN_Z, SectorLayout.SIZE_M, SectorLayout.SIZE_M)
	var among := world.rivers_in(Rect2(origin + corner, Vector2.ONE * (n * FAR_STEP_M)))
	var lines: Array = []
	lines.resize(n)
	var work := func(iz: int) -> void:
		var heights := PackedFloat32Array()
		var colors := PackedColorArray()
		for ix in range(n):
			var p := corner + Vector2(ix, iz) * FAR_STEP_M
			if inner.grow(-FAR_STEP_M * 2.0).has_point(p): # nothing is drawn there
				heights.append(0.0)
				colors.append(Color.BLACK)
				continue
			var w := origin + p
			var h := world.height(w.x, w.y, among) - datum
			var patch := 0.5 + 0.5 * sin(floorf(w.x / 190.0) * 12.9 + floorf(w.y / 170.0) * 78.2)
			var c := Color.BLACK
			var border := maxf(maxf(inner.position.x - p.x, p.x - inner.end.x), maxf(inner.position.y - p.y, p.y - inner.end.y))
			if border <= 0.0:
				h -= 5.0
			elif border < FAR_STEP_M:
				h -= 0.6
			elif world.forest(w.x, w.y) > 0.0 and world.inland(w.x, w.y) > 200.0:
				h += TREE_TOPS_M * (0.8 + 0.4 * patch)
				c = Color.WHITE # canopy, see far_land.gdshader
			heights.append(h)
			colors.append(c)
		lines[iz] = [heights, colors]
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(work, n, -1, true))
	var verts := PackedVector3Array()
	var tints := PackedColorArray()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for iz in range(n):
		var up: PackedFloat32Array = lines[maxi(0, iz - 1)][0]
		var here: PackedFloat32Array = lines[iz][0]
		var down: PackedFloat32Array = lines[mini(n - 1, iz + 1)][0]
		tints.append_array(lines[iz][1])
		for ix in range(n):
			var p := corner + Vector2(ix, iz) * FAR_STEP_M
			verts.append(Vector3(p.x, here[ix], p.y))
			normals.append(Vector3(here[maxi(0, ix - 1)] - here[mini(n - 1, ix + 1)], FAR_STEP_M * 2.0, up[ix] - down[ix]).normalized())
			if ix < n - 1 and iz < n - 1 and not (inner.grow(-FAR_STEP_M * 0.9).has_point(p) and inner.grow(-FAR_STEP_M * 0.9).has_point(p + Vector2.ONE * FAR_STEP_M)):
				var v := iz * n + ix
				indices.append_array([v, v + 1, v + n, v + 1, v + n + 1, v + n])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = tints
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_far = ShaderMaterial.new()
	_far.shader = load("res://shaders/far_land.gdshader")
	_far.set_shader_parameter("noise_tex", MeshKit.noise())
	LandLook.dress(_far)
	mesh.surface_set_material(0, _far)
	_add(mesh, "FarLand")

## The towns of the regions around this one, as roofs and a landmark on the skyline.
func _build_far_towns(world: WorldMap) -> void:
	var row := world.row_at(SectorLayout.ORIGIN.y) if world.hex else int(SectorLayout.ORIGIN.y / WorldMap.REGION_M)
	var here := Vector2i(floori((SectorLayout.ORIGIN.x - world.left_of(row)) / WorldMap.REGION_M), row)
	var six := WorldMap.around(here)
	var rng := RandomNumberGenerator.new()
	var spec: Dictionary = SectorGenerator.BIOMES[world.biome]
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			var at := here + Vector2i(dx, dz)
			if world.hex and not six.has(at):
				continue
			if at == here or at.x < 0 or at.y < 0 or at.x >= world.cols or at.y >= world.rows:
				continue
			var town: Vector2 = world.home(at.x, at.y) + CountryLayout.frame(world, at.x, at.y)["goal"]
			var ground := world.height(town.x, town.y) - SectorSim.terrain.datum
			rng.seed = at.x * 97 + at.y
			var kit := MeshKit.new()
			var walls := MeshKit.STONE if spec["kind"] != "compound" else MeshKit.PLASTER
			var style := world.style_of(at.x, at.y) if world.hex else -1
			var big: Vector2 = {WorldMap.Style.CITY: Vector2(560.0, 520.0), WorldMap.Style.TOWN: Vector2(330.0, 300.0)}.get(style, Vector2(70.0, 34.0))
			for i in range({WorldMap.Style.CITY: 130, WorldMap.Style.TOWN: 70, WorldMap.Style.ROAD: 9, WorldMap.Style.FIELD: 4}.get(style, SPIRES)):
				var p := Vector2(rng.randf_range(-60.0, 80.0), rng.randf_range(-34.0, 34.0)) if style < WorldMap.Style.TOWN else Vector2.from_angle(rng.randf() * TAU) * big * pow(rng.randf(), 0.7)
				var h: float = rng.randf_range(spec["height"].x, spec["height"].y)
				kit.box(Vector3(p.x, h * 0.5 - 1.0, p.y), Vector3(12.0, h + 2.0, 9.0), MeshKit.shade(walls, rng.randf_range(0.7, 1.0)))
				if spec["kind"] == "house":
					kit.push_at(Vector3(p.x, h, p.y), PI * 0.5)
					kit.gable(Vector3(9.0, 3.6, 12.0), 0.3, MeshKit.SLATE)
					kit.pop()
			if style == WorldMap.Style.FIELD or style == WorldMap.Style.ROAD:
				pass
			elif spec["landmark"] == "church":
				kit.box(Vector3(22.0, 9.0, 0.0), Vector3(5.0, 18.0, 5.0), walls, 0.0)
				kit.box(Vector3(22.0, 23.0, 0.0), Vector3(5.0, 10.0, 5.0), MeshKit.SLATE, 0.0, 0.95)
			elif spec["landmark"] == "silo":
				kit.box(Vector3(22.0, 8.0, 0.0), Vector3(9.0, 18.0, 18.0), walls)
			kit.instance(self, "FarTown", Vector3(town.x - SectorLayout.ORIGIN.x, ground, town.y - SectorLayout.ORIGIN.y))
