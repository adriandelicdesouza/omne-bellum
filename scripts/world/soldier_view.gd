class_name SoldierView
extends Node3D
## One soldier's body, posed from his SectorSim record (D10): stance, movement, firing, digging,
## being treated, wounded and dead. It never decides anything.

const WALK_CYCLE_M: float = 1.5

var entity_id: String = ""
var _hips: Node3D
var _torso: Node3D
var _head: Node3D
var _legs: Array[Node3D] = []
var _shins: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _gun: Node3D
var _phase: float = 0.0
var _last_pos: Vector3
var _shown_pos: Vector3
var _crouch: float = 0.0
var _prone: float = 0.0
var _dead_roll: float = 0.0
var _kick: float = 0.0
var _speed: float = 0.0

static var _meshes: Dictionary = {}

func setup(id: String) -> void:
	entity_id = id
	name = "Soldier_" + id
	var ent := SectorSim.get_entity(id)
	var friendly: bool = ent["faction"] == "friendly"
	var set_key := "f" if friendly else "e"
	if not _meshes.has(set_key):
		_meshes[set_key] = _make_meshes(friendly)
	var m: Dictionary = _meshes[set_key]
	_hips = _joint(self, Vector3(0, 0.92, 0), m["hips"])
	_torso = _joint(_hips, Vector3(0, 0.08, 0), m["torso_medic"] if ent["role"] == "Medic" else m["torso"])
	_head = _joint(_torso, Vector3(0, 0.56, 0), m["head_medic"] if ent["role"] == "Medic" else m["head"])
	for side in [-1.0, 1.0]:
		var thigh := _joint(_hips, Vector3(side * 0.10, -0.02, 0), m["thigh"])
		_legs.append(thigh)
		_shins.append(_joint(thigh, Vector3(0, -0.43, 0), m["shin"]))
		_arms.append(_joint(_torso, Vector3(side * 0.21, 0.44, 0), m["arm"]))
	_gun = _joint(_torso, Vector3(0.10, 0.34, -0.22), m["lmg"] if ent["weapon"] == "lmg_bipod" else m["rifle"])
	_last_pos = ent["pos"]
	_shown_pos = ent["pos"]
	_dead_roll = 1.0 if ent["status"] != "ok" else 0.0

func _joint(parent: Node3D, at: Vector3, mesh: Mesh) -> Node3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.position = at
	n.visibility_range_end = 900.0
	parent.add_child(n)
	return n

func kick() -> void:
	_kick = 1.0

static func _make_meshes(friendly: bool) -> Dictionary:
	var cloth := Color(0.165, 0.155, 0.092, 0.96) if friendly else Color(0.135, 0.150, 0.135, 0.96)
	var legs := Color(0.185, 0.165, 0.112, 0.96) if friendly else Color(0.125, 0.135, 0.128, 0.96)
	var webbing := Color(0.215, 0.195, 0.125, 0.95) if friendly else Color(0.040, 0.034, 0.030, 0.6)
	var boot := Color(0.085, 0.050, 0.030, 0.6) if friendly else Color(0.028, 0.026, 0.025, 0.5)
	var helmet := Color(0.105, 0.115, 0.062, 0.7) if friendly else Color(0.090, 0.100, 0.095, 0.62)
	var skin := Color(0.46, 0.30, 0.215, 0.7)
	var out := {}
	var k := MeshKit.new()
	k.ball(Vector3(0, 0.02, 0), Vector3(0.175, 0.13, 0.125), legs, 6, 10)
	k.tube(Vector3(0, 0.05, 0), Vector3(0, 0.11, 0), 0.172, 0.172, webbing, 12, false)
	out["hips"] = k.commit()
	for medic in [false, true]:
		k = MeshKit.new()
		k.push(Transform3D(Basis.IDENTITY.scaled(Vector3(1.0, 1.0, 0.66)), Vector3.ZERO))
		k.tube(Vector3(0, 0.0, 0), Vector3(0, 0.30, 0), 0.170, 0.205, cloth, 12, false)
		k.tube(Vector3(0, 0.30, 0), Vector3(0, 0.46, 0), 0.205, 0.190, cloth, 12, false)
		k.tube(Vector3(0, 0.46, 0), Vector3(0, 0.53, 0), 0.190, 0.080, cloth, 12, false)
		k.pop()
		k.tube(Vector3(0, 0.50, 0), Vector3(0, 0.60, -0.01), 0.055, 0.050, skin, 8, false)
		for x in [-0.085, 0.085]:
			k.box(Vector3(x, 0.26, -0.132), Vector3(0.035, 0.42, 0.012), webbing)
			k.box(Vector3(x * 1.1, 0.05, -0.135), Vector3(0.095, 0.085, 0.055), webbing)
		if friendly:
			k.box(Vector3(0, 0.30, 0.185), Vector3(0.27, 0.36, 0.13), MeshKit.shade(webbing, 0.8), 0.0, 0.1)
			k.tube(Vector3(-0.15, 0.50, 0.185), Vector3(0.15, 0.50, 0.185), 0.055, 0.055, MeshKit.shade(cloth, 0.8), 8)
		else:
			k.box(Vector3(0, 0.36, 0.165), Vector3(0.24, 0.20, 0.09), MeshKit.shade(cloth, 0.8), 0.0, 0.1)
			k.tube(Vector3(0.13, 0.02, 0.15), Vector3(0.13, 0.26, 0.15), 0.052, 0.052, MeshKit.shade(helmet, 0.9), 8)
		if medic:
			k.box(Vector3(-0.17, 0.10, 0.03), Vector3(0.09, 0.19, 0.20), MeshKit.shade(webbing, 1.1))
			k.box(Vector3(-0.217, 0.11, 0.03), Vector3(0.004, 0.12, 0.12), Color(0.55, 0.53, 0.48, 0.9))
			k.box(Vector3(-0.221, 0.11, 0.03), Vector3(0.004, 0.09, 0.03), Color(0.42, 0.03, 0.02, 0.8))
			k.box(Vector3(-0.221, 0.11, 0.03), Vector3(0.004, 0.03, 0.09), Color(0.42, 0.03, 0.02, 0.8))
		out["torso_medic" if medic else "torso"] = k.commit()
		k = MeshKit.new()
		k.ball(Vector3(0, 0.10, -0.01), Vector3(0.080, 0.112, 0.095), skin, 7, 10)
		k.box(Vector3(0, 0.085, -0.108), Vector3(0.022, 0.035, 0.022), MeshKit.shade(skin, 0.9))
		k.box(Vector3(0, 0.118, -0.095), Vector3(0.10, 0.016, 0.012), MeshKit.shade(skin, 0.35))
		k.ball(Vector3(0, 0.135, 0.0), Vector3(0.122, 0.112, 0.142), helmet, 6, 14, 0.0, 92.0)
		if friendly:
			k.tube(Vector3(0, 0.130, -0.004), Vector3(0, 0.122, -0.004), 0.128, 0.142, helmet, 14, false)
		else:
			k.tube(Vector3(0, 0.138, 0.008), Vector3(0, 0.085, 0.022), 0.130, 0.158, helmet, 14, false)
		if medic:
			k.tube(Vector3(-0.112, 0.175, 0), Vector3(-0.120, 0.172, 0), 0.036, 0.036, Color(0.55, 0.53, 0.48, 0.8), 10)
			k.box(Vector3(-0.121, 0.174, 0), Vector3(0.004, 0.044, 0.014), Color(0.42, 0.03, 0.02, 0.8))
			k.box(Vector3(-0.121, 0.174, 0), Vector3(0.004, 0.014, 0.044), Color(0.42, 0.03, 0.02, 0.8))
		out["head_medic" if medic else "head"] = k.commit()
	k = MeshKit.new()
	k.tube(Vector3(0, 0.03, 0), Vector3(0, -0.43, 0), 0.088, 0.062, legs, 9)
	out["thigh"] = k.commit()
	k = MeshKit.new()
	k.ball(Vector3(0, 0, 0), Vector3(0.064, 0.064, 0.066), legs, 4, 8)
	k.tube(Vector3(0, 0, 0), Vector3(0, -0.22, 0), 0.062, 0.058, legs, 9, false)
	k.tube(Vector3(0, -0.20, 0), Vector3(0, -0.40, 0), 0.062, 0.050, boot if not friendly else webbing, 9, false)
	k.box(Vector3(0, -0.435, -0.045), Vector3(0.085, 0.075, 0.245), boot, 0.0, 0.18)
	out["shin"] = k.commit()
	k = MeshKit.new()
	k.ball(Vector3.ZERO, Vector3(0.068, 0.068, 0.068), cloth, 5, 8)
	k.tube(Vector3.ZERO, Vector3(0, -0.27, 0), 0.056, 0.045, cloth, 8, false)
	k.tube(Vector3(0, -0.27, 0), Vector3(0, -0.40, -0.20), 0.046, 0.037, cloth, 8)
	k.ball(Vector3(0, -0.42, -0.24), Vector3(0.036, 0.034, 0.050), skin, 4, 7)
	out["arm"] = k.commit()
	out["rifle"] = rifle_mesh(friendly)
	out["lmg"] = lmg_mesh(friendly)
	return out

const RIFLE_SIGHT_M: float = 0.060
const LMG_SIGHT_M: float = 0.0725

static func rifle_mesh(friendly: bool) -> ArrayMesh:
	var k := MeshKit.new()
	var wood := Color(0.105, 0.060, 0.032, 0.62)
	k.box(Vector3(0, -0.072, 0.31), Vector3(0.036, 0.115, 0.22), wood, 0.0, 0.1)
	k.box(Vector3(0, -0.036, 0.15), Vector3(0.032, 0.058, 0.16), wood)
	k.box(Vector3(0, -0.015, -0.18), Vector3(0.044, 0.055, 0.56), wood)
	var blued := MeshKit.shade(MeshKit.STEEL, 0.55)
	k.tube(Vector3(0, 0.018, 0.10), Vector3(0, 0.018, -0.12), 0.017, 0.017, blued, 16)
	k.tube(Vector3(0, 0.018, 0.135), Vector3(0, 0.018, 0.10), 0.009, 0.014, blued, 14)
	k.tube(Vector3(0, 0.018, -0.12), Vector3(0, 0.018, -0.66), 0.012, 0.009, blued, 10)
	# Post front sight between two ears, and a ring rear sight; the line between them is SIGHT_LINE_M
	k.box(Vector3(0, RIFLE_SIGHT_M - 0.014, -0.63), Vector3(0.0035, 0.028, 0.008), MeshKit.DARK)
	for side in [-1.0, 1.0]:
		k.box(Vector3(side * 0.010, RIFLE_SIGHT_M - 0.012, -0.63), Vector3(0.002, 0.030, 0.012), MeshKit.DARK)
	k.box(Vector3(0, 0.040, 0.07), Vector3(0.012, 0.018, 0.010), MeshKit.DARK)
	for i in range(14):
		var a := Vector2.from_angle(TAU * i / 14.0) * 0.0095
		var b := Vector2.from_angle(TAU * (i + 1) / 14.0) * 0.0095
		k.tube(Vector3(a.x, RIFLE_SIGHT_M + a.y, 0.07), Vector3(b.x, RIFLE_SIGHT_M + b.y, 0.07), 0.0018, 0.0018, MeshKit.DARK, 5)
	k.tube(Vector3(0.015, 0.012, 0.08), Vector3(0.042, -0.018, 0.085), 0.0045, 0.0045, blued, 7)
	k.ball(Vector3(0.044, -0.021, 0.085), Vector3(0.008, 0.008, 0.008), blued, 6, 10)
	k.box(Vector3(0, -0.068, 0.06), Vector3(0.008, 0.008, 0.09), MeshKit.STEEL)
	if not friendly:
		k.box(Vector3(0, -0.060, 0.0), Vector3(0.028, 0.045, 0.09), MeshKit.STEEL)
	return k.commit()

static func lmg_mesh(friendly: bool) -> ArrayMesh:
	var k := MeshKit.new()
	k.box(Vector3(0, -0.045, 0.34), Vector3(0.045, 0.13, 0.26), Color(0.150, 0.080, 0.040, 0.55), 0.0, 0.1)
	k.box(Vector3(0, 0.0, 0.05), Vector3(0.060, 0.090, 0.34), MeshKit.STEEL)
	k.tube(Vector3(0, 0.012, -0.12), Vector3(0, 0.012, -0.55), 0.030 if not friendly else 0.022, 0.026 if not friendly else 0.018, MeshKit.STEEL, 10)
	k.tube(Vector3(0, 0.012, -0.55), Vector3(0, 0.012, -0.72), 0.013, 0.017, MeshKit.STEEL, 9)
	k.box(Vector3(0, -0.115, 0.02) if friendly else Vector3(-0.10, -0.01, 0.02), Vector3(0.030, 0.16, 0.09) if friendly else Vector3(0.12, 0.10, 0.12), MeshKit.shade(MeshKit.STEEL, 1.3))
	k.box(Vector3(0, -0.095, 0.17), Vector3(0.030, 0.10, 0.045), MeshKit.DARK)
	for side in [-1.0, 1.0]:
		k.tube(Vector3(0, -0.01, -0.52), Vector3(side * 0.13, -0.27, -0.56), 0.009, 0.008, MeshKit.STEEL, 6)
	k.box(Vector3(0, LMG_SIGHT_M - 0.0175, -0.64), Vector3(0.004, 0.035, 0.010), MeshKit.DARK)
	for side in [-1.0, 1.0]:
		k.box(Vector3(side * 0.0075, LMG_SIGHT_M - 0.012, 0.10), Vector3(0.007, 0.030, 0.006), MeshKit.DARK)
	return k.commit()

# ------------------------------------------------------------------ posing

func update_pose(delta: float, show_player: bool) -> void:
	var ent := SectorSim.get_entity(entity_id)
	if ent.is_empty():
		return
	var is_player: bool = ent["controller"] == "PLAYER"
	visible = show_player or not is_player
	var target: Vector3 = ent["pos"]
	if _shown_pos.distance_to(target) > 6.0 or is_player:
		_shown_pos = target
	_shown_pos = _shown_pos.lerp(target, 1.0 - exp(-14.0 * delta))
	var travelled := Vector2(_shown_pos.x - _last_pos.x, _shown_pos.z - _last_pos.z).length()
	_last_pos = _shown_pos
	_speed = lerpf(_speed, travelled / maxf(delta, 0.001), 1.0 - exp(-8.0 * delta))
	global_position = _shown_pos - Vector3(0.0, InfantrySim.BODY_CENTER_M, 0.0)
	rotation.y = lerp_angle(rotation.y, float(ent["yaw_rad"]), 1.0 - exp(-10.0 * delta))
	_phase += travelled / WALK_CYCLE_M * TAU
	_kick = maxf(0.0, _kick - delta * 7.0)

	var ok: bool = ent["status"] == "ok"
	var stance := int(ent["stance"])
	var ease_k := 1.0 - exp(-7.0 * delta)
	_crouch = lerpf(_crouch, 1.0 if ok and stance == 1 else 0.0, ease_k)
	_prone = lerpf(_prone, 1.0 if ok and stance == 2 else 0.0, ease_k)
	_dead_roll = lerpf(_dead_roll, 0.0 if ok else 1.0, 1.0 - exp(-5.0 * delta))
	var act: Dictionary = ent["activity"]
	var working: bool = bool(ent.get("digging", false)) or (ok and not ent["moving"] and String(ent["order"]) in ["HOLD", "EXCAVATE"] and ent["faction"] == "friendly" and String(ent["fire_target"]).is_empty() and not SectorSim.diggable_trench(ent).is_empty())
	var t := Time.get_ticks_msec() * 0.001 + float(entity_id.hash() % 100)
	var stride := clampf(_speed / 2.4, 0.0, 1.4)
	var swing := sin(_phase)

	var down := maxf(_prone, _dead_roll)
	_hips.position.y = lerpf(lerpf(0.92, 0.50, _crouch), 0.16, down) + absf(cos(_phase)) * 0.035 * stride * (1.0 - down)
	_hips.rotation.x = lerpf(-0.12 * stride - 0.14 * _crouch, -PI * 0.5, _prone) * (1.0 - _dead_roll) + _dead_roll * PI * 0.5 * (1.0 if entity_id.hash() % 3 else -1.0)
	_hips.rotation.z = _dead_roll * 0.18
	_torso.rotation.x = -0.10 * _crouch + 0.22 * _prone * (1.0 - _dead_roll) + sin(t * 1.4) * 0.012
	_torso.rotation.y = swing * 0.10 * stride
	_head.rotation.x = 0.16 * _crouch + 0.95 * _prone * (1.0 - _dead_roll)
	_head.rotation.y = sin(t * 0.37) * 0.35 * (1.0 - _kick) * (0.0 if not String(ent["fire_target"]).is_empty() else 1.0)
	for i in range(2):
		var s := 1.0 if i == 0 else -1.0
		var walk := swing * s * 0.62 * minf(stride, 1.15)
		var kneel := (1.55 if i == 0 else 0.10)
		_legs[i].rotation.x = lerpf(lerpf(walk, kneel, _crouch * (1.0 - minf(stride, 1.0) * 0.6)), -0.05, down)
		_shins[i].rotation.x = -lerpf(lerpf(maxf(0.0, -cos(_phase) * s) * 0.95 * minf(stride, 1.1), 1.50, _crouch * (1.0 - minf(stride, 1.0) * 0.5)), 0.12, down)
		_legs[i].rotation.z = down * s * -0.16
	# Arms hold the weapon: across the body on the move, up to the shoulder when looking for targets
	var aiming := ok and (not String(ent["fire_target"]).is_empty() or SectorSim.sector_time - float(ent["last_shot_sec"]) < 3.0)
	var raise := 1.0 if aiming else (0.55 if stance > 0 else 0.0)
	_gun.visible = ok or _dead_roll < 0.6
	_gun.position = Vector3(0.10, lerpf(0.24, 0.47, raise), -0.20 + _kick * 0.05)
	_gun.rotation = Vector3(lerpf(-0.35, 0.0, raise) + (_prone * -0.05), lerpf(0.75, 0.0, raise), lerpf(0.2, 0.0, raise))
	_arms[0].rotation = Vector3(lerpf(0.95, 1.32, raise), -0.55, 0.0)
	_arms[1].rotation = Vector3(lerpf(0.55, 0.95, raise), 0.45, 0.0)
	if working or not act.is_empty():
		var dig := sin(t * 4.2)
		_torso.rotation.x = -0.55 - 0.22 * dig
		_arms[0].rotation = Vector3(0.9 + 0.35 * dig, -0.3, 0.0)
		_arms[1].rotation = Vector3(0.9 + 0.35 * dig, 0.3, 0.0)
		_gun.position = Vector3(0.02, 0.12, -0.34)
		_gun.rotation = Vector3(-1.0 - 0.3 * dig, 0.0, 0.0)
	if _dead_roll > 0.4:
		_arms[0].rotation = Vector3(0.3, 0.0, -1.1)
		_arms[1].rotation = Vector3(-0.4, 0.0, 0.8)
