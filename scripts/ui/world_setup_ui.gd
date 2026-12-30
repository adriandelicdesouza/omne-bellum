class_name WorldSetupUI
extends Control
## Procedural Hex Continent World Generator & Campaign Setup UI (A3, D5, D8, D12, D20).
## Live interactive pointy-top HexWorld preview with terrain, rivers, highways, rails,
## capitals, Victory Towns, Relic Bases, 5 Foxhole resource fields, hover inspector, and stats.

signal launch_requested(world_config: Dictionary)
signal back_requested()

const COLOR_BG: Color = Color(0.062, 0.072, 0.068, 1.0)
const COLOR_PANEL: Color = Color(0.098, 0.114, 0.106, 0.96)
const COLOR_CARD: Color = Color(0.125, 0.144, 0.133, 0.98)
const COLOR_WELL: Color = Color(0.052, 0.066, 0.080, 1.0)
const COLOR_BORDER: Color = Color(0.24, 0.275, 0.235, 0.95)
const COLOR_BORDER_STRONG: Color = Color(0.42, 0.45, 0.37, 1.0)
const COLOR_BRASS: Color = Color(0.82, 0.67, 0.31, 1.0)
const COLOR_BRASS_BRIGHT: Color = Color(0.93, 0.78, 0.40, 1.0)
const COLOR_BRASS_DARK: Color = Color(0.44, 0.36, 0.17, 1.0)
const COLOR_OLIVE_HOVER: Color = Color(0.19, 0.235, 0.185, 1.0)
const COLOR_TEXT: Color = Color(0.91, 0.90, 0.85, 1.0)
const COLOR_TEXT_MUTED: Color = Color(0.65, 0.69, 0.63, 1.0)
const COLOR_TEXT_DIM: Color = Color(0.46, 0.50, 0.45, 1.0)
const COLOR_WEST: Color = Color(0.32, 0.62, 0.88, 1.0)
const COLOR_EAST: Color = Color(0.86, 0.34, 0.29, 1.0)
const COLOR_NEUTRAL: Color = Color(0.70, 0.67, 0.58, 1.0)

const SIZE_PRESETS: Array[Dictionary] = [
	{"id": "SKIRMISH", "radius": 2, "label": "Skirmish — 19 Hexes (R=2)"},
	{"id": "CAMPAIGN", "radius": 4, "label": "Campaign — 61 Hexes (R=4)"},
	{"id": "GRAND_WAR", "radius": 6, "label": "Grand War — 127 Hexes (R=6)"},
	{"id": "CONTINENTAL", "radius": 10, "label": "Continental — 331 Hexes (R=10)"},
]

const BIOME_OPTIONS: Array[Dictionary] = [
	{"id": "mixed", "label": "Mixed Continent", "desc": "Temperate heartland, alpine ridges, arid basins, and northern frost."},
	{"id": "temperate", "label": "Temperate Farmland", "desc": "Hedgerows, wooded river valleys, and agricultural lowlands."},
	{"id": "alpine", "label": "Alpine Highlands", "desc": "Steep mountain spines, narrow carved passes, and rocky valleys."},
	{"id": "arid", "label": "Arid Frontier", "desc": "Sun-baked plains, wide armor corridors, and desert basins."},
	{"id": "winter", "label": "Winter Front", "desc": "Snowbound plains, frozen pines, and harsh supply corridors."},
]

const ERA_OPTIONS_DEFAULT: Array[Dictionary] = [
	{"id": "ww2_western_front", "label": "World War II (1944)", "desc": "Bolt rifles, field telephones, 105 mm howitzers, and heavy supply convoys."},
	{"id": "cold_war_proxy", "label": "Cold War Proxy (1970s)", "desc": "Assault rifles, radio nets, APCs, transport helicopters, and rockets."},
	{"id": "afghanistan_modern", "label": "Mountain Patrols (2000s)", "desc": "Satellite nets, armored lorries, recon drones, and roadside IEDs."},
	{"id": "ukraine_modern", "label": "Modern Attrition (2020s)", "desc": "Data links, FPV strike drones, thermal sights, and 155 mm guns."},
]

const DOCTRINE_OPTIONS: Array[Dictionary] = [
	{"id": "methodical", "label": "Methodical", "desc": "Balanced fortifications, deliberate reconnaissance, and steady pushes."},
	{"id": "aggressive", "label": "Aggressive", "desc": "Relentless assaults against weak sectors with forward probing."},
	{"id": "fortress", "label": "Fortress", "desc": "Dense bunker belts, layered garrisons, and attrition defense in depth."},
	{"id": "maneuver", "label": "Maneuver", "desc": "Wide recon sweeps, flanking thrusts, and supply-line encirclements."},
]

const SIDE_OPTIONS: Array[Dictionary] = [
	{"id": "west", "label": "Western Coalition"},
	{"id": "east", "label": "Eastern Bloc"},
]

const MEDICAL_OPTIONS: Array[String] = ["Basic", "Field Trauma", "Full Medevac"]
const ARTILLERY_OPTIONS: Array[String] = ["Assisted", "Semi-Diegetic", "Manual Mils", "Full Ballistics"]

const RESOURCE_COLORS: Dictionary = {
	"salvage": Color(0.90, 0.56, 0.24, 1.0),
	"components": Color(0.42, 0.84, 0.94, 1.0),
	"sulfur": Color(0.96, 0.88, 0.24, 1.0),
	"crude_oil": Color(0.68, 0.44, 0.92, 1.0),
	"coal": Color(0.76, 0.79, 0.74, 1.0),
}

const RESOURCE_LABELS: Dictionary = {
	"salvage": "Salvage",
	"components": "Components",
	"sulfur": "Sulfur",
	"crude_oil": "Crude Oil",
	"coal": "Coal",
}

const INDUSTRY_LABELS: Dictionary = {
	"refinery": "Refinery",
	"factory": "Factory",
	"mpf": "Mass Production Factory",
	"storage_depot": "Storage Depot",
	"seaport": "Seaport",
	"vehicle_garage": "Vehicle Garage",
}

const TERRAIN_LABELS: Dictionary = {
	"ocean": "Open Ocean",
	"coast": "Coastal Shelf",
	"plains": "Plains / Farmland",
	"forest": "Forest",
	"marsh": "Marshland",
	"hills": "Highlands / Hills",
	"mountain": "Mountain Peaks",
	"pass": "Carved Mountain Pass",
}

const BIOME_LABELS: Dictionary = {
	"temperate": "Temperate",
	"alpine": "Alpine",
	"arid": "Arid",
	"winter": "Winter",
}

const DEFAULT_CAMPAIGN_NAME: String = "Operation Iron Horizon"
const DEFAULT_SEED: int = 1337


## Live interactive pointy-top HexWorld renderer drawn directly from HexWorld + HexMath.
class HexPreviewCanvas extends Control:
	signal hex_hovered(coord: Vector2i, region: Dictionary, cursor_pos: Vector2)
	signal hover_cleared()

	const INVALID_COORD: Vector2i = Vector2i(999999, 999999)

	var hex_world: HexWorld = null
	var player_side: String = "west"
	var hovered_coord: Vector2i = INVALID_COORD
	var zoom_level: float = 1.0
	var pan_offset: Vector2 = Vector2.ZERO

	var _dragging: bool = false
	var _last_drag_pos: Vector2 = Vector2.ZERO
	var _cached_origin: Vector2 = Vector2.ZERO
	var _cached_draw_radius: float = 18.0
	var _last_radius: int = -1
	var _font_mono: Font = null
	var _font_ui: Font = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		clip_contents = true
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL

	func set_fonts(ui_font: Font, mono_font: Font) -> void:
		_font_ui = ui_font
		_font_mono = mono_font

	func set_world(world: HexWorld, p_side: String) -> void:
		hex_world = world
		player_side = p_side
		hovered_coord = INVALID_COORD
		if world != null and world.radius != _last_radius:
			_last_radius = world.radius
			zoom_level = 1.0
			pan_offset = Vector2.ZERO
		hover_cleared.emit()
		queue_redraw()

	func reset_view() -> void:
		zoom_level = 1.0
		pan_offset = Vector2.ZERO
		queue_redraw()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT:
			_dragging = false
			if hovered_coord != INVALID_COORD:
				hovered_coord = INVALID_COORD
				hover_cleared.emit()
				queue_redraw()
		elif what == NOTIFICATION_RESIZED:
			queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if hex_world == null:
			return
		if event is InputEventMouseButton:
			var mb: InputEventMouseButton = event
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
				_apply_zoom(1.14, mb.position)
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
				_apply_zoom(1.0 / 1.14, mb.position)
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_LEFT and mb.double_click and mb.pressed:
				reset_view()
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_MIDDLE or mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_LEFT:
				_dragging = mb.pressed
				_last_drag_pos = mb.position
		elif event is InputEventMouseMotion:
			var mm: InputEventMouseMotion = event
			if _dragging:
				pan_offset += mm.position - _last_drag_pos
				_last_drag_pos = mm.position
				_clamp_pan()
				queue_redraw()
			_update_hover(mm.position)

	func _apply_zoom(factor: float, pivot: Vector2) -> void:
		var old_zoom: float = zoom_level
		zoom_level = clampf(zoom_level * factor, 0.85, 3.4)
		if is_equal_approx(old_zoom, zoom_level):
			return
		var center: Vector2 = size * 0.5
		var rel: Vector2 = pivot - (center + pan_offset)
		pan_offset -= rel * (zoom_level / old_zoom - 1.0)
		_clamp_pan()
		queue_redraw()

	func _clamp_pan() -> void:
		var limit_x: float = size.x * 0.65 * maxf(1.0, zoom_level)
		var limit_y: float = size.y * 0.65 * maxf(1.0, zoom_level)
		pan_offset.x = clampf(pan_offset.x, -limit_x, limit_x)
		pan_offset.y = clampf(pan_offset.y, -limit_y, limit_y)

	func _compute_transform() -> void:
		if hex_world == null or size.x <= 1.0 or size.y <= 1.0:
			_cached_origin = size * 0.5
			_cached_draw_radius = 16.0
			return
		var r: float = float(maxi(1, hex_world.radius))
		var world_w: float = (2.0 * r + 1.0) * HexMath.SQRT3
		var world_h: float = 3.0 * r + 2.0
		var pad_x: float = 28.0
		var pad_y: float = 26.0
		var avail_w: float = maxf(64.0, size.x - pad_x * 2.0)
		var avail_h: float = maxf(64.0, size.y - pad_y * 2.0)
		var base_radius: float = minf(avail_w / world_w, avail_h / world_h)
		_cached_draw_radius = maxf(4.0, base_radius * zoom_level)
		_cached_origin = size * 0.5 + pan_offset

	func _coord_to_screen(coord: Vector2i) -> Vector2:
		return _cached_origin + HexMath.to_world_2d(coord, _cached_draw_radius)

	func _update_hover(mouse_pos: Vector2) -> void:
		if hex_world == null or _cached_draw_radius <= 0.1:
			return
		var unit_pos: Vector2 = (mouse_pos - _cached_origin) / _cached_draw_radius
		var coord: Vector2i = HexMath.from_world_2d(unit_pos, 1.0)
		if hex_world.has_hex(coord):
			var changed: bool = coord != hovered_coord
			hovered_coord = coord
			hex_hovered.emit(coord, hex_world.get_region(coord), mouse_pos)
			if changed:
				queue_redraw()
		else:
			if hovered_coord != INVALID_COORD:
				hovered_coord = INVALID_COORD
				hover_cleared.emit()
				queue_redraw()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, WorldSetupUI.COLOR_WELL, true)
		_draw_graticule()
		if hex_world == null:
			return

		_compute_transform()
		var dr: float = _cached_draw_radius
		var corners_fill: PackedVector2Array = HexMath.corners_local(dr * 0.995)
		var corners_edge: PackedVector2Array = HexMath.corners_local(dr)
		var centers: Dictionary = {}

		# Pass 1: Terrain fills, biome shading, mountain peaks, passes, and subtle territory wash.
		for coord in hex_world.ordered_coords:
			var center: Vector2 = _coord_to_screen(coord)
			centers[coord] = center
			var reg: Dictionary = hex_world.regions[coord]
			var poly := PackedVector2Array()
			poly.resize(6)
			for k in range(6):
				poly[k] = center + corners_fill[k]

			var fill_col: Color = _terrain_color(reg)
			var owner_id: String = String(reg["owner"])
			if not bool(reg["is_water"]):
				if owner_id == hex_world.west_faction:
					fill_col = fill_col.lerp(WorldSetupUI.COLOR_WEST, 0.17)
				elif owner_id == hex_world.east_faction:
					fill_col = fill_col.lerp(WorldSetupUI.COLOR_EAST, 0.17)

			draw_colored_polygon(poly, fill_col)

			var terrain: String = String(reg["terrain"])
			if terrain == "mountain":
				_draw_mountain_glyph(center, dr, float(reg["elevation"]), String(reg["biome"]))
			elif terrain == "pass":
				_draw_pass_glyph(center, dr)
			elif terrain == "forest" and dr >= 12.0:
				_draw_forest_stipple(center, dr, coord)

		# Pass 2: Hex grid lines, coastline rims, and faction frontier borders.
		var grid_col := Color(0.05, 0.07, 0.075, 0.56)
		var coast_col := Color(0.52, 0.70, 0.80, 0.62)
		var frontier_w: float = clampf(dr * 0.095, 1.5, 3.2)

		for coord in hex_world.ordered_coords:
			var center: Vector2 = centers[coord]
			var reg: Dictionary = hex_world.regions[coord]
			var loop := PackedVector2Array()
			loop.resize(7)
			for k in range(6):
				loop[k] = center + corners_edge[k]
			loop[6] = loop[0]
			draw_polyline(loop, grid_col, 1.0, true)

			var is_w: bool = bool(reg["is_water"])
			var own: String = String(reg["owner"])
			if is_w:
				continue

			for d in range(6):
				var n: Vector2i = coord + HexMath.DIRS[d]
				var p0: Vector2 = center + corners_edge[d]
				var p1: Vector2 = center + corners_edge[(d + 1) % 6]
				if not hex_world.regions.has(n):
					if own == hex_world.west_faction:
						draw_line(p0, p1, Color(WorldSetupUI.COLOR_WEST, 0.72), frontier_w * 0.85, true)
					elif own == hex_world.east_faction:
						draw_line(p0, p1, Color(WorldSetupUI.COLOR_EAST, 0.72), frontier_w * 0.85, true)
					continue
				var nreg: Dictionary = hex_world.regions[n]
				if bool(nreg["is_water"]):
					draw_line(p0, p1, coast_col, maxf(1.2, dr * 0.065), true)
				else:
					var n_own: String = String(nreg["owner"])
					if n_own != own:
						if own == hex_world.west_faction:
							draw_line(p0, p1, Color(WorldSetupUI.COLOR_WEST, 0.90), frontier_w, true)
						elif own == hex_world.east_faction:
							draw_line(p0, p1, Color(WorldSetupUI.COLOR_EAST, 0.90), frontier_w, true)
						elif bool(reg["is_contested"]):
							draw_line(p0, p1, Color(WorldSetupUI.COLOR_BRASS, 0.70), frontier_w * 0.75, true)

		# Pass 3: Rivers (blue channels crossing hex gates + river edge accents).
		var river_casing := Color(0.06, 0.16, 0.27, 0.72)
		var river_fill := Color(0.24, 0.60, 0.90, 0.92)
		var river_w: float = clampf(dr * 0.125, 1.8, 4.4)
		for coord in hex_world.ordered_coords:
			var reg: Dictionary = hex_world.regions[coord]
			var rmask: int = int(reg["river_mask"])
			if rmask == 0:
				continue
			var center: Vector2 = centers[coord]
			for d in range(6):
				if (rmask & (1 << d)) == 0:
					continue
				var gate: Vector2 = center + HexMath.gate_local_pos(d, dr)
				draw_line(center, gate, river_casing, river_w + 1.4, true)
				draw_line(center, gate, river_fill, river_w, true)

		# Pass 4: Highways (solid road lines along gate_mask).
		var road_casing := Color(0.11, 0.10, 0.08, 0.76)
		var road_fill := Color(0.79, 0.72, 0.56, 0.88)
		var road_w: float = clampf(dr * 0.075, 1.1, 2.5)
		for coord in hex_world.ordered_coords:
			var reg: Dictionary = hex_world.regions[coord]
			var gmask: int = int(reg["gate_mask"])
			if gmask == 0:
				continue
			var center_a: Vector2 = centers[coord]
			for d in range(3):
				if (gmask & (1 << d)) == 0:
					continue
				var n: Vector2i = coord + HexMath.DIRS[d]
				if not centers.has(n):
					continue
				var center_b: Vector2 = centers[n]
				draw_line(center_a, center_b, road_casing, road_w + 1.5, true)
				draw_line(center_a, center_b, road_fill, road_w, true)

		# Pass 5: Dashed Rail Corridors along rail_mask.
		var rail_bed := Color(0.08, 0.09, 0.11, 0.88)
		var rail_dash := Color(0.93, 0.89, 0.78, 0.94)
		var rail_w: float = clampf(dr * 0.085, 1.3, 2.6)
		for coord in hex_world.ordered_coords:
			var reg: Dictionary = hex_world.regions[coord]
			var rail_mask: int = int(reg["rail_mask"])
			if rail_mask == 0:
				continue
			var center_a: Vector2 = centers[coord]
			for d in range(3):
				if (rail_mask & (1 << d)) == 0:
					continue
				var n: Vector2i = coord + HexMath.DIRS[d]
				if not centers.has(n):
					continue
				var center_b: Vector2 = centers[n]
				_draw_dashed_rail(center_a, center_b, rail_bed, rail_dash, rail_w, dr)

		# Pass 6: All 5 Foxhole Resource Fields (colored dots placed at real local_pos).
		var dot_r: float = clampf(dr * 0.105, 2.0, 4.6)
		var inv_hex_m: float = 1.0 / maxf(1.0, hex_world.hex_radius_m)
		for coord in hex_world.ordered_coords:
			var reg: Dictionary = hex_world.regions[coord]
			var fields: Array = reg["resource_fields"]
			if fields.is_empty():
				continue
			var center: Vector2 = centers[coord]
			for f_val in fields:
				if not (f_val is Dictionary):
					continue
				var f: Dictionary = f_val
				var lp: Vector2 = f.get("local_pos", Vector2.ZERO)
				var pos: Vector2 = center + (lp * inv_hex_m) * (dr * 0.86)
				var rtype: String = String(f.get("type", "salvage"))
				var col: Color = WorldSetupUI.RESOURCE_COLORS.get(rtype, Color.WHITE)
				draw_circle(pos, dot_r + 1.1, Color(0.05, 0.06, 0.06, 0.92))
				draw_circle(pos, dot_r, col)

		# Pass 7: Relic Bases, Victory Towns (diamonds), and Capitals (gold stars).
		for rb in hex_world.relic_bases:
			if centers.has(rb):
				_draw_relic_marker(centers[rb], dr, String(hex_world.regions[rb]["owner"]))

		for vt in hex_world.victory_towns:
			if not centers.has(vt):
				continue
			var vreg: Dictionary = hex_world.regions[vt]
			if bool(vreg["is_capital"]):
				continue
			_draw_victory_diamond(centers[vt], dr, String(vreg["owner"]))

		if centers.has(hex_world.west_capital):
			_draw_capital_star(centers[hex_world.west_capital], dr, hex_world.west_faction)
		if centers.has(hex_world.east_capital) and hex_world.east_capital != hex_world.west_capital:
			_draw_capital_star(centers[hex_world.east_capital], dr, hex_world.east_faction)

		# Pass 8: Hover selection highlight ring.
		if hovered_coord != INVALID_COORD and centers.has(hovered_coord):
			var hcenter: Vector2 = centers[hovered_coord]
			var hloop := PackedVector2Array()
			hloop.resize(7)
			for k in range(6):
				hloop[k] = hcenter + corners_edge[k]
			hloop[6] = hloop[0]
			draw_polyline(hloop, Color(0.05, 0.06, 0.05, 0.85), 4.2, true)
			draw_polyline(hloop, WorldSetupUI.COLOR_BRASS_BRIGHT, 2.4, true)

		# Pass 9: Cartographic overlays (compass rose & kilometer scale bar).
		_draw_compass_and_scale(dr)

	func _draw_graticule() -> void:
		var line_col := Color(0.14, 0.19, 0.22, 0.26)
		var step: float = 48.0
		var x: float = step
		while x < size.x:
			draw_line(Vector2(x, 0.0), Vector2(x, size.y), line_col, 1.0)
			x += step
		var y: float = step
		while y < size.y:
			draw_line(Vector2(0.0, y), Vector2(size.x, y), line_col, 1.0)
			y += step
		draw_rect(Rect2(Vector2.ZERO, size), WorldSetupUI.COLOR_BORDER, false, 1.5)

	func _terrain_color(reg: Dictionary) -> Color:
		var terrain: String = String(reg["terrain"])
		var biome: String = String(reg["biome"])
		var elev: float = float(reg["elevation"])
		var shade: float = clampf((elev - 0.35) * 0.16, -0.05, 0.08)

		if terrain == "ocean":
			var depth_t: float = clampf(elev / maxf(0.05, hex_world.water_level), 0.0, 1.0)
			return Color(0.075, 0.135, 0.215, 1.0).lerp(Color(0.125, 0.225, 0.320, 1.0), depth_t)

		var base: Color = Color(0.26, 0.34, 0.21, 1.0)
		match terrain:
			"coast":
				match biome:
					"arid":
						base = Color(0.50, 0.44, 0.31, 1.0)
					"winter":
						base = Color(0.45, 0.50, 0.53, 1.0)
					_:
						base = Color(0.35, 0.38, 0.28, 1.0)
			"plains":
				match biome:
					"arid":
						base = Color(0.46, 0.39, 0.26, 1.0)
					"winter":
						base = Color(0.50, 0.54, 0.56, 1.0)
					"alpine":
						base = Color(0.29, 0.36, 0.26, 1.0)
					_:
						base = Color(0.27, 0.35, 0.21, 1.0)
			"forest":
				match biome:
					"winter":
						base = Color(0.21, 0.31, 0.29, 1.0)
					"alpine":
						base = Color(0.16, 0.27, 0.19, 1.0)
					_:
						base = Color(0.15, 0.25, 0.16, 1.0)
			"marsh":
				base = Color(0.20, 0.30, 0.27, 1.0)
			"hills":
				match biome:
					"arid":
						base = Color(0.44, 0.35, 0.25, 1.0)
					"winter":
						base = Color(0.42, 0.46, 0.49, 1.0)
					_:
						base = Color(0.38, 0.35, 0.26, 1.0)
			"mountain":
				base = Color(0.36, 0.38, 0.40, 1.0)
			"pass":
				base = Color(0.35, 0.32, 0.28, 1.0)

		return Color(
			clampf(base.r + shade, 0.0, 1.0),
			clampf(base.g + shade, 0.0, 1.0),
			clampf(base.b + shade, 0.0, 1.0),
			1.0
		)

	func _draw_mountain_glyph(center: Vector2, dr: float, elev: float, biome: String) -> void:
		var h: float = dr * 0.44
		var w: float = dr * 0.46
		var peak := PackedVector2Array([
			center + Vector2(0.0, -h),
			center + Vector2(-w, h * 0.65),
			center + Vector2(w, h * 0.65),
		])
		draw_colored_polygon(peak, Color(0.24, 0.25, 0.27, 0.72))
		if elev >= 0.76 or biome == "winter" or biome == "alpine":
			var cap := PackedVector2Array([
				center + Vector2(0.0, -h),
				center + Vector2(-w * 0.44, -h * 0.18),
				center + Vector2(0.0, -h * 0.04),
				center + Vector2(w * 0.44, -h * 0.18),
			])
			draw_colored_polygon(cap, Color(0.82, 0.85, 0.89, 0.84))

	func _draw_pass_glyph(center: Vector2, dr: float) -> void:
		var s: float = dr * 0.36
		var ridge_col := Color(0.22, 0.21, 0.20, 0.82)
		var left_crag := PackedVector2Array([
			center + Vector2(-s * 1.15, -s * 0.6),
			center + Vector2(-s * 0.45, -s * 0.15),
			center + Vector2(-s * 1.15, s * 0.55),
		])
		var right_crag := PackedVector2Array([
			center + Vector2(s * 1.15, -s * 0.6),
			center + Vector2(s * 0.45, -s * 0.15),
			center + Vector2(s * 1.15, s * 0.55),
		])
		draw_colored_polygon(left_crag, ridge_col)
		draw_colored_polygon(right_crag, ridge_col)

	func _draw_forest_stipple(center: Vector2, dr: float, coord: Vector2i) -> void:
		var col := Color(0.09, 0.17, 0.11, 0.55)
		var r: float = clampf(dr * 0.11, 1.5, 3.6)
		var h: int = (coord.x * 73856093) ^ (coord.y * 19349663)
		var ox: float = float((h & 7) - 3) * dr * 0.04
		var oy: float = float(((h >> 3) & 7) - 3) * dr * 0.04
		draw_circle(center + Vector2(-dr * 0.24 + ox, -dr * 0.14 + oy), r, col)
		draw_circle(center + Vector2(dr * 0.22 - ox, dr * 0.16 - oy), r, col)

	func _draw_dashed_rail(a: Vector2, b: Vector2, bed_col: Color, dash_col: Color, width: float, dr: float) -> void:
		var vec: Vector2 = b - a
		var dist: float = vec.length()
		if dist < 2.0:
			return
		var dir: Vector2 = vec / dist
		var perp: Vector2 = Vector2(-dir.y, dir.x) * clampf(dr * 0.055, 1.2, 2.6)
		var p_a: Vector2 = a + perp
		var p_b: Vector2 = b + perp
		draw_line(p_a, p_b, bed_col, width + 1.1, true)
		var dash_len: float = clampf(dr * 0.18, 3.0, 7.0)
		var gap_len: float = dash_len * 0.85
		var pos_d: float = 0.0
		while pos_d < dist:
			var end_d: float = minf(dist, pos_d + dash_len)
			draw_line(p_a + dir * pos_d, p_a + dir * end_d, dash_col, maxf(1.1, width * 0.72), true)
			pos_d += dash_len + gap_len

	func _draw_relic_marker(center: Vector2, dr: float, owner_id: String) -> void:
		var r: float = clampf(dr * 0.23, 3.8, 8.5)
		var pts := PackedVector2Array()
		pts.resize(8)
		for i in range(8):
			var ang: float = deg_to_rad(22.5 + 45.0 * float(i))
			pts[i] = center + Vector2(cos(ang) * r, sin(ang) * r)
		var fill: Color = _faction_marker_color(owner_id, Color(0.75, 0.71, 0.58, 1.0))
		draw_circle(center, r + 1.6, Color(0.06, 0.07, 0.06, 0.90))
		draw_colored_polygon(pts, fill)
		var ring := PackedVector2Array(pts)
		ring.append(pts[0])
		draw_polyline(ring, Color(0.92, 0.88, 0.76, 0.92), 1.2, true)

	func _draw_victory_diamond(center: Vector2, dr: float, owner_id: String) -> void:
		var r: float = clampf(dr * 0.30, 5.0, 11.0)
		var pts := PackedVector2Array([
			center + Vector2(0.0, -r),
			center + Vector2(r * 0.88, 0.0),
			center + Vector2(0.0, r),
			center + Vector2(-r * 0.88, 0.0),
		])
		var outer := PackedVector2Array([
			center + Vector2(0.0, -(r + 2.0)),
			center + Vector2((r + 2.0) * 0.88, 0.0),
			center + Vector2(0.0, r + 2.0),
			center + Vector2(-(r + 2.0) * 0.88, 0.0),
		])
		draw_colored_polygon(outer, Color(0.05, 0.06, 0.06, 0.94))
		var fill: Color = _faction_marker_color(owner_id, Color(0.84, 0.81, 0.72, 1.0))
		draw_colored_polygon(pts, fill)
		var loop := PackedVector2Array(pts)
		loop.append(pts[0])
		draw_polyline(loop, WorldSetupUI.COLOR_BRASS_BRIGHT, 1.5, true)

	func _draw_capital_star(center: Vector2, dr: float, faction: String) -> void:
		var outer_r: float = clampf(dr * 0.44, 7.5, 16.0)
		var inner_r: float = outer_r * 0.45
		var badge_col: Color = WorldSetupUI.COLOR_WEST if faction == hex_world.west_faction else WorldSetupUI.COLOR_EAST

		draw_circle(center, outer_r + 3.2, Color(0.05, 0.06, 0.06, 0.95))
		draw_circle(center, outer_r + 1.4, badge_col)

		var star := PackedVector2Array()
		star.resize(10)
		for i in range(10):
			var ang: float = deg_to_rad(-90.0 + 36.0 * float(i))
			var rad: float = outer_r if (i & 1) == 0 else inner_r
			star[i] = center + Vector2(cos(ang) * rad, sin(ang) * rad)
		draw_colored_polygon(star, Color(0.98, 0.83, 0.30, 1.0))

		var font: Font = _font_mono if _font_mono != null else ThemeDB.fallback_font
		if font != null and dr >= 10.0:
			var is_player: bool = faction == player_side
			var tag: String = ("WEST HQ" if faction == hex_world.west_faction else "EAST HQ") + (" [YOU]" if is_player else "")
			var fsize: int = 11
			var text_size: Vector2 = font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
			var tx: float = clampf(center.x - text_size.x * 0.5, 6.0, size.x - text_size.x - 6.0)
			var ty: float = center.y + outer_r + 15.0
			if ty > size.y - 24.0:
				ty = center.y - outer_r - 6.0
			var bg_rect := Rect2(tx - 4.0, ty - fsize, text_size.x + 8.0, float(fsize) + 5.0)
			draw_rect(bg_rect, Color(0.06, 0.075, 0.075, 0.88), true)
			draw_rect(bg_rect, WorldSetupUI.COLOR_BRASS if is_player else badge_col, false, 1.0)
			draw_string(font, Vector2(tx, ty), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, WorldSetupUI.COLOR_BRASS_BRIGHT if is_player else WorldSetupUI.COLOR_TEXT)

	func _faction_marker_color(owner_id: String, neutral_col: Color) -> Color:
		if owner_id == hex_world.west_faction:
			return WorldSetupUI.COLOR_WEST
		if owner_id == hex_world.east_faction:
			return WorldSetupUI.COLOR_EAST
		return neutral_col

	func _draw_compass_and_scale(dr: float) -> void:
		var font: Font = _font_mono if _font_mono != null else ThemeDB.fallback_font
		# Compass rose (top-right).
		var cpos := Vector2(size.x - 32.0, 32.0)
		draw_circle(cpos, 17.0, Color(0.06, 0.075, 0.08, 0.82))
		draw_arc(cpos, 17.0, 0.0, TAU, 24, WorldSetupUI.COLOR_BORDER_STRONG, 1.2, true)
		var arrow_n := PackedVector2Array([
			cpos + Vector2(0.0, -13.0),
			cpos + Vector2(-4.5, 2.0),
			cpos + Vector2(0.0, -1.5),
			cpos + Vector2(4.5, 2.0),
		])
		draw_colored_polygon(arrow_n, WorldSetupUI.COLOR_BRASS_BRIGHT)
		var arrow_s := PackedVector2Array([
			cpos + Vector2(0.0, 12.0),
			cpos + Vector2(-3.5, 1.0),
			cpos + Vector2(3.5, 1.0),
		])
		draw_colored_polygon(arrow_s, WorldSetupUI.COLOR_TEXT_DIM)
		if font != null:
			draw_string(font, cpos + Vector2(-4.0, -19.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, WorldSetupUI.COLOR_BRASS)

		# Scale bar (bottom-left) based on real hex_radius_m.
		var km_per_hex: float = (HexMath.SQRT3 * hex_world.hex_radius_m) / 1000.0
		var bar_hexes: float = 2.0 if hex_world.radius >= 6 else 1.0
		var bar_px: float = maxf(28.0, dr * HexMath.SQRT3 * bar_hexes)
		var bar_km: float = km_per_hex * bar_hexes
		var origin := Vector2(14.0, size.y - 16.0)
		draw_rect(Rect2(origin.x - 6.0, origin.y - 18.0, bar_px + 72.0, 24.0), Color(0.06, 0.075, 0.08, 0.82), true)
		draw_line(origin, origin + Vector2(bar_px, 0.0), WorldSetupUI.COLOR_BRASS, 2.0)
		draw_line(origin + Vector2(0.0, -4.0), origin + Vector2(0.0, 3.0), WorldSetupUI.COLOR_BRASS, 1.5)
		draw_line(origin + Vector2(bar_px, -4.0), origin + Vector2(bar_px, 3.0), WorldSetupUI.COLOR_BRASS, 1.5)
		if font != null:
			draw_string(font, origin + Vector2(bar_px + 6.0, 3.0), "%.1f km" % bar_km, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, WorldSetupUI.COLOR_TEXT)
			var hint: String = "Scroll: Zoom (%.1fx)  ·  Drag: Pan  ·  Double-Click: Fit" % zoom_level
			var hint_w: float = font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			if size.x > bar_px + hint_w + 110.0:
				draw_string(font, Vector2(size.x - hint_w - 12.0, size.y - 12.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, WorldSetupUI.COLOR_TEXT_DIM)


var _built: bool = false
var _preview_world: HexWorld = null
var _era_entries: Array[Dictionary] = []
var _slider_dragging: bool = false
var _density_debounce: Timer = null

var _font_title: SystemFont
var _font_ui: SystemFont
var _font_mono: SystemFont

# Controls
var _campaign_name_edit: LineEdit
var _seed_spin: SpinBox
var _size_option: OptionButton
var _biome_option: OptionButton
var _biome_desc_label: Label
var _era_option: OptionButton
var _era_desc_label: Label
var _density_slider: HSlider
var _density_value_label: Label
var _doctrine_option: OptionButton
var _doctrine_desc_label: Label
var _side_option: OptionButton

var _permadeath_toggle: CheckButton
var _offline_toggle: CheckButton
var _human_layer_toggle: CheckButton
var _seasonal_toggle: CheckButton
var _medical_option: OptionButton
var _artillery_option: OptionButton

# Preview widgets
var _preview_holder: Control
var _preview_canvas: HexPreviewCanvas
var _preview_title_label: Label
var _hover_tooltip: PanelContainer
var _tooltip_vbox: VBoxContainer
var _last_tooltip_coord: Vector2i = Vector2i(999999, 999999)

# Live stats readouts
var _stat_hexes: Label
var _stat_land_sea: Label
var _stat_vts: Label
var _stat_resources: Label
var _stat_cap_dist: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ensure_built()
	_sync_eras_from_loader()
	regenerate_preview()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var ke: InputEventKey = event
		if ke.pressed and not ke.echo and ke.keycode == KEY_ESCAPE:
			back_requested.emit()
			get_viewport().set_input_as_handled()


## Returns the full campaign + procedural HexWorld configuration dictionary.
func get_current_config() -> Dictionary:
	_ensure_built()
	var size_idx: int = clampi(_size_option.selected, 0, SIZE_PRESETS.size() - 1)
	var size_preset: Dictionary = SIZE_PRESETS[size_idx]
	var biome_idx: int = clampi(_biome_option.selected, 0, BIOME_OPTIONS.size() - 1)
	var biome_id: String = String(BIOME_OPTIONS[biome_idx]["id"])
	var era_idx: int = clampi(_era_option.selected, 0, maxi(0, _era_entries.size() - 1))
	var era_id: String = String(_era_entries[era_idx]["id"]) if not _era_entries.is_empty() else "ww2_western_front"
	var doc_idx: int = clampi(_doctrine_option.selected, 0, DOCTRINE_OPTIONS.size() - 1)
	var doc_id: String = String(DOCTRINE_OPTIONS[doc_idx]["id"])
	var side_idx: int = clampi(_side_option.selected, 0, SIDE_OPTIONS.size() - 1)
	var side_id: String = String(SIDE_OPTIONS[side_idx]["id"])

	var seed_val: int = maxi(1, int(round(_seed_spin.value)))
	var cname: String = _campaign_name_edit.text.strip_edges()
	if cname.is_empty():
		cname = "Theatre %d" % seed_val

	return {
		"opening": "quiet",
		"campaign_name": cname,
		"name": cname,
		"seed": seed_val,
		"radius": int(size_preset["radius"]),
		"size_preset": String(size_preset["id"]),
		"hex_radius_m": HexWorld.DEFAULT_HEX_RADIUS_M,
		"biome_mix": biome_id,
		"era_id": era_id,
		"resource_density": snappedf(float(_density_slider.value), 0.05),
		"west_faction": "west",
		"east_faction": "east",
		"player_faction": side_id,
		"starting_side": side_id,
		"enemy_doctrine": doc_id,
		"permadeath_enabled": _permadeath_toggle.button_pressed,
		"offline_persistence": _offline_toggle.button_pressed,
		"human_layer_enabled": _human_layer_toggle.button_pressed,
		"seasonal_drift_enabled": _seasonal_toggle.button_pressed,
		"medical_realism_level": clampi(_medical_option.selected, 0, MEDICAL_OPTIONS.size() - 1),
		"artillery_difficulty": clampi(_artillery_option.selected, 0, ARTILLERY_OPTIONS.size() - 1),
	}


## Rebuilds the live HexWorld instance from current setup parameters and refreshes map & stats.
func regenerate_preview() -> void:
	_ensure_built()
	var cfg: Dictionary = get_current_config()
	_preview_world = HexWorld.new(cfg)
	var side_id: String = String(cfg["player_faction"])
	_preview_canvas.set_world(_preview_world, side_id)
	_hide_tooltip()
	_update_preview_header(cfg)
	_update_stats_bar()


## Returns the currently previewed procedural HexWorld instance.
func get_preview_world() -> HexWorld:
	_ensure_built()
	if _preview_world == null:
		regenerate_preview()
	return _preview_world


## Picks a fresh random seed and regenerates the procedural continent preview.
func randomize_seed() -> void:
	_ensure_built()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var next_seed: int = rng.randi_range(1000, 99999999)
	_seed_spin.set_value_no_signal(float(next_seed))
	regenerate_preview()


# ------------------------------------------------------------------ UI construction

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_init_fonts()
	_era_entries = []
	for entry in ERA_OPTIONS_DEFAULT:
		_era_entries.append(entry.duplicate(true))

	var root_margin := MarginContainer.new()
	root_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_margin.add_theme_constant_override("margin_left", 20)
	root_margin.add_theme_constant_override("margin_right", 20)
	root_margin.add_theme_constant_override("margin_top", 16)
	root_margin.add_theme_constant_override("margin_bottom", 16)
	add_child(root_margin)

	var outer_vbox := VBoxContainer.new()
	outer_vbox.add_theme_constant_override("separation", 12)
	root_margin.add_child(outer_vbox)

	outer_vbox.add_child(_build_top_bar())

	var body_hbox := HBoxContainer.new()
	body_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_hbox.add_theme_constant_override("separation", 14)
	outer_vbox.add_child(body_hbox)

	body_hbox.add_child(_build_left_controls_column())
	body_hbox.add_child(_build_right_preview_column())

	_density_debounce = Timer.new()
	_density_debounce.one_shot = true
	_density_debounce.wait_time = 0.10
	_density_debounce.timeout.connect(regenerate_preview)
	add_child(_density_debounce)

	_update_descriptor_labels()


func _init_fonts() -> void:
	_font_title = SystemFont.new()
	_font_title.font_names = PackedStringArray(["Bahnschrift", "Segoe UI Semibold", "Liberation Sans", "DejaVu Sans", "sans-serif"])
	_font_title.font_weight = 700

	_font_ui = SystemFont.new()
	_font_ui.font_names = PackedStringArray(["Segoe UI", "Liberation Sans", "DejaVu Sans", "sans-serif"])
	_font_ui.font_weight = 500

	_font_mono = SystemFont.new()
	_font_mono.font_names = PackedStringArray(["Consolas", "Cascadia Mono", "Liberation Mono", "DejaVu Sans Mono", "monospace"])
	_font_mono.font_weight = 600


func _build_top_bar() -> Control:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _make_panel_style(COLOR_PANEL, COLOR_BORDER, 14, 10))

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 14)
	bar.add_child(hbox)

	var back_btn: Button = _make_button("← Back [Esc]", false)
	back_btn.custom_minimum_size = Vector2(128, 36)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	hbox.add_child(back_btn)

	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 1)
	hbox.add_child(title_box)

	var title_lbl: Label = _make_label("NEW CAMPAIGN — PROCEDURAL THEATRE GENERATOR", 19, COLOR_TEXT, _font_title)
	title_box.add_child(title_lbl)

	var sub_lbl: Label = _make_label("Every continent, frontline, river, highway, and industrial corridor is generated from your parameters.", 12, COLOR_TEXT_MUTED, _font_ui)
	title_box.add_child(sub_lbl)

	var badge := Label.new()
	badge.text = "HEX CONTINENT GENERATOR"
	badge.add_theme_font_override("font", _font_mono)
	badge.add_theme_font_size_override("font_size", 11)
	badge.add_theme_color_override("font_color", COLOR_BRASS)
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(badge)

	return bar


func _build_left_controls_column() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(440, 0)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _make_panel_style(COLOR_PANEL, COLOR_BORDER, 14, 12))

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	col.add_child(scroll)

	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 8)
	scroll.add_child(form)

	# --- Section 1: World & Continent ---
	form.add_child(_make_section_header("THEATRE & CONTINENT"))

	_campaign_name_edit = LineEdit.new()
	_campaign_name_edit.text = DEFAULT_CAMPAIGN_NAME
	_campaign_name_edit.placeholder_text = "Enter campaign operation name"
	_campaign_name_edit.max_length = 48
	_style_line_edit(_campaign_name_edit)
	_campaign_name_edit.text_changed.connect(func(_t: String) -> void: _update_preview_header(get_current_config()))
	form.add_child(_make_field_row("Campaign Name", _campaign_name_edit))

	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 6)
	_seed_spin = SpinBox.new()
	_seed_spin.min_value = 1
	_seed_spin.max_value = 999999999
	_seed_spin.step = 1
	_seed_spin.rounded = true
	_seed_spin.value = DEFAULT_SEED
	_seed_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_line_edit(_seed_spin.get_line_edit())
	_seed_spin.value_changed.connect(func(_v: float) -> void: regenerate_preview())
	seed_row.add_child(_seed_spin)

	var rand_btn: Button = _make_button("Randomize", false)
	rand_btn.custom_minimum_size = Vector2(96, 30)
	rand_btn.tooltip_text = "Generate a fresh random world seed."
	rand_btn.pressed.connect(randomize_seed)
	seed_row.add_child(rand_btn)
	form.add_child(_make_field_row("World Seed", seed_row))

	_size_option = _make_option_button()
	for sp in SIZE_PRESETS:
		_size_option.add_item(String(sp["label"]))
	_size_option.selected = 1 # Campaign — 61 Hexes (R=4)
	_size_option.item_selected.connect(func(_i: int) -> void: regenerate_preview())
	form.add_child(_make_field_row("Continent Size", _size_option))

	_biome_option = _make_option_button()
	for bo in BIOME_OPTIONS:
		_biome_option.add_item(String(bo["label"]))
	_biome_option.selected = 0
	_biome_option.item_selected.connect(func(_i: int) -> void:
		_update_descriptor_labels()
		regenerate_preview()
	)
	form.add_child(_make_field_row("Biome & Climate", _biome_option))
	_biome_desc_label = _make_label("", 11, COLOR_TEXT_MUTED, _font_ui)
	form.add_child(_biome_desc_label)

	_era_option = _make_option_button()
	for eo in _era_entries:
		_era_option.add_item(String(eo["label"]))
	_era_option.selected = 0
	_era_option.item_selected.connect(func(_i: int) -> void:
		_update_descriptor_labels()
		_update_preview_header(get_current_config())
	)
	form.add_child(_make_field_row("Era Pack", _era_option))
	_era_desc_label = _make_label("", 11, COLOR_TEXT_MUTED, _font_ui)
	form.add_child(_era_desc_label)

	var density_box := VBoxContainer.new()
	density_box.add_theme_constant_override("separation", 3)
	var density_top := HBoxContainer.new()
	var density_lbl: Label = _make_label("Resource Density", 12, COLOR_TEXT, _font_ui)
	density_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	density_top.add_child(density_lbl)
	_density_value_label = _make_label("1.00x (Standard)", 12, COLOR_BRASS, _font_mono)
	_density_value_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	density_top.add_child(_density_value_label)
	density_box.add_child(density_top)

	_density_slider = HSlider.new()
	_density_slider.min_value = 0.6
	_density_slider.max_value = 1.8
	_density_slider.step = 0.05
	_density_slider.value = 1.0
	_density_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_density_slider.drag_started.connect(func() -> void: _slider_dragging = true)
	_density_slider.drag_ended.connect(func(_changed: bool) -> void:
		_slider_dragging = false
		regenerate_preview()
	)
	_density_slider.value_changed.connect(_on_density_changed)
	density_box.add_child(_density_slider)
	form.add_child(density_box)

	# --- Section 2: Command & Enemy Doctrine ---
	form.add_child(_make_divider())
	form.add_child(_make_section_header("COMMAND & ENEMY DOCTRINE"))

	_side_option = _make_option_button()
	for so in SIDE_OPTIONS:
		_side_option.add_item(String(so["label"]))
	_side_option.selected = 0
	_side_option.item_selected.connect(func(_i: int) -> void:
		if _preview_world != null:
			_preview_canvas.set_world(_preview_world, String(SIDE_OPTIONS[clampi(_side_option.selected, 0, SIDE_OPTIONS.size() - 1)]["id"]))
		_update_preview_header(get_current_config())
	)
	form.add_child(_make_field_row("Starting Side", _side_option))

	_doctrine_option = _make_option_button()
	for d_opt in DOCTRINE_OPTIONS:
		_doctrine_option.add_item(String(d_opt["label"]))
	_doctrine_option.selected = 0
	_doctrine_option.item_selected.connect(func(_i: int) -> void: _update_descriptor_labels())
	form.add_child(_make_field_row("Enemy Commander", _doctrine_option))
	_doctrine_desc_label = _make_label("", 11, COLOR_TEXT_MUTED, _font_ui)
	form.add_child(_doctrine_desc_label)

	# --- Section 3: Campaign Realism Toggles (D5 ship-off defaults) ---
	form.add_child(_make_divider())
	form.add_child(_make_section_header("CAMPAIGN REALISM"))

	_medical_option = _make_option_button()
	for m_label in MEDICAL_OPTIONS:
		_medical_option.add_item(m_label)
	_medical_option.selected = 1 # Field Trauma
	form.add_child(_make_field_row("Medical Realism", _medical_option))

	_artillery_option = _make_option_button()
	for a_label in ARTILLERY_OPTIONS:
		_artillery_option.add_item(a_label)
	_artillery_option.selected = 1 # Semi-Diegetic
	form.add_child(_make_field_row("Artillery Realism", _artillery_option))

	_permadeath_toggle = _make_toggle("Permadeath (Commander-Bound)", false, "D5: Die in the field and that soldier is gone; die as Commander and the campaign ends.")
	form.add_child(_permadeath_toggle)

	_offline_toggle = _make_toggle("Offline Persistence (Safe-Cap Catch-Up)", false, "D5: Time away between sessions resolves with defensive safe-caps up to 48 hours.")
	form.add_child(_offline_toggle)

	_human_layer_toggle = _make_toggle("Human Layer (Letters, Roster, Fatigue)", true, "Tracks named soldiers, hometowns, fatigue, letters home, and the casualty ledger.")
	form.add_child(_human_layer_toggle)

	_seasonal_toggle = _make_toggle("Seasonal Drift", false, "D5: Long campaigns transition gradually across autumn, winter, spring, and summer.")
	form.add_child(_seasonal_toggle)

	# --- Pinned Action Footer ---
	col.add_child(_make_divider())

	var footer_btns := VBoxContainer.new()
	footer_btns.add_theme_constant_override("separation", 8)
	col.add_child(footer_btns)

	var gen_btn: Button = _make_button("Generate Preview", false)
	gen_btn.custom_minimum_size = Vector2(0, 34)
	gen_btn.pressed.connect(regenerate_preview)
	footer_btns.add_child(gen_btn)

	var deploy_btn: Button = _make_button("DEPLOY TO THEATRE (LAUNCH CAMPAIGN)", true)
	deploy_btn.custom_minimum_size = Vector2(0, 44)
	deploy_btn.pressed.connect(func() -> void: launch_requested.emit(get_current_config()))
	footer_btns.add_child(deploy_btn)

	return panel


func _build_right_preview_column() -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _make_panel_style(COLOR_PANEL, COLOR_BORDER, 14, 12))

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)

	# Header strip above map preview
	var top_strip := HBoxContainer.new()
	top_strip.add_theme_constant_override("separation", 8)
	col.add_child(top_strip)

	_preview_title_label = _make_label("LIVE CONTINENT PREVIEW", 14, COLOR_BRASS, _font_title)
	_preview_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_strip.add_child(_preview_title_label)

	var fit_btn: Button = _make_button("Reset View", false)
	fit_btn.custom_minimum_size = Vector2(96, 26)
	fit_btn.pressed.connect(func() -> void: _preview_canvas.reset_view())
	top_strip.add_child(fit_btn)

	# Legend ribbon
	col.add_child(_build_legend_ribbon())

	# Map preview canvas + floating tooltip overlay
	_preview_holder = Control.new()
	_preview_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview_holder.clip_contents = true
	col.add_child(_preview_holder)

	_preview_canvas = HexPreviewCanvas.new()
	_preview_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_preview_canvas.set_fonts(_font_ui, _font_mono)
	_preview_canvas.hex_hovered.connect(_on_hex_hovered)
	_preview_canvas.hover_cleared.connect(_hide_tooltip)
	_preview_holder.add_child(_preview_canvas)

	_hover_tooltip = PanelContainer.new()
	_hover_tooltip.visible = false
	_hover_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_tooltip.z_index = 10
	_hover_tooltip.custom_minimum_size = Vector2(236, 0)
	var tt_style: StyleBoxFlat = _make_panel_style(Color(0.068, 0.080, 0.076, 0.96), COLOR_BRASS, 10, 8)
	tt_style.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	tt_style.shadow_size = 8
	tt_style.shadow_offset = Vector2(2, 4)
	_hover_tooltip.add_theme_stylebox_override("panel", tt_style)
	_preview_holder.add_child(_hover_tooltip)

	_tooltip_vbox = VBoxContainer.new()
	_tooltip_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip_vbox.add_theme_constant_override("separation", 3)
	_hover_tooltip.add_child(_tooltip_vbox)

	# Live Stats Bar below preview
	col.add_child(_build_stats_bar())

	return panel


func _build_legend_ribbon() -> Control:
	var wrap := HFlowContainer.new()
	wrap.add_theme_constant_override("h_separation", 12)
	wrap.add_theme_constant_override("v_separation", 4)

	wrap.add_child(_make_legend_chip(Color(0.98, 0.83, 0.30, 1.0), "★ Capital"))
	wrap.add_child(_make_legend_chip(COLOR_BRASS_BRIGHT, "◆ Victory Town"))
	wrap.add_child(_make_legend_chip(Color(0.75, 0.71, 0.58, 1.0), "⬡ Relic Base"))
	wrap.add_child(_make_legend_chip(Color(0.24, 0.60, 0.90, 1.0), "━ River"))
	wrap.add_child(_make_legend_chip(Color(0.79, 0.72, 0.56, 1.0), "━ Highway"))
	wrap.add_child(_make_legend_chip(Color(0.93, 0.89, 0.78, 1.0), "┄ Rail"))
	for res_key in HexWorld.RESOURCE_TYPES:
		wrap.add_child(_make_legend_chip(RESOURCE_COLORS[res_key], "● %s" % RESOURCE_LABELS[res_key]))
	return wrap


func _make_legend_chip(col: Color, text: String) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 4)
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_override("font", _font_mono)
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", col)
	hb.add_child(lbl)
	return hb


func _build_stats_bar() -> Control:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _make_panel_style(COLOR_CARD, COLOR_BORDER, 10, 8))

	var grid := HBoxContainer.new()
	grid.add_theme_constant_override("separation", 10)
	bar.add_child(grid)

	_stat_hexes = _add_stat_cell(grid, "TOTAL HEXES", "—")
	_stat_land_sea = _add_stat_cell(grid, "LAND / SEA", "—")
	_stat_vts = _add_stat_cell(grid, "VICTORY TOWNS", "—")
	_stat_resources = _add_stat_cell(grid, "RESOURCE FIELDS", "—")
	_stat_cap_dist = _add_stat_cell(grid, "CAPITALS DIST", "—")

	return bar


func _add_stat_cell(parent: HBoxContainer, heading: String, initial_val: String) -> Label:
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 2)
	parent.add_child(vbox)

	var h := Label.new()
	h.text = heading
	h.add_theme_font_override("font", _font_mono)
	h.add_theme_font_size_override("font_size", 10)
	h.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	vbox.add_child(h)

	var v := Label.new()
	v.text = initial_val
	v.add_theme_font_override("font", _font_mono)
	v.add_theme_font_size_override("font_size", 13)
	v.add_theme_color_override("font_color", COLOR_TEXT)
	vbox.add_child(v)
	return v


# ------------------------------------------------------------------ state sync & tooltips

func _sync_eras_from_loader() -> void:
	var el: Node = get_node_or_null("/root/EraLoader")
	if el == null or not el.has_method("choices"):
		return
	var raw_choices: Variant = el.call("choices")
	if not (raw_choices is Array) or (raw_choices as Array).is_empty():
		return

	var prev_id: String = ""
	if _era_option.selected >= 0 and _era_option.selected < _era_entries.size():
		prev_id = String(_era_entries[_era_option.selected]["id"])

	var loaded: Array[Dictionary] = []
	for item in (raw_choices as Array):
		if item is Array and (item as Array).size() >= 3:
			var arr: Array = item
			loaded.append({
				"id": String(arr[0]),
				"label": String(arr[1]),
				"desc": String(arr[2]),
			})
	if loaded.is_empty():
		return

	_era_entries = loaded
	_era_option.clear()
	var pick_idx: int = 0
	for i in range(_era_entries.size()):
		_era_option.add_item(String(_era_entries[i]["label"]))
		if String(_era_entries[i]["id"]) == prev_id:
			pick_idx = i
	_era_option.selected = pick_idx
	_update_descriptor_labels()


func _on_density_changed(val: float) -> void:
	var label_tier: String = "Standard"
	if val < 0.80:
		label_tier = "Scarce"
	elif val < 0.95:
		label_tier = "Lean"
	elif val > 1.45:
		label_tier = "Rich"
	elif val > 1.15:
		label_tier = "Abundant"
	_density_value_label.text = "%.2fx (%s)" % [val, label_tier]

	if _slider_dragging and is_inside_tree() and _density_debounce != null:
		_density_debounce.start()
	else:
		regenerate_preview()


func _update_descriptor_labels() -> void:
	var b_idx: int = clampi(_biome_option.selected, 0, BIOME_OPTIONS.size() - 1)
	_biome_desc_label.text = String(BIOME_OPTIONS[b_idx]["desc"])

	if not _era_entries.is_empty():
		var e_idx: int = clampi(_era_option.selected, 0, _era_entries.size() - 1)
		_era_desc_label.text = String(_era_entries[e_idx]["desc"])

	var d_idx: int = clampi(_doctrine_option.selected, 0, DOCTRINE_OPTIONS.size() - 1)
	_doctrine_desc_label.text = String(DOCTRINE_OPTIONS[d_idx]["desc"])


func _update_preview_header(cfg: Dictionary) -> void:
	var cname: String = String(cfg["campaign_name"])
	var seed_val: int = int(cfg["seed"])
	var side_label: String = "Western Coalition" if String(cfg["player_faction"]) == "west" else "Eastern Bloc"
	_preview_title_label.text = "%s  ·  Seed %d  ·  %s" % [cname.to_upper(), seed_val, side_label]


func _update_stats_bar() -> void:
	if _preview_world == null:
		return
	var total: int = _preview_world.ordered_coords.size()
	var land: int = 0
	var sea: int = 0
	var total_fields: int = 0
	var counts: Dictionary = {}
	for rt in HexWorld.RESOURCE_TYPES:
		counts[rt] = 0

	for coord in _preview_world.ordered_coords:
		var reg: Dictionary = _preview_world.regions[coord]
		if bool(reg["is_water"]):
			sea += 1
		else:
			land += 1
		var fields: Array = reg["resource_fields"]
		total_fields += fields.size()
		for f_val in fields:
			if f_val is Dictionary:
				var rtype: String = String((f_val as Dictionary).get("type", ""))
				if counts.has(rtype):
					counts[rtype] = int(counts[rtype]) + 1

	var land_pct: int = roundi(100.0 * float(land) / float(maxi(1, total)))
	var sea_pct: int = 100 - land_pct
	var vstat: Dictionary = _preview_world.victory_status()
	var vt_total: int = int(vstat.get("total_victory_towns", _preview_world.victory_towns.size()))
	var vt_req: int = int(vstat.get("victory_towns_required", 1))

	var cap_steps: int = HexMath.distance(_preview_world.west_capital, _preview_world.east_capital)
	var w_pos: Vector2 = HexMath.to_world_2d(_preview_world.west_capital, _preview_world.hex_radius_m)
	var e_pos: Vector2 = HexMath.to_world_2d(_preview_world.east_capital, _preview_world.hex_radius_m)
	var cap_km: float = w_pos.distance_to(e_pos) / 1000.0

	_stat_hexes.text = "%d (R=%d)" % [total, _preview_world.radius]
	_stat_land_sea.text = "%d%% / %d%%" % [land_pct, sea_pct]
	_stat_land_sea.tooltip_text = "%d land hexes, %d sea hexes" % [land, sea]
	_stat_vts.text = "%d (Win: %d)" % [vt_total, vt_req]
	_stat_resources.text = "%d Fields" % total_fields
	var parts: PackedStringArray = []
	for rt in HexWorld.RESOURCE_TYPES:
		parts.append("%s: %d" % [RESOURCE_LABELS[rt], int(counts[rt])])
	_stat_resources.tooltip_text = ", ".join(parts)
	_stat_cap_dist.text = "%d Hex · %.1f km" % [cap_steps, cap_km]


func _on_hex_hovered(coord: Vector2i, region: Dictionary, cursor_pos: Vector2) -> void:
	if region.is_empty():
		_hide_tooltip()
		return
	if coord != _last_tooltip_coord:
		_last_tooltip_coord = coord
		_rebuild_tooltip(coord, region)
	_hover_tooltip.visible = true
	_position_tooltip(cursor_pos)


func _hide_tooltip() -> void:
	_last_tooltip_coord = Vector2i(999999, 999999)
	if _hover_tooltip != null:
		_hover_tooltip.visible = false


func _rebuild_tooltip(coord: Vector2i, reg: Dictionary) -> void:
	for child in _tooltip_vbox.get_children():
		_tooltip_vbox.remove_child(child)
		child.queue_free()

	var reg_name: String = String(reg.get("name", "Sector"))
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_lbl: Label = _make_label(reg_name, 14, COLOR_BRASS_BRIGHT, _font_title)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(name_lbl)
	var coord_lbl: Label = _make_label("(%d, %d)" % [coord.x, coord.y], 11, COLOR_TEXT_DIM, _font_mono)
	header.add_child(coord_lbl)
	_tooltip_vbox.add_child(header)

	# Strategic tags
	var tags: PackedStringArray = []
	if bool(reg.get("is_capital", false)):
		tags.append("CAPITAL")
	elif bool(reg.get("is_victory_town", false)):
		tags.append("VICTORY TOWN")
	if bool(reg.get("is_relic_base", false)):
		tags.append("RELIC BASE")
	if bool(reg.get("is_frontline", false)):
		tags.append("FRONTLINE")
	if bool(reg.get("is_coastal", false)):
		tags.append("COASTAL")
	if not tags.is_empty():
		var tag_lbl: Label = _make_label(" · ".join(tags), 10, COLOR_BRASS, _font_mono)
		_tooltip_vbox.add_child(tag_lbl)

	_tooltip_vbox.add_child(_make_divider())

	var terrain_id: String = String(reg.get("terrain", "plains"))
	var terrain_str: String = String(TERRAIN_LABELS.get(terrain_id, terrain_id.capitalize()))
	var elev_m: int = roundi(float(reg.get("elevation_m", 0.0)))
	var biome_id: String = String(reg.get("biome", "temperate"))
	var biome_str: String = String(BIOME_LABELS.get(biome_id, biome_id.capitalize()))

	var owner_id: String = String(reg.get("owner", "neutral"))
	var owner_str: String = "Neutral"
	var owner_col: Color = COLOR_NEUTRAL
	if bool(reg.get("is_water", false)):
		owner_str = "Open Waters"
		owner_col = Color(0.50, 0.72, 0.88, 1.0)
	elif _preview_world != null and owner_id == _preview_world.west_faction:
		owner_str = "Western Coalition"
		owner_col = COLOR_WEST
	elif _preview_world != null and owner_id == _preview_world.east_faction:
		owner_str = "Eastern Bloc"
		owner_col = COLOR_EAST
	elif bool(reg.get("is_contested", false)):
		owner_str = "Neutral (Contested)"

	_add_tooltip_kv("Terrain", "%s (%+d m)" % [terrain_str, elev_m], COLOR_TEXT)
	_add_tooltip_kv("Biome", biome_str, COLOR_TEXT)
	_add_tooltip_kv("Owner", owner_str, owner_col)

	# Resources
	var rcounts: Dictionary = {}
	for f_val in (reg.get("resource_fields", []) as Array):
		if f_val is Dictionary:
			var rtype: String = String((f_val as Dictionary).get("type", ""))
			rcounts[rtype] = int(rcounts.get(rtype, 0)) + 1
	var rparts: PackedStringArray = []
	for rt in HexWorld.RESOURCE_TYPES:
		var c: int = int(rcounts.get(rt, 0))
		if c > 0:
			rparts.append("%s ×%d" % [RESOURCE_LABELS[rt], c] if c > 1 else String(RESOURCE_LABELS[rt]))
	_add_tooltip_kv("Resources", ", ".join(rparts) if not rparts.is_empty() else "None", COLOR_TEXT if not rparts.is_empty() else COLOR_TEXT_DIM)

	# Industry
	var ind_parts: PackedStringArray = []
	for bld in (reg.get("industry", []) as Array):
		var key: String = String(bld)
		ind_parts.append(String(INDUSTRY_LABELS.get(key, key.capitalize())))
	_add_tooltip_kv("Industry", ", ".join(ind_parts) if not ind_parts.is_empty() else "None", COLOR_TEXT if not ind_parts.is_empty() else COLOR_TEXT_DIM)

	_hover_tooltip.reset_size()


func _add_tooltip_kv(key_text: String, val_text: String, val_color: Color) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	var k := Label.new()
	k.text = "%s:" % key_text
	k.custom_minimum_size = Vector2(72, 0)
	k.mouse_filter = Control.MOUSE_FILTER_IGNORE
	k.add_theme_font_override("font", _font_mono)
	k.add_theme_font_size_override("font_size", 11)
	k.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
	row.add_child(k)

	var v := Label.new()
	v.text = val_text
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_font_override("font", _font_ui)
	v.add_theme_font_size_override("font_size", 11)
	v.add_theme_color_override("font_color", val_color)
	row.add_child(v)
	_tooltip_vbox.add_child(row)


func _position_tooltip(cursor_pos: Vector2) -> void:
	var holder_size: Vector2 = _preview_holder.size
	var tt_size: Vector2 = _hover_tooltip.get_combined_minimum_size()
	var margin: float = 14.0
	var px: float = cursor_pos.x + margin
	var py: float = cursor_pos.y + margin
	if px + tt_size.x > holder_size.x - 8.0:
		px = maxf(8.0, cursor_pos.x - tt_size.x - margin)
	if py + tt_size.y > holder_size.y - 8.0:
		py = maxf(8.0, cursor_pos.y - tt_size.y - margin)
	_hover_tooltip.position = Vector2(px, py)


# ------------------------------------------------------------------ styling helpers

func _make_panel_style(bg: Color, border: Color, pad_h: int, pad_v: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(3)
	s.content_margin_left = float(pad_h)
	s.content_margin_right = float(pad_h)
	s.content_margin_top = float(pad_v)
	s.content_margin_bottom = float(pad_v)
	return s


func _make_section_header(title: String) -> Label:
	var l := Label.new()
	l.text = title
	l.add_theme_font_override("font", _font_mono)
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", COLOR_BRASS)
	return l


func _make_label(text: String, font_size: int, col: Color, font: Font) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _make_divider() -> HSeparator:
	var sep := HSeparator.new()
	var line := StyleBoxLine.new()
	line.color = COLOR_BORDER
	line.thickness = 1
	sep.add_theme_stylebox_override("separator", line)
	return sep


func _make_field_row(label_text: String, control: Control) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_override("font", _font_ui)
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", COLOR_TEXT)
	box.add_child(lbl)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(control)
	return box


func _style_line_edit(le: LineEdit) -> void:
	var normal: StyleBoxFlat = _make_panel_style(Color(0.068, 0.080, 0.075, 1.0), COLOR_BORDER, 8, 5)
	var focus: StyleBoxFlat = _make_panel_style(Color(0.080, 0.095, 0.088, 1.0), COLOR_BRASS, 8, 5)
	le.add_theme_stylebox_override("normal", normal)
	le.add_theme_stylebox_override("focus", focus)
	le.add_theme_font_override("font", _font_ui)
	le.add_theme_font_size_override("font_size", 13)
	le.add_theme_color_override("font_color", COLOR_TEXT)
	le.add_theme_color_override("font_placeholder_color", COLOR_TEXT_DIM)


func _make_option_button() -> OptionButton:
	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(0, 30)
	ob.focus_mode = Control.FOCUS_ALL
	var normal: StyleBoxFlat = _make_panel_style(Color(0.075, 0.088, 0.082, 1.0), COLOR_BORDER, 8, 5)
	var hover: StyleBoxFlat = _make_panel_style(COLOR_OLIVE_HOVER, COLOR_BRASS, 8, 5)
	var pressed: StyleBoxFlat = _make_panel_style(Color(0.14, 0.17, 0.14, 1.0), COLOR_BRASS_BRIGHT, 8, 5)
	ob.add_theme_stylebox_override("normal", normal)
	ob.add_theme_stylebox_override("hover", hover)
	ob.add_theme_stylebox_override("pressed", pressed)
	ob.add_theme_stylebox_override("focus", hover)
	ob.add_theme_font_override("font", _font_ui)
	ob.add_theme_font_size_override("font_size", 13)
	ob.add_theme_color_override("font_color", COLOR_TEXT)
	ob.add_theme_color_override("font_hover_color", COLOR_BRASS_BRIGHT)
	return ob


func _make_toggle(label_text: String, default_on: bool, tip: String) -> CheckButton:
	var cb := CheckButton.new()
	cb.text = label_text
	cb.button_pressed = default_on
	cb.tooltip_text = tip
	cb.focus_mode = Control.FOCUS_ALL
	cb.add_theme_font_override("font", _font_ui)
	cb.add_theme_font_size_override("font_size", 12)
	cb.add_theme_color_override("font_color", COLOR_TEXT)
	cb.add_theme_color_override("font_hover_color", COLOR_BRASS_BRIGHT)
	cb.add_theme_color_override("font_pressed_color", COLOR_BRASS_BRIGHT)
	var flat: StyleBoxFlat = _make_panel_style(Color(0.08, 0.095, 0.088, 0.72), COLOR_BORDER, 8, 4)
	var hov: StyleBoxFlat = _make_panel_style(COLOR_OLIVE_HOVER, COLOR_BRASS_DARK, 8, 4)
	cb.add_theme_stylebox_override("normal", flat)
	cb.add_theme_stylebox_override("hover", hov)
	cb.add_theme_stylebox_override("pressed", flat)
	cb.add_theme_stylebox_override("hover_pressed", hov)
	cb.add_theme_stylebox_override("focus", hov)
	return cb


func _make_button(label_text: String, primary: bool) -> Button:
	var b := Button.new()
	b.text = label_text
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_override("font", _font_title if primary else _font_ui)
	b.add_theme_font_size_override("font_size", 14 if primary else 13)
	if primary:
		var normal: StyleBoxFlat = _make_panel_style(COLOR_BRASS, COLOR_BRASS_BRIGHT, 14, 8)
		var hover: StyleBoxFlat = _make_panel_style(COLOR_BRASS_BRIGHT, Color(1.0, 0.90, 0.56, 1.0), 14, 8)
		var pressed: StyleBoxFlat = _make_panel_style(Color(0.68, 0.55, 0.24, 1.0), COLOR_BRASS, 14, 8)
		b.add_theme_stylebox_override("normal", normal)
		b.add_theme_stylebox_override("hover", hover)
		b.add_theme_stylebox_override("pressed", pressed)
		b.add_theme_stylebox_override("focus", hover)
		b.add_theme_color_override("font_color", Color(0.07, 0.07, 0.06, 1.0))
		b.add_theme_color_override("font_hover_color", Color(0.05, 0.05, 0.04, 1.0))
		b.add_theme_color_override("font_pressed_color", Color(0.05, 0.05, 0.04, 1.0))
	else:
		var normal: StyleBoxFlat = _make_panel_style(COLOR_CARD, COLOR_BORDER_STRONG, 12, 6)
		var hover: StyleBoxFlat = _make_panel_style(COLOR_OLIVE_HOVER, COLOR_BRASS, 12, 6)
		var pressed: StyleBoxFlat = _make_panel_style(Color(0.14, 0.17, 0.14, 1.0), COLOR_BRASS_BRIGHT, 12, 6)
		b.add_theme_stylebox_override("normal", normal)
		b.add_theme_stylebox_override("hover", hover)
		b.add_theme_stylebox_override("pressed", pressed)
		b.add_theme_stylebox_override("focus", hover)
		b.add_theme_color_override("font_color", COLOR_TEXT)
		b.add_theme_color_override("font_hover_color", COLOR_BRASS_BRIGHT)
		b.add_theme_color_override("font_pressed_color", COLOR_BRASS_BRIGHT)
	return b
