class_name FighterView
extends SoldierView
## One man of a Firefight, posed by SoldierView from his Rifleman record.

var man: Rifleman
var _shadow_only: bool = false
var _lying: bool = false
var ground: FightGround ## With it he falls like a body; without it he only lies down.
var limp: Ragdoll ## While he is dead or out.
var lost: Array[int] = [] ## Joints a blast has taken off him.
var _going := Vector3.ZERO
var _pinned: Array = [] ## [stain, joint, where it sits on it]
var _told: int = 0
var _thud: bool = false
var _drawn: bool = false ## He has been seen on his feet, so there is a pose to fall from.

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

## A man of a fight can be at any height, and is drawn at the height bullets meet him (HitBody).
func _posture(_stance: int, ok: bool, treating: bool) -> Vector2:
	return HitBody.posture(man, treating) if ok else Vector2.ZERO

func update_pose(delta: float, show_player: bool) -> void:
	if man.fit() or not _drawn or ground == null:
		if limp != null: # he comes round: up from where he has been lying
			_shown_pos = limp.at[Ragdoll.PELVIS]
			_shown_pos.y = man.pos.y + InfantrySim.BODY_CENTER_M
			_dead_roll = 1.0
			limp = null
		# Drawn where bullets meet him: no trailing behind, or a head shot at a runner goes past (issue 41)
		if man.fit():
			_shown_pos = man.pos + Vector3(0.0, InfantrySim.BODY_CENTER_M, 0.0)
			rotation.y = man.yaw
		super(delta, show_player)
		_carry_stains()
		_drawn = _drawn or man.fit() and visible
		return
	visible = true
	if limp == null:
		_collapse()
	if limp.still:
		return
	limp.run(delta)
	_lie()

func _collapse() -> void:
	var here := global_transform
	var joints := PackedVector3Array()
	for i in range(Ragdoll.BONE.size()):
		var b := Ragdoll.BONE[i]
		joints.append(here * (_at[b] + (_turned[b] * Ragdoll.CROWN if i == Ragdoll.HEAD else Vector3.ZERO)))
	limp = Ragdoll.new(ground, joints, scale.x, here * _gun.transform, man.vel if man.vel != Vector3.ZERO else _going)
	var luck := (_seed % 97) / 97.0
	if man.blown:
		limp.throw(man.blow * 0.8)
		limp.strike(man.blow_at, man.blow * 0.4)
		if UserSettings.values["blood"] and man.dead and man.blow.length() > 3.0: # right beside the burst
			for i in range(1 if man.blow.length() < 4.2 else 2):
				lost.append([L_SHIN, R_FOREARM, R_SHIN, L_FOREARM][(_seed + i * 3) % 4])
	else:
		limp.strike(man.blow_at, man.blow)
		limp.throw(man.blow * 0.18)
	if man.stance > 0.35:
		limp.buckle(man.ahead(), luck)

## Poses the body the way it has fallen.
func _lie() -> void:
	var into := global_transform.affine_inverse()
	var turn := global_basis.orthonormalized().inverse()
	var hips := turn * limp.hips()
	var chest := turn * limp.chest()
	_at[HIPS] = into * limp.at[Ragdoll.PELVIS]
	_turned[HIPS] = hips
	_joint(SPINE, hips.slerp(chest, 0.4))
	_joint(CHEST, chest)
	var head := turn * limp.head()
	head = head * Basis(Vector3.UP, 0.6 if _seed % 2 else -0.5)
	_joint(NECK, chest.slerp(head, 0.5))
	_joint(HEAD, head)
	for b in [L_SHOULDER, R_SHOULDER, L_ARM, R_ARM]:
		_joint(b, chest)
	_joint(L_THIGH, hips)
	_joint(R_THIGH, hips)
	for n in range(4):
		var top: int = [L_ARM, R_ARM, L_THIGH, R_THIGH][n]
		var p: int = [Ragdoll.L_ARM, Ragdoll.R_ARM, Ragdoll.L_HIP, Ragdoll.R_HIP][n]
		var side := turn * limp.bend(n)
		var usual := Vector3(0, 0, 1) if n < 2 else Vector3(0, 0, -1)
		_turned[top] = _frame(turn * (limp.at[p + 1] - limp.at[p]), side) * _frame(_rest[top + 1] - _rest[top], usual).transposed()
		_joint(top + 1, _frame(turn * (limp.at[p + 2] - limp.at[p + 1]), side) * _frame(_rest[top + 2] - _rest[top + 1], usual).transposed())
		_joint(top + 2, _turned[top + 1] * (Basis(Vector3.BACK, 0.35 if n == 0 else -0.35) if n < 2 else Basis.from_euler(Vector3(-0.55, 0.35 if n == 2 else -0.35, 0.0))))
	_gun.transform = into * limp.gun()
	_show()
	_carry_stains()
	for b in lost:
		_skeleton.set_bone_pose_scale(b, Vector3.ONE * 0.001)

## Holds a stain to a joint, so that it moves with him. `middle` puts it round the joint itself.
func pin(stain: Decal, bone: int, where: Vector3, faces: Vector3, middle: bool = false) -> void:
	_pinned = _pinned.filter(func(p: Array) -> bool: return is_instance_valid(p[0]) and p[0] != stain)
	var turn := global_basis.orthonormalized() * _turned[bone]
	var joint := joint_at(bone)
	var end := joint_at(bone + 1) if bone != HEAD else joint + turn * Ragdoll.CROWN * 1.6
	if bone == CHEST: # the wound is somewhere on the trunk, from the belly to the collar
		joint = joint_at(HIPS)
	var on := Geometry3D.get_closest_point_to_segment(where, joint, end) if not middle else where
	var y := faces.normalized()
	var x := y.cross(Vector3.UP if absf(y.y) < 0.9 else Vector3.RIGHT).normalized()
	var out := {HEAD: 0.08, CHEST: 0.12}.get(bone, 0.05) as float
	var seat := Transform3D(Basis(x, y, x.cross(y)).rotated(y, randf() * TAU), on + y * (out if not middle else 0.0))
	_pinned.append([stain, bone, Transform3D(turn, joint_at(bone)).affine_inverse() * seat])
	_carry_stains()

func _carry_stains() -> void:
	var turn := global_basis.orthonormalized()
	for p in _pinned:
		if is_instance_valid(p[0]):
			(p[0] as Decal).global_transform = Transform3D(turn * _turned[p[1]], joint_at(p[1])) * (p[2] as Transform3D)
			(p[0] as Decal).visible = visible and not _shadow_only

## True once, when his body meets the ground.
func lands() -> bool:
	var now := limp != null and limp.landed > 0.0
	var just := now and not _thud
	_thud = now
	return just

## Joints lost since this was last asked.
func newly_torn() -> Array[int]:
	var out := lost.slice(_told)
	_told = lost.size()
	return out

## Where a joint is in the world.
func joint_at(b: int) -> Vector3:
	return global_transform * _at[b]

## His eyes as he falls, for the player.
func eyes() -> Transform3D:
	return Transform3D(limp.head(), limp.at[Ragdoll.HEAD]) if limp != null else Transform3D(global_basis.orthonormalized(), joint_at(HEAD))

func _arm(ent: Dictionary) -> void:
	_weapon_id = ent["weapon"]
	var model: String = SmallArms.arm(_weapon_id)["model"]
	_support = ArmMeshes.support(model)
	_low_grip = ArmMeshes.FORM[model]["low"]
	_gun.mesh = ArmMeshes.carried(model)
	_lying = false

## The legs of a machine gun come out when he lies down behind it.
func _process(dt: float) -> void:
	if man != null and man.fit(): # the simulation stops a man who falls, his body goes on
		_going = _going.lerp(man.vel, 1.0 - exp(-dt * 20.0))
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
