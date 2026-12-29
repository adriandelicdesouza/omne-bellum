class_name StructuresView
extends Node3D
## Village, farm, depots, HQ earthworks and roadside clutter, built from SectorLayout.

const LAMP := Color(1.0, 0.72, 0.38)

var _crate_stacks: Dictionary = {}

func build() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 88
	if SectorLayout.STYLE >= 0:
		_build_houses()
		_yards()
	for b in SectorLayout.BUILDINGS if SectorLayout.STYLE < 0 else ([] as Array[Dictionary]):
		var kit := MeshKit.new()
		_raise(kit, b, rng)
		var c: Vector2 = b["c"]
		kit.instance(self, String(b["kind"]), Vector3(c.x, _ground_low(b), c.y), deg_to_rad(float(b["yaw"])))
	_village_clutter(rng)
	_depot(SectorLayout.BACKLINE_DEPOT, 60, rng, true)
	_depot(SectorLayout.FORWARD_DEPOT, 40, rng, false)
	_telegraph_line(rng)
	_dugout_shell(rng)
	_gun_pit(rng)
	SectorSim.logistics_updated.connect(_update_stacks)
	SectorSim.sector_reset.connect(_update_stacks)
	_update_stacks()

## Builds it and returns its colours, so that it can be painted the same from far away.
func _raise(kit: MeshKit, b: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	match String(b["kind"]):
		"church": _church(kit, b, rng)
		"compound", "fort": return _compound(kit, b, rng)
		"block": return _block(kit, b, rng)
		"silo": _silo(kit, b, rng)
		_: return _house(kit, b, rng)
	return {}

const CELL_M: float = 80.0
# assumption: chosen by eye and by triangle count. Measured to the middle of a block of houses CELL_M across
const NEAR_M: float = 190.0

## Hundreds of houses, worked out on all cores. Far away each block of them is one simple mesh, drawn in
## their place.
func _build_houses() -> void:
	var list := SectorLayout.BUILDINGS
	var meshes: Array[ArrayMesh] = []
	meshes.resize(list.size())
	var looks: Array[Dictionary] = []
	looks.resize(list.size())
	MeshKit.outdoor_material() # made once, here, before other threads ask for it
	var work := func(i: int) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 88 + i
		var kit := MeshKit.new()
		looks[i] = _raise(kit, list[i], rng)
		meshes[i] = kit.commit(true)
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(work, list.size(), -1, true))
	var cells := {}
	for i in range(list.size()):
		if list[i]["kind"] in ["church", "fort", "silo"]:
			_stand(list[i], meshes[i]) # landmarks are always drawn whole
			continue
		var key := Vector2i(((list[i]["c"] as Vector2) / CELL_M).floor())
		if not cells.has(key):
			cells[key] = []
		cells[key].append(i)
	var blocks: Array = cells.values()
	var far: Array[ArrayMesh] = []
	far.resize(blocks.size())
	var origins: Array[Vector3] = []
	for key in cells:
		var mid := (Vector2(key) + Vector2(0.5, 0.5)) * CELL_M
		origins.append(Vector3(mid.x, _y(mid) - 50.0, mid.y)) # well below, so the shader's damp foot of a wall stays out of it
	var merge := func(n: int) -> void:
		var kit := MeshKit.new()
		for i in blocks[n]:
			var b: Dictionary = list[i]
			var c: Vector2 = b["c"]
			var rng := RandomNumberGenerator.new()
			rng.seed = i
			kit.push_at(Vector3(c.x, _ground_low(b), c.y) - origins[n], deg_to_rad(float(b["yaw"])))
			_simple(kit, b, looks[i], rng)
			kit.pop()
		far[n] = kit.commit(true)
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(merge, blocks.size(), -1, true))
	for n in range(blocks.size()):
		var away := MeshInstance3D.new()
		away.name = "Block_%d" % n
		away.mesh = far[n]
		away.position = origins[n]
		away.visibility_range_begin = NEAR_M
		add_child(away)
		for i in blocks[n]:
			var mi := _stand(list[i], meshes[i])
			mi.visibility_parent = mi.get_path_to(away) # drawn only while the block is not

func _stand(b: Dictionary, mesh: ArrayMesh) -> MeshInstance3D:
	var c: Vector2 = b["c"]
	var mi := MeshInstance3D.new()
	mi.name = String(b["kind"])
	mi.mesh = mesh
	mi.position = Vector3(c.x, _ground_low(b), c.y)
	mi.rotation.y = deg_to_rad(float(b["yaw"]))
	add_child(mi)
	return mi

## A flat piece of wall or a window on the side of a house that looks along `yaw`, `out` metres from the middle.
func _pane(kit: MeshKit, yaw: float, out: float, x: float, wide: float, low: float, high: float, color: Color) -> void:
	kit.push_at(Vector3.ZERO, yaw)
	var h := wide * 0.5
	kit.quad(Vector3(x - h, high, out), Vector3(x + h, high, out), Vector3(x + h, low, out), Vector3(x - h, low, out), color)
	kit.pop()

## The same building in a few dozen triangles: walls, roof and dark windows where the real ones are.
func _simple(kit: MeshKit, b: Dictionary, look: Dictionary, rng: RandomNumberGenerator) -> void:
	var s: Vector2 = b["s"]
	var h := float(b["h"])
	var wall: Color = look["wall"]
	var broken: float = look["broken"]
	var kind := String(b["kind"])
	var half := s * 0.5 + Vector2(0.21, 0.21)
	kit.pattern = MeshKit.Pattern.MASONRY
	var floors := maxi(2, int(h / 3.1))
	var top := float(look.get("top", floors)) * h / floors if kind == "block" else h + (0.55 if kind == "compound" else 0.0)
	for side in range(4):
		var yaw := side * PI * 0.5
		var wide := s.x if side % 2 == 0 else s.y
		var out := half.y if side % 2 == 0 else half.x
		if broken > 0.0 and kind != "block": # a jagged wall, seen from both sides
			for k in range(4):
				var high := top * (1.0 - broken * rng.randf() * 0.95)
				var x := wide * ((k + 0.5) / 4.0 - 0.5)
				_pane(kit, yaw, out, x, wide / 4.0, 0.0, high, wall)
				_pane(kit, yaw + PI, -out, -x, wide / 4.0, 0.0, high, MeshKit.shade(wall, 0.8))
		else:
			_pane(kit, yaw, out, 0.0, wide + 0.42, 0.0, top, wall)
		if kind == "block":
			if side % 2 == 1:
				continue
			var bays := maxi(2, int(s.x / 3.2))
			for f in range(int(look["top"])):
				for i in range(bays):
					_pane(kit, yaw, out + 0.03, s.x * ((i + 0.5) / bays - 0.5) + 0.3, s.x / bays - 0.6, f * h / floors + 1.0, (f + 1) * h / floors - 0.5, MeshKit.DARK)
			continue
		if kind == "compound":
			_pane(kit, yaw, out + 0.03, 0.0, 1.3 if side == 0 else 0.5, 0.0 if side == 0 else 1.6, minf(2.2, h * (1.0 - broken)), MeshKit.DARK)
			continue
		if kind == "barn":
			if side == 0:
				_pane(kit, yaw, out + 0.03, 0.0, 2.6, 0.0, minf(3.1, h * (1.0 - broken)), look["frame"])
			continue
		var n := int(s.x / 2.9) if side % 2 == 0 else 1
		for i in range(n):
			var x := wide * ((i + 0.5) / n - 0.5)
			var door := side == 0 and i == n / 2
			_pane(kit, yaw, out + 0.03, x, 1.0, 0.0 if door else 0.95, 2.15, look["frame"] if door else MeshKit.DARK)
			if broken <= 0.0 and side % 2 == 0:
				_pane(kit, yaw, out + 0.03, x, 1.8, 3.3, 4.5, look["frame"])
				_pane(kit, yaw, out + 0.05, x, 0.9, 3.33, 4.47, MeshKit.DARK)
	if kind in ["block", "compound"]:
		if kind == "block" or broken <= 0.0:
			var y := top if kind == "block" else h + 0.08
			kit.quad(Vector3(-half.x, y, -half.y), Vector3(half.x, y, -half.y), Vector3(half.x, y, half.y), Vector3(-half.x, y, half.y), MeshKit.shade(wall, 0.9))
		return
	if broken > 0.0:
		return
	var rise := s.y * 0.42
	kit.push_at(Vector3(0.0, h, 0.0), PI * 0.5)
	for z in [-half.x, half.x]:
		for turn in [1.0, -1.0]:
			kit.tri(Vector3(-half.y * turn, 0.0, z), Vector3(0.0, rise, z), Vector3(half.y * turn, 0.0, z), wall)
	kit.pattern = MeshKit.Pattern.SLATES
	kit.gable(Vector3(s.y, rise, s.x), 0.35, look["roof"])
	kit.pop()
	if kind == "house":
		kit.pattern = MeshKit.Pattern.MASONRY
		kit.box(Vector3(s.x * 0.36, h + rise * 0.95, 0.0), Vector3(0.75, 1.9, 0.6), MeshKit.shade(MeshKit.STONE, 0.8))

## Churchyards with their stones, and supply yards with what the army leaves standing about.
func _yards() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 89
	for y in SectorLayout.YARDS:
		var kit := MeshKit.new()
		var half: Vector2 = y["s"] * 0.5
		var yaw := deg_to_rad(float(y["yaw"]))
		var spot := func(local: Vector2) -> Vector3:
			var p: Vector2 = y["c"] + local.rotated(-yaw)
			return Vector3(p.x, _y(p), p.y)
		if y["kind"] == "cemetery":
			for x in range(int(half.x / 1.6) - 1):
				for z in range(int(half.y / 2.0) - 1):
					if absi(x * 2 - int(half.x / 1.6) + 1) < 2 or rng.randf() < 0.18:
						continue # the path down the middle, and gaps
					var at: Vector3 = spot.call(Vector2(-half.x + 3.6 + x * 3.2 + rng.randf_range(-0.2, 0.2), -half.y + 4.0 + z * 4.0))
					var stone := MeshKit.shade(MeshKit.STONE, rng.randf_range(0.7, 1.1))
					kit.push_at(at, yaw + rng.randf_range(-0.08, 0.08), 0.0, rng.randf_range(-0.08, 0.08))
					if rng.randf() < 0.45:
						kit.box(Vector3(0.0, 0.55, 0.0), Vector3(0.16, 1.3, 0.14), stone)
						kit.box(Vector3(0.0, 0.85, 0.0), Vector3(0.62, 0.15, 0.13), stone)
					else:
						kit.box(Vector3(0.0, 0.42, 0.0), Vector3(0.66, 1.0, 0.16), stone, 0.0, 0.08)
					kit.box(Vector3(0.0, 0.06, 1.1), Vector3(0.85, 0.22, 1.9), MeshKit.shade(stone, 0.85))
					kit.pop()
		else:
			for _i in range(16):
				var at: Vector3 = spot.call(Vector2(rng.randf_range(-half.x + 4.0, half.x - 4.0), (half.y - rng.randf_range(2.5, 5.0)) * (1.0 if rng.randf() < 0.5 else -1.0)))
				if rng.randf() < 0.55:
					for k in range(rng.randi_range(2, 7)):
						kit.box(at + Vector3((k % 3) * 0.95 - 0.9, 0.28 + (k / 3) * 0.56, 0.0).rotated(Vector3.UP, yaw), Vector3(0.9, 0.54, 0.62), MeshKit.shade(MeshKit.TIMBER, rng.randf_range(0.8, 1.15)), yaw + rng.randf_range(-0.06, 0.06))
				else:
					for k in range(rng.randi_range(3, 8)):
						var p := at + Vector3((k % 4) * 0.66, 0.0, (k / 4) * 0.66).rotated(Vector3.UP, yaw)
						kit.tube(p, p + Vector3(0.0, 0.88, 0.0), 0.29, 0.29, MeshKit.OLIVE, 10)
		kit.instance(self, String(y["kind"]).capitalize())

func _y(p: Vector2) -> float:
	return SectorSim.terrain.base_height_at(p.x, p.y)

func _ground_low(b: Dictionary) -> float:
	var c: Vector2 = b["c"]
	var half: Vector2 = b["s"] * 0.5
	var low := INF
	for k in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		low = minf(low, _y(c + (half * k).rotated(-deg_to_rad(float(b["yaw"])))))
	return low - 0.1

# ------------------------------------------------------------------ houses

## Wall from a to b with openings given as [centre along wall, width, sill height, head height].
func _wall(kit: MeshKit, a: Vector3, b: Vector3, h: float, color: Color, openings: Array, broken: float, rng: RandomNumberGenerator, frame: Color) -> void:
	var length := a.distance_to(b)
	var dir := (b - a) / length
	var yaw := atan2(-dir.z, dir.x)
	kit.push_at(a, yaw)
	var x := 0.0
	var spans := openings.duplicate()
	spans.append([length + 10.0, 0.0, 0.0, 0.0])
	for o in spans:
		var left := minf(length, float(o[0]) - float(o[1]) * 0.5)
		while x < left - 0.01:
			var w := minf(left - x, 1.1 if broken > 0.0 else 100.0)
			var top := h * (1.0 - broken * rng.randf() * 0.95)
			kit.box(Vector3(x + w * 0.5, top * 0.5, 0.0), Vector3(w + 0.004, top, 0.42), MeshKit.shade(color, rng.randf_range(0.94, 1.04)))
			x += w
		if float(o[1]) <= 0.0:
			break
		var cx := float(o[0])
		var ow := float(o[1])
		var sill := float(o[2])
		var head := minf(float(o[3]), h)
		if sill > 0.0:
			kit.box(Vector3(cx, sill * 0.5, 0.0), Vector3(ow, sill, 0.42), color)
			kit.box(Vector3(cx, sill, 0.05), Vector3(ow + 0.24, 0.10, 0.56), MeshKit.shade(MeshKit.STONE, 0.85))
		if h * (1.0 - broken) > head:
			kit.box(Vector3(cx, (h + head) * 0.5, 0.0), Vector3(ow, h - head, 0.42), color)
			kit.box(Vector3(cx, head + 0.09, 0.03), Vector3(ow + 0.30, 0.20, 0.50), MeshKit.shade(MeshKit.STONE, 0.9))
		# Dark room behind the glass, with shutters or a plank door
		kit.box(Vector3(cx, (sill + head) * 0.5, -0.05), Vector3(ow, head - sill, 0.06), MeshKit.DARK)
		if sill > 0.0:
			kit.box(Vector3(cx, (sill + head) * 0.5, 0.0), Vector3(0.06, head - sill, 0.10), frame)
			kit.box(Vector3(cx, sill + (head - sill) * 0.55, 0.0), Vector3(ow, 0.06, 0.10), frame)
			for side in [-1.0, 1.0]:
				if rng.randf() > broken * 0.7 + 0.08:
					kit.box(Vector3(cx + side * (ow * 0.75 + 0.03), (sill + head) * 0.5, 0.25), Vector3(ow * 0.48, head - sill + 0.05, 0.05), frame, rng.randf_range(-0.08, 0.08) * side)
		else:
			kit.box(Vector3(cx, head * 0.5, 0.06), Vector3(ow * 0.94, head, 0.07), MeshKit.shade(frame, 0.7))
		x = cx + ow * 0.5
	kit.pop()

func _house(kit: MeshKit, b: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	kit.pattern = MeshKit.Pattern.MASONRY
	var s: Vector2 = b["s"]
	var h := float(b["h"])
	var dmg := float(b["dmg"])
	var barn: bool = b["kind"] == "barn"
	var broken := clampf((dmg - 0.35) * 1.2, 0.0, 0.75)
	var color := MeshKit.shade(MeshKit.STONE if barn or rng.randf() < 0.55 else MeshKit.PLASTER, rng.randf_range(0.8, 1.05))
	var frame: Color = [Color(0.20, 0.25, 0.26, 0.8), Color(0.24, 0.13, 0.09, 0.8), Color(0.26, 0.27, 0.22, 0.8)][rng.randi() % 3]
	var hx := s.x * 0.5
	var hz := s.y * 0.5
	for side in [1.0, -1.0]:
		var openings: Array = []
		if barn:
			openings = [[s.x * 0.5, 2.6, 0.0, 3.1]] if side > 0.0 else []
		else:
			var n := int(s.x / 2.9)
			for i in range(n):
				var cx := s.x * (i + 0.5) / n
				openings.append([cx, 1.05, 0.0, 2.15] if i == n / 2 and side > 0.0 else [cx, 0.95, 0.95, 2.2])
		_wall(kit, Vector3(-hx * side, 0.0, hz * side), Vector3(hx * side, 0.0, hz * side), h, color, openings, broken, rng, frame)
		_wall(kit, Vector3(hx * side, 0.0, hz * side), Vector3(hx * side, 0.0, -hz * side), h, color, [] if barn else [[s.y * 0.5, 0.9, 1.0, 2.2]], broken, rng, frame)
	if not barn and broken <= 0.0:
		# Upper windows as shuttered recesses
		var n2 := int(s.x / 2.9)
		for i in range(n2):
			for side in [1.0, -1.0]:
				var cx := -hx + s.x * (i + 0.5) / n2
				kit.box(Vector3(cx, 3.9, side * (hz + 0.20)), Vector3(0.9, 1.15, 0.06), MeshKit.DARK)
				for k in [-1.0, 1.0]:
					kit.box(Vector3(cx + k * 0.68, 3.9, side * (hz + 0.24)), Vector3(0.44, 1.2, 0.05), frame)
	var rise := s.y * 0.42
	# Roof ridge runs along the long side
	kit.push_at(Vector3(0.0, h, 0.0), PI * 0.5)
	var roof := MeshKit.shade(MeshKit.SLATE if not barn else Color(0.23, 0.14, 0.10, 0.85), rng.randf_range(0.85, 1.15))
	if broken <= 0.0:
		kit.pattern = MeshKit.Pattern.SLATES
		kit.gable(Vector3(s.y, rise, s.x), 0.35, roof)
		kit.pattern = MeshKit.Pattern.MASONRY
		for z in [-hx, hx]:
			kit.tri(Vector3(-hz, 0, z), Vector3(0, rise, z), Vector3(hz, 0, z), color)
			kit.tri(Vector3(hz, 0, z), Vector3(0, rise, z), Vector3(-hz, 0, z), color)
	else:
		# Shelled: bare rafters and a surviving strip of slate
		var z := -hx + 0.4
		while z < hx:
			if rng.randf() > broken * 0.7:
				for side in [-1.0, 1.0]:
					if rng.randf() > broken * 0.5:
						kit.tube(Vector3(side * hz, 0.0, z), Vector3(0.0, rise, z), 0.09, 0.08, MeshKit.shade(MeshKit.TIMBER, 0.7), 5)
			z += 0.85
		if rng.randf() > broken * 0.6:
			kit.push_at(Vector3(0.0, 0.0, hx * 0.62))
			kit.pattern = MeshKit.Pattern.SLATES
			kit.gable(Vector3(s.y, rise, s.x * 0.3), 0.3, roof)
			kit.pattern = MeshKit.Pattern.MASONRY
			kit.pop()
	kit.pop()
	if not barn and dmg < 0.7:
		kit.box(Vector3(hx * 0.72, h + rise * 0.95, 0.0), Vector3(0.75, 1.9, 0.6), MeshKit.shade(MeshKit.STONE, 0.8))
	if dmg > 0.5:
		for _i in range(int(70 * dmg)):
			var p := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.4, 1.15) * Vector2(hx, hz)
			var r := rng.randf_range(0.12, 0.5)
			kit.box(Vector3(p.x, r * 0.35 + rng.randf() * 0.5 * (1.0 - p.length() / (hx + 2.0)), p.y), Vector3(r * 1.5, r, r * 1.1), MeshKit.shade(color, rng.randf_range(0.6, 1.0)), rng.randf() * PI, 0.2)
		for _i in range(4):
			var q := Vector3(rng.randf_range(-hx, hx), 0.3, rng.randf_range(-hz, hz))
			kit.tube(q, q + Vector3(rng.randf_range(-3, 3), rng.randf_range(0.5, 2.2), rng.randf_range(-2, 2)), 0.11, 0.10, MeshKit.shade(MeshKit.TIMBER, 0.6), 5)
	return {"wall": color, "roof": roof, "frame": frame, "broken": broken}

func _church(kit: MeshKit, b: Dictionary, rng: RandomNumberGenerator) -> void:
	kit.pattern = MeshKit.Pattern.MASONRY
	var s: Vector2 = b["s"]
	var h := float(b["h"])
	var hx := s.x * 0.5
	var hz := s.y * 0.5
	var color := MeshKit.shade(MeshKit.STONE, 0.92)
	var glass := Color(0.10, 0.12, 0.14, 0.3)
	for side in [1.0, -1.0]:
		var windows: Array = []
		for i in range(5):
			windows.append([s.y * (i + 0.5) / 5.0, 1.1, 1.8, 5.6])
		_wall(kit, Vector3(hx * side, 0, hz * side), Vector3(hx * side, 0, -hz * side), h, color, windows, 0.0, rng, glass)
		_wall(kit, Vector3(-hx * side, 0, hz * side), Vector3(hx * side, 0, hz * side), h, color, [], 0.0, rng, glass)
		for i in range(6):
			kit.box(Vector3(side * (hx + 0.45), h * 0.40, -hz + s.y * i / 5.0), Vector3(0.9, h * 0.8, 0.7), color, 0.0, 0.25)
	kit.push_at(Vector3(0, h, 0))
	kit.pattern = MeshKit.Pattern.SLATES
	kit.gable(Vector3(s.x, 6.0, s.y), 0.35, MeshKit.SLATE)
	kit.pattern = MeshKit.Pattern.MASONRY
	for z in [-hz, hz]:
		kit.tri(Vector3(-hx, 0, z), Vector3(0, 6.0, z), Vector3(hx, 0, z), color)
		kit.tri(Vector3(hx, 0, z), Vector3(0, 6.0, z), Vector3(-hx, 0, z), color)
	kit.pop()
	# Tower at the west end, belfry holed by shellfire
	var tz := -hz - 2.4
	kit.box(Vector3(0, 8.0, tz), Vector3(5.6, 16.0, 5.6), color, 0.0, 0.04)
	for y in [5.5, 11.0, 15.9]:
		kit.box(Vector3(0, y, tz), Vector3(5.95, 0.35, 5.95), MeshKit.shade(color, 0.85))
	for d in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, -1), Vector3(0, 0, 1)]:
		var yaw := atan2(d.x, d.z)
		kit.box(Vector3(0, 13.4, tz) + d * 2.73, Vector3(1.5, 3.2, 0.2), MeshKit.DARK, yaw)
		for k in range(5):
			kit.box(Vector3(0, 12.2 + k * 0.6, tz) + d * 2.80, Vector3(1.5, 0.12, 0.25), MeshKit.shade(MeshKit.TIMBER, 0.8), yaw)
	kit.box(Vector3(0, 1.5, tz - 2.78), Vector3(1.9, 3.0, 0.2), MeshKit.shade(MeshKit.TIMBER, 0.6))
	var top := Vector3(0, 25.5, tz)
	var c: Array[Vector3] = [Vector3(-2.9, 16, tz - 2.9), Vector3(2.9, 16, tz - 2.9), Vector3(2.9, 16, tz + 2.9), Vector3(-2.9, 16, tz + 2.9)]
	for i in range(4):
		kit.tri(c[i], c[(i + 1) % 4], top, MeshKit.SLATE)
	kit.box(top + Vector3(0, 0.7, 0), Vector3(0.12, 1.6, 0.12), MeshKit.STEEL)
	kit.box(top + Vector3(0, 0.95, 0), Vector3(0.12, 0.12, 0.8), MeshKit.STEEL)
	for _i in range(40):
		var r := rng.randf_range(0.15, 0.6)
		kit.box(Vector3(hx + rng.randf_range(0.2, 3.5), r * 0.3, rng.randf_range(-hz, 0.0)), Vector3(r * 1.4, r, r), MeshKit.shade(color, rng.randf_range(0.6, 1.0)), rng.randf() * PI)

## Mud-brick farm: thick blank walls, a flat roof with a parapet and, on a fort, corner towers.
func _compound(kit: MeshKit, b: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	kit.pattern = MeshKit.Pattern.MASONRY
	var s: Vector2 = b["s"]
	var h := float(b["h"]) * (1.35 if b["kind"] == "fort" else 1.0)
	var broken := clampf((float(b["dmg"]) - 0.35) * 1.2, 0.0, 0.75)
	var mud := MeshKit.shade(Color(0.47, 0.37, 0.25, 0.97), rng.randf_range(0.85, 1.08))
	var frame := Color(0.20, 0.15, 0.10, 0.9)
	var hx := s.x * 0.5
	var hz := s.y * 0.5
	for side in [1.0, -1.0]:
		var openings: Array = [[s.x * 0.5, 1.3, 0.0, 2.1]] if side > 0.0 else [[s.x * 0.3, 0.5, 1.6, 2.2], [s.x * 0.7, 0.5, 1.6, 2.2]]
		_wall(kit, Vector3(-hx * side, 0.0, hz * side), Vector3(hx * side, 0.0, hz * side), h, mud, openings, broken, rng, frame)
		_wall(kit, Vector3(hx * side, 0.0, hz * side), Vector3(hx * side, 0.0, -hz * side), h, mud, [[s.y * 0.5, 0.5, 1.6, 2.2]], broken, rng, frame)
		kit.box(Vector3(0.0, h + 0.25, side * hz), Vector3(s.x + 0.5, 0.6, 0.45), mud, 0.0, 0.1)
		kit.box(Vector3(side * hx, h + 0.25, 0.0), Vector3(0.45, 0.6, s.y + 0.5), mud, 0.0, 0.1)
	if broken <= 0.0:
		kit.box(Vector3(0.0, h - 0.05, 0.0), Vector3(s.x, 0.25, s.y), MeshKit.shade(mud, 0.9))
		for i in range(int(s.x / 1.1)):
			kit.tube(Vector3(-hx + 0.6 + i * 1.1, h - 0.3, -hz - 0.35), Vector3(-hx + 0.6 + i * 1.1, h - 0.3, hz + 0.35), 0.09, 0.09, MeshKit.shade(MeshKit.TIMBER, 0.8), 6)
	else:
		_rubble(kit, mud, Vector2(hx, hz), float(b["dmg"]), rng)
	if b["kind"] == "fort":
		for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
			var at: Vector2 = corner * Vector2(hx, hz)
			kit.tube(Vector3(at.x, -0.3, at.y), Vector3(at.x, h + 2.6, at.y), 2.0, 1.6, mud, 12)
			for i in range(8):
				var a := TAU * i / 8.0
				kit.box(Vector3(at.x + cos(a) * 1.5, h + 2.85, at.y + sin(a) * 1.5), Vector3(0.5, 0.6, 0.35), mud, -a)
	return {"wall": mud, "broken": broken}

## Concrete flats of several floors, with whole bays torn open where they were shelled.
func _block(kit: MeshKit, b: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	kit.pattern = MeshKit.Pattern.MASONRY
	var s: Vector2 = b["s"]
	var h := float(b["h"])
	var dmg := float(b["dmg"])
	var hx := s.x * 0.5
	var hz := s.y * 0.5
	var concrete := MeshKit.shade(Color(0.42, 0.41, 0.39, 0.93), rng.randf_range(0.75, 1.1))
	var floors := maxi(2, int(h / 3.1))
	var floor_h := h / floors
	var top := floors - (int(dmg * floors * 0.6) if dmg > 0.3 else 0)
	var bays := maxi(2, int(s.x / 3.2))
	var bay := s.x / bays
	_wall(kit, Vector3(-hx, 0, hz), Vector3(hx, 0, hz), floor_h, concrete, [[s.x * 0.5, 1.4, 0.0, 2.3]], 0.0, rng, MeshKit.DARK)
	_wall(kit, Vector3(hx, 0, -hz), Vector3(-hx, 0, -hz), floor_h, concrete, [[s.x * 0.3, 1.2, 1.0, 2.3], [s.x * 0.7, 1.2, 1.0, 2.3]], 0.0, rng, MeshKit.DARK)
	for side in [-1.0, 1.0]:
		kit.box(Vector3(side * hx, floor_h * 0.5, 0.0), Vector3(0.4, floor_h, s.y), concrete)
	for f in range(1, floors):
		var y := f * floor_h
		if f <= top:
			kit.box(Vector3(0.0, y, 0.0), Vector3(s.x, 0.25, s.y), MeshKit.shade(concrete, 0.8))
		for side in [-1.0, 1.0]:
			if f < top or rng.randf() > dmg:
				kit.box(Vector3(side * hx, y + floor_h * 0.5, 0.0), Vector3(0.35, floor_h, s.y), concrete)
			for i in range(bays):
				if f >= top and rng.randf() < 0.75 or rng.randf() < dmg * 0.45:
					continue # shot away: the floor behind shows
				var x := -hx + (i + 0.5) * bay
				kit.box(Vector3(x, y + 0.5, side * hz), Vector3(bay, 1.0, 0.3), concrete)
				kit.box(Vector3(x, y + floor_h - 0.25, side * hz), Vector3(bay, 0.5, 0.3), concrete)
				kit.box(Vector3(x - bay * 0.5 + 0.3, y + floor_h * 0.5, side * hz), Vector3(0.6, floor_h, 0.3), concrete)
				kit.box(Vector3(x + 0.3, y + 1.8, side * (hz - 0.12)), Vector3(bay - 0.6, 1.7, 0.05), Color(0.05, 0.06, 0.07, 0.35))
	if dmg < 0.35:
		kit.box(Vector3(0.0, h, 0.0), Vector3(s.x + 0.5, 0.35, s.y + 0.5), MeshKit.shade(concrete, 0.9))
		kit.box(Vector3(hx * 0.4, h + 1.0, 0.0), Vector3(3.0, 1.9, 2.4), MeshKit.shade(concrete, 0.8))
	else:
		_rubble(kit, concrete, Vector2(hx + 2.0, hz + 2.0), dmg, rng)
	return {"wall": concrete, "broken": 0.0, "top": top}

## Grain store: a row of concrete cylinders with a head house on top.
func _silo(kit: MeshKit, b: Dictionary, rng: RandomNumberGenerator) -> void:
	kit.pattern = MeshKit.Pattern.MASONRY
	var s: Vector2 = b["s"]
	var h := float(b["h"])
	var grey := MeshKit.shade(Color(0.50, 0.49, 0.45, 0.92), rng.randf_range(0.85, 1.05))
	var r := s.x * 0.26
	for ix in [-1.0, 1.0]:
		for i in range(maxi(2, int(s.y / (r * 2.0)))):
			var z := -s.y * 0.5 + r + i * r * 2.0
			kit.tube(Vector3(ix * r, -0.3, z), Vector3(ix * r, h, z), r, r, MeshKit.shade(grey, rng.randf_range(0.92, 1.05)), 18)
	kit.box(Vector3(0.0, h + 1.4, 0.0), Vector3(s.x * 0.55, 2.8, s.y * 0.96), MeshKit.shade(grey, 0.85))
	kit.box(Vector3(0.0, 1.8, s.y * 0.5 + 1.6), Vector3(s.x * 0.8, 3.6, 3.4), MeshKit.shade(grey, 0.75))
	kit.box(Vector3(0.0, 1.3, s.y * 0.5 + 3.32), Vector3(2.4, 2.6, 0.06), MeshKit.DARK)

func _rubble(kit: MeshKit, color: Color, half: Vector2, dmg: float, rng: RandomNumberGenerator) -> void:
	for _i in range(int(80 * dmg)):
		var p := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.5, 1.15) * half
		var r := rng.randf_range(0.15, 0.7)
		kit.box(Vector3(p.x, r * 0.3, p.y), Vector3(r * 1.6, r, r * 1.1), MeshKit.shade(color, rng.randf_range(0.6, 1.0)), rng.randf() * PI, 0.2)

# ------------------------------------------------------------------ clutter

## Street furniture for a sector that wasn't laid out by hand: walls along the road, posts, a wreck.
func _made_clutter(rng: RandomNumberGenerator) -> void:
	var kit := MeshKit.new()
	var goal := SectorLayout.VILLAGE
	var mid := SectorLayout.road_project(goal)
	for i in range(-4, 6):
		for side in [-1.0, 1.0]:
			var p := SectorLayout.road_point(mid + i * 13.0 + rng.randf_range(-3.0, 3.0))
			var q := SectorLayout.road_point(mid + i * 13.0 + 8.0)
			var off: Vector2 = (q - p).normalized().orthogonal() * float(side) * 7.4
			if rng.randf() < 0.5 and SectorSim.terrain.obstacle_at((p + off).x, (p + off).y) == SectorTerrain.Obstacle.NONE and SectorSim.terrain.obstacle_at((q + off).x, (q + off).y) == SectorTerrain.Obstacle.NONE:
				_stone_wall(kit, p + off, q + off, rng)
	for off in [-9.0, 9.0, 16.0]:
		var p := SectorLayout.road_point(mid - 64.0) + Vector2(0.0, off)
		var g := _y(p)
		kit.sandbags(Vector3(p.x, g, p.y - 1.8), Vector3(p.x, g, p.y + 1.8), 5, rng)
		kit.sandbags(Vector3(p.x + 0.3, g, p.y - 1.9), Vector3(p.x + 1.9, g, p.y - 1.9), 4, rng)
	var w := SectorLayout.road_point(mid - 190.0) + Vector2(0.0, 7.0)
	kit.push_at(Vector3(w.x, _y(w) - 0.40, w.y), rng.randf_range(0.4, 2.4), 0.06, 0.12)
	VehicleView.add_truck(kit, true)
	kit.pop()
	kit.instance(self, "VillageClutter")

func _village_clutter(rng: RandomNumberGenerator) -> void:
	if SectorLayout.ID != SectorLayout.NORMANDY["id"]:
		_made_clutter(rng)
		return
	var kit := MeshKit.new()
	# Low stone walls beside the street
	for seg in [[Vector2(590, 17), Vector2(598, 17)], [Vector2(612, -4), Vector2(618, -4)], [Vector2(630, -8), Vector2(636, -8)], [Vector2(655, 20), Vector2(662, 19)], [Vector2(678, 12), Vector2(688, 10)], [Vector2(648, -9), Vector2(656, -10)], [Vector2(706, 8), Vector2(722, 5)]]:
		_stone_wall(kit, seg[0], seg[1], rng)
	# Market cross
	var c := Vector2(650, 14)
	var y := _y(c)
	kit.box(Vector3(c.x, y + 0.2, c.y), Vector3(2.2, 0.4, 2.2), MeshKit.STONE)
	kit.box(Vector3(c.x, y + 0.6, c.y), Vector3(1.3, 0.4, 1.3), MeshKit.STONE)
	kit.box(Vector3(c.x, y + 2.3, c.y), Vector3(0.28, 3.0, 0.28), MeshKit.STONE)
	kit.box(Vector3(c.x, y + 3.2, c.y), Vector3(0.24, 0.26, 1.1), MeshKit.STONE)
	# Enemy sandbag posts facing west across the road
	for p in [Vector2(584, 13), Vector2(585, -5), Vector2(596, 20)]:
		var g := _y(p)
		kit.sandbags(Vector3(p.x, g, p.y - 1.8), Vector3(p.x, g, p.y + 1.8), 5, rng)
		kit.sandbags(Vector3(p.x + 0.3, g, p.y - 1.9), Vector3(p.x + 1.9, g, p.y - 1.9), 4, rng)
	# Burnt-out lorry in the lane between the lines
	var w := Vector2(398, 8)
	# Its wheels are gone, so the chassis (0.3 to 0.5 m up on a whole truck) lies in the mud
	kit.push_at(Vector3(w.x, _y(w) - 0.40, w.y), 0.9, 0.06, 0.12)
	VehicleView.add_truck(kit, true)
	kit.pop()
	kit.instance(self, "VillageClutter")

func _stone_wall(kit: MeshKit, a: Vector2, b: Vector2, rng: RandomNumberGenerator) -> void:
	var n := maxi(1, int(a.distance_to(b) / 1.2))
	for i in range(n):
		var p := a.lerp(b, (i + 0.5) / n)
		var h := rng.randf_range(0.85, 1.2)
		var dir := (b - a).normalized()
		kit.box(Vector3(p.x, _y(p) + h * 0.5 - 0.1, p.y), Vector3(1.24, h, 0.42), MeshKit.shade(MeshKit.STONE, rng.randf_range(0.75, 1.0)), atan2(-dir.y, dir.x))

func _telegraph_line(rng: RandomNumberGenerator) -> void:
	var kit := MeshKit.new()
	var s := 30.0
	var last := Vector3.INF
	while s < SectorLayout.road_length() - 20.0:
		var p := SectorLayout.road_point(s)
		var ahead := SectorLayout.road_point(s + 2.0)
		var dir := (ahead - p).normalized()
		var side := dir.orthogonal()
		var at := p + side * 6.0
		var in_no_mans_land := p.x > SectorLayout.ALPHA_START.x + 17.0 and p.x < SectorLayout.EAST_1_START.x + 8.0
		if SectorSim.terrain.obstacle_at(at.x, at.y) != SectorTerrain.Obstacle.BUILDING and at.distance_to(SectorLayout.HQ) > 24.0 and SectorSim.terrain.surface_at(at.x, at.y) != SectorTerrain.Surface.WATER:
			var y := _y(at)
			var tilt := rng.randf_range(-0.04, 0.04) * (6.0 if in_no_mans_land else 1.0)
			var top := Vector3(at.x + tilt * 7.0, y + 6.6, at.y)
			if in_no_mans_land and rng.randf() < 0.4:
				kit.tube(Vector3(at.x, y - 0.2, at.y), Vector3(at.x, y + 2.1, at.y), 0.12, 0.11, MeshKit.shade(MeshKit.TIMBER, 0.7), 6)
				kit.tube(Vector3(at.x + 0.3, y + 0.2, at.y), Vector3(at.x + 4.5, y + 0.3, at.y + 1.0), 0.11, 0.09, MeshKit.shade(MeshKit.TIMBER, 0.7), 6)
				last = Vector3.INF
			else:
				kit.tube(Vector3(at.x, y - 0.3, at.y), top, 0.13, 0.09, MeshKit.shade(MeshKit.TIMBER, 0.8), 6)
				kit.box(top - Vector3(0, 0.5, 0), Vector3(0.10, 0.10, 1.6), MeshKit.TIMBER, atan2(-dir.y, dir.x))
				if last != Vector3.INF:
					for off in [-0.7, 0.7]:
						var o: Vector3 = Vector3(side.x, 0.0, side.y) * off - Vector3(0, 0.42, 0)
						var prev: Vector3 = last + o
						for k in range(1, 9):
							var t := k / 8.0
							var q: Vector3 = last.lerp(top, t) + o - Vector3(0, 1.4 * 4.0 * t * (1.0 - t), 0)
							kit.tube(prev, q, 0.012, 0.012, MeshKit.DARK, 3, false)
							prev = q
				last = top
		s += 38.0
	var mi := kit.instance(self, "TelegraphLine")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _depot(at: Vector2, capacity: int, rng: RandomNumberGenerator, big: bool) -> void:
	var kit := MeshKit.new()
	# Tarpaulin shelter over the stacks
	var w := 11.0 if big else 7.5
	for x in [-w * 0.5, 0.0, w * 0.5]:
		for z in [-2.6, 2.6]:
			kit.tube(Vector3(x, -0.4, z), Vector3(x, 2.9 if z < 0.0 else 2.4, z), 0.09, 0.08, MeshKit.TIMBER, 6)
	var n := 10
	for i in range(n):
		var x0 := -w * 0.5 - 0.4 + (w + 0.8) * i / n
		var x1 := -w * 0.5 - 0.4 + (w + 0.8) * (i + 1) / n
		var sag0 := 0.22 * absf(sin(TAU * i / n))
		var sag1 := 0.22 * absf(sin(TAU * (i + 1) / n))
		var a := Vector3(x0, 2.98 - sag0, -3.0)
		var b := Vector3(x1, 2.98 - sag1, -3.0)
		var c := Vector3(x1, 2.36 - sag1, 3.2)
		var d := Vector3(x0, 2.36 - sag0, 3.2)
		kit.quad(a, b, c, d, MeshKit.CANVAS)
		kit.quad(d, c, b, a, MeshKit.shade(MeshKit.CANVAS, 0.55))
	for i in range(8 if big else 5):
		var p := Vector3(w * 0.5 + 1.2 + (i % 3) * 0.66, 0.0, -2.2 + (i / 3) * 0.68)
		kit.tube(p, p + Vector3(0, 0.88, 0), 0.29, 0.29, MeshKit.OLIVE, 12)
	kit.sandbags(Vector3(-w * 0.5 - 0.6, 0, 3.9), Vector3(w * 0.5 - 1.0, 0, 3.9), 4, rng)
	for i in range(3):
		kit.box(Vector3(-w * 0.35 + i * w * 0.35, 0.07, 0.0), Vector3(w * 0.30, 0.14, 3.6), MeshKit.shade(MeshKit.PLANK, 0.7))
	kit.instance(self, "Depot", Vector3(at.x, _y(at), at.y))
	# Ammunition crates, one per crate actually in stock
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = crate_mesh()
	mm.instance_count = capacity
	for i in range(capacity):
		var layer := i % 4
		var column := i / 4
		var cx := -w * 0.42 + (column / 3) * 0.95
		var cz := -1.1 + (column % 3) * 0.62
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, rng.randf_range(-0.05, 0.05)), Vector3(at.x + cx, _y(at) + 0.14 + layer * 0.37, at.y + cz)))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	add_child(node)
	_crate_stacks["backline" if big else "forward"] = mm

## The same box in the dumps and in a man's arms.
static var _one_crate: Mesh

static func crate_mesh() -> Mesh:
	if _one_crate == null:
		var crate := MeshKit.new()
		crate.crate(Vector3.ZERO, Vector3(0.82, 0.36, 0.46), 0.0, Color(0.25, 0.25, 0.15, 0.85))
		_one_crate = crate.commit()
	return _one_crate

func _update_stacks() -> void:
	_crate_stacks["backline"].visible_instance_count = clampi(GameState.backline_ammo_crates, 0, 60)
	_crate_stacks["forward"].visible_instance_count = clampi(GameState.forward_ammo_crates, 0, 40)

# ------------------------------------------------------------------ HQ and gun pit

func _dugout_shell(rng: RandomNumberGenerator) -> void:
	var kit := MeshKit.new()
	# Earth heaped against three walls and over the log roof; the east side is the way in
	kit.mound(Vector3(-0.6, 0.0, -6.6), Vector3(14.5, 3.7, 7.6), 1, 0.45, Vector2(5.3, 4.1))
	kit.mound(Vector3(-0.6, 0.0, 6.6), Vector3(14.5, 3.7, 7.6), 2, 0.45, Vector2(5.3, 4.1))
	kit.mound(Vector3(-8.0, 0.0, 0.0), Vector3(8.4, 3.8, 14.5), 3, 0.45, Vector2(5.1, 4.1))
	kit.mound(Vector3(-0.7, 3.40, 0.0), Vector3(12.6, 1.15, 10.6), 4, 0.60)
	for i in range(13):
		var z := -4.5 + i * 0.75
		kit.tube(Vector3(-5.4, 3.38, z), Vector3(5.75 + rng.randf_range(-0.15, 0.15), 3.38, z), 0.17, 0.16, MeshKit.TIMBER, 7)
	for z in [-3.7, -1.35, 1.35, 3.7]:
		kit.tube(Vector3(5.1, -0.2, z), Vector3(5.1, 3.25, z), 0.16, 0.15, MeshKit.TIMBER, 8)
	kit.tube(Vector3(5.1, 3.15, -4.2), Vector3(5.1, 3.15, 4.2), 0.17, 0.17, MeshKit.TIMBER, 8)
	for side in [-1.0, 1.0]:
		kit.sandbags(Vector3(5.35, 0, side * 3.9), Vector3(5.35, 0, side * 1.6), 12, rng)
		kit.sandbags(Vector3(5.7, 0, side * 1.75), Vector3(9.4, 0, side * 2.3), 6, rng)
	kit.sandbags(Vector3(12.0, 0, -2.4), Vector3(12.0, 0, 2.4), 6, rng)
	# Duckboards from the door to the yard
	for i in range(16):
		kit.box(Vector3(5.6 + i * 0.36, 0.05, 0.0), Vector3(0.24, 0.05, 1.3), MeshKit.shade(MeshKit.PLANK, rng.randf_range(0.6, 0.9)), rng.randf_range(-0.03, 0.03))
	# Aerial mast and yard stores
	kit.tube(Vector3(-3.0, 4.0, -2.0), Vector3(-3.0, 11.5, -2.0), 0.05, 0.02, MeshKit.STEEL, 6)
	for i in range(5):
		kit.crate(Vector3(8.6 + (i % 2) * 0.95, (i / 2) * 0.42, -6.8 + (i % 2) * 0.12), Vector3(0.9, 0.42, 0.55), rng.randf_range(-0.1, 0.1))
	for i in range(4):
		var p := Vector3(12.0 + (i % 2) * 0.66, 0.0, -7.2 + (i / 2) * 0.66)
		kit.tube(p, p + Vector3(0, 0.88, 0), 0.29, 0.29, MeshKit.OLIVE, 12)
	kit.instance(self, "DugoutShell")

func _gun_pit(rng: RandomNumberGenerator) -> void:
	var kit := MeshKit.new()
	var at := SectorLayout.GUN_PIT
	# Sandbag ring, open to the rear
	for i in range(13):
		var a0 := deg_to_rad(-205.0 + i * 20.0)
		var a1 := deg_to_rad(-205.0 + (i + 1) * 20.0)
		kit.sandbags(Vector3(cos(a0), 0, sin(a0)) * 5.3, Vector3(cos(a1), 0, sin(a1)) * 5.3, 4, rng)
	for i in range(9):
		kit.crate(Vector3(-4.0 + (i % 3) * 0.56, (i / 3) * 0.24, 4.7), Vector3(0.50, 0.24, 0.92), rng.randf_range(-0.05, 0.05), Color(0.23, 0.24, 0.14, 0.85))
	for i in range(14):
		var p := Vector3(-1.2 + (i % 7) * 0.17, 0.09 + (i / 7) * 0.17, 5.2)
		kit.tube(p + Vector3(0, 0, -0.36), p + Vector3(0, 0, 0.30), 0.075, 0.07, MeshKit.BRASS if i % 3 == 0 else MeshKit.OLIVE, 8)
	# Camouflage net on poles
	for c in [Vector3(-4.6, 0, 6.6), Vector3(2.6, 0, 6.6), Vector3(-4.6, 0, 3.2), Vector3(2.6, 0, 3.2)]:
		kit.tube(c - Vector3(0, 0.3, 0), c + Vector3(0, 2.7, 0), 0.05, 0.05, MeshKit.TIMBER, 5)
	for ix in range(27):
		for iz in range(14):
			var sag := 2.66 - 0.34 * sin(PI * ix / 26.0) - 0.16 * sin(PI * iz / 13.0)
			var q := Vector3(-4.7 + ix * 0.285, sag, 3.05 + iz * 0.285)
			if ix < 26:
				kit.box(q + Vector3(0.14, 0.0, 0.0), Vector3(0.285, 0.008, 0.008), MeshKit.shade(MeshKit.CANVAS, 0.5))
			if rng.randf() < 0.62:
				var tone := MeshKit.shade(Color(0.125, 0.135, 0.060, 0.97), rng.randf_range(0.55, 1.25))
				kit.push_at(q + Vector3(rng.randf_range(-0.1, 0.1), -0.04, rng.randf_range(-0.1, 0.1)), rng.randf() * PI, rng.randf_range(-0.7, 0.7), rng.randf_range(-0.7, 0.7))
				kit.box(Vector3.ZERO, Vector3(rng.randf_range(0.18, 0.42), 0.012, rng.randf_range(0.07, 0.16)), tone)
				kit.pop()
	kit.instance(self, "GunPit", Vector3(at.x, _y(at), at.y))
