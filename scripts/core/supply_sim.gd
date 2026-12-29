class_name SupplySim
extends RefCounted
## Everything that moves crates inside the live sector (D11): the supply truck, convoys arriving from
## the rear, standing orders, fuel, and meals. Crates are finite and always somewhere real: in a depot,
## on a truck or in a squad's cache. SectorSim owns one of these and steps it.

const SHELL_DUMP: Vector2 = Vector2(34.0, 20.0) # beside the gun pit, reached from the yard
static var CONVOY_ENTRY_X: float: # where the road from the rear comes in
	get: return SectorLayout.MIN_X + 16.0
const TRUCK_RANGE_M: float = 14000.0 # assumption: one fuel crate holds what a 2.5 t truck burns in 14 km
const EMPTY_TANK_SPEED: float = 0.25 # assumption: crawling on scrounged petrol, so a truck is never stuck for good
const OFF_ROAD_SPEED: float = 0.5 # assumption: a loaded lorry over wet pasture, which is what a road saves
const MEAL_SEC: float = 1440.0 # six clock hours
const CRATE_MEALS: int = 24
const TRIP_WORTH_CRATES: int = 4 # no trip for less, unless something is below its minimum
# assumption: standing minimum and maximum at the forward dump. Shells are counted in crates at the gun.
const DEFAULT_POLICY: Dictionary = {
	"small_arms": Vector2i(15, 40), "heavy": Vector2i(2, 6), "shells": Vector2i(5, 12), "medical": Vector2i(3, 8),
	"construction": Vector2i(6, 16), "fuel": Vector2i(3, 8), "rations": Vector2i(4, 12)
}

var sim: Node
var enabled: bool = false
var policy: Dictionary = DEFAULT_POLICY.duplicate()
var _meal_accum: float = 0.0
var _next_convoy: int = 1

func _init(owner_sim: Node) -> void:
	sim = owner_sim

func capture() -> Dictionary:
	return {"enabled": enabled, "policy": policy.duplicate(), "meal_accum": _meal_accum, "next_convoy": _next_convoy}

func restore(d: Dictionary) -> void:
	enabled = d.get("enabled", false)
	policy = DEFAULT_POLICY.duplicate()
	policy.merge(d.get("policy", {}), true)
	_meal_accum = d.get("meal_accum", 0.0)
	_next_convoy = d.get("next_convoy", 1)

# ------------------------------------------------------------------ standing orders

func set_limits(kind: String, low: int, high: int) -> void:
	policy[kind] = Vector2i(clampi(low, 0, 80), clampi(maxi(low, high), 0, 80))
	sim.logistics_updated.emit()

## What the front holds of each kind, with shells counted at the gun pit.
func front_levels() -> Dictionary:
	var out := GameState.forward.duplicate()
	out["shells"] = GameState.artillery_shell_crates / Stores.SHELLS_PER_CRATE
	return out

## The standing order, held to what the gun pit has room for.
func limits_now() -> Dictionary:
	if not sim.base.active:
		return policy
	var out := policy.duplicate()
	var most: int = sim.base.shell_room() / Stores.SHELLS_PER_CRATE
	out["shells"] = Vector2i(mini((policy["shells"] as Vector2i).x, most), mini((policy["shells"] as Vector2i).y, most))
	return out

func trip_wanted() -> bool:
	var have := front_levels()
	var short := 0
	for kind in Stores.KINDS:
		var limits: Vector2i = limits_now()[kind]
		var can := mini(limits.y - int(have[kind]), int(GameState.backline[kind]))
		if can > 0 and int(have[kind]) < limits.x:
			return true
		short += maxi(0, can)
	return short >= TRIP_WORTH_CRATES

# ------------------------------------------------------------------ loading and unloading

func distance(place: Vector2, entity_id: String) -> float:
	var pos: Vector3 = sim.entities[entity_id]["pos"]
	return Vector2(pos.x, pos.z).distance_to(place)

func _count(truck: Dictionary) -> void:
	truck["cargo_crates"] = Stores.total(truck["cargo"])

## Loads at the rear depot, or unloads at the forward depot and the shell dump. `only` limits a load
## to one kind; otherwise the quartermaster fills the truck with what the front lacks most.
func transfer(entity_id: String, only: String = "") -> String:
	if not sim.entities.has(entity_id):
		return "No logistics truck found."
	var truck: Dictionary = sim.entities[entity_id]
	var cargo: Dictionary = truck["cargo"]
	var cap := int(truck["cargo_capacity"])
	var reach: float = sim.DEPOT_INTERACT_RADIUS_M
	if distance(SectorLayout.BACKLINE_DEPOT, entity_id) <= reach:
		_refuel(truck, GameState.backline)
		var space := cap - Stores.total(cargo)
		if space <= 0:
			return "Truck bed full (%d of %d crates)." % [Stores.total(cargo), cap]
		var load: Dictionary = {only: space} if not only.is_empty() else Stores.plan_load(_levels_with(cargo), limits_now(), GameState.backline, space)
		if load.is_empty(): # nothing is short, so take ammunition: it never goes to waste
			load = {"small_arms": space}
		var took: Dictionary = {}
		for kind in load:
			var n := Stores.move(GameState.backline, cargo, kind, int(load[kind]))
			if n > 0:
				took[kind] = n
		_count(truck)
		sim.logistics_updated.emit()
		if took.is_empty():
			return "The rear depot has none left." if not only.is_empty() else "The rear depot is empty."
		return "Loaded %s (%d of %d crates)." % [Stores.describe(took), int(truck["cargo_crates"]), cap]

	if distance(SHELL_DUMP, entity_id) <= reach and int(cargo.get("shells", 0)) > 0:
		var crates := int(cargo["shells"])
		cargo["shells"] = 0
		GameState.artillery_shell_crates += crates * Stores.SHELLS_PER_CRATE
		_count(truck)
		sim.logistics_updated.emit()
		return "Unloaded %d shells at the gun pit (%d there now)." % [crates * Stores.SHELLS_PER_CRATE, GameState.artillery_shell_crates]

	if distance(SectorLayout.FORWARD_DEPOT, entity_id) <= reach:
		_refuel(truck, GameState.forward)
		var dropped: Dictionary = {}
		for kind in cargo.keys():
			if kind != "shells" and int(cargo[kind]) > 0:
				dropped[kind] = Stores.move(cargo, GameState.forward, kind, int(cargo[kind]))
				if sim.theatre != null:
					sim.theatre.count("crates_forward", dropped[kind])
		_count(truck)
		if dropped.is_empty():
			return "Those shells belong at the gun pit." if int(cargo.get("shells", 0)) > 0 else "Truck bed empty. Load crates at the rear depot, west along the road."
		GameState.post_radio("Forward Depot", "Truck unloaded: %s." % Stores.describe(dropped), "LOGI", SectorLayout.grid_ref(SectorLayout.FORWARD_DEPOT))
		sim.logistics_updated.emit()
		return "Unloaded %s. Forward ammunition: %d crates." % [Stores.describe(dropped), GameState.forward_ammo_crates]

	return "Too far from the depots (rear %.0f m, forward %.0f m)." % [distance(SectorLayout.BACKLINE_DEPOT, entity_id), distance(SectorLayout.FORWARD_DEPOT, entity_id)]

func _levels_with(cargo: Dictionary) -> Dictionary:
	var out := front_levels()
	Stores.add(out, cargo)
	return out

func _refuel(truck: Dictionary, depot: Dictionary) -> void:
	if float(truck["fuel"]) < 0.6 and int(depot["fuel"]) > 0:
		depot["fuel"] = int(depot["fuel"]) - 1
		truck["fuel"] = 1.0

func burn_fuel(truck: Dictionary, metres: float) -> void:
	truck["fuel"] = maxf(0.0, float(truck["fuel"]) - absf(metres) / TRUCK_RANGE_M)

# ------------------------------------------------------------------ crates carried by hand

const CARRY_REACH_M: float = 9.0 # from the middle of a dump or a lorry
const CARRY_SPEED: float = 0.6 # assumption: a man with a 30 to 40 kg crate in his arms

## Where a man on foot can take a crate from: a depot or one of our lorries. {} when there is none.
func source_near(at: Vector2) -> Dictionary:
	if at.distance_to(SectorLayout.FORWARD_DEPOT) <= CARRY_REACH_M:
		return {"name": "Forward Depot", "stock": GameState.forward}
	if at.distance_to(SectorLayout.BACKLINE_DEPOT) <= CARRY_REACH_M:
		return {"name": "Rear depot", "stock": GameState.backline}
	for d in sim.base.dumps():
		if at.distance_to(d["pos"]) <= CARRY_REACH_M:
			return {"name": d["name"], "stock": d["stock"]}
	for ent in sim.entities.values():
		if ent["kind"] == "truck" and ent["faction"] == "friendly" and absf(float(ent["speed"])) < 0.5 and Vector2(ent["pos"].x, ent["pos"].z).distance_to(at) <= 5.0:
			return {"name": ent["display_name"], "stock": ent["cargo"], "truck": ent}
	return {}

func take_crate(ent: Dictionary, kind: String) -> String:
	var from := source_near(Vector2(ent["pos"].x, ent["pos"].z))
	if from.is_empty() or not String(ent.get("carrying", "")).is_empty():
		return "There is no dump or lorry in reach." if from.is_empty() else "You have your arms full."
	if int(from["stock"].get(kind, 0)) <= 0:
		return "There is none of that here."
	from["stock"][kind] = int(from["stock"][kind]) - 1
	if from.has("truck"):
		_count(from["truck"])
	ent["carrying"] = kind
	sim.logistics_updated.emit()
	return "One crate: %s." % Stores.LABELS[kind].to_lower()

## What setting the carried crate down here would do: {"text": prompt, "act": Callable}, or {}.
func drop_near(ent: Dictionary) -> Dictionary:
	var kind := String(ent.get("carrying", ""))
	if kind.is_empty():
		return {}
	var at := Vector2(ent["pos"].x, ent["pos"].z)
	if kind == "construction":
		for site in sim.base.sites():
			if BaseSim.wants(site) > 0 and Buildings.distance(site, at) < 4.0:
				return {"text": "Use it for the %s" % String(site["label"]).to_lower(), "act": func() -> void: sim.base.deliver(site)}
		for bp in sim.trenches.values():
			if int(bp["crates_owed"]) > 0 and at.distance_to(Geometry2D.get_closest_point_to_segment(at, bp["a"], bp["b"])) < 6.0:
				return {"text": "Use it for %s" % String(bp["label"]).to_lower(), "act": func() -> void: bp["crates_owed"] = int(bp["crates_owed"]) - 1}
	if kind == "shells" and at.distance_to(SectorLayout.GUN_PIT) < 12.0:
		return {"text": "Stack the shells at the gun", "act": func() -> void: GameState.artillery_shell_crates += Stores.SHELLS_PER_CRATE}
	for squad in sim.squads.values():
		if squad["faction"] == "friendly" and Formations.is_line(squad) and kind in ["small_arms", "heavy", "medical", "rations"] and sim.cache_position(squad["id"]).distance_to(at) < 5.0:
			return {"text": "Leave it with %s" % squad["name"], "act": _give_squad.bind(squad, kind)}
	var here := source_near(at)
	if not here.is_empty():
		if here.has("truck") and int(here["truck"]["cargo_crates"]) >= int(here["truck"]["cargo_capacity"]):
			return {}
		return {"text": "Put it %s" % ("on the lorry" if here.has("truck") else "with the stores"), "act": func() -> void:
			here["stock"][kind] = int(here["stock"].get(kind, 0)) + 1
			if here.has("truck"):
				_count(here["truck"])}
	return {}

func drop_crate(ent: Dictionary) -> String:
	var to := drop_near(ent)
	if to.is_empty():
		return "Nobody needs it here. Take it to a squad, a building site or a dump."
	(to["act"] as Callable).call()
	ent["carrying"] = ""
	if sim.theatre != null:
		sim.theatre.count("carried")
	sim.logistics_updated.emit()
	return "Done."

func _give_squad(squad: Dictionary, kind: String) -> void:
	match kind:
		"small_arms":
			squad["cache_rounds"] = int(squad["cache_rounds"]) + InfantrySim.CACHE_CRATE_ROUNDS
			squad["ammo_warned"] = false
		"heavy": squad["heavy_rounds"] = int(squad["heavy_rounds"]) + int(LauncherSim.spec(EraLoader.active_era)["rounds_per_crate"])
		"medical": squad["dressings"] = int(squad["dressings"]) + int(sim.DRESSINGS_PER_CRATE)
		"rations": squad["meals"] = int(squad["meals"]) + CRATE_MEALS
	for man in sim.get_squad_members(squad["id"]):
		sim.infantry.shift_morale(man, 0.01) # assumption: seeing someone bring stores up helps a little

## A man who falls, or whom the player leaves, lets go of his crate; the depot's men fetch it back.
func hand_back(ent: Dictionary) -> void:
	var kind := String(ent.get("carrying", ""))
	if not kind.is_empty():
		ent["carrying"] = ""
		GameState.forward[kind] = int(GameState.forward[kind]) + 1
		sim.logistics_updated.emit()

static func make_truck(id: String, label: String, at: Vector2, ground: float) -> Dictionary:
	return {
		"id": id, "display_name": label, "role": "Logistics Driver", "kind": "truck", "faction": "friendly",
		"pos": Vector3(at.x, ground, at.y), "yaw_rad": -PI * 0.5, "controller": "AI", "handoff_grace_sec": 0.0,
		"cargo": {}, "cargo_crates": 0, "cargo_capacity": 10, "fuel": 1.0, "speed": 0.0,
		"order": "PARKED", "order_target": Vector3(at.x, 0.0, at.y)
	}

# ------------------------------------------------------------------ driving

func tick(dt: float) -> void:
	for id in sim.entities.keys():
		var ent: Dictionary = sim.entities[id]
		if ent["kind"] != "truck" or ent["controller"] != "AI" or under_repair(ent, dt):
			continue
		if ent.has("draft"):
			_tick_draft(ent, dt)
		elif ent.has("convoy"):
			_tick_convoy(ent, dt)
		else:
			_tick_truck(ent, dt)
	_tick_meals(dt)

## A lorry that has driven over a bomb stands still until its crew has patched it up.
func under_repair(truck: Dictionary, dt: float) -> bool:
	if float(truck.get("stopped_sec", 0.0)) <= 0.0:
		return false
	truck["stopped_sec"] = float(truck["stopped_sec"]) - dt
	truck["speed"] = 0.0
	truck["order"] = "REPAIRING"
	return true

func _tick_truck(truck: Dictionary, dt: float) -> void:
	if float(truck["handoff_grace_sec"]) > 0.0:
		truck["order"] = "HOLD_GRACE"
		return
	var cargo: Dictionary = truck["cargo"]
	var dest: Vector2 = truck.get("home", SectorLayout.TRUCK_YARD)
	truck["order"] = "PARKED"
	if sim.base.active and _run_errand(truck, dt):
		return
	if int(cargo.get("shells", 0)) > 0:
		dest = SHELL_DUMP
		truck["order"] = "HAUL_SHELLS"
	elif Stores.total(cargo) > 0:
		dest = SectorLayout.FORWARD_DEPOT
		truck["order"] = "HAUL_FORWARD"
	elif enabled and trip_wanted() and not sim.bombs.road_closed() and not _another_fetching(truck):
		dest = SectorLayout.BACKLINE_DEPOT
		truck["order"] = "FETCH_BACKLINE"
	var arrived := _drive(truck, dest, 9.0 if truck["order"] != "PARKED" else 1.2, dt)
	if arrived and truck["order"] != "PARKED":
		transfer(truck["id"])
		truck["camp_turn"] = Stores.total(cargo) == 0

## Trips for the base: materials to building sites and stores to our own depots. The front's own
## shortages come first. Returns true while the lorry is busy with one.
func _run_errand(truck: Dictionary, dt: float) -> bool:
	var errand: Dictionary = truck.get("errand", {})
	var cargo: Dictionary = truck["cargo"]
	if errand.is_empty():
		# The front and the camp take turns, or a hungry front would stop all building
		if Stores.total(cargo) > 0 or sim.bombs.road_closed() or (enabled and trip_wanted() and not _another_fetching(truck) and not bool(truck.get("camp_turn", false))):
			return false
		truck["camp_turn"] = false
		errand = sim.base.crews.errand_for(truck)
		if errand.is_empty():
			return false
		truck["errand"] = errand
	var b: Dictionary = sim.base.buildings.get(errand["to"], {})
	if b.is_empty(): # taken down meanwhile
		truck.erase("errand")
		return Stores.total(cargo) > 0
	if not bool(errand.get("loaded", false)):
		truck["order"] = "FETCH_BACKLINE"
		if _drive(truck, SectorLayout.BACKLINE_DEPOT, 9.0, dt):
			_refuel(truck, GameState.backline)
			for kind in errand["load"]:
				Stores.move(GameState.backline, cargo, kind, mini(int(errand["load"][kind]), int(truck["cargo_capacity"]) - Stores.total(cargo)))
			errand["loaded"] = true
			_count(truck)
			sim.logistics_updated.emit()
			if Stores.total(cargo) == 0:
				truck.erase("errand")
		return true
	truck["order"] = "HAUL_SITE"
	if _drive(truck, b["pos"], Buildings.reach(b["kind"]) + 5.0, dt):
		sim.base.crews.unload(truck, b)
		_count(truck)
		truck.erase("errand")
	return true

## One lorry at a time answers the front's standing order, unless there is a lot to bring.
func _another_fetching(truck: Dictionary) -> bool:
	var busy := 0
	var lorries: Array[Dictionary] = sim.base.lorries()
	for other in lorries:
		if other["id"] != truck["id"] and not other.has("errand") and other["order"] in ["FETCH_BACKLINE", "HAUL_FORWARD", "HAUL_SHELLS"]:
			busy += 1
	return busy >= maxi(1, lorries.size() - 1)

## Follows the road towards a place. Returns true when it is already there.
func _drive(truck: Dictionary, goal: Vector2, arrive: float, dt: float) -> bool:
	truck["order_target"] = SectorLayout.flat3(goal)
	var p := Vector2(truck["pos"].x, truck["pos"].z)
	var start := p
	var top: float = sim.TRUCK_SPEED_MPS * (1.0 if float(truck["fuel"]) > 0.0 else EMPTY_TANK_SPEED)
	if sim.base.active and sim.terrain.surface_at(p.x, p.y) == SectorTerrain.Surface.FIELD and not sim.terrain.on_track(p):
		top *= OFF_ROAD_SPEED
	var budget := top * dt
	var heading := Vector2.ZERO
	var driven := 0.0
	while budget > 0.001 and p.distance_to(goal) > arrive:
		var aim := _road_waypoint(p, goal)
		var stride := minf(minf(budget, 2.0), p.distance_to(aim))
		if stride < 0.001:
			break
		heading = (aim - p).normalized()
		p += heading * stride
		budget -= stride
		driven += stride
	truck["speed"] = top if heading != Vector2.ZERO else 0.0
	if heading == Vector2.ZERO:
		return true
	burn_fuel(truck, driven)
	truck["pos"] = Vector3(p.x, sim.terrain.height_at(p.x, p.y), p.y)
	truck["yaw_rad"] = sim.yaw_from_direction(Vector3(heading.x, 0.0, heading.y))
	sim.bombs.driven_over(truck, start, p)
	return false

## Where a truck at p should steer to reach goal by road: join the road, follow it, then turn off.
func _road_waypoint(p: Vector2, goal: Vector2) -> Vector2:
	var s := SectorLayout.road_project(p)
	var s_goal := SectorLayout.road_project(goal)
	if absf(s_goal - s) < 16.0:
		return goal
	return SectorLayout.road_point(s + signf(s_goal - s) * 14.0)

# ------------------------------------------------------------------ convoys from the rear

## A convoy from the strategic layer drives in at the west edge of the map as a real truck.
func bring_in_convoy(cargo: Dictionary) -> String:
	var id := "convoy_%d" % _next_convoy
	_next_convoy += 1
	var at := SectorLayout.road_point(SectorLayout.road_project(Vector2(CONVOY_ENTRY_X, 0.0)))
	var truck := make_truck(id, "Convoy truck", at, sim.terrain.height_at(at.x, at.y))
	truck["cargo"] = cargo.duplicate()
	truck["cargo_capacity"] = maxi(10, Stores.total(cargo))
	truck["convoy"] = true
	_count(truck)
	sim.entities[id] = truck
	sim.vehicle_joined.emit(id)
	return id

## A lorry with recruits on the back, from Division. They get down in the yard and it goes home.
func bring_in_draft(n: int) -> String:
	var id := bring_in_convoy({})
	sim.entities[id]["draft"] = n
	sim.entities[id]["display_name"] = "Lorry with recruits"
	return id

func _tick_draft(truck: Dictionary, dt: float) -> void:
	truck["order"] = "CONVOY_IN"
	if _drive(truck, SectorLayout.TRUCK_YARD + Vector2(-10.0, -4.0), 3.0, dt):
		var n := int(truck["draft"])
		truck.erase("draft")
		sim.base.receive(n, Vector2(truck["pos"].x, truck["pos"].z))

func _tick_convoy(truck: Dictionary, dt: float) -> void:
	if int(truck["cargo_crates"]) > 0:
		truck["order"] = "CONVOY_IN"
		if _drive(truck, SectorLayout.BACKLINE_DEPOT, 9.0, dt):
			GameState.post_radio("Rear Depot", "Convoy in: %s." % Stores.describe(truck["cargo"]), "LOGI", SectorLayout.grid_ref(SectorLayout.BACKLINE_DEPOT))
			Stores.add(GameState.backline, truck["cargo"])
			truck["cargo"] = {}
			_count(truck)
			sim.logistics_updated.emit()
		return
	truck["order"] = "CONVOY_OUT"
	if _drive(truck, SectorLayout.road_point(SectorLayout.road_project(Vector2(CONVOY_ENTRY_X, 0.0))), 3.0, dt):
		sim.entities.erase(truck["id"])
		sim.vehicle_left.emit(truck["id"])

# ------------------------------------------------------------------ meals

func _tick_meals(dt: float) -> void:
	_meal_accum += dt
	if _meal_accum < MEAL_SEC:
		return
	_meal_accum -= MEAL_SEC
	for squad in sim.squads.values():
		var men: Array[Dictionary] = sim.get_squad_members(squad["id"])
		if int(squad["meals"]) < men.size() and sim.draw_crate(squad["faction"], "rations"):
			squad["meals"] = int(squad["meals"]) + CRATE_MEALS
		var fed: bool = int(squad["meals"]) >= men.size()
		squad["meals"] = maxi(0, int(squad["meals"]) - men.size())
		for ent in men:
			# assumption: a hot meal lifts spirits a little, a missed one costs three times that
			sim.infantry.shift_morale(ent, 0.02 if fed else -0.06)
		if not fed and squad["faction"] == "friendly" and not men.is_empty():
			GameState.post_radio(squad["name"], "No rations came up today. The men are hungry.", "LOGI", SectorLayout.grid_ref(squad["target"]))
