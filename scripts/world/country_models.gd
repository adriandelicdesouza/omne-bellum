class_name CountryModels
extends RefCounted
## Everything that stands or drives in the country, built with PaintKit in metres. Houses and halls have
## their door towards +z. Posts and guns look along +z. Lines run along z, with the enemy on the +x side.
## A shape is made once and kept; the colour of its side is set on the node that shows it.

const TEAM := Color.WHITE
const HOUSE_WALLS: Array = [["a39a85", PaintKit.STONE], ["8f8674", PaintKit.STONE], ["b3a78c", PaintKit.PLASTER], ["8d6150", PaintKit.BRICK], ["a8a294", PaintKit.PLASTER]]
const HOUSE_ROOFS: Array[String] = ["7b4a38", "57585b", "6b4334", "64605a"]
const LINE_STEP: Dictionary = {"trench": 3.2, "trench_connector": 2.8, "sap": 2.6, "sandbag_wall": 3.0, "barbed_wire": 4.2, "tank_traps": 2.7}

static var _kept: Dictionary = {}


## hurt: 0 whole to 1 broken. Only defences show it.
static func building(def_id: String, tier: int = 1, state: String = "built", progress: float = 1.0, length: float = 8.0, hurt: float = 0.0) -> ArrayMesh:
	var done: float = 1.0 if state in ["built", "upgrading"] else snappedf(progress, 0.125)
	var bad: float = snappedf(hurt, 0.34)
	var key: String = "%s|%d|%.3f|%.1f|%.2f|%s" % [def_id, tier, done, snappedf(length, 0.5), bad, state == "upgrading"]
	if not _kept.has(key):
		var k := PaintKit.new()
		_build(k, def_id, tier, done, length, bad)
		if state == "upgrading":
			_poles(k, def_id)
		_kept[key] = k.mesh()
	return _kept[key]


static func _build(k: PaintKit, id: String, tier: int, done: float, length: float, bad: float) -> void:
	if LINE_STEP.has(id):
		_line(k, id, tier, done, length, bad)
		return
	var works: bool = CountryWar.DEFENCE_WORTH.has(id)
	if done < 1.0:
		k.at(0.0, 0.0, 0.0)
		if works or id == "watchtower":
			_started(k, done)
		else:
			scaffold(k, done)
		return
	k.at(0.0, 0.0, 0.0, -PI / 2.0 if works else 0.0)
	match id:
		"town_hall", "relic_base":
			k.at(0.0, 0.0, 0.0, 0.0, 1.35)
			base(k, true, tier)
		"fob", "command_post", "bunker_core":
			k.at(0.0, 0.0, 0.0, 0.0, 1.2)
			base(k, false, tier)
		"refinery":
			k.at(0.0, 0.0, 0.0, 0.0, 1.35)
			refinery(k)
		"factory":
			k.at(0.0, 0.0, 0.0, 0.0, 1.3)
			factory(k)
		"vehicle_garage":
			k.at(0.0, 0.0, 0.0, 0.0, 1.25)
			garage(k)
		"storage_depot": depot(k)
		"resource_mine": mine(k)
		"barracks": barracks(k)
		"field_hospital": hospital(k)
		"watchtower": tower(k)
		"minefield": mines(k)
		"rifle_pit": pit(k)
		"dugout": dugout(k)
		"rifle_pillbox", "mg_pillbox", "at_pillbox": post(k, id, bad)
		"howitzer_garrison": casemate(k, tier, bad)
		_: bunker(k, id, tier, bad)


# ------------------------------------------------------------------ the country's own

static func house(k: PaintKit, w: float, d: float, h: float, rng: RandomNumberGenerator, broken: bool = false) -> void:
	var wall: Array = HOUSE_WALLS[rng.randi_range(0, HOUSE_WALLS.size() - 1)]
	var c := Color(wall[0])
	var m: int = wall[1]
	var rc := Color(HOUSE_ROOFS[rng.randi_range(0, 3)])
	if broken:
		TownModels.opened(k, w, d, h, rng, c, m)
		return
	k.box(0.0, -1.2, 0.0, w, h + 1.2, d, c, m)
	var rise: float = d * rng.randf_range(0.42, 0.55)
	k.roof(0.0, h, 0.0, w, rise, d, rc, PaintKit.TILES, c, m)
	k.box(w * rng.randf_range(0.2, 0.38) * (-1.0 if rng.randf() < 0.5 else 1.0), h + rise * 0.45, d * 0.12, 0.6, rise * 0.85, 0.6, Color("7a5a4a"), PaintKit.BRICK)
	var trim := Color("5d6a62")
	var glass := Color("20272a")
	var n: int = maxi(2, roundi(w / 1.8))
	for s in [-1.0, 1.0]:
		for floor_no in range(2 if h > 4.0 else 1):
			for i in range(n):
				var x: float = (i - (n - 1) / 2.0) * w / n
				if s > 0.0 and floor_no == 0 and i == n / 2:
					k.pane(x, 0.0, s * (d / 2.0 + 0.05), 0.95, 1.95, s, Color("4b3a2a"), PaintKit.PLANKS)
					continue
				var y: float = 0.9 + floor_no * 2.3
				k.pane(x, y, s * (d / 2.0 + 0.05), 0.75, 1.05, s, glass, PaintKit.GLASS)
				for q in [-1.0, 1.0]:
					k.pane(x + q * 0.58, y - 0.03, s * (d / 2.0 + 0.09), 0.34, 1.12, s, trim, PaintKit.PLANKS)
		k.pane(s * (w / 2.0 + 0.05), 1.0, 0.0, 0.75, 1.05, s, glass, PaintKit.GLASS, true)
	if rng.randf() < 0.4: # a lean-to
		var x: float = (-1.0 if rng.randf() < 0.5 else 1.0) * (w / 2.0 + 1.1)
		k.box(x, -1.0, 0.0, 2.2, 3.1, d * 0.7, c, m)
		k.quad(Vector3(x - 1.3, 2.7, d * 0.42), Vector3(x + 1.3, 2.7, d * 0.42), Vector3(x + 1.3, 2.2, -d * 0.42), Vector3(x - 1.3, 2.2, -d * 0.42), rc, PaintKit.TILES)


static func church(k: PaintKit) -> void:
	var c := Color("9b937f")
	k.box(0.0, -1.0, 0.0, 11.0, 6.0, 5.4, c, PaintKit.STONE)
	k.roof(0.0, 5.0, 0.0, 11.0, 3.6, 5.4, Color("55565a"), PaintKit.TILES, c, PaintKit.STONE)
	k.box(-6.6, -1.0, 0.0, 3.4, 11.5, 3.4, c, PaintKit.STONE)
	k.cyl(-6.6, 10.5, 0.0, 2.5, 6.0, Color("4b4e52"), PaintKit.TILES, {"n": 4, "r2": 0.02, "ry": PI / 4.0})
	for s in [-1.0, 1.0]:
		for i in range(4):
			k.box(-3.2 + i * 2.4, 1.2, s * 2.7, 0.7, 2.4, 0.1, Color("1f262b"), PaintKit.GLASS)
			k.box(-4.4 + i * 2.6, 0.0, s * 3.0, 0.5, 3.4, 0.7, c, PaintKit.STONE, {"top": 0.8})
	k.box(-8.32, 0.0, 0.0, 0.1, 2.6, 1.4, Color("3f3024"), PaintKit.PLANKS)
	for i in range(10):
		k.box(-4.0 + (i % 5) * 1.8, 0.0, 5.0 + (i / 5) * 1.7, 0.45, 0.7, 0.15, Color("85817a"), PaintKit.CONCRETE)


static func telegraph_pole(k: PaintKit) -> void:
	k.cyl(0.0, 0.0, 0.0, 0.14, 6.6, Color("4b3d2d"), PaintKit.PLANKS, {"n": 4, "r2": 0.09})
	k.box(0.0, 5.9, 0.0, 0.12, 0.12, 1.7, Color("4b3d2d"), PaintKit.PLANKS)


## The three kinds of ground that things are dug out of. Coal and oil look like what they are, too.
static func field(k: PaintKit, res: String, rng: RandomNumberGenerator) -> void:
	for i in range(18):
		var a: float = TAU * i / 18.0
		if rng.randf() < 0.75:
			k.lump(cos(a) * rng.randf_range(11.0, 13.0), -0.5, sin(a) * rng.randf_range(10.0, 12.0), rng.randf_range(1.6, 2.8), rng.randf_range(0.8, 1.6), rng.randf_range(1.2, 2.2), Color("5d5038"), PaintKit.EARTH, i, 6)
	if res in ["sulfur", "coal"]:
		var tones: Array = ["a8963e", "7f7a5c"] if res == "sulfur" else ["1c1c1e", "2d2b29"]
		for i in range(26):
			var a: float = rng.randf() * TAU
			var far: float = rng.randf_range(1.0, 9.5)
			k.lump(cos(a) * far, -0.2, sin(a) * far, rng.randf_range(0.5, 1.7), rng.randf_range(0.5, 1.7), rng.randf_range(0.5, 1.5), Color(tones[0 if i % 4 else 1]), PaintKit.EARTH, i, 5)
	else:
		var junk: Array = ["6f5a45", "5b5d57", "7a4a32", "6a6a55"] if res == "salvage" else ["5f6a70", "4f5758", "6b4a38", "767a72"]
		for i in range(30):
			var a: float = rng.randf() * TAU
			var far: float = rng.randf_range(1.0, 9.0)
			var c := Color(junk[i % 4])
			if i % 5 == 0:
				k.cyl(cos(a) * far, 0.1, sin(a) * far, rng.randf_range(0.3, 0.7), rng.randf_range(0.8, 2.4), c, PaintKit.RUST, {"n": 7, "rx": rng.randf_range(0.6, 1.6), "end": true})
			else:
				k.box(cos(a) * far, -0.2, sin(a) * far, rng.randf_range(0.5, 2.4), rng.randf_range(0.25, 1.1), rng.randf_range(0.4, 1.5), c, PaintKit.RUST if i % 3 else PaintKit.SHEET, {"rx": rng.randf_range(-0.5, 0.5), "rz": rng.randf_range(-0.5, 0.5), "ry": a})
	for s in [[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]: # a hoist
		k.box(-7.5 + s[0], 0.0, -6.0 + s[1], 0.22, 5.4, 0.22, Color("6f5636"), PaintKit.PLANKS, {"rz": s[0] * 0.15, "rx": -s[1] * 0.15})
	k.box(-7.3, 4.9, -6.0, 3.4, 0.25, 0.3, Color("6f5636"), PaintKit.PLANKS)
	k.cyl(-5.8, 2.4, -6.0, 0.04, 2.5, Color("2a2620"), PaintKit.PLAIN, {"n": 4})
	k.box(-5.8, 1.7, -6.0, 0.8, 0.7, 0.8, Color("5b4330"), PaintKit.RUST)


# ------------------------------------------------------------------ what the armies build

static func bags(k: PaintKit, x: float, z: float, w: float, ry: float, rows: int = 2, y: float = 0.0) -> void:
	var n: int = maxi(2, roundi(w / 1.1))
	for j in range(rows):
		var here: int = n - (j & 1)
		for i in range(here):
			var o: float = (i - (here - 1) / 2.0) * w / n
			k.box(x + cos(ry) * o, y + j * 0.34, z - sin(ry) * o, 1.05, 0.36, 0.54, Color("6f6449" if i % 3 else "5f573f"), PaintKit.CLOTH, {"ry": ry + sin(i * 9.0 + j) * 0.08, "top": 0.84})


static func flag(k: PaintKit, x: float, y: float, z: float, h: float) -> void:
	k.cyl(x, y, z, 0.09, h, Color("6a655a"), PaintKit.PLAIN, {"n": 4})
	var a := Vector3(x + 0.1, y + h - 1.9, z)
	var b := Vector3(x + 3.2, y + h - 1.9, z)
	var up := Vector3(0.0, 1.8, 0.0)
	k.quad(a, b, b + up, a + up, TEAM, PaintKit.FLAG)
	k.quad(b, a, a + up, b + up, TEAM, PaintKit.FLAG)


static func base(k: PaintKit, big: bool, tier: int = 1) -> void:
	var w: float = 11.0 if big else 7.5
	var d: float = 5.6
	var h: float = 5.4 if big else 3.4
	var wall: Array = [[Color("8f8876"), PaintKit.STONE], [Color("8d8574"), PaintKit.STONE], [Color("8a8676"), PaintKit.CONCRETE]][clampi(tier, 1, 3) - 1]
	k.box(0.0, -1.0, 0.0, w, h + 1.0, d, wall[0], wall[1])
	k.box(0.0, h, 0.0, w + 0.5, 0.4, d + 0.5, Color("77705f"), PaintKit.CONCRETE)
	k.box(0.0, h + 0.4, 0.0, w - 1.0, 0.1, d - 1.0, Color("4b473d"), PaintKit.EARTH)
	for q in [-1.0, 1.0]:
		bags(k, 0.0, q * (d / 2.0 - 0.1), w - 0.6, 0.0, 2, h + 0.4)
	var n: int = 5 if big else 3
	for q in [-1.0, 1.0]:
		for f in range(2 if big else 1):
			for i in range(n):
				if q > 0.0 and f == 0 and i == n / 2:
					continue
				k.box((i - (n - 1) / 2.0) * w / n, 1.0 + f * 2.4, q * d / 2.0, 0.9, 1.2, 0.12, Color("1d2427"), PaintKit.GLASS)
	k.box(0.0, 0.0, d / 2.0, 1.8, 2.4, 0.3, Color("3a3127"), PaintKit.PLANKS)
	k.box(0.0, 2.7, d / 2.0 + 0.1, w * 0.5, 0.75, 0.16, TEAM, PaintKit.TEAM)
	for q in [-1.0, 1.0]:
		bags(k, q * 2.4, d / 2.0 + 1.7, 2.6, 0.0, 3)
	if tier >= 2: # it has been dug in
		for q in [-1.0, 1.0]:
			bags(k, q * (w / 2.0 + 1.6), 0.0, d + 2.0, PI / 2.0, 3)
			k.cyl(q * (w / 2.0 + 0.6), 0.0, d / 2.0 + 0.6, 1.1, 1.9, Color("8a8676"), PaintKit.CONCRETE, {"n": 8, "r2": 0.95})
	flag(k, w / 2.0 - 1.0, h, -d / 4.0, 7.0)
	k.cyl(-w / 2.0 + 1.2, h, 0.0, 0.06, 5.0, Color("55524a"), PaintKit.PLAIN, {"n": 4})
	k.box(-w / 2.0 + 1.2, h + 3.6, 0.0, 1.8, 0.05, 0.05, Color("55524a"))


static func refinery(k: PaintKit) -> void:
	k.box(0.0, -0.8, 0.0, 11.0, 1.0, 8.0, Color("75705f"), PaintKit.CONCRETE)
	for x in [-3.2, 0.9]:
		k.cyl(x, 0.2, -1.2, 1.75, 4.6, Color("8f8f84"), PaintKit.SHEET, {"n": 14, "tc": Color("6f6f66")})
		k.cyl(x, 4.8, -1.2, 1.75, 0.7, Color("7e7e73"), PaintKit.SHEET, {"n": 14, "r2": 0.4})
		for y in [1.4, 3.1]:
			k.cyl(x, y, -1.2, 1.82, 0.14, Color("4d4a42"), PaintKit.PLAIN, {"n": 14})
	var brick := Color("82604e")
	k.box(4.0, 0.2, -1.0, 2.6, 3.2, 4.4, brick, PaintKit.BRICK)
	k.roof(4.0, 3.4, -1.0, 2.6, 1.0, 4.4, Color("5d5b57"), PaintKit.SHEET, brick, PaintKit.BRICK)
	k.cyl(4.0, 3.4, -2.2, 0.5, 6.4, Color("6b4a3c"), PaintKit.BRICK, {"n": 8, "r2": 0.38, "tc": Color("15120f")})
	k.cyl(-3.2, 3.0, 0.6, 0.2, 7.4, Color("5a5148"), PaintKit.RUST, {"n": 6, "rz": -PI / 2.0})
	k.cyl(-1.1, 1.2, 0.5, 0.16, 3.0, Color("5a5148"), PaintKit.RUST, {"n": 6, "rx": PI / 2.0})
	for i in range(6):
		k.cyl(-4.6 + i * 0.75, 0.2, 3.0 + (i % 2) * 0.4, 0.32, 0.95, Color("5f3a2c" if i % 2 else "4d5a48"), PaintKit.RUST)


static func factory(k: PaintKit) -> void:
	var brick := Color("845a4a")
	k.box(0.0, -1.0, 0.0, 11.5, 4.6, 8.0, brick, PaintKit.BRICK)
	for i in range(3):
		var x: float = -3.83 + i * 3.83
		var l: float = x - 1.92
		var r: float = x + 1.92
		k.quad(Vector3(l, 5.7, 4.0), Vector3(r, 3.6, 4.0), Vector3(r, 3.6, -4.0), Vector3(l, 5.7, -4.0), Color("6b6a64"), PaintKit.SHEET)
		k.quad(Vector3(l, 3.6, -4.0), Vector3(l, 3.6, 4.0), Vector3(l, 5.7, 4.0), Vector3(l, 5.7, -4.0), Color("2a3638"), PaintKit.GLASS)
		k.tri(Vector3(l, 3.6, 4.0), Vector3(r, 3.6, 4.0), Vector3(l, 5.7, 4.0), brick, PaintKit.BRICK, Vector2.ZERO, Vector2(3.8, 0.0), Vector2(0.0, 2.0))
		k.tri(Vector3(r, 3.6, -4.0), Vector3(l, 3.6, -4.0), Vector3(l, 5.7, -4.0), brick, PaintKit.BRICK, Vector2.ZERO, Vector2(3.8, 0.0), Vector2(0.0, 2.0))
	for s in [-1.0, 1.0]:
		for i in range(5):
			if i != 2:
				k.box(-4.4 + i * 2.2, 0.9, s * 4.0, 1.3, 1.5, 0.1, Color("28302f"), PaintKit.GLASS)
	k.box(0.0, 0.0, 4.0, 2.6, 2.7, 0.16, Color("4d4a3c"), PaintKit.PLANKS)
	k.cyl(4.6, 3.6, -3.0, 0.7, 8.0, Color("744b3c"), PaintKit.BRICK, {"n": 9, "r2": 0.5, "tc": Color("15120f")})
	for i in range(5):
		k.box(-3.8 + i, 0.0, 5.4, 0.85, 0.75, 0.85, Color("7d6540"), PaintKit.PLANKS, {"ry": i * 0.2})


static func garage(k: PaintKit) -> void:
	k.box(0.0, -0.8, 0.0, 11.0, 0.9, 7.4, Color("716c5d"), PaintKit.CONCRETE)
	k.arch(0.0, 0.1, 0.0, 10.0, 3.5, Color("69705c"), PaintKit.SHEET, Color("565b4a"), PaintKit.SHEET, 9)
	k.box(5.0, 0.1, 0.0, 0.2, 2.5, 3.6, Color("2a2a24"), PaintKit.PLANKS)
	k.box(-2.0, 0.1, 4.4, 3.2, 0.8, 1.0, Color("5c5848"), PaintKit.RUST)
	for i in range(4):
		k.cyl(1.0 + i * 0.9, 0.1, 4.4, 0.42, 0.3, Color("1d1d1b"), PaintKit.PLAIN, {"n": 9})
	k.box(6.2, 0.1, 2.6, 0.8, 1.4, 0.8, Color("59624c"), PaintKit.RUST)


## Two open sheds on a yard of crates and containers.
static func depot(k: PaintKit) -> void:
	k.box(0.0, -0.8, 0.0, 14.0, 0.9, 10.0, Color("716c5d"), PaintKit.CONCRETE)
	k.box(0.0, 0.1, -3.0, 13.0, 3.4, 3.6, Color("6b5a40"), PaintKit.PLANKS)
	k.roof(0.0, 3.5, -3.0, 13.0, 1.7, 3.6, Color("6a6a62"), PaintKit.SHEET, Color("6b5a40"), PaintKit.PLANKS, 0.6)
	for i in range(3):
		k.box(-4.2 + i * 4.2, 0.1, -1.15, 2.6, 2.7, 0.12, Color("3a3127"), PaintKit.PLANKS)
	for i in range(3):
		k.box(-4.6 + i * 3.1, 0.1, 3.6, 2.8, 1.9, 1.6, Color(["5b6a58", "6d4a38", "54606b"][i]), PaintKit.SHEET)
	for i in range(8):
		k.box(4.2 + (i % 2) * 1.05, 0.1 + (i / 4) * 0.76, 1.4 + (i / 2 % 2) * 1.05, 0.95, 0.74, 0.95, Color("86693e"), PaintKit.PLANKS, {"ry": i * 0.13})
	k.box(0.0, 3.0, -1.0, 4.0, 0.7, 0.12, TEAM, PaintKit.TEAM)


## A head frame over the shaft, with an engine house and a belt.
static func mine(k: PaintKit) -> void:
	k.box(0.0, -0.8, 0.0, 9.0, 0.9, 9.0, Color("6c5f45"), PaintKit.EARTH)
	for a in [-1.0, 1.0]:
		for b in [-1.0, 1.0]:
			k.box(-1.5 + a * 1.4, 0.0, b * 1.4, 0.28, 6.6, 0.28, Color("5b472d"), PaintKit.PLANKS, {"rz": a * 0.12, "rx": -b * 0.12})
	k.cyl(-1.5, 6.2, -0.15, 1.0, 0.3, Color("4a463d"), PaintKit.RUST, {"n": 12, "rx": PI / 2.0, "end": true})
	k.box(-1.5, 2.2, 0.0, 2.6, 0.16, 2.6, Color("6b5434"), PaintKit.PLANKS)
	k.box(2.8, 0.1, -2.0, 3.0, 2.6, 3.4, Color("82604e"), PaintKit.BRICK)
	k.roof(2.8, 2.7, -2.0, 3.0, 1.1, 3.4, Color("5d5b57"), PaintKit.SHEET, Color("82604e"), PaintKit.BRICK)
	k.cyl(3.6, 2.7, -3.0, 0.32, 4.2, Color("5a4a3c"), PaintKit.RUST, {"n": 7})
	k.box(1.4, 1.2, 2.4, 5.4, 0.2, 1.0, Color("4b4a42"), PaintKit.RUST, {"rz": -0.32})
	for i in range(4):
		k.lump(3.6 + 0.6 * (i % 2), -0.2, 1.6 + i * 0.7, 1.1, 0.9, 1.0, Color("4f4a40"), PaintKit.EARTH, i)


static func barracks(k: PaintKit) -> void:
	for z in [-2.3, 2.3]:
		k.box(0.0, -0.8, z, 13.0, 3.2, 3.6, Color("6b5a40"), PaintKit.PLANKS)
		k.roof(0.0, 2.4, z, 13.0, 1.3, 3.6, Color("54554c"), PaintKit.SHEET, Color("6b5a40"), PaintKit.PLANKS)
		for i in range(5):
			k.box(-5.0 + i * 2.5, 0.9, z, 0.9, 0.9, 3.7, Color("20272a"), PaintKit.GLASS)
		k.cyl(3.0, 3.0, z, 0.14, 1.6, Color("3a3833"), PaintKit.RUST, {"n": 5})
	bags(k, -3.0, 5.0, 4.0, 0.0, 2)
	flag(k, 6.4, 0.0, 0.0, 6.5)


static func hospital(k: PaintKit) -> void:
	var cloth := Color("9b957d")
	for x in [-3.2, 3.2]:
		k.box(x, 0.0, 0.0, 5.4, 1.5, 6.4, cloth, PaintKit.CLOTH)
		k.roof(x, 1.5, 0.0, 5.4, 1.7, 6.4, cloth, PaintKit.CLOTH, cloth, PaintKit.CLOTH)
		for s in [-1.0, 1.0]: # a red cross on a white field, on each slope
			var at := Vector3(x, 2.38, s * 1.75)
			for part in [[1.5, 1.5, "c9c5b4", 0.03], [1.1, 0.34, "8c2a22", 0.07], [0.34, 1.1, "8c2a22", 0.075]]:
				k.box(at.x, at.y - 0.02, at.z, part[0], float(part[3]) + 0.03, part[1], Color(part[2]), PaintKit.PLAIN, {"rx": s * 0.488})
	for i in range(3):
		k.box(-1.6 + i * 1.5, 0.0, 5.0, 0.7, 0.35, 1.8, Color("6f6449"), PaintKit.CLOTH)


static func tower(k: PaintKit) -> void:
	for a in [-1.0, 1.0]:
		for b in [-1.0, 1.0]:
			k.box(a * 1.05, 0.0, b * 1.05, 0.2, 6.4, 0.2, Color("5b472d"), PaintKit.PLANKS, {"rz": a * 0.06, "rx": -b * 0.06})
			k.box(a * 1.15, 6.2, b * 1.15, 0.12, 1.9, 0.12, Color("5b472d"), PaintKit.PLANKS)
	for y in [1.6, 3.6]:
		for q in [-1.0, 1.0]:
			k.box(0.0, y, q * 1.1, 2.3, 0.12, 0.12, Color("6b5434"), PaintKit.PLANKS, {"rz": q * 0.5})
			k.box(q * 1.1, y, 0.0, 0.12, 0.12, 2.3, Color("6b5434"), PaintKit.PLANKS, {"rx": q * 0.5})
	k.box(0.0, 6.0, 0.0, 2.6, 0.18, 2.6, Color("6b5535"), PaintKit.PLANKS)
	for q in [-1.0, 1.0]:
		k.box(0.0, 6.2, q * 1.25, 2.6, 0.8, 0.1, Color("5d4a2f"), PaintKit.PLANKS)
		k.box(q * 1.25, 6.2, 0.0, 0.1, 0.8, 2.6, Color("5d4a2f"), PaintKit.PLANKS)
	k.box(0.0, 8.1, 0.0, 3.1, 0.14, 3.1, Color("4c4a38"), PaintKit.SHEET)
	for i in range(11):
		k.box(-1.45, 0.4 + i * 0.5, 0.5, 0.08, 0.08, 0.7, Color("8a7046"), PaintKit.PLANKS)


static func mines(k: PaintKit) -> void:
	for a in [-1.0, 1.0]:
		for b in [-1.0, 1.0]:
			k.box(a * 2.8, 0.0, b * 2.8, 0.1, 0.9, 0.1, Color("6b5434"), PaintKit.PLANKS)
	for q in [-1.0, 1.0]:
		k.box(0.0, 0.7, q * 2.8, 5.6, 0.04, 0.04, Color("4d4a45"), PaintKit.RUST)
		k.box(q * 2.8, 0.7, 0.0, 0.04, 0.04, 5.6, Color("4d4a45"), PaintKit.RUST)
	k.box(2.86, 0.45, 0.0, 0.05, 0.45, 0.8, Color("7d2f22"))
	for i in range(9):
		k.cyl(-1.8 + (i % 3) * 1.8, -0.03, -1.8 + (i / 3) * 1.8 + (i % 2) * 0.4, 0.3, 0.12, Color("3a3a2c"), PaintKit.RUST, {"n": 7})


## A hole for three men with the earth thrown up in front.
static func pit(k: PaintKit) -> void:
	k.cyl(0.0, -0.02, 0.0, 1.15, 0.1, Color("1d170f"), PaintKit.EARTH, {"n": 9, "end": true})
	for i in range(7):
		var a: float = -1.5 + i * 0.5
		k.lump(cos(a) * 1.45, -0.3, -sin(a) * 1.45, 0.6, 0.75 if absf(a) < 1.2 else 0.5, 0.6, Color("4a3d2a"), PaintKit.EARTH, i, 6)
	bags(k, 1.3, 0.0, 1.5, PI / 2.0, 2, 0.35)


## A roofed hole: logs under earth, and a dark door with steps towards the trench in front of it.
static func dugout(k: PaintKit) -> void:
	k.lump(-0.3, -0.4, 0.0, 2.1, 1.5, 2.1, Color("4a3d2a"), PaintKit.EARTH, 2, 9)
	for i in range(5):
		k.cyl(-0.2 + i * 0.36, 1.0 - i * 0.04, -1.3, 0.17, 2.6, Color("5d4a2e"), PaintKit.PLANKS, {"n": 5, "rx": PI / 2.0, "end": true})
	k.box(1.45, 0.0, 0.0, 0.5, 0.95, 1.1, Color("0f0c08"), PaintKit.EARTH)
	for q in [-1.0, 1.0]:
		k.box(1.7, 0.0, q * 0.65, 0.2, 1.1, 0.2, Color("6b5535"), PaintKit.PLANKS)
	k.box(1.7, 1.05, 0.0, 0.24, 0.18, 1.7, Color("6b5535"), PaintKit.PLANKS)
	bags(k, 1.5, -1.4, 1.1, PI / 2.0, 2)
	bags(k, 1.5, 1.4, 1.1, PI / 2.0, 2)


static func _ring(k: PaintKit, r: float, half: float, n: int, rows: int, bad: float) -> void:
	for i in range(n):
		var b: float = -half + i * 2.0 * half / (n - 1)
		bags(k, cos(b) * r, -sin(b) * r, 2.0 * half * r / (n - 1) + 0.2, b + PI / 2.0, 1 if bad > 0.5 and i % 3 == 1 else rows)


static func _gun(k: PaintKit, x: float, y: float, l: float = 1.7, thick: float = 0.09) -> void:
	k.cyl(x, y, 0.0, thick, l, Color("2a2b27"), PaintKit.PLAIN, {"n": 6, "rz": -PI / 2.0, "end": true})
	k.box(x - 0.3, y - 0.15, 0.0, 0.8, 0.3, 0.26, Color("33352e"))


## A small open post: a ring of sandbags round a rifle, a machine gun or an anti-tank gun.
static func post(k: PaintKit, id: String, bad: float) -> void:
	k.box(0.0, -0.03, 0.0, 3.0, 0.1, 3.0, Color("33291b"), PaintKit.EARTH)
	_ring(k, 1.6, 2.0, 6, 3, bad)
	if id == "at_pillbox":
		k.box(0.1, 0.4, 0.0, 1.2, 0.3, 0.7, Color("4f5546"), PaintKit.RUST)
		k.quad(Vector3(0.75, 0.45, 0.9), Vector3(0.75, 0.45, -0.9), Vector3(0.5, 1.5, -0.9), Vector3(0.5, 1.5, 0.9), Color("565c49"))
		k.quad(Vector3(0.73, 0.45, -0.9), Vector3(0.73, 0.45, 0.9), Vector3(0.48, 1.5, 0.9), Vector3(0.48, 1.5, -0.9), Color("474c3c"))
		_gun(k, 0.4, 1.05, 2.6, 0.08)
	else:
		k.box(0.8, 0.0, 0.0, 0.15, 0.9, 0.15, Color("2a2b27"))
		_gun(k, 0.8, 1.15, 1.9 if id == "mg_pillbox" else 1.2, 0.09 if id == "mg_pillbox" else 0.05)
	k.box(-0.7, 0.0, 0.9, 0.7, 0.4, 0.4, Color("5b6040"), PaintKit.PLANKS)
	if id == "rifle_pillbox": # a roof of logs over half of it
		for i in range(4):
			k.cyl(-1.3 + i * 0.38, 1.35, -1.3, 0.17, 2.6, Color("5d4a2e"), PaintKit.PLANKS, {"n": 5, "rx": PI / 2.0, "end": true})


## Bunkers: a mound over timber, then a braced wall, then concrete.
static func bunker(k: PaintKit, id: String, tier: int, bad: float) -> void:
	var tall: float = 2.0
	match tier:
		1:
			k.box(0.0, -0.6, 0.0, 4.2, tall + 0.6, 4.4, Color("5b472d"), PaintKit.PLANKS)
			for i in range(8):
				k.cyl(-1.9 + i * 0.54, tall + 0.1, -2.4, 0.26, 4.8, Color("6b5434" if i % 2 else "5d4a2e"), PaintKit.PLANKS, {"n": 6, "rx": PI / 2.0, "end": true})
			k.lump(-0.3, tall, 0.0, 2.3, 0.9, 2.5, Color("55502f"), PaintKit.EARTH, 2, 8)
		2:
			k.box(0.0, -0.6, 0.0, 4.4, tall + 0.6, 4.6, Color("8f8876"), PaintKit.STONE)
			k.box(0.0, tall, 0.0, 4.9, 0.4, 5.0, Color("5d4a2e"), PaintKit.PLANKS)
			for q in [-1.0, 1.0]:
				bags(k, 0.0, q * 2.2, 4.4, 0.0, 2, tall + 0.4)
			bags(k, 2.1, 0.0, 4.2, PI / 2.0, 2, tall + 0.4)
		_:
			k.box(0.0, -0.8, 0.0, 5.0, tall + 0.8, 5.0, Color("8a8676"), PaintKit.CONCRETE, {"top": 0.92})
			k.box(0.0, tall, 0.0, 5.1, 0.55, 5.1, Color("7a7667"), PaintKit.CONCRETE, {"top": 0.86})
	for q in [-1.0, 1.0]:
		k.lump(0.2, -0.3, q * 2.7, 2.3, 1.5, 1.2, Color("5b5638"), PaintKit.EARTH, q + 3.0, 7)
	k.lump(-2.5, -0.3, 0.0, 1.3, 1.6, 2.3, Color("5b5638"), PaintKit.EARTH, 5.0, 7)
	if id in ["rifle_garrison", "mg_garrison", "at_garrison"]:
		k.box(2.2, 1.0, 0.0, 0.42, 0.42, 3.0, Color("0c0c0a"))
		match id:
			"rifle_garrison":
				for z in [-0.9, 0.0, 0.9]:
					k.cyl(2.2, 1.2, z, 0.04, 0.9, Color("22211f"), PaintKit.PLAIN, {"n": 4, "rz": -PI / 2.0})
			"mg_garrison": _gun(k, 2.3, 1.2, 1.2, 0.1)
			"at_garrison": _gun(k, 2.3, 1.2, 2.4, 0.13)
		bags(k, 3.1, -1.6, 1.6, PI / 2.0, 2)
		bags(k, 3.1, 1.6, 1.6, PI / 2.0, 2)
	elif id == "observation_bunker":
		k.box(0.0, tall + 0.4, 0.0, 2.0, 1.4, 2.0, Color("8a8676") if tier > 2 else Color("6b5434"), PaintKit.CONCRETE if tier > 2 else PaintKit.PLANKS)
		k.box(0.1, tall + 1.0, 0.0, 2.1, 0.35, 1.7, Color("0c0c0a"))
		k.box(0.0, tall + 1.8, 0.0, 2.6, 0.2, 2.6, Color("4c4a38"), PaintKit.SHEET)
	else:
		k.box(2.15, 0.0, 0.0, 0.2, 1.7, 1.0, Color("2b231b"), PaintKit.PLANKS)
	if bad > 0.5:
		for i in range(5):
			k.lump(2.0 - i * 0.5, 0.0, -2.6 + i * 1.3, 0.9, 0.8, 0.8, Color("7d776a"), PaintKit.STONE, i, 5)


static func casemate(k: PaintKit, tier: int, bad: float) -> void:
	var c: Array = [[Color("5b472d"), PaintKit.PLANKS], [Color("8f8876"), PaintKit.STONE], [Color("8a8676"), PaintKit.CONCRETE]][clampi(tier, 1, 3) - 1]
	k.box(-0.4, -0.03, 0.0, 5.0, 0.1, 5.0, Color("2f2619"), PaintKit.EARTH)
	for q in [-1.0, 1.0]:
		k.box(-0.4, -0.5, q * 2.2, 4.4, 3.1, 0.6, c[0], c[1])
		k.lump(-0.2, -0.3, q * 2.9, 2.4, 1.8, 0.9, Color("5b5638"), PaintKit.EARTH, q + 4.0, 7)
	k.box(-2.4, -0.5, 0.0, 0.6, 3.1, 4.6, c[0], c[1])
	k.box(-0.8, 2.6, 0.0, 3.8, 0.5, 5.0, c[0], c[1])
	k.cyl(-0.6, 1.1, 0.0, 0.2, 4.2, Color("474b3f"), PaintKit.PLAIN, {"n": 7, "rz": -1.1, "r2": 0.14})
	k.box(-0.5, 0.0, 0.0, 1.2, 1.0, 1.0, Color("4f5546"), PaintKit.RUST)
	bags(k, 2.4, 0.0, 4.4, PI / 2.0, 1 if bad > 0.5 else 2)
	for i in range(4):
		k.box(-1.6, 0.05 + (i % 2) * 0.5, 0.9 + (i / 2) * 0.6, 0.8, 0.48, 0.5, Color("6e5d3a"), PaintKit.PLANKS)


static func howitzer(k: PaintKit) -> void:
	k.box(0.0, 0.75, 0.0, 1.4, 0.35, 1.0, TEAM.darkened(0.3), PaintKit.TEAM)
	for q in [-1.0, 1.0]:
		k.cyl(0.1, 0.7, q * 0.85 - 0.1, 0.7, 0.2, Color("3b3a30"), PaintKit.PLANKS, {"n": 11, "rx": PI / 2.0, "end": true})
		k.box(-1.6, 0.3, q * 0.45, 3.2, 0.22, 0.22, Color("50563f"), PaintKit.PLAIN, {"ry": q * 0.22, "rz": 0.12})
	k.quad(Vector3(0.62, 0.5, 1.0), Vector3(0.62, 0.5, -1.0), Vector3(0.35, 1.9, -1.0), Vector3(0.35, 1.9, 1.0), Color("565c49"))
	k.quad(Vector3(0.6, 0.5, -1.0), Vector3(0.6, 0.5, 1.0), Vector3(0.33, 1.9, 1.0), Vector3(0.33, 1.9, -1.0), Color("474c3c"))
	k.cyl(-0.4, 1.05, 0.0, 0.2, 3.9, Color("474b3f"), PaintKit.PLAIN, {"n": 7, "rz": -1.1, "r2": 0.13})


static func scaffold(k: PaintKit, done: float) -> void:
	k.box(0.0, -0.4, 0.0, 9.0, 0.5, 6.4, Color("6c5f45"), PaintKit.EARTH)
	for x in [-4.0, 0.0, 4.0]:
		for z in [-2.7, 2.7]:
			k.box(x, 0.0, z, 0.24, 3.6, 0.24, Color("8a7046"), PaintKit.PLANKS)
	for z in [-2.7, 2.7]:
		for y in [1.6, 3.4]:
			k.box(0.0, y, z, 8.4, 0.18, 0.18, Color("94794c"), PaintKit.PLANKS)
		if done > 0.1:
			k.box(-4.0 + 4.0 * done, 0.0, z * 0.85, 8.0 * done, 3.0 * minf(1.0, done * 1.3), 0.3, Color("93866d"), PaintKit.STONE)
	k.box(5.6, 0.0, 1.0, 1.6, 0.7, 1.2, Color("86693e"), PaintKit.PLANKS)
	k.box(5.6, 0.0, -1.2, 2.0, 0.4, 1.0, Color("a08a5c"), PaintKit.PLANKS)


static func _started(k: PaintKit, done: float) -> void:
	k.box(0.0, -0.35, 0.0, 5.0, 0.4, 5.0, Color("6c5f45"), PaintKit.EARTH)
	for a in [-1.0, 1.0]:
		for b in [-1.0, 1.0]:
			k.box(a * 2.4, 0.0, b * 2.4, 0.14, 1.5, 0.14, Color("a08a5c"), PaintKit.PLANKS)
	for i in range(1 + int(done * 7.0)):
		k.box(-1.4 + (i % 3) * 1.1, 0.72 if i > 2 else 0.0, (i / 3 % 2) * 1.2 - 0.6, 0.95, 0.7, 0.95, Color("86693e"), PaintKit.PLANKS)


## Poles round something that is being made stronger.
static func _poles(k: PaintKit, def_id: String) -> void:
	var foot: Vector2 = BaseCatalog.get_def(def_id)["footprint_m"] * 0.55
	k.at(0.0, 0.0, 0.0)
	for a in [-1.0, 1.0]:
		for b in [-1.0, 1.0]:
			k.box(a * foot.x, 0.0, b * foot.y, 0.18, 3.4, 0.18, Color("8a7046"), PaintKit.PLANKS)
		k.box(0.0, 3.0, a * foot.y, foot.x * 2.0, 0.14, 0.14, Color("94794c"), PaintKit.PLANKS)
		k.box(a * foot.x, 3.0, 0.0, 0.14, 0.14, foot.y * 2.0, Color("94794c"), PaintKit.PLANKS)


# ------------------------------------------------------------------ lines

static func _wire(k: PaintKit, x: float, z: float, w: float) -> void:
	for i in range(4):
		var b: float = z - w / 2.0 + i * w / 3.0
		k.box(x, 0.0, b, 0.1, 1.0, 0.1, Color("4b3b28"), PaintKit.PLANKS, {"rz": 0.2 if i % 2 else -0.2})
		if i < 3:
			for part in [[0.25, 0.5], [0.85, -0.4], [0.55, 0.2]]:
				k.box(x + part[1] * 0.3, part[0], b + w / 6.0, 0.05, 0.05, w / 3.0, Color("4d4a45"), PaintKit.RUST, {"rx": part[1] * 0.5})


## A piece of trench: cut into the ground, its sides held up, the earth from it thrown up on both sides.
static func _trench(k: PaintKit, o: float, g: float, tier: int, broken: bool, salt: int) -> void:
	var half: float = 0.8
	var side: Color = [Color("6b5535"), Color("8f8876"), Color("8a8676")][clampi(tier, 1, 3) - 1]
	var floor_y: float = -1.0 if broken else -1.6
	var z: float = g / 2.0 + 0.12
	var l: float = o - half
	var r: float = o + half
	k.sunk(Vector3(l, floor_y, z), Vector3(r, floor_y, z), Vector3(r, floor_y, -z), Vector3(l, floor_y, -z), Color("4a3b28"), o, half)
	k.sunk(Vector3(l, floor_y, z), Vector3(l, floor_y, -z), Vector3(l, 0.3, -z), Vector3(l, 0.3, z), side, o, half)
	k.sunk(Vector3(r, floor_y, -z), Vector3(r, floor_y, z), Vector3(r, 0.3, z), Vector3(r, 0.3, -z), side, o, half)
	for q in [-0.35, 0.35]: # posts against the sides
		k.box(r, -0.1, q * g, 0.1, 0.55, 0.12, Color("5b472d"), PaintKit.PLANKS)
		k.box(l, -0.1, q * g, 0.1, 0.5, 0.12, Color("5b472d"), PaintKit.PLANKS)
	k.lump(o + 1.75, -0.35, 0.0, 0.95, 0.45 if broken else 0.7, g * 0.8, Color("5d4c35"), PaintKit.EARTH, salt, 9)
	k.lump(o - 1.75, -0.35, 0.0, 0.9, 0.58, g * 0.8, Color("54452f"), PaintKit.EARTH, salt + 3, 9)
	if not broken:
		bags(k, o + 1.15, 0.0, g, PI / 2.0, 2, 0.3)


static func _line(k: PaintKit, id: String, tier: int, done: float, length: float, bad: float) -> void:
	var n: int = maxi(1, roundi(length / float(LINE_STEP[id])))
	var g: float = length / n
	for i in range(n):
		var z: float = (i + 0.5) * g - length / 2.0
		k.at(0.0, 0.0, z)
		if (i + 0.5) / n > done:
			if i % 2 == 0:
				k.box(0.0, 0.0, 0.0, 0.1, 0.9, 0.1, Color("a08a5c"), PaintKit.PLANKS)
			continue
		var broken: bool = bad > 0.5 and i % 3 == 1
		match id:
			"trench":
				var o: float = 0.35 if i % 4 < 2 else -0.35
				_trench(k, o, g, tier, broken, i)
				if i == 0 or i == n - 1:
					k.lump(o, -0.4, (-1.0 if i == 0 else 1.0) * (g * 0.5 + 0.5), 1.5, 0.8, 0.9, Color("5d4c35"), PaintKit.EARTH, i, 7)
			"trench_connector": # narrow, with earth on both sides and nothing to fire over
				var o: float = 0.2 if i % 4 < 2 else -0.2
				k.box(o, 0.02, 0.0, 1.15, 0.1, g + 0.3, Color("1d170f"), PaintKit.EARTH)
				for q in [-1.0, 1.0]:
					k.lump(o + q * 1.2, -0.35, 0.0, 0.65, 0.4 if broken else 0.68, g * 0.64, Color("42372a"), PaintKit.EARTH, i + q, 6)
					k.box(o + q * 0.6, 0.0, 0.0, 0.08 * tier, 0.4, g, Color("6b5535") if tier == 1 else Color("8a8676"), PaintKit.PLANKS if tier == 1 else PaintKit.STONE)
			"sap": # a raw furrow with the spoil thrown to the front
				k.box(0.0, 0.02, 0.0, 0.95, 0.09, g + 0.3, Color("241c12"), PaintKit.EARTH)
				k.lump(0.95, -0.3, 0.0, 0.6, 0.3 if broken else 0.62, g * 0.62, Color("4f412c"), PaintKit.EARTH, i, 6)
				k.lump(-0.85, -0.3, 0.0, 0.4, 0.42, g * 0.55, Color("463a28"), PaintKit.EARTH, i + 2, 6)
			"sandbag_wall": bags(k, 0.0, 0.0, g + 0.25, PI / 2.0, 1 if broken else 3)
			"barbed_wire":
				_wire(k, -0.8, 0.0, g)
				if not broken:
					_wire(k, 0.9, 0.0, g)
			"tank_traps":
				if not broken:
					for part in [[0.0, -0.6], [0.9, 0.7]]:
						for s in [1.0, -1.0]:
							k.box(part[0] + (0.0 if s > 0.0 else 1.1), -0.1, part[1], 0.22, 1.9, 0.22, Color("4b4038"), PaintKit.RUST, {"rz": -0.8 * s})
						k.box(part[0] + 0.5, 0.5, part[1] - 0.2, 0.22, 0.22, 1.7, Color("4b4038"), PaintKit.RUST, {"rx": 0.5})


# ------------------------------------------------------------------ vehicles and men, all looking along +z

static func vehicle(id: String) -> ArrayMesh:
	var key: String = "drive " + id
	if not _kept.has(key):
		var k := PaintKit.new()
		k.at(0.0, 0.0, 0.0, -PI / 2.0, 0.85 if id == "light_tank" else 1.0)
		match id:
			"light_tank", "medium_tank": _tank(k)
			"towed_howitzer": howitzer(k)
			"armored_car", "halftrack_apc": _car(k)
			_: _truck(k)
		_kept[key] = k.mesh()
	return _kept[key]


static func _wheels(k: PaintKit, xs: Array, r: float, out: float) -> void:
	for x in xs:
		for q in [-1.0, 1.0]:
			k.cyl(x, r, q * out + (0.3 if q > 0.0 else 0.0), r, 0.3, Color("1a1917"), PaintKit.PLAIN, {"n": 10, "rx": -PI / 2.0, "end": true})


static func _truck(k: PaintKit) -> void:
	var o := Color("5a6049")
	k.box(-0.2, 0.55, 0.0, 4.7, 0.22, 1.1, Color("2c2b25"))
	k.box(1.75, 0.75, 0.0, 1.25, 0.72, 1.15, o, PaintKit.PLAIN, {"top": 0.9})
	k.box(2.42, 0.7, 0.0, 0.1, 0.7, 0.9, Color("30312a"), PaintKit.SHEET)
	for q in [-1.0, 1.0]:
		k.box(1.8, 0.72, q * 0.78, 1.35, 0.14, 0.45, o)
		k.cyl(2.36, 1.05, q * 0.72, 0.13, 0.1, Color("c9c4a4"), PaintKit.PLAIN, {"n": 6, "rz": -PI / 2.0})
		k.box(0.75, 1.34, q * 0.83, 0.5, 0.42, 0.06, Color("1f282b"), PaintKit.GLASS)
		k.box(-1.15, 0.9, q * 0.92, 2.75, 0.5, 0.08, Color("66603f"), PaintKit.PLANKS)
	k.box(0.72, 0.75, 0.0, 0.95, 1.15, 1.65, o)
	k.box(1.16, 1.32, 0.0, 0.12, 0.5, 1.4, Color("1f282b"), PaintKit.GLASS)
	k.box(0.7, 1.9, 0.0, 1.05, 0.12, 1.7, Color("4c523e"))
	k.box(-1.15, 0.78, 0.0, 2.75, 0.14, 1.9, Color("6b5a3b"), PaintKit.PLANKS)
	k.arch(-1.15, 1.3, 0.0, 2.6, 0.93, TEAM, PaintKit.TEAM, Color("8d8d86"), PaintKit.TEAM, 6)
	_wheels(k, [1.75, -1.0, -1.95], 0.42, 0.62)


static func _car(k: PaintKit) -> void:
	var a := Color("5b5f4b")
	k.box(0.0, 0.6, 0.0, 4.2, 0.75, 1.6, a, PaintKit.PLAIN, {"top": 0.94})
	k.box(-0.1, 1.35, 0.0, 2.9, 0.55, 1.5, a, PaintKit.PLAIN, {"top": 0.82})
	k.cyl(-0.2, 1.88, 0.0, 0.75, 0.55, TEAM, PaintKit.TEAM, {"n": 8, "r2": 0.6})
	k.cyl(0.3, 2.15, 0.0, 0.07, 1.6, Color("3e4034"), PaintKit.PLAIN, {"n": 6, "rz": -PI / 2.0, "end": true})
	k.box(1.4, 1.42, 0.0, 0.1, 0.24, 0.9, Color("0f1112"))
	_wheels(k, [1.4, -1.3], 0.52, 0.72)


static func _tank(k: PaintKit) -> void:
	var a := Color("5b5f4b")
	for q in [-1.0, 1.0]:
		k.box(0.0, 0.12, q * 1.15, 4.6, 0.95, 0.55, Color("2a2822"), PaintKit.SHEET, {"top": 0.93})
		for i in range(5):
			k.cyl(-1.7 + i * 0.85, 0.5, q * 1.15 + (0.34 if q > 0.0 else -0.02), 0.36, 0.32, Color("4a4a3e"), PaintKit.RUST, {"n": 7, "rx": -PI / 2.0, "end": true})
		k.box(0.0, 1.05, q * 1.15, 4.7, 0.1, 0.7, a)
	k.box(-0.1, 0.55, 0.0, 4.1, 0.95, 1.75, a, PaintKit.PLAIN, {"top": 0.9})
	k.quad(Vector3(2.3, 0.6, 1.1), Vector3(2.3, 0.6, -1.1), Vector3(1.5, 1.52, -1.0), Vector3(1.5, 1.52, 1.0), a)
	k.box(-1.6, 1.48, 0.0, 1.0, 0.16, 1.4, Color("3b3c31"), PaintKit.SHEET)
	k.cyl(0.1, 1.48, 0.0, 1.05, 0.8, TEAM, PaintKit.TEAM, {"n": 9, "r2": 0.85})
	k.cyl(-0.15, 2.26, 0.25, 0.36, 0.2, a)
	k.box(1.05, 1.62, 0.0, 0.5, 0.5, 0.8, a)
	k.cyl(1.2, 1.87, 0.0, 0.12, 2.6, Color("3e4034"), PaintKit.PLAIN, {"n": 7, "rz": -PI / 2.0, "end": true})
	k.box(-2.05, 1.15, 0.4, 0.5, 0.4, 0.9, Color("7d6a42"), PaintKit.CLOTH)


## Somebody of a building crew in shirt sleeves, in one of CountryCrews' poses.
static func worker(pose: int) -> ArrayMesh:
	var key: String = "worker %d" % pose
	if _kept.has(key):
		return _kept[key]
	var P := CountryCrews.Pose
	var k := PaintKit.new()
	k.at(0.0, 0.0, 0.0, -PI / 2.0)
	var wood := Color("8a6a3e")
	var iron := Color("3c3f42")
	var skin := Color("a67c60")
	var cloth := Color("4a4132")
	var walks: bool = pose in [P.WALK_A, P.WALK_B, P.CARRY_A, P.CARRY_B]
	var step: float = 0.34 if pose in [P.WALK_A, P.CARRY_A] else (-0.34 if walks else 0.2)
	for q in [-1.0, 1.0]:
		_limb(k, Vector2(0.0, 0.84), Vector2(q * step, 0.08), q * 0.14, 0.2, cloth)
		k.box(q * step + 0.06, 0.0, q * 0.14, 0.34, 0.15, 0.2, Color("2a231b"))
	var lean: float = {P.DIG_LOW: 0.8, P.DIG_HIGH: 0.15, P.HAMMER_DOWN: 0.45}.get(pose, 0.08)
	var neck := Vector2(sin(lean), cos(lean)) * 0.64 + Vector2(0.0, 0.8)
	k.box(0.0, 0.8, 0.0, 0.3, 0.64, 0.48, TEAM, PaintKit.TEAM, {"rz": -lean, "top": 0.92})
	k.box(neck.x + 0.03, neck.y, 0.0, 0.21, 0.23, 0.2, skin)
	k.cyl(neck.x + 0.03, neck.y + 0.17, 0.0, 0.2, 0.12, Color("5a4a33"), PaintKit.CLOTH, {"n": 7, "r2": 0.14, "end": true})
	k.box(neck.x + 0.2, neck.y + 0.17, 0.0, 0.18, 0.04, 0.24, Color("5a4a33"), PaintKit.CLOTH)
	var shoulder: Vector2 = neck - Vector2(0.0, 0.1)
	match pose:
		P.DIG_LOW:
			_tool(k, Vector2(0.42, 1.12), Vector2(1.12, 0.05), shoulder, skin, wood)
			k.box(1.18, -0.05, 0.0, 0.3, 0.1, 0.32, iron, PaintKit.PLAIN, {"rz": -0.6})
		P.DIG_HIGH:
			_tool(k, Vector2(0.2, 0.85), Vector2(1.25, 1.3), shoulder, skin, wood)
			k.box(1.38, 1.3, 0.0, 0.34, 0.07, 0.32, iron, PaintKit.PLAIN, {"rz": 0.35})
			k.lump(1.42, 1.36, 0.0, 0.2, 0.2, 0.2, Color("4a3d2a"), PaintKit.EARTH, 3, 6)
		P.HAMMER_UP:
			_tool(k, Vector2(0.25, 1.85), Vector2(-0.15, 2.3), shoulder, skin, wood)
			k.box(-0.18, 2.24, 0.0, 0.34, 0.18, 0.18, iron)
		P.HAMMER_DOWN:
			_tool(k, Vector2(0.75, 0.95), Vector2(1.2, 0.72), shoulder, skin, wood)
			k.box(1.22, 0.56, 0.0, 0.18, 0.34, 0.18, iron)
		P.CARRY_A, P.CARRY_B:
			for b in range(2):
				k.box(0.1, neck.y + 0.02 + b * 0.09, 0.3, 2.5, 0.08, 0.24, Color("a5834f"), PaintKit.PLANKS)
			_limb(k, shoulder, Vector2(0.38, neck.y + 0.02), 0.3, 0.13, skin)
			_limb(k, shoulder, Vector2(0.12, 0.95), -0.3, 0.13, skin)
		P.WAIT:
			_tool(k, Vector2(0.4, 1.2), Vector2(0.44, 0.1), shoulder, skin, wood)
			k.box(0.44, 0.0, 0.0, 0.07, 0.3, 0.28, iron)
		_:
			for q in [-1.0, 1.0]:
				_limb(k, shoulder, shoulder + Vector2(-q * step * 0.9, -0.52), q * 0.3, 0.13, skin)
	_kept[key] = k.mesh()
	return _kept[key]


## Both hands on a handle.
static func _tool(k: PaintKit, from: Vector2, to: Vector2, shoulder: Vector2, skin: Color, wood: Color) -> void:
	_limb(k, from, to, 0.0, 0.07, wood)
	_limb(k, shoulder, from, 0.26, 0.13, skin)
	_limb(k, shoulder, from.lerp(to, 0.35), -0.26, 0.13, skin)


## A straight stick between two points seen from the side.
static func _limb(k: PaintKit, from: Vector2, to: Vector2, z: float, thick: float, color: Color) -> void:
	var way: Vector2 = to - from
	k.box(from.x, from.y, z, thick, way.length(), thick, color, PaintKit.PLAIN, {"rz": atan2(-way.x, way.y)})


## pose: 0 standing, 1 kneeling, 2 walking.
static func man(pose: int) -> ArrayMesh:
	var key: String = "man %d" % pose
	if _kept.has(key):
		return _kept[key]
	var k := PaintKit.new()
	k.at(0.0, 0.0, 0.0, -PI / 2.0)
	var t: int = PaintKit.TEAM
	var low: float = -0.42 if pose == 1 else 0.0
	var on: float = 0.12 if pose == 1 else 0.0
	if pose == 1:
		k.box(-0.28, 0.0, 0.13, 0.62, 0.2, 0.2, TEAM, t)
		k.box(0.12, 0.0, -0.13, 0.2, 0.5, 0.2, TEAM, t)
		k.box(0.0, 0.4, -0.13, 0.42, 0.2, 0.2, TEAM, t)
	else:
		for q in [-1.0, 1.0]:
			k.box(q * (0.16 if pose == 2 else 0.02), 0.1, q * 0.13, 0.19, 0.76, 0.2, TEAM, t, {"rz": q * 0.3 if pose == 2 else 0.0})
			k.box(q * (0.2 if pose == 2 else 0.06), 0.0, q * 0.13, 0.34, 0.16, 0.2, Color("2a231b"))
	k.box(0.0, 0.78 + low, 0.0, 0.32, 0.66, 0.5, TEAM, t, {"top": 0.92, "rz": -0.18 if pose == 1 else 0.0})
	k.box(0.0, 0.98 + low, 0.0, 0.35, 0.09, 0.53, Color("4a3b26"))
	k.box(-0.25 + on, 1.02 + low, 0.0, 0.2, 0.4, 0.4, Color("6a6142"), PaintKit.CLOTH)
	k.box(0.03 + on, 1.44 + low, 0.0, 0.2, 0.22, 0.2, Color("a67c60"))
	k.cyl(0.02 + on, 1.56 + low, 0.0, 0.23, 0.21, Color("4b4f41"), PaintKit.PLAIN, {"n": 7, "r2": 0.12, "end": true})
	for q in [-1.0, 1.0]:
		k.box(0.2 + on, 1.12 + low, q * 0.24, 0.5, 0.15, 0.15, TEAM, t, {"ry": q * 0.35})
	k.box(0.5 + on, 1.16 + low, 0.06, 1.15, 0.08, 0.07, Color("4a3220"), PaintKit.PLANKS)
	k.box(0.98 + on, 1.19 + low, 0.06, 0.5, 0.04, 0.04, Color("22211f"))
	_kept[key] = k.mesh()
	return _kept[key]
