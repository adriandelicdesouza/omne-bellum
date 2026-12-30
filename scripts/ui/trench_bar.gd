class_name TrenchBar
extends PanelContainer
## The strip along the bottom while something is being dug: what shape a stroke takes, what is dug, the way it
## faces, and undo. It holds the choice and draws it; the country screen does the digging.

signal kind_picked(def_id: String)
signal undo_wanted()

const KINDS: Dictionary = {"trench": "Fire", "trench_connector": "Comms", "sap": "Sap", "rifle_pit": "Pit", "dugout": "Dugout"}
const ABOUT: Dictionary = {
	"trench": "A fire trench: men fight from it",
	"trench_connector": "A communication trench: quick to dig, joins others to the base, room for few",
	"sap": "Dug out towards the enemy: the closer a joined one gets, the fewer men you lose attacking that way",
	"rifle_pit": "A hole for three men, anywhere",
	"dugout": "Goes into the back wall of a trench. Ten men sit out shelling in it",
}
const PALE := Color("c9c5b8")

var shape: String = "zigzag"
var kind: String = "trench"
var turn: int = -1 ## Eighths of a circle the trench faces, or -1 to face every side.
var view_turn: float = 0.0
var can_undo: bool = false

var _shapes: Dictionary = {}
var _kinds: Dictionary = {}
var _facing: Button
var _arrow: Control
var _undo: Button


func _ready() -> void:
	add_theme_stylebox_override("panel", WarWindow._flat(WarWindow.PANEL, 12.0))
	mouse_filter = Control.MOUSE_FILTER_STOP
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	add_child(rows)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 4)
	rows.add_child(top)
	for id in TrenchShapes.SHAPES:
		var b: Button = _key(String(TrenchShapes.NAMES[id]).to_upper(), 12)
		b.custom_minimum_size = Vector2(92.0, 58.0)
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		for state in ["normal", "hover", "pressed", "disabled"]:
			var box: StyleBoxFlat = b.get_theme_stylebox(state)
			box.content_margin_top = 36.0
		b.draw.connect(_draw_shape.bind(b, id))
		b.pressed.connect(func() -> void:
			shape = id
			refresh())
		_shapes[id] = b
		top.add_child(b)
	rows.add_child(HSeparator.new())
	var low := HBoxContainer.new()
	low.add_theme_constant_override("separation", 4)
	rows.add_child(low)
	for id in KINDS:
		var b: Button = _key(String(KINDS[id]).to_upper(), 14)
		b.tooltip_text = ABOUT[id]
		b.draw.connect(func() -> void: _underline(b, kind == id))
		b.pressed.connect(func() -> void: pick(id))
		_kinds[id] = b
		low.add_child(b)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	low.add_child(gap)
	_facing = _key("FACING", 14)
	_facing.tooltip_text = "The way it faces. Better against fire from there and worse from behind. R turns it too"
	_facing.pressed.connect(func() -> void: turn_facing(1))
	low.add_child(_facing)
	_arrow = Control.new()
	_arrow.custom_minimum_size = Vector2(30.0, 30.0)
	_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arrow.draw.connect(_draw_arrow)
	low.add_child(_arrow)
	_undo = _key("UNDO", 14)
	_undo.tooltip_text = "Takes the last stroke back. Ctrl+Z does too"
	_undo.pressed.connect(func() -> void: undo_wanted.emit())
	low.add_child(_undo)
	refresh()


func _key(words: String, points: int) -> Button:
	var b := Button.new()
	b.text = words
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", points)
	b.add_theme_stylebox_override("normal", WarWindow._flat(Color(0.0, 0.0, 0.0, 0.0), 7.0))
	b.add_theme_stylebox_override("hover", WarWindow._flat(Color(1.0, 1.0, 1.0, 0.07), 7.0))
	b.add_theme_stylebox_override("pressed", WarWindow._flat(Color(1.0, 1.0, 1.0, 0.12), 7.0))
	b.add_theme_stylebox_override("disabled", WarWindow._flat(Color(0.0, 0.0, 0.0, 0.0), 7.0))
	return b


func pick(id: String) -> void:
	kind = id
	refresh()
	kind_picked.emit(id)


## One step on: every side, then the eight points of the compass.
func turn_facing(by: int) -> void:
	turn = posmod(turn + 1 + by, 9) - 1
	refresh()


func is_line() -> bool:
	return CountryTrenches.LINES.has(kind)


## The angle to store with what is dug. North is a whole turn, because 0 stands for every side.
func yaw() -> float:
	return 0.0 if turn < 0 else (TAU if turn == 0 else TAU * turn / 8.0)


func refresh() -> void:
	for id in _shapes:
		_shapes[id].disabled = not is_line()
		_shapes[id].add_theme_color_override("font_color", Color.WHITE if id == shape else WarWindow.DIM)
		_shapes[id].queue_redraw()
	for id in _kinds:
		_kinds[id].add_theme_color_override("font_color", Color.WHITE if id == kind else WarWindow.DIM)
		_kinds[id].queue_redraw()
	_facing.disabled = kind in ["dugout", "rifle_pit"]
	_undo.disabled = not can_undo
	_arrow.queue_redraw()


func _underline(b: Button, on: bool) -> void:
	if on:
		b.draw_line(Vector2(7.0, b.size.y - 2.0), Vector2(b.size.x - 7.0, b.size.y - 2.0), Color.WHITE, 2.0)


func _draw_shape(b: Button, id: String) -> void:
	var on: bool = id == shape and is_line()
	var color: Color = Color.WHITE if on else Color(PALE, 0.75 if is_line() else 0.25)
	var pts := PackedVector2Array()
	match id:
		"zigzag": pts = PackedVector2Array([Vector2(0, 1), Vector2(0.25, 1), Vector2(0.34, 0), Vector2(0.62, 0), Vector2(0.71, 1), Vector2(0.9, 1), Vector2(1, 0)])
		"sawtooth": pts = PackedVector2Array([Vector2(0, 1), Vector2(0.17, 0), Vector2(0.33, 1), Vector2(0.5, 0), Vector2(0.67, 1), Vector2(0.83, 0), Vector2(1, 1)])
		"square": pts = PackedVector2Array([Vector2(0, 1), Vector2(0.2, 1), Vector2(0.2, 0), Vector2(0.4, 0), Vector2(0.4, 1), Vector2(0.6, 1), Vector2(0.6, 0), Vector2(0.8, 0), Vector2(0.8, 1), Vector2(1, 1)])
		"bays": pts = PackedVector2Array([Vector2(0, 1), Vector2(0.15, 1), Vector2(0.2, 0), Vector2(0.42, 0), Vector2(0.47, 1), Vector2(0.6, 1), Vector2(0.65, 0), Vector2(0.87, 0), Vector2(0.92, 1), Vector2(1, 1)])
		"straight": pts = PackedVector2Array([Vector2(0, 0.5), Vector2(1, 0.5)])
		"snake":
			for i in range(25):
				pts.append(Vector2(i / 24.0, 0.5 - 0.5 * sin(i / 24.0 * TAU * 1.5)))
		"drawn":
			for i in range(25):
				var x: float = i / 24.0
				pts.append(Vector2(x, 0.5 - 0.42 * sin(x * 5.2 + 0.4) * (1.0 - 0.45 * x) + 0.25 * x))
		"ring":
			for i in range(25):
				pts.append(Vector2(0.5 + 0.13 * cos(TAU * i / 24.0), 0.5 + 0.6 * sin(TAU * i / 24.0)))
	for i in range(pts.size()):
		pts[i] = Vector2(14.0 + pts[i].x * (b.size.x - 28.0), 11.0 + pts[i].y * 16.0)
	b.draw_polyline(pts, color, 2.2 if on else 1.6, true)
	_underline(b, on)


func _draw_arrow() -> void:
	var mid: Vector2 = _arrow.size * 0.5
	var color := Color(PALE, 0.3 if _facing.disabled else 1.0)
	if turn < 0: # every side
		_arrow.draw_arc(mid, 7.0, 0.0, TAU, 20, color, 2.0, true)
		return
	var a: float = TAU * turn / 8.0
	var way: Vector2 = Vector2(sin(a), cos(a)).rotated(view_turn) # x runs right and z down on a screen that looks north
	var tip: Vector2 = mid + way * 11.0
	_arrow.draw_line(mid - way * 10.0, tip, color, 2.0, true)
	for s in [-1.0, 1.0]:
		_arrow.draw_line(tip, tip - way.rotated(s * 0.7) * 8.0, color, 2.0, true)
