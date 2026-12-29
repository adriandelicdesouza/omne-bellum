extends RefCounted
## Countries of hexagons (docs/12): four styles of tile, borders that meet on six sides, towns packed with
## houses along their streets, fields with crops, and a war over up to 725 of them.

const BIG: Vector2i = Vector2i(25, 29)
const SMALL: Vector2i = Vector2i(7, 7)
const PATH: String = "user://test_hexagons/campaign.sqlite"
const HEIGHT: float = 2309.4 # half a hexagon 4 km wide, from its middle to its upper corner

var _sim: Node

func run(t: SceneTree) -> void:
	_sim = t.root.get_node("SectorSim")
	_test_grid(t)
	_test_styles(t)
	_test_gates(t)
	_test_styles_differ(t)
	_test_tiles(t)
	_test_ground(t)
	_test_far_houses(t)
	_test_names(t)
	_test_theatre(t)
	_test_save(t)
	_test_long_war(t)
	_sim.theatre = null
	SectorLayout.use(SectorLayout.NORMANDY)
	_sim.reset_vertical_slice_state()

func _layout(world: WorldMap, at: Vector2i) -> Dictionary:
	return CountryLayout.make("c%dr%d@%d" % [at.x, at.y, world.world_seed], "Test", {
		"seed": world.world_seed, "biome": world.biome, "cols": world.cols, "rows": world.rows, "hex": true, "col": at.x, "row": at.y
	})

## The first tile of a style, looking from the middle of the country outwards.
func _tile(world: WorldMap, style: int, skip: int = 0) -> Vector2i:
	for i in range(world.styles.size()):
		var k := (i + world.styles.size() / 2 + skip * 37) % world.styles.size()
		if world.styles[k] == style:
			return Vector2i(k % world.cols, k / world.cols)
	return Vector2i(-1, -1)

func _test_grid(t: SceneTree) -> void:
	var world := WorldMap.of(1, "europe_farmland", BIG.x, BIG.y, true)
	t.check(absf(world.size.x - 100000.0) < 4000.0 and absf(world.size.y - 100000.0) < 4000.0, "The whole country is about 100 by 100 km (%s)" % world.size)
	var even := true
	var both := true
	for at in [Vector2i(5, 6), Vector2i(5, 7)]:
		var six := WorldMap.around(at)
		for n in six:
			even = even and absf(world.centre(at.x, at.y).distance_to(world.centre(n.x, n.y)) - 4000.0) < 0.1
			both = both and WorldMap.around(n).has(at) and WorldMap.steps(at, n) == 1
	t.check(even, "All six neighbours of a tile lie 4 km away")
	t.check(both, "and count it among theirs")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var once := true
	for _i in range(400): # any spot well inside the country belongs to exactly one tile
		var p := Vector2(rng.randf_range(5000.0, 95000.0), rng.randf_range(5000.0, 95000.0))
		var owners := 0
		for row in range(BIG.y):
			if absf(world.centre(0, row).y - p.y) < 2400.0:
				for col in range(BIG.x):
					owners += 1 if WorldMap.inside_hex(p - world.centre(col, row)) > 0.0 else 0
		once = once and owners == 1
	t.check(once, "Hexagons cover the country without gaps or overlaps")
	t.check(WorldMap.inside_hex(Vector2(0.0, HEIGHT - 1.0)) >= 0.0 and WorldMap.inside_hex(Vector2(1999.0, HEIGHT - 10.0)) < 0.0, "They stand on a point")

func _test_styles(t: SceneTree) -> void:
	for biome in SectorGenerator.BIOMES:
		var world := WorldMap.of(7, biome, BIG.x, BIG.y, true)
		var count := [0, 0, 0, 0]
		for s in world.styles:
			count[s] += 1
		t.check(count[WorldMap.Style.CITY] >= 15 and count[WorldMap.Style.TOWN] >= 50 and count[WorldMap.Style.ROAD] >= 60 and count[WorldMap.Style.FIELD] >= 300, "Every %s country has cities, towns, roads and fields (%s)" % [biome, count])
		t.check(world.style_of(0, BIG.y / 2) == WorldMap.Style.CITY and world.style_of(BIG.x - 1, BIG.y / 2) == WorldMap.Style.CITY, "Both capitals are cities (%s)" % biome)
		var near := 99
		for i in range(world.styles.size()):
			for k in range(i):
				if world.styles[i] == WorldMap.Style.CITY and world.styles[k] == WorldMap.Style.CITY:
					near = mini(near, WorldMap.steps(Vector2i(i % BIG.x, i / BIG.x), Vector2i(k % BIG.x, k / BIG.x)))
		t.check(near >= 3, "No two cities lie side by side (%s, nearest %d steps)" % [biome, near])

## What a tile thinks of a border and what its neighbour thinks is the same.
func _test_gates(t: SceneTree) -> void:
	var world := WorldMap.of(9, "europe_farmland", BIG.x, BIG.y, true)
	var agree := true
	var on_edge := true
	var highways := 0
	for row in range(1, BIG.y - 1, 3):
		for col in range(1, BIG.x - 1, 2):
			var at := Vector2i(col, row)
			var six := WorldMap.around(at)
			for gate in world.gates(col, row):
				var n: Vector2i = six[gate["side"]]
				highways += int(gate["highway"])
				on_edge = on_edge and absf(WorldMap.inside_hex((gate["at"] as Vector2) - world.centre(col, row))) < 1.0
				agree = agree and world.gates(n.x, n.y).any(func(o: Dictionary) -> bool: return (o["at"] as Vector2).distance_to(gate["at"]) < 1.0 and o["highway"] == gate["highway"])
	t.check(on_edge, "Roads leave a tile on its edge")
	t.check(agree, "and its neighbour takes them up at the same spot")
	t.check(highways > 20, "Highways cross the country (%d crossings looked at)" % highways)

func _test_styles_differ(t: SceneTree) -> void:
	for biome in SectorGenerator.BIOMES:
		var world := WorldMap.of(3, biome, BIG.x, BIG.y, true)
		var houses := [0, 0, 0, 0]
		var streets := [0, 0, 0, 0]
		var kinds: Array = [[], [], [], []]
		for style in range(4):
			for skip in range(2):
				var l := _layout(world, _tile(world, style, skip))
				houses[style] += l["buildings"].size() / 2
				streets[style] += l["side_roads"].size() / 2
				kinds[style].append_array(l["sites"].map(func(s: Dictionary) -> String: return s["name"]))
		t.check(houses[WorldMap.Style.TOWN] >= 180 and houses[WorldMap.Style.CITY] >= houses[WorldMap.Style.TOWN] * 1.5, "%s towns have hundreds of houses and cities more (%s)" % [biome, houses])
		t.check(houses[WorldMap.Style.FIELD] < 90 and houses[WorldMap.Style.ROAD] < 110, "while fields and crossroads have few (%s)" % biome)
		t.check(streets[WorldMap.Style.CITY] > streets[WorldMap.Style.TOWN] and streets[WorldMap.Style.TOWN] >= 25, "Their streets make a network (%s, %s)" % [biome, streets])
		t.check(kinds[WorldMap.Style.TOWN].has("the hospital") and kinds[WorldMap.Style.TOWN].has("the cemetery"), "A %s town has a hospital and a cemetery to fight over" % biome)
		t.check(kinds[WorldMap.Style.ROAD].has("the supply yard") and not kinds[WorldMap.Style.FIELD].has("the supply yard"), "and only a %s road tile has the supply yard" % biome)

## Corners and middles of the long sides of a house.
func _outline(b: Dictionary, grow: float = 0.0) -> Array:
	var half: Vector2 = (b["s"] as Vector2) * 0.5 + Vector2.ONE * grow
	return [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0), Vector2.ZERO].map(func(k: Vector2) -> Vector2: return b["c"] + (half * k).rotated(-deg_to_rad(float(b["yaw"]))))

func _holds(b: Dictionary, p: Vector2) -> bool:
	var local := (p - (b["c"] as Vector2)).rotated(deg_to_rad(float(b["yaw"])))
	return absf(local.x) < b["s"].x * 0.5 - 0.05 and absf(local.y) < b["s"].y * 0.5 - 0.05

func _test_tiles(t: SceneTree) -> void:
	for biome in SectorGenerator.BIOMES:
		var world := WorldMap.of(5, biome, BIG.x, BIG.y, true)
		var apart := true
		var off_road := true
		var dry := true
		var inside := true
		var open := true
		var reach := true
		for style in range(4):
			for skip in range(3):
				var at := _tile(world, style, skip)
				var l := _layout(world, at)
				var origin := world.home(at.x, at.y)
				var roads: Array = [[l["main_road"], 4.0]] + (l["side_roads"] as Array).map(func(r: Array) -> Array: return [r, 2.6])
				for b in l["buildings"]:
					var shape := _outline(b)
					dry = dry and world.river_distance(origin + b["c"]) > 0.0
					inside = inside and WorldMap.inside_hex((b["c"] as Vector2) + WorldMap.HQ_FROM_CENTRE) > 0.0
					for o in l["buildings"]:
						if not is_same(o, b) and (o["c"] as Vector2).distance_squared_to(b["c"]) < 2500.0:
							for p in shape:
								apart = apart and not _holds(o, p)
				for r in roads:
					var line: Array = r[0]
					for i in range(line.size() - 1):
						var lo: Vector2 = (line[i] as Vector2).min(line[i + 1]) - Vector2.ONE * 30.0
						var box := Rect2(lo, (line[i] as Vector2).max(line[i + 1]) + Vector2.ONE * 30.0 - lo)
						for b in l["buildings"]:
							if box.has_point(b["c"]):
								for p in _outline(b):
									off_road = off_road and (p as Vector2).distance_to(Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])) > float(r[1])
				for key in ["alpha_start", "bravo_start", "east_1_start", "east_2_start", "forward_depot", "backline_depot"]:
					var p: Vector2 = l[key]
					dry = dry and world.river_distance(origin + p) > 0.0
					open = open and l["buildings"].all(func(b: Dictionary) -> bool: return not _holds(b, p))
				reach = reach and (l["village"] as Vector2).length() <= 900.0
		t.check(apart, "No two %s houses stand in one another" % biome)
		t.check(off_road, "and none on a street")
		t.check(dry and inside, "or in a river, or outside its hexagon")
		t.check(open, "Both lines and the depots of a %s tile stand clear of houses" % biome)
		t.check(reach, "The guns at headquarters reach every %s objective" % biome)
		var a := _tile(world, WorldMap.Style.TOWN)
		var first := var_to_str(_layout(world, a))
		WorldMap.of(6, biome, 9, 5)
		t.check(first == var_to_str(_layout(WorldMap.of(5, biome, BIG.x, BIG.y, true), a)), "D10: the same seed gives the same %s town" % biome)

## Neighbours on the slanted sides meet at one height, and the fields a man sees are those on his map.
func _test_ground(t: SceneTree) -> void:
	var world := WorldMap.of(3, "europe_farmland", BIG.x, BIG.y, true)
	var at := Vector2i(12, 14)
	var six := WorldMap.around(at)
	var levels: Array = [] # of spots on the border, seen from this side
	var spots: Array = []
	SectorLayout.use(_layout(world, at))
	var ground := SectorTerrain.shared()
	for side in range(6):
		for k in range(-6, 7):
			var p := (world.centre(at.x, at.y) + world.centre(six[side].x, six[side].y)) * 0.5
			p += (world.centre(six[side].x, six[side].y) - p).normalized().orthogonal() * k * 170.0
			spots.append([side, p])
			var q := p - SectorLayout.ORIGIN
			levels.append(ground.base_height_at(q.x, q.y) + ground.datum)
	t.check(spots.all(func(s: Array) -> bool: return Rect2(SectorLayout.MIN_X, SectorLayout.MIN_Z, SectorLayout.SIZE_M, SectorLayout.SIZE_M).has_point((s[1] as Vector2) - SectorLayout.ORIGIN)), "The ground of a tile reaches all six borders")
	var fields := ground.fields
	var back := 0.0
	var crops: Dictionary = {}
	for k in range(300):
		var p := Vector2(-1300.0 + (k % 20) * 190.0, -1000.0 + (k / 20) * 140.0)
		back = maxf(back, fields.from_field(fields.to_field(p)).distance_to(p))
		crops[int(fields.at(p).x)] = true
	t.check(back < 0.5, "Field lines are found where they were drawn (%.2f m off)" % back)
	t.check(crops.size() >= 5, "Fields grow different things (%d kinds)" % crops.size())
	var gap := 0.0
	for side in [1, 2, 4]:
		SectorLayout.use(_layout(world, six[side]))
		ground = SectorTerrain.shared()
		for i in range(spots.size()):
			if spots[i][0] == side:
				var q: Vector2 = (spots[i][1] as Vector2) - SectorLayout.ORIGIN
				gap = maxf(gap, absf(ground.base_height_at(q.x, q.y) + ground.datum - levels[i]))
	t.check(gap < 5.0, "Hexagons have one height at their slanted borders (%.1f m apart)" % gap)
	var out := SectorLayout.keep_inside(Vector2(9000.0, 9000.0), 20.0)
	t.check(absf(WorldMap.inside_hex(out + WorldMap.HQ_FROM_CENTRE) - 20.0) < 1.0 and SectorLayout.keep_inside(Vector2(30.0, 40.0), 20.0) == Vector2(30.0, 40.0), "A man is kept inside the hexagon, and left alone within it")
	for style in range(4):
		SectorLayout.use(_layout(world, _tile(world, style)))
		ground = SectorTerrain.shared()
		var wet := 0
		var steep := 0.0
		for k in range(int(SectorLayout.road_length() / 5.0)):
			var p := SectorLayout.road_point(k * 5.0)
			var q := SectorLayout.road_point(k * 5.0 + 5.0)
			wet += int(ground.depth_at(p) > 0.0)
			steep = maxf(steep, absf(ground.height_at(q.x, q.y) - ground.height_at(p.x, p.y)) / 5.0)
		t.check(wet == 0 and steep < 0.35, "Lorries get through a tile of style %d dry (%d wet, steepest %.2f)" % [style, wet, steep])

func _start(country_seed: int, size: Vector2i, biome: String = "europe_farmland") -> TheatreSim:
	_sim.start_campaign(country_seed, biome, {"opening": "outpost", "tension": 3.0, "country": size, "hex": true})
	return _sim.theatre

func _test_names(t: SceneTree) -> void:
	for biome in SectorGenerator.BIOMES:
		var world := WorldMap.of(8, biome, BIG.x, BIG.y, true)
		var names := CountryLayout.tile_names(world, SectorGenerator.NAMES[biome])
		var towns: Dictionary = {}
		var n := 0
		for i in range(names.size()):
			if world.styles[i] >= WorldMap.Style.TOWN:
				towns[names[i]] = true
				n += 1
		t.check(names.size() == 725 and towns.size() == n, "No two %s cities or towns share a name (%d)" % [biome, n])
		t.check(not towns.keys().any(func(s: String) -> bool: return s.ends_with(" farm") or s.ends_with(" crossroads")), "and none is called after a farm")

func _test_theatre(t: SceneTree) -> void:
	var th := _start(21, BIG)
	t.check(th.hex and th.sectors.size() == 725 and th.contested_ids().size() == 29, "The whole country has 725 tiles and 29 fronts")
	t.check(th.sectors[th.active_id]["row"] == 14 and th.style_of(th.sectors[th.active_id]) == WorldMap.Style.TOWN, "The war opens before a town on the capitals' road")
	var worth := 0.0
	for rec in th.sectors.values():
		worth += th.worth(rec)
	t.check(absf(worth / 725.0 - 1.0) < 0.15, "What tiles are worth adds up to about one each (%.2f)" % (worth / 725.0))
	var city := {"col": 0, "row": 14}
	t.check(th.worth(city) > 2.0 * th.worth(th.sectors[th.active_id]) - 0.1, "A city means twice what a town does")
	var sheet := TheatreMapView.new()
	sheet.size = Vector2(950.0, 677.0)
	t.root.add_child(sheet)
	var box := VBoxContainer.new()
	var actions: Array[Callable] = []
	sheet.fill(box, actions)
	t.check(actions.size() <= 8, "D16: the theatre sheet and its way back fit nine keys (%d)" % (actions.size() + 1))
	var world := WorldMap.of(21, "europe_farmland", BIG.x, BIG.y, true)
	for zoom in [1.0, 4.0]:
		sheet.zoom_to(zoom, Vector2(475.0, 338.0))
		var found := true
		for id in ["c0r0", "c24r28", "c12r14", "c7r9"]:
			var rec: Dictionary = th.sectors[id]
			found = found and sheet.tile_at(sheet._on_sheet(world.centre(rec["col"], rec["row"]) + Vector2(300.0, -1500.0))) == id
		t.check(found, "A click finds the hexagon under it at %.0fx" % zoom)
	box.free()
	sheet.free()

func _test_save(t: SceneTree) -> void:
	var th := _start(23, SMALL, "mountain_valley")
	for _i in range(20):
		_sim.step_simulation(0.5)
	th.tick(300.0)
	var ground: float = _sim.terrain.height_at(333.0, 444.0)
	var houses := SectorLayout.BUILDINGS.size()
	var names := th.sectors.values().map(func(r: Dictionary) -> String: return r["name"])
	t.check(CampaignStore._write(CampaignStore.capture(_sim), PATH).is_empty(), "D10: a war over hexagons is written")
	_sim.start_campaign(99)
	CampaignStore.apply(_sim, CampaignStore.load_file(PATH))
	th = _sim.theatre
	t.check(th.hex and th.cols == 7 and SectorLayout.WORLD.hex, "D10: and comes back as hexagons")
	t.check(_sim.terrain.height_at(333.0, 444.0) == ground and SectorLayout.BUILDINGS.size() == houses and th.sectors.values().map(func(r: Dictionary) -> String: return r["name"]) == names, "D10: with the same ground, houses and names")
	DirAccess.remove_absolute(PATH)
	DirAccess.remove_absolute(PATH.get_base_dir())
	var kept := th.capture_theatre()
	kept.erase("hex") # as written before there were hexagons
	var old := TheatreSim.new(_sim)
	old.restore_theatre(kept)
	t.check(not old.hex, "D20: a war saved before there were hexagons has none")

## A city of 700 houses is drawn as whole blocks from far away, and no house may be missing from them.
func _test_far_houses(t: SceneTree) -> void:
	var world := WorldMap.new(3, "europe_farmland", BIG.x, BIG.y, true)
	SectorLayout.use(_layout(world, _tile(world, WorldMap.Style.CITY)))
	_sim.terrain = SectorTerrain.shared()
	var view := StructuresView.new()
	t.root.add_child(view)
	view._build_houses()
	var whole := 0
	var tied := 0
	var near_enough := 0
	var blocks := {}
	for n in view.get_children():
		if String(n.name).begins_with("Block_"):
			blocks[n] = true
	for n in view.get_children():
		if blocks.has(n):
			continue
		whole += 1
		var block := n.get_node_or_null(n.visibility_parent) if not n.visibility_parent.is_empty() else null
		if blocks.has(block):
			tied += 1
			near_enough += int(Vector2(n.position.x - block.position.x, n.position.z - block.position.z).length() < 60.0)
	var landmarks := SectorLayout.BUILDINGS.filter(func(b: Dictionary) -> bool: return b["kind"] in ["church", "fort", "silo"]).size()
	t.check(whole == SectorLayout.BUILDINGS.size() and whole > 500, "Every house of a city is built (%d)" % whole)
	t.check(tied == whole - landmarks and near_enough == tied, "Every house but the landmarks gives way to the block it stands in (%d)" % tied)
	t.check(blocks.size() * 4 < whole, "A far city is drawn as a few blocks instead of house by house (%d)" % blocks.size())
	view.free()

func _test_long_war(t: SceneTree) -> void:
	for plan in [[SMALL, 8], [BIG, 1]]:
		var th := _start(31, plan[0])
		var least := 0
		for _hour in range(int(plan[1]) * 24):
			if not th.result.is_empty():
				break
			th.tick(3600.0 / GameState.CLOCK_SEC_PER_SECTOR_SEC)
			for side in ["friendly", "enemy"]:
				least = mini(least, int(th.manpower[side]))
		t.check(least >= 0, "No army sends men it does not have (%s)" % plan[0])
		t.check(th.contested_ids().size() <= plan[0].y, "At most one front in each row after %d days (%d)" % [plan[1], th.contested_ids().size()])
