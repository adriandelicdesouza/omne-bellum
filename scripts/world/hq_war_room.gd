class_name HQWarRoom
extends Node3D
## Walkable Mid-Poly Physical HQ Command Bunker / War Room (D2, A1, D14).
## Builds a 12 m x 10 m x 3.4 m reinforced concrete and timber command bunker on
## the active hex terrain using MidPolyKit and PBRMaterials, featuring:
## - 4 enterable walls via MidPolyKit.enterable_wall_segment (East Yard Doorway
##   with exterior sandbag chicane blast wall, North/South tinted dark_glass
##   armored observation slits, solid West rear wall with mounted boards)
## - Reinforced slab floor, beveled interior timber ceiling joists, heavy concrete
##   blast roof slab, sandbagged roof parapet, and braced roof comms antenna mast
## - 6 mid-poly interactive StaticBody3D stations tagged via metadata
##   (station_id, station_label, target_mode) to keep scripts/world/ boundary-clean
## - Warm tungsten OmniLight3D fixtures dimmed safely in headless mode.

const BUNKER_WIDTH_X: float = 12.0   # East-West outer span: x in [-6.0, +6.0]
const BUNKER_DEPTH_Z: float = 10.0   # North-South outer span: z in [-5.0, +5.0]
const BUNKER_HEIGHT_Y: float = 3.4   # Interior clear ceiling height above y = 0.0
const WALL_THICKNESS: float = 0.44
const ROOF_THICKNESS: float = 0.48
const FLOOR_THICKNESS: float = 0.36

const HALF_X: float = BUNKER_WIDTH_X * 0.5
const HALF_Z: float = BUNKER_DEPTH_Z * 0.5
const INTERIOR_HALF_X: float = HALF_X - WALL_THICKNESS * 0.5 # 5.78 m (doorway centerline)
const INTERIOR_HALF_Z: float = HALF_Z - WALL_THICKNESS * 0.5 # 4.78 m (wall centerline)
const INTERIOR_MIN_Y: float = -0.25 # Tolerates feet flush at y = 0.0, excludes underground

const SPAWN_LOCAL: Vector3 = Vector3(2.8, 0.0, 0.0)
const YARD_EXIT_LOCAL: Vector3 = Vector3(7.0, 0.0, 0.0)
const CHICANE_X: float = 8.2

const TEX_SIZE: int = 256
const HEADLESS_LIGHT_SCALE: float = 0.25

static var _hex_map_mat: StandardMaterial3D = null
static var _ledger_mat: StandardMaterial3D = null
static var _bulb_warm_mat: StandardMaterial3D = null
static var _bulb_amber_mat: StandardMaterial3D = null
static var _bulb_beacon_mat: StandardMaterial3D = null
static var _ember_mat: StandardMaterial3D = null
static var _obs_glass_mat: StandardMaterial3D = null

var _built: bool = false
var _station_records: Array[Dictionary] = []
var _lights: Array[OmniLight3D] = []
var _light_base_energies: Array[float] = []
var _flicker_time: float = 0.0


func _ready() -> void:
	_ensure_built()
	if _is_headless():
		set_process(false)


func _process(delta: float) -> void:
	if _lights.is_empty():
		return
	# Subtle warm generator-fed tungsten hum (visual ambiance only; unscaled UI/ambient delta)
	_flicker_time += delta
	for i in range(_lights.size()):
		var light: OmniLight3D = _lights[i]
		if light == null or not is_instance_valid(light):
			continue
		var base_e: float = _light_base_energies[i]
		var wave: float = 1.0 + 0.022 * sin(_flicker_time * 5.7 + float(i) * 1.9) + 0.012 * sin(_flicker_time * 13.1 + float(i) * 3.1)
		light.light_energy = base_e * wave


# ------------------------------------------------------------------ public API

static func clear_cache() -> void:
	_hex_map_mat = null
	_ledger_mat = null
	_bulb_warm_mat = null
	_bulb_amber_mat = null
	_bulb_beacon_mat = null
	_ember_mat = null
	_obs_glass_mat = null


## Rebuilds all bunker architecture, exterior fieldworks, stations, and lights.
func rebuild() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_station_records.clear()
	_lights.clear()
	_light_base_energies.clear()
	_built = false
	_ensure_built()


## Exact local AABB check used to toggle AudioAcoustics interior dugout occlusion (D14).
func is_point_inside(world_pos: Vector3) -> bool:
	var local: Vector3 = _world_to_local_safe(world_pos)
	return (
		absf(local.x) <= INTERIOR_HALF_X
		and absf(local.z) <= INTERIOR_HALF_Z
		and local.y >= INTERIOR_MIN_Y
		and local.y <= BUNKER_HEIGHT_Y
	)


## Safe interior Commander spawn point clear of all furniture and walls.
func get_spawn_pos_world() -> Vector3:
	return _local_to_world_safe(SPAWN_LOCAL)


## Safe exterior yard point directly outside the East doorway and clear of the chicane wall.
func get_yard_exit_world() -> Vector3:
	return _local_to_world_safe(YARD_EXIT_LOCAL)


## Local-space interior occlusion AABB matching is_point_inside().
func get_interior_aabb_local() -> AABB:
	return AABB(
		Vector3(-INTERIOR_HALF_X, INTERIOR_MIN_Y, -INTERIOR_HALF_Z),
		Vector3(INTERIOR_HALF_X * 2.0, BUNKER_HEIGHT_Y - INTERIOR_MIN_Y, INTERIOR_HALF_Z * 2.0)
	)


## Returns all 6 interactive physical stations with live world positions and StaticBody3D refs.
func get_stations() -> Array[Dictionary]:
	_ensure_built()
	var out: Array[Dictionary] = []
	for rec in _station_records:
		var node: StaticBody3D = rec["node"] as StaticBody3D
		var local_pos: Vector3 = rec["local_pos"] as Vector3
		out.append({
			"station_id": String(rec["station_id"]),
			"station_label": String(rec["station_label"]),
			"target_mode": rec["target_mode"],
			"node": node,
			"world_pos": _local_to_world_safe(local_pos),
		})
	return out


## Looks up a single station descriptor by its station_id (returns empty Dictionary if missing).
func get_station_by_id(station_id: String) -> Dictionary:
	for st in get_stations():
		if String(st["station_id"]) == station_id:
			return st
	return {}


# ------------------------------------------------------------------ construction orchestrator

func _ensure_built() -> void:
	if _built:
		return
	_built = true

	var shell_colliders: Array[Dictionary] = []
	_build_bunker_shell(shell_colliders)
	_build_roof_and_antenna(shell_colliders)
	_build_exterior_chicane(shell_colliders)
	_build_interior_details(shell_colliders)
	MidPolyKit.attach_colliders(self, shell_colliders, 1)

	_build_station_map_table()
	_build_station_radio_desk()
	_build_station_logistics_board()
	_build_station_armory()
	_build_station_personnel_desk()
	_build_station_bunk()

	_build_lighting()


# ------------------------------------------------------------------ architecture shell

func _build_bunker_shell(colliders: Array[Dictionary]) -> void:
	var shell_root := Node3D.new()
	shell_root.name = "BunkerShell"
	add_child(shell_root)

	var batch := MidPolyKit.SurfaceBatch.new()
	var st_floor: SurfaceTool = batch.get_st(PBRMaterials.get_mat("concrete_weathered"))
	var st_conc: SurfaceTool = batch.get_st(PBRMaterials.get_mat("concrete_reinforced"))
	var st_timber: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_steel: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_glass: SurfaceTool = batch.get_st(_get_obs_glass_material())

	# 1. Reinforced concrete floor slab (top flush at y = 0.0) + deep terrain skirt + East entry apron
	MidPolyKit.beveled_box(st_floor, Vector3(0.0, -FLOOR_THICKNESS * 0.5, 0.0), Vector3(BUNKER_WIDTH_X + 0.56, FLOOR_THICKNESS, BUNKER_DEPTH_Z + 0.56), 0.04)
	MidPolyKit.beveled_box(st_conc, Vector3(0.0, -FLOOR_THICKNESS - 0.42, 0.0), Vector3(BUNKER_WIDTH_X + 0.44, 0.84, BUNKER_DEPTH_Z + 0.44), 0.05)
	_append_col(colliders, Transform3D.IDENTITY, Vector3(0.0, -FLOOR_THICKNESS * 0.5, 0.0), Vector3(BUNKER_WIDTH_X + 0.56, FLOOR_THICKNESS, BUNKER_DEPTH_Z + 0.56), Vector3.ZERO, "floor_slab")

	# Exterior East entry apron extending through the sandbag chicane vestibule
	MidPolyKit.beveled_box(st_floor, Vector3(7.45, -FLOOR_THICKNESS * 0.5 - 0.004, 0.0), Vector3(2.95, FLOOR_THICKNESS, 4.90), 0.03)
	MidPolyKit.beveled_box(st_conc, Vector3(7.45, -FLOOR_THICKNESS - 0.42, 0.0), Vector3(2.85, 0.84, 4.80), 0.04)
	_append_col(colliders, Transform3D.IDENTITY, Vector3(7.45, -FLOOR_THICKNESS * 0.5, 0.0), Vector3(2.95, FLOOR_THICKNESS, 4.90), Vector3.ZERO, "east_entry_apron")

	# Flush interior concrete expansion seams & steel doorway mud-scraper grate (non-blocking visual)
	MidPolyKit.beveled_box(st_gun, Vector3(4.92, 0.008, 0.0), Vector3(0.74, 0.016, 1.32), 0.004)
	for gi in range(5):
		var gz: float = lerpf(-0.52, 0.52, float(gi) / 4.0)
		MidPolyKit.beveled_box(st_steel, Vector3(4.92, 0.015, gz), Vector3(0.68, 0.008, 0.04), 0.002)

	# 2. Four enterable walls via MidPolyKit.enterable_wall_segment
	var side_span: float = BUNKER_DEPTH_Z - WALL_THICKNESS * 2.0 # 9.12 m inside North/South walls
	var wall_specs: Array[Dictionary] = [
		{
			"name": "Wall_North_ObsSlit",
			"len": BUNKER_WIDTH_X,
			"open": "firing_slit",
			"xf": Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -HALF_Z + WALL_THICKNESS * 0.5)),
		},
		{
			"name": "Wall_South_ObsSlit",
			"len": BUNKER_WIDTH_X,
			"open": "firing_slit",
			"xf": Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, HALF_Z - WALL_THICKNESS * 0.5)),
		},
		{
			"name": "Wall_East_YardDoorway",
			"len": side_span,
			"open": "doorway",
			"xf": Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(HALF_X - WALL_THICKNESS * 0.5, 0.0, 0.0)),
		},
		{
			"name": "Wall_West_SolidRear",
			"len": side_span,
			"open": "solid",
			"xf": Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-HALF_X + WALL_THICKNESS * 0.5, 0.0, 0.0)),
		},
	]
	for ws in wall_specs:
		var seg: Dictionary = MidPolyKit.enterable_wall_segment(
			float(ws["len"]),
			BUNKER_HEIGHT_Y,
			WALL_THICKNESS,
			String(ws["open"]),
			"concrete_reinforced"
		)
		var wall_xf: Transform3D = ws["xf"] as Transform3D
		var mi := MeshInstance3D.new()
		mi.name = String(ws["name"])
		mi.mesh = seg["mesh"] as ArrayMesh
		mi.transform = wall_xf
		shell_root.add_child(mi)
		_append_transformed_colliders(colliders, seg["colliders"] as Array, wall_xf)

	# 3. Recessed armored observation slit frames & tinted dark_glass panes (North & South)
	# Matches enterable_wall_segment("firing_slit") opening: x in [-2.64, +2.64], y in [1.22, 1.58]
	var slit_w: float = BUNKER_WIDTH_X * 0.44 # 5.28 m
	var slit_y_mid: float = 1.40
	var slit_h: float = 0.36
	for sz in [-1.0, 1.0]:
		var wz: float = sz * (HALF_Z - WALL_THICKNESS * 0.5)
		# Armored top/bottom & side casement framing
		MidPolyKit.beveled_box(st_gun, Vector3(0.0, slit_y_mid + slit_h * 0.5 - 0.018, wz), Vector3(slit_w, 0.036, 0.14), 0.006)
		MidPolyKit.beveled_box(st_gun, Vector3(0.0, slit_y_mid - slit_h * 0.5 + 0.018, wz), Vector3(slit_w, 0.036, 0.14), 0.006)
		for mx in [-slit_w * 0.5 + 0.03, -1.32, 0.0, 1.32, slit_w * 0.5 - 0.03]:
			MidPolyKit.beveled_box(st_gun, Vector3(mx, slit_y_mid, wz), Vector3(0.065, slit_h, 0.15), 0.008)
		# Tinted transparent armored glass pane recessed inside the mullions
		MidPolyKit.beveled_box(st_glass, Vector3(0.0, slit_y_mid, wz), Vector3(slit_w - 0.08, slit_h - 0.06, 0.026), 0.003)

	# 4. Exterior chamfered concrete corner buttress piers & East blast hood canopy
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			MidPolyKit.beveled_box(
				st_floor,
				Vector3(sx * (HALF_X + 0.04), BUNKER_HEIGHT_Y * 0.5, sz * (HALF_Z + 0.04)),
				Vector3(0.56, BUNKER_HEIGHT_Y + 0.08, 0.56),
				0.075
			)
			# Interior corner structural timber columns
			MidPolyKit.beveled_box(
				st_timber,
				Vector3(sx * (HALF_X - WALL_THICKNESS - 0.12), BUNKER_HEIGHT_Y * 0.5, sz * (HALF_Z - WALL_THICKNESS - 0.12)),
				Vector3(0.24, BUNKER_HEIGHT_Y - 0.04, 0.24),
				0.024
			)

	# Exterior East doorway reinforced rain/splinter canopy hood (above y = 2.45, clear of doorway)
	MidPolyKit.beveled_box(st_conc, Vector3(HALF_X + 0.58, 2.66, 0.0), Vector3(1.24, 0.26, 2.38), 0.035)
	for sz in [-1.0, 1.0]:
		var corbel_xf := Transform3D(Basis(Vector3.BACK, -0.45), Vector3(HALF_X + 0.36, 2.36, sz * 1.02))
		MidPolyKit.beveled_box(st_conc, Vector3.ZERO, Vector3(0.76, 0.22, 0.22), 0.025, corbel_xf)
	_append_col(colliders, Transform3D.IDENTITY, Vector3(HALF_X + 0.58, 2.66, 0.0), Vector3(1.24, 0.26, 2.38), Vector3.ZERO, "door_hood")

	# Swung-open armored steel blast door leaf folded outside North jamb (leaves doorway 100% open!)
	var door_leaf_xf := Transform3D(Basis(Vector3.UP, -0.34), Vector3(HALF_X + 0.36, 1.10, -1.26))
	MidPolyKit.beveled_box(st_steel, Vector3.ZERO, Vector3(0.11, 2.16, 1.24), 0.016, door_leaf_xf)
	MidPolyKit.beveled_box(st_gun, Vector3(0.065, 0.58, 0.0), Vector3(0.04, 0.10, 1.14), 0.008, door_leaf_xf)
	MidPolyKit.beveled_box(st_gun, Vector3(0.065, -0.58, 0.0), Vector3(0.04, 0.10, 1.14), 0.008, door_leaf_xf)
	# Steel bulkhead locking dog-wheel on blast door
	var wheel_base: Vector3 = door_leaf_xf * Vector3(0.07, 0.0, -0.22)
	var wheel_ax: Vector3 = (door_leaf_xf.basis * Vector3.RIGHT).normalized()
	MidPolyKit.cylinder_ringed(st_gun, wheel_base, wheel_ax, 0.14, 0.14, 0.06, 12, 1)
	_append_col(colliders, door_leaf_xf, Vector3.ZERO, Vector3(0.14, 2.16, 1.26), Vector3.ZERO, "open_blast_door")

	# 5. Beveled interior timber ceiling joists, longitudinal girders, and iron hanger stirrups
	var inner_span_z: float = BUNKER_DEPTH_Z - WALL_THICKNESS * 2.0
	var inner_span_x: float = BUNKER_WIDTH_X - WALL_THICKNESS * 2.0
	for jx in [-4.5, -2.7, -0.9, 0.9, 2.7, 4.5]:
		MidPolyKit.beveled_box(st_timber, Vector3(jx, BUNKER_HEIGHT_Y - 0.14, 0.0), Vector3(0.22, 0.28, inner_span_z + 0.04), 0.022)
		# Bolted steel joist hanger brackets at North & South walls
		for sz in [-1.0, 1.0]:
			var hz: float = sz * (HALF_Z - WALL_THICKNESS - 0.12)
			MidPolyKit.beveled_box(st_gun, Vector3(jx, BUNKER_HEIGHT_Y - 0.16, hz), Vector3(0.28, 0.32, 0.18), 0.012)
			# Angled timber knee brace into concrete wall
			var brace_xf := Transform3D(Basis(Vector3.RIGHT, sz * 0.78), Vector3(jx, BUNKER_HEIGHT_Y - 0.42, sz * (HALF_Z - WALL_THICKNESS - 0.28)))
			MidPolyKit.beveled_box(st_timber, Vector3.ZERO, Vector3(0.16, 0.62, 0.14), 0.016, brace_xf)

	# Longitudinal East-West timber ceiling girders beneath cross-joists (clear headroom = 2.98 m)
	for gz in [-2.25, 2.25]:
		MidPolyKit.beveled_box(st_timber, Vector3(0.0, BUNKER_HEIGHT_Y - 0.32, gz), Vector3(inner_span_x + 0.04, 0.20, 0.22), 0.020)
		for sx in [-1.0, 1.0]:
			MidPolyKit.beveled_box(st_gun, Vector3(sx * (HALF_X - WALL_THICKNESS - 0.12), BUNKER_HEIGHT_Y - 0.32, gz), Vector3(0.18, 0.26, 0.28), 0.012)

	var shell_mesh := MeshInstance3D.new()
	shell_mesh.name = "ShellStructure"
	shell_mesh.mesh = batch.commit()
	shell_root.add_child(shell_mesh)


func _build_roof_and_antenna(colliders: Array[Dictionary]) -> void:
	var roof_root := Node3D.new()
	roof_root.name = "RoofAndComms"
	add_child(roof_root)

	var batch := MidPolyKit.SurfaceBatch.new()
	var st_roof: SurfaceTool = batch.get_st(PBRMaterials.get_mat("concrete_reinforced"))
	var st_trim: SurfaceTool = batch.get_st(PBRMaterials.get_mat("concrete_weathered"))
	var st_steel: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))
	var st_beacon: SurfaceTool = batch.get_st(_get_beacon_material())

	# Heavy overhanging reinforced concrete roof blast slab (y = 3.40..3.88)
	var roof_w: float = BUNKER_WIDTH_X + 0.80
	var roof_d: float = BUNKER_DEPTH_Z + 0.80
	var roof_mid_y: float = BUNKER_HEIGHT_Y + ROOF_THICKNESS * 0.5
	var roof_top_y: float = BUNKER_HEIGHT_Y + ROOF_THICKNESS
	MidPolyKit.beveled_box(st_roof, Vector3(0.0, roof_mid_y, 0.0), Vector3(roof_w, ROOF_THICKNESS, roof_d), 0.085)
	# Perimeter roof concrete curb lip under the sandbag parapet
	for sz in [-1.0, 1.0]:
		MidPolyKit.beveled_box(st_trim, Vector3(0.0, roof_top_y + 0.09, sz * (HALF_Z + 0.14)), Vector3(roof_w - 0.16, 0.18, 0.34), 0.03)
	for sx in [-1.0, 1.0]:
		MidPolyKit.beveled_box(st_trim, Vector3(sx * (HALF_X + 0.14), roof_top_y + 0.09, 0.0), Vector3(0.34, 0.18, roof_d - 0.72), 0.03)
	_append_col(colliders, Transform3D.IDENTITY, Vector3(0.0, roof_mid_y, 0.0), Vector3(roof_w, ROOF_THICKNESS, roof_d), Vector3.ZERO, "roof_slab")

	# Armored roof hatch & twin bunker ventilation mushroom cowls
	MidPolyKit.beveled_box(st_steel, Vector3(2.85, roof_top_y + 0.14, -1.65), Vector3(1.18, 0.28, 1.18), 0.03)
	MidPolyKit.beveled_box(st_gun, Vector3(2.85, roof_top_y + 0.29, -1.65), Vector3(0.86, 0.06, 0.86), 0.012)
	for vz in [-1.85, 1.85]:
		MidPolyKit.cylinder_ringed(st_gun, Vector3(-1.85, roof_top_y, vz), Vector3.UP, 0.18, 0.15, 0.48, 12, 1)
		MidPolyKit.cylinder_ringed(st_steel, Vector3(-1.85, roof_top_y + 0.44, vz), Vector3.UP, 0.32, 0.08, 0.16, 12, 1)

	# Tall braced HQ Comms Antenna Mast on NW roof deck (-4.3, roof_top_y, -3.2)
	var mast_base := Vector3(-4.30, roof_top_y, -3.20)
	var mast_h: float = 5.40
	MidPolyKit.beveled_box(st_steel, mast_base + Vector3(0.0, 0.08, 0.0), Vector3(0.88, 0.16, 0.88), 0.025)
	MidPolyKit.cylinder_ringed(st_gun, mast_base + Vector3(0.0, 0.16, 0.0), Vector3.UP, 0.095, 0.034, mast_h, 12, 4)
	# Tripod structural bracing struts anchored to concrete pads
	for si in range(3):
		var ang: float = TAU * float(si) / 3.0 + 0.4
		var foot := mast_base + Vector3(cos(ang) * 1.05, 0.06, sin(ang) * 1.05)
		var join := mast_base + Vector3(0.0, 2.05, 0.0)
		var strut_vec: Vector3 = join - foot
		MidPolyKit.cylinder_ringed(st_gun, foot, strut_vec.normalized(), 0.032, 0.026, strut_vec.length(), 8, 1)
		MidPolyKit.beveled_box(st_trim, foot, Vector3(0.28, 0.12, 0.28), 0.02)
	# Crossed VHF dipole yardarms + brass insulators + directional sector dish facing East (+X)
	MidPolyKit.beveled_box(st_gun, mast_base + Vector3(0.0, 3.65, 0.0), Vector3(2.25, 0.06, 0.06), 0.01)
	MidPolyKit.beveled_box(st_gun, mast_base + Vector3(0.0, 4.45, 0.0), Vector3(0.06, 0.06, 1.75), 0.01)
	for ix in [-0.95, 0.95]:
		MidPolyKit.cylinder_ringed(st_brass, mast_base + Vector3(ix, 3.55, 0.0), Vector3.UP, 0.038, 0.038, 0.22, 8, 1)
	MidPolyKit.cylinder_ringed(st_steel, mast_base + Vector3(0.18, 2.65, 0.0), Vector3.RIGHT, 0.52, 0.16, 0.26, 14, 1)
	MidPolyKit.cylinder_ringed(st_brass, mast_base + Vector3(0.42, 2.65, 0.0), Vector3.RIGHT, 0.06, 0.04, 0.16, 8, 1)
	# Red aviation warning beacon cap atop mast
	MidPolyKit.cylinder_ringed(st_beacon, mast_base + Vector3(0.0, mast_h + 0.14, 0.0), Vector3.UP, 0.065, 0.045, 0.14, 10, 1)

	# Secondary SW tactical whip aerial + coax feeder junction
	var whip_base := Vector3(-4.40, roof_top_y, 3.15)
	MidPolyKit.beveled_box(st_steel, whip_base + Vector3(0.0, 0.10, 0.0), Vector3(0.42, 0.20, 0.42), 0.02)
	MidPolyKit.cylinder_ringed(st_gun, whip_base + Vector3(0.0, 0.20, 0.0), Vector3.UP, 0.036, 0.012, 3.35, 8, 3)

	var roof_mi := MeshInstance3D.new()
	roof_mi.name = "RoofSlabAndMast"
	roof_mi.mesh = batch.commit()
	roof_root.add_child(roof_mi)

	# Exterior sandbagged roof parapet (all 4 perimeter edges resting on roof_top_y)
	var parapet_h: float = 0.78
	var sb_long: ArrayMesh = MidPolyKit.sandbag_course(BUNKER_WIDTH_X - 0.30, 3, parapet_h)
	var sb_short: ArrayMesh = MidPolyKit.sandbag_course(BUNKER_DEPTH_Z - 0.75, 3, parapet_h)
	var parapet_specs: Array[Dictionary] = [
		{"name": "RoofSandbag_North", "mesh": sb_long, "xf": Transform3D(Basis.IDENTITY, Vector3(0.0, roof_top_y, -HALF_Z + 0.12)), "size": Vector3(BUNKER_WIDTH_X - 0.2, parapet_h, 0.46)},
		{"name": "RoofSandbag_South", "mesh": sb_long, "xf": Transform3D(Basis.IDENTITY, Vector3(0.0, roof_top_y, HALF_Z - 0.12)), "size": Vector3(BUNKER_WIDTH_X - 0.2, parapet_h, 0.46)},
		{"name": "RoofSandbag_West", "mesh": sb_short, "xf": Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-HALF_X + 0.12, roof_top_y, 0.0)), "size": Vector3(BUNKER_DEPTH_Z - 0.7, parapet_h, 0.46)},
		{"name": "RoofSandbag_East", "mesh": sb_short, "xf": Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(HALF_X - 0.12, roof_top_y, 0.0)), "size": Vector3(BUNKER_DEPTH_Z - 0.7, parapet_h, 0.46)},
	]
	for ps in parapet_specs:
		var pmi := MeshInstance3D.new()
		pmi.name = String(ps["name"])
		pmi.mesh = ps["mesh"] as ArrayMesh
		var pxf: Transform3D = ps["xf"] as Transform3D
		pmi.transform = pxf
		roof_root.add_child(pmi)
		var psize: Vector3 = ps["size"] as Vector3
		_append_col(colliders, pxf, Vector3(0.0, parapet_h * 0.5, 0.0), psize, Vector3.ZERO, String(ps["name"]))


func _build_exterior_chicane(colliders: Array[Dictionary]) -> void:
	var ext_root := Node3D.new()
	ext_root.name = "ExteriorChicane"
	add_child(ext_root)

	# Main exterior sandbag chicane blast wall at x = +8.2 shielding the East Yard Doorway
	# Spans z in [-2.10, +2.10], leaving wide North/South egress lanes onto the live voxel terrain
	var chicane_len: float = 4.20
	var chicane_h: float = 1.56
	var chicane_xf := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(CHICANE_X, 0.0, 0.0))
	var chicane_mi := MeshInstance3D.new()
	chicane_mi.name = "SandbagChicaneBlastWall"
	chicane_mi.mesh = MidPolyKit.sandbag_course(chicane_len, 5, chicane_h)
	chicane_mi.transform = chicane_xf
	ext_root.add_child(chicane_mi)
	_append_col(colliders, Transform3D.IDENTITY, Vector3(CHICANE_X, chicane_h * 0.5, 0.0), Vector3(0.52, chicane_h, chicane_len + 0.08), Vector3.ZERO, "chicane_blast_wall")

	# Timber & corrugated-iron revetment posts bracing the inner face of the chicane wall
	var batch := MidPolyKit.SurfaceBatch.new()
	var st_timber: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_iron: SurfaceTool = batch.get_st(PBRMaterials.get_mat("corrugated_iron"))
	MidPolyKit.beveled_box(st_iron, Vector3(CHICANE_X - 0.24, chicane_h * 0.48, 0.0), Vector3(0.05, chicane_h * 0.92, chicane_len - 0.25), 0.008)
	for pz in [-1.85, -0.92, 0.0, 0.92, 1.85]:
		MidPolyKit.cylinder_ringed(st_timber, Vector3(CHICANE_X - 0.30, 0.0, pz), Vector3.UP, 0.065, 0.055, chicane_h + 0.08, 8, 1)
	var revet_mi := MeshInstance3D.new()
	revet_mi.name = "ChicaneRevetment"
	revet_mi.mesh = batch.commit()
	ext_root.add_child(revet_mi)

	# Flanking exterior sandbag wing skirts along East face (clear of doorway & open blast door!)
	var wing_mesh: ArrayMesh = MidPolyKit.sandbag_course(2.25, 4, 1.15)
	for sz in [-1.0, 1.0]:
		var wing_pos := Vector3(HALF_X + 0.32, 0.0, sz * 3.55)
		var wing_xf := Transform3D(Basis(Vector3.UP, PI * 0.5), wing_pos)
		var wmi := MeshInstance3D.new()
		wmi.name = "EastWingSandbags_%s" % ("N" if sz < 0.0 else "S")
		wmi.mesh = wing_mesh
		wmi.transform = wing_xf
		ext_root.add_child(wmi)
		_append_col(colliders, Transform3D.IDENTITY, wing_pos + Vector3(0.0, 0.58, 0.0), Vector3(0.48, 1.16, 2.30), Vector3.ZERO, "east_wing_sandbags")


func _build_interior_details(colliders: Array[Dictionary]) -> void:
	var det_root := Node3D.new()
	det_root.name = "InteriorDetails"
	add_child(det_root)

	var batch := MidPolyKit.SurfaceBatch.new()
	var st_wood: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_steel: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))
	var st_olive: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_olive"))
	var st_ember: SurfaceTool = batch.get_st(_get_ember_material())

	# 1. Wall-mounted Tactical Theatre Map Board on NW West wall (x = -5.50, z = -2.45)
	var wall_board_x: float = -HALF_X + WALL_THICKNESS + 0.06 # -5.50
	MidPolyKit.beveled_box(st_wood, Vector3(wall_board_x, 1.88, -2.45), Vector3(0.07, 1.38, 2.24), 0.015)
	MidPolyKit.beveled_box(st_brass, Vector3(wall_board_x + 0.04, 1.16, -2.45), Vector3(0.06, 0.05, 2.12), 0.008)
	var wall_map_mi := MeshInstance3D.new()
	wall_map_mi.name = "WestWallTacticalMap"
	wall_map_mi.mesh = _make_mapped_quad_mesh(Vector2(2.06, 1.20), false, _get_hex_map_material())
	wall_map_mi.position = Vector3(wall_board_x + 0.042, 1.88, -2.45)
	det_root.add_child(wall_map_mi)

	# 2. Wall-mounted shelf & field gear pegs on SW West wall behind Personnel Desk
	MidPolyKit.beveled_box(st_wood, Vector3(wall_board_x + 0.14, 1.85, 3.05), Vector3(0.32, 0.06, 1.75), 0.01)
	for bz in [2.35, 3.05, 3.75]:
		MidPolyKit.beveled_box(st_gun, Vector3(wall_board_x + 0.10, 1.74, bz), Vector3(0.24, 0.18, 0.04), 0.006)
	# Binder stacks resting on SW wall shelf
	for bi in range(6):
		var b_z: float = 2.40 + float(bi) * 0.24
		var b_mat_st: SurfaceTool = st_olive if (bi % 2 == 0) else st_steel
		MidPolyKit.beveled_box(b_mat_st, Vector3(wall_board_x + 0.14, 2.02, b_z), Vector3(0.22, 0.28, 0.10), 0.008)

	# 3. Cast-iron bunker potbelly stove & roof-piercing flue pipe in far SE corner (4.75, 0, 3.70)
	var stove_pos := Vector3(4.75, 0.0, 3.70)
	MidPolyKit.beveled_box(st_steel, stove_pos + Vector3(0.0, 0.04, 0.0), Vector3(0.92, 0.08, 0.92), 0.014)
	MidPolyKit.cylinder_ringed(st_gun, stove_pos + Vector3(0.0, 0.08, 0.0), Vector3.UP, 0.31, 0.27, 0.98, 14, 2)
	MidPolyKit.cylinder_ringed(st_gun, stove_pos + Vector3(0.0, 1.06, 0.0), Vector3.UP, 0.105, 0.10, BUNKER_HEIGHT_Y + ROOF_THICKNESS + 0.95 - 1.06, 12, 3)
	MidPolyKit.cylinder_ringed(st_steel, stove_pos + Vector3(0.0, BUNKER_HEIGHT_Y + ROOF_THICKNESS + 0.92, 0.0), Vector3.UP, 0.22, 0.06, 0.14, 12, 1)
	# Glowing firebox grate facing NW into bunker
	MidPolyKit.beveled_box(st_ember, stove_pos + Vector3(-0.27, 0.44, -0.14), Vector3(0.06, 0.18, 0.20), 0.006)
	_append_col(colliders, Transform3D.IDENTITY, stove_pos + Vector3(0.0, 0.56, 0.0), Vector3(0.72, 1.12, 0.72), Vector3.ZERO, "bunker_stove")

	# 4. Armored electrical switchbox & power conduit beside interior East doorway
	MidPolyKit.beveled_box(st_steel, Vector3(HALF_X - WALL_THICKNESS - 0.08, 1.58, 1.05), Vector3(0.14, 0.46, 0.34), 0.014)
	MidPolyKit.cylinder_ringed(st_gun, Vector3(HALF_X - WALL_THICKNESS - 0.05, 1.80, 1.05), Vector3.UP, 0.022, 0.022, 1.35, 8, 1)

	# 5. Overhead map-table lamp shade fixture + ceiling conduit (at 0, y, -0.5)
	MidPolyKit.cylinder_ringed(st_gun, Vector3(0.0, 2.38, -0.5), Vector3.UP, 0.014, 0.014, 0.88, 8, 1)
	MidPolyKit.cylinder_ringed(st_olive, Vector3(0.0, 2.24, -0.5), Vector3.UP, 0.36, 0.09, 0.18, 16, 1)
	MidPolyKit.cylinder_ringed(st_brass, Vector3(0.0, 2.40, -0.5), Vector3.UP, 0.055, 0.045, 0.08, 10, 1)
	var bulb_st: SurfaceTool = batch.get_st(_get_warm_bulb_material())
	MidPolyKit.cylinder_ringed(bulb_st, Vector3(0.0, 2.18, -0.5), Vector3.UP, 0.048, 0.042, 0.09, 10, 1)

	# East wing ceiling bulkhead cage lamp at (2.5, 3.06, 0.0) & exterior East hood light at (6.45, 2.50, 0.0)
	MidPolyKit.cylinder_ringed(st_gun, Vector3(2.5, 3.12, 0.0), Vector3.UP, 0.14, 0.16, 0.12, 12, 1)
	MidPolyKit.cylinder_ringed(bulb_st, Vector3(2.5, 3.04, 0.0), Vector3.UP, 0.095, 0.095, 0.08, 10, 1)
	MidPolyKit.cylinder_ringed(st_gun, Vector3(6.45, 2.48, 0.0), Vector3.UP, 0.12, 0.14, 0.08, 10, 1)
	MidPolyKit.cylinder_ringed(batch.get_st(_get_amber_bulb_material()), Vector3(6.45, 2.42, 0.0), Vector3.UP, 0.075, 0.075, 0.06, 10, 1)

	# 6. Stacked spare supply crates tucked in far NE corner (4.82, 0.0, -3.72)
	var corner_crate: ArrayMesh = MidPolyKit.crate_mesh(Vector3(0.84, 0.50, 0.56), "crate_wood")
	var c0 := MeshInstance3D.new()
	c0.name = "CornerCrate_Bottom"
	c0.mesh = corner_crate
	c0.position = Vector3(4.82, 0.0, -3.72)
	det_root.add_child(c0)
	var c1 := MeshInstance3D.new()
	c1.name = "CornerCrate_Top"
	c1.mesh = corner_crate
	c1.position = Vector3(4.80, 0.50, -3.70)
	c1.rotation.y = 0.09
	det_root.add_child(c1)
	_append_col(colliders, Transform3D.IDENTITY, Vector3(4.82, 0.50, -3.72), Vector3(0.90, 1.00, 0.62), Vector3.ZERO, "ne_corner_crates")

	var det_mi := MeshInstance3D.new()
	det_mi.name = "InteriorTrimAndFixtures"
	det_mi.mesh = batch.commit()
	det_root.add_child(det_mi)


# ------------------------------------------------------------------ 6 interactive stations

func _create_station_body(
	node_name: String,
	station_id: String,
	station_label: String,
	target_mode: GameState.Mode,
	local_pos: Vector3
) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = local_pos
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("station_id", station_id)
	body.set_meta("station_label", station_label)
	body.set_meta("target_mode", target_mode)
	body.add_to_group("hq_stations")
	add_child(body)

	_station_records.append({
		"station_id": station_id,
		"station_label": station_label,
		"target_mode": target_mode,
		"node": body,
		"local_pos": local_pos,
	})
	return body


func _add_station_box_collider(body: StaticBody3D, col_name: String, center: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	cs.name = col_name
	cs.position = center
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)


## Station 1: Operations Hex Map Table at (0, 0, -0.5)
func _build_station_map_table() -> void:
	var body: StaticBody3D = _create_station_body(
		"Station_map_table",
		"map_table",
		"Operations Hex Map Table",
		GameState.Mode.MAP_TABLE,
		Vector3(0.0, 0.0, -0.5)
	)

	var batch := MidPolyKit.SurfaceBatch.new()
	var st_oak: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_dark_wood: SurfaceTool = batch.get_st(PBRMaterials.get_mat("weapon_wood"))
	var st_steel: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))
	var st_paper: SurfaceTool = batch.get_st(PBRMaterials.get_mat("plaster_wall"))
	var st_blue_pin: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate", Color(0.55, 0.78, 1.0)))
	var st_red_pin: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brick_masonry", Color(1.0, 0.35, 0.28)))

	# Heavy oak/steel plotting tabletop base (2.50 m x 1.64 m, height 0.90 m)
	MidPolyKit.beveled_box(st_oak, Vector3(0.0, 0.85, 0.0), Vector3(2.48, 0.10, 1.62), 0.020)
	# Recessed oak & bolted steel chamfered outer lip rim framing the hex map basin
	for sz in [-1.0, 1.0]:
		MidPolyKit.beveled_box(st_dark_wood, Vector3(0.0, 0.915, sz * 0.76), Vector3(2.52, 0.045, 0.11), 0.012)
	for sx in [-1.0, 1.0]:
		MidPolyKit.beveled_box(st_dark_wood, Vector3(sx * 1.195, 0.915, 0.0), Vector3(0.11, 0.045, 1.42), 0.012)
	# Steel corner reinforcement plates on tabletop rim
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			MidPolyKit.beveled_box(st_gun, Vector3(sx * 1.21, 0.885, sz * 0.77), Vector3(0.16, 0.11, 0.16), 0.010)

	# Four heavy trestle legs, cross-stretchers, and lower map-scroll shelf
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			MidPolyKit.beveled_box(st_oak, Vector3(sx * 1.04, 0.40, sz * 0.64), Vector3(0.13, 0.80, 0.13), 0.015)
			MidPolyKit.beveled_box(st_steel, Vector3(sx * 1.04, 0.05, sz * 0.64), Vector3(0.16, 0.10, 0.16), 0.010)
		MidPolyKit.beveled_box(st_oak, Vector3(sx * 1.04, 0.24, 0.0), Vector3(0.09, 0.10, 1.22), 0.012)
	MidPolyKit.beveled_box(st_oak, Vector3(0.0, 0.24, 0.0), Vector3(2.04, 0.07, 0.86), 0.014)
	# Rolled campaign map cylinders stored on lower shelf
	for ri in range(3):
		var rz: float = -0.22 + float(ri) * 0.22
		MidPolyKit.cylinder_ringed(st_paper, Vector3(-0.78, 0.33, rz), Vector3.RIGHT, 0.048, 0.048, 1.48, 10, 1)

	# Brass divider calipers, steel plotting ruler, brass corner weights, tactical tokens & tin mug
	var div_xf1 := Transform3D(Basis(Vector3.UP, 0.32), Vector3(0.86, 0.918, 0.44))
	var div_xf2 := Transform3D(Basis(Vector3.UP, -0.18), Vector3(0.92, 0.918, 0.44))
	MidPolyKit.beveled_box(st_brass, Vector3(0.0, 0.0, 0.0), Vector3(0.014, 0.010, 0.28), 0.003, div_xf1)
	MidPolyKit.beveled_box(st_brass, Vector3(0.0, 0.0, 0.0), Vector3(0.014, 0.010, 0.28), 0.003, div_xf2)
	MidPolyKit.cylinder_ringed(st_brass, Vector3(0.89, 0.912, 0.31), Vector3.UP, 0.022, 0.022, 0.020, 10, 1)
	MidPolyKit.beveled_box(st_steel, Vector3(-0.62, 0.915, 0.52), Vector3(0.54, 0.010, 0.065), 0.003, Transform3D(Basis(Vector3.UP, 0.14), Vector3.ZERO))
	# Four weighted brass map corner pucks
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			MidPolyKit.cylinder_ringed(st_brass, Vector3(sx * 0.98, 0.910, sz * 0.58), Vector3.UP, 0.036, 0.032, 0.024, 10, 1)
	# Tactical unit plotting markers (blue friendly west, red enemy east)
	var friendly_pins: Array[Vector3] = [
		Vector3(-0.62, 0.922, -0.18),
		Vector3(-0.40, 0.922, 0.14),
		Vector3(-0.18, 0.922, -0.34),
	]
	for fp in friendly_pins:
		MidPolyKit.beveled_box(st_blue_pin, fp, Vector3(0.085, 0.028, 0.055), 0.005)
	var enemy_pins: Array[Vector3] = [
		Vector3(0.32, 0.922, -0.22),
		Vector3(0.58, 0.922, 0.08),
		Vector3(0.46, 0.922, 0.32),
	]
	for ep in enemy_pins:
		MidPolyKit.beveled_box(st_red_pin, ep, Vector3(0.085, 0.028, 0.055), 0.005)
	# Enamel field mug resting on NE rim
	MidPolyKit.cylinder_ringed(st_steel, Vector3(1.06, 0.938, -0.52), Vector3.UP, 0.044, 0.042, 0.095, 12, 1)

	var table_mi := MeshInstance3D.new()
	table_mi.name = "MapTableMesh"
	table_mi.mesh = batch.commit()
	body.add_child(table_mi)

	# Glowing tactical hex map surface flush inside tabletop rim
	var map_mi := MeshInstance3D.new()
	map_mi.name = "TacticalHexMapSurface"
	map_mi.mesh = _make_mapped_quad_mesh(Vector2(2.24, 1.38), true, _get_hex_map_material())
	map_mi.position = Vector3(0.0, 0.908, 0.0)
	body.add_child(map_mi)

	_add_station_box_collider(body, "MapTableCollider", Vector3(0.0, 0.49, 0.0), Vector3(2.54, 0.98, 1.66))


## Station 2: Radio & Troop Deployment Desk at (-3.8, 0, -2.5)
func _build_station_radio_desk() -> void:
	var body: StaticBody3D = _create_station_body(
		"Station_radio_desk",
		"radio_desk",
		"Radio & Troop Deployment Desk",
		GameState.Mode.RADIO_DESK,
		Vector3(-3.8, 0.0, -2.5)
	)

	var batch := MidPolyKit.SurfaceBatch.new()
	var st_wood: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_olive: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_olive"))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_steel: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))
	var st_paper: SurfaceTool = batch.get_st(PBRMaterials.get_mat("plaster_wall"))
	var st_signal: SurfaceTool = batch.get_st(_get_amber_bulb_material())

	# Desk faces East (+X): depth X = 0.92 m, width Z = 1.76 m, desktop at y = 0.78 m
	MidPolyKit.beveled_box(st_wood, Vector3(0.0, 0.76, 0.0), Vector3(0.92, 0.07, 1.76), 0.015)
	for sz in [-0.74, 0.74]:
		MidPolyKit.beveled_box(st_wood, Vector3(0.0, 0.37, sz), Vector3(0.84, 0.74, 0.24), 0.014)
		MidPolyKit.beveled_box(st_brass, Vector3(0.43, 0.54, sz), Vector3(0.025, 0.028, 0.10), 0.005)
		MidPolyKit.beveled_box(st_brass, Vector3(0.43, 0.30, sz), Vector3(0.025, 0.028, 0.10), 0.005)
	# Modesty panel & heavy under-desk battery power unit
	MidPolyKit.beveled_box(st_wood, Vector3(-0.36, 0.44, 0.0), Vector3(0.05, 0.56, 1.24), 0.008)
	MidPolyKit.beveled_box(st_olive, Vector3(-0.12, 0.19, -0.34), Vector3(0.44, 0.38, 0.36), 0.018)
	MidPolyKit.beveled_box(st_brass, Vector3(0.11, 0.28, -0.34), Vector3(0.03, 0.10, 0.16), 0.005)

	# Mid-poly stacked field radio transceiver rack (facing +X)
	MidPolyKit.beveled_box(st_olive, Vector3(-0.14, 1.01, -0.24), Vector3(0.48, 0.42, 0.78), 0.022)
	MidPolyKit.beveled_box(st_steel, Vector3(-0.15, 1.32, -0.24), Vector3(0.42, 0.20, 0.68), 0.018)
	# Recessed gunmetal front control faceplate + protective side grab handles
	MidPolyKit.beveled_box(st_gun, Vector3(0.105, 1.01, -0.24), Vector3(0.03, 0.34, 0.68), 0.006)
	for sz in [-0.56, 0.08]:
		MidPolyKit.beveled_box(st_gun, Vector3(0.15, 1.01, sz), Vector3(0.08, 0.26, 0.028), 0.006)
	# Glowing amber frequency tuning window & twin brass signal-strength meters
	MidPolyKit.beveled_box(st_signal, Vector3(0.122, 1.10, -0.24), Vector3(0.014, 0.085, 0.26), 0.003)
	for mz in [-0.46, -0.02]:
		MidPolyKit.cylinder_ringed(st_brass, Vector3(0.115, 1.10, mz), Vector3.RIGHT, 0.044, 0.042, 0.022, 12, 1)
	# Six knurled rotary tuning dials arrayed across lower control panel
	for di in range(6):
		var dz: float = lerpf(-0.50, 0.02, float(di) / 5.0)
		var dial_r: float = 0.032 if (di % 2 == 0) else 0.022
		MidPolyKit.cylinder_ringed(st_gun, Vector3(0.115, 0.92, dz), Vector3.RIGHT, dial_r, dial_r * 0.88, 0.038, 10, 1)
		MidPolyKit.cylinder_ringed(st_brass, Vector3(0.152, 0.92, dz), Vector3.RIGHT, dial_r * 0.45, dial_r * 0.45, 0.008, 8, 1)

	# Hooded signal status lamp perched atop the transceiver rack
	MidPolyKit.cylinder_ringed(st_gun, Vector3(0.02, 1.42, -0.46), Vector3.UP, 0.055, 0.045, 0.12, 10, 1)
	MidPolyKit.cylinder_ringed(st_signal, Vector3(0.02, 1.50, -0.46), Vector3.UP, 0.040, 0.035, 0.06, 10, 1)

	# Field handset cradle, sculpted handset, coiled whip cord & vertical radio whip lead
	MidPolyKit.beveled_box(st_gun, Vector3(0.06, 0.86, 0.34), Vector3(0.24, 0.14, 0.28), 0.014)
	MidPolyKit.cylinder_ringed(st_gun, Vector3(0.08, 0.96, 0.20), Vector3.BACK, 0.024, 0.024, 0.28, 10, 1)
	for hz in [0.21, 0.47]:
		MidPolyKit.cylinder_ringed(st_gun, Vector3(0.08, 0.94, hz), Vector3.DOWN, 0.038, 0.032, 0.055, 10, 1)
	# Segmented coiled whip cable looping from handset jack to radio faceplate
	for ci in range(7):
		var t: float = float(ci) / 6.0
		var cp := Vector3(0.16 + sin(t * PI) * 0.07, 0.84 + cos(t * TAU * 2.0) * 0.016, lerpf(0.08, 0.26, t))
		MidPolyKit.cylinder_ringed(st_gun, cp, Vector3.RIGHT, 0.014, 0.014, 0.026, 8, 1)
	# Rear vertical coax aerial mast riser behind transceiver
	MidPolyKit.cylinder_ringed(st_gun, Vector3(-0.28, 1.42, -0.48), Vector3.UP, 0.022, 0.014, 1.75, 8, 2)

	# Message dispatch pad & telegraph key on South workspace of desk
	MidPolyKit.beveled_box(st_paper, Vector3(0.14, 0.802, 0.62), Vector3(0.26, 0.014, 0.32), 0.003)
	MidPolyKit.beveled_box(st_brass, Vector3(0.24, 0.815, 0.12), Vector3(0.12, 0.035, 0.08), 0.005)

	# Simple wooden operator stool tucked cleanly on West side (-0.72 local)
	MidPolyKit.beveled_box(st_wood, Vector3(-0.72, 0.48, 0.05), Vector3(0.38, 0.055, 0.38), 0.012)
	for lx in [-0.14, 0.14]:
		for lz in [-0.14, 0.14]:
			MidPolyKit.beveled_box(st_wood, Vector3(-0.72 + lx, 0.24, 0.05 + lz), Vector3(0.048, 0.48, 0.048), 0.008)

	var mi := MeshInstance3D.new()
	mi.name = "RadioDeskMesh"
	mi.mesh = batch.commit()
	body.add_child(mi)

	_add_station_box_collider(body, "RadioDeskCollider", Vector3(0.0, 0.72, 0.0), Vector3(0.98, 1.44, 1.80))


## Station 3: Logistics, Refinery & Factory Board at (-4.8, 0, 0.5)
func _build_station_logistics_board() -> void:
	var body: StaticBody3D = _create_station_body(
		"Station_logistics_board",
		"logistics_board",
		"Logistics, Refinery & Factory Board",
		GameState.Mode.LOGISTICS_BOARD,
		Vector3(-4.8, 0.0, 0.5)
	)

	var batch := MidPolyKit.SurfaceBatch.new()
	var st_wood: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_steel: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))
	var st_paper: SurfaceTool = batch.get_st(PBRMaterials.get_mat("plaster_wall"))
	var st_bulb: SurfaceTool = batch.get_st(_get_warm_bulb_material())

	# 1. Wall-mounted steel ledger board anchored to the West concrete wall (local x = -0.68 -> world x = -5.48)
	var board_x: float = -0.68
	MidPolyKit.beveled_box(st_steel, Vector3(board_x, 1.82, 0.0), Vector3(0.08, 1.28, 2.12), 0.016)
	# Wall standoff mounting brackets reaching back to inner West wall (-0.76 local)
	for bz in [-0.88, 0.88]:
		for by in [1.32, 2.32]:
			MidPolyKit.beveled_box(st_gun, Vector3(board_x - 0.05, by, bz), Vector3(0.10, 0.08, 0.08), 0.008)
	# Lower chalk/marker tray & dual shaded overhead sconce fixtures
	MidPolyKit.beveled_box(st_gun, Vector3(board_x + 0.06, 1.20, 0.0), Vector3(0.10, 0.045, 2.04), 0.008)
	for sz in [-0.58, 0.58]:
		MidPolyKit.cylinder_ringed(st_gun, Vector3(board_x + 0.04, 2.48, sz), Vector3.RIGHT, 0.018, 0.018, 0.24, 8, 1)
		MidPolyKit.cylinder_ringed(st_steel, Vector3(board_x + 0.28, 2.44, sz), Vector3.UP, 0.11, 0.045, 0.09, 10, 1)
		MidPolyKit.cylinder_ringed(st_bulb, Vector3(board_x + 0.28, 2.40, sz), Vector3.UP, 0.040, 0.036, 0.05, 8, 1)

	# 2. Quartermaster ledger bench directly beneath/in front of the board centered at local (0, 0, 0)
	MidPolyKit.beveled_box(st_wood, Vector3(-0.08, 0.82, 0.0), Vector3(0.76, 0.075, 2.06), 0.015)
	MidPolyKit.beveled_box(st_wood, Vector3(-0.08, 0.18, 0.0), Vector3(0.68, 0.055, 1.94), 0.012)
	for sx in [-0.40, 0.24]:
		for sz in [-0.94, 0.94]:
			MidPolyKit.beveled_box(st_wood, Vector3(sx, 0.40, sz), Vector3(0.09, 0.80, 0.09), 0.012)
			MidPolyKit.beveled_box(st_gun, Vector3(sx, 0.82, sz), Vector3(0.11, 0.09, 0.11), 0.008)

	# 3. Quartermaster clipboards with brass clips & manifest stacks on benchtop
	var clip_specs: Array[Dictionary] = [
		{"pos": Vector3(0.06, 0.87, -0.68), "yaw": 0.18},
		{"pos": Vector3(0.02, 0.87, -0.26), "yaw": -0.14},
		{"pos": Vector3(-0.14, 0.87, -0.52), "yaw": 0.35},
	]
	for cs in clip_specs:
		var cxf := Transform3D(Basis(Vector3.UP, float(cs["yaw"])), cs["pos"] as Vector3)
		MidPolyKit.beveled_box(st_wood, Vector3.ZERO, Vector3(0.24, 0.014, 0.33), 0.004, cxf)
		MidPolyKit.beveled_box(st_paper, Vector3(0.0, 0.012, 0.01), Vector3(0.20, 0.010, 0.27), 0.002, cxf)
		MidPolyKit.beveled_box(st_brass, Vector3(0.0, 0.022, -0.13), Vector3(0.09, 0.016, 0.032), 0.004, cxf)

	# Brass requisition stamp & weight blocks
	MidPolyKit.cylinder_ringed(st_brass, Vector3(0.12, 0.858, 0.12), Vector3.UP, 0.028, 0.024, 0.095, 10, 1)

	var mi := MeshInstance3D.new()
	mi.name = "LogisticsBoardMesh"
	mi.mesh = batch.commit()
	body.add_child(mi)

	# Procedural painted Steel Ledger surface mounted on the board facing East (+X)
	var ledger_mi := MeshInstance3D.new()
	ledger_mi.name = "LogisticsLedgerSurface"
	ledger_mi.mesh = _make_mapped_quad_mesh(Vector2(1.96, 1.12), false, _get_logistics_ledger_material())
	ledger_mi.position = Vector3(board_x + 0.044, 1.82, 0.0)
	body.add_child(ledger_mi)

	# Stacked miniature crate markers on South end of benchtop + full supply crates underneath
	var mini_crate: ArrayMesh = MidPolyKit.crate_mesh(Vector3(0.28, 0.20, 0.22), "crate_wood")
	var mini_positions: Array[Vector3] = [
		Vector3(-0.08, 0.858, 0.48),
		Vector3(-0.08, 0.858, 0.74),
		Vector3(-0.08, 1.058, 0.61),
		Vector3(0.16, 0.858, 0.64),
	]
	for idx in range(mini_positions.size()):
		var mc := MeshInstance3D.new()
		mc.name = "MiniCrateMarker_%d" % idx
		mc.mesh = mini_crate
		mc.position = mini_positions[idx]
		if idx == 3:
			mc.rotation.y = 0.28
		body.add_child(mc)

	var under_crate: ArrayMesh = MidPolyKit.crate_mesh(Vector3(0.56, 0.44, 0.72), "crate_wood")
	for uz in [-0.46, 0.46]:
		var uc := MeshInstance3D.new()
		uc.name = "UnderBenchCrate_%s" % ("N" if uz < 0.0 else "S")
		uc.mesh = under_crate
		uc.position = Vector3(-0.10, 0.208, uz)
		body.add_child(uc)

	_add_station_box_collider(body, "LogisticsBenchAndBoardCollider", Vector3(-0.18, 1.18, 0.0), Vector3(1.18, 2.36, 2.14))


## Station 4: HQ Armory & Kit Locker at (2.5, 0, -3.8)
func _build_station_armory() -> void:
	var body: StaticBody3D = _create_station_body(
		"Station_armory_rack",
		"armory",
		"HQ Armory & Kit Locker",
		GameState.Mode.PERSONNEL_DESK,
		Vector3(2.5, 0.0, -3.8)
	)

	var batch := MidPolyKit.SurfaceBatch.new()
	var st_frame: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_stock: SurfaceTool = batch.get_st(PBRMaterials.get_mat("weapon_wood"))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_locker: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_olive: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_olive"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))

	# 1. Mid-poly wooden rifle rack centered at local (-0.22, 0, -0.05) (world x in [+1.48..+3.08], height 1.16 m < 1.22 m slit sill)
	var rack_x: float = -0.22
	MidPolyKit.beveled_box(st_frame, Vector3(rack_x, 0.08, -0.05), Vector3(1.64, 0.16, 0.50), 0.015)
	MidPolyKit.beveled_box(st_frame, Vector3(rack_x, 0.90, -0.22), Vector3(1.64, 0.10, 0.14), 0.012)
	MidPolyKit.beveled_box(st_gun, Vector3(rack_x, 0.92, -0.14), Vector3(1.56, 0.035, 0.04), 0.006)
	for sx in [-0.76, 0.76]:
		MidPolyKit.beveled_box(st_frame, Vector3(rack_x + sx, 0.58, -0.14), Vector3(0.10, 1.04, 0.36), 0.012)
	# Brass security locking bar & padlock on rifle rack
	MidPolyKit.beveled_box(st_brass, Vector3(rack_x + 0.76, 0.88, 0.02), Vector3(0.06, 0.08, 0.05), 0.008)

	# Six detailed upright mid-poly rifle & carbine silhouettes resting in the rack
	for ri in range(6):
		var rx: float = rack_x + lerpf(-0.58, 0.58, float(ri) / 5.0)
		var r_xf := Transform3D(Basis(Vector3.RIGHT, 0.14), Vector3(rx, 0.16, 0.04))
		# Buttstock, wrist, fore-end handguard
		MidPolyKit.beveled_box(st_stock, Vector3(0.0, 0.24, 0.01), Vector3(0.044, 0.46, 0.105), 0.008, r_xf)
		MidPolyKit.beveled_box(st_stock, Vector3(0.0, 0.58, -0.005), Vector3(0.040, 0.26, 0.062), 0.006, r_xf)
		# Steel buttplate, receiver, box magazine & bolt handle
		MidPolyKit.beveled_box(st_gun, Vector3(0.0, 0.012, 0.01), Vector3(0.046, 0.020, 0.108), 0.003, r_xf)
		MidPolyKit.beveled_box(st_gun, Vector3(0.0, 0.50, -0.012), Vector3(0.036, 0.18, 0.055), 0.006, r_xf)
		MidPolyKit.beveled_box(st_gun, Vector3(0.0, 0.47, 0.055), Vector3(0.024, 0.11, 0.065), 0.004, r_xf)
		MidPolyKit.cylinder_ringed(st_gun, r_xf * Vector3(0.018, 0.50, -0.01), (r_xf.basis * Vector3.RIGHT).normalized(), 0.007, 0.009, 0.042, 6, 1)
		# Stepped rifle barrel + muzzle front sight hood
		var barrel_base: Vector3 = r_xf * Vector3(0.0, 0.64, -0.012)
		var barrel_up: Vector3 = (r_xf.basis * Vector3.UP).normalized()
		MidPolyKit.cylinder_ringed(st_gun, barrel_base, barrel_up, 0.015, 0.012, 0.44, 8, 1)
		MidPolyKit.beveled_box(st_gun, Vector3(0.0, 1.03, -0.032), Vector3(0.014, 0.036, 0.032), 0.003, r_xf)

	# 2. Tall heavy steel Kit Locker at local (+0.98, 0, -0.10) -> world x = +3.48 (east of North obs slit!)
	var lock_x: float = 0.98
	MidPolyKit.beveled_box(st_locker, Vector3(lock_x, 0.96, -0.10), Vector3(0.84, 1.92, 0.56), 0.020)
	for dx in [-0.20, 0.20]:
		# Recessed twin steel locker door panels, louver vents & brass latch handles
		MidPolyKit.beveled_box(st_locker, Vector3(lock_x + dx, 0.96, 0.185), Vector3(0.36, 1.78, 0.025), 0.008)
		for vi in range(3):
			MidPolyKit.beveled_box(st_gun, Vector3(lock_x + dx, 1.62 - float(vi) * 0.075, 0.202), Vector3(0.24, 0.022, 0.016), 0.003)
		MidPolyKit.beveled_box(st_brass, Vector3(lock_x + dx * 0.35, 1.02, 0.212), Vector3(0.028, 0.12, 0.024), 0.005)
	# Combat steel helmet & ammo belt tin resting atop the kit locker
	MidPolyKit.cylinder_ringed(st_olive, Vector3(lock_x - 0.18, 1.92, -0.04), Vector3.UP, 0.17, 0.11, 0.14, 12, 2)
	MidPolyKit.beveled_box(st_olive, Vector3(lock_x + 0.18, 2.02, -0.04), Vector3(0.30, 0.20, 0.18), 0.010)

	# Brass-latched steel ammo tin atop the stacked wooden crates on the West side
	MidPolyKit.beveled_box(st_olive, Vector3(-1.38, 0.92, -0.04), Vector3(0.34, 0.22, 0.18), 0.010, Transform3D(Basis(Vector3.UP, -0.22), Vector3.ZERO))
	MidPolyKit.beveled_box(st_brass, Vector3(-1.38, 0.93, 0.055), Vector3(0.08, 0.06, 0.02), 0.004, Transform3D(Basis(Vector3.UP, -0.22), Vector3.ZERO))

	var mi := MeshInstance3D.new()
	mi.name = "ArmoryMesh"
	mi.mesh = batch.commit()
	body.add_child(mi)

	# 3. Stacked MidPolyKit.crate_mesh ammo boxes on the West flank of the armory rack
	var crate_low := MeshInstance3D.new()
	crate_low.name = "ArmoryAmmoCrate_Lower"
	crate_low.mesh = MidPolyKit.crate_mesh(Vector3(0.76, 0.44, 0.48), "crate_wood")
	crate_low.position = Vector3(-1.38, 0.0, -0.04)
	body.add_child(crate_low)

	var crate_high := MeshInstance3D.new()
	crate_high.name = "ArmoryAmmoCrate_Upper"
	crate_high.mesh = MidPolyKit.crate_mesh(Vector3(0.68, 0.38, 0.44), "crate_wood")
	crate_high.position = Vector3(-1.38, 0.44, -0.04)
	crate_high.rotation.y = 0.08
	body.add_child(crate_high)

	# Two clean colliders matching low rifle/crate bay and tall steel kit locker
	_add_station_box_collider(body, "ArmoryRackAndCratesCollider", Vector3(-0.56, 0.62, -0.04), Vector3(2.44, 1.24, 0.62))
	_add_station_box_collider(body, "ArmoryLockerCollider", Vector3(lock_x, 0.98, -0.08), Vector3(0.88, 1.96, 0.62))


## Station 5: Personnel Roster & Sitrep Desk at (-3.8, 0, 3.0)
func _build_station_personnel_desk() -> void:
	var body: StaticBody3D = _create_station_body(
		"Station_personnel_desk",
		"personnel_desk",
		"Personnel Roster & Sitrep Desk",
		GameState.Mode.PERSONNEL_DESK,
		Vector3(-3.8, 0.0, 3.0)
	)

	var batch := MidPolyKit.SurfaceBatch.new()
	var st_oak: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_walnut: SurfaceTool = batch.get_st(PBRMaterials.get_mat("weapon_wood"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))
	var st_olive: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_olive"))
	var st_paper: SurfaceTool = batch.get_st(PBRMaterials.get_mat("plaster_wall"))
	var st_folder: SurfaceTool = batch.get_st(PBRMaterials.get_mat("sandbag_burlap", Color(1.05, 0.98, 0.85)))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_bulb: SurfaceTool = batch.get_st(_get_warm_bulb_material())

	# Commander's oak writing desk facing North (-Z): width X = 1.64 m, depth Z = 0.86 m
	MidPolyKit.beveled_box(st_oak, Vector3(0.0, 0.76, 0.0), Vector3(1.64, 0.075, 0.86), 0.016)
	# Dark leather/walnut writing blotter pad inset on desktop
	MidPolyKit.beveled_box(st_walnut, Vector3(0.02, 0.802, -0.02), Vector3(0.74, 0.014, 0.52), 0.004)
	# Twin lockable drawer pedestals & brass cup pulls
	for sx in [-0.62, 0.62]:
		MidPolyKit.beveled_box(st_oak, Vector3(sx, 0.37, 0.0), Vector3(0.36, 0.74, 0.78), 0.014)
		for dy in [0.22, 0.44, 0.62]:
			MidPolyKit.beveled_box(st_brass, Vector3(sx, dy, 0.40), Vector3(0.11, 0.028, 0.024), 0.005)
	MidPolyKit.beveled_box(st_oak, Vector3(0.0, 0.44, -0.34), Vector3(0.92, 0.54, 0.045), 0.008)

	# Brass commander's desk lamp at West corner (-0.56, 0.80, -0.18)
	var lamp_pos := Vector3(-0.56, 0.798, -0.18)
	MidPolyKit.cylinder_ringed(st_brass, lamp_pos, Vector3.UP, 0.095, 0.072, 0.036, 12, 1)
	MidPolyKit.cylinder_ringed(st_brass, lamp_pos + Vector3(0.0, 0.036, 0.0), Vector3.UP, 0.016, 0.014, 0.36, 8, 1)
	MidPolyKit.beveled_box(st_olive, lamp_pos + Vector3(0.04, 0.42, 0.0), Vector3(0.24, 0.09, 0.14), 0.020)
	MidPolyKit.cylinder_ringed(st_bulb, lamp_pos + Vector3(0.04, 0.37, 0.0), Vector3.UP, 0.032, 0.032, 0.045, 8, 1)

	# Open personnel roster binder, brass pen & stacked sitrep folders in wooden in-tray
	MidPolyKit.beveled_box(st_walnut, Vector3(0.02, 0.818, 0.02), Vector3(0.46, 0.022, 0.32), 0.005)
	MidPolyKit.beveled_box(st_paper, Vector3(-0.09, 0.832, 0.02), Vector3(0.20, 0.012, 0.28), 0.003)
	MidPolyKit.beveled_box(st_paper, Vector3(0.13, 0.832, 0.02), Vector3(0.20, 0.012, 0.28), 0.003)
	MidPolyKit.cylinder_ringed(st_brass, Vector3(0.28, 0.814, 0.12), Vector3(0.5, 0.0, -0.86).normalized(), 0.007, 0.005, 0.18, 6, 1)

	# Two-tier wooden sitrep in-tray + stacked manila personnel folders on East half
	MidPolyKit.beveled_box(st_oak, Vector3(0.52, 0.83, -0.10), Vector3(0.34, 0.065, 0.28), 0.008)
	for fi in range(5):
		var fy: float = 0.868 + float(fi) * 0.016
		var fyaw: float = -0.12 + float(fi % 3) * 0.09
		var fxf := Transform3D(Basis(Vector3.UP, fyaw), Vector3(0.52, fy, -0.10))
		MidPolyKit.beveled_box(st_folder if (fi % 2 == 0) else st_paper, Vector3.ZERO, Vector3(0.28, 0.012, 0.22), 0.002, fxf)

	# Extra stacked dossier stack & brass nameplate near front edge
	for di in range(3):
		var dxf := Transform3D(Basis(Vector3.UP, 0.14 - float(di) * 0.08), Vector3(0.48, 0.810 + float(di) * 0.018, 0.24))
		MidPolyKit.beveled_box(st_folder, Vector3.ZERO, Vector3(0.26, 0.015, 0.20), 0.003, dxf)
	MidPolyKit.beveled_box(st_brass, Vector3(-0.04, 0.822, -0.34), Vector3(0.28, 0.055, 0.045), 0.006)
	# Officer's field binoculars resting on NW corner of desk
	for bx in [-0.26, -0.19]:
		MidPolyKit.cylinder_ringed(st_gun, Vector3(bx, 0.835, -0.18), Vector3.BACK, 0.030, 0.022, 0.14, 10, 1)

	# Wooden officer's chair tucked cleanly behind desk on South side (local z = +0.74 -> world z = 3.74)
	var chair_z: float = 0.74
	MidPolyKit.beveled_box(st_oak, Vector3(0.0, 0.46, chair_z), Vector3(0.48, 0.055, 0.46), 0.012)
	MidPolyKit.beveled_box(st_oak, Vector3(0.0, 0.78, chair_z + 0.21), Vector3(0.48, 0.42, 0.05), 0.012)
	for lx in [-0.20, 0.20]:
		for lz in [-0.18, 0.18]:
			MidPolyKit.beveled_box(st_oak, Vector3(lx, 0.23, chair_z + lz), Vector3(0.048, 0.46, 0.048), 0.008)

	var mi := MeshInstance3D.new()
	mi.name = "PersonnelDeskMesh"
	mi.mesh = batch.commit()
	body.add_child(mi)

	_add_station_box_collider(body, "PersonnelDeskCollider", Vector3(0.0, 0.56, 0.0), Vector3(1.68, 1.12, 0.90))


## Station 6: Commander's Bunk (Sleep / Fast-Forward) at (2.5, 0, 3.5)
func _build_station_bunk() -> void:
	var body: StaticBody3D = _create_station_body(
		"Station_bunk",
		"bunk",
		"Commander's Bunk (Sleep / Fast-Forward)",
		GameState.Mode.BUNK,
		Vector3(2.5, 0.0, 3.5)
	)

	var batch := MidPolyKit.SurfaceBatch.new()
	var st_tube: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_frame: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_canvas: SurfaceTool = batch.get_st(PBRMaterials.get_mat("sandbag_burlap", Color(1.02, 0.99, 0.94)))
	var st_blanket: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_olive", Color(0.88, 0.86, 0.78)))
	var st_pillow: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_winter", Color(0.95, 0.93, 0.88)))
	var st_locker: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_olive"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))

	# Tubular steel military cot oriented East-West (total height 0.92 m < 1.22 m South obs slit sill)
	var cot_z: float = 0.16
	# Four tubular vertical steel corner posts (headboard taller at +X, footboard at -X)
	for sx in [-1.02, 1.02]:
		var post_h: float = 0.92 if sx > 0.0 else 0.76
		for sz in [-0.44, 0.44]:
			MidPolyKit.cylinder_ringed(st_tube, Vector3(sx, 0.0, cot_z + sz), Vector3.UP, 0.026, 0.026, post_h, 10, 1)
		# Horizontal headboard / footboard crossbar rails
		MidPolyKit.cylinder_ringed(st_tube, Vector3(sx, post_h - 0.03, cot_z - 0.44), Vector3.BACK, 0.024, 0.024, 0.88, 10, 1)
		MidPolyKit.cylinder_ringed(st_tube, Vector3(sx, 0.56, cot_z - 0.44), Vector3.BACK, 0.018, 0.018, 0.88, 8, 1)
	# Perimeter steel spring-frame deck rails & cross slats
	MidPolyKit.beveled_box(st_frame, Vector3(0.0, 0.40, cot_z), Vector3(2.04, 0.065, 0.90), 0.012)
	for sx in [-0.65, 0.0, 0.65]:
		MidPolyKit.beveled_box(st_tube, Vector3(sx, 0.36, cot_z), Vector3(0.04, 0.03, 0.86), 0.006)

	# Stuffed canvas mattress, plump pillow at East headboard, and folded wool blanket at West foot
	MidPolyKit.beveled_box(st_canvas, Vector3(0.0, 0.51, cot_z), Vector3(1.94, 0.17, 0.84), 0.042)
	MidPolyKit.beveled_box(st_pillow, Vector3(0.72, 0.64, cot_z), Vector3(0.36, 0.12, 0.62), 0.036)
	# Folded olive wool blanket neatly doubled over the foot half of the cot
	MidPolyKit.beveled_box(st_blanket, Vector3(-0.34, 0.61, cot_z), Vector3(1.16, 0.055, 0.88), 0.018)
	MidPolyKit.beveled_box(st_blanket, Vector3(-0.68, 0.665, cot_z), Vector3(0.46, 0.065, 0.89), 0.020)

	# Military steel-bound olive footlocker placed at the West foot of the bunk (local x = -1.38)
	var fl_pos := Vector3(-1.38, 0.0, cot_z)
	MidPolyKit.beveled_box(st_locker, fl_pos + Vector3(0.0, 0.21, 0.0), Vector3(0.54, 0.42, 0.82), 0.018)
	MidPolyKit.beveled_box(st_locker, fl_pos + Vector3(0.0, 0.44, 0.0), Vector3(0.56, 0.065, 0.84), 0.014)
	# Iron corner straps, brass lid hasp latch, and end carry handles on footlocker
	for fx in [-0.26, 0.26]:
		for fz in [-0.40, 0.40]:
			MidPolyKit.beveled_box(st_tube, fl_pos + Vector3(fx, 0.22, fz), Vector3(0.055, 0.44, 0.055), 0.006)
	MidPolyKit.beveled_box(st_brass, fl_pos + Vector3(0.0, 0.40, -0.425), Vector3(0.08, 0.09, 0.024), 0.004)
	for fz in [-0.43, 0.43]:
		MidPolyKit.beveled_box(st_tube, fl_pos + Vector3(0.0, 0.24, fz), Vector3(0.16, 0.032, 0.032), 0.006)

	var mi := MeshInstance3D.new()
	mi.name = "BunkMesh"
	mi.mesh = batch.commit()
	body.add_child(mi)

	_add_station_box_collider(body, "BunkCotCollider", Vector3(0.0, 0.46, cot_z), Vector3(2.10, 0.92, 0.94))
	_add_station_box_collider(body, "BunkFootlockerCollider", fl_pos + Vector3(0.0, 0.24, 0.0), Vector3(0.58, 0.48, 0.86))


# ------------------------------------------------------------------ warm tungsten lighting

func _build_lighting() -> void:
	var light_root := Node3D.new()
	light_root.name = "InteriorLighting"
	add_child(light_root)

	var headless: bool = _is_headless()
	var specs: Array[Dictionary] = [
		{
			"name": "Light_MapTableOverhead",
			"pos": Vector3(0.0, 2.12, -0.50),
			"color": Color(1.0, 0.84, 0.60),
			"energy": 2.50,
			"range": 9.2,
			"shadow": true,
		},
		{
			"name": "Light_RadioDeskAccent",
			"pos": Vector3(-3.55, 1.56, -2.50),
			"color": Color(1.0, 0.78, 0.48),
			"energy": 1.15,
			"range": 5.2,
			"shadow": false,
		},
		{
			"name": "Light_LogisticsBoardSconce",
			"pos": Vector3(-4.95, 2.34, 0.50),
			"color": Color(1.0, 0.88, 0.70),
			"energy": 1.05,
			"range": 4.8,
			"shadow": false,
		},
		{
			"name": "Light_PersonnelDeskLamp",
			"pos": Vector3(-4.32, 1.14, 2.82),
			"color": Color(1.0, 0.80, 0.52),
			"energy": 1.00,
			"range": 4.6,
			"shadow": false,
		},
		{
			"name": "Light_EastWingBulkhead",
			"pos": Vector3(2.50, 2.94, 0.0),
			"color": Color(1.0, 0.86, 0.66),
			"energy": 1.25,
			"range": 7.6,
			"shadow": false,
		},
		{
			"name": "Light_ExteriorDoorBeacon",
			"pos": Vector3(6.45, 2.36, 0.0),
			"color": Color(1.0, 0.76, 0.44),
			"energy": 0.90,
			"range": 4.8,
			"shadow": false,
		},
	]

	for sp in specs:
		var l := OmniLight3D.new()
		l.name = String(sp["name"])
		l.position = sp["pos"] as Vector3
		l.light_color = sp["color"] as Color
		var base_e: float = float(sp["energy"])
		l.light_energy = base_e * HEADLESS_LIGHT_SCALE if headless else base_e
		l.omni_range = float(sp["range"])
		l.omni_attenuation = 1.15
		l.shadow_enabled = (not headless) and bool(sp["shadow"])
		light_root.add_child(l)
		_lights.append(l)
		_light_base_energies.append(l.light_energy)


# ------------------------------------------------------------------ procedural tactical textures

static func _get_hex_map_material() -> StandardMaterial3D:
	if _hex_map_mat != null:
		return _hex_map_mat

	var bytes := PackedByteArray()
	bytes.resize(TEX_SIZE * TEX_SIZE * 3)
	var hex_r: float = 24.0
	var hex_dx: float = hex_r * 1.5
	var hex_dy: float = hex_r * 1.7320508

	for py in range(TEX_SIZE):
		var fy: float = float(py) / float(TEX_SIZE)
		for px in range(TEX_SIZE):
			var fx: float = float(px) / float(TEX_SIZE)

			# Aged warm military parchment base + subtle elevation contour hills
			var elev: float = (
				0.50
				+ 0.24 * sin(fx * TAU * 1.6 + 0.4) * cos(fy * TAU * 1.3 - 0.5)
				+ 0.16 * sin((fx * 3.1 + fy * 2.2) * TAU)
				+ 0.08 * cos((fx * 5.2 - fy * 4.4) * TAU)
			)
			var r_col: float = 0.72 + (elev - 0.5) * 0.14
			var g_col: float = 0.67 + (elev - 0.5) * 0.12
			var b_col: float = 0.52 + (elev - 0.5) * 0.09

			# Topographic contour lines
			var c_frac: float = absf(fmod(elev * 7.0, 1.0) - 0.5)
			if c_frac < 0.045:
				r_col = lerpf(r_col, 0.46, 0.55)
				g_col = lerpf(g_col, 0.36, 0.55)
				b_col = lerpf(b_col, 0.22, 0.55)

			# West friendly sector wash (steel blue-olive) vs East enemy front (crimson tint)
			var front_x: float = 0.52 + 0.08 * sin(fy * TAU * 1.5 + 0.6)
			if fx < front_x - 0.02:
				r_col = lerpf(r_col, 0.36, 0.18)
				g_col = lerpf(g_col, 0.52, 0.18)
				b_col = lerpf(b_col, 0.64, 0.18)
			elif fx > front_x + 0.02:
				r_col = lerpf(r_col, 0.68, 0.18)
				g_col = lerpf(g_col, 0.34, 0.16)
				b_col = lerpf(b_col, 0.28, 0.16)

			# Winding river north-to-south & East-West primary logistics highway
			var river_x: float = 0.44 + 0.07 * sin(fy * TAU * 1.8 - 0.4)
			if absf(fx - river_x) < 0.016:
				r_col = 0.28
				g_col = 0.44
				b_col = 0.52
			var road_y: float = 0.54 + 0.06 * sin(fx * TAU * 1.4 + 0.2)
			if absf(fy - road_y) < 0.010:
				r_col = 0.44
				g_col = 0.34
				b_col = 0.21

			# Crisp flat-top hexagonal continent sector grid lines
			var col_i: int = int(floor(float(px) / hex_dx))
			var min_edge: float = 999.0
			for dc in [-1, 0, 1]:
				var cc: int = col_i + dc
				var cx: float = (float(cc) + 0.5) * hex_dx
				var row_shift: float = hex_dy * 0.5 if ((cc & 1) != 0) else 0.0
				var row_i: int = int(floor((float(py) - row_shift) / hex_dy))
				for dr in [-1, 0, 1]:
					var rr: int = row_i + dr
					var cy: float = (float(rr) + 0.5) * hex_dy + row_shift
					var dx: float = absf(float(px) - cx)
					var dy: float = absf(float(py) - cy)
					# Flat-top hexagon signed boundary distance (apothem = hex_r * sqrt(3)/2)
					var hex_d: float = maxf(dy, dx * 0.8660254 + dy * 0.5)
					var edge_d: float = absf(hex_d - hex_r * 0.8660254)
					if edge_d < min_edge:
						min_edge = edge_d
			if min_edge < 1.05:
				var g_alpha: float = clampf(1.0 - min_edge / 1.05, 0.0, 1.0) * 0.65
				r_col = lerpf(r_col, 0.16, g_alpha)
				g_col = lerpf(g_col, 0.18, g_alpha)
				b_col = lerpf(b_col, 0.15, g_alpha)

			# Contested frontline FEBA dashed demarcation line
			if absf(fx - front_x) < 0.008 and ((py / 6) % 2 == 0):
				r_col = 0.78
				g_col = 0.22
				b_col = 0.18

			# Outer tactical map border frame ticks
			if px < 6 or px >= TEX_SIZE - 6 or py < 6 or py >= TEX_SIZE - 6:
				r_col *= 0.48
				g_col *= 0.48
				b_col *= 0.46

			var idx: int = (py * TEX_SIZE + px) * 3
			bytes[idx] = clampi(int(r_col * 255.0), 0, 255)
			bytes[idx + 1] = clampi(int(g_col * 255.0), 0, 255)
			bytes[idx + 2] = clampi(int(b_col * 255.0), 0, 255)

	var img: Image = Image.create_from_data(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGB8, bytes)
	img.generate_mipmaps()
	var tex: ImageTexture = ImageTexture.create_from_image(img)

	var mat := StandardMaterial3D.new()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.albedo_texture = tex
	mat.roughness = 0.86
	mat.metallic = 0.0
	mat.emission_enabled = true
	mat.emission_texture = tex
	mat.emission_energy_multiplier = 0.26
	_hex_map_mat = mat
	return _hex_map_mat


static func _get_logistics_ledger_material() -> StandardMaterial3D:
	if _ledger_mat != null:
		return _ledger_mat

	var bytes := PackedByteArray()
	bytes.resize(TEX_SIZE * TEX_SIZE * 3)
	var bar_fills: Array[float] = [0.78, 0.56, 0.42, 0.84, 0.66, 0.34]

	for py in range(TEX_SIZE):
		for px in range(TEX_SIZE):
			# Dark slate painted steel board base
			var grain: float = 0.96 + 0.04 * sin(float(px) * 0.17 + float(py) * 0.11)
			var r_col: float = 0.14 * grain
			var g_col: float = 0.165 * grain
			var b_col: float = 0.175 * grain

			# Top olive header band
			if py >= 12 and py <= 36 and px >= 12 and px <= TEX_SIZE - 12:
				r_col = 0.24
				g_col = 0.28
				b_col = 0.21
				if py >= 21 and py <= 27 and ((px - 20) % 18) < 11 and px >= 20 and px <= 220:
					r_col = 0.84
					g_col = 0.80
					b_col = 0.64

			# Painted horizontal row grid lines & vertical column dividers (left 2/3 ledger)
			if px >= 12 and px <= 184 and py >= 42 and py <= 238:
				var row_y: int = (py - 42) % 32
				var row_idx: int = clampi((py - 42) / 32, 0, 5)
				if row_y < 2 or px == 12 or px == 64 or px == 184:
					r_col = 0.52
					g_col = 0.54
					b_col = 0.48
				elif row_y >= 9 and row_y <= 22:
					# Painted resource label bar on left column
					if px >= 18 and px <= 56 and ((px - 18) % 9) < 6:
						r_col = 0.78
						g_col = 0.75
						b_col = 0.62
					# Stockpile bar gauge across middle column
					elif px >= 72 and px <= 176:
						var frac: float = float(px - 72) / 104.0
						var fill: float = bar_fills[row_idx]
						if frac <= fill:
							if fill < 0.45:
								r_col = 0.80
								g_col = 0.34
								b_col = 0.20
							elif fill < 0.70:
								r_col = 0.82
								g_col = 0.66
								b_col = 0.24
							else:
								r_col = 0.36
								g_col = 0.66
								b_col = 0.38
						else:
							r_col = 0.10
							g_col = 0.12
							b_col = 0.13

			# Two pinned tan requisition manifest slips on right third of steel board
			var in_slip_a: bool = (px >= 194 and px <= 244 and py >= 48 and py <= 136)
			var in_slip_b: bool = (px >= 194 and px <= 244 and py >= 148 and py <= 234)
			if in_slip_a or in_slip_b:
				r_col = 0.80
				g_col = 0.75
				b_col = 0.61
				if (py % 10) >= 4 and (py % 10) <= 5 and px >= 200 and px <= 236:
					r_col = 0.28
					g_col = 0.26
					b_col = 0.23
				# Red/brass thumbtack pin near top center of each slip
				var pin_y: int = 54 if in_slip_a else 154
				if absi(px - 219) <= 2 and absi(py - pin_y) <= 2:
					r_col = 0.82
					g_col = 0.22
					b_col = 0.18

			var idx: int = (py * TEX_SIZE + px) * 3
			bytes[idx] = clampi(int(r_col * 255.0), 0, 255)
			bytes[idx + 1] = clampi(int(g_col * 255.0), 0, 255)
			bytes[idx + 2] = clampi(int(b_col * 255.0), 0, 255)

	var img: Image = Image.create_from_data(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGB8, bytes)
	img.generate_mipmaps()
	var tex: ImageTexture = ImageTexture.create_from_image(img)

	var mat := StandardMaterial3D.new()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.albedo_texture = tex
	mat.roughness = 0.80
	mat.metallic = 0.14
	mat.emission_enabled = true
	mat.emission_texture = tex
	mat.emission_energy_multiplier = 0.10
	_ledger_mat = mat
	return _ledger_mat


static func _get_obs_glass_material() -> StandardMaterial3D:
	if _obs_glass_mat == null:
		# Semi-translucent tinted armored glass preserving outside weather & day-night visibility
		_obs_glass_mat = PBRMaterials.get_mat("dark_glass", Color(0.90, 0.96, 1.0, 0.56))
	return _obs_glass_mat


static func _get_warm_bulb_material() -> StandardMaterial3D:
	if _bulb_warm_mat == null:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 0.90, 0.72)
		mat.roughness = 0.25
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.86, 0.60)
		mat.emission_energy_multiplier = 2.4
		_bulb_warm_mat = mat
	return _bulb_warm_mat


static func _get_amber_bulb_material() -> StandardMaterial3D:
	if _bulb_amber_mat == null:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 0.76, 0.36)
		mat.roughness = 0.28
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.72, 0.28)
		mat.emission_energy_multiplier = 2.2
		_bulb_amber_mat = mat
	return _bulb_amber_mat


static func _get_beacon_material() -> StandardMaterial3D:
	if _bulb_beacon_mat == null:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.90, 0.20, 0.16)
		mat.roughness = 0.25
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.22, 0.14)
		mat.emission_energy_multiplier = 2.0
		_bulb_beacon_mat = mat
	return _bulb_beacon_mat


static func _get_ember_material() -> StandardMaterial3D:
	if _ember_mat == null:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.95, 0.36, 0.10)
		mat.roughness = 0.65
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.38, 0.08)
		mat.emission_energy_multiplier = 1.8
		_ember_mat = mat
	return _ember_mat


# ------------------------------------------------------------------ geometry & transform utilities

## Builds a single UV-mapped [0..1] quad ArrayMesh with exact normals and MikkTSpace tangents.
## When `facing_up` is true, faces +Y (horizontal map tabletop); otherwise faces +X (West wall boards).
static func _make_mapped_quad_mesh(size: Vector2, facing_up: bool, mat: StandardMaterial3D) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw: float = size.x * 0.5
	var hh: float = size.y * 0.5

	var p0: Vector3
	var p1: Vector3
	var p2: Vector3
	var p3: Vector3
	var n: Vector3
	if facing_up:
		n = Vector3.UP
		p0 = Vector3(-hw, 0.0, -hh)
		p1 = Vector3(hw, 0.0, -hh)
		p2 = Vector3(hw, 0.0, hh)
		p3 = Vector3(-hw, 0.0, hh)
	else:
		# Facing East (+X): U runs North (-Z) -> South (+Z), V runs Top (+Y) -> Bottom (-Y)
		n = Vector3.RIGHT
		p0 = Vector3(0.0, hh, -hw)
		p1 = Vector3(0.0, hh, hw)
		p2 = Vector3(0.0, -hh, hw)
		p3 = Vector3(0.0, -hh, -hw)

	_emit_quad_tri(st, p0, p1, p2, Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), n)
	_emit_quad_tri(st, p0, p2, p3, Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0), n)

	st.generate_tangents()
	st.set_material(mat)
	var mesh := ArrayMesh.new()
	st.commit(mesh)
	return mesh


static func _emit_quad_tri(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3,
	uva: Vector2, uvb: Vector2, uvc: Vector2,
	want_n: Vector3
) -> void:
	var geo: Vector3 = (c - a).cross(b - a)
	var rev: bool = geo.dot(want_n) < 0.0
	st.set_normal(want_n)
	st.set_uv(uva)
	st.add_vertex(a)
	st.set_normal(want_n)
	st.set_uv(uvc if rev else uvb)
	st.add_vertex(c if rev else b)
	st.set_normal(want_n)
	st.set_uv(uvb if rev else uvc)
	st.add_vertex(b if rev else c)


static func _append_col(
	colliders: Array[Dictionary],
	xform: Transform3D,
	local_center: Vector3,
	size: Vector3,
	local_rot: Vector3,
	tag: String
) -> void:
	var world_center: Vector3 = xform * local_center
	var world_basis: Basis = xform.basis.orthonormalized() * Basis.from_euler(local_rot)
	var world_rot: Vector3 = world_basis.get_euler()
	if world_rot.length_squared() < 1e-8:
		world_rot = Vector3.ZERO
	colliders.append({
		"center": world_center,
		"size": size,
		"rotation": world_rot,
		"tag": tag,
	})


static func _append_transformed_colliders(
	out_colliders: Array[Dictionary],
	local_colliders: Array,
	xform: Transform3D
) -> void:
	for raw in local_colliders:
		var desc: Dictionary = raw as Dictionary
		var lc: Vector3 = desc.get("center", Vector3.ZERO) as Vector3
		var sz: Vector3 = desc.get("size", Vector3.ZERO) as Vector3
		var lr: Vector3 = desc.get("rotation", Vector3.ZERO) as Vector3
		var tag: String = String(desc.get("tag", "wall"))
		_append_col(out_colliders, xform, lc, sz, lr, tag)


func _world_to_local_safe(world_pos: Vector3) -> Vector3:
	if is_inside_tree():
		return to_local(world_pos)
	return transform.affine_inverse() * world_pos


func _local_to_world_safe(local_pos: Vector3) -> Vector3:
	if is_inside_tree():
		return to_global(local_pos)
	return transform * local_pos


static func _is_headless() -> bool:
	return DisplayServer.get_name() == "headless"
