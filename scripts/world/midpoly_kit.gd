class_name MidPolyKit
extends RefCounted
## Mid-poly PBR procedural mesh and collider builder for Omne Bellum (A1).
## Uses multi-surface SurfaceTools with face-weighted / smooth normals, box-projected
## or cylindrical UVs, and MikkTSpace tangents to generate beveled architectural shells,
## staggered sandbags, enterable walls with exact BoxShape3D openings, modular Foxhole
## bunker modules (T1-T3), supply props, wheels, and stepped gun barrels.

const BUNKER_KINDS: Array[String] = [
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

const BUNKER_SIZE: float = 5.0
const BUNKER_HEIGHT: float = 2.85
const DEFAULT_UV_SCALE: float = 0.5


## Multi-material SurfaceTool accumulator producing a single multi-surface ArrayMesh
## with tangents and assigned PBR materials per surface.
class SurfaceBatch extends RefCounted:
	var _tools: Array[SurfaceTool] = []
	var _mats: Array[Material] = []
	var _has_verts: Array[bool] = []
	var _index_by_id: Dictionary = {}

	func get_st(mat: Material) -> SurfaceTool:
		var resolved: Material = mat if mat != null else PBRMaterials.get_mat("concrete_reinforced")
		var key: int = resolved.get_instance_id()
		if _index_by_id.has(key):
			return _tools[int(_index_by_id[key])]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var idx: int = _tools.size()
		_tools.append(st)
		_mats.append(resolved)
		_has_verts.append(false)
		_index_by_id[key] = idx
		return st

	func mark_verts(mat: Material) -> void:
		var resolved: Material = mat if mat != null else PBRMaterials.get_mat("concrete_reinforced")
		var key: int = resolved.get_instance_id()
		if _index_by_id.has(key):
			_has_verts[int(_index_by_id[key])] = true

	func commit() -> ArrayMesh:
		var mesh := ArrayMesh.new()
		for i in range(_tools.size()):
			var st: SurfaceTool = _tools[i]
			if not (_has_verts[i] or st.has_meta(&"_mpk_has_verts")):
				# External callers may emit vertices via st.add_vertex() directly without MidPolyKit helpers;
				# fall back to checking emptiness only when not already marked populated.
				var probe: Array = st.commit_to_arrays()
				if probe.is_empty() or probe[Mesh.ARRAY_VERTEX] == null:
					continue
				if (probe[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
					continue
				_has_verts[i] = true
			st.generate_tangents()
			st.set_material(_mats[i])
			st.commit(mesh)
		return mesh


# ------------------------------------------------------------------ core primitives

## Emits a watertight 26-face chamfered/beveled cuboid (6 flat faces, 12 edge bevels,
## 8 triangular corner bevels = 44 triangles / 132 vertices) with face-weighted edge
## normals and right-side-up box-projected UVs into `st`.
static func beveled_box(
	st: SurfaceTool,
	center: Vector3,
	size: Vector3,
	bevel: float = 0.04,
	xform: Transform3D = Transform3D.IDENTITY
) -> void:
	_beveled_box_uv(st, center, size, bevel, xform, DEFAULT_UV_SCALE)


static func _beveled_box_uv(
	st: SurfaceTool,
	center: Vector3,
	size: Vector3,
	bevel: float,
	xform: Transform3D,
	uv_scale: float
) -> void:
	var hx: float = maxf(size.x * 0.5, 0.0005)
	var hy: float = maxf(size.y * 0.5, 0.0005)
	var hz: float = maxf(size.z * 0.5, 0.0005)
	var b: float = clampf(bevel, 0.0, minf(hx, minf(hy, hz)) * 0.85)

	var is_ident: bool = xform == Transform3D.IDENTITY
	var n_basis: Basis = Basis.IDENTITY
	var flip_winding: bool = false
	if not is_ident:
		var det: float = xform.basis.determinant()
		flip_winding = det < 0.0
		if absf(det) > 1e-9:
			n_basis = xform.basis.inverse().transposed()
		else:
			n_basis = xform.basis

	if b < 0.0005:
		_emit_plain_box(st, center, Vector3(hx, hy, hz), xform, n_basis, is_ident, flip_winding, uv_scale)
		return

	var ix: float = hx - b
	var iy: float = hy - b
	var iz: float = hz - b

	# 1. Six main flat faces (12 triangles)
	_emit_quad_xform(st,
		Vector3(hx, -iy, -iz), Vector3(hx, iy, -iz), Vector3(hx, iy, iz), Vector3(hx, -iy, iz),
		Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT,
		Vector3.RIGHT, center, xform, n_basis, is_ident, flip_winding, uv_scale)
	_emit_quad_xform(st,
		Vector3(-hx, -iy, iz), Vector3(-hx, iy, iz), Vector3(-hx, iy, -iz), Vector3(-hx, -iy, -iz),
		Vector3.LEFT, Vector3.LEFT, Vector3.LEFT, Vector3.LEFT,
		Vector3.LEFT, center, xform, n_basis, is_ident, flip_winding, uv_scale)
	_emit_quad_xform(st,
		Vector3(-ix, hy, -iz), Vector3(ix, hy, -iz), Vector3(ix, hy, iz), Vector3(-ix, hy, iz),
		Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP,
		Vector3.UP, center, xform, n_basis, is_ident, flip_winding, uv_scale)
	_emit_quad_xform(st,
		Vector3(-ix, -hy, iz), Vector3(ix, -hy, iz), Vector3(ix, -hy, -iz), Vector3(-ix, -hy, -iz),
		Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN,
		Vector3.DOWN, center, xform, n_basis, is_ident, flip_winding, uv_scale)
	_emit_quad_xform(st,
		Vector3(-ix, iy, hz), Vector3(ix, iy, hz), Vector3(ix, -iy, hz), Vector3(-ix, -iy, hz),
		Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK,
		Vector3.BACK, center, xform, n_basis, is_ident, flip_winding, uv_scale)
	_emit_quad_xform(st,
		Vector3(ix, iy, -hz), Vector3(-ix, iy, -hz), Vector3(-ix, -iy, -hz), Vector3(ix, -iy, -hz),
		Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD,
		Vector3.FORWARD, center, xform, n_basis, is_ident, flip_winding, uv_scale)

	# 2. Twelve 45-degree edge chamfers with subtle face-weighted normal blend (24 triangles)
	for sy in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var want_x := Vector3(0.0, sy, sz).normalized()
			var ny_w := want_x.lerp(Vector3(0.0, sy, 0.0), 0.30).normalized()
			var nz_w := want_x.lerp(Vector3(0.0, 0.0, sz), 0.30).normalized()
			_emit_quad_xform(st,
				Vector3(-ix, sy * hy, sz * iz), Vector3(ix, sy * hy, sz * iz),
				Vector3(ix, sy * iy, sz * hz), Vector3(-ix, sy * iy, sz * hz),
				ny_w, ny_w, nz_w, nz_w,
				want_x, center, xform, n_basis, is_ident, flip_winding, uv_scale)

	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var want_y := Vector3(sx, 0.0, sz).normalized()
			var nx_w := want_y.lerp(Vector3(sx, 0.0, 0.0), 0.30).normalized()
			var nz_w := want_y.lerp(Vector3(0.0, 0.0, sz), 0.30).normalized()
			_emit_quad_xform(st,
				Vector3(sx * hx, -iy, sz * iz), Vector3(sx * hx, iy, sz * iz),
				Vector3(sx * ix, iy, sz * hz), Vector3(sx * ix, -iy, sz * hz),
				nx_w, nx_w, nz_w, nz_w,
				want_y, center, xform, n_basis, is_ident, flip_winding, uv_scale)

	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var want_z := Vector3(sx, sy, 0.0).normalized()
			var nx_w := want_z.lerp(Vector3(sx, 0.0, 0.0), 0.30).normalized()
			var ny_w := want_z.lerp(Vector3(0.0, sy, 0.0), 0.30).normalized()
			_emit_quad_xform(st,
				Vector3(sx * hx, sy * iy, -iz), Vector3(sx * hx, sy * iy, iz),
				Vector3(sx * ix, sy * hy, iz), Vector3(sx * ix, sy * hy, -iz),
				nx_w, nx_w, ny_w, ny_w,
				want_z, center, xform, n_basis, is_ident, flip_winding, uv_scale)

	# 3. Eight triangular corner bevels (8 triangles)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var want_c := Vector3(sx, sy, sz).normalized()
				var px := Vector3(sx * hx, sy * iy, sz * iz)
				var py := Vector3(sx * ix, sy * hy, sz * iz)
				var pz := Vector3(sx * ix, sy * iy, sz * hz)
				var n_px := want_c.lerp(Vector3(sx, 0.0, 0.0), 0.25).normalized()
				var n_py := want_c.lerp(Vector3(0.0, sy, 0.0), 0.25).normalized()
				var n_pz := want_c.lerp(Vector3(0.0, 0.0, sz), 0.25).normalized()
				_emit_tri_xform(st, px, py, pz, n_px, n_py, n_pz,
					want_c, center, xform, n_basis, is_ident, flip_winding, uv_scale)


## Emits a smooth tapered cylinder/frustum with `rings` axial divisions, slope-exact
## smooth side normals, cylindrical UVs, and planar end caps into `st`.
static func cylinder_ringed(
	st: SurfaceTool,
	base: Vector3,
	axis: Vector3,
	r_bottom: float,
	r_top: float,
	length: float,
	segs: int = 16,
	rings: int = 2
) -> void:
	_cylinder_ringed_uv(st, base, axis, r_bottom, r_top, length, segs, rings, true, true, DEFAULT_UV_SCALE)


static func _cylinder_ringed_uv(
	st: SurfaceTool,
	base: Vector3,
	axis: Vector3,
	r_bottom: float,
	r_top: float,
	length: float,
	segs: int,
	rings: int,
	cap_bottom: bool,
	cap_top: bool,
	uv_scale: float
) -> void:
	var len_safe: float = maxf(length, 1e-4)
	var ax: Vector3 = axis.normalized() if axis.length_squared() > 1e-8 else Vector3.UP
	var ref: Vector3 = Vector3.UP if absf(ax.y) < 0.9 else Vector3.RIGHT
	var u: Vector3 = ref.cross(ax).normalized()
	var v: Vector3 = ax.cross(u).normalized()

	var s_cnt: int = maxi(6, segs)
	var r_cnt: int = maxi(1, rings)
	var rb: float = maxf(r_bottom, 0.0)
	var rt: float = maxf(r_top, 0.0)
	var slope: float = (rb - rt) / len_safe
	var circ_uv: float = maxf(0.15, TAU * (rb + rt) * 0.5 * uv_scale)

	for ri in range(r_cnt):
		var t0: float = float(ri) / float(r_cnt)
		var t1: float = float(ri + 1) / float(r_cnt)
		var r0: float = lerpf(rb, rt, t0)
		var r1: float = lerpf(rb, rt, t1)
		var c0: Vector3 = base + ax * (len_safe * t0)
		var c1: Vector3 = base + ax * (len_safe * t1)
		var v0: float = len_safe * t0 * uv_scale
		var v1: float = len_safe * t1 * uv_scale

		for si in range(s_cnt):
			var a0: float = TAU * float(si) / float(s_cnt)
			var a1: float = TAU * float(si + 1) / float(s_cnt)
			var d0: Vector3 = u * cos(a0) + v * sin(a0)
			var d1: Vector3 = u * cos(a1) + v * sin(a1)
			var n0: Vector3 = (d0 + ax * slope).normalized()
			var n1: Vector3 = (d1 + ax * slope).normalized()
			var want: Vector3 = (n0 + n1).normalized()

			var p00: Vector3 = c0 + d0 * r0
			var p01: Vector3 = c0 + d1 * r0
			var p11: Vector3 = c1 + d1 * r1
			var p10: Vector3 = c1 + d0 * r1

			var u0: float = (float(si) / float(s_cnt)) * circ_uv
			var u1: float = (float(si + 1) / float(s_cnt)) * circ_uv

			if r0 > 1e-5:
				_emit_tri_direct(st, p00, p01, p11, n0, n1, n1, Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), want)
			if r1 > 1e-5:
				_emit_tri_direct(st, p00, p11, p10, n0, n1, n0, Vector2(u0, v0), Vector2(u1, v1), Vector2(u0, v1), want)

	if cap_bottom and rb > 1e-4:
		var nb: Vector3 = -ax
		var uv_c := Vector2(0.5, 0.5)
		for si in range(s_cnt):
			var a0: float = TAU * float(si) / float(s_cnt)
			var a1: float = TAU * float(si + 1) / float(s_cnt)
			var p0: Vector3 = base + (u * cos(a0) + v * sin(a0)) * rb
			var p1: Vector3 = base + (u * cos(a1) + v * sin(a1)) * rb
			var uv0 := Vector2(0.5 + cos(a0) * rb * uv_scale, 0.5 + sin(a0) * rb * uv_scale)
			var uv1 := Vector2(0.5 + cos(a1) * rb * uv_scale, 0.5 + sin(a1) * rb * uv_scale)
			_emit_tri_direct(st, base, p1, p0, nb, nb, nb, uv_c, uv1, uv0, nb)

	if cap_top and rt > 1e-4:
		var nt: Vector3 = ax
		var top_c: Vector3 = base + ax * len_safe
		var uv_c := Vector2(0.5, 0.5)
		for si in range(s_cnt):
			var a0: float = TAU * float(si) / float(s_cnt)
			var a1: float = TAU * float(si + 1) / float(s_cnt)
			var p0: Vector3 = top_c + (u * cos(a0) + v * sin(a0)) * rt
			var p1: Vector3 = top_c + (u * cos(a1) + v * sin(a1)) * rt
			var uv0 := Vector2(0.5 + cos(a0) * rt * uv_scale, 0.5 + sin(a0) * rt * uv_scale)
			var uv1 := Vector2(0.5 + cos(a1) * rt * uv_scale, 0.5 + sin(a1) * rt * uv_scale)
			_emit_tri_direct(st, top_c, p0, p1, nt, nt, nt, uv_c, uv0, uv1, nt)


## Profiled surface of revolution around `axis` starting at `origin`.
## `profile` is an Array of Vector2(axial_dist, radius). Supports sharp flanges and hollow bores.
static func _lathe_profile(
	st: SurfaceTool,
	origin: Vector3,
	axis: Vector3,
	profile: Array,
	segs: int,
	cap_start: bool,
	cap_end: bool,
	uv_scale: float
) -> void:
	if profile.size() < 2:
		return
	var ax: Vector3 = axis.normalized() if axis.length_squared() > 1e-8 else Vector3.UP
	var ref: Vector3 = Vector3.UP if absf(ax.y) < 0.9 else Vector3.RIGHT
	var u: Vector3 = ref.cross(ax).normalized()
	var v: Vector3 = ax.cross(u).normalized()
	var s_cnt: int = maxi(6, segs)

	var v_acc: float = 0.0
	for k in range(profile.size() - 1):
		var pr0: Vector2 = profile[k]
		var pr1: Vector2 = profile[k + 1]
		var dz: float = pr1.x - pr0.x
		var dr: float = pr1.y - pr0.y
		var seg_len: float = sqrt(dz * dz + dr * dr)
		if seg_len < 1e-6:
			continue

		# Outward 2D profile normal in (axial, radial) coordinates
		var n_ax: float = -dr / seg_len
		var n_rad: float = dz / seg_len

		var c0: Vector3 = origin + ax * pr0.x
		var c1: Vector3 = origin + ax * pr1.x
		var r0: float = maxf(pr0.y, 0.0)
		var r1: float = maxf(pr1.y, 0.0)
		var circ_uv: float = maxf(0.15, TAU * (r0 + r1) * 0.5 * uv_scale)
		var v0: float = v_acc * uv_scale
		v_acc += seg_len
		var v1: float = v_acc * uv_scale

		for si in range(s_cnt):
			var a0: float = TAU * float(si) / float(s_cnt)
			var a1: float = TAU * float(si + 1) / float(s_cnt)
			var d0: Vector3 = u * cos(a0) + v * sin(a0)
			var d1: Vector3 = u * cos(a1) + v * sin(a1)

			var n0: Vector3 = (d0 * n_rad + ax * n_ax).normalized()
			var n1: Vector3 = (d1 * n_rad + ax * n_ax).normalized()
			var want: Vector3 = (n0 + n1).normalized()
			if want.length_squared() < 1e-6:
				want = n0

			var p00: Vector3 = c0 + d0 * r0
			var p01: Vector3 = c0 + d1 * r0
			var p11: Vector3 = c1 + d1 * r1
			var p10: Vector3 = c1 + d0 * r1

			var u0: float = (float(si) / float(s_cnt)) * circ_uv
			var u1: float = (float(si + 1) / float(s_cnt)) * circ_uv

			if r0 > 1e-5:
				_emit_tri_direct(st, p00, p01, p11, n0, n1, n1, Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), want)
			if r1 > 1e-5:
				_emit_tri_direct(st, p00, p11, p10, n0, n1, n0, Vector2(u0, v0), Vector2(u1, v1), Vector2(u0, v1), want)

	if cap_start:
		var ps: Vector2 = profile[0]
		if ps.y > 1e-4:
			var cs: Vector3 = origin + ax * ps.x
			var ns: Vector3 = -ax
			for si in range(s_cnt):
				var a0: float = TAU * float(si) / float(s_cnt)
				var a1: float = TAU * float(si + 1) / float(s_cnt)
				var p0: Vector3 = cs + (u * cos(a0) + v * sin(a0)) * ps.y
				var p1: Vector3 = cs + (u * cos(a1) + v * sin(a1)) * ps.y
				_emit_tri_direct(st, cs, p1, p0, ns, ns, ns,
					Vector2(0.5, 0.5),
					Vector2(0.5 + cos(a1) * ps.y * uv_scale, 0.5 + sin(a1) * ps.y * uv_scale),
					Vector2(0.5 + cos(a0) * ps.y * uv_scale, 0.5 + sin(a0) * ps.y * uv_scale),
					ns)

	if cap_end:
		var pe: Vector2 = profile[profile.size() - 1]
		if pe.y > 1e-4:
			var ce: Vector3 = origin + ax * pe.x
			var ne: Vector3 = ax
			for si in range(s_cnt):
				var a0: float = TAU * float(si) / float(s_cnt)
				var a1: float = TAU * float(si + 1) / float(s_cnt)
				var p0: Vector3 = ce + (u * cos(a0) + v * sin(a0)) * pe.y
				var p1: Vector3 = ce + (u * cos(a1) + v * sin(a1)) * pe.y
				_emit_tri_direct(st, ce, p0, p1, ne, ne, ne,
					Vector2(0.5, 0.5),
					Vector2(0.5 + cos(a0) * pe.y * uv_scale, 0.5 + sin(a0) * pe.y * uv_scale),
					Vector2(0.5 + cos(a1) * pe.y * uv_scale, 0.5 + sin(a1) * pe.y * uv_scale),
					ne)


# ------------------------------------------------------------------ vehicle & weapon assemblies

## Mid-poly vehicle wheel centered at origin with axle along X: beveled tire shoulder,
## 3D outer tread lugs, recessed steel dish rim, angled beveled spokes, and lug bolts.
static func wheel_assembly(
	tire_mat: Variant,
	rim_mat: Variant,
	radius: float,
	width: float,
	spokes: int = 6
) -> ArrayMesh:
	var batch := SurfaceBatch.new()
	var m_tire: Material = _resolve_mat(tire_mat, "rubber_tread")
	var m_rim: Material = _resolve_mat(rim_mat, "armor_olive")
	var m_bolt: Material = PBRMaterials.get_mat("gunmetal_dark")

	var rad: float = maxf(radius, 0.08)
	var wid: float = maxf(width, 0.05)
	var hw: float = wid * 0.5
	var rim_r: float = rad * 0.56
	var spoke_cnt: int = maxi(3, spokes)

	# 1. Profiled beveled tire carcass around X axis
	var st_tire: SurfaceTool = batch.get_st(m_tire)
	var tire_prof: Array = [
		Vector2(-hw * 0.78, rim_r * 0.96),
		Vector2(-hw * 0.94, rim_r * 1.12),
		Vector2(-hw, rad * 0.84),
		Vector2(-hw * 0.86, rad * 0.975),
		Vector2(-hw * 0.72, rad),
		Vector2(hw * 0.72, rad),
		Vector2(hw * 0.86, rad * 0.975),
		Vector2(hw, rad * 0.84),
		Vector2(hw * 0.94, rim_r * 1.12),
		Vector2(hw * 0.78, rim_r * 0.96),
	]
	_lathe_profile(st_tire, Vector3.ZERO, Vector3.RIGHT, tire_prof, 20, false, false, 1.4)

	# Physical staggered 3D tire tread blocks on outer circumference
	var lug_cnt: int = 18
	var lug_h: float = maxf(0.008, rad * 0.026)
	var lug_len: float = TAU * rad / float(lug_cnt) * 0.48
	for i in range(lug_cnt):
		var ang: float = TAU * float(i) / float(lug_cnt)
		var side_shift: float = (wid * 0.16) if (i % 2 == 0) else (-wid * 0.16)
		var pos_yz := Vector3(side_shift, cos(ang) * (rad + lug_h * 0.35), sin(ang) * (rad + lug_h * 0.35))
		var rot_b := Basis(Vector3.RIGHT, ang) * Basis(Vector3.UP, 0.24 if (i % 2 == 0) else -0.24)
		_beveled_box_uv(st_tire, Vector3.ZERO, Vector3(wid * 0.42, lug_h, lug_len), lug_h * 0.28, Transform3D(rot_b, pos_yz), 2.0)

	# 2. Recessed steel wheel rim, inner dish barrel, and hub boss (outward-facing both sides)
	var st_rim: SurfaceTool = batch.get_st(m_rim)
	var left_rim_prof: Array = [
		Vector2(-hw * 0.54, rim_r * 0.26),
		Vector2(-hw * 0.50, rim_r * 0.34),
		Vector2(-hw * 0.20, rim_r * 0.36),
		Vector2(-hw * 0.22, rim_r * 0.86),
		Vector2(-hw * 0.72, rim_r * 0.92),
		Vector2(-hw * 0.86, rim_r * 0.92),
		Vector2(-hw * 0.86, rim_r * 1.03),
		Vector2(-hw * 0.74, rim_r * 1.03),
	]
	_lathe_profile(st_rim, Vector3.ZERO, Vector3.RIGHT, left_rim_prof, 18, true, false, 1.4)

	var right_rim_prof: Array = [
		Vector2(hw * 0.74, rim_r * 1.03),
		Vector2(hw * 0.86, rim_r * 1.03),
		Vector2(hw * 0.86, rim_r * 0.92),
		Vector2(hw * 0.72, rim_r * 0.92),
		Vector2(hw * 0.22, rim_r * 0.86),
		Vector2(hw * 0.20, rim_r * 0.36),
		Vector2(hw * 0.50, rim_r * 0.34),
		Vector2(hw * 0.54, rim_r * 0.26),
	]
	_lathe_profile(st_rim, Vector3.ZERO, Vector3.RIGHT, right_rim_prof, 18, false, true, 1.4)

	# Central inner drum connecting left/right hub halves
	_cylinder_ringed_uv(st_rim, Vector3(-hw * 0.30, 0.0, 0.0), Vector3.RIGHT, rim_r * 0.38, rim_r * 0.38, wid * 0.60, 14, 1, false, false, 1.4)

	# Sculpted beveled wheel spokes on both outer and inner faces
	var spoke_len: float = rim_r * 0.64
	var spoke_w: float = maxf(0.022, rim_r * 0.16)
	var spoke_t: float = maxf(0.018, wid * 0.14)
	for side in [-1.0, 1.0]:
		for s in range(spoke_cnt):
			var ang: float = TAU * float(s) / float(spoke_cnt)
			var mid_r: float = rim_r * 0.60
			var sx: float = side * hw * 0.42
			var sp_pos := Vector3(sx, cos(ang) * mid_r, sin(ang) * mid_r)
			var dish_tilt: float = -side * 0.22
			var sp_basis := Basis(Vector3.RIGHT, ang) * Basis(Vector3.FORWARD, dish_tilt)
			_beveled_box_uv(st_rim, Vector3.ZERO, Vector3(spoke_t, spoke_len, spoke_w), spoke_w * 0.18, Transform3D(sp_basis, sp_pos), 1.6)

	# 3. Lug bolts & axle grease cap on outer face
	var st_bolt: SurfaceTool = batch.get_st(m_bolt)
	var bolt_cnt: int = maxi(5, spoke_cnt)
	var bolt_circle: float = rim_r * 0.24
	var bolt_r: float = maxf(0.008, rim_r * 0.045)
	for side in [-1.0, 1.0]:
		_cylinder_ringed_uv(st_bolt, Vector3(side * hw * 0.50, 0.0, 0.0), Vector3(side, 0.0, 0.0),
			rim_r * 0.15, rim_r * 0.13, wid * 0.12, 10, 1, false, true, 2.0)
		for b in range(bolt_cnt):
			var ang: float = TAU * float(b) / float(bolt_cnt) + 0.25
			var bp := Vector3(side * hw * 0.46, cos(ang) * bolt_circle, sin(ang) * bolt_circle)
			_cylinder_ringed_uv(st_bolt, bp, Vector3(side, 0.0, 0.0), bolt_r, bolt_r * 0.9, wid * 0.08, 6, 1, false, true, 2.5)

	return batch.commit()


## Mid-poly tank/AT/artillery barrel extending from breech at origin along -Z to -length.
## Includes recoil collar, stepped bore evacuator, hollow bore, and optional slotted muzzle brake.
static func tank_barrel(
	gun_mat: Variant,
	length: float,
	breech_r: float,
	muzzle_r: float,
	has_muzzle_brake: bool = true
) -> ArrayMesh:
	var batch := SurfaceBatch.new()
	_build_tank_barrel_into(batch, Transform3D.IDENTITY, gun_mat, length, breech_r, muzzle_r, has_muzzle_brake)
	return batch.commit()


static func _build_tank_barrel_into(
	batch: SurfaceBatch,
	xform: Transform3D,
	gun_mat: Variant,
	length: float,
	breech_r: float,
	muzzle_r: float,
	has_muzzle_brake: bool
) -> void:
	var m_gun: Material = _resolve_mat(gun_mat, "gunmetal_dark")
	var m_dark: Material = PBRMaterials.get_mat("gunmetal_dark", Color(0.55, 0.55, 0.58))

	var total_len: float = maxf(length, 0.45)
	var rb: float = maxf(breech_r, 0.025)
	var rm: float = clampf(muzzle_r, 0.015, rb)
	var max_brake: float = minf(total_len * 0.28, rm * 5.4)
	var min_brake: float = minf(rm * 2.6, max_brake)
	var brake_len: float = clampf(total_len * 0.13, min_brake, max_brake) if has_muzzle_brake else 0.0
	var tube_end: float = total_len - brake_len

	var ax: Vector3 = (xform.basis * Vector3.FORWARD).normalized()
	var origin: Vector3 = xform.origin
	var mid_r: float = lerpf(rb, rm, 0.44)
	var evac_r: float = mid_r * 1.48

	# 1. Stepped recoil collar, rear tube, bore evacuator, forward tapered tube, and hollow bore
	var st_gun: SurfaceTool = batch.get_st(m_gun)
	var z_collar: float = tube_end * 0.15
	var z_evac0: float = tube_end * 0.42
	var z_evac1: float = tube_end * 0.46
	var z_evac2: float = tube_end * 0.61
	var z_evac3: float = tube_end * 0.65
	var collar_step: float = minf(0.02, (z_evac0 - z_collar) * 0.25)
	var evac_span: float = z_evac2 - z_evac1
	var evac_band_w: float = minf(0.06, evac_span * 0.36)
	var evac_band_half: float = evac_band_w * 0.5
	var fwd_span: float = tube_end - z_evac3
	var tip_margin: float = minf(maxf(rm * 0.65, fwd_span * 0.12), fwd_span * 0.45)
	var z_tip_ring: float = tube_end - tip_margin
	var tip_step: float = minf(0.015, tip_margin * 0.40)
	var bore_r: float = rm * 0.62

	var profile: Array = [
		Vector2(0.0, rb * 1.42),
		Vector2(z_collar * 0.72, rb * 1.42),
		Vector2(z_collar * 0.80, rb * 1.24),
		Vector2(z_collar, rb * 1.18),
		Vector2(z_collar + collar_step, rb),
		Vector2(z_evac0, mid_r * 1.04),
		Vector2(z_evac1, evac_r),
		Vector2(z_evac1 + evac_band_half, evac_r * 1.05),
		Vector2(z_evac1 + evac_band_w, evac_r),
		Vector2(z_evac2 - evac_band_w, evac_r),
		Vector2(z_evac2 - evac_band_half, evac_r * 1.05),
		Vector2(z_evac2, evac_r),
		Vector2(z_evac3, lerpf(mid_r, rm, 0.35)),
		Vector2(z_tip_ring, rm * 1.04),
		Vector2(z_tip_ring + tip_step, rm * 1.18),
		Vector2(tube_end, rm * 1.16),
		Vector2(tube_end, bore_r),
	]
	_lathe_profile(st_gun, origin, ax, profile, 16, true, false, 1.2)

	# Dark recessed hollow bore interior
	var st_dark: SurfaceTool = batch.get_st(m_dark)
	var bore_depth: float = minf(tube_end * 0.22, rm * 5.0)
	var bore_prof: Array = [
		Vector2(tube_end, bore_r),
		Vector2(tube_end - bore_depth, bore_r * 0.92),
	]
	_lathe_profile(st_dark, origin, ax, bore_prof, 12, false, true, 1.5)

	# Recoil recuperator flange rings on the mantlet collar
	_cylinder_ringed_uv(st_dark, origin + ax * (z_collar * 0.25), ax, rb * 1.48, rb * 1.48, z_collar * 0.14, 16, 1, true, true, 1.5)
	_cylinder_ringed_uv(st_dark, origin + ax * (z_collar * 0.52), ax, rb * 1.46, rb * 1.46, z_collar * 0.12, 16, 1, true, true, 1.5)

	# 2. Slotted twin-baffle muzzle brake (open side blast ports!)
	if has_muzzle_brake and brake_len > 0.04:
		var bw: float = rm * 3.1
		var bh: float = rm * 2.5
		var spine_h: float = rm * 0.42
		var b_bev: float = rm * 0.14

		# Rear mounting collar
		_cylinder_ringed_uv(st_gun, origin + ax * tube_end, ax, rm * 1.38, rm * 1.32, brake_len * 0.18, 16, 1, true, true, 1.6)

		# Top and bottom longitudinal spine bars spanning the blast chambers
		var mid_z: float = -(tube_end + brake_len * 0.55)
		var span_l: float = brake_len * 0.84
		_beveled_box_uv(st_gun, Vector3(0.0, bh * 0.5 - spine_h * 0.5, mid_z), Vector3(bw * 0.72, spine_h, span_l), b_bev, xform, 1.6)
		_beveled_box_uv(st_gun, Vector3(0.0, -bh * 0.5 + spine_h * 0.5, mid_z), Vector3(bw * 0.72, spine_h, span_l), b_bev, xform, 1.6)

		# Three angled blast baffles forming two open left/right gas ports
		var baffle_t: float = brake_len * 0.12
		for bi in range(3):
			var bz: float = -(tube_end + brake_len * (0.24 + float(bi) * 0.34))
			for side in [-1.0, 1.0]:
				var cheek_x: float = side * (bore_r + (bw * 0.5 - bore_r) * 0.52)
				var cheek_w: float = maxf(rm * 0.45, bw * 0.5 - bore_r)
				_beveled_box_uv(st_gun, Vector3(cheek_x, 0.0, bz), Vector3(cheek_w, bh * 0.92, baffle_t), b_bev * 0.8, xform, 1.6)

		# Front muzzle crown ring around bore exit
		var front_z: float = total_len - brake_len * 0.10
		var crown_prof: Array = [
			Vector2(front_z, bore_r * 1.04),
			Vector2(front_z, rm * 1.28),
			Vector2(total_len, rm * 1.22),
			Vector2(total_len, bore_r * 1.04),
			Vector2(front_z, bore_r * 1.04),
		]
		_lathe_profile(st_dark, origin, ax, crown_prof, 16, false, false, 1.8)


# ------------------------------------------------------------------ fieldworks & supply props

## Staggered running-bond wall of individually shaped pinched-pillow mid-poly sandbags.
## Centered on X (`[-length/2..+length/2]`), base at y = 0.0, rising to `height`.
static func sandbag_course(length: float, courses: int = 4, height: float = 1.15) -> ArrayMesh:
	var batch := SurfaceBatch.new()
	_build_sandbag_course_into(batch, Transform3D.IDENTITY, length, courses, height, 5, 10)
	return batch.commit()


static func _build_sandbag_course_into(
	batch: SurfaceBatch,
	xform: Transform3D,
	length: float,
	courses: int,
	height: float,
	rings: int,
	segs: int
) -> void:
	var m_burlap_a: Material = PBRMaterials.get_mat("sandbag_burlap")
	var m_burlap_b: Material = PBRMaterials.get_mat("sandbag_burlap", Color(0.86, 0.84, 0.80))

	var total_l: float = maxf(length, 0.55)
	var c_cnt: int = maxi(1, courses)
	var total_h: float = maxf(height, 0.22)
	var course_h: float = total_h / float(c_cnt)
	var bag_step: float = 0.54
	var half_l: float = total_l * 0.5

	for ci in range(c_cnt):
		var frac: float = float(ci) / float(maxi(1, c_cnt - 1))
		var batter_depth: float = lerpf(0.22, 0.175, frac)
		var bag_ry: float = course_h * 0.58
		var y_center: float = course_h * (float(ci) + 0.48)
		var odd: bool = (ci % 2) == 1
		var start_x: float = -half_l + (bag_step * 0.26 if odd else bag_step * 0.5)
		var idx: int = 0
		var x_cur: float = start_x

		while x_cur < half_l - 0.08:
			var remaining_r: float = half_l - x_cur
			var remaining_l: float = x_cur - (-half_l)
			var half_bag_x: float = minf(bag_step * 0.53, minf(remaining_l, remaining_r) + 0.04)
			half_bag_x = clampf(half_bag_x, 0.13, bag_step * 0.54)

			var h_seed: int = (ci * 97 + idx * 53 + 19) & 1023
			var jitter_z: float = (float((h_seed * 17) % 100) / 100.0 - 0.5) * 0.045
			var jitter_yaw: float = (float((h_seed * 31) % 100) / 100.0 - 0.5) * 0.13
			var jitter_roll: float = (float((h_seed * 47) % 100) / 100.0 - 0.5) * 0.06
			var scale_l: float = 0.96 + (float((h_seed * 71) % 100) / 100.0) * 0.08

			var bag_xform: Transform3D = xform * Transform3D(
				Basis.from_euler(Vector3(0.0, jitter_yaw, jitter_roll)),
				Vector3(x_cur, y_center, jitter_z)
			)
			var target_st: SurfaceTool = batch.get_st(m_burlap_a if ((ci + idx) % 2 == 0) else m_burlap_b)
			_emit_sandbag_pillow(target_st, bag_xform, Vector3(half_bag_x * scale_l, bag_ry, batter_depth), rings, segs)

			idx += 1
			x_cur += bag_step


static func _emit_sandbag_pillow(
	st: SurfaceTool,
	xform: Transform3D,
	radii: Vector3,
	rings: int,
	segs: int
) -> void:
	var r_cnt: int = maxi(4, rings)
	var s_cnt: int = maxi(6, segs)
	var n_basis: Basis = xform.basis.inverse().transposed() if absf(xform.basis.determinant()) > 1e-9 else xform.basis
	var pts: Array[Vector3] = []
	var nrms: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	pts.resize((r_cnt + 1) * (s_cnt + 1))
	nrms.resize((r_cnt + 1) * (s_cnt + 1))
	uvs.resize((r_cnt + 1) * (s_cnt + 1))

	for ri in range(r_cnt + 1):
		var v_f: float = float(ri) / float(r_cnt)
		var theta: float = v_f * PI
		var st_t: float = sin(theta)
		var ct_t: float = cos(theta)
		for si in range(s_cnt + 1):
			var u_f: float = float(si) / float(s_cnt)
			var phi: float = u_f * TAU
			var sx: float = st_t * cos(phi)
			var sy: float = ct_t
			var sz: float = st_t * sin(phi)

			# Pillow shaping: sagged flat bottom, stuffed middle, stitched pinched ends
			var end_pinch: float = 1.0 - 0.34 * pow(absf(sx), 3.0)
			var bottom_sag: float = 0.78 if sy < 0.0 else 1.0
			var px: float = sx * radii.x * (1.0 + 0.08 * (1.0 - absf(sy)))
			var py: float = sy * radii.y * bottom_sag * end_pinch
			var pz: float = sz * radii.z * (0.94 + 0.14 * (1.0 - absf(sy))) * end_pinch

			var local_p := Vector3(px, py, pz)
			var local_n := Vector3(
				sx / maxf(radii.x, 0.02),
				sy / maxf(radii.y * bottom_sag, 0.02),
				sz / maxf(radii.z, 0.02)
			).normalized()
			var idx: int = ri * (s_cnt + 1) + si
			pts[idx] = xform * local_p
			nrms[idx] = (n_basis * local_n).normalized()
			uvs[idx] = Vector2(u_f * 1.6, v_f * 1.0)

	for ri in range(r_cnt):
		for si in range(s_cnt):
			var i00: int = ri * (s_cnt + 1) + si
			var i01: int = i00 + 1
			var i10: int = i00 + (s_cnt + 1)
			var i11: int = i10 + 1
			if ri > 0:
				var wn0: Vector3 = (nrms[i00] + nrms[i01] + nrms[i11]).normalized()
				_emit_tri_direct(st, pts[i00], pts[i01], pts[i11], nrms[i00], nrms[i01], nrms[i11], uvs[i00], uvs[i01], uvs[i11], wn0)
			if ri < r_cnt - 1:
				var wn1: Vector3 = (nrms[i00] + nrms[i11] + nrms[i10]).normalized()
				_emit_tri_direct(st, pts[i00], pts[i11], pts[i10], nrms[i00], nrms[i11], nrms[i10], uvs[i00], uvs[i11], uvs[i10], wn1)


## Wooden military supply crate resting on y = 0.0 with recessed panels, perimeter battens,
## diagonal side braces, overhanging lid seam, bottom skid runners, and iron corner brackets.
static func crate_mesh(size: Vector3 = Vector3(0.9, 0.55, 0.6), lid_mat_key: String = "crate_wood") -> ArrayMesh:
	var batch := SurfaceBatch.new()
	_build_crate_into(batch, Transform3D.IDENTITY, size, lid_mat_key)
	return batch.commit()


static func _build_crate_into(batch: SurfaceBatch, xform: Transform3D, size: Vector3, lid_mat_key: String) -> void:
	var sx: float = maxf(size.x, 0.24)
	var sy: float = maxf(size.y, 0.18)
	var sz: float = maxf(size.z, 0.20)

	var m_panel: Material = PBRMaterials.get_mat(lid_mat_key)
	var m_frame: Material = PBRMaterials.get_mat("timber_planks", Color(0.84, 0.80, 0.74))
	var m_iron: Material = PBRMaterials.get_mat("gunmetal_dark")

	var st_panel: SurfaceTool = batch.get_st(m_panel)
	var st_frame: SurfaceTool = batch.get_st(m_frame)
	var st_iron: SurfaceTool = batch.get_st(m_iron)

	var skid_h: float = minf(0.032, sy * 0.07)
	var lid_h: float = minf(0.055, sy * 0.12)
	var lid_gap: float = 0.006
	var body_h: float = sy - skid_h - lid_h - lid_gap
	var batten_t: float = minf(0.028, minf(sx, sz) * 0.055)
	var batten_w: float = minf(0.068, minf(body_h, sz) * 0.18)
	var body_mid_y: float = skid_h + body_h * 0.5

	# 1. Recessed inner body panel core & separate overhanging lid slab
	_beveled_box_uv(st_panel,
		Vector3(0.0, body_mid_y, 0.0),
		Vector3(sx - batten_t * 1.9, body_h, sz - batten_t * 1.9),
		0.008, xform, 1.2)
	_beveled_box_uv(st_panel,
		Vector3(0.0, sy - lid_h * 0.5, 0.0),
		Vector3(sx, lid_h, sz),
		0.010, xform, 1.2)

	# 2. Bottom skid runners, perimeter framing rails, corner stiles, and lid cleats
	for side_x in [-1.0, 1.0]:
		_beveled_box_uv(st_frame,
			Vector3(side_x * (sx * 0.5 - batten_w * 0.65), skid_h * 0.5, 0.0),
			Vector3(batten_w * 1.1, skid_h, sz * 0.92),
			0.006, xform, 1.2)
		# Lid top cross cleats
		_beveled_box_uv(st_frame,
			Vector3(side_x * (sx * 0.30), sy - lid_h * 0.15, 0.0),
			Vector3(batten_w * 0.85, lid_h * 0.45, sz * 0.96),
			0.006, xform, 1.2)

	# Horizontal top/bottom rails along front/back (X) and left/right (Z)
	for side_z in [-1.0, 1.0]:
		var z_at: float = side_z * (sz * 0.5 - batten_t * 0.5)
		_beveled_box_uv(st_frame, Vector3(0.0, skid_h + batten_w * 0.5, z_at), Vector3(sx - 0.004, batten_w, batten_t), 0.006, xform, 1.2)
		_beveled_box_uv(st_frame, Vector3(0.0, skid_h + body_h - batten_w * 0.5, z_at), Vector3(sx - 0.004, batten_w, batten_t), 0.006, xform, 1.2)
		# Diagonal structural brace slat across front & back recessed face
		var diag_len: float = sqrt((sx - batten_w * 2.2) * (sx - batten_w * 2.2) + (body_h - batten_w * 1.8) * (body_h - batten_w * 1.8))
		var diag_ang: float = atan2(body_h - batten_w * 1.8, sx - batten_w * 2.2) * side_z
		var diag_xf: Transform3D = xform * Transform3D(Basis(Vector3.BACK, diag_ang), Vector3(0.0, body_mid_y, side_z * (sz * 0.5 - batten_t * 0.65)))
		_beveled_box_uv(st_frame, Vector3.ZERO, Vector3(diag_len * 0.88, batten_w * 0.72, batten_t * 0.75), 0.005, diag_xf, 1.2)

	for side_x in [-1.0, 1.0]:
		var x_at: float = side_x * (sx * 0.5 - batten_t * 0.5)
		_beveled_box_uv(st_frame, Vector3(x_at, skid_h + batten_w * 0.5, 0.0), Vector3(batten_t, batten_w, sz - batten_t * 1.4), 0.006, xform, 1.2)
		_beveled_box_uv(st_frame, Vector3(x_at, skid_h + body_h - batten_w * 0.5, 0.0), Vector3(batten_t, batten_w, sz - batten_t * 1.4), 0.006, xform, 1.2)
		# End-face wood carry handle cleat
		_beveled_box_uv(st_frame, Vector3(side_x * (sx * 0.5 + 0.006), body_mid_y + body_h * 0.14, 0.0), Vector3(batten_t * 1.1, batten_w * 0.7, sz * 0.42), 0.006, xform, 1.4)

	# Four vertical corner stiles
	for side_x in [-1.0, 1.0]:
		for side_z in [-1.0, 1.0]:
			_beveled_box_uv(st_frame,
				Vector3(side_x * (sx * 0.5 - batten_w * 0.45), body_mid_y, side_z * (sz * 0.5 - batten_t * 0.5)),
				Vector3(batten_w * 0.9, body_h, batten_t),
				0.005, xform, 1.2)

	# 3. Iron corner brackets, front lid hasp latches, and end handle loops
	var br_len: float = minf(0.085, minf(sx, sz) * 0.14)
	var br_t: float = 0.010
	for side_x in [-1.0, 1.0]:
		for side_z in [-1.0, 1.0]:
			for y_corner in [skid_h + br_len * 0.48, sy - br_len * 0.48]:
				_beveled_box_uv(st_iron,
					Vector3(side_x * (sx * 0.5 - br_len * 0.42), y_corner, side_z * (sz * 0.5 + br_t * 0.2)),
					Vector3(br_len, br_len * 0.95, br_t),
					0.002, xform, 2.0)
				_beveled_box_uv(st_iron,
					Vector3(side_x * (sx * 0.5 + br_t * 0.2), y_corner, side_z * (sz * 0.5 - br_len * 0.42)),
					Vector3(br_t, br_len * 0.95, br_len),
					0.002, xform, 2.0)

	# Twin steel lid latches bridging the lid seam on front face (-Z)
	for lx in [-sx * 0.24, sx * 0.24]:
		_beveled_box_uv(st_iron,
			Vector3(lx, sy - lid_h - 0.015, -sz * 0.5 - 0.008),
			Vector3(0.036, 0.095, 0.016),
			0.003, xform, 2.2)


## 16-sided 200-liter steel military fuel drum resting on y = 0.0 (height 0.88 m, diameter ~0.58 m)
## with rolled top/bottom chime rims, two central rolling ribs, and fill/vent bung caps.
static func fuel_drum_mesh() -> ArrayMesh:
	var batch := SurfaceBatch.new()
	_build_fuel_drum_into(batch, Transform3D.IDENTITY)
	return batch.commit()


static func _build_fuel_drum_into(batch: SurfaceBatch, xform: Transform3D) -> void:
	var m_drum: Material = PBRMaterials.get_mat("armor_olive")
	var m_bung: Material = PBRMaterials.get_mat("gunmetal_dark")
	var m_vent: Material = PBRMaterials.get_mat("brass_casing")

	var st_drum: SurfaceTool = batch.get_st(m_drum)
	var up_ax: Vector3 = (xform.basis * Vector3.UP).normalized()
	var origin: Vector3 = xform.origin

	# Profile along Y: bottom chime -> lower body -> rib 1 -> waist -> rib 2 -> upper body -> top chime -> recessed head
	var drum_prof: Array = [
		Vector2(0.022, 0.270),
		Vector2(0.0, 0.284),
		Vector2(0.008, 0.298),
		Vector2(0.026, 0.298),
		Vector2(0.034, 0.285),
		Vector2(0.275, 0.285),
		Vector2(0.292, 0.304),
		Vector2(0.312, 0.304),
		Vector2(0.328, 0.285),
		Vector2(0.552, 0.285),
		Vector2(0.568, 0.304),
		Vector2(0.588, 0.304),
		Vector2(0.604, 0.285),
		Vector2(0.846, 0.285),
		Vector2(0.854, 0.298),
		Vector2(0.874, 0.298),
		Vector2(0.880, 0.284),
		Vector2(0.854, 0.272),
	]
	_lathe_profile(st_drum, origin, up_ax, drum_prof, 16, true, true, 1.0)

	# 2-inch threaded steel fill bung + wrench lug on recessed top head
	var st_bung: SurfaceTool = batch.get_st(m_bung)
	var fill_base: Vector3 = xform * Vector3(0.145, 0.852, 0.0)
	_cylinder_ringed_uv(st_bung, fill_base, up_ax, 0.040, 0.036, 0.022, 12, 1, false, true, 2.5)
	_beveled_box_uv(st_bung, Vector3(0.145, 0.876, 0.0), Vector3(0.056, 0.012, 0.016), 0.002, xform, 3.0)

	# 3/4-inch brass vent bung plug opposite the fill bung
	var st_vent: SurfaceTool = batch.get_st(m_vent)
	var vent_base: Vector3 = xform * Vector3(-0.145, 0.852, 0.0)
	_cylinder_ringed_uv(st_vent, vent_base, up_ax, 0.022, 0.019, 0.018, 10, 1, false, true, 3.0)


# ------------------------------------------------------------------ enterable architecture

## Enterable architectural wall segment centered on X, resting on y = 0.0, thickness along Z.
## Supports "solid", "doorway", "firing_slit", and "window" with recessed sills, armored lintels,
## and exact matching BoxShape3D collider descriptors so players & projectiles pass through openings.
static func enterable_wall_segment(
	length: float,
	height: float,
	thickness: float,
	opening_kind: String = "solid",
	mat_key: String = "concrete_reinforced"
) -> Dictionary:
	var batch := SurfaceBatch.new()
	var colliders: Array[Dictionary] = []
	_append_wall_segment(batch, colliders, length, height, thickness, opening_kind, mat_key, "armor_slate", Transform3D.IDENTITY)
	return {
		"mesh": batch.commit(),
		"colliders": colliders,
	}


static func _append_wall_segment(
	batch: SurfaceBatch,
	colliders: Array[Dictionary],
	length: float,
	height: float,
	thickness: float,
	opening_kind: String,
	mat_key: String,
	lintel_mat_key: String,
	xform: Transform3D
) -> void:
	var w_len: float = maxf(length, 0.8)
	var w_h: float = maxf(height, 1.2)
	var w_t: float = maxf(thickness, 0.14)
	var bev: float = clampf(w_t * 0.11, 0.016, 0.055)

	var m_wall: Material = PBRMaterials.get_mat(mat_key)
	var st_wall: SurfaceTool = batch.get_st(m_wall)

	var plinth_h: float = minf(0.16, w_h * 0.07)
	var cap_h: float = minf(0.12, w_h * 0.055)

	match opening_kind:
		"doorway":
			var st_trim: SurfaceTool = batch.get_st(PBRMaterials.get_mat(lintel_mat_key))
			var st_dark: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
			var max_open_w: float = maxf(0.20, w_len - 0.24)
			var door_w: float = minf(clampf(minf(1.28, w_len * 0.44), 1.16, maxf(1.16, w_len - 0.36)), max_open_w)
			if w_len < 1.52:
				door_w = clampf(w_len - 0.30, 0.20, max_open_w)
			var door_h: float = clampf(2.22, 2.14, maxf(2.14, w_h - 0.28))
			if w_h < 2.38:
				door_h = clampf(w_h - 0.20, 0.60, maxf(0.60, w_h - 0.16))
			var jamb_w: float = (w_len - door_w) * 0.5
			var lintel_h: float = w_h - door_h

			# Left & right beveled jamb wall piers
			var lx: float = -w_len * 0.5 + jamb_w * 0.5
			var rx: float = w_len * 0.5 - jamb_w * 0.5
			beveled_box(st_wall, Vector3(lx, w_h * 0.5, 0.0), Vector3(jamb_w, w_h, w_t), bev, xform)
			beveled_box(st_wall, Vector3(rx, w_h * 0.5, 0.0), Vector3(jamb_w, w_h, w_t), bev, xform)
			# Plinths on jamb feet
			beveled_box(st_wall, Vector3(lx, plinth_h * 0.5, 0.0), Vector3(jamb_w + 0.02, plinth_h, w_t + 0.05), bev * 0.6, xform)
			beveled_box(st_wall, Vector3(rx, plinth_h * 0.5, 0.0), Vector3(jamb_w + 0.02, plinth_h, w_t + 0.05), bev * 0.6, xform)

			# Upper lintel wall section
			if lintel_h > 0.04:
				beveled_box(st_wall, Vector3(0.0, door_h + lintel_h * 0.5, 0.0), Vector3(door_w + 0.04, lintel_h, w_t), bev, xform)
			# Top coping cap across full length
			beveled_box(st_wall, Vector3(0.0, w_h - cap_h * 0.5, 0.0), Vector3(w_len + 0.02, cap_h, w_t + 0.04), bev * 0.6, xform)

			# Armored steel doorway frame trim, bolted lintel header & low flush threshold plate
			var frame_t: float = 0.055
			beveled_box(st_trim, Vector3(0.0, door_h + 0.07, 0.0), Vector3(door_w + 0.30, 0.14, w_t + 0.07), 0.015, xform)
			for sx in [-1.0, 1.0]:
				beveled_box(st_trim, Vector3(sx * (door_w * 0.5 + frame_t * 0.35), door_h * 0.5, 0.0), Vector3(frame_t, door_h, w_t + 0.04), 0.010, xform)
			# Flush steel floor sill plate (non-blocking)
			_beveled_box_uv(st_dark, Vector3(0.0, 0.012, 0.0), Vector3(door_w + 0.06, 0.024, w_t + 0.04), 0.005, xform, 1.5)

			# Exact 3-box doorway colliders leaving central [door_w x door_h] completely open
			_add_collider(colliders, xform, Vector3(lx, w_h * 0.5, 0.0), Vector3(jamb_w, w_h, w_t), Vector3.ZERO, "jamb_left")
			_add_collider(colliders, xform, Vector3(rx, w_h * 0.5, 0.0), Vector3(jamb_w, w_h, w_t), Vector3.ZERO, "jamb_right")
			if lintel_h > 0.02:
				_add_collider(colliders, xform, Vector3(0.0, door_h + lintel_h * 0.5, 0.0), Vector3(door_w, lintel_h, w_t), Vector3.ZERO, "lintel")

		"firing_slit":
			var st_trim: SurfaceTool = batch.get_st(PBRMaterials.get_mat(lintel_mat_key))
			var st_dark: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
			var sill_h: float = clampf(1.22, 0.85, w_h * 0.48)
			var slit_h: float = clampf(0.36, 0.28, w_h * 0.20)
			var top_y: float = sill_h + slit_h
			var top_h: float = maxf(0.24, w_h - top_y)
			var max_open_w: float = maxf(0.20, w_len - 0.24)
			var slit_w: float = minf(clampf(w_len * 0.44, 0.88, maxf(0.88, w_len - 0.65)), max_open_w)
			var pier_w: float = (w_len - slit_w) * 0.5

			# Lower breastwork & upper wall header
			beveled_box(st_wall, Vector3(0.0, sill_h * 0.5, 0.0), Vector3(w_len, sill_h, w_t), bev, xform)
			beveled_box(st_wall, Vector3(0.0, top_y + top_h * 0.5, 0.0), Vector3(w_len, top_h, w_t), bev, xform)
			# Side piers flanking the firing slit
			var lx: float = -w_len * 0.5 + pier_w * 0.5
			var rx: float = w_len * 0.5 - pier_w * 0.5
			beveled_box(st_wall, Vector3(lx, sill_h + slit_h * 0.5, 0.0), Vector3(pier_w, slit_h + 0.02, w_t), bev * 0.8, xform)
			beveled_box(st_wall, Vector3(rx, sill_h + slit_h * 0.5, 0.0), Vector3(pier_w, slit_h + 0.02, w_t), bev * 0.8, xform)
			# Base plinth & top coping
			beveled_box(st_wall, Vector3(0.0, plinth_h * 0.5, 0.0), Vector3(w_len + 0.02, plinth_h, w_t + 0.05), bev * 0.6, xform)
			beveled_box(st_wall, Vector3(0.0, w_h - cap_h * 0.5, 0.0), Vector3(w_len + 0.02, cap_h, w_t + 0.05), bev * 0.6, xform)

			# Stepped armored embrasure brow visor, recessed weapon-rest sill, and angled splayed cheeks
			beveled_box(st_trim, Vector3(0.0, top_y + 0.075, -0.05), Vector3(slit_w + 0.42, 0.15, w_t + 0.16), 0.018, xform)
			beveled_box(st_trim, Vector3(0.0, sill_h - 0.045, 0.04), Vector3(slit_w + 0.28, 0.09, w_t + 0.14), 0.014, xform)
			for sx in [-1.0, 1.0]:
				var splay_xf: Transform3D = xform * Transform3D(
					Basis(Vector3.UP, -sx * 0.32),
					Vector3(sx * (slit_w * 0.5 + 0.07), sill_h + slit_h * 0.5, -w_t * 0.22)
				)
				beveled_box(st_dark, Vector3.ZERO, Vector3(0.07, slit_h + 0.04, w_t * 0.58), 0.010, splay_xf)

			# Exact 4-box firing slit colliders leaving central [slit_w x slit_h] clear
			_add_collider(colliders, xform, Vector3(0.0, sill_h * 0.5, 0.0), Vector3(w_len, sill_h, w_t), Vector3.ZERO, "sill")
			_add_collider(colliders, xform, Vector3(0.0, top_y + top_h * 0.5, 0.0), Vector3(w_len, top_h, w_t), Vector3.ZERO, "lintel")
			_add_collider(colliders, xform, Vector3(lx, sill_h + slit_h * 0.5, 0.0), Vector3(pier_w, slit_h, w_t), Vector3.ZERO, "jamb_left")
			_add_collider(colliders, xform, Vector3(rx, sill_h + slit_h * 0.5, 0.0), Vector3(pier_w, slit_h, w_t), Vector3.ZERO, "jamb_right")

		"window":
			var st_trim: SurfaceTool = batch.get_st(PBRMaterials.get_mat(lintel_mat_key))
			var st_dark: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
			var sill_h: float = clampf(0.96, 0.72, w_h * 0.40)
			var win_h: float = clampf(1.18, 0.36, maxf(0.36, w_h - sill_h - 0.24))
			var top_y: float = sill_h + win_h
			var top_h: float = maxf(0.22, w_h - top_y)
			var max_open_w: float = maxf(0.20, w_len - 0.24)
			var win_w: float = minf(clampf(minf(1.26, w_len * 0.38), 0.80, maxf(0.80, w_len - 0.55)), max_open_w)
			var pier_w: float = (w_len - win_w) * 0.5

			beveled_box(st_wall, Vector3(0.0, sill_h * 0.5, 0.0), Vector3(w_len, sill_h, w_t), bev, xform)
			beveled_box(st_wall, Vector3(0.0, top_y + top_h * 0.5, 0.0), Vector3(w_len, top_h, w_t), bev, xform)
			var lx: float = -w_len * 0.5 + pier_w * 0.5
			var rx: float = w_len * 0.5 - pier_w * 0.5
			beveled_box(st_wall, Vector3(lx, sill_h + win_h * 0.5, 0.0), Vector3(pier_w, win_h + 0.02, w_t), bev * 0.85, xform)
			beveled_box(st_wall, Vector3(rx, sill_h + win_h * 0.5, 0.0), Vector3(pier_w, win_h + 0.02, w_t), bev * 0.85, xform)
			beveled_box(st_wall, Vector3(0.0, plinth_h * 0.5, 0.0), Vector3(w_len + 0.02, plinth_h, w_t + 0.05), bev * 0.6, xform)
			beveled_box(st_wall, Vector3(0.0, w_h - cap_h * 0.5, 0.0), Vector3(w_len + 0.02, cap_h, w_t + 0.05), bev * 0.6, xform)

			# Recessed projecting windowsill, heavy lintel, and perimeter window casing
			beveled_box(st_trim, Vector3(0.0, sill_h - 0.045, 0.0), Vector3(win_w + 0.24, 0.09, w_t + 0.14), 0.014, xform)
			beveled_box(st_trim, Vector3(0.0, top_y + 0.075, 0.0), Vector3(win_w + 0.30, 0.15, w_t + 0.08), 0.016, xform)
			for sx in [-1.0, 1.0]:
				beveled_box(st_dark, Vector3(sx * (win_w * 0.5 + 0.025), sill_h + win_h * 0.5, 0.0), Vector3(0.05, win_h, w_t * 0.72), 0.008, xform)

			_add_collider(colliders, xform, Vector3(0.0, sill_h * 0.5, 0.0), Vector3(w_len, sill_h, w_t), Vector3.ZERO, "sill")
			_add_collider(colliders, xform, Vector3(0.0, top_y + top_h * 0.5, 0.0), Vector3(w_len, top_h, w_t), Vector3.ZERO, "lintel")
			_add_collider(colliders, xform, Vector3(lx, sill_h + win_h * 0.5, 0.0), Vector3(pier_w, win_h, w_t), Vector3.ZERO, "jamb_left")
			_add_collider(colliders, xform, Vector3(rx, sill_h + win_h * 0.5, 0.0), Vector3(pier_w, win_h, w_t), Vector3.ZERO, "jamb_right")

		_:
			# "solid" wall with plinth, coping cap, and architectural pilaster ribs on long spans
			beveled_box(st_wall, Vector3(0.0, w_h * 0.5, 0.0), Vector3(w_len, w_h, w_t), bev, xform)
			beveled_box(st_wall, Vector3(0.0, plinth_h * 0.5, 0.0), Vector3(w_len + 0.03, plinth_h, w_t + 0.06), bev * 0.6, xform)
			beveled_box(st_wall, Vector3(0.0, w_h - cap_h * 0.5, 0.0), Vector3(w_len + 0.03, cap_h, w_t + 0.05), bev * 0.6, xform)
			if w_len >= 3.2:
				var rib_cnt: int = maxi(2, int(w_len / 2.2))
				for ri in range(rib_cnt):
					var rx_pos: float = lerpf(-w_len * 0.36, w_len * 0.36, float(ri) / float(maxi(1, rib_cnt - 1)))
					beveled_box(st_wall, Vector3(rx_pos, w_h * 0.5, 0.0), Vector3(0.20, w_h - 0.08, w_t + 0.08), bev * 0.55, xform)
			_add_collider(colliders, xform, Vector3(0.0, w_h * 0.5, 0.0), Vector3(w_len, w_h, w_t), Vector3.ZERO, "wall_solid")


## Ribbed 3D corrugated roof sitting on wall tops at y = 0.0, pitched across X to `pitch_height`
## with overhanging eaves, metal ridge cap, timber ridge beam, purlins, and rafters.
static func corrugated_roof(
	width: float,
	depth: float,
	pitch_height: float = 0.45,
	mat_key: String = "corrugated_iron"
) -> ArrayMesh:
	var batch := SurfaceBatch.new()
	_build_corrugated_roof_into(batch, Transform3D.IDENTITY, width, depth, pitch_height, mat_key)
	return batch.commit()


static func _build_corrugated_roof_into(
	batch: SurfaceBatch,
	xform: Transform3D,
	width: float,
	depth: float,
	pitch_height: float,
	mat_key: String
) -> void:
	var m_iron: Material = PBRMaterials.get_mat(mat_key)
	var m_timber: Material = PBRMaterials.get_mat("timber_planks")
	var st_iron: SurfaceTool = batch.get_st(m_iron)
	var st_timber: SurfaceTool = batch.get_st(m_timber)

	var w: float = maxf(width, 1.0)
	var d: float = maxf(depth, 1.0)
	var ph: float = maxf(pitch_height, 0.12)
	var oh_x: float = 0.28
	var oh_z: float = 0.26
	var half_w: float = w * 0.5
	var half_d: float = d * 0.5
	var eave_x: float = half_w + oh_x
	var eave_y: float = -oh_x * (ph / half_w)
	var full_d: float = d + oh_z * 2.0
	var slope_len: float = sqrt(eave_x * eave_x + (ph - eave_y) * (ph - eave_y))
	var slope_ang: float = atan2(ph - eave_y, eave_x)

	var n_basis: Basis = xform.basis.inverse().transposed() if absf(xform.basis.determinant()) > 1e-9 else xform.basis
	var sheet_t: float = 0.024
	var rib_amp: float = 0.022
	var rib_cycles: int = clampi(int(round(full_d / 0.24)), 8, 22)
	var z_steps: int = rib_cycles * 4

	# 1. Ribbed 3D corrugated sheet panels on both slopes (top, underside, and front/back trim)
	for side in [-1.0, 1.0]:
		var slope_n := Vector3(side * (ph - eave_y), eave_x, 0.0).normalized()
		var p_ridge := Vector3(0.0, ph, 0.0)
		var p_eave := Vector3(side * eave_x, eave_y, 0.0)

		for zi in range(z_steps):
			var f0: float = float(zi) / float(z_steps)
			var f1: float = float(zi + 1) / float(z_steps)
			var z0: float = lerpf(-half_d - oh_z, half_d + oh_z, f0)
			var z1: float = lerpf(-half_d - oh_z, half_d + oh_z, f1)
			var w0: float = sin(f0 * TAU * float(rib_cycles)) * rib_amp
			var w1: float = sin(f1 * TAU * float(rib_cycles)) * rib_amp

			# Smooth tangent-adjusted rib wave normals
			var dw0: float = cos(f0 * TAU * float(rib_cycles)) * rib_amp * (TAU * float(rib_cycles) / full_d)
			var dw1: float = cos(f1 * TAU * float(rib_cycles)) * rib_amp * (TAU * float(rib_cycles) / full_d)
			var nt0: Vector3 = (n_basis * (slope_n - Vector3(0.0, 0.0, dw0)).normalized()).normalized()
			var nt1: Vector3 = (n_basis * (slope_n - Vector3(0.0, 0.0, dw1)).normalized()).normalized()
			var nb0: Vector3 = -nt0
			var nb1: Vector3 = -nt1

			var r0_top: Vector3 = xform * (p_ridge + Vector3(0.0, 0.0, z0) + slope_n * (w0 + sheet_t))
			var r1_top: Vector3 = xform * (p_ridge + Vector3(0.0, 0.0, z1) + slope_n * (w1 + sheet_t))
			var e0_top: Vector3 = xform * (p_eave + Vector3(0.0, 0.0, z0) + slope_n * (w0 + sheet_t))
			var e1_top: Vector3 = xform * (p_eave + Vector3(0.0, 0.0, z1) + slope_n * (w1 + sheet_t))

			var r0_bot: Vector3 = xform * (p_ridge + Vector3(0.0, 0.0, z0) + slope_n * w0)
			var r1_bot: Vector3 = xform * (p_ridge + Vector3(0.0, 0.0, z1) + slope_n * w1)
			var e0_bot: Vector3 = xform * (p_eave + Vector3(0.0, 0.0, z0) + slope_n * w0)
			var e1_bot: Vector3 = xform * (p_eave + Vector3(0.0, 0.0, z1) + slope_n * w1)

			var u0: float = z0 * 0.55
			var u1: float = z1 * 0.55
			var vr: float = 0.0
			var ve: float = slope_len * 0.55

			var want_top: Vector3 = (nt0 + nt1).normalized()
			var want_bot: Vector3 = -want_top
			_emit_tri_direct(st_iron, r0_top, e0_top, e1_top, nt0, nt0, nt1, Vector2(u0, vr), Vector2(u0, ve), Vector2(u1, ve), want_top)
			_emit_tri_direct(st_iron, r0_top, e1_top, r1_top, nt0, nt1, nt1, Vector2(u0, vr), Vector2(u1, ve), Vector2(u1, vr), want_top)
			_emit_tri_direct(st_iron, r0_bot, e1_bot, e0_bot, nb0, nb1, nb0, Vector2(u0, vr), Vector2(u1, ve), Vector2(u0, ve), want_bot)
			_emit_tri_direct(st_iron, r0_bot, r1_bot, e1_bot, nb0, nb1, nb1, Vector2(u0, vr), Vector2(u1, vr), Vector2(u1, ve), want_bot)

			# Outer eave thickness strip
			var eave_out: Vector3 = (n_basis * Vector3(side, 0.0, 0.0)).normalized()
			_emit_tri_direct(st_iron, e0_top, e0_bot, e1_bot, eave_out, eave_out, eave_out, Vector2(u0, 0.0), Vector2(u0, 0.05), Vector2(u1, 0.05), eave_out)
			_emit_tri_direct(st_iron, e0_top, e1_bot, e1_top, eave_out, eave_out, eave_out, Vector2(u0, 0.0), Vector2(u1, 0.05), Vector2(u1, 0.0), eave_out)

	# Beveled corrugated metal ridge cap along apex
	_beveled_box_uv(st_iron, Vector3(0.0, ph + 0.045, 0.0), Vector3(0.24, 0.065, full_d + 0.04), 0.014, xform, 0.8)

	# 2. Structural timber ridge beam, purlins, transverse rafters, and eave fascia boards
	_beveled_box_uv(st_timber, Vector3(0.0, ph - 0.11, 0.0), Vector3(0.13, 0.17, full_d - 0.06), 0.014, xform, 0.7)

	# Longitudinal purlins under each slope
	for side in [-1.0, 1.0]:
		var purl_rot := Basis(Vector3.BACK, -side * slope_ang)
		for pf in [0.28, 0.62, 0.92]:
			var px: float = side * eave_x * pf
			var py: float = lerpf(ph, eave_y, pf) - 0.075
			var purl_xf: Transform3D = xform * Transform3D(purl_rot, Vector3(px, py, 0.0))
			_beveled_box_uv(st_timber, Vector3.ZERO, Vector3(0.11, 0.09, full_d - 0.08), 0.010, purl_xf, 0.7)

		# Eave fascia trim board
		_beveled_box_uv(st_timber, Vector3(side * (eave_x - 0.04), eave_y - 0.08, 0.0), Vector3(0.05, 0.14, full_d), 0.008, xform, 0.8)

	# Transverse rafters spaced every ~1.25 m along Z
	var rafter_cnt: int = maxi(3, int(round(d / 1.25)) + 1)
	for ri in range(rafter_cnt):
		var rz: float = lerpf(-half_d + 0.08, half_d - 0.08, float(ri) / float(maxi(1, rafter_cnt - 1)))
		for side in [-1.0, 1.0]:
			var raf_rot := Basis(Vector3.BACK, -side * slope_ang)
			var mid_x: float = side * eave_x * 0.48
			var mid_y: float = lerpf(ph, eave_y, 0.48) - 0.135
			var raf_xf: Transform3D = xform * Transform3D(raf_rot, Vector3(mid_x, mid_y, rz))
			_beveled_box_uv(st_timber, Vector3.ZERO, Vector3(slope_len * 0.94, 0.11, 0.09), 0.010, raf_xf, 0.8)


# ------------------------------------------------------------------ modular Foxhole bunker network

## Builds one of the 10 Foxhole-style modular bunker structures at Tier 1 (timber/sandbag),
## Tier 2 (heavy plank/revetted corrugated iron), or Tier 3 (reinforced beveled concrete).
## Returns {"mesh": ArrayMesh, "colliders": Array[Dictionary], "muzzle_points": Array[Vector3]}.
static func bunker_module_mesh(kind: String, tier: int = 1) -> Dictionary:
	var t: int = clampi(tier, 1, 3)
	var batch := SurfaceBatch.new()
	var colliders: Array[Dictionary] = []
	var muzzles: Array[Vector3] = []

	var style: Dictionary = _bunker_tier_style(t)
	var wall_mat: String = String(style["wall"])
	var floor_mat: String = String(style["floor"])
	var trim_mat: String = String(style["trim"])
	var roof_mat: String = String(style["roof"])
	var wall_t: float = float(style["thickness"])
	var half: float = BUNKER_SIZE * 0.5

	match kind:
		"corner":
			_build_bunker_corner(batch, colliders, muzzles, t, wall_mat, floor_mat, trim_mat, roof_mat, wall_t)
		"ramp":
			_build_bunker_ramp(batch, colliders, t, wall_mat, floor_mat, trim_mat, wall_t)
		"rifle_garrison":
			_build_bunker_shell(batch, colliders, t, wall_mat, floor_mat, trim_mat, roof_mat, wall_t, "firing_slit", "doorway", "solid", "solid", true, true)
			_build_rifle_garrison_features(batch, colliders, muzzles, t, wall_mat, trim_mat)
		"mg_garrison":
			_build_bunker_shell(batch, colliders, t, wall_mat, floor_mat, trim_mat, roof_mat, wall_t, "firing_slit", "doorway", "solid", "solid", true, true)
			_build_mg_garrison_features(batch, colliders, muzzles, t, wall_mat, trim_mat)
		"at_garrison":
			_build_bunker_shell(batch, colliders, t, wall_mat, floor_mat, trim_mat, roof_mat, wall_t, "solid", "doorway", "solid", "solid", true)
			_build_at_garrison_features(batch, colliders, muzzles, t, wall_mat, trim_mat)
		"howitzer_garrison":
			_build_bunker_shell(batch, colliders, t, wall_mat, floor_mat, trim_mat, roof_mat, wall_t, "solid", "doorway", "solid", "solid", false)
			_build_howitzer_garrison_features(batch, colliders, muzzles, t, wall_mat, trim_mat)
		"engine_room":
			_build_bunker_shell(batch, colliders, t, wall_mat, floor_mat, trim_mat, roof_mat, wall_t, "solid", "doorway", "solid", "solid", true)
			_build_engine_room_features(batch, colliders, t, trim_mat)
		"observation":
			_build_bunker_shell(batch, colliders, t, wall_mat, floor_mat, trim_mat, roof_mat, wall_t, "window", "doorway", "window", "window", true)
			_build_observation_features(batch, colliders, muzzles, t, wall_mat, trim_mat)
		"core":
			_build_bunker_shell(batch, colliders, t, wall_mat, floor_mat, trim_mat, roof_mat, wall_t, "doorway", "doorway", "firing_slit", "firing_slit", true)
			_build_core_features(batch, colliders, muzzles, t, trim_mat)
		_:
			# "square" (default modular bunker room)
			_build_bunker_shell(batch, colliders, t, wall_mat, floor_mat, trim_mat, roof_mat, wall_t, "firing_slit", "doorway", "doorway", "doorway", true)
			muzzles.append(Vector3(0.0, 1.40, -half - 0.05))

	return {
		"mesh": batch.commit(),
		"colliders": colliders,
		"muzzle_points": muzzles,
	}


static func _bunker_tier_style(tier: int) -> Dictionary:
	match tier:
		1:
			return {
				"wall": "timber_planks",
				"floor": "mud_earth",
				"trim": "timber_planks",
				"roof": "corrugated_iron",
				"thickness": 0.36,
			}
		2:
			return {
				"wall": "timber_planks",
				"floor": "timber_planks",
				"trim": "corrugated_iron",
				"roof": "corrugated_iron",
				"thickness": 0.44,
			}
		_:
			return {
				"wall": "concrete_reinforced",
				"floor": "concrete_weathered",
				"trim": "armor_slate",
				"roof": "concrete_reinforced",
				"thickness": 0.54,
			}


static func _build_bunker_shell(
	batch: SurfaceBatch,
	colliders: Array[Dictionary],
	tier: int,
	wall_mat: String,
	floor_mat: String,
	trim_mat: String,
	roof_mat: String,
	wall_t: float,
	front_open: String,
	rear_open: String,
	left_open: String,
	right_open: String,
	with_roof: bool,
	has_front_bay: bool = false
) -> void:
	var half: float = BUNKER_SIZE * 0.5
	var side_len: float = BUNKER_SIZE - wall_t * 2.0
	var st_floor: SurfaceTool = batch.get_st(PBRMaterials.get_mat(floor_mat))

	# Floor slab resting flush at y = 0.0
	beveled_box(st_floor, Vector3(0.0, -0.14, 0.0), Vector3(BUNKER_SIZE + 0.16, 0.28, BUNKER_SIZE + 0.16), 0.03)
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(0.0, -0.14, 0.0), Vector3(BUNKER_SIZE, 0.28, BUNKER_SIZE), Vector3.ZERO, "floor")

	# Tier 1 interior timber duckboards over compacted mud floor
	if tier == 1:
		var st_duck: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
		for i in range(6):
			var dz: float = lerpf(-1.75, 1.75, float(i) / 5.0)
			_beveled_box_uv(st_duck, Vector3(0.0, 0.018, dz), Vector3(3.8, 0.036, 0.42), 0.008, Transform3D.IDENTITY, 0.8)

	# Four modular enterable perimeter walls
	_append_wall_segment(batch, colliders, BUNKER_SIZE, BUNKER_HEIGHT, wall_t, front_open, wall_mat, trim_mat,
		Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -half + wall_t * 0.5)))
	_append_wall_segment(batch, colliders, BUNKER_SIZE, BUNKER_HEIGHT, wall_t, rear_open, wall_mat, trim_mat,
		Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, half - wall_t * 0.5)))
	_append_wall_segment(batch, colliders, side_len, BUNKER_HEIGHT, wall_t, left_open, wall_mat, trim_mat,
		Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-half + wall_t * 0.5, 0.0, 0.0)))
	_append_wall_segment(batch, colliders, side_len, BUNKER_HEIGHT, wall_t, right_open, wall_mat, trim_mat,
		Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(half - wall_t * 0.5, 0.0, 0.0)))

	# Corner structural columns & tier-specific reinforcement
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			if tier == 1:
				var st_post: SurfaceTool = batch.get_st(PBRMaterials.get_mat(trim_mat))
				_cylinder_ringed_uv(st_post, Vector3(sx * (half - 0.14), 0.0, sz * (half - 0.14)), Vector3.UP, 0.15, 0.14, BUNKER_HEIGHT + 0.12, 10, 2, false, true, 0.8)
			elif tier == 2:
				var st_col: SurfaceTool = batch.get_st(PBRMaterials.get_mat(trim_mat))
				beveled_box(st_col, Vector3(sx * (half - 0.06), BUNKER_HEIGHT * 0.5, sz * (half - 0.06)), Vector3(0.24, BUNKER_HEIGHT + 0.06, 0.24), 0.025)
			else:
				# Tier 3 monolithic chamfered concrete buttress piers & angled base glacis
				var st_conc: SurfaceTool = batch.get_st(PBRMaterials.get_mat("concrete_weathered"))
				beveled_box(st_conc, Vector3(sx * (half + 0.04), BUNKER_HEIGHT * 0.5, sz * (half + 0.04)), Vector3(0.46, BUNKER_HEIGHT + 0.08, 0.46), 0.07)

	# Tier-specific exterior armor / earthwork skirting
	if tier == 1:
		# Tier 1: Sandbag revetment breastwork along front (skip doorways and protruding garrison bays)
		if front_open != "doorway" and not has_front_bay:
			_build_sandbag_course_into(batch, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -half - 0.24)), BUNKER_SIZE - 0.2, 3, 0.96, 4, 8)
	elif tier == 2:
		# Tier 2: Exterior iron tie straps (split lower strap around doorways; avoid protruding bays)
		var st_iron: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
		var strap_faces: Array = [
			[-half - 0.03, front_open, has_front_bay],
			[half + 0.03, rear_open, false],
		]
		for face in strap_faces:
			var sz: float = float(face[0])
			var open_k: String = String(face[1])
			var bay_front: bool = bool(face[2])
			beveled_box(st_iron, Vector3(0.0, 2.38, sz), Vector3(BUNKER_SIZE + 0.06, 0.07, 0.06), 0.01)
			if bay_front:
				continue
			if open_k == "doorway":
				var wing_w: float = half + 0.03 - 0.72
				var wing_cx: float = 0.72 + wing_w * 0.5
				for sx in [-1.0, 1.0]:
					beveled_box(st_iron, Vector3(sx * wing_cx, 0.45, sz), Vector3(wing_w, 0.07, 0.06), 0.01)
			else:
				beveled_box(st_iron, Vector3(0.0, 0.45, sz), Vector3(BUNKER_SIZE + 0.06, 0.07, 0.06), 0.01)
	else:
		# Tier 3: Thick angled concrete anti-shell glacis apron (skip doorways and protruding bays)
		if front_open != "doorway" and not has_front_bay:
			var st_glacis: SurfaceTool = batch.get_st(PBRMaterials.get_mat("concrete_weathered"))
			var gl_xf := Transform3D(Basis(Vector3.RIGHT, 0.42), Vector3(0.0, 0.36, -half - 0.26))
			beveled_box(st_glacis, Vector3.ZERO, Vector3(BUNKER_SIZE + 0.32, 0.88, 0.46), 0.055, gl_xf)

	# Overhead roof assembly
	if with_roof:
		if tier == 1:
			# Log beams + corrugated roof sheeting + splinter earth/sandbag topper
			var st_log: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
			for xi in range(5):
				var lx: float = lerpf(-2.0, 2.0, float(xi) / 4.0)
				_cylinder_ringed_uv(st_log, Vector3(lx, BUNKER_HEIGHT - 0.08, -half - 0.12), Vector3.BACK, 0.11, 0.11, BUNKER_SIZE + 0.24, 10, 2, true, true, 0.8)
			_build_corrugated_roof_into(batch, Transform3D(Basis.IDENTITY, Vector3(0.0, BUNKER_HEIGHT + 0.02, 0.0)), BUNKER_SIZE, BUNKER_SIZE, 0.34, "corrugated_iron")
			_add_collider(colliders, Transform3D.IDENTITY, Vector3(0.0, BUNKER_HEIGHT + 0.18, 0.0), Vector3(BUNKER_SIZE + 0.2, 0.36, BUNKER_SIZE + 0.2), Vector3.ZERO, "roof")
		elif tier == 2:
			_build_corrugated_roof_into(batch, Transform3D(Basis.IDENTITY, Vector3(0.0, BUNKER_HEIGHT, 0.0)), BUNKER_SIZE + 0.12, BUNKER_SIZE + 0.12, 0.42, "corrugated_iron")
			_add_collider(colliders, Transform3D.IDENTITY, Vector3(0.0, BUNKER_HEIGHT + 0.20, 0.0), Vector3(BUNKER_SIZE + 0.24, 0.40, BUNKER_SIZE + 0.24), Vector3.ZERO, "roof")
		else:
			# Tier 3: Thick overhanging chamfered reinforced concrete blast slab
			var st_roof: SurfaceTool = batch.get_st(PBRMaterials.get_mat(roof_mat))
			var roof_h: float = 0.44
			beveled_box(st_roof, Vector3(0.0, BUNKER_HEIGHT + roof_h * 0.5, 0.0), Vector3(BUNKER_SIZE + 0.48, roof_h, BUNKER_SIZE + 0.48), 0.085)
			# Recessed steel vent cowl on roof corner
			var st_vent: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
			_cylinder_ringed_uv(st_vent, Vector3(1.65, BUNKER_HEIGHT + roof_h, 1.65), Vector3.UP, 0.16, 0.14, 0.32, 12, 1, false, true, 1.2)
			_cylinder_ringed_uv(st_vent, Vector3(1.65, BUNKER_HEIGHT + roof_h + 0.30, 1.65), Vector3.UP, 0.24, 0.06, 0.12, 12, 1, true, true, 1.2)
			_add_collider(colliders, Transform3D.IDENTITY, Vector3(0.0, BUNKER_HEIGHT + roof_h * 0.5, 0.0), Vector3(BUNKER_SIZE + 0.48, roof_h, BUNKER_SIZE + 0.48), Vector3.ZERO, "roof")


static func _build_bunker_corner(
	batch: SurfaceBatch,
	colliders: Array[Dictionary],
	muzzles: Array[Vector3],
	tier: int,
	wall_mat: String,
	floor_mat: String,
	trim_mat: String,
	roof_mat: String,
	wall_t: float
) -> void:
	var half: float = BUNKER_SIZE * 0.5
	var s_inv: float = sqrt(0.5)
	var st_floor: SurfaceTool = batch.get_st(PBRMaterials.get_mat(floor_mat))
	var st_roof: SurfaceTool = batch.get_st(PBRMaterials.get_mat(roof_mat))
	var st_wall: SurfaceTool = batch.get_st(PBRMaterials.get_mat(wall_mat))

	# Clean right-triangular corner floor trimmed flush with South (+Z), East (+X), and NW diagonal (x + z = 0)
	_beveled_tri_prism(
		st_floor,
		Vector2(half, half),
		Vector2(-half, half),
		Vector2(half, -half),
		-0.28,
		0.0,
		0.03,
		DEFAULT_UV_SCALE
	)

	# Four flush BoxShape3D floor colliders covering the entire walkable interior & both doorway thresholds
	var diag_slab_d: float = 0.885
	var diag_slab_l: float = (half * sqrt(2.0) - diag_slab_d) * 2.0
	var diag_slab_c: float = diag_slab_d * s_inv * 0.5
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(half * 0.5, -0.14, half * 0.5), Vector3(half, 0.28, half), Vector3.ZERO, "floor_se")
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(-half * 0.25, -0.14, half * 0.75), Vector3(half * 0.5, 0.28, half * 0.5), Vector3.ZERO, "floor_sw")
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(half * 0.75, -0.14, -half * 0.25), Vector3(half * 0.5, 0.28, half * 0.5), Vector3.ZERO, "floor_ne")
	_add_collider(colliders, Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(diag_slab_c, -0.14, diag_slab_c)), Vector3.ZERO, Vector3(diag_slab_l, 0.28, diag_slab_d), Vector3.ZERO, "floor_diag")

	# Two orthogonal rear/side connecting doorway walls (+Z and +X), centered on grid axes x=0 and z=0
	var orth_len: float = BUNKER_SIZE - wall_t * 2.0
	_append_wall_segment(batch, colliders, orth_len, BUNKER_HEIGHT, wall_t, "doorway", wall_mat, trim_mat,
		Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, half - wall_t * 0.5)))
	_append_wall_segment(batch, colliders, orth_len, BUNKER_HEIGHT, wall_t, "doorway", wall_mat, trim_mat,
		Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(half - wall_t * 0.5, 0.0, 0.0)))

	# Solid SE corner pier + SW/NE acute miter wedges sealing the 5 m snap-grid footprint cleanly
	var pier_bev: float = clampf(wall_t * 0.11, 0.016, 0.055)
	beveled_box(st_wall, Vector3(half - wall_t * 0.5, BUNKER_HEIGHT * 0.5, half - wall_t * 0.5), Vector3(wall_t, BUNKER_HEIGHT, wall_t), pier_bev)
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(half - wall_t * 0.5, BUNKER_HEIGHT * 0.5, half - wall_t * 0.5), Vector3(wall_t, BUNKER_HEIGHT, wall_t), Vector3.ZERO, "corner_pier_se")
	_beveled_tri_prism(st_wall, Vector2(-half + wall_t, half), Vector2(-half, half), Vector2(-half + wall_t, half - wall_t), 0.0, BUNKER_HEIGHT, 0.0, DEFAULT_UV_SCALE)
	_beveled_tri_prism(st_wall, Vector2(half, -half + wall_t), Vector2(half - wall_t, -half + wall_t), Vector2(half, -half), 0.0, BUNKER_HEIGHT, 0.0, DEFAULT_UV_SCALE)

	# 45-degree diagonal armored outer front-left wall with exterior flush on x + z = 0 inside [-2.5, +2.5]
	var diag_len: float = BUNKER_SIZE * sqrt(2.0) - wall_t * 2.0 - 0.08
	var diag_c: float = wall_t * s_inv * 0.5
	var diag_wall_xf := Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(diag_c, 0.0, diag_c))
	_append_wall_segment(batch, colliders, diag_len, BUNKER_HEIGHT, wall_t, "firing_slit", wall_mat, trim_mat, diag_wall_xf)

	if tier == 1:
		_build_sandbag_course_into(batch, Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(-0.18, 0.0, -0.18)), diag_len - 1.0, 3, 0.92, 4, 8)

	# Overhead beveled corner roof slab trimmed flush with wall exteriors + matching 4-slab roof colliders
	var roof_h: float = 0.34 if tier < 3 else 0.44
	var roof_y_mid: float = BUNKER_HEIGHT + roof_h * 0.5
	_beveled_tri_prism(
		st_roof,
		Vector2(half, half),
		Vector2(-half, half),
		Vector2(half, -half),
		BUNKER_HEIGHT,
		BUNKER_HEIGHT + roof_h,
		0.065,
		DEFAULT_UV_SCALE
	)
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(half * 0.5, roof_y_mid, half * 0.5), Vector3(half, roof_h, half), Vector3.ZERO, "roof_se")
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(-half * 0.25, roof_y_mid, half * 0.75), Vector3(half * 0.5, roof_h, half * 0.5), Vector3.ZERO, "roof_sw")
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(half * 0.75, roof_y_mid, -half * 0.25), Vector3(half * 0.5, roof_h, half * 0.5), Vector3.ZERO, "roof_ne")
	_add_collider(colliders, Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(diag_slab_c, roof_y_mid, diag_slab_c)), Vector3.ZERO, Vector3(diag_slab_l, roof_h, diag_slab_d), Vector3.ZERO, "roof_diag")

	muzzles.append(Vector3(-0.22, 1.40, -0.22))


static func _build_bunker_ramp(
	batch: SurfaceBatch,
	colliders: Array[Dictionary],
	tier: int,
	wall_mat: String,
	floor_mat: String,
	trim_mat: String,
	wall_t: float
) -> void:
	var st_deck: SurfaceTool = batch.get_st(PBRMaterials.get_mat(floor_mat if tier == 3 else "timber_planks"))
	var st_wall: SurfaceTool = batch.get_st(PBRMaterials.get_mat(wall_mat))
	var st_trim: SurfaceTool = batch.get_st(PBRMaterials.get_mat(trim_mat))

	var rise_h: float = 1.45
	var run_l: float = BUNKER_SIZE
	var ramp_len: float = sqrt(run_l * run_l + rise_h * rise_h)
	var pitch: float = atan2(rise_h, run_l)
	var deck_w: float = 3.20
	var deck_t: float = 0.24

	# Negative X-rotation lifts +Z upward to +rise_h while keeping -Z flush at y = 0.0
	var deck_basis := Basis(Vector3.RIGHT, -pitch)
	var deck_center: Vector3 = Vector3(0.0, rise_h * 0.5, 0.0) + deck_basis * Vector3(0.0, -deck_t * 0.5, 0.0)
	var deck_xf := Transform3D(deck_basis, deck_center)
	beveled_box(st_deck, Vector3.ZERO, Vector3(deck_w, deck_t, ramp_len), 0.025, deck_xf)
	_add_collider(colliders, Transform3D.IDENTITY, deck_center, Vector3(deck_w, deck_t, ramp_len), Vector3(-pitch, 0.0, 0.0), "ramp_deck")

	# Non-slip horizontal tread cleats stepped up the ramp surface
	for i in range(9):
		var f: float = (float(i) + 0.5) / 9.0
		var cz: float = lerpf(-run_l * 0.45, run_l * 0.45, f)
		var cy: float = rise_h * (cz / run_l + 0.5) + 0.0175
		_beveled_box_uv(st_trim, Vector3.ZERO, Vector3(deck_w - 0.16, 0.035, 0.11), 0.008, Transform3D(deck_basis, Vector3(0.0, cy, cz)), 1.2)

	# Solid earth/concrete foundation wedge supporting the underside of the ramp
	beveled_box(st_wall, Vector3(0.0, rise_h * 0.25, run_l * 0.25), Vector3(deck_w - 0.08, rise_h * 0.5, run_l * 0.48), 0.03)

	# Left and right beveled retaining side walls
	var side_h: float = rise_h + 1.05
	for sx in [-1.0, 1.0]:
		var wx: float = sx * (deck_w * 0.5 + wall_t * 0.5)
		beveled_box(st_wall, Vector3(wx, side_h * 0.5, 0.0), Vector3(wall_t, side_h, run_l), 0.04)
		beveled_box(st_trim, Vector3(wx, side_h + 0.05, 0.0), Vector3(wall_t + 0.06, 0.10, run_l + 0.06), 0.015)
		_add_collider(colliders, Transform3D.IDENTITY, Vector3(wx, side_h * 0.5, 0.0), Vector3(wall_t, side_h, run_l), Vector3.ZERO, "retaining_wall")

	if tier == 1:
		for sx in [-1.0, 1.0]:
			_build_sandbag_course_into(batch, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(sx * (deck_w * 0.5 + wall_t + 0.18), 0.0, 0.0)), run_l - 0.3, 3, 0.90, 4, 8)


static func _build_rifle_garrison_features(
	batch: SurfaceBatch,
	colliders: Array[Dictionary],
	muzzles: Array[Vector3],
	tier: int,
	wall_mat: String,
	trim_mat: String
) -> void:
	var half: float = BUNKER_SIZE * 0.5
	var st_wall: SurfaceTool = batch.get_st(PBRMaterials.get_mat(wall_mat))
	var st_trim: SurfaceTool = batch.get_st(PBRMaterials.get_mat(trim_mat))
	var st_wood: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))

	# Protruding armored fighting bay / 180-degree rifle cupola along front face
	beveled_box(st_wall, Vector3(0.0, 0.62, -half - 0.24), Vector3(2.8, 1.24, 0.52), 0.045)
	beveled_box(st_trim, Vector3(0.0, 1.88, -half - 0.28), Vector3(3.1, 0.24, 0.64), 0.03)
	for sx in [-1.0, 1.0]:
		var cheek_xf := Transform3D(Basis(Vector3.UP, sx * 0.62), Vector3(sx * 1.62, 1.06, -half - 0.10))
		beveled_box(st_wall, Vector3.ZERO, Vector3(0.42, 2.12, 0.68), 0.035, cheek_xf)
		beveled_box(st_trim, Vector3(0.0, 0.74, -0.22), Vector3(0.62, 0.16, 0.32), 0.02, cheek_xf)

	# Interior firing step bench with support trestle legs + collider, and ammo crate clear of bench
	beveled_box(st_wood, Vector3(0.0, 0.38, -half + 0.85), Vector3(3.2, 0.10, 0.55), 0.015)
	for lx in [-1.42, 0.0, 1.42]:
		beveled_box(st_wood, Vector3(lx, 0.17, -half + 0.85), Vector3(0.12, 0.34, 0.48), 0.012)
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(0.0, 0.215, -half + 0.85), Vector3(3.2, 0.43, 0.55), Vector3.ZERO, "firing_bench")

	_build_crate_into(batch, Transform3D(Basis.IDENTITY, Vector3(-1.42, 0.0, 0.55)), Vector3(0.78, 0.44, 0.48), "crate_wood")
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(-1.42, 0.22, 0.55), Vector3(0.78, 0.44, 0.48), Vector3.ZERO, "ammo_crate")
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(0.0, 0.62, -half - 0.24), Vector3(2.8, 1.24, 0.52), Vector3.ZERO, "garrison_bay")

	if tier == 3:
		# Raised reinforced concrete observation brow crown on roof
		beveled_box(st_wall, Vector3(0.0, BUNKER_HEIGHT + 0.64, -0.6), Vector3(2.6, 0.46, 2.2), 0.06)

	# Center & left/right oblique firing-arc muzzles clearing the front embrasure opening (|x| < 1.10) & bay sill
	muzzles.append(Vector3(0.0, 1.42, -half - 0.56))
	muzzles.append(Vector3(-0.92, 1.42, -half - 0.56))
	muzzles.append(Vector3(0.92, 1.42, -half - 0.56))


static func _build_mg_garrison_features(
	batch: SurfaceBatch,
	colliders: Array[Dictionary],
	muzzles: Array[Vector3],
	tier: int,
	wall_mat: String,
	trim_mat: String
) -> void:
	var half: float = BUNKER_SIZE * 0.5
	var st_armor: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate" if tier == 3 else trim_mat))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_wall: SurfaceTool = batch.get_st(PBRMaterials.get_mat(wall_mat))

	# Heavy armored protruding MG pillbox hood & blast shield over front embrasure
	beveled_box(st_wall, Vector3(0.0, 0.62, -half - 0.34), Vector3(2.3, 1.24, 0.68), 0.05)
	beveled_box(st_armor, Vector3(0.0, 1.82, -half - 0.40), Vector3(2.55, 0.32, 0.88), 0.035)
	for sx in [-1.0, 1.0]:
		beveled_box(st_armor, Vector3(sx * 1.06, 1.40, -half - 0.38), Vector3(0.32, 0.68, 0.72), 0.025)
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(0.0, 0.62, -half - 0.34), Vector3(2.3, 1.24, 0.68), Vector3.ZERO, "mg_casemate")

	# Mounted mid-poly heavy machine gun on pintle pedestal inside embrasure
	_cylinder_ringed_uv(st_gun, Vector3(0.0, 0.0, -half + 0.55), Vector3.UP, 0.14, 0.09, 1.26, 12, 2, false, true, 1.5)
	beveled_box(st_gun, Vector3(0.0, 1.38, -half + 0.36), Vector3(0.20, 0.22, 0.64), 0.016)
	# Twin water-cooled jacket + muzzle barrel projecting forward along -Z
	var mg_breech := Vector3(0.0, 1.40, -half + 0.08)
	var mg_len: float = 0.96
	_build_tank_barrel_into(batch, Transform3D(Basis.IDENTITY, mg_breech), "gunmetal_dark", mg_len, 0.052, 0.028, true)
	# Ammo belt box mounted on left side of receiver
	_beveled_box_uv(batch.get_st(PBRMaterials.get_mat("armor_olive")), Vector3(-0.22, 1.34, -half + 0.32), Vector3(0.16, 0.22, 0.30), 0.010, Transform3D.IDENTITY, 1.8)

	muzzles.append(mg_breech + Vector3(0.0, 0.0, -mg_len))


static func _build_at_garrison_features(
	batch: SurfaceBatch,
	colliders: Array[Dictionary],
	muzzles: Array[Vector3],
	tier: int,
	wall_mat: String,
	trim_mat: String
) -> void:
	var st_turret: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate" if tier == 3 else "armor_olive"))
	var st_wall: SurfaceTool = batch.get_st(PBRMaterials.get_mat(wall_mat))
	var st_trim: SurfaceTool = batch.get_st(PBRMaterials.get_mat(trim_mat))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))

	var roof_y: float = BUNKER_HEIGHT + (0.42 if tier == 3 else 0.32)
	var base_drop: float = 0.05 if tier == 3 else 0.25
	# Heavy reinforced armored turret base ring (skirted down into pitched T1/T2 roofs) + beveled AT casemate turret
	_cylinder_ringed_uv(st_wall, Vector3(0.0, roof_y - base_drop, -0.15), Vector3.UP, 1.55, 1.42, 0.33 + base_drop, 12, 1, true, true, 0.6)
	beveled_box(st_turret, Vector3(0.0, roof_y + 0.78, -0.10), Vector3(2.25, 1.05, 2.35), 0.14)
	# Sloped frontal glacis armor plate on AT turret
	var glacis_xf := Transform3D(Basis(Vector3.RIGHT, 0.32), Vector3(0.0, roof_y + 0.74, -1.24))
	beveled_box(st_turret, Vector3.ZERO, Vector3(2.05, 0.96, 0.34), 0.06, glacis_xf)
	# Cylindrical gun mantlet trunnion
	_cylinder_ringed_uv(st_trim, Vector3(-0.56, roof_y + 0.76, -1.28), Vector3.RIGHT, 0.28, 0.28, 1.12, 14, 1, true, true, 1.2)
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(0.0, roof_y + 0.68, -0.10), Vector3(2.35, 1.36, 2.45), Vector3.ZERO, "at_turret")

	# Full mid-poly 68 mm / 75 mm anti-tank cannon barrel with bore evacuator & slotted muzzle brake
	var breech_pos := Vector3(0.0, roof_y + 0.76, -1.28)
	var barrel_len: float = 2.75
	_build_tank_barrel_into(batch, Transform3D(Basis.IDENTITY, breech_pos), "gunmetal_dark", barrel_len, 0.105, 0.060, true)

	# Stacked brass AT shell casings inside rear bunker ready-rack
	for i in range(4):
		_cylinder_ringed_uv(st_brass, Vector3(-1.55 + float(i) * 0.16, 0.02, 0.55), Vector3.UP, 0.052, 0.044, 0.62, 10, 2, true, true, 2.0)

	muzzles.append(breech_pos + Vector3(0.0, 0.0, -barrel_len))


static func _build_howitzer_garrison_features(
	batch: SurfaceBatch,
	colliders: Array[Dictionary],
	muzzles: Array[Vector3],
	tier: int,
	wall_mat: String,
	trim_mat: String
) -> void:
	var st_wall: SurfaceTool = batch.get_st(PBRMaterials.get_mat(wall_mat))
	var st_armor: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate" if tier == 3 else "armor_olive"))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))

	# Open-top armored barbette parapet ring & thick recoil cheeks crowning the gun pit
	var pit_y: float = BUNKER_HEIGHT
	for sx in [-1.0, 1.0]:
		beveled_box(st_wall, Vector3(sx * 1.95, pit_y + 0.58, 0.0), Vector3(0.95, 1.16, BUNKER_SIZE + 0.24), 0.07)
		_add_collider(colliders, Transform3D.IDENTITY, Vector3(sx * 1.95, pit_y + 0.58, 0.0), Vector3(0.95, 1.16, BUNKER_SIZE + 0.24), Vector3.ZERO, "howitzer_cheek")
	# Rear overhead blast hood & split left/right front shield panels flanking a 0.90 m gun embrasure
	beveled_box(st_wall, Vector3(0.0, pit_y + 0.22, 1.55), Vector3(BUNKER_SIZE + 0.24, 0.44, 1.95), 0.06)
	for sx in [-1.0, 1.0]:
		beveled_box(st_armor, Vector3(sx * 1.025, pit_y + 0.36, -2.05), Vector3(1.15, 0.72, 0.55), 0.045)
		_add_collider(colliders, Transform3D.IDENTITY, Vector3(sx * 1.025, pit_y + 0.36, -2.05), Vector3(1.15, 0.72, 0.55), Vector3.ZERO, "howitzer_shield")

	# Heavy 150 mm howitzer traverse turntable, recoil carriage, and trunnion arms
	_cylinder_ringed_uv(st_armor, Vector3(0.0, 0.0, -0.15), Vector3.UP, 1.38, 1.24, 1.55, 16, 2, false, true, 0.8)
	for sx in [-1.0, 1.0]:
		beveled_box(st_armor, Vector3(sx * 0.56, 2.02, 0.05), Vector3(0.28, 1.18, 1.55), 0.035)
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(0.0, 1.15, -0.10), Vector3(2.4, 2.3, 2.4), Vector3.ZERO, "howitzer_mount")

	# Elevated 150 mm howitzer barrel pitched +28 degrees upward (+X rotation lifts -Z muzzle!)
	var elev_rad: float = deg_to_rad(28.0)
	var breech_pos := Vector3(0.0, 2.25, 0.15)
	var barrel_len: float = 3.25
	var gun_basis := Basis(Vector3.RIGHT, elev_rad)
	var gun_xf := Transform3D(gun_basis, breech_pos)
	_build_tank_barrel_into(batch, gun_xf, "gunmetal_dark", barrel_len, 0.155, 0.108, true)

	# Twin hydraulic recoil recuperator cylinders under the howitzer breech
	for sx in [-0.20, 0.20]:
		var rec_base: Vector3 = gun_xf * Vector3(sx, -0.22, 0.10)
		_cylinder_ringed_uv(st_gun, rec_base, gun_basis * Vector3.FORWARD, 0.068, 0.062, 1.55, 12, 2, true, true, 1.6)
	# Breech block & elevation handwheel
	beveled_box(st_gun, Vector3(0.0, 0.0, 0.34), Vector3(0.42, 0.44, 0.52), 0.03, gun_xf)
	_cylinder_ringed_uv(st_gun, Vector3(0.74, 2.05, 0.18), Vector3.RIGHT, 0.22, 0.22, 0.05, 14, 1, true, true, 2.0)

	# Ready-use 150 mm brass artillery shells racked inside rear niche
	for i in range(4):
		_cylinder_ringed_uv(st_brass, Vector3(-1.35 + float(i) * 0.22, 0.02, 1.45), Vector3.UP, 0.075, 0.062, 0.78, 12, 2, true, true, 1.8)
	# Extra armored trim band on split left/right front shield panels (central embrasure x in [-0.44, +0.44] open)
	var st_shield_trim: SurfaceTool = batch.get_st(PBRMaterials.get_mat(trim_mat))
	for sx in [-1.0, 1.0]:
		beveled_box(st_shield_trim, Vector3(sx * 1.04, pit_y + 0.74, -2.05), Vector3(1.20, 0.12, 0.64), 0.02)

	muzzles.append(breech_pos + gun_basis * Vector3(0.0, 0.0, -barrel_len))


static func _build_engine_room_features(
	batch: SurfaceBatch,
	colliders: Array[Dictionary],
	tier: int,
	trim_mat: String
) -> void:
	var st_eng: SurfaceTool = batch.get_st(PBRMaterials.get_mat("armor_slate"))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))
	var st_trim: SurfaceTool = batch.get_st(PBRMaterials.get_mat(trim_mat))

	# Heavy industrial diesel generator skid, crankcase, 4 cylinder heads, dynamo, & flywheel
	beveled_box(st_gun, Vector3(-0.35, 0.12, -0.35), Vector3(1.55, 0.24, 2.25), 0.025)
	beveled_box(st_eng, Vector3(-0.35, 0.76, -0.55), Vector3(1.05, 1.05, 1.45), 0.05)
	# 4 ribbed cylinder valve heads on top of the diesel block
	for ci in range(4):
		var cz: float = -1.05 + float(ci) * 0.34
		beveled_box(st_gun, Vector3(-0.35, 1.38, cz), Vector3(0.68, 0.26, 0.24), 0.02)
	# Rear cylindrical alternator/dynamo drum & copper-brass control gauge box
	_cylinder_ringed_uv(st_eng, Vector3(-0.35, 0.72, 0.18), Vector3.BACK, 0.42, 0.40, 0.68, 16, 2, true, true, 1.2)
	_cylinder_ringed_uv(st_gun, Vector3(-0.35, 0.72, -1.30), Vector3.FORWARD, 0.46, 0.46, 0.16, 16, 1, true, true, 1.4)
	beveled_box(st_brass, Vector3(0.24, 1.15, 0.35), Vector3(0.18, 0.42, 0.48), 0.015)

	# Roof-piercing flanged steel exhaust stack with standoff-mounted rain cap
	var roof_y: float = BUNKER_HEIGHT + (0.42 if tier == 3 else 0.30)
	_cylinder_ringed_uv(st_gun, Vector3(-0.35, 1.45, -0.75), Vector3.UP, 0.13, 0.12, roof_y + 1.15 - 1.45, 14, 3, false, true, 1.2)
	_cylinder_ringed_uv(st_gun, Vector3(-0.35, roof_y + 0.02, -0.75), Vector3.UP, 0.24, 0.24, 0.10, 14, 1, true, true, 1.5)
	for si in range(3):
		var s_ang: float = TAU * float(si) / 3.0
		var st_x: float = -0.35 + cos(s_ang) * 0.105
		var st_z: float = -0.75 + sin(s_ang) * 0.105
		beveled_box(st_gun, Vector3(st_x, roof_y + 1.17, st_z), Vector3(0.024, 0.12, 0.024), 0.004)
	_cylinder_ringed_uv(st_trim, Vector3(-0.35, roof_y + 1.20, -0.75), Vector3.UP, 0.22, 0.06, 0.14, 12, 1, true, true, 1.5)

	# Two fuel drums staged along east interior wall
	_build_fuel_drum_into(batch, Transform3D(Basis.IDENTITY, Vector3(1.42, 0.0, -0.95)))
	_build_fuel_drum_into(batch, Transform3D(Basis.IDENTITY, Vector3(1.42, 0.0, -0.25)))

	# Exterior side louver vents
	for sx in [-1.0, 1.0]:
		beveled_box(st_gun, Vector3(sx * (BUNKER_SIZE * 0.5 + 0.04), 1.85, -0.2), Vector3(0.12, 0.85, 1.25), 0.016)

	_add_collider(colliders, Transform3D.IDENTITY, Vector3(-0.35, 0.80, -0.35), Vector3(1.55, 1.60, 2.25), Vector3.ZERO, "diesel_generator")
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(1.42, 0.44, -0.60), Vector3(0.68, 0.88, 1.45), Vector3.ZERO, "fuel_drums")


static func _build_observation_features(
	batch: SurfaceBatch,
	colliders: Array[Dictionary],
	muzzles: Array[Vector3],
	tier: int,
	wall_mat: String,
	trim_mat: String
) -> void:
	var st_wall: SurfaceTool = batch.get_st(PBRMaterials.get_mat(wall_mat))
	var st_trim: SurfaceTool = batch.get_st(PBRMaterials.get_mat(trim_mat))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_glass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("dark_glass"))

	var roof_y: float = BUNKER_HEIGHT + (0.42 if tier == 3 else 0.34)
	var base_drop: float = 0.04 if tier == 3 else 0.25
	# Elevated armored 360-degree observation cupola (skirted into pitched T1/T2 roofs) with dark vision glass band
	_cylinder_ringed_uv(st_wall, Vector3(0.0, roof_y - base_drop, 0.0), Vector3.UP, 1.45, 1.38, 0.68 + base_drop, 12, 1, true, true, 0.65)
	_cylinder_ringed_uv(st_glass, Vector3(0.0, roof_y + 0.68, 0.0), Vector3.UP, 1.26, 1.26, 0.34, 12, 1, false, false, 1.2)
	# Structural vision-slit mullions around the glass ring
	for mi in range(6):
		var ang: float = TAU * float(mi) / 6.0
		var mx: float = cos(ang) * 1.32
		var mz: float = sin(ang) * 1.32
		beveled_box(st_trim, Vector3.ZERO, Vector3(0.18, 0.40, 0.18), 0.02, Transform3D(Basis(Vector3.UP, -ang), Vector3(mx, roof_y + 0.85, mz)))
	# Chamfered cupola roof dome
	_cylinder_ringed_uv(st_trim, Vector3(0.0, roof_y + 1.02, 0.0), Vector3.UP, 1.52, 1.12, 0.32, 12, 2, true, true, 0.7)
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(0.0, roof_y + 0.68, 0.0), Vector3(2.8, 1.36, 2.8), Vector3.ZERO, "observation_cupola")

	# Tall braced steel radio/intel mast + dipole crossbars + directional dish
	var mast_base: float = roof_y + 1.32
	_cylinder_ringed_uv(st_gun, Vector3(0.0, mast_base, 0.0), Vector3.UP, 0.095, 0.055, 2.75, 10, 3, false, true, 1.5)
	beveled_box(st_gun, Vector3(0.0, mast_base + 1.85, 0.0), Vector3(1.65, 0.06, 0.06), 0.01)
	beveled_box(st_gun, Vector3(0.0, mast_base + 2.35, 0.0), Vector3(0.06, 0.06, 1.45), 0.01)
	_cylinder_ringed_uv(st_trim, Vector3(0.0, mast_base + 1.15, -0.18), Vector3.FORWARD, 0.48, 0.18, 0.24, 14, 1, true, true, 1.4)

	muzzles.append(Vector3(0.0, roof_y + 0.85, -1.42))


static func _build_core_features(
	batch: SurfaceBatch,
	colliders: Array[Dictionary],
	muzzles: Array[Vector3],
	tier: int,
	trim_mat: String
) -> void:
	var half: float = BUNKER_SIZE * 0.5
	var st_wood: SurfaceTool = batch.get_st(PBRMaterials.get_mat("timber_planks"))
	var st_gun: SurfaceTool = batch.get_st(PBRMaterials.get_mat("gunmetal_dark"))
	var st_trim: SurfaceTool = batch.get_st(PBRMaterials.get_mat(trim_mat))
	var st_brass: SurfaceTool = batch.get_st(PBRMaterials.get_mat("brass_casing"))

	# Central tactical HQ map & radio desk inside the bunker core (leaves full walkaround aisles!)
	beveled_box(st_wood, Vector3(0.0, 0.84, 0.0), Vector3(1.45, 0.10, 0.96), 0.016)
	for sx in [-0.62, 0.62]:
		for sz in [-0.38, 0.38]:
			beveled_box(st_wood, Vector3(sx, 0.41, sz), Vector3(0.10, 0.82, 0.10), 0.012)
	# Field radio transceiver console & brass dial panel sitting on the core table
	beveled_box(st_gun, Vector3(-0.36, 1.08, -0.18), Vector3(0.52, 0.38, 0.36), 0.018)
	beveled_box(st_brass, Vector3(-0.36, 1.10, 0.01), Vector3(0.38, 0.18, 0.03), 0.005)
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(0.0, 0.55, 0.0), Vector3(1.45, 1.10, 0.96), Vector3.ZERO, "command_table")

	# Stocked military supply crates in interior corners
	_build_crate_into(batch, Transform3D(Basis(Vector3.UP, 0.12), Vector3(-1.42, 0.0, -1.25)), Vector3(0.86, 0.52, 0.56), "crate_wood")
	_build_crate_into(batch, Transform3D(Basis(Vector3.UP, -0.18), Vector3(1.42, 0.0, 1.18)), Vector3(0.82, 0.48, 0.54), "crate_wood")
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(-1.42, 0.26, -1.25), Vector3(0.88, 0.52, 0.58), Vector3.ZERO, "supply_crate_nw")
	_add_collider(colliders, Transform3D.IDENTITY, Vector3(1.42, 0.24, 1.18), Vector3(0.84, 0.48, 0.56), Vector3.ZERO, "supply_crate_se")

	# Roof command radio whip mast & armored periscope hatch
	var roof_y: float = BUNKER_HEIGHT + (0.42 if tier == 3 else 0.34)
	beveled_box(st_trim, Vector3(0.65, roof_y + 0.12, -0.55), Vector3(0.95, 0.24, 0.95), 0.03)
	_cylinder_ringed_uv(st_gun, Vector3(-1.35, roof_y, -1.35), Vector3.UP, 0.065, 0.025, 2.85, 8, 3, false, true, 1.5)
	beveled_box(st_gun, Vector3(-1.35, roof_y + 2.25, -1.35), Vector3(0.95, 0.04, 0.04), 0.008)

	muzzles.append(Vector3(-half - 0.05, 1.40, 0.0))
	muzzles.append(Vector3(half + 0.05, 1.40, 0.0))


# ------------------------------------------------------------------ collider helper

## Creates a StaticBody3D populated with BoxShape3D CollisionShape3Ds matching `colliders`,
## attaches it to `parent` (if non-null), and returns it.
static func attach_colliders(parent: Node3D, colliders: Array[Dictionary], collision_layer: int = 1) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "MidPolyColliders"
	body.collision_layer = collision_layer
	body.collision_mask = 0

	for i in range(colliders.size()):
		var desc: Dictionary = colliders[i]
		var box_size: Vector3 = desc.get("size", Vector3.ZERO) as Vector3
		if box_size.x <= 0.001 or box_size.y <= 0.001 or box_size.z <= 0.001:
			continue
		var cs := CollisionShape3D.new()
		cs.name = "%s_%d" % [String(desc.get("tag", "box")), i]
		cs.position = desc.get("center", Vector3.ZERO) as Vector3
		cs.rotation = desc.get("rotation", Vector3.ZERO) as Vector3
		var shape := BoxShape3D.new()
		shape.size = box_size
		cs.shape = shape
		body.add_child(cs)

	if parent != null:
		parent.add_child(body)
	return body


# ------------------------------------------------------------------ internal geometry utilities

static func _resolve_mat(mat_or_key: Variant, fallback_key: String) -> Material:
	if mat_or_key is Material:
		return mat_or_key as Material
	if mat_or_key is String and not String(mat_or_key).is_empty():
		return PBRMaterials.get_mat(String(mat_or_key))
	return PBRMaterials.get_mat(fallback_key)


static func _add_collider(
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


static func _box_uv(p: Vector3, axis_n: Vector3, uv_scale: float) -> Vector2:
	var ax: float = absf(axis_n.x)
	var ay: float = absf(axis_n.y)
	var az: float = absf(axis_n.z)
	if ay >= ax and ay >= az:
		return Vector2(p.x * uv_scale, p.z * uv_scale)
	if ax >= az:
		return Vector2(p.z * uv_scale, -p.y * uv_scale)
	return Vector2(p.x * uv_scale, -p.y * uv_scale)


static func _emit_plain_box(
	st: SurfaceTool,
	center: Vector3,
	h: Vector3,
	xform: Transform3D,
	n_basis: Basis,
	is_ident: bool,
	flip_winding: bool,
	uv_scale: float
) -> void:
	_emit_quad_xform(st, Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, -h.y, h.z),
		Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT, center, xform, n_basis, is_ident, flip_winding, uv_scale)
	_emit_quad_xform(st, Vector3(-h.x, -h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, h.y, -h.z), Vector3(-h.x, -h.y, -h.z),
		Vector3.LEFT, Vector3.LEFT, Vector3.LEFT, Vector3.LEFT, Vector3.LEFT, center, xform, n_basis, is_ident, flip_winding, uv_scale)
	_emit_quad_xform(st, Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z),
		Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, center, xform, n_basis, is_ident, flip_winding, uv_scale)
	_emit_quad_xform(st, Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, -h.y, -h.z), Vector3(-h.x, -h.y, -h.z),
		Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, center, xform, n_basis, is_ident, flip_winding, uv_scale)
	_emit_quad_xform(st, Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z),
		Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK, center, xform, n_basis, is_ident, flip_winding, uv_scale)
	_emit_quad_xform(st, Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z),
		Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD, center, xform, n_basis, is_ident, flip_winding, uv_scale)


static func _emit_quad_xform(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3, d: Vector3,
	na: Vector3, nb: Vector3, nc: Vector3, nd: Vector3,
	want_local: Vector3,
	center: Vector3,
	xform: Transform3D,
	n_basis: Basis,
	is_ident: bool,
	flip_winding: bool,
	uv_scale: float
) -> void:
	_emit_tri_xform(st, a, b, c, na, nb, nc, want_local, center, xform, n_basis, is_ident, flip_winding, uv_scale)
	_emit_tri_xform(st, a, c, d, na, nc, nd, want_local, center, xform, n_basis, is_ident, flip_winding, uv_scale)


static func _emit_tri_xform(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3,
	na: Vector3, nb: Vector3, nc: Vector3,
	want_local: Vector3,
	center: Vector3,
	xform: Transform3D,
	n_basis: Basis,
	is_ident: bool,
	flip_winding: bool,
	uv_scale: float
) -> void:
	var geo: Vector3 = (c - a).cross(b - a)
	if geo.length_squared() < 1e-12:
		return
	var reverse: bool = geo.dot(want_local) < 0.0
	if flip_winding:
		reverse = not reverse

	var p0: Vector3 = a + center
	var p1: Vector3 = (c if reverse else b) + center
	var p2: Vector3 = (b if reverse else c) + center

	var n0: Vector3 = na
	var n1: Vector3 = nc if reverse else nb
	var n2: Vector3 = nb if reverse else nc

	var uv0: Vector2 = _box_uv(p0, want_local, uv_scale)
	var uv1: Vector2 = _box_uv(p1, want_local, uv_scale)
	var uv2: Vector2 = _box_uv(p2, want_local, uv_scale)

	if not is_ident:
		p0 = xform * p0
		p1 = xform * p1
		p2 = xform * p2
		n0 = (n_basis * n0).normalized()
		n1 = (n_basis * n1).normalized()
		n2 = (n_basis * n2).normalized()

	if not n0.is_finite() or n0.length_squared() < 1e-8:
		n0 = Vector3.UP
	if not n1.is_finite() or n1.length_squared() < 1e-8:
		n1 = Vector3.UP
	if not n2.is_finite() or n2.length_squared() < 1e-8:
		n2 = Vector3.UP

	if not st.has_meta(&"_mpk_has_verts"):
		st.set_meta(&"_mpk_has_verts", true)
	st.set_normal(n0)
	st.set_uv(uv0)
	st.add_vertex(p0)
	st.set_normal(n1)
	st.set_uv(uv1)
	st.add_vertex(p1)
	st.set_normal(n2)
	st.set_uv(uv2)
	st.add_vertex(p2)


static func _emit_tri_direct(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3,
	na: Vector3, nb: Vector3, nc: Vector3,
	uva: Vector2, uvb: Vector2, uvc: Vector2,
	want_out: Vector3
) -> void:
	var geo: Vector3 = (c - a).cross(b - a)
	if geo.length_squared() < 1e-12:
		return
	var rev: bool = geo.dot(want_out) < 0.0
	var p1: Vector3 = c if rev else b
	var p2: Vector3 = b if rev else c
	var n0: Vector3 = na if (na.is_finite() and na.length_squared() > 1e-8) else Vector3.UP
	var n1: Vector3 = (nc if rev else nb)
	var n2: Vector3 = (nb if rev else nc)
	if not n1.is_finite() or n1.length_squared() < 1e-8:
		n1 = Vector3.UP
	if not n2.is_finite() or n2.length_squared() < 1e-8:
		n2 = Vector3.UP
	var uv1: Vector2 = uvc if rev else uvb
	var uv2: Vector2 = uvb if rev else uvc

	if not st.has_meta(&"_mpk_has_verts"):
		st.set_meta(&"_mpk_has_verts", true)
	st.set_normal(n0)
	st.set_uv(uva)
	st.add_vertex(a)
	st.set_normal(n1)
	st.set_uv(uv1)
	st.add_vertex(p1)
	st.set_normal(n2)
	st.set_uv(uv2)
	st.add_vertex(p2)


static func _beveled_tri_prism(
	st: SurfaceTool,
	p0: Vector2,
	p1: Vector2,
	p2: Vector2,
	y_bot: float,
	y_top: float,
	bevel: float,
	uv_scale: float
) -> void:
	var pts: Array[Vector2] = [p0, p1, p2]
	var h: float = y_top - y_bot
	if h < 1e-4:
		return
	var b: float = clampf(bevel, 0.0, h * 0.42)

	var edge_n: Array[Vector2] = []
	var edge_dir: Array[Vector2] = []
	var edge_d: Array[float] = []
	for k in range(3):
		var a: Vector2 = pts[k]
		var b_pt: Vector2 = pts[(k + 1) % 3]
		var c: Vector2 = pts[(k + 2) % 3]
		var e: Vector2 = b_pt - a
		var e_len: float = e.length()
		if e_len < 1e-5:
			return
		var dir2: Vector2 = e / e_len
		var n2 := Vector2(dir2.y, -dir2.x)
		if n2.dot(c - a) > 0.0:
			n2 = -n2
		edge_n.append(n2)
		edge_dir.append(dir2)
		edge_d.append(n2.dot(a) - b)

	var inset: Array[Vector2] = []
	if b > 0.001:
		for k in range(3):
			var km: int = (k + 2) % 3
			var n1: Vector2 = edge_n[km]
			var n2: Vector2 = edge_n[k]
			var d1: float = edge_d[km]
			var d2: float = edge_d[k]
			var det: float = n1.x * n2.y - n1.y * n2.x
			if absf(det) < 1e-6:
				inset.append(pts[k])
			else:
				inset.append(Vector2(
					(d1 * n2.y - n1.y * d2) / det,
					(n1.x * d2 - d1 * n2.x) / det
				))
	else:
		inset = [p0, p1, p2]

	var t0 := Vector3(inset[0].x, y_top, inset[0].y)
	var t1 := Vector3(inset[1].x, y_top, inset[1].y)
	var t2 := Vector3(inset[2].x, y_top, inset[2].y)
	_emit_tri_direct(st, t0, t1, t2, Vector3.UP, Vector3.UP, Vector3.UP,
		Vector2(t0.x * uv_scale, t0.z * uv_scale),
		Vector2(t1.x * uv_scale, t1.z * uv_scale),
		Vector2(t2.x * uv_scale, t2.z * uv_scale),
		Vector3.UP)

	var b0 := Vector3(inset[0].x, y_bot, inset[0].y)
	var b1 := Vector3(inset[1].x, y_bot, inset[1].y)
	var b2 := Vector3(inset[2].x, y_bot, inset[2].y)
	_emit_tri_direct(st, b0, b2, b1, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN,
		Vector2(b0.x * uv_scale, b0.z * uv_scale),
		Vector2(b2.x * uv_scale, b2.z * uv_scale),
		Vector2(b1.x * uv_scale, b1.z * uv_scale),
		Vector3.DOWN)

	var y_hi: float = y_top - b
	var y_lo: float = y_bot + b
	for k in range(3):
		var kn: int = (k + 1) % 3
		var n2: Vector2 = edge_n[k]
		var dir2: Vector2 = edge_dir[k]
		var out_n := Vector3(n2.x, 0.0, n2.y)
		var pa2: Vector2 = pts[k]
		var pb2: Vector2 = pts[kn]
		var edge_l: float = (pb2 - pa2).length()

		var s_a_hi := Vector3(pa2.x, y_hi, pa2.y)
		var s_b_hi := Vector3(pb2.x, y_hi, pb2.y)
		var s_b_lo := Vector3(pb2.x, y_lo, pb2.y)
		var s_a_lo := Vector3(pa2.x, y_lo, pa2.y)
		var uv_a_hi := Vector2(0.0, -y_hi * uv_scale)
		var uv_b_hi := Vector2(edge_l * uv_scale, -y_hi * uv_scale)
		var uv_b_lo := Vector2(edge_l * uv_scale, -y_lo * uv_scale)
		var uv_a_lo := Vector2(0.0, -y_lo * uv_scale)

		if y_hi - y_lo > 1e-4:
			_emit_tri_direct(st, s_a_hi, s_b_hi, s_b_lo, out_n, out_n, out_n, uv_a_hi, uv_b_hi, uv_b_lo, out_n)
			_emit_tri_direct(st, s_a_hi, s_b_lo, s_a_lo, out_n, out_n, out_n, uv_a_hi, uv_b_lo, uv_a_lo, out_n)

		if b > 0.001:
			var ia2: Vector2 = inset[k]
			var ib2: Vector2 = inset[kn]
			var u_ia: float = (ia2 - pa2).dot(dir2) * uv_scale
			var u_ib: float = (ib2 - pa2).dot(dir2) * uv_scale

			var tn: Vector3 = (out_n + Vector3.UP).normalized()
			var tn_top: Vector3 = tn.lerp(Vector3.UP, 0.30).normalized()
			var tn_side: Vector3 = tn.lerp(out_n, 0.30).normalized()
			var ti_a := Vector3(ia2.x, y_top, ia2.y)
			var ti_b := Vector3(ib2.x, y_top, ib2.y)
			var uv_ti_a := Vector2(u_ia, -y_top * uv_scale)
			var uv_ti_b := Vector2(u_ib, -y_top * uv_scale)
			_emit_tri_direct(st, ti_a, ti_b, s_b_hi, tn_top, tn_top, tn_side, uv_ti_a, uv_ti_b, uv_b_hi, tn)
			_emit_tri_direct(st, ti_a, s_b_hi, s_a_hi, tn_top, tn_side, tn_side, uv_ti_a, uv_b_hi, uv_a_hi, tn)

			var bn: Vector3 = (out_n + Vector3.DOWN).normalized()
			var bn_bot: Vector3 = bn.lerp(Vector3.DOWN, 0.30).normalized()
			var bn_side: Vector3 = bn.lerp(out_n, 0.30).normalized()
			var bi_a := Vector3(ia2.x, y_bot, ia2.y)
			var bi_b := Vector3(ib2.x, y_bot, ib2.y)
			var uv_bi_a := Vector2(u_ia, -y_bot * uv_scale)
			var uv_bi_b := Vector2(u_ib, -y_bot * uv_scale)
			_emit_tri_direct(st, s_a_lo, s_b_lo, bi_b, bn_side, bn_side, bn_bot, uv_a_lo, uv_b_lo, uv_bi_b, bn)
			_emit_tri_direct(st, s_a_lo, bi_b, bi_a, bn_side, bn_bot, bn_bot, uv_a_lo, uv_bi_b, uv_bi_a, bn)
