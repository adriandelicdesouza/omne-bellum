class_name BaseCatalog
extends RefCounted
## Authoritative catalog of modular Foxhole-style buildable structures for Omne Bellum (A5, D21).
## Pure data + static query helpers strictly inside scripts/core/.
## All dimensions are in meters (m), power in megawatts (MW), armor penetration in mm RHA,
## upkeep in Garrison Supplies per hour, and curing durations in simulation seconds.

const CATEGORY_COMMAND: String = "command"
const CATEGORY_BUNKER: String = "bunker"
const CATEGORY_DEFENSE: String = "defense"
const CATEGORY_INDUSTRY: String = "industry"
const CATEGORY_MILITARY: String = "military"

const CATEGORIES: Array[String] = [
	CATEGORY_COMMAND,
	CATEGORY_BUNKER,
	CATEGORY_DEFENSE,
	CATEGORY_INDUSTRY,
	CATEGORY_MILITARY,
]

const VALID_VOXEL_CARVES: Array[String] = [
	"none",
	"pad",
	"trench",
	"bunker_room",
	"pit",
]

# assumption: work multipliers for upgrading a standing structure to T2/T3 relative to T1 work_required
const WORK_MULT_T2: float = 1.25
const WORK_MULT_T3: float = 1.60

# assumption: default T3 reinforced concrete curing duration in simulation seconds (30 min)
const DEFAULT_CONCRETE_CURE_SEC: float = 1800.0

# assumption: repair cost ratio of a full-HP rebuild, always payable in bmats for structural masonry/concrete
const REPAIR_COST_RATIO: float = 0.50
const CONCRETE_TO_BMAT_REPAIR_RATIO: float = 4.0
const RMAT_TO_BMAT_REPAIR_RATIO: float = 3.0

static var _defs: Dictionary = {}
static var _order: Array[String] = []


static func _ensure_loaded() -> void:
	if not _defs.is_empty():
		return
	_register_all()


static func _reg(def: Dictionary) -> void:
	var id: String = String(def["id"])
	_defs[id] = def
	_order.append(id)


static func _make(
	id: String,
	display_name: String,
	category: String,
	footprint_m: Vector2,
	height_m: float,
	max_tier: int,
	build_cost_t1: Dictionary,
	upgrade_cost_t2: Dictionary,
	upgrade_cost_t3: Dictionary,
	work_required: float,
	hp_by_tier: Array,
	power_draw_mw: float,
	power_gen_mw: float,
	garrison_range_m: float,
	garrison_fire_dps: float,
	garrison_at_pen_mm: float,
	intel_radius_m: float,
	gsup_per_hour: float,
	integrity_mult: float,
	voxel_carve: String,
	provides_stockpile: bool,
	stockpile_cap: int,
	provides_armory: bool,
	provides_spawn: bool,
	bed_capacity: int,
	is_bunker_module: bool = false,
	provides_garrison_ai: bool = false,
	is_linear: bool = false,
	requires_power: bool = false,
	concrete_cure_sec: float = DEFAULT_CONCRETE_CURE_SEC
) -> Dictionary:
	var typed_hp: Array[float] = []
	for h in hp_by_tier:
		typed_hp.append(float(h))
	return {
		"id": id,
		"name": display_name,
		"category": category,
		"footprint_m": footprint_m,
		"height_m": height_m,
		"max_tier": max_tier,
		"build_cost_t1": build_cost_t1,
		"upgrade_cost_t2": upgrade_cost_t2,
		"upgrade_cost_t3": upgrade_cost_t3,
		"work_required": work_required,
		"hp_by_tier": typed_hp,
		"power_draw_mw": power_draw_mw,
		"power_gen_mw": power_gen_mw,
		"garrison_range_m": garrison_range_m,
		"garrison_fire_dps": garrison_fire_dps,
		"garrison_at_pen_mm": garrison_at_pen_mm,
		"intel_radius_m": intel_radius_m,
		"gsup_per_hour": gsup_per_hour,
		"integrity_mult": integrity_mult,
		"voxel_carve": voxel_carve,
		"provides_stockpile": provides_stockpile,
		"stockpile_cap": stockpile_cap,
		"provides_armory": provides_armory,
		"provides_spawn": provides_spawn,
		"bed_capacity": bed_capacity,
		"is_bunker_module": is_bunker_module,
		"provides_garrison_ai": provides_garrison_ai,
		"is_linear": is_linear,
		"requires_power": requires_power,
		"concrete_cure_sec": concrete_cure_sec,
	}


static func _register_all() -> void:
	# assumption: Foxhole-inspired tuning across all 38 structures (material costs, HP tiers,
	# garrison AI radii 60-80 m, weapon engagement ranges, MW draw/gen, gsup/hr, integrity multipliers).

	# ------------------------------------------------------------------ Command & Spawn (6)
	_reg(_make(
		"town_hall", "Town Hall", CATEGORY_COMMAND,
		Vector2(16.0, 14.0), 9.5, 3,
		{"bmats": 300}, {"bmats": 400}, {"concrete": 180},
		300.0, [4500.0, 7500.0, 14000.0],
		0.0, 0.0,
		80.0, 0.0, 0.0, 80.0,
		4.0, 1.0, "pad",
		true, 500, true, true, 40,
		false, true, false, false
	))
	_reg(_make(
		"relic_base", "Relic Base", CATEGORY_COMMAND,
		Vector2(14.0, 12.0), 8.0, 3,
		{"bmats": 250}, {"bmats": 320}, {"concrete": 140},
		250.0, [4000.0, 6800.0, 12500.0],
		0.0, 0.0,
		80.0, 0.0, 0.0, 75.0,
		3.5, 1.0, "pad",
		true, 400, true, true, 32,
		false, true, false, false
	))
	_reg(_make(
		"fob", "Forward Operating Base", CATEGORY_COMMAND,
		Vector2(10.0, 8.0), 4.5, 2,
		{"bmats": 200}, {"bmats": 250}, {},
		200.0, [2400.0, 4200.0],
		0.0, 0.0,
		60.0, 0.0, 0.0, 55.0,
		2.5, 1.0, "pad",
		true, 250, true, true, 20,
		false, true, false, false
	))
	_reg(_make(
		"bunker_core", "Bunker Base Core", CATEGORY_COMMAND,
		Vector2(5.0, 5.0), 3.2, 3,
		{"bmats": 300}, {"bmats": 225}, {"concrete": 90},
		240.0, [2500.0, 4500.0, 9500.0],
		1.0, 0.0,
		60.0, 0.0, 0.0, 50.0,
		3.0, 0.94, "bunker_room",
		true, 300, true, true, 24,
		true, true, false, false
	))
	_reg(_make(
		"command_post", "Command Post", CATEGORY_COMMAND,
		Vector2(9.0, 7.0), 4.0, 2,
		{"bmats": 150}, {"bmats": 180}, {},
		150.0, [1600.0, 2800.0],
		1.0, 0.0,
		0.0, 0.0, 0.0, 60.0,
		1.5, 1.0, "pad",
		true, 80, false, false, 8,
		false, false, false, false
	))
	_reg(_make(
		"radio_tower", "Radio Relay Tower", CATEGORY_COMMAND,
		Vector2(4.0, 4.0), 16.0, 2,
		{"bmats": 120, "rmats": 10}, {"bmats": 100, "rmats": 15}, {},
		120.0, [900.0, 1600.0],
		2.0, 0.0,
		0.0, 0.0, 0.0, 180.0,
		1.5, 1.0, "pad",
		false, 0, false, false, 0,
		false, false, false, true
	))

	# ------------------------------------------------------------------ Trench & Bunker Network (12)
	_reg(_make(
		"trench", "Trench", CATEGORY_BUNKER,
		Vector2(2.6, 8.0), 1.6, 3,
		{"shovel_work": 100}, {"bmats": 50}, {"concrete": 20},
		100.0, [900.0, 1800.0, 4200.0],
		0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		0.5, 0.98, "trench",
		false, 0, false, false, 0,
		true, false, true, false
	))
	_reg(_make(
		"trench_connector", "Trench Connector", CATEGORY_BUNKER,
		Vector2(2.4, 6.0), 1.6, 3,
		{"shovel_work": 80}, {"bmats": 40}, {"concrete": 15},
		80.0, [800.0, 1600.0, 3800.0],
		0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		0.5, 0.99, "trench",
		false, 0, false, false, 0,
		true, false, true, false
	))
	_reg(_make(
		"bunker_square", "Bunker Square", CATEGORY_BUNKER,
		Vector2(5.0, 5.0), 3.0, 3,
		{"shovel_work": 120}, {"bmats": 75}, {"concrete": 30},
		120.0, [1400.0, 2800.0, 6200.0],
		0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		1.0, 0.97, "bunker_room",
		false, 0, false, false, 0,
		true, false, false, false
	))
	_reg(_make(
		"bunker_corner", "Bunker Corner", CATEGORY_BUNKER,
		Vector2(5.0, 5.0), 3.0, 3,
		{"shovel_work": 110}, {"bmats": 65}, {"concrete": 25},
		110.0, [1300.0, 2600.0, 5800.0],
		0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		1.0, 0.96, "bunker_room",
		false, 0, false, false, 0,
		true, false, false, false
	))
	_reg(_make(
		"bunker_ramp", "Bunker Ramp", CATEGORY_BUNKER,
		Vector2(5.0, 5.0), 2.4, 3,
		{"shovel_work": 100}, {"bmats": 60}, {"concrete": 25},
		100.0, [1200.0, 2400.0, 5400.0],
		0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		0.8, 0.96, "bunker_room",
		false, 0, false, false, 0,
		true, false, false, false
	))
	_reg(_make(
		"rifle_garrison", "Rifle Garrison", CATEGORY_BUNKER,
		Vector2(5.0, 5.0), 3.4, 3,
		{"bmats": 100}, {"bmats": 125}, {"concrete": 45},
		130.0, [1600.0, 3200.0, 7200.0],
		1.5, 0.0,
		38.0, 32.0, 8.0, 0.0,
		1.5, 0.86, "bunker_room",
		false, 0, false, false, 0,
		true, false, false, false
	))
	_reg(_make(
		"mg_garrison", "Machine Gun Garrison", CATEGORY_BUNKER,
		Vector2(5.0, 5.0), 3.4, 3,
		{"bmats": 125}, {"bmats": 150}, {"concrete": 55},
		150.0, [1700.0, 3400.0, 7600.0],
		2.0, 0.0,
		44.0, 58.0, 14.0, 0.0,
		2.0, 0.84, "bunker_room",
		false, 0, false, false, 0,
		true, false, false, false
	))
	_reg(_make(
		"at_garrison", "Anti-Tank Garrison", CATEGORY_BUNKER,
		Vector2(5.0, 5.0), 3.6, 3,
		{"bmats": 160}, {"bmats": 200}, {"concrete": 75},
		180.0, [1800.0, 3600.0, 8200.0],
		2.5, 0.0,
		42.0, 75.0, 115.0, 0.0,
		2.5, 0.82, "bunker_room",
		false, 0, false, false, 0,
		true, false, false, false
	))
	_reg(_make(
		"howitzer_garrison", "Howitzer Garrison", CATEGORY_BUNKER,
		Vector2(5.0, 5.0), 4.0, 3,
		{"bmats": 220, "rmats": 15}, {"bmats": 260, "rmats": 20}, {"concrete": 110},
		220.0, [2000.0, 4000.0, 9000.0],
		3.0, 0.0,
		250.0, 120.0, 65.0, 0.0,
		3.5, 0.78, "bunker_room",
		false, 0, false, false, 0,
		true, false, false, true
	))
	_reg(_make(
		"engine_room", "Engine Room", CATEGORY_BUNKER,
		Vector2(5.0, 5.0), 3.2, 3,
		{"bmats": 125}, {"bmats": 150}, {"concrete": 50},
		140.0, [1500.0, 3000.0, 6500.0],
		0.0, 10.0,
		0.0, 0.0, 0.0, 0.0,
		1.5, 0.88, "bunker_room",
		false, 0, false, false, 0,
		true, false, false, false
	))
	_reg(_make(
		"observation_bunker", "Observation Bunker", CATEGORY_BUNKER,
		Vector2(5.0, 5.0), 5.0, 3,
		{"bmats": 150}, {"bmats": 180}, {"concrete": 65},
		160.0, [1500.0, 3000.0, 6800.0],
		3.0, 0.0,
		0.0, 0.0, 0.0, 200.0,
		2.0, 0.85, "bunker_room",
		false, 0, false, false, 0,
		true, false, false, true
	))
	_reg(_make(
		"ammo_room", "Ammo Room", CATEGORY_BUNKER,
		Vector2(5.0, 5.0), 3.0, 3,
		{"bmats": 120}, {"bmats": 140}, {"concrete": 45},
		130.0, [1400.0, 2800.0, 6200.0],
		0.5, 0.0,
		0.0, 0.0, 0.0, 0.0,
		1.0, 0.90, "bunker_room",
		true, 150, false, false, 0,
		true, false, false, false
	))

	# ------------------------------------------------------------------ Defenses & Fieldworks (9)
	_reg(_make(
		"rifle_pillbox", "Rifle Pillbox", CATEGORY_DEFENSE,
		Vector2(3.2, 3.2), 2.4, 1,
		{"bmats": 60}, {}, {},
		60.0, [750.0],
		0.0, 0.0,
		30.0, 22.0, 6.0, 0.0,
		1.0, 1.0, "pad",
		false, 0, false, false, 0,
		false, false, false, false
	))
	_reg(_make(
		"mg_pillbox", "Machine Gun Pillbox", CATEGORY_DEFENSE,
		Vector2(3.6, 3.6), 2.5, 1,
		{"bmats": 85}, {}, {},
		85.0, [1050.0],
		0.0, 0.0,
		36.0, 42.0, 12.0, 0.0,
		1.2, 1.0, "pad",
		false, 0, false, false, 0,
		false, false, false, false
	))
	_reg(_make(
		"at_pillbox", "Anti-Tank Pillbox", CATEGORY_DEFENSE,
		Vector2(4.0, 4.0), 2.8, 1,
		{"bmats": 115}, {}, {},
		115.0, [1400.0],
		0.0, 0.0,
		34.0, 60.0, 95.0, 0.0,
		1.5, 1.0, "pad",
		false, 0, false, false, 0,
		false, false, false, false
	))
	_reg(_make(
		"watchtower", "Watchtower", CATEGORY_DEFENSE,
		Vector2(3.0, 3.0), 8.5, 1,
		{"bmats": 60}, {}, {},
		60.0, [550.0],
		0.0, 0.0,
		0.0, 0.0, 0.0, 80.0,
		0.6, 1.0, "none",
		false, 0, false, false, 0,
		false, false, false, false
	))
	_reg(_make(
		"sandbag_wall", "Sandbag Wall", CATEGORY_DEFENSE,
		Vector2(1.2, 6.0), 1.3, 1,
		{"bmats": 25}, {}, {},
		35.0, [600.0],
		0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		0.3, 1.0, "none",
		false, 0, false, false, 0,
		false, false, true, false
	))
	_reg(_make(
		"barbed_wire", "Barbed Wire", CATEGORY_DEFENSE,
		Vector2(1.4, 8.0), 1.1, 1,
		{"bmats": 20}, {}, {},
		30.0, [400.0],
		0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		0.25, 1.0, "none",
		false, 0, false, false, 0,
		false, false, true, false
	))
	_reg(_make(
		"tank_traps", "Dragon's Teeth", CATEGORY_DEFENSE,
		Vector2(1.8, 6.0), 1.4, 1,
		{"bmats": 45}, {}, {},
		55.0, [2200.0],
		0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		0.3, 1.0, "none",
		false, 0, false, false, 0,
		false, false, true, false
	))
	_reg(_make(
		"concrete_gate", "Concrete Wall & Gate", CATEGORY_DEFENSE,
		Vector2(2.2, 8.0), 3.6, 1,
		{"concrete": 35}, {}, {},
		90.0, [5500.0],
		0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		0.8, 1.0, "pad",
		false, 0, false, false, 0,
		false, false, false, false
	))
	_reg(_make(
		"minefield", "Minefield", CATEGORY_DEFENSE,
		Vector2(6.0, 6.0), 0.2, 1,
		{"bmats": 40, "emats": 20}, {}, {},
		45.0, [300.0],
		0.0, 0.0,
		0.0, 0.0, 140.0, 0.0,
		0.4, 1.0, "none",
		false, 0, false, false, 0,
		false, false, false, false
	))

	# ------------------------------------------------------------------ Logistics & Industry (7)
	_reg(_make(
		"resource_mine", "Resource Mine", CATEGORY_INDUSTRY,
		Vector2(10.0, 10.0), 6.5, 2,
		{"bmats": 180}, {"bmats": 150, "rmats": 20}, {},
		180.0, [2200.0, 3800.0],
		3.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		1.5, 1.0, "pad",
		true, 200, false, false, 0,
		false, false, false, true
	))
	_reg(_make(
		"refinery", "Refinery", CATEGORY_INDUSTRY,
		Vector2(16.0, 12.0), 8.5, 2,
		{"bmats": 350, "rmats": 30}, {"bmats": 300, "rmats": 45}, {},
		320.0, [3600.0, 6000.0],
		5.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		2.5, 1.0, "pad",
		true, 600, false, false, 0,
		false, false, false, true
	))
	_reg(_make(
		"factory", "Factory", CATEGORY_INDUSTRY,
		Vector2(16.0, 14.0), 8.0, 2,
		{"bmats": 400, "rmats": 40}, {"bmats": 350, "rmats": 60}, {},
		360.0, [3800.0, 6500.0],
		6.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		3.0, 1.0, "pad",
		true, 450, false, false, 0,
		false, false, false, true
	))
	_reg(_make(
		"storage_depot", "Storage Depot", CATEGORY_INDUSTRY,
		Vector2(14.0, 10.0), 6.0, 2,
		{"bmats": 240}, {"bmats": 280}, {},
		220.0, [2800.0, 4800.0],
		1.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		2.0, 1.0, "pad",
		true, 1000, false, false, 0,
		false, false, false, false
	))
	_reg(_make(
		"vehicle_garage", "Vehicle Garage", CATEGORY_INDUSTRY,
		Vector2(14.0, 12.0), 6.5, 2,
		{"bmats": 260, "rmats": 25}, {"bmats": 240, "rmats": 40}, {},
		240.0, [2600.0, 4400.0],
		4.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		2.0, 1.0, "pad",
		true, 200, false, false, 0,
		false, false, false, true
	))
	_reg(_make(
		"fuel_silo", "Fuel Silo", CATEGORY_INDUSTRY,
		Vector2(6.0, 6.0), 6.0, 1,
		{"bmats": 140}, {}, {},
		120.0, [1500.0],
		0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		0.8, 1.0, "pad",
		true, 300, false, false, 0,
		false, false, false, false
	))
	_reg(_make(
		"power_generator", "Power Generator", CATEGORY_INDUSTRY,
		Vector2(6.0, 5.0), 3.5, 2,
		{"bmats": 150, "rmats": 10}, {"bmats": 140, "rmats": 20}, {},
		130.0, [1400.0, 2400.0],
		0.0, 15.0,
		0.0, 0.0, 0.0, 0.0,
		1.2, 1.0, "pad",
		false, 0, false, false, 0,
		false, false, false, false
	))

	# ------------------------------------------------------------------ Military Support (4)
	_reg(_make(
		"barracks", "Barracks", CATEGORY_MILITARY,
		Vector2(14.0, 8.0), 4.5, 2,
		{"bmats": 180}, {"bmats": 200}, {},
		180.0, [2000.0, 3400.0],
		0.5, 0.0,
		0.0, 0.0, 0.0, 0.0,
		1.5, 1.0, "pad",
		false, 0, false, true, 24,
		false, false, false, false
	))
	_reg(_make(
		"armory", "Armory", CATEGORY_MILITARY,
		Vector2(10.0, 8.0), 4.2, 2,
		{"bmats": 200}, {"bmats": 220}, {},
		190.0, [2400.0, 4200.0],
		1.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		1.5, 1.0, "pad",
		true, 350, true, false, 0,
		false, false, false, false
	))
	_reg(_make(
		"field_hospital", "Field Hospital", CATEGORY_MILITARY,
		Vector2(12.0, 8.0), 4.2, 2,
		{"bmats": 180}, {"bmats": 190}, {},
		170.0, [1800.0, 3200.0],
		1.5, 0.0,
		0.0, 0.0, 0.0, 0.0,
		1.5, 1.0, "pad",
		true, 100, false, false, 12,
		false, false, false, false
	))
	_reg(_make(
		"artillery_pit", "Artillery Emplacement", CATEGORY_MILITARY,
		Vector2(8.0, 8.0), 1.8, 3,
		{"shovel_work": 140}, {"bmats": 100}, {"concrete": 45},
		140.0, [1600.0, 3200.0, 7000.0],
		0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		1.0, 0.94, "pit",
		true, 60, false, false, 0,
		false, false, false, false
	))
	_register_dug()


## What a crew digs with spades alone. These are kept out of the lists of modular pieces above.
static func _register_dug() -> void:
	# assumption: every size, cost and strength here is a first tuning value, not a sourced one
	_defs["sap"] = _make(
		"sap", "Sap", CATEGORY_BUNKER,
		Vector2(1.8, 8.0), 1.2, 1,
		{"shovel_work": 60}, {}, {},
		60.0, [600.0],
		0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		0.0, 1.0, "trench",
		false, 0, false, false, 0,
		true, false, true, false
	)
	_defs["rifle_pit"] = _make(
		"rifle_pit", "Rifle Pit", CATEGORY_DEFENSE,
		Vector2(2.6, 2.6), 1.2, 1,
		{"shovel_work": 35}, {}, {},
		35.0, [400.0],
		0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		0.0, 1.0, "pit",
		false, 0, false, false, 0,
		false, false, false, false
	)
	_defs["dugout"] = _make(
		"dugout", "Dugout", CATEGORY_BUNKER,
		Vector2(4.0, 4.0), 1.4, 1,
		{"bmats": 40}, {}, {},
		120.0, [1500.0],
		0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		0.5, 1.0, "bunker_room",
		false, 0, false, false, 0,
		true, false, false, false
	)


# ------------------------------------------------------------------ public helpers

## The definition itself, for reading only. Checking many places a frame cannot afford a copy of each.
static func peek(id: String) -> Dictionary:
	_ensure_loaded()
	return _defs.get(id, {})


## Whether something is a trench of any kind.
static func is_dug_line(id: String) -> bool:
	return peek(id).get("voxel_carve", "") == "trench"

## Returns a deep copy of the structure definition dictionary, or {} if unknown.
static func get_def(id: String) -> Dictionary:
	_ensure_loaded()
	if not _defs.has(id):
		return {}
	return (_defs[id] as Dictionary).duplicate(true)


## Returns true if the catalog defines a structure with `id`.
static func has_def(id: String) -> bool:
	_ensure_loaded()
	return _defs.has(id)


## Returns all structure definitions belonging to `cat` in deterministic catalog order.
static func by_category(cat: String) -> Array[Dictionary]:
	_ensure_loaded()
	var out: Array[Dictionary] = []
	for id in _order:
		var d: Dictionary = _defs[id]
		if String(d["category"]) == cat:
			out.append(d.duplicate(true))
	return out


## Returns all structure IDs belonging to `cat` in deterministic catalog order.
static func ids_by_category(cat: String) -> Array[String]:
	_ensure_loaded()
	var out: Array[String] = []
	for id in _order:
		var d: Dictionary = _defs[id]
		if String(d["category"]) == cat:
			out.append(id)
	return out


## Returns all registered structure IDs in deterministic catalog order.
static func all_ids() -> Array[String]:
	_ensure_loaded()
	var out: Array[String] = []
	out.assign(_order)
	return out


## Returns the 5 valid structure category keys.
static func categories() -> Array[String]:
	var out: Array[String] = []
	out.assign(CATEGORIES)
	return out


## Returns the build/upgrade material cost dictionary for `next_tier` (1..3), or {} if unsupported.
static func upgrade_cost(id: String, next_tier: int) -> Dictionary:
	_ensure_loaded()
	if not _defs.has(id):
		return {}
	var d: Dictionary = _defs[id]
	if next_tier < 1 or next_tier > int(d["max_tier"]):
		return {}
	match next_tier:
		1:
			return (d["build_cost_t1"] as Dictionary).duplicate(true)
		2:
			return (d["upgrade_cost_t2"] as Dictionary).duplicate(true)
		3:
			return (d["upgrade_cost_t3"] as Dictionary).duplicate(true)
	return {}


## Returns the full-HP repair material cost for a standing structure at `tier`.
## Pure shovel earthworks repair with labor alone; masonry and concrete repair with bmats.
static func repair_cost(id: String, tier: int) -> Dictionary:
	_ensure_loaded()
	if not _defs.has(id):
		return {}
	var stage_cost: Dictionary = upgrade_cost(id, clampi(tier, 1, int(_defs[id]["max_tier"])))
	var bmat_equiv: float = 0.0
	for mat_key in stage_cost:
		var k: String = String(mat_key)
		var qty: float = float(stage_cost[mat_key])
		if k == "shovel_work":
			continue
		elif k == "concrete":
			bmat_equiv += qty * CONCRETE_TO_BMAT_REPAIR_RATIO
		elif k == "rmats":
			bmat_equiv += qty * RMAT_TO_BMAT_REPAIR_RATIO
		else:
			bmat_equiv += qty
	if bmat_equiv <= 0.0:
		return {}
	return {"bmats": maxi(1, ceili(bmat_equiv * REPAIR_COST_RATIO))}


## Returns the hammer/shovel work points required to build or upgrade to `target_tier`.
static func work_for_tier(id: String, target_tier: int) -> float:
	_ensure_loaded()
	if not _defs.has(id):
		return 0.0
	var base_work: float = float(_defs[id]["work_required"])
	match target_tier:
		1:
			return base_work
		2:
			return base_work * WORK_MULT_T2
		3:
			return base_work * WORK_MULT_T3
	return base_work


## Returns the base maximum hit points of `id` at `tier` (before bunker network integrity scaling).
static func max_hp(id: String, tier: int) -> float:
	_ensure_loaded()
	if not _defs.has(id):
		return 0.0
	var arr: Array = _defs[id]["hp_by_tier"]
	if arr.is_empty():
		return 0.0
	var idx: int = clampi(tier - 1, 0, arr.size() - 1)
	return float(arr[idx])


static func is_bunker_module(id: String) -> bool:
	_ensure_loaded()
	return _defs.has(id) and bool(_defs[id]["is_bunker_module"])


static func is_linear(id: String) -> bool:
	_ensure_loaded()
	return _defs.has(id) and bool(_defs[id]["is_linear"])


static func provides_garrison_ai(id: String) -> bool:
	_ensure_loaded()
	return _defs.has(id) and bool(_defs[id]["provides_garrison_ai"])
