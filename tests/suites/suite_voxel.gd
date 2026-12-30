class_name SuiteVoxel
extends RefCounted
## Deterministic unit & integration tests for Sprint 0 Volumetric 3D Voxel Terrain Engine
## (VoxelWorldData SDF, 3D overhangs/craters/trenches/berms/pads, D20 serialization, and
## VoxelTerrainView native Zylann + pure-GDScript Surface Nets fallback).


func run(t: SceneTree) -> void:
	_test_base_sdf_and_biomes(t)
	_test_carve_sphere_crater_and_rim(t)
	_test_carve_trench_capsule(t)
	_test_carve_bunker_room_3d_overhang(t)
	_test_raise_berm_and_flatten_pad(t)
	_test_serialize_roundtrip_and_d20_defaults(t)
	_test_voxel_terrain_view(t)


func _test_base_sdf_and_biomes(t: SceneTree) -> void:
	# Flat terrain (relief = 0.0) has exact mathematical surface y = 0.0 and SDF = y
	var flat := VoxelWorldData.new(42, "temperate", 0.0)
	t.check(absf(flat.surface_y(0.0, 0.0)) < 0.0001, "Voxel: flat terrain surface_y(0, 0) == 0.0")
	t.check(absf(flat.density_at(Vector3(12.5, 0.0, -7.25))) < 0.0001, "Voxel: flat terrain density_at(surface) == 0.0")
	t.check(is_equal_approx(flat.density_at(Vector3(0.0, 2.5, 0.0)), 2.5), "Voxel: positive SDF above surface is air (+2.5)")
	t.check(is_equal_approx(flat.density_at(Vector3(0.0, -2.5, 0.0)), -2.5), "Voxel: negative SDF below surface is solid (-2.5)")
	t.check(flat.normal_at(Vector3(0.0, 0.0, 0.0)).is_equal_approx(Vector3.UP), "Voxel: flat terrain normal points +Y")

	# Seeded relief across all 5 biomes: surface_y must sit on the zero-crossing of density_at
	var samples: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(45.0, -30.0),
		Vector2(-82.5, 64.0),
		Vector2(130.0, 95.0),
	]
	for biome_name in VoxelWorldData.VALID_BIOMES:
		var w := VoxelWorldData.new(1944, biome_name, 1.0)
		var zero_ok: bool = true
		var sign_ok: bool = true
		for p in samples:
			var sy: float = w.surface_y(p.x, p.y)
			var sd: float = w.density_at(Vector3(p.x, sy, p.y))
			zero_ok = zero_ok and absf(sd) < 0.005
			sign_ok = sign_ok and w.density_at(Vector3(p.x, sy + 0.6, p.y)) > 0.0 and w.density_at(Vector3(p.x, sy - 0.6, p.y)) < 0.0
		t.check(zero_ok, "Voxel: %s surface_y sits on SDF==0 zero-crossing" % biome_name)
		t.check(sign_ok, "Voxel: %s air above surface_y and solid below" % biome_name)

	# Determinism check: identical seed produces bit-identical terrain
	var a := VoxelWorldData.new(7777, "alpine", 1.0)
	var b := VoxelWorldData.new(7777, "alpine", 1.0)
	t.check(
		is_equal_approx(a.surface_y(37.5, -61.2), b.surface_y(37.5, -61.2))
		and is_equal_approx(a.density_at(Vector3(37.5, 10.0, -61.2)), b.density_at(Vector3(37.5, 10.0, -61.2))),
		"Voxel: identical seed reproduces identical SDF and surface_y"
	)

	# River carves depression and road paints MAT_ROAD
	var river := PackedVector2Array([Vector2(-50.0, 0.0), Vector2(50.0, 0.0)])
	var road := PackedVector2Array([Vector2(0.0, -50.0), Vector2(0.0, 50.0)])
	var w_feat := VoxelWorldData.new(100, "temperate", 0.0, river, road)
	t.check(w_feat.surface_y(25.0, 0.0) < -3.5, "Voxel: river polyline carves channel bed below 0.0")
	t.check(w_feat.material_id_at(Vector3(0.0, w_feat.surface_y(0.0, 30.0), 30.0)) == VoxelWorldData.MAT_ROAD, "Voxel: road polyline assigns MAT_ROAD")


func _test_carve_sphere_crater_and_rim(t: SceneTree) -> void:
	var w := VoxelWorldData.new(1944, "temperate", 0.0)
	var emitted: Array[AABB] = []
	w.region_dirtied.connect(func(box: AABB) -> void: emitted.append(box))

	# Sphere radius 3.0 m centered at (10, 0, 10) with 0.6 m raised rim:
	# - Center floor y = 0.0 - 3.0 = -3.0 m
	# - Rim crest at horiz = 3.0 * 1.18 = 3.54 m -> y = +0.6 m
	w.carve_sphere(Vector3(10.0, 0.0, 10.0), 3.0, 0.6)
	var center_y: float = w.surface_y(10.0, 10.0)
	var rim_y: float = w.surface_y(13.54, 10.0)
	var outside_y: float = w.surface_y(25.0, 10.0)

	t.check(absf(center_y - (-3.0)) < 0.01, "Voxel: carve_sphere lowers crater center to -3.0 m (got %.3f)" % center_y)
	t.check(w.density_at(Vector3(10.0, -1.5, 10.0)) > 0.0, "Voxel: crater bowl interior is open air")
	t.check(w.density_at(Vector3(10.0, -3.5, 10.0)) < 0.0, "Voxel: earth beneath crater floor remains solid")
	t.check(absf(rim_y - 0.6) < 0.01, "Voxel: carve_sphere raises crater rim to +0.6 m (got %.3f)" % rim_y)
	t.check(absf(outside_y) < 0.001, "Voxel: ground far outside crater stays untouched")
	t.check(w.material_id_at(Vector3(10.0, -3.0, 10.0)) == VoxelWorldData.MAT_SCORCH, "Voxel: crater bowl material is MAT_SCORCH")
	t.check(emitted.size() == 1 and w.has_dirty_bounds(), "Voxel: carve_sphere emits region_dirtied and queues dirty AABB")
	var consumed: Array[AABB] = w.consume_dirty_bounds()
	t.check(consumed.size() == 1 and not w.has_dirty_bounds(), "Voxel: consume_dirty_bounds drains dirty queue")


func _test_carve_trench_capsule(t: SceneTree) -> void:
	var w := VoxelWorldData.new(1944, "temperate", 0.0)
	# 16 m trench along Z from (0, 0, -8) to (0, 0, 8), width 1.6 m (half_w 0.8), depth 1.5 m, parapet 0.45 m
	w.carve_trench_capsule(Vector3(0.0, 0.0, -8.0), Vector3(0.0, 0.0, 8.0), 1.6, 1.5, 0.45)

	var mid_y: float = w.surface_y(0.0, 0.0)
	var end_y: float = w.surface_y(0.0, 6.0)
	var parapet_y: float = w.surface_y(1.45, 0.0) # half_w (0.8) + 0.65 = 1.45 m
	var beside_y: float = w.surface_y(5.0, 0.0)

	t.check(absf(mid_y - (-1.5)) < 0.01 and absf(end_y - (-1.5)) < 0.01, "Voxel: trench floor is 1.5 m deep along segment (%.3f, %.3f)" % [mid_y, end_y])
	t.check(w.density_at(Vector3(0.0, -0.5, 0.0)) > 0.0, "Voxel: trench interior is walkable open air")
	t.check(not w.is_underground(Vector3(0.0, -0.5, 0.0)), "Voxel: open trench is open to sky (not underground)")
	t.check(w.density_at(Vector3(0.0, -2.0, 0.0)) < 0.0, "Voxel: earth below trench floor is solid")
	t.check(absf(parapet_y - 0.45) < 0.01, "Voxel: trench parapet rises +0.45 m beside lip (got %.3f)" % parapet_y)
	t.check(absf(beside_y) < 0.001 and w.density_at(Vector3(5.0, -0.5, 0.0)) < 0.0, "Voxel: adjacent ground outside trench remains solid")


func _test_carve_bunker_room_3d_overhang(t: SceneTree) -> void:
	var w := VoxelWorldData.new(1944, "temperate", 0.0)
	# Subterranean bunker centered at (20, -3.0, 20), half_extents (3.0, 1.2, 2.5):
	# - Floor y = -4.2 m, Ceiling y = -1.8 m, Concrete roof up to -0.95 m, Natural earth up to 0.0 m
	# - Doorway tunnel punches out along +Z through wall at z = 22.5 m and outer shell at z = 23.15 m
	w.carve_bunker_room(Vector3(20.0, -3.0, 20.0), Vector3(3.0, 1.2, 2.5), 0.0, Vector3(0.0, 0.0, 1.0))

	t.check(absf(w.surface_y(20.0, 20.0)) < 0.01, "Voxel: surface above underground bunker remains intact at y=0")
	t.check(w.density_at(Vector3(20.0, -1.0, 20.0)) < 0.0, "Voxel: bunker has TRUE 3D solid roof overhang (density < 0)")
	t.check(w.density_at(Vector3(20.0, -3.0, 20.0)) > 0.0, "Voxel: bunker interior room is hollow air (density > 0)")
	t.check(w.is_underground(Vector3(20.0, -3.0, 20.0)), "Voxel: standing inside bunker reports is_underground == true")
	t.check(w.density_at(Vector3(20.0, -5.0, 20.0)) < 0.0, "Voxel: bunker floor beneath room is solid (density < 0)")
	t.check(w.density_at(Vector3(20.0, -3.0, 22.5)) > 0.0 and w.density_at(Vector3(20.0, -3.0, 23.3)) > 0.0, "Voxel: bunker doorway tunnel is open along doorway_dir (+Z)")
	t.check(w.density_at(Vector3(20.0, -1.0, 23.0)) < 0.0, "Voxel: doorway tunnel retains solid roof lintel overhead")
	t.check(w.density_at(Vector3(20.0, -3.0, 17.0)) < 0.0, "Voxel: opposite bunker back wall (-Z) remains solid")
	t.check(w.material_id_at(Vector3(20.0, -1.8, 20.0)) == VoxelWorldData.MAT_CONCRETE, "Voxel: bunker interior shell material is MAT_CONCRETE")

	# Rotated 90 deg bunker with doorway facing +X
	w.carve_bunker_room(Vector3(-20.0, -3.0, 0.0), Vector3(3.0, 1.2, 2.5), PI * 0.5, Vector3(1.0, 0.0, 0.0))
	t.check(w.density_at(Vector3(-20.0, -3.0, 0.0)) > 0.0 and w.density_at(Vector3(-20.0, -1.0, 0.0)) < 0.0, "Voxel: rotated bunker preserves hollow room under solid roof")
	t.check(w.density_at(Vector3(-17.0, -3.0, 0.0)) > 0.0 and w.density_at(Vector3(-23.0, -3.0, 0.0)) < 0.0, "Voxel: rotated bunker doorway opens +X while -X wall stays solid")


func _test_raise_berm_and_flatten_pad(t: SceneTree) -> void:
	var flat := VoxelWorldData.new(1944, "temperate", 0.0)
	flat.raise_berm(Vector3(-10.0, 0.0, 0.0), Vector3(-10.0, 0.0, 12.0), 3.0, 1.8)
	var crest_y: float = flat.surface_y(-10.0, 6.0)
	t.check(absf(crest_y - 1.8) < 0.01, "Voxel: raise_berm adds +1.8 m height along centerline (got %.3f)" % crest_y)
	t.check(flat.density_at(Vector3(-10.0, 0.9, 6.0)) < 0.0, "Voxel: raised berm core is solid voxel earth")
	t.check(flat.density_at(Vector3(-10.0, 2.2, 6.0)) > 0.0, "Voxel: space above berm crest is air")
	t.check(absf(flat.surface_y(-7.0, 6.0)) < 0.01, "Voxel: ground outside berm width stays at 0.0")

	var hilly := VoxelWorldData.new(1944, "alpine", 1.0)
	hilly.flatten_pad(Vector3(12.0, 0.0, -8.0), 8.0, 5.0)
	t.check(
		absf(hilly.surface_y(12.0, -8.0) - 5.0) < 0.01
		and absf(hilly.surface_y(16.0, -5.0) - 5.0) < 0.01,
		"Voxel: flatten_pad levels alpine terrain inside radius to exact target_y=5.0"
	)


func _test_serialize_roundtrip_and_d20_defaults(t: SceneTree) -> void:
	var river := PackedVector2Array([Vector2(-40.0, -20.0), Vector2(40.0, -20.0)])
	var road := PackedVector2Array([Vector2(-30.0, 30.0), Vector2(30.0, 30.0)])
	var orig := VoxelWorldData.new(2026, "alpine", 0.85, river, road)
	var gy_crater: float = orig.surface_y(10.0, 10.0)
	orig.carve_sphere(Vector3(10.0, gy_crater, 10.0), 3.2, 0.55)
	var gy_ta: float = orig.surface_y(-12.0, -4.0)
	var gy_tb: float = orig.surface_y(-12.0, 8.0)
	orig.carve_trench_capsule(Vector3(-12.0, gy_ta, -4.0), Vector3(-12.0, gy_tb, 8.0), 1.5, 1.4, 0.4)
	var gy_bunk: float = orig.surface_y(24.0, -6.0)
	orig.carve_bunker_room(Vector3(24.0, gy_bunk - 3.2, -6.0), Vector3(2.8, 1.2, 2.4), 0.4, Vector3(0.0, 0.0, 1.0))
	var gy_berm: float = orig.surface_y(0.0, 18.0)
	orig.raise_berm(Vector3(-6.0, gy_berm, 18.0), Vector3(6.0, gy_berm, 18.0), 2.8, 1.5)
	orig.flatten_pad(Vector3(-25.0, 0.0, -25.0), 6.0, 4.0)

	# Full JSON round-trip (proves SQLite/JSON serialization compatibility)
	var json_text: String = JSON.stringify(orig.serialize())
	var parsed: Variant = JSON.parse_string(json_text)
	t.check(parsed is Dictionary, "Voxel: serialize() produces valid JSON dictionary")

	var restored := VoxelWorldData.new()
	restored.deserialize(parsed as Dictionary)

	var test_pts: Array[Vector3] = [
		Vector3(0.0, 5.0, 0.0),
		Vector3(10.0, gy_crater - 2.0, 10.0),
		Vector3(13.8, gy_crater + 0.2, 10.0),
		Vector3(-12.0, gy_ta - 0.8, 2.0),
		Vector3(24.0, gy_bunk - 3.2, -6.0),
		Vector3(24.0, gy_bunk - 1.0, -6.0),
		Vector3(24.0, gy_bunk - 3.2, -3.0),
		Vector3(0.0, gy_berm + 1.0, 18.0),
		Vector3(-25.0, 4.0, -25.0),
		Vector3(0.0, -1.0, -20.0),
		Vector3(0.0, 8.0, 30.0),
	]
	var density_match: bool = true
	var surface_match: bool = true
	for p in test_pts:
		if absf(orig.density_at(p) - restored.density_at(p)) > 0.0002:
			density_match = false
		if absf(orig.surface_y(p.x, p.z) - restored.surface_y(p.x, p.z)) > 0.0005:
			surface_match = false
	t.check(density_match, "Voxel: serialize -> deserialize reproduces identical density_at()")
	t.check(surface_match, "Voxel: serialize -> deserialize reproduces identical surface_y()")

	# D20 backward compatibility: empty/old save loads clean defaults
	var legacy := VoxelWorldData.new()
	legacy.deserialize({})
	t.check(
		legacy.seed == 1944 and legacy.biome == "temperate" and is_equal_approx(legacy.relief, 1.0) and legacy.edits.is_empty(),
		"D20: VoxelWorldData.deserialize({}) falls back cleanly to safe defaults"
	)


func _test_voxel_terrain_view(t: SceneTree) -> void:
	# 1. Default VoxelTerrainView (uses native Zylann GDExtension if loaded, fallback otherwise)
	var world := VoxelWorldData.new(1944, "temperate", 0.0)
	var view := VoxelTerrainView.new()
	t.root.add_child(view)
	view.bind_world(world)
	t.check(
		view.using_native_voxel_addon() == VoxelTerrainView.is_native_voxel_available(),
		"VoxelView: using_native_voxel_addon() matches ClassDB availability"
	)
	world.carve_sphere(Vector3(4.0, 0.0, 4.0), 2.5, 0.4)
	world.carve_bunker_room(Vector3(-8.0, -3.0, -8.0), Vector3(2.5, 1.2, 2.5), 0.0, Vector3(0.0, 0.0, 1.0))
	var applied: int = view.apply_pending_edits()
	t.check(applied == 2 and not world.has_dirty_bounds(), "VoxelView: apply_pending_edits() processes and drains dirty AABBs")
	t.check(view.get_active_chunk_count() >= 0, "VoxelView: get_active_chunk_count() reports valid non-negative count")
	view.free()

	# 2. Pure-GDScript 3D Surface Nets fallback mesher: verify real 3D bunker overhang mesh & collision
	var fb_world := VoxelWorldData.new(1944, "temperate", 0.0)
	fb_world.carve_bunker_room(Vector3(4.0, -3.0, 4.0), Vector3(2.5, 1.2, 2.5), 0.0, Vector3(0.0, 0.0, 1.0))
	var fb_view := VoxelTerrainView.new()
	fb_view.force_fallback_mesher = true
	fb_view.fallback_chunk_cells = 8
	fb_view.fallback_voxel_size = 1.0
	fb_view.fallback_view_radius_chunks = 1
	t.root.add_child(fb_view)
	fb_view.bind_world(fb_world)
	t.check(not fb_view.using_native_voxel_addon(), "VoxelView fallback: reports using_native_voxel_addon() == false")
	var built_sub: bool = fb_view.rebuild_fallback_chunk(Vector3i(0, -1, 0))
	t.check(built_sub and fb_view.get_active_chunk_count() == 1, "VoxelView fallback: builds 3D volumetric chunk containing ground surface and subterranean bunker")

	# Verify downward-facing ceiling normal inside the bunker chunk (impossible on a 2D heightmap!)
	var min_ny: float = 1.0
	var max_ny: float = -1.0
	var has_collider: bool = false
	for chunk_node in fb_view.get_children():
		var mi: MeshInstance3D = chunk_node.get_node_or_null("Mesh") as MeshInstance3D
		var col: CollisionShape3D = chunk_node.get_node_or_null("Body/Shape") as CollisionShape3D
		if col != null and col.shape is ConcavePolygonShape3D:
			has_collider = true
		if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
			var arrs: Array = mi.mesh.surface_get_arrays(0)
			var nrms: PackedVector3Array = arrs[Mesh.ARRAY_NORMAL]
			for n in nrms:
				min_ny = minf(min_ny, n.y)
				max_ny = maxf(max_ny, n.y)
	t.check(min_ny < -0.5 and max_ny > 0.5, "VoxelView fallback: Surface Nets emits both ground (+Y) and bunker ceiling (-Y) overhang faces (%.2f..%.2f)" % [min_ny, max_ny])
	t.check(has_collider, "VoxelView fallback: attaches ConcavePolygonShape3D physics collision")

	# Apply live crater with raised rim (extends into chunk (0, 0, 0) above y=0)
	fb_world.carve_sphere(Vector3(4.0, 0.0, 4.0), 2.0, 0.65)
	var fb_applied: int = fb_view.apply_pending_edits()
	var built_rim: bool = fb_view.rebuild_fallback_chunk(Vector3i(0, 0, 0))
	t.check(fb_applied >= 1 and not fb_world.has_dirty_bounds() and built_rim and fb_view.get_active_chunk_count() >= 2, "VoxelView fallback: live crater+rim edits remesh touched chunks cleanly")
	fb_view.free()
