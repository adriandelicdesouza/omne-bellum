class_name VoxelTerrainView
extends Node3D
## Connects VoxelWorldData to real 3D smooth volumetric voxel rendering & collision (docs/13).
##
## Runtime backend selection:
##   1. Native Zylann Voxel Tools GDExtension (VoxelLodTerrain + VoxelMesherTransvoxel +
##      VoxelViewer + dynamic VoxelGeneratorScript + VoxelTool live edits) when the addon
##      is loaded in ClassDB.
##   2. Deterministic pure-GDScript 3D Naive Surface Nets chunked volumetric mesher +
##      ConcavePolygonShape3D physics collision when running headless/CI without the DLL
##      (or when force_fallback_mesher is enabled).
##
## Uses zero compile-time hard types for GDExtension classes so this script parses cleanly
## on CI machines without native voxel binaries. Obeys scripts/world/ boundary (D21).

const SHADER_PATH: String = "res://shaders/voxel_pbr.gdshader"
const SDF_INV_RANGE: float = 0.25
const FALLBACK_BUDGET_USEC: int = 3500
const SPLAT_RES: int = 256
const MAX_PASTE_TILE_VOXELS: int = 32

const CUBE_CORNERS: Array[Vector3i] = [
	Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(0, 1, 0), Vector3i(1, 1, 0),
	Vector3i(0, 0, 1), Vector3i(1, 0, 1), Vector3i(0, 1, 1), Vector3i(1, 1, 1),
]

const CUBE_EDGES: Array[Vector2i] = [
	Vector2i(0, 1), Vector2i(2, 3), Vector2i(4, 5), Vector2i(6, 7),
	Vector2i(0, 2), Vector2i(1, 3), Vector2i(4, 6), Vector2i(5, 7),
	Vector2i(0, 4), Vector2i(1, 5), Vector2i(2, 6), Vector2i(3, 7),
]

@export var view_distance: int = 256
@export var lod_count: int = 4
@export var lod_distance: float = 48.0
@export var mesh_block_size: int = 16
@export var world_half_extent_m: float = 512.0
@export var world_min_y_m: float = -64.0
@export var world_max_y_m: float = 128.0
@export var fallback_chunk_cells: int = 8
@export var fallback_voxel_size: float = 1.0
@export var fallback_view_radius_chunks: int = 3
@export var force_fallback_mesher: bool = false

var material: ShaderMaterial = null

var _world: VoxelWorldData = null
var _viewer_target: Node3D = null
var _using_native: bool = false
var _voxel_terrain: Node3D = null
var _voxel_viewer: Node3D = null
var _voxel_generator: Resource = null
var _synced_edit_count: int = 0
var _edits_pending: bool = false

var _splat_img: Image = null
var _splat_tex: ImageTexture = null
var _splat_origin: Vector2 = Vector2(-256.0, -256.0)
var _splat_world_size: float = 512.0

var _fallback_chunks: Dictionary = {} # Vector3i -> Node3D
var _fallback_queue: Array[Vector3i] = []
var _fallback_queued_set: Dictionary = {} # Vector3i -> bool
var _last_viewer_chunk: Vector3i = Vector3i(999999, 999999, 999999)


static func is_native_voxel_available() -> bool:
	return (
		ClassDB.class_exists(&"VoxelLodTerrain")
		and ClassDB.class_exists(&"VoxelMesherTransvoxel")
		and ClassDB.class_exists(&"VoxelViewer")
	)


func using_native_voxel_addon() -> bool:
	return _using_native


func bind_world(world_data: VoxelWorldData, viewer_target: Node3D = null) -> void:
	_clear_for_rebind()
	_world = world_data
	_viewer_target = viewer_target
	if _world == null:
		return
	if not _world.region_dirtied.is_connected(_on_world_region_dirtied):
		_world.region_dirtied.connect(_on_world_region_dirtied)
	_synced_edit_count = _world.snapshot_all_edits().size()
	_edits_pending = _world.has_dirty_bounds()

	_using_native = (not force_fallback_mesher) and is_native_voxel_available()
	_build_material()

	if _using_native:
		_setup_native_voxel_terrain()
	else:
		_setup_fallback_terrain()


func set_viewer_target(target: Node3D) -> void:
	_viewer_target = target
	_sync_viewer_position()


func set_wetness(value: float) -> void:
	if material != null:
		material.set_shader_parameter("wetness", clampf(value, 0.0, 1.0))


func apply_pending_edits() -> int:
	if _world == null:
		return 0
	var dirty_boxes: Array[AABB] = _world.consume_dirty_bounds()
	_edits_pending = false
	var all_edits: Array[Dictionary] = _world.snapshot_all_edits()
	var new_edits: Array[Dictionary] = []
	if _synced_edit_count < all_edits.size():
		for i in range(_synced_edit_count, all_edits.size()):
			new_edits.append(all_edits[i])
	elif _synced_edit_count > all_edits.size():
		# Edits were cleared or deserialized — re-sync from dirty boxes
		_synced_edit_count = all_edits.size()
	_synced_edit_count = all_edits.size()

	if dirty_boxes.is_empty():
		return 0

	if _using_native:
		_apply_native_edits(dirty_boxes, new_edits)
	else:
		_apply_fallback_edits(dirty_boxes)
	return dirty_boxes.size()


func get_active_chunk_count() -> int:
	if _using_native:
		if _voxel_terrain != null:
			if _voxel_terrain.has_method(&"debug_get_mesh_block_count"):
				return int(_voxel_terrain.call(&"debug_get_mesh_block_count"))
			if _voxel_terrain.has_method(&"get_statistics"):
				var stats: Variant = _voxel_terrain.call(&"get_statistics")
				if stats is Dictionary:
					return int((stats as Dictionary).get("mesh_blocks", 0))
		return 0
	return _fallback_chunks.size()


func _process(_delta: float) -> void:
	if _world == null:
		return
	_sync_viewer_position()
	if _edits_pending or _world.has_dirty_bounds():
		apply_pending_edits()
	if not _using_native:
		_update_fallback_streaming()
		_process_fallback_queue(FALLBACK_BUDGET_USEC)


func _exit_tree() -> void:
	if _world != null and _world.region_dirtied.is_connected(_on_world_region_dirtied):
		_world.region_dirtied.disconnect(_on_world_region_dirtied)
	if _voxel_terrain != null and is_instance_valid(_voxel_terrain):
		if _voxel_terrain.has_method(&"abort_async_edits"):
			_voxel_terrain.call(&"abort_async_edits")


func _on_world_region_dirtied(_bounds: AABB) -> void:
	_edits_pending = true


func _clear_for_rebind() -> void:
	if _world != null and _world.region_dirtied.is_connected(_on_world_region_dirtied):
		_world.region_dirtied.disconnect(_on_world_region_dirtied)
	if _voxel_viewer != null and is_instance_valid(_voxel_viewer):
		if _voxel_viewer.get_parent() == self:
			remove_child(_voxel_viewer)
		_voxel_viewer.free()
	_voxel_viewer = null
	if _voxel_terrain != null and is_instance_valid(_voxel_terrain):
		if _voxel_terrain.has_method(&"abort_async_edits"):
			_voxel_terrain.call(&"abort_async_edits")
		if _voxel_terrain.get_parent() == self:
			remove_child(_voxel_terrain)
		_voxel_terrain.free()
	_voxel_terrain = null
	_voxel_generator = null
	for chunk_node in _fallback_chunks.values():
		if is_instance_valid(chunk_node):
			var n: Node = chunk_node as Node
			if n.get_parent() == self:
				remove_child(n)
			n.free()
	_fallback_chunks.clear()
	_fallback_queue.clear()
	_fallback_queued_set.clear()
	_last_viewer_chunk = Vector3i(999999, 999999, 999999)
	_using_native = false
	_edits_pending = false
	_synced_edit_count = 0


# ------------------------------------------------------------------ shared PBR shader setup

func _build_material() -> void:
	material = ShaderMaterial.new()
	var sh: Shader = load(SHADER_PATH) as Shader
	material.shader = sh
	var biome_idx: int = _world.get_biome_index()
	material.set_shader_parameter("biome_id", biome_idx)
	material.set_shader_parameter("snow_line_y", _world.get_snow_line_y())
	material.set_shader_parameter("snow_amount", 0.92 if _world.biome == "winter" else 0.0)
	material.set_shader_parameter("sand_amount", 0.90 if _world.biome == "arid" else 0.0)
	material.set_shader_parameter("relief_scale", _world.relief)
	material.set_shader_parameter("wetness", 0.45 if _world.biome == "marsh" else 0.25)
	material.set_shader_parameter("use_vertex_material_weights", not _using_native)
	material.set_shader_parameter("use_splat_tex", _using_native)

	if _using_native:
		_init_splat_texture()


func _init_splat_texture() -> void:
	_splat_world_size = world_half_extent_m * 2.0
	_splat_origin = Vector2(-world_half_extent_m, -world_half_extent_m)
	_splat_img = Image.create_empty(SPLAT_RES, SPLAT_RES, false, Image.FORMAT_RGBA8)
	_splat_img.fill(Color(0.0, 0.0, 0.0, 0.0))
	_rasterize_polylines_to_splat()
	for e in _world.snapshot_all_edits():
		_rasterize_aabb_to_splat(e["aabb"] as AABB)
	_splat_tex = ImageTexture.create_from_image(_splat_img)
	material.set_shader_parameter("splat_tex", _splat_tex)
	material.set_shader_parameter("splat_origin", _splat_origin)
	material.set_shader_parameter("splat_world_size", _splat_world_size)


func _rasterize_polylines_to_splat() -> void:
	if _splat_img == null or _world == null:
		return
	var cell_m: float = _splat_world_size / float(SPLAT_RES)
	if _world.road_points.size() >= 2:
		var road_r: float = 4.0
		for i in range(_world.road_points.size() - 1):
			_paint_segment_channel(_world.road_points[i], _world.road_points[i + 1], road_r, 0, cell_m)
	if _world.river_points.size() >= 2:
		var river_r: float = 9.0
		for i in range(_world.river_points.size() - 1):
			_paint_segment_channel(_world.river_points[i], _world.river_points[i + 1], river_r, 3, cell_m)


func _paint_segment_channel(a: Vector2, b: Vector2, radius: float, channel: int, cell_m: float) -> void:
	var lo: Vector2 = a.min(b) - Vector2(radius, radius)
	var hi: Vector2 = a.max(b) + Vector2(radius, radius)
	var x0: int = clampi(floori((lo.x - _splat_origin.x) / cell_m), 0, SPLAT_RES - 1)
	var x1: int = clampi(ceili((hi.x - _splat_origin.x) / cell_m), 0, SPLAT_RES - 1)
	var z0: int = clampi(floori((lo.y - _splat_origin.y) / cell_m), 0, SPLAT_RES - 1)
	var z1: int = clampi(ceili((hi.y - _splat_origin.y) / cell_m), 0, SPLAT_RES - 1)
	for pz in range(z0, z1 + 1):
		var wz: float = _splat_origin.y + (float(pz) + 0.5) * cell_m
		for px in range(x0, x1 + 1):
			var wx: float = _splat_origin.x + (float(px) + 0.5) * cell_m
			var pt := Vector2(wx, wz)
			var d: float = pt.distance_to(Geometry2D.get_closest_point_to_segment(pt, a, b))
			if d <= radius:
				var w: float = 1.0 - smoothstep(radius * 0.55, radius, d)
				var c: Color = _splat_img.get_pixel(px, pz)
				if channel == 0:
					c.r = maxf(c.r, w)
				elif channel == 3:
					c.a = maxf(c.a, w)
				_splat_img.set_pixel(px, pz, c)


func _rasterize_aabb_to_splat(box: AABB) -> void:
	if _splat_img == null or _world == null:
		return
	var cell_m: float = _splat_world_size / float(SPLAT_RES)
	var x0: int = clampi(floori((box.position.x - _splat_origin.x) / cell_m), 0, SPLAT_RES - 1)
	var x1: int = clampi(ceili((box.end.x - _splat_origin.x) / cell_m), 0, SPLAT_RES - 1)
	var z0: int = clampi(floori((box.position.z - _splat_origin.y) / cell_m), 0, SPLAT_RES - 1)
	var z1: int = clampi(ceili((box.end.z - _splat_origin.y) / cell_m), 0, SPLAT_RES - 1)
	for pz in range(z0, z1 + 1):
		var wz: float = _splat_origin.y + (float(pz) + 0.5) * cell_m
		for px in range(x0, x1 + 1):
			var wx: float = _splat_origin.x + (float(px) + 0.5) * cell_m
			var wy: float = _world.surface_y(wx, wz)
			var mat: int = _world.material_id_at(Vector3(wx, wy, wz))
			var c: Color = _splat_img.get_pixel(px, pz)
			if mat == VoxelWorldData.MAT_ROAD:
				c.r = 1.0
			elif mat == VoxelWorldData.MAT_CONCRETE:
				c.g = 1.0
			elif mat == VoxelWorldData.MAT_SCORCH:
				c.b = 1.0
			elif mat == VoxelWorldData.MAT_MUD:
				c.b = maxf(c.b, 0.35)
			elif mat == VoxelWorldData.MAT_SAND and _world.biome != "arid":
				c.a = maxf(c.a, 0.85)
			_splat_img.set_pixel(px, pz, c)


# ------------------------------------------------------------------ native Zylann Voxel Tools backend

func _setup_native_voxel_terrain() -> void:
	var terrain: Node3D = ClassDB.instantiate(&"VoxelLodTerrain") as Node3D
	if terrain == null:
		_using_native = false
		_build_material()
		_setup_fallback_terrain()
		return
	terrain.name = "VoxelLodTerrain"

	var mesher: Resource = ClassDB.instantiate(&"VoxelMesherTransvoxel") as Resource
	if mesher != null:
		_set_if_exists(mesher, &"texturing_mode", 0)
		_set_if_exists(mesher, &"transitions_enabled", true)
		_set_if_exists(terrain, &"mesher", mesher)

	_voxel_generator = _create_native_generator()
	if _voxel_generator != null:
		_set_if_exists(terrain, &"generator", _voxel_generator)

	_set_if_exists(terrain, &"material", material)
	_set_if_exists(terrain, &"material_override", material)
	_set_if_exists(terrain, &"view_distance", view_distance)
	_set_if_exists(terrain, &"lod_count", lod_count)
	_set_if_exists(terrain, &"lod_distance", lod_distance)
	_set_if_exists(terrain, &"mesh_block_size", mesh_block_size)
	_set_if_exists(terrain, &"generate_collisions", true)
	_set_if_exists(terrain, &"collision_enabled", true)
	_set_if_exists(terrain, &"collision_lod_count", 2)
	_set_if_exists(terrain, &"collision_layer", 1)
	_set_if_exists(terrain, &"collision_mask", 1)
	_set_if_exists(terrain, &"full_load_mode_enabled", false)
	var bounds := AABB(
		Vector3(-world_half_extent_m, world_min_y_m, -world_half_extent_m),
		Vector3(world_half_extent_m * 2.0, world_max_y_m - world_min_y_m, world_half_extent_m * 2.0)
	)
	_set_if_exists(terrain, &"voxel_bounds", bounds)
	_set_if_exists(terrain, &"bounds", bounds)

	add_child(terrain)
	_voxel_terrain = terrain

	var viewer: Node3D = ClassDB.instantiate(&"VoxelViewer") as Node3D
	if viewer != null:
		viewer.name = "VoxelViewer"
		_set_if_exists(viewer, &"view_distance", view_distance)
		_set_if_exists(viewer, &"requires_visuals", true)
		_set_if_exists(viewer, &"requires_collisions", true)
		add_child(viewer)
		_voxel_viewer = viewer
		_sync_viewer_position()


func _create_native_generator() -> Resource:
	if not ClassDB.class_exists(&"VoxelGeneratorScript"):
		return null
	var channel_sdf: int = _class_const(&"VoxelBuffer", &"CHANNEL_SDF", 1)
	var channel_sdf_bit: int = 1 << channel_sdf
	var gen_script := GDScript.new()
	gen_script.source_code = """extends VoxelGeneratorScript

const CHANNEL_SDF_ID: int = %d
const USED_MASK: int = %d
const SDF_INV_RANGE: float = %f

var world_data: RefCounted = null

func _get_used_channels_mask() -> int:
	return USED_MASK

func _generate_block(out_buffer: VoxelBuffer, origin_in_voxels: Vector3i, lod: int) -> void:
	if world_data == null:
		out_buffer.fill_f(1.0, CHANNEL_SDF_ID)
		return
	var size: Vector3i = out_buffer.get_size()
	var stride: int = 1 << lod
	var origin_f := Vector3(origin_in_voxels)
	var world_size := Vector3(size * stride)
	var block_aabb := AABB(origin_f, world_size)
	var local_edits: Array = world_data.call(&"snapshot_edits_in_aabb", block_aabb.grow(2.0 * float(stride)))
	var y_bounds: Vector2 = world_data.call(&"estimate_y_range_for_edits", local_edits)
	if origin_f.y > y_bounds.y + float(stride) * 2.0:
		out_buffer.fill_f(1.0, CHANNEL_SDF_ID)
		return
	if origin_f.y + world_size.y < y_bounds.x - float(stride) * 2.0:
		out_buffer.fill_f(-1.0, CHANNEL_SDF_ID)
		return
	var inv_scale: float = SDF_INV_RANGE / float(stride)
	for z in range(size.z):
		var wz: float = origin_f.z + float(z * stride)
		for x in range(size.x):
			var wx: float = origin_f.x + float(x * stride)
			var base_h: float = world_data.call(&"base_height_at", wx, wz)
			for y in range(size.y):
				var wy: float = origin_f.y + float(y * stride)
				var d: float = world_data.call(&"density_at_with_edits", Vector3(wx, wy, wz), base_h, local_edits)
				out_buffer.set_voxel_f(clampf(d * inv_scale, -1.0, 1.0), x, y, z, CHANNEL_SDF_ID)
""" % [channel_sdf, channel_sdf_bit, SDF_INV_RANGE]
	var err: int = gen_script.reload()
	if err != OK:
		push_error("VoxelTerrainView: failed to compile dynamic VoxelGeneratorScript (err=%d)" % err)
		return null
	var gen_inst: Resource = gen_script.new()
	gen_inst.set(&"world_data", _world)
	return gen_inst


func _apply_native_edits(dirty_boxes: Array[AABB], new_edits: Array[Dictionary]) -> void:
	for box in dirty_boxes:
		_rasterize_aabb_to_splat(box)
	if _splat_tex != null and _splat_img != null:
		_splat_tex.update(_splat_img)

	if _voxel_terrain == null or not _voxel_terrain.has_method(&"get_voxel_tool"):
		return
	var vt: RefCounted = _voxel_terrain.call(&"get_voxel_tool") as RefCounted
	if vt == null:
		return

	var channel_sdf: int = _class_const(&"VoxelBuffer", &"CHANNEL_SDF", 1)
	var channel_sdf_bit: int = 1 << channel_sdf
	var mode_add: int = _class_const(&"VoxelTool", &"MODE_ADD", 0)
	var mode_remove: int = _class_const(&"VoxelTool", &"MODE_REMOVE", 1)
	var mode_set: int = _class_const(&"VoxelTool", &"MODE_SET", 2)

	_set_if_exists(vt, &"channel", channel_sdf)
	_set_if_exists(vt, &"sdf_scale", SDF_INV_RANGE)

	# Fast path: single pure spherical carve without rim uses native VoxelTool.do_sphere directly
	if new_edits.size() == 1 and dirty_boxes.size() == 1:
		var e: Dictionary = new_edits[0]
		if String(e.get("type", "")) == "sphere" and float(e.get("rim_height", 0.0)) <= 0.001:
			var box: AABB = dirty_boxes[0]
			if vt.has_method(&"is_area_editable") and bool(vt.call(&"is_area_editable", box)):
				_set_if_exists(vt, &"mode", mode_remove)
				if vt.has_method(&"do_sphere"):
					vt.call(&"do_sphere", e["center"], float(e["radius"]))
				return

	# Exact volumetric sync for compound edits (rims, trenches, bunkers with overhangs, berms, pads)
	var can_paste: bool = vt.has_method(&"paste") and ClassDB.class_exists(&"VoxelBuffer")
	for box in dirty_boxes:
		if vt.has_method(&"is_area_editable") and not bool(vt.call(&"is_area_editable", box)):
			# Unloaded chunks will automatically generate with the edit via VoxelGeneratorScript
			continue
		if can_paste:
			_set_if_exists(vt, &"mode", mode_set)
			_paste_world_aabb_to_native(vt, box, channel_sdf, channel_sdf_bit)
		else:
			_apply_native_primitive_fallback(vt, new_edits, box, mode_add, mode_remove)


func _paste_world_aabb_to_native(vt: RefCounted, box: AABB, channel_sdf: int, channel_sdf_bit: int) -> void:
	var min_i := Vector3i(floori(box.position.x) - 1, floori(box.position.y) - 1, floori(box.position.z) - 1)
	var max_i := Vector3i(ceili(box.end.x) + 1, ceili(box.end.y) + 1, ceili(box.end.z) + 1)
	var local_edits: Array[Dictionary] = _world.snapshot_edits_in_aabb(box.grow(2.0))
	var tz: int = min_i.z
	while tz < max_i.z:
		var sz: int = mini(MAX_PASTE_TILE_VOXELS, max_i.z - tz)
		var ty: int = min_i.y
		while ty < max_i.y:
			var sy: int = mini(MAX_PASTE_TILE_VOXELS, max_i.y - ty)
			var tx: int = min_i.x
			while tx < max_i.x:
				var sx: int = mini(MAX_PASTE_TILE_VOXELS, max_i.x - tx)
				var tile_box := AABB(Vector3(tx, ty, tz), Vector3(sx, sy, sz))
				if not vt.has_method(&"is_area_editable") or bool(vt.call(&"is_area_editable", tile_box)):
					var buf: RefCounted = ClassDB.instantiate(&"VoxelBuffer") as RefCounted
					if buf != null:
						buf.call(&"create", sx, sy, sz)
						for lz in range(sz):
							var wz: float = float(tz + lz)
							for lx in range(sx):
								var wx: float = float(tx + lx)
								var base_h: float = _world.base_height_at(wx, wz)
								for ly in range(sy):
									var wy: float = float(ty + ly)
									var d: float = _world.density_at_with_edits(Vector3(wx, wy, wz), base_h, local_edits)
									buf.call(&"set_voxel_f", clampf(d * SDF_INV_RANGE, -1.0, 1.0), lx, ly, lz, channel_sdf)
						vt.call(&"paste", Vector3i(tx, ty, tz), buf, channel_sdf_bit)
				tx += MAX_PASTE_TILE_VOXELS
			ty += MAX_PASTE_TILE_VOXELS
		tz += MAX_PASTE_TILE_VOXELS


func _apply_native_primitive_fallback(
	vt: RefCounted,
	new_edits: Array[Dictionary],
	box: AABB,
	mode_add: int,
	mode_remove: int
) -> void:
	for e in new_edits:
		var eb: AABB = e["aabb"]
		if not eb.intersects(box):
			continue
		var etype: String = String(e.get("type", ""))
		if etype == "sphere" and vt.has_method(&"do_sphere"):
			_set_if_exists(vt, &"mode", mode_remove)
			vt.call(&"do_sphere", e["center"], float(e["radius"]))
		elif etype == "berm" and vt.has_method(&"do_box"):
			_set_if_exists(vt, &"mode", mode_add)
			vt.call(&"do_box", Vector3i(eb.position.floor()), Vector3i(eb.end.ceil()))
		elif (etype == "trench" or etype == "bunker") and vt.has_method(&"do_box"):
			_set_if_exists(vt, &"mode", mode_remove)
			vt.call(&"do_box", Vector3i(eb.position.floor()), Vector3i(eb.end.ceil()))


func _sync_viewer_position() -> void:
	if _voxel_viewer == null or not is_instance_valid(_voxel_viewer):
		return
	if _viewer_target != null and is_instance_valid(_viewer_target):
		if _viewer_target.is_inside_tree():
			_voxel_viewer.global_position = _viewer_target.global_position
		else:
			_voxel_viewer.position = _viewer_target.position


static func _class_const(cls: StringName, cname: StringName, fallback: int) -> int:
	if ClassDB.class_exists(cls) and ClassDB.class_has_integer_constant(cls, cname):
		return ClassDB.class_get_integer_constant(cls, cname)
	return fallback


static func _set_if_exists(obj: Object, prop: StringName, value: Variant) -> bool:
	for info in obj.get_property_list():
		if StringName(info["name"]) == prop:
			obj.set(prop, value)
			return true
	return false


# ------------------------------------------------------------------ pure-GDScript 3D Surface Nets fallback

func _setup_fallback_terrain() -> void:
	_last_viewer_chunk = Vector3i(999999, 999999, 999999)
	_update_fallback_streaming()


func _chunk_size_m() -> float:
	return float(maxi(fallback_chunk_cells, 4)) * maxf(fallback_voxel_size, 0.25)


func _world_to_chunk(pos: Vector3) -> Vector3i:
	var cs: float = _chunk_size_m()
	return Vector3i(floori(pos.x / cs), floori(pos.y / cs), floori(pos.z / cs))


func _viewer_world_pos() -> Vector3:
	if _viewer_target != null and is_instance_valid(_viewer_target):
		return _viewer_target.global_position if _viewer_target.is_inside_tree() else _viewer_target.position
	return Vector3.ZERO


func _update_fallback_streaming() -> void:
	var vpos: Vector3 = _viewer_world_pos()
	var center_chunk: Vector3i = _world_to_chunk(vpos)
	if center_chunk == _last_viewer_chunk:
		return
	_last_viewer_chunk = center_chunk
	var r: int = maxi(fallback_view_radius_chunks, 1)
	var cs: float = _chunk_size_m()
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var cx: int = center_chunk.x + dx
			var cz: int = center_chunk.z + dz
			var mid_x: float = (float(cx) + 0.5) * cs
			var mid_z: float = (float(cz) + 0.5) * cs
			var surf_cy: int = floori(_world.surface_y(mid_x, mid_z) / cs)
			for dy in range(-1, 2):
				var cc := Vector3i(cx, surf_cy + dy, cz)
				if not _fallback_chunks.has(cc):
					_enqueue_fallback_chunk(cc)


func _enqueue_fallback_chunk(chunk_coord: Vector3i) -> void:
	if _fallback_queued_set.has(chunk_coord):
		return
	_fallback_queued_set[chunk_coord] = true
	_fallback_queue.append(chunk_coord)


func _apply_fallback_edits(dirty_boxes: Array[AABB]) -> void:
	var cs: float = _chunk_size_m()
	var step: float = maxf(fallback_voxel_size, 0.25)
	var immediate: Dictionary = {}
	for box in dirty_boxes:
		var lo := Vector3i(
			floori((box.position.x - step * 2.0) / cs),
			floori((box.position.y - step * 2.0) / cs),
			floori((box.position.z - step * 2.0) / cs)
		)
		var hi := Vector3i(
			floori((box.end.x + step * 2.0) / cs),
			floori((box.end.y + step * 2.0) / cs),
			floori((box.end.z + step * 2.0) / cs)
		)
		for cz in range(lo.z, hi.z + 1):
			for cy in range(lo.y, hi.y + 1):
				for cx in range(lo.x, hi.x + 1):
					var cc := Vector3i(cx, cy, cz)
					if _fallback_chunks.has(cc):
						immediate[cc] = true
					else:
						_enqueue_fallback_chunk(cc)
	for cc in immediate.keys():
		rebuild_fallback_chunk(cc as Vector3i)


func _process_fallback_queue(budget_usec: int) -> void:
	if _fallback_queue.is_empty():
		return
	var deadline: int = Time.get_ticks_usec() + budget_usec
	while not _fallback_queue.is_empty():
		var cc: Vector3i = _fallback_queue.pop_front()
		_fallback_queued_set.erase(cc)
		rebuild_fallback_chunk(cc)
		if Time.get_ticks_usec() >= deadline:
			break


func flush_fallback_queue(max_chunks: int = 32) -> int:
	var built: int = 0
	while not _fallback_queue.is_empty() and built < max_chunks:
		var cc: Vector3i = _fallback_queue.pop_front()
		_fallback_queued_set.erase(cc)
		rebuild_fallback_chunk(cc)
		built += 1
	return built


func rebuild_fallback_chunk(chunk_coord: Vector3i) -> bool:
	if _world == null:
		return false
	var mesh: ArrayMesh = _build_surface_nets_mesh(chunk_coord)
	if mesh == null:
		if _fallback_chunks.has(chunk_coord):
			var old_node: Node = _fallback_chunks[chunk_coord]
			if is_instance_valid(old_node):
				old_node.free()
			_fallback_chunks.erase(chunk_coord)
		return false

	var chunk_root: Node3D
	var mi: MeshInstance3D
	var col_shape: CollisionShape3D
	if _fallback_chunks.has(chunk_coord):
		chunk_root = _fallback_chunks[chunk_coord] as Node3D
		mi = chunk_root.get_node("Mesh") as MeshInstance3D
		col_shape = chunk_root.get_node("Body/Shape") as CollisionShape3D
	else:
		chunk_root = Node3D.new()
		chunk_root.name = "Chunk_%d_%d_%d" % [chunk_coord.x, chunk_coord.y, chunk_coord.z]
		chunk_root.position = Vector3(chunk_coord) * _chunk_size_m()
		mi = MeshInstance3D.new()
		mi.name = "Mesh"
		chunk_root.add_child(mi)
		var body := StaticBody3D.new()
		body.name = "Body"
		body.collision_layer = 1
		body.collision_mask = 1
		col_shape = CollisionShape3D.new()
		col_shape.name = "Shape"
		body.add_child(col_shape)
		chunk_root.add_child(body)
		add_child(chunk_root)
		_fallback_chunks[chunk_coord] = chunk_root

	mi.mesh = mesh
	var faces: PackedVector3Array = mesh.get_faces()
	if not faces.is_empty():
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		col_shape.shape = shape
	else:
		col_shape.shape = null
	return true


## Builds a watertight smooth 3D volumetric Surface Nets mesh for chunk_coord,
## preserving overhangs, bunkers, doorway tunnels, trenches, and craters.
func _build_surface_nets_mesh(chunk_coord: Vector3i) -> ArrayMesh:
	var n: int = maxi(fallback_chunk_cells, 4)
	var step: float = maxf(fallback_voxel_size, 0.25)
	var cs: float = float(n) * step
	var origin: Vector3 = Vector3(chunk_coord) * cs
	var g: int = n + 2
	var g2: int = g * g
	var chunk_box := AABB(origin, Vector3(cs, cs, cs))
	var local_edits: Array[Dictionary] = _world.snapshot_edits_in_aabb(chunk_box.grow(step * 3.0))
	var y_bounds: Vector2 = _world.estimate_y_range_for_edits(local_edits)
	if origin.y > y_bounds.y + step * 2.0 or origin.y + cs + step < y_bounds.x - step * 2.0:
		return null

	var sdf := PackedFloat32Array()
	sdf.resize(g * g * g)
	var has_solid: bool = false
	var has_air: bool = false
	for iz in range(g):
		var wz: float = origin.z + float(iz) * step
		var z_off: int = iz * g2
		for ix in range(g):
			var wx: float = origin.x + float(ix) * step
			var base_h: float = _world.base_height_at(wx, wz)
			for iy in range(g):
				var wy: float = origin.y + float(iy) * step
				var d: float = _world.density_at_with_edits(Vector3(wx, wy, wz), base_h, local_edits)
				sdf[ix + iy * g + z_off] = d
				if d < 0.0:
					has_solid = true
				else:
					has_air = true

	if not has_solid or not has_air:
		return null

	var cdim: int = n + 1
	var cdim2: int = cdim * cdim
	var cell_vert := PackedInt32Array()
	cell_vert.resize(cdim * cdim * cdim)
	cell_vert.fill(-1)

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var corner_vals := PackedFloat32Array()
	corner_vals.resize(8)

	for cz in range(cdim):
		var z0: int = cz * g2
		var z1: int = (cz + 1) * g2
		for cy in range(cdim):
			var y0: int = cy * g
			var y1: int = (cy + 1) * g
			for cx in range(cdim):
				var v000: float = sdf[cx + y0 + z0]
				var v100: float = sdf[cx + 1 + y0 + z0]
				var v010: float = sdf[cx + y1 + z0]
				var v110: float = sdf[cx + 1 + y1 + z0]
				var v001: float = sdf[cx + y0 + z1]
				var v101: float = sdf[cx + 1 + y0 + z1]
				var v011: float = sdf[cx + y1 + z1]
				var v111: float = sdf[cx + 1 + y1 + z1]

				var neg: int = (
					int(v000 < 0.0) + int(v100 < 0.0) + int(v010 < 0.0) + int(v110 < 0.0)
					+ int(v001 < 0.0) + int(v101 < 0.0) + int(v011 < 0.0) + int(v111 < 0.0)
				)
				if neg == 0 or neg == 8:
					continue

				corner_vals[0] = v000
				corner_vals[1] = v100
				corner_vals[2] = v010
				corner_vals[3] = v110
				corner_vals[4] = v001
				corner_vals[5] = v101
				corner_vals[6] = v011
				corner_vals[7] = v111

				var sum_pos := Vector3.ZERO
				var crossings: int = 0
				for edge in CUBE_EDGES:
					var va: float = corner_vals[edge.x]
					var vb: float = corner_vals[edge.y]
					if (va < 0.0) != (vb < 0.0):
						var denom: float = va - vb
						var t: float = clampf(va / denom, 0.0, 1.0) if absf(denom) > 1e-6 else 0.5
						var pa := Vector3(CUBE_CORNERS[edge.x])
						var pb := Vector3(CUBE_CORNERS[edge.y])
						sum_pos += pa.lerp(pb, t)
						crossings += 1
				if crossings == 0:
					continue

				var local_pos: Vector3 = (Vector3(float(cx), float(cy), float(cz)) + sum_pos / float(crossings)) * step
				var gx: float = (v100 - v000) + (v110 - v010) + (v101 - v001) + (v111 - v011)
				var gy: float = (v010 - v000) + (v110 - v100) + (v011 - v001) + (v111 - v101)
				var gz: float = (v001 - v000) + (v101 - v100) + (v011 - v010) + (v111 - v110)
				var nrm := Vector3(gx, gy, gz)
				nrm = nrm.normalized() if nrm.length_squared() > 1e-10 else Vector3.UP

				var wpos: Vector3 = origin + local_pos
				cell_vert[cx + cy * cdim + cz * cdim2] = verts.size()
				verts.append(local_pos)
				normals.append(nrm)
				colors.append(_encode_vertex_color(wpos, nrm))

	if verts.is_empty():
		return null

	var indices := PackedInt32Array()

	# X-edges: (x, y, z) -> (x + 1, y, z)
	for iz in range(1, n + 1):
		for iy in range(1, n + 1):
			for ix in range(0, n):
				var s0: bool = sdf[ix + iy * g + iz * g2] < 0.0
				var s1: bool = sdf[ix + 1 + iy * g + iz * g2] < 0.0
				if s0 == s1:
					continue
				var v00: int = cell_vert[ix + (iy - 1) * cdim + (iz - 1) * cdim2]
				var v10: int = cell_vert[ix + iy * cdim + (iz - 1) * cdim2]
				var v11: int = cell_vert[ix + iy * cdim + iz * cdim2]
				var v01: int = cell_vert[ix + (iy - 1) * cdim + iz * cdim2]
				if v00 < 0 or v10 < 0 or v11 < 0 or v01 < 0:
					continue
				if s0:
					indices.append_array([v00, v01, v11, v00, v11, v10])
				else:
					indices.append_array([v00, v10, v11, v00, v11, v01])

	# Y-edges: (x, y, z) -> (x, y + 1, z)
	for iz in range(1, n + 1):
		for iy in range(0, n):
			for ix in range(1, n + 1):
				var s0: bool = sdf[ix + iy * g + iz * g2] < 0.0
				var s1: bool = sdf[ix + (iy + 1) * g + iz * g2] < 0.0
				if s0 == s1:
					continue
				var v00: int = cell_vert[(ix - 1) + iy * cdim + (iz - 1) * cdim2]
				var v10: int = cell_vert[ix + iy * cdim + (iz - 1) * cdim2]
				var v11: int = cell_vert[ix + iy * cdim + iz * cdim2]
				var v01: int = cell_vert[(ix - 1) + iy * cdim + iz * cdim2]
				if v00 < 0 or v10 < 0 or v11 < 0 or v01 < 0:
					continue
				if s0:
					indices.append_array([v00, v10, v11, v00, v11, v01])
				else:
					indices.append_array([v00, v01, v11, v00, v11, v10])

	# Z-edges: (x, y, z) -> (x, y, z + 1)
	for iz in range(0, n):
		for iy in range(1, n + 1):
			for ix in range(1, n + 1):
				var s0: bool = sdf[ix + iy * g + iz * g2] < 0.0
				var s1: bool = sdf[ix + iy * g + (iz + 1) * g2] < 0.0
				if s0 == s1:
					continue
				var v00: int = cell_vert[(ix - 1) + (iy - 1) * cdim + iz * cdim2]
				var v10: int = cell_vert[ix + (iy - 1) * cdim + iz * cdim2]
				var v11: int = cell_vert[ix + iy * cdim + iz * cdim2]
				var v01: int = cell_vert[(ix - 1) + iy * cdim + iz * cdim2]
				if v00 < 0 or v10 < 0 or v11 < 0 or v01 < 0:
					continue
				if s0:
					indices.append_array([v00, v01, v11, v00, v11, v10])
				else:
					indices.append_array([v00, v10, v11, v00, v11, v01])

	if indices.is_empty():
		return null

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if material != null:
		mesh.surface_set_material(0, material)
	return mesh


func _encode_vertex_color(wpos: Vector3, nrm: Vector3) -> Color:
	var mat: int = _world.material_id_at(wpos)
	var w_road: float = 1.0 if mat == VoxelWorldData.MAT_ROAD else 0.0
	var w_concrete: float = 1.0 if mat == VoxelWorldData.MAT_CONCRETE else 0.0
	var w_scorch: float = 1.0 if mat == VoxelWorldData.MAT_SCORCH else (0.38 if mat == VoxelWorldData.MAT_MUD else 0.0)
	var ao: float = 1.0
	if _world.is_underground(wpos + nrm * 0.25):
		ao = 0.58
	elif nrm.y < 0.35:
		ao = 0.82
	return Color(w_road, w_concrete, w_scorch, ao)
