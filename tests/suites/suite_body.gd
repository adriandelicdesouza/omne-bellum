extends RefCounted
## What is inside a man, what a bullet does on its way through him, and what stays broken (BodyModel).

func run(t: SceneTree) -> void:
	_test_parts(t)
	_test_paths(t)
	_test_wounds(t)
	_test_fight(t)

## A bullet of this arm through a standing man, from in front, aimed at `aim`.
func _through(arm: String, m: Rifleman, aim: Vector3, tumbling: bool = false, share: float = 1.0) -> Dictionary:
	var load := SmallArms.cartridge(arm)
	var muzzle: float = SmallArms.arm(arm)["speed"]
	var from := aim + m.ahead() * 3.0
	var found := HitBody.strike(m.joints(), from, aim - m.ahead() * 3.0)
	if found.is_empty():
		return {"wounds": [], "speed": 0.0, "helmet": false}
	var entry := from.lerp(aim - m.ahead() * 3.0, found[0])
	return BodyModel.through(m.joints(), m.right(), entry, -m.ahead(), {"speed": muzzle * share, "muzzle": muzzle, "mass_kg": float(load["mass_g"]) * 0.001, "gel_m": load["gel_m"], "yaw_m": load["yaw_m"], "tumbling": tumbling})

func _man() -> Rifleman:
	return Rifleman.new(1, "east", "rifleman", Vector3.ZERO)

func _organ(m: Rifleman, kind: String, part: String) -> Vector3:
	for o in BodyModel.inside(m.joints(), m.right()):
		if o[0] == kind and o[1] == part:
			return (o[2] as Vector3).lerp(o[3], 0.5)
	return Vector3.INF

func _has(path: Dictionary, organ: String) -> bool:
	return (path["wounds"] as Array).any(func(w: Dictionary) -> bool: return organ in w["organs"])

func _test_parts(t: SceneTree) -> void:
	t.check(BodyModel.PARTS.size() == 17 and BodyModel.PARTS.all(func(p: String) -> bool: return BodyModel.WORDS.has(p) and Rifleman.BLEED.has(BodyModel.zone(p))), "Body: seventeen parts, each named and in one of the four zones")
	t.check(BodyModel.OF_CAPSULE.size() == HitBody.PARTS.size() and range(HitBody.PARTS.size()).all(func(i: int) -> bool: return BodyModel.zone(BodyModel.OF_CAPSULE[i]) == HitBody.PARTS[i][3]), "Body: every shape a bullet meets belongs to a part of the same zone")

func _test_paths(t: SceneTree) -> void:
	var m := _man()
	var head := _through("rifle_west", m, _organ(m, "brain", "head") - Vector3(0, 0.03, 0))
	t.check(_has(head, "brain") and head["speed"] > 0.0, "Body: a rifle bullet through the middle of the head passes through the brain and out")
	var chest := _through("rifle_west", m, _organ(m, "heart", "upper_torso"))
	t.check(_has(chest, "heart"), "Body: a bullet through the heart is known to have been")
	var rifle := _through("rifle_west", m, _organ(m, "bone", "thigh_l"))
	var broke: Array = (rifle["wounds"] as Array).filter(func(w: Dictionary) -> bool: return w["part"] == "thigh_l")
	t.check(broke.size() == 1 and broke[0]["bone"], "Body: a rifle bullet on the thigh bone breaks it")
	var flesh := _through("rifle_west", m, _organ(m, "bone", "thigh_l") - m.right() * 0.055)
	t.check(not (flesh["wounds"] as Array).is_empty() and not flesh["wounds"][0]["bone"] and flesh["speed"] > rifle["speed"], "Body: beside the bone it keeps more of its speed")
	var turned := _through("rifle_west", m, _organ(m, "gut", "lower_torso"), true)
	var straight := _through("rifle_west", m, _organ(m, "gut", "lower_torso"))
	t.check(turned["speed"] < straight["speed"], "Body: a bullet already flying sideways leaves more of itself in him (%.0f and %.0f m/s come out)" % [turned["speed"], straight["speed"]])
	var spent := _through("pistol_east", m, _organ(m, "gut", "lower_torso"), false, 0.45)
	t.check(spent["speed"] == 0.0 and not (spent["wounds"] as Array).is_empty() and not spent["wounds"][-1]["exit"], "Body: a slow pistol bullet stays in him")
	var high := _through("pistol_west", m, m.joints()[HitBody.HEAD] + Vector3(0, 0.08, 0))
	t.check(high["helmet"], "Body: a helmet stops a pistol bullet")
	t.check(not _through("rifle_west", m, m.joints()[HitBody.HEAD] + Vector3(0, 0.08, 0))["helmet"], "Body: and not a rifle's")

func _test_wounds(t: SceneTree) -> void:
	var path := func(part: String, more: Dictionary) -> Array:
		var p := {"part": part, "deposit_j": 500.0, "depth": 0.1, "bone": false, "cut": false, "organs": [], "exit": true}
		p.merge(more, true)
		return [p]
	var dead := _man()
	dead.shot_through(path.call("head", {"organs": ["brain"]}), -1)
	t.check(dead.dead, "Body: a man shot through the brain is dead")
	var cut := _man()
	cut.shot_through(path.call("thigh_l", {"cut": true}), -1)
	var whole := _man()
	whole.shot_through(path.call("thigh_l", {}), -1)
	t.check(cut.bleeding() > whole.bleeding() * 2.0, "Body: a cut artery bleeds far harder (%.3f and %.3f)" % [cut.bleeding(), whole.bleeding()])
	var lame := _man()
	lame.shot_through(path.call("shin_r", {"bone": true}), -1)
	lame.wounds[0]["dressed"] = true
	lame.shock = 0.0
	lame.out = false
	var g := Firefight.new({"seed": 3, "west": [], "east": []}).ground
	lame.pos = g.on(Vector2(0, 0))
	lame.want_stance = Rifleman.STANDING
	for i in range(240):
		lame.step(1.0 / 60.0, g)
	t.check(lame.broken("leg") and lame.stance <= Rifleman.CROUCHED + 0.01 and lame._limb("leg"), "Body: a broken leg will not hold him upright, dressed or not")
	var back := _man()
	back.shot_through(path.call("lower_torso", {"organs": ["spine"]}), -1)
	t.check(back.dead or back.legless, "Body: with his back shot through he loses his legs")
	var lung := _man()
	lung.shot_through(path.call("upper_torso", {"organs": ["lung"]}), -1)
	lung.stamina = 1.0
	lung.pos = g.on(Vector2(0, 0))
	lung.step(1.0 / 60.0, g)
	t.check(lung.dead or (lung.holed_lungs() == 1 and lung.stamina <= 0.61), "Body: a holed lung costs him his wind (%.2f)" % lung.stamina)

func _test_fight(t: SceneTree) -> void:
	var f := Firefight.new({"seed": 3, "west": ["a"], "east": ["b"]})
	f.ground.boxes.clear()
	f.ground._near.clear()
	var him := f.men[1]
	him.pos = f.ground.on(Vector2(0, -30))
	var aim := him.joints()[HitBody.CHEST]
	var from := aim + Vector3(0, 0, 12.0)
	f._loose(f.men[0], from, (aim - from).normalized())
	for i in range(8):
		f._fly(1.0 / 60.0)
	t.check(not him.wounds.is_empty() or him.dead, "Body: a bullet fired in a fight wounds by the parts it went through")
	t.check(him.last_wound.has("exit") and him.last_wound.has("bone"), "Body: and says whether it came out and whether it broke a bone")
