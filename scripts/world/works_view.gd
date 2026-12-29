class_name WorksView
extends Node3D
## Snap-in props for earthworks (D17): a finished trench gets plank revetments, duckboards, a firing
## step and a sandbagged parapet. The ground itself is cut by SectorTerrain and drawn by TerrainView.
## Repeated parts are instanced, so dressing a 36 m trench is a few draw calls and no hitch.

const WALL_OFF_M: float = 0.64
const BOARD_M: float = 1.5

static var _parts: Dictionary = {}

var _dressed: Dictionary = {}
var _state: Dictionary = {}
var _whole: float = 1.0 # integrity of the work being dressed
var _share: float = 1.0 # and how much of it stands

func _ready() -> void:
	SectorSim.trench_updated.connect(_on_trench_updated)
	SectorSim.sector_reset.connect(_rebuild)
	_rebuild()

func _rebuild() -> void:
	for node in _dressed.values():
		node.queue_free()
	_dressed.clear()
	_state.clear()
	for bp in SectorSim.trenches.values():
		_on_trench_updated(bp["id"], bp)

func _on_trench_updated(id: String, bp: Dictionary) -> void:
	# A trench is dressed when it is finished; the others go up a third at a time. Damage shows in steps.
	var kind := Fieldworks.kind_of(bp)
	var stage := int(float(bp["progress"]) * 3.0) if kind != "trench" else (3 if bool(bp["excavated"]) else 0)
	var state := stage * 10 + ceili(Fieldworks.integrity(bp) * 4.0)
	if int(_state.get(id, 0)) == state:
		return
	_state[id] = state
	if _dressed.has(id):
		_dressed[id].queue_free()
		_dressed.erase(id)
	if stage == 0:
		return
	var node := Node3D.new()
	node.name = "Works_" + id
	add_child(node)
	_dressed[id] = node
	_whole = clampf(Fieldworks.integrity(bp), 0.0, 1.0)
	_share = stage / 3.0
	match kind:
		"trench": _dress_trench(node, bp)
		"sandbags": _dress_sandbags(node, bp)
		"wire": _dress_wire(node, bp)
		"pit": _dress_pit(node, bp)
		"bunker": _dress_bunker(node, bp)
		"netting": _dress_netting(node, bp)
	SectorWorld._let_snow_settle(node)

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
		"picket": # two crossed stakes
			k.tube(Vector3(-0.32, -0.1, 0.0), Vector3(0.32, 0.95, 0.0), 0.028, 0.022, MeshKit.shade(MeshKit.TIMBER, 0.8), 5)
			k.tube(Vector3(0.32, -0.1, 0.05), Vector3(-0.32, 0.95, 0.05), 0.028, 0.022, MeshKit.shade(MeshKit.TIMBER, 0.8), 5)
		"coil": # a metre of concertina wire along X
			var steel := Color(0.21, 0.185, 0.165, 0.55)
			var turns := 3
			var sides := 9
			for i in range(turns * sides):
				var a0 := TAU * i / float(sides)
				var a1 := TAU * (i + 1) / float(sides)
				k.tube(Vector3(-0.5 + i / float(turns * sides), 0.42 + sin(a0) * 0.40, cos(a0) * 0.40), Vector3(-0.5 + (i + 1) / float(turns * sides), 0.42 + sin(a1) * 0.40, cos(a1) * 0.40), 0.007, 0.007, steel, 3, false)
				if i % 3 == 0:
					k.box(Vector3(-0.5 + i / float(turns * sides), 0.42 + sin(a0) * 0.40, cos(a0) * 0.40), Vector3(0.05, 0.012, 0.012), steel, a0)
		"log":
			k.tube(Vector3(-0.5, 0.0, 0.0), Vector3(0.5, 0.0, 0.0), 0.115, 0.105, MeshKit.shade(MeshKit.TIMBER, 0.95), 8)
		"scrim": # a square metre of net with cloth strips knotted in
			var r := RandomNumberGenerator.new()
			r.seed = 4
			for i in range(5):
				k.box(Vector3(-0.4 + i * 0.2, 0.0, 0.0), Vector3(0.012, 0.008, 1.0), MeshKit.shade(MeshKit.OLIVE, 0.6))
				k.box(Vector3(0.0, 0.0, -0.4 + i * 0.2), Vector3(1.0, 0.008, 0.012), MeshKit.shade(MeshKit.OLIVE, 0.6))
			for _i in range(26):
				k.box(Vector3(r.randf_range(-0.48, 0.48), r.randf_range(-0.05, 0.02), r.randf_range(-0.48, 0.48)), Vector3(r.randf_range(0.14, 0.30), 0.01, r.randf_range(0.05, 0.10)), [MeshKit.OLIVE, MeshKit.CANVAS, MeshKit.shade(MeshKit.OLIVE, 1.5), MeshKit.shade(MeshKit.EARTH, 1.2)][r.randi() % 4], r.randf() * PI)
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

## Which way a work faces: toward the enemy in the east, or north when it runs east to west.
static func _front(along: Vector2) -> Vector2:
	var front := along.orthogonal()
	return -front if front.x < -0.05 or (absf(front.x) <= 0.05 and front.y > 0.0) else front

func _rng(bp: Dictionary) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = String(bp["id"]).hash()
	return rng

func _at(q: Vector2, up: float) -> Vector3:
	return Vector3(q.x, SectorSim.terrain.height_at(q.x, q.y) + up, q.y)

## Shellfire has knocked this piece away.
func _lost(rng: RandomNumberGenerator) -> bool:
	return rng.randf() > lerpf(0.35, 1.0, _whole)

func _dress_sandbags(parent: Node3D, bp: Dictionary) -> void:
	var a: Vector2 = bp["a"]
	var b: Vector2 = bp["b"]
	var along := (b - a).normalized()
	var yaw := atan2(-along.y, along.x)
	var rng := _rng(bp)
	var bags: Array[Transform3D] = []
	for course in range(maxi(1, int(6 * _share))):
		for side in ([-0.17, 0.17] if course < 3 else [0.0]):
			var s := 0.15 + (course % 2) * 0.27
			while s < a.distance_to(b):
				if not _lost(rng):
					bags.append(Transform3D(Basis(Vector3.UP, yaw + rng.randf_range(-0.1, 0.1)), _at(a + along * s + along.orthogonal() * side, 0.08 + course * 0.185)))
				s += 0.54
	scatter(parent, "bag", bags)

func _dress_wire(parent: Node3D, bp: Dictionary) -> void:
	var a: Vector2 = bp["a"]
	var b: Vector2 = bp["b"]
	var along := (b - a).normalized()
	var yaw := atan2(-along.y, along.x)
	var rng := _rng(bp)
	var posts: Array[Transform3D] = []
	var coils: Array[Transform3D] = []
	for row in [-0.8, 0.8]:
		var s := 0.5
		while s < a.distance_to(b) * _share:
			var p: Vector2 = a + along * s + along.orthogonal() * float(row)
			if not _lost(rng):
				coils.append(Transform3D(Basis(Vector3.UP, yaw + rng.randf_range(-0.12, 0.12)).scaled(Vector3(1.08, rng.randf_range(0.85, 1.1), 1.0)), _at(p, 0.0)))
			if int(s) % 3 == 0:
				posts.append(Transform3D(Basis(Vector3.UP, yaw + PI * 0.5), _at(p, 0.0)))
			s += 1.0
	scatter(parent, "coil", coils)
	scatter(parent, "picket", posts)

func _dress_pit(parent: Node3D, bp: Dictionary) -> void:
	var mid: Vector2 = (bp["a"] + bp["b"]) * 0.5
	var rng := _rng(bp)
	var bags: Array[Transform3D] = []
	for course in range(maxi(1, int(3 * _share))):
		for i in range(24):
			var ang := TAU * (i + 0.5 * (course % 2)) / 24.0
			# An opening at the back for the crew, and a lower lip to the front for the gun
			if absf(wrapf(ang - PI, -PI, PI)) < 0.35 or (course == 2 and absf(wrapf(ang, -PI, PI)) < 0.5) or _lost(rng):
				continue
			var q := mid + Vector2.from_angle(ang) * 2.15
			bags.append(Transform3D(Basis(Vector3.UP, -ang + PI * 0.5 + rng.randf_range(-0.1, 0.1)), _at(q, 0.08 + course * 0.18)))
	scatter(parent, "bag", bags)

func _dress_bunker(parent: Node3D, bp: Dictionary) -> void:
	var mid: Vector2 = (bp["a"] + bp["b"]) * 0.5
	var along: Vector2 = ((bp["b"] as Vector2) - (bp["a"] as Vector2)).normalized()
	var front := _front(along)
	var rng := _rng(bp)
	var logs: Array[Transform3D] = []
	var bags: Array[Transform3D] = []
	var yaw := atan2(-along.y, along.x)
	var floor_y := SectorSim.terrain.height_at(mid.x, mid.y)
	var place := func(off: Vector2, y: float) -> Vector3:
		var q: Vector2 = mid + along * off.x + front * off.y
		return Vector3(q.x, floor_y + y, q.y)
	for i in range(int(8 * _share)):
		var y := 0.12 + i * 0.22
		for side in [-1.0, 1.0]:
			logs.append(Transform3D(Basis(Vector3.UP, yaw + PI * 0.5).scaled(Vector3(3.4, 1.0, 1.0)), place.call(Vector2(side * 1.95, 0.0), y)))
		logs.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(1.3, 1.0, 1.0)), place.call(Vector2(-1.3, -1.65), y))) # beside the way in
		if i < 5 or i > 6: # the slit
			logs.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(4.0, 1.0, 1.0)), place.call(Vector2(0.0, 1.65), y)))
	if _share >= 1.0:
		for i in range(19):
			if not _lost(rng):
				logs.append(Transform3D(Basis(Vector3.UP, yaw + PI * 0.5).scaled(Vector3(4.1, 1.0, 1.0)), place.call(Vector2(-2.05 + i * 0.228, 0.0), 1.93)))
		var kit := MeshKit.new()
		kit.mound(Vector3.ZERO, Vector3(5.2, 0.75, 4.6), rng.randi(), 0.55)
		kit.instance(parent, "Roof", place.call(Vector2.ZERO, 2.02), yaw)
		for i in range(11):
			if not _lost(rng):
				bags.append(Transform3D(Basis(Vector3.UP, yaw + rng.randf_range(-0.1, 0.1)), place.call(Vector2(-2.4 + i * 0.48, 2.05), 2.12)))
				bags.append(Transform3D(Basis(Vector3.UP, yaw + rng.randf_range(-0.1, 0.1)), place.call(Vector2(-2.4 + i * 0.48, 2.1), 0.98)))
	scatter(parent, "log", logs)
	scatter(parent, "bag", bags)

func _dress_netting(parent: Node3D, bp: Dictionary) -> void:
	var a: Vector2 = bp["a"]
	var b: Vector2 = bp["b"]
	var along := (b - a).normalized()
	var across := along.orthogonal()
	var yaw := atan2(-along.y, along.x)
	var rng := _rng(bp)
	var length := a.distance_to(b)
	var poles := MeshKit.new()
	var scrim: Array[Transform3D] = []
	var s := 0.0
	while s <= length + 0.1:
		for side in [-2.0, 2.0]:
			var foot := _at(a + along * s + across * float(side), -0.1)
			poles.tube(foot, foot + Vector3(0.0, 2.35, 0.0), 0.035, 0.03, MeshKit.shade(MeshKit.TIMBER, 0.9), 6)
		s += 4.0
	poles.instance(parent, "Poles")
	s = 0.5
	while s < length * _share:
		for k in range(-2, 3):
			if _lost(rng):
				continue
			var sag := 0.28 * sin(PI * fmod(s, 4.0) / 4.0) + 0.10 * (1.0 - absf(k) / 2.0)
			scrim.append(Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, k * 0.07), _at(a + along * s + across * float(k) * 0.95, 2.2 - sag)))
		s += 0.96
	scatter(parent, "scrim", scrim)

## Point on the trench floor under q, taking the depth at the middle of the trench beside it.
func _on_floor(q: Vector2, middle: Vector2) -> Vector3:
	return Vector3(q.x, SectorSim.terrain.height_at(middle.x, middle.y), q.y)
