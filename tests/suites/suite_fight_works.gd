class_name SuiteFightWorks
extends RefCounted
## Dugouts and unfinished works as a soldier meets them.

const DUGOUT: Dictionary = {"kind": "dugout", "a": Vector2(20, 18), "b": Vector2(20, 19)}
const TRENCH: Dictionary = {"kind": "trench", "a": Vector2(8, 22), "b": Vector2(34, 22)}


func run(t: SceneTree) -> void:
	_test_dugout(t)
	_test_every_way(t)
	_test_reserves(t)
	_test_digging(t)
	_test_handover(t)


func _ground(lines: Array, seed_value: int = 77) -> FightGround:
	return FightGround.new(seed_value, "plains", 0.0, 0.0, lines)


func _test_dugout(t: SceneTree) -> void:
	var g := _ground([DUGOUT, TRENCH])
	t.check(g.works_here.dugouts.size() == 1, "Dugout: it is there")
	var d: Dictionary = g.works_here.dugouts[0]
	var inside := g.on(d["at"])
	t.check(g.fits(inside, 1.78), "Dugout: a man can stand in it")
	t.check(not g.works_here.dugout_at(inside).is_empty() and g.works_here.dugout_at(inside + Vector3(8, 2, 0)).is_empty(), "Dugout: it is known who is inside")
	var chest := inside + Vector3(0.0, 1.0, 0.0)
	var met := 0
	var way: Vector2 = d["way"]
	var from_field := 0
	for i in range(24): # from the field all round, but for the side the door looks to
		if Vector2(cos(i * TAU / 24.0), sin(i * TAU / 24.0)).dot(way) > 0.8:
			continue
		from_field += 1
		var from := chest + Vector3(cos(i * TAU / 24.0) * 30.0, 6.0 + i % 3 * 8.0, sin(i * TAU / 24.0) * 30.0)
		met += 0 if g.trace(from, chest).is_empty() else 1
	t.check(met == from_field and met > 16, "Dugout: nothing from the sides or behind reaches a man in it (%d of %d)" % [met, from_field])
	t.check(not g.trace(chest + Vector3.UP * 30.0, chest).is_empty(), "Dugout: nor from above")
	var out := g.on(FightWorks.place(d, 0.0, 3.4))
	t.check(g.trace(chest, out + Vector3(0.0, 1.0, 0.0)).is_empty(), "Dugout: the door is open, so a grenade or a bullet comes in there")


## A man walks in from the trench and out again, whichever way the dugout lies.
func _test_every_way(t: SceneTree) -> void:
	var went := 0
	var flat := 0
	for i in range(12):
		var way := Vector2.from_angle(i * TAU / 12.0 + 0.1)
		var at := Vector2(24, 30)
		var middle := at + way * 3.0
		var g := _ground([{"kind": "trench", "a": middle - way.orthogonal() * 12.0, "b": middle + way.orthogonal() * 12.0}, {"kind": "dugout", "a": at, "b": at + way}], 100 + i)
		if g.works_here.dugouts.is_empty():
			continue
		var d: Dictionary = g.works_here.dugouts[0]
		var room := g.on(d["at"])
		var up := g.on(FightWorks.place(d, 0.0, 25.0))
		went += 1 if _walk(g, up, room) and _walk(g, room, up) else 0
		var level := true
		for x in [-1.1, 0.0, 1.1]:
			for y in [-1.4, 0.0, 1.4]:
				var p := FightWorks.place(d, x, y)
				level = level and absf(g.height(p.x, p.y) - float(d["floor"])) < 0.12
		flat += 1 if level else 0
	t.check(went == 12, "Dugout: a man finds his way in and out, whichever way it lies (%d of 12)" % went)
	t.check(flat == 12, "Dugout: its floor is level (%d of 12)" % flat)


func _walk(g: FightGround, from: Vector3, to: Vector3) -> bool:
	var m := Rifleman.new(1, "west", "rifleman", from, 3)
	var path := g.way(from, to)
	for _i in range(60 * 60):
		var here := Vector2(m.pos.x, m.pos.z)
		while not path.is_empty() and here.distance_to(path[0]) < 0.5:
			path.remove_at(0)
		if path.is_empty():
			return m.pos.distance_to(to) < 1.0
		m.go = (path[0] - here).normalized()
		m.step(1.0 / 60.0, g)
	return false


func _men(n: int, mark: String) -> Array:
	return range(n).map(func(i: int) -> String: return mark + str(i))


func _test_reserves(t: SceneTree) -> void:
	var f := Firefight.new({"seed": 77, "terrain": "plains", "works": 0.0, "lines": [DUGOUT, TRENCH], "attackers": "west", "at_once": 4, "west": _men(4, "w"), "east": _men(20, "e")})
	var d: Dictionary = f.ground.works_here.dugouts[0]
	var m := f._bring("east", false)
	t.check(f.ground.works_here.dugout_at(m.pos) == d, "Reserves: the garrison's come out of the dugout")
	f.men[0].pos = f.ground.on(FightWorks.place(d, 0.0, 5.0))
	t.check(f.ground.works_here.dugout_at(f._bring("east", false).pos).is_empty(), "Reserves: but not under the eyes of an enemy at its door")
	f.men[0].pos = f.ground.on(Vector2(0, 150))
	for _i in range(FightWorks.HOLDS - 1):
		f._bring("east", false)
	t.check(f.ground.works_here.dugout_at(f._bring("east", false).pos).is_empty(), "Reserves: and no more than it holds")


func _test_digging(t: SceneTree) -> void:
	var site := TRENCH.duplicate()
	site.merge({"done": 0.5, "at_work": true})
	var g := _ground([site])
	var whole := _ground([TRENCH])
	t.check(g.height(12, 22) > whole.height(12, 22) + 0.3 and g.height(12, 22) < _ground([]).height(12, 22) - 0.3, "Digging: a trench half dug is half as deep")
	t.check(g.works_here.spots.size() >= 3 and g.works_here.spots.size() <= FightWorks.BUSY_MOST, "Digging: there is room for a few men")
	var f := Firefight.new({"seed": 77, "terrain": "plains", "works": 0.0, "lines": [site], "attackers": "west", "west": _men(10, "w"), "east": _men(12, "e")})
	var minds := FightMind.new(f, 5)
	for m in f.men: # nobody comes yet
		if m.side == "west":
			m.pos = f.ground.on(Vector2(170, 170))
	var run_for := func(seconds: float, west: bool) -> void:
		for _i in range(int(seconds / Firefight.STEP)):
			minds.step(Firefight.STEP)
			if not west:
				for m in f.men:
					if m.side == "west":
						m.go = Vector2.ZERO
						m.trigger = false
			f.step(Firefight.STEP)
	t.check(f.crew.size() >= 3 and f.crew.size() <= 6, "Digging: the fight finds some of them at work")
	run_for.call(20.0, false)
	var busy := f.men.filter(func(m: Rifleman) -> bool: return m.digging)
	t.check(busy.size() >= 2 and busy.size() < 12, "Digging: some of the garrison dig while it is quiet (%d of 12)" % busy.size())
	t.check(busy.all(func(m: Rifleman) -> bool: return m.side == "east" and m.go == Vector2.ZERO), "Digging: the defenders, at their places")
	t.check(f.worked > 5.0, "Digging: their work is counted")
	var foe: Rifleman = f.men.filter(func(m: Rifleman) -> bool: return m.side == "west")[0]
	var tell := func(far: float) -> void:
		for m in f.men:
			if m.side == "east":
				minds.mind_of(m).seen[foe.id] = {"pos": m.pos + Vector3(0.0, 0.0, far), "time": f.time + 20.0}
	tell.call(120.0)
	run_for.call(2.0, false)
	t.check(f.men.any(func(m: Rifleman) -> bool: return m.digging), "Digging: they go on while the enemy is far off")
	tell.call(50.0)
	run_for.call(2.0, false)
	t.check(not f.men.any(func(m: Rifleman) -> bool: return m.digging), "Digging: they drop the spades when he comes near")
	tell.call(120.0)
	run_for.call(2.0, false)
	t.check(not f.men.any(func(m: Rifleman) -> bool: return m.digging), "Digging: and do not pick them up again while he is about")
	for m in f.men:
		m.digging = m.side == "east"
	t.check(not f.take_over("east", Vector3.ZERO).digging, "Digging: the player's man has his hands free")


func _test_handover(t: SceneTree) -> void:
	var wd: Node = t.root.get_node("WarDirector")
	wd.set_process(false)
	var helper := SuiteCountryWar.new()
	helper._wd = wd
	var war: CountryWar = helper._start()
	var us: String = war.world.west_faction
	var them: String = war.world.east_faction
	var from: Vector2i = war.home_of(us)
	var to: Vector2i = helper._free_next_to(war, us)
	helper._hand_over(war, from, us, 20)
	helper._hand_over(war, to, them, 8)
	war.attack(us, from, to)
	war.stock(to).add_material("bmats", 500)
	var a: String = war._place("trench", them, to, Vector3(-30, 0, 40), 0.0, Vector3(-20, 0, 40))
	var b: String = war._place("dugout", them, to, Vector3(-60, 0, 20), 0.0)
	var c: String = war._place("dugout", them, to, Vector3(60, 0, 20), 0.0)
	war.builder.structures[c]["state"] = "built"
	var setup := FightHandover.setup_for(war, to, us)
	var by_id: Dictionary = {}
	for w in setup["lines"]:
		by_id[w["id"]] = w
	t.check(by_id[c]["kind"] == "dugout" and not by_id[c].has("done"), "Handover: a dugout comes along")
	t.check(by_id[a].has("done") and by_id[b].has("done"), "Handover: so does what is not finished")
	t.check(by_id[a]["at_work"] and not by_id[b]["at_work"], "Handover: men work on what the base's crew was at")
	var had := war.stock(to).get_material("bmats")
	FightHandover.conclude(war, to, {"winner": "", "fired": {"west": 0, "east": 0}, "lost": {"west": [], "east": []}, "worked": 100.0})
	t.check(float(war.builder.structures[a]["build_progress"]) > 0.0, "Handover: what they dug in the fight is dug in the country")
	t.check(war.stock(to).get_material("bmats") <= had, "Handover: and paid for")
	war.stock(to).take_material("bmats", war.stock(to).get_material("bmats"))
	war.builder.structures[a]["state"] = "built" # digging a trench takes only spades, a dugout takes timber
	war.builder.structures[a]["hp"] = war.builder.structures[a]["max_hp"]
	t.check(war.worksite(to)["id"] == b, "Handover: the dugout is next")
	t.check(not FightHandover.sites_of(war, to, from).any(func(w: Dictionary) -> bool: return w["at_work"]), "Handover: without materials nobody works")
	wd.campaign_active = false
	wd.country = null
	wd.set_process(true)
