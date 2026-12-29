class_name TileLayout
extends RefCounted
## What stands on one hexagon of a country (docs/12): a city, a town, open fields or a road junction with
## its supply yard. Streets grow out of the roads, houses line the streets, lots lie behind the houses and
## fields begin where the lots end. The fight itself is laid out by CountryLayout.spine().

const CELL_M: float = 40.0 # houses and road stretches are looked up in squares of this size
const STEP_BACK_M: float = 1.2 # least space between two houses

# assumption: sizes and densities are chosen by eye from town maps of 1944. reach: metres from the middle
# to the last houses. lane: metres between side streets. houses: most of them. core: metres of closed rows.
const TOWNS: Dictionary = {
	WorldMap.Style.CITY: {"reach": 760.0, "lane": 62.0, "houses": 700, "core": 330.0, "rings": [150.0, 300.0, 470.0], "farms": 5},
	WorldMap.Style.TOWN: {"reach": 560.0, "lane": 84.0, "houses": 360, "core": 170.0, "rings": [130.0], "farms": 7},
	WorldMap.Style.ROAD: {"reach": 300.0, "lane": 150.0, "houses": 30, "core": 0.0, "rings": [], "farms": 5},
	WorldMap.Style.FIELD: {"reach": 0.0, "lane": 0.0, "houses": 0, "core": 0.0, "rings": [], "farms": 9}
}
## Fields of each style: the side of an ordinary one, and how much of the ground is under trees.
const PARCELS: Dictionary = {
	WorldMap.Style.CITY: 105.0, WorldMap.Style.TOWN: 120.0, WorldMap.Style.ROAD: 165.0, WorldMap.Style.FIELD: 185.0
}
const WOODS_MOST: Dictionary = {WorldMap.Style.CITY: 22, WorldMap.Style.TOWN: 40, WorldMap.Style.ROAD: 48, WorldMap.Style.FIELD: 72}

var world: WorldMap
var origin: Vector2
var rng: RandomNumberGenerator
var out: Dictionary
var spec: Dictionary # of the biome, from SectorGenerator
var style: int
var goal: Vector2
var middle: Vector2 # of the town
var lean: Vector2 # which way it has grown, see _from_middle()
var front: Rect2 # kept open, because men fight over it
var streets: Array = [] # [points, how close to the middle of things]
var houses: Array = []
var lots: Array = []
var orchards: Array = [] # rows of fruit trees: [corner, angle, along, across, metres apart]
var places: Array = [] # strongpoints, as SectorLayout.SITES
var _house_at: Dictionary = {}
var _road_at: Dictionary = {}

static func fill(new_world: WorldMap, col: int, row: int, f: Dictionary, new_rng: RandomNumberGenerator, new_out: Dictionary) -> void:
	var t := TileLayout.new()
	t.world = new_world
	t.origin = new_world.home(col, row)
	t.rng = new_rng
	t.out = new_out
	t.spec = SectorGenerator.BIOMES[new_world.biome]
	t.style = new_world.style_of(col, row)
	t.goal = f["goal"]
	t._lay_out(col, row, f)

func _lay_out(col: int, row: int, f: Dictionary) -> void:
	var plan: Dictionary = TOWNS[style]
	var road: Array[Vector2] = out["main_road"]
	middle = goal + Vector2({WorldMap.Style.CITY: 250.0, WorldMap.Style.TOWN: 90.0}.get(style, 0.0), 0.0)
	middle.y = SectorGenerator._road_z(road, middle.x)
	lean = Vector2(rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU))
	# The open ground between the lines. The enemy's line runs along the first houses.
	front = Rect2(float(f["ridge_x"]) - 140.0, -430.0, float(f["enemy_x"]) - float(f["ridge_x"]) + 120.0, 860.0)
	out["style"] = style
	out["side_roads"] = []
	out["yards"] = []
	_know_road(road, 4.0)
	_roads_out(col, row, road)
	if style == WorldMap.Style.CITY or style == WorldMap.Style.TOWN:
		_streets(plan, road)
		_landmarks(plan)
		for band in [0.35, 0.65, 1.0]: # the middle fills up first, whichever street it is on
			for s in streets:
				_line_street(s[0], plan, float(plan["reach"]) * float(band))
	elif style == WorldMap.Style.ROAD:
		_supply_yard(road)
		for s in [[road.filter(func(p: Vector2) -> bool: return p.distance_to(goal) < 420.0)]] + streets:
			_line_street(s[0], plan)
	else:
		_farmstead(goal + Vector2(6.0, -34.0), PI * 0.5, 1.4)
		_farmstead(goal + Vector2(30.0, 40.0), -PI * 0.5, 0.8)
	_front_ruins(road, f)
	_farms(int(plan["farms"]))
	out["bridges"] = CountryLayout._bridges(world, origin, [road] + (out["side_roads"] as Array))
	out["buildings"] = houses.filter(func(b: Dictionary) -> bool: return _dry(b["c"], (b["s"] as Vector2).length() * 0.5 + 6.0) and _off_roads(b)) # farm tracks came after some of them
	out["lots"] = lots
	var hamlets: Array = []
	for p in places:
		if p["kind"] == "farm":
			hamlets.append(p)
	out["hamlets"] = hamlets
	out["parcels"] = {"m": PARCELS[style] * float({"compound": 0.8, "block": 1.1}.get(spec["kind"], 1.0)) * (1.9 if world.biome == "winter_steppe" else 1.0), "yaw": rng.randf_range(-0.7, 0.7), "seed": rng.randi() % 100000, "town": middle, "reach": float(plan["reach"]) * 0.92}
	out["woods"] = _woods()
	out["orchard"] = []
	out["orchards"] = orchards
	out["sites"] = _sites()

# ------------------------------------------------------------------ roads

func _know_road(line: Array, half: float) -> void:
	for i in range(line.size() - 1):
		var a: Vector2 = line[i]
		var b: Vector2 = line[i + 1]
		var n := maxi(1, ceili(a.distance_to(b) / CELL_M * 2.0))
		var before := Vector2i(1 << 20, 0)
		for k in range(n + 1):
			var key := Vector2i((a.lerp(b, float(k) / n) / CELL_M).floor())
			if key != before:
				if not _road_at.has(key):
					_road_at[key] = []
				_road_at[key].append([a, b, half])
			before = key

## Metres from p to the edge of the nearest road, or INF when none is within a square or so.
func _road_gap(p: Vector2) -> float:
	var best := INF
	var at := Vector2i((p / CELL_M).floor())
	for x in range(at.x - 1, at.x + 2):
		for z in range(at.y - 1, at.y + 2):
			for s in _road_at.get(Vector2i(x, z), []):
				best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, s[0], s[1])) - float(s[2]))
	return best

func _add_road(line: Array, half: float = 2.6) -> void:
	(out["side_roads"] as Array).append(line)
	_know_road(line, half)

## A road for each border of the hexagon that has one. Those from the east side run into the town. Those
## from the west swing round behind the fight, so nobody's flank is a highway.
func _roads_out(col: int, row: int, road: Array[Vector2]) -> void:
	for gate in world.gates(col, row):
		if gate["side"] == 0 or gate["side"] == 3:
			continue
		var at: Vector2 = gate["at"] - origin
		var up := signf(at.y)
		var from := middle + Vector2(rng.randf_range(-18.0, 18.0), 0.0)
		if gate["side"] in [2, 4] and style in [WorldMap.Style.FIELD, WorldMap.Style.ROAD]:
			from.x = rng.randf_range(-620.0, -380.0) # joins the main road behind our camp
		elif gate["side"] in [2, 4]:
			from.x -= 40.0
		from.y = SectorGenerator._road_z(road, from.x)
		var out_of_town := from + Vector2(rng.randf_range(-30.0, 30.0) + (at.x - from.x) * 0.05, up * 380.0)
		var line: Array = _bend([from, out_of_town, out_of_town.lerp(at, 0.5) + Vector2(rng.randf_range(-160.0, 160.0), 0.0), at])
		_add_road(line)
		streets.append([line, 1.0])

## Rounds the corners of a line of points (Chaikin's corner cutting, twice).
static func _bend(line: Array) -> Array:
	for _i in range(2):
		var soft: Array = [line[0]]
		for i in range(line.size() - 1):
			soft.append((line[i] as Vector2).lerp(line[i + 1], 0.25))
			soft.append((line[i] as Vector2).lerp(line[i + 1], 0.75))
		soft.append(line[line.size() - 1])
		line = soft
	return line

static func _walk(line: Array, step: float) -> Array: # [point, direction, metres walked]
	var points: Array = []
	var walked := 0.0
	var next := 0.0
	for i in range(line.size() - 1):
		var a: Vector2 = line[i]
		var b: Vector2 = line[i + 1]
		var length := a.distance_to(b)
		while next <= walked + length and length > 0.01:
			points.append([a.lerp(b, (next - walked) / length), (b - a) / length, next])
			next += step
		walked += length
	return points

## Side streets off every road in town, tied together by back lanes and, in a city, by rings.
func _streets(plan: Dictionary, road: Array[Vector2]) -> void:
	var reach: float = plan["reach"]
	streets.push_front([road.filter(func(p: Vector2) -> bool: return p.x > front.position.x and p.x < middle.x + reach * 1.5), 1.0])
	for ring in plan["rings"]:
		var line: Array = []
		var from := rng.randf_range(0.0, TAU)
		for k in range(17):
			var a := from + k * TAU / 16.0
			var p := middle + Vector2.from_angle(a) * float(ring) * Vector2(1.15, 0.95) * (1.0 + 0.13 * sin(a * 3.0 + from) + 0.09 * sin(a * 5.0 - from * 2.0))
			if _open_to_building(p):
				line.append(p)
			elif line.size() > 1:
				_street(line)
				line = []
			else:
				line = []
		if line.size() > 1:
			_street(line)
	var trunks := streets.duplicate()
	for trunk in trunks:
		var before: Dictionary = {}
		var skip := rng.randf_range(0.3, 0.9) * float(plan["lane"])
		for w in _walk(trunk[0], 6.0):
			var p: Vector2 = w[0]
			var far := p.distance_to(middle) / reach
			if far > 0.95 or float(w[2]) < skip:
				continue
			skip = float(w[2]) + float(plan["lane"]) * rng.randf_range(0.75, 1.35) * (0.8 + far * 0.9)
			for side in [-1.0, 1.0]:
				if rng.randf() < 0.12 + far * 0.5:
					before.erase(side)
					continue
				var out_dir: Vector2 = (w[1] as Vector2).orthogonal() * side
				out_dir = out_dir.rotated(rng.randf_range(-0.16, 0.16))
				var length := rng.randf_range(90.0, 210.0) * (1.15 - far * 0.5)
				var end := p
				for k in range(1, int(length / 8.0)): # as far as the ground and the other streets allow
					var q := p + out_dir * k * 8.0
					if not _open_to_building(q) or (k > 3 and _road_gap(q) < 9.0):
						break
					end = q
				if p.distance_to(end) < 34.0:
					before.erase(side)
					continue
				_street(_bend([p, p.lerp(end, 0.4) + out_dir.orthogonal() * rng.randf_range(-0.07, 0.07) * p.distance_to(end), end]))
				if before.has(side) and rng.randf() < 0.55 and (before[side] as Vector2).distance_to(end) < 170.0:
					var link: Vector2 = (before[side] as Vector2).lerp(end, 0.5)
					if _open_to_building(link) and _road_gap(link) > 12.0:
						_street([before[side], end])
				before[side] = end

func _street(line: Array) -> void:
	_add_road(line, 2.6)
	streets.append([line, 0.8])

## Ground a street or a house may use.
func _open_to_building(p: Vector2) -> bool:
	return not front.has_point(p) and p.length() > 210.0 and WorldMap.inside_hex(p + WorldMap.HQ_FROM_CENTRE) > 60.0 \
		and p.distance_to(out["backline_depot"]) > 90.0 and _dry(p, 16.0)

func _dry(p: Vector2, gap: float) -> bool:
	var w := origin + p
	return world.river_distance(w) > gap and world.inland(w.x, w.y) > 130.0

# ------------------------------------------------------------------ houses

## Houses along both sides of a street: closed rows in the middle of town, then gaps, then a house here
## and there. Behind each lies its lot.
func _line_street(line: Array, plan: Dictionary, within: float = INF) -> void:
	if line.size() < 2:
		return
	var reach: float = plan["reach"]
	var core: float = plan["core"]
	for side in [-1.0, 1.0]:
		var next := rng.randf_range(4.0, 12.0)
		for w in _walk(line, 2.0):
			if houses.size() >= int(plan["houses"]) or float(w[2]) < next:
				continue
			var p: Vector2 = w[0]
			var far := _from_middle(p)
			if far > minf(reach, within) or not _open_to_building(p):
				continue
			var share := far / reach
			if rng.randf() < share * share * 0.55:
				next = float(w[2]) + rng.randf_range(14.0, 40.0)
				continue
			var inner := far < core
			var s := _size(inner)
			var along: Vector2 = w[1]
			var back := along.orthogonal() * float(side)
			var set_back := rng.randf_range(4.2, 5.2) if inner else rng.randf_range(5.0, 10.0)
			var c := p + along * s.x * 0.5 + back * (s.y * 0.5 + set_back)
			if not _build(c, s, along.angle(), _kind(inner), _height(inner), rng.randf_range(-0.02, 0.02) if inner else rng.randf_range(-0.09, 0.09)):
				next = float(w[2]) + 5.0
				continue
			next = float(w[2]) + s.x + (rng.randf_range(1.4, 2.4) if inner and rng.randf() < 0.85 else rng.randf_range(4.0, 9.0 + 24.0 * share))
			var deep := rng.randf_range(24.0, 46.0)
			if rng.randf() < (0.35 if inner else 0.5): # a shed or a barn at the bottom of the lot
				var shed := Vector2(rng.randf_range(5.0, 9.0), rng.randf_range(4.0, 6.0))
				_build(c + back * (deep * 0.62) + along * rng.randf_range(-4.0, 4.0), shed, along.angle() + (PI * 0.5 if rng.randf() < 0.5 else 0.0), "barn" if spec["kind"] == "house" else spec["kind"], 3.0, 0.0)
			if not inner or rng.randf() < 0.5:
				var a := c + along * (s.x * 0.5 + 1.5) + back * s.y * 0.5
				var b := c - along * (s.x * 0.5 + 1.5) + back * s.y * 0.5
				lots.append([a, a + back * deep])
				if rng.randf() < 0.6:
					lots.append([a + back * deep, b + back * deep])

## Metres from the middle of town, counted longer where the town never grew and shorter where it did: no
## town is round.
func _from_middle(p: Vector2) -> float:
	var a := (p - middle).angle()
	return p.distance_to(middle) / (1.0 + 0.20 * sin(a * 2.0 + lean.x) + 0.15 * sin(a * 3.0 + lean.y))

func _size(inner: bool) -> Vector2:
	if spec["kind"] == "block" and rng.randf() < (0.8 if inner else 0.35):
		return Vector2(rng.randf_range(15.0, 24.0), rng.randf_range(10.0, 13.0))
	if spec["kind"] == "compound":
		return Vector2(rng.randf_range(10.0, 17.0), rng.randf_range(9.0, 14.0))
	return Vector2(rng.randf_range(8.0, 13.0), rng.randf_range(7.5, 9.5)) if inner else Vector2(rng.randf_range(8.5, 14.0), rng.randf_range(7.0, 9.0))

func _kind(inner: bool) -> String:
	if spec["kind"] == "block":
		return "block" if inner else ("house" if rng.randf() < 0.65 else "block")
	if spec["kind"] == "house" and inner and style == WorldMap.Style.CITY and rng.randf() < 0.3:
		return "block"
	return spec["kind"]

func _height(inner: bool) -> float:
	var tall: Vector2 = spec["height"]
	var h := rng.randf_range(tall.x, tall.y)
	if style == WorldMap.Style.CITY and inner and spec["kind"] == "house":
		h += rng.randf_range(1.0, 3.5)
	return h if inner or spec["kind"] != "block" else minf(h, 9.5)

## Puts up a house unless something is in the way. True when it stands.
func _build(c: Vector2, s: Vector2, angle: float, kind: String, h: float, crooked: float, ruin: float = -1.0) -> bool:
	c = c.snapped(Vector2.ONE * 0.1)
	var turned := angle + crooked
	var u := Vector2.from_angle(turned)
	var v := u.orthogonal()
	var half := s * 0.5
	var reach := half.length()
	if not _dry(c, reach + 6.0) or c.length() < 70.0:
		return false
	for corner in [Vector2.ZERO, Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1), Vector2(0, 1), Vector2(0, -1)]:
		if _road_gap(c + u * half.x * corner.x + v * half.y * corner.y) < 1.4:
			return false
	for site in ["alpha_start", "bravo_start", "east_1_start", "east_2_start", "mid_north", "mid_south", "forward_depot", "backline_depot", "enemy_replacements", "friendly_replacements"]:
		if c.distance_to(out[site]) < reach + 12.0:
			return false
	var at := Vector2i((c / CELL_M).floor())
	for x in range(at.x - 1, at.x + 2):
		for z in range(at.y - 1, at.y + 2):
			for o in _house_at.get(Vector2i(x, z), []):
				if _overlap(c, half + Vector2.ONE * STEP_BACK_M, u, o[0], o[1], o[2]):
					return false
	if not _house_at.has(at):
		_house_at[at] = []
	_house_at[at].append([c, half, u])
	if ruin < 0.0: # shelling fell mostly on the side that faces the enemy of the day
		var near := 1.0 - smoothstep(120.0, 700.0, absf(c.x - goal.x + 60.0))
		ruin = SectorGenerator._ruin(rng, float(spec["ruin"]) * (0.35 + 0.9 * near))
	houses.append({"c": c, "s": s, "yaw": -rad_to_deg(turned), "h": h, "kind": kind, "dmg": ruin})
	return true

func _off_roads(b: Dictionary) -> bool:
	var turn := -deg_to_rad(float(b["yaw"]))
	for k in [Vector2.ZERO, Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1), Vector2(0, 1), Vector2(0, -1), Vector2(0.5, 1), Vector2(-0.5, 1), Vector2(0.5, -1), Vector2(-0.5, -1), Vector2(1, 0), Vector2(-1, 0)]:
		if _road_gap(b["c"] + ((b["s"] as Vector2) * 0.5 * k).rotated(turn)) < 0.4:
			return false
	return true

## Two rectangles, by the separating axes. `u` is the direction of each one's long side.
static func _overlap(c1: Vector2, h1: Vector2, u1: Vector2, c2: Vector2, h2: Vector2, u2: Vector2) -> bool:
	var d := c2 - c1
	var v1 := u1.orthogonal()
	var v2 := u2.orthogonal()
	for axis in [u1, v1, u2, v2]:
		var r1 := h1.x * absf(axis.dot(u1)) + h1.y * absf(axis.dot(v1))
		var r2 := h2.x * absf(axis.dot(u2)) + h2.y * absf(axis.dot(v2))
		if absf(axis.dot(d)) > r1 + r2:
			return false
	return true

# ------------------------------------------------------------------ places with a name

func _place(p: Vector2, title: String, kind: String = "strongpoint") -> void:
	if places.all(func(o: Dictionary) -> bool: return p.distance_to(o["pos"]) > 110.0):
		places.append({"pos": p.round(), "kind": kind, "name": title})

## A spot beside a street, about this far from the middle in about this direction.
func _beside_street(toward: Vector2, far: float, room: float) -> Array:
	var want := middle + toward.normalized() * far
	var best: Array = []
	var least := INF
	for s in streets:
		for w in _walk(s[0], 25.0):
			var d := want.distance_to(w[0])
			if d < least:
				for side in [-1.0, 1.0]:
					var back: Vector2 = (w[1] as Vector2).orthogonal() * float(side)
					var c: Vector2 = w[0] + back * (room + 6.0)
					if _open_to_building(c) and _road_gap(c) > room - 1.0:
						least = d
						best = [c, w[1], back]
	return best

## The same, looking further round the town while the spot is too near another place with a name.
func _room_for_place(toward: Vector2, far: float, room: float) -> Array:
	for turn in [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6]:
		var at := _beside_street(toward.rotated(turn), far, room)
		if not at.is_empty() and places.all(func(o: Dictionary) -> bool: return (at[0] as Vector2).distance_to(o["pos"]) > 115.0):
			return at
	return []

## The big buildings go up first, so the houses fill in around them.
func _landmarks(plan: Dictionary) -> void:
	var r: float = plan["reach"]
	var big := style == WorldMap.Style.CITY
	var k: String = spec["kind"]
	_build(goal + Vector2(rng.randf_range(22.0, 30.0), -30.0), Vector2(11.0, 20.0) if spec["landmark"] != "block" else Vector2(22.0, 14.0), PI * 0.5, spec["landmark"], 7.5 if spec["landmark"] != "block" else 17.0, 0.0, 0.2)
	if big: # the city's own, on the square in its middle
		var at := _beside_street(Vector2.UP, 40.0, 20.0)
		if not at.is_empty():
			_build(at[0], Vector2(15.0, 30.0) if k == "house" else Vector2(26.0, 20.0), (at[1] as Vector2).angle(), "church" if k == "house" else spec["landmark"], 11.0, 0.0, 0.1)
			_place(at[0], "the great church" if k == "house" else "the old square")
	var list: Array = [
		["the hospital", Vector2(-0.1, -1.0), 0.72, Vector2(32.0, 12.0)], ["the school", Vector2(0.7, 0.75), 0.5, Vector2(26.0, 11.0)],
		["the works", Vector2(1.0, -0.35), 0.85, Vector2(40.0, 18.0)], ["the station", Vector2(0.5, 1.0), 0.8, Vector2(38.0, 11.0)]
	]
	if big:
		list += [["the barracks", Vector2(0.9, 0.3), 0.75, Vector2(44.0, 12.0)], ["the town hall", Vector2(0.2, 0.6), 0.25, Vector2(24.0, 14.0)], ["the market hall", Vector2(0.6, -0.7), 0.4, Vector2(34.0, 16.0)]]
	for l in list:
		var s: Vector2 = l[3]
		var at := _room_for_place(l[1], r * float(l[2]) * rng.randf_range(0.85, 1.1), s.y * 0.5 + 3.0)
		if at.is_empty():
			continue
		var angle: float = (at[1] as Vector2).angle()
		if _build(at[0], s, angle, k if k != "house" or not big else "house", minf(spec["height"].y + 1.5, 11.0), 0.0):
			_place(at[0], l[0])
			# A wing, or a shed for the works
			_build(at[0] + at[2] * (s.y + 5.0) + at[1] * s.x * 0.3, Vector2(s.x * 0.45, s.y * 0.8), angle, "barn" if l[0] == "the works" and k == "house" else k, minf(spec["height"].y, 7.0), 0.0)
	var graves := _room_for_place(Vector2(0.75, rng.randf_range(0.3, 0.6)), r * 0.98, 30.0)
	if not graves.is_empty():
		_yard("cemetery", graves[0], Vector2(56.0, 42.0), (graves[1] as Vector2).angle())
		_place(graves[0], "the cemetery")
	for toward in [Vector2.UP, Vector2.DOWN]: # where the road leaves town
		var post := _beside_street(toward, r * 1.02, 6.0)
		if not post.is_empty():
			_build(post[0], Vector2(6.0, 4.5), (post[1] as Vector2).angle(), "house" if k != "compound" else k, 3.0, 0.0, 0.0)
			_place(post[0], "the north gate" if toward == Vector2.UP else "the south gate")

func _yard(kind: String, c: Vector2, s: Vector2, angle: float) -> void:
	(out["yards"] as Array).append({"kind": kind, "c": c.round(), "s": s, "yaw": -rad_to_deg(angle)})
	var at := Vector2i((c / CELL_M).floor())
	for x in range(-1, 2): # known in every square it touches, so no house is put on it
		for z in range(-1, 2):
			var key := at + Vector2i(x, z)
			if not _house_at.has(key):
				_house_at[key] = []
			_house_at[key].append([c, s * 0.5, Vector2.from_angle(angle)])

## Sheds in two rows beside the road, with room for lorries between them.
func _supply_yard(road: Array[Vector2]) -> void:
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	var c := goal + Vector2(70.0, 0.0)
	c.y = SectorGenerator._road_z(road, c.x) + side * 52.0
	_yard("supply", c, Vector2(92.0, 34.0), 0.0)
	for x in range(5):
		for z in [-1.0, 1.0]:
			_build(c + Vector2(-44.0 + x * 22.0, z * 25.0), Vector2(18.0, 9.0), 0.0, "barn" if spec["kind"] == "house" else spec["kind"], 4.2, 0.0)
	_place(c, "the supply yard")
	if spec["landmark"] == "silo":
		_build(c + Vector2(74.0, 0.0), Vector2(9.0, 18.0), PI * 0.5, "silo", 15.0, 0.0, 0.1)

## A farmhouse and its barns around a yard.
func _farmstead(c: Vector2, angle: float, scale: float, open_side: bool = false) -> bool:
	var u := Vector2.from_angle(angle)
	var v := u.orthogonal()
	var k: String = "house" if spec["kind"] == "block" else spec["kind"]
	var barn := "barn" if k == "house" else k
	if not _build(c - v * 15.0 * scale, Vector2(14.0, 8.5) * minf(1.15, scale), angle, k, minf(spec["height"].y, 6.0), 0.0):
		return false
	_build(c + u * 17.0 * scale, Vector2(18.0, 8.0) * minf(1.2, scale), angle + PI * 0.5, barn, 5.0, 0.0)
	if rng.randf() < 0.75:
		_build(c - u * 17.0 * scale, Vector2(15.0, 7.0) * minf(1.2, scale), angle + PI * 0.5, barn, 4.4, 0.0)
	if not open_side and rng.randf() < 0.5:
		_build(c + v * 17.0 * scale, Vector2(20.0, 8.0) * minf(1.2, scale), angle, barn, 4.6, 0.0)
	return true

## A shot-up farm between the lines and a barn behind ours.
func _front_ruins(road: Array[Vector2], f: Dictionary) -> void:
	var mid_x := (float(f["ridge_x"]) + 16.0 + float(f["enemy_x"])) * 0.5
	var z := SectorGenerator._road_z(road, mid_x)
	var k: String = "house" if spec["kind"] == "block" else spec["kind"]
	for spot in [Vector2(mid_x + 18.0, z - 24.0), Vector2(mid_x + 34.0, z - 36.0)]:
		_build(spot, Vector2(11.0, 8.0), rng.randf_range(-0.4, 0.4), k, 5.0, 0.0, rng.randf_range(0.7, 0.95))
	for spot in [Vector2(120.0, 42.0), Vector2(146.0, 58.0)]:
		_build(spot, Vector2(16.0, 9.0), rng.randf_range(-0.3, 0.3), "barn" if k == "house" else k, 5.0, 0.0, 0.0)

func _farms(want: int) -> void:
	var called := CountryLayout._farm_names(world, origin).filter(func(n: String) -> bool: return not String(out["name"]).begins_with(n))
	var n := 0
	for _try in range(want * 25):
		if n >= want:
			return
		var c := Vector2(rng.randf_range(-1300.0, 2500.0), rng.randf_range(-1950.0, 1950.0))
		if n % 3 != 2:
			c = Vector2(rng.randf_range(-500.0, 1700.0), rng.randf_range(-1050.0, 1050.0))
		var town: float = TOWNS[style]["reach"]
		if front.grow(60.0).has_point(c) or not _open_to_building(c) or c.distance_to(middle) < maxf(town + 120.0, 260.0) or CountryLayout._slope(world, origin + c) > 0.16:
			continue
		if places.any(func(o: Dictionary) -> bool: return c.distance_to(o["pos"]) < 360.0) or not _dry(c, 70.0) or _road_gap(c) < 45.0:
			continue
		var to := CountryLayout._nearest_on_roads(c, out)
		var gap := c.distance_to(to)
		if gap > 800.0:
			continue
		var along := (to - c).normalized()
		if not _farmstead(c, along.angle() + PI * 0.5, 1.0, true):
			continue
		_add_road(_bend([c + along * 9.0, c.lerp(to, 0.5) + along.orthogonal() * rng.randf_range(-0.14, 0.14) * gap, to]))
		for _k in range(rng.randi_range(0, 4)):
			_build(c + along * rng.randf_range(35.0, 100.0) + along.orthogonal() * (13.0 if rng.randf() < 0.5 else -13.0), _size(false), along.angle(), "house" if spec["kind"] == "block" else spec["kind"], minf(_height(false), 6.0), rng.randf_range(-0.1, 0.1))
		if rng.randf() < 0.7 and spec["kind"] != "block":
			var at := c - along * 38.0 + along.orthogonal() * rng.randf_range(-40.0, 10.0)
			orchards.append([at, along.angle() + PI, rng.randi_range(4, 7), rng.randi_range(4, 8), 8.5])
		places.append({"pos": c.round(), "kind": "farm", "name": called[n % called.size()]})
		n += 1

# ------------------------------------------------------------------ woods and the list of places

func _woods() -> Array:
	var woods: Array = []
	var most := int(WOODS_MOST[style])
	var keep_clear: Array = [[SectorLayout.HQ, 95.0], [SectorLayout.GUN_PIT, 80.0], [out["backline_depot"], 70.0], [out["forward_depot"], 60.0], [goal, 130.0], [middle, float(TOWNS[style]["reach"]) * 0.9]]
	for p in places:
		keep_clear.append([p["pos"], 60.0])
	for _try in range(most * 9):
		if woods.size() >= most:
			break
		var c := Vector2(rng.randf_range(-1380.0, 2580.0), rng.randf_range(-2250.0, 2250.0))
		var r := rng.randf_range(38.0, 92.0)
		var w := origin + c
		if world.forest(w.x, w.y) < (0.0 if style != WorldMap.Style.FIELD else -0.12) or world.inland(w.x, w.y) < 200.0 or front.grow(r * 0.7).has_point(c):
			continue
		var clear := CountryLayout._road_gap(c, out) > r + 7.0 and world.river_distance(w) > r * 0.6
		for spot in keep_clear:
			clear = clear and c.distance_to(spot[0]) > r + float(spot[1])
		for o in woods: # patches may touch, so together they make a forest
			clear = clear and c.distance_to(o[0]) > (r + float(o[1])) * 0.72
		if clear:
			woods.append([c.round(), roundf(r)])
			for _k in range(rng.randi_range(1, 3)): # a wood is never one round clump
				var r2 := r * rng.randf_range(0.45, 0.75)
				var c2 := c + Vector2.from_angle(rng.randf() * TAU) * r
				if CountryLayout._road_gap(c2, out) > r2 + 7.0 and world.river_distance(origin + c2) > r2 * 0.6 and not front.grow(r2 * 0.7).has_point(c2) and keep_clear.all(func(k: Array) -> bool: return c2.distance_to(k[0]) > r2 + float(k[1])):
					woods.append([c2.round(), roundf(r2)])
	return woods

func _sites() -> Array:
	var kind: String = {WorldMap.Style.CITY: "city", WorldMap.Style.TOWN: "village", WorldMap.Style.ROAD: "crossing", WorldMap.Style.FIELD: "farm"}[style]
	var sites: Array = [{"pos": goal, "kind": kind, "name": out["name"]}]
	for p in places:
		if p["pos"].distance_to(goal) > 60.0:
			sites.append(p)
	for s in CountryLayout._sites(world, origin, out):
		if s["kind"] in ["crossing", "wood", "hill"] and sites.all(func(o: Dictionary) -> bool: return (s["pos"] as Vector2).distance_to(o["pos"]) > 90.0):
			sites.append(s)
	return sites
