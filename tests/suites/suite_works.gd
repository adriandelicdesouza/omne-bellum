extends RefCounted
## The full set of fieldworks (D17, docs/04): price, protection, hindrance, wear, collapse and repair.

var _sim: Node

func run(t: SceneTree) -> void:
	_sim = t.root.get_node("SectorSim")
	_sim.theatre = null
	SectorLayout.use(SectorLayout.NORMANDY)
	_test_prices(t)
	_test_protection(t)
	_test_hindrance(t)
	_test_wear(t)
	_test_building(t)
	_test_old_trench(t)
	_sim.reset_vertical_slice_state()

func _built(kind: String, a: Vector2, b: Vector2) -> Dictionary:
	var bp: Dictionary = _sim.place_work(kind, a, b)
	bp["progress"] = 1.0
	bp["excavated"] = true
	bp["crates_owed"] = 0
	return bp

func _test_prices(t: SceneTree) -> void:
	# metres / metres per crate, rounded up: 36/12, 24/8, 48/15, 4/4, 5/1, 24/12
	for row in [["trench", 36.0, 3], ["sandbags", 24.0, 3], ["wire", 48.0, 4], ["pit", 4.0, 1], ["bunker", 5.0, 5], ["netting", 24.0, 2]]:
		t.check(Fieldworks.crates_for(row[0], row[1]) == row[2], "docs/04: %.0f m of %s takes %d crates" % [row[1], row[0], row[2]])
	_sim.reset_vertical_slice_state()
	t.check(_sim.place_work("wire", Vector2(300, 20), Vector2(303, 20)).is_empty(), "docs/04: a 3 m wire belt is refused")
	var long: Dictionary = _sim.place_work("sandbags", Vector2(300, 20), Vector2(400, 20))
	t.check(is_equal_approx(long["length_m"], 24.0), "docs/04: a sandbag wall stops at 24 m")
	var house: Vector2 = SectorLayout.BUILDINGS[0]["c"]
	t.check(_sim.place_work("sandbags", house - Vector2(0, 10), house + Vector2(0, 10)).is_empty(), "docs/04: nothing is built through a house")
	var pit: Dictionary = _sim.place_work("pit", Vector2(300, 60), Vector2(300, 60))
	t.check(is_equal_approx(pit["length_m"], 4.0) and Vector2(pit["center"].x, pit["center"].z).distance_to(Vector2(300, 60)) < 0.01, "docs/04: a click is enough to place a pit")
	t.check(Fieldworks.ORDER.size() == Fieldworks.KINDS.size() and Fieldworks.ORDER.size() + 1 <= 9, "D16: every work fits on the number keys")

func _test_protection(t: SceneTree) -> void:
	_sim.reset_vertical_slice_state()
	var wall := _built("sandbags", Vector2(300, 10), Vector2(300, 30))
	# 0.72 behind it, nothing in front of it
	t.check(is_equal_approx(Fieldworks.cover(wall, Vector2(299, 20), Vector2.RIGHT), 0.72), "docs/04: a sandbag wall covers the man behind it")
	t.check(Fieldworks.cover(wall, Vector2(301, 20), Vector2.RIGHT) == 0.0, "docs/04: and not the man in front of it")
	var bunker := _built("bunker", Vector2(320, 60), Vector2(320, 60))
	t.check(is_equal_approx(_sim.terrain.overhead_at(Vector2(320, 60)), 0.95), "docs/04: a bunker roof keeps off 95% of splinters")
	t.check(_sim.terrain.overhead_at(Vector2(326, 60)) == 0.0, "docs/04: only for the men inside")
	bunker["integrity"] = 0.5
	t.check(is_equal_approx(_sim.terrain.overhead_at(Vector2(320, 60)), 0.475), "docs/04: a battered roof keeps off half as much")
	var h: float = _sim.terrain.height_at(299.9, 20.0)
	t.check(_sim.terrain.sandbags_stop(Vector3(300.0, h + 0.6, 20.0), h), "docs/04: sandbags stop a low round")
	t.check(not _sim.terrain.sandbags_stop(Vector3(300.0, h + 1.5, 20.0), h), "docs/04: and let one pass overhead")
	t.check(_sim.place_work("netting", Vector2(340, 10), Vector2(340, 30)).is_empty(), "D8: the 1944 pack has no overhead netting")
	EraLoader.use("ukraine_modern")
	_built("netting", Vector2(340, 10), Vector2(340, 30))
	t.check(_sim.terrain.netted(Vector2(341, 20)) and not _sim.terrain.netted(Vector2(345, 20)), "docs/04: netting hides what is under it")
	EraLoader.use("ww2_western_front")

func _test_hindrance(t: SceneTree) -> void:
	_sim.reset_vertical_slice_state()
	var spot := Vector2(300, 20)
	var open: float = _sim.terrain.speed_at(spot)
	_built("wire", Vector2(300, 5), Vector2(300, 35))
	t.check(is_equal_approx(_sim.terrain.speed_at(spot), Fieldworks.WIRE_SPEED) and open > 0.9, "docs/04: wire holds a man to a fifth of his pace")
	t.check(is_equal_approx(_sim.terrain.speed_at(Vector2(303, 20)), open), "docs/04: beside the belt he moves freely")

func _test_wear(t: SceneTree) -> void:
	t.check(is_equal_approx(Fieldworks.shell_wear("trench", 0.0, 1.0), 0.35) and Fieldworks.shell_wear("trench", 4.5, 1.0) == 0.0, "docs/04: a direct hit costs a trench a third, a near miss nothing")
	_sim.reset_vertical_slice_state()
	var bunker := _built("bunker", Vector2(300, 60), Vector2(300, 60))
	var man: Dictionary = _sim.get_squad_members("alpha")[1]
	man["pos"] = _sim.infantry.ground_pos(Vector2(300, 60))
	man["health"] = 100.0
	var fell := [""]
	_sim.soldier_down.connect(func(id: String, _dead: bool) -> void: fell[0] = id)
	for i in range(3): # 0.40 a hit: 0.6, 0.2, then it comes down
		_sim._wear_works(Vector2(300, 60), 1.0)
		if i == 1:
			t.check(is_equal_approx(bunker["integrity"], 0.2) and man["health"] == 100.0, "docs/04: two hits and the bunker still stands")
	t.check(not bool(bunker["excavated"]) and is_equal_approx(bunker["progress"], 0.3) and int(bunker["collapses"]) == 1, "docs/04: the third brings it in, leaving the hole")
	t.check(float(man["health"]) <= 40.0, "docs/04: and buries the man inside (%.0f)" % man["health"])
	t.check(int(bunker["crates_owed"]) == 3, "docs/04: rebuilding costs half the timber") # ceil(5 * 0.5)
	_sim.reset_vertical_slice_state()
	var trench := _built("trench", Vector2(300, 10), Vector2(300, 30))
	trench["integrity"] = 0.4
	for i in range(2):
		_sim.get_squad_members("alpha")[i]["pos"] = _sim.infantry.ground_pos(Vector2(300, 18 + i))
		_sim.get_squad_members("alpha")[i]["moving"] = false
	var had := int(t.root.get_node("GameState").forward["construction"])
	_sim._repair_works()
	t.check(is_equal_approx(trench["integrity"], 0.9) and int(t.root.get_node("GameState").forward["construction"]) == had - 1, "docs/04: two men and a crate mend half of it")
	_sim._repair_works()
	t.check(int(t.root.get_node("GameState").forward["construction"]) == had - 1, "docs/04: a sound trench uses up nothing")

func _test_building(t: SceneTree) -> void:
	# A sandbag wall is 0.45 of the work of the same length of trench, so it rises 1/0.45 as fast
	var share: Array[float] = []
	for kind in ["trench", "sandbags"]:
		_sim.reset_vertical_slice_state()
		var bp: Dictionary = _sim.place_work(kind, Vector2(300, 10), Vector2(300, 30))
		for m in _sim.get_squad_members("alpha"):
			m["pos"] = _sim.infantry.ground_pos(Vector2(300, 20))
			m["order"] = "EXCAVATE"
			m["moving"] = false
			m["fatigue"] = 0.1
		_sim._tick_trench_excavation(4.0)
		share.append(float(bp["progress"]))
	t.check(share[0] > 0.0 and absf(share[1] / share[0] - 1.0 / 0.45) < 0.01, "docs/04: sandbags go up %.2f times as fast as a trench" % (share[1] / share[0]))
	for m in _sim.get_squad_members("alpha"):
		m["fatigue"] = 0.7 # 1 - 0.6 * 0.5 = 0.7 of a fresh man's work
	var bp: Dictionary = _sim.trenches.values()[0]
	bp["progress"] = 0.0
	_sim._tick_trench_excavation(4.0)
	t.check(absf(float(bp["progress"]) / share[1] - 0.7) < 0.01, "docs/04: tired men dig slower (%.2f)" % (float(bp["progress"]) / share[1]))

func _test_old_trench(t: SceneTree) -> void:
	var old := {"id": "trench_1", "a": Vector2.ZERO, "b": Vector2(10, 0), "progress": 1.0, "excavated": true}
	t.check(Fieldworks.kind_of(old) == "trench" and Fieldworks.integrity(old) == 1.0, "D20: a trench from an older save is a sound trench")
	t.check(is_equal_approx(Fieldworks.cover(old, Vector2(5, 0), Vector2.RIGHT), 0.85), "D20: and covers as it did")
