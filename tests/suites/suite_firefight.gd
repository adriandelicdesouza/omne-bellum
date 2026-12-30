class_name SuiteFirefight
extends RefCounted
## The soldier's level: bullets, cover, one man's body and weapon, the men around him, and the way back
## into the country war.

func run(t: SceneTree) -> void:
	_test_bullets(t)
	_test_ground(t)
	_test_magazines(t)
	_test_aim(t)
	_test_stamina(t)
	_test_handling(t)
	_test_pressed(t)
	_test_wounds(t)
	_test_eyes(t)
	_test_air(t)
	_test_weapon_shapes(t)
	_test_falls(t)
	_test_failures(t)
	_test_fight_ends(t)
	_test_handover(t)
	_test_screen(t)


func _men(n: int, tag: String) -> Array:
	return range(n).map(func(i: int) -> String: return "%s%d" % [tag, i])


## A fight on level ground with nothing on it, so that numbers can be worked out by hand.
func _bare(west: int = 1, east: int = 1) -> Firefight:
	var f := Firefight.new({"seed": 1, "terrain": "plains", "works": 0.0, "attackers": "west", "west": _men(west, "w"), "east": _men(east, "e")})
	var g := f.ground
	g.heights.fill(0.0)
	g.middle.y = 0.0
	for list in [g.boxes, g.trees, g.houses, g.trenches, g.posts, g.cover]:
		list.clear()
	g._near.clear()
	g._nav.fill_solid_region(g._nav.region, false)
	for m in f.men:
		m.pos.y = 0.0
	return f


func _test_bullets(t: SceneTree) -> void:
	# In 0.1 s a bullet falls 9.81 * 0.1^2 / 2 = 0.049 m; the drag along its path hardly changes that
	var next := SmallArms.fly(Vector3.ZERO, Vector3(0, 0, -948), 0.151, 0.1)
	t.check(absf(next[0].y + 0.049) < 0.003, "Bullets: they fall as far as gravity says in a tenth of a second (%.4f m)" % next[0].y)
	t.check(next[1].length() < 948.0 and next[1].length() > 800.0, "Bullets: the air slows them")
	var far := SmallArms.at_range("rifle_west", 300.0)
	t.check(absf(float(far["speed"]) - 646.0) < 25.0, "Bullets: 5.56 mm has about 650 m/s left at 300 m (%.0f)" % far["speed"])
	var up := SmallArms.zero_angle("rifle_west", 300.0)
	t.check(absf(tan(up) * 300.0 - float(far["drop"]) - SmallArms.SIGHT_OVER_BORE_M) < 0.06, "Bullets: sights set to 300 m make up for the drop there")
	# Table 7-3 of FM 3-06.11: 7.62 mm ball stops in 13 to 18 inches (0.33 to 0.46 m) of pine
	t.check(SmallArms.after("marksman_west", 795.0, "wood", 0.30) > 60.0, "Bullets: 7.62 mm goes through 30 cm of pine")
	t.check(SmallArms.after("marksman_west", 795.0, "wood", 0.55) <= 60.0, "Bullets: and is stopped by 55 cm of it")
	t.check(SmallArms.after("rifle_east", 880.0, "stone", 0.38) <= 60.0, "Bullets: a house wall stops a rifle bullet")


func _test_ground(t: SceneTree) -> void:
	var a := FightGround.new(77, "hills", 0.6, 0.0)
	var b := FightGround.new(77, "hills", 0.6, 0.0)
	t.check(a.heights == b.heights and a.boxes.size() == b.boxes.size() and a.houses.size() > 0, "Ground: the same place looks the same every time")
	t.check(a.trenches.size() > FightGround.new(77, "hills", 0.0, 0.0).trenches.size(), "Ground: a place that is dug in has trenches")
	# A trench 24 m long, 60 m in front of the middle of the village
	var dug := FightGround.new(77, "plains", 0.0, 0.0, [{"kind": "trench", "a": Vector2(8, 22), "b": Vector2(32, 22)}])
	var bend: Vector2 = dug.trenches[0][1]
	t.check(dug.height(bend.x, bend.y) < dug.height(bend.x, bend.y + 5.0) - 1.0, "Trench: it is more than a metre deep where the country has it")
	t.check(dug.trenches[0][0] == Vector2(8, 22) and dug.trenches[2][1] == Vector2(32, 22) and absf(bend.y - 22.0) > 1.0, "Trench: it runs from end to end as the country has it, with corners in it")
	var two := FightGround.new(77, "plains", 0.0, 0.0, [{"kind": "trench", "a": Vector2(8, 22), "b": Vector2(18, 22)}, {"kind": "trench", "a": Vector2(18, 22), "b": Vector2(24, 14)}])
	t.check(two.height(18, 22) < two.height(18, 27) - 1.0, "Trench: two pieces that meet run into each other")
	var fallen := FightGround.new(77, "plains", 0.0, 0.0, [{"kind": "trench", "a": Vector2(8, 22), "b": Vector2(32, 22), "shelled": true}])
	t.check(fallen.height(bend.x, bend.y) > dug.height(bend.x, bend.y) + 0.7, "Trench: a shelled one is no more than a ditch")
	var enemy := dug.on(Vector2(bend.x, 90.0)) + Vector3(0, 1.6, 0)
	t.check(dug.sight(enemy, dug.on(bend) + Vector3(0, 1.0, 0)) == 0.0, "Trench: a man who ducks in it cannot be seen from the field")
	t.check(dug.sight(dug.on(bend) + Vector3(0, 1.6, 0), dug.on(Vector2(bend.x, 40.0)) + Vector3(0, 1.0, 0)) > 0.0, "Trench: a man who stands in it sees over the edge")
	var g := _bare().ground
	g.add_box(Vector3(0, 0, -10), Vector3(4.0, 2.0, 0.4), 0.0, "stone", "wall")
	var meets := g.trace(Vector3(0, 1, 0), Vector3(0, 1, -20))
	t.check(absf(meets["pos"].z + 9.8) < 0.001 and absf(float(meets["thick"]) - 0.4) < 0.001, "Ground: a shot meets the near face of a wall 40 cm thick")
	t.check(g.trace(Vector3(0, 2.2, 0), Vector3(0, 2.2, -20)).is_empty(), "Ground: and passes over it")
	t.check(g.sight(Vector3(0, 1, 0), Vector3(0, 1, -20)) == 0.0 and g.sight(Vector3(5, 1, 0), Vector3(5, 1, -20)) == 1.0, "Ground: nobody sees through it, everybody sees past it")
	t.check(g.push_out(Vector3(0, 0, -9.7), 1.7).z >= -9.8 + FightGround.BODY_R - 0.001, "Ground: nobody walks into it")
	g.add_smoke(Vector3(5, 0, -10), 7.0, 50.0)
	for i in range(300):
		g.step(1.0 / 60.0)
	t.check(g.sight(Vector3(5, 1, 0), Vector3(5, 1, -20)) == 0.0, "Ground: smoke hides what is behind it")


func _run(m: Rifleman, g: FightGround, seconds: float) -> void:
	for i in range(roundi(seconds * 60.0)):
		m.step(1.0 / 60.0, g)


func _test_magazines(t: SceneTree) -> void:
	var g := _bare().ground
	var m := Rifleman.new(1, "west", "rifleman", Vector3.ZERO)
	t.check(m.rounds_left() == 30, "Rifle: it starts with 30 rounds, one of them in the chamber")
	m.want_aim = true
	_run(m, g, 1.0)
	for i in range(10):
		m.trigger = true
		_run(m, g, 0.1)
		m.trigger = false
		_run(m, g, 0.1)
	t.check(m.rounds_left() == 20, "Rifle: ten pulls on single shots fire ten rounds (%d left)" % m.rounds_left())
	m.change_mode()
	m.trigger = true
	_run(m, g, 1.0)
	m.trigger = false
	_run(m, g, 0.1)
	t.check(m.rounds_left() == 17, "Rifle: one long pull on bursts fires three (%d left)" % m.rounds_left())
	m.reload()
	t.check(m.busy(), "Rifle: a reload takes time")
	_run(m, g, 3.0)
	t.check(m.rounds_left() == 31, "Rifle: a fresh magazine goes under the round in the chamber, 30 and 1 (%d)" % m.rounds_left())
	t.check((m.gun()["pouches"] as Array).has(16) and (m.gun()["pouches"] as Array).size() == 6, "Rifle: the part-used magazine with 16 rounds goes back in the pouch")
	var words := m.magazine_words()
	t.check(words == "Magazine full. 6 more.", "Rifle: a soldier feels how full a magazine is, he does not count its rounds (D16)")


func _test_aim(t: SceneTree) -> void:
	var g := _bare().ground
	var standing := Rifleman.new(1, "west", "machine_gunner", Vector3.ZERO)
	standing.want_aim = true
	var lying := Rifleman.new(1, "west", "machine_gunner", Vector3.ZERO)
	lying.want_aim = true
	lying.want_stance = Rifleman.LYING
	_run(standing, g, 2.0)
	_run(lying, g, 2.0)
	t.check(lying.rest_weapon(g), "Aim: a machine gun can stand on its bipod when he lies down")
	t.check(lying.unsteadiness() * Rifleman.SWAY_MRAD[0] < standing.unsteadiness() * Rifleman.SWAY_MRAD[2] * 0.2, "Aim: that is more than five times as steady as standing")
	for m in [standing, lying]:
		m.trigger = true
		_run(m, g, 0.5)
	t.check(standing.ride.y > lying.ride.y * 2.0, "Aim: and it climbs much less in a burst")
	standing.trigger = false
	var before := standing.unsteadiness()
	standing.suppression = 1.0
	t.check(standing.unsteadiness() > before, "Aim: a man under fire holds it worse")


## Runs him `far` metres back and forth over open ground. Returns the seconds it took.
func _sprint(m: Rifleman, g: FightGround, far: float) -> float:
	var gone := 0.0
	var sec := 0.0
	m.go = Vector2(0.0, -1.0)
	m.sprint = true
	while gone < far and sec < 200.0:
		m.step(1.0 / 60.0, g)
		sec += 1.0 / 60.0
		gone += Vector2(m.vel.x, m.vel.z).length() / 60.0
		if m.pos.z < -60.0:
			m.pos.z = 60.0
	m.go = Vector2.ZERO
	m.sprint = false
	return sec


func _test_stamina(t: SceneTree) -> void:
	var g := _bare().ground
	# Squad since its patch 10.4: 100, 200 and 300 m in 20, 42 to 44 and 69 to 72 s, see Rifleman
	for leg in [[100.0, 20.0], [200.0, 43.0], [300.0, 70.5]]:
		var runner := Rifleman.new(1, "west", "rifleman", Vector3.ZERO)
		var sec := _sprint(runner, g, leg[0])
		t.check(absf(sec - float(leg[1])) < 4.0, "Stamina: a sprint of %d m takes as long as in Squad (%.0f s)" % [leg[0], sec])
	var spent := Rifleman.new(1, "west", "rifleman", Vector3.ZERO)
	_sprint(spent, g, 320.0)
	t.check(spent.stamina < 0.02, "Stamina: a long sprint takes all of it")
	spent.sprint = true
	spent.go = Vector2(0.0, -1.0)
	_run(spent, g, 2.0)
	t.check(spent.vel.length() > Rifleman.JOG_MPS, "Stamina: a spent man still runs, a little faster than he walks")
	var back: Array[float] = []
	for stance in [Rifleman.LYING, Rifleman.CROUCHED, Rifleman.STANDING]:
		var m := Rifleman.new(1, "west", "rifleman", Vector3.ZERO)
		m.want_stance = stance
		_run(m, g, 2.0)
		m.stamina = 0.0
		_run(m, g, 10.0)
		back.append(m.stamina)
	t.check(back[0] > back[1] and back[1] > back[2] and back[2] > 0.2, "Stamina: it comes back fastest lying down, then crouched, then standing")
	var crawler := Rifleman.new(1, "west", "rifleman", Vector3.ZERO)
	crawler.want_stance = Rifleman.LYING
	_run(crawler, g, 2.0)
	crawler.go = Vector2(0.0, -1.0)
	_run(crawler, g, 10.0)
	t.check(crawler.stamina < 0.97, "Stamina: crawling costs some")


func _test_handling(t: SceneTree) -> void:
	var g := _bare().ground
	var fresh := Rifleman.new(1, "west", "rifleman", Vector3.ZERO)
	var ran := Rifleman.new(1, "west", "rifleman", Vector3.ZERO)
	_run(fresh, g, 1.0)
	_sprint(ran, g, 60.0)
	for m in [fresh, ran]:
		m.want_aim = true
		_run(m, g, 1.0)
	t.check(ran.unsteadiness() > fresh.unsteadiness() * 1.3, "Handling: after a run the weapon takes longer to calm down")
	t.check(ran.unsteadiness() <= Rifleman.SWAY_MOST, "Handling: sway has a limit")
	_run(ran, g, 7.0)
	var calm := ran.unsteadiness()
	t.check(calm < 1.6, "Handling: and then it is calm")
	ran.hold_breath = true
	_run(ran, g, 0.5)
	var half := ran.unsteadiness()
	_run(ran, g, 1.7)
	t.check(half < calm and ran.unsteadiness() < calm * 0.5 and half > ran.unsteadiness() * 1.5, "Handling: holding his breath steadies him over about two seconds")
	ran.stamina = 0.0
	_run(ran, g, 0.1)
	t.check(not ran.holding(), "Handling: but not when he is spent")
	fresh.change_mode()
	fresh.trigger = true
	_run(fresh, g, 0.3)
	fresh.trigger = false
	t.check(fresh.tilt.length() > 0.002 and fresh.ride.y > deg_to_rad(0.7), "Handling: a burst lifts the weapon and throws its sights out of line (%.4f, %.2f°)" % [fresh.tilt.length(), rad_to_deg(fresh.ride.y)])
	t.check(is_zero_approx(fresh.pitch) and is_zero_approx(fresh.yaw), "Handling: while his look stays where it was")
	t.check(fresh.sight_line().angle_to(Basis.from_euler(Vector3(fresh.pitch + fresh.off_line().y, fresh.yaw - fresh.off_line().x, 0.0)) * Vector3.FORWARD) > 0.002, "Handling: the round goes where the barrel points, not where he looks")
	_run(fresh, g, 2.0)
	t.check(fresh.tilt.length() < 0.001 and fresh.recoil.length() < 0.001 and fresh.ride.length() < 0.002, "Handling: they come back in line by themselves")
	fresh.ride = Vector2(0.0, 0.03)
	var rest := fresh.pull_in(Vector2(0.01, -0.05))
	t.check(is_zero_approx(fresh.ride.y) and rest.is_equal_approx(Vector2(0.01, -0.02)), "Handling: pulling down brings the weapon down first and his look after it")
	for held in [0.05, 0.5]:
		var burst := Rifleman.new(1, "west", "rifleman", Vector3.ZERO)
		burst.gun()["mode"] = (burst.arm()["modes"] as Array).find("burst")
		_run(burst, g, 1.0)
		var had := burst.rounds_left()
		burst.trigger = true
		_run(burst, g, held)
		burst.trigger = false
		_run(burst, g, 0.5)
		t.check(had - burst.rounds_left() == (1 if held < 0.1 else 3), "Handling: letting go of the trigger breaks off a burst (%d rounds)" % (had - burst.rounds_left()))
	fresh.trigger = true
	fresh.gun()["mode"] = 0
	var before := fresh.off_line() + fresh.tilt
	var sharpest := 0.0
	var speed := Vector2.ZERO
	for i in range(30):
		fresh.step(1.0 / 60.0, g)
		var now := fresh.tilt
		sharpest = maxf(sharpest, ((now - before) * 60.0 - speed).length()) if i > 0 else 0.0
		speed = (now - before) * 60.0 if i > 0 else Vector2.ZERO
		before = now
	t.check(sharpest < 0.05, "Handling: the sights are never knocked out of line with a jerk (%.3f rad/s in one step)" % sharpest)
	var hip := Rifleman.new(1, "west", "rifleman", Vector3.ZERO)
	_run(hip, g, 1.0)
	for i in range(6):
		hip.yaw -= 0.03
		hip.step(1.0 / 60.0, g)
	t.check(hip.lag.x > 0.02 and hip.lag.length() <= Rifleman.FREE_RAD, "Handling: from the hip the weapon turns ahead of his look")
	hip.want_aim = true
	_run(hip, g, 1.5)
	for i in range(6):
		hip.yaw -= 0.03
		hip.step(1.0 / 60.0, g)
	t.check(hip.lag.x < -0.005, "Handling: in the shoulder it trails behind")
	t.check(hip.askew().x > 0.008, "Handling: and the front sight runs ahead of the rear one into the turn (%.1f mrad)" % (hip.askew().x * 1000.0))
	var rear := hip.lag.x
	for i in range(3):
		hip.step(1.0 / 60.0, g)
	t.check(hip.lag.x < rear, "Handling: the rear sight gets there after it")
	_run(hip, g, 1.2)
	t.check(hip.askew().length() < 0.001 and hip.lag.length() < 0.002, "Handling: and the two come back into line")


func _test_pressed(t: SceneTree) -> void:
	var g := _bare().ground
	var lasts: Dictionary = {}
	for arm in ["pistol_west", "rifle_west", "gun_west"]:
		var m := Rifleman.new(1, "west", "rifleman", Vector3.ZERO)
		var press: Array = SmallArms.arm(arm)["press"]
		for i in range(4):
			m.press(press[0], press[2])
		var sec := 0.0
		while m.suppression > 0.1 and sec < 60.0:
			m.step(1.0 / 60.0, g)
			sec += 1.0 / 60.0
		lasts[arm] = sec
	t.check(lasts["pistol_west"] < lasts["rifle_west"] and lasts["rifle_west"] < lasts["gun_west"], "Suppression: a machine gun holds a man down longest, a pistol hardly at all (%.1f, %.1f and %.1f s)" % lasts.values())
	t.check(lasts["gun_west"] < 12.0, "Suppression: and he gets over it")
	var f := _bare()
	var shooter := f.men[0]
	var foe := Rifleman.new(90, f.enemy_of(shooter.side), "rifleman", shooter.pos + Vector3(1.5, 0.0, -30.0))
	var mate := Rifleman.new(91, shooter.side, "rifleman", shooter.pos + Vector3(-1.5, 0.0, -30.0))
	f.men.append_array([foe, mate] as Array[Rifleman])
	f._loose(shooter, shooter.eye(), Vector3(0.0, 0.0, -1.0))
	for i in range(8):
		f._fly(Firefight.STEP)
	t.check(foe.suppression > 0.05 and foe.suppression < 0.4, "Suppression: a bullet close by presses an enemy (%.2f)" % foe.suppression)
	t.check(mate.suppression == 0.0, "Suppression: and not a man of the same side")


func _test_wounds(t: SceneTree) -> void:
	var g := _bare().ground
	var m := Rifleman.new(1, "west", "rifleman", Vector3.ZERO)
	m.wounds.append({"part": "leg", "bleed": 0.01, "dressed": false, "tied": false})
	_run(m, g, 10.0)
	t.check(absf(m.blood - 0.90) < 0.002, "Wounds: ten seconds at 1 in 100 a second costs a tenth of his blood (%.3f)" % m.blood)
	m.care("tourniquet")
	_run(m, g, 3.2)
	t.check(m.bleeding() < 0.001 and int(m.stores["tourniquet"]) == 0, "Wounds: a tourniquet all but stops it, and is used up")
	m.care("bandage")
	t.check(not m.busy(), "Wounds: what is tied off needs no bandage before the tourniquet comes off")
	var gone := Rifleman.new(2, "west", "rifleman", Vector3.ZERO)
	gone.wounds.append({"part": "torso", "bleed": 0.02, "dressed": false, "tied": false})
	_run(gone, g, 20.0) # 1 - 20 * 0.02 = 0.60, under the 0.62 at which he faints
	t.check(gone.out and not gone.dead, "Wounds: a man who loses that much passes out")
	_run(gone, g, 10.0) # 0.40, under 0.45
	t.check(gone.dead, "Wounds: and dies if nobody comes")


func _test_eyes(t: SceneTree) -> void:
	var f := _bare(1, 1)
	var minds := FightMind.new(f, 1)
	var him := f.men[0]
	var foe := f.men[1]
	him.pos = Vector3(0, 0, 0)
	foe.pos = Vector3(0, 0, -60)
	f.ground.add_box(Vector3(0, 0, -30), Vector3(10.0, 3.0, 0.5), 0.0, "stone", "wall")
	him.yaw = 0.0
	for i in range(300):
		foe.go = Vector2.ZERO
		minds._look(minds.mind_of(him), 1.0 / 60.0)
	t.check(minds.mind_of(him).target == null and minds._believed(minds.mind_of(him)) == Vector3.INF, "Eyes: nobody knows of a man behind a wall (D12)")
	f.ground.boxes.clear()
	f.ground._near.clear()
	var took := 0
	while minds.mind_of(him).target == null and took < 600:
		minds._look(minds.mind_of(him), 1.0 / 60.0)
		took += 1
	t.check(took > 5 and took < 120, "Eyes: in the open he is noticed after a moment, not at once (%.2f s)" % (took / 60.0))
	him.yaw = PI
	minds.mind_of(him).aware.clear()
	for i in range(60):
		minds._look(minds.mind_of(him), 1.0 / 60.0)
	t.check(minds.mind_of(him).target == null, "Eyes: nobody sees behind his own back")
	t.check(minds.describe(him).contains("Goal: ") and minds.describe(him).contains("Blocked: "), "Eyes: what he is about can be read in the inspector (D19)")


## How well a man makes out his enemy decides how well he aims (D12), and the air carries his bullets.
func _test_air(t: SceneTree) -> void:
	var noon := FightAir.new(1, "noon")
	var from := Vector3(0, 1.6, 0)
	var at := Vector3(0, 1.2, -100)
	var plain := FightAir.made_out(noon.contrast(from, at, 1.0), 1.75, 100.0)
	t.check(plain > 0.85, "Air: a standing man at 100 m by day is made out well (%.2f)" % plain)
	for hour in ["fog", "dusk"]:
		var dim := FightAir.made_out(FightAir.new(1, hour).contrast(from, at, 1.0), 1.75, 100.0)
		t.check(dim < plain * 0.65, "Air: and much worse in %s (%.2f)" % [hour, dim])
	t.check(FightAir.made_out(noon.contrast(from, at, 0.4), 1.75, 100.0) < plain * 0.5, "Air: worse through leaves or smoke")
	t.check(FightAir.made_out(noon.contrast(from, at, 1.0), 0.25, 100.0) < plain * 0.6, "Air: worse when only his head shows")
	t.check(FightAir.made_out(noon.contrast(from, at * 3.0, 1.0), 1.75, 300.0) < plain, "Air: and worse further off")
	t.check(FightAir.made_out(0.9, 0.4, 300.0, 6.0) > FightAir.made_out(0.9, 0.4, 300.0) * 2.0, "Air: a scope helps")
	var low := FightAir.new(1, "evening")
	var toward := from + Vector3(low.toward_sun.x, 0.0, low.toward_sun.z).normalized() * 100.0
	t.check(low.contrast(from, toward, 1.0) < low.contrast(toward, from, 1.0) * 0.8, "Air: a low sun behind a man hides him")
	var same := FightAir.new(77)
	t.check(same.hour == FightAir.new(77).hour and same.wind == FightAir.new(77).wind, "Air: a fight's weather follows from its seed")
	var spread := {"noon": _aim_error("noon", 0.0), "fog": _aim_error("fog", 0.0), "pressed": _aim_error("noon", 0.8)}
	t.check(spread["fog"] > spread["noon"] * 1.4, "Air: the enemy aims worse in fog (%.2f m off against %.2f m at 90 m)" % [spread["fog"], spread["noon"]])
	t.check(spread["pressed"] > spread["noon"] * 1.4, "Air: and worse under fire (%.2f m)" % spread["pressed"])
	# US Army FM 3-22.9, chapter 5: about 15 inches (0.38 m) at 300 m in a side wind of 10 mph, for the lighter M193
	var off := SmallArms.off_by_wind("rifle_west", 300.0) * 4.47
	t.check(off > 0.25 and off < 0.40, "Wind: 10 mph from the side takes a 5.56 mm bullet %.2f m off at 300 m" % off)
	var p := Vector3.ZERO
	var v := Vector3(0, 0, -948)
	while p.z > -300.0:
		var next := SmallArms.fly(p, v, 0.151, 0.004, Vector3(4.47, 0, 0))
		p = next[0]
		v = next[1]
	t.check(absf(p.x - off) < 0.03, "Wind: and a bullet in flight goes off by as much (%.2f m)" % p.x)
	var b := {"g7": 0.151, "arm": "rifle_west"}
	Firefight._tumble(b)
	Firefight._tumble(b)
	t.check(is_equal_approx(b["g7"], 0.151 * Firefight.TUMBLING), "Bullets: one that has gone through something tumbles and slows sooner")
	var f := _bare(1, 1)
	f.ground.air.wind = Vector3(4, 0, 0)
	f.ground.add_smoke(Vector3.ZERO, 7.0, 55.0)
	for i in range(600):
		f.ground.step(0.02)
	var x: float = f.ground.smokes[0]["pos"].x
	t.check(x > 2.0 and x < 6.0, "Wind: smoke leans downwind of its grenade (%.1f m)" % x)

## Mean distance in metres between where a man points his weapon and his target 90 m off, once he has settled.
func _aim_error(hour: String, pressed: float) -> float:
	var sum := 0.0
	var n := 0
	for run in range(4):
		var f := _bare(1, 1)
		f.ground.air = FightAir.new(run, hour)
		f.ground.air.wind = Vector3.ZERO
		var minds := FightMind.new(f, run + 1)
		var him := f.men[0]
		var foe := f.men[1]
		him.pos = Vector3.ZERO
		foe.pos = Vector3(0, 0, -90)
		him.yaw = 0.0
		var mind := minds.mind_of(him)
		mind.eye_for_range = 0.0
		mind.target = foe
		for i in range(720):
			him.suppression = pressed
			minds._point(mind, 1.0 / 60.0)
			if i > 240:
				var to := foe.body()[1].lerp(foe.body()[2], 0.35) - him.eye()
				sum += absf(wrapf(him.yaw - atan2(-to.x, -to.z), -PI, PI)) * 90.0
				n += 1
	return sum / n

## Lengths in metres of the well-known weapons of the 1980s these follow, from general knowledge.
const LONG: Dictionary = {
	"rifle_west": 1.006, "rifle_east": 0.943, "gun_west": 1.041, "gun_east": 1.060, "marksman_west": 1.118, "marksman_east": 1.225,
	"pistol_west": 0.217, "pistol_east": 0.161
}

func _test_weapon_shapes(t: SceneTree) -> void:
	for id in SmallArms.book()["arms"]:
		var model: String = SmallArms.arm(id)["model"]
		var shape := WeaponModel.of(model)
		var long := shape.mesh().get_aabb().size.z
		t.check(absf(long - float(LONG[id])) < 0.04 * float(LONG[id]) + 0.006, "Shapes: %s is life size (%.3f m)" % [id, long])
		t.check(["body", "bolt", "mag", "trigger"].all(func(part: String) -> bool: return shape.mesh(part) != null), "Shapes: %s has a bolt, a magazine and a trigger that move" % id)
		var hands := WeaponModel.of("arms_" + model)
		t.check(hands.mesh("right") != null and hands.mesh("left") != null, "Shapes: %s has hands made for it" % id)
		var form: Dictionary = ArmMeshes.FORM[model]
		var tip: Vector3 = form["muzzle"]
		t.check(absf(shape.mesh().get_aabb().position.z - tip.z) < 0.004, "Shapes: the flash of %s is at its muzzle" % id)
		# Nothing between the eye and the target, a hair above the tip of the front sight
		var eye := Vector3(0.0003, float(form["sight"]) + 0.0012, float(form["eye"]))
		var faces := shape.mesh().get_faces()
		for i in range(faces.size()): # a hundred times as large: the engine's rays miss triangles this small
			faces[i] *= 100.0
		var solid := TriangleMesh.new()
		solid.create_from_faces(faces)
		if not form.has("scope"):
			t.check(solid.intersect_ray(eye * 100.0, Vector3.FORWARD).is_empty(), "Shapes: the sights of %s can be seen through" % id)
			t.check(not solid.intersect_ray((eye - Vector3(0.0, 0.0045, 0.0)) * 100.0, Vector3.FORWARD).is_empty(), "Shapes: and there is a post to aim with")


## A body falls, comes to rest on the ground, stays in one piece and close by, wherever he stood.
## Things go wrong in a man's hands, more often hurt, spent, loaded down or under fire (issue 40).
func _test_failures(t: SceneTree) -> void:
	var g := _bare().ground
	var well := Rifleman.new(1, "west", "rifleman", Vector3.ZERO)
	var hurt := Rifleman.new(2, "west", "rifleman", Vector3.ZERO)
	hurt.hurt("arm", 0.5, -1)
	hurt.stamina = 0.2
	t.check(hurt.stoppage_odds() > well.stoppage_odds() * 3.0, "Failures: stoppages are likelier with a wounded arm and no breath (%.2f%% against %.2f%% a round)" % [hurt.stoppage_odds() * 100.0, well.stoppage_odds() * 100.0])
	t.check(Rifleman.new(3, "west", "machine_gunner", Vector3.ZERO).clumsiness() > well.clumsiness(), "Failures: a heavier load tells too")
	var fumbled := {"well": 0, "hurt": 0}
	for who in fumbled:
		var m := Rifleman.new(7, "west", "rifleman", Vector3.ZERO)
		for i in range(150):
			m.wounds.clear()
			m.pain = 0.0
			m.stamina = 1.0
			if who == "hurt":
				m.wounds.append({"part": "arm", "bleed": 0.0, "dressed": false, "tied": false})
			m.gun()["mag"] = 5
			m.gun()["pouches"] = [30, 30]
			m.reload()
			var went := false
			for k in range(600):
				m.step(1.0 / 60.0, g)
				went = went or m.events.any(func(e: Array) -> bool: return e[0] in ["mag_drop", "reseat"])
				if not m.busy():
					break
			fumbled[who] += 1 if went else 0
			if m.busy() or int(m.gun()["mag"]) != 30:
				t.check(false, "Failures: a fumbled reload still ends with a fresh magazine in")
				return
	t.check(fumbled["hurt"] > fumbled["well"] * 3 and fumbled["hurt"] > 20, "Failures: reloads go wrong far more with a wounded arm (%d of 150 against %d)" % [fumbled["hurt"], fumbled["well"]])
	var m := Rifleman.new(4, "west", "rifleman", Vector3.ZERO)
	_run(m, g, 1.0)
	m.jammed = true
	var had := m.rounds_left()
	m.trigger = true
	m.step(1.0 / 60.0, g)
	t.check(m.events.any(func(e: Array) -> bool: return e[0] == "click_dead") and m.rounds_left() == had, "Failures: nothing fires through a stoppage")
	m.trigger = false
	t.check(m.reload() and m.action["kind"] == "clear", "Failures: the reload key clears it")
	_run(m, g, 3.0)
	m.trigger = true
	_run(m, g, 0.3)
	t.check(not m.jammed and m.rounds_left() < had, "Failures: and then it fires again")

func _test_falls(t: SceneTree) -> void:
	var f := Firefight.new({"seed": 5, "terrain": "hills", "works": 0.9, "attackers": "west", "west": _men(12, "w"), "east": _men(12, "e")})
	var farthest := 0.0
	var worst := 0.0
	var under := 0.0
	var slowest := 0.0
	var i := 0
	for m in f.men:
		i += 1
		if i % 2 == 0:
			m.vel = m.ahead() * 4.0
		m.want_stance = [1.0, 0.5, 0.0][i % 3]
		m.stance = m.want_stance
		var v := FighterView.new()
		t.root.add_child(v)
		v.follow(m)
		v.ground = f.ground
		v.update_pose(0.1, true)
		m.shoved(m.body()[1], Vector3(2.0, 0.5, 1.0) if i % 4 else Vector3(3.0, 3.0, 2.0), i % 4 == 0)
		m.dead = true
		for _k in range(600):
			v.update_pose(1.0 / 60.0, true)
			if v.limp.still:
				break
		slowest = maxf(slowest, v.limp.age)
		var hips := v.limp.at[Ragdoll.PELVIS]
		farthest = maxf(farthest, Vector2(hips.x - m.pos.x, hips.z - m.pos.z).length())
		for p in v.limp.at:
			under = maxf(under, f.ground.height(p.x, p.z) - p.y)
		for n in range(16): # the bones themselves
			var s: Array = Ragdoll.STICKS[n]
			worst = maxf(worst, absf(v.limp.at[s[0]].distance_to(v.limp.at[s[1]]) / v.limp._long[n] - 1.0))
		if i == 1:
			m.dead = false
			v.update_pose(1.0 / 60.0, true)
			t.check(v.limp == null, "Falling: a man who comes round gets up again")
		v.free()
	t.check(slowest <= Ragdoll.LONGEST_SEC + 0.1, "Falling: every body comes to rest (%.1f s at most)" % slowest)
	t.check(farthest < 3.0, "Falling: near where he stood (%.1f m at most)" % farthest)
	t.check(under < 0.06, "Falling: on the ground and not in it (%.2f m)" % under)
	t.check(worst < 0.12, "Falling: in one piece (%.0f%% off)" % (worst * 100.0))


func _test_fight_ends(t: SceneTree) -> void:
	var f := Firefight.new({"seed": 9, "terrain": "plains", "works": 0.3, "attackers": "west", "west": _men(12, "w"), "east": _men(4, "e")})
	var minds := FightMind.new(f, 9)
	while f.result.is_empty() and f.time < 900.0:
		minds.step(Firefight.STEP)
		f.step(Firefight.STEP)
	t.check(not f.result.is_empty(), "Fight: twelve against four comes to an end by itself (%d s)" % int(f.time))
	var lost: Dictionary = f.result.get("lost", {"west": [], "east": []})
	t.check((lost["west"] as Array).size() + (lost["east"] as Array).size() > 0, "Fight: and costs men")
	var all := _men(12, "w") + _men(4, "e")
	t.check((lost["west"] + lost["east"]).all(func(id: String) -> bool: return all.has(id)), "Fight: everybody lost is somebody who was there")


func _test_handover(t: SceneTree) -> void:
	var director: Node = t.root.get_node("WarDirector")
	director.set_process(false)
	var helper := SuiteCountryWar.new()
	helper._wd = director
	var war: CountryWar = helper._start()
	var us: String = war.world.west_faction
	var them: String = war.world.east_faction
	var from: Vector2i = war.home_of(us)
	var to: Vector2i = helper._free_next_to(war, us)
	helper._hand_over(war, from, us, 20)
	helper._hand_over(war, to, them, 8)
	war.town(to)["guard"] = 2.0
	t.check(FightHandover.setup_for(war, to, us).is_empty() and FightHandover.place_of(war, from, us) == null, "Handover: without a battle there is no fight to join")
	war.attack(us, from, to)
	t.check(FightHandover.place_of(war, from, us) == to and FightHandover.place_of(war, to, them) == to, "Handover: a battle can be joined from either end")
	var setup := FightHandover.setup_for(war, to, us)
	t.check((setup["west"] as Array).size() == war.men_in(from, us) and (setup["east"] as Array).size() == war.men_in(to, them) + 2, "Handover: every man at both bases is in it, townspeople too")
	t.check(setup["seed"] == FightHandover.setup_for(war, to, them)["seed"], "Handover: both sides fight over the same ground")
	var way := HexMath.to_world_2d(from, 1.0) - HexMath.to_world_2d(to, 1.0)
	way = way.normalized()
	var spot := way * 64.0
	var along := way.orthogonal() * 10.0
	var trench: String = war._place("trench", them, to, Vector3(spot.x - along.x, 0, spot.y - along.y), 0.0, Vector3(spot.x + along.x, 0, spot.y + along.y))
	war.builder.structures[trench]["state"] = "built"
	var lines := FightHandover.lines_of(war, to, from)
	t.check(lines.size() == 1 and absf(lines[0]["a"].y - 24.0) < 0.01 and absf(lines[0]["b"].y - 24.0) < 0.01, "Handover: a trench dug 64 m out towards the enemy lies between him and the village")
	t.check(absf(lines[0]["a"].distance_to(lines[0]["b"]) - 20.0) < 0.01, "Handover: and is as long as it was dug")
	war.builder.structures[trench]["state"] = "upgrading"
	t.check(FightHandover.lines_of(war, to, from).size() == 1, "Handover: a trench that is being improved is still there")
	war.builder.structures[trench]["state"] = "ruined"
	var net: Array[Array] = CountryTrenches.plan(way)
	for piece in net:
		var dug: Dictionary = war.builder.structures[war._place("trench", them, to, piece[0], 0.0, piece[1])]
		dug["state"] = "built"
		dug["hp"] = dug["max_hp"]
	var ground := FightGround.new(5, "plains", 0.0, 0.0, FightHandover.lines_of(war, to, from))
	t.check(net.size() > 6 and ground.trenches.size() >= net.size(), "Handover: a whole network comes along")
	t.check(ground.trenches.all(func(leg: Array) -> bool:
		return range(9).all(func(i: int) -> bool:
			var p: Vector2 = (leg[0] as Vector2).lerp(leg[1], i / 8.0)
			var beside: Vector2 = ((leg[1] - leg[0]) as Vector2).orthogonal().normalized() * 6.0
			return ground.height(p.x, p.y) < maxf(ground.height(p.x + beside.x, p.y + beside.y), ground.height(p.x - beside.x, p.y - beside.y)) - 0.6)), "Handover: and a man can go all through it without coming up")
	var men := war.men_in(from, us)
	var ammo := war.items_in(from, "ammo_rifle")
	FightHandover.conclude(war, to, {"winner": "", "fired": {"west": 100, "east": 0}, "lost": {"west": [setup["west"][0], setup["west"][1]], "east": ["guard:0"]}})
	t.check(war.men_in(from, us) == men - 2 and float(war.town(to)["guard"]) == 1.0, "Handover: who falls there is gone from the country")
	t.check(war.items_in(from, "ammo_rifle") == ammo - 100, "Handover: what was fired comes out of the stores")
	t.check(not war.battles.is_empty(), "Handover: a battle the player leaves goes on without him")
	var fled := war.men_in(to, them)
	FightHandover.conclude(war, to, {"winner": "west", "fired": {"west": 0, "east": 0}, "lost": {"west": [], "east": []}})
	t.check(war.town(to)["faction"] == us and war.battles.is_empty() and war.men_in(to, them) == 0, "Handover: a town won there is won in the country (%d got away or were taken)" % fled)
	director.campaign_active = false
	director.country = null
	director.set_process(true)


func _test_screen(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var clock: float = gs.sim_seconds
	var modes: Dictionary = {}
	for name_of in ["SectorSim", "AIDirector", "AudioAcoustics"]:
		modes[name_of] = t.root.get_node(name_of).process_mode
	var menu: MainMenu = load("res://scenes/menu.tscn").instantiate()
	t.root.add_child(menu)
	menu.show_page("soldier")
	t.check(menu._page.get_combined_minimum_size().y <= 644.0, "Soldier: the page before the fight fits a small screen")
	var lists := menu._page.find_children("*", "OptionButton", true, false)
	t.check(lists.size() == MainMenu.FIGHT_CHOICES.size(), "Soldier: there is a list for everything that can be chosen")
	var rows := MainMenu.FIGHT_CHOICES.map(func(r: Array) -> String: return r[0])
	var men_list: OptionButton = lists[rows.find("men")]
	men_list.item_selected.emit(2)
	t.check(MainMenu._wish["men"] == 4, "Soldier: what is picked is what the fight gets")
	menu.free()
	var chosen := {"seed": 3, "side": "west", "attacking": true, "kit": "marksman", "terrain": "forest", "hour": "fog", "works": 0.0, "wreck": 0.8, "men": 1, "enemy": 4}
	var made := FightScreen.invent(chosen)
	t.check(made["terrain"] == "forest" and made["hour"] == "fog" and made["works"] == 0.0 and made["wreck"] == 0.8, "Soldier: the country, the weather and the village are as chosen")
	t.check(made["west"].size() == 1 and made["east"].size() == 4, "Soldier: and so are the numbers")
	t.check(made["wish"]["men"] == 1 and not made["wish"].has("seed"), "Soldier: the next fight keeps the choices, somewhere else")
	var alone := Firefight.new(made)
	var one := alone.take_over("west", alone.ground.middle, "marksman")
	t.check(one.kit == "marksman" and one.gun()["id"] == Rifleman.new(0, "west", "marksman", Vector3.ZERO).gun()["id"], "Soldier: alone, he still has the job and the weapon he picked")
	var open := FightScreen.invent({"seed": 3, "side": "west", "men": 0, "enemy": 0, "works": -1.0, "wreck": -1.0, "terrain": "", "hour": ""})
	t.check(open["west"].size() >= 7 and open["east"].size() >= 7 and open["terrain"] == "plains" and open["works"] >= 0.15, "Soldier: what is left open is left to chance")
	MainMenu._wish = {}
	FightScreen.next = FightScreen.invent({"seed": 12, "side": "east", "attacking": false, "kit": "medic"})
	var screen: FightScreen = load(FightScreen.SCENE).instantiate()
	t.root.add_child(screen)
	t.check(screen.driver.man != null and screen.driver.man.side == "east" and screen.driver.man.kit == "medic", "Soldier: you are one of the men you asked for")
	t.check(gs.time_speed == 1.0, "Soldier: time runs at its own speed there (D4)")
	for i in range(5):
		screen._process(1.0 / 60.0)
	t.check(screen.views.size() == screen.fight.men.size(), "Soldier: everybody there can be seen")
	var was := screen.driver.man
	was.blood = 0.4
	for i in range(4):
		screen._process(1.0)
	t.check(was.dead and screen._prompt.text.contains("[Space]"), "Soldier: when he dies the screen offers another man")
	t.check(screen.views[was.id].limp != null, "Soldier: and his body falls")
	var hurt: Rifleman = screen.fight.fit_men("west")[0]
	hurt.pos = was.pos
	for i in range(300):
		hurt.shoved(hurt.body()[1], Vector3.FORWARD * 2.0, i % 2 == 0)
		screen.fight.hit.emit(hurt, ["head", "torso", "arm", "leg"][i % 4], was.id)
	hurt.wounds.append({"part": "leg", "bleed": 0.02, "dressed": false, "tied": false})
	screen._process(1.0 / 60.0)
	t.check(screen.gore._splats.all(func(d: Decal) -> bool: return d.visible) and screen.gore.get_child_count() == FightGore.SPLATS + FightGore.POOLS + FightGore.STAINS + 1, "Soldier: blood uses the same pieces again, however much is shed")
	screen._become(screen.fight.take_over("east", was.pos))
	t.check(screen.driver.man != was and screen.driver.man.fit() and screen.driver.man.player and not was.player, "Soldier: and you go on as him")
	t.check(not t.root.get_node("WarDirector").is_processing(), "Soldier: the country waits meanwhile")
	for page in ["orders", "pause", "keys"]:
		screen._show(page)
		t.check(screen._middle.visible, "Soldier: the page for %s opens" % page)
		screen._close()
	screen.free()
	FightScreen.next = {}
	t.check(gs.sim_seconds == clock, "Soldier: the campaign's clock is as it was")
	for name_of in modes:
		t.root.get_node(name_of).process_mode = modes[name_of]
