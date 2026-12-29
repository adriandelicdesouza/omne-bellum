class_name MapTableView
extends Control
## The operations map (D2, D12). Shows only what has been reported to headquarters: squad positions
## from their last status report and enemy sightings with the time they were seen. Orders are drawn
## straight onto the sheet: choose a squad, choose an order, then click or drag on the map.

enum Tool { HOLD, ATTACK, FALLBACK, BUILD, FIRE, WATCH, STRIKE, CAMP }

const SQUADS_SHOWN: int = 2 # on the first sheet; a bigger army is chosen from a list of its own
const PER_PAGE: int = 6

const TOOL_ORDER: Dictionary = {Tool.HOLD: "HOLD", Tool.ATTACK: "ADVANCE", Tool.FALLBACK: "FALLBACK"}
const TOOL_HINT: Dictionary = {
	Tool.HOLD: "Click where the squad should take cover and hold.",
	Tool.ATTACK: "Click where the squad should attack to.",
	Tool.FALLBACK: "Click where the squad should pull back to.",
	Tool.FIRE: "Click a target for the howitzer: three shells.",
	Tool.WATCH: "Click a place for the aircraft to circle.",
	Tool.STRIKE: "Click what the drone should hit."
}

var _squad: String = "alpha"
var _theatre: TheatreMapView
var _show_theatre: bool = false
var _tool: Tool = Tool.HOLD
var _work: String = "trench"
var _building: bool = false # the list of fieldworks is open
var _page: String = "" # another list: "build", a group of buildings, "projects", "project" or "squads"
var _from: int = 0
var _platoon: int = 0 # orders go to all of it
var _camp_kind: String = "tent"
var _yaw: float = 0.0
var _zoom: float = 1.0
var _corner: Vector2 = Vector2.ZERO # the part of the sheet at the top left, from 0 to 1
var _at_camp: bool = false # opened close in by itself, and goes back out the same way
var _labels: Array[Rect2] = [] # taken by words this frame
var _project: String = ""
var _mouse: Vector2 = Vector2.INF
var _flying: bool = false # the list of guns and aircraft is open
var _actions: Array[Callable] = []
var _column: VBoxContainer
var _foot_box: VBoxContainer # stays in sight however long the list above it gets
var _map: Control
var _drag_from: Vector2 = Vector2.INF
var _drag_to: Vector2 = Vector2.INF
var _note: String = ""
var _refresh_in: float = 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var wood := ColorRect.new()
	wood.color = Color(0.085, 0.060, 0.040)
	wood.set_anchors_preset(Control.PRESET_FULL_RECT)
	wood.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wood)
	_map = Control.new()
	_map.draw.connect(_draw_map)
	_map.gui_input.connect(_on_map_input)
	_map.mouse_default_cursor_shape = Control.CURSOR_CROSS
	_map.clip_contents = true
	add_child(_map)
	_theatre = TheatreMapView.new()
	_theatre.visible = false
	_theatre.picked.connect(_rebuild)
	add_child(_theatre)
	var side := PanelContainer.new()
	side.name = "Orders"
	side.add_theme_stylebox_override("panel", PaperKit.sheet(PaperKit.PAPER, 16))
	side.anchor_left = 0.765
	side.anchor_right = 0.988
	side.anchor_top = 0.03
	side.anchor_bottom = 0.97
	add_child(side)
	var stack := VBoxContainer.new()
	side.add_child(stack)
	var roll := ScrollContainer.new()
	roll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	roll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(roll)
	_column = VBoxContainer.new()
	_column.add_theme_constant_override("separation", 5)
	_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roll.add_child(_column)
	_foot_box = VBoxContainer.new()
	stack.add_child(_foot_box)
	resized.connect(_lay_out)
	visibility_changed.connect(func() -> void:
		if visible:
			_note = ""
			_drag_from = Vector2.INF
			_show_theatre = false
			_building = false
			_flying = false
			_page = ""
			_mouse = Vector2.INF
			_look_at_all()
			_rebuild())
	_lay_out()

func _lay_out() -> void:
	var area := Rect2(size * Vector2(0.012, 0.03), size * Vector2(0.742, 0.94))
	var ratio := MapSheet.AREA.size.x / MapSheet.AREA.size.y
	var w := minf(area.size.x, area.size.y * ratio)
	_map.size = Vector2(w, w / ratio)
	_map.position = area.position + (area.size - _map.size) * 0.5
	_theatre.position = area.position
	_theatre.size = area.size

func _process(delta: float) -> void:
	if not visible:
		return
	_map.queue_redraw()
	_refresh_in -= delta
	if _refresh_in <= 0.0:
		_refresh_in = 0.5
		_rebuild()

func handle_key(event: InputEvent) -> bool:
	if event.is_action_pressed("exit_station") and (_building or _flying or not _page.is_empty()):
		_back()
		return true
	return PaperKit.press_number(event, _actions)

## One sheet back: from a project to the list, from a list to the orders.
func _back() -> void:
	var was := _page
	_flying = false
	_page = ""
	if _building and SectorSim.base.active or was in Buildings.GROUPS.map(func(g: Array) -> String: return g[0]) or was == "projects":
		_page = "build"
	elif was == "project":
		_page = "projects"
	_building = false
	_from = 0
	_note = ""
	_rebuild()

func _turn_to(page: String) -> void:
	_page = page
	_from = 0
	_note = ""
	_rebuild()

# ------------------------------------------------------------------ order sheet

func _pick(text: String, callback: Callable, chosen: bool = false, enabled: bool = true) -> void:
	_actions.append(callback if enabled else Callable())
	_column.add_child(PaperKit.wrapped(PaperKit.pick(_actions.size(), text, callback, enabled, chosen)))

func _rebuild() -> void:
	_mind_the_view()
	_actions.clear()
	for box in [_column, _foot_box]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	_column.add_child(PaperKit.heading("Operations map"))
	_column.add_child(PaperKit.label("%s   %s" % [GameState.get_formatted_clock(), "Paused" if GameState.time_speed == 0.0 else "%.0fx" % GameState.time_speed], 14))
	var speeds := HBoxContainer.new()
	for s in [0.0, 1.0, 2.0, 4.0]:
		speeds.add_child(PaperKit.pick(0, "Pause" if s == 0.0 else "%.0fx" % s, func() -> void:
			GameState.set_time_speed(s)
			_rebuild(), true, is_equal_approx(GameState.time_speed, s)))
	_column.add_child(speeds)
	_column.add_child(PaperKit.rule())
	_theatre.visible = _show_theatre and SectorSim.theatre != null
	_map.visible = not _theatre.visible
	if _theatre.visible:
		_theatre.squad = _squad
		_theatre.fill(_column, _actions)
		_foot("Back to the sector map")
		return
	if _building:
		_works_list()
		return
	if _flying:
		_air_list()
		return
	var base: BaseSim = SectorSim.base
	var ours := SectorSim.squad_ids("friendly")
	if not ours.has(_squad) and not ours.is_empty():
		_squad = ours[0]
	if base.platoon(_platoon).is_empty():
		_platoon = 0
	match _page:
		"": pass
		"build": return _build_list()
		"projects": return _project_list()
		"project": return _project_sheet()
		"squads": return _squad_list(ours)
		_: return _camp_list()
	if ours.size() <= SQUADS_SHOWN:
		for id in ours:
			_pick(_squad_line(id), func() -> void:
				_squad = id
				_rebuild(), _squad == id)
	else:
		_pick("%s Platoon, %d squads" % [Formations.ordinal(_platoon), base.platoon(_platoon).size()] if _platoon > 0 else _squad_line(_squad), _turn_to.bind("squads"), true)
		_column.add_child(PaperKit.label("%d squads in this sector. Click to choose another, or right-click one on the map. The wheel zooms." % ours.size(), 12, PaperKit.FADED))
	_column.add_child(PaperKit.rule())
	for t in [[Tool.HOLD, "Hold here"], [Tool.ATTACK, "Attack to here"], [Tool.FALLBACK, "Pull back to here"]]:
		_pick(t[1], _choose.bind(t[0]), _tool == t[0])
	var placing := ""
	if _tool == Tool.BUILD:
		placing = String(Fieldworks.KINDS[_work]["label"]).to_lower()
	elif _tool == Tool.CAMP:
		placing = String(Buildings.KINDS[_camp_kind]["label"]).to_lower()
	_pick("Build: %s" % placing if not placing.is_empty() else ("Build" if base.active else "Build fieldworks"), func() -> void:
		_building = not base.active
		_page = "build" if base.active else ""
		_rebuild(), not placing.is_empty())
	var shells := GameState.artillery_shell_crates
	if EraLoader.air("recon").is_empty() and EraLoader.air("strike").is_empty():
		_pick("Artillery (%d shells)" % shells, _choose.bind(Tool.FIRE), _tool == Tool.FIRE, shells > 0)
	else:
		_pick("Guns and aircraft", func() -> void:
			_flying = true
			_rebuild(), _tool in [Tool.FIRE, Tool.WATCH, Tool.STRIKE])
	_column.add_child(PaperKit.rule())
	var off_line: bool = not ours.is_empty() and bool(SectorSim.squads[_squad].get("off_line", false))
	_pick("Off the line, resting" if off_line else "Send off the line to rest", func() -> void:
		SectorSim.issue_squad_order(_squad, "REST", SectorSim.REST_AREA)
		_note = "%s will come back to headquarters and rest. Nobody holds their stretch meanwhile." % SectorSim.squads[_squad]["name"]
		_rebuild(), off_line, not ours.is_empty() and not off_line)
	_column.add_child(PaperKit.label("Crates: %d at the rear, %d forward." % [GameState.backline_ammo_crates, SectorSim.base.near_ammo()], 13, PaperKit.RED if SectorSim.base.near_ammo() < 5 else PaperKit.FADED))
	if base.active:
		_column.add_child(PaperKit.label(WarWords.camp(), 13, PaperKit.FADED))
	else:
		_column.add_child(PaperKit.label("Replacements left: %d" % int(SectorSim.reserves["friendly"]), 13, PaperKit.FADED))
	_column.add_child(PaperKit.label(WarWords.objective(), 13))
	_column.add_child(PaperKit.label(_note if not _note.is_empty() else _hint(), 13, PaperKit.BLUE))
	_foot("Theatre map")

func _hint() -> String:
	if _tool == Tool.CAMP:
		return "Drag a line on the map." if Buildings.is_line(_camp_kind) else "Click where it should stand. A right click turns it. The wheel zooms, and holding it down slides the map."
	if _tool != Tool.BUILD:
		return TOOL_HINT[_tool]
	return "Click where it should stand." if Fieldworks.is_spot(_work) else "Drag a line on the map. The squad moves there and builds."

# ------------------------------------------------------------------ the camp

func _build_list() -> void:
	var base: BaseSim = SectorSim.base
	_column.add_child(PaperKit.heading("Build", 17))
	_column.add_child(PaperKit.label("Building materials: %d crates. Engineers: %d." % [base.materials(), base.trade("engineers").size()], 13, PaperKit.RED if base.materials() == 0 else PaperKit.FADED))
	for g in Buildings.GROUPS:
		_pick(g[1], _turn_to.bind(g[0]))
	_pick("Fieldworks, dug by a squad", func() -> void:
		_building = true
		_page = ""
		_rebuild())
	var waiting := base.sites().size()
	_pick("What we have, and what is being built (%d)" % waiting if waiting > 0 else "What we have", _turn_to.bind("projects"), false, not base.buildings.is_empty())
	_column.add_child(PaperKit.rule())
	_column.add_child(PaperKit.label(WarWords.camp(), 13, PaperKit.FADED))
	_pick("Back to the orders", _back)

func _camp_list() -> void:
	for g in Buildings.GROUPS:
		if g[0] == _page:
			_column.add_child(PaperKit.heading(g[1], 17))
	_column.add_child(PaperKit.label("Building materials: %d crates." % SectorSim.base.materials(), 13, PaperKit.FADED))
	for kind in Buildings.of_group(_page):
		var spec: Dictionary = Buildings.KINDS[kind]
		var price := "1 crate for %d m" % int(spec["crate_m"]) if Buildings.is_line(kind) else "%d crates" % int(spec["crates"])
		_pick("%s, %s" % [spec["label"], price], func() -> void:
			_camp_kind = kind
			_tool = Tool.CAMP
			_page = ""
			_note = ""
			_rebuild(), _tool == Tool.CAMP and _camp_kind == kind)
		_column.add_child(PaperKit.label(spec["about"], 12, PaperKit.FADED))
	_pick("Back", _back)

static func state_of(b: Dictionary) -> String:
	if not bool(b["built"]):
		return "%d%%%s" % [int(float(b["progress"]) * 100.0), "" if String(b["held"]).is_empty() else ", " + b["held"]]
	if float(b["integrity"]) < BaseSim.REPAIR_BELOW:
		return "damaged"
	return "working" if SectorSim.base.staffed(b) else "needs %s" % String(Formations.BRANCHES[Buildings.KINDS[b["kind"]]["staff"][0]]["label"]).to_lower()

## Numbered rows with one key for the next page.
func _paged(items: Array, row: Callable) -> void:
	if _from >= items.size():
		_from = 0
	for item in items.slice(_from, _from + PER_PAGE):
		row.call(item)
	if items.size() > PER_PAGE:
		_pick("More (%d of %d)" % [_from / PER_PAGE + 1, ceili(items.size() / float(PER_PAGE))], func() -> void:
			_from += PER_PAGE
			_rebuild())

func _project_list() -> void:
	var base: BaseSim = SectorSim.base
	_column.add_child(PaperKit.heading("Our buildings", 17))
	_column.add_child(PaperKit.label("The crews work down this list from the top.", 12, PaperKit.FADED))
	var items: Array = base.sites()
	items.append_array(base.buildings.values().filter(func(b: Dictionary) -> bool: return not items.has(b)))
	_paged(items, func(b: Dictionary) -> void:
		_pick("%s, %s: %s" % [b["label"], SectorLayout.grid_ref(b["pos"]), state_of(b)], func() -> void:
			_project = b["id"]
			_turn_to("project")))
	_pick("Back", _back)

func _project_sheet() -> void:
	var base: BaseSim = SectorSim.base
	var b: Dictionary = base.buildings.get(_project, {})
	if b.is_empty():
		_back()
		return
	_column.add_child(PaperKit.heading(b["label"], 17))
	_column.add_child(PaperKit.label("%s, %s." % [SectorLayout.grid_ref(b["pos"]), state_of(b)], 14))
	_column.add_child(PaperKit.label(Buildings.KINDS[b["kind"]]["about"], 12, PaperKit.FADED))
	if not bool(b["built"]):
		_column.add_child(PaperKit.label("Materials: %d of %d crates on the site." % [int(b["crates_in"]), int(b["crates_need"])], 13))
	elif not (b["stock"] as Dictionary).is_empty():
		_column.add_child(PaperKit.label("In store: %s." % (Stores.describe(b["stock"]) if Stores.total(b["stock"]) > 0 else "nothing yet"), 13))
	_pick("Build this first", func() -> void:
		base.hurry(_project)
		_back(), false, base.sites().has(b))
	_pick("Take it down" if bool(b["built"]) else "Call it off", func() -> void:
		var said := base.remove(_project)
		_back()
		_note = said)
	_pick("Back", _back)

func _squad_list(ours: Array[String]) -> void:
	_column.add_child(PaperKit.heading("Who gets the order", 17))
	var rows: Array = []
	for n in range(1, SectorSim.base.platoon_limit() + 1):
		if not SectorSim.base.platoon(n).is_empty():
			rows.append(n)
	rows.append_array(ours)
	_paged(rows, func(row: Variant) -> void:
		if row is int:
			_pick("%s Platoon: %s" % [Formations.ordinal(row), ", ".join(SectorSim.base.platoon(row).map(func(id: String) -> String: return SectorSim.squads[id]["name"]))], func() -> void:
				_platoon = row
				_back(), _platoon == row)
		else:
			_pick(_squad_line(row), func() -> void:
				_squad = row
				_platoon = 0
				_back(), _platoon == 0 and _squad == row))
	_pick("Back to the orders", _back)

## Everybody the next order goes to.
func _receivers() -> Array[String]:
	if _platoon > 0:
		return SectorSim.base.platoon(_platoon)
	return [_squad] if SectorSim.squads.has(_squad) else []

func _works_list() -> void:
	_column.add_child(PaperKit.heading("Fieldworks", 17))
	_column.add_child(PaperKit.label("Building materials: %d crates forward." % int(GameState.forward["construction"]), 13, PaperKit.RED if int(GameState.forward["construction"]) == 0 else PaperKit.FADED))
	for kind in Fieldworks.ORDER:
		_pick(Fieldworks.KINDS[kind]["label"], func() -> void:
			_work = kind
			_tool = Tool.BUILD
			_building = false
			_note = ""
			_rebuild(), _tool == Tool.BUILD and _work == kind, EraLoader.allows_work(kind))
		_column.add_child(PaperKit.label(Fieldworks.KINDS[kind]["about"] if EraLoader.allows_work(kind) else "Not used by this army.", 12, PaperKit.FADED))
	_pick("Back", _back)

## Guns, watchers and strike drones, for eras that have aircraft (D8).
func _air_list() -> void:
	var air: AirSim = SectorSim.air
	var recon := EraLoader.air("recon")
	var strike := EraLoader.air("strike")
	var shells := GameState.artillery_shell_crates
	_column.add_child(PaperKit.heading("Guns and aircraft", 17))
	_pick("Artillery (%d shells)" % shells, _choose.bind(Tool.FIRE), _tool == Tool.FIRE, shells > 0)
	_column.add_child(PaperKit.label("%s: three shells on a place." % EraLoader.gun_name(), 12, PaperKit.FADED))
	if not recon.is_empty():
		var sent: Vector2 = air.spot["friendly"]
		_pick("%s: watch a place" % recon["display_name"], _choose.bind(Tool.WATCH), _tool == Tool.WATCH)
		_pick("%s: search by itself" % recon["display_name"], func() -> void:
			_note = air.send_watcher("friendly", Vector2.INF)
			_rebuild(), sent == Vector2.INF)
		_column.add_child(PaperKit.label("Told to watch %s." % SectorLayout.grid_ref(sent) if sent != Vector2.INF else "Follows the newest sighting.", 12, PaperKit.FADED))
	if not strike.is_empty():
		var problem := air.strike_problem("friendly")
		_pick("%s: hit a place" % strike["display_name"], _choose.bind(Tool.STRIKE), _tool == Tool.STRIKE, problem.is_empty())
		_column.add_child(PaperKit.label(problem if not problem.is_empty() else "Ready.", 12, PaperKit.FADED))
		var free: bool = air.at_will["friendly"]
		_pick("Strike at will: on" if free else "Strike at will: off", func() -> void:
			air.at_will["friendly"] = not free
			_rebuild(), free)
		_column.add_child(PaperKit.label("Crews go for any fresh sighting." if free else "Crews wait for your order.", 12, PaperKit.FADED))
	_column.add_child(PaperKit.label(_note if not _note.is_empty() else (_hint() if _tool in [Tool.FIRE, Tool.WATCH, Tool.STRIKE] else ""), 13, PaperKit.BLUE))
	_pick("Back to the orders", func() -> void:
		_flying = false
		if _tool in [Tool.WATCH, Tool.STRIKE]:
			_tool = Tool.HOLD
		_note = ""
		_rebuild())

func _foot(other_sheet: String) -> void:
	if SectorSim.theatre != null:
		var turn := func() -> void:
			_show_theatre = not _show_theatre
			_rebuild()
		_actions.append(turn)
		_foot_box.add_child(PaperKit.pick(_actions.size(), other_sheet, turn))
	_foot_box.add_child(PaperKit.pick(0, "Step away [Esc]", func() -> void: GameState.set_mode(GameState.Mode.HQ_ON_FOOT)))

func _squad_line(id: String) -> String:
	return WarWords.squad(id)

func _choose(t: Tool) -> void:
	_tool = t
	_note = ""
	_rebuild()

# ------------------------------------------------------------------ drawing on the map

const ZOOM_MOST: float = 6.0
const ZOOM_CAMP: float = 4.5

func _to_px(p: Vector2) -> Vector2:
	return (MapSheet.to_uv(p) - _corner) * _map.size * _zoom

func _to_world(px: Vector2) -> Vector2:
	return MapSheet.from_uv(px / (_map.size * _zoom) + _corner)

func _px_per_m() -> float:
	return _map.size.x * _zoom / MapSheet.AREA.size.x

## A region of a generated country is far wider than the fight, so the sheet opens on the fight. The
## wheel goes out to the whole region and in as close as on the older, smaller sheet.
func _home_zoom() -> float:
	return maxf(1.0, MapSheet.AREA.size.x / 1700.0) if SectorLayout.WORLD != null else 1.0

func _closer() -> float:
	return MapSheet.AREA.size.x / 1200.0

func _look_at_all() -> void:
	_zoom = _home_zoom()
	_corner = Vector2.ZERO
	if _zoom > 1.0:
		_slide_to(MapSheet.to_uv(Vector2(290.0, SectorLayout.VILLAGE.y * 0.5)) - Vector2.ONE * 0.5 / _zoom)
	_at_camp = false

## Zooms with this place on the sheet staying where it is under the pointer.
func _zoom_to(z: float, px: Vector2) -> void:
	var under := px / (_map.size * _zoom) + _corner
	_zoom = clampf(z, 1.0, ZOOM_MOST * _closer())
	_slide_to(under - px / (_map.size * _zoom))
	_at_camp = false

func _slide_to(corner: Vector2) -> void:
	_corner = corner.clamp(Vector2.ZERO, Vector2.ONE * (1.0 - 1.0 / _zoom))

## Placing a building is close work, so the sheet opens on the camp and goes back out afterwards.
func _mind_the_view() -> void:
	var close: bool = _tool == Tool.CAMP or not _page in ["", "squads"]
	if close and is_equal_approx(_zoom, _home_zoom()):
		_zoom = ZOOM_CAMP * _closer()
		_slide_to(MapSheet.to_uv(SectorLayout.HQ + Vector2(-40.0, 0.0)) - Vector2.ONE * 0.5 / _zoom)
		_at_camp = true
	elif not close and _at_camp:
		_look_at_all()

func _on_map_input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_mouse = _to_world(event.position)
	if event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom_to(_zoom * (1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8), event.position)
		elif event.button_index == MOUSE_BUTTON_RIGHT and _tool == Tool.CAMP:
			_yaw = wrapf(_yaw + PI / 8.0, -PI, PI)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_choose_near(event.position)
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
		_slide_to(_corner - event.relative / (_map.size * _zoom))
	if event is InputEventMouseMotion and _drag_from != Vector2.INF:
		_drag_to = _to_world(event.position)
	if not (event is InputEventMouseButton) or event.button_index != MOUSE_BUTTON_LEFT:
		return
	var at := _to_world(event.position)
	if event.pressed:
		if _tool == Tool.BUILD or _tool == Tool.CAMP and Buildings.is_line(_camp_kind):
			_drag_from = at
			_drag_to = at
		elif _tool == Tool.CAMP:
			_put_up(at)
		else:
			_give(at)
	elif _drag_from != Vector2.INF and _tool == Tool.CAMP:
		var from := _drag_from
		_drag_from = Vector2.INF
		_put_up(from, at)
	elif _drag_from != Vector2.INF:
		var problem := SectorSim.work_problem(_work, _drag_from, at)
		var bp := SectorSim.place_work(_work, _drag_from, at)
		_drag_from = Vector2.INF
		if bp.is_empty():
			_note = problem
		else:
			SectorSim.issue_squad_order(_squad, "EXCAVATE", Vector2(bp["center"].x, bp["center"].z))
			_note = "%s will build it. %d crate%s of materials." % [SectorSim.squads[_squad]["name"], int(bp["crates_owed"]), "" if int(bp["crates_owed"]) == 1 else "s"]
		_rebuild()

func _put_up(at: Vector2, to: Vector2 = Vector2.INF) -> void:
	var base: BaseSim = SectorSim.base
	_note = base.site_problem(_camp_kind, at, to, _yaw)
	if _note.is_empty():
		var b := base.place(_camp_kind, at, to, _yaw)
		get_tree().call_group("sound_bank", "play_local", "paper", -12.0)
		_note = "%s marked at %s. It takes %d crate%s." % [b["label"], SectorLayout.grid_ref(b["pos"]), int(b["crates_need"]), "" if int(b["crates_need"]) == 1 else "s"]
	_rebuild()

## A right click on the map picks the squad whose sign is there.
func _choose_near(px: Vector2) -> void:
	var best := 26.0
	for id in SectorSim.squad_ids("friendly"):
		var d := _to_px(_reported_at(id)).distance_to(px)
		if d < best:
			best = d
			_squad = id
			_platoon = 0
	_rebuild()

func _give(at: Vector2) -> void:
	get_tree().call_group("sound_bank", "play_local", "paper", -12.0)
	if _tool == Tool.FIRE:
		_note = SectorSim.order_fire_mission_at(at)
		GameState.post_radio("Battery 1", _note, "FIRE", SectorLayout.grid_ref(at))
	elif _tool == Tool.WATCH:
		_note = SectorSim.air.send_watcher("friendly", at)
	elif _tool == Tool.STRIKE:
		_note = SectorSim.air.strike_at("friendly", at)
	else:
		var to := _receivers()
		for i in range(to.size()): # a platoon goes in side by side
			SectorSim.issue_squad_order(to[i], TOOL_ORDER[_tool], at + Vector2(0.0, 26.0 * (i - (to.size() - 1) * 0.5)))
		if not to.is_empty():
			_note = "Order on its way to %s, %s." % ["%s Platoon" % Formations.ordinal(_platoon) if _platoon > 0 else SectorSim.squads[_squad]["name"], SectorLayout.grid_ref(at)]
	_rebuild()

func _text(at: Vector2, text: String, px: int, color: Color, centred: bool = true) -> void:
	var font := PaperKit.typewriter()
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var room := Rect2(at - Vector2(w * 0.5 if centred else 0.0, px), Vector2(w, px + 1.0))
	for i in range(5): # words that would lie on others move down a line
		if not _labels.any(func(r: Rect2) -> bool: return r.intersects(room)):
			break
		room.position.y += px + 1.0
	_labels.append(room)
	_map.draw_string(font, room.position + Vector2(0.0, px), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)

func _draw_map() -> void:
	_labels.clear()
	_map.draw_texture_rect(MapSheet.texture(), Rect2(-_corner * _map.size * _zoom, _map.size * _zoom), false)
	_draw_grid()
	for site in [[SectorLayout.HQ, "HQ"], [SectorLayout.BACKLINE_DEPOT, "Rear depot"], [SectorLayout.FORWARD_DEPOT, "Forward depot"], [SectorLayout.GUN_PIT, "Battery"]]:
		var p := _to_px(site[0])
		_map.draw_rect(Rect2(p - Vector2(5, 5), Vector2(10, 10)), PaperKit.BLUE, false, 2.0)
		_text(p + Vector2(0, 21), site[1], 12, PaperKit.BLUE)
	var goal := _to_px(SectorLayout.VILLAGE)
	_map.draw_arc(goal, 62.0 * _px_per_m(), 0.0, TAU, 48, Color(PaperKit.RED, 0.75), 2.0, true)
	_text(goal + Vector2(0, 62.0 * _px_per_m() + 16), SectorLayout.VILLAGE_NAME, 14, PaperKit.RED)
	for place in SectorLayout.SITES:
		if place["kind"] in ["farm", "village", "strongpoint"] and place["pos"] != SectorLayout.VILLAGE:
			_text(_to_px(place["pos"]) + Vector2(0, 26), place["name"], 11, Color(PaperKit.INK, 0.7))
	_draw_camp()
	_draw_trenches()
	for c in SectorSim.craters:
		if bool(c["reported"]):
			var p := _to_px(Vector2(c["pos"].x, c["pos"].z))
			_map.draw_line(p - Vector2(3, 3), p + Vector2(3, 3), Color(PaperKit.INK, 0.6), 1.5)
			_map.draw_line(p - Vector2(3, -3), p + Vector2(3, -3), Color(PaperKit.INK, 0.6), 1.5)
	_draw_contacts()
	for id in SectorSim.squad_ids("friendly"):
		_draw_squad(id)
	_draw_machines()
	if _drag_from != Vector2.INF:
		var a := _to_px(_drag_from)
		var reach := float(Buildings.KINDS[_camp_kind]["max"] if _tool == Tool.CAMP else Fieldworks.KINDS[_work]["max"])
		var b := _to_px(_drag_from + (_drag_to - _drag_from).limit_length(reach))
		_map.draw_line(a, b, PaperKit.BLUE, 3.0, true)
		_text(b + Vector2(0, -10), "%.0f m" % minf(reach, _drag_from.distance_to(_drag_to)), 12, PaperKit.BLUE)

## Our buildings as an engineer would pencil them in, and the outline of the one about to be placed.
func _draw_camp() -> void:
	for b in SectorSim.base.buildings.values():
		var done := bool(b["built"])
		var ink := PaperKit.RED if done and float(b["integrity"]) < BaseSim.REPAIR_BELOW else PaperKit.BLUE
		if Buildings.is_line(b["kind"]):
			var a := _to_px(b["a"])
			var z := _to_px(b["b"])
			if done:
				_map.draw_line(a, z, Color(0.34, 0.27, 0.18), 3.0, true)
			else:
				_map.draw_dashed_line(a, z, Color(ink, 0.7), 2.0, 5.0)
			continue
		var shape := _outline(b["kind"], b["pos"], float(b["yaw"]))
		if done:
			_map.draw_colored_polygon(shape, Color(ink, 0.45))
		shape.append(shape[0])
		_map.draw_polyline(shape, Color(ink, 1.0 if done else 0.6), 1.4, true)
		if not done:
			_text(_to_px(b["pos"]) + Vector2(0, 4), "%d%%" % int(float(b["progress"]) * 100.0), 11, ink)
		elif _zoom > 3.0 * _closer() or _mouse != Vector2.INF and Buildings.distance(b, _mouse) < 6.0:
			var low := 0.0
			for corner in shape:
				low = maxf(low, corner.y)
			_text(Vector2(_to_px(b["pos"]).x, low + 13.0), b["label"], 12, ink)
	if _tool == Tool.CAMP and _mouse != Vector2.INF and not Buildings.is_line(_camp_kind) and _map.get_global_rect().has_point(_map.get_global_mouse_position()):
		var problem: String = SectorSim.base.site_problem(_camp_kind, _mouse, Vector2.INF, _yaw)
		var shape := _outline(_camp_kind, _mouse, _yaw)
		shape.append(shape[0])
		_map.draw_polyline(shape, PaperKit.BLUE if problem.is_empty() else PaperKit.RED, 2.0, true)
		if not problem.is_empty():
			_text(_to_px(_mouse) + Vector2(0, 26), problem, 12, PaperKit.RED)

## Drawn no smaller than a sign that can be seen on the sheet.
func _outline(kind: String, at: Vector2, yaw: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var half: Vector2 = Buildings.KINDS[kind]["size"] * 0.5
	var scale := maxf(1.0, 5.0 / (minf(half.x, half.y) * _px_per_m()))
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		out.append(_to_px(at + (half * corner * scale).rotated(-yaw)))
	return out

func _draw_grid() -> void:
	var corner := SectorLayout.GRID_CORNER
	var cell := SectorLayout.GRID_M
	for i in range(SectorLayout.GRID_COUNT.x):
		var x := _to_px(Vector2(corner.x + i * cell.x, 0.0)).x
		if x > 0.0 and x < _map.size.x:
			_map.draw_line(Vector2(x, 0), Vector2(x, _map.size.y), Color(PaperKit.INK, 0.14), 1.0)
		_text(Vector2(_to_px(Vector2(corner.x + (i + 0.5) * cell.x, 0.0)).x, 14), String.chr(65 + i), 12, Color(PaperKit.INK, 0.55))
	for i in range(SectorLayout.GRID_COUNT.y):
		var y := _to_px(Vector2(0.0, corner.y + i * cell.y)).y
		if y > 0.0 and y < _map.size.y:
			_map.draw_line(Vector2(0, y), Vector2(_map.size.x, y), Color(PaperKit.INK, 0.14), 1.0)
		var mid := _to_px(Vector2(0.0, corner.y + (i + 0.5) * cell.y)).y
		if mid > 0.0 and mid < _map.size.y:
			_text(Vector2(9, mid + 4), str(i + 1), 12, Color(PaperKit.INK, 0.55))

func _draw_trenches() -> void:
	for bp in SectorSim.trenches.values():
		var a := _to_px(bp["a"])
		var b := _to_px(bp["b"])
		var done := float(bp["progress"])
		var kind := Fieldworks.kind_of(bp)
		if kind != "trench":
			_draw_work(kind, a, b, done)
			continue
		_map.draw_dashed_line(a, b, Color(PaperKit.BLUE, 0.75), 2.0, 5.0)
		if done > 0.0:
			_map.draw_line(a, a.lerp(b, done), PaperKit.BLUE, 4.0, true)
		if done < 1.0:
			_text((a + b) * 0.5 + Vector2(20, -6), "%.0f%%" % (done * 100.0), 11, PaperKit.BLUE)

## Pencil signs for the other works: crosses for wire, a box for a bunker, a ring for a pit.
func _draw_work(kind: String, a: Vector2, b: Vector2, done: float) -> void:
	var ink := Color(PaperKit.BLUE, lerpf(0.45, 1.0, done))
	var mid := (a + b) * 0.5
	match kind:
		"bunker":
			_map.draw_rect(Rect2(mid - Vector2(5, 5), Vector2(10, 10)), ink, done >= 1.0, -1.0 if done >= 1.0 else 1.6)
		"pit":
			_map.draw_arc(mid, 5.0, 0.0, TAU, 18, ink, 2.4 if done >= 1.0 else 1.3, true)
		"netting":
			_map.draw_dashed_line(a, b, ink, 7.0, 2.0)
		"sandbags":
			_map.draw_line(a, b, ink, 3.0, true)
			for i in range(int(a.distance_to(b) / 6.0) + 1):
				var p := a.move_toward(b, i * 6.0)
				_map.draw_line(p, p + (b - a).normalized().orthogonal() * 4.0, ink, 1.4, true)
		"wire":
			for i in range(int(a.distance_to(b) / 8.0) + 1):
				var p := a.move_toward(b, i * 8.0)
				_map.draw_line(p - Vector2(3, 3), p + Vector2(3, 3), ink, 1.5, true)
				_map.draw_line(p - Vector2(3, -3), p + Vector2(3, -3), ink, 1.5, true)
	if done < 1.0:
		_text(mid + Vector2(20, -6), "%.0f%%" % (done * 100.0), 11, PaperKit.BLUE)

func _draw_contacts() -> void:
	for rep in SectorSim.perceived_contacts.values():
		var p := _to_px(Vector2(rep["reported_pos"].x, rep["reported_pos"].z))
		var age := (GameState.sim_seconds - float(rep["observed_sim_sec"])) / SectorSim.CONTACT_MEMORY_CLOCK_SEC
		var col := Color(PaperKit.RED, clampf(1.0 - age, 0.18, 1.0))
		_map.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -6), p + Vector2(6, 0), p + Vector2(0, 6), p + Vector2(-6, 0)]), Color(col, col.a * 0.35))
		_map.draw_polyline(PackedVector2Array([p + Vector2(0, -6), p + Vector2(6, 0), p + Vector2(0, 6), p + Vector2(-6, 0), p + Vector2(0, -6)]), col, 1.6, true)
	var newest: Dictionary = {}
	for rep in SectorSim.perceived_contacts.values():
		if newest.is_empty() or float(rep["observed_sim_sec"]) > float(newest["observed_sim_sec"]):
			newest = rep
	if not newest.is_empty():
		var p := _to_px(Vector2(newest["reported_pos"].x, newest["reported_pos"].z))
		_text(p + Vector2(0, -11), "seen %s" % String(newest["reported_clock"]).get_slice("  ", 1), 12, PaperKit.RED)

## Our own vehicle where it last reported, our aircraft, and bombs marked in the road.
func _draw_machines() -> void:
	var rep: Dictionary = SectorSim.squad_reports.get("armor_friendly", {})
	if rep.get("running", false):
		var p := _to_px(rep["pos"])
		_map.draw_rect(Rect2(p - Vector2(11, 7), Vector2(22, 14)), Color(PaperKit.PAPER, 0.92))
		_map.draw_rect(Rect2(p - Vector2(11, 7), Vector2(22, 14)), PaperKit.BLUE, false, 1.6)
		_map.draw_arc(p, 4.5, 0.0, TAU, 16, PaperKit.BLUE, 1.6, true)
		if float(rep["health"]) < ArmorSim.HURT:
			_text(p + Vector2(0, 20), "damaged", 11, PaperKit.RED)
	var spot: Vector2 = SectorSim.air.spot["friendly"]
	if spot != Vector2.INF and not EraLoader.air("recon").is_empty():
		_map.draw_arc(_to_px(spot), float(EraLoader.air("recon")["view_m"]) * _px_per_m(), 0.0, TAU, 40, Color(PaperKit.BLUE, 0.5), 1.2, true)
	for f in SectorSim.air.flights:
		if f["side"] != "friendly":
			continue
		var p := _to_px(Vector2(f["pos"].x, f["pos"].z)).clamp(Vector2(8, 8), _map.size - Vector2(8, 8))
		var nose := Vector2(-sin(float(f["yaw_rad"])), -cos(float(f["yaw_rad"]))) * 9.0
		_map.draw_line(p - nose, p + nose, PaperKit.BLUE, 2.0, true)
		_map.draw_line(p - nose.orthogonal(), p + nose.orthogonal(), PaperKit.BLUE, 2.0, true)
	for b in SectorSim.bombs.bombs:
		if b["found"]:
			var p := _to_px(b["p"])
			_map.draw_circle(p, 4.0, PaperKit.RED)
			_text(p + Vector2(0, -9), "bomb", 11, PaperKit.RED)

## Where a squad last said it was, or where it was told to be before its first report.
func _reported_at(id: String) -> Vector2:
	return SectorSim.squad_reports.get(id, {}).get("pos", SectorSim.squads[id]["target"])

func _draw_squad(id: String) -> void:
	var squad: Dictionary = SectorSim.squads[id]
	var rep: Dictionary = SectorSim.squad_reports.get(id, {})
	var p := _to_px(_reported_at(id))
	var pending := SectorSim.get_pending_order(id)
	var goal: Vector2 = pending["target"] if not pending.is_empty() else squad["target"]
	var g := _to_px(goal)
	if p.distance_to(g) > 14.0:
		_map.draw_dashed_line(p, g, Color(PaperKit.BLUE, 0.4 if not pending.is_empty() else 0.85), 2.0, 7.0)
		var back := (p - g).normalized() * 10.0
		_map.draw_line(g, g + back.rotated(0.45), PaperKit.BLUE, 2.0, true)
		_map.draw_line(g, g + back.rotated(-0.45), PaperKit.BLUE, 2.0, true)
	var box := Rect2(p - Vector2(14, 9), Vector2(28, 18))
	_map.draw_rect(box, Color(PaperKit.PAPER, 0.92))
	_map.draw_rect(box, PaperKit.BLUE, false, 3.0 if _receivers().has(id) else 1.6)
	_map.draw_line(box.position, box.end, PaperKit.BLUE, 1.2, true)
	_map.draw_line(Vector2(box.position.x, box.end.y), Vector2(box.end.x, box.position.y), PaperKit.BLUE, 1.2, true)
	_text(p + Vector2(0, -14), "%s %s" % [squad["name"], "" if rep.is_empty() else str(int(rep["strength"]))], 13, PaperKit.BLUE)
