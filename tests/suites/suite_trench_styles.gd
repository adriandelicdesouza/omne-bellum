class_name SuiteTrenchStyles
extends RefCounted
## Every shape a trench can be drawn in, every kind that can be dug, and taking them back.

const EAST := Vector2(1.0, 0.0)
const TEST_DIR: String = "user://test_trench_styles"

var _wd: Node


func run(t: SceneTree) -> void:
	_wd = t.root.get_node("WarDirector")
	_wd.set_process(false)
	_test_shapes(t)
	_test_all_can_be_dug(t)
	_test_kinds(t)
	_test_facing(t)
	_test_undo_and_strength(t)
	_test_screen(t)
	_wd.campaign_active = false
	_wd.country = null
	_wd.set_process(true)


func _start() -> CountryWar:
	_wd.start_new_campaign({"seed": 7, "radius": 3})
	return _wd.country


func _finish(war: CountryWar, ids: Array) -> void:
	for id in ids:
		var s: Dictionary = war.builder.structures[id]
		s["state"] = "built"
		s["hp"] = s["max_hp"]


func _line(war: CountryWar, def_id: String, a: Vector2, b: Vector2, yaw: float = 0.0) -> Array:
	var ids: Array = war.place_line("west", war.home_of("west"), def_id, PackedVector2Array([a, b]), yaw)["ids"]
	_finish(war, ids)
	return ids


func _test_shapes(t: SceneTree) -> void:
	for shape in TrenchShapes.SHAPES:
		if shape in ["drawn", "ring"]:
			continue
		for far in [6.0, 20.0, 47.0, 100.0]:
			var a := Vector2(80, -far * 0.5)
			var b := Vector2(80, far * 0.5)
			var line: PackedVector2Array = TrenchShapes.lay(shape, a, b, EAST)
			var short: float = INF
			var long: float = 0.0
			for i in range(line.size() - 1):
				short = minf(short, line[i].distance_to(line[i + 1]))
				long = maxf(long, line[i].distance_to(line[i + 1]))
			t.check(line[0] == a and line[line.size() - 1].is_equal_approx(b) and short >= BaseBuilder.MIN_LINEAR_LENGTH_M and long <= TrenchShapes.PIECE_MAX + 0.01, "Shapes: %s runs end to end over %d m in pieces that can be dug (%.1f to %.1f)" % [shape, int(far), short, long])
			t.check(shape == "straight" or far < 10.0 or line.size() > 2, "Shapes: %s bends over %d m" % [shape, int(far)])
	var zig: PackedVector2Array = TrenchShapes.lay("zigzag", Vector2(80, -24), Vector2(80, 24), EAST)
	t.check(Array(zig).all(func(p: Vector2) -> bool: return p.x >= 79.99) and Array(zig).any(func(p: Vector2) -> bool: return p.x > 84.0), "Shapes: it bulges to the side it faces")
	var ring: PackedVector2Array = TrenchShapes.lay("ring", Vector2(100, 0), Vector2(110, 0))
	t.check(ring[0].is_equal_approx(ring[ring.size() - 1]) and ring.size() == 9, "Shapes: a ring closes")
	var path := PackedVector2Array()
	for i in range(200):
		path.append(Vector2(80.0 + 8.0 * sin(i * 0.05) + 0.2 * sin(i * 1.7), -40.0 + i * 0.4))
	var hand: PackedVector2Array = TrenchShapes.by_hand(path)
	var off: float = 0.0
	for p in path:
		var near: float = INF
		for i in range(hand.size() - 1):
			near = minf(near, p.distance_to(Geometry2D.get_closest_point_to_segment(p, hand[i], hand[i + 1])))
		off = maxf(off, near)
	t.check(hand.size() < 20 and off < 2.5, "Shapes: a line drawn by hand is followed (%d corners, %.1f m off at most)" % [hand.size(), off])
	t.check(TrenchShapes.by_hand(PackedVector2Array([Vector2.ZERO])).size() < 2, "Shapes: a click is not a line")


func _test_all_can_be_dug(t: SceneTree) -> void:
	for shape in TrenchShapes.SHAPES:
		var war: CountryWar = _start()
		var home: Vector2i = war.home_of("west")
		var line: PackedVector2Array = TrenchShapes.lay(shape, Vector2(100, -48), Vector2(100, 48), EAST)
		if shape == "ring":
			line = TrenchShapes.lay(shape, Vector2(110, 0), Vector2(130, 0))
		elif shape == "drawn":
			line = TrenchShapes.by_hand(PackedVector2Array([Vector2(90, -40), Vector2(100, -20), Vector2(92, 0), Vector2(104, 12), Vector2(104, 40)]))
		for def_id in CountryTrenches.LINES:
			var res: Dictionary = war.place_line("west", home, def_id, line)
			t.check(res["ids"].size() == line.size() - 1, "Styles: every piece of %s finds room as %s (%d of %d)" % [shape, def_id, res["ids"].size(), line.size() - 1])
			war.take_back("west", home, res["ids"])
	for def_id in CountryTrenches.LINES:
		var war: CountryWar = _start()
		var ids: Array = _line(war, "trench", Vector2(80, -20), Vector2(80, 20))
		ids.append_array(_line(war, def_id, Vector2(44, 0), Vector2(80, 0)))
		t.check(CountryTrenches.joined(war.buildings(war.home_of("west"))).size() == ids.size() and ids.size() > 1, "Styles: %s joins a line to the base" % def_id)


func _test_kinds(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	var fire: Array = _line(war, "trench", Vector2(80, -12), Vector2(80, 12))
	var room: int = CountryTrenches.room(war.buildings(home))
	var spot: Array = CountryTrenches.dugout_spot(war.buildings(home), Vector3(82, 0, 3))
	t.check(spot[0].x < 77.5 and is_equal_approx(sin(spot[1]), 1.0), "Styles: a dugout goes into the back wall and opens to the trench")
	t.check(war.place("west", home, "dugout", spot[0], spot[1])["ok"], "Styles: and has room there")
	t.check(war.place("west", home, "rifle_pit", Vector3(100, 0, 20), 0.0)["ok"], "Styles: a pit can be dug on its own")
	t.check(is_zero_approx(CountryTrenches.shelter(war.buildings(home), 20.0)), "Styles: an unfinished dugout shelters nobody")
	_finish(war, war.buildings(home, "", false).map(func(s: Dictionary) -> String: return s["id"]))
	t.check(is_equal_approx(CountryTrenches.shelter(war.buildings(home), 20.0), 0.5), "Styles: a finished one takes ten men")
	t.check(CountryTrenches.room(war.buildings(home)) == room + CountryTrenches.PIT_MEN, "Styles: a pit has room for three")
	t.check(is_zero_approx(CountryTrenches.sapped(war.buildings(home), EAST)), "Styles: without a sap an attack crosses open ground")
	var sap: Array = _line(war, "sap", Vector2(80, 0), Vector2(125, 0))
	t.check(is_zero_approx(CountryTrenches.sapped(war.buildings(home), EAST)), "Styles: a sap that is not joined to the base helps nobody")
	_line(war, "trench_connector", Vector2(44, 0), Vector2(80, 0))
	var near: float = CountryTrenches.sapped(war.buildings(home), EAST)
	_line(war, "sap", Vector2(125, 0), Vector2(170, 0))
	t.check(near > 0.0 and CountryTrenches.sapped(war.buildings(home), EAST) > near, "Styles: joined, it does, and more the further it goes")
	t.check(is_zero_approx(CountryTrenches.sapped(war.buildings(home), -EAST)), "Styles: only the way it points")
	t.check(not sap.is_empty() and not fire.is_empty(), "Styles: both were dug")


func _test_facing(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	var all_round: String = _line(war, "trench", Vector2(80, -12), Vector2(80, 12))[0]
	var east: String = _line(war, "trench", Vector2(100, -12), Vector2(100, 12), PI / 2.0)[0]
	var here: Array = war.buildings(home)
	var from_east: Dictionary = CountryTrenches.worths(here, EAST, 1.0)
	var from_west: Dictionary = CountryTrenches.worths(here, -EAST, 1.0)
	t.check(is_equal_approx(from_east[all_round], from_west[all_round]), "Facing: a trench that faces every side is as good both ways")
	t.check(from_east[east] > from_east[all_round] and from_west[east] < from_west[all_round], "Facing: one that faces the enemy is better there and worse from behind")
	t.check(CountryTrenches.front(war.builder.structures[east]).is_equal_approx(EAST), "Facing: its parapet is on that side")


func _test_undo_and_strength(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	var before: Dictionary = war.stock(home).materials.duplicate()
	t.check(war.place("west", home, "dugout", Vector3(100, 0, 0), 0.0)["ok"], "Undo: a dugout is marked out")
	for _i in range(5):
		war._tick_building(2.0)
	var id: String = war.buildings(home, "dugout", false)[0]["id"]
	t.check(war.stock(home).materials != before and war.take_back("west", home, [id]) == 1, "Undo: it can be taken back when work has begun")
	t.check(war.stock(home).materials == before, "Undo: and the materials come back")
	t.check(war.take_back("east", home, war.buildings(home).map(func(s: Dictionary) -> String: return s["id"])) == 0 and war.take_back("west", home, [war.core_of(home)["id"]]) == 0, "Undo: neither the enemy nor anyone else takes the town hall down")
	var one: float = float(war.builder.structures[_line(war, "trench", Vector2(120, 40), Vector2(120, 60))[0]]["max_hp"])
	var many: Array = war.place_line("west", home, "trench", TrenchShapes.lay("zigzag", Vector2(90, -60), Vector2(90, 36), EAST))["ids"]
	_finish(war, many)
	war.builder.recompute_networks()
	t.check(many.size() > 10 and is_equal_approx(float(war.builder.structures[many[5]]["max_hp"]), one), "Styles: a trench is not weaker for having many bends")
	t.check(war.works_in(home) <= 8, "Styles: its bends do not use up the defences a base can look after (%d)" % war.works_in(home))
	var data: Variant = JSON.parse_string(JSON.stringify(war.builder.serialize()))
	var again := BaseBuilder.new()
	again.link_trenches = false
	again.deserialize(data)
	t.check(CountryTrenches.joined(again.structures.values()) == CountryTrenches.joined(war.builder.structures.values()) and again.structures.size() == war.builder.structures.size(), "Styles: a save brings all of it back")


func _mouse(screen: WarWorld, at: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = at
	screen._unhandled_input(e)


func _test_screen(t: SceneTree) -> void:
	var old_dir: String = _wd.save_dir
	_wd.save_dir = TEST_DIR
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	var screen: WarWorld = load("res://scenes/war_world.tscn").instantiate()
	t.root.add_child(screen)
	screen._focus = screen.view.centre_of(home)
	screen._zoom = 40.0
	screen._place_camera()
	var on_screen: Callable = func(x: float, z: float) -> Vector2:
		var c: Vector3 = screen.view.centre_of(home) + Vector3(x, 0.0, z) * ContinentView.SCALE
		c.y = screen.view.ground(c.x, c.z)
		return screen.camera.unproject_position(c)
	screen.start_placing(home, "trench")
	t.check(screen.bar.visible and screen.bar.is_line(), "Drawing: the strip opens with a trench")
	for shape in ["zigzag", "ring"]:
		screen.bar.shape = shape
		screen._line_from = null
		var had: int = war.buildings(home, "", false).size()
		for at in [on_screen.call(70, -30), on_screen.call(70, 0)]:
			_mouse(screen, at, true)
			_mouse(screen, at, false)
		t.check(war.buildings(home, "", false).size() > had + 2, "Drawing: two clicks lay a %s" % shape)
		screen._line_from = null
		screen._undo()
		t.check(war.buildings(home, "", false).size() == had, "Drawing: undo takes the whole %s back" % shape)
	screen.bar.shape = "drawn"
	var had: int = war.buildings(home, "", false).size()
	_mouse(screen, on_screen.call(60, -40), true)
	for i in range(30):
		var m := InputEventMouseMotion.new()
		m.position = on_screen.call(60.0 + 10.0 * sin(i * 0.2), -40.0 + i * 2.5)
		screen._unhandled_input(m)
	_mouse(screen, on_screen.call(60, 36), false)
	t.check(war.buildings(home, "", false).size() > had + 2, "Drawing: holding the button draws a line by hand")
	t.check(int(screen.view.unbuilt.get(home, 0)) == war.buildings(home, "", false).size() - war.buildings(home).size(), "Highlight: what is not built yet is counted")
	var plan: Dictionary = war.buildings(home, "trench", false)[0]
	t.check(screen.view._base_nodes[plan["id"]][1].get_child_count() == 2, "Highlight: and glows where it will stand")
	_finish(war, [plan["id"]])
	screen.view.refresh()
	t.check(screen.view._base_nodes[plan["id"]][1].get_child_count() == 0, "Highlight: until it is finished")
	screen.stop_placing()
	t.check(not screen.bar.visible, "Drawing: the strip goes away again")
	screen.free()
	_wd.save_dir = old_dir
