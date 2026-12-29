class_name WorksView
extends Node3D
## Snap-in props for earthworks (D17): a finished trench gets plank revetments, duckboards, a firing
## step and a sandbagged parapet. The ground itself is cut by SectorTerrain and drawn by TerrainView.
## Repeated parts are instanced, so dressing a 36 m trench is a few draw calls and no hitch.

const WALL_OFF_M: float = 0.64
const BOARD_M: float = 1.5

static var _parts: Dictionary = {}

var _dressed: Dictionary = {}

func _ready() -> void:
	SectorSim.trench_updated.connect(_on_trench_updated)
	SectorSim.sector_reset.connect(_rebuild)
	_rebuild()

func _rebuild() -> void:
	for node in _dressed.values():
		node.queue_free()
	_dressed.clear()
	for bp in SectorSim.trenches.values():
		_on_trench_updated(bp["id"], bp)

func _on_trench_updated(id: String, bp: Dictionary) -> void:
	if _dressed.has(id) or not bool(bp["excavated"]):
		return
	var node := Node3D.new()
	node.name = "Works_" + id
	add_child(node)
	_dressed[id] = node
	_dress_trench(node, bp)

static func part(kind: String) -> Mesh:
	if _parts.has(kind):
		return _parts[kind]
	var k := MeshKit.new()
	match kind:
		"board": # one revetment panel: three planks and a post, facing +Z
			for i in range(3):
				k.box(Vector3(0.0, 0.20 + i * 0.37, 0.0), Vector3(BOARD_M - 0.02, 0.34, 0.035), MeshKit.shade(MeshKit.PLANK, 0.72 + 0.09 * i))
			k.tube(Vector3(-BOARD_M * 0.5, -0.1, 0.05), Vector3(-BOARD_M * 0.5, 1.28, 0.05), 0.055, 0.05, MeshKit.TIMBER, 6)
		"duckboard":
			for side in [-0.24, 0.24]:
				k.box(Vector3(0.0, 0.03, side), Vector3(1.0, 0.05, 0.06), MeshKit.shade(MeshKit.TIMBER, 0.8))
			for i in range(5):
				k.box(Vector3(-0.4 + i * 0.2, 0.065, 0.0), Vector3(0.12, 0.025, 0.72), MeshKit.shade(MeshKit.PLANK, 0.6 + 0.05 * (i % 3)))
		"step":
			k.box(Vector3(0.0, 0.08, 0.0), Vector3(BOARD_M, 0.14, 0.26), MeshKit.shade(MeshKit.PLANK, 0.65))
		"bag":
			k.ball(Vector3.ZERO, Vector3(0.30, 0.125, 0.19), MeshKit.shade(MeshKit.BURLAP, 0.95), 4, 7)
	_parts[kind] = k.commit()
	return _parts[kind]

func scatter(parent: Node3D, kind: String, places: Array[Transform3D]) -> void:
	if places.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = part(kind)
	mm.instance_count = places.size()
	for i in range(places.size()):
		mm.set_instance_transform(i, places[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.visibility_range_end = 450.0
	parent.add_child(node)

func _dress_trench(parent: Node3D, bp: Dictionary) -> void:
	var a: Vector2 = bp["a"]
	var b: Vector2 = bp["b"]
	var along := (b - a).normalized()
	var yaw := atan2(-along.y, along.x)
	# The parapet faces the enemy, who comes from the east; a line dug east-west faces north
	var front := along.orthogonal()
	if front.x < -0.05 or (absf(front.x) <= 0.05 and front.y > 0.0):
		front = -front
	var rng := RandomNumberGenerator.new()
	rng.seed = String(bp["id"]).hash()
	var boards: Array[Transform3D] = []
	var ducks: Array[Transform3D] = []
	var steps: Array[Transform3D] = []
	var bags: Array[Transform3D] = []
	var length := a.distance_to(b)
	var facing := Basis(Vector3.UP, atan2(front.x, front.y))
	var s := BOARD_M * 0.5
	while s < length:
		var p := a + along * s
		for side in [-1.0, 1.0]:
			var q: Vector2 = p + front * side * WALL_OFF_M
			# Panels face into the trench and lean back a little
			boards.append(Transform3D(facing.rotated(Vector3.UP, PI if side > 0.0 else 0.0) * Basis(Vector3.RIGHT, -0.06), _on_floor(q, p)))
		steps.append(Transform3D(facing, _on_floor(p + front * 0.46, p)))
		s += BOARD_M
	s = 0.5
	while s < length:
		var p := a + along * s
		ducks.append(Transform3D(Basis(Vector3.UP, yaw + rng.randf_range(-0.02, 0.02)), _on_floor(p - front * 0.12, p)))
		s += 1.02
	for course in range(2):
		s = 0.15 + course * 0.25
		while s < length:
			# A gap every three metres to fire through
			if course == 0 or fmod(s, 3.0) > 0.7:
				var q := a + along * s + front * rng.randf_range(1.42, 1.50)
				var y := SectorSim.terrain.height_at(q.x, q.y) + 0.09 + course * 0.19
				bags.append(Transform3D(Basis(Vector3.UP, yaw + rng.randf_range(-0.12, 0.12)), Vector3(q.x, y, q.y)))
			s += 0.55
	scatter(parent, "board", boards)
	scatter(parent, "duckboard", ducks)
	scatter(parent, "step", steps)
	scatter(parent, "bag", bags)

## Point on the trench floor under q, taking the depth at the middle of the trench beside it.
func _on_floor(q: Vector2, middle: Vector2) -> Vector3:
	return Vector3(q.x, SectorSim.terrain.height_at(middle.x, middle.y), q.y)
