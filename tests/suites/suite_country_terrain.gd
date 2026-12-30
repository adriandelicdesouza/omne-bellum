class_name SuiteCountryTerrain
extends RefCounted
## The drawn rivers: they follow the generated ones, run downhill, and leave room for bases and roads.


func run(t: SceneTree) -> void:
	for start in [31, 62, 93]:
		_test_rivers(t, start)


func _test_rivers(t: SceneTree, start: int) -> void:
	var world := HexWorld.new({"seed": start, "radius": 4, "opening": "quiet"})
	var noise := FastNoiseLite.new()
	noise.seed = start
	noise.frequency = 0.011
	var land: Callable = func(x: float, z: float) -> float: return 6.0 + 5.0 * noise.get_noise_2d(x, z)
	var r: float = ContinentView.HEX_R
	var rivers := CountryRivers.new()
	rivers.trace(world, r, noise, land)
	var uphill: int = 0
	var closest: float = INF
	var seen: Dictionary = {}
	for line in rivers.lines:
		for i in range(line[0].size()):
			var p: Vector3 = line[0][i]
			var at := Vector2(p.x, p.z)
			var coord: Vector2i = HexMath.from_world_2d(at, r)
			seen[coord] = true
			if world.has_hex(coord) and not world.get_region(coord)["is_water"]:
				closest = minf(closest, at.distance_to(HexMath.to_world_2d(coord, r)))
			if i > 0 and p.y > line[0][i - 1].y + 0.001:
				uphill += 1
	var missed: int = 0
	for c in world.ordered_coords:
		if int(world.get_region(c)["river_mask"]) != 0 and not seen.has(c):
			missed += 1
	t.check(not rivers.lines.is_empty() and missed == 0, "Terrain %d: every river of the country is drawn (%d missed)" % [start, missed])
	t.check(uphill == 0, "Terrain %d: water never runs uphill (%d)" % [start, uphill])
	t.check(closest > 34.0, "Terrain %d: rivers leave the middle of a hexagon to its base (%.1f)" % [start, closest])
	var p: Vector3 = rivers.lines[0][0][rivers.lines[0][0].size() / 2]
	t.check(rivers.carve(p.x, p.z, land.call(p.x, p.z)) < p.y and rivers.beside(p.x, p.z) < 0.0, "Terrain %d: the bed is under the water" % start)
	t.check(rivers.carve(1e5, 1e5, 3.0) == 3.0, "Terrain %d: other land is left alone" % start)
	var half: float = 14.0
	var road := PackedVector3Array()
	var mid: int = rivers.lines[0][0].size() / 2
	var way: Vector3 = rivers.lines[0][0][mid + 1] - rivers.lines[0][0][mid - 1]
	var over: Vector3 = Vector3(-way.z, 0.0, way.x).normalized()
	for i in range(41):
		var q: Vector3 = p + over * lerpf(-half, half, i / 40.0)
		road.append(Vector3(q.x, rivers.carve(q.x, q.z, land.call(q.x, q.z)), q.z))
	var k := PaintKit.new()
	road = rivers.bridge(k, road, func(x: float, z: float) -> float: return rivers.carve(x, z, land.call(x, z)))
	t.check(road[20].y > p.y + 0.5 and not k.is_empty(), "Terrain %d: a road gets a bridge over the water" % start)
