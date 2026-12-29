extends RefCounted
## Generated countries (docs/12): one continuous land from a seed, regions that meet at their borders,
## ground a camp and a battle fit on, water that matters, and wars of every size.

const SIZES: Array[Vector2i] = [Vector2i(5, 3), Vector2i(7, 5), Vector2i(9, 5), Vector2i(11, 7)]
const PATH: String = "user://test_country/campaign.sqlite"

var _sim: Node

func run(t: SceneTree) -> void:
	_sim = t.root.get_node("SectorSim")
	_test_same_seed(t)
	_test_land_is_smooth(t)
	_test_borders_meet(t)
	_test_many_layouts(t)
	_test_ground(t)
	_test_wading(t)
	_test_lorry_and_river(t)
	_test_sizes(t)
	_test_front_names(t)
	_test_save(t)
	_test_old_wars(t)
	_test_long_war(t)
	_sim.theatre = null
	SectorLayout.use(SectorLayout.NORMANDY)
	_sim.reset_vertical_slice_state()

func _country(country_seed: int, biome: String, size: Vector2i, col: int, row: int) -> Dictionary:
	return {"seed": country_seed, "biome": biome, "cols": size.x, "rows": size.y, "col": col, "row": row}

func _layout(country_seed: int, biome: String, size: Vector2i, col: int, row: int) -> Dictionary:
	return CountryLayout.make("c%dr%d@%d" % [col, row, country_seed], "Test", _country(country_seed, biome, size, col, row))

func _test_same_seed(t: SceneTree) -> void:
	for biome in SectorGenerator.BIOMES:
		var a := var_to_str(_layout(5, biome, SIZES[2], 4, 2))
		WorldMap.of(6, biome, 9, 5) # another country in between
		t.check(a == var_to_str(_layout(5, biome, SIZES[2], 4, 2)), "D10: the same seed gives the same %s region" % biome)
		t.check(a != var_to_str(_layout(6, biome, SIZES[2], 4, 2)), "Another seed gives another %s region" % biome)

## The open land has steep slopes but no steps: where ten metres rise a lot, each single metre of them
## rises only its share.
func _test_land_is_smooth(t: SceneTree) -> void:
	for biome in SectorGenerator.BIOMES:
		var worst := 0.0
		for country_seed in [1, 4]:
			var world := WorldMap.of(country_seed, biome, 9, 5)
			for line in range(8):
				for axis in [Vector2.RIGHT, Vector2.DOWN]:
					var from: Vector2 = Vector2.ONE * (900.0 + line * 2290.0) * (Vector2.ONE - axis)
					var last := NAN
					for k in range(1000):
						var p: Vector2 = from + axis * k * 14.0
						var h := world.height(p.x, p.y)
						if absf(h - last) > 4.0:
							for m in range(14):
								var a: Vector2 = p - axis * m
								worst = maxf(worst, absf(world.height(a.x, a.y) - world.height(a.x - axis.x, a.y - axis.y)))
						last = h
		t.check(worst < 1.8, "Open %s land has no steps (at most %.1f m in one)" % [biome, worst])

## Neighbours are cut from one land, so their shared edge has the same height and the road goes on.
func _test_borders_meet(t: SceneTree) -> void:
	for biome in ["europe_farmland", "mountain_valley"]:
		SectorLayout.use(_layout(3, biome, SIZES[2], 4, 2))
		var ground := SectorTerrain.shared()
		var west: Array = []
		for k in range(41):
			west.append(ground.base_height_at(SectorLayout.MIN_X + SectorLayout.SIZE_M - 4.0, -1900.0 + k * 95.0) + ground.datum)
		var road_out: Vector2 = SectorLayout.MAIN_ROAD[-1] + SectorLayout.ORIGIN
		SectorLayout.use(_layout(3, biome, SIZES[2], 5, 2))
		ground = SectorTerrain.shared()
		var gap := 0.0
		for k in range(41):
			gap = maxf(gap, absf(west[k] - (ground.base_height_at(SectorLayout.MIN_X, -1900.0 + k * 95.0) + ground.datum)))
		t.check(gap < 5.0, "%s regions have one height at their border (%.1f m apart)" % [biome, gap])
		var road_in: Vector2 = SectorLayout.MAIN_ROAD[0] + SectorLayout.ORIGIN
		t.check(road_out.distance_to(road_in) < 30.0, "The %s road goes on into the next region (%.0f m apart)" % [biome, road_out.distance_to(road_in)])

func _test_many_layouts(t: SceneTree) -> void:
	for biome in SectorGenerator.BIOMES:
		var dry := true
		var in_range := true
		var least_sites := 999
		var well_formed := true
		var on_map := true
		for country_seed in range(1, 7):
			for at in [Vector2i(0, 0), Vector2i(4, 2), Vector2i(4, 4), Vector2i(8, 2)]:
				var l := _layout(country_seed, biome, SIZES[2], at.x, at.y)
				var world := WorldMap.of(country_seed, biome, 9, 5)
				var origin := WorldMap.origin_of(at.x, at.y)
				for key in ["village", "alpha_start", "bravo_start", "east_1_start", "east_2_start", "forward_depot"]:
					var p: Vector2 = l[key]
					dry = dry and world.river_distance(origin + p) > 0.0 and world.inland(origin.x + p.x, origin.y + p.y) > 0.0
				dry = dry and world.river_distance(origin) > 30.0
				in_range = in_range and (l["village"] as Vector2).length() <= 900.0
				least_sites = mini(least_sites, l["sites"].size())
				for site in l["sites"]:
					well_formed = well_formed and site["pos"] is Vector2 and site["kind"] in ["village", "farm", "crossing", "wood", "hill"]
					on_map = on_map and absf(site["pos"].y) <= 2000.0 and site["pos"].x >= -1400.0 and site["pos"].x <= 2600.0
		t.check(dry, "Camps, lines and towns of 24 %s regions are on dry land" % biome)
		t.check(in_range, "The guns at headquarters reach every %s town" % biome)
		t.check(least_sites >= 8, "Every %s region has places worth holding (at least %d)" % [biome, least_sites])
		t.check(well_formed and on_map, "Each %s place has a kind and lies in its region" % biome)

func _test_ground(t: SceneTree) -> void:
	var bridges := 0
	for biome in SectorGenerator.BIOMES:
		for country_seed in [1, 2]:
			SectorLayout.use(_layout(country_seed, biome, SIZES[2], 4, 2))
			var ground := SectorTerrain.shared()
			var what := "%s %d" % [biome, country_seed]
			var wet := 0
			var steep := 0.0
			var road := SectorLayout.road_length()
			for k in range(int(road / 5.0)):
				var p := SectorLayout.road_point(k * 5.0)
				var q := SectorLayout.road_point(k * 5.0 + 5.0)
				wet += 1 if ground.depth_at(p) > 0.0 else 0
				steep = maxf(steep, absf(ground.height_at(q.x, q.y) - ground.height_at(p.x, p.y)) / 5.0)
			t.check(wet == 0, "The main road is dry from end to end (%s, %d wet)" % [what, wet])
			t.check(steep < 0.35, "A lorry can climb the main road (%s, steepest %.2f)" % [what, steep])
			var clear := true
			for b in SectorLayout.BUILDINGS:
				clear = clear and ground.depth_at(b["c"]) <= 0.0
				var near := INF
				for i in range(SectorLayout.MAIN_ROAD.size() - 1):
					near = minf(near, (b["c"] as Vector2).distance_to(Geometry2D.get_closest_point_to_segment(b["c"], SectorLayout.MAIN_ROAD[i], SectorLayout.MAIN_ROAD[i + 1])))
				clear = clear and near > 5.0
			t.check(clear, "No house stands in water or on the main road (%s)" % what)
			for b in SectorLayout.BRIDGES:
				bridges += 1
				var m: Vector2 = (b["a"] + b["b"]) * 0.5
				t.check(ground.height_at(m.x, m.y) > float(b["water"]) - ground.datum + 0.5 and ground.depth_at(m) <= 0.0, "A bridge carries its road over the water (%s)" % what)
	t.check(bridges > 0, "Roads meet rivers somewhere (%d bridges)" % bridges)

## Water slows a man and hides nobody's way: deep water is for swimmers, and nobody here swims.
func _test_wading(t: SceneTree) -> void:
	for country_seed in range(1, 12):
		SectorLayout.use(_layout(country_seed, "europe_farmland", SIZES[2], 4, 2))
		var ground := SectorTerrain.shared()
		var near := WorldMap.of(country_seed, "europe_farmland", 9, 5).rivers_in(Rect2(SectorLayout.ORIGIN + Vector2(-1300, -900), Vector2(3700, 1800)))
		for r in near:
			for i in range(r["pos"].size()):
				var p := WorldMap.of(country_seed, "europe_farmland", 9, 5).river_point(r, i) - SectorLayout.ORIGIN
				if SectorLayout.contains(p) and ground.depth_at(p) > 0.3 and ground.depth_at(p) < 1.5:
					t.check(ground.speed_at(p) < 0.5, "Wading is slow")
					return
	t.check(false, "Some river among eleven farmland regions can be waded")

## A lorry driven straight at a river stops at the bank, and crosses by the bridge.
func _test_lorry_and_river(t: SceneTree) -> void:
	for country_seed in range(1, 12):
		_start(country_seed, SIZES[2], "mountain_valley")
		if SectorLayout.BRIDGES.is_empty():
			continue
		var bridge: Dictionary = SectorLayout.BRIDGES[0]
		var along: Vector2 = ((bridge["b"] as Vector2) - bridge["a"]).normalized()
		var truck: Dictionary = _sim.entities["logi_truck_1"]
		truck["fuel"] = 50.0
		for beside in [0.0, 60.0]:
			var from: Vector2 = (bridge["a"] as Vector2) - along * 25.0 + along.orthogonal() * beside
			var deepest := 0.0
			truck["pos"] = SectorLayout.flat3(from)
			truck["yaw_rad"] = atan2(-along.x, -along.y)
			truck["speed"] = 0.0
			truck["steer"] = 0.0
			for _k in range(600):
				_sim.drive_truck(1.0, 0.0, 0.05)
				deepest = maxf(deepest, _sim.terrain.depth_at(Vector2(truck["pos"].x, truck["pos"].z)))
			var gone := (Vector2(truck["pos"].x, truck["pos"].z) - from).dot(along)
			if beside == 0.0:
				t.check(gone > (bridge["b"] as Vector2).distance_to(bridge["a"]) + 25.0, "A lorry crosses by the bridge (%.0f m)" % gone)
			t.check(deepest <= _sim.TRUCK_FORD_M, "and never stands in deep water (%.2f m)" % deepest)
		return
	t.check(false, "Some mountain region has a bridge")

func _start(country_seed: int, size: Vector2i, biome: String = "europe_farmland") -> TheatreSim:
	_sim.start_campaign(country_seed, biome, {"opening": "outpost", "quiet_hours": 3.0, "country": size})
	return _sim.theatre

func _test_sizes(t: SceneTree) -> void:
	for size in SIZES:
		var th := _start(21, size)
		t.check(th.sectors.size() == size.x * size.y, "A country of %d by %d has that many regions" % [size.x, size.y])
		t.check(th.contested_ids().size() == size.y, "and one front on each road (%d)" % th.contested_ids().size())
		var seen: Dictionary = {}
		for rec in th.sectors.values():
			seen[rec["name"]] = true
		t.check(seen.size() == th.sectors.size(), "and no name twice (%d of %d)" % [seen.size(), th.sectors.size()])
		t.check(th.sectors[th.active_id]["row"] == th.capital_row, "and headquarters stands on the capital's road")

func _test_front_names(t: SceneTree) -> void:
	for size in SIZES:
		var th := _start(22, size)
		var roads: Dictionary = {}
		for row in range(th.rows):
			roads[WarWords.road(row)] = true
		t.check(roads.size() == th.rows, "Each of %d roads has a name of its own" % th.rows)
		var sheet := TheatreMapView.new()
		t.root.add_child(sheet)
		var box := VBoxContainer.new()
		var actions: Array[Callable] = []
		sheet.fill(box, actions)
		t.check(actions.size() <= 8, "D16: the theatre sheet and its way back fit nine keys (%d)" % (actions.size() + 1))
		box.free()
		sheet.free()

func _test_save(t: SceneTree) -> void:
	var th := _start(23, SIZES[1], "mountain_valley")
	for _i in range(40):
		_sim.step_simulation(0.5)
	th.tick(300.0)
	var names := th.sectors.values().map(func(r: Dictionary) -> String: return r["name"])
	var ground: float = _sim.terrain.height_at(333.0, 444.0)
	var men: int = _sim.entities.size()
	t.check(CampaignStore._write(CampaignStore.capture(_sim), PATH).is_empty(), "D10: a war in a generated country is written")
	_sim.start_campaign(99)
	CampaignStore.apply(_sim, CampaignStore.load_file(PATH))
	th = _sim.theatre
	t.check(th.generated and th.cols == 7 and th.rows == 5, "D10: and comes back with its size")
	t.check(th.sectors.values().map(func(r: Dictionary) -> String: return r["name"]) == names, "D10: with the same regions")
	t.check(_sim.terrain.height_at(333.0, 444.0) == ground and _sim.entities.size() == men, "D10: the same ground and the same men")
	DirAccess.remove_absolute(PATH)
	DirAccess.remove_absolute(PATH.get_base_dir())

## A war begun before there were countries keeps its fifteen sectors and its hand-made first one (D20).
func _test_old_wars(t: SceneTree) -> void:
	_sim.start_campaign(12)
	var th: TheatreSim = _sim.theatre
	t.check(not th.generated and th.sectors.size() == 15 and SectorLayout.WORLD == null, "D20: a war without a country is laid out as before")
	t.check(SectorLayout.SIZE_M == 2000.0 and SectorLayout.ID == SectorLayout.NORMANDY["id"], "D20: on the hand-made sector")

## Nobody watching: all the fronts of a big country are fought for days on end.
func _test_long_war(t: SceneTree) -> void:
	for size in [SIZES[1], SIZES[3]]:
		var th := _start(31, size, "winter_steppe")
		var least := 0
		var days := 10 if size == SIZES[1] else 3
		for _hour in range(days * 24):
			if not th.result.is_empty():
				break
			th.tick(3600.0 / GameState.CLOCK_SEC_PER_SECTOR_SEC)
			for side in ["friendly", "enemy"]:
				least = mini(least, int(th.manpower[side]))
		t.check(least >= 0, "No army sends men it does not have (%d by %d)" % [size.x, size.y])
		var owners: Dictionary = {}
		for rec in th.sectors.values():
			owners[rec["owner"]] = int(owners.get(rec["owner"], 0)) + 1
		t.check(th.contested_ids().size() <= size.y, "At most one front on each road after %d days (%s)" % [days, owners])
