class_name SectorLayout
extends RefCounted
## Geography of the sector that is live in 3D (D10, D13). A region of a generated country is 4 km x 4 km
## (docs/12); sectors of older wars are 2 km x 2 km. All have headquarters at the origin, friends to the west and the enemy to the east, so orders, AI and
## grid references work the same everywhere. Map convention: +X is east, +Z is south (D15).
## Everything here is plain data on the XZ plane; heights come from SectorTerrain.
##
## `use()` lays out another sector. Apart from that call, treat the capitalised variables as constants.

static var MIN_X: float = -700.0
static var MIN_Z: float = -1000.0
static var SIZE_M: float = 2000.0

# Headquarters, its yard and the gun pit sit in the same place everywhere: they are the player's own.
const HQ: Vector2 = Vector2(0.0, 0.0)
const TRUCK_YARD: Vector2 = Vector2(18.0, -15.0)
const GUN_PIT: Vector2 = Vector2(28.0, 38.0)

## The hand-made opening sector of the vertical slice (D13): wet autumn Normandy.
const NORMANDY: Dictionary = {
	"id": "sainte_aubiere",
	"name": "Sainte-Aubière",
	"biome": "europe_farmland",
	"noise_seed": 1944, "tree_seed": 44, "hedge_seed": 1066,
	"hills_m": 8.0, # height of the rolling ground
	"valley_m": 0.0, # height of mountainsides north and south of the fight
	# Shape of the fight, west to east: friendly ridge, low ground with the sunken lane, village rise.
	"ridges": [[312.0, 6.0, 62.0], [430.0, -3.0, 70.0], [650.0, 2.5, 95.0]], # x, height, width
	"boundary": "hedge", # what divides the fields: hedge or wall
	"field_chance": 0.7,
	"backline_depot": Vector2(-260.0, 24.0),
	"forward_depot": Vector2(232.0, -24.0),
	"village": Vector2(640.0, 6.0),
	"alpha_start": Vector2(323.0, -46.0),
	"bravo_start": Vector2(324.0, 46.0),
	"east_1_start": Vector2(562.0, -46.0),
	"east_2_start": Vector2(566.0, 52.0),
	# Hedges in no man's land that give a covered approach on each flank
	"mid_north": Vector2(440.0, -100.0),
	"mid_south": Vector2(441.0, 74.0),
	"friendly_replacements": Vector2(70.0, -10.0),
	"enemy_replacements": Vector2(880.0, -24.0),
	# Main supply road, west to east. Trucks follow this line.
	"main_road": [
		Vector2(-700.0, 70.0), Vector2(-420.0, 34.0), Vector2(-260.0, 12.0), Vector2(-130.0, -14.0),
		Vector2(-30.0, -24.0), Vector2(60.0, -22.0), Vector2(150.0, -10.0), Vector2(232.0, -8.0),
		Vector2(326.0, 2.0), Vector2(445.0, -2.0), Vector2(558.0, 4.0), Vector2(640.0, 8.0),
		Vector2(740.0, -8.0), Vector2(880.0, -26.0), Vector2(1300.0, -70.0)
	],
	# Sunken lane crossing no man's land. Low ground out of sight of both lines.
	"sunken_lane": [
		Vector2(402.0, -420.0), Vector2(392.0, -210.0), Vector2(386.0, -60.0), Vector2(390.0, 60.0),
		Vector2(380.0, 220.0), Vector2(396.0, 430.0)
	],
	# Tactical hedgerows around the fight, placed by hand. The rest of the bocage is generated.
	"front_hedges": [
		# Friendly ridge line
		[Vector2(330.0, -170.0), Vector2(328.0, -60.0)], [Vector2(328.0, -60.0), Vector2(327.0, -10.0)],
		[Vector2(328.0, 14.0), Vector2(330.0, 70.0)], [Vector2(330.0, 70.0), Vector2(337.0, 175.0)],
		# Middle hedge in no man's land
		[Vector2(438.0, -180.0), Vector2(446.0, -40.0)], [Vector2(446.0, 32.0), Vector2(437.0, 178.0)],
		# Enemy line in front of the village
		[Vector2(566.0, -172.0), Vector2(570.0, -18.0)], [Vector2(571.0, 24.0), Vector2(578.0, 180.0)],
		# Cross hedges that give a covered approach on each flank
		[Vector2(330.0, -170.0), Vector2(438.0, -180.0)], [Vector2(438.0, -180.0), Vector2(566.0, -172.0)],
		[Vector2(337.0, 175.0), Vector2(437.0, 178.0)], [Vector2(437.0, 178.0), Vector2(578.0, 180.0)],
		[Vector2(446.0, 58.0), Vector2(520.0, 64.0)], [Vector2(443.0, -92.0), Vector2(508.0, -98.0)],
		# Rear fields behind the ridge
		[Vector2(196.0, -150.0), Vector2(330.0, -170.0)], [Vector2(206.0, 140.0), Vector2(337.0, 175.0)],
		[Vector2(262.0, -160.0), Vector2(266.0, -44.0)], [Vector2(262.0, 26.0), Vector2(258.0, 155.0)]
	],
	# Woods as [center, radius]. The first is the treeline on the friendly ridge.
	"woods": [
		[Vector2(372.0, -265.0), 58.0], [Vector2(330.0, -300.0), 46.0], [Vector2(560.0, 270.0), 62.0],
		[Vector2(150.0, 210.0), 55.0], [Vector2(-90.0, -170.0), 60.0], [Vector2(820.0, 210.0), 80.0],
		[Vector2(760.0, -260.0), 75.0], [Vector2(-320.0, 220.0), 80.0]
	],
	# Cider orchard between the lines: [origin, columns, rows, spacing].
	"orchard": [Vector2(466.0, 78.0), 6, 7, 8.5],
	# Buildings: center, footprint (x, z), yaw degrees, wall height, kind, damage 0..1.
	"buildings": [
		{"c": Vector2(668.0, -26.0), "s": Vector2(11.0, 22.0), "yaw": 90.0, "h": 7.5, "kind": "church", "dmg": 0.25},
		{"c": Vector2(604.0, -12.0), "s": Vector2(12.0, 8.0), "yaw": 4.0, "h": 5.4, "kind": "house", "dmg": 0.6},
		{"c": Vector2(624.0, -14.0), "s": Vector2(10.0, 8.0), "yaw": -3.0, "h": 5.8, "kind": "house", "dmg": 0.0},
		{"c": Vector2(641.0, -18.0), "s": Vector2(9.0, 9.0), "yaw": 2.0, "h": 5.2, "kind": "house", "dmg": 0.3},
		{"c": Vector2(606.0, 26.0), "s": Vector2(11.0, 8.0), "yaw": -5.0, "h": 5.6, "kind": "house", "dmg": 0.0},
		{"c": Vector2(626.0, 28.0), "s": Vector2(12.0, 8.5), "yaw": 3.0, "h": 5.2, "kind": "house", "dmg": 0.8},
		{"c": Vector2(648.0, 29.0), "s": Vector2(10.0, 8.0), "yaw": 0.0, "h": 6.0, "kind": "house", "dmg": 0.2},
		{"c": Vector2(670.0, 24.0), "s": Vector2(13.0, 8.0), "yaw": -8.0, "h": 5.4, "kind": "house", "dmg": 0.0},
		{"c": Vector2(694.0, 20.0), "s": Vector2(10.0, 9.0), "yaw": -10.0, "h": 5.6, "kind": "house", "dmg": 0.4},
		{"c": Vector2(700.0, -18.0), "s": Vector2(11.0, 8.0), "yaw": -8.0, "h": 5.4, "kind": "house", "dmg": 0.0},
		{"c": Vector2(630.0, 52.0), "s": Vector2(16.0, 9.0), "yaw": 84.0, "h": 4.6, "kind": "barn", "dmg": 0.0},
		# Shelled farmhouse in no man's land
		{"c": Vector2(462.0, -24.0), "s": Vector2(12.0, 8.0), "yaw": 12.0, "h": 5.0, "kind": "house", "dmg": 0.9},
		{"c": Vector2(478.0, -34.0), "s": Vector2(9.0, 7.0), "yaw": -20.0, "h": 4.0, "kind": "barn", "dmg": 0.7},
		# Farm behind the friendly lines
		{"c": Vector2(120.0, 40.0), "s": Vector2(13.0, 8.0), "yaw": 15.0, "h": 5.4, "kind": "house", "dmg": 0.1},
		{"c": Vector2(142.0, 52.0), "s": Vector2(18.0, 9.0), "yaw": -70.0, "h": 5.0, "kind": "barn", "dmg": 0.0},
		{"c": Vector2(-292.0, 46.0), "s": Vector2(20.0, 10.0), "yaw": -8.0, "h": 5.2, "kind": "barn", "dmg": 0.0}
	]
}

static var ID: String
static var BIOME: String
static var NOISE_SEED: int
static var TREE_SEED: int
static var HEDGE_SEED: int
static var HILLS_M: float
static var VALLEY_M: float
static var RIDGES: Array
static var BOUNDARY: String
static var FIELD_CHANCE: float
static var BACKLINE_DEPOT: Vector2
static var FORWARD_DEPOT: Vector2
static var VILLAGE: Vector2
static var VILLAGE_NAME: String
static var ALPHA_START: Vector2
static var BRAVO_START: Vector2
static var EAST_1_START: Vector2
static var EAST_2_START: Vector2
static var MID_NORTH: Vector2
static var MID_SOUTH: Vector2
static var FRIENDLY_REPLACEMENTS: Vector2
static var ENEMY_REPLACEMENTS: Vector2
static var MAIN_ROAD: Array[Vector2]
static var SUNKEN_LANE: Array[Vector2]
static var FRONT_HEDGES: Array
static var WOODS: Array
static var ORCHARD: Array
static var BUILDINGS: Array[Dictionary]
static var SIDE_ROADS: Array # further roads, each a list of points; lorries use only the main road
static var BRIDGES: Array # {"a", "b": ends, "half": half the width, "level": height of the deck}
static var SITES: Array # places worth holding: {"pos": Vector2, "kind": village, farm, hill, wood or crossing, "name"}
static var STYLE: int = -1 # WorldMap.Style of a hexagon, -1 for older ground
static var LOTS: Array # hedges and walls behind the houses, each [from, to]
static var ORCHARDS: Array # rows of fruit trees: [corner, angle, along, across, metres apart]
static var YARDS: Array # cemeteries and supply yards: {"kind", "c", "s", "yaw"}
static var PARCELS: Dictionary # how the fields lie: {"m", "yaw", "seed"}, empty for older ground
static var WORLD: WorldMap = null # the country this is a window on, or null for an older sector
static var ORIGIN: Vector2 # where headquarters stands in that country
static var FRONT_AREA: Rect2 # laid out for the fight, so no field boundaries are scattered over it
static var SHEET: Rect2 # what the map table shows
static var CAMP_AREA: Rect2 # where we may build
static var GRID_CORNER: Vector2
static var GRID_M: Vector2
static var GRID_COUNT: Vector2i

static func _static_init() -> void:
	use(NORMANDY)

static func use(layout: Dictionary) -> void:
	ID = layout["id"]
	BIOME = layout["biome"]
	SeasonModel.biome = BIOME
	NOISE_SEED = layout["noise_seed"]
	TREE_SEED = layout["tree_seed"]
	HEDGE_SEED = layout["hedge_seed"]
	HILLS_M = layout["hills_m"]
	VALLEY_M = layout["valley_m"]
	RIDGES = layout["ridges"]
	BOUNDARY = layout["boundary"]
	FIELD_CHANCE = layout["field_chance"]
	BACKLINE_DEPOT = layout["backline_depot"]
	FORWARD_DEPOT = layout["forward_depot"]
	VILLAGE = layout["village"]
	VILLAGE_NAME = layout["name"]
	ALPHA_START = layout["alpha_start"]
	BRAVO_START = layout["bravo_start"]
	EAST_1_START = layout["east_1_start"]
	EAST_2_START = layout["east_2_start"]
	MID_NORTH = layout["mid_north"]
	MID_SOUTH = layout["mid_south"]
	FRIENDLY_REPLACEMENTS = layout["friendly_replacements"]
	ENEMY_REPLACEMENTS = layout["enemy_replacements"]
	MAIN_ROAD = _points(layout["main_road"])
	SUNKEN_LANE = _points(layout["sunken_lane"])
	FRONT_HEDGES = layout["front_hedges"]
	WOODS = layout["woods"]
	ORCHARD = layout["orchard"]
	var houses: Array[Dictionary] = []
	houses.assign(layout["buildings"])
	BUILDINGS = houses
	SIDE_ROADS = layout.get("side_roads", [])
	BRIDGES = layout.get("bridges", [])
	SITES = layout.get("sites", [])
	STYLE = layout.get("style", -1)
	LOTS = layout.get("lots", [])
	ORCHARDS = layout.get("orchards", [])
	YARDS = layout.get("yards", [])
	PARCELS = layout.get("parcels", {})
	WORLD = null
	ORIGIN = Vector2.ZERO
	var generated := layout.has("country")
	SIZE_M = WorldMap.REGION_M if generated else 2000.0
	MIN_X = -WorldMap.HQ_IN_REGION.x if generated else -700.0
	MIN_Z = -WorldMap.HQ_IN_REGION.y if generated else -1000.0
	SHEET = Rect2(-1350.0, -1045.0, 3800.0, 2090.0) if generated else Rect2(-420.0, -330.0, 1200.0, 660.0)
	CAMP_AREA = Rect2(-1340.0, -1040.0, 3780.0, 2080.0) if generated else Rect2(-640.0, -480.0, 1500.0, 960.0)
	FRONT_AREA = layout.get("front_area", Rect2(190.0, -215.0, 540.0, 430.0))
	GRID_CORNER = Vector2(-1400.0, -1100.0) if generated else Vector2(-400.0, -400.0)
	GRID_M = Vector2(200.0, 200.0) if generated else Vector2(130.0, 100.0)
	GRID_COUNT = Vector2i(20, 11) if generated else Vector2i(10, 8)
	if generated:
		var c: Dictionary = layout["country"]
		WORLD = WorldMap.of(c["seed"], c["biome"], c["cols"], c["rows"], c.get("hex", false))
		ORIGIN = WORLD.home(c["col"], c["row"])
		if WORLD.hex: # the live ground is a square around the hexagon
			SIZE_M = HEX_SIZE_M
			MIN_X = -WorldMap.HQ_FROM_CENTRE.x - SIZE_M * 0.5
			MIN_Z = -SIZE_M * 0.5

static func _points(line: Array) -> Array[Vector2]:
	var out: Array[Vector2] = []
	out.assign(line)
	return out

## Ground position with zero height, for code that measures in three dimensions.
static func flat3(p: Vector2) -> Vector3:
	return Vector3(p.x, 0.0, p.y)

const HEX_SIZE_M: float = 4800.0

static func contains(p: Vector2) -> bool:
	if WORLD != null and WORLD.hex:
		return WorldMap.inside_hex(p + WorldMap.HQ_FROM_CENTRE) >= 0.0
	return p.x >= MIN_X and p.y >= MIN_Z and p.x <= MIN_X + SIZE_M and p.y <= MIN_Z + SIZE_M

## The nearest spot to p that is at least `gap` inside the sector's border.
static func keep_inside(p: Vector2, gap: float) -> Vector2:
	if WORLD == null or not WORLD.hex:
		return p.clamp(Vector2(MIN_X, MIN_Z) + Vector2.ONE * gap, Vector2(MIN_X, MIN_Z) + Vector2.ONE * (SIZE_M - gap))
	var q := p + WorldMap.HQ_FROM_CENTRE
	for k in range(6): # pushed back from each side it has crossed
		var out_dir := Vector2.from_angle(k * PI / 3.0)
		q -= out_dir * maxf(0.0, q.dot(out_dir) - WorldMap.REGION_M * 0.5 + gap)
	return q - WorldMap.HQ_FROM_CENTRE

## Grid reference used on the radio, for example "D5". Columns run west to east and rows
## north to south over the tactical area the Map Table shows.
static func grid_ref(p: Vector2) -> String:
	var col := clampi(int((p.x - GRID_CORNER.x) / GRID_M.x), 0, GRID_COUNT.x - 1)
	var row := clampi(int((p.y - GRID_CORNER.y) / GRID_M.y), 0, GRID_COUNT.y - 1)
	return "%s%d" % [String.chr(65 + col), row + 1]

static func road_length() -> float:
	var total := 0.0
	for i in range(MAIN_ROAD.size() - 1):
		total += MAIN_ROAD[i].distance_to(MAIN_ROAD[i + 1])
	return total

## Point on the main road at a distance from its west end.
static func road_point(s: float) -> Vector2:
	var left := maxf(0.0, s)
	for i in range(MAIN_ROAD.size() - 1):
		var seg := MAIN_ROAD[i].distance_to(MAIN_ROAD[i + 1])
		if left <= seg:
			return MAIN_ROAD[i].lerp(MAIN_ROAD[i + 1], left / seg)
		left -= seg
	return MAIN_ROAD[MAIN_ROAD.size() - 1]

## Distance along the main road of the closest point to p.
static func road_project(p: Vector2) -> float:
	var best_dist := INF
	var best_s := 0.0
	var walked := 0.0
	for i in range(MAIN_ROAD.size() - 1):
		var a := MAIN_ROAD[i]
		var b := MAIN_ROAD[i + 1]
		var q := Geometry2D.get_closest_point_to_segment(p, a, b)
		var d := p.distance_squared_to(q)
		if d < best_dist:
			best_dist = d
			best_s = walked + a.distance_to(q)
		walked += a.distance_to(b)
	return best_s
