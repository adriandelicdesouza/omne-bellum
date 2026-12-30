class_name WarWorld
extends Node3D
## The country screen: you look down on the whole country and run it from there. Click a base, a building
## or a piece of ground and its window opens beside it. Nothing else is pinned to the screen but the clock
## and names. The other side's commander is stepped here, because the war itself may not know about AI (D21).

const MENU_SCENE: String = "res://scenes/menu.tscn"
const AUTOSAVE_SEC: float = 300.0
const ZOOM_NEAR: float = 9.0
const LENS: float = 16.0 ## A very long lens: near things and far things are almost the same size, as on a model.
const AWAY: float = 2.73 ## How much further the long lens stands off to show as much.
const SPEEDS: Array[float] = [1.0, 2.0, 4.0]
const NOTE_SEC: float = 14.0

var view: ContinentView
var sound: CountrySound
var window: WarWindow
var tech: TechWindow
var enemy: CountryCommander
var camera: Camera3D

var _overlay: Control
var _menu: PanelContainer
var _icons: ModelIcons
var _sun: DirectionalLight3D
var _env: Environment
var _focus := Vector3.ZERO
var _zoom: float = 120.0
var _zoom_to: float = 120.0
var _turn: float = 0.62
var _tilt: float = 0.84 ## radians above the ground
var _spin: bool = false
var _placing: String = "" ## what the pointer is about to put down
var bar: TrenchBar
var _hand := PackedVector2Array() ## the line being drawn by hand, in metres from the middle of the base
var _drawing: bool = false
var _strokes: Array[Array] = [] ## what each stroke put down, for undo
var _seen: String = "" ## the stroke the pointer last showed
var _place_tip: String = "" ## what a trench in hand would be good for
var _place_in: Vector2i
var _place_yaw: float = 0.0
var _line_from: Variant = null ## where a trench or wall begins
var _place_why: String = ""
var _far: float = 400.0
var _drag: bool = false
var _moved: float = 0.0
var _anchor := Vector3.ZERO
var _notes: Array[Dictionary] = []
var _tick: float = 0.0
var _autosave: float = 0.0
var _last_speed: float = 1.0


func _ready() -> void:
	DevConsole.attach(self)
	for old in ["SectorSim", "AIDirector"]: # they belong to the earlier game
		get_node("/root/" + old).process_mode = Node.PROCESS_MODE_DISABLED
	if not WarDirector.campaign_active or WarDirector.country == null:
		WarDirector.start_new_campaign({})
	var war: CountryWar = WarDirector.country
	var me: String = WarDirector.player_faction
	enemy = CountryCommander.new(war.enemy_of(me), String(WarDirector.config.get("enemy_doctrine", "methodical")))
	GameState.set_mode(GameState.Mode.MAP_TABLE) # the only place besides the bunk where time may change pace (D4)
	GameState.set_time_speed(1.0)
	WarWindow.dress()
	_light()
	view = ContinentView.new()
	add_child(view)
	view.build(war, me)
	sound = CountrySound.new()
	add_child(sound)
	sound.watch(view)
	add_to_group("picture_detail")
	PictureDetail.apply(get_viewport())
	_far = view.size() * 2.1
	camera = Camera3D.new()
	camera.fov = LENS
	camera.far = 9000.0
	add_child(camera)
	camera.make_current()
	_focus = view.centre_of(war.home_of(me))
	_place_camera()
	_build_screen(war, me)
	WarDirector.radio_message.connect(_on_message)
	WarDirector.campaign_ended.connect(_on_ended)
	if war.clock_sec < 1.0:
		_note("Click your town to build. Soldiers come by themselves as rations, kits and rifles allow.", "normal")
		_note("Click ground next to it to build a new base. Press T for technology.", "normal")
		_note("Drag with the right mouse button to turn the view, and use the wheel to come closer.", "normal")
	if bool(WarDirector._last_victory_status.get("decided", false)):
		_on_ended(WarDirector._last_victory_status)


func _light() -> void:
	var we := WorldEnvironment.new()
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.ssao_enabled = true
	_env.ssao_radius = 2.5
	_env.ssao_intensity = 1.6
	_env.fog_enabled = true
	_env.fog_sky_affect = 0.0
	_env.tonemap_white = 7.0
	_env.glow_enabled = true # fire and tracer shine
	_env.glow_hdr_threshold = 1.5
	_env.glow_intensity = 0.32
	_env.glow_bloom = 0.0
	_env.adjustment_enabled = true
	_env.adjustment_saturation = 0.9
	_env.adjustment_contrast = 1.1
	we.environment = _env
	add_child(we)
	_sun = DirectionalLight3D.new()
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_sun.shadow_blur = 0.6
	# Through a long lens nothing is close by, so the shadow map is spent on where the land is.
	_sun.directional_shadow_split_1 = 0.62
	_sun.directional_shadow_split_2 = 0.74
	_sun.directional_shadow_split_3 = 0.86
	_sun.directional_shadow_blend_splits = false
	_sun.directional_shadow_fade_start = 0.98
	add_child(_sun)


## The player's Picture detail, or what suits this graphics chip.
func set_detail(look: Dictionary) -> void:
	_env.ssao_enabled = look["ssao"]
	_sun.directional_shadow_mode = look["splits"]
	view.set_detail(look)


## The hour shows, but night stays bright enough to work by.
func _daylight() -> void:
	var hour: float = WarDirector.day_time_hours
	var day: float = smoothstep(4.5, 8.0, hour) * (1.0 - smoothstep(18.5, 21.5, hour))
	var low: float = 1.0 - clampf(1.0 - absf(hour - 13.0) / 7.0, 0.0, 1.0)
	_sun.rotation = Vector3(-lerpf(0.78, 0.4, low), lerpf(-1.2, 1.2, clampf((hour - 5.0) / 16.0, 0.0, 1.0)), 0.0)
	_sun.light_color = Color(0.55, 0.65, 0.9).lerp(Color("ffe8cb").lerp(Color(1.0, 0.72, 0.46), low * low), day)
	_sun.light_energy = lerpf(0.9, 2.7, day) * (1.0 - 0.35 * WarDirector.weather_rain)
	_env.ambient_light_color = Color(0.36, 0.43, 0.6).lerp(Color(0.56, 0.68, 0.88), day)
	_env.ambient_light_energy = lerpf(1.1, 0.62, day)
	var haze: Color = Color(0.05, 0.07, 0.11).lerp(Color("7d8278"), day)
	_env.background_color = haze
	_env.fog_light_color = haze
	_env.fog_density = 0.00005 + 0.00024 * WarDirector.weather_fog
	view.sun_way = _sun.global_basis.z
	view.daylight = day
	_sun.directional_shadow_max_distance = _zoom * AWAY * lerpf(2.2, 1.3, smoothstep(0.3, 0.75, _tilt))


func _build_screen(war: CountryWar, me: String) -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_icons = ModelIcons.new()
	add_child(_icons)
	_overlay = Control.new()
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	layer.add_child(_overlay)
	window = WarWindow.new()
	layer.add_child(window)
	window.setup(war, me, _icons)
	for id in ["bmats", "rmats", "emats", "salvage", "coal", "components"] + CountryWar.FACTORY_ITEMS + CountryWar.BUILDABLE + CountryWar.DEFENCE_WORTH.keys():
		_icons.of(id) # photographed before the first window opens
	window.close_wanted.connect(func() -> void: window.visible = false)
	window.place_wanted.connect(start_placing)
	window.tech_wanted.connect(show_tech)
	tech = TechWindow.new()
	layer.add_child(tech)
	tech.setup(war, me)
	bar = TrenchBar.new()
	bar.visible = false
	layer.add_child(bar)
	bar.kind_picked.connect(func(id: String) -> void:
		_placing = id
		_line_from = null
		_drawing = false
		view.hide_ghost())
	bar.undo_wanted.connect(_undo)
	_menu = PanelContainer.new()
	_menu.visible = false
	_menu.add_theme_stylebox_override("panel", WarWindow._flat(WarWindow.PANEL, 18.0))
	layer.add_child(_menu)


# ------------------------------------------------------------------ every frame

func _process(delta: float) -> void:
	var war: CountryWar = WarDirector.country
	if war == null:
		return
	if not _menu.visible and GameState.time_speed > 0.0:
		enemy.step(delta * GameState.time_speed, war)
	_move_camera(delta)
	_daylight()
	_tick -= delta
	if _tick <= 0.0:
		_tick = 0.2
		window.refresh()
		tech.refresh()
	_place_window()
	if bar.visible:
		_place_bar()
	_move_ghost()
	for n in _notes:
		n["left"] = float(n["left"]) - delta
	_notes = _notes.filter(func(n: Dictionary) -> bool: return n["left"] > 0.0)
	_overlay.queue_redraw()
	_autosave += delta
	if _autosave >= AUTOSAVE_SEC and WarDirector.campaign_active:
		_autosave = 0.0
		WarDirector.save_campaign("autosave")


func _move_camera(delta: float) -> void:
	var push := Vector2.ZERO
	if not _menu.visible:
		push = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		if Input.is_physical_key_pressed(KEY_Q):
			_turn += delta * 1.4
		if Input.is_physical_key_pressed(KEY_E):
			_turn -= delta * 1.4
	_focus += Vector3(push.x, 0.0, push.y).rotated(Vector3.UP, _turn) * _zoom * 0.9 * delta
	var edge: float = view.size()
	_focus.x = clampf(_focus.x, -edge, edge)
	_focus.z = clampf(_focus.z, -edge, edge)
	_zoom = lerpf(_zoom, _zoom_to, 1.0 - exp(-delta * 9.0))
	_place_camera()


func _place_camera() -> void:
	_focus.y = lerpf(_focus.y, maxf(0.0, view.ground(_focus.x, _focus.z)), 0.15)
	var back := Vector3(0.0, sin(_tilt), cos(_tilt)).rotated(Vector3.UP, _turn) * _zoom * AWAY
	var at: Vector3 = _focus + back
	at.y = maxf(at.y, view.ground(at.x, at.z) + 1.5)
	camera.look_at_from_position(at, _focus)
	camera.near = maxf(0.05, _zoom * AWAY * 0.3 * sin(_tilt))
	view.look_at_place(_focus, _zoom)


## The window stays beside what it belongs to, and on the screen.
func _place_window() -> void:
	if not window.visible:
		return
	var room: Vector2 = get_viewport().get_visible_rect().size
	var size: Vector2 = window.size
	if window.put != null: # the player has moved it
		window.position = (window.put as Vector2).clamp(Vector2.ZERO, (room - size).max(Vector2.ZERO))
		return
	size.y = maxf(size.y, window.reserve()) # so that its buttons stay where they are when the page changes
	var at := Vector2.ZERO
	if not camera.is_position_behind(_anchor):
		at = camera.unproject_position(_anchor)
	var spot := Vector2(at.x + 46.0, at.y - size.y * 0.35)
	if spot.x + size.x > room.x - 12.0:
		spot.x = at.x - 46.0 - size.x
	window.position = spot.clamp(Vector2(12.0, 40.0), (room - size - Vector2(12.0, 12.0)).max(Vector2(12.0, 40.0)))


# ------------------------------------------------------------------ names, clock and messages

func _draw_overlay() -> void:
	var war: CountryWar = WarDirector.country
	var font: Font = ThemeDB.fallback_font
	var room: Vector2 = _overlay.size
	var me: String = WarDirector.player_faction
	for coord in war.world.ordered_coords:
		var reg: Dictionary = war.world.get_region(coord)
		if reg["is_water"]:
			continue
		var spot: Vector3 = view.centre_of(coord) + Vector3(0.0, 5.5, 0.0)
		if camera.is_position_behind(spot):
			continue
		var at: Vector2 = camera.unproject_position(spot)
		if not Rect2(-100.0, -40.0, room.x + 200.0, room.y + 80.0).has_point(at):
			continue
		var color := Color(0.92, 0.91, 0.85, 0.55)
		var under: String = ""
		var t: Dictionary = war.town(coord)
		if t.get("faction", "") == me:
			color = Color("b9d3f0")
			var men: int = war.men_in(coord, me)
			under = ("ruin" if t.get("ruin", false) else "building") if t["site"] else ("%d men" % men if men > 0 else "")
			var plans: int = view.unbuilt.get(coord, 0)
			if plans > 0 and not t["site"]:
				under += "%s%d to build" % [", " if not under.is_empty() else "", plans]
		else:
			var known: Dictionary = war.world.get_intel_for(me, coord)
			if known["spotted"] and known["owner"] == war.enemy_of(me):
				color = Color("f5a08e")
				under = "about %d men" % int(known["force_estimate"]) if int(known["force_estimate"]) > 0 else ""
		if window.visible and window.get_rect().grow(20.0).has_point(at):
			continue
		var mark: String = war.objective_at(me, coord)
		if not mark.is_empty():
			under = ("take it" if mark == "take" else "hold it") + (", " + under if not under.is_empty() else "")
		if reg["is_victory_town"]:
			_star(at + Vector2(0.0, -24.0), 6.0, Color(color, 0.95))
		_words(font, at, reg["name"], 16, color)
		if not under.is_empty():
			_words(font, at + Vector2(0.0, 16.0), under, 13, Color(color, 0.85))
	var day: int = WarDirector.campaign_day()
	var hour: float = WarDirector.day_time_hours
	var pace: String = "paused" if GameState.time_speed <= 0.0 else ("" if is_equal_approx(GameState.time_speed, 1.0) else "%d×" % int(GameState.time_speed))
	var status: Dictionary = WarDirector._last_victory_status
	var towns: String = ""
	if not status.is_empty():
		var ours: int = int(status["west_victory_towns" if me == war.world.west_faction else "east_victory_towns"])
		towns = "    ★ %d of %d" % [ours, int(status["victory_towns_required"])]
	_words(font, Vector2(room.x * 0.5, 26.0), "Day %d  %02d:%02d%s    %s" % [day, int(hour), int(fposmod(hour, 1.0) * 60.0), towns, pace], 16, Color(0.93, 0.92, 0.87))
	if not _placing.is_empty():
		var tip: String = _place_why
		if tip.is_empty():
			tip = _place_tip
		if tip.is_empty():
			tip = ("Click where it ends" if _line_from != null else "Click where it starts") if BaseCatalog.is_linear(_placing) else "Click to place, R to turn"
		_words(font, _overlay.get_local_mouse_position() + Vector2(0.0, 40.0), tip, 14, Color(0.93, 0.92, 0.87) if _place_why.is_empty() else Color(0.98, 0.62, 0.48))
	var y: float = (bar.position.y if bar.visible else room.y) - 22.0
	for i in range(_notes.size() - 1, -1, -1):
		var n: Dictionary = _notes[i]
		var fade: float = clampf(float(n["left"]) / 2.0, 0.0, 1.0)
		var tone: Color = {"critical": Color(0.98, 0.62, 0.48), "high": Color(0.97, 0.86, 0.56)}.get(n["priority"], Color(0.9, 0.89, 0.84))
		_overlay.draw_string_outline(font, Vector2(20.0, y), n["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(0.0, 0.0, 0.0, 0.65 * fade))
		_overlay.draw_string(font, Vector2(20.0, y), n["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(tone, fade))
		y -= 21.0


func _words(font: Font, at: Vector2, words: String, points: int, color: Color) -> void:
	var wide: float = font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	var from := (at - Vector2(wide * 0.5, 0.0)).round()
	_overlay.draw_string_outline(font, from, words, HORIZONTAL_ALIGNMENT_LEFT, -1, points, 5, Color(0.0, 0.0, 0.0, 0.6 * color.a))
	_overlay.draw_string(font, from, words, HORIZONTAL_ALIGNMENT_LEFT, -1, points, color)


func _star(at: Vector2, r: float, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(10):
		var a: float = -PI / 2.0 + TAU * i / 10.0
		pts.append(at + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.45))
	_overlay.draw_colored_polygon(pts, color)


func _on_message(entry: Dictionary) -> void:
	_note(entry["text"], entry["priority"])


func _note(text: String, priority: String) -> void:
	_notes.append({"text": text, "priority": priority, "left": NOTE_SEC})
	if _notes.size() > 7:
		_notes.pop_front()


# ------------------------------------------------------------------ mouse and keys

## Whether the pointer is on a window, the technology tree, the trench strip or the pause menu.
func _over_menu(at: Vector2) -> bool:
	for menu in [window, tech, bar, _menu]:
		if menu.visible and menu.get_global_rect().has_point(at):
			return true
	return false


## The map only takes what begins on the map. A menu that closes or changes under the pointer lets the rest of a
## click through, so a button let go counts only when it was pressed out here.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if _menu.visible or _over_menu(event.position):
			return
		if tech.visible:
			if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
				tech.visible = false
			return
	if _by_hand() and not _menu.visible and _draw_by_hand(event):
		return
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed: # each notch also sends a release
					_zoom_to = clampf(_zoom_to * (0.775 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 0.775), ZOOM_NEAR, _far)
			MOUSE_BUTTON_RIGHT:
				if event.pressed:
					_moved = 0.0
				elif _spin and _moved < 6.0:
					_done_placing()
				_spin = event.pressed
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE:
				if event.pressed:
					_drag = true
					_moved = 0.0
				else:
					var ours: bool = _drag
					_drag = false
					if ours and _moved < 6.0 and event.button_index == MOUSE_BUTTON_LEFT and not _menu.visible:
						click(event.position)
	elif event is InputEventMouseMotion and _spin and not _menu.visible:
		_moved += event.relative.length()
		_turn -= event.relative.x * 0.006
		_tilt = clampf(_tilt + event.relative.y * 0.005, 0.12, 1.5)
	elif event is InputEventMouseMotion and _drag and not _menu.visible:
		_moved += event.relative.length()
		if _moved >= 6.0:
			var per_pixel: float = 2.0 * _zoom * AWAY * tan(deg_to_rad(camera.fov * 0.5)) / get_viewport().get_visible_rect().size.y
			_focus -= Vector3(event.relative.x, 0.0, event.relative.y * 1.3).rotated(Vector3.UP, _turn) * per_pixel
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE: _on_escape()
			KEY_SPACE: _set_speed(_last_speed if GameState.time_speed <= 0.0 else 0.0)
			KEY_1, KEY_2, KEY_3: _set_speed(SPEEDS[event.keycode - KEY_1])
			KEY_H: _focus = view.centre_of(WarDirector.country.home_of(WarDirector.player_faction))
			KEY_F5: _save()
			KEY_T: show_tech()
			KEY_Z:
				if event.ctrl_pressed and bar.visible:
					_undo()
			KEY_R:
				if bar.visible:
					bar.turn_facing(-1 if event.shift_pressed else 1)
				_place_yaw += PI / 12.0 * (-1.0 if event.shift_pressed else 1.0)


func _set_speed(speed: float) -> void:
	if _menu.visible:
		return
	if speed > 0.0:
		_last_speed = speed
	GameState.set_time_speed(speed)


func show_tech() -> void:
	window.visible = false
	tech.visible = not tech.visible
	sound.play_local("paper", -14.0)
	tech.refresh()
	tech.reset_size()
	tech.position = ((get_viewport().get_visible_rect().size - tech.get_combined_minimum_size()) * 0.5).round()


## Things look away from the middle of the base until R turns them.
func _yaw_at(at: Vector3) -> float:
	return atan2(at.x, at.z) + _place_yaw


func start_placing(coord: Vector2i, def_id: String) -> void:
	_place_yaw = 0.0
	_placing = def_id
	if _place_in != coord:
		_strokes.clear()
	_place_in = coord
	_line_from = null
	_drawing = false
	window.visible = false
	bar.visible = CountryTrenches.DUG.has(def_id)
	if bar.visible:
		bar.pick(def_id)
		bar.can_undo = not _strokes.is_empty()
		bar.refresh()
		_place_bar()


func stop_placing() -> void:
	_placing = ""
	_line_from = null
	_place_why = ""
	_place_tip = ""
	_drawing = false
	bar.visible = false
	view.hide_ghost()


## Puts the thing in hand away and brings back the list it was picked from.
func _done_placing() -> void:
	if _placing.is_empty():
		return
	stop_placing()
	if window.coord == _place_in and not tech.visible:
		window.visible = true
		window.refresh()


## Where the thing in hand would go: [start, end] in metres from the middle of the base, or nothing.
func _place_spot(at: Vector2, catch: bool = true) -> Array:
	var p: Vector3 = view.pick(camera.project_ray_origin(at), camera.project_ray_normal(at))
	if p == Vector3.INF:
		return []
	var here: Vector3 = view.base_metres(p, _place_in)
	if CountryTrenches.LINES.has(_placing):
		if catch:
			here = CountryTrenches.snap(WarDirector.country.buildings(_place_in, "", false), here)
		return [here, Vector3.ZERO, p]
	if not BaseCatalog.is_linear(_placing) or _line_from == null:
		return [here, Vector3.ZERO, p]
	var from: Vector3 = _line_from
	if from.distance_to(here) > BaseBuilder.MAX_LINEAR_LENGTH_M:
		here = from + (here - from).normalized() * (BaseBuilder.MAX_LINEAR_LENGTH_M - 0.01)
	return [from, here, p]


## The strip sits in the middle of the bottom edge.
func _place_bar() -> void:
	var room: Vector2 = get_viewport().get_visible_rect().size
	bar.reset_size()
	bar.position = Vector2((room.x - bar.size.x) * 0.5, room.y - bar.size.y - 14.0).round()
	if not is_equal_approx(bar.view_turn, _turn):
		bar.view_turn = _turn
		bar.refresh()


func _by_hand() -> bool:
	return bar.visible and bar.is_line() and bar.shape == "drawn"


## Left button held down draws. Returns whether the event was used up.
func _draw_by_hand(event: InputEvent) -> bool:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var spot: Array = _place_spot(event.position)
			_drawing = not spot.is_empty()
			if _drawing:
				_hand = PackedVector2Array([Vector2(spot[0].x, spot[0].z)])
		elif _drawing:
			_drawing = false
			_put_line(_corners(event.position))
		return true
	if event is InputEventMouseMotion and _drawing:
		var spot: Array = _place_spot(event.position, false)
		if not spot.is_empty():
			var p := Vector2(spot[0].x, spot[0].z)
			if p.distance_to(_hand[_hand.size() - 1]) >= 0.8:
				_hand.append(p)
		return true
	return false


## The corners of the stroke in hand if it ended here, or nothing before it has begun.
func _corners(at: Vector2) -> PackedVector2Array:
	var spot: Array = _place_spot(at)
	if spot.is_empty():
		return PackedVector2Array()
	var here := Vector2(spot[0].x, spot[0].z)
	if _by_hand():
		var path: PackedVector2Array = _hand.duplicate()
		path.append(here)
		return TrenchShapes.by_hand(path)
	if _line_from == null:
		return PackedVector2Array()
	var from := Vector2(_line_from.x, _line_from.z)
	if from.distance_to(here) < BaseBuilder.MIN_LINEAR_LENGTH_M and bar.shape != "ring":
		return PackedVector2Array()
	var front: Vector2 = Vector2(sin(bar.yaw()), cos(bar.yaw())) if bar.turn >= 0 else (from + here) * 0.5
	return TrenchShapes.lay(bar.shape, from, here, front)


func _put_line(line: PackedVector2Array) -> bool:
	if line.size() < 2:
		return false
	var dry := PackedVector2Array()
	var done: Array = []
	var why: String = "That is water."
	for i in range(line.size()): # a stroke across water is dug on both banks
		if view.is_dry(line[i], _place_in):
			dry.append(line[i])
			if i < line.size() - 1:
				continue
		if dry.size() >= 2:
			var res: Dictionary = WarDirector.country.place_line(WarDirector.player_faction, _place_in, _placing, dry, bar.yaw())
			done.append_array(res["ids"])
			why = res["reason"]
		dry.clear()
	if done.is_empty():
		_note(why, "normal")
		return false
	_strokes.append(done)
	bar.can_undo = true
	bar.refresh()
	view.refresh()
	return true


func _undo() -> void:
	if _line_from != null or _drawing:
		_line_from = null # first the stroke that has only been begun
		_drawing = false
		view.hide_ghost()
		return
	while not _strokes.is_empty():
		if WarDirector.country.take_back(WarDirector.player_faction, _place_in, _strokes.pop_back()) > 0:
			break
	bar.can_undo = not _strokes.is_empty()
	bar.refresh()
	view.refresh()


func _move_line() -> void:
	var war: CountryWar = WarDirector.country
	var line := PackedVector2Array()
	if _drawing or _line_from != null:
		line = _corners(_overlay.get_local_mouse_position())
	if line.size() < 2:
		view.hide_ghost()
		_seen = ""
		_place_why = ""
		_place_tip = "Hold the left button and draw" if _by_hand() else ("Click how wide it gets" if bar.shape == "ring" else "Click where it ends") if _line_from != null else ("Click the middle" if bar.shape == "ring" else "Click where it starts")
		return
	var now: String = "%s|%s|%d|%d" % [_placing, line, bar.turn, war.builder.structures.size()]
	if now == _seen:
		return
	_seen = now
	var pieces: Array[Dictionary] = war.check_line(WarDirector.player_faction, _place_in, _placing, line)
	for i in range(pieces.size()):
		if not (view.is_dry(line[i], _place_in) and view.is_dry(line[i + 1], _place_in)):
			pieces[i]["ok"] = false
			pieces[i]["reason"] = "That is water."
	view.show_line(_placing, _place_in, pieces, bar.yaw())
	var bad: Array = pieces.filter(func(p: Dictionary) -> bool: return not p["ok"])
	_place_why = bad[0]["reason"] if bad.size() == pieces.size() else ""
	_place_tip = _trench_words(CountryTrenches.outlook_line(war, WarDirector.player_faction, _place_in, _placing, line))
	if not bad.is_empty():
		_place_tip += ". The red parts have no room"


func _move_ghost() -> void:
	if _placing.is_empty():
		return
	if not _drawing and _over_menu(_overlay.get_local_mouse_position()):
		view.hide_ghost()
		_seen = ""
		_place_why = ""
		_place_tip = " "
		return
	if bar.visible and bar.is_line():
		_move_line()
		return
	var spot: Array = _place_spot(_overlay.get_local_mouse_position())
	if spot.is_empty():
		return
	var check: Dictionary = _place_check(spot)
	_place_why = "" if check["ok"] else check["reason"]
	_place_tip = ""
	if _placing == "dugout":
		var dug: Array = CountryTrenches.dugout_spot(WarDirector.country.buildings(_place_in, "", false), spot[0])
		view.show_ghost(_placing, _place_in, dug[0], dug[1], Vector3.ZERO, check["ok"])
		return
	view.show_ghost(_placing, _place_in, spot[0], _yaw_at(spot[0]), spot[1], check["ok"])


func _trench_words(o: Dictionary) -> String:
	var words: String = "Room for %d men, %s" % [o["men"], "joined to the base" if o["joined"] else "not joined to the base yet"]
	return words if o["along"].is_empty() else "%s. %s can fire straight along it" % [words, " and ".join(o["along"])]


func _place_check(spot: Array) -> Dictionary:
	if view.ground(spot[2].x, spot[2].z) < 0.3:
		return {"ok": false, "reason": "That is water."}
	if BaseCatalog.is_linear(_placing) and _line_from == null and Vector2(spot[0].x, spot[0].z).length() <= CountryWar.REACH_M:
		return WarDirector.country.can_build(WarDirector.player_faction, _place_in, _placing) # a line may start on another one
	if _placing == "dugout":
		var dug: Array = CountryTrenches.dugout_spot(WarDirector.country.buildings(_place_in, "", false), spot[0])
		return WarDirector.country.can_place(WarDirector.player_faction, _place_in, _placing, dug[0], dug[1])
	return WarDirector.country.can_place(WarDirector.player_faction, _place_in, _placing, spot[0], _yaw_at(spot[0]), spot[1])


## Puts it down. A line goes on from where it ended, until right click or Escape.
func _put_down(at: Vector2) -> void:
	var spot: Array = _place_spot(at)
	if spot.is_empty():
		return
	if BaseCatalog.is_linear(_placing) and _line_from == null:
		if _place_check(spot)["reason"] != "That is water.":
			_line_from = spot[0]
		return
	if bar.visible and bar.is_line():
		var line: PackedVector2Array = _corners(at)
		if _put_line(line):
			var end: Vector2 = line[line.size() - 1]
			_line_from = null
			if bar.shape != "ring":
				_line_from = Vector3(end.x, 0.0, end.y)
		return
	if not _place_check(spot)["ok"]:
		return
	if bar.visible:
		var where: Array = CountryTrenches.dugout_spot(WarDirector.country.buildings(_place_in, "", false), spot[0]) if _placing == "dugout" else [spot[0], _yaw_at(spot[0])]
		WarDirector.country.place(WarDirector.player_faction, _place_in, _placing, where[0], where[1])
		_strokes.append([WarDirector.country.builder.structures.keys().back()])
		bar.can_undo = true
		bar.refresh()
		view.refresh()
		return
	WarDirector.country.place(WarDirector.player_faction, _place_in, _placing, spot[0], _yaw_at(spot[0]), spot[1])
	sound.play_local("dig", -14.0)
	view.refresh()
	if BaseCatalog.is_linear(_placing):
		_line_from = spot[1]
	elif CountryWar.ONE_PER_TOWN.has(_placing):
		_done_placing()


## Opens the window of whatever is under the pointer.
func click(at: Vector2) -> void:
	if not _placing.is_empty():
		_put_down(at)
		return
	var p: Vector3 = view.pick(camera.project_ray_origin(at), camera.project_ray_normal(at))
	var coord: Vector2i = view.hex_at(p) if p != Vector3.INF else Vector2i(9999, 9999)
	if not WarDirector.country.world.has_hex(coord) or WarDirector.country.world.get_region(coord)["is_water"]:
		window.visible = false
		return
	var s: Dictionary = view.structure_at(p)
	_anchor = view.structure_pos(s) if not s.is_empty() else p
	window.open(coord, s.get("id", ""))
	sound.play_local("paper", -14.0)


func _on_escape() -> void:
	if _menu.visible:
		_close_menu()
	elif not _placing.is_empty():
		_done_placing()
	elif tech.visible:
		tech.visible = false
	elif window.visible:
		window.visible = false
	else:
		_open_menu("Paused", "", ["Go on", "Save", "Main menu", "Quit"])


func _open_menu(title: String, words: String, choices: Array) -> void:
	for child in _menu.get_children():
		_menu.remove_child(child)
		child.queue_free()
	if GameState.time_speed > 0.0:
		_last_speed = GameState.time_speed
	GameState.set_time_speed(0.0)
	window.visible = false
	tech.visible = false
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 300.0
	box.add_theme_constant_override("separation", 8)
	box.add_child(WarWindow._text(title.to_upper(), 22))
	if not words.is_empty():
		var l: Label = WarWindow._text(words, 15, WarWindow.DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 300.0
		box.add_child(l)
	for choice in choices:
		var what: String = choice
		box.add_child(window._button(what, func() -> void: _choose(what)))
	_menu.add_child(box)
	_menu.visible = true
	_centre_menu()
	await get_tree().process_frame # the text only knows how tall it is once it has been laid out
	_centre_menu()


func _centre_menu() -> void:
	_menu.reset_size()
	_menu.position = ((get_viewport().get_visible_rect().size - _menu.size) * 0.5).round()


func _choose(what: String) -> void:
	match what:
		"Go on": _close_menu()
		"Save":
			_save()
			_close_menu()
		"Main menu":
			_leave()
			get_tree().change_scene_to_file(MENU_SCENE)
		"Quit":
			_leave()
			get_tree().quit()


func _close_menu() -> void:
	_menu.visible = false
	GameState.set_time_speed(_last_speed)


func _save() -> void:
	_note("Saved." if WarDirector.save_campaign(_slot()) else "It could not be saved.", "high")


func _slot() -> String:
	var called: String = String(WarDirector.config.get("campaign_name", ""))
	return called if not called.is_empty() else "campaign"


## A war is never lost by leaving it.
func _leave() -> void:
	if WarDirector.campaign_active:
		WarDirector.save_campaign("autosave")
	WarDirector.campaign_active = false


func _on_ended(status: Dictionary) -> void:
	var won: bool = status.get("winner", "") == WarDirector.player_faction
	var why: String = {
		"capital_captured": "The enemy capital has fallen." if won else "Our home town has fallen.",
		"victory_towns": "We hold the victory towns." if won else "They hold the victory towns.",
		"manpower_exhausted": "They have nobody left to send." if won else "We have nobody left to send.",
		"morale_collapsed": "Their army will not fight on." if won else "Our army will not fight on.",
	}.get(status.get("reason", ""), "")
	_open_menu("The war is won" if won else "The war is lost", "%s It took %d days." % [why, WarDirector.campaign_day()], ["Main menu", "Quit"])
