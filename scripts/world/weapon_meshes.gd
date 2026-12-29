class_name WeaponMeshes
extends RefCounted
## Small arms by the shape an era pack names (D8). The muzzle points along -Z and the bore runs near
## y = 0.018. SIGHT_M is the height of the line through both sights, where the player's eye goes.

const SIGHT_M: Dictionary = {"bolt_rifle": 0.060, "machine_gun": 0.0725, "assault_rifle": 0.086, "curved_rifle": 0.066, "belt_gun": 0.084}
const WOOD := Color(0.105, 0.060, 0.032, 0.62)
const POLYMER := Color(0.030, 0.031, 0.033, 0.72)

static func of(model: String, friendly: bool) -> ArrayMesh:
	match model:
		"machine_gun": return _light_machine_gun(friendly)
		"assault_rifle": return _assault_rifle()
		"curved_rifle": return _curved_rifle()
		"belt_gun": return _belt_gun()
	return _bolt_rifle(friendly)

static func _blued() -> Color:
	return MeshKit.shade(MeshKit.STEEL, 0.55)

## Post between two ears at the front, ring at the back.
static func _sights(k: MeshKit, height: float, front_z: float, rear_z: float) -> void:
	k.box(Vector3(0, height - 0.014, front_z), Vector3(0.0035, 0.028, 0.008), MeshKit.DARK)
	for side in [-1.0, 1.0]:
		k.box(Vector3(side * 0.010, height - 0.012, front_z), Vector3(0.002, 0.030, 0.012), MeshKit.DARK)
	for i in range(14):
		var a := Vector2.from_angle(TAU * i / 14.0) * 0.0095
		var b := Vector2.from_angle(TAU * (i + 1) / 14.0) * 0.0095
		k.tube(Vector3(a.x, height + a.y, rear_z), Vector3(b.x, height + b.y, rear_z), 0.0018, 0.0018, MeshKit.DARK, 5)

static func _bolt_rifle(friendly: bool) -> ArrayMesh:
	var k := MeshKit.new()
	var height: float = SIGHT_M["bolt_rifle"]
	k.box(Vector3(0, -0.072, 0.31), Vector3(0.036, 0.115, 0.22), WOOD, 0.0, 0.1)
	k.box(Vector3(0, -0.036, 0.15), Vector3(0.032, 0.058, 0.16), WOOD)
	k.box(Vector3(0, -0.015, -0.18), Vector3(0.044, 0.055, 0.56), WOOD)
	k.tube(Vector3(0, 0.018, 0.10), Vector3(0, 0.018, -0.12), 0.017, 0.017, _blued(), 16)
	k.tube(Vector3(0, 0.018, 0.135), Vector3(0, 0.018, 0.10), 0.009, 0.014, _blued(), 14)
	k.tube(Vector3(0, 0.018, -0.12), Vector3(0, 0.018, -0.66), 0.012, 0.009, _blued(), 10)
	k.box(Vector3(0, 0.040, 0.07), Vector3(0.012, 0.018, 0.010), MeshKit.DARK)
	_sights(k, height, -0.63, 0.07)
	k.tube(Vector3(0.015, 0.012, 0.08), Vector3(0.042, -0.018, 0.085), 0.0045, 0.0045, _blued(), 7)
	k.ball(Vector3(0.044, -0.021, 0.085), Vector3(0.008, 0.008, 0.008), _blued(), 6, 10)
	k.box(Vector3(0, -0.068, 0.06), Vector3(0.008, 0.008, 0.09), MeshKit.STEEL)
	if not friendly:
		k.box(Vector3(0, -0.060, 0.0), Vector3(0.028, 0.045, 0.09), MeshKit.STEEL)
	return k.commit()

static func _light_machine_gun(friendly: bool) -> ArrayMesh:
	var k := MeshKit.new()
	var height: float = SIGHT_M["machine_gun"]
	k.box(Vector3(0, -0.045, 0.34), Vector3(0.045, 0.13, 0.26), Color(0.150, 0.080, 0.040, 0.55), 0.0, 0.1)
	k.box(Vector3(0, 0.0, 0.05), Vector3(0.060, 0.090, 0.34), MeshKit.STEEL)
	k.tube(Vector3(0, 0.012, -0.12), Vector3(0, 0.012, -0.55), 0.030 if not friendly else 0.022, 0.026 if not friendly else 0.018, MeshKit.STEEL, 10)
	k.tube(Vector3(0, 0.012, -0.55), Vector3(0, 0.012, -0.72), 0.013, 0.017, MeshKit.STEEL, 9)
	k.box(Vector3(0, -0.115, 0.02) if friendly else Vector3(-0.10, -0.01, 0.02), Vector3(0.030, 0.16, 0.09) if friendly else Vector3(0.12, 0.10, 0.12), MeshKit.shade(MeshKit.STEEL, 1.3))
	k.box(Vector3(0, -0.095, 0.17), Vector3(0.030, 0.10, 0.045), MeshKit.DARK)
	_bipod(k, -0.52)
	k.box(Vector3(0, height - 0.0175, -0.64), Vector3(0.004, 0.035, 0.010), MeshKit.DARK)
	for side in [-1.0, 1.0]:
		k.box(Vector3(side * 0.0075, height - 0.012, 0.10), Vector3(0.007, 0.030, 0.006), MeshKit.DARK)
	return k.commit()

static func _bipod(k: MeshKit, z: float) -> void:
	for side in [-1.0, 1.0]:
		k.tube(Vector3(0, -0.01, z), Vector3(side * 0.13, -0.27, z - 0.04), 0.009, 0.008, MeshKit.STEEL, 6)

static func _grip(k: MeshKit, z: float, color: Color) -> void:
	k.push_at(Vector3(0, -0.085, z), 0.0, -0.32)
	k.box(Vector3.ZERO, Vector3(0.028, 0.10, 0.042), color)
	k.pop()
	k.box(Vector3(0, -0.058, z - 0.07), Vector3(0.008, 0.006, 0.075), MeshKit.STEEL)

## A curved box magazine built from short straight pieces.
static func _magazine(k: MeshKit, top: Vector3, pieces: int, bend: float, width: float, color: Color) -> void:
	var at := top
	var lean := 0.10
	for _i in range(pieces):
		k.push_at(at, 0.0, lean)
		k.box(Vector3(0, -0.028, 0), Vector3(width, 0.062, 0.062), color)
		k.pop()
		at += Vector3(0, -cos(lean) * 0.054, -sin(lean) * 0.054)
		lean += bend

static func _assault_rifle() -> ArrayMesh:
	var k := MeshKit.new()
	var height: float = SIGHT_M["assault_rifle"]
	k.box(Vector3(0, -0.030, 0.30), Vector3(0.036, 0.100, 0.20), POLYMER, 0.0, 0.12)
	k.tube(Vector3(0, 0.004, 0.22), Vector3(0, 0.004, 0.10), 0.017, 0.017, MeshKit.DARK, 10)
	k.box(Vector3(0, 0.004, 0.02), Vector3(0.038, 0.066, 0.21), _blued())
	k.box(Vector3(0, -0.036, -0.03), Vector3(0.030, 0.050, 0.085), _blued())
	_grip(k, 0.095, POLYMER)
	_magazine(k, Vector3(0, -0.050, -0.030), 3, 0.09, 0.025, MeshKit.shade(MeshKit.STEEL, 0.9))
	k.tube(Vector3(0, 0.010, -0.09), Vector3(0, 0.010, -0.36), 0.029, 0.024, POLYMER, 10)
	k.tube(Vector3(0, 0.012, -0.36), Vector3(0, 0.012, -0.58), 0.009, 0.009, _blued(), 10)
	k.tube(Vector3(0, 0.012, -0.58), Vector3(0, 0.012, -0.62), 0.012, 0.012, MeshKit.DARK, 9)
	# Carrying handle with the rear sight in it, and the triangular front sight base
	k.box(Vector3(0, 0.050, 0.075), Vector3(0.016, 0.040, 0.026), _blued())
	k.box(Vector3(0, 0.050, -0.055), Vector3(0.016, 0.040, 0.022), _blued())
	for side in [-1.0, 1.0]:
		k.box(Vector3(side * 0.0115, 0.074, 0.010), Vector3(0.004, 0.014, 0.155), _blued())
		k.tube(Vector3(side * 0.008, 0.018, -0.43), Vector3(0, height - 0.022, -0.40), 0.004, 0.004, _blued(), 6)
	_sights(k, height, -0.40, 0.075)
	return k.commit()

static func _curved_rifle() -> ArrayMesh:
	var k := MeshKit.new()
	var height: float = SIGHT_M["curved_rifle"]
	var wood := Color(0.150, 0.072, 0.034, 0.5)
	k.box(Vector3(0, -0.050, 0.29), Vector3(0.036, 0.095, 0.23), wood, 0.0, 0.14)
	k.box(Vector3(0, 0.000, 0.04), Vector3(0.036, 0.062, 0.26), _blued())
	k.tube(Vector3(0, 0.030, 0.16), Vector3(0, 0.030, -0.06), 0.017, 0.017, MeshKit.shade(MeshKit.STEEL, 0.75), 10)
	_grip(k, 0.105, wood)
	_magazine(k, Vector3(0, -0.036, -0.035), 4, 0.20, 0.026, MeshKit.shade(MeshKit.STEEL, 0.8))
	k.box(Vector3(0, -0.006, -0.18), Vector3(0.044, 0.048, 0.19), wood)
	k.box(Vector3(0, 0.036, -0.19), Vector3(0.028, 0.026, 0.15), wood)
	k.tube(Vector3(0, 0.036, -0.27), Vector3(0, 0.036, -0.36), 0.009, 0.009, _blued(), 9)
	k.tube(Vector3(0, 0.010, -0.27), Vector3(0, 0.010, -0.58), 0.009, 0.0085, _blued(), 10)
	k.tube(Vector3(0, 0.010, -0.56), Vector3(0, 0.010, -0.61), 0.012, 0.012, MeshKit.DARK, 9)
	k.tube(Vector3(0, -0.012, -0.28), Vector3(0, -0.006, -0.55), 0.003, 0.003, MeshKit.STEEL, 5)
	k.tube(Vector3(0, 0.010, -0.53), Vector3(0, height - 0.026, -0.53), 0.006, 0.005, _blued(), 7)
	# Tangent rear sight with an open notch
	k.box(Vector3(0, 0.050, -0.10), Vector3(0.018, 0.010, 0.060), _blued())
	for side in [-1.0, 1.0]:
		k.box(Vector3(side * 0.0060, height - 0.006, -0.075), Vector3(0.0075, 0.012, 0.004), MeshKit.DARK)
		k.box(Vector3(side * 0.010, height - 0.012, -0.53), Vector3(0.002, 0.030, 0.012), MeshKit.DARK)
	k.box(Vector3(0, height - 0.014, -0.53), Vector3(0.0035, 0.028, 0.008), MeshKit.DARK)
	return k.commit()

static func _belt_gun() -> ArrayMesh:
	var k := MeshKit.new()
	var height: float = SIGHT_M["belt_gun"]
	k.box(Vector3(0, -0.035, 0.36), Vector3(0.042, 0.115, 0.25), POLYMER, 0.0, 0.12)
	k.box(Vector3(0, 0.0, 0.06), Vector3(0.066, 0.088, 0.38), MeshKit.shade(MeshKit.STEEL, 0.8))
	k.box(Vector3(0, 0.050, 0.04), Vector3(0.056, 0.018, 0.24), MeshKit.shade(MeshKit.STEEL, 0.65))
	_grip(k, 0.18, POLYMER)
	k.tube(Vector3(0, 0.012, -0.12), Vector3(0, 0.012, -0.70), 0.015, 0.012, _blued(), 11)
	k.tube(Vector3(0, -0.022, -0.12), Vector3(0, -0.022, -0.50), 0.010, 0.010, MeshKit.STEEL, 8)
	k.box(Vector3(0, -0.015, -0.24), Vector3(0.044, 0.044, 0.20), POLYMER)
	k.tube(Vector3(0, 0.012, -0.70), Vector3(0, 0.012, -0.76), 0.016, 0.016, MeshKit.DARK, 9)
	k.tube(Vector3(0.03, 0.075, -0.19), Vector3(0.03, 0.075, -0.07), 0.008, 0.008, POLYMER, 7)
	k.tube(Vector3(0.0, 0.020, -0.13), Vector3(0.03, 0.075, -0.13), 0.005, 0.005, MeshKit.STEEL, 6)
	# Belt box and the belt climbing into the feed tray
	k.box(Vector3(-0.055, -0.095, 0.03), Vector3(0.105, 0.110, 0.150), MeshKit.shade(MeshKit.OLIVE, 0.8))
	for i in range(8):
		var t := i / 7.0
		var at := Vector3(lerpf(-0.080, -0.030, t), lerpf(-0.036, 0.034, t), 0.03)
		k.tube(at + Vector3(0, 0, 0.025), at + Vector3(0, 0, -0.030), 0.0050, 0.0030, MeshKit.BRASS, 6)
	_bipod(k, -0.55)
	k.box(Vector3(0, height - 0.030, -0.62), Vector3(0.004, 0.060, 0.010), MeshKit.DARK)
	for side in [-1.0, 1.0]:
		k.box(Vector3(side * 0.0075, height - 0.016, 0.12), Vector3(0.007, 0.038, 0.006), MeshKit.DARK)
	return k.commit()
