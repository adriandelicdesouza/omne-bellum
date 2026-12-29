class_name PaperKit
extends RefCounted
## Shared look of everything written or printed at headquarters (D2, D16): paper sheets, pencil
## colours and typewriter text. Uses system fonts, so no font files ship with the repo.

const INK := Color(0.13, 0.11, 0.09)
const FADED := Color(0.38, 0.33, 0.26)
const PAPER := Color(0.83, 0.77, 0.63)
const PAPER_DARK := Color(0.72, 0.65, 0.50)
const BLUE := Color(0.10, 0.22, 0.50)
const RED := Color(0.66, 0.10, 0.07)
const GREEN := Color(0.18, 0.34, 0.14)
const CREAM := Color(0.93, 0.90, 0.80)

static var _type: SystemFont
static var _serif: SystemFont

static func typewriter() -> Font:
	if _type == null:
		_type = SystemFont.new()
		_type.font_names = PackedStringArray(["Courier New", "Liberation Mono", "DejaVu Sans Mono", "monospace"])
		_type.font_weight = 700
	return _type

static func serif() -> Font:
	if _serif == null:
		_serif = SystemFont.new()
		_serif.font_names = PackedStringArray(["Georgia", "Liberation Serif", "DejaVu Serif", "serif"])
	return _serif

static func sheet(color: Color = PAPER, pad: int = 18) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(2)
	s.set_border_width_all(1)
	s.border_color = PAPER_DARK.darkened(0.25)
	s.set_content_margin_all(pad)
	s.shadow_color = Color(0, 0, 0, 0.45)
	s.shadow_size = 10
	s.shadow_offset = Vector2(2, 5)
	return s

static func label(text: String, size: int = 14, color: Color = INK, font: Font = null) -> Label:
	var l := Label.new()
	l.text = KeyBindings.shown(text)
	l.add_theme_font_override("font", font if font != null else typewriter())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

static func heading(text: String, size: int = 20) -> Label:
	return label(text, size, INK, serif())

## Lets a long choice run onto a second line instead of pushing its sheet wider.
static func wrapped(b: Button) -> Button:
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return b

## Pick-list entry: a line of type with its number key, underlined when chosen.
static func pick(slot: int, text: String, callback: Callable, enabled: bool = true, chosen: bool = false) -> Button:
	var b := Button.new()
	# Desk sheets are written again twice a second. Waiting for the release would lose a click whenever that falls in between.
	b.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	b.text = "%d  %s" % [slot, text] if slot > 0 else KeyBindings.shown(text)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = false
	b.disabled = not enabled
	b.add_theme_font_override("font", typewriter())
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_color_override("font_color", RED if chosen else INK)
	b.add_theme_color_override("font_hover_color", RED)
	b.add_theme_color_override("font_pressed_color", RED)
	b.add_theme_color_override("font_disabled_color", Color(FADED, 0.65))
	var flat := StyleBoxFlat.new()
	flat.bg_color = Color(0, 0, 0, 0.09 if chosen else 0.0)
	flat.set_content_margin_all(4)
	flat.border_width_bottom = 1
	flat.border_color = Color(INK, 0.55 if chosen else 0.16)
	var hover := flat.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0, 0, 0, 0.07)
	b.add_theme_stylebox_override("normal", flat)
	b.add_theme_stylebox_override("disabled", flat)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	if enabled:
		b.pressed.connect(callback)
	return b

## One short entry in a table. Never wraps.
static func cell(text: String, size: int = 14, color: Color = INK) -> Label:
	var l := label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	return l

## Darkens the room behind a sheet that fills the view.
static func dim(parent: Control) -> void:
	var r := ColorRect.new()
	r.color = Color(0.03, 0.025, 0.02, 0.62)
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)

## A sheet of paper at a share of the screen (x, y, width, height from 0 to 1) with a column to fill.
static func panel(parent: Control, area: Rect2, node_name: String) -> VBoxContainer:
	var p := PanelContainer.new()
	p.name = node_name
	p.anchor_left = area.position.x
	p.anchor_right = area.end.x
	p.anchor_top = area.position.y
	p.anchor_bottom = area.end.y
	p.add_theme_stylebox_override("panel", sheet(PAPER, 20))
	parent.add_child(p)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	p.add_child(box)
	return box

static func empty(box: Container) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()

static func rule() -> HSeparator:
	var h := HSeparator.new()
	var s := StyleBoxLine.new()
	s.color = Color(INK, 0.35)
	h.add_theme_stylebox_override("separator", s)
	return h

## Runs the entry for a number key. Returns true when the key was used.
static func press_number(event: InputEvent, actions: Array[Callable]) -> bool:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return false
	var code: int = event.keycode if event.keycode != 0 else event.physical_keycode
	var i := code - KEY_1
	if i < 0 or i > 8 or i >= actions.size() or not actions[i].is_valid():
		return false
	actions[i].call()
	return true
