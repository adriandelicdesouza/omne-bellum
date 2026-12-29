class_name TerrainView
extends Node3D
## Draws SectorTerrain (decision O2: built-in mesh). Wide 100 m chunks are displaced on the GPU from
## the simulation's own height grid; 32 m tiles at half-metre detail replace them wherever trenches
## or craters have changed the ground.

const CHUNK_M: float = 100.0
const FAR_CHUNKS: int = 4 # chunks across one far block
const FAR_FROM_M: float = 700.0 # to the middle of a block; beyond it the ground is drawn at 8 m instead of 4
const TILE_M: float = SectorTerrain.WORK_TILE_M
const TILE_STEP_M: float = 0.5
const TILE_N: int = 65
const MASK_N: int = 192 # tiles across the mask, with tile (0, 0) in the middle; the shader has the same middle
const REBUILD_BUDGET_USEC: int = 3500

var material: ShaderMaterial
var _tile_material: ShaderMaterial
var height_tex: ImageTexture
var surface_tex: ImageTexture
var _mask: Image
var _mask_tex: ImageTexture
var _tiles: Dictionary = {}
var _dirty: Array[Vector2i] = []
var _job: Dictionary = {}
var _dug_steps: Dictionary = {}

func _ready() -> void:
	_build_textures()
	_build_chunks()
	SectorSim.trench_updated.connect(_on_trench_updated)
	SectorSim.crater_added.connect(_on_crater_added)
	SectorSim.sector_reset.connect(_on_reset)
	_mark_works()

func _mark_works() -> void:
	for bp in SectorSim.trenches.values():
		_on_trench_updated(bp["id"], bp)
	for crater in SectorSim.craters:
		_on_crater_added(crater)

func _build_textures() -> void:
	var t := SectorSim.terrain
	var n := SectorTerrain.GRID_N
	height_tex = ImageTexture.create_from_image(Image.create_from_data(n, n, false, Image.FORMAT_RF, t.height_grid().to_byte_array()))
	surface_tex = ImageTexture.create_from_image(Image.create_from_data(SectorTerrain.OBS_N, SectorTerrain.OBS_N, false, Image.FORMAT_R8, t.surface_grid()))
	var obstacle_tex := ImageTexture.create_from_image(Image.create_from_data(SectorTerrain.OBS_N, SectorTerrain.OBS_N, false, Image.FORMAT_R8, t.obstacle_grid()))
	_mask = Image.create_empty(MASK_N, MASK_N, false, Image.FORMAT_R8)
	_mask_tex = ImageTexture.create_from_image(_mask)
	material = ShaderMaterial.new()
	material.shader = load("res://shaders/terrain.gdshader")
	material.set_shader_parameter("world_min", Vector2(SectorLayout.MIN_X, SectorLayout.MIN_Z))
	material.set_shader_parameter("grid_n", float(n))
	material.set_shader_parameter("height_tex", height_tex)
	material.set_shader_parameter("surface_tex", surface_tex)
	material.set_shader_parameter("obstacle_tex", obstacle_tex)
	material.set_shader_parameter("tile_mask", _mask_tex)
	material.set_shader_parameter("noise_tex", MeshKit.noise())
	show_fields(material)
	LandLook.dress(material)
	_tile_material = material.duplicate()
	_tile_material.set_shader_parameter("displaced", false)

## Hands a shader that includes fields.gdshaderinc the parcels of this sector, if it has any.
static func show_fields(mat: ShaderMaterial) -> void:
	var fields := SectorSim.terrain.fields
	mat.set_shader_parameter("parcelled", fields != null)
	if fields != null:
		mat.set_shader_parameter("crop_tex", ImageTexture.create_from_image(fields.image))
		mat.set_shader_parameter("crop_middle", fields.middle)
		mat.set_shader_parameter("crop_yaw", fields.yaw)

func set_wetness(w: float) -> void:
	material.set_shader_parameter("wetness", w)
	_tile_material.set_shader_parameter("wetness", w)
	LandLook.season(material)
	LandLook.season(_tile_material)

func _build_chunks() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(CHUNK_M, CHUNK_M)
	plane.subdivide_width = int(CHUNK_M / SectorTerrain.GRID_M) - 1
	plane.subdivide_depth = plane.subdivide_width
	plane.material = material
	var count := int(SectorLayout.SIZE_M / CHUNK_M)
	var blocks := _build_far_blocks(count)
	var grid := SectorSim.terrain.height_grid()
	var cells := int(CHUNK_M / SectorTerrain.GRID_M)
	for ix in range(count):
		for iz in range(count):
			var mi := MeshInstance3D.new()
			mi.mesh = plane
			mi.position = Vector3(SectorLayout.MIN_X + (ix + 0.5) * CHUNK_M, 0.0, SectorLayout.MIN_Z + (iz + 0.5) * CHUNK_M)
			var low := INF
			var high := -INF
			for k in range(0, cells * cells + cells + 1, 4): # every fourth point is near enough with 8 m to spare
				var h := grid[(iz * cells + k / (cells + 1)) * SectorTerrain.GRID_N + ix * cells + k % (cells + 1)]
				low = minf(low, h)
				high = maxf(high, h)
			mi.custom_aabb = AABB(Vector3(-CHUNK_M * 0.5, low - 8.0, -CHUNK_M * 0.5), Vector3(CHUNK_M, high - low + 16.0, CHUNK_M))
			add_child(mi)
			var block: MeshInstance3D = blocks[Vector2i(ix / FAR_CHUNKS, iz / FAR_CHUNKS)]
			var box := block.custom_aabb
			var under := minf(box.position.y, low - 8.0)
			box.size.y = maxf(box.end.y, high + 8.0) - under
			box.position.y = under
			block.custom_aabb = box
			mi.visibility_parent = mi.get_path_to(block) # drawn only while its block is not

## One coarse sheet for every 16 chunks, shown in their place far from the camera.
func _build_far_blocks(count: int) -> Dictionary:
	var side := CHUNK_M * FAR_CHUNKS
	var plane := PlaneMesh.new()
	plane.size = Vector2(side, side)
	plane.subdivide_width = int(side / (SectorTerrain.GRID_M * 2.0)) - 1
	plane.subdivide_depth = plane.subdivide_width
	plane.material = material
	var blocks := {}
	for ix in range(count / FAR_CHUNKS):
		for iz in range(count / FAR_CHUNKS):
			var mi := MeshInstance3D.new()
			mi.mesh = plane
			var mid := Vector2(SectorLayout.MIN_X + (ix + 0.5) * side, SectorLayout.MIN_Z + (iz + 0.5) * side)
			var h := SectorSim.terrain.base_height_at(mid.x, mid.y)
			mi.position = Vector3(mid.x, 0.0, mid.y)
			mi.custom_aabb = AABB(Vector3(-side * 0.5, h, -side * 0.5), Vector3(side, 0.1, side))
			mi.visibility_range_begin = FAR_FROM_M
			add_child(mi)
			blocks[Vector2i(ix, iz)] = mi
	return blocks

# ------------------------------------------------------------------ dug and shelled ground

func _on_trench_updated(id: String, bp: Dictionary) -> void:
	# Redraw every tenth of the way, not on every shovel load.
	var step := int(float(bp["progress"]) * 10.0)
	if int(_dug_steps.get(id, -1)) == step:
		return
	_dug_steps[id] = step
	if step > 0:
		var a: Vector2 = bp["a"]
		var b: Vector2 = bp["b"]
		_mark(a.min(b) - Vector2(3.0, 3.0), a.max(b) + Vector2(3.0, 3.0))

func _on_crater_added(crater: Dictionary) -> void:
	var p := Vector2(crater["pos"].x, crater["pos"].z)
	var r := float(crater["radius_m"]) * 1.8
	_mark(p - Vector2(r, r), p + Vector2(r, r))

func _on_reset() -> void:
	for mi in _tiles.values():
		mi.queue_free()
	_tiles.clear()
	_dirty.clear()
	_job = {}
	_dug_steps.clear()
	_mask.fill(Color.BLACK)
	_mask_tex.update(_mask)
	_mark_works() # a restored sector comes with its trenches and craters

func _mark(lo: Vector2, hi: Vector2) -> void:
	for tx in range(floori(lo.x / TILE_M), floori(hi.x / TILE_M) + 1):
		for tz in range(floori(lo.y / TILE_M), floori(hi.y / TILE_M) + 1):
			var key := Vector2i(tx, tz)
			if not _dirty.has(key):
				_dirty.append(key)

func _process(_delta: float) -> void:
	if _job.is_empty():
		if _dirty.is_empty():
			return
		_job = {"key": _dirty.pop_front(), "row": 0, "h": PackedFloat32Array(), "base": PackedFloat32Array()}
	var until := Time.get_ticks_usec() + REBUILD_BUDGET_USEC
	while Time.get_ticks_usec() < until:
		if int(_job["row"]) < TILE_N + 2:
			_sample_row(_job)
		else:
			_finish_tile(_job)
			_job = {}
			return

## Samples one extra row and column on each side so tile normals match across seams.
func _sample_row(job: Dictionary) -> void:
	var key: Vector2i = job["key"]
	var z := key.y * TILE_M + (int(job["row"]) - 1) * TILE_STEP_M
	var heights: PackedFloat32Array = job["h"]
	var bases: PackedFloat32Array = job["base"]
	for ix in range(-1, TILE_N + 1):
		var x := key.x * TILE_M + ix * TILE_STEP_M
		heights.append(SectorSim.terrain.height_at(x, z))
		bases.append(SectorSim.terrain.base_height_at(x, z))
	job["h"] = heights
	job["base"] = bases
	job["row"] = int(job["row"]) + 1

func _finish_tile(job: Dictionary) -> void:
	var key: Vector2i = job["key"]
	var h: PackedFloat32Array = job["h"]
	var base: PackedFloat32Array = job["base"]
	var w := TILE_N + 2
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for iz in range(TILE_N):
		for ix in range(TILE_N):
			var i := (iz + 1) * w + ix + 1
			verts.append(Vector3(ix * TILE_STEP_M, h[i], iz * TILE_STEP_M))
			normals.append(Vector3(h[i - 1] - h[i + 1], 2.0 * TILE_STEP_M, h[i - w] - h[i + w]).normalized())
			colors.append(Color(clampf(absf(h[i] - base[i]) * 7.0, 0.0, 1.0), 0.0, 0.0))
			if ix < TILE_N - 1 and iz < TILE_N - 1:
				var v := iz * TILE_N + ix
				indices.append_array([v, v + 1, v + TILE_N, v + 1, v + TILE_N + 1, v + TILE_N])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _tile_material)
	if not _tiles.has(key):
		var mi := MeshInstance3D.new()
		mi.position = Vector3(key.x * TILE_M, 0.0, key.y * TILE_M)
		add_child(mi)
		_tiles[key] = mi
		_mask.set_pixel(key.x + MASK_N / 2, key.y + MASK_N / 2, Color.WHITE)
		_mask_tex.update(_mask)
	_tiles[key].mesh = mesh
