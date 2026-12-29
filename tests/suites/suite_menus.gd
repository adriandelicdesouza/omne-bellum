extends RefCounted
## Pages of the map table, the logistics board and the campaign folder in every era (D2, D12, D16).

const ERAS: Array[String] = ["ww2_western_front", "cold_war_proxy", "afghanistan_modern", "ukraine_modern"]

var _sim: Node
var _era: Node
var _gs: Node

func run(t: SceneTree) -> void:
	_sim = t.root.get_node("SectorSim")
	_era = t.root.get_node("EraLoader")
	_gs = t.root.get_node("GameState")
	_test_map_table(t)
	_test_vehicle_report(t)
	_test_logistics(t)
	_test_era_page(t)
	_test_long_lists(t)
	_test_picture_detail(t)
	_test_begin(t)
	_era.use(ERAS[0])
	_sim.reset_vertical_slice_state()

func _start(era: String) -> void:
	_era.use(era)
	_sim.start_campaign(7, "europe_farmland")
	_gs.sim_seconds = 13.0 * 3600.0 # dry, by WeatherModel's rhythm

func _open(t: SceneTree, view: Control) -> Control:
	view.visible = false
	t.root.add_child(view)
	view.visible = true
	return view

func _shut(view: Control) -> void:
	view.get_parent().remove_child(view)
	view.free()

func _texts(node: Node) -> String:
	var out := ""
	for c in node.find_children("*", "", true, false):
		if c is Button or c is Label:
			out += c.text + "\n"
	return out

## Presses the pick-list line that contains these words. False when there is none, or it is greyed out.
func _press(node: Node, words: String) -> bool:
	for b in node.find_children("*", "Button", true, false):
		if (b.text as String).contains(words) and not b.disabled:
			b.pressed.emit()
			return true
	return false

func _test_map_table(t: SceneTree) -> void:
	for era in ERAS:
		_start(era)
		var view := _open(t, MapTableView.new())
		var flies: bool = not _era.air("recon").is_empty()
		t.check(view._actions.size() <= 9, "D16: the order sheet fits nine keys in %s" % era)
		t.check(_texts(view).contains("Guns and aircraft") == flies, "D8: only eras with aircraft list them (%s)" % era)
		if flies:
			_press(view, "Guns and aircraft")
			t.check(view._actions.size() <= 9, "D16: so do the guns and aircraft in %s" % era)
			t.check(_press(view, "watch a place"), "D8: the watcher can be sent in %s" % era)
			view._give(Vector2(400.0, 60.0))
			t.check(_sim.air.spot["friendly"] == Vector2(400.0, 60.0), "D11: and goes where the click was")
			_press(view, "search by itself")
			t.check(_sim.air.spot["friendly"] == Vector2.INF, "and can be let go again")
		if not _era.air("strike").is_empty():
			t.check(_press(view, "Strike at will") and not _sim.air.at_will["friendly"], "D11: strike crews can be told to wait for orders")
			_gs.forward["heavy"] = 5
			_sim.air._wait["strike:friendly"] = 0.0
			view._rebuild()
			t.check(_press(view, "hit a place"), "D11: a strike can be ordered")
			view._give(Vector2(500.0, 20.0))
			t.check(not _sim.air.flight("strike", "friendly").is_empty(), "D11: the click launches it")
		_shut(view)

func _test_vehicle_report(t: SceneTree) -> void:
	_start(ERAS[1])
	_sim.step_simulation(1.0)
	_sim.squad_reports.clear()
	_sim._pending_reports.clear()
	_sim.armor.report()
	var sent_from: Vector3 = _sim.armor.vehicle_of("friendly")["pos"]
	t.check(not _sim.squad_reports.has("armor_friendly"), "D12: headquarters does not know at once where its vehicle is")
	_sim._tick_pending_reports(_sim.comms_latency_sec() + 0.1)
	t.check(_sim.squad_reports["armor_friendly"]["pos"] == Vector2(sent_from.x, sent_from.z), "D12: the crew's report arrives after the comms delay")
	_start(ERAS[0])
	_sim._pending_reports.clear()
	_sim.armor.report()
	t.check(_sim._pending_reports.is_empty(), "D8: a side without a vehicle reports none")

func _test_logistics(t: SceneTree) -> void:
	for era in ERAS:
		_start(era)
		var view := _open(t, LogisticsBoardView.new())
		var mined: bool = not _era.road_bombs().is_empty()
		t.check(view._actions.size() <= 9, "D16: the logistics board fits nine keys in %s" % era)
		t.check(_press(view, "Sweep the road") == mined, "D8: only a mined road can be swept (%s)" % era)
		t.check(_sim.bombs.road_closed() == mined, "D11: and the sweep closes it")
		_shut(view)

func _menu(t: SceneTree) -> Control:
	_era.use(ERAS[0])
	var menu := _open(t, CampaignMenu.new())
	menu._setup.clear()
	menu._new_page()
	return menu

func _done(t: SceneTree, menu: Control) -> void:
	_shut(menu)
	t.auto_accept_quit = true
	t.paused = false

func _test_era_page(t: SceneTree) -> void:
	var menu := _menu(t)
	t.check(menu._actions.size() <= 9 and menu._setup["biome"] == "europe_farmland", "D16: a new campaign starts in 1944 farmland and fits nine keys")
	menu._era_page()
	t.check(menu._actions.size() <= 9 and _press(menu._side, "Mix in parts"), "D16: the era sheet fits nine keys and leads to mixing")
	t.check(menu._actions.size() == _era.PARTS.size() + 1, "docs/07: every part has a line")
	menu._part_page("air")
	_press(menu._side, _era.pack(ERAS[3])["display_name"])
	t.check(menu._setup["swaps"] == {"air": ERAS[3]}, "docs/07: aircraft can be taken from another era")
	menu._part_page("air")
	_press(menu._side, _era.pack(ERAS[0])["display_name"])
	t.check(menu._setup["swaps"].is_empty(), "docs/07: and given back")
	menu._era_page()
	_press(menu._side, _era.pack(ERAS[3])["display_name"])
	t.check(menu._setup["biome"] == _era.pack(ERAS[3])["home_biome"], "choosing an era suggests its own country")
	menu._setup["own_biome"] = true
	menu._setup["biome"] = "urban_ruins"
	menu._era_page()
	_press(menu._side, _era.pack(ERAS[1])["display_name"])
	t.check(menu._setup["biome"] == "urban_ruins", "but never overrides one the player picked")
	for part in _era.PARTS:
		for era in ERAS:
			t.check(_era.part_line(era, part).length() > 4, "every part of %s is described (%s)" % [era, part])
	t.check(_era.choices().map(func(c: Array) -> String: return c[0]) == ERAS, "eras are listed in order of time")
	var ways := {}
	for era in ERAS:
		ways[_era.part_line(era, "tactics")] = true
	t.check(ways.size() >= 3, "D8: the tactics lines tell the eras apart")
	_done(t, menu)

func _test_long_lists(t: SceneTree) -> void:
	t.check(PaperKit.pick(1, "x", func() -> void: pass).action_mode == BaseButton.ACTION_MODE_BUTTON_PRESS, "a choice counts on the press, so a sheet rewritten in mid-click can't lose it")
	var menu := _menu(t)
	var rows: Array = range(12).map(func(i: int) -> Array: return [i, "Era number %d" % i, ""])
	var got: Array = []
	menu._choices("Era", "", rows, 0, func(v: int) -> void: got.append(v), 8)
	t.check(menu._actions.size() == 8 and _texts(menu._side).contains("Era number 6") and not _texts(menu._side).contains("Era number 7"), "D16: twelve eras show seven at a time and a way on")
	menu._actions[7].call()
	t.check(_texts(menu._side).contains("Era number 11") and not _texts(menu._side).contains("Era number 6"), "D16: the next sheet has the rest")
	menu._actions[4].call()
	t.check(got == [11], "D16: the number keys follow the sheet that is showing")
	_done(t, menu)

func _test_picture_detail(t: SceneTree) -> void:
	var kept: float = UserSettings.values["detail"]
	t.check(PictureDetail.for_adapter(RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU) == PictureDetail.Level.MEDIUM and PictureDetail.for_adapter(RenderingDevice.DEVICE_TYPE_DISCRETE_GPU) == PictureDetail.Level.HIGH, "built-in graphics start on a lighter picture than a graphics card")
	t.check(PictureDetail.for_adapter(RenderingDevice.DEVICE_TYPE_OTHER, "Qualcomm(R) Adreno(TM) X1-85 GPU") == PictureDetail.Level.MEDIUM and PictureDetail.for_adapter(RenderingDevice.DEVICE_TYPE_DISCRETE_GPU, "NVIDIA GeForce RTX 3060") == PictureDetail.Level.HIGH, "also when only its name gives it away")
	UserSettings.values["detail"] = float(PictureDetail.Level.LOW)
	PictureDetail.apply(t.root)
	t.check(t.root.msaa_3d == Viewport.MSAA_DISABLED and t.root.scaling_3d_scale < 1.0, "a picked level reaches the picture")
	UserSettings.values["detail"] = float(PictureDetail.Level.HIGH)
	PictureDetail.apply(t.root)
	t.check(t.root.msaa_3d == Viewport.MSAA_4X and is_equal_approx(t.root.scaling_3d_scale, 1.0), "and can be raised again")
	UserSettings.values["detail"] = kept
	var menu := _menu(t)
	menu._settings_page()
	t.check(menu._actions.size() <= 9 and _texts(menu._box).contains("Picture detail"), "D16: the settings fit nine keys")
	var went: Array = []
	menu._say_wait("The lorries are on the road", func() -> void: went.append(1))
	t.check(went.is_empty() and menu._actions.is_empty() and _texts(menu._box).contains("The lorries are on the road"), "the wait is announced before the work starts, and can't be started twice")
	_done(t, menu)

func _test_begin(t: SceneTree) -> void:
	var menu := _menu(t)
	menu._setup["era"] = ERAS[0]
	menu._setup["swaps"] = {"air": ERAS[3], "radios": ERAS[2]}
	_sim.theatre = null # nothing to autosave over
	menu._begin()
	t.check(_era.active_era["display_name"].ends_with("mixed") and not _era.air("strike").is_empty(), "docs/07: the war begins with the mixed pack")
	t.check(_era.weapon_for("friendly", "Rifleman") == "bolt_rifle" and _era.desk_name() == _era.pack(ERAS[2])["comms"]["desk_name"], "docs/07: 1944 rifles, another era's radios")
	_done(t, menu)
