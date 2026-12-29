class_name CampaignMenu
extends Control
## Folder of papers shown when the game starts and on [Esc] (D5, D16, D20): new campaign, saves and
## settings. Every choice is an explicit pick list. The game only stands still here while no campaign
## is running; once one is, the war goes on behind the folder (D4).

signal closed()
signal controls_wanted()
signal report_wanted() # the war is over: read its last report again
signal time_passed(hours: float) # a save was opened with offline persistence on (D6)

const AUTOSAVE_SEC: float = 300.0
const ON_OFF: Array = [[false, "Off"], [true, "On"]]

var _box: VBoxContainer
var _side: VBoxContainer
var _side_panel: PanelContainer
var _actions: Array[Callable] = []
var _back: Callable
var _setup: Dictionary = {}
var _setup_open: String = ""
var _autosave_timer: float = 0.0
var _said: String = ""
var _quit_anyway: bool = false
var _waiting_key: String = "" # action whose next key press is its new key
var _key_sheet: int = 0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	PaperKit.dim(self)
	_box = PaperKit.panel(self, Rect2(0.06, 0.07, 0.40, 0.86), "Menu")
	_side = PaperKit.panel(self, Rect2(0.49, 0.07, 0.45, 0.86), "Side")
	_side_panel = _side.get_parent()
	visible = false
	get_tree().auto_accept_quit = false
	UserSettings.load_file()
	UserSettings.apply()
	PictureDetail.apply(get_viewport())
	SectorSim.campaign_started.connect(func() -> void:
		_autosave_timer = 0.0
		if visible:
			close())

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_quit()

func _process(delta: float) -> void:
	if not running() or get_tree().paused:
		return
	_autosave_timer += delta
	if _autosave_timer >= AUTOSAVE_SEC and can_save().is_empty() and not SectorSim.resting:
		_autosave_timer = 0.0
		CampaignStore.save_in_background(SectorSim, CampaignStore.AUTOSAVE)

static func running() -> bool:
	return SectorSim.theatre != null

static func war_over() -> bool:
	return running() and not SectorSim.theatre.result.is_empty()

static func can_save() -> String:
	if not running():
		return "There is no campaign to save."
	return "Headquarters is on the road." if SectorSim.in_transit else ""

# ------------------------------------------------------------------ opening and closing

func open(new_war: bool = false) -> void:
	visible = true
	get_tree().paused = not running()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_said = ""
	_waiting_key = ""
	if new_war:
		_new_page()
	else:
		_home()

func close() -> void:
	visible = false
	get_tree().paused = false
	if GameState.current_mode in [GameState.Mode.HQ_ON_FOOT, GameState.Mode.FIELD_PERSONA]:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	closed.emit()

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if not _waiting_key.is_empty():
		if event is InputEventKey and event.pressed and not event.echo:
			_take_key(event)
		if event is InputEventKey:
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("exit_station"):
		if _back.is_valid():
			_back.call()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		PaperKit.press_number(event, _actions)
		get_viewport().set_input_as_handled()

func _start_page(title: String, back: Callable) -> void:
	PaperKit.empty(_box)
	PaperKit.empty(_side)
	_side_panel.visible = false
	_actions.clear()
	_back = back
	_box.add_child(PaperKit.heading(title, 26))
	_box.add_child(PaperKit.rule())

## Building a country stops the picture for some seconds, so say so first and let it be drawn.
func _say_wait(title: String, then: Callable) -> void:
	_start_page(title, Callable())
	_box.add_child(PaperKit.label("The country is being laid out. This takes a few seconds.", 14, PaperKit.FADED))
	for _i in range(2):
		await get_tree().process_frame
	then.call()

func _pick(box: VBoxContainer, text: String, callback: Callable, enabled: bool = true, chosen: bool = false) -> void:
	_actions.append(callback if enabled else Callable())
	box.add_child(PaperKit.pick(_actions.size(), text, callback, enabled, chosen))

func _footer(text: String) -> void:
	if not _said.is_empty():
		_box.add_child(PaperKit.label(_said, 14, PaperKit.RED))
		_said = ""
	if _back.is_valid():
		var b := PaperKit.pick(0, text, _back)
		b.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_END
		_box.add_child(b)

# ------------------------------------------------------------------ pages

func _home() -> void:
	var over := war_over()
	var on := running() and not over
	_start_page("Omne Bellum", close if on else Callable())
	if over:
		_box.add_child(PaperKit.label("The war is %s." % ("won" if SectorSim.theatre.result == "victory" else "lost"), 14, PaperKit.FADED))
		_pick(_box, "Read the last report", func() -> void:
			visible = false
			report_wanted.emit())
	elif on:
		_box.add_child(PaperKit.label("%s, %s. The war doesn't stop while this folder is open." % [_place(), GameState.get_formatted_clock()], 14, PaperKit.FADED))
		_pick(_box, "Save", _save_page)
	else:
		_box.add_child(PaperKit.label("One war, many fronts, one headquarters.", 14, PaperKit.FADED))
		var saves := CampaignStore.list()
		var newest := _first_good(saves)
		_pick(_box, "Continue: %s, %s" % [newest["title"], newest["clock"]] if not newest.is_empty() else "Continue: nothing saved yet", _say_wait.bind("Unpacking the maps", func() -> void: _load(newest["slot"])), not newest.is_empty())
	_pick(_box, "Load", _load_page)
	_pick(_box, "New campaign", _new_page)
	_pick(_box, "Settings", _settings_page)
	if on:
		_pick(_box, "Controls", func() -> void:
			close()
			controls_wanted.emit())
	_pick(_box, "Credits", _credits_page)
	_pick(_box, "Save and quit" if on else "Quit", _quit)
	_footer("Back to the war [Esc]")

func _place() -> String:
	var th := SectorSim.theatre
	return th.sectors[th.active_id]["name"] if th.sectors.has(th.active_id) else "Between two fronts"

static func _first_good(saves: Array[Dictionary]) -> Dictionary:
	for s in saves:
		if String(s["error"]).is_empty() and String(s["result"]).is_empty():
			return s
	return {}

static func _describe(s: Dictionary) -> String:
	var slot := "Autosave" if s["slot"] == CampaignStore.AUTOSAVE else "Save %s" % String(s["slot"]).trim_prefix("slot_")
	if not String(s["error"]).is_empty():
		return "%s: can't be read" % slot
	var bias := int(Time.get_time_zone_from_system()["bias"]) * 60
	return "%s: %s%s, %s\n   %s. Saved %s" % [slot, {"victory": "war won, ", "defeat": "war lost, "}.get(s["result"], ""), s["title"], s["clock"], s["era"], Time.get_datetime_string_from_unix_time(int(s["saved_utc"]) + bias, true).left(16)]

func _load_page() -> void:
	_start_page("Load", _home)
	var saves := CampaignStore.list()
	if saves.is_empty():
		_box.add_child(PaperKit.label("Nothing saved yet.", 15))
	if running() and not saves.is_empty():
		_box.add_child(PaperKit.label("Loading leaves the present campaign as it was last saved.", 13, PaperKit.FADED))
	for s in saves:
		_pick(_box, _describe(s), _say_wait.bind("Unpacking the maps", _load.bind(s["slot"])), String(s["error"]).is_empty())
	_footer("Back [Esc]")

func _load(slot: String) -> void:
	var problem := CampaignStore.load_slot(SectorSim, slot)
	if not problem.is_empty():
		_load_page()
		_box.add_child(PaperKit.label(problem, 14, PaperKit.RED))
		return
	var hours := OfflineWar.hours_away(CampaignStore.loaded_utc, int(Time.get_unix_time_from_system()))
	if GameState.offline_persistence and hours >= OfflineWar.MIN_HOURS and SectorSim.theatre != null and SectorSim.theatre.result.is_empty() and SectorSim.sector_result.is_empty():
		time_passed.emit(hours)

func _save_page() -> void:
	_start_page("Save", _home)
	var problem := can_save()
	if not problem.is_empty():
		_box.add_child(PaperKit.label(problem, 15, PaperKit.RED))
	var used := {}
	for s in CampaignStore.list():
		used[s["slot"]] = s
	for slot in CampaignStore.SLOTS:
		_pick(_box, "Replace " + _describe(used[slot]) if used.has(slot) else "Save %s: empty" % slot.trim_prefix("slot_"), _save.bind(slot), problem.is_empty())
	_box.add_child(PaperKit.label("The game also saves by itself every five minutes and when you quit.", 13, PaperKit.FADED))
	_footer("Back [Esc]")

func _save(slot: String) -> void:
	var problem := CampaignStore.save_now(SectorSim, slot)
	_said = "Saved." if problem.is_empty() else "Not saved. %s" % problem
	_save_page()

func _settings_page() -> void:
	_start_page("Settings", _home)
	var rows: Array = [
		["volume", "Sound", UserSettings.STEPS["volume"].map(func(v: float) -> Array: return [v, "Silent" if v == 0.0 else "%.0f %%" % (v * 100.0)])],
		["mouse", "Mouse speed", [[0.4, "Very slow"], [0.7, "Slow"], [1.0, "Normal"], [1.4, "Fast"], [2.0, "Very fast"]]],
		["invert", "Mouse up looks down", ON_OFF],
		["fov", "Field of view", UserSettings.STEPS["fov"].map(func(v: float) -> Array: return [v, "%.0f°" % v])],
		["fullscreen", "Full screen", ON_OFF], ["shake", "Camera shake from blasts", ON_OFF],
		["detail", "Picture detail", [[0.0, "Chosen for this PC (%s)" % PictureDetail.NAMES[PictureDetail.suggested()]], [1.0, "Low, for a smoother picture"], [2.0, "Medium"], [3.0, "High"]]],
		["guide", "Notes for a first campaign", ON_OFF]
	]
	for row in rows:
		_pick(_box, "%s: %s" % [row[1], _word(row[2], UserSettings.values[row[0]])], func() -> void:
			_settings_page()
			_choices(row[1], "", row[2], UserSettings.values[row[0]], func(v: Variant) -> void:
				UserSettings.put(row[0], v)
				UserSettings.apply()
				PictureDetail.apply(get_viewport())
				_settings_page()))
	_pick(_box, "Change the keys", _keys_page)
	_footer("Back [Esc]")

## Every action with its key. Picking one waits for the next key press.
func _keys_page() -> void:
	_start_page("Keys", _settings_page)
	const ROOM: int = 7
	var sheets := ceili(KeyBindings.LIST.size() / float(ROOM))
	_key_sheet = posmod(_key_sheet, sheets)
	for row in KeyBindings.LIST.slice(_key_sheet * ROOM, (_key_sheet + 1) * ROOM):
		_pick(_box, "%s: %s" % [row[1], "press a key…" if _waiting_key == row[0] else KeyBindings.name_of(row[0])], func() -> void:
			_waiting_key = row[0]
			_keys_page(), true, _waiting_key == row[0])
	_pick(_box, "More keys (sheet %d of %d)" % [_key_sheet + 1, sheets], func() -> void:
		_key_sheet += 1
		_keys_page())
	_pick(_box, "Put every key back", func() -> void:
		UserSettings.keys.clear()
		UserSettings.store()
		KeyBindings.apply(UserSettings.keys)
		_keys_page())
	_box.add_child(PaperKit.label("If a key is already in use, the two trade places. The mouse buttons, Esc and the number keys can't be moved.", 13, PaperKit.FADED))
	_footer("Back [Esc]")

func _take_key(event: InputEventKey) -> void:
	var action := _waiting_key
	_waiting_key = ""
	if event.keycode != KEY_ESCAPE:
		var code: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		_said = KeyBindings.move(UserSettings.keys, action, code)
		if _said.is_empty():
			UserSettings.store()
	_keys_page()

func _credits_page() -> void:
	_start_page("Credits", _home)
	Credits.fill(_box)
	_footer("Back [Esc]")

static func _word(choices: Array, value: Variant) -> String:
	for c in choices:
		if typeof(c[0]) == typeof(value) and c[0] == value:
			return c[1]
	return str(value)

## The right-hand sheet: every choice for one thing, each on its own line and number key. A list longer
## than `room` keys goes on further sheets.
func _choices(title: String, about: String, choices: Array, now: Variant, on_pick: Callable, room: int = 9, first: int = 0) -> void:
	_side_panel.visible = true
	PaperKit.empty(_side)
	_actions.clear()
	_side.add_child(PaperKit.heading(title, 22))
	if not about.is_empty():
		_side.add_child(PaperKit.label(about, 14))
	_side.add_child(PaperKit.rule())
	var many := choices.size() > room
	var shown := room - 1 if many else room
	for c in choices.slice(first, first + shown):
		_pick(_side, c[1], on_pick.bind(c[0]), c.size() < 4 or bool(c[3]), typeof(c[0]) == typeof(now) and c[0] == now)
		if c.size() > 2 and not String(c[2]).is_empty():
			_side.add_child(PaperKit.label(c[2], 13, PaperKit.FADED))
	if many:
		var next := first + shown if first + shown < choices.size() else 0
		_pick(_side, "More", _choices.bind(title, about, choices, now, on_pick, room, next))

# ------------------------------------------------------------------ a new campaign

const BIOME_WORDS: Array = [
	["europe_farmland", "Wet farmland", "Hedgerows, a sunken lane and stone villages."],
	["mountain_valley", "Mountain valley", "Walled compounds under bare slopes. Height decides."],
	["desert_highway", "Desert highway", "Long sight lines, little cover and one good road."],
	["urban_ruins", "Ruined city", "Blocks of flats, rubble and short ranges."],
	["winter_steppe", "Winter steppe", "Flat snow, treelines and grain silos."]
]

const COUNTRY_SIZES: Array = [
	[Vector2i(7, 7), "A province", "49 hexagons, 30 by 25 km, and seven fronts."],
	[Vector2i(13, 15), "Half a country", "195 hexagons, 54 by 53 km, and fifteen fronts."],
	[Vector2i(25, 29), "The whole country", "725 hexagons, 100 by 100 km, and 29 fronts. For a very long war."]
]

## [key, title, explanation, choices]. The keys are GameState's own names, except era and biome.
func _setup_rows() -> Array:
	return [
		["era", "Era", "Weapons, radios, supply lines and the way both armies fight.", EraLoader.choices()],
		["biome", "Country", "The ground the war is fought over. Any era can be fought anywhere.", BIOME_WORDS],
		["tension", "The front", "How soon the enemy usually stirs. Nobody can tell you when, how many he is, or where.", [
			[1.2, "Tense", "He may come before you have a second tent up."], [3.0, "Uneasy", "Often a few hours. Sometimes much less."],
			[6.5, "Sleepy", "Often most of a day. He uses it too."]]],
		["country", "Size of the country", "Every war gets land of its own: cities, towns, open fields and crossroads, laid out in hexagons four kilometres across, with rivers and roads that run on from one to the next.", COUNTRY_SIZES],
		["artillery_difficulty", "Artillery", "How much of the gunner's work is yours.", [
			[0, "Assisted", "Pick a target; the crew lays the gun."], [1, "Standard", "Cranks and a bearing and range card."],
			[2, "Manual", "Dial mils on the sight from the spotter's corrections."], [3, "Full simulation", "Charges, wind, height and bracketing."]]],
		["medical_realism_level", "Wounds", "What it takes to keep a man alive.", [
			[0, "Basic", "A bandage puts it right."], [1, "Standard", "Bleeding, bandages and medics."],
			[2, "Elaborate", "Limb wounds, tourniquets and evacuation."]]],
		["human_layer_enabled", "The men behind the names", "Letters, rest, morale and a casualty ledger at the personnel desk.", ON_OFF],
		["permadeath_enabled", "Death is final", "Die in a soldier's body and he is gone. Die as the Commander and the war is over for you.", ON_OFF],
		["offline_persistence", "The war goes on without you", "Time you spend away is fought through when you return, up to two days, and your side stays careful. Nothing runs while the game is closed.", ON_OFF],
		["seasonal_drift_enabled", "Seasons", "Over a long campaign autumn turns to winter and back.", ON_OFF]
	]

static func _home_of(era: String) -> String:
	return String(EraLoader.pack(era).get("home_biome", "europe_farmland"))

func _era_page() -> void:
	EraLoader.find_packs() # a file dropped into the folder just now counts
	_new_page()
	_back = _new_page
	_choices("Era", "Weapons, radios, supply lines and the way both armies fight.", EraLoader.choices(), _setup["era"], func(v: Variant) -> void:
		_setup["era"] = v
		(_setup["swaps"] as Dictionary).clear()
		if not _setup["own_biome"]:
			_setup["biome"] = _home_of(v)
		_new_page(), 8)
	_side.add_child(PaperKit.rule())
	_pick(_side, "Mix in parts of other eras%s" % ("" if _setup["swaps"].is_empty() else " (%d mixed)" % _setup["swaps"].size()), _mix_page)
	for file in EraLoader.rejected.slice(0, 4):
		_side.add_child(PaperKit.label("Left out: %s, %s." % [file[0], file[1]], 12, PaperKit.RED))
	_side.add_child(PaperKit.pick(0, "Open the folder for your own era packs", func() -> void:
		DirAccess.make_dir_recursive_absolute(EraLoader.mods_folder)
		OS.shell_open(ProjectSettings.globalize_path(EraLoader.mods_folder))))

func _mix_page() -> void:
	_new_page()
	_back = _era_page
	_side_panel.visible = true
	PaperKit.empty(_side)
	_actions.clear()
	_side.add_child(PaperKit.heading("Mix eras", 22))
	_side.add_child(PaperKit.label("Take any part from another era. Both armies get it.", 14))
	_side.add_child(PaperKit.rule())
	var swaps: Dictionary = _setup["swaps"]
	for part in EraLoader.PARTS:
		var from: String = swaps.get(part, _setup["era"])
		_pick(_side, "%s: %s" % [EraLoader.PARTS[part]["label"], EraLoader.pack(from)["display_name"]], _part_page.bind(part), true, swaps.has(part))
		_side.add_child(PaperKit.label(EraLoader.part_line(from, part), 13, PaperKit.FADED))
	_side.add_child(PaperKit.rule())
	_pick(_side, "Done", _new_page)

func _part_page(part: String) -> void:
	_new_page()
	_back = _mix_page
	var rows: Array = EraLoader.choices().map(func(c: Array) -> Array: return [c[0], c[1], EraLoader.part_line(c[0], part)])
	_choices(EraLoader.PARTS[part]["label"], "", rows, _setup["swaps"].get(part, _setup["era"]), func(v: Variant) -> void:
		if v == _setup["era"]:
			_setup["swaps"].erase(part)
		else:
			_setup["swaps"][part] = v
		_mix_page())

func _new_page() -> void:
	if _setup.is_empty():
		var era := EraLoader.current_id()
		if EraLoader.pack(era).is_empty(): # loaded from a save whose pack is no longer there
			era = String(EraLoader.choices()[0][0])
		_setup = {"era": era, "biome": _home_of(era), "swaps": {}, "own_biome": false, "tension": 3.0, "country": Vector2i(25, 29), "lift": Deployment.USUAL.duplicate(), "column": Deployment.COLUMNS[1]}
		for key in CampaignStore.TOGGLES:
			_setup[key] = GameState.get(key)
	_start_page("New campaign", _home)
	if running():
		_box.add_child(PaperKit.label("The present campaign is saved first.", 13, PaperKit.FADED))
	_setup_lines(["era", "biome", "country", "tension"], _new_page)
	_pick(_box, "First trip: %d men and %d crates" % [Deployment.men(_setup["lift"]), Stores.total(Deployment.stores(_setup["lift"]))], _lift_page)
	if Deployment.men(_setup["lift"]) == 0:
		_box.add_child(PaperKit.label(NOBODY, 13, PaperKit.RED))
	_pick(_box, "How real it should be", _rules_page)
	_box.add_child(PaperKit.label(", ".join(_setup_rows().slice(4).map(func(r: Array) -> String: return "%s: %s" % [r[1], String(_word(r[3], _setup[r[0]])).to_lower()])) + ".", 12, PaperKit.FADED))
	_box.add_child(PaperKit.rule())
	_pick(_box, "Begin the war", _say_wait.bind("The lorries are on the road", _begin))
	_footer("Back [Esc]")

const LIFT_WORDS: Dictionary = {
	"men": ["Men", "%d men"], "materials": ["Building materials", "%d crates"], "arms": ["Ammunition, weapons and shells", "%d crates"], "food": ["Food and medical stores", "%d crates"]
}

const NOBODY: String = "No men are coming along. You begin alone and wait for recruits, who need food and rifles."

## What goes on the lorries of the first trip. This is the whole army at the start (docs/11).
func _lift_page() -> void:
	_start_page("The first trip", _new_page)
	var lift: Dictionary = _setup["lift"]
	var column: int = _setup["column"]
	var free := column - Deployment.lorries(lift)
	_box.add_child(PaperKit.label("This is all you have when the war begins. The rest has to be asked for, housed, fed and carried up. The enemy loads his own lorries, and nobody knows with what.", 14))
	_box.add_child(PaperKit.label("%d lorries, %s." % [column, "all loaded" if free == 0 else "%d still empty" % free], 14, PaperKit.BLUE if free > 0 else PaperKit.FADED))
	_box.add_child(PaperKit.rule())
	for kind in Deployment.LOADS:
		var n := int(lift.get(kind, 0))
		var each := Deployment.SEATS if kind == "men" else 10
		_pick(_box, "%s: %s" % [LIFT_WORDS[kind][0], LIFT_WORDS[kind][1] % (n * each)], func() -> void:
			_lift_page()
			_back = _lift_page
			var rows: Array = []
			for k in range(n + free + 1):
				rows.append([k, "None" if k == 0 else "%d %s, %s" % [k, "lorry" if k == 1 else "lorries", LIFT_WORDS[kind][1] % (k * each)]])
			_choices(LIFT_WORDS[kind][0], "", rows, n, func(v: Variant) -> void:
				lift[kind] = v
				_lift_page()))
	_box.add_child(PaperKit.rule())
	_pick(_box, "Unload everything", func() -> void:
		lift.clear()
		_lift_page(), free < column)
	_pick(_box, "Lorries for the trip: %d" % column, func() -> void:
		_setup["column"] = Deployment.COLUMNS[(Deployment.COLUMNS.find(column) + 1) % Deployment.COLUMNS.size()]
		Deployment.fit(lift, int(_setup["column"]))
		_lift_page())
	if Deployment.men(lift) == 0:
		_box.add_child(PaperKit.label(NOBODY, 13, PaperKit.RED))
	elif Deployment.men(lift) > Buildings.HQ_BEDS:
		_box.add_child(PaperKit.label("There are only %d beds until you put up tents." % Buildings.HQ_BEDS, 13, PaperKit.RED))
	_footer("Back [Esc]")

func _rules_page() -> void:
	_start_page("How real it should be", _new_page)
	_setup_lines(["artillery_difficulty", "medical_realism_level", "human_layer_enabled", "permadeath_enabled", "offline_persistence", "seasonal_drift_enabled"], _rules_page)
	_footer("Back [Esc]")

## One line for each choice; picking one opens its list beside the sheet.
func _setup_lines(keys: Array, page: Callable) -> void:
	for row in _setup_rows():
		if not keys.has(row[0]):
			continue
		var mixed: bool = row[0] == "era" and not _setup["swaps"].is_empty()
		_pick(_box, "%s: %s%s" % [row[1], _word(row[3], _setup[row[0]]), ", mixed" if mixed else ""], func() -> void:
			if row[0] == "era":
				_era_page()
				return
			page.call()
			_back = page
			_choices(row[1], row[2], row[3], _setup[row[0]], func(v: Variant) -> void:
				_setup[row[0]] = v
				if row[0] == "biome":
					_setup["own_biome"] = true
				page.call()))

func _begin() -> void:
	if running() and can_save().is_empty():
		CampaignStore.save_now(SectorSim, CampaignStore.AUTOSAVE)
	EraLoader.use(_setup["era"], _setup["swaps"])
	for key in CampaignStore.TOGGLES:
		GameState.set(key, _setup[key])
	SectorSim.start_campaign(int(Time.get_unix_time_from_system()) % 1000000, _setup["biome"], {"opening": "outpost", "tension": _setup["tension"], "country": _setup["country"], "hex": true, "lift": _setup["lift"].duplicate()})

func _quit() -> void:
	if can_save().is_empty():
		var problem := CampaignStore.save_now(SectorSim, CampaignStore.AUTOSAVE)
		if not problem.is_empty() and not _quit_anyway:
			open()
			_quit_anyway = true
			_box.add_child(PaperKit.label("The campaign could not be saved. %s Quit again to leave anyway." % problem, 14, PaperKit.RED))
			return
	CampaignStore.wait()
	get_tree().quit()
