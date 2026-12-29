class_name JourneyView
extends ColorRect
## Headquarters on the road: the screen goes dark while the war runs on in short slices, then the next
## sector is laid out behind it. Nothing here decides anything; SectorSim and TheatreSim do the moving.

signal finished(sector_id: String)

const SLICE_HOURS: float = 0.1

var busy: bool = false
var _label: Label

func _ready() -> void:
	color = Color(0.0, 0.0, 0.0, 0.0)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label = PaperKit.label("", 21, PaperKit.CREAM, PaperKit.serif())
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.anchor_left = 0.15
	_label.anchor_right = 0.85
	_label.anchor_top = 0.44
	add_child(_label)

func start(to_id: String) -> void:
	if busy or SectorSim.theatre == null:
		return
	busy = true
	var th := SectorSim.theatre
	var place: String = th.sectors[to_id]["name"]
	var tw := create_tween()
	tw.tween_property(self, "color:a", 1.0, 0.8)
	await tw.finished
	var group := SectorSim.leave_sector()
	for _i in range(int(TheatreSim.TRAVEL_CLOCK_HOURS / SLICE_HOURS)):
		SectorSim.travel_step(SLICE_HOURS)
		_label.text = "On the road to %s\n%s" % [place, GameState.get_formatted_clock()]
		await get_tree().process_frame
		if not th.result.is_empty():
			break
	if not th.result.is_empty(): # the war was decided while we were on the road
		_label.text = ""
		busy = false
		create_tween().tween_property(self, "color:a", 0.0, 1.0)
		return
	await get_tree().process_frame
	var arrived := SectorSim.enter_sector(to_id, group)
	_label.text = "%s\n%s" % [th.sectors[arrived]["name"], GameState.get_formatted_clock()]
	GameState.set_mode(GameState.Mode.HQ_ON_FOOT)
	await get_tree().create_timer(1.0).timeout
	_label.text = ""
	busy = false
	create_tween().tween_property(self, "color:a", 0.0, 1.4)
	finished.emit(arrived)
