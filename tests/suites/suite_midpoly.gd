class_name SuiteMidPoly
extends RefCounted
## Verification suite for Sprint 0 Mid-Poly PBR Materials & Modular Architecture Kit (A1).
## Validates all 22 PBRMaterials presets (256x256 mipmapped anisotropic textures, Sobel
## normal maps, roughness, AO), beveled mid-poly primitives, vehicle/weapon/prop assemblies,
## enterable wall openings with exact BoxShape3D clearance, and all 10x3 Foxhole bunker modules.

const REQUIRED_MATERIALS: Array[String] = [
	"concrete_reinforced",
	"concrete_weathered",
	"timber_planks",
	"corrugated_iron",
	"sandbag_burlap",
	"armor_olive",
	"armor_feldgrau",
	"armor_tan",
	"armor_winter",
	"armor_slate",
	"gunmetal_dark",
	"weapon_wood",
	"rubber_tread",
	"crate_wood",
	"brass_casing",
	"brick_masonry",
	"plaster_wall",
	"dark_glass",
	"barbed_wire_steel",
	"mud_earth",
	"blueprint_ghost_valid",
	"blueprint_ghost_invalid",
]

const REQUIRED_BUNKER_KINDS: Array[String] = [
	"square",
	"corner",
	"ramp",
	"rifle_garrison",
	"mg_garrison",
	"at_garrison",
	"howitzer_garrison",
	"engine_room",
	"observation",
	"core",
]


func run(t: SceneTree) -> void:
	_test_pbr_materials(t)
	_test_beveled_box_and_cylinder(t)
	_test_props_and_vehicle_parts(t)
	_test_enterable_walls_and_colliders(t)
	_test_bunker_modules(t)


func _test_pbr_materials(t: SceneTree) -> void:
	t.check(PBRMaterials.PRESET_KEYS.size() >= 18, "A1: PBRMaterials exposes at least 18 presets (%d)" % PBRMaterials.PRESET_KEYS.size())

	var all_valid := true
	var all_256 := true
	var all_linear_aniso := true
	var all_mipmapped := true
	var all_normals_outward := true

	for key in REQUIRED_MATERIALS:
		t.check(PBRMaterials.has_preset(key), "A1: PBRMaterials includes preset '%s'" % key)
		var mat: StandardMaterial3D = PBRMaterials.get_mat(key)
		if mat == null:
			all_valid = false
			continue

		var tex_ok: bool = (
			mat.albedo_texture is ImageTexture
			and mat.normal_enabled
			and mat.normal_texture is ImageTexture
			and mat.roughness_texture is ImageTexture
			and mat.ao_enabled
			and mat.ao_texture is ImageTexture
		)
		all_valid = all_valid and tex_ok
		if not tex_ok:
			continue

		var alb_tex: ImageTexture = mat.albedo_texture as ImageTexture
		var nrm_tex: ImageTexture = mat.normal_texture as ImageTexture
		var rgh_tex: ImageTexture = mat.roughness_texture as ImageTexture
		var ao_tex: ImageTexture = mat.ao_texture as ImageTexture

		var dims_ok: bool = (
			alb_tex.get_width() == 256 and alb_tex.get_height() == 256
			and nrm_tex.get_width() == 256 and nrm_tex.get_height() == 256
			and rgh_tex.get_width() == 256 and rgh_tex.get_height() == 256
			and ao_tex.get_width() == 256 and ao_tex.get_height() == 256
		)
		all_256 = all_256 and dims_ok

		var filter_ok: bool = (
			mat.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			and mat.texture_filter != BaseMaterial3D.TEXTURE_FILTER_NEAREST
			and mat.texture_filter != BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
		)
		all_linear_aniso = all_linear_aniso and filter_ok

		var alb_img: Image = alb_tex.get_image()
		var nrm_img: Image = nrm_tex.get_image()
		var rgh_img: Image = rgh_tex.get_image()
		var ao_img: Image = ao_tex.get_image()
		all_mipmapped = all_mipmapped and (
			alb_img != null and alb_img.has_mipmaps()
			and nrm_img != null and nrm_img.has_mipmaps()
			and rgh_img != null and rgh_img.has_mipmaps()
			and ao_img != null and ao_img.has_mipmaps()
		)

		if nrm_img != null:
			# Tangent-space normal map Z channel must point outward (blue > 0.5)
			var sample_n: Color = nrm_img.get_pixel(128, 128)
			all_normals_outward = all_normals_outward and (sample_n.b > 0.5)

	t.check(all_valid, "A1: all %d PBR presets instantiate with albedo, normal, roughness, and AO textures" % REQUIRED_MATERIALS.size())
	t.check(all_256, "A1: all PBR procedural texture maps are 256x256")
	t.check(all_linear_aniso, "A1: all PBR presets use linear mipmapped anisotropic filtering (zero pixelation)")
	t.check(all_mipmapped, "A1: all PBR procedural texture images have mipmaps generated")
	t.check(all_normals_outward, "A1: Sobel tangent-space normal maps encode valid outward +Z hemisphere normals")

	# Caching and tint reuse behavior
	var c1: StandardMaterial3D = PBRMaterials.get_mat("concrete_reinforced")
	var c2: StandardMaterial3D = PBRMaterials.get_mat("concrete_reinforced")
	t.check(c1 == c2, "A1: PBRMaterials caches base preset instances")

	var base_olive: StandardMaterial3D = PBRMaterials.get_mat("armor_olive")
	var tinted_olive: StandardMaterial3D = PBRMaterials.get_mat("armor_olive", Color(0.8, 0.75, 0.7))
	t.check(tinted_olive != base_olive and tinted_olive.albedo_texture == base_olive.albedo_texture, "A1: tinted presets clone material without duplicating texture memory")
	t.check(tinted_olive.albedo_color.r < 0.85, "A1: tint multiplies material albedo_color")

	# Translucent presets
	for ghost_key in ["blueprint_ghost_valid", "blueprint_ghost_invalid"]:
		var gmat: StandardMaterial3D = PBRMaterials.get_mat(ghost_key)
		t.check(gmat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and gmat.albedo_color.a < 1.0 and gmat.emission_enabled, "A1: %s is translucent emissive hologram" % ghost_key)
	var glass: StandardMaterial3D = PBRMaterials.get_mat("dark_glass")
	t.check(glass.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and glass.albedo_color.a < 1.0, "A1: dark_glass is translucent")


func _test_beveled_box_and_cylinder(t: SceneTree) -> void:
	# Hand-calculated 26-face chamfered box: 6 flat faces (12 tris) + 12 bevel strips (24 tris) + 8 corners (8 tris) = 44 tris / 132 verts
	# Primitive 6-face box has only 12 tris / 36 verts.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	MidPolyKit.beveled_box(st, Vector3(1.0, 2.0, -3.0), Vector3(2.4, 1.6, 0.8), 0.06)
	st.generate_tangents()
	var mesh: ArrayMesh = st.commit()

	var stats: Dictionary = _inspect_mesh(mesh)
	t.check(int(stats["triangles"]) == 44 and int(stats["triangles"]) > 12, "A1: beveled_box emits 44 triangles (> 12 primitive box tris, got %d)" % int(stats["triangles"]))
	t.check(int(stats["vertices"]) == 132 and int(stats["vertices"]) > 36, "A1: beveled_box emits 132 vertices (> 36 primitive box verts, got %d)" % int(stats["vertices"]))
	t.check(bool(stats["normals_ok"]), "A1: beveled_box has zero NaN/non-unit normals")
	t.check(bool(stats["tangents_ok"]), "A1: beveled_box generates finite MikkTSpace tangents")

	# Expected AABB: center (1, 2, -3) +/- half-size (1.2, 0.8, 0.4) => pos (-0.2, 1.2, -3.4), size (2.4, 1.6, 0.8)
	var aabb: AABB = mesh.get_aabb()
	t.check(aabb.position.distance_to(Vector3(-0.2, 1.2, -3.4)) < 0.005, "A1: beveled_box AABB origin matches exact bounds (%s)" % aabb.position)
	t.check(aabb.size.distance_to(Vector3(2.4, 1.6, 0.8)) < 0.005, "A1: beveled_box AABB size matches exact dimensions (%s)" % aabb.size)

	# Hand-calculated tapered cylinder: segs=16, rings=3 => 16*3*2 side tris + 16*2 cap tris = 128 tris (384 verts)
	var st_cyl := SurfaceTool.new()
	st_cyl.begin(Mesh.PRIMITIVE_TRIANGLES)
	MidPolyKit.cylinder_ringed(st_cyl, Vector3.ZERO, Vector3.FORWARD, 0.20, 0.10, 2.0, 16, 3)
	st_cyl.generate_tangents()
	var cyl_mesh: ArrayMesh = st_cyl.commit()
	var cyl_stats: Dictionary = _inspect_mesh(cyl_mesh)
	t.check(int(cyl_stats["triangles"]) == 128, "A1: cylinder_ringed (16 segs, 3 rings) emits 128 triangles (got %d)" % int(cyl_stats["triangles"]))
	t.check(bool(cyl_stats["normals_ok"]) and bool(cyl_stats["tangents_ok"]), "A1: cylinder_ringed normals and tangents are finite")
	var cyl_aabb: AABB = cyl_mesh.get_aabb()
	t.check(absf(cyl_aabb.size.z - 2.0) < 0.01 and absf(cyl_aabb.size.x - 0.40) < 0.02, "A1: cylinder_ringed AABB matches length 2.0 m and diameter 0.40 m (%s)" % cyl_aabb.size)


func _test_props_and_vehicle_parts(t: SceneTree) -> void:
	# 1. Sandbag course (staggered rounded mid-poly sandbags, far richer than a single flat cube)
	var sandbags: ArrayMesh = MidPolyKit.sandbag_course(4.0, 4, 1.15)
	var sb_stats: Dictionary = _inspect_mesh(sandbags)
	var sb_aabb: AABB = sandbags.get_aabb()
	t.check(sandbags.get_surface_count() >= 1 and int(sb_stats["triangles"]) > 500, "A1: sandbag_course builds staggered individual mid-poly bags (%d tris)" % int(sb_stats["triangles"]))
	t.check(sb_aabb.size.x > 3.5 and sb_aabb.size.y > 0.95 and sb_aabb.size.z > 0.30, "A1: sandbag_course has life-size AABB (%s)" % sb_aabb.size)
	t.check(bool(sb_stats["normals_ok"]) and bool(sb_stats["tangents_ok"]), "A1: sandbag_course normals and tangents are valid")

	# 2. Wooden military supply crate with battens, lid seam, and iron brackets
	var crate: ArrayMesh = MidPolyKit.crate_mesh(Vector3(0.9, 0.55, 0.6), "crate_wood")
	var cr_stats: Dictionary = _inspect_mesh(crate)
	var cr_aabb: AABB = crate.get_aabb()
	t.check(crate.get_surface_count() >= 2 and int(cr_stats["triangles"]) > 200, "A1: crate_mesh builds multi-surface mid-poly crate (%d surfaces, %d tris)" % [crate.get_surface_count(), int(cr_stats["triangles"])])
	t.check(absf(cr_aabb.position.y) < 0.02 and absf(cr_aabb.size.x - 0.90) < 0.08 and absf(cr_aabb.size.y - 0.55) < 0.06, "A1: crate_mesh sits at y=0 with matching dimensions (%s)" % cr_aabb.size)
	t.check(bool(cr_stats["normals_ok"]) and bool(cr_stats["tangents_ok"]), "A1: crate_mesh normals and tangents are valid")

	# 3. 16-sided steel fuel drum with chime rims, rolling ribs, and bung caps
	var drum: ArrayMesh = MidPolyKit.fuel_drum_mesh()
	var dr_stats: Dictionary = _inspect_mesh(drum)
	var dr_aabb: AABB = drum.get_aabb()
	t.check(drum.get_surface_count() >= 2 and int(dr_stats["triangles"]) > 300, "A1: fuel_drum_mesh builds multi-surface ribbed steel drum (%d tris)" % int(dr_stats["triangles"]))
	t.check(absf(dr_aabb.position.y) < 0.02 and absf(dr_aabb.size.y - 0.88) < 0.04 and dr_aabb.size.x > 0.56 and dr_aabb.size.x < 0.64, "A1: fuel_drum_mesh matches 200L drum scale (%s)" % dr_aabb.size)
	t.check(bool(dr_stats["normals_ok"]) and bool(dr_stats["tangents_ok"]), "A1: fuel_drum_mesh normals and tangents are valid")

	# 4. Mid-poly spoked wheel assembly with tire bevel, recessed dish, and lug bolts
	var wheel: ArrayMesh = MidPolyKit.wheel_assembly(
		PBRMaterials.get_mat("rubber_tread"),
		PBRMaterials.get_mat("armor_olive"),
		0.48,
		0.26,
		6
	)
	var wh_stats: Dictionary = _inspect_mesh(wheel)
	var wh_aabb: AABB = wheel.get_aabb()
	t.check(wheel.get_surface_count() >= 2 and int(wh_stats["triangles"]) > 400, "A1: wheel_assembly builds multi-surface spoked wheel (%d tris)" % int(wh_stats["triangles"]))
	t.check(absf(wh_aabb.size.y - 0.96) < 0.06 and absf(wh_aabb.size.x - 0.26) < 0.06, "A1: wheel_assembly AABB matches diameter 0.96 m and width 0.26 m (%s)" % wh_aabb.size)
	t.check(bool(wh_stats["normals_ok"]) and bool(wh_stats["tangents_ok"]), "A1: wheel_assembly normals and tangents are valid")

	# 5. Stepped tank barrel with bore evacuator, recoil collar, and slotted muzzle brake
	var barrel_brake: ArrayMesh = MidPolyKit.tank_barrel(PBRMaterials.get_mat("gunmetal_dark"), 3.2, 0.11, 0.065, true)
	var barrel_plain: ArrayMesh = MidPolyKit.tank_barrel(PBRMaterials.get_mat("gunmetal_dark"), 3.2, 0.11, 0.065, false)
	var bb_stats: Dictionary = _inspect_mesh(barrel_brake)
	var bp_stats: Dictionary = _inspect_mesh(barrel_plain)
	var bb_aabb: AABB = barrel_brake.get_aabb()
	t.check(barrel_brake.get_surface_count() >= 1 and int(bb_stats["triangles"]) > int(bp_stats["triangles"]), "A1: tank_barrel with muzzle brake adds slotted baffle geometry (%d > %d tris)" % [int(bb_stats["triangles"]), int(bp_stats["triangles"])])
	t.check(bb_aabb.position.z < -3.05 and absf(bb_aabb.size.z - 3.2) < 0.10, "A1: tank_barrel extends 3.2 m forward along -Z (%s)" % bb_aabb)
	t.check(bool(bb_stats["normals_ok"]) and bool(bb_stats["tangents_ok"]), "A1: tank_barrel normals and tangents are valid")

	# 6. Ribbed corrugated roof with overhanging eaves and timber purlins
	var roof: ArrayMesh = MidPolyKit.corrugated_roof(5.0, 4.0, 0.45, "corrugated_iron")
	var rf_stats: Dictionary = _inspect_mesh(roof)
	var rf_aabb: AABB = roof.get_aabb()
	t.check(roof.get_surface_count() >= 2 and int(rf_stats["triangles"]) > 300, "A1: corrugated_roof builds ribbed sheeting + timber purlins (%d tris)" % int(rf_stats["triangles"]))
	t.check(rf_aabb.size.x > 5.3 and rf_aabb.size.z > 4.3 and rf_aabb.end.y >= 0.45, "A1: corrugated_roof overhangs footprint and meets pitch height (%s)" % rf_aabb.size)
	t.check(bool(rf_stats["normals_ok"]) and bool(rf_stats["tangents_ok"]), "A1: corrugated_roof normals and tangents are valid")


func _test_enterable_walls_and_colliders(t: SceneTree) -> void:
	for kind in ["solid", "doorway", "firing_slit", "window"]:
		var res: Dictionary = MidPolyKit.enterable_wall_segment(5.0, 2.85, 0.45, kind, "concrete_reinforced")
		var mesh: ArrayMesh = res["mesh"] as ArrayMesh
		var cols: Array = res["colliders"]
		var stats: Dictionary = _inspect_mesh(mesh)
		t.check(mesh != null and mesh.get_surface_count() >= 1 and mesh.get_aabb().get_volume() > 1.0, "A1: enterable_wall_segment('%s') builds valid non-zero mesh" % kind)
		t.check(bool(stats["normals_ok"]) and bool(stats["tangents_ok"]), "A1: enterable_wall_segment('%s') has valid normals & tangents" % kind)
		t.check(not cols.is_empty(), "A1: enterable_wall_segment('%s') emits collider descriptors" % kind)

	# Doorway must split collision into left/right jambs + lintel with clear walkable opening >= 1.1 m wide x >= 2.1 m tall
	var door_res: Dictionary = MidPolyKit.enterable_wall_segment(5.0, 2.85, 0.45, "doorway", "concrete_reinforced")
	var door_cols: Array[Dictionary] = door_res["colliders"]
	t.check(door_cols.size() == 3, "A1: doorway wall splits collision into 3 boxes (left jamb, right jamb, lintel; got %d)" % door_cols.size())

	var left_jamb: Dictionary = {}
	var right_jamb: Dictionary = {}
	var lintel: Dictionary = {}
	for c in door_cols:
		match String(c.get("tag", "")):
			"jamb_left": left_jamb = c
			"jamb_right": right_jamb = c
			"lintel": lintel = c

	t.check(not left_jamb.is_empty() and not right_jamb.is_empty() and not lintel.is_empty(), "A1: doorway exposes jamb_left, jamb_right, and lintel colliders")
	if not left_jamb.is_empty() and not right_jamb.is_empty() and not lintel.is_empty():
		var left_inner_x: float = (left_jamb["center"] as Vector3).x + (left_jamb["size"] as Vector3).x * 0.5
		var right_inner_x: float = (right_jamb["center"] as Vector3).x - (right_jamb["size"] as Vector3).x * 0.5
		var clear_w: float = right_inner_x - left_inner_x
		var clear_h: float = (lintel["center"] as Vector3).y - (lintel["size"] as Vector3).y * 0.5
		t.check(clear_w >= 1.1, "A1: doorway clear walkable width >= 1.1 m (%.2f m)" % clear_w)
		t.check(clear_h >= 2.1, "A1: doorway clear walkable height >= 2.1 m (%.2f m)" % clear_h)

		# Verify ZERO doorway colliders intersect the walkable corridor box
		var walk_aabb := AABB(
			Vector3(left_inner_x + 0.02, 0.02, -0.20),
			Vector3(clear_w - 0.04, clear_h - 0.04, 0.40)
		)
		var corridor_blocked := false
		for c in door_cols:
			var c_center: Vector3 = c["center"]
			var c_size: Vector3 = c["size"]
			var c_aabb := AABB(c_center - c_size * 0.5, c_size)
			if c_aabb.intersects(walk_aabb):
				corridor_blocked = true
		t.check(not corridor_blocked, "A1: doorway colliders leave walkable interior opening completely unobstructed")

	# Firing slit must leave central embrasure clear for bullets/sightlines
	var slit_res: Dictionary = MidPolyKit.enterable_wall_segment(5.0, 2.85, 0.45, "firing_slit", "concrete_reinforced")
	var slit_cols: Array[Dictionary] = slit_res["colliders"]
	t.check(slit_cols.size() == 4, "A1: firing_slit splits collision into 4 boxes (sill, lintel, left/right piers)")
	var slit_bore := AABB(Vector3(-0.35, 1.30, -0.20), Vector3(0.70, 0.18, 0.40))
	var slit_blocked := false
	for c in slit_cols:
		var c_center: Vector3 = c["center"]
		var c_size: Vector3 = c["size"]
		if AABB(c_center - c_size * 0.5, c_size).intersects(slit_bore):
			slit_blocked = true
	t.check(not slit_blocked, "A1: firing_slit leaves clear horizontal embrasure for bullets and sightlines")

	# attach_colliders helper attaches matching StaticBody3D + BoxShape3Ds cleanly
	var holder := Node3D.new()
	var body: StaticBody3D = MidPolyKit.attach_colliders(holder, door_cols, 5)
	t.check(body != null and body.get_parent() == holder, "A1: attach_colliders parents StaticBody3D under target Node3D")
	t.check(body.collision_layer == 5, "A1: attach_colliders preserves requested collision_layer (5)")
	t.check(body.get_child_count() == door_cols.size(), "A1: attach_colliders spawns one CollisionShape3D per descriptor (%d)" % body.get_child_count())
	var shapes_match := true
	for i in range(door_cols.size()):
		var cs: CollisionShape3D = body.get_child(i) as CollisionShape3D
		var box_s: BoxShape3D = cs.shape as BoxShape3D if cs != null else null
		if box_s == null:
			shapes_match = false
		else:
			shapes_match = shapes_match and cs.position.is_equal_approx(door_cols[i]["center"] as Vector3)
			shapes_match = shapes_match and box_s.size.is_equal_approx(door_cols[i]["size"] as Vector3)
	t.check(shapes_match, "A1: attach_colliders BoxShape3D sizes and positions exactly match descriptors")
	holder.free()


func _test_bunker_modules(t: SceneTree) -> void:
	var all_built := true
	var all_aabb_ok := true
	var all_normals_ok := true
	var all_colliders_ok := true

	for kind in REQUIRED_BUNKER_KINDS:
		for tier in [1, 2, 3]:
			var res: Dictionary = MidPolyKit.bunker_module_mesh(kind, tier)
			var mesh: ArrayMesh = res.get("mesh") as ArrayMesh
			var cols: Array = res.get("colliders", [])
			var muzzles: Array = res.get("muzzle_points", [])

			if mesh == null or mesh.get_surface_count() < 1:
				all_built = false
				continue

			var aabb: AABB = mesh.get_aabb()
			if aabb.size.x < 1.5 or aabb.size.y < 1.5 or aabb.size.z < 1.5:
				all_aabb_ok = false

			var stats: Dictionary = _inspect_mesh(mesh)
			if not bool(stats["normals_ok"]) or not bool(stats["tangents_ok"]):
				all_normals_ok = false

			if cols.size() < 2:
				all_colliders_ok = false
			else:
				for desc in cols:
					var sz: Vector3 = desc.get("size", Vector3.ZERO) as Vector3
					if sz.x <= 0.01 or sz.y <= 0.01 or sz.z <= 0.01:
						all_colliders_ok = false

			if kind == "rifle_garrison":
				t.check(muzzles.size() == 3, "A1: rifle_garrison T%d exposes 3 firing arc muzzle points" % tier)
			elif kind in ["mg_garrison", "at_garrison", "howitzer_garrison"]:
				t.check(muzzles.size() >= 1 and (muzzles[0] as Vector3).is_finite(), "A1: %s T%d exposes finite weapon muzzle point" % [kind, tier])

	t.check(all_built, "A1: all 10 bunker module kinds x 3 tiers build non-empty ArrayMesh surfaces")
	t.check(all_aabb_ok, "A1: all 30 bunker module variants have full life-size non-zero 3D AABBs")
	t.check(all_normals_ok, "A1: all 30 bunker module variants have finite unit normals and tangents")
	t.check(all_colliders_ok, "A1: all 30 bunker module variants produce valid positive BoxShape3D colliders")

	# Verify attaching colliders from a complex Tier 3 garrison works cleanly
	var at_res: Dictionary = MidPolyKit.bunker_module_mesh("at_garrison", 3)
	var holder := Node3D.new()
	var body: StaticBody3D = MidPolyKit.attach_colliders(holder, at_res["colliders"], 1)
	t.check(body.get_child_count() == (at_res["colliders"] as Array).size(), "A1: bunker colliders attach cleanly via attach_colliders()")
	holder.free()


## Inspects every surface of an ArrayMesh for triangle/vertex counts, finite unit normals, and finite tangents.
func _inspect_mesh(mesh: ArrayMesh) -> Dictionary:
	var total_verts: int = 0
	var total_tris: int = 0
	var normals_ok: bool = true
	var tangents_ok: bool = true
	if mesh == null or mesh.get_surface_count() == 0:
		return {"vertices": 0, "triangles": 0, "normals_ok": false, "tangents_ok": false}

	for s in range(mesh.get_surface_count()):
		var arrays: Array = mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var tangs: Variant = arrays[Mesh.ARRAY_TANGENT]
		var indices: Variant = arrays[Mesh.ARRAY_INDEX]

		total_verts += verts.size()
		if indices != null and (indices as PackedInt32Array).size() > 0:
			total_tris += (indices as PackedInt32Array).size() / 3
		else:
			total_tris += verts.size() / 3

		if norms.size() != verts.size():
			normals_ok = false
		else:
			for n in norms:
				if not n.is_finite() or absf(n.length() - 1.0) > 0.005:
					normals_ok = false
					break

		if tangs == null or not (tangs is PackedFloat32Array) or (tangs as PackedFloat32Array).size() != verts.size() * 4:
			tangents_ok = false
		else:
			var t_arr: PackedFloat32Array = tangs as PackedFloat32Array
			for f in t_arr:
				if is_nan(f) or is_inf(f):
					tangents_ok = false
					break

	return {
		"vertices": total_verts,
		"triangles": total_tris,
		"normals_ok": normals_ok,
		"tangents_ok": tangents_ok,
	}
