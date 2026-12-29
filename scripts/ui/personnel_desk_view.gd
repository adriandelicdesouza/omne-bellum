class_name PersonnelDeskView
extends Control
## The personnel desk (docs/02, docs/06): letters, the roll of the men, the casualty ledger and past
## sitreps. Everything it shows comes from SectorSim.people; answering a letter is a call into it.

const PAGES: Array[String] = ["Letters", "The men", "Losses", "Sitreps"]
const PER_PAGE: int = 5

var _actions: Array[Callable] = []
var _left: VBoxContainer
var _right: VBoxContainer
var _page: int = 0
var _from: int = 0
var _open_item: Variant = null
var _note: String = ""

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	PaperKit.dim(self)
	_left = PaperKit.panel(self, Rect2(0.05, 0.06, 0.40, 0.88), "List")
	_right = PaperKit.panel(self, Rect2(0.47, 0.06, 0.48, 0.88), "Sheet")
	visibility_changed.connect(func() -> void:
		if visible:
			_page = 0 if GameState.human_layer_enabled else 2
			_from = 0
			_open_item = null
			_note = ""
			_rebuild())

func handle_key(event: InputEvent) -> bool:
	if event.is_action_pressed("exit_station") and _open_item != null:
		_put_away()
		return true
	return PaperKit.press_number(event, _actions)

func _put_away() -> void:
	_open_item = null
	_note = ""
	_rebuild()

func _items() -> Array:
	match _page:
		0: return SectorSim.people.letters.filter(func(l: Dictionary) -> bool: return l["state"] != "archived")
		1: return SectorSim.people.roster()
		2:
			var out: Array = SectorSim.people.ledger.duplicate()
			out.reverse()
			return out
	return SectorSim.sitreps

func _title(item: Dictionary) -> String:
	match _page:
		0: return "%s%s" % ["" if item["state"] != "new" else "* ", item["subject"]]
		1: return "%s, %s. %s" % [item["person"], item["display_name"], "At the aid post" if item["status"] == "down" else HumanLayer.tiredness_word(item).capitalize()]
		2: return "%s, %s" % [item["name"], item["squad_name"]]
	return "%s" % item["clock"]

func _pick(box: VBoxContainer, text: String, callback: Callable, enabled: bool = true, chosen: bool = false) -> void:
	_actions.append(callback if enabled else Callable())
	box.add_child(PaperKit.pick(_actions.size(), text, callback, enabled, chosen))

func _rebuild() -> void:
	_actions.clear()
	PaperKit.empty(_left)
	PaperKit.empty(_right)
	var items := _items()
	_from = clampi(_from, 0, maxi(0, items.size() - 1))
	_left.add_child(PaperKit.heading(PAGES[_page]))
	_left.add_child(PaperKit.label(GameState.get_formatted_clock(), 13, PaperKit.FADED))
	_left.add_child(PaperKit.rule())
	if items.is_empty():
		_left.add_child(PaperKit.label(["Nothing on the desk.", "Nobody left on the roll.", "No one has been killed.", "No sitreps yet. One is written when the war went on without you."][_page], 14, PaperKit.FADED))
	var reading := _open_item != null
	for item in items.slice(_from, _from + PER_PAGE):
		var row := PaperKit.pick(0 if reading else _actions.size() + 1, _title(item), _open.bind(item), true, reading and item == _open_item)
		if not reading:
			_actions.append(_open.bind(item))
		_left.add_child(row)
	if not reading:
		while _actions.size() < PER_PAGE:
			_actions.append(Callable())
		_pick(_left, "Further down the pile" if _from + PER_PAGE < items.size() else "Back to the top", func() -> void:
			_from = _from + PER_PAGE if _from + PER_PAGE < items.size() else 0
			_rebuild(), items.size() > PER_PAGE)
		_left.add_child(PaperKit.rule())
		for i in range(PAGES.size()):
			if i != _page:
				_pick(_left, PAGES[i], _turn_to.bind(i), GameState.human_layer_enabled or i >= 2)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left.add_child(gap)
	_left.add_child(PaperKit.pick(0, "Step away [Esc]", func() -> void: GameState.set_mode(GameState.Mode.HQ_ON_FOOT)))
	(_right.get_parent() as Control).visible = reading
	if reading:
		match _page:
			0: _letter(_open_item)
			1: _man(_open_item)
			2: _fallen(_open_item)
			3: fill_sitrep(_right, _open_item)
		var space := Control.new()
		space.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_right.add_child(space)
		_right.add_child(PaperKit.pick(0, "Put it away [Esc]", _put_away))

func _turn_to(i: int) -> void:
	_page = i
	_from = 0
	_put_away()

func _open(item: Dictionary) -> void:
	_open_item = item
	_note = ""
	if _page == 0:
		SectorSim.people.mark_read(item)
		get_tree().call_group("sound_bank", "play_local", "paper", -12.0)
	_rebuild()

func _letter(l: Dictionary) -> void:
	_right.add_child(PaperKit.heading(l["subject"], 21))
	_right.add_child(PaperKit.label("%s. %s" % [l["from"], l["clock"]], 13, PaperKit.FADED))
	_right.add_child(PaperKit.rule())
	_right.add_child(PaperKit.label(l["body"], 16, PaperKit.INK, PaperKit.serif()))
	_right.add_child(PaperKit.rule())
	if not String(l["answer"]).is_empty():
		_right.add_child(PaperKit.label("Done: %s" % l["answer"], 14, PaperKit.BLUE))
	if not _note.is_empty():
		_right.add_child(PaperKit.label(_note, 14, PaperKit.BLUE))
	var options := SectorSim.people.replies(l)
	for i in range(options.size()):
		_pick(_right, options[i][0], func() -> void:
			_note = SectorSim.people.reply(int(l["id"]), i)
			_rebuild())
	if l["kind"] != "due" or l["state"] == "answered":
		_pick(_right, "File it away", func() -> void:
			SectorSim.people.archive(l)
			_put_away())

func _man(ent: Dictionary) -> void:
	var p := SectorSim.people.profile(ent)
	_right.add_child(PaperKit.heading(p["name"], 24))
	_right.add_child(PaperKit.label(ent["display_name"], 14, PaperKit.FADED))
	_right.add_child(PaperKit.rule())
	_right.add_child(PaperKit.label("%d, from %s. Before the war: %s." % [p["age"], p["home"], p["trade"]], 15))
	_right.add_child(PaperKit.label("Next of kin: %s (%s)%s." % [p["kin_name"], p["kin"], "" if int(p["children"]) == 0 else ", %d child%s" % [p["children"], "" if int(p["children"]) == 1 else "ren"]], 15))
	_right.add_child(PaperKit.label("%d days with the army." % p["service_days"], 15))
	_right.add_child(PaperKit.rule())
	_right.add_child(PaperKit.label("%s and %s." % [HumanLayer.tiredness_word(ent).capitalize(), HumanLayer.mood_word(ent)], 15))
	_right.add_child(PaperKit.label("Waiting for stretcher bearers." if ent["status"] == "down" else MedicalModel.describe(ent, 0) + ".", 15))
	if int(ent.get("saved", 0)) > 0:
		_right.add_child(PaperKit.label("Brought back %d wounded." % int(ent["saved"]), 15))
	for m in ent.get("medals", []):
		_right.add_child(PaperKit.label(m, 15, PaperKit.BLUE))

func _fallen(e: Dictionary) -> void:
	_right.add_child(PaperKit.heading(e["name"], 24))
	_right.add_child(PaperKit.label("%s, %s" % [e["role"], e["squad_name"]], 14, PaperKit.FADED))
	_right.add_child(PaperKit.rule())
	_right.add_child(PaperKit.label("%d, from %s. Before the war: %s." % [e["age"], e["home"], e["trade"]], 15))
	_right.add_child(PaperKit.label("%s at %s, %s." % [String(e["cause"]).capitalize() if not String(e["cause"]).is_empty() else "Killed in action", e["place"], String(e["clock"]).replace("  ", ", ")], 15))
	_right.add_child(PaperKit.label("%d days with the army." % e["service_days"], 15))
	if bool(e["by_player"]):
		_right.add_child(PaperKit.label("You were with him to the end.", 15, PaperKit.RED))
	var words: Dictionary = {"due": "The letter to the family has not been written.", "sent": "You wrote to the family.", "acknowledged": "You wrote to the family, and they answered.", "form": "The family got a printed form."}
	if words.has(e["letter"]):
		_right.add_child(PaperKit.label(words[e["letter"]], 15, PaperKit.BLUE))

## Shared with the card shown after time away.
static func fill_sitrep(box: VBoxContainer, report: Dictionary) -> void:
	box.add_child(PaperKit.heading("Morning sitrep", 24))
	box.add_child(PaperKit.label("%s to %s" % [String(report["from"]).replace("  ", ", "), String(report["clock"]).replace("  ", ", ")], 13, PaperKit.FADED))
	box.add_child(PaperKit.rule())
	for section in report["sections"]:
		box.add_child(PaperKit.label(section[0], 13, PaperKit.FADED))
		for line in section[1]:
			box.add_child(PaperKit.label(line, 15, PaperKit.RED if section[0] == "Needs you now" else PaperKit.INK))
