class_name BaseView
extends Node3D
## Draws what the army has put up (docs/11): pegs and string where something is marked, the crates that
## have been carried there, and the building going up piece by piece as men work on it. A shelled building
## loses pieces again. It reads SectorSim.base and changes nothing.

const STAGES: int = 12

var _nodes: Dictionary = {}
var _shown: Dictionary = {}
var _base: BaseSim

func _ready() -> void:
	SectorSim.sector_reset.connect(_rebuild)
	_rebuild()

func _rebuild() -> void:
	for node in _nodes.values():
		node.queue_free()
	_nodes.clear()
	_shown.clear()
	if _base != null and _base.building_changed.is_connected(_on_changed):
		_base.building_changed.disconnect(_on_changed)
	_base = SectorSim.base
	_base.building_changed.connect(_on_changed)
	for id in _base.buildings:
		_on_changed(id)

func _on_changed(id: String) -> void:
	var b: Dictionary = SectorSim.base.buildings.get(id, {})
	var state := [] if b.is_empty() else [int(float(b["progress"]) * STAGES), int(b["crates_in"]), bool(b["built"]), ceili(float(b["integrity"]) * 5.0), b["pos"]]
	if _shown.get(id, null) == state:
		return
	if _nodes.has(id):
		_nodes[id].queue_free()
		_nodes.erase(id)
	_shown.erase(id)
	if b.is_empty():
		return
	_shown[id] = state
	var kit := MeshKit.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = (id + String(b["kind"])).hash()
	var node: MeshInstance3D
	if Buildings.is_line(b["kind"]):
		_road(kit, b, rng)
		node = kit.instance(self, "Base_" + id)
	else:
		var parts := parts_of(b["kind"], kit, rng)
		var up := parts.size() if bool(b["built"]) else int(floor(float(b["progress"]) * (parts.size() + 0.001)))
		var lost := 1.0 - float(b["integrity"])
		for i in range(up):
			if i > 1 and lost > 0.12 and rng.randf() < lost * 0.7:
				continue
			(parts[i] as Callable).call()
		if lost > 0.12:
			kit.mound(Vector3(rng.randf_range(-2, 2), 0.0, rng.randf_range(-1.5, 1.5)), Vector3(3.5, 0.6, 2.8), rng.seed % 99)
		if not bool(b["built"]):
			_site(kit, b, rng)
		var at: Vector2 = b["pos"]
		node = kit.instance(self, "Base_" + id, Vector3(at.x, _floor(b), at.y), float(b["yaw"]))
	SectorWorld._let_snow_settle(node)
	_nodes[id] = node

## The floor lies on the higher ground, with earth and timber under the low side.
func _floor(b: Dictionary) -> float:
	var half: Vector2 = Buildings.KINDS[b["kind"]]["size"] * 0.5
	var sum := 0.0
	var top := -INF
	for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2.ZERO]:
		var p: Vector2 = (b["pos"] as Vector2) + (half * c).rotated(-float(b["yaw"]))
		var y: float = SectorSim.terrain.base_height_at(p.x, p.y)
		sum += y * 0.2
		top = maxf(top, y)
	return lerpf(sum, top, 0.6)

## Pegs, string and the materials that have come so far.
func _site(kit: MeshKit, b: Dictionary, rng: RandomNumberGenerator) -> void:
	var half: Vector2 = Buildings.KINDS[b["kind"]]["size"] * 0.5
	var corners: Array[Vector3] = [Vector3(-half.x, 0, -half.y), Vector3(half.x, 0, -half.y), Vector3(half.x, 0, half.y), Vector3(-half.x, 0, half.y)]
	for i in range(4):
		kit.tube(corners[i] - Vector3(0, 0.8, 0), corners[i] + Vector3(0, 0.7, 0), 0.035, 0.03, MeshKit.PLANK, 5)
		kit.tube(corners[i] + Vector3(0, 0.6, 0), corners[(i + 1) % 4] + Vector3(0, 0.6, 0), 0.008, 0.008, MeshKit.PAPER, 3, false)
	var left := ceili(int(b["crates_in"]) - float(b["progress"]) * int(b["crates_need"]))
	for i in range(clampi(left, 0, 8)):
		kit.crate(Vector3(-half.x * 0.5 + (i % 4) * 0.95, (i / 4) * 0.36, half.y + 1.9), Vector3(0.82, 0.36, 0.46), rng.randf_range(-0.08, 0.08))
	if left > 0:
		for i in range(5):
			kit.box(Vector3(half.x * 0.45 + i * 0.05, 0.05 + i * 0.05, half.y + 1.8), Vector3(3.0, 0.045, 0.2), MeshKit.shade(MeshKit.PLANK, 0.7 + 0.06 * i), rng.randf_range(-0.04, 0.04))

# ------------------------------------------------------------------ the buildings, piece by piece

## Every piece of a building in the order men put it up. Local x runs along its length, z across.
static func parts_of(kind: String, k: MeshKit, rng: RandomNumberGenerator) -> Array:
	var s: Vector2 = Buildings.KINDS[kind]["size"]
	match kind:
		"tent": return _tents(k)
		"barracks": return _hut(k, Vector3(s.x - 1.0, 2.5, s.y - 1.0), MeshKit.PLANK, MeshKit.shade(MeshKit.OLIVE, 1.1), 6)
		"hospital": return _hut(k, Vector3(s.x - 1.0, 2.6, s.y - 1.2), MeshKit.shade(MeshKit.PLASTER, 1.15), MeshKit.shade(MeshKit.OLIVE, 1.2), 4) + [_red_cross.bind(k, s)]
		"warehouse": return _hut(k, Vector3(s.x - 0.6, 3.6, s.y - 0.8), MeshKit.shade(MeshKit.TIMBER, 1.35), MeshKit.SLATE, 2) + [_stock.bind(k, s, rng)]
		"workshop": return _hut(k, Vector3(s.x - 1.0, 3.1, s.y - 1.4), MeshKit.shade(MeshKit.PLANK, 0.8), MeshKit.shade(MeshKit.STEEL, 2.2), 3) + [_bench.bind(k, s, rng)]
		"garage": return _shed(k, s)
		"command": return _bunker(k, s, 2.2, rng) + [_mast.bind(k, Vector3(-s.x * 0.3, 2.4, 0.0), 6.5)]
		"ammo_store": return _bunker(k, s, 2.0, rng) + [_shells.bind(k, s)]
		"signals": return _hut(k, Vector3(s.x - 1.8, 2.2, s.y - 1.4), MeshKit.PLANK, MeshKit.shade(MeshKit.OLIVE, 1.0), 2) + [_mast.bind(k, Vector3(-s.x * 0.5 + 0.4, 0.0, -s.y * 0.35), 11.0), _wires.bind(k, s)]
		"watchtower": return _tower(k, rng)
		"gun_position": return _pit(k, rng)
		"training": return _ground(k, s, rng)
		"depot": return _dump(k, s, rng)
	return []

static func _tents(k: MeshKit) -> Array:
	var out: Array = []
	for i in range(2):
		var x := -2.2 + i * 4.4
		out.append(func() -> void:
			for z in [-2.0, 2.0]:
				k.tube(Vector3(x, -0.3, z), Vector3(x, 2.15, z), 0.05, 0.045, MeshKit.TIMBER, 6)
			k.tube(Vector3(x, 2.12, -2.1), Vector3(x, 2.12, 2.1), 0.04, 0.04, MeshKit.TIMBER, 6))
		out.append(func() -> void:
			var cloth := MeshKit.shade(MeshKit.CANVAS, 0.92 + 0.12 * i)
			for side in [-1.0, 1.0]:
				for n in range(4):
					var z0 := -2.1 + n * 1.05
					var sag := 0.06 if n % 2 == 0 else 0.0
					var a := Vector3(x, 2.17, z0)
					var b := Vector3(x, 2.17, z0 + 1.05)
					var c := Vector3(x + side * 1.75, 0.55 - sag, z0 + 1.05)
					var d := Vector3(x + side * 1.75, 0.55 + sag, z0)
					var e := Vector3(x + side * 1.85, -0.25, z0 + 1.05)
					var f := Vector3(x + side * 1.85, -0.25, z0)
					for q in [[a, b, c, d], [d, c, e, f]]:
						k.quad(q[0], q[1], q[2], q[3], cloth)
						k.quad(q[3], q[2], q[1], q[0], MeshKit.shade(cloth, 0.6))
				for z in [-2.1, 2.1]:
					k.tube(Vector3(x + side * 1.75, 0.55, z), Vector3(x + side * 2.3, -0.05, z * 1.1), 0.012, 0.012, MeshKit.PAPER, 3, false))
		out.append(func() -> void: # the back is laced up, the front stands open
			var cloth := MeshKit.shade(MeshKit.CANVAS, 0.82)
			k.tri(Vector3(x - 1.75, 0.55, -2.1), Vector3(x, 2.17, -2.1), Vector3(x + 1.75, 0.55, -2.1), cloth)
			k.tri(Vector3(x + 1.75, 0.55, -2.1), Vector3(x, 2.17, -2.1), Vector3(x - 1.75, 0.55, -2.1), cloth)
			k.box(Vector3(x, 0.15, -2.1), Vector3(3.55, 0.85, 0.02), cloth)
			for side in [-1.0, 1.0]:
				k.box(Vector3(x + side * 1.0, 0.24, 0.0), Vector3(0.75, 0.10, 1.9), MeshKit.shade(MeshKit.OLIVE, 1.3))
				k.box(Vector3(x + side * 1.0, 0.32, -0.7), Vector3(0.6, 0.09, 0.35), MeshKit.PAPER))
	return out

## A framed hut: footing, posts, one wall after another, then the roof in two halves.
static func _hut(k: MeshKit, size: Vector3, wall: Color, roof: Color, windows: int) -> Array:
	var h := size * 0.5
	var out: Array = [func() -> void:
		k.box(Vector3(0, -0.45, 0), Vector3(size.x + 0.2, 1.1, size.z + 0.2), MeshKit.shade(MeshKit.STONE, 0.75))]
	out.append(func() -> void:
		var n := maxi(3, int(size.x / 2.4))
		for i in range(n + 1):
			for side in [-1.0, 1.0]:
				k.box(Vector3(-h.x + size.x * i / n, 0.1 + h.y, side * h.z), Vector3(0.14, size.y, 0.14), MeshKit.TIMBER)
		for side in [-1.0, 1.0]:
			k.box(Vector3(0, 0.1 + size.y, side * h.z), Vector3(size.x + 0.14, 0.14, 0.14), MeshKit.TIMBER))
	for side in [-1.0, 1.0]:
		out.append(func() -> void:
			for i in range(int(size.y / 0.24)):
				k.box(Vector3(0, 0.22 + i * 0.24, side * (h.z + 0.08)), Vector3(size.x + 0.1, 0.225, 0.04), MeshKit.shade(wall, 0.86 + 0.05 * ((i * 7 + int(side)) % 4)))
			for w in range(windows):
				var x := -h.x + size.x * (w + 0.5) / windows
				k.box(Vector3(x, 1.55, side * (h.z + 0.11)), Vector3(1.0, 0.80, 0.03), MeshKit.shade(MeshKit.TIMBER, 0.7))
				k.box(Vector3(x, 1.55, side * (h.z + 0.125)), Vector3(0.86, 0.66, 0.02), Color(0.05, 0.06, 0.07, 0.2))
				k.box(Vector3(x, 1.55, side * (h.z + 0.14)), Vector3(0.05, 0.66, 0.02), MeshKit.PAPER))
	for side in [-1.0, 1.0]:
		out.append(func() -> void:
			for i in range(int(size.y / 0.24)):
				k.box(Vector3(side * (h.x + 0.08), 0.22 + i * 0.24, 0), Vector3(0.04, 0.225, size.z + 0.1), MeshKit.shade(wall, 0.84 + 0.05 * ((i * 5) % 4)))
			for y in range(5): # gable end
				k.box(Vector3(side * (h.x + 0.08), size.y + 0.20 + y * 0.26, 0), Vector3(0.04, 0.25, maxf(0.2, size.z * (1.0 - (y + 0.6) * 0.26 / (size.z * 0.28)))), MeshKit.shade(wall, 0.8))
			k.box(Vector3(side * (h.x + 0.12), 1.12, 0), Vector3(0.05, 2.05, 1.15), MeshKit.shade(MeshKit.TIMBER, 0.75))
			k.box(Vector3(side * (h.x + 0.45), 0.02, 0), Vector3(0.8, 0.16, 1.4), MeshKit.shade(MeshKit.PLANK, 0.7)))
	out.append(func() -> void:
		for i in range(int(size.x / 1.6) + 1):
			var x := -h.x + size.x * i / int(size.x / 1.6)
			for side in [-1.0, 1.0]:
				k.tube(Vector3(x, size.y + 0.1, side * h.z), Vector3(x, size.y + 0.1 + size.z * 0.28, 0), 0.06, 0.06, MeshKit.TIMBER, 5))
	out.append(func() -> void:
		var before := k.pattern
		k.pattern = MeshKit.Pattern.SLATES
		k.push_at(Vector3(0, size.y + 0.16, 0), PI * 0.5)
		k.gable(Vector3(size.z, size.z * 0.28, size.x), 0.35, roof)
		k.pop()
		k.pattern = before
		k.tube(Vector3(h.x * 0.5, size.y, h.z * 0.35), Vector3(h.x * 0.5, size.y + size.z * 0.28 + 0.9, h.z * 0.35), 0.09, 0.09, MeshKit.STEEL, 8))
	return out

static func _red_cross(k: MeshKit, s: Vector2) -> void:
	var white := Color(0.62, 0.60, 0.55, 0.9)
	var red := Color(0.42, 0.03, 0.03, 0.8)
	for side in [-1.0, 1.0]:
		var z: float = side * (s.y * 0.5 - 0.42)
		k.box(Vector3(0, 1.6, z), Vector3(1.5, 1.5, 0.03), white)
		k.box(Vector3(0, 1.6, z + side * 0.02), Vector3(1.1, 0.34, 0.03), red)
		k.box(Vector3(0, 1.6, z + side * 0.02), Vector3(0.34, 1.1, 0.03), red)
	for i in range(2):
		k.box(Vector3(s.x * 0.5 + 0.9, 0.45, -1.4 + i * 1.6), Vector3(2.0, 0.05, 0.6), MeshKit.CANVAS)
		for x in [-0.9, 0.9]:
			k.box(Vector3(s.x * 0.5 + 0.9 + x, 0.2, -1.4 + i * 1.6), Vector3(0.06, 0.5, 0.6), MeshKit.TIMBER)

static func _stock(k: MeshKit, s: Vector2, rng: RandomNumberGenerator) -> void:
	for i in range(14):
		k.crate(Vector3(s.x * 0.5 + 0.9 + (i % 2) * 0.9, (i / 4) * 0.42, -s.y * 0.35 + (i / 2 % 2) * 0.62), Vector3(0.85, 0.42, 0.55), rng.randf_range(-0.08, 0.08))
	for i in range(6):
		k.tube(Vector3(-s.x * 0.5 - 0.6, 0, -2.0 + i * 0.64), Vector3(-s.x * 0.5 - 0.6, 0.88, -2.0 + i * 0.64), 0.29, 0.29, MeshKit.OLIVE, 12)

static func _bench(k: MeshKit, s: Vector2, rng: RandomNumberGenerator) -> void:
	var z := s.y * 0.5 + 0.3
	k.box(Vector3(-2.0, 0.86, z), Vector3(3.0, 0.08, 0.8), MeshKit.PLANK)
	for x in [-3.3, -0.7]:
		k.box(Vector3(x, 0.4, z), Vector3(0.1, 0.9, 0.7), MeshKit.TIMBER)
	k.block(Vector3(-2.7, 1.02, z), Vector3(0.22, 0.24, 0.36), MeshKit.STEEL, 0.03)
	for i in range(3):
		k.tube(Vector3(1.0 + i * 0.32, 0.46, z - 0.1), Vector3(1.0 + i * 0.32 + 0.22, 0.50, z - 0.1), 0.46, 0.46, MeshKit.RUBBER, 16)
	for i in range(5):
		k.tube(Vector3(2.6, 0.06 + i * 0.07, z + rng.randf_range(-0.2, 0.2)), Vector3(4.4, 0.06 + i * 0.07, z), 0.03, 0.03, MeshKit.STEEL, 6)

## Open towards +z, with room for two lorries.
static func _shed(k: MeshKit, s: Vector2) -> Array:
	var w := s.x - 0.8
	var d := s.y - 1.4
	var out: Array = [func() -> void: k.box(Vector3(0, -0.5, 0), Vector3(w + 0.4, 1.1, d + 0.4), MeshKit.shade(MeshKit.EARTH, 1.3))]
	for x in [-0.5, 0.0, 0.5]:
		out.append(func() -> void:
			for z in [-0.5, 0.5]:
				k.box(Vector3(x * w, 1.75, z * d), Vector3(0.2, 3.7 if z > 0.0 else 3.3, 0.2), MeshKit.TIMBER)
			k.tube(Vector3(x * w, 3.55, d * 0.5), Vector3(x * w, 3.35, -d * 0.5), 0.09, 0.09, MeshKit.TIMBER, 6))
	out.append(func() -> void:
		for i in range(13):
			k.box(Vector3(0, 0.2 + i * 0.25, -d * 0.5 - 0.1), Vector3(w + 0.2, 0.235, 0.04), MeshKit.shade(MeshKit.PLANK, 0.7 + 0.06 * (i * 3 % 4))))
	for side in [-1.0, 1.0]:
		out.append(func() -> void:
			for i in range(13):
				k.box(Vector3(side * (w * 0.5 + 0.1), 0.2 + i * 0.25, 0), Vector3(0.04, 0.235, d + 0.2), MeshKit.shade(MeshKit.PLANK, 0.72 + 0.05 * (i * 5 % 4))))
	out.append(func() -> void:
		var n := int(w / 0.6)
		for i in range(n):
			k.push_at(Vector3(-w * 0.5 + (i + 0.5) * w / n, 3.62, 0), 0.0, -0.035)
			k.box(Vector3.ZERO, Vector3(w / n - 0.02, 0.06, d + 1.2), MeshKit.shade(MeshKit.STEEL, 1.9 + 0.3 * (i % 3)))
			k.pop())
	out.append(func() -> void:
		for i in range(4):
			var p := Vector3(-w * 0.5 + 0.6 + i * 0.62, 0.05, -d * 0.5 + 0.5)
			k.tube(p, p + Vector3(0, 0.88, 0), 0.29, 0.29, MeshKit.OLIVE, 12))
	return out

## Dug in and covered with logs and earth; the way in is on +x.
static func _bunker(k: MeshKit, s: Vector2, h: float, rng: RandomNumberGenerator) -> Array:
	var x := s.x * 0.5 - 1.4
	var z := s.y * 0.5 - 1.2
	return [
		func() -> void: k.box(Vector3(0, -0.4, 0), Vector3(s.x - 2.0, 0.9, s.y - 1.6), MeshKit.shade(MeshKit.EARTH, 1.2)),
		func() -> void: k.sandbags(Vector3(-x, 0, -z), Vector3(x, 0, -z), int(h / 0.19), rng),
		func() -> void: k.sandbags(Vector3(-x, 0, z), Vector3(x, 0, z), int(h / 0.19), rng),
		func() -> void: k.sandbags(Vector3(-x, 0, -z), Vector3(-x, 0, z), int(h / 0.19), rng),
		func() -> void:
			k.sandbags(Vector3(x, 0, -z), Vector3(x, 0, -0.75), int(h / 0.19), rng)
			k.sandbags(Vector3(x, 0, 0.75), Vector3(x, 0, z), int(h / 0.19), rng)
			for side in [-0.6, 0.6]:
				k.box(Vector3(x, h * 0.5, side), Vector3(0.18, h, 0.18), MeshKit.TIMBER)
			k.box(Vector3(x - 0.3, h * 0.5, 0), Vector3(0.05, h, 1.1), MeshKit.DARK),
		func() -> void:
			var n := int((x * 2.0 + 0.8) / 0.32)
			for i in range(n):
				var at := -x - 0.4 + (i + 0.5) * 0.32
				k.tube(Vector3(at, h + 0.12, -z - 0.45), Vector3(at, h + 0.12, z + 0.45), 0.155, 0.145, MeshKit.shade(MeshKit.TIMBER, rng.randf_range(0.8, 1.1)), 7),
		func() -> void: k.mound(Vector3(0, h + 0.18, 0), Vector3(x * 2.0 + 0.6, 0.75, z * 2.0 + 0.6), 11, 0.7),
		func() -> void:
			k.mound(Vector3(0, -0.1, -z - 0.8), Vector3(s.x - 1.0, h * 0.75, 2.0), 12, 0.2)
			k.mound(Vector3(0, -0.1, z + 0.8), Vector3(s.x - 1.0, h * 0.75, 2.0), 13, 0.2)
	]

static func _shells(k: MeshKit, s: Vector2) -> void:
	for i in range(12):
		var p := Vector3(s.x * 0.5 - 0.3 + (i % 2) * 0.55, 0.1 + (i / 6) * 0.17, -2.3 + (i % 6) * 0.19)
		k.tube(p, p + Vector3(0.5, 0, 0), 0.075, 0.07, MeshKit.BRASS if i % 3 == 0 else MeshKit.OLIVE, 8)

static func _mast(k: MeshKit, at: Vector3, h: float) -> void:
	k.tube(at, at + Vector3(0, h, 0), 0.05, 0.02, MeshKit.STEEL, 6)
	for a in range(3):
		k.tube(at + Vector3(0, h * 0.8, 0), at + Vector3(cos(a * TAU / 3.0) * h * 0.3, -0.1, sin(a * TAU / 3.0) * h * 0.3), 0.008, 0.008, MeshKit.DARK, 3, false)
	k.box(at + Vector3(0, h * 0.96, 0), Vector3(1.3, 0.03, 0.03), MeshKit.STEEL)

static func _wires(k: MeshKit, s: Vector2) -> void:
	for i in range(3): # reels of telephone cable by the door
		k.tube(Vector3(s.x * 0.5 - 0.2 + i * 0.4, 0.32, 1.3), Vector3(s.x * 0.5 + 0.02 + i * 0.4, 0.32, 1.3), 0.32, 0.32, MeshKit.shade(MeshKit.TIMBER, 1.2), 14)
		k.tube(Vector3(s.x * 0.5 - 0.17 + i * 0.4, 0.32, 1.3), Vector3(s.x * 0.5 - 0.01 + i * 0.4, 0.32, 1.3), 0.335, 0.335, MeshKit.DARK, 14, false)

const TOWER_M: float = 5.6

static func _tower(k: MeshKit, rng: RandomNumberGenerator) -> Array:
	var out: Array = [func() -> void: k.box(Vector3(0, -0.35, 0), Vector3(3.4, 0.7, 3.4), MeshKit.shade(MeshKit.EARTH, 1.2))]
	for level in range(2):
		out.append(func() -> void:
			var y0 := level * TOWER_M * 0.5 - (0.4 if level == 0 else 0.0)
			var y1 := (level + 1) * TOWER_M * 0.5
			var r0 := 1.5 - level * 0.2
			var r1 := 1.3 - level * 0.2
			for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				k.tube(Vector3(c.x * r0, y0, c.y * r0), Vector3(c.x * r1, y1, c.y * r1), 0.10, 0.09, MeshKit.TIMBER, 7)
				var n := Vector2(-c.y, c.x)
				k.tube(Vector3(c.x * r0, y0 + 0.5, c.y * r0), Vector3(n.x * r1, y1 - 0.1, n.y * r1), 0.045, 0.045, MeshKit.PLANK, 5))
	out.append(func() -> void:
		for i in range(9):
			k.box(Vector3(-1.4 + i * 0.35, TOWER_M, 0), Vector3(0.32, 0.07, 3.1), MeshKit.shade(MeshKit.PLANK, rng.randf_range(0.7, 0.95))))
	out.append(func() -> void:
		for side in [-1.0, 1.0]:
			for i in range(4):
				k.box(Vector3(side * 1.45, TOWER_M + 0.18 + i * 0.24, 0), Vector3(0.04, 0.22, 2.95), MeshKit.shade(MeshKit.PLANK, 0.75 + 0.05 * i))
				k.box(Vector3(0, TOWER_M + 0.18 + i * 0.24, side * 1.45), Vector3(2.95, 0.22, 0.04), MeshKit.shade(MeshKit.PLANK, 0.8 + 0.04 * i)))
	out.append(func() -> void:
		for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			k.tube(Vector3(c.x * 1.4, TOWER_M, c.y * 1.4), Vector3(c.x * 1.4, TOWER_M + 2.25, c.y * 1.4), 0.05, 0.05, MeshKit.TIMBER, 5)
		k.push_at(Vector3(0, TOWER_M + 2.25, 0))
		k.gable(Vector3(3.0, 0.7, 3.0), 0.3, MeshKit.shade(MeshKit.OLIVE, 1.2))
		k.pop())
	out.append(func() -> void: # ladder
		for x in [-0.22, 0.22]:
			k.tube(Vector3(x, -0.1, 2.3), Vector3(x, TOWER_M + 0.9, 1.5), 0.035, 0.035, MeshKit.TIMBER, 5)
		for i in range(17):
			var t := (i + 1) / 19.0
			k.tube(Vector3(-0.22, lerpf(-0.1, TOWER_M + 0.9, t), lerpf(2.3, 1.5, t)), Vector3(0.22, lerpf(-0.1, TOWER_M + 0.9, t), lerpf(2.3, 1.5, t)), 0.02, 0.02, MeshKit.PLANK, 5))
	return out

static func _pit(k: MeshKit, rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	for i in range(13): # a ring of sandbags, open to the rear
		out.append(func() -> void:
			var a0 := deg_to_rad(-205.0 + i * 20.0)
			var a1 := deg_to_rad(-205.0 + (i + 1) * 20.0)
			k.sandbags(Vector3(cos(a0), 0, sin(a0)) * 5.0, Vector3(cos(a1), 0, sin(a1)) * 5.0, 4, rng))
	out.append(func() -> void:
		for i in range(6):
			k.crate(Vector3(-3.4 + (i % 3) * 0.56, (i / 3) * 0.24, 4.4), Vector3(0.50, 0.24, 0.92), 0.0, Color(0.23, 0.24, 0.14, 0.85)))
	return out

static func _ground(k: MeshKit, s: Vector2, rng: RandomNumberGenerator) -> Array:
	var out: Array = [func() -> void:
		for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			k.tube(Vector3(c.x * s.x * 0.5, -0.6, c.y * s.y * 0.5), Vector3(c.x * s.x * 0.5, 1.2, c.y * s.y * 0.5), 0.06, 0.05, MeshKit.PLANK, 6)]
	for i in range(3): # straw men for bayonet drill
		out.append(func() -> void:
			var at := Vector3(-s.x * 0.5 + 1.5, 0.0, -3.0 + i * 3.0)
			k.tube(at - Vector3(0, 0.4, 0), at + Vector3(0, 2.0, 0), 0.06, 0.05, MeshKit.TIMBER, 6)
			k.tube(at + Vector3(0, 1.45, -0.55), at + Vector3(0, 1.45, 0.55), 0.05, 0.05, MeshKit.TIMBER, 6)
			k.ball(at + Vector3(0, 1.15, 0), Vector3(0.24, 0.45, 0.30), MeshKit.shade(MeshKit.BURLAP, 1.3), 6, 10)
			k.ball(at + Vector3(0, 1.80, 0), Vector3(0.15, 0.18, 0.15), MeshKit.BURLAP, 5, 9))
	for i in range(3): # targets on frames
		out.append(func() -> void:
			var at := Vector3(s.x * 0.5 - 0.8, 0.0, -3.6 + i * 3.6)
			for z in [-0.5, 0.5]:
				k.tube(at + Vector3(0, -0.4, z), at + Vector3(0, 1.9, z), 0.04, 0.04, MeshKit.TIMBER, 5)
			k.box(at + Vector3(-0.05, 1.35, 0), Vector3(0.03, 1.0, 1.0), MeshKit.PAPER)
			k.tube(at + Vector3(-0.075, 1.35, 0), at + Vector3(-0.07, 1.35, 0), 0.34, 0.34, MeshKit.DARK, 16)
			k.tube(at + Vector3(-0.085, 1.35, 0), at + Vector3(-0.08, 1.35, 0), 0.20, 0.20, MeshKit.PAPER, 16))
	out.append(func() -> void: # a wall to climb and a wire to crawl under
		k.box(Vector3(0, 0.9, -s.y * 0.5 + 0.6), Vector3(3.0, 2.2, 0.12), MeshKit.shade(MeshKit.PLANK, 0.8))
		k.sandbags(Vector3(-2.0, 0, s.y * 0.5 - 0.6), Vector3(3.0, 0, s.y * 0.5 - 0.6), 3, rng))
	return out

static func _dump(k: MeshKit, s: Vector2, rng: RandomNumberGenerator) -> Array:
	var w := s.x - 1.5
	return [
		func() -> void:
			for i in range(3):
				k.box(Vector3(-w * 0.35 + i * w * 0.35, 0.05, 0), Vector3(w * 0.30, 0.16, 3.4), MeshKit.shade(MeshKit.PLANK, 0.7)),
		func() -> void:
			for x in [-w * 0.5, 0.0, w * 0.5]:
				for z in [-2.4, 2.4]:
					k.tube(Vector3(x, -0.4, z), Vector3(x, 2.7 if z < 0.0 else 2.3, z), 0.08, 0.07, MeshKit.TIMBER, 6),
		func() -> void:
			var n := 8
			for i in range(n):
				var x0 := -w * 0.5 - 0.4 + (w + 0.8) * i / n
				var x1 := -w * 0.5 - 0.4 + (w + 0.8) * (i + 1) / n
				var s0 := 0.2 * absf(sin(TAU * i / n))
				var s1 := 0.2 * absf(sin(TAU * (i + 1) / n))
				var q: Array[Vector3] = [Vector3(x0, 2.78 - s0, -2.8), Vector3(x1, 2.78 - s1, -2.8), Vector3(x1, 2.24 - s1, 2.9), Vector3(x0, 2.24 - s0, 2.9)]
				k.quad(q[0], q[1], q[2], q[3], MeshKit.CANVAS)
				k.quad(q[3], q[2], q[1], q[0], MeshKit.shade(MeshKit.CANVAS, 0.55)),
		func() -> void:
			for i in range(9):
				k.crate(Vector3(-w * 0.35 + (i % 3) * 0.95, 0.13 + (i / 6) * 0.37, -1.0 + (i / 3 % 2) * 0.62), Vector3(0.82, 0.36, 0.46), rng.randf_range(-0.06, 0.06), Color(0.25, 0.25, 0.15, 0.85)),
		func() -> void:
			for i in range(4):
				var p := Vector3(w * 0.5 + 0.5, 0.0, -1.6 + i * 0.66)
				k.tube(p, p + Vector3(0, 0.88, 0), 0.29, 0.29, MeshKit.OLIVE, 12)
			k.sandbags(Vector3(-w * 0.5, 0, 3.3), Vector3(w * 0.4, 0, 3.3), 3, rng)
	]

## Logs laid side by side over the mud, as far as the crew has come.
func _road(k: MeshKit, b: Dictionary, rng: RandomNumberGenerator) -> void:
	var a: Vector2 = b["a"]
	var z: Vector2 = b["b"]
	var along := (z - a).normalized()
	var yaw := atan2(-along.y, along.x)
	var done := float(b["progress"]) * a.distance_to(z)
	var d := 0.2
	while d < a.distance_to(z):
		var p := a + along * d
		var y: float = SectorSim.terrain.base_height_at(p.x, p.y)
		if d <= done:
			k.push_at(Vector3(p.x, y + 0.03, p.y), yaw + rng.randf_range(-0.03, 0.03))
			k.tube(Vector3(0, 0, -1.9 + rng.randf_range(-0.15, 0.15)), Vector3(0, 0, 1.9 + rng.randf_range(-0.15, 0.15)), 0.15, 0.14, MeshKit.shade(MeshKit.TIMBER, rng.randf_range(0.75, 1.15)), 6)
			k.pop()
			d += 0.36
		else:
			for side in [-1.9, 1.9]:
				var q: Vector2 = p + along.orthogonal() * float(side)
				var y1: float = SectorSim.terrain.base_height_at(q.x, q.y)
				k.tube(Vector3(q.x, y1 - 0.2, q.y), Vector3(q.x, y1 + 0.6, q.y), 0.03, 0.025, MeshKit.PLANK, 5)
			d += 6.0
