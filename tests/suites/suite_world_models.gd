class_name SuiteWorldModels
extends RefCounted
## Verification suite for BuildingModels (all 38 BaseCatalog structures + BaseBuilder sync)
## and VehicleModels (all 8 ItemCatalog vehicle rigs + articulated pose & sync manager).
## Expected values are derived by hand from catalog specs and deterministic geometry math.

const ENTERABLE_BUILDINGS: Array[String] = [
	"town_hall",
	"relic_base",
	"fob",
	"barracks",
	"armory",
	"field_hospital",
	"command_post",
]


func run(t: SceneTree) -> void:
	_test_all_38_structures_across_states(t)
	_test_enterable_buildings_and_interiors(t)
	_test_linear_scaling_and_caching(t)
	_test_live_builder_manager_and_ghost(t)
	_test_all_8_vehicle_rigs_and_pose(t)
	_test_vehicle_sync_manager(t)


func _test_all_38_structures_across_states(t: SceneTree) -> void:
	BuildingModels.clear_cache()
	var ids: Array[String] = BaseCatalog.all_ids()
	t.check(ids.size() == 38, "WorldModels: BaseCatalog exposes all 38 structures (got %d)" % ids.size())

	var all_blueprints_ok := true
	var all_blueprints_no_col := true
	var all_built_ok := true
	var all_built_has_col := true
	var all_ruined_ok := true
	var tier_variants_checked: int = 0

	for def_id in ids:
		var def: Dictionary = BaseCatalog.get_def(def_id)
		var max_t: int = int(def["max_tier"])

		# 1. Blueprint state: valid translucent AABB & normals, ZERO solid blocking collision
		var bp_node: Node3D = BuildingModels.build_structure_node(def_id, 1, "blueprint", 0.0, 6.0, "armor_olive")
		var bp_stats: Dictionary = _inspect_subtree_meshes(bp_node)
		var bp_cols: Array[CollisionShape3D] = _collect_collision_shapes(bp_node)
		var bp_bodies: Array[StaticBody3D] = _collect_static_bodies(bp_node)
		var bp_shell: MeshInstance3D = bp_node.get_node_or_null("StructureVisual/BlueprintShell") as MeshInstance3D
		var bp_ghost_ok: bool = (
			bp_shell != null
			and bp_shell.material_override == PBRMaterials.get_mat("blueprint_ghost_valid")
		)
		if (
			int(bp_stats["mesh_count"]) < 1
			or int(bp_stats["triangles"]) < 12
			or not bool(bp_stats["aabb_ok"])
			or not bool(bp_stats["normals_ok"])
			or not bool(bp_stats["tangents_ok"])
			or not bp_ghost_ok
		):
			all_blueprints_ok = false
		if not bp_cols.is_empty() or not bp_bodies.is_empty():
			all_blueprints_no_col = false
		bp_node.free()

		# 2. Built state across every valid tier (T1, T2/T3 where supported)
		for tier in range(1, max_t + 1):
			tier_variants_checked += 1
			var built_node: Node3D = BuildingModels.build_structure_node(def_id, tier, "built", 1.0, 6.0, "armor_olive")
			var b_stats: Dictionary = _inspect_subtree_meshes(built_node)
			var b_cols: Array[CollisionShape3D] = _collect_collision_shapes(built_node)
			if (
				int(b_stats["mesh_count"]) < 1
				or int(b_stats["triangles"]) < 24
				or not bool(b_stats["aabb_ok"])
				or not bool(b_stats["normals_ok"])
				or not bool(b_stats["tangents_ok"])
			):
				all_built_ok = false
			var cols_valid: bool = not b_cols.is_empty()
			for cs in b_cols:
				var bs: BoxShape3D = cs.shape as BoxShape3D
				if bs == null or bs.size.x <= 0.01 or bs.size.y <= 0.01 or bs.size.z <= 0.01:
					cols_valid = false
			if not cols_valid:
				all_built_has_col = false
			built_node.free()

		# 3. Ruined state: rubble geometry + low collider
		var ruin_node: Node3D = BuildingModels.build_structure_node(def_id, 1, "ruined", 1.0, 6.0, "armor_olive")
		var r_stats: Dictionary = _inspect_subtree_meshes(ruin_node)
		var r_cols: Array[CollisionShape3D] = _collect_collision_shapes(ruin_node)
		var r_col_low: bool = not r_cols.is_empty()
		for cs in r_cols:
			var bs: BoxShape3D = cs.shape as BoxShape3D
			if bs == null or bs.size.y <= 0.05 or bs.size.y > 1.5:
				r_col_low = false
		if (
			int(r_stats["mesh_count"]) < 1
			or not bool(r_stats["aabb_ok"])
			or not bool(r_stats["normals_ok"])
			or not bool(r_stats["tangents_ok"])
			or not r_col_low
		):
			all_ruined_ok = false
		ruin_node.free()

	t.check(all_blueprints_ok, "WorldModels: all 38 structures build valid translucent blueprint meshes with finite unit normals")
	t.check(all_blueprints_no_col, "WorldModels: all 38 blueprints have zero solid blocking StaticBody3D colliders")
	t.check(all_built_ok and tier_variants_checked >= 70, "WorldModels: all %d built tier variants (T1-T3) have valid AABBs, finite unit normals, and tangents" % tier_variants_checked)
	t.check(all_built_has_col, "WorldModels: all 38 built structures attach positive BoxShape3D colliders")
	t.check(all_ruined_ok, "WorldModels: all 38 ruined structures build valid rubble meshes with low colliders")

	# Progressive construction rise & timber scaffolding when build_progress < 1.0
	# Hand calculation: lerpf(0.25, 1.0, 0.45) = 0.25 + 0.75 * 0.45 = 0.5875
	var partial: Node3D = BuildingModels.build_structure_node("barracks", 1, "upgrading", 0.45, 6.0, "armor_olive")
	var vis: Node3D = partial.get_node_or_null("StructureVisual") as Node3D
	var scaf: MeshInstance3D = partial.get_node_or_null("Scaffolding") as MeshInstance3D
	t.check(vis != null and absf(vis.scale.y - 0.5875) < 0.001, "WorldModels: partial build_progress 0.45 scales StructureVisual.y to 0.5875")
	t.check(scaf != null and scaf.mesh != null and scaf.mesh.get_surface_count() >= 1, "WorldModels: upgrading/partial structure attaches timber Scaffolding mesh")
	var scaf_stats: Dictionary = _inspect_mesh(scaf.mesh as ArrayMesh)
	t.check(bool(scaf_stats["normals_ok"]) and bool(scaf_stats["tangents_ok"]), "WorldModels: timber Scaffolding mesh has valid normals and tangents")
	partial.free()


func _test_enterable_buildings_and_interiors(t: SceneTree) -> void:
	for def_id in ENTERABLE_BUILDINGS:
		var def: Dictionary = BaseCatalog.get_def(def_id)
		var fp: Vector2 = def["footprint_m"] as Vector2
		var node: Node3D = BuildingModels.build_structure_node(def_id, 1, "built", 1.0, 6.0, "armor_olive")

		var interior: Node3D = node.get_node_or_null("StructureVisual/InteriorProps") as Node3D
		t.check(interior != null and interior.get_child_count() >= 1, "WorldModels: enterable '%s' populates InteriorProps children" % def_id)
		if interior != null:
			var int_stats: Dictionary = _inspect_subtree_meshes(interior)
			t.check(int(int_stats["triangles"]) > 100 and bool(int_stats["normals_ok"]), "WorldModels: enterable '%s' interior props have rich mid-poly geometry (%d tris)" % [def_id, int(int_stats["triangles"])])

		var cols: Array[CollisionShape3D] = _collect_collision_shapes(node)
		t.check(cols.size() >= 8, "WorldModels: enterable '%s' uses decomposed wall/interior colliders (%d shapes)" % [def_id, cols.size()])

		# Verify front doorway walkable corridor (0.84 m wide x 1.95 m tall through front wall at z = -fp.y/2) is unobstructed
		var corridor := AABB(
			Vector3(-0.42, 0.10, -fp.y * 0.5 - 0.10),
			Vector3(0.84, 1.95, 0.70)
		)
		var blocked := false
		for cs in cols:
			var bs: BoxShape3D = cs.shape as BoxShape3D
			if bs == null:
				continue
			var box_aabb: AABB = _collider_aabb(cs)
			if box_aabb.intersects(corridor):
				blocked = true
				break
		t.check(not blocked, "WorldModels: enterable '%s' front doorway corridor is unobstructed for walking inside" % def_id)
		node.free()


func _test_linear_scaling_and_caching(t: SceneTree) -> void:
	# Linear structures scale smoothly along local Z with length_m
	for lin_id in ["trench", "sandbag_wall", "barbed_wire", "tank_traps"]:
		var n6: Node3D = BuildingModels.build_structure_node(lin_id, 1, "built", 1.0, 6.0, "armor_olive")
		var n12: Node3D = BuildingModels.build_structure_node(lin_id, 1, "built", 1.0, 12.0, "armor_olive")
		var a6: AABB = _combined_aabb(n6)
		var a12: AABB = _combined_aabb(n12)
		t.check(a12.size.z > a6.size.z + 4.5, "WorldModels: linear '%s' scales Z extent with length_m (6 m -> %.2f m, 12 m -> %.2f m)" % [lin_id, a6.size.z, a12.size.z])
		n6.free()
		n12.free()

	# Mesh cache reuse verification
	BuildingModels.clear_cache()
	var r1: Node3D = BuildingModels.build_structure_node("refinery", 1, "built", 1.0, 6.0, "armor_olive")
	var cache_after_first: int = BuildingModels.get_cache_size()
	var r2: Node3D = BuildingModels.build_structure_node("refinery", 1, "built", 1.0, 6.0, "armor_olive")
	var cache_after_second: int = BuildingModels.get_cache_size()
	var m1: Mesh = (r1.get_node("StructureVisual/MainMesh") as MeshInstance3D).mesh
	var m2: Mesh = (r2.get_node("StructureVisual/MainMesh") as MeshInstance3D).mesh
	t.check(cache_after_first == 1 and cache_after_second == 1, "WorldModels: repeated structure builds hit cache without growing cache size")
	t.check(m1 != null and m1 == m2, "WorldModels: cached ArrayMesh instance is shared across repeated structure builds")
	r1.free()
	r2.free()


func _test_live_builder_manager_and_ghost(t: SceneTree) -> void:
	var mgr := BuildingModels.new()
	var builder := BaseBuilder.new()
	var voxel := VoxelWorldData.new(1944, "temperate", 0.0)
	mgr.bind_builder(builder, voxel)
	t.check(mgr.get_node_count() == 0, "WorldModels: freshly bound BuildingModels starts with 0 nodes")

	# 1. Place blueprint -> signal spawns blueprint node with zero colliders
	var placed: Dictionary = builder.place_blueprint("bunker_square", "friendly", Vector2i.ZERO, Vector3(10.0, 0.0, -5.0), 0.0)
	t.check(bool(placed["ok"]), "WorldModels: BaseBuilder places bunker_square blueprint")
	var sid: String = String(placed["id"])
	t.check(mgr.get_node_count() == 1, "WorldModels: structure_placed signal spawns 1 node")
	var n_bp: Node3D = mgr.get_structure_node(sid)
	t.check(n_bp != null and String(n_bp.get_meta("state", "")) == "blueprint", "WorldModels: spawned node tracks blueprint state")
	t.check(_collect_static_bodies(n_bp).is_empty(), "WorldModels: live blueprint node has no blocking colliders")

	# 2. Complete construction -> structure_updated transitions node to built + colliders
	var work_res: Dictionary = builder.work_structure(sid, 200.0, {})
	t.check(bool(work_res["completed"]), "WorldModels: bunker_square completes T1 shovel work")
	var n_built: Node3D = mgr.get_structure_node(sid)
	t.check(n_built != null and String(n_built.get_meta("state", "")) == "built", "WorldModels: structure_updated transitions node to built")
	t.check(not _collect_collision_shapes(n_built).is_empty(), "WorldModels: built structure node attaches colliders")

	# 3. Start upgrade -> upgrading state with scaffolding
	var upg_res: Dictionary = builder.start_upgrade(sid, 2)
	t.check(bool(upg_res["ok"]), "WorldModels: bunker_square starts T2 upgrade")
	var n_upg: Node3D = mgr.get_structure_node(sid)
	t.check(n_upg != null and String(n_upg.get_meta("state", "")) == "upgrading" and n_upg.get_node_or_null("Scaffolding") != null, "WorldModels: upgrading structure shows Scaffolding")

	# 4. Destroy -> ruined state
	builder.damage_structure(sid, 99999.0)
	var n_ruin: Node3D = mgr.get_structure_node(sid)
	t.check(n_ruin != null and String(n_ruin.get_meta("state", "")) == "ruined", "WorldModels: structure_destroyed transitions node to ruined")

	# 5. Linear trench from (20, 0, 0) to (32, 0, 0) -> midpoint (26, 0, 0), length 12 m, yaw -PI/2
	var tr_res: Dictionary = builder.place_blueprint("trench", "friendly", Vector2i.ZERO, Vector3(20.0, 0.0, 0.0), 0.0, Vector3(32.0, 0.0, 0.0))
	t.check(bool(tr_res["ok"]) and mgr.get_node_count() == 2, "WorldModels: linear trench blueprint spawns 2nd managed node")
	var tr_node: Node3D = mgr.get_structure_node(String(tr_res["id"]))
	t.check(tr_node != null and tr_node.position.distance_to(Vector3(26.0, 0.0, 0.0)) < 0.02, "WorldModels: linear trench centers at hand-calculated midpoint (26, 0, 0)")
	t.check(tr_node != null and absf(tr_node.rotation.y - (-PI * 0.5)) < 0.01, "WorldModels: eastbound linear trench aligns yaw to -PI/2")
	t.check(tr_node != null and absf(float(tr_node.get_meta("length_m", 0.0)) - 12.0) < 0.1, "WorldModels: linear trench length resolves to 12.0 m")

	# 6. Placement ghost valid / invalid toggle & hide
	mgr.show_placement_ghost("armory", Vector3(40.0, 2.0, 10.0), 0.5, Vector3.ZERO, true)
	t.check(mgr.is_ghost_visible(), "WorldModels: show_placement_ghost reveals ghost")
	t.check(mgr.get_node_count() == 2, "WorldModels: placement ghost is excluded from managed structure node count")
	var ghost: Node3D = mgr.get_ghost_node()
	var g_shell: MeshInstance3D = ghost.get_node_or_null("StructureVisual/BlueprintShell") as MeshInstance3D if ghost != null else null
	t.check(g_shell != null and g_shell.material_override == PBRMaterials.get_mat("blueprint_ghost_valid"), "WorldModels: valid placement ghost uses blueprint_ghost_valid")

	mgr.show_placement_ghost("armory", Vector3(40.0, 2.0, 10.0), 0.5, Vector3.ZERO, false)
	t.check(g_shell != null and g_shell.material_override == PBRMaterials.get_mat("blueprint_ghost_invalid"), "WorldModels: invalid placement ghost switches to blueprint_ghost_invalid")

	mgr.hide_placement_ghost()
	t.check(not mgr.is_ghost_visible(), "WorldModels: hide_placement_ghost hides ghost")

	mgr.clear_all()
	t.check(mgr.get_node_count() == 0, "WorldModels: clear_all removes all structure nodes")
	mgr.free()


func _test_all_8_vehicle_rigs_and_pose(t: SceneTree) -> void:
	VehicleModels.clear_cache()
	var bp_keys: Array = ItemCatalog.VEHICLE_BLUEPRINTS.keys()
	t.check(bp_keys.size() == 8, "VehicleModels: ItemCatalog defines all 8 vehicle blueprints (got %d)" % bp_keys.size())

	var all_hierarchy_ok := true
	var all_meshes_ok := true
	var all_colliders_ok := true

	for raw_bp in bp_keys:
		var bp_id: String = String(raw_bp)
		var rig: Node3D = VehicleModels.build_vehicle_rig(bp_id, "armor_olive")

		var hull: MeshInstance3D = rig.get_node_or_null("Hull") as MeshInstance3D
		var wheels: Node3D = rig.get_node_or_null("Wheels") as Node3D
		var turret: Node3D = rig.get_node_or_null("Turret") as Node3D
		var barrel: Node3D = turret.get_node_or_null("Barrel") as Node3D if turret != null else null
		var muzzle: Marker3D = barrel.get_node_or_null("Muzzle") as Marker3D if barrel != null else null
		var cargo: Node3D = rig.get_node_or_null("CargoBay") as Node3D
		var collider: StaticBody3D = rig.get_node_or_null("Collider") as StaticBody3D

		var hier_ok: bool = (
			hull != null and hull.mesh != null
			and wheels != null and wheels.get_child_count() >= 2
			and turret != null and barrel != null and muzzle != null
			and cargo != null and collider != null
		)
		if not hier_ok:
			all_hierarchy_ok = false

		var stats: Dictionary = _inspect_subtree_meshes(rig)
		if (
			int(stats["triangles"]) < 200
			or not bool(stats["aabb_ok"])
			or not bool(stats["normals_ok"])
			or not bool(stats["tangents_ok"])
		):
			all_meshes_ok = false

		if collider == null or collider.get_child_count() < 1:
			all_colliders_ok = false
		else:
			for ci in range(collider.get_child_count()):
				var cs: CollisionShape3D = collider.get_child(ci) as CollisionShape3D
				var bs: BoxShape3D = cs.shape as BoxShape3D if cs != null else null
				if bs == null or bs.size.x <= 0.1 or bs.size.y <= 0.1 or bs.size.z <= 0.1:
					all_colliders_ok = false

		if bp_id == "medium_tank":
			var road_wheels: int = 0
			for wchild in wheels.get_children():
				if String(wchild.name).begins_with("Wheel_"):
					road_wheels += 1
			t.check(road_wheels == 12, "VehicleModels: medium_tank has 6 road wheels per side (12 total, got %d)" % road_wheels)
			t.check(wheels.get_node_or_null("TrackLeft") != null and wheels.get_node_or_null("TrackRight") != null, "VehicleModels: medium_tank builds left & right armored tracks")
			t.check(muzzle != null and muzzle.position.z < -3.0, "VehicleModels: medium_tank cannon Muzzle extends forward along -Z (%.2f m)" % (muzzle.position.z if muzzle != null else 0.0))
			t.check(int(stats["triangles"]) > 2000, "VehicleModels: medium_tank has rich mid-poly detail (%d tris)" % int(stats["triangles"]))
		elif bp_id == "harvester":
			var dl: MeshInstance3D = cargo.get_node_or_null("Grinder/DrumLeft") as MeshInstance3D
			var dr: MeshInstance3D = cargo.get_node_or_null("Grinder/DrumRight") as MeshInstance3D
			t.check(dl != null and dr != null and dl.position.z < -2.0 and dr.position.z < -2.0, "VehicleModels: harvester mounts dual front Grinder drums")

		rig.free()

	t.check(all_hierarchy_ok, "VehicleModels: all 8 vehicle rigs expose Hull/Wheels/Turret/Barrel/Muzzle/CargoBay/Collider")
	t.check(all_meshes_ok, "VehicleModels: all 8 vehicle rigs have valid non-zero AABBs, finite unit normals, and tangents")
	t.check(all_colliders_ok, "VehicleModels: all 8 vehicle rigs attach valid positive BoxShape3D Colliders")

	# Articulated pose, cargo crates, and damage/destroyed visual state updates
	var tank: Node3D = VehicleModels.build_vehicle_rig("medium_tank", "armor_olive")
	VehicleModels.update_rig_pose(tank, Vector3(12.0, 3.5, -8.0), 0.75, 1.20, 0.25, 2.40, 2, false, false)
	var t_turret: Node3D = tank.get_node("Turret") as Node3D
	var t_barrel: Node3D = t_turret.get_node("Barrel") as Node3D
	var t_wheel: Node3D = tank.get_node("Wheels/Wheel_L_0") as Node3D
	var t_hull: MeshInstance3D = tank.get_node("Hull") as MeshInstance3D
	t.check(tank.position.is_equal_approx(Vector3(12.0, 3.5, -8.0)), "VehicleModels: update_rig_pose sets world position")
	t.check(absf(tank.rotation.y - 0.75) < 0.001, "VehicleModels: update_rig_pose sets hull yaw")
	t.check(absf(t_turret.rotation.y - 1.20) < 0.001, "VehicleModels: update_rig_pose rotates Turret yaw")
	t.check(absf(t_barrel.rotation.x - 0.25) < 0.001, "VehicleModels: update_rig_pose elevates Barrel pitch")
	t.check(absf(t_wheel.rotation.x - 2.40) < 0.001, "VehicleModels: update_rig_pose spins Wheels around X axle")
	t.check(int(tank.get_meta("visible_crates", -1)) == 2, "VehicleModels: medium_tank shows 2 stowage crates")

	# Damaged -> Destroyed -> Intact material transitions
	VehicleModels.update_rig_pose(tank, Vector3(12.0, 3.5, -8.0), 0.75, 1.20, 0.25, 2.40, 2, true, false)
	t.check(String(tank.get_meta("visual_state", "")) == "damaged" and t_hull.get_surface_override_material(0) != null, "VehicleModels: damaged state applies worn surface override")
	VehicleModels.update_rig_pose(tank, Vector3(12.0, 3.5, -8.0), 0.75, 1.20, 0.25, 2.40, 2, false, true)
	t.check(String(tank.get_meta("visual_state", "")) == "destroyed" and t_hull.material_override != null, "VehicleModels: destroyed state applies scorched wreck override")
	t.check(int(tank.get_meta("visible_crates", -1)) == 0, "VehicleModels: destroyed state hides cargo crates")
	VehicleModels.update_rig_pose(tank, Vector3(12.0, 3.5, -8.0), 0.75, 1.20, 0.25, 2.40, 1, false, false)
	t.check(String(tank.get_meta("visual_state", "")) == "intact" and t_hull.material_override == null, "VehicleModels: returning to intact clears wreck overrides")
	tank.free()

	# Logistics truck crate stacking visibility
	var truck: Node3D = VehicleModels.build_vehicle_rig("logi_truck", "armor_olive")
	VehicleModels.update_rig_pose(truck, Vector3.ZERO, 0.0, 0.0, 0.0, 0.0, 0, false, false)
	t.check(_count_visible_crates(truck) == 0, "VehicleModels: logi_truck with 0 crates hides all crate stacks")
	VehicleModels.update_rig_pose(truck, Vector3.ZERO, 0.0, 0.0, 0.0, 0.0, 7, false, false)
	t.check(_count_visible_crates(truck) == 7, "VehicleModels: logi_truck with 7 crates displays exactly 7 crate stacks")
	VehicleModels.update_rig_pose(truck, Vector3.ZERO, 0.0, 0.0, 0.0, 0.0, 15, false, false)
	t.check(_count_visible_crates(truck) == 15, "VehicleModels: logi_truck with 15 crates fills all 15 bed slots")
	truck.free()

	# Harvester front grinder spin test (1.5 * 1.8 = 2.7 rad)
	var harv: Node3D = VehicleModels.build_vehicle_rig("harvester", "armor_olive")
	VehicleModels.update_rig_pose(harv, Vector3.ZERO, 0.0, 0.0, 0.0, 1.5, 4, false, false)
	var drum_l: Node3D = harv.get_node("CargoBay/Grinder/DrumLeft") as Node3D
	t.check(absf(drum_l.rotation.x - 2.7) < 0.001, "VehicleModels: harvester Grinder drums spin at 1.8x wheel_spin_rad (2.7 rad)")
	t.check(_count_visible_crates(harv) == 4, "VehicleModels: harvester hopper displays 4 cargo crates")
	harv.free()


func _test_vehicle_sync_manager(t: SceneTree) -> void:
	var vm := VehicleModels.new()
	var terrain_fn := func(x: float, z: float) -> float:
		return 2.0 + x * 0.1 + z * 0.05

	var vehicles: Dictionary = {
		"truck_1": {
			"blueprint_id": "logi_truck",
			"faction": "friendly",
			"pos": Vector3(10.0, 0.0, 20.0),
			"yaw_rad": 0.0,
			"cargo_crates": 5,
			"hp": 900.0,
			"max_hp": 900.0,
		},
		"tank_1": {
			"blueprint_id": "medium_tank",
			"faction": "enemy",
			"pos": Vector3(20.0, 0.0, -10.0),
			"yaw_rad": 0.0,
			"turret_yaw_rad": 0.5,
			"barrel_pitch_rad": 0.1,
			"cargo_crates": 1,
			"hp": 3400.0,
			"max_hp": 3400.0,
		},
	}

	vm.sync_vehicles(vehicles, terrain_fn)
	t.check(vm.get_rig_count() == 2, "VehicleModels: sync_vehicles spawns 2 rigs from dictionary")

	var rig_truck: Node3D = vm.get_rig("truck_1")
	var rig_tank: Node3D = vm.get_rig("tank_1")
	var tank_hull_mesh: Mesh = (rig_tank.get_node("Hull") as MeshInstance3D).mesh
	# Hand-calculated ground heights: truck (10,20) => 2 + 1 + 1 = 4.0; tank (20,-10) => 2 + 2 - 0.5 = 3.5
	t.check(rig_truck != null and absf(rig_truck.position.y - 4.0) < 0.001, "VehicleModels: sync_vehicles snaps truck_1 to terrain_y_fn (4.0 m)")
	t.check(rig_tank != null and absf(rig_tank.position.y - 3.5) < 0.001, "VehicleModels: sync_vehicles snaps tank_1 to terrain_y_fn (3.5 m)")

	# Second sync moves tank forward 3.7 m along -Z (radius 0.37 m => wheel spin -10.0 rad) without rebuilding rig/mesh
	(vehicles["tank_1"] as Dictionary)["pos"] = Vector3(20.0, 0.0, -13.7)
	(vehicles["tank_1"] as Dictionary)["turret_yaw_rad"] = -0.8
	(vehicles["truck_1"] as Dictionary)["cargo_crates"] = 10
	vm.sync_vehicles(vehicles, terrain_fn)

	t.check(vm.get_rig("tank_1") == rig_tank, "VehicleModels: sync_vehicles reuses existing rig node without rebuilding")
	t.check((rig_tank.get_node("Hull") as MeshInstance3D).mesh == tank_hull_mesh, "VehicleModels: sync_vehicles reuses cached Hull ArrayMesh across frames")
	t.check(absf((rig_tank.get_node("Turret") as Node3D).rotation.y - (-0.8)) < 0.001, "VehicleModels: sync_vehicles updates turret yaw in place")
	var tank_wheel: Node3D = rig_tank.get_node("Wheels/Wheel_L_0") as Node3D
	t.check(absf(tank_wheel.rotation.x - (-10.0)) < 0.05, "VehicleModels: sync_vehicles derives wheel spin (-3.7 / 0.37 = -10.0 rad) from travel")
	t.check(_count_visible_crates(rig_truck) == 10, "VehicleModels: sync_vehicles updates truck cargo crate visibility (5 -> 10)")

	# Erasing an entry removes & frees its rig cleanly
	vehicles.erase("truck_1")
	vm.sync_vehicles(vehicles, terrain_fn)
	t.check(vm.get_rig_count() == 1 and vm.get_rig("truck_1") == null, "VehicleModels: sync_vehicles removes rigs absent from dictionary")

	vm.clear_all()
	t.check(vm.get_rig_count() == 0, "VehicleModels: clear_all frees all managed vehicle rigs")
	vm.free()


# ------------------------------------------------------------------ inspection helpers

func _count_visible_crates(rig: Node3D) -> int:
	var cargo: Node3D = rig.get_node_or_null("CargoBay") as Node3D
	if cargo == null:
		return 0
	var count: int = 0
	for child in cargo.get_children():
		if child.has_meta("crate_index") and child.visible:
			count += 1
	return count


func _collect_static_bodies(root: Node) -> Array[StaticBody3D]:
	var out: Array[StaticBody3D] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is StaticBody3D:
			out.append(cur as StaticBody3D)
		for child in cur.get_children():
			stack.append(child)
	return out


func _collect_collision_shapes(root: Node) -> Array[CollisionShape3D]:
	var out: Array[CollisionShape3D] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is CollisionShape3D:
			out.append(cur as CollisionShape3D)
		for child in cur.get_children():
			stack.append(child)
	return out


func _collider_aabb(cs: CollisionShape3D) -> AABB:
	var bs: BoxShape3D = cs.shape as BoxShape3D
	var half: Vector3 = bs.size * 0.5
	var xform := Transform3D(Basis.from_euler(cs.rotation), cs.position)
	var first := true
	var out := AABB()
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var pt: Vector3 = xform * Vector3(sx * half.x, sy * half.y, sz * half.z)
				if first:
					out = AABB(pt, Vector3.ZERO)
					first = false
				else:
					out = out.expand(pt)
	return out


func _combined_aabb(root: Node3D) -> AABB:
	var first := true
	var out := AABB()
	var stack: Array[Dictionary] = [{"node": root, "xf": Transform3D.IDENTITY}]
	while not stack.is_empty():
		var item: Dictionary = stack.pop_back()
		var n: Node = item["node"]
		var xf: Transform3D = item["xf"] as Transform3D
		if n is MeshInstance3D:
			var mi: MeshInstance3D = n as MeshInstance3D
			if mi.mesh != null:
				var a: AABB = mi.mesh.get_aabb()
				if a.size.length_squared() > 1e-8:
					for i in range(8):
						var pt: Vector3 = xf * a.get_endpoint(i)
						if first:
							out = AABB(pt, Vector3.ZERO)
							first = false
						else:
							out = out.expand(pt)
		for child in n.get_children():
			var cxf: Transform3D = xf * (child as Node3D).transform if child is Node3D else xf
			stack.append({"node": child, "xf": cxf})
	return out


func _inspect_subtree_meshes(root: Node3D) -> Dictionary:
	var mesh_count: int = 0
	var total_tris: int = 0
	var normals_ok: bool = true
	var tangents_ok: bool = true
	var checked_meshes: Dictionary = {}

	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi: MeshInstance3D = cur as MeshInstance3D
			if mi.mesh is ArrayMesh:
				mesh_count += 1
				var am: ArrayMesh = mi.mesh as ArrayMesh
				var mid: int = am.get_instance_id()
				var st: Dictionary
				if checked_meshes.has(mid):
					st = checked_meshes[mid] as Dictionary
				else:
					st = _inspect_mesh(am)
					checked_meshes[mid] = st
				total_tris += int(st["triangles"])
				normals_ok = normals_ok and bool(st["normals_ok"])
				tangents_ok = tangents_ok and bool(st["tangents_ok"])
		for child in cur.get_children():
			stack.append(child)

	var aabb: AABB = _combined_aabb(root)
	var aabb_ok: bool = (
		aabb.position.is_finite()
		and aabb.size.is_finite()
		and aabb.size.x > 0.15
		and aabb.size.y > 0.10
		and aabb.size.z > 0.15
	)
	return {
		"mesh_count": mesh_count,
		"triangles": total_tris,
		"aabb_ok": aabb_ok,
		"normals_ok": normals_ok,
		"tangents_ok": tangents_ok,
	}


func _inspect_mesh(mesh: ArrayMesh) -> Dictionary:
	var total_tris: int = 0
	var normals_ok: bool = true
	var tangents_ok: bool = true
	if mesh == null or mesh.get_surface_count() == 0:
		return {"triangles": 0, "normals_ok": false, "tangents_ok": false}

	for s in range(mesh.get_surface_count()):
		var arrays: Array = mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var tangs: Variant = arrays[Mesh.ARRAY_TANGENT]
		var indices: Variant = arrays[Mesh.ARRAY_INDEX]

		if indices != null and (indices as PackedInt32Array).size() > 0:
			total_tris += floori(float((indices as PackedInt32Array).size()) / 3.0)
		else:
			total_tris += floori(float(verts.size()) / 3.0)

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
		"triangles": total_tris,
		"normals_ok": normals_ok,
		"tangents_ok": tangents_ok,
	}
