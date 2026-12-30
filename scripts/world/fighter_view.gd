class_name FighterView
extends SoldierView
## One man of a Firefight, posed by SoldierView from his Rifleman record.

var man: Rifleman
var _shadow_only: bool = false
var _lying: bool = false

func follow(m: Rifleman) -> void:
	man = m
	setup("%s%d" % [m.side, m.id])

func _record() -> Dictionary:
	var stance := 0 if man.stance > 0.72 else (1 if man.stance > 0.24 else 2)
	var caring: bool = man.action.get("kind", "") == "care"
	return {
		"faction": "friendly" if man.side == "west" else "enemy", "role": "Medic" if man.kit == "medic" else "Rifleman", "weapon": man.gun()["id"],
		"pos": man.pos + Vector3(0.0, InfantrySim.BODY_CENTER_M, 0.0), "yaw_rad": man.yaw, "controller": "PLAYER" if man.player else "AI",
		"status": "ok" if man.fit() else ("dead" if man.dead else "down"), "stance": stance, "activity": {"kind": "care"} if caring else {},
		"digging": man.digging and man.fit(), "moving": man.go.length() > 0.1, "order": "", "fire_target": "x" if man.aim > 0.3 or man.suppression > 0.2 and man.go == Vector2.ZERO else "",
		"last_shot_sec": SectorSim.sector_time - man.last_shot
	}

func _arm(ent: Dictionary) -> void:
	_weapon_id = ent["weapon"]
	var model: String = SmallArms.arm(_weapon_id)["model"]
	_support = ArmMeshes.support(model)
	_low_grip = ArmMeshes.FORM[model]["low"]
	_gun.mesh = ArmMeshes.carried(model)
	_lying = false

## The legs of a machine gun come out when he lies down behind it.
func _process(_dt: float) -> void:
	var lying := man != null and man.stance < 0.24
	if lying != _lying and not _weapon_id.is_empty():
		_lying = lying
		var model: String = SmallArms.arm(_weapon_id)["model"]
		_gun.mesh = ArmMeshes.of(model) if lying else ArmMeshes.carried(model)

## In the player's own eyes his body is only a shadow on the ground.
func shadow_only(on: bool) -> void:
	if on == _shadow_only:
		return
	_shadow_only = on
	var how := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if on else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_gun.cast_shadow = how
	for c in _skeleton.get_children():
		if c is GeometryInstance3D:
			c.cast_shadow = how

func muzzle() -> Vector3:
	return _gun.global_transform * (ArmMeshes.FORM[SmallArms.arm(_weapon_id)["model"]]["muzzle"] as Vector3)
