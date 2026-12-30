class_name SuiteCountryScreens
extends RefCounted
## The menu, the country seen from above, and the windows on it: what they show and what they pass on.

const TEST_DIR: String = "user://test_country_screens"

var _wd: Node


func run(t: SceneTree) -> void:
	_wd = t.root.get_node("WarDirector")
	_wd.set_process(false)
	var old_dir: String = _wd.save_dir
	_wd.save_dir = TEST_DIR
	var modes: Array = [t.root.get_node("SectorSim").process_mode, t.root.get_node("AIDirector").process_mode]
	var gs: Node = t.root.get_node("GameState")
	var old_mode: Variant = gs.get("current_mode")
	_test_menu(t)
	_test_day_turns_at_midnight(t)
	_test_country_view(t)
	_test_screen(t)
	for f in DirAccess.get_files_at(TEST_DIR):
		DirAccess.remove_absolute(TEST_DIR + "/" + f)
	DirAccess.remove_absolute(TEST_DIR)
	t.root.get_node("SectorSim").process_mode = modes[0]
	t.root.get_node("AIDirector").process_mode = modes[1]
	if old_mode != null:
		gs.set("current_mode", old_mode)
	_wd.save_dir = old_dir
	_wd.campaign_active = false
	_wd.country = null
	_wd.set_process(true)


func _start() -> CountryWar:
	_wd.start_new_campaign({"seed": 31, "radius": 2, "campaign_name": "Test war"})
	return _wd.country


func _words(page: Node) -> Array:
	return page.find_children("*", "Button", true, false).map(func(b: Node) -> String: return b.text)


func _test_menu(t: SceneTree) -> void:
	t.check(ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/menu.tscn", "Menu: the game opens on it")
	var menu: MainMenu = load("res://scenes/menu.tscn").instantiate()
	t.root.add_child(menu)
	var load_button: Button = menu._page.find_children("*", "Button", true, false).filter(func(b: Node) -> bool: return b.text == "Load")[0]
	t.check(load_button.disabled and not load_button.tooltip_text.is_empty(), "Menu: Load is off and says why when there are no saves")
	_start()
	t.check(_wd.save_campaign("one"), "Menu: a war can be saved")
	menu.show_page("home")
	t.check(_words(menu._page)[0] == "Go on with Test war, day 1", "Menu: the last war can be gone on with")
	menu.show_page("load")
	t.check(_words(menu._page).size() == 3, "Menu: the save is listed, with a way to delete it and a way back")
	for page in ["settings", "credits"]:
		menu.show_page(page)
		t.check(_words(menu._page).has("Back"), "Menu: %s has a way back" % page)
	menu.show_page("setup")
	t.check(not menu._panel.visible and menu._setup.visible, "Menu: a new campaign is set up on its own page")
	menu._setup.back_requested.emit()
	t.check(menu._panel.visible and menu._where == "home", "Menu: and going back leads home")
	menu.free()


func _test_day_turns_at_midnight(t: SceneTree) -> void:
	_start()
	_wd.sim_clock_sec = 16.4 * _wd.REAL_SEC_PER_GAME_HOUR # 07:30 and 16.4 hours is 23:54
	t.check(_wd.campaign_day() == 1, "Clock: it is still day 1 just before midnight")
	_wd.sim_clock_sec = 16.6 * _wd.REAL_SEC_PER_GAME_HOUR
	t.check(_wd.campaign_day() == 2, "Clock: day 2 starts at midnight")


func _test_country_view(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	var view := ContinentView.new()
	t.root.add_child(view)
	view.build(war, "west")
	var c: Vector3 = view.centre_of(home)
	t.check(view.hex_at(c) == home, "View: the middle of a base is in its own hexagon")
	var hit: Vector3 = view.pick(c + Vector3(0.0, 200.0, 60.0), Vector3(0.0, -200.0, -60.0).normalized())
	t.check(hit.distance_to(c) < 1.5, "View: a ray finds the ground it points at")
	t.check(view._known_nodes.is_empty(), "View: no enemy base is drawn before anyone has seen one")
	war.tech["west"].learn_all()
	war.place("west", home, "mg_garrison", Vector3(60.0, 0.0, 20.0), 0.0)
	var s: Dictionary = war.buildings(home, "mg_garrison", false)[0]
	t.check(view.base_metres(view.structure_pos(s), home).distance_to(Vector3(60.0, 0.0, 20.0)) < 0.01, "View: a building is drawn where it was put")
	view.free()


func _test_screen(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	var screen: WarWorld = load("res://scenes/war_world.tscn").instantiate()
	t.root.add_child(screen)
	var gs: Node = t.root.get_node("GameState")
	gs.set_time_speed(4.0)
	t.check(is_equal_approx(gs.time_speed, 4.0), "Screen: time may run faster here, as at the map table")
	gs.set_time_speed(1.0)

	screen.window.open(home)
	screen.window.refresh()
	t.check(screen.window.visible and not war.stock(home) == null, "Screen: a click opens the window of a base")
	var pressed: Callable = func(words: String) -> void:
		for b in screen.window.find_children("*", "Button", true, false):
			if b.text == words:
				b.pressed.emit()
				return
	pressed.call("Defences")
	t.check(screen.window.page == "Defences", "Screen: a base has pages")
	pressed.call("Technology")
	t.check(screen.tech.visible and not screen.window.visible, "Screen: the home town opens the technology tree")
	screen.tech.press("posts")
	t.check(war.tech["west"].queue == (["wire", "posts"] as Array[String]), "Screen: clicking a step lists it with what it needs")
	screen.tech.press("wire")
	t.check(war.tech["west"].queue.is_empty(), "Screen: clicking it again takes it off")
	screen._on_escape()
	t.check(not screen.tech.visible, "Screen: Escape closes the tree")
	screen.set_detail(PictureDetail.LOOKS[PictureDetail.Level.LOW])
	t.check(not screen._env.ssao_enabled and screen.view._land[0].cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Screen: low picture detail leaves out what costs most")
	screen.set_detail(PictureDetail.LOOKS[PictureDetail.Level.HIGH])
	t.check(screen.view._plants[0].multimesh.visible_instance_count == -1, "Screen: high detail shows every tree")
	screen.start_placing(home, "trench")
	t.check(screen._placing == "trench" and not screen.window.visible, "Screen: picking something hands it to the pointer")
	screen.stop_placing()
	t.check(screen._placing.is_empty(), "Screen: and it can be put away")
	var drag := InputEventMouseButton.new()
	drag.button_index = MOUSE_BUTTON_RIGHT
	drag.pressed = true
	screen._unhandled_input(drag)
	var turn: float = screen._turn
	var tilt: float = screen._tilt
	var move := InputEventMouseMotion.new()
	move.relative = Vector2(100.0, -40.0)
	screen._unhandled_input(move)
	t.check(not is_equal_approx(screen._turn, turn) and screen._tilt < tilt, "Screen: the right mouse button turns and tilts the view")
	screen.free()
