class_name DiegeticHUD
extends CanvasLayer
## Ultra-minimal diegetic HUD + HQ Station overlays (Map Table, Radio Desk, Bunk)
## + toggleable F3 GOAP Plan Inspector.

@export var player_path: NodePath

var _player: PlayerController
var _prompt_label: Label
var _watch_label: Label
var _rumble_label: Label
var _station_panel: PanelContainer
var _station_title: Label
var _station_body: VBoxContainer
var _goap_panel: PanelContainer
var _goap_text: Label
var _watch_timer: float = 0.0
var _rumble_timer: float = 0.0

func _ready() -> void:
	_player = get_node_or_null(player_path) as PlayerController
	_build_ui()
	GameState.mode_changed.connect(_on_mode_changed)
	AudioAcoustics.sound_event_arrived.connect(_on_sound_event)

func _build_ui() -> void:
	# Center subtle interaction prompt
	_prompt_label = Label.new()
	_prompt_label.anchor_left = 0.5
	_prompt_label.anchor_right = 0.5
	_prompt_label.anchor_top = 0.62
	_prompt_label.anchor_bottom = 0.62
	_prompt_label.offset_left = -180
	_prompt_label.offset_right = 180
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_prompt_label)

	# Temporary pocket watch readout (press T)
	_watch_label = Label.new()
	_watch_label.position = Vector2(20, 20)
	_watch_label.visible = false
	add_child(_watch_label)

	# Subtle acoustic event hint (distant artillery boom)
	_rumble_label = Label.new()
	_rumble_label.position = Vector2(20, 52)
	_rumble_label.modulate = Color(0.85, 0.85, 0.78, 0.85)
	_rumble_label.visible = false
	add_child(_rumble_label)

	# HQ Station overlay panel (only visible when interacting with Map/Radio/Bunk)
	_station_panel = PanelContainer.new()
	_station_panel.anchor_left = 0.12
	_station_panel.anchor_right = 0.88
	_station_panel.anchor_top = 0.12
	_station_panel.anchor_bottom = 0.88
	_station_panel.visible = false
	add_child(_station_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	_station_panel.add_child(margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 12)
	margin.add_child(root_vbox)

	_station_title = Label.new()
	_station_title.add_theme_font_size_override("font_size", 22)
	root_vbox.add_child(_station_title)

	_station_body = VBoxContainer.new()
	_station_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_station_body.add_theme_constant_override("separation", 10)
	root_vbox.add_child(_station_body)

	var close_btn := Button.new()
	close_btn.text = "Step Away [Esc]"
	close_btn.pressed.connect(func() -> void: GameState.set_mode(GameState.Mode.HQ_ON_FOOT))
	root_vbox.add_child(close_btn)

	# F3 GOAP Plan Inspector
	_goap_panel = PanelContainer.new()
	_goap_panel.anchor_left = 0.60
	_goap_panel.anchor_right = 0.98
	_goap_panel.anchor_top = 0.02
	_goap_panel.anchor_bottom = 0.42
	_goap_panel.visible = false
	add_child(_goap_panel)

	_goap_text = Label.new()
	_goap_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_goap_panel.add_child(_goap_text)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("check_watch"):
		_watch_timer = 4.0
		_watch_label.visible = true
	if event.is_action_pressed("toggle_goap_debug"):
		_goap_panel.visible = not _goap_panel.visible

func _process(delta: float) -> void:
	if _player != null:
		_prompt_label.text = _player.get_interact_prompt()

	if _watch_timer > 0.0:
		_watch_timer -= delta
		var inside_str := "Dugout HQ (Occluded)" if GameState.is_inside_hq else "Exterior"
		_watch_label.text = "%s  |  %.0fx  |  %s  |  Era: %s" % [
			GameState.get_formatted_clock(),
			GameState.time_speed,
			inside_str,
			EraLoader.active_era.get("display_name", "WW2")
		]
		if _watch_timer <= 0.0:
			_watch_label.visible = false

	if _rumble_timer > 0.0:
		_rumble_timer -= delta
		if _rumble_timer <= 0.0:
			_rumble_label.visible = false

	if _goap_panel.visible:
		var lines: PackedStringArray = ["GOAP PLAN INSPECTOR [F3]"]
		for node in get_tree().get_nodes_in_group("goap_agents"):
			if node is GoapAgent:
				lines.append(node.get_debug_summary())
		_goap_text.text = "\n".join(lines)

func _on_sound_event(ev: Dictionary) -> void:
	_rumble_label.text = "Distant %s (~%.0fm | LPF %.0f Hz | %s)" % [
		ev.get("kind", "boom"),
		ev.get("distance_m", 0.0),
		ev.get("lowpass_hz", 1000.0),
		"Muffled" if ev.get("occluded", false) else "Clear"
	]
	_rumble_label.visible = true
	_rumble_timer = 3.2

func _on_mode_changed(new_mode: GameState.Mode) -> void:
	for c in _station_body.get_children():
		c.queue_free()

	if new_mode == GameState.Mode.HQ_ON_FOOT or new_mode == GameState.Mode.FIELD_PERSONA:
		_station_panel.visible = false
		return

	_station_panel.visible = true
	match new_mode:
		GameState.Mode.MAP_TABLE:
			_station_title.text = "Operations Map Table — Normandy Sector (2km x 2km)"
			_populate_map_table()
		GameState.Mode.RADIO_DESK:
			_station_title.text = "Field Phone / Radio Desk"
			_populate_radio_desk()
		GameState.Mode.BUNK:
			_station_title.text = "Commander's Bunk & Desk"
			_populate_bunk()

func _populate_map_table() -> void:
	var info := Label.new()
	info.text = "%s   |   Backline Ammo: %d   |   Forward Depot: %d   |   105mm Shells: %d" % [
		GameState.get_formatted_clock(),
		GameState.backline_ammo_crates,
		GameState.forward_ammo_crates,
		GameState.artillery_shell_crates
	]
	_station_body.add_child(info)

	var speed_row := HBoxContainer.new()
	for s in [0.0, 1.0, 2.0, 4.0]:
		var btn := Button.new()
		btn.text = "Pause" if s == 0.0 else "%.0fx" % s
		btn.pressed.connect(func() -> void: GameState.set_time_speed(s))
		speed_row.add_child(btn)
	_station_body.add_child(speed_row)

	var order_btn := Button.new()
	order_btn.text = "Issue Standing Order: Keep Forward Depot at 40 Ammo Crates"
	order_btn.pressed.connect(func() -> void:
		GameState.post_radio("Quartermaster", "Standing order logged: prioritizing ammo convoy to Forward Depot.", "LOGI", "B3")
	)
	_station_body.add_child(order_btn)

func _populate_radio_desk() -> void:
	for msg in GameState.radio_queue:
		var lbl := Label.new()
		lbl.text = "[%s] %s (%s): %s" % [msg["priority"], msg["sender"], msg["grid"], msg["text"]]
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_station_body.add_child(lbl)

	var ping_btn := Button.new()
	ping_btn.text = "Test Fire Mission Request (Grid C4)"
	ping_btn.pressed.connect(func() -> void:
		if GameState.artillery_shell_crates > 0:
			GameState.artillery_shell_crates -= 1
			AudioAcoustics.queue_world_sound("105mm_impact", Vector3(680.0, 0.0, -140.0), 1.0)
			GameState.post_radio("Battery 1", "Shot out. 3s-interval impact expected at C4. (%d crates left)" % GameState.artillery_shell_crates, "FIRE", "C4")
			_on_mode_changed(GameState.Mode.RADIO_DESK)
	)
	_station_body.add_child(ping_btn)

func _populate_bunk() -> void:
	var note := Label.new()
	note.text = "Rest to recover fatigue and advance campaign time.\n(Human Layer toggle: %s | Letters waiting: 1)" % ("ON" if GameState.human_layer_enabled else "OFF")
	_station_body.add_child(note)

	var sleep_btn := Button.new()
	sleep_btn.text = "Sleep 4 Hours"
	sleep_btn.pressed.connect(func() -> void:
		GameState.sim_seconds += 4.0 * 3600.0
		GameState.post_radio("Night Watch", "Quiet night on the hedgerow line. One light probe repelled.", "SITREP", "C4")
		GameState.set_mode(GameState.Mode.HQ_ON_FOOT)
	)
	_station_body.add_child(sleep_btn)
