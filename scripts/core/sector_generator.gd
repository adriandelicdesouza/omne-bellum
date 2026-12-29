class_name SectorGenerator
extends RefCounted
## Lays out every sector other than the hand-made one, from a seed and a biome (D8, docs/07). Each
## keeps the same bones as the opening sector (ridge, low ground, defended place on the road), so the
## fight reads the same way everywhere while the ground, fields and buildings differ.

# assumption: the shapes below are chosen by eye for each kind of country
const BIOMES: Dictionary = {
	"europe_farmland": {"hills": 8.0, "valley": 0.0, "ridge": 6.0, "boundary": "hedge", "fields": 0.7, "woods": 7, "grove": 0.6, "houses": 10, "kind": "house", "landmark": "church", "height": Vector2(5.0, 6.0), "ruin": 0.3, "spread": 0},
	"mountain_valley": {"hills": 9.0, "valley": 95.0, "ridge": 8.0, "boundary": "wall", "fields": 0.3, "woods": 3, "grove": 0.5, "houses": 11, "kind": "compound", "landmark": "fort", "height": Vector2(3.2, 4.4), "ruin": 0.2, "spread": 2},
	"desert_highway": {"hills": 4.0, "valley": 0.0, "ridge": 5.0, "boundary": "wall", "fields": 0.1, "woods": 0, "grove": 0.9, "houses": 9, "kind": "compound", "landmark": "fort", "height": Vector2(3.4, 5.0), "ruin": 0.25, "spread": 3},
	"urban_ruins": {"hills": 3.0, "valley": 0.0, "ridge": 4.0, "boundary": "wall", "fields": 0.35, "woods": 1, "grove": 0.0, "houses": 13, "kind": "block", "landmark": "block", "height": Vector2(9.0, 17.0), "ruin": 0.55, "spread": 14},
	"winter_steppe": {"hills": 5.0, "valley": 0.0, "ridge": 5.0, "boundary": "hedge", "fields": 0.28, "woods": 5, "grove": 0.2, "houses": 9, "kind": "house", "landmark": "silo", "height": Vector2(3.6, 4.6), "ruin": 0.4, "spread": 2}
}

const NAMES: Dictionary = {
	"europe_farmland": ["Haut-Merle", "Brévonne", "Courtelle", "Les Aulnettes", "Maronville", "Pont-Vernay", "Grisemont", "Boisrenard", "Trois-Moulins", "Rocheval", "Valdorne", "Saint-Orvin", "La Marlière", "Fontagny", "Écrevault"],
	"mountain_valley": ["Dara Kesh", "Tor Kandar", "Shin Baghal", "Kotal-e-Sar", "Marzagan", "Upper Zirak", "Lower Zirak", "Ghar Naray", "Paygah Bridge", "Sangdara", "Wuchkan", "Barikot Pass", "Chahar Dih", "Loy Manda", "Spinzar"],
	"desert_highway": ["Kilometre 40", "Bir Salum", "Qasr Elwan", "Tel Harun", "The Pump Station", "Wadi Sarif", "Kilometre 72", "Ain Darwa", "The Interchange", "Salt Flats", "Umm Rasham", "Old Customs Post", "Hafar Wells", "Camp Meridian", "Jebel Tawil"],
	"urban_ruins": ["Tram Depot", "Foundry District", "Riverside Blocks", "Cement Works", "Station Square", "Printworks", "North Quays", "Garden Estate", "Stadium", "Gasworks", "University Hill", "Canal Street", "Market Halls", "Power Station", "Hospital Quarter"],
	"winter_steppe": ["Novoselka", "Verkhny Lug", "Stepnaya", "Kolodezi", "Grain Terminal", "Sadovoye", "Zarechny", "Balka Three", "Old Collective", "Ternovka", "Poplar Station", "Kurgan Farm", "Lozovy Yar", "Berestki", "Mill Crossing"]
}

static func known(biome: String) -> bool:
	return BIOMES.has(biome)

## The sector's layout. The same id, seed and biome always give the same ground.
static func make(id: String, title: String, biome: String, sector_seed: int) -> Dictionary:
	if id == SectorLayout.NORMANDY["id"]:
		return SectorLayout.NORMANDY
	var b: Dictionary = BIOMES.get(biome, BIOMES["europe_farmland"])
	var rng := RandomNumberGenerator.new()
	rng.seed = sector_seed
	var goal := Vector2(roundf(rng.randf_range(618.0, 672.0)), roundf(rng.randf_range(-55.0, 55.0)))
	var ridge_x := rng.randf_range(302.0, 324.0)
	var low_x := rng.randf_range(380.0, 398.0)
	var fz := rng.randf_range(-34.0, 26.0)
	var enemy_x := goal.x - 72.0
	var mid_x := (ridge_x + 16.0 + enemy_x) * 0.5
	var road: Array[Vector2] = [
		Vector2(-700.0, rng.randf_range(-110.0, 110.0)), Vector2(-430.0, rng.randf_range(-45.0, 60.0)), Vector2(-260.0, rng.randf_range(-8.0, 22.0)),
		Vector2(-130.0, -14.0), Vector2(-30.0, -24.0), Vector2(60.0, -22.0), Vector2(150.0, lerpf(-22.0, fz, 0.55)), Vector2(232.0, fz),
		Vector2(ridge_x + 14.0, lerpf(fz, goal.y, 0.3) + rng.randf_range(-8.0, 8.0)), Vector2(mid_x, lerpf(fz, goal.y, 0.6) + rng.randf_range(-14.0, 14.0)),
		Vector2(enemy_x + 2.0, goal.y + rng.randf_range(-5.0, 5.0)), goal + Vector2(0.0, 2.0), goal + Vector2(100.0, rng.randf_range(-24.0, 24.0)),
		Vector2(890.0, goal.y + rng.randf_range(-50.0, 50.0)), Vector2(1300.0, rng.randf_range(-120.0, 120.0))
	]
	var hx := ridge_x + 16.0
	var zh := _road_z(road, hx)
	var zm := _road_z(road, mid_x)
	var ze := _road_z(road, enemy_x)
	var back := Vector2(-260.0, _road_z(road, -260.0) + 12.0)
	var out := {
		"id": id, "name": title, "biome": biome,
		"noise_seed": rng.randi() % 100000, "tree_seed": rng.randi() % 100000, "hedge_seed": rng.randi() % 100000,
		"hills_m": b["hills"], "valley_m": b["valley"],
		"ridges": [[ridge_x, b["ridge"], 62.0], [low_x + 42.0, -3.0, 70.0], [goal.x + 10.0, 2.5, 95.0]],
		"boundary": b["boundary"], "field_chance": b["fields"],
		"backline_depot": back, "forward_depot": Vector2(232.0, fz - 16.0), "village": goal,
		"alpha_start": Vector2(hx - 5.0, zh - 46.0), "bravo_start": Vector2(hx - 5.0, zh + 46.0),
		"east_1_start": Vector2(enemy_x - 6.0, ze - 46.0), "east_2_start": Vector2(enemy_x - 2.0, ze + 52.0),
		"mid_north": Vector2(mid_x, zm - 100.0), "mid_south": Vector2(mid_x, zm + 74.0),
		"friendly_replacements": Vector2(70.0, -10.0), "enemy_replacements": Vector2(890.0, goal.y - 20.0),
		"main_road": road,
		"sunken_lane": [
			Vector2(low_x + 14.0, -420.0), Vector2(low_x + 4.0, -210.0), Vector2(low_x - 4.0, -60.0), Vector2(low_x, 60.0),
			Vector2(low_x - 8.0, 220.0), Vector2(low_x + 8.0, 430.0)
		],
		"front_hedges": front_hedges(hx, zh, mid_x, zm, enemy_x, ze)
	}
	out["woods"] = _woods(rng, int(b["woods"]), road, out)
	out["orchard"] = [Vector2(mid_x + 22.0, zm + 74.0), 6, 7, 8.5] if rng.randf() < float(b["grove"]) else []
	out["buildings"] = _buildings(rng, b, road, goal, mid_x, out)
	return out

## Boundaries along both lines and across no man's land, with covered approaches on the flanks.
static func front_hedges(hx: float, zh: float, mid_x: float, zm: float, enemy_x: float, ze: float) -> Array:
	return [
		[Vector2(hx + 2.0, zh - 170.0), Vector2(hx, zh - 60.0)], [Vector2(hx, zh - 60.0), Vector2(hx - 1.0, zh - 12.0)],
		[Vector2(hx, zh + 12.0), Vector2(hx + 2.0, zh + 70.0)], [Vector2(hx + 2.0, zh + 70.0), Vector2(hx + 9.0, zh + 175.0)],
		[Vector2(mid_x - 4.0, zm - 180.0), Vector2(mid_x + 4.0, zm - 38.0)], [Vector2(mid_x + 4.0, zm + 32.0), Vector2(mid_x - 5.0, zm + 178.0)],
		[Vector2(enemy_x - 2.0, ze - 172.0), Vector2(enemy_x + 2.0, ze - 18.0)], [Vector2(enemy_x + 3.0, ze + 22.0), Vector2(enemy_x + 10.0, ze + 180.0)],
		[Vector2(hx + 2.0, zh - 170.0), Vector2(mid_x - 4.0, zm - 180.0)], [Vector2(mid_x - 4.0, zm - 180.0), Vector2(enemy_x - 2.0, ze - 172.0)],
		[Vector2(hx + 9.0, zh + 175.0), Vector2(mid_x - 5.0, zm + 178.0)], [Vector2(mid_x - 5.0, zm + 178.0), Vector2(enemy_x + 10.0, ze + 180.0)],
		[Vector2(196.0, zh - 150.0), Vector2(hx + 2.0, zh - 170.0)], [Vector2(206.0, zh + 140.0), Vector2(hx + 9.0, zh + 175.0)],
		[Vector2(262.0, zh - 160.0), Vector2(266.0, zh - 44.0)], [Vector2(262.0, zh + 30.0), Vector2(258.0, zh + 155.0)]
	]

static func _road_z(road: Array[Vector2], x: float) -> float:
	for i in range(road.size() - 1):
		if x <= road[i + 1].x:
			return lerpf(road[i].y, road[i + 1].y, clampf((x - road[i].x) / (road[i + 1].x - road[i].x), 0.0, 1.0))
	return road[road.size() - 1].y

static func _woods(rng: RandomNumberGenerator, count: int, road: Array[Vector2], out: Dictionary) -> Array:
	var woods: Array = []
	for _try in range(count * 14):
		if woods.size() >= count:
			break
		var r := rng.randf_range(44.0, 82.0)
		var c := Vector2(rng.randf_range(-420.0, 1000.0), rng.randf_range(-420.0, 420.0))
		var clear := absf(c.y - _road_z(road, c.x)) > r + (150.0 if c.x > 190.0 and c.x < 740.0 else 24.0)
		for site in [SectorLayout.HQ, SectorLayout.GUN_PIT, out["backline_depot"], out["forward_depot"], out["village"]]:
			clear = clear and c.distance_to(site) > r + 70.0
		for w in woods:
			clear = clear and c.distance_to(w[0]) > r + float(w[1])
		if clear:
			woods.append([c.round(), roundf(r)])
	return woods

static func _buildings(rng: RandomNumberGenerator, b: Dictionary, road: Array[Vector2], goal: Vector2, mid_x: float, out: Dictionary) -> Array:
	var list: Array = []
	var kind: String = b["kind"]
	var tall: Vector2 = b["height"]
	var landmark := {"c": goal + Vector2(rng.randf_range(16.0, 30.0), -27.0 if rng.randf() < 0.5 else 29.0), "s": Vector2(11.0, 20.0), "yaw": 90.0, "h": 7.5, "kind": b["landmark"], "dmg": 0.2}
	if b["landmark"] == "block":
		landmark["s"] = Vector2(22.0, 14.0)
		landmark["h"] = 19.0
	elif b["landmark"] == "silo":
		landmark["s"] = Vector2(9.0, 18.0)
		landmark["h"] = 15.0
	list.append(landmark)
	# Two rows along the road through the objective
	for _try in range(160):
		if list.size() > int(b["houses"]):
			break
		var x := goal.x + rng.randf_range(-48.0, 66.0)
		var size := Vector2(rng.randf_range(9.0, 14.0), rng.randf_range(7.5, 10.0)) * (1.35 if kind == "block" else 1.0)
		var off := size.y * 0.5 + rng.randf_range(7.5, 13.0)
		var at := Vector2(x, _road_z(road, x) + (off if rng.randf() < 0.5 else -off))
		_try_building(list, {"c": at, "s": size, "yaw": rng.randf_range(-7.0, 7.0), "h": rng.randf_range(tall.x, tall.y), "kind": kind, "dmg": _ruin(rng, b["ruin"])}, out)
	# A shot-up farm between the lines and one behind our own
	for spot in [Vector2(mid_x + 18.0, _road_z(road, mid_x) - 24.0), Vector2(mid_x + 34.0, _road_z(road, mid_x) - 33.0)]:
		_try_building(list, {"c": spot, "s": Vector2(11.0, 8.0), "yaw": rng.randf_range(-25.0, 25.0), "h": minf(5.0, tall.y), "kind": "house" if kind == "block" else kind, "dmg": rng.randf_range(0.7, 0.95)}, out)
	for spot in [Vector2(120.0, 42.0), Vector2(144.0, 56.0), Vector2(-292.0, (out["backline_depot"] as Vector2).y + 24.0)]:
		var barn: bool = kind == "house"
		_try_building(list, {"c": spot, "s": Vector2(16.0, 9.0), "yaw": rng.randf_range(-20.0, 20.0), "h": minf(5.2, tall.y), "kind": "barn" if barn else ("compound" if kind == "compound" else "house"), "dmg": 0.0}, out)
	# Loose settlement on the flanks
	for _try in range(int(b["spread"]) * 6):
		if list.size() > int(b["houses"]) + 5 + int(b["spread"]):
			break
		var x := rng.randf_range(140.0, 860.0)
		var z := _road_z(road, x) + rng.randf_range(80.0, 230.0) * (1.0 if rng.randf() < 0.5 else -1.0)
		_try_building(list, {"c": Vector2(x, z), "s": Vector2(rng.randf_range(11.0, 20.0), rng.randf_range(9.0, 13.0)), "yaw": rng.randf_range(-12.0, 12.0), "h": rng.randf_range(tall.x, tall.y), "kind": kind, "dmg": _ruin(rng, b["ruin"])}, out)
	return list

static func _ruin(rng: RandomNumberGenerator, share: float) -> float:
	return rng.randf_range(0.3, 1.0) if rng.randf() < share else 0.0

## Adds a building unless it would stand on another one, on the road, or where men and lorries start.
static func _try_building(list: Array, b: Dictionary, out: Dictionary) -> void:
	var c: Vector2 = (b["c"] as Vector2).round()
	var reach: float = (b["s"] as Vector2).length() * 0.5
	for other in list:
		if c.distance_to(other["c"]) < reach + (other["s"] as Vector2).length() * 0.5 + 1.5:
			return
	var road: Array[Vector2] = out["main_road"]
	for i in range(road.size() - 1):
		if c.distance_to(Geometry2D.get_closest_point_to_segment(c, road[i], road[i + 1])) < (b["s"] as Vector2).y * 0.5 + 5.0:
			return
	for site in ["alpha_start", "bravo_start", "east_1_start", "east_2_start", "mid_north", "mid_south", "forward_depot", "backline_depot"]:
		if c.distance_to(out[site]) < reach + 14.0:
			return
	b["c"] = c
	list.append(b)
