class_name DiegeticHUD
extends CanvasLayer
## Ultra-minimal diegetic HUD (D16) + HQ Station overlays (Map Table, Radio Desk, Bunk)
## with 1-9 number-key pick lists (<= 9 options) + F3 GOAP Plan Inspector (D19).

@export var player_path: NodePath

var _player: PlayerController
var _suppression_rect: ColorRect
var _prompt_label: Label
var _watch_label: Label
var _rumble_label: Label
var _feedback_label: Label
var _station_panel: PanelContainer
var _station_title: Label
var _station_body: VBoxContainer
var _goap_panel: PanelContainer
var _goap_text: Label
var _watch_timer: float = 0.0
var _rumble_timer: float = 0.0
var _feedback_timer: float = 0.0
var _hotkey_actions: Array[Callable] = []

func _ready() -> void:
	_player = get_node_or_null(player_path) as PlayerController
	_build_ui()
	GameState.mode_changed.connect(_on_mode_changed)
	GameState.radio_message_added.connect(_on_radio_added)
	AudioAcoustics.sound_event_arrived.connect(_on_sound_event)
	SectorSim.trench_updated.connect(func(_id: String, _bp: Dictionary) -> void: _refresh_if_station_open())
	SectorSim.intel_updated.connect(func(_c: Dictionary) -> void: _refresh_if_station_open())
	SectorSim.logistics_updated.connect(_refresh_if_station_open)
	if _player != null:
		_player.status_feedback.connect(_show_feedback)

func _build_ui() -> void:
	# Subtle suppression edge tint (diegetic feedback, invisible at 0 suppression)
	_suppression_rect = ColorRect.new()
	_suppression_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_suppression_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_suppression_rect.color = Color(0.06, 0.05, 0.05, 0.0)
	add_child(_suppression_rect)

	# Center subtle interaction prompt
	_prompt_label = Label.new()
	_prompt_label.anchor_left = 0.5
	_prompt_label.anchor_right = 0.5
	_prompt_label.anchor_top = 0.64
	_prompt_label.anchor_bottom = 0.64
	_prompt_label.offset_left = -320
	_prompt_label.offset_right = 320
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_prompt_label)

	# Temporary pocket watch / convoy manifest / artillery firing card readout (press T)
	_watch_label = Label.new()
	_watch_label.position = Vector2(20, 20)
	_watch_label.visible = false
	add_child(_watch_label)

	# Subtle acoustic event hint (distant artillery boom)
	_rumble_label = Label.new()
	_rumble_label.position = Vector2(20, 72)
	_rumble_label.modulate = Color(0.85, 0.85, 0.78, 0.85)
	_rumble_label.visible = false
	add_child(_rumble_label)

	# Temporary action feedback line (fades out cleanly)
	_feedback_label = Label.new()
	_feedback_label.position = Vector2(20, 98)
	_feedback_label.modulate = Color(0.92, 0.90, 0.80, 0.92)
	_feedback_label.visible = false
	add_child(_feedback_label)

	# HQ Station overlay panel (only visible when interacting with Map/Radio/Bunk)
	_station_panel = PanelContainer.new()
	_station_panel.anchor_left = 0.08
	_station_panel.anchor_right = 0.92
	_station_panel.anchor_top = 0.08
	_station_panel.anchor_bottom = 0.92
	_station_panel.visible = false
	add_child(_station_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	_station_panel.add_child(margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 10)
	margin.add_child(root_vbox)

	_station_title = Label.new()
	_station_title.add_theme_font_size_override("font_size", 21)
	root_vbox.add_child(_station_title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(scroll)

	_station_body = VBoxContainer.new()
	_station_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_station_body.add_theme_constant_override("separation", 8)
	scroll.add_child(_station_body)

	var close_btn := Button.new()
	close_btn.text = "Step away [Esc]"
	close_btn.pressed.connect(func() -> void: GameState.set_mode(GameState.Mode.HQ_ON_FOOT))
	root_vbox.add_child(close_btn)

	# F3 GOAP Plan Inspector
	_goap_panel = PanelContainer.new()
	_goap_panel.anchor_left = 0.54
	_goap_panel.anchor_right = 0.99
	_goap_panel.anchor_top = 0.02
	_goap_panel.anchor_bottom = 0.48
	_goap_panel.visible = false
	add_child(_goap_panel)

	_goap_text = Label.new()
	_goap_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_goap_panel.add_child(_goap_text)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("check_watch"):
		_watch_timer = 4.5
		_watch_label.visible = true
	if event.is_action_pressed("toggle_goap_debug"):
		_goap_panel.visible = not _goap_panel.visible

	# 1-9 number-key shortcuts when a station pick list is open (<= 9 entries rule)
	if _station_panel.visible and event is InputEventKey and event.pressed and not event.echo:
		var kc: int = event.keycode if event.keycode != 0 else event.physical_keycode
		if kc >= KEY_1 and kc <= KEY_9:
			var idx := kc - KEY_1
			if idx >= 0 and idx < _hotkey_actions.size():
				_hotkey_actions[idx].call()
				get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	if _player != null:
		_prompt_label.text = _player.get_interact_prompt()

	var ent := SectorSim.get_entity(SectorSim.possessed_entity_id)
	var supp := float(ent.get("suppression", 0.0))
	_suppression_rect.color.a = lerpf(_suppression_rect.color.a, clampf(supp * 0.42, 0.0, 0.42), delta * 6.0)

	if _watch_timer > 0.0:
		_watch_timer -= delta
		_watch_label.text = _format_diegetic_check(ent)
		if _watch_timer <= 0.0:
			_watch_label.visible = false

	if _rumble_timer > 0.0:
		_rumble_timer -= delta
		if _rumble_timer <= 0.0:
			_rumble_label.visible = false

	if _feedback_timer > 0.0:
		_feedback_timer -= delta
		if _feedback_timer <= 0.0:
			_feedback_label.visible = false

	if _goap_panel.visible:
		var lines: PackedStringArray = [
			"GOAP PLAN INSPECTOR [F3]  |  Possessed: %s" % SectorSim.possessed_entity_id
		]
		for node in get_tree().get_nodes_in_group("goap_agents"):
			if node is GoapAgent:
				lines.append(node.get_debug_summary())
		var tr := SectorSim.get_entity("logi_truck_1")
		if not tr.is_empty():
			lines.append("[Logi Truck 2.5t | %s] Order: %s | Crates: %d/%d | Grace: %.1fs" % [
				String(tr.get("controller", "AI")),
				String(tr.get("order", "PARKED")),
				int(tr.get("cargo_crates", 0)),
				int(tr.get("cargo_capacity", 10)),
				float(tr.get("handoff_grace_sec", 0.0))
			])
		_goap_text.text = "\n".join(lines)

func _format_diegetic_check(ent: Dictionary) -> String:
	var inside_str := "Dugout HQ (Occluded)" if GameState.is_inside_hq else "Exterior"
	var header := "%s  |  %.0fx  |  %s  |  Persona: %s" % [
		GameState.get_formatted_clock(),
		GameState.time_speed,
		inside_str,
		String(ent.get("display_name", "Commander"))
	]
	var kind := String(ent.get("kind", "infantry"))
	if kind == "truck":
		var pos: Vector3 = ent.get("pos", Vector3.ZERO)
		return "%s\nConvoy manifest: %d/%d ammo crates  |  Backline %.0fm W  |  Forward Depot %.0fm E" % [
			header,
			int(ent.get("cargo_crates", 0)),
			int(ent.get("cargo_capacity", 10)),
			pos.distance_to(SectorSim.BACKLINE_DEPOT_POS),
			pos.distance_to(SectorSim.FORWARD_DEPOT_POS)
		]
	if kind == "artillery":
		var imp := SectorSim.compute_gun_impact_point("gun_105mm_1")
		return "%s\n105mm firing card: Azimuth %03.0f°  |  Range %.0fm  |  Breech: %s  |  Pit shells: %d\nEst. splash grid: (%.0fm E, %.0fm S)  |  Ref: East Hedgerow ~085° / 68m, Deep Battery ~077° / 676m" % [
			header,
			float(ent.get("azimuth_deg", 85.0)),
			float(ent.get("range_m", 68.0)),
			"LOADED" if bool(ent.get("breech_loaded", false)) else "EMPTY",
			GameState.artillery_shell_crates,
			imp.x,
			imp.z
		]
	return header

func _show_feedback(msg: String) -> void:
	_feedback_label.text = msg
	_feedback_label.visible = true
	_feedback_timer = 4.0

func _on_sound_event(ev: Dictionary) -> void:
	_rumble_label.text = "Distant %s (~%.0fm | LPF %.0f Hz | %s)" % [
		ev.get("kind", "boom"),
		ev.get("distance_m", 0.0),
		ev.get("lowpass_hz", 1000.0),
		"Muffled" if ev.get("occluded", false) else "Clear"
	]
	_rumble_label.visible = true
	_rumble_timer = 3.2

func _on_radio_added(_entry: Dictionary) -> void:
	if GameState.current_mode == GameState.Mode.RADIO_DESK:
		_on_mode_changed(GameState.Mode.RADIO_DESK)

func _refresh_if_station_open() -> void:
	if GameState.current_mode in [GameState.Mode.MAP_TABLE, GameState.Mode.RADIO_DESK]:
		_on_mode_changed(GameState.current_mode)

func _register_pick_button(parent: Node, label_text: String, callback: Callable, enabled: bool = true, disabled_reason: String = "") -> Button:
	var slot_num := _hotkey_actions.size() + 1
	var btn := Button.new()
	if slot_num <= 9:
		btn.text = "[%d] %s" % [slot_num, label_text]
		if enabled:
			_hotkey_actions.append(callback)
		else:
			_hotkey_actions.append(func() -> void: pass)
	else:
		btn.text = label_text

	btn.disabled = not enabled
	if not enabled and not disabled_reason.is_empty():
		btn.text += " (%s)" % disabled_reason
	else:
		btn.pressed.connect(callback)
	parent.add_child(btn)
	return btn

func _on_mode_changed(new_mode: GameState.Mode) -> void:
	_hotkey_actions.clear()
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
			_station_title.text = "Field Phone / Radio Desk & Role Handoff"
			_populate_radio_desk()
		GameState.Mode.BUNK:
			_station_title.text = "Commander's Bunk & Personnel Desk"
			_populate_bunk()

func _populate_map_table() -> void:
	var info := Label.new()
	info.text = "%s   |   Speed: %.0fx   |   Backline Ammo: %d   |   Forward Depot: %d   |   105mm Shells: %d   |   Craters: %d" % [
		GameState.get_formatted_clock(),
		GameState.time_speed,
		GameState.backline_ammo_crates,
		GameState.forward_ammo_crates,
		GameState.artillery_shell_crates,
		SectorSim.craters.size()
	]
	_station_body.add_child(info)

	var speed_row := HBoxContainer.new()
	speed_row.add_theme_constant_override("separation", 8)
	for s in [0.0, 1.0, 2.0, 4.0]:
		var btn := Button.new()
		btn.text = "Pause" if s == 0.0 else "%.0fx" % s
		btn.pressed.connect(func() -> void:
			GameState.set_time_speed(s)
			_on_mode_changed(GameState.Mode.MAP_TABLE)
		)
		speed_row.add_child(btn)
	_station_body.add_child(speed_row)

	# Symmetric fog-of-war intel section (D12)
	var intel_lbl := Label.new()
	if SectorSim.perceived_contacts.is_empty():
		intel_lbl.text = "Known enemy intel (comms latency %.0fs): No confirmed contacts yet — probe east to spot." % EraLoader.get_comms_latency_sec()
	else:
		var parts: PackedStringArray = []
		for cid in SectorSim.perceived_contacts.keys():
			var c: Dictionary = SectorSim.perceived_contacts[cid]
			var rp: Vector3 = c["reported_pos"]
			parts.append("%s at (%.0fm E, %.0fm S) via %s [%s]" % [
				c["display_name"], rp.x, rp.z, c["spotter"], c["reported_clock"]
			])
		intel_lbl.text = "Known enemy intel: " + "  |  ".join(parts)
	intel_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_station_body.add_child(intel_lbl)

	# Trench blueprints (keys 1-3)
	var trench_hdr := Label.new()
	trench_hdr.text = "Trench blueprints (keys 1–9 pick any option):"
	_station_body.add_child(trench_hdr)

	var trench_row := HBoxContainer.new()
	trench_row.add_theme_constant_override("separation", 8)
	var slots := [
		{"id": "ridge_north", "label": "North ridge trench", "pos": Vector3(44.5, 0.0, -7.0)},
		{"id": "ridge_center", "label": "Center sunken cut", "pos": Vector3(44.5, 0.0, 0.0)},
		{"id": "ridge_south", "label": "South hedgerow trench", "pos": Vector3(44.5, 0.0, 7.0)}
	]
	for sl in slots:
		var tid: String = sl["id"]
		var lbl: String = sl["label"]
		var tpos: Vector3 = sl["pos"]
		var exists := SectorSim.trenches.has(tid)
		var reason := ""
		if exists:
			var bp: Dictionary = SectorSim.trenches[tid]
			reason = "excavated" if bool(bp["excavated"]) else "%d%% dug" % int(round(float(bp["progress"]) * 100.0))
		var sketch_cb := func() -> void:
			SectorSim.place_trench_blueprint(tid, lbl, tpos, 9.0)
			_issue_friendly_order("EXCAVATE", Vector3(tpos.x - 1.2, 0.9, tpos.z - 2.0), Vector3(tpos.x - 1.2, 0.9, tpos.z + 2.0), "Alpha Squad assigned to excavate %s." % lbl)
		_register_pick_button(trench_row, "Sketch " + lbl, sketch_cb, not exists, reason)
	_station_body.add_child(trench_row)

	# Alpha Squad tactical orders (keys 4-6)
	var order_hdr := Label.new()
	order_hdr.text = "Alpha Squad orders:"
	_station_body.add_child(order_hdr)

	var order_row := HBoxContainer.new()
	order_row.add_theme_constant_override("separation", 8)
	_register_pick_button(order_row, "Hold ridge berm", func() -> void:
		_issue_friendly_order("HOLD", Vector3(43.0, 0.9, -3.5), Vector3(43.0, 0.9, 3.5), "Alpha Squad holding ridge berm.")
	)
	_register_pick_button(order_row, "Fall back to HQ yard", func() -> void:
		_issue_friendly_order("FALLBACK", Vector3(11.0, 0.9, -2.5), Vector3(11.0, 0.9, 2.5), "Alpha Squad falling back to HQ yard.")
	)
	_register_pick_button(order_row, "Advance east (recon probe)", func() -> void:
		_issue_friendly_order("ADVANCE", Vector3(52.0, 0.9, -2.0), Vector3(52.0, 0.9, 3.0), "Alpha Squad probing east hedgerow for enemy contacts.")
	)
	_station_body.add_child(order_row)

	for node in get_tree().get_nodes_in_group("goap_agents"):
		if node is GoapAgent and node.faction == "friendly":
			var status := Label.new()
			status.text = "  • %s (%s) — %s | Goal: %s (%.1fm)" % [
				node.unit_name, node.role, node.active_order, node.active_goal, node.get_distance_to_order()
			]
			_station_body.add_child(status)

	# Logistics standing order & direct role swap shortcuts (keys 7-9)
	var logi_hdr := Label.new()
	var tr := SectorSim.get_entity("logi_truck_1")
	logi_hdr.text = "Logistics & role handoff (Truck: %s, %d/%d crates):" % [
		String(tr.get("order", "PARKED")),
		int(tr.get("cargo_crates", 0)),
		int(tr.get("cargo_capacity", 10))
	]
	_station_body.add_child(logi_hdr)

	var logi_row := HBoxContainer.new()
	logi_row.add_theme_constant_override("separation", 8)
	var policy_text := "Disable standing convoy order" if SectorSim.standing_order_enabled else "Standing order: keep Forward Depot at 40 crates"
	_register_pick_button(logi_row, policy_text, func() -> void:
		SectorSim.set_standing_logistics_order(not SectorSim.standing_order_enabled, 40)
		_on_mode_changed(GameState.Mode.MAP_TABLE)
	)
	_register_pick_button(logi_row, "Swap into Logi Truck 2.5t", func() -> void:
		SectorSim.swap_to_entity("logi_truck_1")
	)
	_register_pick_button(logi_row, "Swap into 105mm Howitzer #1", func() -> void:
		SectorSim.swap_to_entity("gun_105mm_1")
	)
	_station_body.add_child(logi_row)

func _issue_friendly_order(order_name: String, pos_a: Vector3, pos_b: Vector3, radio_text: String) -> void:
	var idx := 0
	for node in get_tree().get_nodes_in_group("goap_agents"):
		if node is GoapAgent and node.faction == "friendly":
			node.assign_order(order_name, pos_a if idx == 0 else pos_b)
			idx += 1
	GameState.post_radio("Command", radio_text, "ORDER", "C4")
	_on_mode_changed(GameState.Mode.MAP_TABLE)

func _populate_radio_desk() -> void:
	var swap_hdr := Label.new()
	swap_hdr.text = "Seamless role handoff (keys 1–5 swap into field unit; press [H] in field to return):"
	_station_body.add_child(swap_hdr)

	var swap_row := HBoxContainer.new()
	swap_row.add_theme_constant_override("separation", 8)
	_register_pick_button(swap_row, "Swap: Alpha-1 SL", func() -> void: SectorSim.swap_to_entity("alpha_1_sl"))
	_register_pick_button(swap_row, "Swap: Alpha-2 MG", func() -> void: SectorSim.swap_to_entity("alpha_2_mg"))
	_register_pick_button(swap_row, "Swap: Logi Truck 2.5t", func() -> void: SectorSim.swap_to_entity("logi_truck_1"))
	_register_pick_button(swap_row, "Swap: 105mm Howitzer", func() -> void: SectorSim.swap_to_entity("gun_105mm_1"))
	var fire_cb := func() -> void:
		SectorSim.load_gun_shell("gun_105mm_1")
		var res := SectorSim.fire_gun("gun_105mm_1")
		GameState.post_radio("Battery 1", res, "FIRE", "C4")
	var has_shells := GameState.artillery_shell_crates > 0 or bool(SectorSim.get_entity("gun_105mm_1").get("breech_loaded", false))
	_register_pick_button(swap_row, "Approve battery fire mission (C4)", fire_cb, has_shells, "out of 105mm shells")
	_station_body.add_child(swap_row)

	var log_hdr := Label.new()
	log_hdr.text = "Filtered radio & field-phone log:"
	_station_body.add_child(log_hdr)

	var shown := mini(GameState.radio_queue.size(), 10)
	for i in range(shown):
		var msg: Dictionary = GameState.radio_queue[i]
		var lbl := Label.new()
		lbl.text = "[%s] %s (%s): %s" % [msg["priority"], msg["sender"], msg["grid"], msg["text"]]
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_station_body.add_child(lbl)

func _populate_bunk() -> void:
	var note := Label.new()
	note.text = "Rest to recover fatigue and advance campaign time.\n(Human Layer toggle: %s | Letters waiting: 1)" % ("ON" if GameState.human_layer_enabled else "OFF")
	_station_body.add_child(note)

	_register_pick_button(_station_body, "Sleep 4 hours (advance clock & sector simulation)", func() -> void:
		GameState.sim_seconds += 4.0 * 3600.0
		# Advance sector logistics/attrition in budgeted chunks without frame hitch
		for _i in range(12):
			SectorSim.step_simulation(30.0)
		GameState.post_radio("Night Watch", "4-hour watch complete along the Normandy hedgerow.", "SITREP", "C4")
		GameState.set_mode(GameState.Mode.HQ_ON_FOOT)
	)
