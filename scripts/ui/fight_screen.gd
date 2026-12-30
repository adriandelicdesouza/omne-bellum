class_name FightScreen
extends Node3D
## The soldier's level: one man in one fight. Runs the simulation and the heads of everybody in it, and
## shows the little a soldier knows: what he can do here, how he feels, and what the fight is about.
## There is no ammunition counter and no marker over anybody (D16).

const SCENE: String = "res://scenes/firefight.tscn"
const MENU: String = "res://scenes/menu.tscn"
const COUNTRY: String = "res://scenes/war_world.tscn"
const ERA: String = "cold_war"
const ORDERS: Array = [["Follow me", "follow"], ["Go where I am looking", "go"], ["Hold here", "hold"], ["Carry on by yourselves", ""]]

## What the next fight will be; see Firefight._init. "side" and "kit" are the player's.
static var next: Dictionary = {}

var fight: Firefight
var minds: FightMind
var land: FightLandView
var fx: FightFx
var gore: FightGore ## Null when the player has switched blood off.
var sound: FightSound
var driver: FighterDriver
var views: Dictionary = {}
var side: String = "west"
var tally: Dictionary = {"shots": 0, "hits": 0, "felled": 0, "men": 1}
var frozen: bool = false ## Nobody but the player moves. Only the dev console sets it.
var _left_over: float = 0.0
var _eye_before := Vector3.ZERO
var _era_before: Dictionary = {}
var _clock_before: float = 0.0
var _speed_before: float = 1.0
var _gone: float = 0.0 ## Seconds since the player's man fell.
var _message: Label
var _prompt: Label
var _task: Label
var _bearing: Label
var _said_left: float = 0.0
var _task_left: float = 14.0
var _veil: ColorRect
var _paint: ShaderMaterial
var _middle: PanelContainer
var _page: VBoxContainer
var _open: String = ""
var _heads: Label
var _flinch: float = 0.0
var _struck: float = 0.0 ## a round in him, or all but
var _breath: ColorRect
var _far_sight := CameraAttributesPractical.new()
var _glass_sight := CameraAttributesPractical.new() ## the same through a scope
var _last_blood: float = 1.0

const ON_HIM_M: float = 0.75 ## assumption: a round this close to his eyes is on him
const VEIL_CODE: String = """
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float grey = 0.0;
uniform float narrow = 0.0;
uniform float blur = 0.0;
uniform float red = 0.0;
uniform float dark = 0.0;
uniform float struck = 0.0;
void fragment() {
	vec2 p = (SCREEN_UV - 0.5) * vec2(1.25, 1.0);
	float rim = length(p);
	// Only the corners go soft, unless a round is right on him
	vec3 col = textureLod(screen, SCREEN_UV, max(blur * smoothstep(0.40, 0.74, rim) * 3.5, struck * 2.6)).rgb;
	col = mix(col, vec3(dot(col, vec3(0.3, 0.6, 0.1))), grey);
	col *= 1.0 - narrow * smoothstep(0.62 - narrow * 0.34, 0.92 - narrow * 0.28, rim);
	col = mix(col, vec3(0.16, 0.02, 0.012), red * smoothstep(0.34, 0.80, rim));
	COLOR = vec4(col * (1.0 - dark), 1.0);
}
"""

func _ready() -> void:
	DevConsole.attach(self)
	for old in ["SectorSim", "AIDirector", "AudioAcoustics"]: # they belong to the earlier game
		get_node("/root/" + old).process_mode = Node.PROCESS_MODE_DISABLED
	WarDirector.set_process(false) # the country waits: this fight is the same battle seen from nearer
	_clock_before = GameState.sim_seconds
	_speed_before = GameState.time_speed
	GameState.time_speed = 1.0 # a man lives at the speed of the clock (D4)
	_era_before = EraLoader.active_era
	EraLoader.active_era = EraLoader.pack(ERA) if not EraLoader.pack(ERA).is_empty() else _era_before
	PlayerInput.register()
	UserSettings.load_file()
	UserSettings.apply()
	PictureDetail.apply(get_viewport())
	begin(next if not next.is_empty() else invent({}))
	_dress()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _exit_tree() -> void:
	WarDirector.set_process(true)
	EraLoader.active_era = _era_before
	GameState.sim_seconds = _clock_before
	GameState.time_speed = _speed_before
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false

## A fight on its own, away from any campaign. `wish` holds what the player chose; the rest is left to
## chance: {seed, side, attacking, kit, terrain, hour, works, wreck, men, enemy}. Nobody is told how many
## men are on the other side unless he asked for that number.
static func invent(wish: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	if wish.has("seed"):
		rng.seed = int(wish["seed"])
	var mine: String = wish.get("side", "west")
	var attacking: bool = wish.get("attacking", true)
	var theirs := "east" if mine == "west" else "west"
	var strong := rng.randi_range(16, 34)
	var terrain := String(wish.get("terrain", ""))
	if terrain.is_empty():
		terrain = "plains" if wish.has("seed") else ["plains", "coast", "forest", "hills", "marsh", "pass"].pick_random()
	var setup := {
		"seed": rng.randi() & 0xffffff, "terrain": terrain, "hour": wish.get("hour", ""),
		"works": rng.randf_range(0.15, 0.9), "wreck": maxf(0.0, rng.randf_range(-0.5, 0.7)),
		"attackers": mine if attacking else theirs, "side": mine, "kit": wish.get("kit", "rifleman")
	}
	var weak := roundi(strong * rng.randf_range(0.45, 0.95)) # assumption: whoever attacks has usually gathered more men
	setup[setup["attackers"]] = range(strong).map(func(i: int) -> String: return "a%d" % i)
	setup["east" if setup["attackers"] == "west" else "west"] = range(weak).map(func(i: int) -> String: return "d%d" % i)
	for chosen in ["works", "wreck"]:
		if float(wish.get(chosen, -1.0)) >= 0.0:
			setup[chosen] = float(wish[chosen])
	for who in [["men", mine], ["enemy", theirs]]:
		var many := int(wish.get(who[0], 0))
		if many > 0:
			var tag := "a" if who[1] == setup["attackers"] else "d"
			setup[who[1]] = range(many).map(func(i: int) -> String: return "%s%d" % [tag, i])
	setup["wish"] = wish.duplicate()
	setup["wish"].erase("seed") # the next one is somewhere else
	return setup

func begin(setup: Dictionary) -> void:
	next = setup
	side = setup.get("side", "west")
	fight = Firefight.new(setup)
	minds = FightMind.new(fight, int(setup["seed"]))
	land = FightLandView.new()
	add_child(land)
	land.build(fight.ground, int(setup["seed"]))
	fx = FightFx.new()
	add_child(fx)
	fx.watch(fight)
	fx.ground_shake.connect(func(k: float) -> void: driver.shake = maxf(driver.shake, k))
	if UserSettings.values["blood"]:
		gore = FightGore.new()
		add_child(gore)
		gore.watch(fight, fx)
		gore.views = views
	sound = FightSound.new()
	add_child(sound)
	sound.watch(fight)
	driver = FighterDriver.new()
	add_child(driver)
	driver.said.connect(say)
	driver.asked.connect(_on_asked)
	fight.hit.connect(_on_hit)
	fight.passed.connect(_on_passed)
	fight.fell.connect(_on_fell)
	fight.shot.connect(func(who: Rifleman, _from: Vector3, _dir: Vector3) -> void:
		if who.player:
			tally["shots"] += 1)
	fight.ended.connect(func(r: Dictionary) -> void:
		if not String(r["winner"]).is_empty():
			_finish.call_deferred())
	_become(fight.take_over(side, fight.ground.middle, setup.get("kit", "")))

func _become(m: Rifleman) -> void:
	if m == null:
		return
	driver.take(fight, m)
	_eye_before = m.eye()
	_gone = 0.0
	_last_blood = m.blood

# ------------------------------------------------------------------ time

func _process(delta: float) -> void:
	if fight == null:
		return
	if fight.result.is_empty():
		_left_over = minf(_left_over + delta, 0.1)
		while _left_over >= Firefight.STEP:
			_left_over -= Firefight.STEP
			_eye_before = driver.man.eye()
			driver.order(Firefight.STEP)
			if not frozen:
				minds.step(Firefight.STEP)
			fight.step(Firefight.STEP)
			driver.after_step()
	var man := driver.man
	driver.look(delta, _eye_before, clampf(_left_over / Firefight.STEP, 0.0, 1.0))
	sound.ear = driver.camera.global_position
	_draw_men(delta)
	_feel(delta, man)
	if not man.fit() and fight.result.is_empty():
		_gone += delta
	_words(delta, man)

func _draw_men(delta: float) -> void:
	for m in fight.men:
		if not views.has(m.id):
			var v := FighterView.new()
			add_child(v)
			v.follow(m)
			v.ground = fight.ground
			views[m.id] = v
			fx.views[m.id] = v
		var view: FighterView = views[m.id]
		view.update_pose(delta, true)
		if view.lands():
			sound.send("get_down", view.limp.at[Ragdoll.PELVIS], 0.7 / (1.0 + sound.ear.distance_to(m.pos) * 0.15), 0.85)
		view.shadow_only(m == driver.man and not driver.third and m.fit())
		if m == driver.man and not m.fit():
			driver.falling = view.eyes()
			view.visible = false

# ------------------------------------------------------------------ how he feels

func _feel(delta: float, man: Rifleman) -> void:
	_flinch = maxf(0.0, _flinch - delta * 1.3)
	var weak := smoothstep(0.95, Rifleman.FAINT_BLOOD, man.blood)
	_paint.set_shader_parameter("grey", clampf(weak * 0.85 + man.shock * 0.3 + man.suppression * 0.3, 0.0, 1.0))
	_paint.set_shader_parameter("narrow", clampf(man.suppression * 0.85 + weak * 0.4 + (1.0 - man.stamina) * 0.15, 0.0, 1.0))
	_paint.set_shader_parameter("blur", clampf(man.suppression * 0.55 + man.pain * 0.45 + sound.deafened * 0.8, 0.0, 1.0))
	_struck = maxf(0.0, _struck - delta * 2.2)
	_paint.set_shader_parameter("struck", _struck)
	# His breath shows only while he is short of it (D16)
	_breath.visible = man.fit()
	_breath.modulate.a = move_toward(_breath.modulate.a, 0.75 if man.stamina < 0.97 else 0.0, delta * 1.5)
	_breath.size.x = 170.0 * man.stamina
	_breath.color = Color(0.86, 0.87, 0.82).lerp(Color(0.86, 0.45, 0.22), 1.0 - smoothstep(0.1, 0.5, man.stamina))
	_paint.set_shader_parameter("red", clampf(_flinch * 0.85 + minf(0.35, man.bleeding() * 14.0), 0.0, 1.0))
	_paint.set_shader_parameter("dark", clampf((_gone - 0.7) * 0.9, 0.0, 0.94) if not man.fit() else 0.0)

func _on_hit(whom: Rifleman, part: String, by: int) -> void:
	if whom == driver.man:
		_flinch = 1.0
		_struck = 1.0
		driver.shake = maxf(driver.shake, 0.7)
		if whom.fit():
			var words := "You are hit in the %s." % whom.last_spot
			if whom.legless:
				words += " You cannot feel your legs."
			elif not whom.wounds.is_empty() and whom.wounds[-1].get("bone", false):
				words += " Something is broken."
			say(words)
	elif by == driver.man.id and whom.side != side:
		tally["hits"] += 1

## A near miss makes him start. One that all but hits him blurs everything for a moment.
func _on_passed(at: Vector3, _from: Vector3, _speed: float, who: Rifleman) -> void:
	if who != driver.man:
		return
	var miss := at.distance_to(who.eye())
	driver.shake = maxf(driver.shake, 0.45 * clampf(1.0 - miss / 3.0, 0.0, 1.0))
	if miss < ON_HIM_M:
		_struck = maxf(_struck, 0.6)

func _on_fell(whom: Rifleman) -> void:
	if whom.last_hit_by == driver.man.id and whom.side != side:
		tally["felled"] += 1

# ------------------------------------------------------------------ what he is told

func _dress() -> void:
	var under := CanvasLayer.new()
	under.layer = 1
	add_child(under)
	_veil = ColorRect.new()
	_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_paint = ShaderMaterial.new()
	_paint.shader = Shader.new()
	_paint.shader.code = VEIL_CODE
	_veil.material = _paint
	under.add_child(_veil)
	var layer := CanvasLayer.new()
	layer.layer = 2
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	_task = _label(layer, 18, Control.PRESET_CENTER_TOP, Vector2(0.0, 46.0))
	_bearing = _label(layer, 18, Control.PRESET_CENTER_TOP, Vector2(0.0, 18.0))
	_message = _label(layer, 17, Control.PRESET_CENTER_BOTTOM, Vector2(0.0, -132.0))
	_prompt = _label(layer, 17, Control.PRESET_CENTER_BOTTOM, Vector2(0.0, -96.0))
	_heads = _label(layer, 12, Control.PRESET_TOP_LEFT, Vector2(14.0, 14.0))
	_heads.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_heads.visible = false
	_task.text = task_words()
	_breath = ColorRect.new()
	_breath.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_breath.modulate.a = 0.0
	layer.add_child(_breath)
	_breath.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_breath.position = Vector2(28.0, get_viewport().get_visible_rect().size.y - 34.0)
	_breath.size = Vector2(170.0, 3.0)
	driver.camera.attributes = _far_sight
	driver.held.sharpen(_glass_sight)
	_middle = PanelContainer.new()
	_middle.add_theme_stylebox_override("panel", WarWindow._flat(Color(0.05, 0.055, 0.055, 0.82), 28.0))
	layer.add_child(_middle)
	_page = VBoxContainer.new()
	_page.add_theme_constant_override("separation", 8)
	_middle.add_child(_page)
	_middle.visible = false

func _label(layer: CanvasLayer, points: int, where: Control.LayoutPreset, off: Vector2) -> Label:
	var l: Label = WarWindow._text("", points)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.add_theme_constant_override("shadow_outline_size", 4)
	layer.add_child(l)
	l.set_anchors_and_offsets_preset(where)
	l.grow_horizontal = Control.GROW_DIRECTION_END if where == Control.PRESET_TOP_LEFT else Control.GROW_DIRECTION_BOTH
	if where == Control.PRESET_TOP_LEFT:
		l.position = off
	else:
		l.offset_left = 0.0
		l.offset_right = 0.0
		l.offset_top = off.y
		l.offset_bottom = off.y + 26.0
	return l

func task_words() -> String:
	var place: String = next.get("name", "the village")
	if fight.attackers == side:
		return "Take %s, to the north. It falls when only your side is left in it." % place
	return "Hold %s. The attack will come from the south." % place

func say(words: String) -> void:
	_message.text = KeyBindings.shown(words)
	_said_left = 3.2

func _words(delta: float, man: Rifleman) -> void:
	_said_left = maxf(0.0, _said_left - delta)
	_message.modulate.a = minf(1.0, _said_left * 2.0)
	_task_left = maxf(0.0, _task_left - delta)
	_task.modulate.a = minf(1.0, _task_left)
	if fight.held > 1.0 and fight.result.is_empty():
		_task.modulate.a = 1.0
		_task.text = "The village is ours. Hold it." if fight.attackers == side else "They have the village. Get back in."
		_task_left = 3.0
	_bearing.visible = driver.bearing_shown > 0.0 and man.fit()
	if _bearing.visible:
		var deg := int(fposmod(-rad_to_deg(man.yaw), 360.0))
		var to := fight.ground.middle - man.pos
		_bearing.text = "%03d°  %s     Village %d m, %03d°" % [deg, ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][roundi(deg / 45.0) % 8], roundi(to.length() / 10.0) * 10, int(fposmod(rad_to_deg(atan2(to.x, -to.z)), 360.0))]
	if man.fit():
		_prompt.text = KeyBindings.shown(driver.prompt())
	elif _gone > 1.6 and fight.result.is_empty():
		var more: bool = fight.left(side) > 0
		_prompt.text = ("You are dead." if man.dead else "You have passed out. A comrade may still get to you.") + ("\n[Space] Go on as another man" if more else "")
	else:
		_prompt.text = ""
	_heads.visible = _open == "minds"
	if _heads.visible:
		var lines := PackedStringArray()
		for m in fight.men:
			if m.fit():
				lines.append(minds.describe(m))
		_heads.text = "\n".join(lines)

# ------------------------------------------------------------------ keys and pages

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_ESCAPE:
		if _open in ["", "minds"]:
			_show("pause")
		elif _open != "end":
			_close()
	elif event.physical_keycode == KEY_F3:
		_open = "" if _open == "minds" else ("minds" if _open.is_empty() else _open)
	elif event.is_action("show_help") and _open.is_empty():
		_show("keys")
	elif event.physical_keycode == KEY_SPACE and not driver.man.fit() and _gone > 1.6 and fight.result.is_empty():
		var m := fight.take_over(side, driver.man.pos)
		if m != null:
			tally["men"] += 1
			_become(m)
	elif _open == "orders" and event.physical_keycode >= KEY_1 and event.physical_keycode < KEY_1 + ORDERS.size():
		_give(event.physical_keycode - KEY_1)
		get_viewport().set_input_as_handled()

func _on_asked(what: String) -> void:
	if what == "orders" and _open.is_empty():
		_show("orders")

func _give(i: int) -> void:
	_close()
	var man := driver.man
	var at := man.pos
	if ORDERS[i][1] == "go":
		var line := -driver.camera.global_basis.z
		var meets := fight.ground.trace(man.eye(), man.eye() + line * 220.0)
		at = meets["pos"] if not meets.is_empty() else man.eye() + line * 60.0
	var heard := minds.order(man, ORDERS[i][1], at)
	say("Nobody is near enough to hear you." if heard == 0 else ("%s." % ORDERS[i][0] if heard == 1 else "%s. %d men heard you." % [ORDERS[i][0], heard]))

func _close() -> void:
	_open = ""
	_middle.visible = false
	driver.locked = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _show(what: String) -> void:
	_open = what
	for c in _page.get_children():
		_page.remove_child(c)
		c.queue_free()
	_middle.visible = true
	_page.custom_minimum_size.x = 400.0 if what != "orders" else 240.0
	# Orders are shouted while the fight goes on; the other pages stop it
	if what != "orders":
		driver.locked = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_tree().paused = what != "end"
	match what:
		"orders":
			for i in range(ORDERS.size()):
				_page.add_child(WarWindow._text("[%d]  %s" % [i + 1, ORDERS[i][0]], 17))
			_page.add_child(WarWindow._text("[Esc]  Say nothing", 14, WarWindow.DIM))
		"pause":
			_page.add_child(WarWindow._text("PAUSED", 28))
			_page.add_child(_wrapped(task_words()))
			_choice("Go on", _close)
			_choice("Controls", func() -> void: _show("keys"))
			if next.has("handover"):
				_page.add_child(_wrapped("If you leave, the battle goes on without you. The fallen stay fallen."))
			_choice("Back to the country" if next.has("handover") else "Leave the fight", _leave)
		"keys":
			_page.add_child(WarWindow._text("CONTROLS", 28))
			for words in ["[W][A][S][D] move    [Shift] sprint, or steady your aim", "[Mouse wheel] walk slower or faster    [Ctrl] + wheel: stand higher or lower", "[C] crouch    [Z] lie down    [Q][E] lean    [Space] jump or climb", "Left button: fire    Right button: sights    [V] single shots or bursts", "[R] reload    hold [R]: feel how full the magazine is", "[Page up][Page down] set the sights    [B] rest the weapon", "[1] main weapon    [2] pistol    hold [G] grenade    hold [H] smoke", "[5] bandage    [6] tourniquet    [7] morphine    [8] saline", "[F] help a wounded man, or take a fallen man's weapon", "[T] orders to the men near you    [K] compass    [P] third person", "[Alt] look around    [F3] what everybody is thinking"]:
				_page.add_child(WarWindow._text(KeyBindings.shown(words), 15))
			_choice("Back", func() -> void: _close())
		"end": _result()
	_place.call_deferred()

func _place() -> void:
	_middle.reset_size()
	var room := get_viewport().get_visible_rect().size
	_middle.position = (room - _middle.size) * 0.5 if _open != "orders" else Vector2(room.x - _middle.size.x - 40.0, (room.y - _middle.size.y) * 0.5)

func _wrapped(words: String) -> Label:
	var l: Label = WarWindow._text(words, 15)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 400.0
	return l

func _choice(words: String, pressed: Callable) -> void:
	var b := Button.new()
	b.text = words
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_stylebox_override("normal", WarWindow._flat(Color(0.16, 0.17, 0.165, 0.55), 10.0))
	b.add_theme_stylebox_override("hover", WarWindow._flat(Color(0.32, 0.32, 0.28, 0.85), 10.0))
	b.add_theme_stylebox_override("pressed", WarWindow._flat(Color(0.1, 0.1, 0.1, 0.9), 10.0))
	b.pressed.connect(pressed)
	_page.add_child(b)

func _finish() -> void:
	await get_tree().create_timer(2.5).timeout
	if is_inside_tree():
		_show("end")

func _result() -> void:
	var r := fight.result
	var won: bool = r["winner"] == side
	var attacked: bool = r["attackers"] == side
	_page.add_child(WarWindow._text("THE VILLAGE IS YOURS" if won and attacked else ("YOU HELD THE VILLAGE" if won else ("THE ATTACK FAILED" if attacked else "THE VILLAGE IS LOST")), 28))
	_page.add_child(_wrapped("%s You lost %d of %d men." % ["It was over in a minute." if float(r["seconds"]) < 90.0 else "It took %d minutes." % roundi(float(r["seconds"]) / 60.0), (r["lost"][side] as Array).size(), r["started"][side]]))
	_page.add_child(_wrapped("They left %d behind." % (r["lost"][fight.enemy_of(side)] as Array).size()))
	_page.add_child(_wrapped("You fired %d rounds, %d of them hit, and %d men fell to you.%s" % [tally["shots"], tally["hits"], tally["felled"], "" if tally["men"] == 1 else " You were %d different men." % tally["men"]]))
	if not next.has("handover"):
		_choice("Fight somewhere else", func() -> void:
			next = invent(next.get("wish", {"side": side, "attacking": attacked, "kit": next.get("kit", "rifleman")}))
			get_tree().reload_current_scene())
	_choice("Back to the country" if next.has("handover") else "Main menu", _leave)

func _leave() -> void:
	get_tree().paused = false
	var back := MENU
	if next.has("handover"):
		if fight.result.is_empty():
			fight.finish("") # the others fight on; who has fallen so far stays fallen
		FightHandover.conclude(WarDirector.country, next["handover"]["to"], fight.result)
		back = COUNTRY
	next = {}
	get_tree().change_scene_to_file(back)
