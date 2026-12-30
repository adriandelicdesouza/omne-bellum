extends RefCounted
## Bullets meet a man where the picture draws him (issue 41).

const NAMES: Array = ["HEAD", "NECK", "CHEST", "HIPS", "L_ARM", "L_FOREARM", "L_HAND", "R_ARM", "R_FOREARM", "R_HAND", "L_THIGH", "L_SHIN", "L_FOOT", "R_THIGH", "R_SHIN", "R_FOOT"]

func run(t: SceneTree) -> void:
	_test_picture(t)
	_test_parts(t)

func _man(stance: float, aim: float) -> Rifleman:
	var m := Rifleman.new(1, "west", "rifleman", Vector3.ZERO)
	m.stance = stance
	m.want_stance = stance
	m.aim = aim
	return m

func _test_picture(t: SceneTree) -> void:
	for pose in [[1.0, 0.0, 0.0], [0.82, 1.0, 0.0], [0.62, 1.0, 0.0], [0.5, 0.0, 0.0], [0.3, 1.0, 0.0], [0.1, 1.0, 0.0], [0.0, 0.0, 0.0], [1.0, 0.0, 4.8], [0.5, 0.0, 1.6]]:
		var m := _man(pose[0], pose[1])
		var view := FighterView.new()
		t.root.add_child(view)
		view.follow(m)
		var worst := 0.0
		var head := 0.0
		var sum := 0.0
		var n := 0
		for i in range(240):
			m.go = Vector2(0, -1) if pose[2] > 0.0 else Vector2.ZERO
			m.vel = Vector3(0, 0, -pose[2])
			m.pos += m.vel / 60.0
			view.update_pose(1.0 / 60.0, true)
			if i < 180 or i % 7 != 0:
				continue
			var hit := m.joints()
			var turn := view.global_basis.orthonormalized()
			for j in range(NAMES.size()):
				var bone: int = SoldierView[NAMES[j]]
				var drawn := view.joint_at(bone)
				if j == HitBody.HEAD:
					drawn += turn * view._turned[bone] * Vector3(0.0, 0.11, -0.025)
				var off := drawn.distance_to(hit[j])
				if j == HitBody.HEAD:
					head = maxf(head, off)
				if j in [HitBody.HEAD, HitBody.NECK, HitBody.CHEST, HitBody.HIPS]:
					worst = maxf(worst, off)
				sum += off
				n += 1
		var walking: bool = pose[2] > 0.0 # legs and arms swing about their middle
		t.check(head < 0.09 and worst < (0.14 if walking else 0.11) and sum / n < (0.14 if walking else 0.06), "Hits: stance %.2f at %.1f m/s is met where it is drawn (head %.0f cm off at most, trunk %.0f, all joints %.0f on average)" % [pose[0], pose[2], head * 100.0, worst * 100.0, sum / n * 100.0])
		view.queue_free()

func _test_parts(t: SceneTree) -> void:
	var m := _man(1.0, 0.0)
	var at := m.joints()
	var told: Array = []
	for spot in [[HitBody.HEAD, HitBody.HEAD], [HitBody.NECK, HitBody.CHEST], [HitBody.L_FOREARM, HitBody.L_HAND], [HitBody.R_THIGH, HitBody.R_SHIN], [HitBody.L_SHIN, HitBody.L_FOOT], [HitBody.R_FOOT, HitBody.R_FOOT]]:
		var to := at[spot[0]].lerp(at[spot[1]], 0.5)
		var got := Firefight.strike(m, to + m.ahead() * 3.0, to - m.ahead() * 3.0)
		told.append(got[2] if not got.is_empty() else "nothing")
	t.check(told == ["head", "chest", "forearm", "thigh", "shin", "foot"], "Hits: every part can be hit and is named (%s)" % [told])
	var over := at[HitBody.HEAD] + Vector3(0.0, 0.2, 0.0)
	t.check(Firefight.strike(m, over + m.ahead() * 3.0, over - m.ahead() * 3.0).is_empty(), "Hits: a bullet over his helmet misses")
	var head := 0
	for i in range(100):
		var spot := at[HitBody.HEAD] + m.right() * (i % 10 - 4.5) * 0.02 + Vector3.UP * (i / 10 - 4.5) * 0.02
		var got := Firefight.strike(m, spot + m.ahead() * 3.0, spot - m.ahead() * 3.0)
		head += 1 if not got.is_empty() and got[1] == "head" else 0
	t.check(head >= 90, "Hits: a shot anywhere on his head is a head hit (%d of 100 points across it)" % head)
