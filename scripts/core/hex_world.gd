class_name HexWorld
extends RefCounted
## Procedural Foxhole-style Hex Continent & 3-Tier Strategic World Core (A3, D7, D10, D12, D20).
## Pure core simulation: depends only on HexMath and Godot core math/noise types (D21).
## Zero hardcoded battles or premade Normandy layouts — every war continent grows from WorldConfig.

enum WorldSize {
	SKIRMISH,
	CAMPAIGN,
	GRAND_WAR,
	CONTINENTAL,
}

## Exact spiral hex counts: 1 + 3 * R * (R + 1) -> 19, 61, 127, 331.
const PRESET_RADII: Dictionary = {
	"SKIRMISH": 2,
	"CAMPAIGN": 4,
	"GRAND_WAR": 6,
	"CONTINENTAL": 10,
}

const BIOME_MIXES: Array[String] = ["mixed", "temperate", "alpine", "arid", "winter"]
const RESOURCE_TYPES: Array[String] = ["salvage", "components", "sulfur", "crude_oil", "coal"]
const INDUSTRY_TYPES: Array[String] = ["refinery", "factory", "mpf", "storage_depot", "seaport", "vehicle_garage"]

const SCHEMA_VERSION: int = 1
const DEFAULT_HEX_RADIUS_M: float = 1000.0
const DEFAULT_VICTORY_TOWN_RATIO: float = 0.75 # assumption: 75% Victory Town control wins without taking the enemy capital
const BROKEN_MORALE: float = 0.15 # assumption: below 15% strategic morale an army collapses (D7)
const DEFAULT_STARTING_MANPOWER: float = 1000.0

## Baseline Foxhole resource field specs (yield units & passive regen units/sim-sec).
const RESOURCE_SPECS: Dictionary = {
	"salvage": {"max_yield": 50000.0, "regen_per_sec": 12.0},
	"components": {"max_yield": 30000.0, "regen_per_sec": 6.0},
	"sulfur": {"max_yield": 20000.0, "regen_per_sec": 4.0},
	"crude_oil": {"max_yield": 40000.0, "regen_per_sec": 8.0},
	"coal": {"max_yield": 45000.0, "regen_per_sec": 10.0},
}

## Strategic tick tuning constants (all rates per simulated second).
const ENCIRCLE_SUPPLY_DRAIN_PER_SEC: float = 0.15
const ENCIRCLE_STRENGTH_DRAIN_SUPPLIED_PER_SEC: float = 0.08
const ENCIRCLE_STRENGTH_DRAIN_STARVED_PER_SEC: float = 0.25
const ENCIRCLE_MORALE_DRAIN_PER_SEC: float = 0.00005
const SUPPLIED_SUPPLY_REFILL_PER_SEC: float = 0.20
const SUPPLIED_STRENGTH_REFILL_PER_SEC: float = 0.05

## Terrain movement cost table for continental highway/rail A* (>= 1.0 for strict admissibility).
## Mountain cost (4.2) lets highways skirt isolated peaks (2 plains = 3.0) while carving passes through long ridges.
const TERRAIN_COST: Dictionary = {
	"plains": 1.5,
	"coast": 1.6,
	"pass": 1.8,
	"forest": 2.2,
	"hills": 2.8,
	"marsh": 3.2,
	"mountain": 4.2,
	"ocean": 999.0,
}

const NAME_PREFIXES: Dictionary = {
	"temperate": ["Alder", "Ash", "Black", "Briar", "Cairn", "Cedar", "Clear", "Cross", "Crow", "Dun", "Elm", "Fair", "Fern", "Glen", "Green", "Grey", "Hart", "High", "Iron", "King", "Lark", "Mill", "Moss", "Oak", "Red", "River", "Stone", "Thorn", "West", "White"],
	"alpine": ["Barrow", "Crag", "Crest", "Eagle", "Fell", "Flint", "Frost", "Gale", "Granite", "Hawk", "Horn", "Kestrel", "Ledge", "Moor", "Peak", "Pine", "Quartz", "Ridge", "Scree", "Shale", "Slate", "Spire", "Summit", "Tarn", "Tor", "Timber", "Wolf", "Valk", "Cinder", "Gorge"],
	"arid": ["Al-", "Amber", "Ashen", "Basalt", "Canyon", "Copper", "Dune", "Dust", "Grit", "Khar", "Mesa", "Mirage", "Ochre", "Palm", "Qasr ", "Red", "Salt", "Sand", "Scorch", "Shale", "Silt", "Sun", "Tal ", "Wadi ", "Zaf", "Brim", "Dry", "Flint", "Gobi", "Siroc"],
	"winter": ["Belo", "Boreal", "Chern", "Cold", "Drift", "Fir", "Frost", "Glacier", "Hail", "Hoar", "Ice", "Kras", "Larch", "Nizh", "North", "Novo", "Pale", "Rime", "Sleet", "Snow", "Spruce", "Staro", "Steppe", "Taiga", "Tundra", "Verkh", "Vost", "White", "Winter", "Zim"],
}

const NAME_SUFFIXES: Dictionary = {
	"temperate": ["brook", "bridge", "bury", "croft", "dale", "downs", "fen", "field", "ford", "gate", "haven", "heath", "hold", "hurst", "marsh", "mead", "moor", "port", "reach", "ridge", "shire", "stead", "ton", "vale", "watch", "well", "wick", "wood"],
	"alpine": ["pass", "crest", "peak", "hold", "crag", "gap", "height", "ledge", "lookout", "notch", "overlook", "pinnacle", "point", "reach", "ridge", "rock", "saddle", "scar", "slope", "spire", "step", "tarn", "terrace", "tor", "vale", "wall", "watch", "works"],
	"arid": ["basin", "bluff", "butte", "canyon", "crossing", "depots", "dunes", "flats", "fort", "gulch", "hollow", "mesa", "oasis", "outpost", "pan", "pass", "pit", "plain", "reach", "ridge", "rise", "rock", "ruins", "sands", "springs", "steppe", "wells", "yard"],
	"winter": ["balka", "bir", "burg", "dolyna", "drift", "fell", "fjord", "ford", "frost", "glade", "grad", "haven", "hirsk", "hold", "kholm", "luka", "lyman", "marsh", "pass", "polye", "port", "reach", "ridge", "steppe", "taiga", "tundra", "watch", "wood"],
}

var config: Dictionary = {}
var world_seed: int = 1337
var radius: int = 4
var hex_radius_m: float = DEFAULT_HEX_RADIUS_M
var biome_mix: String = "mixed"
var resource_density: float = 1.0
var water_level: float = 0.28
var era_id: String = "ww2_western_front"
var west_faction: String = "west"
var east_faction: String = "east"
var victory_town_ratio: float = DEFAULT_VICTORY_TOWN_RATIO
var victory_garrison: int = 0 ## Soldiers a victory town needs before it counts. Set by CountryWar.
var victory_relief: int = 0 ## How many fewer victory towns are needed as the war drags on. Set by CountryWar.

## Ordered spiral coordinates for 100% deterministic iteration.
var ordered_coords: Array[Vector2i] = []
## Authoritative hex region store keyed by Vector2i -> Dictionary.
var regions: Dictionary = {}

var west_capital: Vector2i = Vector2i.ZERO
var east_capital: Vector2i = Vector2i.ZERO
var victory_towns: Array[Vector2i] = []
var relic_bases: Array[Vector2i] = []

## Tier 1 active full-3D voxel hex (D10).
var active_hex: Vector2i = Vector2i.ZERO
var sim_time_sec: float = 0.0

## Strategic exhaustion pools (D7).
var manpower: Dictionary = {}
var morale: Dictionary = {}

## Strict Symmetric Fog-of-War intel stores (D12): Vector2i -> intel Dictionary.
## AI commanders MUST read ONLY via get_intel_for() / get_all_intel_for().
var intel_west: Dictionary = {}
var intel_east: Dictionary = {}
var _pending_intel: Array[Dictionary] = []


static func create(world_config: Dictionary = {}) -> HexWorld:
	var w := HexWorld.new(world_config)
	return w


static func radius_for_preset(preset_name: String) -> int:
	var key: String = preset_name.strip_edges().to_upper()
	return int(PRESET_RADII.get(key, 4))


func _init(world_config: Dictionary = {}) -> void:
	generate(world_config)


## Procedurally generates a complete deterministic Foxhole hex continent from WorldConfig.
func generate(world_config: Dictionary = {}) -> void:
	_apply_config(world_config)
	ordered_coords = HexMath.spiral(Vector2i.ZERO, radius)
	regions.clear()
	victory_towns.clear()
	relic_bases.clear()
	intel_west.clear()
	intel_east.clear()
	_pending_intel.clear()
	sim_time_sec = 0.0

	manpower = {
		west_faction: float(config.get("starting_manpower", DEFAULT_STARTING_MANPOWER)),
		east_faction: float(config.get("starting_manpower", DEFAULT_STARTING_MANPOWER)),
	}
	morale = {
		west_faction: 1.0,
		east_faction: 1.0,
	}

	_generate_elevation_and_landmass()
	_ensure_land_connectivity()
	_classify_biomes_and_terrain()
	_assign_region_names()
	_generate_rivers()
	_place_capitals_and_initial_territories()
	_place_victory_towns_and_relics()
	_place_resource_fields()
	_place_industry_hubs()
	_build_highway_and_rail_networks()
	_choose_initial_active_hex()
	recompute_frontlines()
	_initialize_symmetric_intel()


func _apply_config(world_config: Dictionary) -> void:
	var resolved_radius: int = 4
	if world_config.has("radius"):
		resolved_radius = _safe_int(world_config["radius"], 4)
	elif world_config.has("size_preset"):
		var preset_val: Variant = world_config["size_preset"]
		if preset_val is int:
			var size_keys: Array[String] = ["SKIRMISH", "CAMPAIGN", "GRAND_WAR", "CONTINENTAL"]
			var idx: int = clampi(int(preset_val), 0, size_keys.size() - 1)
			resolved_radius = int(PRESET_RADII[size_keys[idx]])
		elif preset_val is String:
			resolved_radius = radius_for_preset(String(preset_val))

	world_seed = _safe_int(world_config.get("seed", 1337), 1337)
	radius = clampi(resolved_radius, 1, 12)
	hex_radius_m = maxf(100.0, _safe_float(world_config.get("hex_radius_m", DEFAULT_HEX_RADIUS_M), DEFAULT_HEX_RADIUS_M))

	var req_mix: String = _safe_str(world_config.get("biome_mix", "mixed"), "mixed").strip_edges().to_lower()
	biome_mix = req_mix if BIOME_MIXES.has(req_mix) else "mixed"

	resource_density = clampf(_safe_float(world_config.get("resource_density", 1.0), 1.0), 0.25, 2.5)
	water_level = clampf(_safe_float(world_config.get("water_level", 0.28), 0.28), 0.0, 0.70)
	era_id = _safe_str(world_config.get("era_id", "ww2_western_front"), "ww2_western_front")
	west_faction = _safe_str(world_config.get("west_faction", "west"), "west")
	east_faction = _safe_str(world_config.get("east_faction", "east"), "east")
	if west_faction.is_empty():
		west_faction = "west"
	if east_faction.is_empty() or east_faction == west_faction:
		east_faction = "east" if west_faction != "east" else "syndicate"
	victory_town_ratio = clampf(_safe_float(world_config.get("victory_town_ratio", DEFAULT_VICTORY_TOWN_RATIO), DEFAULT_VICTORY_TOWN_RATIO), 0.51, 1.0)
	var start_mp: float = maxf(1.0, _safe_float(world_config.get("starting_manpower", DEFAULT_STARTING_MANPOWER), DEFAULT_STARTING_MANPOWER))

	config = {
		"seed": world_seed,
		"radius": radius,
		"hex_radius_m": hex_radius_m,
		"biome_mix": biome_mix,
		"resource_density": resource_density,
		"water_level": water_level,
		"era_id": era_id,
		"west_faction": west_faction,
		"east_faction": east_faction,
		"victory_town_ratio": victory_town_ratio,
		"starting_manpower": start_mp,
		"opening": "quiet" if _safe_str(world_config.get("opening", "front"), "front") == "quiet" else "front",
	}


# ------------------------------------------------------------------ deterministic noise & RNG

func _derive_seed(salt: int) -> int:
	var s: int = (world_seed & 0x7fffffff)
	var mixed: int = (s * 1103515245 + salt * 12345 + 987654321) & 0x7fffffff
	mixed = ((mixed ^ (mixed >> 15)) * 2246822519) & 0x7fffffff
	return maxi(1, mixed)


func _make_rng(salt: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = _derive_seed(salt)
	return rng


func _make_noise(salt: int, freq: float, octaves: int, fractal_type: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = _derive_seed(salt)
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.fractal_type = fractal_type
	n.fractal_octaves = octaves
	n.frequency = freq
	return n


# ------------------------------------------------------------------ Stage 1: Elevation & Landmass

func _generate_elevation_and_landmass() -> void:
	var inv_r: float = 1.0 / maxf(1.0, float(radius))
	var elev_noise := _make_noise(101, 0.36 * inv_r, 4, FastNoiseLite.FRACTAL_FBM)
	var ridge_noise := _make_noise(202, 0.52 * inv_r, 3, FastNoiseLite.FRACTAL_RIDGED)
	var moisture_noise := _make_noise(303, 0.44 * inv_r, 3, FastNoiseLite.FRACTAL_FBM)
	var temp_noise := _make_noise(404, 0.34 * inv_r, 2, FastNoiseLite.FRACTAL_FBM)

	var max_world_r: float = maxf(1.0, float(radius) * HexMath.SQRT3 * hex_radius_m)
	var water_count: int = 0

	for i in range(ordered_coords.size()):
		var coord: Vector2i = ordered_coords[i]
		var world_pos: Vector2 = HexMath.to_world_2d(coord, hex_radius_m)
		var nx: float = world_pos.x / max_world_r
		var ny: float = world_pos.y / max_world_r
		var radial: float = clampf(Vector2(nx, ny).length(), 0.0, 1.35)

		var sx: float = nx * float(radius) * 1.65
		var sy: float = ny * float(radius) * 1.65

		var n_base: float = clampf((elev_noise.get_noise_2d(sx, sy) + 1.0) * 0.5, 0.0, 1.0)
		var n_ridge: float = clampf((ridge_noise.get_noise_2d(sx, sy) + 1.0) * 0.5, 0.0, 1.0)

		var edge_falloff: float = smoothstep(0.60, 1.12, radial) * 0.44
		var corridor_boost: float = (1.0 - smoothstep(0.18, 0.78, absf(ny))) * 0.16
		var elev: float = clampf(n_base * 0.66 + n_ridge * 0.34 + corridor_boost - edge_falloff, 0.0, 1.0)

		if n_ridge > 0.60 and elev > water_level + 0.12:
			elev = clampf(elev + 0.24 * (n_ridge - 0.60) / 0.40, 0.0, 1.0)

		# Guarantee central landmass and east-west outer flank anchors remain solid land.
		if coord == Vector2i.ZERO or (absi(coord.y) == 0 and absi(coord.x) == radius):
			elev = maxf(elev, water_level + 0.15)

		var is_water: bool = elev < water_level
		if is_water:
			water_count += 1

		var moisture: float = clampf((moisture_noise.get_noise_2d(sx, sy) + 1.0) * 0.5, 0.0, 1.0)
		var temperature: float = clampf(0.50 + ny * 0.34 - elev * 0.24 + temp_noise.get_noise_2d(sx, sy) * 0.24, 0.0, 1.0)

		regions[coord] = _make_empty_region(coord, world_pos, elev, moisture, temperature, is_water, i)

	# Ensure continents (R >= 3) reliably feature a strategic interior mountain ridge.
	if radius >= 3:
		var mtn_count: int = 0
		var interior_land: Array[Vector2i] = []
		for coord in ordered_coords:
			var reg: Dictionary = regions[coord]
			if bool(reg["is_water"]):
				continue
			if float(reg["elevation"]) >= 0.72:
				mtn_count += 1
			var dist_center: int = HexMath.distance(Vector2i.ZERO, coord)
			if dist_center < radius and absi(coord.x) <= maxi(1, radius >> 1):
				interior_land.append(coord)
		var min_mtns: int = maxi(5, radius + 2)
		if mtn_count < min_mtns and not interior_land.is_empty():
			interior_land.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
				var ea: float = float(regions[a]["elevation"])
				var eb: float = float(regions[b]["elevation"])
				if ea != eb:
					return ea > eb
				if a.x != b.x:
					return a.x < b.x
				return a.y < b.y
			)
			# Grow a north-south mountain ridge across the interior spine perpendicular to W-E advance.
			var ridge_seed: Vector2i = interior_land[0]
			var ridge_queue: Array[Vector2i] = [ridge_seed]
			var ridge_seen: Dictionary = {ridge_seed: true}
			var r_head: int = 0
			while mtn_count < min_mtns and r_head < ridge_queue.size():
				var c: Vector2i = ridge_queue[r_head]
				r_head += 1
				var creg: Dictionary = regions[c]
				if float(creg["elevation"]) < 0.72:
					creg["elevation"] = clampf(maxf(0.76, float(creg["elevation"]) + 0.22), 0.76, 0.96)
					creg["elevation_m"] = _elevation_to_meters(float(creg["elevation"]), false)
					mtn_count += 1
				for d in [1, 2, 4, 5, 0, 3]:
					var n: Vector2i = c + HexMath.DIRS[d]
					if ridge_seen.has(n) or not regions.has(n):
						continue
					if bool(regions[n]["is_water"]) or HexMath.distance(Vector2i.ZERO, n) >= radius:
						continue
					ridge_seen[n] = true
					ridge_queue.append(n)

	# Guarantee at least one coastal ocean hex on the N/S perimeter flank whenever water_level > 0.05.
	if water_level > 0.05 and water_count == 0:
		var best_coast_water: Vector2i = Vector2i.ZERO
		var best_score: float = INF
		for coord in ordered_coords:
			if HexMath.distance(Vector2i.ZERO, coord) < radius:
				continue
			if absi(coord.y) == 0 and absi(coord.x) == radius:
				continue
			var reg: Dictionary = regions[coord]
			var score: float = float(reg["elevation"]) - absf((reg["world_pos"] as Vector2).y) / max_world_r * 0.25
			if score < best_score:
				best_score = score
				best_coast_water = coord
		if best_coast_water != Vector2i.ZERO:
			var wreg: Dictionary = regions[best_coast_water]
			wreg["elevation"] = maxf(0.02, water_level * 0.55)
			wreg["is_water"] = true
			wreg["garrison_strength"] = 0.0
			wreg["garrison_supplies"] = 0.0


func _make_empty_region(coord: Vector2i, world_pos: Vector2, elev: float, moisture: float, temperature: float, is_water: bool, idx: int) -> Dictionary:
	return {
		"coord": coord,
		"id": HexMath.coord_key(coord),
		"name": "Sector %d" % (idx + 1),
		"world_pos": world_pos,
		"elevation": elev,
		"elevation_m": _elevation_to_meters(elev, is_water),
		"moisture": moisture,
		"temperature": temperature,
		"terrain": "ocean" if is_water else "plains",
		"is_water": is_water,
		"is_coastal": false,
		"biome": "temperate",
		"owner": "neutral",
		"is_capital": false,
		"capital_of": "",
		"is_victory_town": false,
		"is_relic_base": false,
		"is_contested": false,
		"is_frontline": false,
		"is_supplied": false,
		"is_encircled": false,
		"supply_hops": -1,
		"encircled_sec": 0.0,
		"garrison_strength": 60.0 if not is_water else 0.0,
		"garrison_supplies": 80.0 if not is_water else 0.0,
		"gate_mask": 0,
		"rail_mask": 0,
		"river_mask": 0,
		"river_flow_out_dir": -1,
		"resource_fields": [],
		"industry": [],
		"industry_output": {
			"bmats": 0.0,
			"rmats": 0.0,
			"emats": 0.0,
			"hemats": 0.0,
			"diesel": 0.0,
			"petrol": 0.0,
			"crates": 0.0,
		},
		"watchtower_coverage": 0.0,
		"tier": 3,
		"voxel_seed": _derive_seed(10000 + idx * 31 + coord.x * 97 + coord.y * 193),
	}


func _elevation_to_meters(elev: float, is_water: bool) -> float:
	if is_water:
		var t_w: float = clampf(elev / maxf(0.01, water_level), 0.0, 1.0)
		return lerpf(-35.0, -2.0, t_w)
	var t_l: float = clampf((elev - water_level) / maxf(0.01, 1.0 - water_level), 0.0, 1.0)
	return lerpf(4.0, 240.0, t_l)


## Guarantees every land hex belongs to one connected continent so armies and convoys are never stranded.
func _ensure_land_connectivity() -> void:
	var is_land := func(c: Vector2i) -> bool:
		return regions.has(c) and not bool(regions[c]["is_water"])

	var main_land: Dictionary = HexMath.find_supplied_hexes([Vector2i.ZERO], is_land)
	var islands: Array[Vector2i] = []
	for coord in ordered_coords:
		if not bool(regions[coord]["is_water"]) and not main_land.has(coord):
			islands.append(coord)

	for isl in islands:
		if main_land.has(isl):
			continue
		# Check island component size; bridge significant islands or capital anchors, sink tiny outer islets.
		var comp: Dictionary = HexMath.find_supplied_hexes([isl], is_land)
		var is_anchor: bool = absi(isl.y) == 0 and absi(isl.x) == radius
		if comp.size() >= 3 or is_anchor:
			var bridge: Array[Vector2i] = HexMath.line(isl, Vector2i.ZERO)
			for step in bridge:
				if regions.has(step) and bool(regions[step]["is_water"]):
					var sreg: Dictionary = regions[step]
					sreg["is_water"] = false
					sreg["elevation"] = maxf(float(sreg["elevation"]), water_level + 0.08)
					sreg["elevation_m"] = _elevation_to_meters(float(sreg["elevation"]), false)
					sreg["garrison_strength"] = 60.0
					sreg["garrison_supplies"] = 80.0
			main_land = HexMath.find_supplied_hexes([Vector2i.ZERO], is_land)
		else:
			for c in comp.keys():
				var ireg: Dictionary = regions[c]
				ireg["is_water"] = true
				ireg["elevation"] = minf(float(ireg["elevation"]), maxf(0.02, water_level * 0.75))
				ireg["elevation_m"] = _elevation_to_meters(float(ireg["elevation"]), true)
				ireg["garrison_strength"] = 0.0
				ireg["garrison_supplies"] = 0.0


# ------------------------------------------------------------------ Stage 2: Biomes, Terrain & Names

func _classify_biomes_and_terrain() -> void:
	# Flood-fill open ocean strictly from perimeter water hexes so Seaports never sit on trapped inland lakes.
	var perimeter_water: Array[Vector2i] = []
	for coord in ordered_coords:
		if bool(regions[coord]["is_water"]) and HexMath.distance(Vector2i.ZERO, coord) == radius:
			perimeter_water.append(coord)
	var is_water_fn := func(c: Vector2i) -> bool:
		return regions.has(c) and bool(regions[c]["is_water"])
	var open_ocean: Dictionary = HexMath.find_supplied_hexes(perimeter_water, is_water_fn)

	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		var is_water: bool = bool(reg["is_water"])
		var elev: float = float(reg["elevation"])
		var moisture: float = float(reg["moisture"])
		var temp: float = float(reg["temperature"])

		var coastal: bool = false
		if not is_water:
			for n in HexMath.neighbors(coord):
				if open_ocean.has(n):
					coastal = true
					break
		reg["is_coastal"] = coastal

		var b: String = biome_mix
		if biome_mix == "mixed":
			if elev >= 0.72:
				b = "alpine"
			elif temp < 0.34:
				b = "winter"
			elif temp > 0.66 and moisture < 0.44:
				b = "arid"
			else:
				b = "temperate"
		reg["biome"] = b

		var terrain: String = "plains"
		if is_water:
			terrain = "ocean"
		elif elev >= 0.72:
			terrain = "mountain"
		elif elev >= 0.56:
			terrain = "hills"
		elif coastal and elev < water_level + 0.11:
			terrain = "coast"
		elif moisture > 0.72 and elev < water_level + 0.15 and b != "arid":
			terrain = "marsh"
		elif moisture > 0.52 and b != "arid":
			terrain = "forest"
		else:
			terrain = "plains"

		reg["terrain"] = terrain
		reg["elevation_m"] = _elevation_to_meters(elev, is_water)


func _assign_region_names() -> void:
	var biome_salts: Dictionary = {"temperate": 505, "alpine": 511, "arid": 517, "winter": 523}
	var pools: Dictionary = {}
	var cursors: Dictionary = {}
	var used: Dictionary = {}
	var sea_idx: int = 1
	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_water"]):
			reg["name"] = "Sea Sector %d" % sea_idx
			sea_idx += 1
			continue
		var b: String = String(reg["biome"])
		if not biome_salts.has(b):
			b = "temperate"
		if not pools.has(b):
			var combined: Array[String] = []
			var prefixes: Array = NAME_PREFIXES[b]
			var suffixes: Array = NAME_SUFFIXES[b]
			for p in prefixes:
				for s in suffixes:
					combined.append(String(p) + String(s))
			var rng := _make_rng(int(biome_salts[b]))
			for i in range(combined.size() - 1, 0, -1):
				var j: int = rng.randi_range(0, i)
				var tmp: String = combined[i]
				combined[i] = combined[j]
				combined[j] = tmp
			pools[b] = combined
			cursors[b] = 0
		var pool: Array = pools[b]
		var cur: int = int(cursors[b])
		var chosen: String = ""
		while cur < pool.size():
			var cand: String = String(pool[cur])
			cur += 1
			if not used.has(cand):
				chosen = cand
				break
		cursors[b] = cur
		if chosen.is_empty():
			chosen = "Region %s" % HexMath.coord_key(coord)
		used[chosen] = true
		reg["name"] = chosen


# ------------------------------------------------------------------ Stage 3: Downhill Rivers

func _generate_rivers() -> void:
	var river_count: int = maxi(1, radius >> 1)
	var candidates: Array[Vector2i] = []
	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_water"]):
			continue
		if absi(coord.y) == 0 and absi(coord.x) == radius:
			continue
		candidates.append(coord)

	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var ea: float = float(regions[a]["elevation"])
		var eb: float = float(regions[b]["elevation"])
		if absf(ea - eb) > 1e-6:
			return ea > eb
		if a.x != b.x:
			return a.x < b.x
		return a.y < b.y
	)

	var sources: Array[Vector2i] = []
	var min_spacing: int = maxi(2, radius - 1)
	for c in candidates:
		if sources.size() >= river_count:
			break
		var far_enough: bool = true
		for s in sources:
			if HexMath.distance(c, s) < min_spacing:
				far_enough = false
				break
		if far_enough:
			sources.append(c)

	for src in sources:
		var cur: Vector2i = src
		var visited: Dictionary = {cur: true}
		var max_steps: int = radius * 3 + 4
		for _step in range(max_steps):
			var cur_reg: Dictionary = regions[cur]
			var cur_elev: float = float(cur_reg["elevation"])
			var best_dir: int = -1
			var best_nxt: Vector2i = cur
			var best_elev: float = INF
			var found_water: bool = false

			for d in range(6):
				var nxt: Vector2i = cur + HexMath.DIRS[d]
				if not regions.has(nxt) or visited.has(nxt):
					continue
				var nreg: Dictionary = regions[nxt]
				if bool(nreg["is_water"]):
					best_dir = d
					best_nxt = nxt
					found_water = true
					break
				var nelev: float = float(nreg["elevation"])
				if nelev < best_elev:
					best_elev = nelev
					best_dir = d
					best_nxt = nxt

			if best_dir == -1:
				break

			# Water never runs uphill: gently carve a shallow valley if crossing a slight rise.
			if not found_water and best_elev > cur_elev:
				var carved: float = maxf(water_level + 0.03, cur_elev - 0.01)
				regions[best_nxt]["elevation"] = carved
				regions[best_nxt]["elevation_m"] = _elevation_to_meters(carved, false)
				if String(regions[best_nxt]["terrain"]) == "mountain" and carved < 0.72:
					regions[best_nxt]["terrain"] = "hills"

			var already_river: bool = int(regions[best_nxt]["river_mask"]) != 0
			_connect_river(cur, best_nxt, best_dir)
			visited[best_nxt] = true
			cur = best_nxt

			if found_water or already_river:
				break
			if HexMath.distance(Vector2i.ZERO, cur) >= radius:
				break


func _connect_river(a: Vector2i, b: Vector2i, dir_idx: int) -> void:
	if not regions.has(a) or not regions.has(b):
		return
	var opp: int = HexMath.opposite_dir(dir_idx)
	regions[a]["river_mask"] = int(regions[a]["river_mask"]) | (1 << dir_idx)
	regions[b]["river_mask"] = int(regions[b]["river_mask"]) | (1 << opp)
	regions[a]["river_flow_out_dir"] = dir_idx


# ------------------------------------------------------------------ Stage 4: Capitals & Territories

func _place_capitals_and_initial_territories() -> void:
	var cap_rng := _make_rng(601)
	var max_world_r: float = maxf(1.0, float(radius) * HexMath.SQRT3 * hex_radius_m)
	# Seeded flank latitude jitter keeps capitals on opposite W/E land flanks while varying position by seed.
	var west_target_y: float = cap_rng.randf_range(-0.45, 0.45) * max_world_r
	var east_target_y: float = cap_rng.randf_range(-0.45, 0.45) * max_world_r

	var best_west: Vector2i = Vector2i.ZERO
	var best_west_score: float = INF
	var best_east: Vector2i = Vector2i.ZERO
	var best_east_score: float = -INF

	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_water"]):
			continue
		var wp: Vector2 = reg["world_pos"]
		var mtn_pen: float = hex_radius_m * 0.6 if String(reg["terrain"]) == "mountain" else 0.0
		var w_score: float = wp.x + absf(wp.y - west_target_y) * 0.72 + mtn_pen
		if w_score < best_west_score:
			best_west_score = w_score
			best_west = coord
		var e_score: float = wp.x - absf(wp.y - east_target_y) * 0.72 - mtn_pen
		if e_score > best_east_score:
			best_east_score = e_score
			best_east = coord

	west_capital = best_west
	east_capital = best_east

	_init_capital_region(west_capital, west_faction)
	if east_capital != west_capital:
		_init_capital_region(east_capital, east_faction)

	# A quiet opening leaves everything but the two home towns to be settled.
	if String(config.get("opening", "front")) == "quiet":
		return

	# Organic asymmetric starting frontline with neutral midline contest buffer.
	var front_noise := _make_noise(606, 0.55 / maxf(1.0, float(radius)), 2, FastNoiseLite.FRACTAL_FBM)

	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_water"]) or bool(reg["is_capital"]):
			continue
		var dw: int = HexMath.distance(coord, west_capital)
		var de: int = HexMath.distance(coord, east_capital)
		if dw <= 1 and dw < de:
			reg["owner"] = west_faction
			continue
		if de <= 1 and de < dw:
			reg["owner"] = east_faction
			continue

		var wp: Vector2 = reg["world_pos"]
		var bias: float = front_noise.get_noise_2d(wp.x / max_world_r * 3.0, wp.y / max_world_r * 3.0) * 0.45
		var diff: float = float(dw - de) + bias
		if absf(diff) <= 0.35:
			reg["owner"] = "neutral"
		elif diff < 0.0:
			reg["owner"] = west_faction
		else:
			reg["owner"] = east_faction

	_clean_disconnected_pockets()


func _init_capital_region(cap_coord: Vector2i, cap_fac: String) -> void:
	var creg: Dictionary = regions[cap_coord]
	creg["is_capital"] = true
	creg["capital_of"] = cap_fac
	creg["is_victory_town"] = true
	creg["owner"] = cap_fac
	creg["garrison_strength"] = 100.0
	creg["garrison_supplies"] = 100.0
	if String(creg["terrain"]) == "mountain" or String(creg["terrain"]) == "marsh":
		creg["terrain"] = "coast" if bool(creg["is_coastal"]) else "plains"


func _clean_disconnected_pockets() -> void:
	var west_pass := func(c: Vector2i) -> bool:
		return regions.has(c) and not bool(regions[c]["is_water"]) and String(regions[c]["owner"]) == west_faction
	var east_pass := func(c: Vector2i) -> bool:
		return regions.has(c) and not bool(regions[c]["is_water"]) and String(regions[c]["owner"]) == east_faction
	var west_ok: Dictionary = HexMath.find_supplied_hexes([west_capital], west_pass)
	var east_ok: Dictionary = HexMath.find_supplied_hexes([east_capital], east_pass)

	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_water"]):
			continue
		var own: String = String(reg["owner"])
		if own == west_faction and not west_ok.has(coord):
			reg["owner"] = "neutral"
		elif own == east_faction and not east_ok.has(coord):
			reg["owner"] = "neutral"


# ------------------------------------------------------------------ Stage 5: Victory Towns & Relics

func _place_victory_towns_and_relics() -> void:
	victory_towns.append(west_capital)
	if east_capital != west_capital:
		victory_towns.append(east_capital)

	var land_coords: Array[Vector2i] = []
	for coord in ordered_coords:
		if not bool(regions[coord]["is_water"]):
			land_coords.append(coord)

	var desired_vt: int = clampi(1 + radius * 2, 3, 25)
	if (desired_vt & 1) == 0:
		desired_vt += 1
	desired_vt = mini(desired_vt, maxi(3, land_coords.size() - 2))

	# Balance extra Victory Towns across West, Center, and East zones so neither side starts near victory.
	var west_pool: Array[Vector2i] = []
	var east_pool: Array[Vector2i] = []
	var mid_pool: Array[Vector2i] = []

	for coord in land_coords:
		if coord == west_capital or coord == east_capital:
			continue
		# Prefer non-mountain valleys/plains for Victory Towns so mountain ranges stay intact.
		if String(regions[coord]["terrain"]) == "mountain":
			continue
		var own: String = String(regions[coord]["owner"])
		var dw: int = HexMath.distance(coord, west_capital)
		var de: int = HexMath.distance(coord, east_capital)
		if own == "neutral" or absi(dw - de) <= 1:
			mid_pool.append(coord)
		elif own == west_faction:
			west_pool.append(coord)
		else:
			east_pool.append(coord)

	var rng := _make_rng(707)
	_shuffle_coords(west_pool, rng)
	_shuffle_coords(east_pool, rng)
	_shuffle_coords(mid_pool, rng)

	var min_vt_gap: int = 2 if radius >= 3 else 1
	# Place center/frontline Victory Towns first, then symmetric West/East pairs.
	var bucket_idx: int = 0
	var attempts: int = 0
	while victory_towns.size() < desired_vt and attempts < 64:
		attempts += 1
		var mod_idx: int = bucket_idx % 3
		bucket_idx += 1
		var pool: Array[Vector2i] = mid_pool if mod_idx == 0 else (west_pool if mod_idx == 1 else east_pool)
		var picked: Vector2i = _pick_spaced(pool, victory_towns, min_vt_gap)
		if picked != Vector2i(999999, 999999):
			regions[picked]["is_victory_town"] = true
			victory_towns.append(picked)
		elif attempts > 20 and min_vt_gap > 1:
			min_vt_gap = 1

	# Ensure neither faction starts holding >= victory_towns_required VTs.
	var req_vt: int = _victory_towns_required()
	var neutralized_any: bool = false
	for fac in [west_faction, east_faction]:
		var held: Array[Vector2i] = []
		for vt in victory_towns:
			if String(regions[vt]["owner"]) == fac and not bool(regions[vt]["is_capital"]):
				held.append(vt)
		var total_held: int = held.size() + 1 # +1 for own capital
		var idx: int = 0
		while total_held >= req_vt and idx < held.size():
			regions[held[idx]]["owner"] = "neutral"
			neutralized_any = true
			total_held -= 1
			idx += 1
	if neutralized_any:
		_clean_disconnected_pockets()

	# Place contested mid-map Relic Bases on non-capital, non-VT land hexes.
	var desired_relics: int = clampi(radius + 1, 2, 16)
	var relic_candidates: Array[Vector2i] = []
	for coord in land_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_capital"]) or bool(reg["is_victory_town"]) or String(reg["terrain"]) == "mountain":
			continue
		relic_candidates.append(coord)

	relic_candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da: int = absi(HexMath.distance(a, west_capital) - HexMath.distance(a, east_capital))
		var db: int = absi(HexMath.distance(b, west_capital) - HexMath.distance(b, east_capital))
		if da != db:
			return da < db
		var ca: int = HexMath.distance(a, Vector2i.ZERO)
		var cb: int = HexMath.distance(b, Vector2i.ZERO)
		if ca != cb:
			return ca < cb
		if a.x != b.x:
			return a.x < b.x
		return a.y < b.y
	)

	for cand in relic_candidates:
		if relic_bases.size() >= desired_relics:
			break
		var ok: bool = true
		for rb in relic_bases:
			if HexMath.distance(cand, rb) < 2 and radius >= 4:
				ok = false
				break
		if ok:
			regions[cand]["is_relic_base"] = true
			relic_bases.append(cand)


# ------------------------------------------------------------------ Stage 6: 5 Foxhole Resource Fields

func _place_resource_fields() -> void:
	var rng := _make_rng(808)
	var west_land: Array[Vector2i] = []
	var east_land: Array[Vector2i] = []
	var mid_land: Array[Vector2i] = []
	var all_land: Array[Vector2i] = []
	var west_set: Dictionary = {}
	var east_set: Dictionary = {}
	var mid_set: Dictionary = {}

	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_water"]):
			continue
		all_land.append(coord)
		var dw: int = HexMath.distance(coord, west_capital)
		var de: int = HexMath.distance(coord, east_capital)
		if String(reg["owner"]) == west_faction and dw < de:
			west_land.append(coord)
			west_set[coord] = true
		elif String(reg["owner"]) == east_faction and de < dw:
			east_land.append(coord)
			east_set[coord] = true
		else:
			mid_land.append(coord)
			mid_set[coord] = true

	if all_land.is_empty():
		return

	# 1. Guarantee both home regions start with baseline industrial inputs (salvage, coal, crude_oil).
	_place_starter_resources(west_land, rng)
	_place_starter_resources(east_land, rng)

	# 2. Guarantee strategic midline/contested resources (components & sulfur) exist on every map.
	var contest_pool: Array[Vector2i] = []
	contest_pool.assign(mid_land if not mid_land.is_empty() else all_land)
	_shuffle_coords(contest_pool, rng)
	_add_resource_field(contest_pool[0], "components", rng)
	_add_resource_field(contest_pool[1 % contest_pool.size()], "sulfur", rng)

	# 3. Distribute remaining resource fields scaled by land count * resource_density.
	var extra_fields: int = maxi(0, roundi(float(all_land.size()) * 0.85 * resource_density) - 8)
	var weighted_pool: Array[String] = [
		"salvage", "salvage", "salvage", "salvage",
		"coal", "coal", "coal",
		"crude_oil", "crude_oil",
		"components", "components",
		"sulfur",
	]

	for _k in range(extra_fields):
		var res_type: String = weighted_pool[rng.randi_range(0, weighted_pool.size() - 1)]
		var target_coord: Vector2i = _pick_resource_host(res_type, all_land, west_set, east_set, mid_set, rng)
		_add_resource_field(target_coord, res_type, rng)


func _place_starter_resources(home_group: Array[Vector2i], rng: RandomNumberGenerator) -> void:
	if home_group.is_empty():
		return
	var shuffled: Array[Vector2i] = []
	shuffled.assign(home_group)
	_shuffle_coords(shuffled, rng)
	var starter_types: Array[String] = ["salvage", "coal", "crude_oil"]
	for i in range(starter_types.size()):
		var target: Vector2i = shuffled[i % shuffled.size()]
		_add_resource_field(target, starter_types[i], rng)


func _pick_resource_host(res_type: String, all_land: Array[Vector2i], west_set: Dictionary, east_set: Dictionary, mid_set: Dictionary, rng: RandomNumberGenerator) -> Vector2i:
	var preferred: Array[Vector2i] = []
	for c in all_land:
		var reg: Dictionary = regions[c]
		var fields: Array = reg["resource_fields"]
		if fields.size() >= 3:
			continue
		var terrain: String = String(reg["terrain"])
		var b: String = String(reg["biome"])
		match res_type:
			"sulfur":
				if mid_set.has(c) or terrain == "hills" or terrain == "mountain" or terrain == "pass":
					preferred.append(c)
			"components":
				if terrain == "hills" or terrain == "mountain" or terrain == "pass" or mid_set.has(c):
					preferred.append(c)
			"crude_oil":
				if bool(reg["is_coastal"]) or b == "arid" or terrain == "plains":
					preferred.append(c)
			"coal":
				if terrain == "hills" or terrain == "forest" or west_set.has(c) or east_set.has(c):
					preferred.append(c)
			_:
				preferred.append(c)
	var pool: Array[Vector2i] = preferred if not preferred.is_empty() else all_land
	return pool[rng.randi_range(0, pool.size() - 1)]


func _add_resource_field(coord: Vector2i, res_type: String, rng: RandomNumberGenerator) -> void:
	if not regions.has(coord) or bool(regions[coord]["is_water"]):
		return
	var reg: Dictionary = regions[coord]
	var fields: Array = reg["resource_fields"]
	var spec: Dictionary = RESOURCE_SPECS.get(res_type, RESOURCE_SPECS["salvage"])
	var max_y: float = float(spec["max_yield"]) * rng.randf_range(0.85, 1.20)
	var regen: float = float(spec["regen_per_sec"]) * rng.randf_range(0.90, 1.15)
	var angle: float = rng.randf_range(0.0, TAU)
	var dist_m: float = rng.randf_range(0.18, 0.58) * hex_radius_m
	var local_pos := Vector2(cos(angle) * dist_m, sin(angle) * dist_m)
	fields.append({
		"id": "%s_%s_%d" % [String(reg["id"]), res_type, fields.size()],
		"type": res_type,
		"local_pos": local_pos,
		"yield_remaining": max_y,
		"max_yield": max_y,
		"regen_per_sec": regen,
		"mineable": true,
	})


# ------------------------------------------------------------------ Stage 7: Industry Hubs

func _place_industry_hubs() -> void:
	if String(config.get("opening", "front")) == "quiet":
		return # nothing is built yet
	# Both capitals always house full backline industry cores.
	for cap in [west_capital, east_capital]:
		var creg: Dictionary = regions[cap]
		_add_industry(creg, "refinery")
		_add_industry(creg, "factory")
		_add_industry(creg, "mpf")
		_add_industry(creg, "storage_depot")
		_add_industry(creg, "vehicle_garage")
		if bool(creg["is_coastal"]):
			_add_industry(creg, "seaport")

	# Place at least one coastal Seaport for each faction that controls a coastal hex.
	_place_faction_seaport(west_faction, west_capital)
	_place_faction_seaport(east_faction, east_capital)

	# Equip Victory Towns & Backline logi towns with refineries, factories, depots, and garages.
	for i in range(victory_towns.size()):
		var vt: Vector2i = victory_towns[i]
		var vreg: Dictionary = regions[vt]
		if bool(vreg["is_capital"]):
			continue
		_add_industry(vreg, "storage_depot")
		if bool(vreg["is_coastal"]):
			_add_industry(vreg, "seaport")
		var d_min: int = mini(HexMath.distance(vt, west_capital), HexMath.distance(vt, east_capital))
		if d_min <= maxi(2, radius >> 1):
			_add_industry(vreg, "refinery")
			_add_industry(vreg, "factory")
			if (i & 1) == 0:
				_add_industry(vreg, "vehicle_garage")
		else:
			if (i & 1) == 0:
				_add_industry(vreg, "factory")
			else:
				_add_industry(vreg, "vehicle_garage")

	# Give Relic Bases forward storage depots.
	for rb in relic_bases:
		_add_industry(regions[rb], "storage_depot")


func _place_faction_seaport(fac: String, cap: Vector2i) -> void:
	var best_port := Vector2i(999999, 999999)
	var best_dist: int = 999999
	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_water"]) or not bool(reg["is_coastal"]):
			continue
		if String(reg["owner"]) != fac:
			continue
		var d: int = HexMath.distance(coord, cap)
		if d < best_dist:
			best_dist = d
			best_port = coord
	if best_port != Vector2i(999999, 999999):
		_add_industry(regions[best_port], "seaport")
		_add_industry(regions[best_port], "storage_depot")


func _add_industry(reg: Dictionary, kind: String) -> void:
	var ind: Array = reg["industry"]
	if not ind.has(kind):
		ind.append(kind)


# ------------------------------------------------------------------ Stage 8: Highway & Rail Networks

func _build_highway_and_rail_networks() -> void:
	var is_land := func(c: Vector2i) -> bool:
		return regions.has(c) and not bool(regions[c]["is_water"])

	var highway_cost := func(from_c: Vector2i, to_c: Vector2i) -> float:
		var reg: Dictionary = regions[to_c]
		var base: float = float(TERRAIN_COST.get(String(reg["terrain"]), 1.8))
		var d: int = HexMath.dir_index(from_c, to_c)
		if d >= 0 and (int(regions[from_c]["gate_mask"]) & (1 << d)) != 0:
			base = maxf(1.0, base * 0.65)
		if d >= 0 and (int(regions[from_c]["river_mask"]) & (1 << d)) != 0:
			base += 1.2
		return base

	# 1. Continental trunk highway & railway connecting West Capital to East Capital.
	var trunk: Array[Vector2i] = HexMath.astar(west_capital, east_capital, is_land, highway_cost)
	for i in range(trunk.size() - 1):
		_connect_rail(trunk[i], trunk[i + 1])

	# 2. Connect every Victory Town & Relic Base into the continental highway backbone.
	var connected_hubs: Array[Vector2i] = [west_capital, east_capital]
	var all_hubs: Array[Vector2i] = []
	for vt in victory_towns:
		if not connected_hubs.has(vt):
			all_hubs.append(vt)
	for rb in relic_bases:
		if not connected_hubs.has(rb) and not all_hubs.has(rb):
			all_hubs.append(rb)

	for hub in all_hubs:
		var anchor: Vector2i = connected_hubs[0]
		var best_d: int = HexMath.distance(hub, anchor)
		for ch in connected_hubs:
			var d: int = HexMath.distance(hub, ch)
			if d < best_d:
				best_d = d
				anchor = ch
		var path: Array[Vector2i] = HexMath.astar(hub, anchor, is_land, highway_cost)
		for i in range(path.size() - 1):
			_connect_road(path[i], path[i + 1])
		connected_hubs.append(hub)

	# 3. Connect secondary Victory Town loops for flanking corridors & convoy rerouting.
	for i in range(victory_towns.size()):
		var a: Vector2i = victory_towns[i]
		var nearest := Vector2i(999999, 999999)
		var nearest_d: int = 999999
		for j in range(i + 1, victory_towns.size()):
			var b: Vector2i = victory_towns[j]
			var d: int = HexMath.distance(a, b)
			if d < nearest_d:
				nearest_d = d
				nearest = b
		if nearest != Vector2i(999999, 999999):
			var loop_path: Array[Vector2i] = HexMath.astar(a, nearest, is_land, highway_cost)
			for k in range(loop_path.size() - 1):
				_connect_road(loop_path[k], loop_path[k + 1])

	# 4. Rail branches from every Seaport, MPF, and Refinery to its nearest faction Capital.
	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_water"]) or coord == west_capital or coord == east_capital:
			continue
		var ind: Array = reg["industry"]
		if ind.has("seaport") or ind.has("mpf") or ind.has("refinery"):
			var target_cap: Vector2i = west_capital if HexMath.distance(coord, west_capital) <= HexMath.distance(coord, east_capital) else east_capital
			var rpath: Array[Vector2i] = HexMath.astar(coord, target_cap, is_land, highway_cost)
			for k in range(rpath.size() - 1):
				_connect_rail(rpath[k], rpath[k + 1])

	# 5. Local feeder roads for non-mountain land hexes (leave pure mountain peaks untouched).
	var rng := _make_rng(909)
	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_water"]) or String(reg["terrain"]) == "mountain":
			continue
		var flat_neighbors: Array[Vector2i] = []
		for d in range(6):
			var n: Vector2i = coord + HexMath.DIRS[d]
			if not regions.has(n) or bool(regions[n]["is_water"]):
				continue
			if String(regions[n]["terrain"]) == "mountain":
				continue
			flat_neighbors.append(n)
			if d < 3 and rng.randf() < 0.28:
				_connect_road(coord, n, false)
		if int(reg["gate_mask"]) == 0 and not flat_neighbors.is_empty():
			var best_n: Vector2i = flat_neighbors[0]
			var best_cost: float = INF
			for n in flat_neighbors:
				var c: float = float(TERRAIN_COST.get(String(regions[n]["terrain"]), 2.0))
				if c < best_cost:
					best_cost = c
					best_n = n
			_connect_road(coord, best_n, false)

	# 6. Eliminate any disconnected road islands or unreached non-mountain land hexes via A* road spurs.
	var road_reached: Dictionary = HexMath.find_supplied_hexes([west_capital], has_road_between)
	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_water"]):
			continue
		var needs_road: bool = String(reg["terrain"]) != "mountain" or int(reg["gate_mask"]) != 0
		if not needs_road or road_reached.has(coord):
			continue
		var anchor: Vector2i = west_capital
		var best_dist: int = 999999
		for rc in ordered_coords:
			if not road_reached.has(rc):
				continue
			var d_rc: int = HexMath.distance(coord, rc)
			if d_rc < best_dist:
				best_dist = d_rc
				anchor = rc
		var spur: Array[Vector2i] = HexMath.astar(coord, anchor, is_land, highway_cost)
		for k in range(spur.size() - 1):
			_connect_road(spur[k], spur[k + 1], true)
		road_reached = HexMath.find_supplied_hexes([west_capital], has_road_between)


func _connect_road(a: Vector2i, b: Vector2i, carve_pass: bool = true) -> void:
	if not regions.has(a) or not regions.has(b):
		return
	if bool(regions[a]["is_water"]) or bool(regions[b]["is_water"]):
		return
	var d: int = HexMath.dir_index(a, b)
	if d < 0:
		return
	var opp: int = HexMath.opposite_dir(d)
	regions[a]["gate_mask"] = int(regions[a]["gate_mask"]) | (1 << d)
	regions[b]["gate_mask"] = int(regions[b]["gate_mask"]) | (1 << opp)
	if carve_pass:
		if String(regions[a]["terrain"]) == "mountain":
			regions[a]["terrain"] = "pass"
		if String(regions[b]["terrain"]) == "mountain":
			regions[b]["terrain"] = "pass"


func _connect_rail(a: Vector2i, b: Vector2i) -> void:
	_connect_road(a, b)
	if not regions.has(a) or not regions.has(b):
		return
	if bool(regions[a]["is_water"]) or bool(regions[b]["is_water"]):
		return
	var d: int = HexMath.dir_index(a, b)
	if d < 0:
		return
	var opp: int = HexMath.opposite_dir(d)
	regions[a]["rail_mask"] = int(regions[a]["rail_mask"]) | (1 << d)
	regions[b]["rail_mask"] = int(regions[b]["rail_mask"]) | (1 << opp)


func _choose_initial_active_hex() -> void:
	var best: Vector2i = Vector2i.ZERO
	var best_score: float = INF
	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_water"]):
			continue
		var dw: int = HexMath.distance(coord, west_capital)
		var de: int = HexMath.distance(coord, east_capital)
		var score: float = float(absi(dw - de)) * 2.0 + float(HexMath.distance(coord, Vector2i.ZERO))
		if bool(reg["is_relic_base"]) or bool(reg["is_victory_town"]):
			score -= 0.5
		if score < best_score:
			best_score = score
			best = coord
	active_hex = best


# ------------------------------------------------------------------ Dynamic Frontlines & Encirclement

## Recomputes contested borders, frontline flags, and Foxhole supply-line / encirclement status.
func recompute_frontlines() -> void:
	var west_sources: Array[Vector2i] = _supply_sources_for(west_faction)
	var east_sources: Array[Vector2i] = _supply_sources_for(east_faction)

	var west_pass := func(c: Vector2i) -> bool:
		return regions.has(c) and not bool(regions[c]["is_water"]) and String(regions[c]["owner"]) == west_faction
	var east_pass := func(c: Vector2i) -> bool:
		return regions.has(c) and not bool(regions[c]["is_water"]) and String(regions[c]["owner"]) == east_faction

	var hops_west: Dictionary = HexMath.find_supply_distances(west_sources, west_pass)
	var hops_east: Dictionary = HexMath.find_supply_distances(east_sources, east_pass)

	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		reg["is_contested"] = false
		reg["is_frontline"] = false
		reg["is_supplied"] = false
		reg["is_encircled"] = false
		reg["supply_hops"] = -1

		if bool(reg["is_water"]):
			reg["tier"] = tier_of(coord)
			continue

		var own: String = String(reg["owner"])
		var adj_west: bool = false
		var adj_east: bool = false
		var adj_neutral: bool = false
		for n in HexMath.neighbors(coord):
			if not regions.has(n) or bool(regions[n]["is_water"]):
				continue
			var n_own: String = String(regions[n]["owner"])
			if n_own == west_faction:
				adj_west = true
			elif n_own == east_faction:
				adj_east = true
			else:
				adj_neutral = true

		if own == west_faction:
			var sup: bool = hops_west.has(coord)
			reg["is_supplied"] = sup
			reg["is_encircled"] = not sup
			reg["supply_hops"] = int(hops_west.get(coord, -1))
			if adj_east:
				reg["is_contested"] = true
				reg["is_frontline"] = true
			elif adj_neutral:
				reg["is_frontline"] = true
		elif own == east_faction:
			var sup: bool = hops_east.has(coord)
			reg["is_supplied"] = sup
			reg["is_encircled"] = not sup
			reg["supply_hops"] = int(hops_east.get(coord, -1))
			if adj_west:
				reg["is_contested"] = true
				reg["is_frontline"] = true
			elif adj_neutral:
				reg["is_frontline"] = true
		else:
			if adj_west and adj_east:
				reg["is_contested"] = true
				reg["is_frontline"] = true
			elif (adj_west or adj_east) and (bool(reg["is_relic_base"]) or bool(reg["is_victory_town"])):
				reg["is_contested"] = true
				reg["is_frontline"] = true

	# Refresh cached simulation tiers after frontline flags settle.
	for coord in ordered_coords:
		regions[coord]["tier"] = tier_of(coord)


func _supply_sources_for(faction: String) -> Array[Vector2i]:
	var sources: Array[Vector2i] = []
	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_water"]) or String(reg["owner"]) != faction:
			continue
		var is_own_cap: bool = bool(reg["is_capital"]) and String(reg["capital_of"]) == faction
		var is_port: bool = bool(reg["is_coastal"]) and (reg["industry"] as Array).has("seaport")
		if is_own_cap or is_port:
			sources.append(coord)
	return sources


## Updates hex ownership, optionally recomputing frontlines and updating ONLY the new owner's intel (D12).
func set_hex_owner(coord: Vector2i, new_owner: String, auto_recompute: bool = true) -> bool:
	if not regions.has(coord) or bool(regions[coord]["is_water"]):
		return false
	if new_owner != west_faction and new_owner != east_faction and new_owner != "neutral":
		return false
	regions[coord]["owner"] = new_owner
	if auto_recompute:
		recompute_frontlines()
	if new_owner == west_faction or new_owner == east_faction:
		_commit_intel(new_owner, coord, _snapshot_region_intel(coord, "own_territory"))
	return true


func has_hex(coord: Vector2i) -> bool:
	return regions.has(coord)


func get_region(coord: Vector2i) -> Dictionary:
	return regions.get(coord, {})


func get_contested_hexes() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for coord in ordered_coords:
		if bool(regions[coord]["is_contested"]):
			out.append(coord)
	return out


func get_frontline_hexes() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for coord in ordered_coords:
		if bool(regions[coord]["is_frontline"]):
			out.append(coord)
	return out


func get_encircled_hexes(faction: String = "") -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_encircled"]):
			if faction.is_empty() or String(reg["owner"]) == faction:
				out.append(coord)
	return out


func has_road_between(a: Vector2i, b: Vector2i) -> bool:
	if not regions.has(a) or not regions.has(b):
		return false
	var d: int = HexMath.dir_index(a, b)
	if d < 0:
		return false
	return (int(regions[a]["gate_mask"]) & (1 << d)) != 0


func has_rail_between(a: Vector2i, b: Vector2i) -> bool:
	if not regions.has(a) or not regions.has(b):
		return false
	var d: int = HexMath.dir_index(a, b)
	if d < 0:
		return false
	return (int(regions[a]["rail_mask"]) & (1 << d)) != 0


func has_river_between(a: Vector2i, b: Vector2i) -> bool:
	if not regions.has(a) or not regions.has(b):
		return false
	var d: int = HexMath.dir_index(a, b)
	if d < 0:
		return false
	return (int(regions[a]["river_mask"]) & (1 << d)) != 0


# ------------------------------------------------------------------ Strict Symmetric Fog-of-War (D12)

func _initialize_symmetric_intel() -> void:
	intel_west.clear()
	intel_east.clear()
	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_water"]):
			continue
		var own: String = String(reg["owner"])
		if own == west_faction:
			intel_west[coord] = _snapshot_region_intel(coord, "own_territory")
		elif own == east_faction:
			intel_east[coord] = _snapshot_region_intel(coord, "own_territory")


## Returns faction-filtered intel for `coord` (D12). Never leaks unspotted enemy ground truth.
func get_intel_for(faction: String, coord: Vector2i) -> Dictionary:
	var store: Dictionary = _intel_store(faction)
	if store.has(coord):
		return (store[coord] as Dictionary).duplicate(true)
	return {
		"coord": coord,
		"spotted": false,
		"owner": "unknown",
		"force_estimate": -1.0,
		"watchtower_coverage": 0.0,
		"is_contested": false,
		"is_encircled": false,
		"reported_at_sec": -1.0,
		"received_at_sec": -1.0,
		"source": "unspotted",
	}


## Returns a deep copy of all spotted intel entries visible to `faction`.
func get_all_intel_for(faction: String) -> Dictionary:
	var store: Dictionary = _intel_store(faction)
	var out: Dictionary = {}
	for coord in store.keys():
		out[coord] = (store[coord] as Dictionary).duplicate(true)
	return out


## Records a live sighting of `coord` by `observer_faction`, subject to era comms latency (`comms_delay_sec`).
func spot_hex(observer_faction: String, coord: Vector2i, source: String = "recon", comms_delay_sec: float = 0.0, force_override: float = -1.0) -> bool:
	if not regions.has(coord):
		return false
	if observer_faction != west_faction and observer_faction != east_faction:
		return false
	var snap: Dictionary = _snapshot_region_intel(coord, source, force_override)
	if comms_delay_sec <= 0.0:
		_commit_intel(observer_faction, coord, snap)
	else:
		_pending_intel.append({
			"faction": observer_faction,
			"coord": coord,
			"delay_remaining": comms_delay_sec,
			"report": snap,
		})
	return true


## Submits an explicit intel report (e.g. from AI scouts, watchtowers, or radio intercept) with optional comms delay.
func report_intel(observer_faction: String, coord: Vector2i, owner_seen: String, force_estimate: float, watchtower_cov: float = 0.0, source: String = "recon", comms_delay_sec: float = 0.0) -> bool:
	if not regions.has(coord):
		return false
	if observer_faction != west_faction and observer_faction != east_faction:
		return false
	var rec: Dictionary = {
		"coord": coord,
		"spotted": true,
		"owner": owner_seen,
		"force_estimate": force_estimate,
		"watchtower_coverage": clampf(watchtower_cov, 0.0, 1.0),
		"is_contested": false,
		"is_encircled": false,
		"reported_at_sec": sim_time_sec,
		"received_at_sec": sim_time_sec,
		"source": source,
	}
	if comms_delay_sec <= 0.0:
		_commit_intel(observer_faction, coord, rec)
	else:
		_pending_intel.append({
			"faction": observer_faction,
			"coord": coord,
			"delay_remaining": comms_delay_sec,
			"report": rec,
		})
	return true


## Refreshes `faction`'s intel for its own territory and any adjacent hexes scanned by friendly Watchtowers.
func refresh_own_intel(faction: String, comms_delay_sec: float = 0.0) -> void:
	if faction != west_faction and faction != east_faction:
		return
	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_water"]) or String(reg["owner"]) != faction:
			continue
		_commit_intel(faction, coord, _snapshot_region_intel(coord, "own_territory"))
		if float(reg["watchtower_coverage"]) >= 0.5:
			for n in HexMath.neighbors(coord):
				if regions.has(n) and not bool(regions[n]["is_water"]) and String(regions[n]["owner"]) != faction:
					spot_hex(faction, n, "watchtower", comms_delay_sec)


func _intel_store(faction: String) -> Dictionary:
	if faction == west_faction:
		return intel_west
	if faction == east_faction:
		return intel_east
	return {}


func _snapshot_region_intel(coord: Vector2i, source: String, force_override: float = -1.0) -> Dictionary:
	var reg: Dictionary = regions[coord]
	return {
		"coord": coord,
		"spotted": true,
		"owner": String(reg["owner"]),
		"force_estimate": force_override if force_override >= 0.0 else float(reg["garrison_strength"]),
		"watchtower_coverage": float(reg["watchtower_coverage"]),
		"is_contested": bool(reg["is_contested"]),
		"is_encircled": bool(reg["is_encircled"]),
		"reported_at_sec": sim_time_sec,
		"received_at_sec": sim_time_sec,
		"source": source,
	}


func _commit_intel(faction: String, coord: Vector2i, report: Dictionary) -> void:
	var store: Dictionary = _intel_store(faction)
	if store.has(coord):
		var existing: Dictionary = store[coord]
		var existing_ts: float = float(existing.get("reported_at_sec", -1.0))
		var incoming_ts: float = float(report.get("reported_at_sec", -1.0))
		if existing_ts > incoming_ts:
			return
	report["received_at_sec"] = sim_time_sec
	if faction == west_faction:
		intel_west[coord] = report
	elif faction == east_faction:
		intel_east[coord] = report


# ------------------------------------------------------------------ 3-Tier Simulation & Strategic Tick (D10)

func set_active_hex(coord: Vector2i) -> bool:
	if not regions.has(coord) or bool(regions[coord]["is_water"]):
		return false
	active_hex = coord
	for c in ordered_coords:
		regions[c]["tier"] = tier_of(c)
	return true


## Returns simulation tier for `coord`:
## 1 = active 3D voxel hex, 2 = adjacent to active hex or contested/frontline, 3 = backline strategic.
func tier_of(coord: Vector2i) -> int:
	if not regions.has(coord):
		return 3
	if coord == active_hex:
		return 1
	if HexMath.distance(coord, active_hex) == 1:
		return 2
	var reg: Dictionary = regions[coord]
	if bool(reg["is_contested"]) or bool(reg["is_frontline"]):
		return 2
	return 3


## Advances Tier 2/3 strategic simulation by `dt_sim` seconds (scaled by delta * GameState.time_speed).
## Processes delayed intel delivery, resource field regeneration, passive industry output, and encirclement attrition.
func tick_strategic(dt_sim: float) -> void:
	if dt_sim <= 0.0:
		return
	sim_time_sec += dt_sim

	# 1. Deliver queued comms-latency intel reports.
	var still_pending: Array[Dictionary] = []
	for item in _pending_intel:
		var rem: float = float(item["delay_remaining"]) - dt_sim
		if rem <= 0.0:
			_commit_intel(String(item["faction"]), item["coord"] as Vector2i, item["report"] as Dictionary)
		else:
			item["delay_remaining"] = rem
			still_pending.append(item)
	_pending_intel = still_pending

	# 2. Tick each land hex: resource regen, Tier 2/3 passive industry, and encirclement attrition.
	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		if bool(reg["is_water"]):
			continue

		var t: int = tier_of(coord)
		reg["tier"] = t

		# Resource field regeneration (applies across continent so depleted fields refill over time).
		var fields: Array = reg["resource_fields"]
		for field in fields:
			var cur_y: float = float(field["yield_remaining"])
			var max_y: float = float(field["max_yield"])
			if cur_y < max_y:
				field["yield_remaining"] = minf(max_y, cur_y + float(field["regen_per_sec"]) * dt_sim)

		var own: String = String(reg["owner"])
		if own != west_faction and own != east_faction:
			continue

		# Passive industry output for Tier 2/3 supplied hexes (Tier 1 runs real physical LogisticsEconomy).
		if t >= 2 and bool(reg["is_supplied"]):
			var ind: Array = reg["industry"]
			if not ind.is_empty():
				var scale: float = 1.0 if t == 3 else 0.75
				var out: Dictionary = reg["industry_output"]
				var cap: float = 5000.0 if ind.has("storage_depot") else 2000.0
				for bld in ind:
					match String(bld):
						"refinery":
							out["bmats"] = minf(cap, float(out.get("bmats", 0.0)) + 0.50 * scale * dt_sim)
							out["diesel"] = minf(cap, float(out.get("diesel", 0.0)) + 0.25 * scale * dt_sim)
							out["rmats"] = minf(cap, float(out.get("rmats", 0.0)) + 0.08 * scale * dt_sim)
						"factory":
							out["crates"] = minf(cap, float(out.get("crates", 0.0)) + 0.05 * scale * dt_sim)
						"mpf":
							out["crates"] = minf(cap, float(out.get("crates", 0.0)) + 0.12 * scale * dt_sim)
						"seaport":
							out["bmats"] = minf(cap, float(out.get("bmats", 0.0)) + 0.20 * scale * dt_sim)
							out["petrol"] = minf(cap, float(out.get("petrol", 0.0)) + 0.10 * scale * dt_sim)
						"vehicle_garage":
							out["rmats"] = minf(cap, float(out.get("rmats", 0.0)) + 0.04 * scale * dt_sim)

		# Piecewise dt-invariant encirclement attrition vs supplied replenishment (D6 safe-cap compatible).
		if bool(reg["is_encircled"]):
			reg["encircled_sec"] = float(reg["encircled_sec"]) + dt_sim
			var sup_before: float = float(reg["garrison_supplies"])
			var t_supplied: float = minf(dt_sim, sup_before / ENCIRCLE_SUPPLY_DRAIN_PER_SEC) if sup_before > 0.0 else 0.0
			var t_starved: float = maxf(0.0, dt_sim - t_supplied)
			reg["garrison_supplies"] = maxf(0.0, sup_before - ENCIRCLE_SUPPLY_DRAIN_PER_SEC * dt_sim)
			var str_loss: float = t_supplied * ENCIRCLE_STRENGTH_DRAIN_SUPPLIED_PER_SEC + t_starved * ENCIRCLE_STRENGTH_DRAIN_STARVED_PER_SEC
			reg["garrison_strength"] = maxf(0.0, float(reg["garrison_strength"]) - str_loss)
			morale[own] = maxf(0.0, float(morale.get(own, 1.0)) - ENCIRCLE_MORALE_DRAIN_PER_SEC * dt_sim)
		elif bool(reg["is_supplied"]):
			reg["encircled_sec"] = 0.0
			reg["garrison_supplies"] = minf(100.0, float(reg["garrison_supplies"]) + SUPPLIED_SUPPLY_REFILL_PER_SEC * dt_sim)
			if not bool(reg["is_contested"]):
				reg["garrison_strength"] = minf(100.0, float(reg["garrison_strength"]) + SUPPLIED_STRENGTH_REFILL_PER_SEC * dt_sim)


# ------------------------------------------------------------------ Dynamic Victory Conditions (D7)

func _victory_towns_required() -> int:
	var total: int = victory_towns.size()
	if total <= 0:
		return 1
	return clampi(int(ceil(float(total) * victory_town_ratio)), (total >> 1) + 1, total)


## Evaluates theater victory/defeat via Capital capture, Victory Town majority, or manpower/morale exhaustion (D7).
func victory_status() -> Dictionary:
	var west_vt: int = 0
	var east_vt: int = 0
	var neutral_vt: int = 0
	var valid_vt: int = 0
	for vt in victory_towns:
		if not regions.has(vt):
			continue
		valid_vt += 1
		var own: String = String(regions[vt]["owner"])
		if own != "neutral" and int(regions[vt]["garrison_strength"]) < victory_garrison:
			neutral_vt += 1
		elif own == west_faction:
			west_vt += 1
		elif own == east_faction:
			east_vt += 1
		else:
			neutral_vt += 1

	var total_vt: int = valid_vt
	var req_vt: int = clampi(int(ceil(float(total_vt) * victory_town_ratio)), (total_vt >> 1) + 1, total_vt) if total_vt > 0 else 1
	req_vt = maxi(mini(req_vt, ceili(float(total_vt) / 3.0)), req_vt - victory_relief)
	var west_cap_owner: String = String(regions[west_capital]["owner"]) if regions.has(west_capital) else "neutral"
	var east_cap_owner: String = String(regions[east_capital]["owner"]) if regions.has(east_capital) else "neutral"
	var west_mp: float = float(manpower.get(west_faction, 0.0))
	var east_mp: float = float(manpower.get(east_faction, 0.0))
	var west_mor: float = float(morale.get(west_faction, 1.0))
	var east_mor: float = float(morale.get(east_faction, 1.0))

	var decided: bool = false
	var winner: String = ""
	var reason: String = ""

	# 1. Capital capture.
	var west_took_east_cap: bool = east_cap_owner == west_faction
	var east_took_west_cap: bool = west_cap_owner == east_faction
	if west_took_east_cap and east_took_west_cap:
		decided = true
		winner = "draw"
		reason = "capital_captured"
	elif west_took_east_cap:
		decided = true
		winner = west_faction
		reason = "capital_captured"
	elif east_took_west_cap:
		decided = true
		winner = east_faction
		reason = "capital_captured"

	# 2. Victory Town majority threshold.
	if not decided and total_vt > 0:
		if west_vt >= req_vt and east_vt >= req_vt:
			decided = true
			winner = "draw"
			reason = "victory_towns"
		elif west_vt >= req_vt:
			decided = true
			winner = west_faction
			reason = "victory_towns"
		elif east_vt >= req_vt:
			decided = true
			winner = east_faction
			reason = "victory_towns"

	# 3. Manpower exhaustion.
	if not decided:
		var west_out_mp: bool = west_mp <= 0.0
		var east_out_mp: bool = east_mp <= 0.0
		if west_out_mp and east_out_mp:
			decided = true
			winner = "draw"
			reason = "manpower_exhausted"
		elif east_out_mp:
			decided = true
			winner = west_faction
			reason = "manpower_exhausted"
		elif west_out_mp:
			decided = true
			winner = east_faction
			reason = "manpower_exhausted"

	# 4. Strategic morale collapse.
	if not decided:
		var west_broken: bool = west_mor <= BROKEN_MORALE
		var east_broken: bool = east_mor <= BROKEN_MORALE
		if west_broken and east_broken:
			decided = true
			winner = "draw"
			reason = "morale_collapsed"
		elif east_broken:
			decided = true
			winner = west_faction
			reason = "morale_collapsed"
		elif west_broken:
			decided = true
			winner = east_faction
			reason = "morale_collapsed"

	return {
		"decided": decided,
		"winner": winner,
		"reason": reason,
		"west_victory_towns": west_vt,
		"east_victory_towns": east_vt,
		"neutral_victory_towns": neutral_vt,
		"total_victory_towns": total_vt,
		"victory_towns_required": req_vt,
		"west_capital_owner": west_cap_owner,
		"east_capital_owner": east_cap_owner,
		"west_manpower": west_mp,
		"east_manpower": east_mp,
		"west_morale": west_mor,
		"east_morale": east_mor,
	}


# ------------------------------------------------------------------ Serialization (D20)

## Serializes full world state into JSON/SQLite-safe primitives.
func serialize() -> Dictionary:
	var ser_regions: Dictionary = {}
	for coord in ordered_coords:
		var reg: Dictionary = regions[coord]
		var ser_fields: Array = []
		for f in reg["resource_fields"]:
			var lp: Vector2 = f["local_pos"]
			ser_fields.append({
				"id": String(f["id"]),
				"type": String(f["type"]),
				"local_pos": [lp.x, lp.y],
				"yield_remaining": float(f["yield_remaining"]),
				"max_yield": float(f["max_yield"]),
				"regen_per_sec": float(f["regen_per_sec"]),
				"mineable": bool(f["mineable"]),
			})
		var wp: Vector2 = reg["world_pos"]
		ser_regions[HexMath.coord_key(coord)] = {
			"coord": [coord.x, coord.y],
			"id": String(reg["id"]),
			"name": String(reg["name"]),
			"world_pos": [wp.x, wp.y],
			"elevation": float(reg["elevation"]),
			"elevation_m": float(reg["elevation_m"]),
			"moisture": float(reg["moisture"]),
			"temperature": float(reg["temperature"]),
			"terrain": String(reg["terrain"]),
			"is_water": bool(reg["is_water"]),
			"is_coastal": bool(reg["is_coastal"]),
			"biome": String(reg["biome"]),
			"owner": String(reg["owner"]),
			"is_capital": bool(reg["is_capital"]),
			"capital_of": String(reg["capital_of"]),
			"is_victory_town": bool(reg["is_victory_town"]),
			"is_relic_base": bool(reg["is_relic_base"]),
			"is_contested": bool(reg["is_contested"]),
			"is_frontline": bool(reg["is_frontline"]),
			"is_supplied": bool(reg["is_supplied"]),
			"is_encircled": bool(reg["is_encircled"]),
			"supply_hops": int(reg["supply_hops"]),
			"encircled_sec": float(reg["encircled_sec"]),
			"garrison_strength": float(reg["garrison_strength"]),
			"garrison_supplies": float(reg["garrison_supplies"]),
			"gate_mask": int(reg["gate_mask"]),
			"rail_mask": int(reg["rail_mask"]),
			"river_mask": int(reg["river_mask"]),
			"river_flow_out_dir": int(reg["river_flow_out_dir"]),
			"resource_fields": ser_fields,
			"industry": (reg["industry"] as Array).duplicate(),
			"industry_output": (reg["industry_output"] as Dictionary).duplicate(true),
			"watchtower_coverage": float(reg["watchtower_coverage"]),
			"tier": int(reg["tier"]),
			"voxel_seed": int(reg["voxel_seed"]),
		}

	var ser_vt: Array = []
	for vt in victory_towns:
		ser_vt.append([vt.x, vt.y])
	var ser_rb: Array = []
	for rb in relic_bases:
		ser_rb.append([rb.x, rb.y])

	var ser_pending: Array = []
	for item in _pending_intel:
		var c: Vector2i = item["coord"]
		ser_pending.append({
			"faction": String(item["faction"]),
			"coord": [c.x, c.y],
			"delay_remaining": float(item["delay_remaining"]),
			"report": _serialize_intel_record(item["report"] as Dictionary),
		})

	return {
		"schema_version": SCHEMA_VERSION,
		"config": config.duplicate(true),
		"sim_time_sec": sim_time_sec,
		"active_hex": [active_hex.x, active_hex.y],
		"west_capital": [west_capital.x, west_capital.y],
		"east_capital": [east_capital.x, east_capital.y],
		"victory_towns": ser_vt,
		"relic_bases": ser_rb,
		"manpower": manpower.duplicate(true),
		"morale": morale.duplicate(true),
		"regions": ser_regions,
		"intel_west": _serialize_intel_map(intel_west),
		"intel_east": _serialize_intel_map(intel_east),
		"pending_intel": ser_pending,
	}


## Restores full world state from serialized Dictionary with strict type validation & D20 fallbacks.
func deserialize(data: Dictionary) -> void:
	var cfg: Dictionary = _as_dict(data.get("config", {}))
	_apply_config(cfg)

	sim_time_sec = maxf(0.0, _safe_float(data.get("sim_time_sec", 0.0), 0.0))

	ordered_coords = HexMath.spiral(Vector2i.ZERO, radius)
	regions.clear()

	var raw_regions: Dictionary = _as_dict(data.get("regions", {}))
	var needs_recompute: bool = raw_regions.is_empty()

	for i in range(ordered_coords.size()):
		var coord: Vector2i = ordered_coords[i]
		var key: String = HexMath.coord_key(coord)
		var raw_val: Variant = raw_regions.get(key, null)
		if not (raw_val is Dictionary) or (raw_val as Dictionary).is_empty():
			var fallback_pos: Vector2 = HexMath.to_world_2d(coord, hex_radius_m)
			regions[coord] = _make_empty_region(coord, fallback_pos, 0.5, 0.5, 0.5, false, i)
			needs_recompute = true
			continue

		var raw: Dictionary = raw_val
		if not raw.has("is_supplied") or not raw.has("tier"):
			needs_recompute = true

		var fields: Array = []
		for rf_val in _as_array(raw.get("resource_fields", [])):
			if not (rf_val is Dictionary):
				continue
			var rf: Dictionary = rf_val
			var lp: Vector2 = _parse_vec2(rf.get("local_pos", [0.0, 0.0]))
			fields.append({
				"id": _safe_str(rf.get("id", ""), ""),
				"type": _safe_str(rf.get("type", "salvage"), "salvage"),
				"local_pos": lp,
				"yield_remaining": maxf(0.0, _safe_float(rf.get("yield_remaining", 0.0), 0.0)),
				"max_yield": maxf(1.0, _safe_float(rf.get("max_yield", 10000.0), 10000.0)),
				"regen_per_sec": maxf(0.0, _safe_float(rf.get("regen_per_sec", 5.0), 5.0)),
				"mineable": _safe_bool(rf.get("mineable", true), true),
			})

		var ind: Array = []
		for b in _as_array(raw.get("industry", [])):
			var bs: String = _safe_str(b, "")
			if not bs.is_empty():
				ind.append(bs)

		var raw_out: Dictionary = _as_dict(raw.get("industry_output", {}))
		var ind_out: Dictionary = {
			"bmats": maxf(0.0, _safe_float(raw_out.get("bmats", 0.0), 0.0)),
			"rmats": maxf(0.0, _safe_float(raw_out.get("rmats", 0.0), 0.0)),
			"emats": maxf(0.0, _safe_float(raw_out.get("emats", 0.0), 0.0)),
			"hemats": maxf(0.0, _safe_float(raw_out.get("hemats", 0.0), 0.0)),
			"diesel": maxf(0.0, _safe_float(raw_out.get("diesel", 0.0), 0.0)),
			"petrol": maxf(0.0, _safe_float(raw_out.get("petrol", 0.0), 0.0)),
			"crates": maxf(0.0, _safe_float(raw_out.get("crates", 0.0), 0.0)),
		}

		var elev: float = clampf(_safe_float(raw.get("elevation", 0.5), 0.5), 0.0, 1.0)
		var is_w: bool = _safe_bool(raw.get("is_water", false), false)
		var default_wp: Vector2 = HexMath.to_world_2d(coord, hex_radius_m)
		var wp: Vector2 = _parse_vec2(raw.get("world_pos", null), default_wp)

		regions[coord] = {
			"coord": coord,
			"id": _safe_str(raw.get("id", key), key),
			"name": _safe_str(raw.get("name", "Sector %d" % (i + 1)), "Sector %d" % (i + 1)),
			"world_pos": wp,
			"elevation": elev,
			"elevation_m": _safe_float(raw.get("elevation_m", _elevation_to_meters(elev, is_w)), _elevation_to_meters(elev, is_w)),
			"moisture": clampf(_safe_float(raw.get("moisture", 0.5), 0.5), 0.0, 1.0),
			"temperature": clampf(_safe_float(raw.get("temperature", 0.5), 0.5), 0.0, 1.0),
			"terrain": _safe_str(raw.get("terrain", "ocean" if is_w else "plains"), "ocean" if is_w else "plains"),
			"is_water": is_w,
			"is_coastal": _safe_bool(raw.get("is_coastal", false), false),
			"biome": _safe_str(raw.get("biome", "temperate"), "temperate"),
			"owner": _safe_str(raw.get("owner", "neutral"), "neutral"),
			"is_capital": _safe_bool(raw.get("is_capital", false), false),
			"capital_of": _safe_str(raw.get("capital_of", ""), ""),
			"is_victory_town": _safe_bool(raw.get("is_victory_town", false), false),
			"is_relic_base": _safe_bool(raw.get("is_relic_base", false), false),
			"is_contested": _safe_bool(raw.get("is_contested", false), false),
			"is_frontline": _safe_bool(raw.get("is_frontline", false), false),
			"is_supplied": _safe_bool(raw.get("is_supplied", false), false),
			"is_encircled": _safe_bool(raw.get("is_encircled", false), false),
			"supply_hops": _safe_int(raw.get("supply_hops", -1), -1),
			"encircled_sec": maxf(0.0, _safe_float(raw.get("encircled_sec", 0.0), 0.0)),
			"garrison_strength": clampf(_safe_float(raw.get("garrison_strength", 60.0 if not is_w else 0.0), 60.0 if not is_w else 0.0), 0.0, 100.0),
			"garrison_supplies": clampf(_safe_float(raw.get("garrison_supplies", 80.0 if not is_w else 0.0), 80.0 if not is_w else 0.0), 0.0, 100.0),
			"gate_mask": _safe_int(raw.get("gate_mask", 0), 0) & 0x3f,
			"rail_mask": _safe_int(raw.get("rail_mask", 0), 0) & 0x3f,
			"river_mask": _safe_int(raw.get("river_mask", 0), 0) & 0x3f,
			"river_flow_out_dir": _safe_int(raw.get("river_flow_out_dir", -1), -1),
			"resource_fields": fields,
			"industry": ind,
			"industry_output": ind_out,
			"watchtower_coverage": clampf(_safe_float(raw.get("watchtower_coverage", 0.0), 0.0), 0.0, 1.0),
			"tier": clampi(_safe_int(raw.get("tier", 3), 3), 1, 3),
			"voxel_seed": _safe_int(raw.get("voxel_seed", _derive_seed(10000 + i)), _derive_seed(10000 + i)),
		}

	var p_west: Dictionary = _try_parse_vec2i(data.get("west_capital", null))
	west_capital = p_west["coord"] if bool(p_west["ok"]) and regions.has(p_west["coord"]) else _fallback_land_coord(-1)

	var p_east: Dictionary = _try_parse_vec2i(data.get("east_capital", null))
	east_capital = p_east["coord"] if bool(p_east["ok"]) and regions.has(p_east["coord"]) else _fallback_land_coord(1)

	var p_active: Dictionary = _try_parse_vec2i(data.get("active_hex", null))
	if bool(p_active["ok"]) and regions.has(p_active["coord"]) and not bool(regions[p_active["coord"]]["is_water"]):
		active_hex = p_active["coord"]
	else:
		active_hex = _fallback_land_coord(0)
		needs_recompute = true

	victory_towns.clear()
	for vt in _as_array(data.get("victory_towns", [])):
		var pv: Dictionary = _try_parse_vec2i(vt)
		if bool(pv["ok"]) and regions.has(pv["coord"]) and not victory_towns.has(pv["coord"]):
			victory_towns.append(pv["coord"])

	relic_bases.clear()
	for rb in _as_array(data.get("relic_bases", [])):
		var pr: Dictionary = _try_parse_vec2i(rb)
		if bool(pr["ok"]) and regions.has(pr["coord"]) and not relic_bases.has(pr["coord"]):
			relic_bases.append(pr["coord"])

	var raw_mp: Dictionary = _as_dict(data.get("manpower", {}))
	var def_mp: float = float(config.get("starting_manpower", DEFAULT_STARTING_MANPOWER))
	manpower = {
		west_faction: maxf(0.0, _safe_float(raw_mp.get(west_faction, def_mp), def_mp)),
		east_faction: maxf(0.0, _safe_float(raw_mp.get(east_faction, def_mp), def_mp)),
	}

	var raw_mor: Dictionary = _as_dict(data.get("morale", {}))
	morale = {
		west_faction: clampf(_safe_float(raw_mor.get(west_faction, 1.0), 1.0), 0.0, 1.0),
		east_faction: clampf(_safe_float(raw_mor.get(east_faction, 1.0), 1.0), 0.0, 1.0),
	}

	intel_west = _deserialize_intel_map(data.get("intel_west", {}))
	intel_east = _deserialize_intel_map(data.get("intel_east", {}))

	_pending_intel.clear()
	for pitem_val in _as_array(data.get("pending_intel", [])):
		if not (pitem_val is Dictionary):
			continue
		var pitem: Dictionary = pitem_val
		var pc_res: Dictionary = _try_parse_vec2i(pitem.get("coord", null))
		if not bool(pc_res["ok"]) or not regions.has(pc_res["coord"]):
			continue
		var pc: Vector2i = pc_res["coord"]
		var rep_dict: Dictionary = _as_dict(pitem.get("report", {}))
		if rep_dict.is_empty():
			continue
		_pending_intel.append({
			"faction": _safe_str(pitem.get("faction", west_faction), west_faction),
			"coord": pc,
			"delay_remaining": maxf(0.0, _safe_float(pitem.get("delay_remaining", 0.0), 0.0)),
			"report": _deserialize_intel_record(pc, rep_dict),
		})

	if needs_recompute:
		recompute_frontlines()


# ------------------------------------------------------------------ private helpers

func _fallback_land_coord(x_pref: int) -> Vector2i:
	var best: Vector2i = Vector2i.ZERO
	var found: bool = false
	var best_score: float = INF
	for coord in ordered_coords:
		if bool(regions[coord]["is_water"]):
			continue
		var wp: Vector2 = regions[coord]["world_pos"]
		var score: float = wp.length() if x_pref == 0 else (wp.x * float(-x_pref) + absf(wp.y) * 0.25)
		if not found or score < best_score:
			found = true
			best_score = score
			best = coord
	return best if found else Vector2i.ZERO


func _shuffle_coords(arr: Array[Vector2i], rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Vector2i = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _pick_spaced(pool: Array[Vector2i], existing: Array[Vector2i], min_gap: int) -> Vector2i:
	for c in pool:
		if existing.has(c):
			continue
		var ok: bool = true
		for e in existing:
			if HexMath.distance(c, e) < min_gap:
				ok = false
				break
		if ok:
			return c
	return Vector2i(999999, 999999)


func _serialize_intel_map(imap: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for coord in imap.keys():
		var c: Vector2i = coord
		out[HexMath.coord_key(c)] = _serialize_intel_record(imap[coord] as Dictionary)
	return out


func _serialize_intel_record(rec: Dictionary) -> Dictionary:
	var c: Vector2i = rec.get("coord", Vector2i.ZERO)
	return {
		"coord": [c.x, c.y],
		"spotted": bool(rec.get("spotted", true)),
		"owner": String(rec.get("owner", "unknown")),
		"force_estimate": float(rec.get("force_estimate", -1.0)),
		"watchtower_coverage": float(rec.get("watchtower_coverage", 0.0)),
		"is_contested": bool(rec.get("is_contested", false)),
		"is_encircled": bool(rec.get("is_encircled", false)),
		"reported_at_sec": float(rec.get("reported_at_sec", -1.0)),
		"received_at_sec": float(rec.get("received_at_sec", -1.0)),
		"source": String(rec.get("source", "recon")),
	}


func _deserialize_intel_map(raw_val: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (raw_val is Dictionary):
		return out
	var raw_map: Dictionary = raw_val
	for key in raw_map.keys():
		var parsed: Dictionary = HexMath.try_parse_coord_key(String(key))
		if not bool(parsed["ok"]):
			continue
		var coord: Vector2i = parsed["coord"]
		if not regions.has(coord):
			continue
		var rec_val: Variant = raw_map[key]
		if not (rec_val is Dictionary):
			continue
		out[coord] = _deserialize_intel_record(coord, rec_val as Dictionary)
	return out


func _deserialize_intel_record(coord: Vector2i, raw: Dictionary) -> Dictionary:
	return {
		"coord": coord,
		"spotted": _safe_bool(raw.get("spotted", true), true),
		"owner": _safe_str(raw.get("owner", "unknown"), "unknown"),
		"force_estimate": _safe_float(raw.get("force_estimate", -1.0), -1.0),
		"watchtower_coverage": clampf(_safe_float(raw.get("watchtower_coverage", 0.0), 0.0), 0.0, 1.0),
		"is_contested": _safe_bool(raw.get("is_contested", false), false),
		"is_encircled": _safe_bool(raw.get("is_encircled", false), false),
		"reported_at_sec": _safe_float(raw.get("reported_at_sec", -1.0), -1.0),
		"received_at_sec": _safe_float(raw.get("received_at_sec", -1.0), -1.0),
		"source": _safe_str(raw.get("source", "recon"), "recon"),
	}


static func _as_dict(v: Variant) -> Dictionary:
	return v if v is Dictionary else {}


static func _as_array(v: Variant) -> Array:
	return v if v is Array else []


static func _is_numeric(v: Variant) -> bool:
	return v is int or v is float


static func _safe_int(v: Variant, fallback: int) -> int:
	if v is int:
		return int(v)
	if v is float:
		return int(v)
	if v is String and (v as String).strip_edges().is_valid_int():
		return (v as String).strip_edges().to_int()
	return fallback


static func _safe_float(v: Variant, fallback: float) -> float:
	if v is float or v is int:
		return float(v)
	if v is String and (v as String).strip_edges().is_valid_float():
		return (v as String).strip_edges().to_float()
	return fallback


static func _safe_bool(v: Variant, fallback: bool) -> bool:
	if v is bool:
		return bool(v)
	if v is int:
		return int(v) != 0
	return fallback


static func _safe_str(v: Variant, fallback: String) -> String:
	if v is String:
		return String(v)
	return fallback


static func _try_parse_vec2i(raw: Variant) -> Dictionary:
	if raw is Vector2i:
		return {"ok": true, "coord": raw}
	if raw is Array:
		var arr: Array = raw
		if arr.size() >= 2 and _is_numeric(arr[0]) and _is_numeric(arr[1]):
			return {"ok": true, "coord": Vector2i(int(arr[0]), int(arr[1]))}
		return {"ok": false, "coord": Vector2i.ZERO}
	if raw is String:
		return HexMath.try_parse_coord_key(String(raw))
	return {"ok": false, "coord": Vector2i.ZERO}


static func _parse_vec2(raw: Variant, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	if raw is Vector2:
		return raw
	if raw is Array:
		var arr: Array = raw
		if arr.size() >= 2 and _is_numeric(arr[0]) and _is_numeric(arr[1]):
			return Vector2(float(arr[0]), float(arr[1]))
	return fallback
