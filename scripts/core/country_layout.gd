class_name CountryLayout
extends RefCounted
## Turns one region of a WorldMap into a sector layout (docs/12): where the lines and the town lie on this
## ground, roads that meet the neighbours' roads at the border, bridges, farms, woods and the list of
## places somebody could be holding. Same seed, same region, same ground.

const TRIES: int = 40
const REACH_M: float = 850.0 # our howitzer has to reach the town
const STREET_M: float = 7.0
# assumption: how built up a town of each kind is, against an ordinary one
const TOWN_SIZE: Dictionary = {"capital": 2.2, "railhead": 1.5, "port": 1.5, "refinery": 1.2, "mine": 0.9, "town": 1.0}

## Where a region's fight lies: the two lines, the ground between them and the town, all in sector metres.
## Neighbouring regions are drawn on the horizon from this alone, without laying them out.
static func frame(world: WorldMap, col: int, row: int) -> Dictionary:
	var rng := world.dice("frame/%d/%d" % [col, row])
	var origin := world.home(col, row)
	var best: Dictionary = {}
	var best_room := -INF
	for _i in range(TRIES):
		var ridge_x := rng.randf_range(296.0, 420.0)
		var goal := Vector2(ridge_x + rng.randf_range(306.0, 380.0), rng.randf_range(-330.0, 330.0)).round()
		if goal.length() > REACH_M:
			continue
		var fz := clampf(goal.y * rng.randf_range(0.15, 0.55) + rng.randf_range(-50.0, 50.0), -170.0, 170.0)
		var enemy_x := goal.x - 72.0
		var room := INF
		for spot in [[goal, 95.0], [Vector2(232.0, fz - 16.0), 45.0], [Vector2(ridge_x + 11.0, fz - 46.0), 40.0], [Vector2(ridge_x + 11.0, fz + 46.0), 40.0],
				[Vector2(enemy_x - 6.0, goal.y - 46.0), 40.0], [Vector2(enemy_x - 2.0, goal.y + 52.0), 40.0]]:
			room = minf(room, world.river_distance(origin + spot[0]) - float(spot[1]))
			if world.inland(origin.x + spot[0].x, origin.y + spot[0].y) < 420.0:
				room -= 1000.0
		if room > best_room:
			best_room = room
			best = {"ridge_x": ridge_x, "goal": goal, "fz": fz, "enemy_x": enemy_x}
		if room > 0.0:
			break
	return best

static func make(id: String, title: String, country: Dictionary, kind: String = "town") -> Dictionary:
	var world := WorldMap.of(country["seed"], country["biome"], country["cols"], country["rows"], country.get("hex", false))
	var col: int = country["col"]
	var row: int = country["row"]
	var origin := world.home(col, row)
	var b: Dictionary = SectorGenerator.BIOMES[world.biome]
	var f := frame(world, col, row)
	var rng := world.dice("layout/%d/%d" % [col, row])
	var out := spine(id, title, country, kind, world, f, rng)
	if world.hex:
		TileLayout.fill(world, col, row, f, rng, out)
		return out
	var goal: Vector2 = f["goal"]
	var road: Array[Vector2] = out["main_road"]
	var mid_x := (float(f["ridge_x"]) + 16.0 + float(f["enemy_x"])) * 0.5
	var zm := SectorGenerator._road_z(road, mid_x)
	var crossroad := _cross_road(world, col, row, origin, goal, road, rng)
	out["side_roads"] = crossroad
	var town := b.duplicate()
	town["houses"] = roundi(float(b["houses"]) * float(TOWN_SIZE.get(kind, 1.0)))
	town["spread"] = 0
	out["buildings"] = SectorGenerator._buildings(rng, town, road, goal, mid_x, out)
	_grow_town(rng, town, out, crossroad)
	out["hamlets"] = _hamlets(world, origin, rng, b, out)
	out["bridges"] = _bridges(world, origin, [road] + (out["side_roads"] as Array))
	_clear_wet(world, origin, out)
	out["woods"] = _woods(world, origin, rng, out)
	out["orchard"] = [Vector2(mid_x + 22.0, zm + 74.0), 6, 7, 8.5] if rng.randf() < float(b["grove"]) and world.river_distance(origin + Vector2(mid_x + 45.0, zm + 100.0)) > 60.0 else []
	out["sites"] = _sites(world, origin, out)
	return out

## What every region needs for its fight, whatever else stands on it: the road from the west border to the
## east, depots, both lines and the ground between them.
static func spine(id: String, title: String, country: Dictionary, kind: String, world: WorldMap, f: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var col: int = country["col"]
	var row: int = country["row"]
	var origin := world.home(col, row)
	var b: Dictionary = SectorGenerator.BIOMES[world.biome]
	var goal: Vector2 = f["goal"]
	var fz: float = f["fz"]
	var ridge_x: float = f["ridge_x"]
	var enemy_x: float = f["enemy_x"]
	var hx := ridge_x + 16.0
	var mid_x := (hx + enemy_x) * 0.5
	var west := world.road_gate(col, row) - origin.y
	var east := world.road_gate(col + 1, row) - origin.y
	var road: Array[Vector2] = [
		Vector2(-1400.0, west), Vector2(-1130.0, west * 0.92 + rng.randf_range(-50.0, 50.0)), Vector2(-820.0, west * 0.55 + rng.randf_range(-70.0, 70.0)),
		Vector2(-520.0, west * 0.2 + rng.randf_range(-40.0, 40.0)), Vector2(-260.0, rng.randf_range(-8.0, 22.0)),
		Vector2(-130.0, -14.0), Vector2(-30.0, -24.0), Vector2(60.0, -22.0), Vector2(150.0, lerpf(-22.0, fz, 0.55)), Vector2(232.0, fz),
		Vector2(hx - 2.0, lerpf(fz, goal.y, 0.12)), Vector2(mid_x, lerpf(fz, goal.y, 0.55) + rng.randf_range(-14.0, 14.0)),
		Vector2(enemy_x + 2.0, goal.y + rng.randf_range(-5.0, 5.0)), goal + Vector2(0.0, 2.0), goal + Vector2(100.0, rng.randf_range(-24.0, 24.0)),
		Vector2(goal.x + 330.0, lerpf(goal.y, east, 0.18) + rng.randf_range(-50.0, 50.0)), Vector2(1450.0, lerpf(goal.y, east, 0.45) + rng.randf_range(-90.0, 90.0)),
		Vector2(2050.0, lerpf(goal.y, east, 0.8) + rng.randf_range(-80.0, 80.0)), Vector2(2600.0, east)
	]
	var zh := SectorGenerator._road_z(road, hx)
	var zm := SectorGenerator._road_z(road, mid_x)
	var ze := SectorGenerator._road_z(road, enemy_x)
	var low_x := mid_x + rng.randf_range(-42.0, 12.0)
	var out := {
		"id": id, "name": title, "biome": world.biome,
		"country": country, "kind": kind,
		"noise_seed": rng.randi() % 100000, "tree_seed": rng.randi() % 100000, "hedge_seed": rng.randi() % 100000,
		"hills_m": b["hills"], "valley_m": 0.0,
		"ridges": [[ridge_x, b["ridge"], 62.0, zh], [low_x + 42.0, -3.0, 70.0, zm], [goal.x + 10.0, 2.5, 95.0, goal.y]], # x, height, width, z
		"boundary": b["boundary"], "field_chance": world.land["fields"],
		"backline_depot": Vector2(-260.0, SectorGenerator._road_z(road, -260.0) + 12.0), "forward_depot": Vector2(232.0, fz - 16.0), "village": goal,
		"alpha_start": Vector2(hx - 5.0, zh - 46.0), "bravo_start": Vector2(hx - 5.0, zh + 46.0),
		"east_1_start": Vector2(enemy_x - 6.0, ze - 46.0), "east_2_start": Vector2(enemy_x - 2.0, ze + 52.0),
		"mid_north": Vector2(mid_x, zm - 100.0), "mid_south": Vector2(mid_x, zm + 74.0),
		"friendly_replacements": Vector2(70.0, -10.0), "enemy_replacements": Vector2(goal.x + 250.0, SectorGenerator._road_z(road, goal.x + 250.0) - 12.0),
		"main_road": road,
		"sunken_lane": [
			Vector2(low_x + 14.0, zm - 420.0), Vector2(low_x + 4.0, zm - 210.0), Vector2(low_x - 4.0, zm - 60.0), Vector2(low_x, zm + 60.0),
			Vector2(low_x - 8.0, zm + 220.0), Vector2(low_x + 8.0, zm + 430.0)
		],
		"front_hedges": SectorGenerator.front_hedges(hx, zh, mid_x, zm, enemy_x, ze),
		"front_area": Rect2(hx - 142.0, minf(zh, ze) - 215.0, enemy_x - hx + 312.0, absf(zh - ze) + 430.0)
	}
	return out

# ------------------------------------------------------------------ roads and bridges

## The road from the northern to the southern neighbour, through the town.
static func _cross_road(world: WorldMap, col: int, row: int, origin: Vector2, goal: Vector2, road: Array[Vector2], rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	for north in [true, false]:
		var gate := Vector2(world.cross_gate(col, row if north else row + 1) - origin.x, -2000.0 if north else 2000.0)
		var side := -1.0 if north else 1.0
		var start := goal + Vector2(rng.randf_range(20.0, 60.0), 0.0)
		start.y = SectorGenerator._road_z(road, start.x)
		if world.inland(gate.x + origin.x, gate.y + origin.y) < 60.0: # the sea is there: the road ends at the beach
			var shore := gate
			for k in range(60):
				if world.inland(shore.x + origin.x, shore.y + origin.y) > 120.0:
					break
				shore = shore.lerp(start, 0.03)
			gate = shore
		out.append([start, start + Vector2(rng.randf_range(-14.0, 14.0), side * 130.0), start.lerp(gate, 0.35) + Vector2(rng.randf_range(-110.0, 110.0), 0.0),
			start.lerp(gate, 0.7) + Vector2(rng.randf_range(-110.0, 110.0), 0.0), gate])
	return out

## Stretches of road that lie in a river. The deck is level with the banks.
static func _bridges(world: WorldMap, origin: Vector2, roads: Array) -> Array:
	var out: Array = []
	if bool(world.land["dry"]):
		return out # the road dips through a dry bed
	var near := world.rivers_in(Rect2(origin - WorldMap.HQ_IN_REGION, Vector2.ONE * WorldMap.REGION_M).grow(400.0 if world.hex else 0.0))
	for line in roads:
		var main: bool = is_same(line, roads[0])
		for r in near:
			var from := Vector2.INF
			var last := Vector2.INF
			var level := 0.0
			for p in _walk(line, 2.0):
				var here := world.near_river(r, origin.x + p.x, origin.y + p.y)
				var wet := here.x < float(r["half"]) + 5.0
				if wet and from == Vector2.INF:
					from = p
				if wet:
					last = p
					level = here.y
				elif from != Vector2.INF:
					out.append({"a": from, "b": last, "half": 4.6 if main else 3.6, "water": level})
					from = Vector2.INF
	return out

static func _walk(line: Array, step: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for i in range(line.size() - 1):
		var n := maxi(1, int((line[i] as Vector2).distance_to(line[i + 1]) / step))
		for k in range(n):
			out.append((line[i] as Vector2).lerp(line[i + 1], float(k) / n))
	out.append(line[line.size() - 1])
	return out

static func _road_gap(p: Vector2, out: Dictionary) -> float:
	var best := INF
	for line in [out["main_road"]] + (out["side_roads"] as Array):
		for i in range(line.size() - 1):
			best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])))
	return best

# ------------------------------------------------------------------ houses

## A bigger town spreads along the crossroad as well.
static func _grow_town(rng: RandomNumberGenerator, b: Dictionary, out: Dictionary, streets: Array) -> void:
	var list: Array = out["buildings"]
	var want := list.size() + int(float(b["houses"]) * 0.5)
	for _try in range(150):
		if list.size() >= want:
			return
		var line: Array = streets[rng.randi() % streets.size()]
		_house_by(rng, b, out, line[0].move_toward(line[1], rng.randf_range(12.0, 125.0)), (line[1] - line[0]).normalized())

static func _house_by(rng: RandomNumberGenerator, b: Dictionary, out: Dictionary, at: Vector2, along: Vector2) -> void:
	var kind: String = b["kind"]
	var tall: Vector2 = b["height"]
	var s := Vector2(rng.randf_range(9.0, 14.0), rng.randf_range(7.5, 10.0)) * (1.35 if kind == "block" else 1.0)
	var p := at + along.orthogonal() * (s.y * 0.5 + rng.randf_range(STREET_M, 12.0)) * (1.0 if rng.randf() < 0.5 else -1.0)
	for line in out["side_roads"]:
		for i in range(line.size() - 1):
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])) < s.y * 0.5 + 4.0:
				return
	SectorGenerator._try_building(out["buildings"], {"c": p, "s": s, "yaw": -rad_to_deg(along.angle()) + rng.randf_range(-7.0, 7.0), "h": rng.randf_range(tall.x, tall.y), "kind": kind, "dmg": SectorGenerator._ruin(rng, b["ruin"])}, out)

## Smaller places away from the fight, each at the end of a lane or on a road.
static func _hamlets(world: WorldMap, origin: Vector2, rng: RandomNumberGenerator, b: Dictionary, out: Dictionary) -> Array:
	var places: Array = []
	var front: Rect2 = out["front_area"]
	var called := _farm_names(world, origin)
	for _try in range(160):
		if places.size() >= 9:
			break
		# Two in three lie within reach of the fight, the others anywhere in the region
		var near := places.size() % 3 != 2
		var c := Vector2(rng.randf_range(-500.0, 1500.0), rng.randf_range(-900.0, 900.0)) if near else Vector2(rng.randf_range(-1300.0, 2500.0), rng.randf_range(-1850.0, 1850.0))
		var gap := _road_gap(c, out)
		if front.grow(40.0).has_point(c) or c.length() < 210.0 or c.distance_to(out["village"]) < 260.0 or c.distance_to(out["backline_depot"]) < 170.0 or gap > 700.0:
			continue
		if world.river_distance(origin + c) < 90.0 or world.inland(origin.x + c.x, origin.y + c.y) < 260.0 or places.any(func(h: Dictionary) -> bool: return c.distance_to(h["pos"]) < 420.0):
			continue
		if _slope(world, origin + c) > 0.16:
			continue
		var houses := rng.randi_range(2, 7)
		var to := _nearest_on_roads(c, out)
		var along := (to - c).normalized() if gap > 1.0 else Vector2.RIGHT
		if gap > 14.0:
			(out["side_roads"] as Array).append([c - along * 50.0, c, c.lerp(to, 0.5) + along.orthogonal() * rng.randf_range(-0.12, 0.12) * gap, to])
		var before: int = out["buildings"].size()
		for _h in range(houses * 7):
			if out["buildings"].size() - before >= houses:
				break
			_house_by(rng, b, out, c + along * rng.randf_range(-45.0, 45.0), along)
		if out["buildings"].size() > before:
			places.append({"pos": c.round(), "name": called[places.size() % called.size()], "kind": "farm" if houses < 4 else "village"})
	return places

## Hamlets take their names from the far end of the country's list, which regions never reach.
## A name for every hexagon, row by row. Only cities and towns have one of their own on the map; fields are
## called after a farm and road tiles after the crossroads there.
static func tile_names(world: WorldMap, first: Array) -> Array:
	var places := world.names(world.cols * world.rows, first)
	var after := {"urban_ruins": "%s outskirts"}.get(world.biome, "%s farm") as String
	var out: Array = []
	var used: Dictionary = {}
	for row in range(world.rows):
		for col in range(world.cols):
			var style := world.style_of(col, row)
			if style >= WorldMap.Style.TOWN:
				out.append(places.pop_front())
				continue
			var title := ""
			for farm in _farm_names(world, world.home(col, row)):
				title = (after if style == WorldMap.Style.FIELD else "%s crossroads") % farm
				if not used.has(title):
					break
			used[title] = true
			out.append(title)
	return out

static func _farm_names(world: WorldMap, origin: Vector2) -> Array:
	var parts: Array = WorldMap.NAME_PARTS[world.biome]
	var rng := world.dice("farms/%s" % origin)
	var out: Array = []
	while out.size() < 12:
		var title := String(parts[0][rng.randi() % 10]) + String(parts[1][rng.randi() % 10])
		if not out.has(title):
			out.append(title)
	return out

static func _nearest_on_roads(p: Vector2, out: Dictionary) -> Vector2:
	var best := Vector2.ZERO
	var least := INF
	for line in [out["main_road"]] + (out["side_roads"] as Array):
		for i in range(line.size() - 1):
			var q := Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])
			if p.distance_to(q) < least:
				least = p.distance_to(q)
				best = q
	return best

static func _slope(world: WorldMap, at: Vector2) -> float:
	return maxf(absf(world.height(at.x + 50.0, at.y) - world.height(at.x - 50.0, at.y)), absf(world.height(at.x, at.y + 50.0) - world.height(at.x, at.y - 50.0))) / 100.0

static func _clear_wet(world: WorldMap, origin: Vector2, out: Dictionary) -> void:
	out["buildings"] = (out["buildings"] as Array).filter(func(b: Dictionary) -> bool:
		var c: Vector2 = origin + b["c"]
		return world.river_distance(c) > (b["s"] as Vector2).length() * 0.5 + 6.0 and world.inland(c.x, c.y) > 120.0)

# ------------------------------------------------------------------ woods and places worth holding

static func _woods(world: WorldMap, origin: Vector2, rng: RandomNumberGenerator, out: Dictionary) -> Array:
	var woods: Array = []
	var front: Rect2 = out["front_area"]
	var keep_clear: Array = [[SectorLayout.HQ, 95.0], [SectorLayout.GUN_PIT, 80.0], [out["backline_depot"], 70.0], [out["forward_depot"], 60.0], [out["village"], 130.0]]
	for h in out["hamlets"]:
		keep_clear.append([h["pos"], 75.0])
	for _try in range(520):
		if woods.size() >= 64:
			break
		var c := Vector2(rng.randf_range(-1330.0, 2530.0), rng.randf_range(-1930.0, 1930.0))
		if world.forest(origin.x + c.x, origin.y + c.y) < 0.0:
			continue
		var r := rng.randf_range(42.0, 92.0)
		var clear := _road_gap(c, out) > r + 9.0 and world.river_distance(origin + c) > r * 0.6 and world.inland(origin.x + c.x, origin.y + c.y) > 200.0
		clear = clear and not front.grow(r * 0.7).has_point(c)
		for spot in keep_clear:
			clear = clear and c.distance_to(spot[0]) > r + float(spot[1])
		for w in woods: # patches may touch, so together they make a forest
			clear = clear and c.distance_to(w[0]) > (r + float(w[1])) * 0.72
		if clear:
			woods.append([c.round(), roundf(r)])
	return woods

## Everywhere on this ground that somebody could sensibly hold, for either side to choose from.
static func _sites(world: WorldMap, origin: Vector2, out: Dictionary) -> Array:
	var sites: Array = [{"pos": out["village"], "kind": "village", "name": out["name"]}]
	for h in out["hamlets"]:
		sites.append({"pos": h["pos"], "kind": h["kind"], "name": h["name"]})
	for b in out["bridges"]:
		sites.append({"pos": ((b["a"] + b["b"]) * 0.5 as Vector2).round(), "kind": "crossing", "name": "the bridge"})
	var woods: Array = (out["woods"] as Array).duplicate()
	woods.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	for w in woods.slice(0, 8):
		sites.append({"pos": w[0], "kind": "wood", "name": "the wood"})
	# Hilltops: ground higher than everything 150 m around it
	for ix in range(-12, 25):
		for iz in range(-9, 10):
			var p := Vector2(ix, iz) * 100.0
			var h := world.height(origin.x + p.x, origin.y + p.y)
			var top := world.inland(origin.x + p.x, origin.y + p.y) > 200.0
			for k in range(6):
				var q := origin + p + Vector2.from_angle(k * TAU / 6.0) * 150.0
				top = top and world.height(q.x, q.y) < h - 1.0
				if not top:
					break
			if top and sites.all(func(s: Dictionary) -> bool: return p.distance_to(s["pos"]) > 180.0):
				sites.append({"pos": p, "kind": "hill", "name": "the hill"})
	return sites
