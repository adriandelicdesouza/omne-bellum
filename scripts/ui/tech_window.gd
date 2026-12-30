class_name TechWindow
extends PanelContainer
## The technology tree, opened from the home town or with T. Click a step to put it on the list with all it
## needs, click again to take it off. It shows records and passes on orders.

const CELL := Vector2(178.0, 46.0)
const GAP := Vector2(30.0, 8.0)
const LABEL: float = 92.0
const LINE_DIM := Color(0.4, 0.4, 0.37)

var war: CountryWar
var faction: String

var _board: Control
var _now: Label
var _nodes: Dictionary = {} ## step -> {button, bar, words, spot}


func setup(p_war: CountryWar, p_faction: String) -> void:
	war = p_war
	faction = p_faction
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", WarWindow._flat(Color(0.055, 0.06, 0.058, 0.96), 14.0))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	var row := HBoxContainer.new()
	var title: Label = WarWindow._text("TECHNOLOGY", 19)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var shut := Button.new()
	shut.text = "×"
	shut.focus_mode = Control.FOCUS_NONE
	shut.custom_minimum_size = Vector2(28.0, 28.0)
	shut.add_theme_stylebox_override("normal", WarWindow._flat(Color(0.19, 0.2, 0.19), 4.0))
	shut.pressed.connect(func() -> void: visible = false)
	row.add_child(shut)
	box.add_child(row)
	_now = WarWindow._text("", 14, WarWindow.DIM)
	box.add_child(_now)
	_board = Control.new()
	_board.draw.connect(_draw_lines)
	box.add_child(_board)
	_lay_out()


## Steps stand in columns by how much has to come before them, and in a band for each branch.
static func depth_of(step: String) -> int:
	var deep: int = 0
	for before in TechTree.STEPS[step]["needs"]:
		deep = maxi(deep, depth_of(before) + 1)
	return deep


func _lay_out() -> void:
	var y: float = 0.0
	var wide: int = 0
	for branch in range(TechTree.BRANCHES.size()):
		var rows: Dictionary = {}
		var tall: int = 0
		for step in TechTree.STEPS:
			if int(TechTree.STEPS[step]["branch"]) != branch:
				continue
			var col: int = depth_of(step)
			var at: int = int(rows.get(col, 0))
			rows[col] = at + 1
			tall = maxi(tall, at + 1)
			wide = maxi(wide, col + 1)
			_node(step, Vector2(LABEL + col * (CELL.x + GAP.x), y + at * (CELL.y + GAP.y)))
		var name_label: Label = WarWindow._text(TechTree.BRANCHES[branch], 14, WarWindow.GOLD)
		_board.add_child(name_label)
		name_label.position = Vector2(0.0, y + 12.0)
		y += tall * (CELL.y + GAP.y) + 8.0
	_board.custom_minimum_size = Vector2(LABEL + wide * (CELL.x + GAP.x) - GAP.x, y - 8.0)


func _node(step: String, spot: Vector2) -> void:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.position = spot
	b.size = CELL
	b.clip_contents = true
	_board.add_child(b)
	var bar := ProgressBar.new()
	bar.max_value = 1.0
	bar.step = 0.0
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", WarWindow._flat(Color(0.0, 0.0, 0.0, 0.35), 0.0))
	bar.add_theme_stylebox_override("fill", WarWindow._flat(WarWindow.GOLD, 0.0))
	b.add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -4.0
	var title: Label = WarWindow._text(TechTree.STEPS[step]["name"], 14)
	title.position = Vector2(8.0, 3.0)
	b.add_child(title)
	var words: Label = WarWindow._text("", 12, WarWindow.DIM)
	words.position = Vector2(8.0, 22.0)
	b.add_child(words)
	b.pressed.connect(func() -> void: press(step))
	_nodes[step] = {"button": b, "bar": bar, "words": words, "title": title, "spot": spot}


func press(step: String) -> void:
	var tree: TechTree = war.tech[faction]
	if tree.queue.has(step):
		tree.drop(step)
	else:
		tree.want(step)
	refresh()


func refresh() -> void:
	if not visible:
		return
	var tree: TechTree = war.tech[faction]
	var home: Vector2i = war.home_of(faction)
	var ours: bool = war.town(home).get("faction", "") == faction
	if tree.queue.is_empty():
		_now.text = "Everything is known." if tree.known.size() == TechTree.STEPS.size() else "Nothing is being developed. Click a step to start."
	else:
		var left: Dictionary = tree.left_to_pay(tree.queue[0])
		_now.text = "Developing %s. Still to pay at %s: %s." % [String(TechTree.STEPS[tree.queue[0]]["name"]).to_lower(), war.world.get_region(home)["name"], WarWindow._cost_words(left)]
	if not ours:
		_now.text = "Our home town is lost, and the workshops with it."
	for step in _nodes:
		var n: Dictionary = _nodes[step]
		var known: bool = tree.has(step)
		var place: int = tree.queue.find(step)
		var open: bool = (TechTree.STEPS[step]["needs"] as Array).all(func(s: String) -> bool: return tree.has(s))
		n["bar"].value = 0.0 if known else tree.part_paid(step)
		n["words"].text = "Known" if known else ("%d in line" % (place + 1) if place > 0 else ("Being developed" if place == 0 else short_cost(tree.left_to_pay(step))))
		n["title"].add_theme_color_override("font_color", WarWindow.INK if known or open or place >= 0 else WarWindow.DIM)
		var back := Color(0.2, 0.27, 0.19) if known else (Color(0.3, 0.26, 0.14) if place >= 0 else (Color(0.18, 0.19, 0.185) if open else Color(0.1, 0.105, 0.1)))
		for look in ["normal", "hover", "pressed"]:
			n["button"].add_theme_stylebox_override(look, WarWindow._flat(back.lightened(0.08) if look == "hover" else back, 0.0))
		var needs: Array = (TechTree.STEPS[step]["needs"] as Array).map(func(s: String) -> String: return String(TechTree.STEPS[s]["name"]).to_lower())
		n["button"].tooltip_text = "%s\n%s\nCosts %s%s" % [TechTree.STEPS[step]["name"], TechTree.STEPS[step]["does"], WarWindow._cost_words(TechTree.STEPS[step]["cost"]), "" if needs.is_empty() else "\nNeeds " + " and ".join(needs)]
	_board.queue_redraw()


static func short_cost(cost: Dictionary) -> String:
	var words: Array[String] = []
	for mat in cost:
		words.append("%d %s" % [cost[mat], {"bmats": "basic", "rmats": "refined", "emats": "explosive"}[mat]])
	return ", ".join(words)


func _draw_lines() -> void:
	var tree: TechTree = war.tech[faction]
	for step in _nodes:
		for before in TechTree.STEPS[step]["needs"]:
			if TechTree.STEPS[before]["branch"] != TechTree.STEPS[step]["branch"]:
				continue # said in the tooltip; a line across the whole board would only confuse
			var a: Vector2 = _nodes[before]["spot"] + Vector2(CELL.x, CELL.y * 0.5)
			var b: Vector2 = _nodes[step]["spot"] + Vector2(0.0, CELL.y * 0.5)
			var mid: float = b.x - GAP.x * 0.5
			_board.draw_polyline(PackedVector2Array([a, Vector2(mid, a.y), Vector2(mid, b.y), b]), Color(0.45, 0.58, 0.4) if tree.has(before) else LINE_DIM, 2.0)
