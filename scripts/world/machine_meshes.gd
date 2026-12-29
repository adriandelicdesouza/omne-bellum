class_name MachineMeshes
extends RefCounted
## Aircraft and armour that later eras bring (D8), built in the same way as the truck and the gun; the light plane,
## helicopter, small drone and patrol car are downloaded models (THIRD-PARTY-NOTICES.md).
## Every model faces -Z and stands or hovers with its lowest point near y = 0. Moving parts are
## separate meshes that MachinesView turns.

## Paint for a side's vehicles, taken from its cloth so that armies match their country.
static func paint(side: String) -> Color:
	return SoldierView._paint(EraLoader.look(side), "helmet", MeshKit.OLIVE)

## A small four-rotor drone; `armed` hangs a shaped charge under it. Its rotors are at ROTORS.
static func quad(armed: bool) -> ArrayMesh:
	var k := MeshKit.new()
	k.push_at(Vector3(0, 0, 0.134))
	BakedModel.of("quadcopter").add_to(k, "body", {"fixed": Color(0.30, 0.31, 0.32) if armed else Color(0.75, 0.77, 0.78)})
	k.pop()
	if armed:
		var green := MeshKit.shade(MeshKit.OLIVE, 1.1)
		k.tube(Vector3(0, -0.075, 0.16), Vector3(0, -0.075, -0.14), 0.040, 0.040, green, 16)
		k.tube(Vector3(0, -0.075, -0.14), Vector3(0, -0.075, -0.26), 0.040, 0.010, green, 16)
		k.tube(Vector3(0, -0.075, -0.26), Vector3(0, -0.075, -0.30), 0.010, 0.007, MeshKit.STEEL, 10)
		for z in [-0.09, 0.10]:
			k.block(Vector3(0, -0.055, z), Vector3(0.088, 0.075, 0.018), MeshKit.DARK, 0.004)
		for x in [-0.030, 0.030]:
			k.tube(Vector3(x, -0.035, -0.12), Vector3(x * 0.3, -0.075, -0.27), 0.003, 0.003, Color(0.35, 0.05, 0.03, 0.6), 6)
	return k.commit()

static func quad_rotors() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in range(4):
		out.append(BakedModel.of("quadcopter").pivot("rotor_%d" % i) + Vector3(0, 0, 0.134))
	return out

## Two crossed blades; `length` is the radius.
static func rotor(length: float, chord: float, blades: int = 2) -> ArrayMesh:
	var k := MeshKit.new()
	for i in range(blades):
		k.push_at(Vector3.ZERO, TAU * i / blades, 0.015)
		k.box(Vector3(0, 0, -length * 0.5), Vector3(chord, maxf(0.004, chord * 0.10), length), MeshKit.DARK)
		k.pop()
	return k.commit()

## High-winged light plane, or with `slim` a surveillance drone with a pusher propeller.
static func plane(slim: bool) -> ArrayMesh:
	var k := MeshKit.new()
	if not slim:
		BakedModel.of("light_plane").add_to(k, "body", {"paint": Color(0.20, 0.215, 0.13, 0.7)})
		return k.commit()
	var c := Color(0.36, 0.37, 0.37, 0.6)
	var dark := MeshKit.shade(c, 0.6)
	# Body: a bulged nose over the aerial, thinning to the engine at the back
	var rings: Array = [[-4.05, 0.62, 0.05, 0.05], [-3.85, 0.63, 0.20, 0.20], [-3.40, 0.65, 0.35, 0.40], [-2.70, 0.64, 0.40, 0.45], [-1.90, 0.58, 0.36, 0.35], [-0.6, 0.54, 0.33, 0.30], [1.2, 0.52, 0.31, 0.28], [2.10, 0.52, 0.27, 0.26], [2.42, 0.52, 0.17, 0.17]]
	_loft(k, rings, c, 20)
	_wing(k, Vector3(0, 0.62, -0.25), 7.4, 1.05, 0.48, 0.13, 0.05, c)
	for side in [-1.0, 1.0]:
		k.push_at(Vector3(side * 0.16, 0.58, 1.75), 0.0, 0.0, side * -0.62 if side > 0.0 else 0.62)
		_half_wing(k, side, 1.75, 0.62, 0.36, 0.06, 0.05, c)
		k.pop()
		# Pylon and a slim pod under each wing
		k.block(Vector3(side * 1.9, 0.52, -0.20), Vector3(0.05, 0.14, 0.45), dark, 0.012)
		k.tube(Vector3(side * 1.9, 0.42, 0.45), Vector3(side * 1.9, 0.42, -0.85), 0.065, 0.065, dark, 14)
		k.ball(Vector3(side * 1.9, 0.42, -0.85), Vector3(0.065, 0.065, 0.12), MeshKit.DARK, 7, 14)
	k.plate([Vector2(1.45, 0.40), Vector2(1.80, -0.12), Vector2(2.15, -0.12), Vector2(2.20, 0.40)], 0.05, c, 0.012)
	k.block(Vector3(0, 0.84, 1.10), Vector3(0.24, 0.16, 0.75), dark, 0.05) # air intake
	# Camera ball
	k.tube(Vector3(0, 0.28, -2.75), Vector3(0, 0.16, -2.75), 0.17, 0.17, dark, 16)
	k.ball(Vector3(0, 0.12, -2.75), Vector3(0.18, 0.18, 0.18), MeshKit.shade(c, 0.35), 9, 18)
	k.tube(Vector3(0, 0.10, -2.88), Vector3(0, 0.09, -2.94), 0.075, 0.075, Color(0.02, 0.025, 0.03, 0.08), 14)
	return k.commit()

## A tube through rings of [z, middle y, half width, half height].
static func _loft(k: MeshKit, rings: Array, color: Color, sides: int) -> void:
	for r in range(rings.size() - 1):
		var a: Array = rings[r]
		var b: Array = rings[r + 1]
		for i in range(sides):
			var p := TAU * i / sides
			var q := TAU * (i + 1) / sides
			var corner := func(ring: Array, at: float) -> Vector3: return Vector3(sin(at) * ring[2], ring[1] + cos(at) * ring[3], ring[0])
			var tilt := (float(a[2]) - float(b[2])) / (float(b[0]) - float(a[0]))
			var n0 := Vector3(sin(p), cos(p), tilt).normalized()
			var n1 := Vector3(sin(q), cos(q), tilt).normalized()
			k.tri(corner.call(a, p), corner.call(b, p), corner.call(b, q), color, n0, n0, n1)
			k.tri(corner.call(a, p), corner.call(b, q), corner.call(a, q), color, n0, n1, n1)

static func _wing(k: MeshKit, at: Vector3, half_span: float, root: float, tip: float, thick: float, dihedral: float, color: Color) -> void:
	k.push_at(at)
	for side in [-1.0, 1.0]:
		_half_wing(k, side, half_span, root, tip, thick, dihedral, color)
	k.pop()

## One wing from the origin outwards, thickest a third of the way back.
static func _half_wing(k: MeshKit, side: float, span: float, root: float, tip: float, thick: float, dihedral: float, color: Color) -> void:
	var section := [Vector2(-0.34, 0.0), Vector2(-0.27, 0.42), Vector2(0.0, 0.5), Vector2(0.66, 0.0), Vector2(0.0, -0.4), Vector2(-0.27, -0.32)]
	var out := Vector3(side * span, dihedral * span, 0)
	var count := section.size()
	for i in range(count):
		var p: Vector2 = section[i]
		var q: Vector2 = section[(i + 1) % count]
		var a := Vector3(0, p.y * thick, p.x * root)
		var b := Vector3(0, q.y * thick, q.x * root)
		var c := out + Vector3(0, q.y * thick * 0.5, q.x * tip)
		var d := out + Vector3(0, p.y * thick * 0.5, p.x * tip)
		if side < 0.0:
			k.quad(a, b, c, d, color)
		else:
			k.quad(d, c, b, a, color)
		if side < 0.0:
			k.tri(d, c, out, color)
		else:
			k.tri(c, d, out, color)

static func helicopter() -> ArrayMesh:
	var k := MeshKit.new()
	BakedModel.of("helicopter").add_to(k, "body", {"paint": Color(0.115, 0.125, 0.075, 0.72), "glass": Color(0.035, 0.045, 0.050, 0.12)})
	return k.commit()

## A turning part of a downloaded model: a rotor or a propeller.
static func baked_part(model: String, part: String) -> ArrayMesh:
	var k := MeshKit.new()
	BakedModel.of(model).add_to(k, part, {"fixed": Color(0.35, 0.35, 0.35), "paint": MeshKit.DARK})
	return k.commit()

# ------------------------------------------------------------------ armour

const TRACK_X: float = 1.19

static func hull(tracked: bool, color: Color) -> ArrayMesh:
	var k := MeshKit.new()
	if not tracked:
		BakedModel.of("patrol_car").add_to(k, "body", {"paint": color})
		return k.commit()
	var dark := MeshKit.shade(color, 0.6)
	var mid := MeshKit.shade(color, 0.82)
	# Lower hull between the tracks, and the wide upper hull over them with its sloped nose
	k.plate([Vector2(-2.62, 0.98), Vector2(-2.10, 0.46), Vector2(2.35, 0.46), Vector2(2.70, 0.80), Vector2(2.70, 1.10), Vector2(-2.55, 1.10)], 1.86, mid, 0.05)
	k.plate([Vector2(-2.72, 1.06), Vector2(-1.30, 1.70), Vector2(2.56, 1.70), Vector2(2.72, 1.02)], 2.80, color, 0.10)
	# Trim vane, hatches, engine louvres, rear ramp and stowage
	k.push(Transform3D(Basis(Vector3.RIGHT, -1.995), Vector3(0, 1.395, -2.045)))
	k.block(Vector3.ZERO, Vector3(2.20, 0.95, 0.05), mid, 0.02)
	for x in [-0.7, 0.0, 0.7]:
		k.block(Vector3(x, 0, 0.03), Vector3(0.06, 0.90, 0.03), dark, 0.008)
	k.pop()
	k.tube(Vector3(-0.80, 1.70, -0.95), Vector3(-0.80, 1.77, -0.95), 0.30, 0.28, mid, 20)
	for i in range(3): # driver's periscopes
		k.block(Vector3(-1.00 + i * 0.20, 1.76, -1.26 + absf(i - 1.0) * 0.06), Vector3(0.14, 0.10, 0.08), Color(0.03, 0.04, 0.045, 0.1), 0.012)
	for i in range(8):
		k.block(Vector3(0.75, 1.715, -1.12 + i * 0.10), Vector3(0.85, 0.03, 0.055), dark, 0.008)
	k.block(Vector3(0, 1.72, 1.75), Vector3(1.50, 0.05, 1.25), mid, 0.02)
	k.block(Vector3(0, 1.10, 2.72), Vector3(1.70, 1.05, 0.07), mid, 0.03)
	k.block(Vector3(0.45, 1.10, 2.765), Vector3(0.62, 0.86, 0.03), dark, 0.02)
	for side in [-1.0, 1.0]:
		k.block(Vector3(side * 1.16, 1.36, 2.80), Vector3(0.36, 0.42, 0.22), mid, 0.03)
		k.tube(Vector3(side * 1.12, 1.24, -2.50), Vector3(side * 1.12, 1.24, -2.62), 0.10, 0.10, dark, 14)
		k.tube(Vector3(side * 1.12, 1.24, -2.61), Vector3(side * 1.12, 1.24, -2.63), 0.085, 0.085, Color(0.55, 0.55, 0.48, 0.15), 14)
		k.tube(Vector3(side * 0.82, 1.02, -2.62), Vector3(side * 0.82, 1.02, -2.80), 0.035, 0.035, dark, 9) # towing eyes
		for i in range(5): # skirt over the return run
			k.block(Vector3(side * 1.405, 1.00, -1.98 + i * 0.96), Vector3(0.035, 0.34, 0.93), color, 0.010)
		_track(k, side, color)
	k.tube(Vector3(-1.10, 1.70, 2.30), Vector3(-1.10, 3.30, 2.45), 0.012, 0.006, MeshKit.DARK, 7) # aerial
	for i in range(2):
		k.block(Vector3(0.95 - i * 1.45, 1.85, 2.15), Vector3(0.62, 0.24, 0.42), MeshKit.shade(MeshKit.CANVAS, 0.6 + 0.15 * i), 0.06)
	k.tube(Vector3(-0.05, 1.80, 1.15), Vector3(-1.10, 1.80, 1.15), 0.09, 0.09, MeshKit.shade(MeshKit.CANVAS, 0.8), 14)
	return k.commit()

## Links laid round the drive sprocket, idler and road wheels of one side.
static func _track(k: MeshKit, side: float, color: Color) -> void:
	var x := side * TRACK_X
	var dark := MeshKit.shade(color, 0.6)
	var path := PackedVector2Array([Vector2(-1.80, 0.055), Vector2(1.90, 0.055), Vector2(2.32, 0.30)])
	for i in range(7):
		path.append(Vector2(2.36, 0.62) + Vector2.from_angle(-0.75 + i * (PI * 0.5 + 0.75) / 6.0) * 0.31)
	path.append(Vector2(-2.28, 0.955))
	for i in range(7):
		path.append(Vector2(-2.28, 0.64) + Vector2.from_angle(PI * 0.5 + i * (PI * 0.5 + 0.75) / 6.0) * 0.315)
	path.append(path[0])
	var curve := Curve2D.new()
	for p in path:
		curve.add_point(p)
	var links := 72
	var length := curve.get_baked_length()
	for i in range(links):
		var at := curve.sample_baked(length * i / links)
		var next := curve.sample_baked(length * ((i + 0.5) / links))
		var lean := atan2(next.y - at.y, next.x - at.x)
		k.push_at(Vector3(x, at.y, at.x), 0.0, -lean)
		k.block(Vector3.ZERO, Vector3(0.40, 0.045, length / links * 0.86), Color(0.052, 0.050, 0.048, 0.6), 0.008)
		k.block(Vector3(0, -0.026, 0), Vector3(0.36, 0.022, 0.030), MeshKit.shade(MeshKit.STEEL, 0.6), 0.004)
		k.pop()
	for i in range(6):
		var hub := Vector3(x, 0.40, -1.70 + i * 0.71)
		for e in [-1.0, 1.0]:
			k.tube(hub + Vector3(e * 0.05, 0, 0), hub + Vector3(e * 0.17, 0, 0), 0.315, 0.315, MeshKit.RUBBER, 22)
			k.tube(hub + Vector3(e * 0.16, 0, 0), hub + Vector3(e * 0.178, 0, 0), 0.255, 0.235, MeshKit.shade(color, 0.75), 20)
			k.tube(hub + Vector3(e * 0.17, 0, 0), hub + Vector3(e * 0.205, 0, 0), 0.085, 0.070, dark, 12)
	for z in [-2.28, 2.36]: # toothed wheels at the ends
		var hub := Vector3(x, 0.63, z)
		k.tube(hub - Vector3(0.15, 0, 0), hub + Vector3(0.15, 0, 0), 0.255, 0.255, MeshKit.shade(color, 0.7), 20)
		k.tube(hub - Vector3(0.18, 0, 0), hub + Vector3(0.18, 0, 0), 0.11, 0.11, dark, 12)
		for i in range(11):
			var a := TAU * i / 11.0
			k.push_at(hub + Vector3(0, cos(a), sin(a)) * 0.265, 0.0, a)
			k.block(Vector3.ZERO, Vector3(0.24, 0.05, 0.045), dark, 0.010)
			k.pop()

static func turret(tracked: bool, color: Color) -> ArrayMesh:
	var k := MeshKit.new()
	var dark := MeshKit.shade(color, 0.6)
	var mid := MeshKit.shade(color, 0.82)
	if tracked: # small faceted turret with an automatic cannon and a smoke discharger each side
		k.tube(Vector3(0, -0.02, 0), Vector3(0, 0.06, 0), 0.86, 0.86, dark, 28)
		k.plate([Vector2(-0.95, 0.08), Vector2(-0.62, 0.48), Vector2(0.55, 0.52), Vector2(0.92, 0.38), Vector2(0.92, 0.06)], 1.05, color, 0.10)
		for side in [-1.0, 1.0]:
			k.push_at(Vector3(side * 0.62, 0, 0), side * -0.10)
			k.plate([Vector2(-0.62, 0.08), Vector2(-0.40, 0.40), Vector2(0.52, 0.44), Vector2(0.74, 0.08)], 0.34, color, 0.09)
			k.pop()
			for i in range(3):
				k.push_at(Vector3(side * 0.84, 0.30, -0.30 + i * 0.12), side * -0.7, 0.5)
				k.tube(Vector3(0, 0, 0.07), Vector3(0, 0, -0.10), 0.034, 0.034, dark, 10)
				k.pop()
		k.block(Vector3(0, 0.27, -0.86), Vector3(0.36, 0.28, 0.34), mid, 0.06)
		k.tube(Vector3(0, 0.27, -1.00), Vector3(0, 0.27, -1.45), 0.062, 0.055, mid, 16)
		k.tube(Vector3(0, 0.27, -1.45), Vector3(0, 0.27, -2.78), 0.034, 0.028, MeshKit.STEEL, 14)
		k.tube(Vector3(0, 0.27, -2.78), Vector3(0, 0.27, -2.96), 0.046, 0.042, MeshKit.DARK, 12)
		k.tube(Vector3(0.20, 0.24, -0.95), Vector3(0.20, 0.24, -1.30), 0.018, 0.018, MeshKit.DARK, 9)
		k.tube(Vector3(-0.30, 0.50, 0.20), Vector3(-0.30, 0.60, 0.20), 0.27, 0.25, mid, 20)
		for i in range(5):
			var a := -0.9 + i * 0.45
			k.push_at(Vector3(-0.30 + sin(a) * 0.23, 0.60, 0.20 - cos(a) * 0.23), -a)
			k.block(Vector3.ZERO, Vector3(0.10, 0.07, 0.05), Color(0.03, 0.04, 0.045, 0.1), 0.010)
			k.pop()
		k.block(Vector3(0.34, 0.60, -0.22), Vector3(0.24, 0.20, 0.30), dark, 0.03) # gunner's sight
		k.block(Vector3(0.34, 0.60, -0.375), Vector3(0.18, 0.13, 0.02), Color(0.03, 0.04, 0.05, 0.08), 0.004)
		k.block(Vector3(0, 0.30, 1.05), Vector3(1.05, 0.28, 0.26), MeshKit.shade(MeshKit.CANVAS, 0.65), 0.07)
	else: # open ring mount with armoured sides and a heavy machine gun
		k.tube(Vector3(0, 0, 0), Vector3(0, 0.08, 0), 0.52, 0.50, dark, 26)
		for side in [-1.0, 1.0]:
			k.push_at(Vector3(side * 0.47, 0, 0))
			k.plate([Vector2(-0.42, 0.06), Vector2(-0.46, 0.60), Vector2(0.10, 0.66), Vector2(0.42, 0.42), Vector2(0.42, 0.06)], 0.035, color, 0.010)
			k.pop()
			k.push_at(Vector3(side * 0.30, 0.36, -0.45), side * -0.12)
			k.block(Vector3.ZERO, Vector3(0.36, 0.56, 0.035), color, 0.010)
			k.block(Vector3(0, 0.14, -0.012), Vector3(0.22, 0.13, 0.03), Color(0.035, 0.05, 0.05, 0.1), 0.006)
			k.pop()
		k.tube(Vector3(0, 0.05, -0.30), Vector3(0, 0.36, -0.36), 0.035, 0.030, MeshKit.STEEL, 12)
		k.block(Vector3(0, 0.44, -0.24), Vector3(0.095, 0.13, 0.62), MeshKit.shade(MeshKit.STEEL, 0.7), 0.015)
		k.block(Vector3(-0.17, 0.40, -0.24), Vector3(0.20, 0.20, 0.28), MeshKit.shade(MeshKit.OLIVE, 0.8), 0.02)
		for i in range(6):
			k.tube(Vector3(-0.06 - i * 0.014, 0.49 - i * i * 0.002, -0.28), Vector3(-0.06 - i * 0.014, 0.49 - i * i * 0.002, -0.18), 0.008, 0.008, MeshKit.BRASS, 7)
		k.tube(Vector3(0, 0.45, -0.55), Vector3(0, 0.45, -0.95), 0.040, 0.036, MeshKit.shade(MeshKit.STEEL, 0.7), 14)
		k.tube(Vector3(0, 0.45, -0.95), Vector3(0, 0.45, -1.62), 0.020, 0.017, MeshKit.STEEL, 12)
		k.tube(Vector3(0, 0.45, -1.62), Vector3(0, 0.45, -1.74), 0.028, 0.028, MeshKit.DARK, 11)
		for side in [-1.0, 1.0]:
			k.tube(Vector3(side * 0.03, 0.44, 0.06), Vector3(side * 0.09, 0.44, 0.18), 0.012, 0.012, MeshKit.DARK, 8)
	return k.commit()

static func turret_height(tracked: bool) -> float:
	return 1.70 if tracked else 2.03

## A marker flag and disturbed earth where engineers are lifting a bomb.
static func bomb_marker() -> ArrayMesh:
	var k := MeshKit.new()
	k.ball(Vector3(0, -0.02, 0), Vector3(0.55, 0.10, 0.45), MeshKit.shade(MeshKit.EARTH, 0.8), 4, 12, 0.0, 90.0)
	for side in [-1.0, 1.0]:
		k.tube(Vector3(side * 0.9, 0, 0), Vector3(side * 0.9, 1.0, 0), 0.012, 0.012, MeshKit.PLANK, 6)
		k.box(Vector3(side * 0.9 + 0.13, 0.90, 0), Vector3(0.24, 0.18, 0.008), Color(0.55, 0.06, 0.04, 0.9))
	return k.commit()
