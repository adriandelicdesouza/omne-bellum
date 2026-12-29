class_name SoldiersView
extends Node3D
## Keeps one SoldierView per infantry record, plus the ammunition box at each friendly squad's post.

const MAX_BODIES: int = 26

var _views: Dictionary = {}
var _boxes: Dictionary = {}
var _show_player: bool = false

func _ready() -> void:
	add_to_group("soldier_views")
	SectorSim.soldier_joined.connect(_add)
	SectorSim.soldier_left.connect(func(id: String) -> void:
		if _views.has(id):
			_views[id].queue_free()
			_views.erase(id))
	SectorSim.sector_reset.connect(_rebuild)
	SectorSim.shot_fired.connect(_on_shot)
	SectorSim.soldier_down.connect(func(_id: String, _dead: bool) -> void: _trim_bodies())
	_rebuild()

func set_show_player(show_body: bool) -> void:
	_show_player = show_body

func _rebuild() -> void:
	for v in _views.values():
		v.queue_free()
	_views.clear()
	for box in _boxes.values():
		box.queue_free()
	_boxes.clear()
	for ent in SectorSim.entities.values():
		if ent.get("kind") == "infantry":
			_add(ent["id"])

func _add(id: String) -> void:
	if _views.has(id):
		return
	var v := SoldierView.new()
	add_child(v)
	v.setup(id)
	_views[id] = v

func _on_shot(shot: Dictionary) -> void:
	if _views.has(shot["shooter"]):
		_views[shot["shooter"]].kick()

func _trim_bodies() -> void:
	var dead: Array[String] = []
	for id in _views:
		if SectorSim.entities.get(id, {}).get("status", "dead") == "dead":
			dead.append(id)
	while dead.size() > MAX_BODIES:
		var id: String = dead.pop_front()
		_views[id].queue_free()
		_views.erase(id)

func _process(delta: float) -> void:
	for id in _boxes.keys():
		if not SectorSim.squads.has(id):
			_boxes[id].queue_free()
			_boxes.erase(id)
	for v in _views.values():
		v.update_pose(delta, _show_player)
	for squad in SectorSim.squads.values():
		if squad["faction"] != "friendly" or not Formations.is_line(squad):
			continue
		if not _boxes.has(squad["id"]):
			var kit := MeshKit.new()
			for i in range(3):
				kit.crate(Vector3((i % 2) * 0.55, (i / 2) * 0.26, 0.0), Vector3(0.48, 0.26, 0.32), 0.1 * i, Color(0.25, 0.25, 0.15, 0.85))
			_boxes[squad["id"]] = kit.instance(self, "AmmoBox")
		var at: Vector2 = SectorSim.cache_position(squad["id"])
		_boxes[squad["id"]].global_position = Vector3(at.x, SectorSim.terrain.height_at(at.x, at.y), at.y)
		_boxes[squad["id"]].visible = int(squad["cache_rounds"]) > 0
