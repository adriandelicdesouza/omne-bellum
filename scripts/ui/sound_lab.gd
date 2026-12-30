extends Control
## The sound lab: turn the settings of a passing bullet by ear and export them. A program of its own, built by
## tools/build_lab.sh and left out of the game. It plays what CrackSynth builds, at the game's own levels.

const FOLDER: String = "res://assets/sounds/"
const Curve2: GDScript = preload("res://scripts/ui/sound_lab_curve.gd")
const Plot: GDScript = preload("res://scripts/ui/sound_lab_plot.gd")
const ShotPanel: GDScript = preload("res://scripts/ui/sound_lab_shot_panel.gd")
const Range3: GDScript = preload("res://scripts/ui/sound_lab_range.gd")
## The sliders every part has, over PLAIN's keys.
const PART_ROWS: Array = [["gain", "Part volume", 0.0, 3.0, 0.05], ["delay_ms", "Delay (ms)", 0.0, 200.0, 1.0], ["hp_hz", "Cut lows below (Hz)", 20.0, 8000.0, 20.0],
	["lp_hz", "Cut highs above (Hz)", 200.0, 20000.0, 100.0], ["drive", "Drive (squeeze)", 0.0, 8.0, 0.1]]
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
var part: String = "crack" ## whose curves and filters are on the screen
var muted: Dictionary = {}
var soloed: String = ""
var range_scene: Node3D
var gunshot: Control
var _sliders: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _voices: Array[AudioStreamPlayer] = []
var _next: int = 0
var _parts: Label
var _said: Label
var _notes: TextEdit
var _gun_pick: OptionButton
var _with_shot: CheckBox
var _design: Control
var _range_bar: Control
var _back: ColorRect
var _env: Control
var _bend: Control
var _plot: Control
var _part_buttons: Dictionary = {}
var _mute: CheckBox
var _solo: CheckBox
var _dirty: float = -1.0

func _ready() -> void:
	SoundBank.make_buses() # the game's limiter
	for i in range(12):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_voices.append(p)
	_build()
	_show_values()
	_dirty = 0.0

## --- Sound ---

## What plays for this bullet, as FightSound decides it: [stream, volume in dB], and in words.
func sound() -> Dictionary:
	var miss: float = shot["miss"]
	var mach: float = shot["mach"]
	var wide: float = float(shot["bore"]) * 0.001
	_rng.seed = 7 # the same grain every time, so that only what you turn changes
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
	var s: Dictionary = _heard(sound)
	_dirty = 0.0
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

## Runs `does` with muted parts silenced.
func _heard(does: Callable) -> Variant:
	var kept: Dictionary = CrackSynth.layers
	CrackSynth.layers = kept.duplicate(true)
	for name_of in CrackSynth.PARTS:
		if muted.get(name_of, false) or (soloed != "" and soloed != name_of):
			CrackSynth.layers[name_of]["gain"] = 0.0
	var out: Variant = does.call()
	CrackSynth.layers = kept
	return out

## The same bullet as the game ships it, to compare by ear.
func play_shipped() -> void:
	var tune := CrackSynth.tune
	var types := CrackSynth.types
	var layers := CrackSynth.layers
	CrackSynth.layers = CrackSynth.plain_layers()
	CrackSynth.tune = CrackSynth.DEFAULTS.duplicate()
	CrackSynth.types = CrackSynth.TYPES.duplicate(true)
	play()
	CrackSynth.tune = tune
	CrackSynth.types = types
	CrackSynth.layers = layers
	CrackSynth.retune()

## --- Settings ---

func value_of(key: String) -> float:
	if key in SHOT:
		return shot[key]
	if key.begins_with("part:"):
		return CrackSynth.layers[part][key.trim_prefix("part:")]
	return CrackSynth.types[gun][key] if key in TYPED else CrackSynth.tune[key]

func set_value(key: String, v: float) -> void:
	if key in SHOT:
		shot[key] = v
	elif key.begins_with("part:"):
		CrackSynth.layers[part][key.trim_prefix("part:")] = v
	elif key in TYPED:
		CrackSynth.types[gun][key] = v
	else:
		CrackSynth.tune[key] = v
	_dirty = 0.25

func export_text() -> String:
	return JSON.stringify({"lab": "omne-bellum sound lab 1", "tune": CrackSynth.tune, "types": CrackSynth.types, "layers": CrackSynth.layers, "gunshot": gunshot.designs["own"], "gunshot_far": gunshot.designs["far"],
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
	if got.get("layers") is Dictionary:
		for name_of in got["layers"]:
			if CrackSynth.layers.has(name_of):
				for key in got["layers"][name_of]:
					if CrackSynth.layers[name_of].has(key):
						CrackSynth.layers[name_of][key] = got["layers"][name_of][key]
	if got.get("gunshot") is Dictionary:
		gunshot.take_in(got["gunshot"])
	if got.get("gunshot_far") is Dictionary:
		gunshot.take_in(got["gunshot_far"], "far")
	if _notes != null:
		_notes.text = str(got.get("notes", ""))
	_show_values()
	return true

func reset() -> void:
	CrackSynth.tune = CrackSynth.DEFAULTS.duplicate()
	CrackSynth.types = CrackSynth.TYPES.duplicate(true)
	CrackSynth.layers = CrackSynth.plain_layers()
	if gunshot != null:
		gunshot.reset()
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

func _toggle(box: Container, text: String, does: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.focus_mode = Control.FOCUS_NONE
	c.toggled.connect(does)
	box.add_child(c)
	return c

func _row(column: Container, key: String, text: String, least: float, most: float, step: float, does: Callable = Callable()) -> Array:
	var line := HBoxContainer.new()
	column.add_child(line)
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = 175
	line.add_child(label)
	var slider := HSlider.new()
	slider.min_value = least
	slider.max_value = most
	slider.step = step
	slider.custom_minimum_size.x = 130
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.focus_mode = Control.FOCUS_NONE
	line.add_child(slider)
	var number := Label.new()
	number.custom_minimum_size.x = 62
	line.add_child(number)
	slider.value_changed.connect(func(v: float) -> void:
		number.text = String.num(v, 4)
		if does.is_valid():
			does.call(v)
		else:
			set_value(key, v))
	if not does.is_valid():
		slider.drag_ended.connect(func(moved: bool) -> void:
			if moved:
				play())
		_sliders[key] = [slider, number]
	return [slider, number]

func _head(column: Container, text: String) -> void:
	var head := Label.new()
	head.text = text
	head.add_theme_color_override("font_color", Color(1.0, 0.8, 0.45))
	column.add_child(head)

func _build() -> void:
	range_scene = Range3.new()
	range_scene.visible = false
	add_child(range_scene)
	_back = ColorRect.new()
	_back.color = Color(0.1, 0.11, 0.12)
	_back.set_anchors_preset(Control.PRESET_FULL_RECT)
	_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_back)
	var page := VBoxContainer.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 10)
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(page)

	var top := HFlowContainer.new()
	page.add_child(top)
	_button(top, "BULLET", show_tab.bind("bullet"))
	_button(top, "GUNSHOT", show_tab.bind("gunshot"))
	_button(top, "RANGE", show_tab.bind("range"))
	_button(top, "Export settings", _export)
	_button(top, "Load from clipboard", _load_clipboard)
	_button(top, "Back to starting settings", func() -> void:
		reset()
		_dirty = 0.0)
	_said = Label.new()
	top.add_child(_said)

	_design = VBoxContainer.new()
	_design.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(_design)
	var picks := HFlowContainer.new()
	_design.add_child(picks)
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
		_show_values()
		_dirty = 0.0)
	picks.add_child(_gun_pick)
	var plays := HFlowContainer.new()
	_design.add_child(plays)
	_button(plays, "Play (Space)", play)
	_button(plays, "Burst of 6", burst)
	_button(plays, "Play starting settings (B)", play_shipped)
	_with_shot = _toggle(plays, "Your own shot first", func(_on: bool) -> void: pass)
	_parts = Label.new()
	plays.add_child(_parts)

	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 14)
	_design.add_child(split)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 400
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	split.add_child(scroll)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(left)
	var tabs := HBoxContainer.new()
	left.add_child(tabs)
	for name_of in CrackSynth.PARTS:
		var b := Button.new()
		b.text = name_of.capitalize()
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(choose.bind(name_of))
		tabs.add_child(b)
		_part_buttons[name_of] = b
	var hush := HBoxContainer.new()
	left.add_child(hush)
	_mute = _toggle(hush, "Mute this part", func(on: bool) -> void:
		muted[part] = on
		play())
	_solo = _toggle(hush, "Solo this part", func(on: bool) -> void:
		soloed = part if on else ""
		play())
	var own := VBoxContainer.new()
	left.add_child(own)
	for row in PART_ROWS:
		_row(own, "part:" + row[0], row[1], row[2], row[3], row[4])
	var groups: Dictionary = {}
	for group in PAGES:
		var column := VBoxContainer.new()
		left.add_child(column)
		_head(column, group[0])
		for row in group[1]:
			_row(column, row[0], row[1], row[2], row[3], row[4])
		groups[group[0]] = column
	set_meta("groups", groups)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right)
	_env = Curve2.new()
	_env.title = "Volume over the part's length  (click adds, right click removes)"
	right.add_child(_env)
	_bend = Curve2.new()
	_bend.title = "Pitch over the pass (1 is what the bullet gives)"
	_bend.most = 3.0
	right.add_child(_bend)
	for editor in [_env, _bend]:
		editor.changed.connect(func() -> void: _dirty = 0.2)
		editor.released.connect(play)
	_plot = Plot.new()
	right.add_child(_plot)
	_notes = TextEdit.new()
	_notes.placeholder_text = "Notes to go with the export"
	_notes.custom_minimum_size.y = 48
	_design.add_child(_notes)

	gunshot = ShotPanel.new()
	gunshot.visible = false
	page.add_child(gunshot)
	_build_range_bar(page)
	choose("crack")

func _build_range_bar(page: Container) -> void:
	_range_bar = VBoxContainer.new()
	_range_bar.visible = false
	page.add_child(_range_bar)
	var buttons := HFlowContainer.new()
	_range_bar.add_child(buttons)
	var guns := OptionButton.new()
	for id in Range3.GUNS:
		guns.add_item(SmallArms.arm(id)["name"])
	guns.focus_mode = Control.FOCUS_NONE
	guns.item_selected.connect(func(i: int) -> void: range_scene.arm_id = Range3.GUNS[i])
	buttons.add_child(guns)
	var sides := OptionButton.new()
	for name_of in ["passes on your left", "passes over you", "passes on your right", "any side"]:
		sides.add_item(name_of)
	sides.focus_mode = Control.FOCUS_NONE
	sides.item_selected.connect(func(i: int) -> void: range_scene.side = i)
	buttons.add_child(sides)
	_button(buttons, "Shot (Space)", func() -> void: range_scene.fire())
	_button(buttons, "Burst of 6", func() -> void: range_scene.burst(6))
	_button(buttons, "Your own shot", func() -> void: range_scene.fire_own())
	var cover := {"walls": false, "trees": false}
	_toggle(buttons, "Wall", func(on: bool) -> void:
		cover["walls"] = on
		range_scene.set_cover(cover["walls"], cover["trees"]))
	_toggle(buttons, "Tree line", func(on: bool) -> void:
		cover["trees"] = on
		range_scene.set_cover(cover["walls"], cover["trees"]))
	_toggle(buttons, "Shots use my gunshot design", func(on: bool) -> void: range_scene.designed = gunshot if on else null)
	var away := _row(_range_bar, "", "Shooter this far (m)", 10.0, 200.0, 5.0, func(v: float) -> void:
		range_scene.away = v
		range_scene.place())
	away[0].value = 60.0
	var miss := _row(_range_bar, "", "Passes your head by (m)", 0.3, 20.0, 0.1, func(v: float) -> void: range_scene.miss = v)
	miss[0].value = 1.5
	var rate := _row(_range_bar, "", "Keep shooting (a second)", 0.0, 12.0, 0.5, func(v: float) -> void: range_scene.rate = v)
	rate[0].value = 0.0
	var hint := Label.new()
	hint.text = "W A S D to walk, hold the right mouse button to look. Your design settings are what you hear."
	_range_bar.add_child(hint)

func show_tab(tab: String) -> void:
	var on := tab == "range"
	range_scene.visible = on
	if on:
		range_scene.camera.make_current()
		CrackSynth.retune()
	else:
		range_scene.rate = 0.0
	_back.visible = not on
	_design.visible = tab == "bullet"
	gunshot.visible = tab == "gunshot"
	_range_bar.visible = on

func choose(name_of: String) -> void:
	part = name_of
	for other in _part_buttons:
		_part_buttons[other].set_pressed_no_signal(other == part)
	_mute.set_pressed_no_signal(muted.get(part, false))
	_solo.set_pressed_no_signal(soloed == part)
	var groups: Dictionary = get_meta("groups")
	var mine := {"crack": ["The bullet", "Crack"], "snap": ["The bullet", "Snap"], "whiz": ["The bullet", "Whiz", "All whizzes"], "whine": ["The bullet", "Whine (heavy rounds)", "All whizzes"]}
	for name_of_group in groups:
		groups[name_of_group].visible = name_of_group in mine[part]
	_show_values()
	_dirty = 0.0

func _show_values() -> void:
	for key in _sliders:
		var v := value_of(key)
		(_sliders[key][0] as HSlider).set_value_no_signal(v)
		(_sliders[key][1] as Label).text = String.num(v, 4)
	if _gun_pick != null:
		_gun_pick.select(GUNS.find(gun))
	if _env != null:
		_env.points = CrackSynth.layers[part]["env"]
		_env.queue_redraw()
		_bend.visible = part in ["whiz", "whine"]
		_bend.points = CrackSynth.layers[part]["pitch"]
		_bend.queue_redraw()

## The wave of the chosen part alone, plain, to draw behind its curve.
func _part_wave() -> PackedFloat32Array:
	var kept: Dictionary = CrackSynth.layers
	CrackSynth.layers = CrackSynth.plain_layers()
	var dice := RandomNumberGenerator.new()
	dice.seed = 7
	var out := PackedFloat32Array()
	if part == "crack":
		var long := GunshotAcoustics.length(maxf(1.05, shot["mach"]), shot["miss"], shot["bore"] * 0.001, shot["bore"] * 0.0041)
		out = Plot.samples(CrackSynth.make(30.0, long, 0.004, [], dice, gun, 0.0))
	elif part == "snap":
		CrackSynth.warm()
		out = CrackSynth._snaps[0]
	else:
		var bore: float = 9.0 if part == "whine" else 5.56
		out = CrackSynth._pass(shot["miss"], shot["mach"], bore, dice)
	CrackSynth.layers = kept
	return out

func redraw() -> void:
	_env.behind = _part_wave()
	_env.queue_redraw()
	_bend.behind = _env.behind
	_bend.queue_redraw()
	var s: Dictionary = _heard(sound)
	_parts.text = "You hear: %s" % (" + ".join(s["parts"]) if not s["parts"].is_empty() else "nothing")
	_plot.put(s["stream"])

func _process(delta: float) -> void:
	if _dirty >= 0.0:
		_dirty -= delta
		if _dirty < 0.0:
			CrackSynth.retune()
			if _design.visible:
				redraw()

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == KEY_SPACE:
		if range_scene.visible:
			range_scene.fire()
		elif gunshot.visible:
			gunshot.play()
		else:
			play()
	elif event.keycode == KEY_B and _design.visible:
		play_shipped()
