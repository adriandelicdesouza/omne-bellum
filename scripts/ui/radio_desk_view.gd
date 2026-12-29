class_name RadioDeskView
extends Control
## Field telephone and wireless (D2, D3, D12): answer calls for help, take over a post in the field,
## and read the message log.

var _actions: Array[Callable] = []
var _calls: VBoxContainer
var _log: VBoxContainer
var _note: String = ""
var _posts_from: int = 0
var _refresh_in: float = 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.025, 0.02, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	_calls = _sheet(0.06, 0.47, "Calls")
	_log = _sheet(0.50, 0.94, "Message log")
	visibility_changed.connect(func() -> void:
		if visible:
			_note = ""
			_rebuild())

func _sheet(left: float, right: float, node_name: String) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.name = node_name
	panel.anchor_left = left
	panel.anchor_right = right
	panel.anchor_top = 0.09
	panel.anchor_bottom = 0.91
	panel.add_theme_stylebox_override("panel", PaperKit.sheet(PaperKit.PAPER, 22))
	add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	return box

func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_in -= delta
	if _refresh_in <= 0.0:
		_refresh_in = 0.5
		_rebuild()

func handle_key(event: InputEvent) -> bool:
	return PaperKit.press_number(event, _actions)

func _pick(text: String, callback: Callable, enabled: bool = true) -> void:
	_actions.append(callback if enabled else Callable())
	_calls.add_child(PaperKit.pick(_actions.size(), text, callback, enabled))

func _rebuild() -> void:
	_actions.clear()
	for box in [_calls, _log]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	_calls.add_child(PaperKit.heading(EraLoader.desk_name()))
	_calls.add_child(PaperKit.label(GameState.get_formatted_clock(), 13, PaperKit.FADED))
	_calls.add_child(PaperKit.rule())
	# Two calls at a time and at most four posts, so everything stays inside nine entries
	if SectorSim.support_requests.is_empty():
		_calls.add_child(PaperKit.label("No calls waiting.", 14, PaperKit.FADED))
	for req in SectorSim.support_requests.slice(0, 2):
		var id := int(req["id"])
		_calls.add_child(PaperKit.label("%s: \"%s\"" % [SectorSim.squads[req["squad"]]["name"], req["text"]], 14, PaperKit.RED))
		_pick("Yes, send it" if req["kind"] == "fire" else "Yes, pull back", _answer.bind(id, true))
		_pick("No, hold on", _answer.bind(id, false))
	_calls.add_child(PaperKit.rule())
	_calls.add_child(PaperKit.label("Take over in the field", 14, PaperKit.FADED))
	var posts := _posts()
	if _posts_from >= posts.size():
		_posts_from = 0
	var room := 4 if posts.size() <= 4 else 3
	for post in posts.slice(_posts_from, _posts_from + room):
		_pick(post[0], func() -> void: SectorSim.swap_to_entity(post[1]), not String(post[1]).is_empty())
	if posts.size() > room:
		_pick("More posts (%d in all)" % posts.size(), func() -> void:
			_posts_from += room
			_rebuild())
	var known := not SectorSim.perceived_contacts.is_empty()
	var shells := GameState.artillery_shell_crates
	_pick("Fire on the newest sighting (%d shells)" % shells if known else "Fire mission: nothing sighted", func() -> void:
		_note = SectorSim.order_fire_mission()
		GameState.post_radio("Battery 1", _note, "FIRE", SectorLayout.grid_ref(SectorLayout.GUN_PIT))
		_rebuild(), known and shells > 0)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_calls.add_child(gap)
	if not _note.is_empty():
		_calls.add_child(PaperKit.label(_note, 13, PaperKit.BLUE))
	_calls.add_child(PaperKit.pick(0, "Step away [Esc]", func() -> void: GameState.set_mode(GameState.Mode.HQ_ON_FOOT)))

	_log.add_child(PaperKit.heading("Message log"))
	_log.add_child(PaperKit.rule())
	for i in range(mini(GameState.radio_queue.size(), 13)):
		var msg: Dictionary = GameState.radio_queue[i]
		var urgent: bool = msg["priority"] in ["URGENT", "CASUALTY", "CONTACT"]
		_log.add_child(PaperKit.label("%s, %s: %s" % [msg["sender"], msg["grid"], msg["text"]], 13, PaperKit.RED if urgent else PaperKit.INK))

## Everybody the Commander can change places with: [label, entity id or ""].
func _posts() -> Array:
	var out: Array = []
	for squad_id in SectorSim.squad_ids("friendly"):
		var leader := SectorSim.get_squad_leader(squad_id)
		var title: String = SectorSim.squads[squad_id]["name"]
		out.append(["%s squad leader" % title if not leader.is_empty() else "%s: nobody left" % title, leader.get("id", "")])
	for ent in SectorSim.base.lorries() + SectorSim.base.guns():
		out.append([ent["display_name"], ent["id"]])
	for squad_id in SectorSim.base.formations():
		if not Formations.is_line(SectorSim.squads[squad_id]):
			var men := SectorSim.get_squad_members(squad_id)
			if not men.is_empty():
				out.append(["A man of %s" % SectorSim.squads[squad_id]["name"], men[0]["id"]])
	return out

func _answer(id: int, approve: bool) -> void:
	_note = SectorSim.answer_support_request(id, approve)
	_rebuild()
