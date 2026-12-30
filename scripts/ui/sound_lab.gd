extends Control
## The sound lab: turn the settings of a passing bullet by ear and export them. A program of its own, built by
## tools/build_lab.sh and left out of the game. It plays what CrackSynth builds, at the game's own levels.

const FOLDER: String = "res://assets/sounds/"
## [key, label, least, most, step] by heading. Keys are CrackSynth.tune's; those of TYPED are the chosen gun's.
const PAGES: Array = [
	["The bullet", [["miss", "Passes this far off (m)", 0.5, 30.0, 0.5], ["mach", "Speed (Mach)", 0.6, 3.0, 0.05], ["bore", "Caliber (mm)", 5.0, 14.5, 0.1]]],
	["Crack", [["crack_up_db", "Loudness (dB)", -6.0, 18.0, 0.5], ["level", "Level of this gun", 0.2, 2.0, 0.05], ["front", "Wrinkles in the front", 0.0, 40.0, 1.0],
		["span", "Width of the front (s)", 0.0002, 0.02, 0.0002], ["snap", "Hiss behind the front", 0.0, 0.6, 0.01], ["roll", "Roll off the land", 0.0, 0.2, 0.002], ["tail", "Tail (s)", 0.005, 0.3, 0.005]]],
	["Snap", [["snap_m", "Heard within (m)", 0.0, 15.0, 0.5], ["snap_peak", "Loudness", 0.0, 2.0, 0.05], ["snap_ms", "Length (ms)", 0.2, 5.0, 0.1]]],
	["All whizzes", [["whiz_m", "Heard within (m)", 0.0, 30.0, 0.5], ["wake_hz", "Note (Hz)", 1500.0, 14000.0, 100.0], ["stretch", "Slowness of the fall", 1.0, 40.0, 1.0],
		["flutter_hz", "Flutter (Hz)", 0.0, 150.0, 1.0], ["heavy_mm", "Whines from (mm)", 5.0, 15.0, 0.1], ["whiz_alone", "Loudness with no crack", 0.0, 2.0, 0.05]]],
	["Whiz", [["whiz_note", "Pitch", 0.2, 2.0, 0.05], ["whiz_peak", "Loudness", 0.0, 1.5, 0.02], ["whiz_q", "Narrowness", 0.7, 20.0, 0.1], ["whiz_tone", "Whistle", 0.0, 1.0, 0.05],
		["whiz_late_ms", "Starts after (ms)", 0.0, 100.0, 1.0], ["whiz_long", "Length", 0.3, 3.0, 0.1]]],
	["Whine (heavy rounds)", [["whine_note", "Pitch", 0.2, 2.0, 0.05], ["whine_peak", "Loudness", 0.0, 1.5, 0.02], ["whine_q", "Narrowness", 0.7, 20.0, 0.1], ["whine_tone", "Whistle", 0.0, 1.0, 0.05],
		["whine_late_ms", "Starts after (ms)", 0.0, 100.0, 1.0], ["whine_long", "Length", 0.3, 3.0, 0.1]]],
]
const SHOT: Array[String] = ["miss", "mach", "bore"]
const TYPED: Array[String] = ["level", "front", "span", "snap", "roll", "tail"]
const GUNS: Array = ["handgun", "rifle", "sniper", "autocannon", "tank"]
const PRESETS: Array = [["Rifle, 1 m", 1.0, 2.7, 5.6, "rifle"], ["Rifle, 5 m", 5.0, 2.7, 5.6, "rifle"], ["Rifle, 12 m", 12.0, 2.7, 5.6, "rifle"],
	["Slow pistol, 2 m", 2.0, 0.9, 9.0, "handgun"], ["7.62, 2.5 m", 2.5, 2.4, 7.6, "sniper"]]

var shot: Dictionary = {"miss": 1.0, "mach": 2.7, "bore": 5.6}
var gun: String = "rifle"
var _sliders: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _voices: Array[AudioStreamPlayer] = []
var _next: int = 0
var _parts: Label
var _said: Label
var _notes: TextEdit
var _gun_pick: OptionButton
var _with_shot: CheckBox

func _ready() -> void:
	SoundBank.make_buses() # the game's limiter
	for i in range(12):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_voices.append(p)
	_build()
	_show_values()

## --- Sound ---

## What plays for this bullet, as FightSound decides it: [stream, volume in dB], and in words.
func sound() -> Dictionary:
	var miss: float = shot["miss"]
	var mach: float = shot["mach"]
	var wide: float = float(shot["bore"]) * 0.001
	_rng.randomize()
	CrackSynth.retune()
	var parts: Array[String] = []
	if mach > 1.0:
		var long := wide * 4.1
		var loud := minf(1.4, sqrt(GunshotAcoustics.peak(mach, miss, wide, long) / GunshotAcoustics.peak(2.7, 3.0, 0.00556, 0.023)))
		loud *= float(CrackSynth.types[gun]["level"])
		parts.append("crack")
		if miss < CrackSynth.tune["snap_m"]:
			parts.push_front("snap")
		if miss < CrackSynth.tune["whiz_m"]:
			parts.append(_tail_name())
		var made := CrackSynth.make(miss, GunshotAcoustics.length(mach, miss, wide, long), 0.004, [], _rng, gun, mach, shot["bore"])
		return {"stream": made, "db": linear_to_db(clampf(loud, 0.003, 1.4)) + float(CrackSynth.tune["crack_up_db"]), "parts": parts}
	if miss >= CrackSynth.tune["whiz_m"]:
		return {"stream": null, "db": 0.0, "parts": parts}
	parts.append(_tail_name())
	var alone := float(CrackSynth.tune["whiz_alone"]) / (1.0 + 0.25 * miss)
	return {"stream": CrackSynth.whiz(miss, mach, shot["bore"], _rng), "db": linear_to_db(clampf(alone, 0.003, 1.4)), "parts": parts}

func _tail_name() -> String:
	return "whine" if float(shot["bore"]) >= float(CrackSynth.tune["heavy_mm"]) else "whiz"

func _put(stream: AudioStream, db: float) -> void:
	var p := _voices[_next]
	_next = (_next + 1) % _voices.size()
	p.stream = stream
	p.volume_db = db
	p.play()

func play() -> void:
	var s := sound()
	_parts.text = "You hear: %s" % (" + ".join(s["parts"]) if not s["parts"].is_empty() else "nothing")
	if _with_shot.button_pressed:
		var set_name := "pistol_west" if gun == "handgun" else ("marksman_west" if gun == "sniper" else "rifle_west")
		_put(load(FOLDER + set_name + "_own.res"), 0.0)
		await get_tree().create_timer(0.5).timeout
	if s["stream"] != null:
		_put(s["stream"], s["db"])

func burst() -> void:
	for i in range(6):
		play()
		await get_tree().create_timer(0.11).timeout

## The same bullet as the game ships it, to compare by ear.
func play_shipped() -> void:
	var tune := CrackSynth.tune
	var types := CrackSynth.types
	CrackSynth.tune = CrackSynth.DEFAULTS.duplicate()
	CrackSynth.types = CrackSynth.TYPES.duplicate(true)
	play()
	CrackSynth.tune = tune
	CrackSynth.types = types
	CrackSynth.retune()

## --- Settings ---

func value_of(key: String) -> float:
	if key in SHOT:
		return shot[key]
	return CrackSynth.types[gun][key] if key in TYPED else CrackSynth.tune[key]

func set_value(key: String, v: float) -> void:
	if key in SHOT:
		shot[key] = v
	elif key in TYPED:
		CrackSynth.types[gun][key] = v
	else:
		CrackSynth.tune[key] = v

func export_text() -> String:
	return JSON.stringify({"lab": "omne-bellum sound lab 1", "tune": CrackSynth.tune, "types": CrackSynth.types,
		"listening_to": {"gun": gun, "shot": shot}, "notes": _notes.text if _notes != null else ""}, "\t")

## Takes back an exported text. False when it is not one.
func import_text(text: String) -> bool:
	var reader := JSON.new()
	if reader.parse(text) != OK:
		return false
	var got: Variant = reader.data
	if not (got is Dictionary and got.get("tune") is Dictionary and got.get("types") is Dictionary):
		return false
	for key in got["tune"]:
		if CrackSynth.tune.has(key):
			CrackSynth.tune[key] = float(got["tune"][key])
	for type in got["types"]:
		if CrackSynth.types.has(type):
			for key in got["types"][type]:
				if CrackSynth.types[type].has(key):
					CrackSynth.types[type][key] = float(got["types"][type][key])
	if _notes != null:
		_notes.text = str(got.get("notes", ""))
	_show_values()
	return true

func reset() -> void:
	CrackSynth.tune = CrackSynth.DEFAULTS.duplicate()
	CrackSynth.types = CrackSynth.TYPES.duplicate(true)
	_show_values()

## Writes the settings next to the program, or in the user folder where that is not allowed. Returns the path.
func export_file() -> String:
	var name_of := "sound-lab-%s.json" % Time.get_datetime_string_from_system().replace(":", "-")
	for folder in [OS.get_executable_path().get_base_dir(), OS.get_user_data_dir()]:
		var path: String = folder.path_join(name_of)
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file != null:
			file.store_string(export_text())
			return path
	return ""

func _export() -> void:
	DisplayServer.clipboard_set(export_text())
	var path := export_file()
	_said.text = "Copied to the clipboard" + (" and saved as %s" % path if path != "" else "; the file could not be saved")

func _load_clipboard() -> void:
	_said.text = "Loaded from the clipboard" if import_text(DisplayServer.clipboard_get()) else "The clipboard holds no exported settings"

## --- Screen ---

func _button(box: Container, text: String, does: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(does)
	box.add_child(b)

func _build() -> void:
	var back := ColorRect.new()
	back.color = Color(0.1, 0.11, 0.12)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var page := VBoxContainer.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	add_child(page)
	var picks := HFlowContainer.new()
	page.add_child(picks)
	for preset in PRESETS:
		_button(picks, preset[0], func() -> void:
			shot = {"miss": preset[1], "mach": preset[2], "bore": preset[3]}
			gun = preset[4]
			_show_values()
			play())
	_gun_pick = OptionButton.new()
	for g in GUNS:
		_gun_pick.add_item(g)
	_gun_pick.focus_mode = Control.FOCUS_NONE
	_gun_pick.item_selected.connect(func(i: int) -> void:
		gun = GUNS[i]
		_show_values())
	picks.add_child(_gun_pick)

	var plays := HFlowContainer.new()
	page.add_child(plays)
	_button(plays, "Play (Space)", play)
	_button(plays, "Burst of 6", burst)
	_button(plays, "Play starting settings (B)", play_shipped)
	_with_shot = CheckBox.new()
	_with_shot.text = "Your own shot first"
	_with_shot.focus_mode = Control.FOCUS_NONE
	plays.add_child(_with_shot)
	_parts = Label.new()
	plays.add_child(_parts)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)
	var columns := HFlowContainer.new()
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("h_separation", 28)
	scroll.add_child(columns)
	for group in PAGES:
		var column := VBoxContainer.new()
		column.custom_minimum_size.x = 390
		columns.add_child(column)
		var head := Label.new()
		head.text = group[0]
		head.add_theme_color_override("font_color", Color(1.0, 0.8, 0.45))
		column.add_child(head)
		for row in group[1]:
			var line := HBoxContainer.new()
			column.add_child(line)
			var label := Label.new()
			label.text = row[1]
			label.custom_minimum_size.x = 185
			line.add_child(label)
			var slider := HSlider.new()
			slider.min_value = row[2]
			slider.max_value = row[3]
			slider.step = row[4]
			slider.custom_minimum_size.x = 130
			slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			slider.focus_mode = Control.FOCUS_NONE
			line.add_child(slider)
			var number := Label.new()
			number.custom_minimum_size.x = 62
			line.add_child(number)
			var key: String = row[0]
			slider.value_changed.connect(func(v: float) -> void:
				set_value(key, v)
				number.text = String.num(v, 4))
			slider.drag_ended.connect(func(changed: bool) -> void:
				if changed:
					play())
			_sliders[key] = [slider, number]

	_notes = TextEdit.new()
	_notes.placeholder_text = "Notes to go with the export"
	_notes.custom_minimum_size.y = 54
	page.add_child(_notes)
	var files := HFlowContainer.new()
	page.add_child(files)
	_button(files, "Export settings", _export)
	_button(files, "Load from clipboard", _load_clipboard)
	_button(files, "Back to starting settings", reset)
	_said = Label.new()
	files.add_child(_said)

func _show_values() -> void:
	for key in _sliders:
		var v := value_of(key)
		(_sliders[key][0] as HSlider).set_value_no_signal(v)
		(_sliders[key][1] as Label).text = String.num(v, 4)
	if _gun_pick != null:
		_gun_pick.select(GUNS.find(gun))

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == KEY_SPACE:
		play()
	elif event.keycode == KEY_B:
		play_shipped()
