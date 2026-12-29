class_name MachineMeshes
extends RefCounted
## Aircraft and armour that later eras bring (D8), built in the same way as the truck and the gun.
## Every model faces -Z and stands or hovers with its lowest point near y = 0. Moving parts are
## separate meshes that MachinesView turns.

const AIRFRAME := Color(0.17, 0.18, 0.18, 0.62)

## Paint for a side's vehicles, taken from its cloth so that armies match their country.
static func paint(side: String) -> Color:
	return SoldierView._paint(EraLoader.look(side), "helmet", MeshKit.OLIVE)

static func quad(armed: bool) -> ArrayMesh:
	var k := MeshKit.new()
	var body := MeshKit.shade(AIRFRAME, 0.75 if armed else 1.3)
	k.box(Vector3.ZERO, Vector3(0.10, 0.065, 0.24), body, 0.0, 0.15)
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			k.tube(Vector3(x * 0.04, 0.0, z * 0.07), Vector3(x * 0.19, 0.012, z * 0.17), 0.011, 0.009, body, 6)
			k.tube(Vector3(x * 0.19, 0.0, z * 0.17), Vector3(x * 0.19, 0.045, z * 0.17), 0.018, 0.016, MeshKit.DARK, 9)
	k.ball(Vector3(0, -0.03, -0.12), Vector3(0.026, 0.026, 0.026), MeshKit.DARK, 5, 8)
	if armed:
		k.tube(Vector3(0, -0.055, 0.12), Vector3(0, -0.055, -0.16), 0.034, 0.034, MeshKit.shade(MeshKit.OLIVE, 1.1), 10)
		k.tube(Vector3(0, -0.055, -0.16), Vector3(0, -0.055, -0.25), 0.034, 0.006, MeshKit.shade(MeshKit.OLIVE, 1.1), 10)
	return k.commit()

## Two crossed blades; `length` is the radius.
static func rotor(length: float, chord: float, blades: int = 2) -> ArrayMesh:
	var k := MeshKit.new()
	for i in range(blades):
		k.push_at(Vector3.ZERO, TAU * i / blades, 0.015)
		k.box(Vector3(0, 0, -length * 0.5), Vector3(chord, maxf(0.004, chord * 0.10), length), MeshKit.DARK)
		k.pop()
	return k.commit()

## High-winged two-seater, or with `slim` a surveillance drone with a pusher propeller.
static func plane(slim: bool) -> ArrayMesh:
	var k := MeshKit.new()
	var c := Color(0.36, 0.37, 0.37, 0.6) if slim else Color(0.20, 0.215, 0.13, 0.7)
	if slim:
		k.tube(Vector3(0, 0.55, -3.2), Vector3(0, 0.45, 2.4), 0.36, 0.22, c, 12)
		k.ball(Vector3(0, 0.62, -3.2), Vector3(0.40, 0.42, 0.75), c, 7, 12)
		k.box(Vector3(0, 0.55, -0.2), Vector3(14.0, 0.07, 0.85), c)
		for side in [-1.0, 1.0]:
			k.push_at(Vector3(side * 0.75, 0.75, 2.1), 0.0, 0.0, side * -0.75)
			k.box(Vector3.ZERO, Vector3(1.7, 0.05, 0.55), c)
			k.pop()
		k.ball(Vector3(0, 0.14, -2.7), Vector3(0.17, 0.17, 0.17), MeshKit.DARK, 6, 10)
	else:
		k.tube(Vector3(0, 0.95, -2.6), Vector3(0, 1.00, 0.6), 0.48, 0.48, c, 12)
		k.tube(Vector3(0, 1.00, 0.6), Vector3(0, 1.15, 4.6), 0.48, 0.13, c, 12)
		k.box(Vector3(0, 1.60, -0.55), Vector3(0.80, 0.52, 1.9), Color(0.10, 0.13, 0.15, 0.2), 0.0, 0.2)
		k.box(Vector3(0, 1.90, -0.75), Vector3(11.0, 0.13, 1.5), c)
		k.box(Vector3(0, 1.18, 4.4), Vector3(3.3, 0.06, 0.85), c)
		k.box(Vector3(0, 1.80, 4.5), Vector3(0.06, 1.3, 0.9), c)
		for side in [-1.0, 1.0]:
			k.tube(Vector3(side * 0.42, 0.75, -0.6), Vector3(side * 2.4, 1.85, -0.75), 0.035, 0.035, c, 6)
			k.tube(Vector3(side * 0.35, 0.65, -1.2), Vector3(side * 1.05, 0.10, -1.2), 0.04, 0.03, c, 6)
			k.tube(Vector3(side * 1.00, 0.22, -1.2), Vector3(side * 1.14, 0.22, -1.2), 0.22, 0.22, MeshKit.RUBBER, 12)
	return k.commit()

static func helicopter() -> ArrayMesh:
	var k := MeshKit.new()
	var c := Color(0.115, 0.125, 0.075, 0.72)
	var glass := Color(0.07, 0.09, 0.10, 0.12)
	k.ball(Vector3(0, 1.45, -3.1), Vector3(1.15, 1.00, 1.50), c, 8, 14)
	k.box(Vector3(0, 1.45, -1.4), Vector3(2.35, 1.75, 3.6), c, 0.0, 0.08)
	for side in [-1.0, 1.0]: # open side doors
		k.box(Vector3(side * 1.185, 1.45, -1.0), Vector3(0.03, 1.25, 1.7), MeshKit.DARK)
		k.push_at(Vector3(side * 0.45, 1.98, -4.20), side * -0.35, -0.80)
		k.box(Vector3.ZERO, Vector3(0.78, 0.72, 0.08), glass)
		k.pop()
		k.box(Vector3(side * 1.10, 1.80, -2.95), Vector3(0.04, 0.55, 0.80), glass)
		k.tube(Vector3(side * 1.15, 0.12, -3.3), Vector3(side * 1.15, 0.12, 0.6), 0.05, 0.05, MeshKit.shade(c, 0.6), 7)
		for z in [-2.4, -0.4]:
			k.tube(Vector3(side * 0.8, 0.68, z), Vector3(side * 1.15, 0.12, z), 0.045, 0.045, MeshKit.shade(c, 0.6), 6)
	k.box(Vector3(0, 2.52, -0.7), Vector3(1.15, 0.62, 2.6), MeshKit.shade(c, 0.9), 0.0, 0.18)
	k.tube(Vector3(0, 2.50, 0.7), Vector3(0, 2.50, 1.25), 0.22, 0.20, MeshKit.DARK, 10)
	k.tube(Vector3(0, 1.75, 0.3), Vector3(0, 2.15, 7.2), 0.62, 0.17, c, 12)
	k.box(Vector3(0, 2.75, 7.2), Vector3(0.12, 1.7, 0.8), c, 0.0, 0.2)
	k.box(Vector3(0, 2.05, 5.4), Vector3(2.4, 0.07, 0.6), c)
	k.tube(Vector3(0, 2.75, -0.95), Vector3(0, 3.35, -0.95), 0.08, 0.07, MeshKit.STEEL, 8)
	return k.commit()

# ------------------------------------------------------------------ armour

static func hull(tracked: bool, color: Color) -> ArrayMesh:
	var k := MeshKit.new()
	var dark := MeshKit.shade(color, 0.6)
	if tracked:
		k.box(Vector3(0, 0.98, 0.2), Vector3(1.75, 0.85, 5.3), color)
		k.box(Vector3(0, 1.42, 0.55), Vector3(2.75, 0.55, 4.5), color, 0.0, 0.10)
		k.push_at(Vector3(0, 1.36, -2.22), 0.0, -0.62) # sloped front plate, high end at the hull roof
		k.box(Vector3.ZERO, Vector3(2.70, 0.09, 1.30), color)
		k.pop()
		k.push_at(Vector3(0, 0.78, -2.58), 0.0, 0.70) # belly plate below it
		k.box(Vector3.ZERO, Vector3(1.75, 0.09, 0.75), color)
		k.pop()
		for side in [-1.0, 1.0]:
			k.box(Vector3(side * 1.18, 0.86, 0.1), Vector3(0.42, 0.10, 5.2), MeshKit.RUBBER)
			k.box(Vector3(side * 1.18, 0.06, 0.1), Vector3(0.42, 0.12, 4.3), MeshKit.RUBBER)
			for end in [-1.0, 1.0]:
				k.push_at(Vector3(side * 1.18, 0.44, 0.1 + end * 2.45), 0.0, end * -0.95)
				k.box(Vector3.ZERO, Vector3(0.42, 0.10, 0.95), MeshKit.RUBBER)
				k.pop()
			for i in range(6):
				var at := Vector3(side * 1.18, 0.42, -1.75 + i * 0.74)
				k.tube(at - Vector3(0.17, 0, 0), at + Vector3(0.17, 0, 0), 0.31, 0.31, MeshKit.shade(color, 0.75), 14)
				k.tube(at - Vector3(0.19, 0, 0), at + Vector3(0.19, 0, 0), 0.10, 0.10, dark, 8)
			k.box(Vector3(side * 1.405, 0.98, 0.1), Vector3(0.03, 0.30, 4.9), MeshKit.shade(color, 0.85))
	else:
		k.box(Vector3(0, 1.10, 0.0), Vector3(2.05, 0.55, 5.0), dark)
		k.box(Vector3(0, 1.72, 0.55), Vector3(2.30, 1.00, 3.5), color, 0.0, 0.10)
		k.box(Vector3(0, 1.45, -1.90), Vector3(2.05, 0.55, 1.45), color, 0.0, 0.12)
		for side in [-1.0, 1.0]:
			k.push_at(Vector3(side * 0.52, 1.95, -1.22), 0.0, -0.35)
			k.box(Vector3.ZERO, Vector3(0.88, 0.44, 0.05), Color(0.06, 0.08, 0.09, 0.12))
			k.pop()
			for z in [0.0, 1.05]:
				k.box(Vector3(side * 1.135, 1.92, z), Vector3(0.03, 0.30, 0.50), Color(0.06, 0.08, 0.09, 0.12))
			for z in [-1.72, 1.72]:
				k.tube(Vector3(side * 0.88, 0.55, z), Vector3(side * 1.22, 0.55, z), 0.55, 0.55, MeshKit.RUBBER, 18)
				k.tube(Vector3(side * 0.90, 0.55, z), Vector3(side * 1.235, 0.55, z), 0.27, 0.27, dark, 12)
	for side in [-1.0, 1.0]:
		k.tube(Vector3(side * 0.95, 1.38 if tracked else 1.42, -2.60), Vector3(side * 0.95, 1.38 if tracked else 1.42, -2.68), 0.10, 0.10, Color(0.55, 0.55, 0.48, 0.15), 10)
	k.box(Vector3(0.6, 1.80 if tracked else 2.28, 2.3), Vector3(0.9, 0.22, 0.45), MeshKit.shade(MeshKit.CANVAS, 0.7))
	return k.commit()

static func turret(tracked: bool, color: Color) -> ArrayMesh:
	var k := MeshKit.new()
	if tracked:
		k.tube(Vector3(0, 0, 0), Vector3(0, 0.48, 0), 0.88, 0.66, color, 14)
		k.box(Vector3(0, 0.24, -0.72), Vector3(0.42, 0.30, 0.40), MeshKit.shade(color, 0.8))
		k.tube(Vector3(0, 0.26, -0.85), Vector3(0, 0.26, -2.75), 0.048, 0.036, MeshKit.STEEL, 10)
		k.tube(Vector3(0, 0.26, -2.75), Vector3(0, 0.26, -2.92), 0.055, 0.055, MeshKit.DARK, 9)
		k.tube(Vector3(-0.30, 0.48, 0.15), Vector3(-0.30, 0.58, 0.15), 0.24, 0.22, MeshKit.shade(color, 0.85), 12)
	else:
		k.tube(Vector3(0, 0, 0), Vector3(0, 0.10, 0), 0.52, 0.52, MeshKit.shade(color, 0.8), 14)
		for side in [-1.0, 1.0]:
			k.box(Vector3(side * 0.46, 0.38, -0.05), Vector3(0.05, 0.55, 0.85), color)
		k.box(Vector3(0, 0.38, -0.48), Vector3(0.90, 0.55, 0.05), color)
		k.box(Vector3(0, 0.42, -0.30), Vector3(0.16, 0.18, 0.75), MeshKit.STEEL)
		k.tube(Vector3(0, 0.44, -0.65), Vector3(0, 0.44, -1.75), 0.030, 0.024, MeshKit.STEEL, 9)
	return k.commit()

static func turret_height(tracked: bool) -> float:
	return 1.68 if tracked else 2.20

## A marker flag and disturbed earth where engineers are lifting a bomb.
static func bomb_marker() -> ArrayMesh:
	var k := MeshKit.new()
	k.ball(Vector3(0, -0.02, 0), Vector3(0.55, 0.10, 0.45), MeshKit.shade(MeshKit.EARTH, 0.8), 4, 12, 0.0, 90.0)
	for side in [-1.0, 1.0]:
		k.tube(Vector3(side * 0.9, 0, 0), Vector3(side * 0.9, 1.0, 0), 0.012, 0.012, MeshKit.PLANK, 6)
		k.box(Vector3(side * 0.9 + 0.13, 0.90, 0), Vector3(0.24, 0.18, 0.008), Color(0.55, 0.06, 0.04, 0.9))
	return k.commit()
