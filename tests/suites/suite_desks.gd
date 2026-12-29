extends RefCounted
## The screens an army is run from (docs/11): every list keeps to nine keys however large it grows, and
## each press does in the war what the line says.

const ALL_KINDS: Array[String] = ["tent", "tent", "tent", "barracks", "barracks", "barracks", "barracks", "hospital", "command", "command", "workshop", "garage", "warehouse", "training", "signals", "watchtower"]

const KIT: Dictionary = {"Machine Gunner": 1, "Medic": 1} # what these tests hand out

var _sim: Node
var _gs: Node

func run(t: SceneTree) -> void:
	_sim = t.root.get_node("SectorSim")
	_gs = t.root.get_node("GameState")
	var brains: Node = t.root.get_node("AIDirector")
	brains.enabled = false
	_test_new_war(t)
	_test_build_on_the_map(t)
	_test_found_at_the_desk(t)
	_test_a_large_army(t)
	_test_any_lorry_and_gun(t)
	_test_camp_is_drawn(t)
	_test_first_steps(t)
	brains.enabled = true
	_sim.theatre = null
	_sim.start_new_sector()

func _open_war(quiet: float = 48.0) -> BaseSim:
	_sim.start_campaign(5, "europe_farmland", {"opening": "outpost", "quiet_hours": quiet})
	_gs.set_mode(_gs.Mode.MAP_TABLE)
	return _sim.base

func _show(t: SceneTree, view: Control) -> Control:
	view.visible = false
	t.root.add_child(view)
	view.visible = true
	return view

func _shut(view: Node) -> void:
	view.get_parent().remove_child(view)
	view.free()

func _press(node: Node, words: String) -> bool:
	for b in node.find_children("*", "Button", true, false):
		if (b.text as String).contains(words) and not b.disabled:
			b.pressed.emit()
			return true
	return false

func _stand(kind: String) -> Dictionary:
	var b: Dictionary = _sim.base.place(kind, _sim.base.free_spot(kind, Vector2(-45, 15)))
	if b.is_empty():
		return b
	b["crates_in"] = b["crates_need"]
	b["built"] = true
	b["progress"] = 1.0
	if Buildings.KINDS[kind].has("store"):
		b["stock"] = Stores.empty()
	return b

func _men(n: int) -> void:
	for i in range(n):
		var man: Dictionary = _sim.base.new_man(SectorLayout.HQ + Vector2(-14.0 - i * 0.5, 12.0))
		_sim.entities[man["id"]] = man

func _test_new_war(t: SceneTree) -> void:
	var menu := _show(t, CampaignMenu.new())
	menu._setup.clear()
	menu._new_page()
	t.check(menu._actions.size() <= 9 and _press(menu, "The front"), "a new war asks how tense the front is")
	t.check(_press(menu._side, "Sleepy") and is_equal_approx(menu._setup["tension"], 6.5), "and takes the answer")
	t.check(_press(menu, "How real it should be") and menu._actions.size() <= 9, "D16: the rules have a sheet of their own")
	t.check(_press(menu, "Permanent") or _press(menu, "The dead") or menu._actions.size() == 6, "docs/09: with the six rules on it")
	_sim.theatre = null
	menu._new_page()
	t.check(_press(menu, "First trip") and menu._actions.size() <= 9, "a new war asks what to bring")
	t.check(_press(menu, "Unload") and _press(menu, "Men") and _press(menu._side, "2 lorries") and Deployment.men(menu._setup["lift"]) == 32, "and the lorries can be loaded anew")
	t.check(_press(menu, "Lorries for the trip") and Deployment.men(menu._setup["lift"]) == 32, "another number of lorries keeps what is loaded")
	menu._setup["lift"] = {}
	menu._new_page()
	t.check(menu.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == CampaignMenu.NOBODY), "a trip without men is allowed, but not by accident")
	menu._setup["lift"] = Deployment.USUAL.duplicate()
	menu._new_page()
	t.check(_press(menu, "Begin the war") and _sim.theatre == null and menu._actions.is_empty(), "a page says that the war is being laid out, and can't be pressed twice")
	menu._begin() # what that page calls once it has been drawn
	t.check(_sim.base.active and _sim.theatre.opening == "outpost", "a new war starts from a camp, not with an army")
	t.check(_sim.base.formations().is_empty() and Formations.waiting(_sim.entities).size() == Deployment.men(Deployment.USUAL), "and with no unit formed for you")
	_shut(menu)
	t.auto_accept_quit = true
	t.paused = false

func _click(view: Control, at: Vector2) -> void:
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = view._to_px(at)
		view._on_map_input(ev)

func _test_build_on_the_map(t: SceneTree) -> void:
	var base := _open_war()
	var view := _show(t, MapTableView.new())
	t.check(_press(view, "Build") and view._page == "build", "the map table opens the building list")
	t.check(view._actions.size() <= 9, "D16: it fits nine keys")
	for g in Buildings.GROUPS:
		view._turn_to(g[0])
		t.check(view._actions.size() <= 9 and view._actions.size() >= 2, "D16: so does \"%s\"" % g[1])
	view._turn_to(Buildings.GROUPS[0][0])
	var had := base.buildings.size()
	t.check(_press(view, Buildings.KINDS["tent"]["label"]), "tents can be picked")
	var spot := base.free_spot("tent", Vector2(-45, 15))
	_click(view, spot)
	t.check(base.buildings.size() == had + 1 and base.sites().size() == 1, "a click on the map marks the site out")
	t.check((base.sites()[0]["pos"] as Vector2).distance_to(spot) < 1.0, "where the click was")
	t.check(view._zoom > 3.0, "the map opens close in while a site is chosen")
	view._choose(MapTableView.Tool.CAMP)
	_click(view, SectorLayout.HQ)
	t.check(base.buildings.size() == had + 1 and not view._note.is_empty(), "a bad spot is refused with a reason")
	view._turn_to("projects")
	t.check(_press(view, "Tents") and view._page == "project", "the site is on the list of works")
	t.check(_press(view, "Call it off") and base.sites().is_empty(), "and can be called off")
	view._tool = MapTableView.Tool.HOLD
	view._turn_to("")
	t.check(is_equal_approx(view._zoom, 1.0), "the whole sector is back for orders")
	var under: Vector2 = view._to_world(Vector2(200, 120))
	view._zoom_to(3.0, Vector2(200, 120))
	t.check(view._to_world(Vector2(200, 120)).distance_to(under) < 0.1, "zooming keeps the place under the pointer")
	view._zoom_to(0.5, Vector2(20, 12))
	t.check(is_equal_approx(view._zoom, 1.0) and view._corner == Vector2.ZERO, "and stops at the whole sheet")
	_shut(view)

func _test_found_at_the_desk(t: SceneTree) -> void:
	var base := _open_war()
	_men(8)
	var before := base.line_squads().size()
	var desk := _show(t, PersonnelDeskView.new())
	desk._turn_to(PersonnelDeskView.ARMY)
	t.check(desk._actions.size() <= 9 and _press(desk, "Form a new"), "the personnel desk can form units")
	t.check(desk._actions.size() <= 9, "D16: on nine keys")
	t.check(_press(desk, Formations.BRANCHES["line"]["label"]) and desk._actions.size() <= 9, "D16: the sheet for one of them too")
	for _i in range(6):
		_press(desk, "One more")
	_press(desk, "Machine gun")
	t.check(_press(desk, "Form it") and base.line_squads().size() == before + 1, "a unit is formed from the men in camp")
	var made := base.line_squads()[-1]
	t.check(_sim.get_squad_members(made).size() == 7 and Formations.kit_of(_sim.squads[made]).get("Machine Gunner", 0) == 1, "of as many men as were asked for, with what they were given (%d, %s)" % [_sim.get_squad_members(made).size(), _sim.squads[made]])
	desk._put_away()
	desk._open({"army": made})
	t.check(_press(desk, "Keep it at 7: one more") and Formations.full_strength(_sim.squads[made]) == 8, "its strength can be changed")
	t.check(_press(desk, "What they carry") and _press(desk, "Issue a medical bag") and _sim.get_squad_members(made).any(func(m: Dictionary) -> bool: return m["role"] == "Medic"), "and so can what it carries")
	_shut(desk)

func _test_a_large_army(t: SceneTree) -> void:
	var base := _open_war()
	for kind in ALL_KINDS:
		_stand(kind)
	_men(90)
	var formed := 0
	for i in range(12):
		for branch in ["line", "engineers", "medical", "supply"]:
			formed += int(not base.found(branch, 5).is_empty())
	t.check(base.line_squads().size() >= 6 and formed >= 7, "beds and command posts allow a large army (%d squads in the line, %d units formed)" % [base.line_squads().size(), formed])
	for i in range(4):
		base.set_platoon(base.line_squads()[i], 1 + i / 2)
	var map := _show(t, MapTableView.new())
	t.check(map._actions.size() <= 9, "D16: the order sheet stays on nine keys with a large army")
	map._turn_to("squads")
	t.check(map._actions.size() <= 9 and _press(map, "First Platoon") or _press(map, "1st Platoon"), "D16: so does the list of squads, and a platoon can be picked")
	map._choose(MapTableView.Tool.HOLD)
	map._give(Vector2(250.0, 0.0))
	_sim._tick_pending_orders(_sim.comms_latency_sec() + 0.1)
	var sent := 0
	for id in base.platoon(1):
		sent += int((_sim.squads[id]["target"] as Vector2).distance_to(Vector2(250.0, 0.0)) < 60.0)
	t.check(sent == base.platoon(1).size() and sent == 2, "one order moves the whole platoon")
	for page in ["projects", "build"]:
		map._turn_to(page)
		t.check(map._actions.size() <= 9, "D16: \"%s\" stays on nine keys" % page)
	map._page = ""
	map._show_theatre = true
	map._rebuild()
	t.check(map._actions.size() <= 9, "D16: and the theatre map")
	_shut(map)
	var desk := _show(t, PersonnelDeskView.new())
	desk._turn_to(PersonnelDeskView.ARMY)
	for item in desk._items():
		desk._open(item)
		t.check(desk._actions.size() <= 9, "D16: the army's sheet for %s stays on nine keys (%d)" % [desk._title(item), desk._actions.size()])
	_shut(desk)
	for id in base.line_squads().slice(0, 3):
		_sim.post_support_request(id, "fire", Vector2(450.0, -100.0), "Pinned down.")
	var radio := _show(t, RadioDeskView.new())
	radio._rebuild()
	t.check(radio._actions.size() <= 9, "D16: the radio desk stays on nine keys")
	_shut(radio)

func _test_any_lorry_and_gun(t: SceneTree) -> void:
	var base := _open_war()
	_stand("garage")
	_stand("gun_position")
	for kind in Stores.KINDS:
		_gs.backline[kind] = 40
	base.found("supply", 2)
	base.order_lorry()
	base.order_gun()
	var trucks := base.lorries()
	t.check(trucks.size() == 2 and trucks[1]["id"] != "logi_truck_1", "a second lorry can be ordered")
	if trucks.size() < 2:
		return
	var id: String = trucks[1]["id"]
	t.check(_sim.swap_to_entity(id), "D3: and taken over")
	var from: Vector3 = _sim.get_entity(id)["pos"]
	var first: Vector3 = _sim.get_entity("logi_truck_1")["pos"]
	for i in range(20):
		_sim.drive_truck(1.0, 0.0, 0.1, id)
	t.check((_sim.get_entity(id)["pos"] as Vector3).distance_to(from) > 0.5 and _sim.get_entity("logi_truck_1")["pos"] == first, "D3: it is the one that drives, and the first one stays")
	_sim.swap_to_entity("hq_commander")

func _test_camp_is_drawn(t: SceneTree) -> void:
	var base := _open_war()
	var view := BaseView.new()
	t.root.add_child(view)
	var b: Dictionary = base.place("barracks", base.free_spot("barracks", Vector2(-45, 15)))
	var sizes: Array[int] = []
	for step in [0.0, 0.5, 1.0]:
		b["progress"] = step
		b["built"] = step >= 1.0
		b["crates_in"] = b["crates_need"] if step >= 1.0 else 2
		base.building_changed.emit(b["id"])
		sizes.append(view._nodes[b["id"]].mesh.get_faces().size())
	t.check(sizes[0] > 0 and sizes[1] > sizes[0] and sizes[2] > sizes[1], "a building is seen going up piece by piece (%s)" % [sizes])
	base.remove(b["id"])
	t.check(not view._nodes.has(b["id"]), "and is gone when it is taken down")
	for kind in Buildings.KINDS:
		if not Buildings.is_line(kind):
			t.check(BaseView.parts_of(kind, MeshKit.new(), RandomNumberGenerator.new()).size() >= 4, "%s has parts to put up" % kind)
	var men := SoldiersView.new()
	t.root.add_child(men)
	_open_war()
	t.check(_sim.base != base and view._nodes.size() == _sim.base.buildings.size() and view._nodes.size() > 0, "a new war has a new camp, drawn from the start")
	var unseen: Array = _sim.entities.values().filter(func(e: Dictionary) -> bool: return e["kind"] == "infantry" and not men._views.has(e["id"]))
	t.check(unseen.is_empty(), "every man of the first crews can be seen (%d cannot)" % unseen.size())
	_sim.base.receive(3, SectorLayout.TRUCK_YARD)
	t.check(_sim.entities.values().all(func(e: Dictionary) -> bool: return e["kind"] != "infantry" or men._views.has(e["id"])), "and so can recruits as they get off the lorry")
	_shut(men)
	_shut(view)

func _test_first_steps(t: SceneTree) -> void:
	_open_war()
	var guide := Orientation.new()
	t.check(not guide._is_done("form") and not guide._is_done("camp") and not guide._is_done("grow"), "the first steps ask for a unit, beds and recruits")
	_stand("tent")
	_sim.base.receive(3, SectorLayout.TRUCK_YARD)
	_sim.base.found("line", 6, KIT)
	t.check(guide._is_done("form") and guide._is_done("camp") and guide._is_done("grow"), "and see that they were done")
	guide.free()
