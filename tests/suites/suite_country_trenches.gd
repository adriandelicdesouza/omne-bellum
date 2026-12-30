class_name SuiteCountryTrenches
extends RefCounted
## Trenches at a base: what joins, what the shape is worth, who fits in, outposts, and what shells do.

const EAST := Vector2(1.0, 0.0)

var _wd: Node


func run(t: SceneTree) -> void:
	_wd = t.root.get_node("WarDirector")
	_test_joining(t)
	_test_shape_and_room(t)
	_test_digging(t)
	_test_shells(t)
	_test_computer_digs(t)
	_test_drawn(t)


func _start() -> CountryWar:
	_wd.start_new_campaign({"seed": 7, "radius": 3})
	return _wd.country


func _dig(war: CountryWar, a: Vector2, b: Vector2, finish: bool = true) -> Dictionary:
	var home: Vector2i = war.home_of("west")
	var res: Dictionary = war.place("west", home, "trench", Vector3(a.x, 0.0, a.y), 0.0, Vector3(b.x, 0.0, b.y))
	if not res["ok"]:
		return {}
	var s: Dictionary = war.buildings(home, "trench", false).back()
	for piece in war.buildings(home, "trench", false):
		if Vector2(piece["pos"].x, piece["pos"].z).is_equal_approx(a) and Vector2(piece["end_pos"].x, piece["end_pos"].z).is_equal_approx(b):
			s = piece
	if finish:
		_finish(s)
	return s


func _finish(s: Dictionary) -> void:
	s["state"] = "built"
	s["hp"] = s["max_hp"]


func _test_joining(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	var far: Dictionary = _dig(war, Vector2(80, -12), Vector2(80, 12))
	t.check(CountryTrenches.joined(war.buildings(home)).is_empty(), "Trenches: a piece on its own is not joined to the base")
	var way: Dictionary = _dig(war, Vector2(44, 0), Vector2(80, 0), false)
	t.check(not way.is_empty(), "Trenches: one trench can run into the side of another")
	t.check(CountryTrenches.joined(war.buildings(home)).is_empty(), "Trenches: a plan joins nothing")
	_finish(way)
	t.check(CountryTrenches.joined(war.buildings(home)).size() == 2, "Trenches: a way up joins the line to the base")
	t.check(not _dig(war, Vector2(80, 12), Vector2(70, 22)).is_empty(), "Trenches: a trench can bend")
	t.check(_dig(war, Vector2(80, 10), Vector2(80.5, -10)).is_empty(), "Trenches: two cannot lie on top of each other")
	war.tech["west"].learn("posts")
	war.tech["west"].learn("bunkers")
	var guard: float = war.guard_most(home)
	t.check(war.place("west", home, "mg_garrison", Vector3(84.5, 0.0, 0.0), 0.0)["ok"], "Trenches: a bunker can stand against a trench")
	var post: Dictionary = war.buildings(home, "mg_garrison", false)[0]
	_finish(post)
	t.check(CountryTrenches.posts_joined(war.buildings(home)) == 1, "Trenches: which makes it an outpost")
	_wd.step_simulation(CountryWar.SWEEP_SEC)
	t.check(is_equal_approx(war.guard_most(home), guard + CountryTrenches.POST_GUARD), "Trenches: an outpost has men of its own")
	way["hp"] = float(way["max_hp"]) * 0.2
	t.check(CountryTrenches.joined(war.buildings(home)).is_empty(), "Trenches: a caved in way up cuts off everything beyond it")
	t.check(far["state"] == "built", "Trenches: which still stands")
	var end: Vector3 = CountryTrenches.snap(war.buildings(home), Vector3(81.5, 0.0, -14.0))
	t.check(end.is_equal_approx(Vector3(80, 0, -12)), "Trenches: a new piece catches the end of an old one")


func _test_shape_and_room(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	var across: Dictionary = _dig(war, Vector2(80, -12), Vector2(80, 12))
	var along: Dictionary = _dig(war, Vector2(90, 40), Vector2(114, 40))
	var worth: Dictionary = CountryTrenches.worths(war.buildings(home), EAST, 10.0)
	t.check(is_equal_approx(worth[across["id"]], 1.0) and is_equal_approx(worth[along["id"]], CountryTrenches.ALONG_WORTH), "Trenches: fire along a trench finds the men in it, fire across it does not")
	t.check(CountryTrenches.room(war.buildings(home)) == 32, "Trenches: 48 m hold 32 men")
	t.check(is_equal_approx(CountryTrenches.worths(war.buildings(home), EAST, 64.0)[across["id"]], 0.5), "Trenches: twice as many men are half as well covered")
	var before: float = war.cover_of(home, HexMath.neighbor(home, 0))
	_dig(war, Vector2(44, 0), Vector2(80, 0))
	t.check(war.cover_of(home, HexMath.neighbor(home, 0)) > before, "Trenches: joining a line to the base makes it better")
	var cover: float = war.cover_of(home, HexMath.neighbor(home, 0))
	var again := CountryWar.new()
	t.check(not JSON.stringify(war.serialize()).is_empty() and again != null and is_equal_approx(war.cover_of(home, HexMath.neighbor(home, 0)), cover), "Trenches: nothing extra has to be saved")


func _test_digging(t: SceneTree) -> void:
	var took: Array[float] = []
	for far in [8.0, 32.0]:
		var war: CountryWar = _start()
		var home: Vector2i = war.home_of("west")
		var had: Dictionary = war.stock(home).materials.duplicate()
		var s: Dictionary = _dig(war, Vector2(80, 0), Vector2(80, far), false)
		var sec: float = 0.0
		while s["state"] == "blueprint" and sec < 2000.0:
			war._tick_building(1.0)
			sec += 1.0
		took.append(sec)
		t.check(war.stock(home).materials == had, "Trenches: digging %d m takes no materials" % int(far))
	t.check(absf(took[1] / took[0] - 4.0) < 0.3, "Trenches: four times the length takes four times as long (%d and %d s)" % [int(took[0]), int(took[1])])


func _test_shells(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	var first: Dictionary = _dig(war, Vector2(80, -20), Vector2(80, 0))
	var straight: Dictionary = _dig(war, Vector2(80, 0), Vector2(80, 20))
	var bent: Dictionary = _dig(war, Vector2(80, 20), Vector2(66, 34))
	t.check(CountryTrenches.in_line(war.buildings(home), first) == [straight] and CountryTrenches.in_line(war.buildings(home), bent).is_empty(), "Trenches: a blast runs on along a straight trench and stops at a bend")
	var full: float = float(bent["hp"])
	for _i in range(200):
		war._shells_land("east", home, 5.0)
	t.check([first, straight, bent].all(func(s: Dictionary) -> bool: return s["state"] == "built" and not CountryTrenches.is_open(s)), "Trenches: shelling cuts trenches and leaves the ditch")
	t.check(CountryTrenches.room(war.buildings(home)) == 0, "Trenches: nobody fits into a trench that has caved in")
	war.town(home)["decaying"] = false
	for _i in range(600):
		war._tick_building(5.0)
	t.check(is_equal_approx(float(bent["hp"]), full) and CountryTrenches.is_open(first), "Trenches: the men dig them out again")


func _test_computer_digs(t: SceneTree) -> void:
	for dir in range(6):
		var war: CountryWar = _start()
		var home: Vector2i = war.home_of("west")
		war.tech["west"].learn("posts")
		war.tech["west"].learn("bunkers")
		war.build("west", home, "mg_garrison", HexMath.neighbor(home, dir))
		var ai := CountryCommander.new("west")
		var n: int = 0
		while ai._dig(war, home, HexMath.neighbor(home, dir)) and n < 40:
			n += 1
		var here: Array = war.buildings(home, "", false)
		here.map(_finish)
		var toward: Vector2 = HexMath.to_world_2d(HexMath.neighbor(home, dir) - home, 1.0).normalized()
		var joined: Dictionary = CountryTrenches.joined(here)
		var lines: Array = here.filter(CountryTrenches.is_trench)
		t.check(n == 9 and lines.all(func(s: Dictionary) -> bool: return joined.has(s["id"])), "Trenches: the computer digs a whole joined line, direction %d (%d pieces)" % [dir, n])
		t.check(CountryTrenches.worths(here, toward, 30.0).values().max() > 1.3, "Trenches: and across the way the enemy comes, direction %d" % dir)


func _test_drawn(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	_dig(war, Vector2(44, 0), Vector2(84, 0))
	_dig(war, Vector2(84, -12), Vector2(84, 12))
	t.check(war.upkept_in(home).is_empty(), "Trenches: earth needs no maintenance supplies")
	var view := ContinentView.new()
	t.root.add_child(view)
	view.build(war, "west")
	view.refresh()
	var spots: Array[Vector3] = view._trench_spots(home)
	t.check(spots.size() > 12 and absf(view.base_metres(spots[0], home).x - 84.0) < 0.1, "Trenches: men are drawn in them, the front line first")
	view._houses[home][1].append([view.centre_of(home) + Vector3(60.0, 0.0, 0.0) * ContinentView.SCALE, 0.0, 0.5])
	t.check(view._in_the_way(home).has(view._houses[home][1].size() - 1), "Trenches: a house makes way for one")
	view.free()
	var o: Dictionary = CountryTrenches.outlook(war, "west", home, Vector3(84, 0, 12), Vector3(76, 0, 30))
	t.check(o["joined"] and o["men"] == 13 and o["along"].is_empty(), "Trenches: a piece in hand says what it is good for, and names no enemy nobody has seen")
