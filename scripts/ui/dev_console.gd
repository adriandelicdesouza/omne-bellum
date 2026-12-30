class_name DevConsole
extends CanvasLayer
## The dev console: the key left of 1 opens it over any screen and closes it again. The game stands still
## while it is open. What can be typed is in DevCommands.
##
## It hangs on the root, so it outlives a change of scene. Screens call attach(); it is not an autoload
## because project.godot is touched by several branches at once.

const KEY: Key = KEY_QUOTELEFT
const SKIP_BUDGET_SEC: float = 0.05 ## Real time each picture may spend on running the war ahead.
const HISTORY_MOST: int = 100

static var _one: DevConsole = null

var commands: DevCommands
var is_open: bool = false

var _sheet: PanelContainer
var _log: RichTextLabel
var _line: LineEdit
var _hint: Label
var _corner: Label
var _past: Array[String] = []
var _back: int = 0 ## How many lines back in `_past` the up arrow has gone.
var _corner_left: float = 0.0


static func attach(node: Node) -> void:
	if _one == null:
		_one = DevConsole.new()
		_one.name = "DevConsole"
		node.get_tree().root.add_child.call_deferred(_one)


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	commands = DevCommands.new(get_tree())
	var cover := ColorRect.new() # keeps clicks away from what is behind
	cover.color = Color(0.0, 0.0, 0.0, 0.25)
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(cover)
	_sheet = PanelContainer.new()
	_sheet.add_theme_stylebox_override("panel", WarWindow._flat(Color(0.05, 0.055, 0.055, 0.94), 14.0))
	cover.add_child(_sheet)
	_sheet.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_sheet.anchor_bottom = 0.55
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_sheet.add_child(box)
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["Consolas", "Cascadia Mono", "DejaVu Sans Mono", "monospace"])
	_log = RichTextLabel.new()
	_log.scroll_following = true
	_log.selection_enabled = true
	_log.focus_mode = Control.FOCUS_NONE
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.add_theme_font_override("normal_font", mono)
	_log.add_theme_font_size_override("normal_font_size", 14)
	_log.add_theme_color_override("default_color", WarWindow.INK)
	box.add_child(_log)
	_hint = WarWindow._text("", 13, WarWindow.DIM)
	_hint.clip_text = true
	box.add_child(_hint)
	_line = LineEdit.new()
	_line.add_theme_font_override("font", mono)
	_line.add_theme_font_size_override("font_size", 15)
	_line.keep_editing_on_text_submit = true
	_line.context_menu_enabled = false
	_line.text_submitted.connect(enter)
	_line.text_changed.connect(func(_t: String) -> void:
		_back = 0
		_show_hint())
	box.add_child(_line)
	_corner = WarWindow._text("", 13, WarWindow.GOLD)
	_corner.add_theme_constant_override("outline_size", 5)
	_corner.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.7))
	_corner.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_corner)
	_corner.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	_corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cover.visible = false
	say("Dev console. Type help for the commands.", WarWindow.DIM)


func _exit_tree() -> void:
	if _one == self:
		_one = null


func _process(delta: float) -> void:
	if commands.skip_left > 0.0:
		var done: String = commands.skip_on(SKIP_BUDGET_SEC)
		if commands.skip_left > 0.0:
			_hint.text = "%s   %d%%   Esc stops it" % [WarDirector.get_formatted_clock(), int(commands.skip_done() * 100.0)]
		else:
			say(done)
			_show_hint()
	if not is_open and not get_tree().paused:
		commands.every_frame(delta)
	_corner_left -= delta
	if _corner_left <= 0.0:
		_corner_left = 0.25
		_fill_corner()


func _fill_corner() -> void:
	var lines: Array[String] = []
	if commands.fps:
		lines.append("%d fps   %.1f ms" % [Engine.get_frames_per_second(), 1000.0 / maxf(1.0, Engine.get_frames_per_second())])
		lines.append("%d draw calls   %.2fM triangles" % [Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1.0e6])
		lines.append("%d MB   %d MB video" % [Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	var on: Array[String] = commands.on_now()
	if not on.is_empty():
		lines.append("dev: " + ", ".join(on))
	_corner.text = "\n".join(lines)


# ------------------------------------------------------------------ keys

func _input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	if event.physical_keycode == KEY or event.keycode == KEY:
		if event.pressed and not event.echo:
			set_open(not is_open)
		get_viewport().set_input_as_handled()
		return
	if not is_open or not event.pressed:
		return
	match event.keycode:
		KEY_ESCAPE:
			if commands.skip_left > 0.0:
				say(commands.stop_skip())
				_show_hint()
			else:
				set_open(false)
		KEY_UP: _recall(1)
		KEY_DOWN: _recall(-1)
		KEY_TAB: _complete()
		KEY_PAGEUP: _log.get_v_scroll_bar().value -= _log.size.y * 0.8
		KEY_PAGEDOWN: _log.get_v_scroll_bar().value += _log.size.y * 0.8
		_: return
	get_viewport().set_input_as_handled()


## Whatever the line does not use stops here, before the keys of the screen behind.
func _shortcut_input(event: InputEvent) -> void:
	if is_open and event is InputEventKey:
		get_viewport().set_input_as_handled()


func set_open(open: bool) -> void:
	if open == is_open:
		return
	is_open = open
	(_sheet.get_parent() as Control).visible = open
	if open:
		get_tree().paused = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_line.clear()
		_back = 0
		_line.grab_focus()
		_line.edit()
		_show_hint()
		return
	if commands.skip_left > 0.0:
		say(commands.stop_skip())
	# A soldier's own pages stop the fight and free the mouse too, and one may have opened meanwhile
	var page: String = (commands._here() as FightScreen)._open if commands._here() is FightScreen else "none"
	get_tree().paused = page in ["pause", "keys"]
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if page in ["", "minds", "orders"] else Input.MOUSE_MODE_VISIBLE


# ------------------------------------------------------------------ the line

func enter(line: String) -> void:
	_line.clear()
	_back = 0
	line = line.strip_edges()
	if line.is_empty() or commands.skip_left > 0.0:
		return
	if _past.is_empty() or _past.back() != line:
		_past.append(line)
		if _past.size() > HISTORY_MOST:
			_past.pop_front()
	if line == "clear":
		_log.clear()
		return
	say("> " + line, WarWindow.GOLD)
	var before: Node = get_tree().current_scene
	var answer: String = commands.run(line)
	if not answer.is_empty():
		say(answer)
	_show_hint()
	_corner_left = 0.0
	await get_tree().process_frame
	await get_tree().process_frame
	if is_open and get_tree().current_scene != before: # the command led somewhere else, so go and see it
		set_open(false)


func say(words: String, color: Color = WarWindow.INK) -> void:
	_log.push_color(color)
	_log.add_text(words + "\n")
	_log.pop()


func _recall(by: int) -> void:
	_back = clampi(_back + by, 0, _past.size())
	_line.text = "" if _back == 0 else _past[_past.size() - _back]
	_line.caret_column = _line.text.length()
	_show_hint()


## Fills in as much as is certain.
func _complete() -> void:
	var fits: Array[String] = commands.complete(_line.text)
	if fits.is_empty():
		return
	var same: String = fits[0]
	for f in fits:
		while not f.to_lower().begins_with(same.to_lower()):
			same = same.left(-1)
	_line.text = same + (" " if fits.size() == 1 else "")
	_line.caret_column = _line.text.length()
	_show_hint()


func _show_hint() -> void:
	var name: String = _line.text.get_slice(" ", 0).to_lower()
	if _line.text.is_empty():
		_hint.text = "help lists the commands"
	elif commands.table.has(name) and _line.text.contains(" "):
		_hint.text = "%s   %s" % [commands.table[name]["use"], commands.table[name]["does"]]
	else:
		_hint.text = "   ".join(commands.complete(_line.text))
