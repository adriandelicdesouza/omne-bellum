extends VBoxContainer
## The gunshot designer's screen. The lab keeps the design; this draws and plays it.

const Shot: GDScript = preload("res://scripts/ui/sound_lab_shot.gd")
const Curve2: GDScript = preload("res://scripts/ui/sound_lab_curve.gd")
const Plot: GDScript = preload("res://scripts/ui/sound_lab_plot.gd")
const COMMON: Array = [["gain", "Volume", 0.0, 3.0, 0.05], ["offset_ms", "Starts at (ms)", -80.0, 300.0, 1.0], ["pitch", "Pitch", 0.4, 2.0, 0.01],
	["hp_hz", "Cut lows below (Hz)", 20.0, 8000.0, 10.0], ["lp_hz", "Cut highs above (Hz)", 100.0, 20000.0, 50.0], ["drive", "Saturation", 0.0, 10.0, 0.1], ["length_ms", "Length (ms)", 3.0, 3000.0, 1.0]]
const OWN: Dictionary = {"transient": [["noise", "Recording (0), click (1), blast wave (2)", 0.0, 2.0, 1.0], ["blast_ms", "Blast positive phase (ms)", 0.1, 3.0, 0.05],
	["ground_ms", "Ground bounce after (ms)", 0.0, 20.0, 0.2], ["ground", "Ground bounce strength", 0.0, 1.0, 0.05]], "body": [], "mech": [],
	"sub": [["from_hz", "Sub starts at (Hz)", 40.0, 300.0, 1.0], ["to_hz", "Sub falls to (Hz)", 20.0, 200.0, 1.0]],
	"tail": [["fade_in_ms", "Fade in (ms)", 0.0, 300.0, 1.0], ["noise", "Synth tail (1) or recording (0)", 0.0, 1.0, 1.0]]}
const MASTER: Array = [["master:low_db", "EQ lows, 150 Hz (dB)", -12.0, 12.0, 0.5], ["master:mid_hz", "EQ middle at (Hz)", 100.0, 5000.0, 10.0], ["master:mid_db", "EQ middle (dB)", -12.0, 12.0, 0.5],
	["master:mid_q", "EQ middle narrowness", 0.3, 8.0, 0.1], ["master:high_db", "EQ highs, 5 kHz (dB)", -12.0, 12.0, 0.5], ["master:drive", "Saturation", 0.0, 10.0, 0.1],
	["master:squash", "Parallel compression", 0.0, 1.0, 0.05], ["master:gain", "Into the limiter", 0.2, 4.0, 0.05], ["master:ceiling_db", "Soft limiter ceiling (dB)", -12.0, 0.0, 0.5]]
const VARY: Array = [["vary:pitch_st", "Pitch spread (semitones)", 0.0, 3.0, 0.1], ["vary:gain_db", "Volume spread (dB)", 0.0, 6.0, 0.25], ["vary:time_ms", "Timing spread (ms)", 0.0, 20.0, 0.5]]

var designs: Dictionary = {"own": Shot.defaults("own"), "far": Shot.defaults("far")}
var design: Dictionary = designs["own"] ## the one on the screen
var _views: OptionButton
var _far: Array ## the slider and number of how far off
var _kept: Array = [] ## a few takes of the far design for the range, made as they are needed
var _kept_for: String = ""
var part: String = "body"
var muted: Dictionary = {}
var soloed: String = ""
var _sliders: Dictionary = {} ## key -> [slider, number]; keys without a section belong to the chosen part
var _tabs: Dictionary = {}
var _own: Dictionary = {}
var _env: Control
var _plot: Control
var _guns: OptionButton
var _mute: CheckBox
var _solo: CheckBox
var _player := AudioStreamPlayer.new()
var _voices: Array[AudioStreamPlayer] = []
var _rng := RandomNumberGenerator.new()
var _dirty: float = -1.0

func _init() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL

func _ready() -> void:
	add_child(_player)
	for i in range(10):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_voices.append(p)
	var top := HFlowContainer.new()
	add_child(top)
	_views = OptionButton.new()
	_views.add_item("Designing: your own shot")
	_views.add_item("Designing: a shot fired at you")
	_views.focus_mode = Control.FOCUS_NONE
	_views.item_selected.connect(func(i: int) -> void:
		design = designs["own" if i == 0 else "far"]
		show_values())
	top.add_child(_views)
	_guns = OptionButton.new()
	for id in Shot.GUNS:
		_guns.add_item("Recordings: " + id.replace("_", " "))
	_guns.focus_mode = Control.FOCUS_NONE
	_guns.item_selected.connect(func(i: int) -> void:
		for view in designs:
			designs[view]["gun"] = Shot.GUNS[i]
		_dirty = 0.0)
	top.add_child(_guns)
	_button(top, "Play (Space)", play)
	_button(top, "Rapid fire, 8 variations", rapid)
	_button(top, "Play the game's shot", func() -> void:
		var plain: Dictionary = Shot.defaults(design["view"])
		plain["gun"] = design["gun"]
		plain["far_m"] = design["far_m"]
		_player.stream = Shot.stream(Shot.stereo(plain))
		_player.volume_db = _loudness()
		_player.play())

	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 14)
	add_child(split)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 420
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	split.add_child(scroll)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(left)
	var tabs := HBoxContainer.new()
	left.add_child(tabs)
	for name_of in Shot.PARTS:
		var b := _button(tabs, {"mech": "Mechanics", "sub": "Sub"}.get(name_of, name_of.capitalize()), choose.bind(name_of))
		b.toggle_mode = true
		_tabs[name_of] = b
	var hush := HBoxContainer.new()
	left.add_child(hush)
	_mute = _check(hush, "Mute this layer", func(on: bool) -> void:
		muted[part] = on
		play())
	_solo = _check(hush, "Solo this layer", func(on: bool) -> void:
		soloed = part if on else ""
		play())
	var common := VBoxContainer.new()
	left.add_child(common)
	for row in COMMON:
		_row(common, row)
	var far := VBoxContainer.new()
	left.add_child(far)
	_row(far, ["top:far_m", "Heard from (m)", 10.0, 600.0, 5.0])
	_far = _sliders["top:far_m"]
	_sliders.erase("top:far_m")
	for name_of in Shot.PARTS:
		var column := VBoxContainer.new()
		left.add_child(column)
		_own[name_of] = column
		for row in OWN[name_of]:
			_row(column, [name_of + ":" + row[0]] + row.slice(1))
	_head(left, "Master chain")
	for row in MASTER:
		_row(left, row)
	_head(left, "Variations for rapid fire")
	for row in VARY:
		_row(left, row)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right)
	_env = Curve2.new()
	_env.title = "This layer's volume over time  (click adds, right click removes)"
	right.add_child(_env)
	_env.changed.connect(func() -> void: _dirty = 0.3)
	_env.released.connect(play)
	_plot = Plot.new()
	right.add_child(_plot)
	choose(part)

func _button(box: Container, text: String, does: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(does)
	box.add_child(b)
	return b

func _check(box: Container, text: String, does: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.focus_mode = Control.FOCUS_NONE
	c.toggled.connect(does)
	box.add_child(c)
	return c

func _head(column: Container, text: String) -> void:
	var head := Label.new()
	head.text = text
	head.add_theme_color_override("font_color", Color(1.0, 0.8, 0.45))
	column.add_child(head)

func _row(column: Container, row: Array) -> void:
	var line := HBoxContainer.new()
	column.add_child(line)
	var label := Label.new()
	label.text = row[1]
	label.custom_minimum_size.x = 200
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
		number.text = String.num(v, 3)
		set_value(key, v))
	slider.drag_ended.connect(func(moved: bool) -> void:
		if moved:
			play())
	_sliders[key] = [slider, number]

func _where(key: String) -> Array:
	return key.split(":") if ":" in key else [part, key]

func set_value(key: String, v: float) -> void:
	if key == "top:far_m":
		design["far_m"] = v
	else:
		var at := _where(key)
		design[at[0]][at[1]] = v
	_dirty = 0.3

## The layers that are to be heard.
func heard() -> Array:
	return Shot.PARTS.filter(func(p: String) -> bool: return not muted.get(p, false) and (soloed == "" or soloed == p))

func built(vary: float = 0.0, of: Dictionary = design) -> AudioStreamWAV:
	return Shot.stream(Shot.stereo(of, heard(), _rng if vary > 0.0 else null, vary))

## A shot from `far_m` for the range: one of a few takes, so that a burst does not stop to build them.
func far_take(far_m: float) -> AudioStreamWAV:
	var far: Dictionary = designs["far"]
	far["far_m"] = snappedf(far_m, 5.0) # near enough the same, so that takes are used again
	var now := JSON.stringify([far, heard()])
	if now != _kept_for:
		_kept_for = now
		_kept = []
	if _kept.size() < 3:
		_kept.append(built(1.0, far))
		return _kept.back()
	return _kept[_rng.randi_range(0, _kept.size() - 1)]

## The game's own level for where it is heard from.
func _loudness() -> float:
	return linear_to_db(FightSound.others_gain(design["far_m"]) * FightSound.BOOM) if design["view"] == "far" else 0.0

func play() -> void:
	var made := built()
	_player.stream = made
	_player.volume_db = _loudness()
	_player.play()
	_plot.put(made)
	_dirty = -1.0

## Your own rifle with your own design, whichever is on the screen.
func play_own() -> void:
	_player.stream = built(1.0, designs["own"])
	_player.volume_db = 0.0
	_player.play()

func rapid() -> void:
	_rng.randomize()
	var takes: Array = []
	for i in range(8):
		takes.append(built(1.0))
	for i in range(8):
		_voices[i].stream = takes[i]
		_voices[i].volume_db = _loudness()
		_voices[i].play()
		await get_tree().create_timer(0.092).timeout

func choose(name_of: String) -> void:
	part = name_of
	for other in _tabs:
		_tabs[other].set_pressed_no_signal(other == part)
		_own[other].visible = other == part
	_mute.set_pressed_no_signal(muted.get(part, false))
	_solo.set_pressed_no_signal(soloed == part)
	show_values()

func show_values() -> void:
	for key in _sliders:
		var at := _where(key)
		var v: float = design[at[0]].get(at[1], 0.0)
		(_sliders[key][0] as HSlider).set_value_no_signal(v)
		(_sliders[key][1] as Label).text = String.num(v, 3)
	_guns.select(Shot.GUNS.find(design["gun"]))
	_views.select(0 if design["view"] == "own" else 1)
	_far[0].get_parent().visible = design["view"] == "far"
	(_far[0] as HSlider).set_value_no_signal(design["far_m"])
	(_far[1] as Label).text = String.num(design["far_m"], 0)
	_env.points = design[part]["env"]
	_env.queue_redraw()
	_dirty = 0.0

## Takes back one design of an export.
func take_in(got: Dictionary, view: String = "own") -> void:
	var into: Dictionary = designs[view]
	for section in got:
		if section == "gun" and got[section] in Shot.GUNS:
			into["gun"] = got[section]
		elif section == "far_m":
			into["far_m"] = float(got[section])
		elif into.get(section) is Dictionary and got[section] is Dictionary:
			for key in got[section]:
				if into[section].has(key):
					into[section][key] = got[section][key]
	show_values()

func reset() -> void:
	var view: String = design["view"]
	designs = {"own": Shot.defaults("own"), "far": Shot.defaults("far")}
	design = designs[view]
	show_values()

func _process(delta: float) -> void:
	if _dirty >= 0.0 and is_visible_in_tree():
		_dirty -= delta
		if _dirty < 0.0:
			var x: PackedFloat32Array = Shot.part(design, part, _rng)
			_env.behind = x
			_env.queue_redraw()
			_plot.put(built())
