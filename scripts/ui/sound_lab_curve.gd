extends Control
## A line of points to draw by hand over the sound: click to add, drag to move, right click to take away.

signal changed ## while dragging
signal released ## when the hand lets go

var points: Array = [[0.0, 1.0], [1.0, 1.0]]
var most: float = 2.0
var title: String = ""
var behind := PackedFloat32Array() ## the part's own wave, faint behind the line
var _held: int = -1

func _init() -> void:
	custom_minimum_size = Vector2(300, 130)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip_contents = true

func _at(p: Array) -> Vector2:
	return Vector2(float(p[0]) * size.x, size.y - float(p[1]) / most * size.y)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.06, 0.07, 0.08))
	if behind.size() > 0:
		var top := 0.0001
		for v in behind:
			top = maxf(top, absf(v))
		for x in range(int(size.x)):
			var a := int(float(x) / size.x * behind.size())
			var b := mini(behind.size(), int(float(x + 1) / size.x * behind.size()) + 1)
			var high := 0.0
			for i in range(a, b):
				high = maxf(high, absf(behind[i]))
			var h := high / top * size.y * 0.45
			draw_line(Vector2(x, size.y * 0.5 - h), Vector2(x, size.y * 0.5 + h), Color(0.3, 0.45, 0.6, 0.5))
	var one := size.y - size.y / most
	draw_line(Vector2(0, one), Vector2(size.x, one), Color(1, 1, 1, 0.15))
	for i in range(points.size() - 1):
		draw_line(_at(points[i]), _at(points[i + 1]), Color(1.0, 0.8, 0.45), 2.0)
	for p in points:
		draw_circle(_at(p), 5.0, Color(1.0, 0.85, 0.55))
	draw_string(get_theme_default_font(), Vector2(6, 16), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.75))
	if _held >= 0:
		draw_string(get_theme_default_font(), Vector2(size.x - 110, 16), "%.2f at %d%%" % [points[_held][1], roundi(float(points[_held][0]) * 100.0)], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var near := -1
		for i in range(points.size()):
			if _at(points[i]).distance_to(event.position) < 10.0:
				near = i
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if near > 0 and near < points.size() - 1:
				points.remove_at(near)
				queue_redraw()
				changed.emit()
				released.emit()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_held = near if near >= 0 else add_point(event.position.x / size.x, (size.y - event.position.y) / size.y * most)
				queue_redraw()
				changed.emit()
			elif _held >= 0:
				_held = -1
				queue_redraw()
				released.emit()
	elif event is InputEventMouseMotion and _held >= 0:
		move_point(_held, event.position.x / size.x, (size.y - event.position.y) / size.y * most)
		changed.emit()

## Puts a point in its place in the order and says where that is.
func add_point(at: float, value: float) -> int:
	at = clampf(at, 0.001, 0.999)
	var i := 1
	while i < points.size() - 1 and float(points[i][0]) < at:
		i += 1
	points.insert(i, [at, clampf(value, 0.0, most)])
	queue_redraw()
	return i

## The first and last stay at the ends; the others stay between their neighbours.
func move_point(i: int, at: float, value: float) -> void:
	var x := 0.0 if i == 0 else (1.0 if i == points.size() - 1 else clampf(at, float(points[i - 1][0]), float(points[i + 1][0])))
	points[i] = [x, clampf(value, 0.0, most)]
	queue_redraw()
