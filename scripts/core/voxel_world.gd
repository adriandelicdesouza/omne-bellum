class_name VoxelWorldData
extends RefCounted
## Pure deterministic 3D Signed Distance Field (SDF) volumetric terrain data core (docs/13).
##
## Convention (matches Zylann VoxelMesherTransvoxel):
##   - density < 0.0 : solid ground / rock / concrete
##   - density > 0.0 : open air
##   - density == 0.0: exact terrain surface
##
## Right-handed Godot 3D meters: +Y up, -Z forward/north, +X east.
## All edits live in a compact serializable edit journal (D10, D20) and emit dirty AABBs
## so renderers only remesh touched chunks. Strictly scripts/core/ (zero higher-layer deps).

signal region_dirtied(bounds: AABB)

const SERIALIZATION_VERSION: int = 1

const MAT_GRASS: int = 0
const MAT_MUD: int = 1
const MAT_ROCK: int = 2
const MAT_ROAD: int = 3
const MAT_CONCRETE: int = 4
const MAT_SAND: int = 5
const MAT_SNOW: int = 6
const MAT_SCORCH: int = 7

const VALID_BIOMES: Array[String] = [
	"temperate",
	"alpine",
	"arid",
	"marsh",
	"winter",
]

# assumption: biomechanical relief amplitudes (meters) calibrated for infantry/armor sightlines
const BIOME_PROFILES: Dictionary = {
	"temperate": {
		"broad_amp": 14.0,
		"ridge_amp": 5.0,
		"detail_amp": 1.6,
		"base_elev": 4.0,
		"river_depth": 4.2,
		"river_width": 14.0,
		"road_width": 6.0,
		"overhang_amp": 0.0,
		"snow_line_y": 64.0,
	},
	"alpine": {
		"broad_amp": 24.0,
		"ridge_amp": 32.0,
		"detail_amp": 2.8,
		"base_elev": 12.0,
		"river_depth": 5.5,
		"river_width": 11.0,
		"road_width": 5.5,
		"overhang_amp": 0.65,
		"snow_line_y": 26.0,
	},
	"arid": {
		"broad_amp": 12.0,
		"ridge_amp": 11.0,
		"detail_amp": 1.4,
		"base_elev": 6.0,
		"river_depth": 3.5,
		"river_width": 12.0,
		"road_width": 6.0,
		"overhang_amp": 0.25,
		"snow_line_y": 120.0,
	},
	"marsh": {
		"broad_amp": 4.5,
		"ridge_amp": 1.2,
		"detail_amp": 0.7,
		"base_elev": 1.2,
		"river_depth": 2.8,
		"river_width": 18.0,
		"road_width": 5.5,
		"overhang_amp": 0.0,
		"snow_line_y": 80.0,
	},
	"winter": {
		"broad_amp": 13.0,
		"ridge_amp": 9.0,
		"detail_amp": 1.5,
		"base_elev": 5.0,
		"river_depth": 4.0,
		"river_width": 14.0,
		"road_width": 6.0,
		"overhang_amp": 0.0,
		"snow_line_y": -100.0,
	},
}

# assumption: bunker concrete casing thicknesses in meters for reinforced subterranean dugouts
const BUNKER_WALL_THICKNESS_M: float = 0.65
const BUNKER_ROOF_THICKNESS_M: float = 0.85
const BUNKER_TUNNEL_EXTRA_M: float = 2.5

@warning_ignore("shadowed_global_identifier")
var seed: int = 1944:
	set(value):
		seed = value
		_rebuild_generators()

var biome: String = "temperate":
	set(value):
		biome = value if BIOME_PROFILES.has(value) else "temperate"
		_refresh_profile()

var relief: float = 1.0:
	set(value):
		relief = maxf(value, 0.0)

var river_points: PackedVector2Array = PackedVector2Array():
	set(value):
		river_points = value
		_river_bounds = _compute_polyline_bounds(river_points, 32.0)

var road_points: PackedVector2Array = PackedVector2Array():
	set(value):
		road_points = value
		_road_bounds = _compute_polyline_bounds(road_points, 16.0)

var edits: Array[Dictionary] = []

var _profile: Dictionary = BIOME_PROFILES["temperate"]
var _noise_broad: FastNoiseLite = FastNoiseLite.new()
var _noise_ridge: FastNoiseLite = FastNoiseLite.new()
var _noise_detail: FastNoiseLite = FastNoiseLite.new()
var _noise_overhang: FastNoiseLite = FastNoiseLite.new()
var _river_bounds: Rect2 = Rect2()
var _road_bounds: Rect2 = Rect2()
var _dirty_bounds: Array[AABB] = []
var _mutex: Mutex = Mutex.new()


func _init(
	p_seed: int = 1944,
	p_biome: String = "temperate",
	p_relief: float = 1.0,
	p_river_points: PackedVector2Array = PackedVector2Array(),
	p_road_points: PackedVector2Array = PackedVector2Array()
) -> void:
	seed = p_seed
	biome = p_biome
	relief = p_relief
	river_points = p_river_points
	road_points = p_road_points
	_refresh_profile()
	_rebuild_generators()


func _refresh_profile() -> void:
	_profile = BIOME_PROFILES.get(biome, BIOME_PROFILES["temperate"])


func _rebuild_generators() -> void:
	_noise_broad.seed = seed
	_noise_broad.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_broad.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise_broad.fractal_octaves = 4
	_noise_broad.fractal_lacunarity = 2.05
	_noise_broad.fractal_gain = 0.5
	_noise_broad.frequency = 0.0022

	_noise_ridge.seed = seed + 104729
	_noise_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_noise_ridge.fractal_octaves = 3
	_noise_ridge.fractal_lacunarity = 2.1
	_noise_ridge.fractal_gain = 0.48
	_noise_ridge.frequency = 0.0036

	_noise_detail.seed = seed + 224737
	_noise_detail.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_detail.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise_detail.fractal_octaves = 3
	_noise_detail.fractal_lacunarity = 2.0
	_noise_detail.fractal_gain = 0.5
	_noise_detail.frequency = 0.018

	_noise_overhang.seed = seed + 350377
	_noise_overhang.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_overhang.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise_overhang.fractal_octaves = 2
	_noise_overhang.fractal_lacunarity = 2.0
	_noise_overhang.fractal_gain = 0.5
	_noise_overhang.frequency = 0.045


func get_biome_index() -> int:
	var idx: int = VALID_BIOMES.find(biome)
	return idx if idx >= 0 else 0


func get_snow_line_y() -> float:
	var base_snow: float = float(_profile["snow_line_y"])
	if biome == "winter":
		return base_snow
	return base_snow * maxf(relief, 0.25)


# ------------------------------------------------------------------ volumetric edit API

func carve_sphere(center: Vector3, radius: float, rim_height: float = 0.0) -> Dictionary:
	var r: float = maxf(radius, 0.25)
	var rim: float = maxf(rim_height, 0.0)
	var ext := Vector3(r * 1.7 + 1.0, r + rim + 1.5, r * 1.7 + 1.0)
	var edit: Dictionary = {
		"type": "sphere",
		"center": center,
		"radius": r,
		"rim_height": rim,
		"aabb": AABB(center - ext, ext * 2.0),
	}
	_append_edit(edit)
	return edit


func carve_trench_capsule(
	a: Vector3,
	b: Vector3,
	width: float,
	depth: float,
	parapet_height: float = 0.45
) -> Dictionary:
	var w: float = maxf(width, 0.6)
	var d: float = maxf(depth, 0.4)
	var p: float = maxf(parapet_height, 0.0)
	var half_w: float = w * 0.5
	var lo := Vector3(minf(a.x, b.x) - half_w - 2.0, minf(a.y, b.y) - d - 1.5, minf(a.z, b.z) - half_w - 2.0)
	var hi := Vector3(maxf(a.x, b.x) + half_w + 2.0, maxf(a.y, b.y) + p + 4.5, maxf(a.z, b.z) + half_w + 2.0)
	var edit: Dictionary = {
		"type": "trench",
		"a": a,
		"b": b,
		"width": w,
		"depth": d,
		"parapet_height": p,
		"aabb": AABB(lo, hi - lo),
	}
	_append_edit(edit)
	return edit


func carve_bunker_room(
	center: Vector3,
	half_extents: Vector3,
	yaw_rad: float,
	doorway_dir: Vector3
) -> Dictionary:
	var he := Vector3(
		maxf(half_extents.x, 0.75),
		maxf(half_extents.y, 0.75),
		maxf(half_extents.z, 0.75)
	)
	var dir_h := Vector3(doorway_dir.x, 0.0, doorway_dir.z)
	if dir_h.length_squared() < 1e-6:
		dir_h = Basis(Vector3.UP, yaw_rad) * Vector3.FORWARD
	else:
		dir_h = dir_h.normalized()
	var slope_y: float = clampf(doorway_dir.y, -0.5, 1.0)
	var inv_basis := Basis(Vector3.UP, -yaw_rad)
	var local_door: Vector3 = (inv_basis * dir_h).normalized()
	var ax: float = absf(local_door.x)
	var az: float = absf(local_door.z)
	var tx: float = he.x / ax if ax > 1e-4 else INF
	var tz: float = he.z / az if az > 1e-4 else INF
	var wall_dist: float = minf(tx, tz)
	var tunnel_len: float = wall_dist + BUNKER_WALL_THICKNESS_M + BUNKER_TUNNEL_EXTRA_M
	var door_half_w: float = clampf(minf(he.x, he.z) * 0.42, 0.55, 1.25)
	var outer_r: float = Vector2(he.x + BUNKER_WALL_THICKNESS_M, he.z + BUNKER_WALL_THICKNESS_M).length()
	var reach_xz: float = maxf(outer_r, tunnel_len + door_half_w) + 1.5
	var extra_up: float = maxf(0.0, slope_y * (tunnel_len - wall_dist))
	var extra_down: float = maxf(0.0, -slope_y * (tunnel_len - wall_dist))
	var lo := Vector3(
		center.x - reach_xz,
		center.y - he.y - BUNKER_ROOF_THICKNESS_M - extra_down - 1.5,
		center.z - reach_xz
	)
	var hi := Vector3(
		center.x + reach_xz,
		center.y + he.y + BUNKER_ROOF_THICKNESS_M + extra_up + 1.5,
		center.z + reach_xz
	)
	var edit: Dictionary = {
		"type": "bunker",
		"center": center,
		"half_extents": he,
		"yaw_rad": yaw_rad,
		"doorway_dir": doorway_dir,
		"dir_h": dir_h,
		"slope_y": slope_y,
		"wall_dist": wall_dist,
		"tunnel_len": tunnel_len,
		"door_half_w": door_half_w,
		"aabb": AABB(lo, hi - lo),
	}
	_append_edit(edit)
	return edit


func raise_berm(a: Vector3, b: Vector3, width: float, height: float) -> Dictionary:
	var w: float = maxf(width, 0.5)
	var h: float = maxf(height, 0.2)
	var half_w: float = w * 0.5
	var lo := Vector3(minf(a.x, b.x) - half_w - 1.5, minf(a.y, b.y) - 2.5, minf(a.z, b.z) - half_w - 1.5)
	var hi := Vector3(maxf(a.x, b.x) + half_w + 1.5, maxf(a.y, b.y) + h + 1.5, maxf(a.z, b.z) + half_w + 1.5)
	var edit: Dictionary = {
		"type": "berm",
		"a": a,
		"b": b,
		"width": w,
		"height": h,
		"aabb": AABB(lo, hi - lo),
	}
	_append_edit(edit)
	return edit


func flatten_pad(center: Vector3, radius: float, target_y: float, material_id: int = MAT_MUD) -> Dictionary:
	var r: float = maxf(radius, 0.5)
	var apron: float = clampf(r * 0.45, 2.0, 6.0)
	var outer_r: float = r + apron
	var y_span: float = maxf(absf(center.y - target_y), 16.0) + 32.0
	var lo := Vector3(center.x - outer_r - 1.0, minf(center.y, target_y) - y_span, center.z - outer_r - 1.0)
	var hi := Vector3(center.x + outer_r + 1.0, maxf(center.y, target_y) + y_span, center.z + outer_r + 1.0)
	var edit: Dictionary = {
		"type": "flatten",
		"center": center,
		"radius": r,
		"outer_radius": outer_r,
		"target_y": target_y,
		"material_id": material_id,
		"aabb": AABB(lo, hi - lo),
	}
	_append_edit(edit)
	return edit


func clear_edits() -> void:
	var prev_bounds: Array[AABB] = []
	_mutex.lock()
	for e in edits:
		prev_bounds.append(e["aabb"])
	edits.clear()
	for b in prev_bounds:
		_dirty_bounds.append(b)
	_mutex.unlock()
	for b in prev_bounds:
		region_dirtied.emit(b)


func has_dirty_bounds() -> bool:
	_mutex.lock()
	var non_empty: bool = not _dirty_bounds.is_empty()
	_mutex.unlock()
	return non_empty


func consume_dirty_bounds() -> Array[AABB]:
	_mutex.lock()
	var out: Array[AABB] = _dirty_bounds.duplicate()
	_dirty_bounds.clear()
	_mutex.unlock()
	return out


func snapshot_edits_in_aabb(box: AABB) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	_mutex.lock()
	for e in edits:
		if (e["aabb"] as AABB).intersects(box):
			result.append(e)
	_mutex.unlock()
	return result


func snapshot_all_edits() -> Array[Dictionary]:
	_mutex.lock()
	var result: Array[Dictionary] = edits.duplicate()
	_mutex.unlock()
	return result


func estimate_y_range_for_edits(local_edits: Array) -> Vector2:
	var base_max: float = (
		float(_profile["base_elev"])
		+ float(_profile["broad_amp"])
		+ float(_profile["ridge_amp"])
		+ float(_profile["detail_amp"])
	) * relief + 4.0
	var base_min: float = (
		float(_profile["base_elev"])
		- float(_profile["broad_amp"])
		- float(_profile["detail_amp"])
		- float(_profile["river_depth"])
	) * relief - 6.0
	if relief <= 0.0:
		base_max = 2.0
		base_min = -2.0
	var lo: float = base_min
	var hi: float = base_max
	for e in local_edits:
		var b: AABB = e["aabb"]
		lo = minf(lo, b.position.y)
		hi = maxf(hi, b.end.y)
	return Vector2(lo, hi)


func _append_edit(edit: Dictionary) -> void:
	var b: AABB = edit["aabb"]
	_mutex.lock()
	edits.append(edit)
	_dirty_bounds.append(b)
	_mutex.unlock()
	region_dirtied.emit(b)


# ------------------------------------------------------------------ deterministic SDF queries

func base_height_at(x: float, z: float) -> float:
	var h: float = _raw_noise_height(x, z)
	if not road_points.is_empty() and _road_bounds.has_point(Vector2(x, z)):
		var road_info: Vector3 = _polyline_nearest(Vector2(x, z), road_points)
		var d_road: float = road_info.x
		var road_half_w: float = float(_profile["road_width"]) * 0.5
		if d_road < road_half_w + 3.5:
			var road_h: float = _raw_noise_height(road_info.y, road_info.z)
			var w_road: float = 1.0 - smoothstep(road_half_w, road_half_w + 3.5, d_road)
			h = lerpf(h, road_h, w_road)
	if not river_points.is_empty() and _river_bounds.has_point(Vector2(x, z)):
		var river_info: Vector3 = _polyline_nearest(Vector2(x, z), river_points)
		var d_river: float = river_info.x
		var river_half_w: float = float(_profile["river_width"]) * 0.5
		if d_river < river_half_w * 1.8:
			var river_cut: float = float(_profile["river_depth"]) * (1.0 - smoothstep(river_half_w * 0.45, river_half_w * 1.8, d_river))
			h -= river_cut
	return h


func _raw_noise_height(x: float, z: float) -> float:
	if relief <= 0.0:
		return 0.0
	var broad: float = _noise_broad.get_noise_2d(x, z) * float(_profile["broad_amp"])
	var ridge_raw: float = clampf(1.0 - absf(_noise_ridge.get_noise_2d(x, z)), 0.0, 1.0)
	var ridge: float = ridge_raw * ridge_raw * float(_profile["ridge_amp"])
	var detail: float = _noise_detail.get_noise_2d(x, z) * float(_profile["detail_amp"])
	return (float(_profile["base_elev"]) + broad + ridge + detail) * relief


func density_at(pos: Vector3) -> float:
	var base_h: float = base_height_at(pos.x, pos.z)
	var local_edits: Array[Dictionary] = _edits_containing_point(pos)
	return density_at_with_edits(pos, base_h, local_edits)


func density_at_with_edits(pos: Vector3, base_h: float, local_edits: Array) -> float:
	var sdf: float = pos.y - base_h
	var overhang_amp: float = float(_profile["overhang_amp"]) * relief
	if overhang_amp > 0.001 and absf(sdf) < 6.0:
		# Subtle 3D rock ledges on steep alpine / mesa faces only
		var slope_x: float = base_height_at(pos.x + 2.0, pos.z) - base_height_at(pos.x - 2.0, pos.z)
		var slope_z: float = base_height_at(pos.x, pos.z + 2.0) - base_height_at(pos.x, pos.z - 2.0)
		var steep: float = smoothstep(1.8, 4.5, sqrt(slope_x * slope_x + slope_z * slope_z))
		if steep > 0.001:
			sdf += _noise_overhang.get_noise_3d(pos.x, pos.y * 1.4, pos.z) * overhang_amp * steep
	for edit in local_edits:
		sdf = _apply_edit_sdf(sdf, pos, edit)
	return sdf


func surface_y(x: float, z: float) -> float:
	var base_h: float = base_height_at(x, z)
	var col_edits: Array[Dictionary] = _edits_in_column(x, z)
	var overhang_amp: float = float(_profile["overhang_amp"]) * relief
	if col_edits.is_empty() and overhang_amp <= 0.001:
		return base_h
	var y_lo: float = base_h - 4.0
	var y_hi: float = base_h + 4.0
	for e in col_edits:
		var b: AABB = e["aabb"]
		y_lo = minf(y_lo, b.position.y - 1.0)
		y_hi = maxf(y_hi, b.end.y + 1.0)
	var step: float = 0.25
	var y_prev: float = y_hi
	var d_prev: float = density_at_with_edits(Vector3(x, y_prev, z), base_h, col_edits)
	var y_cur: float = y_hi - step
	while y_cur >= y_lo:
		var d_cur: float = density_at_with_edits(Vector3(x, y_cur, z), base_h, col_edits)
		if d_prev > 0.0 and d_cur <= 0.0:
			var lo: float = y_cur
			var hi: float = y_prev
			for _i in range(14):
				var mid: float = (lo + hi) * 0.5
				var dm: float = density_at_with_edits(Vector3(x, mid, z), base_h, col_edits)
				if dm <= 0.0:
					lo = mid
				else:
					hi = mid
			return (lo + hi) * 0.5
		y_prev = y_cur
		d_prev = d_cur
		y_cur -= step
	return base_h


func normal_at(pos: Vector3, eps: float = 0.15) -> Vector3:
	var dx: float = density_at(Vector3(pos.x + eps, pos.y, pos.z)) - density_at(Vector3(pos.x - eps, pos.y, pos.z))
	var dy: float = density_at(Vector3(pos.x, pos.y + eps, pos.z)) - density_at(Vector3(pos.x, pos.y - eps, pos.z))
	var dz: float = density_at(Vector3(pos.x, pos.y, pos.z + eps)) - density_at(Vector3(pos.x, pos.y, pos.z - eps))
	var n := Vector3(dx, dy, dz)
	return n.normalized() if n.length_squared() > 1e-10 else Vector3.UP


func is_underground(pos: Vector3) -> bool:
	var base_h: float = base_height_at(pos.x, pos.z)
	var col_edits: Array[Dictionary] = _edits_in_column(pos.x, pos.z)
	var overhang_amp: float = float(_profile["overhang_amp"]) * relief
	if col_edits.is_empty() and overhang_amp <= 0.001:
		return pos.y < base_h - 0.1
	var y_top: float = maxf(base_h + 2.0, pos.y + 12.0)
	for e in col_edits:
		y_top = maxf(y_top, (e["aabb"] as AABB).end.y + 1.0)
	var y: float = pos.y + 0.2
	while y <= y_top:
		if density_at_with_edits(Vector3(pos.x, y, pos.z), base_h, col_edits) < -0.05:
			return true
		y += 0.25
	return false


func material_id_at(pos: Vector3) -> int:
	var local_edits: Array[Dictionary] = _edits_containing_point(pos)
	for i in range(local_edits.size() - 1, -1, -1):
		var mat: int = _edit_material_at(pos, local_edits[i])
		if mat >= 0:
			return mat
	var p2 := Vector2(pos.x, pos.z)
	if not road_points.is_empty() and _road_bounds.has_point(p2):
		var road_info: Vector3 = _polyline_nearest(p2, road_points)
		if road_info.x <= float(_profile["road_width"]) * 0.5:
			return MAT_ROAD
	if not river_points.is_empty() and _river_bounds.has_point(p2):
		var river_info: Vector3 = _polyline_nearest(p2, river_points)
		if river_info.x <= float(_profile["river_width"]) * 0.58:
			return MAT_MUD if biome == "marsh" else MAT_SAND
	var n: Vector3 = normal_at(pos)
	if n.y < 0.68:
		return MAT_ROCK
	match biome:
		"winter":
			return MAT_SNOW
		"arid":
			return MAT_ROCK if n.y < 0.82 else MAT_SAND
		"alpine":
			if pos.y >= get_snow_line_y() and n.y > 0.72:
				return MAT_SNOW
			if n.y < 0.78:
				return MAT_ROCK
			return MAT_GRASS
		"marsh":
			return MAT_MUD if pos.y < 1.5 * maxf(relief, 0.2) else MAT_GRASS
		_:
			return MAT_GRASS


func road_distance_at(x: float, z: float) -> float:
	if road_points.size() < 2 or not _road_bounds.has_point(Vector2(x, z)):
		return INF
	return _polyline_nearest(Vector2(x, z), road_points).x


func river_distance_at(x: float, z: float) -> float:
	if river_points.size() < 2 or not _river_bounds.has_point(Vector2(x, z)):
		return INF
	return _polyline_nearest(Vector2(x, z), river_points).x


# ------------------------------------------------------------------ serialization (D10, D20)

func serialize() -> Dictionary:
	var river_arr: Array = []
	for pt in river_points:
		river_arr.append([pt.x, pt.y])
	var road_arr: Array = []
	for pt in road_points:
		road_arr.append([pt.x, pt.y])
	var edit_arr: Array = []
	var snap: Array[Dictionary] = snapshot_all_edits()
	for e in snap:
		var etype: String = String(e.get("type", ""))
		match etype:
			"sphere":
				var c: Vector3 = e["center"]
				edit_arr.append({
					"type": "sphere",
					"center": [c.x, c.y, c.z],
					"radius": float(e["radius"]),
					"rim_height": float(e["rim_height"]),
				})
			"trench":
				var a: Vector3 = e["a"]
				var b: Vector3 = e["b"]
				edit_arr.append({
					"type": "trench",
					"a": [a.x, a.y, a.z],
					"b": [b.x, b.y, b.z],
					"width": float(e["width"]),
					"depth": float(e["depth"]),
					"parapet_height": float(e["parapet_height"]),
				})
			"bunker":
				var c: Vector3 = e["center"]
				var he: Vector3 = e["half_extents"]
				var d: Vector3 = e["doorway_dir"]
				edit_arr.append({
					"type": "bunker",
					"center": [c.x, c.y, c.z],
					"half_extents": [he.x, he.y, he.z],
					"yaw_rad": float(e["yaw_rad"]),
					"doorway_dir": [d.x, d.y, d.z],
				})
			"berm":
				var a: Vector3 = e["a"]
				var b: Vector3 = e["b"]
				edit_arr.append({
					"type": "berm",
					"a": [a.x, a.y, a.z],
					"b": [b.x, b.y, b.z],
					"width": float(e["width"]),
					"height": float(e["height"]),
				})
			"flatten":
				var c: Vector3 = e["center"]
				edit_arr.append({
					"type": "flatten",
					"center": [c.x, c.y, c.z],
					"radius": float(e["radius"]),
					"target_y": float(e["target_y"]),
					"material_id": int(e.get("material_id", MAT_MUD)),
				})
	return {
		"version": SERIALIZATION_VERSION,
		"seed": seed,
		"biome": biome,
		"relief": relief,
		"river_points": river_arr,
		"road_points": road_arr,
		"edits": edit_arr,
	}


func deserialize(data: Dictionary) -> void:
	clear_edits()
	seed = int(data.get("seed", 1944))
	biome = String(data.get("biome", "temperate"))
	relief = float(data.get("relief", 1.0))
	river_points = _decode_vec2_array(data.get("river_points", []))
	road_points = _decode_vec2_array(data.get("road_points", []))
	var raw_edits: Variant = data.get("edits", [])
	if raw_edits is Array:
		for item in raw_edits:
			if not (item is Dictionary):
				continue
			var e: Dictionary = item
			var etype: String = String(e.get("type", ""))
			match etype:
				"sphere":
					carve_sphere(
						_decode_vec3(e.get("center", [0.0, 0.0, 0.0])),
						float(e.get("radius", 2.0)),
						float(e.get("rim_height", 0.0))
					)
				"trench":
					carve_trench_capsule(
						_decode_vec3(e.get("a", [0.0, 0.0, 0.0])),
						_decode_vec3(e.get("b", [0.0, 0.0, 4.0])),
						float(e.get("width", 1.4)),
						float(e.get("depth", 1.3)),
						float(e.get("parapet_height", 0.45))
					)
				"bunker":
					carve_bunker_room(
						_decode_vec3(e.get("center", [0.0, -2.5, 0.0])),
						_decode_vec3(e.get("half_extents", [2.5, 1.2, 2.5])),
						float(e.get("yaw_rad", 0.0)),
						_decode_vec3(e.get("doorway_dir", [0.0, 0.0, 1.0]))
					)
				"berm":
					raise_berm(
						_decode_vec3(e.get("a", [0.0, 0.0, 0.0])),
						_decode_vec3(e.get("b", [0.0, 0.0, 4.0])),
						float(e.get("width", 2.0)),
						float(e.get("height", 1.2))
					)
				"flatten":
					flatten_pad(
						_decode_vec3(e.get("center", [0.0, 0.0, 0.0])),
						float(e.get("radius", 6.0)),
						float(e.get("target_y", 0.0)),
						int(e.get("material_id", MAT_MUD))
					)


# ------------------------------------------------------------------ internal SDF operators

func _edits_containing_point(pos: Vector3) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	_mutex.lock()
	for e in edits:
		var b: AABB = e["aabb"]
		if (
			pos.x >= b.position.x and pos.x <= b.end.x
			and pos.y >= b.position.y and pos.y <= b.end.y
			and pos.z >= b.position.z and pos.z <= b.end.z
		):
			result.append(e)
	_mutex.unlock()
	return result


func _edits_in_column(x: float, z: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	_mutex.lock()
	for e in edits:
		var b: AABB = e["aabb"]
		if x >= b.position.x and x <= b.end.x and z >= b.position.z and z <= b.end.z:
			result.append(e)
	_mutex.unlock()
	return result


func _apply_edit_sdf(sdf: float, pos: Vector3, edit: Dictionary) -> float:
	var b: AABB = edit["aabb"]
	if (
		pos.x < b.position.x or pos.x > b.end.x
		or pos.y < b.position.y or pos.y > b.end.y
		or pos.z < b.position.z or pos.z > b.end.z
	):
		return sdf
	var etype: String = String(edit["type"])
	match etype:
		"sphere":
			return _sdf_sphere(sdf, pos, edit)
		"trench":
			return _sdf_trench(sdf, pos, edit)
		"bunker":
			return _sdf_bunker(sdf, pos, edit)
		"berm":
			return _sdf_berm(sdf, pos, edit)
		"flatten":
			return _sdf_flatten(sdf, pos, edit)
	return sdf


func _sdf_sphere(sdf: float, pos: Vector3, edit: Dictionary) -> float:
	var center: Vector3 = edit["center"]
	var r: float = float(edit["radius"])
	var rim_h: float = float(edit["rim_height"])
	var out: float = sdf
	if rim_h > 0.0:
		var horiz: float = Vector2(pos.x - center.x, pos.z - center.z).length()
		var t: float = (horiz - r * 1.18) / (r * 0.42)
		if absf(t) < 1.0 and absf(pos.y - center.y) < r + rim_h + 1.5:
			var w: float = 1.0 - t * t
			out -= rim_h * w * w
	var d: float = pos.distance_to(center)
	return maxf(out, r - d)


func _sdf_trench(sdf: float, pos: Vector3, edit: Dictionary) -> float:
	var a: Vector3 = edit["a"]
	var b: Vector3 = edit["b"]
	var half_w: float = float(edit["width"]) * 0.5
	var depth: float = float(edit["depth"])
	var parapet_h: float = float(edit["parapet_height"])
	var seg_info: Vector2 = _segment_2d_dist_and_t(
		Vector2(pos.x, pos.z),
		Vector2(a.x, a.z),
		Vector2(b.x, b.z)
	)
	var horiz: float = seg_info.x
	var ref_y: float = lerpf(a.y, b.y, seg_info.y)
	var out: float = sdf
	if parapet_h > 0.0 and absf(pos.y - ref_y) < depth + parapet_h + 2.0:
		var t: float = (horiz - (half_w + 0.65)) / 0.75
		if absf(t) < 1.0:
			var w: float = 1.0 - t * t
			out -= parapet_h * w * w
	var dx: float = horiz - half_w
	var dy_floor: float = (ref_y - depth) - pos.y
	var dy_top: float = pos.y - (ref_y + parapet_h + 4.0)
	var dy: float = maxf(dy_floor, dy_top)
	var qx: float = maxf(dx, 0.0)
	var qy: float = maxf(dy, 0.0)
	var sd_cut: float = sqrt(qx * qx + qy * qy) + minf(maxf(dx, dy), 0.0)
	return maxf(out, -sd_cut)


func _sdf_bunker(sdf: float, pos: Vector3, edit: Dictionary) -> float:
	var center: Vector3 = edit["center"]
	var he: Vector3 = edit["half_extents"]
	var yaw_rad: float = float(edit["yaw_rad"])
	var dir_h: Vector3 = edit["dir_h"]
	var slope_y: float = float(edit["slope_y"])
	var wall_dist: float = float(edit["wall_dist"])
	var tunnel_len: float = float(edit["tunnel_len"])
	var door_half_w: float = float(edit["door_half_w"])

	var rel: Vector3 = pos - center
	var local_p: Vector3 = Basis(Vector3.UP, -yaw_rad) * rel
	var shell_he := Vector3(
		he.x + BUNKER_WALL_THICKNESS_M,
		he.y + BUNKER_ROOF_THICKNESS_M,
		he.z + BUNKER_WALL_THICKNESS_M
	)
	var sd_shell: float = _sd_box(local_p, shell_he)
	var out: float = minf(sdf, sd_shell)

	var sd_room: float = _sd_box(local_p, he)
	out = maxf(out, -sd_room)

	var door_right: Vector3 = Vector3.UP.cross(dir_h).normalized()
	var along: float = rel.dot(dir_h)
	var across: float = rel.dot(door_right)
	var y_bot: float = center.y - he.y
	var y_top: float = minf(center.y + he.y * 0.78, y_bot + 2.2)
	y_top = maxf(y_top, center.y + 0.35)
	var ramp_y: float = maxf(0.0, along - wall_dist) * slope_y
	var tunnel_mid_y: float = (y_bot + y_top) * 0.5 + ramp_y
	var tunnel_half_y: float = (y_top - y_bot) * 0.5
	var tunnel_half_s: float = tunnel_len * 0.5
	var sd_tunnel: float = _sd_box(
		Vector3(across, pos.y - tunnel_mid_y, along - tunnel_half_s),
		Vector3(door_half_w, tunnel_half_y, tunnel_half_s)
	)
	return maxf(out, -sd_tunnel)


func _sdf_berm(sdf: float, pos: Vector3, edit: Dictionary) -> float:
	var a: Vector3 = edit["a"]
	var b: Vector3 = edit["b"]
	var half_w: float = float(edit["width"]) * 0.5
	var height: float = float(edit["height"])
	var seg_info: Vector2 = _segment_2d_dist_and_t(
		Vector2(pos.x, pos.z),
		Vector2(a.x, a.z),
		Vector2(b.x, b.z)
	)
	var horiz: float = seg_info.x
	var ref_y: float = lerpf(a.y, b.y, seg_info.y)
	var sd_berm: float
	if horiz < half_w:
		var u: float = horiz / half_w
		var profile: float = 1.0 - u * u * (3.0 - 2.0 * u)
		var top_y: float = ref_y + height * profile
		var dy_top: float = pos.y - top_y
		var dy_bot: float = (ref_y - 1.5) - pos.y
		sd_berm = maxf(dy_top, dy_bot)
	else:
		var dx: float = horiz - half_w
		var dy_above: float = maxf(pos.y - ref_y, 0.0)
		var dy_below: float = maxf((ref_y - 1.5) - pos.y, 0.0)
		var dy_out: float = maxf(dy_above, dy_below)
		sd_berm = sqrt(dx * dx + dy_out * dy_out)
	return minf(sdf, sd_berm)


func _sdf_flatten(sdf: float, pos: Vector3, edit: Dictionary) -> float:
	var center: Vector3 = edit["center"]
	var r: float = float(edit["radius"])
	var outer_r: float = float(edit["outer_radius"])
	var target_y: float = float(edit["target_y"])
	var horiz: float = Vector2(pos.x - center.x, pos.z - center.z).length()
	if horiz >= outer_r:
		return sdf
	var w: float = 1.0
	if horiz > r:
		var t: float = (horiz - r) / maxf(outer_r - r, 0.001)
		w = 1.0 - t * t * (3.0 - 2.0 * t)
	var sd_flat: float = pos.y - target_y
	return lerpf(sdf, sd_flat, w)


func _edit_material_at(pos: Vector3, edit: Dictionary) -> int:
	var etype: String = String(edit["type"])
	match etype:
		"sphere":
			var center: Vector3 = edit["center"]
			var r: float = float(edit["radius"])
			var d: float = pos.distance_to(center)
			if d <= r * 1.08:
				return MAT_SCORCH
			var horiz: float = Vector2(pos.x - center.x, pos.z - center.z).length()
			if horiz <= r * 1.55 and absf(pos.y - center.y) <= r + float(edit["rim_height"]) + 0.6:
				return MAT_MUD
		"bunker":
			var center: Vector3 = edit["center"]
			var he: Vector3 = edit["half_extents"]
			var yaw_rad: float = float(edit["yaw_rad"])
			var local_p: Vector3 = Basis(Vector3.UP, -yaw_rad) * (pos - center)
			var shell_he := Vector3(
				he.x + BUNKER_WALL_THICKNESS_M + 0.15,
				he.y + BUNKER_ROOF_THICKNESS_M + 0.15,
				he.z + BUNKER_WALL_THICKNESS_M + 0.15
			)
			if _sd_box(local_p, shell_he) <= 0.0:
				return MAT_CONCRETE
		"trench":
			var a: Vector3 = edit["a"]
			var b: Vector3 = edit["b"]
			var half_w: float = float(edit["width"]) * 0.5
			var seg_info: Vector2 = _segment_2d_dist_and_t(
				Vector2(pos.x, pos.z),
				Vector2(a.x, a.z),
				Vector2(b.x, b.z)
			)
			var ref_y: float = lerpf(a.y, b.y, seg_info.y)
			if seg_info.x <= half_w + 1.35 and pos.y >= ref_y - float(edit["depth"]) - 0.35 and pos.y <= ref_y + float(edit["parapet_height"]) + 0.45:
				return MAT_MUD
		"berm":
			var a: Vector3 = edit["a"]
			var b: Vector3 = edit["b"]
			var half_w: float = float(edit["width"]) * 0.5
			var seg_info: Vector2 = _segment_2d_dist_and_t(
				Vector2(pos.x, pos.z),
				Vector2(a.x, a.z),
				Vector2(b.x, b.z)
			)
			var ref_y: float = lerpf(a.y, b.y, seg_info.y)
			if seg_info.x <= half_w + 0.15 and pos.y >= ref_y - 0.25 and pos.y <= ref_y + float(edit["height"]) + 0.35:
				return MAT_MUD
		"flatten":
			var center: Vector3 = edit["center"]
			var r: float = float(edit["radius"])
			var target_y: float = float(edit["target_y"])
			if Vector2(pos.x - center.x, pos.z - center.z).length() <= r and absf(pos.y - target_y) <= 0.65:
				return int(edit.get("material_id", MAT_MUD))
	return -1


# ------------------------------------------------------------------ math helpers

static func _sd_box(p: Vector3, b: Vector3) -> float:
	var q: Vector3 = p.abs() - b
	return Vector3(maxf(q.x, 0.0), maxf(q.y, 0.0), maxf(q.z, 0.0)).length() + minf(maxf(q.x, maxf(q.y, q.z)), 0.0)


static func _segment_2d_dist_and_t(p: Vector2, a: Vector2, b: Vector2) -> Vector2:
	var ab: Vector2 = b - a
	var len_sq: float = ab.length_squared()
	var t: float = 0.0
	if len_sq > 1e-8:
		t = clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	var cp: Vector2 = a + ab * t
	return Vector2(p.distance_to(cp), t)


static func _polyline_nearest(p: Vector2, pts: PackedVector2Array) -> Vector3:
	if pts.is_empty():
		return Vector3(INF, p.x, p.y)
	if pts.size() == 1:
		return Vector3(p.distance_to(pts[0]), pts[0].x, pts[0].y)
	var best_sq: float = INF
	var best_cp: Vector2 = pts[0]
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var ab: Vector2 = b - a
		var len_sq: float = ab.length_squared()
		var t: float = 0.0
		if len_sq > 1e-8:
			t = clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
		var cp: Vector2 = a + ab * t
		var d_sq: float = p.distance_squared_to(cp)
		if d_sq < best_sq:
			best_sq = d_sq
			best_cp = cp
	return Vector3(sqrt(best_sq), best_cp.x, best_cp.y)


static func _compute_polyline_bounds(pts: PackedVector2Array, pad: float) -> Rect2:
	if pts.is_empty():
		return Rect2()
	var lo: Vector2 = pts[0]
	var hi: Vector2 = pts[0]
	for pt in pts:
		lo = lo.min(pt)
		hi = hi.max(pt)
	lo -= Vector2(pad, pad)
	hi += Vector2(pad, pad)
	return Rect2(lo, hi - lo)


static func _decode_vec3(v: Variant) -> Vector3:
	if v is Vector3:
		return v
	if v is Array and (v as Array).size() >= 3:
		var arr: Array = v
		return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	return Vector3.ZERO


static func _decode_vec2_array(v: Variant) -> PackedVector2Array:
	var out := PackedVector2Array()
	if v is PackedVector2Array:
		return v
	if v is Array:
		for item in v:
			if item is Vector2:
				out.append(item)
			elif item is Array and (item as Array).size() >= 2:
				var pair: Array = item
				out.append(Vector2(float(pair[0]), float(pair[1])))
	return out
