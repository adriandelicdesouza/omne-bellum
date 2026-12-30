class_name VehicleModels
extends Node3D
## Mid-Poly Articulated Vehicle Rig Builder & Live Synchronization Manager for Omne Bellum.
## Covers all 8 ItemCatalog.VEHICLE_BLUEPRINTS (-Z forward, +Y up, real meters):
##   logi_truck, flatbed_truck, harvester, armored_car,
##   halftrack_apc, light_tank, medium_tank, towed_howitzer.
## Consumes vehicle state dictionaries directly with zero external registry compile coupling.
## Obeys scripts/world/ boundary (D21): depends only on core + world layers.

const SUPPORTED_BLUEPRINTS: Array[String] = [
	"logi_truck",
	"flatbed_truck",
	"harvester",
	"armored_car",
	"halftrack_apc",
	"light_tank",
	"medium_tank",
	"towed_howitzer",
]

static var _rig_mesh_cache: Dictionary = {}
static var _wheel_mesh_cache: Dictionary = {}
static var _crate_mesh_cache: Dictionary = {}

var _rigs: Dictionary = {} # vehicle_id -> Node3D
var _rig_meta: Dictionary = {} # vehicle_id -> {"sig": String, "last_pos": Vector3, "wheel_spin": float}


# ------------------------------------------------------------------ static cache & rig builder API

static func clear_cache() -> void:
	_rig_mesh_cache.clear()
	_wheel_mesh_cache.clear()
	_crate_mesh_cache.clear()


static func get_cache_size() -> int:
	return _rig_mesh_cache.size()


## Builds a complete articulated mid-poly 3D vehicle rig (-Z forward, +Y up, resting on y = 0).
## Guaranteed child hierarchy on every rig:
##   Hull (MeshInstance3D), Wheels (Node3D), Turret (Node3D) -> Barrel (Node3D) -> Muzzle (Marker3D),
##   CargoBay (Node3D), Collider (StaticBody3D).
static func build_vehicle_rig(blueprint_id: String, faction_mat: String = "armor_olive") -> Node3D:
	var bp: String = blueprint_id if ItemCatalog.has_vehicle(blueprint_id) else "logi_truck"
	var fac: String = faction_mat if PBRMaterials.has_preset(faction_mat) else "armor_olive"
	var spec: Dictionary = _get_or_build_spec(bp, fac)

	var rig := Node3D.new()
	rig.name = "VehicleRig_%s" % bp
	rig.set_meta("blueprint_id", bp)
	rig.set_meta("faction_mat", fac)
	rig.set_meta("wheel_radius", float(spec["wheel_radius"]))
	rig.set_meta("visual_state", "intact")
	rig.set_meta("visible_crates", 0)

	# 1. Hull (MeshInstance3D)
	var hull_mi := MeshInstance3D.new()
	hull_mi.name = "Hull"
	hull_mi.mesh = spec["hull_mesh"] as ArrayMesh
	rig.add_child(hull_mi)

	# 2. Wheels (Node3D) containing spinning MidPolyKit.wheel_assembly children + optional tracks
	var wheels_root := Node3D.new()
	wheels_root.name = "Wheels"
	rig.add_child(wheels_root)

	var wheel_defs: Array = spec.get("wheels", [])
	for wi in range(wheel_defs.size()):
		var wd: Dictionary = wheel_defs[wi]
		var wmi := MeshInstance3D.new()
		wmi.name = String(wd["name"])
		wmi.mesh = wd["mesh"] as ArrayMesh
		wmi.position = wd["pos"] as Vector3
		wmi.set_meta("is_wheel", true)
		wmi.set_meta("wheel_radius", float(wd["radius"]))
		wheels_root.add_child(wmi)

	var track_l: ArrayMesh = spec.get("track_left_mesh", null) as ArrayMesh
	var track_r: ArrayMesh = spec.get("track_right_mesh", null) as ArrayMesh
	if track_l != null and track_l.get_surface_count() > 0:
		var tmi_l := MeshInstance3D.new()
		tmi_l.name = "TrackLeft"
		tmi_l.mesh = track_l
		tmi_l.set_meta("is_wheel", false)
		wheels_root.add_child(tmi_l)
	if track_r != null and track_r.get_surface_count() > 0:
		var tmi_r := MeshInstance3D.new()
		tmi_r.name = "TrackRight"
		tmi_r.mesh = track_r
		tmi_r.set_meta("is_wheel", false)
		wheels_root.add_child(tmi_r)

	# 3. Turret (Node3D) -> Barrel (Node3D) -> Muzzle (Marker3D)
	var turret := Node3D.new()
	turret.name = "Turret"
	turret.position = spec["turret_pivot"] as Vector3
	rig.add_child(turret)

	var turret_mesh: ArrayMesh = spec.get("turret_mesh", null) as ArrayMesh
	if turret_mesh != null and turret_mesh.get_surface_count() > 0:
		var t_mi := MeshInstance3D.new()
		t_mi.name = "TurretMesh"
		t_mi.mesh = turret_mesh
		turret.add_child(t_mi)

	var barrel := Node3D.new()
	barrel.name = "Barrel"
	barrel.position = spec["barrel_pivot"] as Vector3
	turret.add_child(barrel)

	var barrel_mesh: ArrayMesh = spec.get("barrel_mesh", null) as ArrayMesh
	if barrel_mesh != null and barrel_mesh.get_surface_count() > 0:
		var b_mi := MeshInstance3D.new()
		b_mi.name = "BarrelMesh"
		b_mi.mesh = barrel_mesh
		barrel.add_child(b_mi)

	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0.0, 0.0, -float(spec["barrel_length"]))
	barrel.add_child(muzzle)

	# 4. CargoBay (Node3D) with pre-instanced crate stacks and/or harvester front Grinder drums
	var cargo_bay := Node3D.new()
	cargo_bay.name = "CargoBay"
	rig.add_child(cargo_bay)

	if spec.has("grinder_mesh") and spec["grinder_mesh"] != null:
		var grinder := Node3D.new()
		grinder.name = "Grinder"
		cargo_bay.add_child(grinder)
		var g_mesh: ArrayMesh = spec["grinder_mesh"] as ArrayMesh
		var g_pos_l: Vector3 = spec["grinder_left_pos"] as Vector3
		var g_pos_r: Vector3 = spec["grinder_right_pos"] as Vector3

		var gl := MeshInstance3D.new()
		gl.name = "DrumLeft"
		gl.mesh = g_mesh
		gl.position = g_pos_l
		gl.set_meta("is_grinder_drum", true)
		grinder.add_child(gl)

		var gr := MeshInstance3D.new()
		gr.name = "DrumRight"
		gr.mesh = g_mesh
		gr.position = g_pos_r
		gr.set_meta("is_grinder_drum", true)
		grinder.add_child(gr)

	var crate_slots: Array = spec.get("crate_slots", [])
	var crate_size: Vector3 = spec.get("crate_size", Vector3(0.84, 0.48, 0.56)) as Vector3
	var crate_mesh: ArrayMesh = _get_cached_crate_mesh(crate_size)
	for ci in range(crate_slots.size()):
		var cmi := MeshInstance3D.new()
		cmi.name = "Crate_%d" % ci
		cmi.mesh = crate_mesh
		cmi.position = crate_slots[ci] as Vector3
		cmi.visible = false
		cmi.set_meta("crate_index", ci)
		cargo_bay.add_child(cmi)

	# 5. Collider (StaticBody3D) via MidPolyKit.attach_colliders
	var cols: Array[Dictionary] = _copy_colliders(spec.get("colliders", []))
	var body: StaticBody3D = MidPolyKit.attach_colliders(rig, cols, 1)
	body.name = "Collider"

	return rig


## Updates an existing articulated rig's transform, turret/barrel angles, wheel/grinder spin,
## visible cargo crates, and damaged/destroyed visual state without rebuilding meshes.
static func update_rig_pose(
	rig: Node3D,
	pos: Vector3,
	yaw_rad: float,
	turret_yaw_rad: float,
	barrel_pitch_rad: float,
	wheel_spin_rad: float,
	cargo_crates: int,
	damaged: bool,
	destroyed: bool
) -> void:
	if rig == null:
		return

	rig.position = pos
	rig.rotation = Vector3(0.0, yaw_rad, 0.0)

	var turret: Node3D = rig.get_node_or_null("Turret") as Node3D
	if turret != null:
		turret.rotation.y = turret_yaw_rad
		var barrel: Node3D = turret.get_node_or_null("Barrel") as Node3D
		if barrel != null:
			barrel.rotation.x = clampf(barrel_pitch_rad, deg_to_rad(-18.0), deg_to_rad(65.0))

	var wheels: Node3D = rig.get_node_or_null("Wheels") as Node3D
	if wheels != null:
		for child in wheels.get_children():
			if child.has_meta("is_wheel") and bool(child.get_meta("is_wheel")):
				(child as Node3D).rotation.x = wheel_spin_rad

	var cargo_bay: Node3D = rig.get_node_or_null("CargoBay") as Node3D
	var vis_crates: int = 0
	if cargo_bay != null:
		var show_target: int = 0 if destroyed else maxi(0, cargo_crates)
		for child in cargo_bay.get_children():
			if child.has_meta("crate_index"):
				var idx: int = int(child.get_meta("crate_index"))
				var show_it: bool = idx < show_target
				child.visible = show_it
				if show_it:
					vis_crates += 1
		var grinder: Node3D = cargo_bay.get_node_or_null("Grinder") as Node3D
		if grinder != null:
			for gchild in grinder.get_children():
				if gchild.has_meta("is_grinder_drum") and bool(gchild.get_meta("is_grinder_drum")):
					(gchild as Node3D).rotation.x = wheel_spin_rad * 1.8
	rig.set_meta("visible_crates", vis_crates)

	# Only mutate visual damage/wreck overrides on state transitions
	var target_state: String = "destroyed" if destroyed else ("damaged" if damaged else "intact")
	var prev_state: String = String(rig.get_meta("visual_state", "intact"))
	if target_state != prev_state:
		_apply_damage_state(rig, target_state)
		rig.set_meta("visual_state", target_state)


# ------------------------------------------------------------------ live manager API

## Synchronizes live vehicle dictionaries (vehicle_id -> state dict) against child rigs
## without rebuilding meshes every frame.
func sync_vehicles(vehicles: Dictionary, terrain_y_fn: Callable = Callable()) -> void:
	# 1. Remove rigs for vehicles no longer present
	var stale_ids: Array[String] = []
	for vid_raw in _rigs.keys():
		var vid: String = String(vid_raw)
		if not vehicles.has(vid):
			stale_ids.append(vid)
	for vid in stale_ids:
		var old_rig: Node3D = _rigs[vid] as Node3D
		_rigs.erase(vid)
		_rig_meta.erase(vid)
		if old_rig != null:
			if old_rig.get_parent() == self:
				remove_child(old_rig)
			old_rig.free()

	# 2. Spawn or update active rigs
	for vid_raw in vehicles.keys():
		var vid: String = String(vid_raw)
		var raw_rec: Variant = vehicles[vid_raw]
		if not (raw_rec is Dictionary):
			continue
		var rec: Dictionary = raw_rec as Dictionary
		var bp: String = String(rec.get("blueprint_id", rec.get("blueprint", rec.get("type", "logi_truck"))))
		if not ItemCatalog.has_vehicle(bp):
			bp = "logi_truck"
		var fac_mat: String = _resolve_faction_mat(rec)
		var sig: String = "%s|%s" % [bp, fac_mat]

		var rig: Node3D = _rigs.get(vid, null) as Node3D
		var meta: Dictionary = _rig_meta.get(vid, {})
		if rig == null or String(meta.get("sig", "")) != sig:
			if rig != null:
				if rig.get_parent() == self:
					remove_child(rig)
				rig.free()
			rig = build_vehicle_rig(bp, fac_mat)
			rig.name = "Vehicle_%s" % vid
			rig.set_meta("vehicle_id", vid)
			add_child(rig)
			_rigs[vid] = rig
			var init_pos: Vector3 = _extract_pos(rec, terrain_y_fn)
			meta = {"sig": sig, "last_pos": init_pos, "wheel_spin": 0.0}
			_rig_meta[vid] = meta

		var pos: Vector3 = _extract_pos(rec, terrain_y_fn)
		var yaw_rad: float = float(rec.get("yaw_rad", 0.0))
		var turret_yaw: float = float(rec.get("turret_yaw_rad", rec.get("turret_yaw", 0.0)))
		var barrel_pitch: float = float(rec.get("barrel_pitch_rad", rec.get("barrel_pitch", 0.0)))

		var wheel_spin: float
		if rec.has("wheel_spin_rad"):
			wheel_spin = float(rec["wheel_spin_rad"])
			meta["wheel_spin"] = wheel_spin
		else:
			var prev_pos: Vector3 = meta.get("last_pos", pos) as Vector3
			var delta_p: Vector3 = pos - prev_pos
			var fwd: Vector3 = Basis(Vector3.UP, yaw_rad) * Vector3.FORWARD
			var dist_fwd: float = delta_p.x * fwd.x + delta_p.z * fwd.z
			var wr: float = maxf(0.15, float(rig.get_meta("wheel_radius", 0.45)))
			wheel_spin = float(meta.get("wheel_spin", 0.0)) - dist_fwd / wr
			meta["wheel_spin"] = wheel_spin
		meta["last_pos"] = pos

		var cargo_crates: int = _extract_cargo_count(rec)
		var destroyed: bool = _extract_destroyed(rec)
		var damaged: bool = _extract_damaged(rec, destroyed)

		update_rig_pose(rig, pos, yaw_rad, turret_yaw, barrel_pitch, wheel_spin, cargo_crates, damaged, destroyed)


func get_rig(vehicle_id: String) -> Node3D:
	return _rigs.get(vehicle_id, null) as Node3D


func get_rig_count() -> int:
	return _rigs.size()


func clear_all() -> void:
	for vid_raw in _rigs.keys():
		var rig: Node3D = _rigs[vid_raw] as Node3D
		if rig != null:
			if rig.get_parent() == self:
				remove_child(rig)
			rig.free()
	_rigs.clear()
	_rig_meta.clear()


# ------------------------------------------------------------------ state & dictionary helpers

static func _apply_damage_state(rig: Node3D, state: String) -> void:
	var hull: MeshInstance3D = rig.get_node_or_null("Hull") as MeshInstance3D
	var turret: Node3D = rig.get_node_or_null("Turret") as Node3D
	var t_mesh: MeshInstance3D = turret.get_node_or_null("TurretMesh") as MeshInstance3D if turret != null else null
	var barrel: Node3D = turret.get_node_or_null("Barrel") as Node3D if turret != null else null
	var b_mesh: MeshInstance3D = barrel.get_node_or_null("BarrelMesh") as MeshInstance3D if barrel != null else null
	var wheels: Node3D = rig.get_node_or_null("Wheels") as Node3D
	var track_l: MeshInstance3D = wheels.get_node_or_null("TrackLeft") as MeshInstance3D if wheels != null else null
	var track_r: MeshInstance3D = wheels.get_node_or_null("TrackRight") as MeshInstance3D if wheels != null else null
	var fac_key: String = String(rig.get_meta("faction_mat", "armor_olive"))

	var clear_mi := func(mi: MeshInstance3D) -> void:
		if mi == null:
			return
		mi.material_override = null
		for si in range(mi.get_surface_override_material_count()):
			mi.set_surface_override_material(si, null)

	match state:
		"destroyed":
			var scorch: Material = PBRMaterials.get_mat("gunmetal_dark", Color(0.22, 0.20, 0.19))
			for mi in [hull, t_mesh, b_mesh, track_l, track_r]:
				if mi != null:
					clear_mi.call(mi)
					mi.material_override = scorch
			if hull != null:
				hull.position.y = -0.05
			if turret != null:
				turret.rotation.z = 0.07
		"damaged":
			var worn: Material = PBRMaterials.get_mat(fac_key, Color(0.64, 0.60, 0.56))
			for mi in [hull, t_mesh, b_mesh, track_l, track_r]:
				clear_mi.call(mi)
			if hull != null and hull.get_surface_override_material_count() > 0:
				hull.set_surface_override_material(0, worn)
			if t_mesh != null and t_mesh.get_surface_override_material_count() > 0:
				t_mesh.set_surface_override_material(0, worn)
			if hull != null:
				hull.position.y = 0.0
			if turret != null:
				turret.rotation.z = 0.0
		_:
			for mi in [hull, t_mesh, b_mesh, track_l, track_r]:
				clear_mi.call(mi)
			if hull != null:
				hull.position.y = 0.0
			if turret != null:
				turret.rotation.z = 0.0


static func _resolve_faction_mat(rec: Dictionary) -> String:
	if rec.has("faction_mat"):
		var fm: String = String(rec["faction_mat"])
		if PBRMaterials.has_preset(fm):
			return fm
	var f: String = String(rec.get("faction", "friendly")).to_lower()
	if f in ["enemy", "warden", "axis", "east", "red"]:
		return "armor_feldgrau"
	if f in ["desert", "tan"]:
		return "armor_tan"
	if f in ["winter", "snow"]:
		return "armor_winter"
	return "armor_olive"


static func _extract_pos(rec: Dictionary, terrain_y_fn: Callable) -> Vector3:
	var raw_p: Variant = rec.get("pos", Vector3.ZERO)
	var p: Vector3 = Vector3.ZERO
	if raw_p is Vector3:
		p = raw_p as Vector3
	elif raw_p is Array and (raw_p as Array).size() >= 3:
		var arr: Array = raw_p as Array
		p = Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	if terrain_y_fn.is_valid():
		p.y = float(terrain_y_fn.call(p.x, p.z))
	return p


static func _extract_cargo_count(rec: Dictionary) -> int:
	if rec.has("cargo_crates"):
		return maxi(0, int(rec["cargo_crates"]))
	if rec.has("cargo_count"):
		return maxi(0, int(rec["cargo_count"]))
	if rec.has("stockpile"):
		var sp: Variant = rec["stockpile"]
		if sp is Object and (sp as Object).has_method("total_crates"):
			return maxi(0, int((sp as Object).call("total_crates")))
	if rec.has("cargo"):
		var c: Variant = rec["cargo"]
		if c is int or c is float:
			return maxi(0, int(c))
		if c is Dictionary:
			var total: int = 0
			for v in (c as Dictionary).values():
				total += maxi(0, int(v))
			return total
		if c is Array:
			return (c as Array).size()
	return 0


static func _extract_destroyed(rec: Dictionary) -> bool:
	if bool(rec.get("destroyed", false)):
		return true
	if String(rec.get("state", "")).to_lower() in ["destroyed", "wreck", "dead"]:
		return true
	if rec.has("hp") and float(rec["hp"]) <= 0.0:
		return true
	return false


static func _extract_damaged(rec: Dictionary, destroyed: bool) -> bool:
	if destroyed:
		return false
	if bool(rec.get("damaged", false)):
		return true
	if rec.has("hp") and rec.has("max_hp"):
		var mh: float = float(rec["max_hp"])
		if mh > 0.0 and float(rec["hp"]) < mh * 0.55:
			return true
	return false


# ------------------------------------------------------------------ cached rig spec builders (all 8 blueprints)

static func _get_or_build_spec(bp: String, fac: String) -> Dictionary:
	var key: String = "%s|%s" % [bp, fac]
	if _rig_mesh_cache.has(key):
		return _rig_mesh_cache[key] as Dictionary

	var spec: Dictionary
	match bp:
		"logi_truck":
			spec = _build_logi_truck_spec(fac)
		"flatbed_truck":
			spec = _build_flatbed_truck_spec(fac)
		"harvester":
			spec = _build_harvester_spec(fac)
		"armored_car":
			spec = _build_armored_car_spec(fac)
		"halftrack_apc":
			spec = _build_halftrack_apc_spec(fac)
		"light_tank":
			spec = _build_light_tank_spec(fac)
		"medium_tank":
			spec = _build_medium_tank_spec(fac)
		"towed_howitzer":
			spec = _build_towed_howitzer_spec(fac)
		_:
			spec = _build_logi_truck_spec(fac)

	_rig_mesh_cache[key] = spec
	return spec


# ------------------------------------------------------------------ 1. Logistics Truck

static func _build_logi_truck_spec(fac: String) -> Dictionary:
	var batch := MidPolyKit.SurfaceBatch.new()
	var st_armor: SurfaceTool = batch.get_st(PBRMaterials.get_mat(fac))
	var st_dark: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_wood: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_glass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("dark_glass"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))

	# Ladder chassis frame rails & bumpers
	for sx in [-0.48, 0.48]:
		MidPolyKit.beveled_box(st_dark, Vector3(sx, 0.66, 0.05), Vector3(0.14, 0.18, 5.85), 0.015)
	MidPolyKit.beveled_box(st_dark, Vector3(0.0, 0.68, -2.98), Vector3(2.14, 0.24, 0.18), 0.025)
	MidPolyKit.beveled_box(st_dark, Vector3(0.0, 0.68, 3.02), Vector3(2.10, 0.20, 0.14), 0.02)

	# Bonneted engine hood, louvered radiator grille, mudguards, and twin headlamps
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 1.24, -2.10), Vector3(1.22, 0.86, 1.48), 0.06)
	MidPolyKit.beveled_box(st_dark, Vector3(0.0, 1.22, -2.85), Vector3(0.96, 0.68, 0.06), 0.015)
	for ri in range(5):
		MidPolyKit.beveled_box(st_armor, Vector3(0.0, 0.96 + float(ri) * 0.13, -2.87), Vector3(0.88, 0.04, 0.05), 0.008)
	for sx in [-1.0, 1.0]:
		# Flared front wheel fenders & running boards
		MidPolyKit.beveled_box(st_armor, Vector3(sx * 0.86, 1.08, -2.05), Vector3(0.48, 0.10, 1.15), 0.02)
		MidPolyKit.beveled_box(st_dark, Vector3(sx * 0.88, 0.72, -0.78), Vector3(0.42, 0.08, 1.35), 0.012)
		MidPolyKit.cylinder_ringed(st_brass, Vector3(sx * 0.76, 1.16, -2.74), Vector3.FORWARD, 0.11, 0.10, 0.14, 12, 1)

	# Military steel cab with recessed dark-glass windshield & side windows
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 1.38, -0.72), Vector3(1.98, 1.04, 1.34), 0.05)
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 2.26, -0.70), Vector3(1.94, 0.14, 1.32), 0.03)
	for sx in [-0.90, 0.90]:
		MidPolyKit.beveled_box(st_armor, Vector3(sx, 1.98, -1.32), Vector3(0.14, 0.66, 0.12), 0.018)
		MidPolyKit.beveled_box(st_armor, Vector3(sx, 1.98, -0.10), Vector3(0.14, 0.66, 0.18), 0.018)
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 1.98, -0.10), Vector3(1.88, 0.66, 0.12), 0.02)
	MidPolyKit.beveled_box(st_glass, Vector3(0.0, 1.94, -1.34), Vector3(1.66, 0.52, 0.06), 0.008)
	for sx in [-0.96, 0.96]:
		MidPolyKit.beveled_box(st_glass, Vector3(sx, 1.94, -0.72), Vector3(0.06, 0.50, 0.96), 0.008)
	# Exhaust silencer & fuel tank beneath cab
	MidPolyKit.cylinder_ringed(st_dark, Vector3(-0.82, 0.80, 0.25), Vector3.BACK, 0.18, 0.18, 0.72, 12, 1)

	# Rear timber cargo bed with slatted side rails, headboard, tailgate & steel bow hoops
	MidPolyKit.beveled_box(st_wood, Vector3(0.0, 0.96, 1.54), Vector3(2.14, 0.16, 2.98), 0.02)
	MidPolyKit.beveled_box(st_wood, Vector3(0.0, 1.48, 0.08), Vector3(2.10, 0.94, 0.10), 0.015)
	MidPolyKit.beveled_box(st_wood, Vector3(0.0, 1.38, 2.98), Vector3(2.10, 0.72, 0.10), 0.015)
	for sx in [-1.02, 1.02]:
		MidPolyKit.beveled_box(st_wood, Vector3(sx, 1.38, 1.54), Vector3(0.10, 0.72, 2.94), 0.015)
		for pz in [0.35, 1.15, 1.95, 2.75]:
			MidPolyKit.beveled_box(st_dark, Vector3(sx, 1.62, pz), Vector3(0.06, 1.18, 0.06), 0.01)
	# Overhead steel canvas bow ribs
	for bz in [0.35, 1.55, 2.75]:
		MidPolyKit.beveled_box(st_dark, Vector3(0.0, 2.26, bz), Vector3(2.08, 0.06, 0.06), 0.01)

	var wheel_m: ArrayMesh = _get_cached_wheel_mesh("rubber_tread", fac, 0.48, 0.28, 6)
	var wheels: Array[Dictionary] = [
		{"name": "Wheel_FL", "mesh": wheel_m, "pos": Vector3(-0.98, 0.48, -2.05), "radius": 0.48},
		{"name": "Wheel_FR", "mesh": wheel_m, "pos": Vector3(0.98, 0.48, -2.05), "radius": 0.48},
		{"name": "Wheel_ML", "mesh": wheel_m, "pos": Vector3(-0.98, 0.48, 1.08), "radius": 0.48},
		{"name": "Wheel_MR", "mesh": wheel_m, "pos": Vector3(0.98, 0.48, 1.08), "radius": 0.48},
		{"name": "Wheel_RL", "mesh": wheel_m, "pos": Vector3(-0.98, 0.48, 2.18), "radius": 0.48},
		{"name": "Wheel_RR", "mesh": wheel_m, "pos": Vector3(0.98, 0.48, 2.18), "radius": 0.48},
	]

	# 15 cargo crate slots neatly packed in the truck bed (2 cols x 4 rows x 2 layers, capped to 15)
	var crate_slots: Array[Vector3] = []
	for layer in range(2):
		for row in range(4):
			for col in range(2):
				if crate_slots.size() >= 15:
					break
				var cx: float = -0.46 if col == 0 else 0.46
				var cz: float = 0.48 + float(row) * 0.68
				var cy: float = 1.04 + float(layer) * 0.48
				crate_slots.append(Vector3(cx, cy, cz))

	var cols: Array[Dictionary] = []
	_add_col(cols, Vector3(0.0, 1.24, 0.02), Vector3(2.22, 2.38, 6.12), "hull")
	return {
		"hull_mesh": batch.commit(),
		"wheels": wheels,
		"wheel_radius": 0.48,
		"turret_pivot": Vector3(0.0, 2.34, -0.70),
		"turret_mesh": null,
		"barrel_pivot": Vector3.ZERO,
		"barrel_mesh": null,
		"barrel_length": 0.1,
		"crate_slots": crate_slots,
		"crate_size": Vector3(0.84, 0.48, 0.60),
		"colliders": cols,
	}


# ------------------------------------------------------------------ 2. Flatbed Hauler

static func _build_flatbed_truck_spec(fac: String) -> Dictionary:
	var batch := MidPolyKit.SurfaceBatch.new()
	var st_armor: SurfaceTool = batch.get_st(PBRMaterials.get_mat(fac))
	var st_dark: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_steel: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_wood: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_glass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("dark_glass"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))

	# Heavy long-wheelbase twin-rail flatbed chassis
	for sx in [-0.56, 0.56]:
		MidPolyKit.beveled_box(st_dark, Vector3(sx, 0.72, 0.0), Vector3(0.18, 0.24, 7.60), 0.02)
	# Reinforced bullbar bumper
	MidPolyKit.beveled_box(st_dark, Vector3(0.0, 0.76, -3.84), Vector3(2.42, 0.34, 0.22), 0.03)
	for bx in [-0.85, 0.0, 0.85]:
		MidPolyKit.beveled_box(st_dark, Vector3(bx, 1.15, -3.90), Vector3(0.10, 0.68, 0.10), 0.015)

	# Heavy forward-control cab
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 1.50, -2.72), Vector3(2.34, 1.24, 1.98), 0.06)
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 2.58, -2.68), Vector3(2.26, 0.16, 1.94), 0.035)
	for sx in [-1.06, 1.06]:
		MidPolyKit.beveled_box(st_armor, Vector3(sx, 2.26, -3.60), Vector3(0.16, 0.66, 0.16), 0.02)
		MidPolyKit.beveled_box(st_armor, Vector3(sx, 2.26, -1.80), Vector3(0.16, 0.66, 0.22), 0.02)
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 2.26, -1.80), Vector3(2.22, 0.66, 0.16), 0.02)
	MidPolyKit.beveled_box(st_glass, Vector3(0.0, 2.22, -3.66), Vector3(1.94, 0.56, 0.06), 0.01)
	for sx in [-1.14, 1.14]:
		MidPolyKit.beveled_box(st_glass, Vector3(sx, 2.22, -2.72), Vector3(0.06, 0.54, 1.35), 0.01)
		MidPolyKit.cylinder_ringed(st_brass, Vector3(sx * 0.80, 1.16, -3.72), Vector3.FORWARD, 0.12, 0.11, 0.14, 12, 1)
		# Twin vertical exhaust stacks behind cab
		MidPolyKit.cylinder_ringed(st_dark, Vector3(sx * 0.98, 1.05, -1.62), Vector3.UP, 0.085, 0.075, 1.88, 10, 2)

	# Heavy steel headache rack behind cab + long timber-planked flatbed deck
	MidPolyKit.beveled_box(st_steel, Vector3(0.0, 1.92, -1.52), Vector3(2.42, 1.56, 0.14), 0.02)
	MidPolyKit.beveled_box(st_steel, Vector3(0.0, 1.04, 1.18), Vector3(2.48, 0.20, 5.38), 0.025)
	MidPolyKit.beveled_box(st_wood, Vector3(0.0, 1.16, 1.18), Vector3(2.38, 0.08, 5.26), 0.015)
	for sx in [-1.18, 1.18]:
		for sz in [-1.10, 0.05, 1.20, 2.35, 3.50]:
			MidPolyKit.beveled_box(st_dark, Vector3(sx, 1.48, sz), Vector3(0.08, 0.62, 0.08), 0.012)

	var wheel_m: ArrayMesh = _get_cached_wheel_mesh("rubber_tread", fac, 0.52, 0.34, 6)
	var wheels: Array[Dictionary] = [
		{"name": "Wheel_FL", "mesh": wheel_m, "pos": Vector3(-1.08, 0.52, -2.65), "radius": 0.52},
		{"name": "Wheel_FR", "mesh": wheel_m, "pos": Vector3(1.08, 0.52, -2.65), "radius": 0.52},
		{"name": "Wheel_ML", "mesh": wheel_m, "pos": Vector3(-1.08, 0.52, 1.35), "radius": 0.52},
		{"name": "Wheel_MR", "mesh": wheel_m, "pos": Vector3(1.08, 0.52, 1.35), "radius": 0.52},
		{"name": "Wheel_RL", "mesh": wheel_m, "pos": Vector3(-1.08, 0.52, 2.58), "radius": 0.52},
		{"name": "Wheel_RR", "mesh": wheel_m, "pos": Vector3(1.08, 0.52, 2.58), "radius": 0.52},
	]

	# 24 cargo crate pallet slots (3 cols x 4 rows x 2 layers) across the flatbed deck
	var crate_slots: Array[Vector3] = []
	for layer in range(2):
		for row in range(4):
			for col in range(3):
				var cx: float = (float(col) - 1.0) * 0.78
				var cz: float = -0.85 + float(row) * 1.22
				var cy: float = 1.20 + float(layer) * 0.54
				crate_slots.append(Vector3(cx, cy, cz))

	var cols: Array[Dictionary] = []
	_add_col(cols, Vector3(0.0, 1.35, 0.0), Vector3(2.50, 2.66, 7.80), "hull")
	return {
		"hull_mesh": batch.commit(),
		"wheels": wheels,
		"wheel_radius": 0.52,
		"turret_pivot": Vector3(0.0, 2.66, -2.68),
		"turret_mesh": null,
		"barrel_pivot": Vector3.ZERO,
		"barrel_mesh": null,
		"barrel_length": 0.1,
		"crate_slots": crate_slots,
		"crate_size": Vector3(0.72, 0.54, 1.08),
		"colliders": cols,
	}


# ------------------------------------------------------------------ 3. Resource Harvester

static func _build_harvester_spec(fac: String) -> Dictionary:
	var batch := MidPolyKit.SurfaceBatch.new()
	var st_armor: SurfaceTool = batch.get_st(PBRMaterials.get_mat(fac))
	var st_steel: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_dark: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_glass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("dark_glass"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))

	# Heavy armored industrial tracked chassis
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 0.96, 0.15), Vector3(2.04, 0.92, 4.95), 0.07)
	# Heavy fenders covering tracked runs
	for sx in [-1.18, 1.18]:
		MidPolyKit.beveled_box(st_steel, Vector3(sx, 1.18, 0.20), Vector3(0.56, 0.14, 4.95), 0.025)
		MidPolyKit.beveled_box(st_dark, Vector3(sx * 1.14, 0.94, 0.20), Vector3(0.08, 0.42, 4.55), 0.015)

	# Elevated armored harvester operator cabin + roof floodlamps + twin exhaust stacks
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 2.08, -0.35), Vector3(1.96, 1.38, 1.88), 0.07)
	MidPolyKit.beveled_box(st_glass, Vector3(0.0, 2.26, -1.30), Vector3(1.62, 0.54, 0.08), 0.01)
	for sx in [-0.99, 0.99]:
		MidPolyKit.beveled_box(st_glass, Vector3(sx, 2.26, -0.45), Vector3(0.06, 0.48, 1.15), 0.01)
		MidPolyKit.cylinder_ringed(st_dark, Vector3(sx * 0.92, 1.45, 0.65), Vector3.UP, 0.09, 0.08, 1.75, 10, 2)
		MidPolyKit.cylinder_ringed(st_brass, Vector3(sx * 0.62, 2.82, -1.18), Vector3.FORWARD, 0.10, 0.09, 0.16, 10, 1)

	# Armored front intake scoop shroud & twin hydraulic lift arms holding the front Grinder drums!
	for sx in [-1.28, 1.28]:
		MidPolyKit.beveled_box(st_steel, Vector3(sx, 0.96, -2.25), Vector3(0.24, 0.72, 1.75), 0.03)
		MidPolyKit.cylinder_ringed(st_brass, Vector3(sx * 0.92, 1.42, -1.45), Vector3(0.0, -0.35, -0.94).normalized(), 0.075, 0.065, 1.45, 10, 1)
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 1.36, -2.72), Vector3(2.80, 0.24, 1.05), 0.035)
	MidPolyKit.beveled_box(st_steel, Vector3(0.0, 0.88, -2.22), Vector3(2.48, 0.68, 0.26), 0.03)

	# Rear open sloped steel ore hopper bay (holds harvested salvage crates!)
	MidPolyKit.beveled_box(st_steel, Vector3(0.0, 1.28, 1.98), Vector3(2.20, 0.18, 2.25), 0.025)
	for sx in [-1.06, 1.06]:
		MidPolyKit.beveled_box(st_armor, Vector3(sx, 1.82, 1.98), Vector3(0.14, 1.08, 2.25), 0.025)
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 1.78, 3.06), Vector3(2.24, 0.98, 0.14), 0.025)

	# Build shared spinning toothed Grinder drum mesh (centered at origin, axle along X)
	var batch_g := MidPolyKit.SurfaceBatch.new()
	var st_gd: SurfaceTool = batch_g.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_gt: SurfaceTool = batch_g.get_st(PBRMaterials.get_mat("armor_slate"))
	MidPolyKit.cylinder_ringed(st_gd, Vector3(-0.56, 0.0, 0.0), Vector3.RIGHT, 0.40, 0.40, 1.12, 16, 2)
	MidPolyKit.cylinder_ringed(st_gt, Vector3(-0.62, 0.0, 0.0), Vector3.RIGHT, 0.16, 0.16, 1.24, 12, 1)
	# Helical hardened-steel shredder teeth rings around the drum
	for ti in range(12):
		var ang: float = TAU * float(ti) / 12.0
		var tx: float = lerpf(-0.44, 0.44, float(ti % 4) / 3.0)
		var ty: float = cos(ang) * 0.44
		var tz: float = sin(ang) * 0.44
		var t_xf := Transform3D(Basis(Vector3.RIGHT, -ang), Vector3(tx, ty, tz))
		MidPolyKit.beveled_box(st_gt, Vector3.ZERO, Vector3(0.16, 0.14, 0.11), 0.015, t_xf)

	# 5 tracked road wheels per side + front sprocket + rear idler + continuous tracks
	var rw_m: ArrayMesh = _get_cached_wheel_mesh("rubber_tread", fac, 0.36, 0.34, 6)
	var sp_m: ArrayMesh = _get_cached_wheel_mesh("gunmetal_dark", "armor_slate", 0.34, 0.36, 8)
	var wheels: Array[Dictionary] = []
	for side_idx in range(2):
		var sx: float = -1.18 if side_idx == 0 else 1.18
		var tag: String = "L" if side_idx == 0 else "R"
		for wi in range(5):
			var wz: float = lerpf(-1.55, 1.85, float(wi) / 4.0)
			wheels.append({"name": "Wheel_%s_%d" % [tag, wi], "mesh": rw_m, "pos": Vector3(sx, 0.40, wz), "radius": 0.36})
		wheels.append({"name": "Sprocket_%s" % tag, "mesh": sp_m, "pos": Vector3(sx, 0.68, -2.05), "radius": 0.34})
		wheels.append({"name": "Idler_%s" % tag, "mesh": sp_m, "pos": Vector3(sx, 0.64, 2.38), "radius": 0.34})

	var track_l: ArrayMesh = _build_track_mesh(-1.18, 0.36, -1.55, 1.85, -2.05, 0.68, 2.38, 0.64, 0.42)
	var track_r: ArrayMesh = _build_track_mesh(1.18, 0.36, -1.55, 1.85, -2.05, 0.68, 2.38, 0.64, 0.42)

	var crate_slots: Array[Vector3] = []
	for layer in range(2):
		for row in range(3):
			for col in range(2):
				crate_slots.append(Vector3(-0.46 if col == 0 else 0.46, 1.38 + float(layer) * 0.44, 1.25 + float(row) * 0.64))

	var cols: Array[Dictionary] = []
	_add_col(cols, Vector3(0.0, 1.42, -0.05), Vector3(2.86, 2.84, 6.72), "hull")
	return {
		"hull_mesh": batch.commit(),
		"wheels": wheels,
		"wheel_radius": 0.36,
		"track_left_mesh": track_l,
		"track_right_mesh": track_r,
		"turret_pivot": Vector3(0.0, 2.82, -0.35),
		"turret_mesh": null,
		"barrel_pivot": Vector3.ZERO,
		"barrel_mesh": null,
		"barrel_length": 0.1,
		"grinder_mesh": batch_g.commit(),
		"grinder_left_pos": Vector3(-0.62, 0.68, -2.98),
		"grinder_right_pos": Vector3(0.62, 0.68, -2.98),
		"crate_slots": crate_slots,
		"crate_size": Vector3(0.78, 0.44, 0.56),
		"colliders": cols,
	}


# ------------------------------------------------------------------ 4. Armored Car

static func _build_armored_car_spec(fac: String) -> Dictionary:
	var batch_h := MidPolyKit.SurfaceBatch.new()
	var st_armor: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat(fac))
	var st_dark: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_steel: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_glass: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("dark_glass"))
	var st_brass: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("brass_casing"))

	# Faceted sloped armored recon body
	_emit_sloped_prism(batch_h.get_st(PBRMaterials.get_mat(fac)), Vector3(0.0, 0.48, 0.0), Vector2(1.76, 4.45), Vector2(1.96, 4.72), 0.44, 0.0)
	_emit_sloped_prism(st_armor, Vector3(0.0, 0.92, 0.05), Vector2(1.96, 4.65), Vector2(1.52, 3.65), 0.64, 0.12)
	# Armored sloped nose louver hood + front tow bumper + armored headlights
	MidPolyKit.beveled_box(st_dark, Vector3(0.0, 0.62, -2.38), Vector3(1.92, 0.18, 0.18), 0.025)
	MidPolyKit.beveled_box(st_dark, Vector3.ZERO, Vector3(1.04, 0.24, 0.08), 0.015, Transform3D(Basis(Vector3.RIGHT, 0.42), Vector3(0.0, 1.12, -2.14)))
	# Driver armored vision visor slot
	MidPolyKit.beveled_box(st_steel, Vector3(0.0, 1.38, -1.62), Vector3(1.18, 0.22, 0.24), 0.02)
	MidPolyKit.beveled_box(st_glass, Vector3(0.0, 1.34, -1.72), Vector3(0.92, 0.10, 0.06), 0.008)
	# Flared wheel arch fenders & side vision ports
	for sx in [-1.0, 1.0]:
		MidPolyKit.beveled_box(st_armor, Vector3(sx * 0.96, 1.02, -1.48), Vector3(0.46, 0.10, 1.12), 0.02)
		MidPolyKit.beveled_box(st_armor, Vector3(sx * 0.96, 1.02, 1.48), Vector3(0.46, 0.10, 1.12), 0.02)
		MidPolyKit.beveled_box(st_dark, Vector3(sx * 0.96, 0.72, 0.0), Vector3(0.38, 0.08, 1.85), 0.015)
		MidPolyKit.cylinder_ringed(st_brass, Vector3(sx * 0.72, 1.08, -2.25), Vector3.FORWARD, 0.09, 0.08, 0.14, 10, 1)
		MidPolyKit.beveled_box(st_dark, Vector3(sx * 0.88, 1.26, -0.35), Vector3(0.08, 0.14, 0.36), 0.01)
	# Rear engine louvers & exhaust pipe
	MidPolyKit.beveled_box(st_dark, Vector3(0.0, 1.56, 1.32), Vector3(1.16, 0.06, 0.82), 0.01)
	MidPolyKit.cylinder_ringed(st_dark, Vector3(-0.68, 0.96, 2.28), Vector3.BACK, 0.07, 0.06, 0.35, 10, 1)

	# 360-degree faceted armored recon turret
	var batch_t := MidPolyKit.SurfaceBatch.new()
	var st_ta: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat(fac))
	var st_td: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_ts: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat("armor_slate"))
	_emit_sloped_prism(st_ta, Vector3(0.0, 0.0, 0.0), Vector2(1.26, 1.36), Vector2(0.96, 1.08), 0.56, 0.04)
	MidPolyKit.cylinder_ringed(st_ts, Vector3(0.0, 0.56, 0.08), Vector3.UP, 0.32, 0.30, 0.12, 12, 1)
	MidPolyKit.cylinder_ringed(st_td, Vector3(-0.24, 0.28, -0.60), Vector3.RIGHT, 0.16, 0.16, 0.48, 12, 1)
	MidPolyKit.cylinder_ringed(st_td, Vector3(0.42, 0.56, 0.42), Vector3.UP, 0.025, 0.012, 1.15, 6, 1)

	var barrel_len: float = 1.45
	var barrel_m: ArrayMesh = MidPolyKit.tank_barrel("gunmetal_dark", barrel_len, 0.048, 0.026, true)

	var wheel_m: ArrayMesh = _get_cached_wheel_mesh("rubber_tread", fac, 0.46, 0.28, 6)
	var wheels: Array[Dictionary] = [
		{"name": "Wheel_FL", "mesh": wheel_m, "pos": Vector3(-0.96, 0.46, -1.48), "radius": 0.46},
		{"name": "Wheel_FR", "mesh": wheel_m, "pos": Vector3(0.96, 0.46, -1.48), "radius": 0.46},
		{"name": "Wheel_RL", "mesh": wheel_m, "pos": Vector3(-0.96, 0.46, 1.48), "radius": 0.46},
		{"name": "Wheel_RR", "mesh": wheel_m, "pos": Vector3(0.96, 0.46, 1.48), "radius": 0.46},
	]
	var crate_slots: Array[Vector3] = [
		Vector3(-0.38, 1.56, 1.05),
		Vector3(0.38, 1.56, 1.05),
		Vector3(-0.38, 1.56, 1.62),
		Vector3(0.38, 1.56, 1.62),
	]
	var cols: Array[Dictionary] = []
	_add_col(cols, Vector3(0.0, 1.08, 0.0), Vector3(2.16, 2.08, 4.86), "hull")
	return {
		"hull_mesh": batch_h.commit(),
		"wheels": wheels,
		"wheel_radius": 0.46,
		"turret_pivot": Vector3(0.0, 1.56, -0.15),
		"turret_mesh": batch_t.commit(),
		"barrel_pivot": Vector3(0.0, 0.28, -0.60),
		"barrel_mesh": barrel_m,
		"barrel_length": barrel_len,
		"crate_slots": crate_slots,
		"crate_size": Vector3(0.64, 0.36, 0.46),
		"colliders": cols,
	}


# ------------------------------------------------------------------ 5. Halftrack APC

static func _build_halftrack_apc_spec(fac: String) -> Dictionary:
	var batch_h := MidPolyKit.SurfaceBatch.new()
	var st_armor: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat(fac))
	var st_dark: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_steel: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_wood: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_glass: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("dark_glass"))
	var st_brass: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("brass_casing"))

	# Lower armored frame + front unditching bumper roller
	MidPolyKit.beveled_box(st_dark, Vector3(0.0, 0.68, -0.15), Vector3(1.52, 0.28, 5.75), 0.025)
	MidPolyKit.cylinder_ringed(st_dark, Vector3(-0.92, 0.72, -2.98), Vector3.RIGHT, 0.16, 0.16, 1.84, 12, 1)

	# Armored engine hood with front armored louver shutters & side fenders
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 1.24, -2.02), Vector3(1.26, 0.88, 1.72), 0.055)
	MidPolyKit.beveled_box(st_steel, Vector3(0.0, 1.24, -2.89), Vector3(1.06, 0.68, 0.08), 0.015)
	for sx in [-1.0, 1.0]:
		MidPolyKit.beveled_box(st_armor, Vector3(sx * 0.88, 1.05, -2.10), Vector3(0.48, 0.10, 1.22), 0.02)
		MidPolyKit.cylinder_ringed(st_brass, Vector3(sx * 0.74, 1.18, -2.78), Vector3.FORWARD, 0.10, 0.09, 0.14, 10, 1)

	# Armored driver compartment + folding armored windshield visor
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 1.22, -0.68), Vector3(2.04, 0.92, 1.15), 0.045)
	MidPolyKit.beveled_box(st_armor, Vector3.ZERO, Vector3(1.98, 0.44, 0.16), 0.025, Transform3D(Basis(Vector3.RIGHT, -0.22), Vector3(0.0, 1.78, -1.16)))
	MidPolyKit.beveled_box(st_glass, Vector3.ZERO, Vector3(1.52, 0.22, 0.05), 0.008, Transform3D(Basis(Vector3.RIGHT, -0.22), Vector3(0.0, 1.79, -1.24)))

	# Open-top sloped armored rear troop compartment + interior troop benches & rear entry door
	MidPolyKit.beveled_box(st_steel, Vector3(0.0, 0.92, 1.38), Vector3(2.06, 0.16, 2.98), 0.02)
	for sx in [-1.0, 1.0]:
		var wall_xf := Transform3D(Basis(Vector3.BACK, -sx * 0.12), Vector3(sx * 1.02, 1.46, 1.38))
		MidPolyKit.beveled_box(st_armor, Vector3.ZERO, Vector3(0.14, 1.02, 3.00), 0.025, wall_xf)
		# Interior wooden troop bench along each side
		MidPolyKit.beveled_box(st_wood, Vector3(sx * 0.68, 1.30, 1.38), Vector3(0.42, 0.08, 2.55), 0.015)
		MidPolyKit.beveled_box(st_armor, Vector3(sx * 1.06, 1.02, 1.15), Vector3(0.42, 0.12, 3.15), 0.02)
	# Rear armored bulkhead with central infantry door frame
	for sx in [-0.68, 0.68]:
		MidPolyKit.beveled_box(st_armor, Vector3(sx, 1.46, 2.86), Vector3(0.68, 1.02, 0.14), 0.02)
	MidPolyKit.beveled_box(st_steel, Vector3(0.0, 1.42, 2.88), Vector3(0.66, 0.92, 0.10), 0.015)

	# Ring-mounted pintle HMG turret with curved armored shield
	var batch_t := MidPolyKit.SurfaceBatch.new()
	var st_ta: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat(fac))
	var st_td: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	MidPolyKit.cylinder_ringed(st_td, Vector3(0.0, -0.06, 0.0), Vector3.UP, 0.44, 0.44, 0.10, 14, 1)
	MidPolyKit.beveled_box(st_ta, Vector3(0.0, 0.24, -0.26), Vector3(0.84, 0.54, 0.08), 0.015)
	for sx in [-0.44, 0.44]:
		MidPolyKit.beveled_box(st_ta, Vector3.ZERO, Vector3(0.32, 0.52, 0.08), 0.012, Transform3D(Basis(Vector3.UP, -sx * 0.95), Vector3(sx, 0.24, -0.14)))
	MidPolyKit.beveled_box(st_td, Vector3(0.0, 0.22, -0.06), Vector3(0.18, 0.20, 0.42), 0.015)

	var barrel_len: float = 1.35
	var barrel_m: ArrayMesh = MidPolyKit.tank_barrel("gunmetal_dark", barrel_len, 0.046, 0.025, true)

	# Front steerable rubber tires + rear 4-wheel tracked bogie assembly per side
	var front_w: ArrayMesh = _get_cached_wheel_mesh("rubber_tread", fac, 0.46, 0.26, 6)
	var bogie_w: ArrayMesh = _get_cached_wheel_mesh("rubber_tread", fac, 0.30, 0.30, 5)
	var sp_w: ArrayMesh = _get_cached_wheel_mesh("gunmetal_dark", "armor_slate", 0.30, 0.32, 8)
	var wheels: Array[Dictionary] = [
		{"name": "Wheel_FL", "mesh": front_w, "pos": Vector3(-0.96, 0.46, -2.14), "radius": 0.46},
		{"name": "Wheel_FR", "mesh": front_w, "pos": Vector3(0.96, 0.46, -2.14), "radius": 0.46},
	]
	for side_idx in range(2):
		var sx: float = -0.98 if side_idx == 0 else 0.98
		var tag: String = "L" if side_idx == 0 else "R"
		for wi in range(4):
			var wz: float = lerpf(0.28, 2.02, float(wi) / 3.0)
			wheels.append({"name": "Bogie_%s_%d" % [tag, wi], "mesh": bogie_w, "pos": Vector3(sx, 0.34, wz), "radius": 0.30})
		wheels.append({"name": "Sprocket_%s" % tag, "mesh": sp_w, "pos": Vector3(sx, 0.56, -0.22), "radius": 0.30})
		wheels.append({"name": "Idler_%s" % tag, "mesh": sp_w, "pos": Vector3(sx, 0.52, 2.48), "radius": 0.30})

	var track_l: ArrayMesh = _build_track_mesh(-0.98, 0.30, 0.28, 2.02, -0.22, 0.56, 2.48, 0.52, 0.36)
	var track_r: ArrayMesh = _build_track_mesh(0.98, 0.30, 0.28, 2.02, -0.22, 0.56, 2.48, 0.52, 0.36)

	var crate_slots: Array[Vector3] = []
	for layer in range(2):
		for row in range(4):
			crate_slots.append(Vector3(0.0, 1.00 + float(layer) * 0.42, 0.35 + float(row) * 0.62))

	var cols: Array[Dictionary] = []
	_add_col(cols, Vector3(0.0, 1.16, 0.0), Vector3(2.26, 2.25, 6.08), "hull")
	return {
		"hull_mesh": batch_h.commit(),
		"wheels": wheels,
		"wheel_radius": 0.40,
		"track_left_mesh": track_l,
		"track_right_mesh": track_r,
		"turret_pivot": Vector3(0.0, 1.94, -0.22),
		"turret_mesh": batch_t.commit(),
		"barrel_pivot": Vector3(0.0, 0.22, -0.28),
		"barrel_mesh": barrel_m,
		"barrel_length": barrel_len,
		"crate_slots": crate_slots,
		"crate_size": Vector3(0.66, 0.42, 0.54),
		"colliders": cols,
	}


# ------------------------------------------------------------------ 6. Light Tank

static func _build_light_tank_spec(fac: String) -> Dictionary:
	var batch_h := MidPolyKit.SurfaceBatch.new()
	var st_armor: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat(fac))
	var st_dark: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_steel: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_glass: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("dark_glass"))
	var st_brass: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("brass_casing"))

	# Lower armored tub & sloped glacis upper hull
	_emit_sloped_prism(batch_h.get_st(PBRMaterials.get_mat(fac)), Vector3(0.0, 0.42, 0.0), Vector2(1.56, 4.35), Vector2(1.78, 5.10), 0.46, 0.0)
	_emit_sloped_prism(st_armor, Vector3(0.0, 0.88, 0.08), Vector2(2.38, 4.95), Vector2(1.94, 3.85), 0.58, 0.34)
	# Full track fenders + front tow hooks + armored headlamp + driver periscope visor
	for sx in [-1.04, 1.04]:
		MidPolyKit.beveled_box(st_armor, Vector3(sx, 1.02, 0.0), Vector3(0.46, 0.10, 5.12), 0.025)
		MidPolyKit.beveled_box(st_dark, Vector3(sx * 0.62, 0.84, -2.56), Vector3(0.14, 0.18, 0.24), 0.02)
	MidPolyKit.beveled_box(st_steel, Vector3(-0.38, 1.24, -1.85), Vector3(0.56, 0.22, 0.34), 0.025)
	MidPolyKit.beveled_box(st_glass, Vector3(-0.38, 1.26, -2.02), Vector3(0.38, 0.09, 0.05), 0.008)
	MidPolyKit.cylinder_ringed(st_brass, Vector3(-0.88, 1.16, -2.28), Vector3.FORWARD, 0.09, 0.08, 0.14, 10, 1)
	# Rear engine deck grilles & armored exhaust silencer
	MidPolyKit.beveled_box(st_dark, Vector3(0.0, 1.48, 1.48), Vector3(1.42, 0.07, 1.18), 0.015)
	MidPolyKit.cylinder_ringed(st_dark, Vector3(-0.52, 1.18, 2.52), Vector3.RIGHT, 0.14, 0.14, 1.04, 12, 1)

	# Chamfered light tank turret with commander cupola & cylindrical gun mantlet
	var batch_t := MidPolyKit.SurfaceBatch.new()
	var st_ta: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat(fac))
	var st_ts: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_td: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_tg: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat("dark_glass"))

	_emit_sloped_prism(st_ta, Vector3(0.0, 0.0, 0.05), Vector2(1.58, 1.98), Vector2(1.24, 1.56), 0.68, 0.08)
	MidPolyKit.beveled_box(st_ta, Vector3(0.0, 0.36, 0.96), Vector3(1.18, 0.54, 0.52), 0.06)
	# Mantlet trunnion housing
	MidPolyKit.cylinder_ringed(st_ts, Vector3(-0.42, 0.34, -0.84), Vector3.RIGHT, 0.24, 0.24, 0.84, 14, 1)
	# Commander cupola + vision glass ring + whip radio mast
	MidPolyKit.cylinder_ringed(st_ta, Vector3(-0.22, 0.68, 0.22), Vector3.UP, 0.36, 0.34, 0.20, 12, 1)
	MidPolyKit.cylinder_ringed(st_tg, Vector3(-0.22, 0.74, 0.22), Vector3.UP, 0.37, 0.37, 0.07, 12, 1)
	MidPolyKit.cylinder_ringed(st_td, Vector3(0.45, 0.68, 0.68), Vector3.UP, 0.024, 0.012, 1.45, 6, 1)

	var barrel_len: float = 2.45
	var barrel_m: ArrayMesh = MidPolyKit.tank_barrel("gunmetal_dark", barrel_len, 0.092, 0.054, true)

	# 5 road wheels per side + sprocket + idler + continuous armored tracks
	var rw_m: ArrayMesh = _get_cached_wheel_mesh("rubber_tread", fac, 0.34, 0.32, 6)
	var sp_m: ArrayMesh = _get_cached_wheel_mesh("gunmetal_dark", "armor_slate", 0.32, 0.34, 8)
	var wheels: Array[Dictionary] = []
	for side_idx in range(2):
		var sx: float = -1.02 if side_idx == 0 else 1.02
		var tag: String = "L" if side_idx == 0 else "R"
		for wi in range(5):
			var wz: float = lerpf(-1.58, 1.58, float(wi) / 4.0)
			wheels.append({"name": "Wheel_%s_%d" % [tag, wi], "mesh": rw_m, "pos": Vector3(sx, 0.38, wz), "radius": 0.34})
		wheels.append({"name": "Sprocket_%s" % tag, "mesh": sp_m, "pos": Vector3(sx, 0.66, -2.18), "radius": 0.32})
		wheels.append({"name": "Idler_%s" % tag, "mesh": sp_m, "pos": Vector3(sx, 0.62, 2.18), "radius": 0.32})

	var track_l: ArrayMesh = _build_track_mesh(-1.02, 0.34, -1.58, 1.58, -2.18, 0.66, 2.18, 0.62, 0.38)
	var track_r: ArrayMesh = _build_track_mesh(1.02, 0.34, -1.58, 1.58, -2.18, 0.66, 2.18, 0.62, 0.38)

	var crate_slots: Array[Vector3] = [
		Vector3(-0.42, 1.50, 1.85),
		Vector3(0.42, 1.50, 1.85),
	]
	var cols: Array[Dictionary] = []
	_add_col(cols, Vector3(0.0, 0.92, 0.0), Vector3(2.46, 1.48, 5.36), "hull")
	_add_col(cols, Vector3(0.0, 1.86, -0.15), Vector3(1.62, 0.82, 2.15), "turret_col")
	return {
		"hull_mesh": batch_h.commit(),
		"wheels": wheels,
		"wheel_radius": 0.34,
		"track_left_mesh": track_l,
		"track_right_mesh": track_r,
		"turret_pivot": Vector3(0.0, 1.44, -0.18),
		"turret_mesh": batch_t.commit(),
		"barrel_pivot": Vector3(0.0, 0.34, -0.84),
		"barrel_mesh": barrel_m,
		"barrel_length": barrel_len,
		"crate_slots": crate_slots,
		"crate_size": Vector3(0.62, 0.34, 0.44),
		"colliders": cols,
	}


# ------------------------------------------------------------------ 7. Medium Battle Tank (Hero Rig)

static func _build_medium_tank_spec(fac: String) -> Dictionary:
	var batch_h := MidPolyKit.SurfaceBatch.new()
	var st_armor: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat(fac))
	var st_skirt: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat(fac, Color(0.88, 0.88, 0.86)))
	var st_steel: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_dark: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_glass: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("dark_glass"))
	var st_brass: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("brass_casing"))

	# 1. Lower armored hull tub with angled belly glacis
	_emit_sloped_prism(st_armor, Vector3(0.0, 0.42, 0.0), Vector2(1.86, 5.45), Vector2(2.14, 6.45), 0.50, 0.0)
	# 2. Main upper fighting hull with crisp sloped frontal glacis armor plate
	_emit_sloped_prism(st_armor, Vector3(0.0, 0.92, 0.06), Vector2(2.96, 6.32), Vector2(2.38, 4.92), 0.70, 0.46)
	# Extra beveled thick glacis reinforcement applique plate on nose slope
	var glacis_xf := Transform3D(Basis(Vector3.RIGHT, 0.68), Vector3(0.0, 1.24, -2.56))
	MidPolyKit.beveled_box(st_armor, Vector3.ZERO, Vector3(2.26, 0.14, 1.38), 0.03, glacis_xf)
	# Bow MG armored ball mount & barrel stub + driver periscope hood + tow shackles + mudguard headlamps
	MidPolyKit.cylinder_ringed(st_steel, Vector3(0.56, 1.28, -2.48), Vector3.FORWARD, 0.16, 0.11, 0.22, 12, 1)
	MidPolyKit.cylinder_ringed(st_dark, Vector3(0.56, 1.28, -2.66), Vector3.FORWARD, 0.028, 0.024, 0.42, 8, 1)
	MidPolyKit.beveled_box(st_steel, Vector3(-0.54, 1.44, -2.18), Vector3(0.62, 0.22, 0.44), 0.03)
	MidPolyKit.beveled_box(st_glass, Vector3(-0.54, 1.46, -2.40), Vector3(0.42, 0.09, 0.05), 0.008)
	for sx in [-1.0, 1.0]:
		MidPolyKit.beveled_box(st_dark, Vector3(sx * 0.84, 0.92, -3.22), Vector3(0.16, 0.22, 0.30), 0.025)
		MidPolyKit.cylinder_ringed(st_brass, Vector3(sx * 1.12, 1.22, -2.92), Vector3.FORWARD, 0.10, 0.09, 0.18, 10, 1)
		# Overhanging armored fenders + 5 segmented bolted armored side skirts (Schurzen)!
		MidPolyKit.beveled_box(st_armor, Vector3(sx * 1.28, 1.16, 0.0), Vector3(0.58, 0.11, 6.42), 0.03)
		for pi in range(5):
			var pz: float = lerpf(-2.40, 2.40, float(pi) / 4.0)
			MidPolyKit.beveled_box(st_skirt, Vector3(sx * 1.54, 0.88, pz), Vector3(0.08, 0.56, 1.16), 0.018)
			# Bolt bosses anchoring each side skirt panel
			MidPolyKit.beveled_box(st_dark, Vector3(sx * 1.58, 1.10, pz - 0.38), Vector3(0.05, 0.07, 0.07), 0.008)
			MidPolyKit.beveled_box(st_dark, Vector3(sx * 1.58, 1.10, pz + 0.38), Vector3(0.05, 0.07, 0.07), 0.008)

	# Rear raised armored engine deck with intake louvers & twin cylindrical armored exhaust mufflers
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 1.66, 1.78), Vector3(2.28, 0.16, 2.15), 0.04)
	for lx in [-0.62, 0.62]:
		MidPolyKit.beveled_box(st_dark, Vector3(lx, 1.75, 1.65), Vector3(0.78, 0.05, 1.38), 0.01)
		MidPolyKit.cylinder_ringed(st_dark, Vector3(lx, 1.28, 3.16), Vector3.UP, 0.16, 0.15, 0.62, 12, 1)
		MidPolyKit.beveled_box(st_steel, Vector3(lx, 1.22, 3.24), Vector3(0.36, 0.52, 0.22), 0.03)

	# 3. Chamfered Bustle Turret with Commander Cupola, Mantlet, Coax MG, & Stowage Basket
	var batch_t := MidPolyKit.SurfaceBatch.new()
	var st_ta: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat(fac))
	var st_ts: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_td: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_tg: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat("dark_glass"))

	# Turret ring collar
	MidPolyKit.cylinder_ringed(st_td, Vector3(0.0, -0.04, 0.0), Vector3.UP, 1.06, 1.04, 0.10, 20, 1)
	# Main sloped chamfered turret fighting body
	_emit_sloped_prism(st_ta, Vector3(0.0, 0.02, -0.08), Vector2(2.12, 2.38), Vector2(1.66, 1.88), 0.80, 0.12)
	# Angled armored turret front cheeks flanking the mantlet
	for sx in [-1.0, 1.0]:
		var cheek_xf := Transform3D(Basis(Vector3.UP, -sx * 0.42), Vector3(sx * 0.72, 0.42, -1.12))
		MidPolyKit.beveled_box(st_ta, Vector3.ZERO, Vector3(0.56, 0.72, 0.44), 0.05, cheek_xf)
		# Turret smoke grenade discharger triple-tubes on sides
		for gi in range(3):
			var g_xf := Transform3D(Basis.from_euler(Vector3(0.45, -sx * 0.28, 0.0)), Vector3(sx * 0.98, 0.54, -0.62 + float(gi) * 0.14))
			MidPolyKit.cylinder_ringed(st_td, g_xf.origin, (g_xf.basis * Vector3.FORWARD).normalized(), 0.036, 0.036, 0.24, 8, 1)
	# Extended chamfered rear turret bustle + tubular steel stowage rack
	_emit_sloped_prism(st_ta, Vector3(0.0, 0.16, 1.24), Vector2(1.74, 0.92), Vector2(1.52, 0.82), 0.64, -0.05)
	MidPolyKit.beveled_box(st_td, Vector3(0.0, 0.44, 1.82), Vector3(1.48, 0.42, 0.36), 0.025)
	# Heavy cylindrical armored gun mantlet + coaxial MG sleeve
	MidPolyKit.cylinder_ringed(st_ts, Vector3(-0.56, 0.44, -1.20), Vector3.RIGHT, 0.31, 0.31, 1.12, 16, 1)
	MidPolyKit.beveled_box(st_ts, Vector3(0.0, 0.44, -1.32), Vector3(0.96, 0.48, 0.26), 0.05)
	MidPolyKit.cylinder_ringed(st_td, Vector3(0.32, 0.44, -1.42), Vector3.FORWARD, 0.030, 0.025, 0.38, 8, 1)
	# Raised armored commander cupola with dark-glass 360 vision blocks + hinged hatch
	MidPolyKit.cylinder_ringed(st_ta, Vector3(-0.44, 0.82, 0.34), Vector3.UP, 0.44, 0.40, 0.26, 14, 1)
	MidPolyKit.cylinder_ringed(st_tg, Vector3(-0.44, 0.91, 0.34), Vector3.UP, 0.43, 0.43, 0.09, 14, 1)
	MidPolyKit.cylinder_ringed(st_ts, Vector3(-0.44, 1.07, 0.34), Vector3.UP, 0.40, 0.34, 0.07, 14, 1)
	# Loader hatch + tall whip radio antenna on turret bustle
	MidPolyKit.beveled_box(st_ts, Vector3(0.42, 0.86, 0.28), Vector3(0.48, 0.08, 0.48), 0.02)
	MidPolyKit.cylinder_ringed(st_td, Vector3(0.68, 0.80, 1.48), Vector3.UP, 0.028, 0.012, 2.05, 6, 2)

	# 4. Long stepped 75mm high-velocity barrel with bore evacuator & slotted muzzle brake!
	var barrel_len: float = 3.55
	var barrel_m: ArrayMesh = MidPolyKit.tank_barrel("gunmetal_dark", barrel_len, 0.115, 0.068, true)

	# 5. 6 Road Wheels per side (12 total!) + Drive Sprockets + Idlers + Return Rollers + Armored Tracks
	var rw_m: ArrayMesh = _get_cached_wheel_mesh("rubber_tread", fac, 0.37, 0.38, 6)
	var sp_m: ArrayMesh = _get_cached_wheel_mesh("gunmetal_dark", "armor_slate", 0.36, 0.40, 8)
	var rr_m: ArrayMesh = _get_cached_wheel_mesh("gunmetal_dark", fac, 0.15, 0.34, 5)
	var wheels: Array[Dictionary] = []
	for side_idx in range(2):
		var sx: float = -1.24 if side_idx == 0 else 1.24
		var tag: String = "L" if side_idx == 0 else "R"
		for wi in range(6):
			var wz: float = lerpf(-2.15, 2.15, float(wi) / 5.0)
			wheels.append({"name": "Wheel_%s_%d" % [tag, wi], "mesh": rw_m, "pos": Vector3(sx, 0.41, wz), "radius": 0.37})
		wheels.append({"name": "Sprocket_%s" % tag, "mesh": sp_m, "pos": Vector3(sx, 0.72, -2.86), "radius": 0.36})
		wheels.append({"name": "Idler_%s" % tag, "mesh": sp_m, "pos": Vector3(sx, 0.68, 2.86), "radius": 0.36})
		for rri in range(3):
			var rz: float = lerpf(-1.55, 1.55, float(rri) / 2.0)
			wheels.append({"name": "ReturnRoller_%s_%d" % [tag, rri], "mesh": rr_m, "pos": Vector3(sx, 0.96, rz), "radius": 0.15})

	var track_l: ArrayMesh = _build_track_mesh(-1.24, 0.37, -2.15, 2.15, -2.86, 0.72, 2.86, 0.68, 0.46)
	var track_r: ArrayMesh = _build_track_mesh(1.24, 0.37, -2.15, 2.15, -2.86, 0.72, 2.86, 0.68, 0.46)

	var crate_slots: Array[Vector3] = [
		Vector3(-0.46, 1.74, 2.48),
		Vector3(0.46, 1.74, 2.48),
	]
	var cols: Array[Dictionary] = []
	_add_col(cols, Vector3(0.0, 0.98, 0.0), Vector3(3.12, 1.66, 6.72), "hull")
	_add_col(cols, Vector3(0.0, 2.10, -0.10), Vector3(2.14, 0.98, 3.05), "turret_col")
	return {
		"hull_mesh": batch_h.commit(),
		"wheels": wheels,
		"wheel_radius": 0.37,
		"track_left_mesh": track_l,
		"track_right_mesh": track_r,
		"turret_pivot": Vector3(0.0, 1.62, -0.20),
		"turret_mesh": batch_t.commit(),
		"barrel_pivot": Vector3(0.0, 0.44, -1.24),
		"barrel_mesh": barrel_m,
		"barrel_length": barrel_len,
		"crate_slots": crate_slots,
		"crate_size": Vector3(0.68, 0.36, 0.46),
		"colliders": cols,
	}


# ------------------------------------------------------------------ 8. Towed 105mm Field Howitzer

static func _build_towed_howitzer_spec(fac: String) -> Dictionary:
	var batch_h := MidPolyKit.SurfaceBatch.new()
	var st_armor: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat(fac))
	var st_dark: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_steel: SurfaceTool = batch_h.get_st(PBRMaterials.get_mat("armor_slate"))

	# Heavy steel artillery axle & lower carriage saddle
	MidPolyKit.cylinder_ringed(st_dark, Vector3(-1.08, 0.56, 0.0), Vector3.RIGHT, 0.10, 0.10, 2.16, 12, 1)
	MidPolyKit.beveled_box(st_armor, Vector3(0.0, 0.68, 0.18), Vector3(0.92, 0.34, 0.98), 0.03)

	# Splayed split-trail legs extending backward to +Z with steel ground recoil spades
	for sx in [-1.0, 1.0]:
		var trail_xf := Transform3D(Basis.from_euler(Vector3(-0.14, sx * 0.34, 0.0)), Vector3(sx * 0.68, 0.42, 1.68))
		MidPolyKit.beveled_box(st_armor, Vector3.ZERO, Vector3(0.22, 0.24, 2.95), 0.025, trail_xf)
		# Heavy ground-anchoring spade blade at rear of each trail leg
		var spade_xf := Transform3D(Basis.from_euler(Vector3(0.45, sx * 0.34, 0.0)), Vector3(sx * 1.18, 0.20, 3.04))
		MidPolyKit.beveled_box(st_steel, Vector3.ZERO, Vector3(0.56, 0.42, 0.18), 0.025, spade_xf)
		# Trail carrying handles
		MidPolyKit.cylinder_ringed(st_dark, Vector3(sx * 1.02, 0.34, 2.68), Vector3(sx, 0.0, 0.0), 0.025, 0.025, 0.26, 8, 1)

	# Traversing upper gun carriage & sloped beveled armored gun shield (on Turret!)
	var batch_t := MidPolyKit.SurfaceBatch.new()
	var st_ta: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat(fac))
	var st_td: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_tb: SurfaceTool = batch_t.get_st(PBRMaterials.get_mat("brass_casing"))

	for sx in [-0.36, 0.36]:
		MidPolyKit.beveled_box(st_ta, Vector3(sx, 0.24, 0.02), Vector3(0.14, 0.56, 0.72), 0.02)
	# Sloped armored gun shield flanking the barrel cutout
	var sh_rot := Basis(Vector3.RIGHT, 0.26)
	for sx in [-0.62, 0.62]:
		MidPolyKit.beveled_box(st_ta, Vector3.ZERO, Vector3(0.76, 1.12, 0.08), 0.015, Transform3D(sh_rot, Vector3(sx, 0.36, -0.32)))
	MidPolyKit.beveled_box(st_ta, Vector3.ZERO, Vector3(0.54, 0.34, 0.08), 0.015, Transform3D(sh_rot, Vector3(0.0, -0.02, -0.22)))
	# Brass panoramic optical dial sight & traverse handwheels
	MidPolyKit.cylinder_ringed(st_tb, Vector3(-0.46, 0.42, 0.22), Vector3.UP, 0.04, 0.035, 0.34, 8, 1)
	MidPolyKit.cylinder_ringed(st_td, Vector3(-0.50, 0.22, 0.24), Vector3.LEFT, 0.14, 0.14, 0.04, 12, 1)
	MidPolyKit.cylinder_ringed(st_td, Vector3(0.50, 0.22, 0.24), Vector3.RIGHT, 0.14, 0.14, 0.04, 12, 1)

	# 105mm elevating barrel + breech block + twin recoil recuperator cylinders (on Barrel!)
	var barrel_len: float = 3.10
	var barrel_m: ArrayMesh = MidPolyKit.tank_barrel("gunmetal_dark", barrel_len, 0.128, 0.086, true)

	var wheel_m: ArrayMesh = _get_cached_wheel_mesh("rubber_tread", fac, 0.56, 0.22, 8)
	var wheels: Array[Dictionary] = [
		{"name": "Wheel_L", "mesh": wheel_m, "pos": Vector3(-1.02, 0.56, 0.0), "radius": 0.56},
		{"name": "Wheel_R", "mesh": wheel_m, "pos": Vector3(1.02, 0.56, 0.0), "radius": 0.56},
	]
	var crate_slots: Array[Vector3] = [
		Vector3(-0.85, 0.0, 1.35),
		Vector3(0.85, 0.0, 1.35),
	]
	var cols: Array[Dictionary] = []
	_add_col(cols, Vector3(0.0, 0.85, 0.85), Vector3(2.24, 1.70, 3.85), "carriage")
	return {
		"hull_mesh": batch_h.commit(),
		"wheels": wheels,
		"wheel_radius": 0.56,
		"turret_pivot": Vector3(0.0, 0.82, 0.0),
		"turret_mesh": batch_t.commit(),
		"barrel_pivot": Vector3(0.0, 0.24, 0.18),
		"barrel_mesh": barrel_m,
		"barrel_length": barrel_len,
		"crate_slots": crate_slots,
		"crate_size": Vector3(0.76, 0.42, 0.48),
		"colliders": cols,
	}


# ------------------------------------------------------------------ armored track belt builder

static func _build_track_mesh(
	x_center: float,
	wheel_r: float,
	z_bot_front: float,
	z_bot_rear: float,
	z_sprocket: float,
	y_sprocket: float,
	z_idler: float,
	y_idler: float,
	track_w: float
) -> ArrayMesh:
	var batch := MidPolyKit.SurfaceBatch.new()
	var st_track: SurfaceTool = batch.get_st(PBRMaterials.get_mat("rubber_tread"))
	var st_shoe: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))

	var t_thick: float = 0.075
	var top_y: float = maxf(y_sprocket, y_idler) + wheel_r * 0.94
	var bot_y: float = t_thick * 0.5

	# 1. Bottom ground-contact track run + physical grouser cleats
	var bot_len: float = absf(z_bot_rear - z_bot_front) + wheel_r * 0.8
	var bot_mid_z: float = (z_bot_front + z_bot_rear) * 0.5
	MidPolyKit.beveled_box(st_track, Vector3(x_center, bot_y, bot_mid_z), Vector3(track_w, t_thick, bot_len), 0.015)

	# 2. Top return track run
	var top_len: float = absf(z_idler - z_sprocket) + wheel_r * 0.4
	var top_mid_z: float = (z_sprocket + z_idler) * 0.5
	MidPolyKit.beveled_box(st_track, Vector3(x_center, top_y, top_mid_z), Vector3(track_w, t_thick, top_len), 0.015)

	# 3. Front inclined track run from front road wheel up to drive sprocket
	var p_bf := Vector3(x_center, bot_y + 0.02, z_bot_front - wheel_r * 0.32)
	var p_sf := Vector3(x_center, y_sprocket - wheel_r * 0.22, z_sprocket - wheel_r * 0.96)
	_emit_track_segment(st_track, p_bf, p_sf, track_w, t_thick)
	# Front upper wrap around drive sprocket
	var p_st := Vector3(x_center, top_y, z_sprocket - wheel_r * 0.15)
	_emit_track_segment(st_track, p_sf, p_st, track_w, t_thick)

	# 4. Rear inclined track run from rear road wheel up to rear idler
	var p_br := Vector3(x_center, bot_y + 0.02, z_bot_rear + wheel_r * 0.32)
	var p_sr := Vector3(x_center, y_idler - wheel_r * 0.22, z_idler + wheel_r * 0.96)
	_emit_track_segment(st_track, p_br, p_sr, track_w, t_thick)
	# Rear upper wrap around idler
	var p_rt := Vector3(x_center, top_y, z_idler + wheel_r * 0.15)
	_emit_track_segment(st_track, p_sr, p_rt, track_w, t_thick)

	# 5. Raised steel track grouser shoes along top & bottom runs
	var shoe_cnt: int = maxi(8, int(top_len / 0.26))
	for si in range(shoe_cnt):
		var sz: float = lerpf(z_sprocket, z_idler, float(si) / float(maxi(1, shoe_cnt - 1)))
		MidPolyKit.beveled_box(st_shoe, Vector3(x_center, top_y + t_thick * 0.55, sz), Vector3(track_w * 0.94, 0.032, 0.075), 0.006)
	var bot_shoes: int = maxi(6, int(bot_len / 0.28))
	for bi in range(bot_shoes):
		var bz: float = lerpf(z_bot_front, z_bot_rear, float(bi) / float(maxi(1, bot_shoes - 1)))
		MidPolyKit.beveled_box(st_shoe, Vector3(x_center, 0.022, bz), Vector3(track_w * 0.96, 0.028, 0.075), 0.006)

	return batch.commit()


static func _emit_track_segment(st: SurfaceTool, a: Vector3, b: Vector3, width: float, thick: float) -> void:
	var diff: Vector3 = b - a
	var seg_len: float = diff.length()
	if seg_len < 0.04:
		return
	var mid: Vector3 = (a + b) * 0.5
	var pitch: float = atan2(diff.y, -diff.z)
	var xf := Transform3D(Basis(Vector3.RIGHT, pitch), mid)
	MidPolyKit.beveled_box(st, Vector3.ZERO, Vector3(width, thick, seg_len + thick * 0.4), 0.014, xf)


# ------------------------------------------------------------------ cached part helpers & geometry utils

static func _get_cached_wheel_mesh(tire_mat: String, rim_mat: String, radius: float, width: float, spokes: int) -> ArrayMesh:
	var key: String = "%s|%s|%.3f|%.3f|%d" % [tire_mat, rim_mat, radius, width, spokes]
	if not _wheel_mesh_cache.has(key):
		_wheel_mesh_cache[key] = MidPolyKit.wheel_assembly(tire_mat, rim_mat, radius, width, spokes)
	return _wheel_mesh_cache[key] as ArrayMesh


static func _get_cached_crate_mesh(size: Vector3) -> ArrayMesh:
	var key: String = "%.2f|%.2f|%.2f" % [size.x, size.y, size.z]
	if not _crate_mesh_cache.has(key):
		_crate_mesh_cache[key] = MidPolyKit.crate_mesh(size, "crate_wood")
	return _crate_mesh_cache[key] as ArrayMesh


static func _add_col(cols: Array[Dictionary], center: Vector3, size: Vector3, tag: String) -> void:
	cols.append({
		"center": center,
		"size": size,
		"rotation": Vector3.ZERO,
		"tag": tag,
	})


static func _copy_colliders(raw: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if raw is Array:
		for item in (raw as Array):
			if item is Dictionary:
				out.append((item as Dictionary).duplicate(true))
	return out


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


## Watertight sloped armor prism/frustum for glacis hulls and chamfered turrets.
static func _emit_sloped_prism(
	st: SurfaceTool,
	base_center: Vector3,
	bottom_xz: Vector2,
	top_xz: Vector2,
	height: float,
	top_offset_z: float = 0.0,
	xform: Transform3D = Transform3D.IDENTITY,
	uv_scale: float = 0.65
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

	_emit_quad_safe(st, b0, b1, b2, b3, Vector3.DOWN, c_xf, uv_scale)
	_emit_quad_safe(st, t0, t3, t2, t1, Vector3.UP, c_xf, uv_scale)
	_emit_quad_safe(st, b0, t0, t1, b1, Vector3.FORWARD, c_xf, uv_scale)
	_emit_quad_safe(st, b2, t2, t3, b3, Vector3.BACK, c_xf, uv_scale)
	_emit_quad_safe(st, b3, t3, t0, b0, Vector3.LEFT, c_xf, uv_scale)
	_emit_quad_safe(st, b1, t1, t2, b2, Vector3.RIGHT, c_xf, uv_scale)
