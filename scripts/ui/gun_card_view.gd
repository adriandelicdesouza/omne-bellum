class_name GunCardView
extends PanelContainer
## The card pinned up at the howitzer (D16, D17). It changes with the artillery difficulty step:
## assisted lists targets to lay on, semi-diegetic gives bearing and range, manual gives the sights in
## mils with a firing table, and full simulation adds wind, height and a help card. The plotting board
## underneath shows where the last shells fell, once an observer has reported them (D12).

const FIRST_GUN: String = "gun_105mm_1"
const BOARD_M: float = 120.0 # metres from the middle of the plotting board to its edge
const TABLE_RANGES: Array = [300, 400, 500, 600, 700, 800]

var _text: Label
var _board: Control
var _plan: FirePlanView
var _help: PanelContainer
var _refresh_in: float = 0.0

func _ready() -> void:
	anchor_left = 0.70
	anchor_right = 0.985
	anchor_top = 0.96
	anchor_bottom = 0.96
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_theme_stylebox_override("panel", PaperKit.sheet())
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	_text = PaperKit.label("", 14)
	box.add_child(_text)
	_board = Control.new()
	_board.custom_minimum_size = Vector2(0.0, 132.0)
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board.draw.connect(_draw_board)
	box.add_child(_board)
	visible = false

## The fire-plan map and the help card lie beside this one, so they are given to the same parent.
func attach_sheets(parent: Node) -> void:
	_plan = FirePlanView.new()
	_plan.target_chosen.connect(func(at: Vector2) -> void:
		SectorSim.set_gun_target(at, gun_id())
		close_sheets())
	parent.add_child(_plan)
	_help = PanelContainer.new()
	_help.anchor_left = 0.015
	_help.anchor_right = 0.36
	_help.anchor_top = 0.05
	_help.anchor_bottom = 0.05
	_help.add_theme_stylebox_override("panel", PaperKit.sheet())
	_help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help.visible = false
	_help.add_child(PaperKit.label(HELP, 13))
	parent.add_child(_help)

const HELP: String = """Quick help: laying the gun by hand

6,400 mils make a full circle. North is 0, east is 1,600.

1. Read the range to the target and take the elevation from the table for your charge.
2. Height: 1 m higher at 1,000 m is about 1 mil. Add mils if the target is above the gun: height divided by range in km.
3. Turn the sight to the target's bearing in mils.
4. Fire one shell and wait for the observer.
5. "Add 50" means it fell 50 m short. Find how many mils 50 m is in the table.
6. "Right 20" at 600 m: 20 / 0.6 = 33 mils to the right.
7. Overshoot, undershoot, then halve the difference. That is bracketing.

A shell that flies too flat hits the ridge at 300 m. Use a lower charge.
Wind moves a slow shell more than a fast one, but over a few hundred metres it is a matter of a metre or two.

[T] Put this away"""

func plan_open() -> bool:
	return _plan != null and _plan.visible

func close_sheets() -> void:
	if _plan != null:
		_plan.visible = false
	if _help != null:
		_help.visible = false

func toggle_plan() -> void:
	if GameState.artillery_difficulty == 0:
		_plan.visible = not _plan.visible

func toggle_help() -> void:
	if GameState.artillery_difficulty >= 2:
		_help.visible = not _help.visible

## Number keys: targets on the assisted step, charges on the others. Returns what the crew says.
func press_number(slot: int) -> String:
	if GameState.artillery_difficulty == 0:
		var sols := SectorSim.get_reported_fire_solutions(gun_id())
		return SectorSim.set_gun_target(sols[slot - 1]["pos"], gun_id()) if slot <= mini(6, sols.size()) else ""
	return SectorSim.set_gun_charge(slot, gun_id()) if slot <= Ballistics.CHARGE_MPS.size() else ""

func tick(delta: float, shown: bool) -> void:
	visible = shown
	if not shown:
		close_sheets()
		return
	_refresh_in -= delta
	if _refresh_in <= 0.0:
		_refresh_in = 0.1
		_text.text = KeyBindings.shown(_card(SectorSim.get_entity(gun_id())))
		_board.queue_redraw()

func _card(gun: Dictionary) -> String:
	var level := GameState.artillery_difficulty
	var charge := int(gun["charge"])
	var lines: PackedStringArray = ["Breech %s   Shells %d" % ["loaded" if bool(gun["breech_loaded"]) else "empty", GameState.artillery_shell_crates]]
	if level >= 2:
		lines.append("Sight %04.0f mils   Elevation %.0f mils" % [float(gun["azimuth_deg"]) * Ballistics.MILS_PER_DEG, float(gun["elevation_mil"])])
	else:
		lines.append("Bearing %03.0f°   Range %.0f m%s" % [float(gun["azimuth_deg"]), float(gun["range_m"]), "   laying…" if SectorSim.gun_is_laying(gun_id()) else ""])
	if level >= 1:
		lines.append("Charge %d of 7  [1-7]" % charge)
	if level >= 3:
		var w := WeatherModel.wind(GameState.sim_seconds)
		lines.append("Wind from %04.0f mils, %.0f m/s" % [fposmod(rad_to_deg(atan2(-w.x, w.y)), 360.0) * Ballistics.MILS_PER_DEG, w.length()])
	lines.append("")
	# Targets come only from delivered reports (D12)
	var sols := SectorSim.get_reported_fire_solutions(gun_id())
	if sols.is_empty():
		lines.append("No targets reported.")
	for i in range(mini(6 if level == 0 else 4, sols.size())):
		var s := sols[i]
		var seen := String(s["reported_clock"]).get_slice("  ", 1)
		match level:
			0: lines.append("%d  %s, %.0f m  (%s)" % [i + 1, SectorLayout.grid_ref(s["pos"]), s["range_m"], seen])
			1: lines.append("%03.0f° / %.0f m  (%s)" % [s["azimuth_deg"], s["range_m"], seen])
			2: lines.append("%04.0f mils / %.0f m  (%s)" % [float(s["azimuth_deg"]) * Ballistics.MILS_PER_DEG, s["range_m"], seen])
			_: lines.append("%04.0f mils / %.0f m, height %+.0f m  (%s)" % [float(s["azimuth_deg"]) * Ballistics.MILS_PER_DEG, s["range_m"], s["height_m"], seen])
	if level == 0:
		lines.append("[Tab] Pick on the map")
	if level >= 2:
		lines.append("")
		lines.append("Range     Mils   Flight")
		for row in Ballistics.firing_table(charge, TABLE_RANGES):
			lines.append("%.0f m    %5.1f   %.1f s" % row)
		lines.append("[T] Quick help")
	lines.append("")
	if level >= 2:
		lines.append("[A/D] Sight  [W/S] Elevation  [Shift] Finely")
	elif level == 1:
		lines.append("[A/D] Traverse  [W/S] Range")
	lines.append("[R] Load  [Space] Fire  [H] Leave")
	return "\n".join(lines)

## Target in the middle, the gun below it: a cross above the middle fell long, below fell short.
func _draw_board() -> void:
	var c := _board.size * 0.5
	var px := (_board.size.y * 0.5 - 6.0) / BOARD_M
	for r in [40.0, 80.0, 120.0]:
		_board.draw_arc(c, r * px, 0.0, TAU, 40, Color(PaperKit.INK, 0.28), 1.0, true)
	_board.draw_line(c - Vector2(0, BOARD_M * px), c + Vector2(0, BOARD_M * px), Color(PaperKit.INK, 0.2), 1.0)
	_board.draw_line(c - Vector2(BOARD_M * px, 0), c + Vector2(BOARD_M * px, 0), Color(PaperKit.INK, 0.2), 1.0)
	_board.draw_circle(c, 2.5, PaperKit.RED)
	var font := PaperKit.typewriter()
	_board.draw_string(font, Vector2(0, 12), "Fall of shot", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, PaperKit.FADED)
	_board.draw_string(font, Vector2(0, _board.size.y - 4), "rings 40 m", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, PaperKit.FADED)
	var shots := SectorSim.fall_of_shot
	for i in range(shots.size()):
		var miss: Vector2 = Vector2(shots[i]["right"], -float(shots[i]["long"])).limit_length(BOARD_M)
		var p := c + miss * px
		var ink := Color(PaperKit.BLUE, 1.0 if i == shots.size() - 1 else 0.45)
		_board.draw_line(p - Vector2(4, 4), p + Vector2(4, 4), ink, 2.0, true)
		_board.draw_line(p - Vector2(4, -4), p + Vector2(4, -4), ink, 2.0, true)
		_board.draw_string(font, p + Vector2(6, 4), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, ink)

## The gun he is standing at.
static func gun_id() -> String:
	return SectorSim.possessed_entity_id if SectorSim.get_entity(SectorSim.possessed_entity_id).get("kind", "") == "artillery" else FIRST_GUN
