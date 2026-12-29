class_name DiegeticHUD
extends CanvasLayer
## Everything drawn over the view (D16): brief prompts, overheard radio, wounds felt at the edges of
## sight, paper at the HQ stations, and the F3 plan inspector (D19). No minimap, markers or counters.

const RADIO_LINES: int = 3
const RADIO_SEC: float = 8.0
const SQUAD_MENU: Array[String] = ["Hold this spot", "Move where I'm looking", "Fire where I'm looking", "Dig in here", "Follow me", "Fall back", "Hold fire / open fire", "Put up sandbags here", "Run wire where I'm looking"]

@export var player_path: NodePath

var _player: PlayerController
var _edge: ColorRect
var _edge_material: ShaderMaterial
var _prompt: Label
var _feedback: Label
var _watch: PanelContainer
var _watch_text: Label
var _radio_box: VBoxContainer
var _map: MapTableView
var _radio: RadioDeskView
var _bunk: PanelContainer
var _bunk_box: VBoxContainer
var _bunk_actions: Array[Callable] = []
var _card: PanelContainer
var _card_box: VBoxContainer
var _card_kind: String = ""
var _menu: PanelContainer
var _menu_box: VBoxContainer
var _menu_actions: Array[Callable] = []
var _card_actions: Array[Callable] = []
var _board: LogisticsBoardView
var _journey: JourneyView
var _folder: CampaignMenu
var _guide: Orientation
var _desk: PersonnelDeskView
var _gun_card: GunCardView
var _goap_panel: PanelContainer
var _goap_text: Label
var _black: ColorRect
var _black_label: Label
var _dot: Control
var _watch_timer: float = 0.0
var _feedback_timer: float = 0.0
var _pain: float = 0.0
var _last_sound: String = "none yet"
var _sleeping: bool = false

func _ready() -> void:
	_player = get_node_or_null(player_path) as PlayerController
	_build()
	GameState.mode_changed.connect(_on_mode_changed)
	GameState.radio_message_added.connect(_on_radio)
	AudioAcoustics.sound_event_arrived.connect(_on_sound_event)
	SectorSim.player_fell.connect(_on_player_fell)
	SectorSim.sector_decided.connect(_on_decided)
	SectorSim.possession_changed.connect(func(_a: String, _b: String) -> void:
		_close_menu()
		if _black.color.a < 0.05:
			_dip())
	SectorSim.campaign_started.connect(func() -> void:
		_guide.begin()
		SectorSim.theatre.campaign_decided.connect(func(_r: String, _why: String) -> void: _war_over_elsewhere.call_deferred())
		_after_opening.call_deferred())
	_folder.controls_wanted.connect(_show_controls)
	_folder.report_wanted.connect(_show_war_over)
	_folder.closed.connect(func() -> void:
		if _war_is_over():
			_show_war_over())
	_folder.time_passed.connect(_journey.catch_up)
	_journey.caught_up.connect(_show_sitrep)
	SectorSim.people.letter_arrived.connect(func(l: Dictionary) -> void:
		if GameState.is_inside_hq and not SectorSim.resting and not _folder.visible:
			_say("There is a letter for you to write, on the personnel desk." if l["kind"] == "due" else "Post on the personnel desk."))
	if _player != null:
		_player.status_feedback.connect(_say)
		_player.folder_wanted.connect(_folder.open)
		_player.crates_wanted.connect(_open_crate_menu)
		_player.body_hit.connect(func(strength: float) -> void: _pain = minf(1.0, _pain + strength))
	_folder.open()

## A campaign has just been opened or loaded: show where it stands.
func _after_opening() -> void:
	_card.visible = false
	var th := SectorSim.theatre
	if not th.result.is_empty():
		_show_war_over()
	elif not SectorSim.sector_result.is_empty():
		_on_decided(SectorSim.sector_result, SectorSim.sector_reason)
	elif th.time <= 0.0:
		_show_orders()

# ------------------------------------------------------------------ construction

func _build() -> void:
	_edge = ColorRect.new()
	_edge.set_anchors_preset(Control.PRESET_FULL_RECT)
	_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_edge_material = ShaderMaterial.new()
	_edge_material.shader = load("res://shaders/edge.gdshader")
	_edge.material = _edge_material
	add_child(_edge)

	_dot = Control.new()
	_dot.set_anchors_preset(Control.PRESET_CENTER)
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dot.draw.connect(func() -> void: _dot.draw_circle(Vector2.ZERO, 1.7, Color(PaperKit.CREAM, 0.55)))
	add_child(_dot)

	_prompt = _caption(18)
	_prompt.anchor_top = 0.66
	_prompt.anchor_bottom = 0.66
	_feedback = _caption(16)
	_feedback.anchor_top = 0.72
	_feedback.anchor_bottom = 0.72

	_radio_box = VBoxContainer.new()
	_radio_box.anchor_left = 0.02
	_radio_box.anchor_right = 0.46
	_radio_box.anchor_top = 0.98
	_radio_box.anchor_bottom = 0.98
	_radio_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_radio_box.alignment = BoxContainer.ALIGNMENT_END
	_radio_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_radio_box)

	_watch = _paper(0.015, 0.33, 0.03, 0.03)
	_watch_text = PaperKit.label("", 14)
	_watch.add_child(_watch_text)
	_gun_card = GunCardView.new()
	add_child(_gun_card)
	_gun_card.attach_sheets(self)

	_menu = _paper(0.70, 0.985, 0.30, 0.30)
	_menu_box = VBoxContainer.new()
	_menu.add_child(_menu_box)

	_map = MapTableView.new()
	_map.visible = false
	add_child(_map)
	_radio = RadioDeskView.new()
	_radio.visible = false
	add_child(_radio)
	_board = LogisticsBoardView.new()
	_board.visible = false
	add_child(_board)
	_desk = PersonnelDeskView.new()
	_desk.visible = false
	add_child(_desk)
	_bunk = _paper(0.33, 0.67, 0.28, 0.28)
	_bunk_box = VBoxContainer.new()
	_bunk_box.add_theme_constant_override("separation", 7)
	_bunk.add_child(_bunk_box)

	_journey = JourneyView.new()
	add_child(_journey)
	_journey.finished.connect(func(_id: String) -> void: _show_orders())

	_card = _paper(0.27, 0.73, 0.10, 0.10)
	_card_box = VBoxContainer.new()
	_card_box.add_theme_constant_override("separation", 8)
	_card.add_child(_card_box)

	_black = ColorRect.new()
	_black.color = Color(0, 0, 0, 0)
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_black)
	_black_label = _caption(22)
	_black_label.anchor_top = 0.47
	_black_label.anchor_bottom = 0.47

	_guide = Orientation.new()
	add_child(_guide)

	_folder = CampaignMenu.new()
	add_child(_folder)

	_goap_panel = PanelContainer.new()
	_goap_panel.anchor_left = 0.50
	_goap_panel.anchor_right = 0.995
	_goap_panel.anchor_top = 0.01
	_goap_panel.visible = false
	add_child(_goap_panel)
	_goap_text = Label.new()
	_goap_text.add_theme_font_size_override("font_size", 11)
	_goap_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_goap_panel.add_child(_goap_text)

func _caption(px: int) -> Label:
	var l := PaperKit.label("", px, PaperKit.CREAM, PaperKit.serif())
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.anchor_left = 0.15
	l.anchor_right = 0.85
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.add_theme_constant_override("shadow_outline_size", 5)
	add_child(l)
	return l

func _paper(left: float, right: float, top: float, bottom: float) -> PanelContainer:
	var p := PanelContainer.new()
	p.anchor_left = left
	p.anchor_right = right
	p.anchor_top = top
	p.anchor_bottom = bottom
	p.add_theme_stylebox_override("panel", PaperKit.sheet())
	p.visible = false
	add_child(p)
	return p

# ------------------------------------------------------------------ input

func _input(event: InputEvent) -> void:
	if _sleeping or _journey.busy:
		get_viewport().set_input_as_handled()
		return
	if _folder.visible:
		return # the folder reads its own keys, also while nothing runs yet
	if _card.visible:
		if not _card_actions.is_empty():
			if PaperKit.press_number(event, _card_actions):
				get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("interact") or event.is_action_pressed("exit_station") or event.is_action_pressed("ui_accept") or event.is_action_pressed("show_help"):
			_close_card()
			get_viewport().set_input_as_handled()
		return
	var used := false
	if _map.visible:
		used = _map.handle_key(event)
	elif _radio.visible:
		used = _radio.handle_key(event)
	elif _board.visible:
		used = _board.handle_key(event)
	elif _desk.visible:
		used = _desk.handle_key(event)
	elif _bunk.visible:
		used = PaperKit.press_number(event, _bunk_actions)
	elif _menu.visible:
		used = PaperKit.press_number(event, _menu_actions)
		if not used and event.is_action_pressed("exit_station"):
			_close_menu()
			used = true
	elif _gun_card.visible:
		used = _gun_input(event)
	if used:
		get_viewport().set_input_as_handled()

## At the howitzer the number keys pick targets or charges, [Tab] the fire plan and [T] the help card.
func _gun_input(event: InputEvent) -> bool:
	if event.is_action_pressed("squad_orders"):
		_gun_card.toggle_plan()
		if not _gun_card.plan_open():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return true
	if event.is_action_pressed("check_watch") and GameState.artillery_difficulty >= 2:
		_gun_card.toggle_help()
		return true
	if event.is_action_pressed("exit_station") and _gun_card.plan_open():
		_gun_card.close_sheets()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return true
	if event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.keycode if event.keycode != 0 else event.physical_keycode
		if code >= KEY_1 and code <= KEY_9:
			var said := _gun_card.press_number(code - KEY_0)
			if not said.is_empty():
				_say(said)
			return true
	return false

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("check_watch"):
		_watch_timer = 5.0
	elif event.is_action_pressed("toggle_goap_debug"):
		_goap_panel.visible = not _goap_panel.visible
	elif event.is_action_pressed("show_help"):
		_show_controls()
	elif event.is_action_pressed("read_orders") and SectorSim.theatre != null:
		_show_orders()
	elif event.is_action_pressed("squad_orders"):
		_toggle_menu()

# ------------------------------------------------------------------ squad orders in the field

func _toggle_menu() -> void:
	if _menu.visible:
		_close_menu()
		return
	var ent := SectorSim.get_entity(SectorSim.possessed_entity_id)
	if GameState.current_mode != GameState.Mode.FIELD_PERSONA:
		return
	if ent["kind"] == "truck":
		_open_cargo_menu(ent)
		return
	if ent["kind"] != "infantry":
		return
	if ent["role"] != "Squad Leader":
		_say("Only the squad leader gives orders.")
		return
	var items: Array = []
	for i in range(SQUAD_MENU.size()):
		items.append([SQUAD_MENU[i], _give_squad_order.bind(i), true])
	_open_menu("Orders to the squad", items)

## Items are [text, callback, enabled]. The number keys pick, [Tab] closes.
func _open_menu(title: String, items: Array) -> void:
	PaperKit.empty(_menu_box)
	_menu_actions.clear()
	_menu_box.add_child(PaperKit.heading(title, 17))
	for item in items:
		_menu_actions.append(item[1] if item[2] else Callable())
		_menu_box.add_child(PaperKit.pick(_menu_actions.size(), item[0], item[1], item[2]))
	_menu_box.add_child(PaperKit.label("[Tab] close", 12, PaperKit.FADED))
	_menu.visible = true
	_player.menu_open = true

## The clipboard in the cab: what to take on at the rear depot.
func _open_cargo_menu(truck: Dictionary) -> void:
	if SectorSim.depot_distance(SectorSim.BACKLINE_DEPOT_POS, truck["id"]) > SectorSim.DEPOT_INTERACT_RADIUS_M:
		_say("You can choose a load at the rear depot.")
		return
	var items: Array = [["What the front lacks most", _load_truck.bind(""), true]]
	for kind in Stores.KINDS:
		var there := int(GameState.backline[kind])
		items.append(["%s (%d here)" % [Stores.LABELS[kind], there] if there > 0 else "%s: none here" % Stores.LABELS[kind], _load_truck.bind(kind), there > 0])
	_open_menu("Load the truck (%d of %d)" % [int(truck["cargo_crates"]), int(truck["cargo_capacity"])], items)

## What a man on foot can pick up at a dump or off a lorry.
func _open_crate_menu(from: Dictionary) -> void:
	var items: Array = []
	for kind in Stores.KINDS:
		var there := int(from["stock"].get(kind, 0))
		items.append(["%s (%d)" % [Stores.LABELS[kind], there] if there > 0 else "%s: none" % Stores.LABELS[kind], _take_crate.bind(kind), there > 0])
	_open_menu("Take a crate: %s" % from["name"], items)

func _take_crate(kind: String) -> void:
	_say(SectorSim.supply.take_crate(SectorSim.get_entity(SectorSim.possessed_entity_id), kind))
	get_tree().call_group("sound_bank", "play_local", "cloth", -6.0)
	_close_menu()

func _load_truck(kind: String) -> void:
	_say(SectorSim.transfer_truck_cargo(SectorSim.possessed_entity_id, kind))
	_close_menu()

func _close_menu() -> void:
	_menu.visible = false
	if _player != null:
		_player.menu_open = false

func _give_squad_order(i: int) -> void:
	var ent := SectorSim.get_entity(SectorSim.possessed_entity_id)
	var squad_id: String = ent["squad"]
	var here := Vector2(ent["pos"].x, ent["pos"].z)
	match i:
		0: SectorSim.issue_squad_order(squad_id, "HOLD", here, true)
		1: SectorSim.issue_squad_order(squad_id, "ADVANCE", _player.look_point(), true)
		2: SectorSim.order_suppress(squad_id, _player.look_point())
		3: _dig_in(squad_id, here)
		4: SectorSim.issue_squad_order(squad_id, "FOLLOW", here, true)
		5: SectorSim.issue_squad_order(squad_id, "FALLBACK", here - (SectorSim.squads[squad_id]["facing"] as Vector2) * 60.0, true)
		6: SectorSim.toggle_hold_fire(squad_id)
		7: _dig_in(squad_id, here, "sandbags")
		8: _dig_in(squad_id, _player.look_point(60.0), "wire")
	var words: Array[String] = ["Hold here!", "Up there, move!", "Suppress that!", "Dig in here!", "On me!", "Fall back!", "Hold your fire." if bool(SectorSim.squads[squad_id].get("hold_fire", false)) else "Open fire!", "Get those bags up!", "Wire, over there!"]
	_say("\"%s\"" % words[i])
	_close_menu()

func _dig_in(squad_id: String, here: Vector2, kind: String = "trench") -> void:
	var side := (SectorSim.squads[squad_id]["facing"] as Vector2).orthogonal() * 7.0
	var problem := SectorSim.work_problem(kind, here - side, here + side)
	if not problem.is_empty():
		_say(problem)
		return
	SectorSim.place_work(kind, here - side, here + side)
	SectorSim.issue_squad_order(squad_id, "EXCAVATE", here, true)

# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	var ent := SectorSim.get_entity(SectorSim.possessed_entity_id)
	var on_foot := GameState.current_mode in [GameState.Mode.HQ_ON_FOOT, GameState.Mode.FIELD_PERSONA] and not _card.visible and not _folder.visible
	if _player != null:
		_player.menu_open = _menu.visible or _folder.visible
		_prompt.text = KeyBindings.shown(_player.get_interact_prompt()) if on_foot and not _sleeping else ""
		_dot.visible = on_foot and ent["kind"] == "infantry" and _player.weapon.aim < 0.3 and not _sleeping
	_feedback_timer -= delta
	_feedback.modulate.a = clampf(_feedback_timer, 0.0, 1.0)
	_guide.tick(_card.visible or _folder.visible or _menu.visible or _sleeping or _journey.busy)
	_watch_timer -= delta
	_watch.visible = _watch_timer > 0.0 and on_foot
	if _watch.visible:
		_watch_text.text = KeyBindings.shown(_pocket_check(ent))
	if SectorSim.relocation_ready() and GameState.current_mode == GameState.Mode.HQ_ON_FOOT and not _card.visible and not _sleeping:
		_journey.start(SectorSim.relocation["to"])
	_gun_card.tick(delta, on_foot and ent["kind"] == "artillery")
	_pain = maxf(0.0, _pain - delta * 0.7)
	var hurt := 1.0 - clampf(float(ent.get("health", 100.0)) / 75.0, 0.0, 1.0)
	_edge_material.set_shader_parameter("suppression", float(ent.get("suppression", 0.0)))
	_edge_material.set_shader_parameter("pain", clampf(_pain + hurt * 0.55, 0.0, 1.0))
	if _goap_panel.visible:
		var lines := AIDirector.get_summaries()
		lines.append("Last sound: " + _last_sound)
		_goap_text.text = "\n".join(lines)

func _pocket_check(ent: Dictionary) -> String:
	var lines: PackedStringArray = [GameState.get_formatted_clock()]
	match String(ent["kind"]):
		"truck":
			lines.append("Load: %s" % (Stores.describe(ent["cargo"]) if int(ent["cargo_crates"]) > 0 else "empty"))
			lines.append("Fuel: %s" % ("dry" if float(ent["fuel"]) <= 0.0 else ("low" if float(ent["fuel"]) < 0.25 else "plenty")))
			lines.append("Rear depot %.0f m, Forward Depot %.0f m" % [SectorSim.depot_distance(SectorSim.BACKLINE_DEPOT_POS, ent["id"]), SectorSim.depot_distance(SectorSim.FORWARD_DEPOT_POS, ent["id"])])
		"infantry":
			lines.append(WeaponView.ammo_feel(ent))
			lines.append(MedicalModel.describe(ent, GameState.medical_realism_level))
			if float(ent["fatigue"]) > 0.4:
				lines.append(HumanLayer.tiredness_word(ent).capitalize())
			if not String(ent["squad"]).is_empty():
				lines.append("%d men on their feet" % SectorSim.get_squad_members(ent["squad"]).size())
			lines.append("Grid %s, facing %03.0f°" % [SectorLayout.grid_ref(Vector2(ent["pos"].x, ent["pos"].z)), fposmod(-rad_to_deg(float(ent["yaw_rad"])), 360.0)])
	if not String(ent.get("carrying", "")).is_empty():
		lines.append("Carrying a crate: %s" % Stores.LABELS[ent["carrying"]].to_lower())
	lines.append(WarWords.objective())
	return "\n".join(lines)

func _say(text: String) -> void:
	_feedback.text = KeyBindings.shown(text)
	_feedback_timer = 4.0

func _on_radio(entry: Dictionary) -> void:
	# Heard only where there is a set: at HQ, or beside a squad leader's radio
	var ent := SectorSim.get_entity(SectorSim.possessed_entity_id)
	if SectorSim.resting or not (GameState.is_inside_hq or ent.get("role", "") == "Squad Leader" or ent["kind"] != "infantry"):
		return
	var line := PaperKit.label("%s: %s" % [entry["sender"], entry["text"]], 15, Color(0.96, 0.72, 0.60) if entry["priority"] in ["URGENT", "CASUALTY"] else PaperKit.CREAM, PaperKit.serif())
	line.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	line.add_theme_constant_override("shadow_outline_size", 5)
	_radio_box.add_child(line)
	while _radio_box.get_child_count() > RADIO_LINES:
		var old := _radio_box.get_child(0)
		_radio_box.remove_child(old)
		old.queue_free()
	get_tree().call_group("sound_bank", "play_local", "radio", -24.0)
	var tw := line.create_tween()
	tw.tween_interval(RADIO_SEC)
	tw.tween_property(line, "modulate:a", 0.0, 1.2)
	tw.tween_callback(line.queue_free)

func _on_sound_event(ev: Dictionary) -> void:
	# For the F3 inspector only: exact ranges on screen would leak intel (D12, D16)
	_last_sound = "%s ~%.0f m, %.0f Hz low-pass" % [ev.get("kind", "boom"), ev.get("distance_m", 0.0), ev.get("lowpass_hz", 1000.0)]

# ------------------------------------------------------------------ stations

func _on_mode_changed(mode: GameState.Mode) -> void:
	_close_menu()
	_map.visible = mode == GameState.Mode.MAP_TABLE
	_radio.visible = mode == GameState.Mode.RADIO_DESK
	_board.visible = mode == GameState.Mode.LOGISTICS_BOARD
	_desk.visible = mode == GameState.Mode.PERSONNEL_DESK
	_bunk.visible = mode == GameState.Mode.BUNK
	_radio_box.visible = not (mode in [GameState.Mode.RADIO_DESK, GameState.Mode.MAP_TABLE, GameState.Mode.LOGISTICS_BOARD, GameState.Mode.PERSONNEL_DESK])
	if _bunk.visible:
		_build_bunk()

func _build_bunk() -> void:
	_bunk_actions.clear()
	for c in _bunk_box.get_children():
		c.queue_free()
	_bunk_box.add_child(PaperKit.heading("Bunk"))
	_bunk_box.add_child(PaperKit.label("%s. The front keeps fighting while you sleep. Someone will wake you if the enemy reaches headquarters." % GameState.get_formatted_clock(), 14))
	for hours in [1.0, 4.0, 8.0]:
		var cb := _sleep.bind(hours)
		_bunk_actions.append(cb)
		_bunk_box.add_child(PaperKit.pick(_bunk_actions.size(), "Sleep %.0f hour%s" % [hours, "" if hours == 1.0 else "s"], cb))
	_bunk_box.add_child(PaperKit.pick(0, "Get up [Esc]", func() -> void: GameState.set_mode(GameState.Mode.HQ_ON_FOOT)))

## Sleeps in quarter-hour slices, one per frame, so the picture never freezes.
func _sleep(hours: float) -> void:
	if _sleeping:
		return
	_sleeping = true
	_bunk.visible = false
	var tw := create_tween()
	tw.tween_property(_black, "color:a", 1.0, 0.7)
	await tw.finished
	var woken := ""
	for i in range(int(hours * 4.0)):
		if not SectorSim.advance_rest(0.25):
			break
		_black_label.text = GameState.get_formatted_clock()
		await get_tree().process_frame
		if not SectorSim.sector_result.is_empty():
			break
		if SectorSim.hq_threat_sec > 0.0:
			woken = "Sir, wake up! They're at the wire!"
			break
	await get_tree().create_timer(0.5).timeout
	_black_label.text = ""
	_sleeping = false
	GameState.set_mode(GameState.Mode.HQ_ON_FOOT)
	create_tween().tween_property(_black, "color:a", 0.0, 1.0)
	_say(woken if not woken.is_empty() else "%s. %d fit for duty in the line." % [GameState.get_formatted_clock(), SectorSim.count_fit("friendly")])

# ------------------------------------------------------------------ cards, death and the end

func _dip() -> void:
	_black.color.a = 1.0
	create_tween().tween_property(_black, "color:a", 0.0, 0.55)

func _on_player_fell(_id: String, text: String) -> void:
	_black.color.a = 1.0
	_black_label.text = text
	_pain = 0.0
	var tw := create_tween()
	tw.tween_interval(2.6)
	tw.tween_callback(func() -> void: _black_label.text = "")
	tw.tween_property(_black, "color:a", 0.0, 1.2)

func _open_card(kind: String) -> void:
	_card_kind = kind
	_card_actions.clear()
	for c in _card_box.get_children():
		_card_box.remove_child(c)
		c.queue_free()
	_card.visible = true

func _close_card() -> void:
	_card.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if _card_kind == "end":
		SectorSim.start_new_sector()
		_show_orders()
	elif _war_is_over():
		_show_war_over()

func _war_is_over() -> bool:
	return SectorSim.theatre != null and not SectorSim.theatre.result.is_empty()

## Read on arrival in a sector, and again whenever the player takes it out with [O].
func _show_orders() -> void:
	if not (GameState.current_mode in [GameState.Mode.HQ_ON_FOOT, GameState.Mode.FIELD_PERSONA]):
		return
	_open_card("orders")
	_card_box.add_child(PaperKit.heading("Operation order", 24))
	_card_box.add_child(PaperKit.label(GameState.get_formatted_clock(), 13, PaperKit.FADED))
	_card_box.add_child(PaperKit.rule())
	_card_box.add_child(PaperKit.label("Take %s, east along the road. Get three men in, clear it, and hold it for ten minutes. Do not let them reach headquarters." % SectorLayout.VILLAGE_NAME, 16))
	if SectorSim.objective_phase() != "TAKE":
		_card_box.add_child(PaperKit.label(WarWords.objective(), 15, PaperKit.RED))
	var names: PackedStringArray = []
	var strengths: PackedStringArray = []
	for id in SectorSim.squad_ids("friendly"):
		names.append(SectorSim.squads[id]["name"])
		strengths.append(WarWords.squad(id))
	if SectorSim.squad_reports.is_empty():
		if SectorSim.base.active:
			_card_box.add_child(PaperKit.label((_nobody_words() if SectorSim.count_fit("friendly") == 0 else "You have %d men and no units. Decide at the personnel desk who fights, who builds and who carries. " % SectorSim.count_fit("friendly") if names.is_empty() else "%s formed. " % (" and ".join(names) + (" is" if names.size() == 1 else " are"))) + "Nobody can tell us how many of the enemy there are, where they lie or what they mean to do. Send men to look, and expect to be found.", 15))
		else:
			_card_box.add_child(PaperKit.label("%s hold the line on the ridge, %.0f m east. Two enemy squads face them. Expect them to probe us within minutes." % [" and ".join(names), snappedf(SectorLayout.ALPHA_START.x, 10.0)], 15))
	else:
		_card_box.add_child(PaperKit.label(". ".join(strengths) + ".", 15))
	if SectorSim.base.active:
		_card_box.add_child(PaperKit.label(WarWords.camp(), 14))
		var sites := SectorSim.base.sites()
		if not sites.is_empty():
			_card_box.add_child(PaperKit.label("Being built: %s." % ", ".join(sites.slice(0, 4).map(func(b: Dictionary) -> String: return "%s (%s)" % [String(b["label"]).to_lower(), MapTableView.state_of(b)])), 14))
	if SectorSim.theatre != null:
		_card_box.add_child(PaperKit.label("The war is won when %s, their capital, falls, or when their army has no men and no heart left. It is lost the same way. %s" % [SectorSim.theatre.sectors[TheatreSim.sector_id(SectorSim.theatre.cols - 1, SectorSim.theatre.capital_row)]["name"], WarWords.ground()], 15))
		var others := SectorSim.theatre.fronts_near(_our_row()).filter(func(id: String) -> bool: return id != SectorSim.theatre.active_id)
		for id in others.slice(0, FRONTS_TOLD):
			_card_box.add_child(PaperKit.label(WarWords.front(id) + ".", 14))
		if others.size() > FRONTS_TOLD:
			_card_box.add_child(PaperKit.label("%d more fronts are on the theatre sheet of the map table." % (others.size() - FRONTS_TOLD), 14, PaperKit.FADED))
	_card_box.add_child(PaperKit.label("%s %d crates of ammunition. When %s dry, the line stops shooting.%s" % ["Our dumps have" if SectorSim.base.active else "The Forward Depot has", SectorSim.base.near_ammo(), "they run" if SectorSim.base.active else "it runs", "" if SectorSim.supply.enabled else " No supply runs are ordered."], 14, PaperKit.RED if SectorSim.base.near_ammo() < (5 if SectorSim.base.active else 15) else PaperKit.INK))
	_card_box.add_child(PaperKit.label("[F] Put it down      [O] Read it again      [F1] Controls", 13, PaperKit.FADED))

## An army that came without a single man still has a camp, and may be sent some.
func _nobody_words() -> String:
	var problem: String = SectorSim.base.recruit_problem()
	return "You have no men yet. %s " % (problem if not problem.is_empty() else "Recruits are on their way and should be here within a few hours.")

## D6: opens after time away, before anything else can be touched.
func _show_sitrep(report: Dictionary) -> void:
	_open_card("sitrep")
	PersonnelDeskView.fill_sitrep(_card_box, report)
	_card_box.add_child(PaperKit.label("[F] Put it down", 13, PaperKit.FADED))

func _show_controls() -> void:
	if not (GameState.current_mode in [GameState.Mode.HQ_ON_FOOT, GameState.Mode.FIELD_PERSONA]):
		return
	_open_card("controls")
	_card_box.add_child(PaperKit.heading("Controls", 22))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 14)
	var rows: Array = KeyBindings.LIST.map(func(r: Array) -> Array: return [KeyBindings.name_of(r[0]), r[1]])
	rows.append_array([["Left mouse", "Fire"], ["Right mouse", "Aim"], ["Space", "Fire the howitzer"], ["Esc", "Step away, menu"], ["F3", "AI plans"]])
	for row in rows:
		var k := PaperKit.label(row[0], 14, PaperKit.RED)
		k.autowrap_mode = TextServer.AUTOWRAP_OFF
		grid.add_child(k)
		var v := PaperKit.label(row[1], 14)
		v.autowrap_mode = TextServer.AUTOWRAP_OFF
		grid.add_child(v)
	_card_box.add_child(grid)
	_card_box.add_child(PaperKit.label("[F] Close", 13, PaperKit.FADED))

const FRONTS_TOLD: int = 3
const PLACES_SHOWN: int = 6 # with "More places" they keep to the number keys and to the sheet (D16)

func _our_row() -> int:
	var th := SectorSim.theatre
	if th.sectors.has(th.active_id):
		return int(th.sectors[th.active_id]["row"])
	return th.left_row if th.left_row >= 0 else th.capital_row

func _on_decided(result: String, reason: String, from: int = 0) -> void:
	if _map.visible or _radio.visible or _bunk.visible or _board.visible or _desk.visible:
		GameState.set_mode(GameState.Mode.HQ_ON_FOOT)
	_open_card("end")
	_card_box.add_child(PaperKit.heading("Sector won" if result == "victory" else "Sector lost", 28))
	_card_box.add_child(PaperKit.label(GameState.get_formatted_clock(), 13, PaperKit.FADED))
	_card_box.add_child(PaperKit.rule())
	_card_box.add_child(PaperKit.label(reason, 17))
	_card_box.add_child(PaperKit.label("Our losses: %d.  Theirs: %d." % [int(SectorSim.losses["friendly"]), int(SectorSim.losses["enemy"])], 15))
	if SectorSim.theatre == null:
		_card_box.add_child(PaperKit.label("[F] Start the sector again", 14, PaperKit.RED))
		return
	var th := SectorSim.theatre
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not th.result.is_empty():
		_show_war_over()
		return
	_card_box.add_child(PaperKit.label(WarWords.ground(), 15))
	_card_box.add_child(PaperKit.label("The front has moved. Where should headquarters go?" if result == "victory" else "We have to get out. Where should headquarters go?", 15))
	var places := th.fronts_near(_our_row())
	for id in places.slice(from, from + PLACES_SHOWN):
		_card_pick(WarWords.front(id), func() -> void:
			_card.visible = false
			_journey.start(id))
	if places.size() > PLACES_SHOWN:
		var next := from + PLACES_SHOWN if from + PLACES_SHOWN < places.size() else 0
		_card_pick("Places further away" if next > 0 else "Back to the nearest places", _on_decided.bind(result, reason, next))

func _card_pick(text: String, callback: Callable) -> void:
	_card_actions.append(callback)
	_card_box.add_child(PaperKit.wrapped(PaperKit.pick(_card_actions.size(), text, callback)))

## The deciding blow fell in a sector the player was not in.
func _war_over_elsewhere() -> void:
	if not _card.visible:
		if not (GameState.current_mode in [GameState.Mode.HQ_ON_FOOT, GameState.Mode.FIELD_PERSONA]):
			GameState.set_mode(GameState.Mode.HQ_ON_FOOT)
		_show_war_over()

## D7: the capital has fallen, or one side has no men and no will left.
func _show_war_over() -> void:
	var th := SectorSim.theatre
	_open_card("war_over")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_card_box.add_child(PaperKit.heading("The war is won" if th.result == "victory" else "The war is lost", 28))
	_card_box.add_child(PaperKit.label(GameState.get_formatted_clock(), 13, PaperKit.FADED))
	_card_box.add_child(PaperKit.rule())
	_card_box.add_child(PaperKit.label(th.reason, 17))
	for line in WarWords.totals():
		_card_box.add_child(PaperKit.label(line, 15))
	_card_box.add_child(PaperKit.rule())
	for entry in th.chronicle.slice(-7):
		_card_box.add_child(PaperKit.label("%s  %s" % [entry["clock"], entry["text"]], 13, PaperKit.FADED))
	_card_pick("Begin a new war", func() -> void:
		_card.visible = false
		_folder.open(true))
	_card_pick("Open the campaign folder", func() -> void:
		_card.visible = false
		_folder.open())
