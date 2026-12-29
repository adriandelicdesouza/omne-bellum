class_name WeaponView
extends Node3D
## First-person rifle or light machine gun: handling, sights, recoil and reloads. Rounds are fired
## and flown by the core simulation; this script only decides when the trigger is worked.

signal message(text: String)

const HIP_POS: Vector3 = Vector3(0.15, -0.165, -0.36)
const LOW_POS: Vector3 = Vector3(0.13, -0.30, -0.30)
const HIP_SPREAD_RAD: float = 0.022 # assumption: pointing a rifle from the hip
const AIM_SPREAD_RAD: float = 0.0006 # assumption: rifle and ammunition only, the player supplies the rest
const SIGHT_ZERO_M: float = 100.0

var aim: float = 0.0
var recoil_pitch: float = 0.0
var _model: MeshInstance3D
var _arms: MeshInstance3D
var _weapon_id: String = ""
var _shape: String = "bolt_rifle"
var _busy: float = 0.0
var _busy_total: float = 1.0
var _busy_kind: String = ""
var _kick: float = 0.0
var _bob: float = 0.0
var _sway: Vector2 = Vector2.ZERO
var _trigger_was_down: bool = false
var _flash: OmniLight3D

func _ready() -> void:
	_model = MeshInstance3D.new()
	add_child(_model)
	_arms = MeshInstance3D.new()
	add_child(_arms)
	for mi in [_model, _arms]:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash = OmniLight3D.new()
	_flash.light_color = Color(1.0, 0.75, 0.45)
	_flash.omni_range = 8.0
	_flash.light_energy = 0.0
	_flash.position = Vector3(0.0, 0.05, -0.9)
	add_child(_flash)

static func _sleeves() -> ArrayMesh:
	var kit := MeshKit.new()
	var sleeve := SoldierView._paint(EraLoader.look("friendly"), "cloth", Color(0.165, 0.155, 0.092, 0.96))
	var skin := Color(0.46, 0.30, 0.215, 0.7)
	kit.tube(Vector3(-0.20, -0.34, 0.16), Vector3(-0.045, -0.075, -0.17), 0.058, 0.038, sleeve, 10)
	kit.ball(Vector3(-0.018, -0.052, -0.205), Vector3(0.042, 0.030, 0.052), skin, 5, 9)
	kit.tube(Vector3(0.18, -0.36, 0.42), Vector3(0.035, -0.095, 0.21), 0.058, 0.040, sleeve, 10)
	kit.ball(Vector3(0.010, -0.058, 0.165), Vector3(0.036, 0.042, 0.048), skin, 5, 9)
	return kit.commit()

func equip(ent: Dictionary) -> void:
	_weapon_id = ent["weapon"]
	_shape = CombatModel.weapon(_weapon_id, EraLoader.active_era)["model"]
	_model.mesh = WeaponMeshes.of(_shape, true)
	_arms.mesh = _sleeves()
	_busy = 0.0
	_busy_kind = ""
	aim = 0.0

func is_busy() -> bool:
	return _busy > 0.0

func _sight_height() -> float:
	return WeaponMeshes.SIGHT_M[_shape]

func tick(delta: float, ent: Dictionary, state: Dictionary) -> void:
	var spec := CombatModel.weapon(_weapon_id, EraLoader.active_era)
	var was_busy := _busy
	_busy = maxf(0.0, _busy - delta)
	if was_busy > 0.0 and _busy == 0.0 and _busy_kind == "reload":
		SectorSim.infantry.reload_player_weapon(ent["id"])
	var healing: bool = not (ent["activity"] as Dictionary).is_empty()
	var lowered: bool = state["sprinting"] or healing or state["digging"] or state["menu"]
	var wants_aim: bool = state["aim"] and not lowered and _busy_kind != "reload"
	aim = move_toward(aim, 1.0 if wants_aim else 0.0, delta * 5.5)

	var down: bool = state["trigger"] and not lowered
	var auto := int(spec["burst"]) > 1
	if down and _busy <= 0.0 and (auto or not _trigger_was_down):
		_fire(ent, spec, state)
	_trigger_was_down = state["trigger"]
	if state["reload"] and _busy <= 0.0 and not healing:
		_reload(ent, spec)

	# Pose: hip, sights, or lowered; breathing, walking, recoil and hand work on top
	_bob += delta * (5.0 + float(state["speed"]) * 1.9)
	var walk := clampf(float(state["speed"]) / 4.0, 0.0, 1.3) * (1.0 - 0.8 * aim)
	var shake := 1.0 + float(ent["suppression"]) * 3.0 + float(ent["fatigue"]) * 1.5 + (MedicalModel.aim_factor(ent) - 1.0) * 2.0
	var t := Time.get_ticks_msec() * 0.001
	var breathe := Vector2(sin(t * 0.9), sin(t * 1.7 + 0.6)) * 0.0011 * shake * lerpf(2.0, 1.0, aim)
	_kick = lerpf(_kick, 0.0, 1.0 - exp(-11.0 * delta))
	var aim_pos := Vector3(0.0, -_sight_height(), -0.35)
	var ease_aim := smoothstep(0.0, 1.0, aim)
	var pose := HIP_POS.lerp(aim_pos, ease_aim)
	var tilt := Vector3(0.0, 0.035, 0.0) * (1.0 - ease_aim)
	if lowered:
		pose = pose.lerp(LOW_POS, 0.85)
		tilt += Vector3(-0.45, 0.65, 0.15)
	if _busy > 0.0:
		var k := sin(PI * (1.0 - _busy / _busy_total))
		if _busy_kind == "reload":
			pose += Vector3(0.0, -0.07, 0.05) * k
			tilt += Vector3(0.30, 0.10, -0.55) * k
		elif not auto:
			pose += Vector3(0.012, -0.012, 0.045) * k
			tilt += Vector3(0.06, 0.0, -0.16) * k * (1.0 - 0.55 * ease_aim)
	pose += Vector3(sin(_bob) * 0.010, -absf(cos(_bob)) * 0.012, 0.0) * walk + Vector3(breathe.x, breathe.y, 0.0)
	pose.z += _kick * 0.075
	tilt.x += _kick * 0.05
	position = position.lerp(pose, 1.0 - exp(-16.0 * delta))
	rotation = rotation.lerp(tilt, 1.0 - exp(-14.0 * delta))
	_flash.light_energy = maxf(0.0, _flash.light_energy - delta * 60.0)
	recoil_pitch = lerpf(recoil_pitch, 0.0, 1.0 - exp(-7.0 * delta))

func _fire(ent: Dictionary, spec: Dictionary, state: Dictionary) -> void:
	if int(ent["mag"]) <= 0:
		_sound("empty", -14.0)
		_busy = 0.35
		_busy_total = 0.35
		_busy_kind = "empty"
		message.emit("Empty. [R] Reload" if int(ent["rounds"]) > 0 else "No ammunition left. Take some from the squad's crates.")
		return
	var cam: Camera3D = state["camera"]
	var spread := lerpf(HIP_SPREAD_RAD, AIM_SPREAD_RAD, smoothstep(0.0, 1.0, aim))
	spread += 0.012 * float(ent["suppression"]) + 0.006 * clampf(float(state["speed"]) / 4.0, 0.0, 1.0)
	var off := Vector2.from_angle(randf() * TAU) * sqrt(randf()) * spread
	var lift := CombatModel.zero_angle(SIGHT_ZERO_M, float(spec["muzzle_velocity_mps"]))
	var dir := -cam.global_basis.z + cam.global_basis.x * off.x + cam.global_basis.y * (off.y + lift)
	if SectorSim.infantry.fire_player_round(ent["id"], cam.global_position, dir):
		_kick = 1.0
		var steady: float = [1.0, 0.75, 0.5][int(ent["stance"])]
		recoil_pitch += (0.030 if int(spec["burst"]) == 1 else 0.011) * steady
		_flash.light_energy = 5.0
		_busy = float(spec["cycle_sec"])
		_busy_total = _busy
		_busy_kind = "cycle"
		if int(spec["burst"]) == 1:
			_sound("bolt", -13.0)

func _reload(ent: Dictionary, spec: Dictionary) -> void:
	if int(ent["mag"]) >= int(spec["magazine_rounds"]):
		message.emit(ammo_feel(ent))
		return
	if int(ent["rounds"]) <= 0:
		message.emit("No ammunition left. Take some from the squad's crates.")
		return
	_busy = float(spec["reload_sec"])
	_busy_total = _busy
	_busy_kind = "reload"
	_sound("reload", -9.0)

## What a soldier can tell by feel; there is no ammunition counter on screen (D16).
static func ammo_feel(ent: Dictionary) -> String:
	var spec := CombatModel.weapon(ent["weapon"], EraLoader.active_era)
	var full := float(ent["mag"]) / float(spec["magazine_rounds"])
	var mag := "Full magazine" if full >= 1.0 else ("Magazine feels heavy" if full > 0.6 else ("About half a magazine" if full > 0.3 else ("Magazine nearly empty" if full > 0.0 else "Magazine empty")))
	var pouch := float(ent["rounds"]) / float(spec["carried_rounds"])
	var pouches := "pouches full" if pouch > 0.8 else ("some clips left" if pouch > 0.35 else ("last few clips" if pouch > 0.0 else "pouches empty"))
	return "%s, %s." % [mag, pouches]

func _sound(kind: String, volume_db: float) -> void:
	get_tree().call_group("sound_bank", "play_local", kind, volume_db)
