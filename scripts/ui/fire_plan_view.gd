class_name FirePlanView
extends PanelContainer
## Fire-plan map at the gun for the assisted artillery step (D17): click a place and the crew lays the
## gun on it. It shows the same reported sightings as the Map Table, never true positions (D12).

signal target_chosen(at: Vector2)

var _map: Control

func _ready() -> void:
	anchor_left = 0.03
	anchor_right = 0.66
	anchor_top = 0.14
	anchor_bottom = 0.14
	add_theme_stylebox_override("panel", PaperKit.sheet(PaperKit.PAPER, 10))
	visible = false
	var box := VBoxContainer.new()
	add_child(box)
	box.add_child(PaperKit.heading("Fire plan", 17))
	_map = Control.new()
	_map.clip_contents = true
	_map.mouse_default_cursor_shape = Control.CURSOR_CROSS
	_map.draw.connect(_draw_plan)
	_map.gui_input.connect(_on_input)
	box.add_child(_map)
	box.add_child(PaperKit.label("Click a target. Red marks are reported enemies. [Tab] close", 12, PaperKit.FADED))
	visibility_changed.connect(func() -> void: Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if visible else Input.mouse_mode)

func _process(_delta: float) -> void:
	if visible:
		_map.custom_minimum_size.y = _map.size.x * _shown().size.y / _shown().size.x
		_map.queue_redraw()

## The part of the sheet the gun can reach. The sheet of an older sector is no larger than that.
static func _shown() -> Rect2:
	return MapSheet.AREA if SectorLayout.WORLD == null else Rect2(-250.0, -434.5, 1580.0, 869.0)

func _px(p: Vector2) -> Vector2:
	return (p - _shown().position) / _shown().size * _map.size

func _on_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		target_chosen.emit(_shown().position + event.position / _map.size * _shown().size)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _draw_plan() -> void:
	var part := Rect2(MapSheet.to_uv(_shown().position) * Vector2(MapSheet.PIXELS), _shown().size / MapSheet.AREA.size * Vector2(MapSheet.PIXELS))
	_map.draw_texture_rect_region(MapSheet.texture(), Rect2(Vector2.ZERO, _map.size), part)
	var gun := SectorSim.get_entity(GunCardView.gun_id())
	var at := Vector2(gun["pos"].x, gun["pos"].z)
	var scale := _map.size.x / _shown().size.x
	_map.draw_arc(_px(at), SectorSim.GUN_MAX_RANGE_M * scale, -0.9, 0.9, 40, Color(PaperKit.BLUE, 0.5), 1.5, true)
	_map.draw_line(_px(at), _px(at + Vector2.from_angle(deg_to_rad(float(gun["azimuth_deg"]) - 90.0)) * float(gun["range_m"])), PaperKit.BLUE, 1.5, true)
	for rep in SectorSim.perceived_contacts.values():
		var p := _px(Vector2(rep["reported_pos"].x, rep["reported_pos"].z))
		_map.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -6), p + Vector2(6, 0), p + Vector2(0, 6), p + Vector2(-6, 0)]), Color(PaperKit.RED, 0.8))
	for squad in SectorSim.squads.values():
		var rep: Dictionary = SectorSim.squad_reports.get(squad["id"], {})
		if squad["faction"] == "friendly" and Formations.is_line(squad) and not rep.is_empty():
			_map.draw_rect(Rect2(_px(rep["pos"]) - Vector2(8, 5), Vector2(16, 10)), PaperKit.BLUE, false, 2.0)
