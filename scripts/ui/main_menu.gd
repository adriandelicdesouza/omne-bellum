class_name MainMenu
extends Node3D
## The first screen: a list on the left over a slowly turning country. New campaign, saves, settings,
## credits. Escape goes back one page.

const WAR_SCENE: String = "res://scenes/war_world.tscn"

var _page: VBoxContainer
var _panel: PanelContainer
var _setup: WorldSetupUI
var _camera: Camera3D
var _view: ContinentView
var _where: String = "home"
var _angle: float = 0.6
static var _wish: Dictionary = {} ## The fight the player last set up, kept while the game runs.

## What can be chosen before a fight: key, what it is called, then [value, words]. The first is what
## you get without touching it. "", -1 and 0 leave it to chance.
const FIGHT_CHOICES: Array = [
	["attacking", "You", [[true, "Take the village"], [false, "Hold the village"]]],
	["side", "Side", [["west", "West"], ["east", "East"]]],
	["kit", "Job", [["rifleman", "Rifleman"], ["machine_gunner", "Machine gunner"], ["marksman", "Marksman"], ["medic", "Medic"]]],
	["terrain", "Country", [["", "Any"], ["plains", "Plains"], ["coast", "Coast"], ["forest", "Forest"], ["hills", "Hills"], ["marsh", "Marsh"], ["pass", "Mountain pass"], ["mountain", "Mountains"]]],
	["hour", "Time and weather", [["", "Any"], ["early", "Early morning"], ["noon", "Noon"], ["afternoon", "Afternoon"], ["overcast", "Overcast"], ["evening", "Evening"], ["dusk", "Dusk"], ["fog", "Fog"]]],
	["works", "Defences", [[-1.0, "Any"], [0.0, "None"], [0.25, "A few trenches"], [0.6, "Dug in"], [1.0, "Heavily dug in"]]],
	["wreck", "Village", [[-1.0, "Any"], [0.0, "Untouched"], [0.35, "Shelled"], [0.8, "In ruins"]]],
	["men", "Your men", [[0, "Not said"], [1, "Only you"], [4, "4"], [8, "8"], [16, "16"], [32, "32"], [64, "64"]]],
	["enemy", "Their men", [[0, "Not said"], [1, "1"], [4, "4"], [8, "8"], [16, "16"], [32, "32"], [64, "64"]]],
]


func _ready() -> void:
	DevConsole.attach(self)
	WarWindow.dress()
	for old in ["SectorSim", "AIDirector"]: # they belong to the earlier game
		get_node("/root/" + old).process_mode = Node.PROCESS_MODE_DISABLED
	WarDirector.campaign_active = false
	UserSettings.load_file()
	UserSettings.apply()
	PictureDetail.apply(get_viewport())
	_backdrop()
	var layer := CanvasLayer.new()
	add_child(layer)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", WarWindow._flat(Color(WarWindow.PANEL, 0.82), 34.0))
	layer.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	_panel.custom_minimum_size.x = 430.0
	_page = VBoxContainer.new()
	_page.add_theme_constant_override("separation", 10)
	_page.alignment = BoxContainer.ALIGNMENT_CENTER
	_panel.add_child(_page)
	show_page("home")
	_raise_land.call_deferred()


func _backdrop() -> void:
	var we := WorldEnvironment.new()
	we.environment = Environment.new()
	we.environment.background_mode = Environment.BG_COLOR
	we.environment.background_color = Color("7d8278")
	we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	we.environment.ambient_light_color = Color(0.6, 0.66, 0.76)
	we.environment.ambient_light_energy = 0.75
	we.environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	we.environment.fog_enabled = true
	we.environment.fog_light_color = Color("7d8278")
	we.environment.fog_density = 0.0011
	we.environment.adjustment_enabled = true
	we.environment.adjustment_saturation = 0.95
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.45, -0.9, 0.0)
	sun.light_color = Color(1.0, 0.82, 0.62)
	sun.light_energy = 1.75
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 420.0
	add_child(sun)
	_camera = Camera3D.new()
	_camera.fov = 30.0
	_camera.far = 3000.0
	add_child(_camera)
	_camera.make_current()


## A country of its own, only to look at. The menu is there first.
func _raise_land() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var war := CountryWar.new()
	war.bind(HexWorld.new({"seed": 31, "radius": 2, "opening": "quiet"}), LogisticsEconomy.new(), BaseBuilder.new(), DeploymentManager.new(), VehicleRegistry.new())
	war.begin()
	_view = ContinentView.new()
	add_child(_view)
	_view.build(war, "west")


func _process(delta: float) -> void:
	_angle += delta * 0.015
	var focus := Vector3(-30.0, 4.0, 0.0)
	_camera.look_at_from_position(focus + Vector3(sin(_angle) * 190.0, 72.0, cos(_angle) * 190.0), focus)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _where != "home" and _where != "setup":
		show_page("home")


func show_page(where: String) -> void:
	_where = where
	for child in _page.get_children():
		_page.remove_child(child)
		child.queue_free()
	_panel.visible = where != "setup"
	match where:
		"home": _home()
		"load": _saves()
		"settings": _settings()
		"credits": _credits()
		"soldier": _soldier()
		"setup": _new_campaign()


func _home() -> void:
	_page.add_child(WarWindow._text("OMNE BELLUM", 40))
	_gap(18.0)
	var saves: Array[Dictionary] = _good_saves()
	if not saves.is_empty():
		_choice("Go on with %s" % _save_name(saves[0]), func() -> void: load_save(saves[0]["slot"]))
	_choice("New campaign", func() -> void: show_page("setup"))
	_choice("Fight as a soldier", func() -> void: show_page("soldier"))
	var b: Button = _choice("Load", func() -> void: show_page("load"))
	b.disabled = saves.is_empty()
	b.tooltip_text = "There are no saved campaigns yet." if saves.is_empty() else ""
	_choice("Settings", func() -> void: show_page("settings"))
	_choice("Credits", func() -> void: show_page("credits"))
	_choice("Quit", func() -> void: get_tree().quit())


## One fight away from any campaign. How many men there are is not said unless the player says it.
func _soldier() -> void:
	_page.add_child(WarWindow._text("FIGHT AS A SOLDIER", 28))
	_page.add_child(_long("One village, two sides, and you are one of the men. When he falls you go on as another."))
	_gap(2.0)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 5)
	_page.add_child(grid)
	for row in FIGHT_CHOICES:
		grid.add_child(WarWindow._text(row[1], 15, WarWindow.DIM))
		grid.add_child(_pick(row[0], row[2]))
	_gap(4.0)
	_choice("Go", func() -> void:
		FightScreen.next = FightScreen.invent(_wish)
		get_tree().change_scene_to_file(FightScreen.SCENE))
	_choice("Back", func() -> void: show_page("home"))


## A list to pick one value of `_wish` from.
func _pick(key: String, choices: Array) -> OptionButton:
	var list := OptionButton.new()
	list.focus_mode = Control.FOCUS_NONE
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_font_size_override("font_size", 15)
	list.add_theme_color_override("font_color", WarWindow.INK)
	list.add_theme_stylebox_override("normal", WarWindow._flat(Color(0.16, 0.17, 0.165, 0.55), 5.0))
	list.add_theme_stylebox_override("hover", WarWindow._flat(Color(0.32, 0.32, 0.28, 0.85), 5.0))
	list.add_theme_stylebox_override("pressed", WarWindow._flat(Color(0.1, 0.1, 0.1, 0.9), 5.0))
	for i in range(choices.size()):
		list.add_item(choices[i][1])
		if _wish.has(key) and _wish[key] == choices[i][0]:
			list.select(i)
	_wish[key] = choices[list.selected][0]
	list.item_selected.connect(func(i: int) -> void: _wish[key] = choices[i][0])
	return list


func _new_campaign() -> void:
	if _setup == null:
		var layer := CanvasLayer.new()
		layer.layer = 2
		add_child(layer)
		_setup = WorldSetupUI.new()
		layer.add_child(_setup)
		_setup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_setup.back_requested.connect(func() -> void:
			_setup.visible = false
			show_page("home"))
		_setup.launch_requested.connect(launch)
	_setup.visible = true


func launch(config: Dictionary) -> void:
	WarDirector.start_new_campaign(config)
	get_tree().change_scene_to_file(WAR_SCENE)


func load_save(slot: String) -> void:
	if WarDirector.load_campaign(slot) and WarDirector.country != null:
		get_tree().change_scene_to_file(WAR_SCENE)
		return
	WarDirector.campaign_active = false
	show_page("load")
	_page.add_child(WarWindow._text("That save could not be opened.", 15, WarWindow.BAD))


func _good_saves() -> Array[Dictionary]:
	return WarDirector.list_saves().filter(func(s: Dictionary) -> bool: return String(s["error"]).is_empty())


func _save_name(s: Dictionary) -> String:
	var called: String = s["name"] if not String(s["name"]).is_empty() else String(s["slot"])
	return "%s, day %d%s" % [called, s["day"], " (autosave)" if s["slot"] == "autosave" else ""]


func _saves() -> void:
	_page.add_child(WarWindow._text("LOAD", 28))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(360.0, 380.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	_page.add_child(scroll)
	for s in _good_saves():
		var slot: String = s["slot"]
		var row := HBoxContainer.new()
		var when: Dictionary = Time.get_datetime_dict_from_unix_time(int(s["saved_utc"]) + Time.get_time_zone_from_system()["bias"] * 60)
		var b: Button = _button("%s\n%04d-%02d-%02d %02d:%02d, %d hexagons" % [_save_name(s), when["year"], when["month"], when["day"], when["hour"], when["minute"], s["hex_count"]], func() -> void: load_save(slot))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
		var gone: Button = _button("Delete", Callable())
		gone.pressed.connect(func() -> void:
			if gone.text == "Delete":
				gone.text = "Really?"
			else:
				WarDirector.delete_save(slot)
				show_page("load"))
		row.add_child(gone)
		list.add_child(row)
	_choice("Back", func() -> void: show_page("home"))


func _settings() -> void:
	_page.add_child(WarWindow._text("SETTINGS", 28))
	_page.add_child(WarWindow._text("Sound", 15, WarWindow.DIM))
	var volume := HSlider.new()
	volume.max_value = 1.0
	volume.step = 0.05
	volume.value = float(UserSettings.values["volume"])
	volume.value_changed.connect(func(v: float) -> void:
		UserSettings.put("volume", v)
		UserSettings.apply())
	_page.add_child(volume)
	var full: Button = _choice("", Callable())
	var name_it := func() -> void: full.text = "Full screen: %s" % ("on" if UserSettings.values["fullscreen"] else "off")
	name_it.call()
	full.pressed.connect(func() -> void:
		UserSettings.put("fullscreen", not UserSettings.values["fullscreen"])
		UserSettings.apply()
		name_it.call())
	var blood: Button = _choice("", Callable())
	var say_blood := func() -> void: blood.text = "Blood and wounds: %s" % ("on" if UserSettings.values["blood"] else "off")
	say_blood.call()
	blood.pressed.connect(func() -> void:
		UserSettings.put("blood", not UserSettings.values["blood"])
		say_blood.call())
	var detail: Button = _choice("", Callable())
	var say_detail := func() -> void:
		var level: int = int(UserSettings.values["detail"])
		detail.text = "Picture detail: %s" % ("chosen for this PC (%s)" % PictureDetail.NAMES[PictureDetail.suggested()] if level == 0 else PictureDetail.NAMES[level])
	say_detail.call()
	detail.pressed.connect(func() -> void:
		UserSettings.put("detail", float((int(UserSettings.values["detail"]) + 1) % 4))
		PictureDetail.apply(get_viewport())
		say_detail.call())
	_gap(8.0)
	for words in ["Left mouse: pick, or drag the land", "Right mouse: turn and tilt", "Wheel: closer and further", "W A S D: move    Q E: turn    H: home", "Space: pause    1 2 3: speed    T: technology    F5: save"]:
		_page.add_child(WarWindow._text(words, 14, WarWindow.DIM))
	_choice("Back", func() -> void: show_page("home"))


func _credits() -> void:
	_page.add_child(WarWindow._text("CREDITS", 28))
	for words in ["Some 3D models are from poly.pizza, under Creative Commons Attribution 3.0, and were changed for this game:"]:
		_page.add_child(_long(words))
	for m in Credits.MODELS:
		_page.add_child(WarWindow._text("%s, by %s" % [m[1], m[2]], 13, WarWindow.DIM))
	_page.add_child(_long("Made with the Godot Engine, under the MIT licence."))
	_choice("Back", func() -> void: show_page("home"))


func _long(words: String) -> Label:
	var l: Label = WarWindow._text(words, 14)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 360.0
	return l


func _gap(tall: float) -> void:
	var c := Control.new()
	c.custom_minimum_size.y = tall
	_page.add_child(c)


func _button(words: String, pressed: Callable) -> Button:
	var b := Button.new()
	b.text = words
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_color_override("font_color", WarWindow.INK)
	b.add_theme_stylebox_override("normal", WarWindow._flat(Color(0.16, 0.17, 0.165, 0.55), 10.0))
	b.add_theme_stylebox_override("hover", WarWindow._flat(Color(0.32, 0.32, 0.28, 0.85), 10.0))
	b.add_theme_stylebox_override("pressed", WarWindow._flat(Color(0.1, 0.1, 0.1, 0.9), 10.0))
	b.add_theme_stylebox_override("disabled", WarWindow._flat(Color(0.12, 0.12, 0.12, 0.35), 10.0))
	if pressed.is_valid():
		b.pressed.connect(pressed)
	return b


func _choice(words: String, pressed: Callable) -> Button:
	var b: Button = _button(words, pressed)
	_page.add_child(b)
	return b
