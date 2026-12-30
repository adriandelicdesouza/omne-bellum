class_name ArmMeshes
extends RefCounted
## The shapes of the weapons in schemas/small_arms. The three that WeaponMeshes already has are used as
## they are; the machine rifle, the scoped rifles and the pistols are put together here from the same
## parts. Muzzles point along -Z.

## Height of the sights over the origin, how far the origin is from an aiming eye, and the muzzle.
const FORM: Dictionary = {
	"assault_rifle": {"sight": 0.121, "eye": 0.36, "muzzle": Vector3(0, 0.018, -0.62)},
	"curved_rifle": {"low": 0.055, "sight": 0.086, "eye": 0.40, "muzzle": Vector3(0, 0.018, -0.58)},
	"heavy_curved_rifle": {"low": 0.055, "sight": 0.086, "eye": 0.40, "muzzle": Vector3(0, 0.018, -0.80)},
	"belt_gun": {"low": 0.05, "sight": 0.090, "eye": 0.36, "muzzle": Vector3(0, 0.014, -0.77)},
	"scoped_wood": {"sight": 0.118, "eye": 0.235, "muzzle": Vector3(0, 0.018, -0.74), "scope": Vector3(0, 0.118, 0.155), "lens": 0.0175},
	"scoped_curved": {"low": 0.02, "sight": 0.128, "eye": 0.225, "muzzle": Vector3(0, 0.018, -0.80), "scope": Vector3(0, 0.128, 0.145), "lens": 0.0165},
	"pistol": {"sight": 0.098, "eye": 0.56, "muzzle": Vector3(0, 0.078, -0.03)},
	"pistol_small": {"sight": 0.0912, "eye": 0.56, "muzzle": Vector3(0, 0.075, 0.0)}
}
const SUPPORT: Dictionary = {
	"heavy_curved_rifle": Vector3(0, -0.012, -0.19), "scoped_wood": Vector3(0, -0.020, -0.17), "scoped_curved": Vector3(0, -0.012, -0.19),
	"pistol": Vector3(-0.020, -0.075, 0.130), "pistol_small": Vector3(-0.020, -0.072, 0.130)
}
## Where a fresh magazine goes in.
const WELL: Dictionary = {
	"assault_rifle": Vector3(0, -0.05, -0.02), "curved_rifle": Vector3(0, -0.04, -0.06), "heavy_curved_rifle": Vector3(0, -0.04, -0.06), "belt_gun": Vector3(-0.052, -0.10, 0.0),
	"scoped_wood": Vector3(0, -0.04, 0.0), "scoped_curved": Vector3(0, -0.04, -0.05), "pistol": Vector3(0, -0.04, 0.17), "pistol_small": Vector3(0, -0.03, 0.17)
}
static var _made: Dictionary = {}

static func support(model: String) -> Vector3:
	return SUPPORT[model] if SUPPORT.has(model) else WeaponMeshes.SUPPORT[model]

static func of(model: String) -> ArrayMesh:
	if not _made.has(model):
		_made[model] = _make(model)
	return _made[model]

static func _make(model: String) -> ArrayMesh:
	var k := MeshKit.new()
	var steel := WeaponMeshes._blued()
	match model:
		"heavy_curved_rifle":
			BakedModel.of("curved_rifle").add_to(k, "body", {"wood": Color(0.165, 0.080, 0.036, 0.5)})
			k.tube(Vector3(0, 0.018, -0.40), Vector3(0, 0.018, -0.80), 0.0105, 0.0095, steel, 12)
			k.tube(Vector3(0, 0.018, -0.78), Vector3(0, 0.018, -0.81), 0.0135, 0.0135, MeshKit.DARK, 12)
			WeaponMeshes._bipod(k, -0.70, 0.018)
			WeaponMeshes._notch(k, FORM[model]["sight"], -0.66, -0.085)
			_curved_magazine(k, Vector3(0, -0.09, -0.075), 0.17)
		"scoped_wood":
			BakedModel.of("bolt_rifle").add_to(k, "body", {"wood": WeaponMeshes.WOOD})
			k.plate([Vector2(-0.045, -0.02), Vector2(0.045, -0.02), Vector2(0.040, -0.125), Vector2(-0.048, -0.118)], 0.026, steel, 0.004)
			k.tube(Vector3(0, 0.018, -0.66), Vector3(0, 0.018, -0.75), 0.0125, 0.0125, MeshKit.DARK, 12)
			_scope(k, FORM[model]["scope"], FORM[model]["lens"], 0.34)
		"scoped_curved":
			BakedModel.of("curved_rifle").add_to(k, "body", {"wood": Color(0.150, 0.075, 0.036, 0.5)})
			k.tube(Vector3(0, 0.018, -0.40), Vector3(0, 0.018, -0.76), 0.0095, 0.0085, steel, 12)
			k.tube(Vector3(0, 0.018, -0.74), Vector3(0, 0.018, -0.81), 0.0125, 0.0115, MeshKit.DARK, 12)
			_scope(k, FORM[model]["scope"], FORM[model]["lens"], 0.31)
		"pistol": _pistol(k, 1.0)
		"pistol_small": _pistol(k, 0.84)
		_: return WeaponMeshes.of(model, true)
	return k.commit()

static func _curved_magazine(k: MeshKit, at: Vector3, long: float) -> void:
	var outline: Array = []
	for i in range(6):
		var s := i / 5.0
		outline.append(Vector2(at.z - 0.030 - s * s * 0.055, at.y + 0.055 - s * long))
	for i in range(6):
		var s := 1.0 - i / 5.0
		outline.append(Vector2(at.z + 0.030 - s * s * 0.045, at.y + 0.055 - s * long))
	k.plate(outline, 0.024, Color(0.16, 0.075, 0.035, 0.5), 0.004)

## A telescope with its mount. `eye_end` is the middle of the lens the eye looks into.
static func _scope(k: MeshKit, eye_end: Vector3, lens: float, long: float) -> void:
	var h := eye_end.y
	var z := eye_end.z
	var paint := MeshKit.shade(MeshKit.DARK, 1.1)
	k.tube(Vector3(0, h, z + 0.004), Vector3(0, h, z - 0.055), lens + 0.0035, lens + 0.0035, paint, 24, false)
	k.tube(Vector3(0, h, z - 0.055), Vector3(0, h, z - 0.085), lens + 0.0035, 0.0135, paint, 24, false)
	k.tube(Vector3(0, h, z - 0.085), Vector3(0, h, z - long + 0.09), 0.0135, 0.0135, paint, 20, false)
	k.tube(Vector3(0, h, z - long + 0.09), Vector3(0, h, z - long + 0.05), 0.0135, 0.024, paint, 24, false)
	k.tube(Vector3(0, h, z - long + 0.05), Vector3(0, h, z - long), 0.024, 0.024, paint, 24, false)
	k.tube(Vector3(0, h, z - long + 0.004), Vector3(0, h, z - long + 0.006), 0.0235, 0.0235, Color(0.05, 0.07, 0.10, 0.08), 24)
	k.tube(Vector3(0, h + 0.012, z - long * 0.47), Vector3(0, h + 0.030, z - long * 0.47), 0.0095, 0.0095, paint, 14)
	k.tube(Vector3(0.012, h, z - long * 0.47), Vector3(0.030, h, z - long * 0.47), 0.0095, 0.0095, paint, 14)
	for d in [0.105, long - 0.115]:
		k.block(Vector3(0, h - 0.022, z - d), Vector3(0.018, 0.030, 0.022), MeshKit.shade(MeshKit.STEEL, 0.7), 0.003)
		k.tube(Vector3(0, h, z - d - 0.009), Vector3(0, h, z - d + 0.009), 0.0165, 0.0165, MeshKit.shade(MeshKit.STEEL, 0.7), 18)
	k.block(Vector3(0, h - 0.044, z - long * 0.5), Vector3(0.016, 0.018, long - 0.14), MeshKit.shade(MeshKit.STEEL, 0.65), 0.003)

static func _pistol(k: MeshKit, s: float) -> void:
	k.push(Transform3D(Basis.from_scale(Vector3.ONE * s), Vector3(0.0, 0.058, 0.165 * (1.0 - s)))) # high in the hand, so that the knuckles stay under the sights
	var steel := WeaponMeshes._blued()
	k.plate([Vector2(-0.030, 0.034), Vector2(0.180, 0.034), Vector2(0.186, 0.026), Vector2(0.186, 0.004), Vector2(-0.030, 0.004)], 0.026, steel, 0.004) # slide
	k.plate([Vector2(-0.022, 0.004), Vector2(0.180, 0.004), Vector2(0.176, -0.012), Vector2(-0.018, -0.010)], 0.022, MeshKit.shade(steel, 0.85), 0.003)
	k.tube(Vector3(0, 0.020, -0.028), Vector3(0, 0.020, -0.036), 0.0075, 0.0075, MeshKit.DARK, 12)
	k.plate([Vector2(0.128, -0.006), Vector2(0.178, -0.008), Vector2(0.200, -0.108), Vector2(0.152, -0.114)], 0.028, MeshKit.shade(MeshKit.DARK, 1.2), 0.006)
	k.tube(Vector3(0, -0.012, 0.072), Vector3(0, -0.040, 0.080), 0.0025, 0.0025, steel, 6)
	k.tube(Vector3(0, -0.040, 0.080), Vector3(0, -0.040, 0.132), 0.0025, 0.0025, steel, 6)
	k.tube(Vector3(0, -0.010, 0.108), Vector3(0, -0.030, 0.104), 0.003, 0.002, MeshKit.STEEL, 6)
	k.block(Vector3(0, 0.0375, -0.018), Vector3(0.0032, 0.008, 0.009), MeshKit.DARK, 0.0008)
	for side in [-1.0, 1.0]:
		k.block(Vector3(side * 0.0060, 0.0370, 0.166), Vector3(0.0068, 0.0085, 0.008), MeshKit.DARK, 0.0008)
	for i in range(6):
		k.block(Vector3(0, 0.020, 0.140 + i * 0.006), Vector3(0.0272, 0.020, 0.0018), MeshKit.DARK, 0.0004)
	k.pop()

## The magazine or belt box that goes in during a reload.
static func magazine(model: String) -> ArrayMesh:
	var key := "magazine " + model
	if not _made.has(key):
		var k := MeshKit.new()
		var steel := MeshKit.shade(MeshKit.STEEL, 0.9)
		match model:
			"curved_rifle": _curved_magazine(k, Vector3(0, -0.055, 0), 0.13)
			"heavy_curved_rifle": _curved_magazine(k, Vector3(0, -0.055, 0), 0.17)
			"belt_gun": k.block(Vector3(0, -0.02, 0), Vector3(0.092, 0.105, 0.150), MeshKit.shade(MeshKit.OLIVE, 0.75), 0.012)
			"pistol", "pistol_small": k.block(Vector3(0, -0.05, 0), Vector3(0.018, 0.105, 0.032), steel, 0.003)
			"scoped_wood", "scoped_curved": k.block(Vector3(0, -0.045, 0), Vector3(0.024, 0.09, 0.080), steel, 0.004)
			_: k.plate([Vector2(-0.032, 0.0), Vector2(0.032, 0.0), Vector2(0.022, -0.165), Vector2(-0.042, -0.155)], 0.023, steel, 0.003)
		_made[key] = k.commit()
	return _made[key]

static func brass() -> ArrayMesh:
	if not _made.has("brass"):
		var k := MeshKit.new()
		k.tube(Vector3(0, 0, 0.022), Vector3(0, 0, -0.012), 0.0048, 0.0046, MeshKit.BRASS, 9)
		k.tube(Vector3(0, 0, -0.012), Vector3(0, 0, -0.022), 0.0046, 0.0030, MeshKit.BRASS, 9)
		_made["brass"] = k.commit()
	return _made["brass"]

static func grenade(kind: String) -> ArrayMesh:
	if not _made.has(kind):
		var k := MeshKit.new()
		if kind == "frag":
			k.ball(Vector3.ZERO, Vector3(0.031, 0.036, 0.031), MeshKit.shade(MeshKit.OLIVE, 0.8), 7, 12)
			k.tube(Vector3(0, 0.030, 0), Vector3(0, 0.055, 0), 0.011, 0.010, MeshKit.STEEL, 9)
			k.block(Vector3(0.012, 0.030, 0), Vector3(0.004, 0.055, 0.012), MeshKit.STEEL, 0.001)
		else:
			k.tube(Vector3(0, -0.06, 0), Vector3(0, 0.05, 0), 0.030, 0.030, Color(0.20, 0.22, 0.20, 0.6), 14)
			k.tube(Vector3(0, 0.05, 0), Vector3(0, 0.075, 0), 0.011, 0.010, MeshKit.STEEL, 9)
		_made[kind] = k.commit()
	return _made[kind]
