class_name SuiteCampaignMenus
extends RefCounted
## What is clicked in a menu stays in the menu. Clicks go in through the viewport, the way the mouse sends them.

const TEST_DIR: String = "user://test_campaign_menus"

var _wd: Node
var _t: SceneTree
var _screen: WarWorld


func run(t: SceneTree) -> void:
	_t = t
	_wd = t.root.get_node("WarDirector")
	_wd.set_process(false)
	var old_dir: String = _wd.save_dir
	var old_size: Vector2i = t.root.size
	_wd.save_dir = TEST_DIR
	t.root.size = Vector2i(1600, 900)
	_wd.start_new_campaign({"seed": 7, "radius": 3})
	_screen = load("res://scenes/war_world.tscn").instantiate()
	t.root.add_child(_screen)
	_screen._zoom = 40.0
	_screen._zoom_to = 40.0
	_screen._place_camera()
	_test_window(t)
	_test_catalogue(t)
	_test_wheel_and_drag(t)
	_test_tech(t)
	_screen.free()
	t.root.size = old_size
	_wd.save_dir = old_dir
	_wd.campaign_active = false
	_wd.country = null
	_wd.set_process(true)


func _home() -> Vector2i:
	return _wd.country.home_of("west")


func _open(page: String) -> void:
	_screen.stop_placing()
	_screen.tech.visible = false
	_screen._anchor = _screen.view.centre_of(_home())
	_screen.window.page = page
	_screen.window.open(_home())
	_settle()


## Windows lay themselves out once a frame. A test has no frames, so this does it now.
func _settle() -> void:
	for panel in [_screen.window, _screen.tech, _screen.bar]:
		for _i in range(5):
			panel.reset_size()
			for c in [panel] + panel.find_children("*", "Container", true, false):
				c.notification(Container.NOTIFICATION_SORT_CHILDREN)
	_screen._place_window()


func _button(at: Vector2, index: MouseButton, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = index
	e.pressed = pressed
	e.position = at
	e.global_position = at
	_t.root.push_input(e, true)


func _move(at: Vector2, by: Vector2 = Vector2.ZERO, held: bool = false) -> void:
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	m.relative = by
	m.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	_t.root.push_input(m, true)


func _click(at: Vector2, index: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	_settle()
	_move(at)
	_button(at, index, true)
	_button(at, index, false)


func _find(words: String, under: Node = null) -> Button:
	for b in (under if under != null else _screen.window).find_children("*", "Button", true, false):
		if b.text == words or b.tooltip_text.begins_with(words):
			return b
	return null


func _middle(c: Control) -> Vector2:
	return c.get_global_rect().get_center()


func _test_window(t: SceneTree) -> void:
	for page in ["Build", "Defences", "Stores"]:
		_open("Stores" if page != "Stores" else "Build")
		_click(_middle(_find(page)))
		t.check(_screen.window.visible and _screen.window.page == page and _screen.window.coord == _home() and _screen.window.structure_id == "", "Menus: the %s tab changes the page and nothing on the map" % page)
	_open("Stores")
	var before: Vector2 = _find("Build").global_position
	_click(_middle(_find("Build")))
	_settle()
	t.check(_find("Build").global_position.is_equal_approx(before), "Menus: the tabs stay under the pointer when the page changes")
	_click(_middle(_find("×")))
	t.check(not _screen.window.visible, "Menus: the cross closes the window, and the click ends there")


func _test_catalogue(t: SceneTree) -> void:
	var war: CountryWar = _wd.country
	for pick in [["Build", "Refinery"], ["Defences", BaseCatalog.get_def("trench")["name"]], ["Defences", BaseCatalog.get_def("sandbag_wall")["name"]]]:
		_open(pick[0])
		var had: int = war.builder.structures.size()
		_click(_middle(_find(pick[1])))
		t.check(not _screen._placing.is_empty() and _screen._line_from == null and war.builder.structures.size() == had, "Menus: picking %s only picks it, and puts nothing down behind the menu" % pick[1])


	war.tech["west"].known.append_array(TechTree.STEPS.keys())
	_open("Defences")
	t.check(_screen.window.size.y <= WarWindow.PAGE_TALL and _find("Machine Gun Garrison") != null, "Menus: the longest list still fits the screen (%d high)" % int(_screen.window.size.y))
	_open("Build")
	_click(_middle(_find("Refinery")))
	_click(Vector2(400.0, 860.0), MOUSE_BUTTON_RIGHT)
	t.check(_screen._placing.is_empty() and _screen.window.visible and _screen.window.page == "Build", "Menus: a right click puts it away again and brings the list back")
	_screen.start_placing(_home(), "trench")
	var had: int = war.builder.structures.size()
	for id in ["RING", "STRAIGHT", "AS DRAWN", "ZIG-ZAG", "COMMS", "FIRE", "FACING"]:
		_click(_middle(_find(id, _screen.bar)))
	_click(_screen.bar.get_global_rect().position + Vector2(3.0, 3.0))
	t.check(_screen._line_from == null and not _screen._drawing and war.builder.structures.size() == had and _screen.bar.visible, "Menus: the trench strip keeps its clicks")


func _test_wheel_and_drag(t: SceneTree) -> void:
	_open("Stores")
	var at: Vector2 = _screen.window.global_position + Vector2(20.0, 60.0)
	var zoom: float = _screen._zoom_to
	_click(at, MOUSE_BUTTON_WHEEL_UP)
	var tile: Vector2 = _middle(_find("Rations"))
	_click(tile, MOUSE_BUTTON_WHEEL_UP)
	t.check(is_equal_approx(_screen._zoom_to, zoom), "Menus: the wheel over a window does not zoom the map")
	_click(tile, MOUSE_BUTTON_RIGHT)
	t.check(not _screen._spin and _screen.window.visible, "Menus: a right click on a tile does not turn the map")
	_settle()
	var head: Vector2 = _screen.window.global_position + Vector2(80.0, 16.0)
	var was: Vector2 = _screen.window.position
	var by := Vector2(-60.0, 0.0)
	_move(head)
	_button(head, MOUSE_BUTTON_LEFT, true)
	_move(head + by, by, true)
	_button(head + by, MOUSE_BUTTON_LEFT, false)
	_settle()
	t.check(_screen.window.position.is_equal_approx(was + by) and _screen.window.coord == _home(), "Menus: a window is dragged by its head, and stays there")
	_open("Stores")
	_button(at, MOUSE_BUTTON_LEFT, true)
	_button(Vector2(30.0, 700.0), MOUSE_BUTTON_LEFT, false)
	t.check(_screen.window.visible and _screen.window.coord == _home(), "Menus: letting go outside a window you pressed in is no click on the map")


func _test_tech(t: SceneTree) -> void:
	_open("Stores")
	_click(_middle(_find("Technology")))
	t.check(_screen.tech.visible and not _screen.window.visible, "Menus: the technology button opens the tree and nothing else")
	_settle()
	var step: Button = _screen.tech.find_children("*", "Button", true, false)[1]
	_click(_middle(step))
	t.check(_screen.tech.visible and not _screen.window.visible, "Menus: a step in the tree is clicked without the map")
	_click(Vector2(5.0, 880.0))
	t.check(not _screen.tech.visible and not _screen.window.visible, "Menus: a click beside the tree only closes it")
