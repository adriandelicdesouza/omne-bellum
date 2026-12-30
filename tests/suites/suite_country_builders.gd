class_name SuiteCountryBuilders
extends RefCounted
## The people seen building on the country map are the crew the war has at work, where it is at work.

var _wd: Node
var _view: ContinentView


func run(t: SceneTree) -> void:
	_wd = t.root.get_node("WarDirector")
	_wd.set_process(false)
	_wd.start_new_campaign({"seed": 7, "radius": 3})
	var war: CountryWar = _wd.country
	var home: Vector2i = war.home_of("west")
	_view = ContinentView.new()
	t.root.add_child(_view)
	_view.set_process(false)
	_view.build(war, "west")
	var crews: CountryCrews = _view.crews
	_test_worksite(t, war, home)
	crews.look()
	crews.step(0.1)
	var s: Dictionary = war.worksite(home)
	t.check(crews.count_at(home)[0] >= CountryCrews.OWN_PEOPLE, "Builders: people come out when there is something to build")
	t.check(_far(crews, home, s) > 3.0, "Builders: they come from the base, not out of the air")
	_go(crews, 40.0)
	t.check(_far(crews, home, s) < 6.0 and crews.count_at(home)[1] == crews.count_at(home)[0], "Builders: they reach the place and all of them work")
	var before: Array = _places(crews, home)
	crews.step(0.0)
	t.check(_places(crews, home) == before, "Builders: nobody moves while the game is paused")
	_test_waiting(t, war, home, crews)
	_test_done(t, war, home, crews)
	t.check(crews.count_at(war.home_of("east"))[0] == 0, "Builders: the enemy's crews are not shown")
	_view.free()
	_wd.campaign_active = false
	_wd.country = null
	_wd.set_process(true)


func _test_worksite(t: SceneTree, war: CountryWar, home: Vector2i) -> void:
	t.check(war.worksite(home).is_empty(), "Builders: with nothing to build there is no worksite")
	war.place_line("west", home, "trench", TrenchShapes.lay("zigzag", Vector2(80, -40), Vector2(80, 40), Vector2.RIGHT))
	var ids: Array = war.buildings(home, "trench", false).map(func(s: Dictionary) -> String: return s["id"])
	var done: Array = []
	for _i in range(400):
		var s: Dictionary = war.worksite(home)
		if s.is_empty():
			break
		if not done.has(s["id"]):
			done.append(s["id"])
		war._tick_building(2.0)
	t.check(done == ids and ids.size() > 6, "Builders: a trench is dug from one end to the other")
	war.place("west", home, "sandbag_wall", Vector3(-90, 0, 10), 0.0, Vector3(-90, 0, 30))
	t.check(war.worksite(home)["def_id"] == "sandbag_wall", "Builders: then comes what was marked out next")


func _test_waiting(t: SceneTree, war: CountryWar, home: Vector2i, crews: CountryCrews) -> void:
	var s: Dictionary = war.worksite(home)
	t.check(not war.lacks_materials(home, s), "Builders: there are materials to begin with")
	var had: int = war.stock(home).get_material("bmats")
	war.stock(home).take_material("bmats", had)
	t.check(war.lacks_materials(home, s), "Builders: the work stops without them")
	crews.look()
	_go(crews, 30.0)
	t.check(crews.count_at(home)[0] > 0 and crews.count_at(home)[1] == 0, "Builders: then they stand and wait")
	war.stock(home).add_material("bmats", had)
	crews.look()
	_go(crews, 5.0)
	t.check(crews.count_at(home)[1] > 0, "Builders: and go on when they come")


func _test_done(t: SceneTree, war: CountryWar, home: Vector2i, crews: CountryCrews) -> void:
	for _i in range(200):
		war._tick_building(2.0)
	t.check(war.worksite(home).is_empty(), "Builders: the wall gets finished")
	crews.look()
	_go(crews, 60.0)
	t.check(crews.count_at(home)[0] == 0, "Builders: and everyone goes home")
	var wall: Dictionary = war.buildings(home, "sandbag_wall")[0]
	wall["hp"] = float(wall["max_hp"]) * 0.4
	t.check(war.worksite(home).get("id", "") == wall["id"], "Builders: what is shot up gets mended")


func _go(crews: CountryCrews, seconds: float) -> void:
	for _i in range(int(seconds * 10.0)):
		crews.step(0.1)


func _places(crews: CountryCrews, home: Vector2i) -> Array:
	return crews._crews[home]["people"].map(func(p: Dictionary) -> Vector2: return p["at"])


## How far the nearest of them is from the place, in model units.
func _far(crews: CountryCrews, _home: Vector2i, s: Dictionary) -> float:
	var at: Vector3 = _view.structure_pos(s)
	var near: float = INF
	for p in _places(crews, _home):
		near = minf(near, p.distance_to(Vector2(at.x, at.z)))
	return near
