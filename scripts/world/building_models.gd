class_name BuildingModels
extends Node3D
## Mid-Poly 3D Building, Bunker, Industry, and Fieldwork Renderer for Omne Bellum.
## Renders all 38 structures in BaseCatalog across blueprint, built/upgrading (T1-T3),
## and ruined states with PBR materials, enterable doorway colliders, interior props,
## mesh caching, and live BaseBuilder signal synchronization.
## Obeys scripts/world/ boundary (D21): depends only on core + world layers.

const BUNKER_KIND_MAP: Dictionary = {
	"bunker_core": "core",
	"bunker_square": "square",
	"bunker_corner": "corner",
	"bunker_ramp": "ramp",
	"rifle_garrison": "rifle_garrison",
	"mg_garrison": "mg_garrison",
	"at_garrison": "at_garrison",
	"howitzer_garrison": "howitzer_garrison",
	"engine_room": "engine_room",
	"observation_bunker": "observation",
}

const ENTERABLE_IDS: Array[String] = [
	"town_hall",
	"relic_base",
	"fob",
	"barracks",
	"armory",
	"field_hospital",
	"command_post",
]

const LENGTH_BUCKET_STEP_M: float = 0.5
const MIN_PROGRESS_SCALE_Y: float = 0.25

static var _template_cache: Dictionary = {}
static var _part_mesh_cache: Dictionary = {}
static var _scaffold_cache: Dictionary = {}

var _builder: BaseBuilder = null
var _voxel_world: VoxelWorldData = null
var _structure_nodes: Dictionary = {} # struct_id -> Node3D
var _ghost_node: Node3D = null
var _ghost_cache_sig: String = ""


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_disconnect_builder()


# ------------------------------------------------------------------ static cache & builder API

static func clear_cache() -> void:
	_template_cache.clear()
	_part_mesh_cache.clear()
	_scaffold_cache.clear()


static func get_cache_size() -> int:
	return _template_cache.size()


## Builds a complete mid-poly 3D structure Node3D for any of the 38 BaseCatalog IDs.
## Supports state = "blueprint" | "built" | "upgrading" | "ruined", tier 1..max_tier,
## progressive rise + timber scaffolding when build_progress < 1.0, and linear length_m.
static func build_structure_node(
	def_id: String,
	tier: int = 1,
	state: String = "built",
	build_progress: float = 1.0,
	length_m: float = 6.0,
	faction_mat: String = "armor_olive"
) -> Node3D:
	var has_def: bool = BaseCatalog.has_def(def_id)
	var def: Dictionary = BaseCatalog.get_def(def_id) if has_def else {
		"id": def_id,
		"name": def_id,
		"category": "defense",
		"footprint_m": Vector2(4.0, 4.0),
		"height_m": 2.5,
		"max_tier": 1,
		"is_linear": false,
		"is_bunker_module": false,
	}
	var max_t: int = maxi(1, int(def.get("max_tier", 1)))
	var clamped_tier: int = clampi(tier, 1, max_t)
	var norm_state: String = state if state in ["blueprint", "built", "upgrading", "ruined"] else "built"
	var is_lin: bool = bool(def.get("is_linear", false))
	var fp: Vector2 = def.get("footprint_m", Vector2(4.0, 4.0)) as Vector2
	var raw_len: float = length_m if is_lin else fp.y
	var clamped_len: float = clampf(raw_len, 1.5, 48.0)
	var len_bucket: int = int(round(clamped_len / LENGTH_BUCKET_STEP_M)) if is_lin else 0
	var quant_len: float = float(len_bucket) * LENGTH_BUCKET_STEP_M if is_lin else fp.y
	var resolved_fac: String = faction_mat if PBRMaterials.has_preset(faction_mat) else "armor_olive"

	# Standing mesh shares cache across "built" and "upgrading" (scaffolding overlays separately)
	var cache_state: String = "built" if norm_state == "upgrading" else norm_state
	var cache_key: String = "%s|%d|%s|%d|%s" % [
		def_id,
		clamped_tier if cache_state == "built" else 1,
		cache_state,
		len_bucket,
		resolved_fac if cache_state == "built" else "",
	]

	var tmpl: Dictionary
	if _template_cache.has(cache_key):
		tmpl = _template_cache[cache_key]
	else:
		match cache_state:
			"blueprint":
				tmpl = _build_blueprint_template(def_id, def, quant_len)
			"ruined":
				tmpl = _build_ruined_template(def_id, def, quant_len)
			_:
				tmpl = _build_standing_template(def_id, def, clamped_tier, quant_len, resolved_fac)
		_template_cache[cache_key] = tmpl

	var root := Node3D.new()
	root.name = "Structure_%s_T%d_%s" % [def_id, clamped_tier, norm_state]
	root.set_meta("def_id", def_id)
	root.set_meta("tier", clamped_tier)
	root.set_meta("state", norm_state)
	root.set_meta("build_progress", clampf(build_progress, 0.0, 1.0))
	root.set_meta("length_m", quant_len)
	root.set_meta("muzzle_points", (tmpl.get("muzzle_points", []) as Array).duplicate())

	var visual := Node3D.new()
	visual.name = "StructureVisual"
	root.add_child(visual)

	var main_mesh: ArrayMesh = tmpl.get("main_mesh", null) as ArrayMesh
	if main_mesh != null and main_mesh.get_surface_count() > 0:
		var mi := MeshInstance3D.new()
		mi.name = "BlueprintShell" if norm_state == "blueprint" else "MainMesh"
		mi.mesh = main_mesh
		if norm_state == "blueprint":
			mi.material_override = PBRMaterials.get_mat("blueprint_ghost_valid")
		visual.add_child(mi)

	var parts: Array = tmpl.get("parts", [])
	for i in range(parts.size()):
		var p: Dictionary = parts[i]
		var pm: ArrayMesh = p.get("mesh", null) as ArrayMesh
		if pm == null or pm.get_surface_count() == 0:
			continue
		var pmi := MeshInstance3D.new()
		pmi.name = String(p.get("name", "Part_%d" % i))
		pmi.mesh = pm
		pmi.transform = p.get("xform", Transform3D.IDENTITY) as Transform3D
		if p.has("override_mat") and p["override_mat"] is Material:
			pmi.material_override = p["override_mat"] as Material
		visual.add_child(pmi)

	var interior_mesh: ArrayMesh = tmpl.get("interior_mesh", null) as ArrayMesh
	var interior_parts: Array = tmpl.get("interior_parts", [])
	if (interior_mesh != null and interior_mesh.get_surface_count() > 0) or not interior_parts.is_empty():
		var interior_root := Node3D.new()
		interior_root.name = "InteriorProps"
		visual.add_child(interior_root)
		if interior_mesh != null and interior_mesh.get_surface_count() > 0:
			var imi := MeshInstance3D.new()
			imi.name = "InteriorMain"
			imi.mesh = interior_mesh
			interior_root.add_child(imi)
		for j in range(interior_parts.size()):
			var ip: Dictionary = interior_parts[j]
			var ipm: ArrayMesh = ip.get("mesh", null) as ArrayMesh
			if ipm == null or ipm.get_surface_count() == 0:
				continue
			var ipmi := MeshInstance3D.new()
			ipmi.name = String(ip.get("name", "Prop_%d" % j))
			ipmi.mesh = ipm
			ipmi.transform = ip.get("xform", Transform3D.IDENTITY) as Transform3D
			interior_root.add_child(ipmi)

	# Progressive construction rise and timber scaffolding
	var prog: float = clampf(build_progress, 0.0, 1.0)
	if norm_state == "built" or norm_state == "upgrading":
		if prog < 0.999:
			visual.scale = Vector3(1.0, lerpf(MIN_PROGRESS_SCALE_Y, 1.0, prog), 1.0)
		if prog < 0.999 or norm_state == "upgrading":
			var sc_w: float = fp.x
			var sc_d: float = quant_len if is_lin else fp.y
			var sc_h: float = maxf(1.8, float(tmpl.get("height_m", float(def.get("height_m", 3.0)))))
			var sc_mi := MeshInstance3D.new()
			sc_mi.name = "Scaffolding"
			sc_mi.mesh = _get_scaffolding_mesh(sc_w, sc_d, sc_h)
			root.add_child(sc_mi)

	# Attach solid colliders for everything EXCEPT blueprint ghosts
	if norm_state != "blueprint":
		var cols: Array[Dictionary] = _copy_colliders(tmpl.get("colliders", []))
		if not cols.is_empty():
			MidPolyKit.attach_colliders(root, cols, 1)

	return root


# ------------------------------------------------------------------ live BaseBuilder manager API

func bind_builder(builder: BaseBuilder, voxel_world: VoxelWorldData = null) -> void:
	_disconnect_builder()
	clear_all()
	_builder = builder
	_voxel_world = voxel_world
	if _builder == null:
		return
	if not _builder.structure_placed.is_connected(_on_structure_changed):
		_builder.structure_placed.connect(_on_structure_changed)
	if not _builder.structure_updated.is_connected(_on_structure_changed):
		_builder.structure_updated.connect(_on_structure_changed)
	if not _builder.structure_destroyed.is_connected(_on_structure_destroyed):
		_builder.structure_destroyed.connect(_on_structure_destroyed)
	if not _builder.networks_recomputed.is_connected(_on_networks_recomputed):
		_builder.networks_recomputed.connect(_on_networks_recomputed)

	for id_raw in _builder.structures.keys():
		_sync_structure(String(id_raw))


func show_placement_ghost(
	def_id: String,
	pos: Vector3,
	yaw_rad: float = 0.0,
	end_pos: Vector3 = Vector3.ZERO,
	valid: bool = true
) -> void:
	var pose: Dictionary = _resolve_structure_pose(def_id, pos, yaw_rad, end_pos)
	var span_len: float = float(pose["length_m"])
	var is_lin: bool = BaseCatalog.is_linear(def_id)
	var len_bucket: int = int(round(clampf(span_len, 1.5, 48.0) / LENGTH_BUCKET_STEP_M)) if is_lin else 0
	var sig: String = "%s|%d" % [def_id, len_bucket]

	if _ghost_node == null or _ghost_cache_sig != sig:
		if _ghost_node != null:
			if _ghost_node.get_parent() == self:
				remove_child(_ghost_node)
			_ghost_node.free()
		_ghost_node = build_structure_node(def_id, 1, "blueprint", 1.0, span_len, "armor_olive")
		_ghost_node.name = "PlacementGhost"
		add_child(_ghost_node)
		_ghost_cache_sig = sig

	_ghost_node.visible = true
	_ghost_node.position = pose["pos"] as Vector3
	_ghost_node.rotation = Vector3(0.0, float(pose["yaw_rad"]), 0.0)
	_ghost_node.set_meta("valid", valid)

	var ghost_mat: Material = PBRMaterials.get_mat("blueprint_ghost_valid" if valid else "blueprint_ghost_invalid")
	var shell: MeshInstance3D = _ghost_node.get_node_or_null("StructureVisual/BlueprintShell") as MeshInstance3D
	if shell != null:
		shell.material_override = ghost_mat


func hide_placement_ghost() -> void:
	if _ghost_node != null:
		_ghost_node.visible = false


func is_ghost_visible() -> bool:
	return _ghost_node != null and _ghost_node.visible


func get_ghost_node() -> Node3D:
	return _ghost_node


func get_node_count() -> int:
	return _structure_nodes.size()


func get_structure_node(struct_id: String) -> Node3D:
	return _structure_nodes.get(struct_id, null) as Node3D


func clear_all() -> void:
	for id_raw in _structure_nodes.keys():
		var node: Node3D = _structure_nodes[id_raw] as Node3D
		if node != null:
			if node.get_parent() == self:
				remove_child(node)
			node.free()
	_structure_nodes.clear()
	if _ghost_node != null:
		if _ghost_node.get_parent() == self:
			remove_child(_ghost_node)
		_ghost_node.free()
		_ghost_node = null
		_ghost_cache_sig = ""


func _disconnect_builder() -> void:
	if _builder == null:
		return
	if _builder.structure_placed.is_connected(_on_structure_changed):
		_builder.structure_placed.disconnect(_on_structure_changed)
	if _builder.structure_updated.is_connected(_on_structure_changed):
		_builder.structure_updated.disconnect(_on_structure_changed)
	if _builder.structure_destroyed.is_connected(_on_structure_destroyed):
		_builder.structure_destroyed.disconnect(_on_structure_destroyed)
	if _builder.networks_recomputed.is_connected(_on_networks_recomputed):
		_builder.networks_recomputed.disconnect(_on_networks_recomputed)
	_builder = null


func _on_structure_changed(struct_id: String) -> void:
	_sync_structure(struct_id)


func _on_structure_destroyed(struct_id: String) -> void:
	_sync_structure(struct_id)


func _on_networks_recomputed() -> void:
	if _builder == null:
		return
	var to_remove: Array[String] = []
	for id_raw in _structure_nodes.keys():
		var sid: String = String(id_raw)
		if not _builder.structures.has(sid):
			to_remove.append(sid)
	for sid in to_remove:
		var old_n: Node3D = _structure_nodes[sid] as Node3D
		_structure_nodes.erase(sid)
		if old_n != null:
			if old_n.get_parent() == self:
				remove_child(old_n)
			old_n.free()


func _sync_structure(struct_id: String) -> void:
	if _builder == null:
		return
	if not _builder.structures.has(struct_id):
		if _structure_nodes.has(struct_id):
			var gone: Node3D = _structure_nodes[struct_id] as Node3D
			_structure_nodes.erase(struct_id)
			if gone != null:
				if gone.get_parent() == self:
					remove_child(gone)
				gone.free()
		return

	var rec: Dictionary = _builder.structures[struct_id]
	var def_id: String = String(rec.get("def_id", ""))
	var tier: int = int(rec.get("tier", 1))
	var state: String = String(rec.get("state", "built"))
	var progress: float = float(rec.get("build_progress", 1.0))
	var pos: Vector3 = rec.get("pos", Vector3.ZERO) as Vector3
	var yaw_rad: float = float(rec.get("yaw_rad", 0.0))
	var end_pos: Vector3 = rec.get("end_pos", Vector3.ZERO) as Vector3
	var fac_mat: String = _faction_material_for(String(rec.get("faction", "friendly")))

	var pose: Dictionary = _resolve_structure_pose(def_id, pos, yaw_rad, end_pos)
	var span_len: float = float(pose["length_m"])

	if _structure_nodes.has(struct_id):
		var prev: Node3D = _structure_nodes[struct_id] as Node3D
		if prev != null:
			if prev.get_parent() == self:
				remove_child(prev)
			prev.free()

	var node: Node3D = build_structure_node(def_id, tier, state, progress, span_len, fac_mat)
	node.name = "Struct_%s" % struct_id
	node.set_meta("struct_id", struct_id)
	node.position = pose["pos"] as Vector3
	node.rotation = Vector3(0.0, float(pose["yaw_rad"]), 0.0)
	add_child(node)
	_structure_nodes[struct_id] = node


func _resolve_structure_pose(def_id: String, pos: Vector3, yaw_rad: float, end_pos: Vector3) -> Dictionary:
	var def: Dictionary = BaseCatalog.get_def(def_id)
	var fp: Vector2 = def.get("footprint_m", Vector2(4.0, 6.0)) as Vector2
	var is_lin: bool = bool(def.get("is_linear", false))
	var final_pos: Vector3 = pos
	var final_yaw: float = yaw_rad
	var span_len: float = fp.y

	if is_lin and end_pos != Vector3.ZERO and not end_pos.is_equal_approx(pos):
		var dx: float = end_pos.x - pos.x
		var dz: float = end_pos.z - pos.z
		var seg_len: float = sqrt(dx * dx + dz * dz)
		if seg_len >= 0.1:
			span_len = seg_len
			final_pos = (pos + end_pos) * 0.5
			final_yaw = atan2(-dx, -dz)

	if _voxel_world != null and absf(final_pos.y) < 1e-4:
		var surf_y: float = _voxel_world.surface_y(final_pos.x, final_pos.z)
		if absf(surf_y) > 0.01:
			final_pos.y = surf_y

	return {
		"pos": final_pos,
		"yaw_rad": final_yaw,
		"length_m": span_len,
	}


static func _faction_material_for(faction: String) -> String:
	var f: String = faction.to_lower()
	if f in ["enemy", "warden", "axis", "east", "red"]:
		return "armor_feldgrau"
	if f in ["desert", "tan"]:
		return "armor_tan"
	if f in ["winter", "snow"]:
		return "armor_winter"
	return "armor_olive"


# ------------------------------------------------------------------ blueprint & ruined templates

static func _build_blueprint_template(def_id: String, def: Dictionary, length_m: float) -> Dictionary:
	var fp: Vector2 = def.get("footprint_m", Vector2(4.0, 4.0)) as Vector2
	var is_lin: bool = bool(def.get("is_linear", false))
	var w: float = maxf(fp.x, 0.8)
	var d: float = maxf(length_m if is_lin else fp.y, 0.8)
	var h: float = maxf(float(def.get("height_m", 2.5)), 0.35)

	var ghost_mat: Material = PBRMaterials.get_mat("blueprint_ghost_valid")
	var batch_shell := MidPolyKit.SurfaceBatch.new()
	var st_g: SurfaceTool = batch_shell.get_st(ghost_mat)

	# Tailored crisp translucent silhouette matching each structure archetype
	if def_id in ["radio_tower", "watchtower"]:
		var base_h: float = 1.6 if def_id == "radio_tower" else 0.45
		MidPolyKit.beveled_box(st_g, Vector3(0.0, base_h * 0.5, 0.0), Vector3(w * 0.9, base_h, d * 0.9), 0.04)
		_emit_sloped_prism(st_g, Vector3(0.0, base_h, 0.0), Vector2(w * 0.82, d * 0.82), Vector2(w * 0.36, d * 0.36), h - base_h, 0.0)
	elif def_id == "fuel_silo":
		MidPolyKit.beveled_box(st_g, Vector3(0.0, 0.35, 0.0), Vector3(w, 0.70, d), 0.04)
		MidPolyKit.cylinder_ringed(st_g, Vector3(0.0, 0.70, 0.0), Vector3.UP, minf(w, d) * 0.38, minf(w, d) * 0.36, h - 0.70, 16, 2)
	elif def_id == "artillery_pit":
		var r_out: float = minf(w, d) * 0.48
		MidPolyKit.cylinder_ringed(st_g, Vector3(0.0, 0.0, 0.0), Vector3.UP, r_out, r_out * 0.94, h, 12, 1)
	elif def_id == "minefield":
		MidPolyKit.beveled_box(st_g, Vector3(0.0, 0.10, 0.0), Vector3(w, 0.20, d), 0.03)
		for mx in [-1.8, 0.0, 1.8]:
			for mz in [-1.8, 0.0, 1.8]:
				MidPolyKit.cylinder_ringed(st_g, Vector3(mx, 0.16, mz), Vector3.UP, 0.24, 0.22, 0.12, 10, 1)
	elif def_id in ["refinery", "factory"]:
		var hall_h: float = h * 0.68
		MidPolyKit.beveled_box(st_g, Vector3(0.0, hall_h * 0.5, 0.0), Vector3(w * 0.94, hall_h, d * 0.92), 0.08)
		_emit_sloped_prism(st_g, Vector3(0.0, hall_h, 0.0), Vector2(w * 0.96, d * 0.94), Vector2(w * 0.18, d * 0.94), h * 0.22, 0.0)
		MidPolyKit.cylinder_ringed(st_g, Vector3(-w * 0.30, hall_h, -d * 0.24), Vector3.UP, 0.65, 0.48, h * 0.45, 12, 2)
	elif def_id in ENTERABLE_IDS:
		var wall_h: float = h * 0.72
		MidPolyKit.beveled_box(st_g, Vector3(0.0, wall_h * 0.5, 0.0), Vector3(w * 0.96, wall_h, d * 0.96), 0.06)
		_emit_sloped_prism(st_g, Vector3(0.0, wall_h, 0.0), Vector2(w + 0.3, d + 0.3), Vector2(0.35, d + 0.3), h - wall_h, 0.0)
	else:
		var body_h: float = maxf(h, 0.65)
		MidPolyKit.beveled_box(st_g, Vector3(0.0, body_h * 0.5, 0.0), Vector3(w * 0.94, body_h, d * 0.94), minf(0.07, minf(w, body_h) * 0.18))

	# Separate wooden corner survey stakes & perimeter string rails
	var batch_stakes := MidPolyKit.SurfaceBatch.new()
	var st_wood: SurfaceTool = batch_stakes.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_wire: SurfaceTool = batch_stakes.get_st(ghost_mat)
	var hx: float = w * 0.5 + 0.16
	var hz: float = d * 0.5 + 0.16
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			MidPolyKit.beveled_box(st_wood, Vector3(sx * hx, 0.42, sz * hz), Vector3(0.09, 0.84, 0.09), 0.015)
	# Perimeter guide cord at y = 0.58 m
	MidPolyKit.beveled_box(st_wire, Vector3(0.0, 0.58, -hz), Vector3(hx * 2.0, 0.035, 0.035), 0.006)
	MidPolyKit.beveled_box(st_wire, Vector3(0.0, 0.58, hz), Vector3(hx * 2.0, 0.035, 0.035), 0.006)
	MidPolyKit.beveled_box(st_wire, Vector3(-hx, 0.58, 0.0), Vector3(0.035, 0.035, hz * 2.0), 0.006)
	MidPolyKit.beveled_box(st_wire, Vector3(hx, 0.58, 0.0), Vector3(0.035, 0.035, hz * 2.0), 0.006)

	var parts: Array[Dictionary] = [
		{
			"name": "BlueprintStakes",
			"mesh": batch_stakes.commit(),
			"xform": Transform3D.IDENTITY,
		},
	]
	var empty_cols: Array[Dictionary] = []
	return {
		"main_mesh": batch_shell.commit(),
		"parts": parts,
		"colliders": empty_cols,
		"muzzle_points": [],
		"height_m": h,
	}


static func _build_ruined_template(def_id: String, def: Dictionary, length_m: float) -> Dictionary:
	var fp: Vector2 = def.get("footprint_m", Vector2(4.0, 4.0)) as Vector2
	var is_lin: bool = bool(def.get("is_linear", false))
	var w: float = maxf(fp.x, 1.0)
	var d: float = maxf(length_m if is_lin else fp.y, 1.0)
	var orig_h: float = maxf(float(def.get("height_m", 2.5)), 0.5)
	var ruin_h: float = clampf(orig_h * 0.30, 0.35, 1.65)

	var batch := MidPolyKit.SurfaceBatch.new()
	var st_rubble: SurfaceTool = batch.get_st(PBRMaterials.get_mat("mud_earth"))
	var st_conc: SurfaceTool = batch.get_st(PBRMaterials.get_mat("concrete_weathered"))
	var st_char: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks", Color(0.24, 0.21, 0.19)))
	var st_iron: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var cols: Array[Dictionary] = []

	# Central mound of blasted earth & masonry rubble
	_emit_sloped_prism(st_rubble, Vector3.ZERO, Vector2(w * 0.96, d * 0.96), Vector2(w * 0.56, d * 0.56), ruin_h * 0.58, 0.0)
	MidPolyKit.beveled_box(st_conc, Vector3(0.0, 0.08, 0.0), Vector3(w * 0.92, 0.16, d * 0.92), 0.03)

	# Deterministic jagged broken concrete slabs & tilted wall stubs
	var seed_hash: int = def_id.hash()
	var slab_cnt: int = clampi(int((w + d) * 0.55), 4, 14)
	for i in range(slab_cnt):
		var h_i: int = absi(seed_hash + i * 2654435761)
		var fx: float = (float(h_i & 127) / 127.0 - 0.5) * (w * 0.72)
		var fz: float = (float((h_i >> 7) & 127) / 127.0 - 0.5) * (d * 0.72)
		var yaw: float = (float((h_i >> 14) & 127) / 127.0) * TAU
		var tilt_x: float = (float((h_i >> 21) & 63) / 63.0 - 0.5) * 0.55
		var tilt_z: float = (float((h_i >> 3) & 63) / 63.0 - 0.5) * 0.55
		var sw: float = clampf(w * 0.28, 0.45, 2.2)
		var sh: float = clampf(ruin_h * (0.45 + float(i % 3) * 0.22), 0.25, 1.35)
		var sd: float = clampf(d * 0.22, 0.32, 1.6)
		var xf := Transform3D(Basis.from_euler(Vector3(tilt_x, yaw, tilt_z)), Vector3(fx, ruin_h * 0.36 + sh * 0.25, fz))
		MidPolyKit.beveled_box(st_conc, Vector3.ZERO, Vector3(sw, sh, sd), 0.03, xf)

	# Charred timber beams & twisted steel girders poking from the wreckage
	var beam_cnt: int = clampi(int((w + d) * 0.35), 3, 9)
	for bi in range(beam_cnt):
		var b_i: int = absi(seed_hash * 3 + bi * 19349663)
		var bx: float = (float(b_i & 127) / 127.0 - 0.5) * (w * 0.65)
		var bz: float = (float((b_i >> 7) & 127) / 127.0 - 0.5) * (d * 0.65)
		var byaw: float = (float((b_i >> 14) & 127) / 127.0) * TAU
		var bpitch: float = 0.22 + (float((b_i >> 21) & 63) / 63.0) * 0.40
		var blen: float = clampf(minf(w, d) * 0.55, 0.9, 3.2)
		var bxf := Transform3D(Basis.from_euler(Vector3(bpitch, byaw, 0.0)), Vector3(bx, ruin_h * 0.52, bz))
		var target_st: SurfaceTool = st_char if (bi % 2 == 0) else st_iron
		MidPolyKit.beveled_box(target_st, Vector3.ZERO, Vector3(0.14, 0.14, blen), 0.018, bxf)

	# Low rubble mound collider so troops can vault/cover without invisible full-height walls
	var col_h: float = maxf(0.32, ruin_h * 0.62)
	_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, col_h * 0.5, 0.0), Vector3(w * 0.88, col_h, d * 0.88), Vector3.ZERO, "rubble")

	return {
		"main_mesh": batch.commit(),
		"parts": [],
		"colliders": cols,
		"muzzle_points": [],
		"height_m": ruin_h,
	}


# ------------------------------------------------------------------ standing structure dispatcher

static func _build_standing_template(
	def_id: String,
	def: Dictionary,
	tier: int,
	length_m: float,
	faction_mat: String
) -> Dictionary:
	# 1. Modular bunker pieces & garrisons via MidPolyKit.bunker_module_mesh
	if BUNKER_KIND_MAP.has(def_id):
		return _build_bunker_template(def_id, String(BUNKER_KIND_MAP[def_id]), tier, faction_mat)
	if def_id == "ammo_room":
		return _build_ammo_room_template(tier, faction_mat)

	# 2. Enterable major buildings
	if def_id in ENTERABLE_IDS:
		return _build_enterable_building(def_id, def, tier, faction_mat)

	# 3. Industry & Logistics
	if def_id in ["refinery", "factory", "storage_depot", "vehicle_garage", "resource_mine", "fuel_silo", "power_generator"]:
		return _build_industry_structure(def_id, def, tier, faction_mat)

	# 4. Defenses, linear fieldworks, radio tower, artillery pit
	return _build_defense_or_work(def_id, def, tier, length_m, faction_mat)


# ------------------------------------------------------------------ modular bunkers

static func _build_bunker_template(def_id: String, kind: String, tier: int, faction_mat: String) -> Dictionary:
	var bmod: Dictionary = _get_bunker_module(kind, tier)
	var bmesh: ArrayMesh = bmod["mesh"] as ArrayMesh
	var bcols: Array[Dictionary] = _copy_colliders(bmod.get("colliders", []))
	var muzzles: Array = (bmod.get("muzzle_points", []) as Array).duplicate()

	var batch := MidPolyKit.SurfaceBatch.new()
	var st_fac: SurfaceTool = batch.get_st(PBRMaterials.get_mat(faction_mat))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))

	# Subtle faction identification armor plate / stencil band on bunker corner
	MidPolyKit.beveled_box(st_fac, Vector3(1.85, 2.25, -MidPolyKit.BUNKER_SIZE * 0.5 - 0.04), Vector3(0.68, 0.34, 0.05), 0.01)
	if def_id == "bunker_core":
		# Faction pennant on the core roof mast
		var roof_y: float = MidPolyKit.BUNKER_HEIGHT + (0.42 if tier == 3 else 0.34)
		MidPolyKit.beveled_box(st_fac, Vector3(-0.98, roof_y + 2.55, -1.35), Vector3(0.72, 0.42, 0.03), 0.006)
		MidPolyKit.beveled_box(st_gun, Vector3(-1.35, roof_y + 2.82, -1.35), Vector3(0.10, 0.08, 0.10), 0.01)

	var parts: Array[Dictionary] = [
		{
			"name": "BunkerModule_%s_T%d" % [kind, tier],
			"mesh": bmesh,
			"xform": Transform3D.IDENTITY,
		},
	]
	return {
		"main_mesh": batch.commit(),
		"parts": parts,
		"colliders": bcols,
		"muzzle_points": muzzles,
		"height_m": MidPolyKit.BUNKER_HEIGHT + 0.6,
	}


static func _build_ammo_room_template(tier: int, faction_mat: String) -> Dictionary:
	var bmod: Dictionary = _get_bunker_module("square", tier)
	var bmesh: ArrayMesh = bmod["mesh"] as ArrayMesh
	var cols: Array[Dictionary] = _copy_colliders(bmod.get("colliders", []))

	var batch_int := MidPolyKit.SurfaceBatch.new()
	var st_wood: SurfaceTool = batch_int.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_steel: SurfaceTool = batch_int.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_brass: SurfaceTool = batch_int.get_st(PBRMaterials.get_mat("brass_casing"))
	var st_fac: SurfaceTool = batch_int.get_st(PBRMaterials.get_mat(faction_mat))

	# Heavy steel/timber ordnance shelving racks along NW and NE walls
	for sx in [-1.0, 1.0]:
		var rx: float = sx * 1.48
		for sz in [-1.55, -0.55]:
			MidPolyKit.beveled_box(st_steel, Vector3(rx, 0.95, sz), Vector3(0.08, 1.90, 0.08), 0.01)
		for sy in [0.42, 1.08, 1.68]:
			MidPolyKit.beveled_box(st_wood, Vector3(rx, sy, -1.05), Vector3(0.56, 0.06, 1.18), 0.01)
		# Brass 105mm/150mm shells racked upright on middle shelf
		for si in range(5):
			MidPolyKit.cylinder_ringed(st_brass, Vector3(rx, 1.11, -1.42 + float(si) * 0.18), Vector3.UP, 0.055, 0.045, 0.48, 10, 1)
		_add_col(cols, Transform3D.IDENTITY, Vector3(rx, 0.95, -1.05), Vector3(0.60, 1.90, 1.24), Vector3.ZERO, "ammo_rack")

	# Faction munitions stencil plaque
	MidPolyKit.beveled_box(st_fac, Vector3(0.0, 2.20, -MidPolyKit.BUNKER_SIZE * 0.5 - 0.04), Vector3(0.95, 0.36, 0.05), 0.01)

	var crate_m: ArrayMesh = _get_crate_mesh(Vector3(0.86, 0.50, 0.56), "crate_wood")
	var int_parts: Array[Dictionary] = [
		{"name": "AmmoCrate_0", "mesh": crate_m, "xform": Transform3D(Basis.IDENTITY, Vector3(-1.45, 0.0, 1.15))},
		{"name": "AmmoCrate_1", "mesh": crate_m, "xform": Transform3D(Basis(Vector3.UP, 0.12), Vector3(-1.45, 0.50, 1.15))},
		{"name": "AmmoCrate_2", "mesh": crate_m, "xform": Transform3D(Basis(Vector3.UP, -0.08), Vector3(1.42, 0.0, 1.18))},
	]
	_add_col(cols, Transform3D.IDENTITY, Vector3(-1.45, 0.50, 1.15), Vector3(0.90, 1.00, 0.60), Vector3.ZERO, "ammo_crate_stack")

	var parts: Array[Dictionary] = [
		{"name": "BunkerShell_Ammo", "mesh": bmesh, "xform": Transform3D.IDENTITY},
	]
	return {
		"main_mesh": ArrayMesh.new(),
		"parts": parts,
		"interior_mesh": batch_int.commit(),
		"interior_parts": int_parts,
		"colliders": cols,
		"muzzle_points": [],
		"height_m": MidPolyKit.BUNKER_HEIGHT + 0.5,
	}


# ------------------------------------------------------------------ enterable major buildings

static func _build_enterable_building(
	def_id: String,
	def: Dictionary,
	tier: int,
	faction_mat: String
) -> Dictionary:
	var fp: Vector2 = def.get("footprint_m", Vector2(10.0, 8.0)) as Vector2
	var w: float = fp.x
	var d: float = fp.y
	var total_h: float = float(def.get("height_m", 4.5))
	var wall_t: float = 0.36 if tier == 1 else (0.42 if tier == 2 else 0.50)

	# Choose tier-appropriate architectural PBR materials
	var wall_mat: String = "timber_planks"
	var floor_mat: String = "timber_planks"
	var roof_mat: String = "corrugated_iron"
	var wall_h: float = clampf(total_h * 0.66, 2.95, 4.4)
	var pitch_h: float = clampf(total_h - wall_h, 0.65, 2.2)

	match def_id:
		"town_hall":
			wall_mat = "brick_masonry" if tier < 3 else "concrete_reinforced"
			floor_mat = "concrete_weathered"
			wall_h = 4.2
			pitch_h = 1.9
		"relic_base":
			wall_mat = "concrete_weathered" if tier < 3 else "concrete_reinforced"
			floor_mat = "concrete_weathered"
			wall_h = 3.9
			pitch_h = 1.5
		"fob":
			wall_mat = "timber_planks" if tier == 1 else "concrete_weathered"
			floor_mat = "timber_planks" if tier == 1 else "concrete_weathered"
			wall_h = 3.1
			pitch_h = 0.95
		"command_post":
			wall_mat = "timber_planks" if tier == 1 else "concrete_reinforced"
			floor_mat = "timber_planks"
			wall_h = 3.05
			pitch_h = 0.85
		"barracks":
			wall_mat = "timber_planks" if tier == 1 else "brick_masonry"
			floor_mat = "timber_planks"
			wall_h = 3.2
			pitch_h = 1.05
		"armory":
			wall_mat = "brick_masonry" if tier == 1 else "concrete_reinforced"
			floor_mat = "concrete_weathered"
			wall_h = 3.25
			pitch_h = 0.90
		"field_hospital":
			wall_mat = "plaster_wall"
			floor_mat = "timber_planks" if tier == 1 else "concrete_weathered"
			wall_h = 3.15
			pitch_h = 0.95

	var batch_ext := MidPolyKit.SurfaceBatch.new()
	var batch_int := MidPolyKit.SurfaceBatch.new()
	var parts: Array[Dictionary] = []
	var int_parts: Array[Dictionary] = []
	var cols: Array[Dictionary] = []

	# 1. Foundation slab resting cleanly at y = 0.0 (floor surface at y = 0.0)
	var st_floor: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat(floor_mat))
	var st_conc: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat("concrete_weathered"))
	var st_wall: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat(wall_mat))
	var st_fac: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat(faction_mat))
	var st_gun: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat("gunmetal_dark"))

	MidPolyKit.beveled_box(st_floor, Vector3(0.0, -0.14, 0.0), Vector3(w + 0.36, 0.28, d + 0.36), 0.04)
	_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, -0.14, 0.0), Vector3(w + 0.24, 0.28, d + 0.24), Vector3.ZERO, "floor")

	# 2. Perimeter enterable walls via MidPolyKit.enterable_wall_segment
	var side_open: String = "firing_slit" if def_id in ["fob", "armory", "relic_base"] else "window"
	var rear_open: String = "solid" if def_id == "armory" else "doorway"
	var half_w: float = w * 0.5
	var half_d: float = d * 0.5
	var side_span: float = maxf(2.0, d - wall_t * 2.0)

	var wall_specs: Array[Dictionary] = [
		{"name": "Wall_Front", "len": w, "open": "doorway", "xf": Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -half_d + wall_t * 0.5))},
		{"name": "Wall_Rear", "len": w, "open": rear_open, "xf": Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, half_d - wall_t * 0.5))},
		{"name": "Wall_Left", "len": side_span, "open": side_open, "xf": Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-half_w + wall_t * 0.5, 0.0, 0.0))},
		{"name": "Wall_Right", "len": side_span, "open": side_open, "xf": Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(half_w - wall_t * 0.5, 0.0, 0.0))},
	]
	for ws in wall_specs:
		var seg: Dictionary = _get_wall_segment(float(ws["len"]), wall_h, wall_t, String(ws["open"]), wall_mat)
		var wxf: Transform3D = ws["xf"] as Transform3D
		parts.append({"name": String(ws["name"]), "mesh": seg["mesh"], "xform": wxf})
		_append_transformed_colliders(cols, seg["colliders"] as Array, wxf)

	# 3. Corner pilasters, triangular gable walls closing the roof ends, and MidPolyKit.corrugated_roof
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			MidPolyKit.beveled_box(st_conc, Vector3(sx * (half_w + 0.02), wall_h * 0.5, sz * (half_d + 0.02)), Vector3(0.38, wall_h + 0.08, 0.38), 0.04)
	_emit_gable_wall(st_wall, Vector3(0.0, wall_h, -half_d + wall_t * 0.5), w, pitch_h, wall_t)
	_emit_gable_wall(st_wall, Vector3(0.0, wall_h, half_d - wall_t * 0.5), w, pitch_h, wall_t)

	var roof_mesh: ArrayMesh = _get_corrugated_roof(w + 0.20, d + 0.20, pitch_h, roof_mat)
	parts.append({"name": "CorrugatedRoof", "mesh": roof_mesh, "xform": Transform3D(Basis.IDENTITY, Vector3(0.0, wall_h, 0.0))})
	_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, wall_h + pitch_h * 0.45, 0.0), Vector3(w + 0.4, maxf(0.35, pitch_h * 0.7), d + 0.4), Vector3.ZERO, "roof")

	# Faction banner/emblem plaque above front doorway
	MidPolyKit.beveled_box(st_fac, Vector3(0.0, wall_h - 0.34, -half_d - 0.05), Vector3(1.55, 0.42, 0.06), 0.012)

	# 4. Building-specific exterior silhouettes & rich walkable interiors
	match def_id:
		"town_hall":
			_decorate_town_hall(batch_ext, batch_int, parts, int_parts, cols, w, d, wall_h, pitch_h, tier, faction_mat)
		"relic_base":
			_decorate_relic_base(batch_ext, batch_int, parts, int_parts, cols, w, d, wall_h, pitch_h, tier, faction_mat)
		"fob":
			_decorate_fob(batch_ext, batch_int, parts, int_parts, cols, w, d, wall_h, pitch_h, faction_mat)
		"command_post":
			_decorate_command_post(batch_ext, batch_int, parts, int_parts, cols, w, d, wall_h, pitch_h, faction_mat)
		"barracks":
			_decorate_barracks(batch_ext, batch_int, parts, int_parts, cols, w, d, wall_h)
		"armory":
			_decorate_armory(batch_ext, batch_int, parts, int_parts, cols, w, d, wall_h, faction_mat)
		"field_hospital":
			_decorate_field_hospital(batch_ext, batch_int, parts, int_parts, cols, w, d, wall_h, pitch_h)

	# Avoid unused warning if st_gun not needed in a specific branch
	MidPolyKit.beveled_box(st_gun, Vector3(-half_w + 0.5, 2.35, -half_d - 0.08), Vector3(0.18, 0.22, 0.14), 0.02)

	return {
		"main_mesh": batch_ext.commit(),
		"parts": parts,
		"interior_mesh": batch_int.commit(),
		"interior_parts": int_parts,
		"colliders": cols,
		"muzzle_points": [],
		"height_m": total_h,
	}


static func _decorate_town_hall(
	batch_ext: MidPolyKit.SurfaceBatch,
	batch_int: MidPolyKit.SurfaceBatch,
	_parts: Array[Dictionary],
	int_parts: Array[Dictionary],
	cols: Array[Dictionary],
	w: float,
	d: float,
	wall_h: float,
	pitch_h: float,
	tier: int,
	faction_mat: String
) -> void:
	var st_conc: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat("concrete_reinforced"))
	var st_roof: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat("corrugated_iron"))
	var st_gun: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_brass: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat("brass_casing"))
	var st_fac: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat(faction_mat))

	# Civic entrance portico columns flanking (never blocking!) the front doorway
	var front_z: float = -d * 0.5 - 1.15
	for cx in [-2.4, 2.4]:
		MidPolyKit.cylinder_ringed(st_conc, Vector3(cx, 0.0, front_z), Vector3.UP, 0.24, 0.20, wall_h - 0.25, 12, 2)
		_add_col(cols, Transform3D.IDENTITY, Vector3(cx, wall_h * 0.45, front_z), Vector3(0.48, wall_h * 0.9, 0.48), Vector3.ZERO, "portico_pillar")
	MidPolyKit.beveled_box(st_conc, Vector3(0.0, wall_h - 0.12, -d * 0.5 - 0.65), Vector3(5.6, 0.34, 1.45), 0.04)

	# Iconic Town Hall cupola / clock-belfry tower + radio mast rising to ~9.5 m
	var cup_y: float = wall_h + pitch_h - 0.15
	MidPolyKit.beveled_box(st_conc, Vector3(0.0, cup_y + 1.15, -1.2), Vector3(3.1, 2.30, 3.1), 0.08)
	MidPolyKit.beveled_box(st_brass, Vector3(0.0, cup_y + 1.35, -2.78), Vector3(0.95, 0.95, 0.08), 0.02)
	_emit_sloped_prism(st_roof, Vector3(0.0, cup_y + 2.30, -1.2), Vector2(3.4, 3.4), Vector2(0.45, 0.45), 1.35, 0.0)
	# Tall HQ radio antenna mast beside cupola
	var mast_y: float = wall_h + pitch_h * 0.6
	MidPolyKit.cylinder_ringed(st_gun, Vector3(3.6, mast_y, 1.8), Vector3.UP, 0.08, 0.035, 4.2, 10, 3)
	MidPolyKit.beveled_box(st_gun, Vector3(3.6, mast_y + 3.1, 1.8), Vector3(1.9, 0.05, 0.05), 0.01)
	MidPolyKit.beveled_box(st_gun, Vector3(3.6, mast_y + 3.7, 1.8), Vector3(0.05, 0.05, 1.6), 0.01)
	MidPolyKit.beveled_box(st_fac, Vector3(0.0, cup_y + 3.95, -1.2), Vector3(1.2, 0.68, 0.04), 0.008)
	MidPolyKit.cylinder_ringed(st_gun, Vector3(-0.62, cup_y + 3.50, -1.2), Vector3.UP, 0.035, 0.025, 1.15, 8, 1)
	if tier >= 3:
		# Reinforced concrete blast buttresses on Tier 3 Town Hall
		for sx in [-1.0, 1.0]:
			_emit_sloped_prism(st_conc, Vector3(sx * (w * 0.5 + 0.35), 0.0, 0.0), Vector2(0.75, d * 0.72), Vector2(0.28, d * 0.66), 2.2, 0.0)

	# Rich interior: central HQ map table, dual radio consoles, rifle rack, crate pallets
	_add_map_table_and_radio(batch_int, cols, Vector3(0.0, 0.0, 0.4), Vector3(-4.2, 0.0, 0.0))
	_add_rifle_rack(batch_int, cols, Vector3(5.6, 0.0, -3.2), PI * 0.5)
	_add_rifle_rack(batch_int, cols, Vector3(5.6, 0.0, -1.0), PI * 0.5)

	var crate_m: ArrayMesh = _get_crate_mesh(Vector3(0.92, 0.56, 0.62), "crate_wood")
	var crate_positions: Array[Vector3] = [
		Vector3(-5.8, 0.0, 4.4),
		Vector3(-4.7, 0.0, 4.4),
		Vector3(-5.3, 0.56, 4.4),
		Vector3(5.4, 0.0, 4.2),
		Vector3(4.3, 0.0, 4.2),
	]
	for idx in range(crate_positions.size()):
		int_parts.append({"name": "SupplyCrate_%d" % idx, "mesh": crate_m, "xform": Transform3D(Basis.IDENTITY, crate_positions[idx])})
	_add_col(cols, Transform3D.IDENTITY, Vector3(-5.25, 0.56, 4.4), Vector3(2.2, 1.12, 0.72), Vector3.ZERO, "interior_crates_sw")
	_add_col(cols, Transform3D.IDENTITY, Vector3(4.85, 0.28, 4.2), Vector3(2.1, 0.56, 0.72), Vector3.ZERO, "interior_crates_se")


static func _decorate_relic_base(
	batch_ext: MidPolyKit.SurfaceBatch,
	batch_int: MidPolyKit.SurfaceBatch,
	parts: Array[Dictionary],
	int_parts: Array[Dictionary],
	cols: Array[Dictionary],
	w: float,
	d: float,
	wall_h: float,
	pitch_h: float,
	tier: int,
	faction_mat: String
) -> void:
	var st_stone: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat("concrete_weathered" if tier < 3 else "concrete_reinforced"))
	var st_gun: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_fac: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat(faction_mat))

	# Fortified battered stone corner bastions & crenellated parapet wall crowning the citadel
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_emit_sloped_prism(st_stone, Vector3(sx * (w * 0.5 + 0.15), 0.0, sz * (d * 0.5 + 0.15)), Vector2(1.45, 1.45), Vector2(0.95, 0.95), wall_h + 0.95, 0.0)
			_add_col(cols, Transform3D.IDENTITY, Vector3(sx * (w * 0.5 + 0.15), wall_h * 0.5, sz * (d * 0.5 + 0.15)), Vector3(1.2, wall_h, 1.2), Vector3.ZERO, "bastion_corner")

	# Merlon battlements along front & rear parapet eaves
	for sz in [-1.0, 1.0]:
		for mi in range(5):
			var mx: float = lerpf(-w * 0.36, w * 0.36, float(mi) / 4.0)
			MidPolyKit.beveled_box(st_stone, Vector3(mx, wall_h + 0.58, sz * (d * 0.5 - 0.12)), Vector3(0.95, 0.85, 0.38), 0.04)

	# Roof stone command watch turret & radio whip
	var top_y: float = wall_h + pitch_h
	MidPolyKit.cylinder_ringed(st_stone, Vector3(0.0, top_y - 0.2, 0.0), Vector3.UP, 1.85, 1.70, 1.65, 12, 2)
	MidPolyKit.cylinder_ringed(st_gun, Vector3(0.0, top_y + 1.40, 0.0), Vector3.UP, 0.07, 0.03, 2.4, 8, 2)
	MidPolyKit.beveled_box(st_fac, Vector3(0.55, top_y + 3.10, 0.0), Vector3(1.05, 0.56, 0.03), 0.008)

	# Exterior flanking sandbag breastworks
	var sb_m: ArrayMesh = _get_sandbag_course(3.2, 3, 0.95)
	parts.append({"name": "RelicSandbag_L", "mesh": sb_m, "xform": Transform3D(Basis.IDENTITY, Vector3(-3.8, 0.0, -d * 0.5 - 0.45))})
	parts.append({"name": "RelicSandbag_R", "mesh": sb_m, "xform": Transform3D(Basis.IDENTITY, Vector3(3.8, 0.0, -d * 0.5 - 0.45))})

	# Interior map table, radio console, rifle rack, crate stacks
	_add_map_table_and_radio(batch_int, cols, Vector3(0.0, 0.0, 0.5), Vector3(-3.6, 0.0, 0.2))
	_add_rifle_rack(batch_int, cols, Vector3(4.6, 0.0, -2.2), PI * 0.5)
	var crate_m: ArrayMesh = _get_crate_mesh(Vector3(0.90, 0.55, 0.60), "crate_wood")
	int_parts.append({"name": "RelicCrate_0", "mesh": crate_m, "xform": Transform3D(Basis.IDENTITY, Vector3(-4.5, 0.0, 3.6))})
	int_parts.append({"name": "RelicCrate_1", "mesh": crate_m, "xform": Transform3D(Basis.IDENTITY, Vector3(-4.5, 0.55, 3.6))})
	int_parts.append({"name": "RelicCrate_2", "mesh": crate_m, "xform": Transform3D(Basis.IDENTITY, Vector3(4.4, 0.0, 3.4))})


static func _decorate_fob(
	batch_ext: MidPolyKit.SurfaceBatch,
	batch_int: MidPolyKit.SurfaceBatch,
	parts: Array[Dictionary],
	int_parts: Array[Dictionary],
	cols: Array[Dictionary],
	w: float,
	d: float,
	wall_h: float,
	pitch_h: float,
	faction_mat: String
) -> void:
	var st_gun: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_fac: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat(faction_mat))

	# Perimeter sandbag skirts flanking front entrance
	var sb_front: ArrayMesh = _get_sandbag_course(3.0, 3, 1.0)
	parts.append({"name": "FOB_Sandbag_L", "mesh": sb_front, "xform": Transform3D(Basis.IDENTITY, Vector3(-3.1, 0.0, -d * 0.5 - 0.35))})
	parts.append({"name": "FOB_Sandbag_R", "mesh": sb_front, "xform": Transform3D(Basis.IDENTITY, Vector3(3.1, 0.0, -d * 0.5 - 0.35))})

	# Roof radio mast & pennant
	var mast_y: float = wall_h + pitch_h * 0.5
	MidPolyKit.cylinder_ringed(st_gun, Vector3(-2.6, mast_y, -1.6), Vector3.UP, 0.06, 0.025, 3.2, 8, 2)
	MidPolyKit.beveled_box(st_gun, Vector3(-2.6, mast_y + 2.4, -1.6), Vector3(1.2, 0.04, 0.04), 0.008)
	MidPolyKit.beveled_box(st_fac, Vector3(-2.15, mast_y + 2.85, -1.6), Vector3(0.85, 0.46, 0.03), 0.006)

	# Interior: tactical table, radio desk, rifle rack, crates, field cot
	_add_map_table_and_radio(batch_int, cols, Vector3(0.0, 0.0, 0.4), Vector3(-2.8, 0.0, 0.2))
	_add_rifle_rack(batch_int, cols, Vector3(3.5, 0.0, -1.2), PI * 0.5)
	_add_field_cot(batch_int, Vector3(3.2, 0.0, 1.8), 0.0)

	var crate_m: ArrayMesh = _get_crate_mesh(Vector3(0.86, 0.52, 0.58), "crate_wood")
	int_parts.append({"name": "FOB_Crate_0", "mesh": crate_m, "xform": Transform3D(Basis.IDENTITY, Vector3(-3.3, 0.0, 2.3))})
	int_parts.append({"name": "FOB_Crate_1", "mesh": crate_m, "xform": Transform3D(Basis.IDENTITY, Vector3(-3.3, 0.52, 2.3))})
	var drum_m: ArrayMesh = _get_fuel_drum_mesh()
	parts.append({"name": "FOB_Drum", "mesh": drum_m, "xform": Transform3D(Basis.IDENTITY, Vector3(w * 0.5 + 0.65, 0.0, 1.8))})


static func _decorate_command_post(
	batch_ext: MidPolyKit.SurfaceBatch,
	batch_int: MidPolyKit.SurfaceBatch,
	parts: Array[Dictionary],
	int_parts: Array[Dictionary],
	cols: Array[Dictionary],
	w: float,
	d: float,
	wall_h: float,
	pitch_h: float,
	faction_mat: String
) -> void:
	var st_gun: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_fac: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat(faction_mat))
	var st_wood: SurfaceTool = batch_int.get_st(PBRMaterials.get_mat("timber_planks"))

	# Tall twin-mast tactical radio antenna array on roof
	var mast_y: float = wall_h + pitch_h * 0.7
	MidPolyKit.cylinder_ringed(st_gun, Vector3(-2.4, mast_y, 0.0), Vector3.UP, 0.075, 0.03, 3.8, 10, 3)
	MidPolyKit.cylinder_ringed(st_gun, Vector3(2.4, mast_y, 0.0), Vector3.UP, 0.06, 0.025, 3.2, 8, 2)
	MidPolyKit.beveled_box(st_gun, Vector3(0.0, mast_y + 2.9, 0.0), Vector3(4.85, 0.03, 0.03), 0.006)
	MidPolyKit.beveled_box(st_gun, Vector3(-2.4, mast_y + 3.4, 0.0), Vector3(1.4, 0.04, 0.04), 0.008)
	MidPolyKit.beveled_box(st_fac, Vector3(2.8, mast_y + 2.85, 0.0), Vector3(0.75, 0.42, 0.03), 0.006)

	# Exterior protective sandbags flanking front
	var sb_m: ArrayMesh = _get_sandbag_course(2.6, 3, 0.96)
	parts.append({"name": "CP_Sandbag_L", "mesh": sb_m, "xform": Transform3D(Basis.IDENTITY, Vector3(-2.7, 0.0, -d * 0.5 - 0.35))})
	parts.append({"name": "CP_Sandbag_R", "mesh": sb_m, "xform": Transform3D(Basis.IDENTITY, Vector3(2.7, 0.0, -d * 0.5 - 0.35))})

	# Prominent central HQ Map Table + dual radio stations + map stools
	_add_map_table_and_radio(batch_int, cols, Vector3(0.0, 0.0, 0.15), Vector3(-2.7, 0.0, -0.35))
	_add_radio_desk(batch_int, cols, Vector3(2.7, 0.0, -0.35), -PI * 0.5)
	for sx in [-0.75, 0.75]:
		MidPolyKit.beveled_box(st_wood, Vector3(sx, 0.46, 1.15), Vector3(0.38, 0.06, 0.38), 0.01)
		MidPolyKit.beveled_box(st_wood, Vector3(sx, 0.22, 1.15), Vector3(0.08, 0.44, 0.08), 0.01)

	var crate_m: ArrayMesh = _get_crate_mesh(Vector3(0.84, 0.50, 0.56), "crate_wood")
	int_parts.append({"name": "CP_Crate_0", "mesh": crate_m, "xform": Transform3D(Basis.IDENTITY, Vector3(-w * 0.34, 0.0, d * 0.30))})


static func _decorate_barracks(
	batch_ext: MidPolyKit.SurfaceBatch,
	batch_int: MidPolyKit.SurfaceBatch,
	_parts: Array[Dictionary],
	int_parts: Array[Dictionary],
	cols: Array[Dictionary],
	w: float,
	d: float,
	wall_h: float
) -> void:
	var st_gun: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_stove: SurfaceTool = batch_int.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_locker: SurfaceTool = batch_int.get_st(PBRMaterials.get_mat("armor_slate"))

	# Roof stove flue chimney
	MidPolyKit.cylinder_ringed(st_gun, Vector3(-4.2, wall_h + 0.3, 0.0), Vector3.UP, 0.14, 0.12, 1.65, 10, 2)
	MidPolyKit.cylinder_ringed(st_gun, Vector3(-4.2, wall_h + 1.92, 0.0), Vector3.UP, 0.24, 0.06, 0.14, 10, 1)

	# 4 double-tier military bunk beds + tall steel lockers arrayed neatly leaving a wide central walk-through aisle!
	var bunk_xs: Array[float] = [-4.6, -2.4, 2.4, 4.6]
	for bx in bunk_xs:
		for sz in [-1.0, 1.0]:
			var bz: float = sz * (d * 0.5 - 1.45)
			var yaw: float = 0.0 if sz < 0.0 else PI
			_add_bunk_bed(batch_int, Vector3(bx, 0.0, bz), yaw)
			_add_col(cols, Transform3D.IDENTITY, Vector3(bx, 0.90, bz), Vector3(0.95, 1.80, 2.00), Vector3.ZERO, "bunk")
			# Tall troop locker beside each bunk
			var lx: float = bx + (0.78 if bx < 0.0 else -0.78)
			var lz: float = sz * (d * 0.5 - 0.68)
			MidPolyKit.beveled_box(st_locker, Vector3(lx, 0.92, lz), Vector3(0.52, 1.84, 0.54), 0.018)
			_add_col(cols, Transform3D.IDENTITY, Vector3(lx, 0.92, lz), Vector3(0.54, 1.84, 0.56), Vector3.ZERO, "locker")

	# Interior cast-iron potbelly stove & vertical flue pipe on west side
	MidPolyKit.cylinder_ringed(st_stove, Vector3(-4.2, 0.05, 0.0), Vector3.UP, 0.32, 0.28, 1.05, 12, 2)
	MidPolyKit.cylinder_ringed(st_stove, Vector3(-4.2, 1.10, 0.0), Vector3.UP, 0.11, 0.11, wall_h - 0.8, 10, 2)
	_add_col(cols, Transform3D.IDENTITY, Vector3(-4.2, 0.58, 0.0), Vector3(0.68, 1.16, 0.68), Vector3.ZERO, "stove")

	var crate_m: ArrayMesh = _get_crate_mesh(Vector3(0.84, 0.48, 0.54), "crate_wood")
	int_parts.append({"name": "FootlockerCrate_0", "mesh": crate_m, "xform": Transform3D(Basis.IDENTITY, Vector3(w * 0.40, 0.0, 0.0))})


static func _decorate_armory(
	_batch_ext: MidPolyKit.SurfaceBatch,
	batch_int: MidPolyKit.SurfaceBatch,
	parts: Array[Dictionary],
	int_parts: Array[Dictionary],
	cols: Array[Dictionary],
	w: float,
	d: float,
	_wall_h: float,
	faction_mat: String
) -> void:
	var st_wood: SurfaceTool = batch_int.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_steel: SurfaceTool = batch_int.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_brass: SurfaceTool = batch_int.get_st(PBRMaterials.get_mat("brass_casing"))
	var st_fac: SurfaceTool = batch_int.get_st(PBRMaterials.get_mat(faction_mat))

	# Exterior protective sandbags flanking front doorway
	var sb_m: ArrayMesh = _get_sandbag_course(2.8, 3, 1.0)
	parts.append({"name": "Armory_Sandbag_L", "mesh": sb_m, "xform": Transform3D(Basis.IDENTITY, Vector3(-3.1, 0.0, -d * 0.5 - 0.35))})
	parts.append({"name": "Armory_Sandbag_R", "mesh": sb_m, "xform": Transform3D(Basis.IDENTITY, Vector3(3.1, 0.0, -d * 0.5 - 0.35))})

	# 4 stocked mid-poly rifle racks lining the east & west interior walls
	_add_rifle_rack(batch_int, cols, Vector3(-w * 0.5 + 0.95, 0.0, -1.35), -PI * 0.5)
	_add_rifle_rack(batch_int, cols, Vector3(-w * 0.5 + 0.95, 0.0, 1.15), -PI * 0.5)
	_add_rifle_rack(batch_int, cols, Vector3(w * 0.5 - 0.95, 0.0, -1.35), PI * 0.5)
	_add_rifle_rack(batch_int, cols, Vector3(w * 0.5 - 0.95, 0.0, 1.15), PI * 0.5)

	# Heavy quartermaster issuing counter at rear of room (wide clear walkway from doorway!)
	MidPolyKit.beveled_box(st_wood, Vector3(0.0, 0.52, 1.85), Vector3(4.2, 1.04, 0.78), 0.025)
	MidPolyKit.beveled_box(st_steel, Vector3(0.0, 1.06, 1.85), Vector3(4.32, 0.06, 0.86), 0.015)
	MidPolyKit.beveled_box(st_fac, Vector3(0.0, 0.52, 1.44), Vector3(3.8, 0.80, 0.04), 0.01)
	_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, 0.54, 1.85), Vector3(4.3, 1.08, 0.84), Vector3.ZERO, "armory_counter")

	# Ordnance shell display rack behind counter
	for i in range(6):
		MidPolyKit.cylinder_ringed(st_brass, Vector3(-1.25 + float(i) * 0.50, 0.04, 3.05), Vector3.UP, 0.065, 0.052, 0.68, 10, 2)

	# Stacked wooden weapon & ammo crate pallets
	var crate_m: ArrayMesh = _get_crate_mesh(Vector3(0.92, 0.55, 0.62), "crate_wood")
	var pallet_pts: Array[Vector3] = [
		Vector3(-2.6, 0.0, 2.85),
		Vector3(-1.6, 0.0, 2.85),
		Vector3(-2.1, 0.55, 2.85),
		Vector3(2.6, 0.0, 2.85),
		Vector3(1.6, 0.0, 2.85),
		Vector3(2.1, 0.55, 2.85),
	]
	for pi in range(pallet_pts.size()):
		int_parts.append({"name": "ArmoryCrate_%d" % pi, "mesh": crate_m, "xform": Transform3D(Basis.IDENTITY, pallet_pts[pi])})
	_add_col(cols, Transform3D.IDENTITY, Vector3(-2.1, 0.55, 2.85), Vector3(2.0, 1.10, 0.66), Vector3.ZERO, "crate_pallet_l")
	_add_col(cols, Transform3D.IDENTITY, Vector3(2.1, 0.55, 2.85), Vector3(2.0, 1.10, 0.66), Vector3.ZERO, "crate_pallet_r")


static func _decorate_field_hospital(
	batch_ext: MidPolyKit.SurfaceBatch,
	batch_int: MidPolyKit.SurfaceBatch,
	_parts: Array[Dictionary],
	int_parts: Array[Dictionary],
	cols: Array[Dictionary],
	w: float,
	d: float,
	wall_h: float,
	pitch_h: float
) -> void:
	var st_white: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat("armor_winter"))
	var st_red: SurfaceTool = batch_ext.get_st(PBRMaterials.get_mat("brick_masonry", Color(0.95, 0.22, 0.18)))
	var st_steel: SurfaceTool = batch_int.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_sheet: SurfaceTool = batch_int.get_st(PBRMaterials.get_mat("armor_winter"))

	# High-visibility roof & gable medical Red Cross insignia boards
	var badge_y: float = wall_h + pitch_h + 0.08
	MidPolyKit.beveled_box(st_white, Vector3(0.0, badge_y, 0.0), Vector3(2.6, 0.06, 2.6), 0.015)
	MidPolyKit.beveled_box(st_red, Vector3(0.0, badge_y + 0.04, 0.0), Vector3(1.85, 0.04, 0.52), 0.008)
	MidPolyKit.beveled_box(st_red, Vector3(0.0, badge_y + 0.04, 0.0), Vector3(0.52, 0.04, 1.85), 0.008)
	# Front gable cross sign
	MidPolyKit.beveled_box(st_white, Vector3(0.0, wall_h + 0.44, -d * 0.5 - 0.06), Vector3(1.10, 0.90, 0.06), 0.012)
	MidPolyKit.beveled_box(st_red, Vector3(0.0, wall_h + 0.44, -d * 0.5 - 0.10), Vector3(0.66, 0.20, 0.04), 0.006)
	MidPolyKit.beveled_box(st_red, Vector3(0.0, wall_h + 0.44, -d * 0.5 - 0.10), Vector3(0.20, 0.66, 0.04), 0.006)

	# 4 Hospital Cots + IV stands along east & west bays
	for sx in [-1.0, 1.0]:
		for sz in [-1.55, 1.55]:
			var cx: float = sx * (w * 0.5 - 1.65)
			_add_field_cot(batch_int, Vector3(cx, 0.0, sz), PI * 0.5)
			# Steel IV drip stand beside each cot
			MidPolyKit.cylinder_ringed(st_steel, Vector3(cx - sx * 0.95, 0.0, sz - 0.55), Vector3.UP, 0.028, 0.020, 1.85, 8, 1)
			MidPolyKit.beveled_box(st_steel, Vector3(cx - sx * 0.95, 1.84, sz - 0.55), Vector3(0.32, 0.03, 0.03), 0.006)
			_add_col(cols, Transform3D.IDENTITY, Vector3(cx, 0.38, sz), Vector3(2.05, 0.76, 0.94), Vector3.ZERO, "hospital_cot")

	# Central triage / surgical table + medicine cabinet
	MidPolyKit.beveled_box(st_steel, Vector3(0.0, 0.86, 0.0), Vector3(1.65, 0.08, 0.92), 0.018)
	MidPolyKit.beveled_box(st_sheet, Vector3(0.0, 0.92, 0.0), Vector3(1.50, 0.04, 0.78), 0.012)
	for lx in [-0.70, 0.70]:
		for lz in [-0.36, 0.36]:
			MidPolyKit.cylinder_ringed(st_steel, Vector3(lx, 0.0, lz), Vector3.UP, 0.035, 0.035, 0.84, 8, 1)
	_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, 0.46, 0.0), Vector3(1.65, 0.92, 0.92), Vector3.ZERO, "triage_table")

	# Medical supply crates
	var med_crate: ArrayMesh = _get_crate_mesh(Vector3(0.76, 0.46, 0.52), "armor_winter")
	int_parts.append({"name": "MedCrate_0", "mesh": med_crate, "xform": Transform3D(Basis.IDENTITY, Vector3(-2.1, 0.0, -3.1))})
	int_parts.append({"name": "MedCrate_1", "mesh": med_crate, "xform": Transform3D(Basis.IDENTITY, Vector3(2.1, 0.0, -3.1))})
	int_parts.append({"name": "MedCrate_2", "mesh": med_crate, "xform": Transform3D(Basis.IDENTITY, Vector3(2.1, 0.46, -3.1))})


# ------------------------------------------------------------------ reusable interior prop emitters

static func _add_map_table_and_radio(
	batch: MidPolyKit.SurfaceBatch,
	cols: Array[Dictionary],
	table_pos: Vector3,
	radio_pos: Vector3
) -> void:
	var st_wood: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_map: SurfaceTool = batch.get_st(PBRMaterials.get_mat("plaster_wall"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))

	# Tactical oak HQ map table
	MidPolyKit.beveled_box(st_wood, table_pos + Vector3(0.0, 0.86, 0.0), Vector3(2.35, 0.11, 1.48), 0.02)
	MidPolyKit.beveled_box(st_map, table_pos + Vector3(0.0, 0.93, 0.0), Vector3(2.02, 0.03, 1.18), 0.008)
	# Brass map pins / lantern on corner
	MidPolyKit.cylinder_ringed(st_brass, table_pos + Vector3(0.88, 0.92, -0.48), Vector3.UP, 0.08, 0.06, 0.24, 10, 1)
	for lx in [-1.04, 1.04]:
		for lz in [-0.62, 0.62]:
			MidPolyKit.beveled_box(st_wood, table_pos + Vector3(lx, 0.41, lz), Vector3(0.12, 0.82, 0.12), 0.015)
	_add_col(cols, Transform3D.IDENTITY, table_pos + Vector3(0.0, 0.48, 0.0), Vector3(2.38, 0.96, 1.50), Vector3.ZERO, "map_table")

	_add_radio_desk(batch, cols, radio_pos, PI * 0.5)


static func _add_radio_desk(
	batch: MidPolyKit.SurfaceBatch,
	cols: Array[Dictionary],
	desk_pos: Vector3,
	yaw_rad: float
) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw_rad), desk_pos)
	var st_wood: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))

	MidPolyKit.beveled_box(st_wood, Vector3(0.0, 0.78, 0.0), Vector3(1.55, 0.09, 0.78), 0.015, xf)
	for sx in [-0.68, 0.68]:
		MidPolyKit.beveled_box(st_wood, Vector3(sx, 0.38, 0.0), Vector3(0.10, 0.76, 0.68), 0.012, xf)
	# Transceiver console + frequency dial panel + handset
	MidPolyKit.beveled_box(st_gun, Vector3(-0.22, 1.06, -0.08), Vector3(0.76, 0.48, 0.42), 0.02, xf)
	MidPolyKit.beveled_box(st_brass, Vector3(-0.22, 1.12, 0.14), Vector3(0.56, 0.22, 0.03), 0.006, xf)
	MidPolyKit.beveled_box(st_gun, Vector3(0.42, 0.94, 0.02), Vector3(0.32, 0.24, 0.28), 0.015, xf)
	_add_col(cols, xf, Vector3(0.0, 0.65, 0.0), Vector3(1.55, 1.30, 0.80), Vector3.ZERO, "radio_desk")


static func _add_rifle_rack(
	batch: MidPolyKit.SurfaceBatch,
	cols: Array[Dictionary],
	rack_pos: Vector3,
	yaw_rad: float
) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw_rad), rack_pos)
	var st_frame: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_stock: SurfaceTool = batch.get_st(PBRMaterials.get_mat("weapon_wood"))
	var st_steel: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))

	# Wooden armory rifle rack base, side uprights, and notched barrel rest bar
	MidPolyKit.beveled_box(st_frame, Vector3(0.0, 0.08, 0.0), Vector3(1.75, 0.16, 0.46), 0.015, xf)
	MidPolyKit.beveled_box(st_frame, Vector3(0.0, 0.96, -0.14), Vector3(1.75, 0.10, 0.14), 0.012, xf)
	for sx in [-0.82, 0.82]:
		MidPolyKit.beveled_box(st_frame, Vector3(sx, 0.62, -0.10), Vector3(0.10, 1.08, 0.34), 0.012, xf)

	# 6 upright mid-poly service rifles resting in the rack
	for ri in range(6):
		var rx: float = lerpf(-0.62, 0.62, float(ri) / 5.0)
		var r_xf: Transform3D = xf * Transform3D(Basis(Vector3.RIGHT, 0.14), Vector3(rx, 0.16, 0.06))
		MidPolyKit.beveled_box(st_stock, Vector3(0.0, 0.32, 0.0), Vector3(0.048, 0.64, 0.105), 0.008, r_xf)
		MidPolyKit.beveled_box(st_steel, Vector3(0.0, 0.68, -0.01), Vector3(0.036, 0.18, 0.055), 0.006, r_xf)
		var barrel_base: Vector3 = r_xf * Vector3(0.0, 0.72, -0.01)
		var barrel_up: Vector3 = (r_xf.basis * Vector3.UP).normalized()
		MidPolyKit.cylinder_ringed(st_steel, barrel_base, barrel_up, 0.016, 0.013, 0.56, 8, 1)

	_add_col(cols, xf, Vector3(0.0, 0.68, 0.0), Vector3(1.80, 1.36, 0.52), Vector3.ZERO, "rifle_rack")


static func _add_bunk_bed(batch: MidPolyKit.SurfaceBatch, pos: Vector3, yaw_rad: float) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw_rad), pos)
	var st_frame: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_bed: SurfaceTool = batch.get_st(PBRMaterials.get_mat("sandbag_burlap"))
	var st_pillow: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_winter"))

	for sx in [-0.42, 0.42]:
		for sz in [-0.94, 0.94]:
			MidPolyKit.beveled_box(st_frame, Vector3(sx, 0.92, sz), Vector3(0.055, 1.84, 0.055), 0.008, xf)
	for by in [0.46, 1.36]:
		MidPolyKit.beveled_box(st_frame, Vector3(0.0, by, 0.0), Vector3(0.88, 0.07, 1.94), 0.01, xf)
		MidPolyKit.beveled_box(st_bed, Vector3(0.0, by + 0.11, 0.0), Vector3(0.82, 0.15, 1.84), 0.025, xf)
		MidPolyKit.beveled_box(st_pillow, Vector3(0.0, by + 0.21, -0.68), Vector3(0.56, 0.10, 0.34), 0.02, xf)


static func _add_field_cot(batch: MidPolyKit.SurfaceBatch, pos: Vector3, yaw_rad: float) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw_rad), pos)
	var st_frame: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_sheet: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_winter"))

	MidPolyKit.beveled_box(st_frame, Vector3(0.0, 0.42, 0.0), Vector3(0.88, 0.07, 1.96), 0.012, xf)
	MidPolyKit.beveled_box(st_sheet, Vector3(0.0, 0.54, 0.0), Vector3(0.82, 0.16, 1.86), 0.025, xf)
	for sx in [-0.40, 0.40]:
		for sz in [-0.90, 0.90]:
			MidPolyKit.beveled_box(st_frame, Vector3(sx, 0.28, sz), Vector3(0.05, 0.56, 0.05), 0.008, xf)


# ------------------------------------------------------------------ industry & logistics (7)

static func _build_industry_structure(
	def_id: String,
	def: Dictionary,
	tier: int,
	faction_mat: String
) -> Dictionary:
	var fp: Vector2 = def.get("footprint_m", Vector2(10.0, 10.0)) as Vector2
	var w: float = fp.x
	var d: float = fp.y
	var h: float = float(def.get("height_m", 6.0))

	var batch := MidPolyKit.SurfaceBatch.new()
	var parts: Array[Dictionary] = []
	var cols: Array[Dictionary] = []

	var st_conc: SurfaceTool = batch.get_st(PBRMaterials.get_mat("concrete_reinforced"))
	var st_weath: SurfaceTool = batch.get_st(PBRMaterials.get_mat("concrete_weathered"))
	var st_iron: SurfaceTool = batch.get_st(PBRMaterials.get_mat("corrugated_iron"))
	var st_steel: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_brick: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brick_masonry"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))
	var st_glass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("dark_glass"))
	var st_fac: SurfaceTool = batch.get_st(PBRMaterials.get_mat(faction_mat))
	var st_mud: SurfaceTool = batch.get_st(PBRMaterials.get_mat("mud_earth"))

	# Industrial concrete foundation pad
	MidPolyKit.beveled_box(st_weath, Vector3(0.0, -0.15, 0.0), Vector3(w + 0.4, 0.30, d + 0.4), 0.04)
	_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, -0.15, 0.0), Vector3(w + 0.3, 0.30, d + 0.3), Vector3.ZERO, "pad")

	var drum_m: ArrayMesh = _get_fuel_drum_mesh()
	var crate_m: ArrayMesh = _get_crate_mesh(Vector3(0.95, 0.58, 0.65), "crate_wood")

	match def_id:
		"refinery":
			# Main corrugated smelter hall (west half) + twin flanged smokestacks + ore hopper + tank cluster
			var hall_w: float = 9.2
			var hall_d: float = 9.6
			var hall_h: float = 5.4
			MidPolyKit.beveled_box(st_brick, Vector3(-2.6, 1.1, 0.0), Vector3(hall_w, 2.2, hall_d), 0.05)
			MidPolyKit.beveled_box(st_iron, Vector3(-2.6, 3.8, 0.0), Vector3(hall_w - 0.08, 3.2, hall_d - 0.08), 0.05)
			_emit_gable_wall(st_iron, Vector3(-2.6, hall_h, -hall_d * 0.5 + 0.16), hall_w, 1.5, 0.32)
			_emit_gable_wall(st_iron, Vector3(-2.6, hall_h, hall_d * 0.5 - 0.16), hall_w, 1.5, 0.32)
			parts.append({"name": "RefineryRoof", "mesh": _get_corrugated_roof(hall_w, hall_d, 1.5, "corrugated_iron"), "xform": Transform3D(Basis.IDENTITY, Vector3(-2.6, hall_h, 0.0))})
			_add_col(cols, Transform3D.IDENTITY, Vector3(-2.6, hall_h * 0.55, 0.0), Vector3(hall_w, hall_h * 1.1, hall_d), Vector3.ZERO, "smelter_hall")

			# Twin tall flanged industrial smokestacks rising to 10.2 m
			var stack_cnt: int = 2 if tier == 1 else 3
			for si in range(stack_cnt):
				var sz: float = lerpf(-3.0, 3.0, float(si) / float(maxi(1, stack_cnt - 1)))
				_emit_flanged_smokestack(batch, Vector3(-5.8, 2.2, sz), 0.62, 0.44, 8.0)
				_add_col(cols, Transform3D.IDENTITY, Vector3(-5.8, 5.2, sz), Vector3(1.25, 8.0, 1.25), Vector3.ZERO, "smokestack")

			# Heavy tapered steel ore feed hopper & inclined conveyor chute (east yard)
			_emit_sloped_prism(st_steel, Vector3(4.6, 2.2, -2.6), Vector2(1.4, 1.4), Vector2(3.6, 3.2), 2.2, 0.0)
			for lx in [3.2, 6.0]:
				for lz in [-3.9, -1.3]:
					MidPolyKit.beveled_box(st_gun, Vector3(lx, 1.4, lz), Vector3(0.24, 2.8, 0.24), 0.02)
			var chute_xf := Transform3D(Basis(Vector3.BACK, 0.35), Vector3(2.8, 3.4, -2.6))
			MidPolyKit.beveled_box(st_steel, Vector3.ZERO, Vector3(3.6, 0.55, 1.1), 0.03, chute_xf)
			_add_col(cols, Transform3D.IDENTITY, Vector3(4.6, 2.2, -2.6), Vector3(3.6, 4.4, 3.2), Vector3.ZERO, "ore_hopper")

			# Cylindrical cracking / diesel storage tank + fuel drum cluster & loading crates
			MidPolyKit.cylinder_ringed(st_fac, Vector3(4.8, 0.0, 2.6), Vector3.UP, 1.65, 1.60, 4.4, 16, 2)
			MidPolyKit.cylinder_ringed(st_gun, Vector3(4.8, 4.4, 2.6), Vector3.UP, 1.72, 0.90, 0.45, 16, 1)
			_add_col(cols, Transform3D.IDENTITY, Vector3(4.8, 2.4, 2.6), Vector3(3.3, 4.8, 3.3), Vector3.ZERO, "cracking_tank")

			for di in range(4):
				parts.append({"name": "RefDrum_%d" % di, "mesh": drum_m, "xform": Transform3D(Basis.IDENTITY, Vector3(2.6 + float(di & 1) * 0.72, 0.0, 3.8 + float(di >> 1) * 0.72))})
			parts.append({"name": "RefCrate_0", "mesh": crate_m, "xform": Transform3D(Basis.IDENTITY, Vector3(3.2, 0.0, 0.5))})
			parts.append({"name": "RefCrate_1", "mesh": crate_m, "xform": Transform3D(Basis.IDENTITY, Vector3(4.3, 0.0, 0.5))})

		"factory":
			# Heavy munitions factory hall with skylight monitors, loading crane gantry, smokestack, and dock
			var hall_w: float = 11.2
			var hall_d: float = 12.2
			var hall_h: float = 5.6
			MidPolyKit.beveled_box(st_brick, Vector3(-1.8, 1.25, 0.0), Vector3(hall_w, 2.5, hall_d), 0.06)
			MidPolyKit.beveled_box(st_iron, Vector3(-1.8, 4.05, 0.0), Vector3(hall_w - 0.1, 3.1, hall_d - 0.1), 0.05)
			# Dark-glass industrial factory window bands along side & clerestory
			for wz in [-3.4, 0.0, 3.4]:
				MidPolyKit.beveled_box(st_glass, Vector3(-7.42, 3.4, wz), Vector3(0.08, 1.45, 2.4), 0.01)
				MidPolyKit.beveled_box(st_glass, Vector3(3.82, 3.4, wz), Vector3(0.08, 1.45, 2.4), 0.01)
			_emit_gable_wall(st_iron, Vector3(-1.8, hall_h, -hall_d * 0.5 + 0.18), hall_w, 1.85, 0.36)
			_emit_gable_wall(st_iron, Vector3(-1.8, hall_h, hall_d * 0.5 - 0.18), hall_w, 1.85, 0.36)
			parts.append({"name": "FactoryRoof", "mesh": _get_corrugated_roof(hall_w, hall_d, 1.85, "corrugated_iron"), "xform": Transform3D(Basis.IDENTITY, Vector3(-1.8, hall_h, 0.0))})
			_add_col(cols, Transform3D.IDENTITY, Vector3(-1.8, hall_h * 0.55, 0.0), Vector3(hall_w, hall_h * 1.1, hall_d), Vector3.ZERO, "factory_hall")

			# Brick-base flanged factory chimney stack
			MidPolyKit.beveled_box(st_brick, Vector3(-6.8, 1.8, -5.2), Vector3(1.6, 3.6, 1.6), 0.05)
			_emit_flanged_smokestack(batch, Vector3(-6.8, 3.6, -5.2), 0.58, 0.38, 6.2)

			# Exterior east crane gantry & loading dock platform
			_emit_crane_gantry(batch, cols, Vector3(5.6, 0.0, 0.0), 4.0, 10.6, 6.4, faction_mat)
			MidPolyKit.beveled_box(st_conc, Vector3(5.0, 0.45, 0.0), Vector3(2.4, 0.90, 9.6), 0.04)
			_add_col(cols, Transform3D.IDENTITY, Vector3(5.0, 0.45, 0.0), Vector3(2.4, 0.90, 9.6), Vector3.ZERO, "loading_dock")
			for ci in range(6):
				var cz: float = -3.2 + float(ci % 3) * 1.4
				var cy: float = 0.90 if ci < 3 else 1.48
				parts.append({"name": "FacCrate_%d" % ci, "mesh": crate_m, "xform": Transform3D(Basis.IDENTITY, Vector3(5.0, cy, cz))})
			parts.append({"name": "FacDrum_0", "mesh": drum_m, "xform": Transform3D(Basis.IDENTITY, Vector3(5.0, 0.90, 3.4))})
			parts.append({"name": "FacDrum_1", "mesh": drum_m, "xform": Transform3D(Basis.IDENTITY, Vector3(5.7, 0.90, 3.4))})

		"storage_depot":
			# Corrugated open-front depot bay + overhead steel portal crane gantry + dense crate yard
			var bay_w: float = 12.6
			var bay_d: float = 6.2
			var bay_h: float = 4.5
			var rear_wall: Dictionary = _get_wall_segment(bay_w, bay_h, 0.36, "solid", "corrugated_iron")
			var left_wall: Dictionary = _get_wall_segment(bay_d, bay_h, 0.36, "solid", "corrugated_iron")
			var right_wall: Dictionary = _get_wall_segment(bay_d, bay_h, 0.36, "solid", "corrugated_iron")
			var xf_r := Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, 4.4))
			var xf_l := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-6.12, 0.0, 1.45))
			var xf_rg := Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(6.12, 0.0, 1.45))
			parts.append({"name": "DepotWall_Rear", "mesh": rear_wall["mesh"], "xform": xf_r})
			parts.append({"name": "DepotWall_Left", "mesh": left_wall["mesh"], "xform": xf_l})
			parts.append({"name": "DepotWall_Right", "mesh": right_wall["mesh"], "xform": xf_rg})
			_append_transformed_colliders(cols, rear_wall["colliders"] as Array, xf_r)
			_append_transformed_colliders(cols, left_wall["colliders"] as Array, xf_l)
			_append_transformed_colliders(cols, right_wall["colliders"] as Array, xf_rg)
			parts.append({"name": "DepotRoof", "mesh": _get_corrugated_roof(bay_w, bay_d, 1.15, "corrugated_iron"), "xform": Transform3D(Basis.IDENTITY, Vector3(0.0, bay_h, 1.45))})

			# Front portal crane gantry straddling the truck loading lane
			_emit_crane_gantry(batch, cols, Vector3(0.0, 0.0, -3.1), 11.4, 3.2, 5.8, faction_mat)

			# Multi-tier stacked supply crate pallets inside the depot bay
			var idx: int = 0
			for gx in [-4.0, -2.2, 2.2, 4.0]:
				for layer in range(2 if tier == 1 else 3):
					parts.append({"name": "DepotCrate_%d" % idx, "mesh": crate_m, "xform": Transform3D(Basis.IDENTITY, Vector3(gx, float(layer) * 0.58, 2.4))})
					idx += 1
			_add_col(cols, Transform3D.IDENTITY, Vector3(-3.1, 0.85, 2.4), Vector3(3.0, 1.70, 0.90), Vector3.ZERO, "crate_bank_l")
			_add_col(cols, Transform3D.IDENTITY, Vector3(3.1, 0.85, 2.4), Vector3(3.0, 1.70, 0.90), Vector3.ZERO, "crate_bank_r")
			for di in range(3):
				parts.append({"name": "DepotDrum_%d" % di, "mesh": drum_m, "xform": Transform3D(Basis.IDENTITY, Vector3(-0.7 + float(di) * 0.7, 0.0, 3.2))})

		"vehicle_garage":
			# Drive-through vehicle assembly & repair hangar (open front & rear bays, side walls, bridge crane)
			var gar_h: float = 5.0
			var side_l: Dictionary = _get_wall_segment(d - 0.6, gar_h, 0.40, "window", "concrete_reinforced")
			var xf_l := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-w * 0.5 + 0.20, 0.0, 0.0))
			var xf_r := Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(w * 0.5 - 0.20, 0.0, 0.0))
			parts.append({"name": "GarageWall_L", "mesh": side_l["mesh"], "xform": xf_l})
			parts.append({"name": "GarageWall_R", "mesh": side_l["mesh"], "xform": xf_r})
			_append_transformed_colliders(cols, side_l["colliders"] as Array, xf_l)
			_append_transformed_colliders(cols, side_l["colliders"] as Array, xf_r)

			# Heavy overhead entrance lintel portals + corrugated hangar roof
			for sz in [-d * 0.5 + 0.35, d * 0.5 - 0.35]:
				MidPolyKit.beveled_box(st_steel, Vector3(0.0, gar_h - 0.35, sz), Vector3(w, 0.70, 0.50), 0.04)
				MidPolyKit.beveled_box(st_fac, Vector3(0.0, gar_h - 0.35, sz + (-0.27 if sz < 0.0 else 0.27)), Vector3(4.5, 0.45, 0.06), 0.01)
			parts.append({"name": "GarageRoof", "mesh": _get_corrugated_roof(w, d, 1.45, "corrugated_iron"), "xform": Transform3D(Basis.IDENTITY, Vector3(0.0, gar_h, 0.0))})
			_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, gar_h + 0.6, 0.0), Vector3(w, 1.1, d), Vector3.ZERO, "garage_roof")

			# Interior steel overhead hoist gantry beam + workbenches + spare wheels + fuel drums
			MidPolyKit.beveled_box(st_gun, Vector3(0.0, gar_h - 0.85, 0.0), Vector3(w - 1.2, 0.34, 0.42), 0.03)
			MidPolyKit.beveled_box(st_brass, Vector3(0.0, gar_h - 1.25, 0.0), Vector3(0.62, 0.48, 0.55), 0.02)
			# Workshop tool benches along inner walls
			MidPolyKit.beveled_box(st_steel, Vector3(-w * 0.5 + 1.05, 0.48, -1.8), Vector3(0.95, 0.96, 4.2), 0.025)
			MidPolyKit.beveled_box(st_steel, Vector3(w * 0.5 - 1.05, 0.48, 1.8), Vector3(0.95, 0.96, 4.2), 0.025)
			_add_col(cols, Transform3D.IDENTITY, Vector3(-w * 0.5 + 1.05, 0.48, -1.8), Vector3(0.95, 0.96, 4.2), Vector3.ZERO, "bench_l")
			_add_col(cols, Transform3D.IDENTITY, Vector3(w * 0.5 - 1.05, 0.48, 1.8), Vector3(0.95, 0.96, 4.2), Vector3.ZERO, "bench_r")
			var wheel_m: ArrayMesh = _get_wheel_mesh("rubber_tread", faction_mat, 0.48, 0.28, 6)
			parts.append({"name": "SpareWheel_0", "mesh": wheel_m, "xform": Transform3D(Basis(Vector3.UP, 0.25), Vector3(-w * 0.5 + 1.15, 0.48, 2.8))})
			parts.append({"name": "SpareWheel_1", "mesh": wheel_m, "xform": Transform3D(Basis(Vector3.UP, -0.20), Vector3(-w * 0.5 + 1.15, 0.48, 3.5))})
			parts.append({"name": "GarDrum_0", "mesh": drum_m, "xform": Transform3D(Basis.IDENTITY, Vector3(w * 0.5 - 1.15, 0.0, -3.2))})
			parts.append({"name": "GarCrate_0", "mesh": crate_m, "xform": Transform3D(Basis.IDENTITY, Vector3(w * 0.5 - 1.15, 0.0, -2.1))})

		"resource_mine":
			# Corrugated extractor engine house + tall A-frame crane/conveyor headframe + ore hopper + ore pile
			MidPolyKit.beveled_box(st_iron, Vector3(-2.2, 1.8, 1.8), Vector3(4.6, 3.6, 4.8), 0.05)
			parts.append({"name": "MineHouseRoof", "mesh": _get_corrugated_roof(4.6, 4.8, 0.85, "corrugated_iron"), "xform": Transform3D(Basis.IDENTITY, Vector3(-2.2, 3.6, 1.8))})
			_emit_flanged_smokestack(batch, Vector3(-3.8, 3.6, 3.2), 0.28, 0.22, 3.4)
			_add_col(cols, Transform3D.IDENTITY, Vector3(-2.2, 1.9, 1.8), Vector3(4.6, 3.8, 4.8), Vector3.ZERO, "mine_house")

			# Steel A-frame extractor headframe & conveyor chute
			for sx in [-1.5, 1.5]:
				var leg_f := Transform3D(Basis(Vector3.RIGHT, 0.22), Vector3(sx, 3.1, -2.8))
				var leg_b := Transform3D(Basis(Vector3.RIGHT, -0.22), Vector3(sx, 3.1, -0.8))
				MidPolyKit.beveled_box(st_steel, Vector3.ZERO, Vector3(0.24, 6.4, 0.24), 0.02, leg_f)
				MidPolyKit.beveled_box(st_steel, Vector3.ZERO, Vector3(0.24, 6.4, 0.24), 0.02, leg_b)
			MidPolyKit.beveled_box(st_fac, Vector3(0.0, 6.1, -1.8), Vector3(3.6, 0.55, 1.25), 0.04)
			MidPolyKit.cylinder_ringed(st_gun, Vector3(-0.75, 5.7, -1.8), Vector3.RIGHT, 0.58, 0.58, 1.5, 14, 1)

			# Ore crusher hopper & raw salvage mound
			_emit_sloped_prism(st_steel, Vector3(2.8, 1.2, 0.4), Vector2(1.4, 1.4), Vector2(3.1, 3.1), 1.9, 0.0)
			_emit_sloped_prism(st_mud, Vector3(2.8, 0.0, -3.2), Vector2(3.4, 2.8), Vector2(1.1, 0.9), 1.35, 0.0)
			_add_col(cols, Transform3D.IDENTITY, Vector3(2.8, 1.6, 0.4), Vector3(3.1, 3.2, 3.1), Vector3.ZERO, "mine_hopper")
			parts.append({"name": "MineDrum_0", "mesh": drum_m, "xform": Transform3D(Basis.IDENTITY, Vector3(2.2, 0.0, 3.5))})
			parts.append({"name": "MineDrum_1", "mesh": drum_m, "xform": Transform3D(Basis.IDENTITY, Vector3(2.9, 0.0, 3.5))})

		"fuel_silo":
			# Concrete containment bund wall + primary cylindrical silo with bolted ribs & dome + auxiliary silo + drums
			var bw: float = w - 0.3
			var bd: float = d - 0.3
			MidPolyKit.beveled_box(st_conc, Vector3(0.0, 0.38, -bd * 0.5), Vector3(bw, 0.76, 0.30), 0.03)
			MidPolyKit.beveled_box(st_conc, Vector3(0.0, 0.38, bd * 0.5), Vector3(bw, 0.76, 0.30), 0.03)
			MidPolyKit.beveled_box(st_conc, Vector3(-bw * 0.5, 0.38, 0.0), Vector3(0.30, 0.76, bd), 0.03)
			MidPolyKit.beveled_box(st_conc, Vector3(bw * 0.5, 0.38, 0.0), Vector3(0.30, 0.76, bd), 0.03)

			# Main vertical cylindrical steel silo with flanged weld rings & domed roof
			var silo_c := Vector3(-0.65, 0.10, -0.35)
			MidPolyKit.cylinder_ringed(st_fac, silo_c, Vector3.UP, 1.85, 1.82, 5.15, 20, 3)
			for ry in [1.4, 2.8, 4.2, 5.15]:
				MidPolyKit.cylinder_ringed(st_gun, silo_c + Vector3(0.0, ry, 0.0), Vector3.UP, 1.94, 1.94, 0.10, 20, 1)
			MidPolyKit.cylinder_ringed(st_steel, silo_c + Vector3(0.0, 5.25, 0.0), Vector3.UP, 1.85, 0.72, 0.65, 20, 2)
			# Auxiliary cylindrical pressurizer tank & piping manifold
			MidPolyKit.cylinder_ringed(st_steel, Vector3(1.85, 0.10, -1.35), Vector3.UP, 0.72, 0.70, 3.6, 14, 2)
			MidPolyKit.cylinder_ringed(st_gun, Vector3(0.85, 2.4, -0.85), Vector3(1.0, 0.0, -0.45), 0.12, 0.12, 1.35, 10, 1)
			MidPolyKit.beveled_box(st_brass, Vector3(1.85, 1.25, 0.85), Vector3(0.65, 1.15, 0.55), 0.025)
			_add_col(cols, Transform3D.IDENTITY, silo_c + Vector3(0.0, 2.9, 0.0), Vector3(3.8, 5.8, 3.8), Vector3.ZERO, "fuel_silo_tank")
			_add_col(cols, Transform3D.IDENTITY, Vector3(1.85, 1.8, -1.35), Vector3(1.5, 3.6, 1.5), Vector3.ZERO, "aux_tank")

			parts.append({"name": "SiloDrum_0", "mesh": drum_m, "xform": Transform3D(Basis.IDENTITY, Vector3(1.45, 0.0, 1.85))})
			parts.append({"name": "SiloDrum_1", "mesh": drum_m, "xform": Transform3D(Basis.IDENTITY, Vector3(2.15, 0.0, 1.85))})

		"power_generator":
			# Heavy diesel-electric turbine generator with deep cooling ribs, dynamo drum, switchgear & exhaust
			MidPolyKit.beveled_box(st_conc, Vector3(0.0, 0.16, 0.0), Vector3(5.2, 0.32, 4.2), 0.04)
			# Ribbed turbine crankcase housing
			MidPolyKit.beveled_box(st_fac, Vector3(-0.55, 1.22, -0.15), Vector3(2.85, 1.68, 1.85), 0.06)
			# 7 vertical exterior turbine cooling ribs on both sides & top
			for ri in range(7):
				var rx: float = lerpf(-1.75, 0.65, float(ri) / 6.0)
				MidPolyKit.beveled_box(st_gun, Vector3(rx, 1.26, -0.15), Vector3(0.11, 1.82, 2.04), 0.015)
			# Cylindrical copper/steel alternator turbine drum + flywheel
			MidPolyKit.cylinder_ringed(st_steel, Vector3(0.88, 1.16, -0.15), Vector3.RIGHT, 0.72, 0.68, 1.35, 16, 2)
			MidPolyKit.cylinder_ringed(st_gun, Vector3(-2.02, 1.16, -0.15), Vector3.LEFT, 0.78, 0.78, 0.24, 16, 1)
			# Brass electrical switchgear & transformer insulator box
			MidPolyKit.beveled_box(st_steel, Vector3(1.75, 1.25, 1.25), Vector3(1.15, 1.75, 0.65), 0.03)
			MidPolyKit.beveled_box(st_brass, Vector3(1.75, 1.45, 1.59), Vector3(0.82, 0.65, 0.06), 0.01)
			for ci in range(3):
				MidPolyKit.cylinder_ringed(st_brass, Vector3(1.40 + float(ci) * 0.35, 2.12, 1.25), Vector3.UP, 0.08, 0.06, 0.38, 10, 2)
			# Flanged exhaust silencer stack
			_emit_flanged_smokestack(batch, Vector3(-1.25, 2.05, -0.65), 0.22, 0.18, 1.95)
			if tier >= 2:
				# Protective corrugated acoustic roof canopy on steel posts
				for sx in [-2.35, 2.35]:
					for sz in [-1.85, 1.85]:
						MidPolyKit.beveled_box(st_gun, Vector3(sx, 1.55, sz), Vector3(0.16, 3.1, 0.16), 0.02)
				parts.append({"name": "GenCanopy", "mesh": _get_corrugated_roof(5.1, 4.1, 0.48, "corrugated_iron"), "xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 3.05, 0.0))})
			_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, 1.35, 0.0), Vector3(4.8, 2.7, 3.6), Vector3.ZERO, "turbine_generator")
			parts.append({"name": "GenDrum_0", "mesh": drum_m, "xform": Transform3D(Basis.IDENTITY, Vector3(-2.1, 0.32, 1.45))})
			parts.append({"name": "GenDrum_1", "mesh": drum_m, "xform": Transform3D(Basis.IDENTITY, Vector3(-1.4, 0.32, 1.45))})

	return {
		"main_mesh": batch.commit(),
		"parts": parts,
		"colliders": cols,
		"muzzle_points": [],
		"height_m": h,
	}


static func _emit_flanged_smokestack(
	batch: MidPolyKit.SurfaceBatch,
	base: Vector3,
	r_bot: float,
	r_top: float,
	height: float
) -> void:
	var st_stack: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_flange: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	MidPolyKit.cylinder_ringed(st_stack, base, Vector3.UP, r_bot, r_top, height, 14, 3)
	for frac in [0.02, 0.33, 0.66, 0.96]:
		var r_here: float = lerpf(r_bot, r_top, frac)
		MidPolyKit.cylinder_ringed(st_flange, base + Vector3(0.0, height * frac, 0.0), Vector3.UP, r_here * 1.24, r_here * 1.24, 0.14, 14, 1)
	# Conical spark-arrester rain cowl on top
	MidPolyKit.cylinder_ringed(st_flange, base + Vector3(0.0, height + 0.22, 0.0), Vector3.UP, r_top * 1.45, r_top * 0.25, 0.32, 14, 1)


static func _emit_crane_gantry(
	batch: MidPolyKit.SurfaceBatch,
	cols: Array[Dictionary],
	center: Vector3,
	width_x: float,
	span_z: float,
	height: float,
	faction_mat: String
) -> void:
	var st_steel: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_beam: SurfaceTool = batch.get_st(PBRMaterials.get_mat(faction_mat))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))
	var hx: float = width_x * 0.5
	var hz: float = span_z * 0.5

	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var px: float = center.x + sx * hx
			var pz: float = center.z + sz * hz
			MidPolyKit.beveled_box(st_steel, Vector3(px, height * 0.5, pz), Vector3(0.28, height, 0.28), 0.025)
			_add_col(cols, Transform3D.IDENTITY, Vector3(px, height * 0.5, pz), Vector3(0.36, height, 0.36), Vector3.ZERO, "gantry_leg")
		# Longitudinal crane rails
		MidPolyKit.beveled_box(st_beam, Vector3(center.x + sx * hx, height, center.z), Vector3(0.34, 0.42, span_z + 0.6), 0.03)
	# Transverse overhead crane bridge & winch hoist trolley
	MidPolyKit.beveled_box(st_beam, Vector3(center.x, height + 0.26, center.z), Vector3(width_x + 0.8, 0.48, 0.58), 0.035)
	MidPolyKit.beveled_box(st_steel, Vector3(center.x, height - 0.18, center.z), Vector3(0.95, 0.45, 0.78), 0.025)
	MidPolyKit.cylinder_ringed(st_brass, Vector3(center.x, height - 1.35, center.z), Vector3.UP, 0.04, 0.04, 1.05, 8, 1)


# ------------------------------------------------------------------ defenses, linear works & towers (13)

static func _build_defense_or_work(
	def_id: String,
	def: Dictionary,
	tier: int,
	length_m: float,
	faction_mat: String
) -> Dictionary:
	var fp: Vector2 = def.get("footprint_m", Vector2(4.0, 4.0)) as Vector2
	var h: float = float(def.get("height_m", 2.0))
	var batch := MidPolyKit.SurfaceBatch.new()
	var parts: Array[Dictionary] = []
	var cols: Array[Dictionary] = []
	var muzzles: Array[Vector3] = []

	var st_conc: SurfaceTool = batch.get_st(PBRMaterials.get_mat("concrete_reinforced"))
	var st_weath: SurfaceTool = batch.get_st(PBRMaterials.get_mat("concrete_weathered"))
	var st_wood: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_iron: SurfaceTool = batch.get_st(PBRMaterials.get_mat("corrugated_iron"))
	var st_steel: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_wire: SurfaceTool = batch.get_st(PBRMaterials.get_mat("barbed_wire_steel"))
	var st_mud: SurfaceTool = batch.get_st(PBRMaterials.get_mat("mud_earth"))
	var st_fac: SurfaceTool = batch.get_st(PBRMaterials.get_mat(faction_mat))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))

	match def_id:
		"trench", "trench_connector":
			var is_conn: bool = (def_id == "trench_connector")
			var span: float = maxf(length_m, 2.0)
			var inner_w: float = 1.65 if is_conn else 1.90
			var wall_t: float = 0.28 if tier == 1 else (0.34 if tier == 2 else 0.42)
			var depth: float = 1.15
			var parapet_h: float = 0.48
			var total_wall_h: float = depth + parapet_h
			var st_rev: SurfaceTool = st_wood if tier == 1 else (st_iron if tier == 2 else st_conc)
			var st_flr: SurfaceTool = st_wood if tier < 3 else st_weath

			# Floor duckboards / concrete slab recessed at y = -depth
			MidPolyKit.beveled_box(st_flr, Vector3(0.0, -depth - 0.08, 0.0), Vector3(inner_w + wall_t * 2.0, 0.16, span), 0.02)
			var duck_cnt: int = maxi(4, int(span / 0.55))
			for di in range(duck_cnt):
				var dz: float = lerpf(-span * 0.46, span * 0.46, float(di) / float(maxi(1, duck_cnt - 1)))
				MidPolyKit.beveled_box(st_wood, Vector3(0.0, -depth + 0.03, dz), Vector3(inner_w - 0.16, 0.05, 0.34), 0.008)
			_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, -depth - 0.06, 0.0), Vector3(inner_w + 0.2, 0.16, span), Vector3.ZERO, "trench_floor")

			# Left & right revetted trench walls + firing step on west side
			for sx in [-1.0, 1.0]:
				var wx: float = sx * (inner_w * 0.5 + wall_t * 0.5)
				MidPolyKit.beveled_box(st_rev, Vector3(wx, -depth + total_wall_h * 0.5, 0.0), Vector3(wall_t, total_wall_h, span), 0.03)
				# Vertical revetment stakes/buttresses every ~1.5 m
				var post_cnt: int = maxi(2, int(span / 1.5) + 1)
				for pi in range(post_cnt):
					var pz: float = lerpf(-span * 0.48, span * 0.48, float(pi) / float(maxi(1, post_cnt - 1)))
					MidPolyKit.beveled_box(st_gun if tier >= 2 else st_wood, Vector3(sx * (inner_w * 0.5 + 0.05), -depth + total_wall_h * 0.5, pz), Vector3(0.14, total_wall_h + 0.08, 0.14), 0.015)
				# Top parapet lip
				MidPolyKit.beveled_box(st_mud if tier == 1 else st_rev, Vector3(sx * (inner_w * 0.5 + wall_t + 0.18), parapet_h * 0.45, 0.0), Vector3(0.45, parapet_h * 0.9, span), 0.04)
				_add_col(cols, Transform3D.IDENTITY, Vector3(wx, -depth + total_wall_h * 0.5, 0.0), Vector3(wall_t + 0.2, total_wall_h, span), Vector3.ZERO, "trench_wall")

			# Fire-step ledge along inner -X side for riflemen
			MidPolyKit.beveled_box(st_flr, Vector3(-inner_w * 0.5 + 0.22, -depth + 0.24, 0.0), Vector3(0.42, 0.44, span - 0.1), 0.02)
			_add_col(cols, Transform3D.IDENTITY, Vector3(-inner_w * 0.5 + 0.22, -depth + 0.22, 0.0), Vector3(0.42, 0.44, span), Vector3.ZERO, "fire_step")

			if is_conn:
				# Overhead splinter cross-beams spanning the connector trench
				var beam_cnt: int = maxi(2, int(span / 1.8))
				for bi in range(beam_cnt):
					var bz: float = lerpf(-span * 0.40, span * 0.40, float(bi) / float(maxi(1, beam_cnt - 1)))
					MidPolyKit.beveled_box(st_rev, Vector3(0.0, parapet_h + 0.10, bz), Vector3(inner_w + wall_t * 2.0, 0.18, 0.36), 0.02)
			elif tier == 1:
				var sb_t: ArrayMesh = _get_sandbag_course(span, 2, 0.52)
				parts.append({"name": "TrenchSandbag_L", "mesh": sb_t, "xform": Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-inner_w * 0.5 - wall_t - 0.10, 0.25, 0.0))})

		"rifle_pillbox":
			_build_pillbox_base(batch, parts, cols, 3.2, 2.4, "rifle", faction_mat, muzzles)

		"mg_pillbox":
			_build_pillbox_base(batch, parts, cols, 3.6, 2.5, "mg", faction_mat, muzzles)

		"at_pillbox":
			_build_pillbox_base(batch, parts, cols, 4.0, 2.8, "at", faction_mat, muzzles)

		"watchtower":
			# 8.5 m braced timber/steel observation tower with ladder, deck, sandbag parapet & roof
			var leg_off: float = 1.25
			var deck_y: float = 5.5
			var top_y: float = 7.9
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					MidPolyKit.beveled_box(st_wood, Vector3(sx * leg_off, top_y * 0.5, sz * leg_off), Vector3(0.22, top_y, 0.22), 0.025)
					_add_col(cols, Transform3D.IDENTITY, Vector3(sx * leg_off, deck_y * 0.5, sz * leg_off), Vector3(0.30, deck_y, 0.30), Vector3.ZERO, "tower_leg")
			# Horizontal girts & diagonal X-bracing across 2 lower bays
			for bay in range(2):
				var y0: float = 0.2 + float(bay) * 2.65
				var ym: float = y0 + 1.32
				for sz in [-1.0, 1.0]:
					MidPolyKit.beveled_box(st_wood, Vector3(0.0, y0 + 2.55, sz * leg_off), Vector3(leg_off * 2.0, 0.14, 0.14), 0.015)
					MidPolyKit.beveled_box(st_wood, Vector3.ZERO, Vector3(0.10, 3.35, 0.10), 0.012, Transform3D(Basis(Vector3.BACK, 0.72), Vector3(0.0, ym, sz * leg_off)))
					MidPolyKit.beveled_box(st_wood, Vector3.ZERO, Vector3(0.10, 3.35, 0.10), 0.012, Transform3D(Basis(Vector3.BACK, -0.72), Vector3(0.0, ym, sz * leg_off)))
				for sx in [-1.0, 1.0]:
					MidPolyKit.beveled_box(st_wood, Vector3(sx * leg_off, y0 + 2.55, 0.0), Vector3(0.14, 0.14, leg_off * 2.0), 0.015)
					MidPolyKit.beveled_box(st_wood, Vector3.ZERO, Vector3(0.10, 3.35, 0.10), 0.012, Transform3D(Basis(Vector3.RIGHT, 0.72), Vector3(sx * leg_off, ym, 0.0)))
			# Rear wooden access ladder
			for lx in [-0.24, 0.24]:
				MidPolyKit.beveled_box(st_wood, Vector3(lx, deck_y * 0.5, leg_off + 0.12), Vector3(0.06, deck_y, 0.06), 0.008)
			for rung in range(14):
				MidPolyKit.beveled_box(st_wood, Vector3(0.0, 0.35 + float(rung) * 0.38, leg_off + 0.12), Vector3(0.52, 0.05, 0.05), 0.008)
			# Lookout platform deck + waist parapet + binoculars stand + radio whip
			MidPolyKit.beveled_box(st_wood, Vector3(0.0, deck_y, 0.0), Vector3(3.15, 0.20, 3.15), 0.025)
			_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, deck_y, 0.0), Vector3(3.15, 0.24, 3.15), Vector3.ZERO, "tower_deck")
			for sz in [-1.45, 1.45]:
				MidPolyKit.beveled_box(st_wood, Vector3(0.0, deck_y + 0.62, sz), Vector3(3.0, 1.05, 0.14), 0.02)
			for sx in [-1.45, 1.45]:
				MidPolyKit.beveled_box(st_wood, Vector3(sx, deck_y + 0.62, 0.0), Vector3(0.14, 1.05, 2.8), 0.02)
			MidPolyKit.cylinder_ringed(st_gun, Vector3(0.0, deck_y + 0.10, -0.75), Vector3.UP, 0.05, 0.04, 1.25, 8, 1)
			MidPolyKit.beveled_box(st_gun, Vector3(0.0, deck_y + 1.38, -0.78), Vector3(0.28, 0.12, 0.22), 0.015)
			MidPolyKit.cylinder_ringed(st_gun, Vector3(1.25, top_y, -1.25), Vector3.UP, 0.04, 0.02, 1.65, 8, 1)
			parts.append({"name": "WatchtowerRoof", "mesh": _get_corrugated_roof(3.1, 3.1, 0.58, "corrugated_iron"), "xform": Transform3D(Basis.IDENTITY, Vector3(0.0, top_y, 0.0))})

		"sandbag_wall":
			var span: float = maxf(length_m, 1.5)
			var sb_m: ArrayMesh = _get_sandbag_course(span, 4, 1.25)
			parts.append({"name": "SandbagWallBody", "mesh": sb_m, "xform": Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.ZERO)})
			# Timber revetment backing stakes spaced along wall
			var stake_cnt: int = maxi(2, int(span / 1.6) + 1)
			for si in range(stake_cnt):
				var sz: float = lerpf(-span * 0.45, span * 0.45, float(si) / float(maxi(1, stake_cnt - 1)))
				MidPolyKit.cylinder_ringed(st_wood, Vector3(0.32, 0.0, sz), Vector3.UP, 0.065, 0.055, 1.32, 8, 1)
			_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, 0.62, 0.0), Vector3(0.92, 1.24, span), Vector3.ZERO, "sandbag_wall")

		"barbed_wire":
			var span: float = maxf(length_m, 1.5)
			var frame_cnt: int = maxi(2, int(span / 1.8) + 1)
			for fi in range(frame_cnt):
				var fz: float = lerpf(-span * 0.47, span * 0.47, float(fi) / float(maxi(1, frame_cnt - 1)))
				# Crossed steel/timber cheval-de-frise X-pickets
				MidPolyKit.beveled_box(st_gun, Vector3.ZERO, Vector3(0.075, 1.28, 0.075), 0.01, Transform3D(Basis(Vector3.BACK, 0.52), Vector3(0.0, 0.54, fz)))
				MidPolyKit.beveled_box(st_gun, Vector3.ZERO, Vector3(0.075, 1.28, 0.075), 0.01, Transform3D(Basis(Vector3.BACK, -0.52), Vector3(0.0, 0.54, fz)))
			# Horizontal taut barbed strands & 3D helical concertina coil loops running along Z
			for wire_pt in [Vector2(-0.48, 0.28), Vector2(0.48, 0.28), Vector2(0.0, 0.62), Vector2(-0.40, 0.96), Vector2(0.40, 0.96)]:
				MidPolyKit.cylinder_ringed(st_wire, Vector3(wire_pt.x, wire_pt.y, -span * 0.5), Vector3.BACK, 0.022, 0.022, span, 6, 1)
			var coil_cnt: int = maxi(4, int(span * 2.2))
			for ci in range(coil_cnt):
				var cz: float = lerpf(-span * 0.46, span * 0.46, float(ci) / float(maxi(1, coil_cnt - 1)))
				var r_coil: float = 0.42
				for seg in range(6):
					var a0: float = TAU * float(seg) / 6.0
					var a1: float = TAU * float(seg + 1) / 6.0
					var p0 := Vector3(cos(a0) * r_coil, 0.54 + sin(a0) * r_coil, cz)
					var p1 := Vector3(cos(a1) * r_coil, 0.54 + sin(a1) * r_coil, cz + 0.10)
					var diff: Vector3 = p1 - p0
					MidPolyKit.cylinder_ringed(st_wire, p0, diff.normalized(), 0.018, 0.018, diff.length(), 6, 1)
			_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, 0.55, 0.0), Vector3(1.25, 1.10, span), Vector3.ZERO, "barbed_wire")

		"tank_traps":
			var span: float = maxf(length_m, 1.5)
			var tooth_cnt: int = maxi(3, int(span / 1.45) + 1)
			for ti in range(tooth_cnt):
				var tz: float = lerpf(-span * 0.44, span * 0.44, float(ti) / float(maxi(1, tooth_cnt - 1)))
				var row_x: float = -0.34 if (ti % 2 == 0) else 0.34
				# Reinforced concrete Dragon's Tooth tapered pyramidal frustum
				_emit_sloped_prism(st_weath, Vector3(row_x, 0.0, tz), Vector2(1.05, 1.05), Vector2(0.28, 0.28), 1.32, 0.0)
				MidPolyKit.beveled_box(st_conc, Vector3(row_x, 0.10, tz), Vector3(1.12, 0.20, 1.12), 0.03)
				# Alternate crossed steel Czech-hedgehog anti-armor girders on opposite flank
				if ti % 2 == 0:
					var hx: float = 0.42
					var h_pos := Vector3(hx, 0.62, tz)
					MidPolyKit.beveled_box(st_gun, Vector3.ZERO, Vector3(0.14, 1.48, 0.14), 0.015, Transform3D(Basis.from_euler(Vector3(0.65, 0.4, 0.55)), h_pos))
					MidPolyKit.beveled_box(st_gun, Vector3.ZERO, Vector3(0.14, 1.48, 0.14), 0.015, Transform3D(Basis.from_euler(Vector3(-0.65, 0.8, -0.55)), h_pos))
					MidPolyKit.beveled_box(st_gun, Vector3.ZERO, Vector3(0.14, 1.48, 0.14), 0.015, Transform3D(Basis.from_euler(Vector3(0.45, -0.7, 0.75)), h_pos))
				_add_col(cols, Transform3D.IDENTITY, Vector3(row_x, 0.65, tz), Vector3(1.05, 1.30, 1.05), Vector3.ZERO, "dragon_tooth")

		"concrete_gate":
			# Massive fortified concrete gatehouse wall spanning Z = 8.0 m with central armored vehicle gateway
			var span_z: float = fp.y
			var wall_x: float = fp.x
			# Heavy chamfered concrete end bastions flanking a 4.4 m central vehicle passage
			for sz in [-1.0, 1.0]:
				var pz: float = sz * (span_z * 0.5 - 0.90)
				MidPolyKit.beveled_box(st_conc, Vector3(0.0, 1.80, pz), Vector3(wall_x, 3.60, 1.80), 0.09)
				_emit_sloped_prism(st_weath, Vector3(0.0, 0.0, pz), Vector2(wall_x + 0.36, 2.05), Vector2(wall_x + 0.05, 1.84), 0.85, 0.0)
				_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, 1.80, pz), Vector3(wall_x, 3.60, 1.80), Vector3.ZERO, "gate_pylon")
			# Overhead reinforced concrete & armored steel gate lintel beam (high 3.1 m clearance!)
			MidPolyKit.beveled_box(st_conc, Vector3(0.0, 3.45, 0.0), Vector3(wall_x + 0.16, 0.68, span_z + 0.12), 0.07)
			MidPolyKit.beveled_box(st_fac, Vector3(-wall_x * 0.5 - 0.06, 3.45, 0.0), Vector3(0.08, 0.42, 3.8), 0.01)
			_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, 3.45, 0.0), Vector3(wall_x, 0.68, span_z), Vector3.ZERO, "gate_lintel")
			# Open hinged armored steel double-gate leaves folded inside pylons + anti-ram bollards
			for sz in [-1.0, 1.0]:
				var leaf_xf := Transform3D(Basis(Vector3.UP, sz * 1.15), Vector3(0.55, 1.42, sz * 2.15))
				MidPolyKit.beveled_box(st_steel, Vector3.ZERO, Vector3(0.16, 2.75, 1.65), 0.025, leaf_xf)
				MidPolyKit.cylinder_ringed(st_gun, Vector3(-wall_x * 0.5 - 0.25, 0.0, sz * 2.35), Vector3.UP, 0.16, 0.14, 1.05, 10, 1)

		"minefield":
			# 6x6 m tactical mined zone: 4 corner wooden warning sign posts + buried AT pressure mines
			var hx: float = fp.x * 0.5 - 0.25
			var hz: float = fp.y * 0.5 - 0.25
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					MidPolyKit.cylinder_ringed(st_wood, Vector3(sx * hx, 0.0, sz * hz), Vector3.UP, 0.045, 0.04, 0.95, 8, 1)
					# Painted triangular-feel warning sign plaque
					MidPolyKit.beveled_box(st_fac, Vector3(sx * hx, 0.84, sz * hz), Vector3(0.32, 0.24, 0.04), 0.008)
					_add_col(cols, Transform3D.IDENTITY, Vector3(sx * hx, 0.48, sz * hz), Vector3(0.14, 0.96, 0.14), Vector3.ZERO, "mine_sign")
			# Perimeter hazard wire
			MidPolyKit.cylinder_ringed(st_wire, Vector3(-hx, 0.65, -hz), Vector3.RIGHT, 0.012, 0.012, hx * 2.0, 6, 1)
			MidPolyKit.cylinder_ringed(st_wire, Vector3(-hx, 0.65, hz), Vector3.RIGHT, 0.012, 0.012, hx * 2.0, 6, 1)
			MidPolyKit.cylinder_ringed(st_wire, Vector3(-hx, 0.65, -hz), Vector3.BACK, 0.012, 0.012, hz * 2.0, 6, 1)
			MidPolyKit.cylinder_ringed(st_wire, Vector3(hx, 0.65, -hz), Vector3.BACK, 0.012, 0.012, hz * 2.0, 6, 1)
			# 7 partially buried anti-tank steel pressure mines on disturbed soil mounds
			var mine_pts: Array[Vector2] = [
				Vector2(-1.6, -1.5), Vector2(1.5, -1.7), Vector2(0.0, -0.2),
				Vector2(-1.8, 1.2), Vector2(1.6, 1.4), Vector2(-0.5, 1.8), Vector2(0.7, -1.4),
			]
			for mp in mine_pts:
				MidPolyKit.cylinder_ringed(st_mud, Vector3(mp.x, 0.0, mp.y), Vector3.UP, 0.34, 0.20, 0.07, 10, 1)
				MidPolyKit.cylinder_ringed(st_fac, Vector3(mp.x, 0.04, mp.y), Vector3.UP, 0.17, 0.16, 0.08, 12, 1)
				MidPolyKit.cylinder_ringed(st_gun, Vector3(mp.x, 0.12, mp.y), Vector3.UP, 0.06, 0.05, 0.04, 8, 1)

		"radio_tower":
			# 16 m tapered 4-leg open lattice steel truss tower + concrete base shed + dish & dipole arrays
			MidPolyKit.beveled_box(st_conc, Vector3(0.0, 0.18, 0.0), Vector3(4.2, 0.36, 4.2), 0.05)
			# Base radio equipment bunker cabinet
			MidPolyKit.beveled_box(st_steel, Vector3(0.0, 1.15, 0.0), Vector3(2.15, 1.65, 2.15), 0.04)
			MidPolyKit.beveled_box(st_brass, Vector3(0.0, 1.25, -1.10), Vector3(0.65, 0.45, 0.06), 0.01)
			_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, 1.05, 0.0), Vector3(2.4, 2.1, 2.4), Vector3.ZERO, "radio_shed")

			# 4 tapered steel lattice corner legs rising from y = 0.36 to y = 13.6 m
			var tower_h: float = 13.2
			var base_r: float = 1.65
			var top_r: float = 0.55
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					var p0 := Vector3(sx * base_r, 0.36, sz * base_r)
					var p1 := Vector3(sx * top_r, 0.36 + tower_h, sz * top_r)
					var leg_v: Vector3 = p1 - p0
					MidPolyKit.cylinder_ringed(st_gun, p0, leg_v.normalized(), 0.10, 0.07, leg_v.length(), 8, 4)

			# Horizontal ring girts & X-bracing diagonals across 5 truss tiers
			var tiers_n: int = 5
			for ti in range(tiers_n):
				var f0: float = float(ti) / float(tiers_n)
				var f1: float = float(ti + 1) / float(tiers_n)
				var y0: float = 0.36 + tower_h * f0
				var y1: float = 0.36 + tower_h * f1
				var r0: float = lerpf(base_r, top_r, f0)
				var r1: float = lerpf(base_r, top_r, f1)
				# Top ring frame of this bay
				MidPolyKit.beveled_box(st_steel, Vector3(0.0, y1, -r1), Vector3(r1 * 2.0, 0.10, 0.10), 0.015)
				MidPolyKit.beveled_box(st_steel, Vector3(0.0, y1, r1), Vector3(r1 * 2.0, 0.10, 0.10), 0.015)
				MidPolyKit.beveled_box(st_steel, Vector3(-r1, y1, 0.0), Vector3(0.10, 0.10, r1 * 2.0), 0.015)
				MidPolyKit.beveled_box(st_steel, Vector3(r1, y1, 0.0), Vector3(0.10, 0.10, r1 * 2.0), 0.015)
				# Diagonal cross struts on front/rear/sides
				var d_front: Vector3 = Vector3(r1, y1, -r1) - Vector3(-r0, y0, -r0)
				MidPolyKit.cylinder_ringed(st_gun, Vector3(-r0, y0, -r0), d_front.normalized(), 0.045, 0.045, d_front.length(), 6, 1)
				var d_back: Vector3 = Vector3(-r1, y1, r1) - Vector3(r0, y0, r0)
				MidPolyKit.cylinder_ringed(st_gun, Vector3(r0, y0, r0), d_back.normalized(), 0.045, 0.045, d_back.length(), 6, 1)
				var d_left: Vector3 = Vector3(-r1, y1, r1) - Vector3(-r0, y0, -r0)
				MidPolyKit.cylinder_ringed(st_gun, Vector3(-r0, y0, -r0), d_left.normalized(), 0.045, 0.045, d_left.length(), 6, 1)
				var d_right: Vector3 = Vector3(r1, y1, -r1) - Vector3(r0, y0, r0)
				MidPolyKit.cylinder_ringed(st_gun, Vector3(r0, y0, r0), d_right.normalized(), 0.045, 0.045, d_right.length(), 6, 1)

			# Upper service platform, parabolic dish, directional dipoles & 2.6 m apex spire (total ~16.2 m)
			var plat_y: float = 0.36 + tower_h
			MidPolyKit.beveled_box(st_steel, Vector3(0.0, plat_y, 0.0), Vector3(1.85, 0.14, 1.85), 0.02)
			MidPolyKit.cylinder_ringed(st_fac, Vector3(0.0, plat_y + 0.65, -0.75), Vector3.FORWARD, 0.78, 0.24, 0.35, 16, 1)
			MidPolyKit.cylinder_ringed(st_gun, Vector3(0.0, plat_y + 0.06, 0.0), Vector3.UP, 0.08, 0.028, 2.65, 10, 2)
			MidPolyKit.beveled_box(st_gun, Vector3(0.0, plat_y + 1.55, 0.0), Vector3(2.85, 0.06, 0.06), 0.01)
			MidPolyKit.beveled_box(st_gun, Vector3(0.0, plat_y + 2.15, 0.0), Vector3(0.06, 0.06, 2.45), 0.01)
			if tier >= 2:
				MidPolyKit.cylinder_ringed(st_fac, Vector3(0.0, plat_y + 0.65, 0.75), Vector3.BACK, 0.72, 0.22, 0.32, 16, 1)
			_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, 7.2, 0.0), Vector3(2.2, 13.5, 2.2), Vector3.ZERO, "tower_truss")

		"artillery_pit":
			# Octagonal sunken artillery emplacement (8 m diameter) with rear gun entry gap, turntable pad, and ready-ammo
			var st_wall_p: SurfaceTool = st_wood if tier == 1 else (st_iron if tier == 2 else st_conc)
			var st_pad_p: SurfaceTool = st_wood if tier < 3 else st_weath
			var rad: float = 3.55
			var wall_h_p: float = 1.65 if tier < 3 else 1.85
			var wall_t_p: float = 0.62 if tier < 3 else 0.78

			# Central firing turntable pad
			MidPolyKit.cylinder_ringed(st_pad_p, Vector3(0.0, -0.18, 0.0), Vector3.UP, 2.75, 2.70, 0.20, 16, 1)
			_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, -0.08, 0.0), Vector3(5.2, 0.20, 5.2), Vector3.ZERO, "pit_floor")

			# 7 octagonal parapet wall segments (segment 4 at +Z rear left open for towing in the gun!)
			var seg_len: float = 2.0 * rad * tan(PI / 8.0) + 0.28
			for si in range(8):
				if si == 4:
					continue
				var ang: float = float(si) * (TAU / 8.0)
				var cx: float = sin(ang) * rad
				var cz: float = -cos(ang) * rad
				var seg_xf := Transform3D(Basis(Vector3.UP, -ang), Vector3(cx, 0.0, cz))
				MidPolyKit.beveled_box(st_wall_p, Vector3(0.0, wall_h_p * 0.5, 0.0), Vector3(seg_len, wall_h_p, wall_t_p), 0.055, seg_xf)
				if tier == 1:
					parts.append({"name": "PitSandbag_%d" % si, "mesh": _get_sandbag_course(seg_len * 0.92, 3, 0.75), "xform": seg_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, wall_h_p - 0.15, 0.0))})
				_add_col(cols, seg_xf, Vector3(0.0, wall_h_p * 0.5, 0.0), Vector3(seg_len, wall_h_p, wall_t_p), Vector3.ZERO, "pit_parapet")

			# Ready-ammo timber cubbies stocked with brass 105mm shells & powder crates
			var crate_m: ArrayMesh = _get_crate_mesh(Vector3(0.84, 0.48, 0.54), "crate_wood")
			parts.append({"name": "ArtyCrate_L", "mesh": crate_m, "xform": Transform3D(Basis(Vector3.UP, 0.4), Vector3(-2.3, 0.02, 1.3))})
			parts.append({"name": "ArtyCrate_R", "mesh": crate_m, "xform": Transform3D(Basis(Vector3.UP, -0.4), Vector3(2.3, 0.02, 1.3))})
			for ai in range(5):
				MidPolyKit.cylinder_ringed(st_brass, Vector3(-2.15 + float(ai) * 0.18, 0.02, -1.85), Vector3.UP, 0.062, 0.052, 0.70, 10, 1)

		_:
			# Fallback generic fortified box structure (ensures unknown IDs never return empty)
			MidPolyKit.beveled_box(st_conc, Vector3(0.0, h * 0.5, 0.0), Vector3(fp.x, h, fp.y), 0.06)
			_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, h * 0.5, 0.0), Vector3(fp.x, h, fp.y), Vector3.ZERO, "fallback_body")

	return {
		"main_mesh": batch.commit(),
		"parts": parts,
		"colliders": cols,
		"muzzle_points": muzzles,
		"height_m": h,
	}


static func _build_pillbox_base(
	batch: MidPolyKit.SurfaceBatch,
	parts: Array[Dictionary],
	cols: Array[Dictionary],
	size_m: float,
	height_m: float,
	kind: String,
	faction_mat: String,
	muzzles: Array[Vector3]
) -> void:
	var st_conc: SurfaceTool = batch.get_st(PBRMaterials.get_mat("concrete_reinforced"))
	var st_weath: SurfaceTool = batch.get_st(PBRMaterials.get_mat("concrete_weathered"))
	var st_armor: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_fac: SurfaceTool = batch.get_st(PBRMaterials.get_mat(faction_mat))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))

	var half: float = size_m * 0.5
	var lower_h: float = height_m * 0.48
	var slit_h: float = 0.34 if kind == "rifle" else (0.38 if kind == "mg" else 0.56)
	var upper_h: float = maxf(0.45, height_m - lower_h - slit_h)

	# Heavy chamfered concrete foundation & lower octagonal-feel breastwork
	MidPolyKit.beveled_box(st_weath, Vector3(0.0, lower_h * 0.5, 0.0), Vector3(size_m, lower_h, size_m), 0.14)
	# Corner firing-slit piers supporting overhanging blast roof
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			MidPolyKit.beveled_box(st_conc, Vector3(sx * (half - 0.36), lower_h + slit_h * 0.5, sz * (half - 0.36)), Vector3(0.68, slit_h + 0.06, 0.68), 0.05)
	# Rear solid armored access hatch wall
	MidPolyKit.beveled_box(st_conc, Vector3(0.0, height_m * 0.5, half - 0.28), Vector3(size_m - 0.2, height_m - 0.1, 0.56), 0.06)
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 0.92, half + 0.02), Vector3(0.88, 1.65, 0.08), 0.015)

	# Overhanging beveled concrete blast roof cap + faction armor band
	MidPolyKit.beveled_box(st_conc, Vector3(0.0, lower_h + slit_h + upper_h * 0.5, 0.0), Vector3(size_m + 0.44, upper_h, size_m + 0.44), 0.09)
	MidPolyKit.beveled_box(st_fac, Vector3(0.0, lower_h + slit_h + upper_h * 0.5, -half - 0.24), Vector3(size_m * 0.55, 0.22, 0.05), 0.01)

	# Flanking sandbag skirts for rifle/MG pillboxes
	if kind != "at":
		var sb_m: ArrayMesh = _get_sandbag_course(size_m * 0.9, 3, 0.88)
		parts.append({"name": "PillboxSandbag_L", "mesh": sb_m, "xform": Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-half - 0.22, 0.0, 0.0))})
		parts.append({"name": "PillboxSandbag_R", "mesh": sb_m, "xform": Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(half + 0.22, 0.0, 0.0))})

	match kind:
		"rifle":
			# Splayed embrasure brow visor around front & side slits
			MidPolyKit.beveled_box(st_armor, Vector3(0.0, lower_h + slit_h + 0.08, -half - 0.12), Vector3(size_m * 0.72, 0.18, 0.34), 0.02)
			muzzles.append(Vector3(0.0, lower_h + slit_h * 0.5, -half - 0.15))
		"mg":
			# Heavy armored MG shield hood + pintle-mounted heavy machine gun barrel
			MidPolyKit.beveled_box(st_armor, Vector3(0.0, lower_h + slit_h + 0.12, -half - 0.18), Vector3(size_m * 0.78, 0.26, 0.54), 0.03)
			var mg_breech := Vector3(0.0, lower_h + slit_h * 0.5, -half + 0.25)
			var mg_len: float = 1.05
			parts.append({"name": "PillboxMG", "mesh": _get_tank_barrel("gunmetal_dark", mg_len, 0.048, 0.026, true), "xform": Transform3D(Basis.IDENTITY, mg_breech)})
			muzzles.append(mg_breech + Vector3(0.0, 0.0, -mg_len))
		"at":
			# Sloped frontal armored glacis shield + cylindrical mantlet + 68mm AT gun with muzzle brake
			var glacis_xf := Transform3D(Basis(Vector3.RIGHT, 0.34), Vector3(0.0, lower_h * 0.75, -half - 0.16))
			MidPolyKit.beveled_box(st_armor, Vector3.ZERO, Vector3(size_m * 0.92, lower_h * 1.15, 0.36), 0.05, glacis_xf)
			MidPolyKit.cylinder_ringed(st_gun, Vector3(-0.55, lower_h + slit_h * 0.5, -half + 0.05), Vector3.RIGHT, 0.26, 0.26, 1.10, 14, 1)
			var at_breech := Vector3(0.0, lower_h + slit_h * 0.5, -half + 0.05)
			var at_len: float = 2.45
			parts.append({"name": "PillboxAT", "mesh": _get_tank_barrel("gunmetal_dark", at_len, 0.095, 0.056, true), "xform": Transform3D(Basis.IDENTITY, at_breech)})
			muzzles.append(at_breech + Vector3(0.0, 0.0, -at_len))

	_add_col(cols, Transform3D.IDENTITY, Vector3(0.0, height_m * 0.5, 0.0), Vector3(size_m, height_m, size_m), Vector3.ZERO, "pillbox_body")


# ------------------------------------------------------------------ timber construction scaffolding

static func _get_scaffolding_mesh(fp_x: float, fp_z: float, height_m: float) -> ArrayMesh:
	var bx: int = int(round(clampf(fp_x, 1.0, 24.0) * 2.0))
	var bz: int = int(round(clampf(fp_z, 1.0, 48.0) * 2.0))
	var bh: int = int(round(clampf(height_m, 1.5, 18.0) * 2.0))
	var key: String = "%d|%d|%d" % [bx, bz, bh]
	if _scaffold_cache.has(key):
		return _scaffold_cache[key] as ArrayMesh

	var w: float = float(bx) * 0.5 + 0.55
	var d: float = float(bz) * 0.5 + 0.55
	var h: float = minf(float(bh) * 0.5, 7.5)
	var hx: float = w * 0.5
	var hz: float = d * 0.5

	var batch := MidPolyKit.SurfaceBatch.new()
	var st_pole: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_plank: SurfaceTool = batch.get_st(PBRMaterials.get_mat("crate_wood"))

	# Vertical perimeter scaffold poles
	var cols_x: int = clampi(int(w / 3.5) + 1, 2, 5)
	var cols_z: int = clampi(int(d / 3.5) + 1, 2, 6)
	for ix in range(cols_x):
		var px: float = lerpf(-hx, hx, float(ix) / float(maxi(1, cols_x - 1)))
		for sz in [-1.0, 1.0]:
			MidPolyKit.cylinder_ringed(st_pole, Vector3(px, 0.0, sz * hz), Vector3.UP, 0.06, 0.055, h, 8, 1)
	for iz in range(1, cols_z - 1):
		var pz: float = lerpf(-hz, hz, float(iz) / float(maxi(1, cols_z - 1)))
		for sx in [-1.0, 1.0]:
			MidPolyKit.cylinder_ringed(st_pole, Vector3(sx * hx, 0.0, pz), Vector3.UP, 0.06, 0.055, h, 8, 1)

	# Horizontal ledger bars & wooden builder catwalk planks at 1.6 m lift intervals
	var levels: int = maxi(1, int(h / 2.2))
	for lv in range(1, levels + 1):
		var ly: float = minf(h - 0.35, float(lv) * 2.0)
		for sz in [-1.0, 1.0]:
			MidPolyKit.beveled_box(st_pole, Vector3(0.0, ly, sz * hz), Vector3(w, 0.09, 0.09), 0.01)
			MidPolyKit.beveled_box(st_plank, Vector3(0.0, ly + 0.06, sz * (hz - 0.22)), Vector3(w - 0.1, 0.05, 0.42), 0.008)
		for sx in [-1.0, 1.0]:
			MidPolyKit.beveled_box(st_pole, Vector3(sx * hx, ly, 0.0), Vector3(0.09, 0.09, d), 0.01)
			MidPolyKit.beveled_box(st_plank, Vector3(sx * (hx - 0.22), ly + 0.06, 0.0), Vector3(0.42, 0.05, d - 0.1), 0.008)

	# Corner diagonal timber braces
	for sz in [-1.0, 1.0]:
		var brace_len: float = minf(2.6, sqrt(hx * hx + h * h) * 0.5)
		MidPolyKit.beveled_box(st_pole, Vector3.ZERO, Vector3(0.08, brace_len, 0.08), 0.01, Transform3D(Basis(Vector3.BACK, 0.65), Vector3(-hx * 0.55, h * 0.45, sz * hz)))
		MidPolyKit.beveled_box(st_pole, Vector3.ZERO, Vector3(0.08, brace_len, 0.08), 0.01, Transform3D(Basis(Vector3.BACK, -0.65), Vector3(hx * 0.55, h * 0.45, sz * hz)))

	var mesh: ArrayMesh = batch.commit()
	_scaffold_cache[key] = mesh
	return mesh


# ------------------------------------------------------------------ cached MidPolyKit sub-part helpers

static func _get_bunker_module(kind: String, tier: int) -> Dictionary:
	var key: String = "bunker|%s|%d" % [kind, tier]
	if not _part_mesh_cache.has(key):
		_part_mesh_cache[key] = MidPolyKit.bunker_module_mesh(kind, tier)
	return _part_mesh_cache[key] as Dictionary


static func _get_wall_segment(length: float, height: float, thickness: float, opening_kind: String, mat_key: String) -> Dictionary:
	var key: String = "wall|%.2f|%.2f|%.2f|%s|%s" % [length, height, thickness, opening_kind, mat_key]
	if not _part_mesh_cache.has(key):
		_part_mesh_cache[key] = MidPolyKit.enterable_wall_segment(length, height, thickness, opening_kind, mat_key)
	return _part_mesh_cache[key] as Dictionary


static func _get_corrugated_roof(width: float, depth: float, pitch_height: float, mat_key: String) -> ArrayMesh:
	var key: String = "roof|%.2f|%.2f|%.2f|%s" % [width, depth, pitch_height, mat_key]
	if not _part_mesh_cache.has(key):
		_part_mesh_cache[key] = MidPolyKit.corrugated_roof(width, depth, pitch_height, mat_key)
	return _part_mesh_cache[key] as ArrayMesh


static func _get_crate_mesh(size: Vector3, mat_key: String = "crate_wood") -> ArrayMesh:
	var key: String = "crate|%.2f|%.2f|%.2f|%s" % [size.x, size.y, size.z, mat_key]
	if not _part_mesh_cache.has(key):
		_part_mesh_cache[key] = MidPolyKit.crate_mesh(size, mat_key)
	return _part_mesh_cache[key] as ArrayMesh


static func _get_fuel_drum_mesh() -> ArrayMesh:
	var key: String = "fuel_drum"
	if not _part_mesh_cache.has(key):
		_part_mesh_cache[key] = MidPolyKit.fuel_drum_mesh()
	return _part_mesh_cache[key] as ArrayMesh


static func _get_sandbag_course(length: float, courses: int, height: float) -> ArrayMesh:
	var key: String = "sandbag|%.2f|%d|%.2f" % [length, courses, height]
	if not _part_mesh_cache.has(key):
		_part_mesh_cache[key] = MidPolyKit.sandbag_course(length, courses, height)
	return _part_mesh_cache[key] as ArrayMesh


static func _get_tank_barrel(gun_mat: String, length: float, breech_r: float, muzzle_r: float, has_brake: bool) -> ArrayMesh:
	var key: String = "barrel|%s|%.2f|%.3f|%.3f|%s" % [gun_mat, length, breech_r, muzzle_r, str(has_brake)]
	if not _part_mesh_cache.has(key):
		_part_mesh_cache[key] = MidPolyKit.tank_barrel(gun_mat, length, breech_r, muzzle_r, has_brake)
	return _part_mesh_cache[key] as ArrayMesh


static func _get_wheel_mesh(tire_mat: String, rim_mat: String, radius: float, width: float, spokes: int) -> ArrayMesh:
	var key: String = "wheel|%s|%s|%.2f|%.2f|%d" % [tire_mat, rim_mat, radius, width, spokes]
	if not _part_mesh_cache.has(key):
		_part_mesh_cache[key] = MidPolyKit.wheel_assembly(tire_mat, rim_mat, radius, width, spokes)
	return _part_mesh_cache[key] as ArrayMesh


# ------------------------------------------------------------------ safe custom geometry & collider utilities

static func _add_col(
	cols: Array[Dictionary],
	xform: Transform3D,
	local_center: Vector3,
	size: Vector3,
	local_rot: Vector3 = Vector3.ZERO,
	tag: String = "box"
) -> void:
	var world_center: Vector3 = xform * local_center
	var world_basis: Basis = xform.basis.orthonormalized() * Basis.from_euler(local_rot)
	var world_rot: Vector3 = world_basis.get_euler()
	if world_rot.length_squared() < 1e-8:
		world_rot = Vector3.ZERO
	cols.append({
		"center": world_center,
		"size": size,
		"rotation": world_rot,
		"tag": tag,
	})


static func _copy_colliders(raw: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if raw is Array:
		for item in (raw as Array):
			if item is Dictionary:
				out.append((item as Dictionary).duplicate(true))
	return out


static func _append_transformed_colliders(
	dst: Array[Dictionary],
	src: Array,
	xform: Transform3D
) -> void:
	for item in src:
		if not (item is Dictionary):
			continue
		var desc: Dictionary = item as Dictionary
		var lc: Vector3 = desc.get("center", Vector3.ZERO) as Vector3
		var sz: Vector3 = desc.get("size", Vector3.ZERO) as Vector3
		var lr: Vector3 = desc.get("rotation", Vector3.ZERO) as Vector3
		var tag: String = String(desc.get("tag", "wall"))
		_add_col(dst, xform, lc, sz, lr, tag)


static func _box_uv(p: Vector3, n: Vector3, uv_scale: float) -> Vector2:
	var ax: float = absf(n.x)
	var ay: float = absf(n.y)
	var az: float = absf(n.z)
	if ay >= ax and ay >= az:
		return Vector2(p.x * uv_scale, p.z * uv_scale)
	if ax >= az:
		return Vector2(p.z * uv_scale, -p.y * uv_scale)
	return Vector2(p.x * uv_scale, -p.y * uv_scale)


static func _emit_tri_safe(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	want_local: Vector3,
	xform: Transform3D,
	uv_scale: float
) -> void:
	var geo: Vector3 = (c - a).cross(b - a)
	if geo.length_squared() < 1e-12:
		return
	var reverse: bool = geo.dot(want_local) < 0.0
	var p0: Vector3 = a
	var p1: Vector3 = c if reverse else b
	var p2: Vector3 = b if reverse else c
	var n_local: Vector3 = ((p2 - p0).cross(p1 - p0)).normalized()
	if not n_local.is_finite() or n_local.length_squared() < 1e-8:
		n_local = Vector3.UP

	var uv0: Vector2 = _box_uv(p0, n_local, uv_scale)
	var uv1: Vector2 = _box_uv(p1, n_local, uv_scale)
	var uv2: Vector2 = _box_uv(p2, n_local, uv_scale)

	var wp0: Vector3 = xform * p0
	var wp1: Vector3 = xform * p1
	var wp2: Vector3 = xform * p2
	var n_basis: Basis = xform.basis.inverse().transposed() if absf(xform.basis.determinant()) > 1e-9 else xform.basis
	var wn: Vector3 = (n_basis * n_local).normalized()
	if not wn.is_finite() or wn.length_squared() < 1e-8:
		wn = Vector3.UP

	st.set_normal(wn)
	st.set_uv(uv0)
	st.add_vertex(wp0)
	st.set_normal(wn)
	st.set_uv(uv1)
	st.add_vertex(wp1)
	st.set_normal(wn)
	st.set_uv(uv2)
	st.add_vertex(wp2)


static func _emit_quad_safe(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	want_local: Vector3,
	xform: Transform3D,
	uv_scale: float
) -> void:
	_emit_tri_safe(st, a, b, c, want_local, xform, uv_scale)
	_emit_tri_safe(st, a, c, d, want_local, xform, uv_scale)


## Watertight tapered rectangular prism / frustum resting on base_center (y=0..height).
static func _emit_sloped_prism(
	st: SurfaceTool,
	base_center: Vector3,
	bottom_xz: Vector2,
	top_xz: Vector2,
	height: float,
	top_offset_z: float = 0.0,
	xform: Transform3D = Transform3D.IDENTITY,
	uv_scale: float = 0.5
) -> void:
	var bx: float = maxf(bottom_xz.x * 0.5, 0.02)
	var bz: float = maxf(bottom_xz.y * 0.5, 0.02)
	var tx: float = maxf(top_xz.x * 0.5, 0.02)
	var tz: float = maxf(top_xz.y * 0.5, 0.02)
	var h: float = maxf(height, 0.02)
	var c_xf: Transform3D = xform * Transform3D(Basis.IDENTITY, base_center)

	var b0 := Vector3(-bx, 0.0, -bz)
	var b1 := Vector3(bx, 0.0, -bz)
	var b2 := Vector3(bx, 0.0, bz)
	var b3 := Vector3(-bx, 0.0, bz)

	var t0 := Vector3(-tx, h, -tz + top_offset_z)
	var t1 := Vector3(tx, h, -tz + top_offset_z)
	var t2 := Vector3(tx, h, tz + top_offset_z)
	var t3 := Vector3(-tx, h, tz + top_offset_z)

	# Bottom & top caps
	_emit_quad_safe(st, b0, b1, b2, b3, Vector3.DOWN, c_xf, uv_scale)
	_emit_quad_safe(st, t0, t3, t2, t1, Vector3.UP, c_xf, uv_scale)
	# Four sloped sides (pure horizontal outward normals stay positive for both tapered & flared frustums)
	_emit_quad_safe(st, b0, t0, t1, b1, Vector3.FORWARD, c_xf, uv_scale)
	_emit_quad_safe(st, b2, t2, t3, b3, Vector3.BACK, c_xf, uv_scale)
	_emit_quad_safe(st, b3, t3, t0, b0, Vector3.LEFT, c_xf, uv_scale)
	_emit_quad_safe(st, b1, t1, t2, b2, Vector3.RIGHT, c_xf, uv_scale)


## Watertight triangular gable infill wall sitting on base_center, spanning [-width/2..+width/2] along X.
static func _emit_gable_wall(
	st: SurfaceTool,
	base_center: Vector3,
	width: float,
	height: float,
	thickness: float,
	xform: Transform3D = Transform3D.IDENTITY,
	uv_scale: float = 0.5
) -> void:
	var hw: float = maxf(width * 0.5, 0.1)
	var h: float = maxf(height, 0.08)
	var ht: float = maxf(thickness * 0.5, 0.04)
	var c_xf: Transform3D = xform * Transform3D(Basis.IDENTITY, base_center)

	var fl := Vector3(-hw, 0.0, -ht)
	var fr := Vector3(hw, 0.0, -ht)
	var ft := Vector3(0.0, h, -ht)
	var bl := Vector3(-hw, 0.0, ht)
	var br := Vector3(hw, 0.0, ht)
	var bt := Vector3(0.0, h, ht)

	_emit_tri_safe(st, fl, ft, fr, Vector3.FORWARD, c_xf, uv_scale)
	_emit_tri_safe(st, bl, br, bt, Vector3.BACK, c_xf, uv_scale)
	_emit_quad_safe(st, fl, bl, bt, ft, Vector3(-h, hw, 0.0).normalized(), c_xf, uv_scale)
	_emit_quad_safe(st, fr, ft, bt, br, Vector3(h, hw, 0.0).normalized(), c_xf, uv_scale)
	_emit_quad_safe(st, fl, fr, br, bl, Vector3.DOWN, c_xf, uv_scale)
