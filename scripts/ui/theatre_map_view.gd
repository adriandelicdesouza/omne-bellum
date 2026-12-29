class_name TheatreMapView
extends Control
## The small-scale sheet on the map table: every sector of the war as last reported, the roads the
## convoys use, orders for the other fronts, and where headquarters should move (docs/02, docs/03).

signal picked # the order sheet should be written again

var _map: Control
var _box: VBoxContainer
var _actions: Array[Callable] = []
var _chosen: String = ""
var _note: String = ""

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map = Control.new()
	_map.clip_contents = true
	_map.draw.connect(_draw_map)
	_map.gui_input.connect(_on_click)
	add_child(_map)
	resized.connect(func() -> void: _map.size = size)

const ZOOM_MOST: float = 7.0
const TOWN_NAMES_FROM: float = 1.9 # closer than this the towns are named as well as the cities

var _zoom: float = 1.0 # a country of hexagons is looked at whole or from close by
var _corner: Vector2 = Vector2.ZERO # top left of what is seen, as a share of the sheet
var squad: String = "" # the one chosen on the sector map

## Fills the map table's order sheet with the choices for the chosen sector.
func fill(box: VBoxContainer, actions: Array[Callable]) -> void:
	_box = box
	_actions = actions
	_map.queue_redraw()
	var th := SectorSim.theatre
	if not th.sectors.has(_chosen):
		_chosen = th.active_id
	var rec: Dictionary = th.sectors[_chosen]
	_box.add_child(PaperKit.heading(rec["name"], 18))
	_box.add_child(PaperKit.label("%s. %s" % [th.kind_words(rec), {"friendly": "In our hands.", "enemy": "Held by the enemy.", "contested": "On the front line."}[rec["owner"]]], 13))
	if rec["owner"] == "contested":
		if _chosen == th.active_id:
			_box.add_child(PaperKit.label("Headquarters is here.", 13, PaperKit.BLUE))
		else:
			var snap: Dictionary = rec["state"]
			_box.add_child(PaperKit.label("Last count: %d of ours, %s. Forward ammunition %d crates." % [TacticalSim.fit_men(snap, "friendly").size(), WarWords.theirs(snap), int(snap["front"]["small_arms"])], 13))
			_box.add_child(PaperKit.label(_front_words(float(snap["tier2"]["front"])), 13))
	_box.add_child(PaperKit.rule())
	for id in _near_fronts(th):
		_pick("%s%s" % [th.sectors[id]["name"], " (HQ)" if id == th.active_id else ""], func() -> void: _chosen = id, _chosen == id)
	_box.add_child(PaperKit.rule())
	var elsewhere: bool = rec["owner"] == "contested" and _chosen != th.active_id
	var attacking: bool = th.orders.get(_chosen, "HOLD") == "ATTACK"
	_pick("Hold the line there", func() -> void: th.set_order(_chosen, "HOLD"), elsewhere and not attacking, elsewhere)
	_pick("Attack when ready", func() -> void: th.set_order(_chosen, "ATTACK"), elsewhere and attacking, elsewhere)
	var first := th.has_priority("friendly", _chosen)
	_pick("This front is fed first" if first else "Feed this front first", func() -> void: th.set_priority("friendly", _chosen), first, rec["owner"] == "contested")
	if SectorSim.base.active and SectorSim.squads.has(squad):
		_pick("Send %s there" % SectorSim.squads[squad]["name"], func() -> void: _note = th.send_squad(squad, _chosen), false, elsewhere and SectorSim.squad_ids("friendly").size() > 1)
	if SectorSim.relocation.is_empty():
		_pick("Move headquarters there", func() -> void: _note = SectorSim.order_relocation(_chosen), false, elsewhere)
	else:
		_pick("Call off the move to %s" % th.sectors[SectorSim.relocation["to"]]["name"], func() -> void:
			SectorSim.cancel_relocation()
			_note = "Unpacking again.", true)
		_box.add_child(PaperKit.label("Packing up. The lorry is ready in %.0f minutes." % maxf(0.0, float(SectorSim.relocation["remaining"]) * GameState.CLOCK_SEC_PER_SECTOR_SEC / 60.0) if not SectorSim.relocation_ready() else "The lorry is loaded. Step away from the table to leave.", 13, PaperKit.RED))
	if rec["owner"] == "contested":
		_box.add_child(PaperKit.label("The front fed first gets recruits and convoys before the others.", 12, PaperKit.FADED))
	if not _note.is_empty():
		_box.add_child(PaperKit.label(_note, 13, PaperKit.BLUE))
	_box.add_child(PaperKit.rule())
	_box.add_child(PaperKit.label("Men in the depots: %d. Our army's morale: %s." % [int(th.manpower["friendly"]), mood(float(th.morale["friendly"]))], 13))
	for i in range(mini(4, th.chronicle.size())):
		var entry: Dictionary = th.chronicle[th.chronicle.size() - 1 - i]
		_box.add_child(PaperKit.label("%s. %s" % [entry["clock"], entry["text"]], 12, PaperKit.FADED))

## Fronts on the list: all of them, or the three nearest the chosen one, so the sheet keeps to nine keys (D16).
## Any other is a click on the map away.
func _near_fronts(th: TheatreSim) -> Array[String]:
	var all := th.contested_ids()
	var row: int = th.sectors[_chosen]["row"]
	while all.size() > 3:
		var last: int = th.sectors[all[all.size() - 1]]["row"]
		if absi(int(th.sectors[all[0]]["row"]) - row) > absi(last - row):
			all.pop_front()
		else:
			all.pop_back()
	return all

static func mood(m: float) -> String:
	return "high" if m >= 0.8 else ("steady" if m >= 0.6 else ("shaken" if m >= 0.45 else "breaking"))

static func _front_words(front: float) -> String:
	if front > 0.6: return "Our men are among the first houses."
	if front > 0.15: return "We are pushing them back."
	if front < -0.6: return "They are nearly at the headquarters there."
	if front < -0.15: return "They are pushing us back."
	return "Both sides are in their old lines."

func _pick(text: String, callback: Callable, chosen: bool = false, enabled: bool = true) -> void:
	var run := func() -> void:
		callback.call()
		SectorSim.theatre.changed.emit()
		picked.emit()
	_actions.append(run if enabled else Callable())
	_box.add_child(PaperKit.wrapped(PaperKit.pick(_actions.size(), text, run, enabled, chosen)))

# ------------------------------------------------------------------ the sheet

func _cell(col: int, row: int) -> Rect2:
	var th := SectorSim.theatre
	if th.generated:
		var whole := _country_rect(th)
		var part := whole.size / Vector2(th.cols, th.rows)
		return Rect2(whole.position + part * Vector2(col, row), part)
	var pad := size * Vector2(0.035, 0.075)
	var each := (size - pad * 2.0) / Vector2(th.cols, th.rows)
	return Rect2(pad + each * Vector2(col, row), each).grow(-5.0)

## The country keeps its proportions on the sheet.
func _country_rect(th: TheatreSim) -> Rect2:
	var room := size * 0.965
	if th.hex:
		var land := _world().size
		var sheet := land * minf(room.x / land.x, room.y / land.y) * _zoom
		return Rect2((size - sheet / _zoom) * 0.5 * (1.0 if _zoom <= 1.0 else 0.0) - _corner * sheet, sheet)
	var part := minf(room.x / th.cols, room.y / th.rows)
	var whole := Vector2(th.cols, th.rows) * part
	return Rect2((size - whole) * 0.5, whole)

## Where a region's town or headquarters lies on the sheet.
func _place(rec: Dictionary, spot: Vector2 = Vector2.INF) -> Vector2:
	var r := _cell(rec["col"], rec["row"])
	if not SectorSim.theatre.generated:
		return r.get_center()
	if spot == Vector2.INF:
		spot = CountryLayout.frame(_world(), rec["col"], rec["row"])["goal"]
	if SectorSim.theatre.hex:
		return _on_sheet(_world().home(rec["col"], rec["row"]) + spot)
	return r.position + (WorldMap.HQ_IN_REGION + spot) / WorldMap.REGION_M * r.size

## A spot in the country, in world metres, on the sheet of a country of hexagons, and the other way round.
func _on_sheet(p: Vector2) -> Vector2:
	var whole := _country_rect(SectorSim.theatre)
	return whole.position + p / _world().size * whole.size

func _in_country(px: Vector2) -> Vector2:
	var whole := _country_rect(SectorSim.theatre)
	return (px - whole.position) / whole.size * _world().size

func tile_at(px: Vector2) -> String:
	var world := _world()
	var p := _in_country(px)
	var row := world.row_at(p.y)
	for r in [row, row - 1, row + 1]:
		var col := floori((p.x - world.left_of(r)) / WorldMap.REGION_M)
		if world.has_tile(Vector2i(col, r)) and WorldMap.inside_hex(p - world.centre(col, r)) >= 0.0:
			return TheatreSim.sector_id(col, r)
	return ""

## Zooms with the place under the pointer staying where it is.
func zoom_to(z: float, px: Vector2) -> void:
	var under := _in_country(px) / _world().size
	_zoom = clampf(z, 1.0, ZOOM_MOST)
	_corner = Vector2.ZERO
	if _zoom > 1.0:
		var sheet := _country_rect(SectorSim.theatre).size
		_slide_to(under - px / sheet)
	_map.queue_redraw()

func _slide_to(corner: Vector2) -> void:
	var most := Vector2.ONE - size / _country_rect(SectorSim.theatre).size
	for axis in range(2): # a sheet narrower than the table stays in the middle of it
		_corner[axis] = clampf(corner[axis], 0.0, most[axis]) if most[axis] > 0.0 else most[axis] * 0.5
	_map.queue_redraw()

func _world() -> WorldMap:
	var th := SectorSim.theatre
	return WorldMap.of(th.campaign_seed, th.biome, th.cols, th.rows, th.hex)

func _on_click(event: InputEvent) -> void:
	if SectorSim.theatre != null and SectorSim.theatre.hex:
		if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			zoom_to(_zoom * (1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8), event.position)
		elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_MIDDLE and _zoom > 1.0:
			_slide_to(_corner - event.relative / _country_rect(SectorSim.theatre).size)
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and not tile_at(event.position).is_empty():
			_chosen = tile_at(event.position)
			_note = ""
			SectorSim.theatre.changed.emit()
			picked.emit()
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		for rec in SectorSim.theatre.sectors.values():
			if _cell(rec["col"], rec["row"]).has_point(event.position):
				_chosen = rec["id"]
				_note = ""
				SectorSim.theatre.changed.emit()
				picked.emit()

func _text(at: Vector2, text: String, px: int, color: Color) -> void:
	var font := PaperKit.typewriter()
	_map.draw_string(font, at - Vector2(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x * 0.5, 0.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)

## Lettering on a scrap of plain paper, so roads don't run through it.
func _label(at: Vector2, text: String, px: int, color: Color) -> void:
	var w := PaperKit.typewriter().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	_map.draw_rect(Rect2(at - Vector2(w * 0.5 + 3.0, px * 0.85), Vector2(w + 6.0, px * 1.15)), PaperKit.PAPER.lightened(0.05))
	_text(at, text, px, color)

## Woods, slopes and farms sketched in pencil. Decoration only: the sector sheet has the real ground.
func _draw_country(r: Rect2, country_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = country_seed
	for _i in range(3):
		var c := r.position + r.size * Vector2(rng.randf_range(0.12, 0.88), rng.randf_range(0.3, 0.88))
		for _k in range(9):
			_map.draw_circle(c + Vector2(rng.randfn(0.0, 9.0), rng.randfn(0.0, 5.0)), 2.6, Color(0.36, 0.45, 0.27, 0.5))
	for _i in range(2):
		var a := r.position + r.size * Vector2(rng.randf_range(0.08, 0.7), rng.randf_range(0.3, 0.85))
		for k in range(3):
			_map.draw_arc(a + Vector2(16.0, 12.0 + k * 5.0), 15.0 + k * 6.0, PI * 1.15, PI * 1.85, 10, Color(0.55, 0.36, 0.20, 0.35), 1.2, true)
	for _i in range(5):
		_map.draw_rect(Rect2(r.get_center() + Vector2(rng.randfn(0.0, 15.0), rng.randfn(0.0, 9.0)), Vector2(4.0, 3.0)), Color(0.30, 0.16, 0.12, 0.75))

func _draw_map() -> void:
	var th := SectorSim.theatre
	if th == null:
		return
	_map.draw_rect(Rect2(Vector2.ZERO, size), PaperKit.PAPER.lightened(0.05))
	if th.hex:
		_draw_hexagons(th)
		return
	if th.generated:
		_draw_country_map(th)
		return
	# Roads: out of each capital, then along the rows
	for row in range(th.rows):
		_map.draw_line(_cell(0, row).get_center(), _cell(th.cols - 1, row).get_center(), Color(0.50, 0.38, 0.24), 5.0, true)
		_map.draw_line(_cell(0, row).get_center(), _cell(th.cols - 1, row).get_center(), Color(0.86, 0.77, 0.58), 2.5, true)
	for col in [0, th.cols - 1]:
		_map.draw_line(_cell(col, 0).get_center(), _cell(col, th.rows - 1).get_center(), Color(0.50, 0.38, 0.24), 5.0, true)
	for rec in th.sectors.values():
		var r := _cell(rec["col"], rec["row"])
		_draw_country(r, int(rec["seed"]))
		var tone: Color = {"friendly": PaperKit.BLUE, "enemy": PaperKit.RED, "contested": PaperKit.INK}[rec["owner"]]
		_map.draw_rect(r, Color(tone, 0.10 if rec["owner"] != "contested" else 0.05))
		_map.draw_rect(r, Color(tone, 0.95 if rec["id"] == _chosen else 0.35), false, 3.0 if rec["id"] == _chosen else 1.2)
		var c := r.get_center()
		_map.draw_circle(c, 5.0, PaperKit.INK)
		_label(Vector2(c.x, r.position.y + 21.0), rec["name"], 15, tone)
		if rec["kind"] != "town":
			_label(Vector2(c.x, r.position.y + 39.0), TheatreSim.KIND_LABELS[rec["kind"]], 12, PaperKit.FADED)
		if rec["id"] == th.active_id:
			_map.draw_rect(Rect2(c + Vector2(-48.0, 12.0), Vector2(26.0, 17.0)), PaperKit.BLUE, false, 2.0)
			_text(c + Vector2(-35.0, 25.0), "HQ", 12, PaperKit.BLUE)
		if rec["owner"] == "contested":
			_draw_front(r, rec)
	_draw_convoys(th)

## The generated country: the painted land, who holds each region, and only what has been reported.
func _draw_country_map(th: TheatreSim) -> void:
	var sheet := CountrySheet.texture(_world())
	if sheet != null:
		_map.draw_texture_rect(sheet, _country_rect(th), false)
	for rec in th.sectors.values():
		var r := _cell(rec["col"], rec["row"])
		var tone: Color = {"friendly": PaperKit.BLUE, "enemy": PaperKit.RED, "contested": PaperKit.INK}[rec["owner"]]
		_map.draw_rect(r, Color(tone, 0.13 if rec["owner"] != "contested" else 0.0))
		_map.draw_rect(r, Color(PaperKit.INK, 0.22), false, 1.0)
	for rec in th.sectors.values():
		var r := _cell(rec["col"], rec["row"])
		var tone: Color = {"friendly": PaperKit.BLUE, "enemy": PaperKit.RED, "contested": PaperKit.INK}[rec["owner"]]
		var town := _place(rec)
		if rec["owner"] == "contested":
			_draw_front(r, rec)
		if rec["id"] == _chosen:
			_map.draw_rect(r.grow(-1.5), tone, false, 3.0)
		_map.draw_circle(town, 6.0 if rec["kind"] == "capital" else 3.5, PaperKit.INK)
		var middle := r.get_center().x
		_label(Vector2(middle, r.position.y + 14.0), rec["name"], 11, tone)
		if rec["kind"] != "town":
			_label(Vector2(middle, r.end.y - 5.0), "Capital" if rec["kind"] == "capital" else TheatreSim.KIND_LABELS[rec["kind"]], 10, PaperKit.INK)
		if rec["id"] == th.active_id:
			var hq := _place(rec, Vector2.ZERO)
			_map.draw_rect(Rect2(hq + Vector2(-12.0, -7.0), Vector2(24.0, 14.0)), PaperKit.PAPER)
			_map.draw_rect(Rect2(hq + Vector2(-12.0, -7.0), Vector2(24.0, 14.0)), PaperKit.BLUE, false, 2.0)
			_text(hq + Vector2(0.0, 4.0), "HQ", 11, PaperKit.BLUE)
	_draw_convoys(th)

## A country of hexagons. Only cities and towns have their names on the sheet; the order sheet tells what a
## field or a crossroads is called once it is picked.
func _draw_hexagons(th: TheatreSim) -> void:
	var world := _world()
	var whole := _country_rect(th)
	var scale := whole.size.x / world.size.x
	var sheet := CountrySheet.texture(world)
	if sheet != null:
		_map.draw_texture_rect(sheet, whole, false)
	var shape := WorldMap.corners()
	for k in range(shape.size()):
		shape[k] *= scale
	var seen := Rect2(Vector2.ZERO, size).grow(WorldMap.HEX_SIDE_M * scale)
	for rec in th.sectors.values():
		var c := _on_sheet(world.centre(rec["col"], rec["row"]))
		if not seen.has_point(c):
			continue
		var tile := Transform2D(0.0, c) * shape
		if rec["owner"] != "contested":
			_map.draw_colored_polygon(tile, Color(PaperKit.BLUE if rec["owner"] == "friendly" else PaperKit.RED, 0.15))
		_map.draw_polyline(tile.slice(0, 4), Color(PaperKit.INK, 0.26), 1.0, true) # the others belong to its neighbours
	_draw_long_front(th, scale)
	for rec in th.sectors.values():
		var at := _place(rec)
		if not seen.has_point(at):
			continue
		var tone: Color = {"friendly": PaperKit.BLUE, "enemy": PaperKit.RED, "contested": PaperKit.INK}[rec["owner"]]
		var style := world.style_of(rec["col"], rec["row"])
		if rec["id"] == _chosen:
			var ring := Transform2D(0.0, _on_sheet(world.centre(rec["col"], rec["row"]))) * shape
			ring.append(ring[0])
			_map.draw_polyline(ring, tone, 3.0, true)
		if th.orders.get(rec["id"], "HOLD") == "ATTACK" and rec["owner"] == "contested" and rec["id"] != th.active_id:
			_arrow(at + Vector2(-WorldMap.REGION_M * 0.22 * scale, 0.0))
		if rec["kind"] == "capital":
			_map.draw_circle(at, 5.0, PaperKit.INK)
			_map.draw_circle(at, 2.5, PaperKit.PAPER)
		if style == WorldMap.Style.CITY or (style == WorldMap.Style.TOWN and _zoom >= TOWN_NAMES_FROM):
			var px := 12 if style == WorldMap.Style.CITY else 11
			_label(at + Vector2(0.0, -8.0 - minf(12.0, 500.0 * scale)), rec["name"], px, tone)
			if _zoom >= TOWN_NAMES_FROM and rec["kind"] != "town":
				_label(at + Vector2(0.0, 18.0 + minf(12.0, 500.0 * scale)), "Capital" if rec["kind"] == "capital" else TheatreSim.KIND_LABELS[rec["kind"]], 10, PaperKit.INK)
	_draw_convoys(th)
	if th.sectors.has(th.active_id): # last, so no name hides it
		var hq := _place(th.sectors[th.active_id], Vector2.ZERO) - Vector2(8.0, 0.0)
		_map.draw_rect(Rect2(hq + Vector2(-12.0, -7.0), Vector2(24.0, 14.0)), PaperKit.PAPER)
		_map.draw_rect(Rect2(hq + Vector2(-12.0, -7.0), Vector2(24.0, 14.0)), PaperKit.BLUE, false, 2.0)
		_text(hq + Vector2(0.0, 4.0), "HQ", 11, PaperKit.BLUE)

func _arrow(at: Vector2) -> void:
	_map.draw_line(at + Vector2(-12.0, 0.0), at, PaperKit.BLUE, 2.5, true)
	_map.draw_polyline(PackedVector2Array([at + Vector2(-6.0, -5.0), at, at + Vector2(-6.0, 5.0)]), PaperKit.BLUE, 2.5, true)

## One line from the north of the country to the south, through every row's battle as last reported.
func _draw_long_front(th: TheatreSim, scale: float) -> void:
	var world := _world()
	var line: Array = []
	for row in range(th.rows):
		var col := clampi(th.front_col[row], 0, th.cols - 1)
		var rec: Dictionary = th.sectors[TheatreSim.sector_id(col, row)]
		var x := world.centre(col, row).x
		if rec["owner"] == "contested":
			x = world.home(col, row).x + float(CountryLayout.frame(world, col, row)["goal"].x) - 220.0 + _front_of(rec) * 240.0
		else: # nobody fights here any more: it runs along the edge of the last tile
			x += WorldMap.REGION_M * (0.5 if rec["owner"] == "friendly" else -0.5)
		for k in [-0.3, 0.3]:
			line.append(Vector2(x, world.centre(0, row).y + float(k) * WorldMap.HEX_ROW_M))
	line = TileLayout._bend(line)
	for side in [[-2.0, PaperKit.BLUE], [2.0, PaperKit.RED]]:
		var points := PackedVector2Array()
		for p in line:
			points.append(_on_sheet(p) + Vector2(side[0], 0.0))
		_map.draw_polyline(points, side[1], 2.5, true)

func _front_of(rec: Dictionary) -> float:
	if rec["state"].has("tier2"):
		return float(rec["state"]["tier2"]["front"])
	return TacticalSim.front_from_live({"squads": SectorSim.squads}) if rec["id"] == SectorSim.theatre.active_id else 0.0

func _draw_convoys(th: TheatreSim) -> void:
	for c in th.convoys:
		if c["side"] == "friendly":
			var path: Array = c["path"]
			var a := _place(th.sectors[path[mini(int(c["leg"]), path.size() - 1)]])
			var b := _place(th.sectors[path[mini(int(c["leg"]) + 1, path.size() - 1)]])
			var p := a.lerp(b, float(c["progress"]))
			var half := Vector2(3.5, 2.5) if th.hex and _zoom < TOWN_NAMES_FROM else Vector2(7, 4)
			_map.draw_rect(Rect2(p - half, half * 2.0), PaperKit.BLUE)

## The front line, drawn as a wavy pencil stroke that leans the way the fighting is going.
func _draw_front(r: Rect2, rec: Dictionary) -> void:
	var front := 0.0
	if rec["state"].has("tier2"):
		front = float(rec["state"]["tier2"]["front"])
	elif rec["id"] == SectorSim.theatre.active_id:
		front = TacticalSim.front_from_live({"squads": SectorSim.squads})
	var x := r.get_center().x + 20.0 + front * r.size.x * 0.36
	if SectorSim.theatre.generated: # between our line and the town, where it really runs
		var town := _place(rec)
		x = town.x - r.size.x * (0.055 - 0.06 * front)
	var ours := PackedVector2Array()
	var theirs := PackedVector2Array()
	for i in range(13):
		var y := r.position.y + 30.0 + (r.size.y - 54.0) * i / 12.0
		var wave := sin(i * 1.7 + float(rec["col"]) * 2.0 + float(rec["row"])) * 6.0
		ours.append(Vector2(x + wave - 3.0, y))
		theirs.append(Vector2(x + wave + 3.0, y))
	_map.draw_polyline(ours, PaperKit.BLUE, 2.5, true)
	_map.draw_polyline(theirs, PaperKit.RED, 2.5, true)
	if SectorSim.theatre.orders.get(rec["id"], "HOLD") == "ATTACK" and rec["id"] != SectorSim.theatre.active_id:
		var y := r.get_center().y + 22.0
		_map.draw_line(Vector2(maxf(r.position.x, x - 46.0), y), Vector2(x - 10.0, y), PaperKit.BLUE, 3.0, true)
		_map.draw_line(Vector2(x - 10.0, y), Vector2(x - 19.0, y - 6.0), PaperKit.BLUE, 3.0, true)
		_map.draw_line(Vector2(x - 10.0, y), Vector2(x - 19.0, y + 6.0), PaperKit.BLUE, 3.0, true)
