class_name BaseSim
extends RefCounted
## The army behind the line (docs/11): what has been built, who lives there and how it grows. Nothing here
## is handed out. Buildings are placed by the player and put up by men (BaseCrews), recruits come while
## there are beds, food and rifles for them, and squads are founded from men who are trained and waiting.
## SectorSim owns one of these for the live sector. Its whole state is `st`, so that a sector elsewhere
## carries the same state in its snapshot and `tick_afar()` can keep it going there.

signal changed()
signal building_changed(id: String)

# assumption: tempo of growth, set so that a careful player doubles his force in a day on the clock
const DRAFT_SEC: float = 240.0 # an hour on the clock between two lorries of recruits
const PROCESS_SEC: float = 40.0
const TRAIN_SEC: float = 300.0
const TRAIN_ROOM: int = 6
const TRAIN_ROOM_GROUND: int = 12
const POST_EVERY_SEC: float = 15.0
const ASK_ALL: int = -1 # "ask": as many as can be kept. Otherwise the strength the player wants, 0 for nobody
const MEN_PER_RIFLE_CRATE: int = 6
const REPAIR_BELOW: float = 0.85
const REPAIR_PER_CRATE: float = 0.4
const SHOP_SEC: float = 320.0
const LORRY_PRICE: Dictionary = {"construction": 4, "fuel": 2}
const GUN_PRICE: Dictionary = {"construction": 4, "heavy": 2}
const GUN_CREW: int = 3
const WATCH_M: float = 420.0
const WATCH_EYE_M: float = 7.5
const HOSPITAL_CLOCK_HOURS: Vector2 = Vector2(8.0, 20.0)
const HEAL_REACH_M: float = 45.0
const HEAL_PER_SEC: float = 0.4
## What a depot of its own is kept stocked with.
const DEPOT_WANTS: Dictionary = {
	"small_arms": Vector2i(4, 12), "construction": Vector2i(4, 12), "rations": Vector2i(2, 6), "medical": Vector2i(1, 4), "heavy": Vector2i(1, 3)
}
const REAR_SHARE: Array[String] = ["beds", "room", "patients", "vehicles"] # still of use from the sector behind

var sim: Node
var st: Dictionary = fresh()
var crews: BaseCrews
var _accum: float = 0.0

func _init(owner_sim: Node) -> void:
	sim = owner_sim
	crews = BaseCrews.new(self)

static func fresh(on: bool = false) -> Dictionary:
	return {
		"active": on, "buildings": {}, "next_building": 1, "ask": ASK_ALL, "auto_post": true, "draft_in": 60.0, "drafted": 0, "post_in": POST_EVERY_SEC,
		"rear": {}, "said": {}, "crowded_sec": 0.0
	}

var active: bool:
	get: return bool(st["active"])
var buildings: Dictionary:
	get: return st["buildings"]

func capture() -> Dictionary:
	return st.duplicate(true)

func restore(d: Dictionary) -> void:
	st = fresh()
	st.merge(d.duplicate(true), true)
	if String(st.get("policy", "")) == "closed": # from before the player named a number (D20)
		st["ask"] = 0
	st.erase("policy")
	_restamp()

var lift: Dictionary = Deployment.USUAL # what the player loaded for the first trip

## The opening of a new war: a dugout, and whatever came on the lorries set down beside it. Nobody has
## sorted the men yet.
func open_outpost() -> void:
	st = fresh(true)
	_raise(Formations.CAMP, "Camp", "camp", 0)
	for i in range(Deployment.men(lift)):
		var man := new_man(SectorLayout.HQ + Vector2(-9.0 - 1.6 * (i % 8), 9.0 + 1.7 * (i / 8)))
		_enlist(man)
		man["stage"] = "ready"
		man["stage_sec"] = 0.0
		man["display_name"] = "Rifleman %s" % man["person"]
		sim.entities[man["id"]] = man
	var at := free_spot("depot", Vector2(30.0, -48.0))
	var depot := _add("depot", at, 0.0)
	depot["built"] = true
	depot["progress"] = 1.0
	depot["crates_in"] = depot["crates_need"]
	depot["label"] = "Camp depot"
	depot["stock"] = Stores.empty()
	var came := Deployment.stores(lift)
	GameState.artillery_shell_crates = int(came["shells"]) * Stores.SHELLS_PER_CRATE
	came["shells"] = 0
	GameState.forward = Stores.empty()
	GameState.backline = Stores.from({"fuel": 10}) # the lorries' own
	for kind in Stores.KINDS: # what the dump has no room for waits at the road
		Stores.move(came, depot["stock"], kind, int(Buildings.KINDS["depot"]["store"]) - Stores.total(depot["stock"]))
	Stores.add(GameState.backline, came)
	_stamp(depot)

func _raise(id: String, title: String, branch: String, men: int) -> void:
	var squad: Dictionary = sim.make_squad(id, title, "friendly", SectorLayout.TRUCK_YARD + Vector2(-4.0, 10.0))
	squad["branch"] = branch
	squad["next_number"] = 0
	sim.squads[id] = squad
	for i in range(men):
		var man := new_man(SectorLayout.TRUCK_YARD + Vector2(-8.0 + i * 2.0, 8.0))
		Formations.post(man, sim.entities, squad)
		sim.entities[man["id"]] = man

## A recruit's record. His number is unique in the whole war, so no two men ever share an id.
func new_man(at: Vector2) -> Dictionary:
	var number := man_number(sim)
	return sim.infantry.make_soldier("man_%d_rfl" % number, Formations.CAMP, "friendly", "Rifleman", "Recruit", at)

static func man_number(owner_sim: Node) -> int:
	owner_sim.next_man += 1
	return owner_sim.next_man

# ------------------------------------------------------------------ what there is room for

static func total(state: Dictionary, what: String) -> int:
	return Buildings.total(state["buildings"], what) + int((state["rear"] as Dictionary).get(what, 0))

static func beds_of(state: Dictionary) -> int:
	return Buildings.HQ_BEDS + total(state, "beds")

func beds() -> int:
	return beds_of(st)

## Everybody who has to sleep somewhere, the wounded included. The Commander has his own cot.
static func men_on_strength(entities: Dictionary) -> int:
	var n := 0
	for ent in entities.values():
		if ent["kind"] == "infantry" and ent["faction"] == "friendly" and ent["status"] != "dead" and not String(ent["squad"]).is_empty():
			n += 1
	return n

func on_the_road() -> int:
	var n := 0
	for ent in sim.entities.values():
		n += int(ent.get("draft", 0))
	return n

func free_beds() -> int:
	return beds() - men_on_strength(sim.entities) - on_the_road()

## Units and platoons whose orders get through without waiting for each other.
func command_reach() -> int:
	return Buildings.HQ_SQUADS + total(st, "squads")

## What has to be directed: every unit on its own, and every platoon as one.
func command_load() -> int:
	var seen: Dictionary = {}
	for id in line_squads():
		var number := int(sim.squads[id].get("platoon", 0))
		seen[number if number > 0 else id] = true
	return seen.size()

func platoon_limit() -> int:
	return Buildings.count(buildings, "command")

func lorry_limit() -> int:
	return 1 + total(st, "vehicles")

func gun_limit() -> int:
	return 1 + Buildings.count(buildings, "gun_position")

func shell_room() -> int:
	return Buildings.START_SHELL_ROOM + total(st, "shells")

func rear_room() -> int:
	return Buildings.REAR_ROOM + total(st, "room")

## Share of the usual delay that orders and reports still take.
func comms_factor() -> float:
	if not active:
		return 1.0
	return pow(0.75, mini(2, Buildings.count(buildings, "signals"))) * (1.0 + STRAIN * maxi(0, command_load() - command_reach()))

const STRAIN: float = 0.3 # assumption: every unit too many makes all orders wait this much longer

func trade(branch: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for squad in sim.squads.values():
		if Formations.branch(squad) == branch and squad["faction"] == "friendly":
			out.append_array(Formations.men_of(sim.entities, squad["id"]))
	return out

## Whether a building has the trained men it needs.
func staffed(b: Dictionary) -> bool:
	var staff: Array = Buildings.KINDS[b["kind"]].get("staff", [])
	return staff.is_empty() or trade(staff[0]).size() >= int(staff[1])

# ------------------------------------------------------------------ building sites

## Why nothing can be put up there, in plain words, or "" when it can.
func site_problem(kind: String, at: Vector2, to: Vector2 = Vector2.INF, yaw: float = 0.0) -> String:
	if not active:
		return "This campaign was begun before armies could build."
	if Buildings.is_line(kind):
		return _road_problem(kind, at, to)
	var half: Vector2 = Buildings.KINDS[kind]["size"] * 0.5
	var low := INF
	var high := -INF
	for ix in range(5):
		for iz in range(5):
			var p := at + (half * Vector2(ix * 0.5 - 1.0, iz * 0.5 - 1.0)).rotated(-yaw)
			if not SectorLayout.CAMP_AREA.has_point(p):
				return "That is off the map."
			var there: int = sim.terrain.obstacle_at(p.x, p.y)
			if there == SectorTerrain.Obstacle.BUILDING or there == SectorTerrain.Obstacle.WALL:
				return "Something is standing there."
			if there == SectorTerrain.Obstacle.WOOD:
				return "Trees are in the way."
			if sim.terrain.surface_at(p.x, p.y) == SectorTerrain.Surface.ROAD:
				return "Keep the road clear."
			if sim.terrain.surface_at(p.x, p.y) == SectorTerrain.Surface.WATER:
				return "That is in the water."
			var h: float = sim.terrain.base_height_at(p.x, p.y)
			low = minf(low, h)
			high = maxf(high, h)
	if high - low > 2.4:
		return "The ground is too steep."
	var reach := Buildings.reach(kind)
	for spot in [[SectorLayout.HQ, 11.0], [SectorLayout.GUN_PIT, 9.0], [SectorLayout.TRUCK_YARD, 7.0], [SectorLayout.BACKLINE_DEPOT, 16.0], [SectorLayout.FORWARD_DEPOT, 11.0], [SupplySim.SHELL_DUMP, 5.0]]:
		if at.distance_to(spot[0]) < reach + float(spot[1]):
			return "Too close to what is there already."
	for b in buildings.values():
		if not Buildings.is_line(b["kind"]) and at.distance_to(b["pos"]) < reach + Buildings.reach(b["kind"]) + 1.5:
			return "Too close to the %s." % String(b["label"]).to_lower()
	for bp in sim.trenches.values():
		if at.distance_to(Geometry2D.get_closest_point_to_segment(at, bp["a"], bp["b"])) < reach + 1.5:
			return "%s is in the way." % bp["label"]
	return _enemy_problem(at)

func _road_problem(kind: String, at: Vector2, to: Vector2) -> String:
	if to == Vector2.INF or at.distance_to(to) < float(Buildings.KINDS[kind]["min"]):
		return "Too short. Drag at least %d m." % int(Buildings.KINDS[kind]["min"])
	to = at + (to - at).limit_length(float(Buildings.KINDS[kind]["max"]))
	for i in range(ceili(at.distance_to(to) / 2.0) + 1):
		var p := at.move_toward(to, i * 2.0)
		if sim.terrain.obstacle_at(p.x, p.y) in [SectorTerrain.Obstacle.BUILDING, SectorTerrain.Obstacle.WOOD]:
			return "Something is standing in the way."
		if sim.terrain.surface_at(p.x, p.y) == SectorTerrain.Surface.WATER:
			return "There is water in the way."
	return _enemy_problem(to)

## Judged by what has been reported, never by where they really are (D12).
func _enemy_problem(at: Vector2) -> String:
	for rep in sim.perceived_contacts.values():
		if Vector2(rep["reported_pos"].x, rep["reported_pos"].z).distance_to(at) < 110.0:
			return "The enemy has been seen too close to there."
	return ""

## Marks a project on the ground. Nothing appears until men have carried the materials there and built it.
func place(kind: String, at: Vector2, to: Vector2 = Vector2.INF, yaw: float = 0.0) -> Dictionary:
	if not site_problem(kind, at, to, yaw).is_empty():
		return {}
	var b := _add(kind, at, yaw, to)
	var grid := SectorLayout.grid_ref(b["pos"])
	GameState.post_radio("Command", "%s to go up at %s." % [b["label"], grid], "ORDER", grid)
	return b

func _add(kind: String, at: Vector2, yaw: float, to: Vector2 = Vector2.INF) -> Dictionary:
	var spec: Dictionary = Buildings.KINDS[kind]
	var id := "b%d" % int(st["next_building"])
	st["next_building"] = int(st["next_building"]) + 1
	var number := 1
	for other in buildings.values():
		number += int(other["kind"] == kind)
	var b := {
		"id": id, "kind": kind, "label": String(spec["label"]) if number == 1 else "%s %d" % [spec["label"], number], "pos": at, "yaw": yaw, "progress": 0.0, "built": false,
		"integrity": 1.0, "crates_in": 0, "patch": 0.0, "stock": {}, "since": GameState.sim_seconds, "held": "", "work": 0.0
	}
	if Buildings.is_line(kind):
		b["a"] = at
		b["b"] = at + (to - at).limit_length(float(spec["max"]))
		b["pos"] = (b["a"] + b["b"]) * 0.5
		b["length_m"] = (b["a"] as Vector2).distance_to(b["b"])
	b["crates_need"] = Buildings.crates_for(kind, float(b.get("length_m", 0.0)))
	b["labour"] = Buildings.labour_for(kind, float(b.get("length_m", 0.0)))
	buildings[id] = b
	building_changed.emit(id)
	changed.emit()
	return b

## Nearest place to `near` where one could stand.
func free_spot(kind: String, near: Vector2, yaw: float = 0.0) -> Vector2:
	var was := active
	st["active"] = true
	var found := Vector2.INF
	for ring in range(0, 40):
		for i in range(maxi(1, ring * 5)):
			var p := near + Vector2.from_angle(TAU * i / maxf(1.0, ring * 5.0)) * ring * 5.0
			if site_problem(kind, p, Vector2.INF, yaw).is_empty():
				found = p
				break
		if found != Vector2.INF:
			break
	st["active"] = was
	return found

## Finds ground for what a front planned while nobody was there to look at it.
func settle_plans() -> void:
	for b in buildings.values():
		if b.has("unplaced"):
			b.erase("unplaced")
			var wanted: Vector2 = b["pos"]
			b["pos"] = Vector2(99999, 99999) # not in its own way
			b["pos"] = free_spot(b["kind"], wanted)
	_restamp()

## Puts a project first in the queue.
func hurry(id: String) -> void:
	var b: Dictionary = buildings.get(id, {})
	if b.is_empty():
		return
	var rest := buildings.duplicate()
	rest.erase(id)
	buildings.clear()
	buildings[id] = b
	buildings.merge(rest)
	changed.emit()

## Calls a project off or takes a building down. Half of what went into it can be used again.
func remove(id: String) -> String:
	var b: Dictionary = buildings.get(id, {})
	if b.is_empty():
		return ""
	var back := int(b["crates_in"]) / (2 if float(b["progress"]) > 0.0 else 1)
	var stock: Dictionary = GameState.forward
	stock["construction"] = int(stock["construction"]) + back
	Stores.add(stock, b["stock"])
	buildings.erase(id)
	_restamp()
	building_changed.emit(id)
	changed.emit()
	sim.logistics_updated.emit()
	return "%s taken down. %d crate%s of materials saved." % [b["label"], back, "" if back == 1 else "s"]

## Unfinished and damaged buildings, in the order they are to be worked on.
func sites() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for b in buildings.values():
		if not bool(b["built"]):
			out.append(b)
	for b in buildings.values():
		if bool(b["built"]) and float(b["integrity"]) < REPAIR_BELOW:
			out.append(b)
	return out

## Crates a site still has to be brought, not counting those on their way.
static func wants(b: Dictionary) -> int:
	if bool(b["built"]):
		return 1 if float(b["integrity"]) < REPAIR_BELOW and float(b["patch"]) <= 0.0 else 0
	return int(b["crates_need"]) - int(b["crates_in"])

## How far work can go with what lies on the site. The ground can be cleared before anything arrives.
static func can_reach(b: Dictionary) -> float:
	return clampf(0.1 + 0.9 * int(b["crates_in"]) / maxf(1.0, float(b["crates_need"])), 0.0, 1.0)

static func workable(b: Dictionary) -> bool:
	return float(b["patch"]) > 0.0 if bool(b["built"]) else float(b["progress"]) < can_reach(b) - 0.0001

func deliver(b: Dictionary) -> void:
	if bool(b["built"]):
		b["patch"] = float(b["patch"]) + REPAIR_PER_CRATE
	else:
		b["crates_in"] = int(b["crates_in"]) + 1
	building_changed.emit(b["id"])

## `effort` man-seconds of work on a site.
func work_on(b: Dictionary, effort: float) -> void:
	var before := int(float(b["progress"]) * 12.0)
	if put_labour(b, effort):
		_stamp(b)
		var grid := SectorLayout.grid_ref(b["pos"])
		GameState.post_radio("Engineers", "%s at %s is finished." % [b["label"], grid], "SITREP", grid)
		building_changed.emit(b["id"])
		changed.emit()
	elif int(float(b["progress"]) * 12.0) != before or bool(b["built"]):
		building_changed.emit(b["id"])

## Returns true at the moment a building is finished.
static func put_labour(b: Dictionary, effort: float) -> bool:
	if bool(b["built"]):
		var gain := minf(minf(effort * 2.0 / float(b["labour"]), float(b["patch"])), 1.0 - float(b["integrity"]))
		b["integrity"] = float(b["integrity"]) + gain
		b["patch"] = maxf(0.0, float(b["patch"]) - gain) if float(b["integrity"]) < 0.999 else 0.0
		return false
	b["progress"] = minf(can_reach(b), float(b["progress"]) + effort / float(b["labour"]))
	if float(b["progress"]) < 0.9999:
		return false
	b["built"] = true
	b["progress"] = 1.0
	b["held"] = ""
	if Buildings.KINDS[b["kind"]].has("store") and (b["stock"] as Dictionary).is_empty():
		b["stock"] = Stores.empty()
	return true

func _stamp(b: Dictionary) -> void:
	if not bool(b["built"]):
		return
	if Buildings.is_line(b["kind"]):
		sim.terrain.add_track(b["a"], b["b"])
	elif Buildings.KINDS[b["kind"]].get("solid", false):
		sim.terrain.stamp_structure(b["pos"], Buildings.KINDS[b["kind"]]["size"], float(b["yaw"]))

func _restamp() -> void:
	sim.terrain.clear_structures()
	for b in buildings.values():
		_stamp(b)

## Shells, and men with nobody to stop them, take buildings apart.
func on_blast(at: Vector2, scale: float) -> void:
	for b in buildings.values():
		var d := Buildings.distance(b, at)
		if d < 5.0 * scale and (float(b["progress"]) > 0.0):
			_hurt(b, 0.45 * scale * (1.0 - d / (5.0 * scale)) * (0.4 if b["kind"] == "ammo_store" else 1.0))

func _hurt(b: Dictionary, loss: float) -> void:
	b["integrity"] = float(b["integrity"]) - loss
	if float(b["integrity"]) <= 0.0:
		var grid := SectorLayout.grid_ref(b["pos"])
		GameState.post_radio("Camp", "%s at %s is wrecked." % [b["label"], grid], "URGENT", grid)
		ruin(b)
		_restamp()
		changed.emit()
	building_changed.emit(b["id"])

static func ruin(b: Dictionary) -> void:
	b["built"] = false
	b["integrity"] = 1.0
	b["progress"] = 0.15
	b["crates_in"] = int(b["crates_need"]) / 3
	b["patch"] = 0.0
	for kind in b["stock"]:
		b["stock"][kind] = int(b["stock"][kind]) / 2

# ------------------------------------------------------------------ stores

## Every dump our men can draw from: [{id, name, pos, stock}].
func dumps() -> Array[Dictionary]:
	var out: Array[Dictionary] = [
		{"id": "forward", "name": "Forward Depot", "pos": SectorLayout.FORWARD_DEPOT, "stock": GameState.forward},
		{"id": "rear", "name": "Rear depot", "pos": SectorLayout.BACKLINE_DEPOT, "stock": GameState.backline}
	]
	for b in buildings.values():
		if Buildings.standing(b) and Buildings.KINDS[b["kind"]].has("store"):
			out.append({"id": b["id"], "name": b["label"], "pos": b["pos"], "stock": b["stock"]})
	return out

## The closest dump that has a crate of this kind. The rear depot serves carriers, not squads in the line.
func nearest_dump(kind: String, at: Vector2, with_rear: bool = false) -> Dictionary:
	var best: Dictionary = {}
	for d in dumps():
		if int(d["stock"].get(kind, 0)) <= 0 or (d["id"] == "rear" and not with_rear):
			continue
		if best.is_empty() or at.distance_to(d["pos"]) < at.distance_to(best["pos"]):
			best = d
	return best

## Seconds a runner needs from the nearest dump to a squad. Distance is what makes a forward depot worth it.
func runner_sec(squad: Dictionary) -> float:
	var from := nearest_dump("small_arms", squad["target"])
	return InfantrySim.CACHE_RUNNER_SEC if from.is_empty() else clampf((from["pos"] as Vector2).distance_to(squad["target"]) / 2.4, 8.0, 260.0)

func store_total(kind: String) -> int:
	var n := 0
	for d in dumps():
		n += int(d["stock"].get(kind, 0))
	return n

## Ammunition that is already forward of the rear depot, in whichever dump.
func near_ammo() -> int:
	return (store_total("small_arms") - int(GameState.backline["small_arms"])) if active else GameState.forward_ammo_crates

func materials() -> int:
	return store_total("construction")

func _pay(price: Dictionary) -> bool:
	for kind in price:
		if store_total(kind) < int(price[kind]):
			return false
	for kind in price:
		for _i in range(int(price[kind])):
			var from := nearest_dump(kind, SectorLayout.HQ, true)
			from["stock"][kind] = int(from["stock"][kind]) - 1
	sim.logistics_updated.emit()
	return true

# ------------------------------------------------------------------ recruits

## More men the player wants, whether or not they can be kept.
static func wanted(state: Dictionary, strength: int) -> int:
	var ask := int(state.get("ask", ASK_ALL))
	return Deployment.SEATS if ask == ASK_ALL else maxi(0, ask - strength)

## Men that these stores can feed and arm on top of those already here.
static func keepable(rations: int, small_arms: int, rifles: int, strength: int) -> int:
	return maxi(0, mini(rations * SupplySim.CRATE_MEALS - strength, small_arms * MEN_PER_RIFLE_CRATE + rifles))

func manpower() -> float:
	return float(sim.theatre.manpower["friendly"]) if sim.theatre != null else 60.0

## Why no recruits are coming, or "" when they are.
func recruit_problem() -> String:
	var strength := men_on_strength(sim.entities) + on_the_road()
	if int(st["ask"]) == 0:
		return "You have asked for nobody."
	if wanted(st, strength) <= 0:
		return "You have the %d men you asked for." % int(st["ask"])
	if free_beds() <= 0:
		return "Every bed is taken. Put up tents or barracks."
	if manpower() < 1.0:
		return "The country has no more men to send."
	if store_total("rations") * SupplySim.CRATE_MEALS <= strength:
		return "There is no food for more men."
	if store_total("small_arms") < 1 and int(st.get("rifles", 0)) < 1:
		return "There are no rifles for more men."
	if sim.hq_threat_sec > 0.0:
		return "The camp is under attack."
	if sim.theatre != null and float(sim.theatre.morale["friendly"]) < 0.25:
		return "Nobody wants to join a beaten army."
	return ""

func _tick_recruiting(dt: float) -> void:
	st["draft_in"] = float(st["draft_in"]) - dt
	if float(st["draft_in"]) > 0.0:
		return
	st["draft_in"] = DRAFT_SEC
	var strength := men_on_strength(sim.entities) + on_the_road()
	var n := mini(mini(mini(wanted(st, strength), Deployment.SEATS), mini(free_beds(), int(manpower()))), keepable(store_total("rations"), store_total("small_arms"), int(st.get("rifles", 0)), strength))
	if not recruit_problem().is_empty() or n <= 0:
		return
	if sim.theatre != null:
		sim.theatre.manpower["friendly"] = float(sim.theatre.manpower["friendly"]) - n
	sim.supply.bring_in_draft(n)

## A lorry has set recruits down in the yard.
func receive(n: int, at: Vector2) -> void:
	for i in range(n):
		var man := new_man(at + Vector2(-3.0 - i % 2 * 1.4, 2.0 + i * 1.1))
		_enlist(man)
		sim.entities[man["id"]] = man
		sim.soldier_joined.emit(man["id"])
	st["drafted"] = int(st["drafted"]) + n
	if sim.theatre != null:
		sim.theatre.count("recruits", n)
	GameState.post_radio("Camp", "%d recruit%s have come in." % [n, "" if n == 1 else "s"], "SITREP", SectorLayout.grid_ref(at))
	changed.emit()

func _enlist(man: Dictionary) -> void:
	var camp: Dictionary = sim.squads[Formations.CAMP]
	camp["next_number"] = int(camp["next_number"]) + 1
	man["squad"] = Formations.CAMP
	man["display_name"] = "Recruit %d" % int(camp["next_number"])
	man["stage"] = "arriving"
	man["stage_sec"] = PROCESS_SEC

func training_room() -> int:
	return TRAIN_ROOM + Buildings.count(buildings, "training") * TRAIN_ROOM_GROUND

## In, signed on, trained, ready. A recruit has to be where it happens for it to count.
func _tick_training(dt: float) -> void:
	var grounds := Buildings.count(buildings, "training")
	var training := 0
	for man in Formations.men_of(sim.entities, Formations.CAMP):
		var stage := String(man.get("stage", "ready"))
		if stage == "ready" or man["controller"] == "PLAYER":
			continue
		if stage == "training":
			training += 1
			if training > training_room():
				continue
		if Vector2(man["pos"].x, man["pos"].z).distance_to(crews.stage_spot(stage, 0)) > 22.0:
			continue
		man["stage_sec"] = float(man["stage_sec"]) - dt * (2.0 if stage == "training" and grounds > 0 else 1.0)
		if float(man["stage_sec"]) > 0.0:
			continue
		if stage == "arriving":
			man["stage"] = "training"
			man["stage_sec"] = TRAIN_SEC
		elif _arm(st, func() -> bool: return sim.draw_crate("friendly", "small_arms")):
			man["stage"] = "ready"
			man["display_name"] = "Rifleman %s" % man["person"]
			changed.emit()
		else:
			man["stage_sec"] = 20.0 # still waiting for a rifle

## Six men are armed out of one crate.
static func _arm(state: Dictionary, draw: Callable) -> bool:
	if int(state.get("rifles", 0)) <= 0:
		if not draw.call():
			return false
		state["rifles"] = MEN_PER_RIFLE_CRATE
	state["rifles"] = int(state["rifles"]) - 1
	return true

# ------------------------------------------------------------------ formations

func line_squads() -> Array[String]:
	return sim.squad_ids("friendly")

## Every formation of ours except the men waiting in camp, riflemen first.
func formations() -> Array[String]:
	var out := line_squads()
	for squad in sim.squads.values():
		if squad["faction"] == "friendly" and not Formations.is_line(squad) and squad["id"] != Formations.CAMP:
			out.append(squad["id"])
	return out

## Why a unit of this many men with this kit can't be formed. `kit`: job -> how many of them carry it.
func found_problem(men: int = 1, kit: Dictionary = {}) -> String:
	var ready := Formations.waiting(sim.entities).size()
	if ready == 0:
		return "Nobody trained is waiting in camp."
	if men < 1:
		return "Pick at least one man."
	if men > ready:
		return "Only %d trained men are in camp." % ready
	var special := 0
	for role in kit:
		special += int(kit[role])
		if int(kit[role]) > 0 and store_total(Formations.KIT[role]) < int(kit[role]):
			return "Not enough crates of %s." % String(Stores.LABELS[Formations.KIT[role]]).to_lower()
	if special > men - 1:
		return "One man has to lead, so %d can carry something special." % (men - 1)
	return ""

## Founds a formation from men waiting in camp, as many as the player says. Ammunition and food come up
## to it from the dumps like to any other. Returns its id, or "" when it can't be done.
func found(branch: String, men: int, kit: Dictionary = {}) -> String:
	if branch != "line":
		kit = {}
	if not found_problem(men, kit).is_empty():
		return ""
	var price: Dictionary = {}
	for role in kit:
		if int(kit[role]) > 0:
			price[Formations.KIT[role]] = int(kit[role])
	if not _pay(price):
		return ""
	var title := ""
	if branch == "line":
		title = Formations.free_name(squad_names())
	else:
		var n := 1
		var word: String = {"engineers": "Engineers", "supply": "Supply", "medical": "Medics", "mechanics": "Mechanics"}[branch]
		while squad_names().has("%s %s" % [Formations.ordinal(n), word]):
			n += 1
		title = "%s %s" % [Formations.ordinal(n), word]
	var id := Formations.id_of(title)
	var squad: Dictionary = sim.make_squad(id, title, "friendly", muster_point())
	squad["next_number"] = 0
	Formations.equip_new(squad, men, kit, int(sim.DRESSINGS_PER_CRATE))
	if branch != "line":
		squad["branch"] = branch
	sim.squads[id] = squad
	for man in Formations.waiting(sim.entities).slice(0, men):
		Formations.post(man, sim.entities, squad)
	if branch == "line":
		sim.assign_slots(squad)
	if sim.theatre != null:
		sim.theatre.count("formations")
	GameState.post_radio("Adjutant", "%s has been formed, %d %s." % [title, men, "man" if men == 1 else "men"], "SITREP", SectorLayout.grid_ref(squad["target"]))
	changed.emit()
	return id

## The strength a unit is to be kept at. Men beyond it stay until the player moves them.
func set_strength(squad_id: String, men: int) -> void:
	sim.squads[squad_id]["want"] = maxi(1, men)
	changed.emit()

## Issues one more of something to a unit, or takes one back into the stores. Returns why not, or "".
func issue_kit(squad_id: String, role: String, n: int) -> String:
	var squad: Dictionary = sim.squads[squad_id]
	var kit := Formations.kit_of(squad).duplicate()
	var men: Array[Dictionary] = sim.get_squad_members(squad_id)
	if n > 0:
		var free: Array[Dictionary] = men.filter(func(m: Dictionary) -> bool: return m["role"] == "Rifleman")
		if free.is_empty():
			return "Nobody in %s has his hands free." % squad["name"]
		if not _pay({Formations.KIT[role]: 1}):
			return "There is no crate of %s." % String(Stores.LABELS[Formations.KIT[role]]).to_lower()
		_retrain(free[-1], role)
		match role: # what comes in the crate with it
			"Machine Gunner": squad["heavy_rounds"] = int(squad["heavy_rounds"]) + Formations.HEAVY_PER_GUN
			"Medic": squad["dressings"] = int(squad["dressings"]) + int(sim.DRESSINGS_PER_CRATE)
	else:
		if int(kit.get(role, 0)) <= 0:
			return "They have none."
		for m in men:
			if m["role"] == role:
				_retrain(m, "Rifleman")
				break
		GameState.forward[Formations.KIT[role]] += 1
	kit[role] = maxi(0, int(kit.get(role, 0)) + n)
	squad["kit"] = kit
	changed.emit()
	return ""

func _retrain(man: Dictionary, role: String) -> void:
	man["role"] = role
	man["display_name"] = "%s %s" % [String(man["display_name"]).get_slice(" ", 0), role]
	Formations.arm(man, role)

## New squads fall in on the east side of the yard, out of each other's way.
func muster_point() -> Vector2:
	var taken := line_squads().size()
	return SectorLayout.HQ + Vector2(62.0 + 8.0 * (taken % 3), 26.0 + 16.0 * (taken % 4))

func squad_names() -> Array:
	var out: Array = sim.squads.values().map(func(s: Dictionary) -> String: return s["name"])
	if sim.theatre != null:
		out.append_array(sim.theatre.squad_names())
	return out

## Moves one man from his formation, or from camp, into another.
func transfer(man_id: String, squad_id: String) -> String:
	var man: Dictionary = sim.entities.get(man_id, {})
	if man.is_empty() or man["status"] != "ok" or not sim.squads.has(squad_id):
		return "That man can't be moved."
	if man["id"] == sim.possessed_entity_id:
		return "You are in his boots."
	if man.get("stage", "ready") != "ready":
		return "%s is still in training." % man["person"]
	var from: Dictionary = sim.squads[man["squad"]]
	sim.supply.hand_back(man)
	if from["id"] != Formations.CAMP: # a man moved by hand is not to be replaced
		from["want"] = maxi(1, Formations.full_strength(from) - 1)
	if squad_id == Formations.CAMP:
		_to_camp(man)
	else:
		var to: Dictionary = sim.squads[squad_id]
		Formations.post(man, sim.entities, to)
		to["want"] = maxi(Formations.full_strength(to), sim.get_squad_members(squad_id).size())
	for squad in [from, sim.squads[squad_id]]:
		if Formations.is_line(squad):
			sim.assign_slots(squad)
	changed.emit()
	return "%s goes to %s." % [man["person"], sim.squads[squad_id]["name"]]

func _to_camp(man: Dictionary) -> void:
	man["squad"] = Formations.CAMP
	man["role"] = "Rifleman"
	man["display_name"] = "Rifleman %s" % man["person"]
	man["stage"] = "ready"
	man["order"] = "HOLD"
	man.erase("job")

## Gives a squad to one of its men. The old leader stays on in the ranks.
func appoint(man_id: String) -> String:
	var man: Dictionary = sim.entities.get(man_id, {})
	if man.is_empty() or man["status"] != "ok" or not Formations.is_line(sim.squads.get(man["squad"], {"branch": "none"})):
		return "He can't lead a squad."
	for mate in sim.get_squad_members(man["squad"]):
		if mate["role"] == "Squad Leader":
			mate["role"] = man["role"] if man["role"] != "Squad Leader" else "Rifleman"
			mate["display_name"] = "%s %s" % [String(mate["display_name"]).get_slice(" ", 0), mate["role"]]
	man["role"] = "Squad Leader"
	man["display_name"] = "%s Squad Leader" % String(man["display_name"]).get_slice(" ", 0)
	changed.emit()
	return "%s leads %s now." % [man["person"], sim.squads[man["squad"]]["name"]]

## Sends a formation's men back to camp and strikes its name off.
func disband(squad_id: String) -> String:
	var squad: Dictionary = sim.squads.get(squad_id, {})
	if squad.is_empty() or squad_id == Formations.CAMP:
		return ""
	if sim.entities.get(sim.possessed_entity_id, {}).get("squad", "") == squad_id:
		return "You are with them. Go back to headquarters first."
	for man in sim.get_squad_members(squad_id, false):
		if man["status"] == "ok":
			sim.supply.hand_back(man)
			_to_camp(man)
		else:
			man["squad"] = Formations.CAMP
	sim.forget_squad(squad_id)
	changed.emit()
	return "%s has been broken up. The men are back in camp." % squad["name"]

## Platoon 1, 2, ... or 0 for none. Orders to one squad of a platoon can go to all of them.
func set_platoon(squad_id: String, number: int) -> String:
	if number > platoon_limit():
		return "Each platoon needs a command post."
	sim.squads[squad_id]["platoon"] = number
	changed.emit()
	return "%s %s." % [sim.squads[squad_id]["name"], "joins %s Platoon" % Formations.ordinal(number) if number > 0 else "is on its own again"]

func platoon(number: int) -> Array[String]:
	var out: Array[String] = []
	for id in line_squads():
		if number > 0 and int(sim.squads[id].get("platoon", 0)) == number:
			out.append(id)
	return out

## Trained men go where they are missed most: rifle squads first, then the trades.
func _tick_posting(dt: float) -> void:
	st["post_in"] = float(st["post_in"]) - dt
	if float(st["post_in"]) > 0.0 or not bool(st["auto_post"]):
		return
	st["post_in"] = POST_EVERY_SEC
	var ready := Formations.waiting(sim.entities).filter(func(m: Dictionary) -> bool: return m["controller"] == "AI" and m.get("job", {}).get("do", "") != "watch")
	if ready.is_empty():
		return
	var to := neediest(sim.entities, sim.squads)
	if to.is_empty():
		return
	Formations.post(ready[0], sim.entities, to)
	if Formations.is_line(to):
		sim.assign_slots(to)
	changed.emit()

static func neediest(entities: Dictionary, squads: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var worst := 1.0
	for squad in squads.values():
		if squad["faction"] != "friendly" or squad["id"] == Formations.CAMP:
			continue
		var full := Formations.full_strength(squad)
		var share := Formations.men_of(entities, squad["id"]).size() / maxf(1.0, full) + (0.0 if Formations.is_line(squad) else 0.2)
		if share < worst:
			worst = share
			best = squad
	return best

## A man back from hospital goes to his old squad if it has room, otherwise to camp.
func take_back(man: Dictionary) -> void:
	var squad: Dictionary = sim.squads.get(man["squad"], {})
	if squad.is_empty() or sim.get_squad_members(man["squad"]).size() >= Formations.full_strength(squad):
		_to_camp(man)

# ------------------------------------------------------------------ lorries and guns

func lorries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ent in sim.entities.values():
		if ent["kind"] == "truck" and not ent.has("convoy"):
			out.append(ent)
	return out

func guns() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ent in sim.entities.values():
		if ent["kind"] == "artillery":
			out.append(ent)
	return out

func lorry_problem() -> String:
	if lorries().size() >= lorry_limit():
		return "Nowhere to keep it. Build a vehicle garage."
	if trade("supply").size() < lorries().size():
		return "Nobody to drive it. Fill up the supply section."
	return _price_problem(LORRY_PRICE)

func gun_problem() -> String:
	if guns().size() >= gun_limit():
		return "Nowhere to put it. Build a gun position."
	if Formations.waiting(sim.entities).size() < GUN_CREW:
		return "Needs %d trained men in camp for the crew." % GUN_CREW
	return _price_problem(GUN_PRICE)

func _price_problem(price: Dictionary) -> String:
	for kind in price:
		if store_total(kind) < int(price[kind]):
			return "Costs %s." % Stores.describe(price)
	return ""

## A lorry from Division, paid for in stores. It drives in on the main road like any other.
func order_lorry() -> String:
	var problem := lorry_problem()
	if not problem.is_empty() or not _pay(LORRY_PRICE):
		return problem
	var at := SectorLayout.road_point(SectorLayout.road_project(Vector2(SupplySim.CONVOY_ENTRY_X, 0.0)))
	var id := _unit_id("logi_truck_")
	var truck := SupplySim.make_truck(id, "%s %s" % [EraLoader.truck_name(), id.get_slice("_", 2)], at, sim.terrain.height_at(at.x, at.y))
	truck["home"] = _parking(lorries().size())
	sim.entities[id] = truck
	sim.vehicle_joined.emit(id)
	changed.emit()
	return "A lorry is on its way from Division."

func _unit_id(prefix: String) -> String:
	var n := 2
	while sim.entities.has("%s%d" % [prefix, n]):
		n += 1
	return "%s%d" % [prefix, n]

func _parking(i: int) -> Vector2:
	var at := SectorLayout.TRUCK_YARD + Vector2(-7.0 * i, -6.0)
	var garages: Array = buildings.values().filter(func(b: Dictionary) -> bool: return b["kind"] == "garage" and Buildings.standing(b))
	if not garages.is_empty():
		var g: Dictionary = garages[(i - 1) / 2 % garages.size()]
		at = (g["pos"] as Vector2) + Vector2(-3.0 + 6.0 * (i % 2), 9.0).rotated(-float(g["yaw"]))
	return at

## After headquarters has moved, lorries and extra guns stand where they belong here, or by the yard.
func park_vehicles() -> void:
	var i := 0
	for truck in lorries():
		if truck["id"] != "logi_truck_1":
			i += 1
			truck["home"] = _parking(i)
			truck["pos"] = Vector3(truck["home"].x, sim.terrain.height_at(truck["home"].x, truck["home"].y), truck["home"].y)
			truck.erase("errand")
	i = 0
	for gun in guns():
		if gun["id"] == "gun_105mm_1":
			continue
		i += 1
		var spots: Array = buildings.values().filter(func(b: Dictionary) -> bool: return b["kind"] == "gun_position" and Buildings.standing(b))
		var spot: Vector2 = spots[i - 1]["pos"] if i <= spots.size() else SectorLayout.GUN_PIT + Vector2(3.0, 12.0 * i)
		gun["home"] = spot
		gun["pos"] = Vector3(spot.x, sim.terrain.height_at(spot.x, spot.y), spot.y)
		gun["target"] = Vector2.INF
		for squad in sim.squads.values():
			if squad.get("gun", "") == gun["id"]:
				squad["target"] = spot

func order_gun() -> String:
	var problem := gun_problem()
	if not problem.is_empty() or not _pay(GUN_PRICE):
		return problem
	var id := _unit_id("gun_105mm_")
	var spots: Array = buildings.values().filter(func(b: Dictionary) -> bool: return b["kind"] == "gun_position" and Buildings.standing(b))
	var spot: Vector2 = spots[mini(guns().size() - 1, spots.size() - 1)]["pos"]
	var gun: Dictionary = sim.make_gun(id, spot)
	gun["home"] = spot
	sim.entities[id] = gun
	var title := "%s Gunners" % Formations.ordinal(int(id.get_slice("_", 2)))
	var crew: Dictionary = sim.make_squad(Formations.id_of(title), title, "friendly", spot)
	crew["branch"] = "gunners"
	crew["want"] = GUN_CREW
	crew["next_number"] = 0
	crew["gun"] = id
	sim.squads[crew["id"]] = crew
	for man in Formations.waiting(sim.entities).slice(0, GUN_CREW):
		Formations.post(man, sim.entities, crew)
	sim.vehicle_joined.emit(id)
	changed.emit()
	return "%s has a howitzer now." % title

## A gun fires only while two of its crew are on their feet. The first gun has the battery's own men.
func gun_is_crewed(gun_id: String) -> bool:
	for squad in sim.squads.values():
		if squad.get("gun", "") == gun_id:
			return sim.get_squad_members(squad["id"]).size() >= 2
	return true

# ------------------------------------------------------------------ hospital

func patients() -> int:
	var n := 0
	for bed in sim.infantry.aid_station:
		n += int(bool(bed.get("here", false)))
	return n

func hospital() -> Dictionary:
	for b in buildings.values():
		if b["kind"] == "hospital" and Buildings.standing(b) and staffed(b):
			return b
	return {}

## Takes a stretcher case in if there is a bed, a medic and a dressing for him.
func admit() -> bool:
	return active and not hospital().is_empty() and patients() < total(st, "patients") and sim.draw_crate("friendly", "medical")

# ------------------------------------------------------------------ time

func tick(dt: float) -> void:
	if not active:
		return
	crews.tick(dt)
	_accum += dt
	if _accum < 1.0:
		return
	var step := _accum
	_accum = 0.0
	_tick_recruiting(step)
	_tick_training(step)
	_tick_posting(step)
	_tick_functions(step)
	_tick_raids(step)
	_tick_crowding(step)

func _tick_functions(dt: float) -> void:
	for b in buildings.values():
		if not Buildings.standing(b):
			continue
		match String(b["kind"]):
			"watchtower":
				_keep_watch(b)
			"workshop":
				if staffed(b):
					_run_shop(b, dt)
			"hospital":
				if staffed(b):
					_heal_near(b, dt)

func _run_shop(b: Dictionary, dt: float) -> void:
	for truck in lorries():
		if float(truck.get("stopped_sec", 0.0)) > 0.0:
			truck["stopped_sec"] = maxf(0.0, float(truck["stopped_sec"]) - dt * 2.0)
	if int(GameState.forward["heavy"]) >= (sim.supply.policy["heavy"] as Vector2i).y + 4:
		return
	b["work"] = float(b["work"]) + dt * minf(1.5, trade("mechanics").size() * 0.75)
	if float(b["work"]) < SHOP_SEC:
		return
	if not sim.draw_crate("friendly", "construction", b["pos"]):
		return
	b["work"] = 0.0
	GameState.forward["heavy"] = int(GameState.forward["heavy"]) + 1
	if sim.theatre != null:
		sim.theatre.count("made")
	sim.logistics_updated.emit()

func _heal_near(b: Dictionary, dt: float) -> void:
	for ent in sim.entities.values():
		if ent["kind"] == "infantry" and ent["faction"] == "friendly" and ent["status"] == "ok" and float(ent["health"]) < 100.0 and Buildings.distance(b, Vector2(ent["pos"].x, ent["pos"].z)) < HEAL_REACH_M:
			ent["health"] = minf(100.0, float(ent["health"]) + HEAL_PER_SEC * dt)

func guard_of(b: Dictionary) -> Dictionary:
	for ent in sim.entities.values():
		if ent.get("job", {}).get("at", "") == b["id"] and ent["job"]["do"] == "watch" and ent["status"] == "ok" and Buildings.distance(b, Vector2(ent["pos"].x, ent["pos"].z)) < 4.0:
			return ent
	return {}

## A man up there sees over hedges. What he sees still has to be reported like anything else (D12).
func _keep_watch(b: Dictionary) -> void:
	var guard := guard_of(b)
	if guard.is_empty():
		return
	var at: Vector2 = b["pos"]
	var eye := Vector3(at.x, sim.terrain.base_height_at(at.x, at.y) + WATCH_EYE_M, at.y)
	var reach := WATCH_M * EraLoader.sight(GameState.sim_seconds)
	for foe in sim.entities.values():
		if foe["kind"] == "infantry" and foe["faction"] == "enemy" and foe["status"] == "ok" and eye.distance_to(foe["pos"]) < reach and sim.terrain.has_line_of_sight(eye, sim.infantry.eye_pos(foe), sim.smokes):
			sim.report_contact(guard, foe)

## Enemy soldiers next to a building with none of ours about wreck it.
func _tick_raids(dt: float) -> void:
	for b in buildings.values():
		if float(b["progress"]) <= 0.0:
			continue
		var theirs := 0
		var ours := 0
		for ent in sim.entities.values():
			if ent["kind"] != "infantry" or ent["status"] != "ok" or ent["id"] == "hq_commander":
				continue
			if Buildings.distance(b, Vector2(ent["pos"].x, ent["pos"].z)) < 14.0:
				theirs += int(ent["faction"] == "enemy")
				ours += int(ent["faction"] == "friendly")
		if theirs > 0 and ours == 0:
			_hurt(b, dt * 0.012 * theirs)

## Men without a bed sleep badly and lose heart.
func _tick_crowding(dt: float) -> void:
	var short := men_on_strength(sim.entities) - beds()
	st["crowded_sec"] = float(st["crowded_sec"]) + dt if short > 0 else 0.0
	if short <= 0:
		return
	for man in Formations.men_of(sim.entities, Formations.CAMP):
		sim.infantry.shift_morale(man, -0.0002 * dt)
	if float(st["crowded_sec"]) >= 120.0:
		st["crowded_sec"] = -480.0
		GameState.post_radio("Camp", "%d men have no bed. We need more tents." % short, "LOGI", SectorLayout.grid_ref(SectorLayout.HQ))

# ------------------------------------------------------------------ the same, in a sector nobody is watching

const AFAR_HANDS: float = 0.45 # assumption: share of their time men spend building once walking is taken off

## Keeps a base going on its snapshot: the same crates, labour, beds and recruits as in the live sector,
## without the walking. `raise` makes a new record: Callable(snapshot) -> Dictionary.
static func tick_afar(snap: Dictionary, dt: float, th: TheatreSim) -> void:
	var state: Dictionary = snap.get("base", {})
	if not bool(state.get("active", false)):
		return
	var ents: Dictionary = snap["entities"]
	var squads: Dictionary = snap["squads"]
	_build_afar(snap, state, ents, squads, dt)
	state["draft_in"] = float(state["draft_in"]) - dt
	if float(state["draft_in"]) <= 0.0:
		state["draft_in"] = DRAFT_SEC
		var strength := men_on_strength(ents)
		var kept := keepable(int(snap["rear"]["rations"]) + int(snap["front"]["rations"]), int(snap["rear"]["small_arms"]) + int(snap["front"]["small_arms"]), int(state.get("rifles", 0)), strength)
		var n := mini(mini(mini(th.afar_share() - strength, Deployment.SEATS), beds_of(state) - strength), mini(int(th.manpower["friendly"]), kept))
		if float(th.morale["friendly"]) >= 0.25:
			for _i in range(maxi(0, n)):
				th.manpower["friendly"] = float(th.manpower["friendly"]) - 1.0
				var man: Dictionary = th.sim.base.new_man(Vector2.ZERO)
				man["squad"] = Formations.CAMP
				man["stage"] = "training"
				man["stage_sec"] = PROCESS_SEC + TRAIN_SEC
				ents[man["id"]] = man
				th.count("recruits")
	for man in Formations.men_of(ents, Formations.CAMP):
		if man.get("stage", "ready") == "ready":
			continue
		man["stage_sec"] = float(man["stage_sec"]) - dt * (2.0 if Buildings.count(state["buildings"], "training") > 0 else 1.0)
		if float(man["stage_sec"]) <= 0.0 and _arm(state, _draw_afar.bind(snap, "small_arms")):
			man["stage"] = "ready"
			man["display_name"] = "Rifleman %s" % man["person"]
	if bool(state["auto_post"]):
		for man in Formations.waiting(ents).slice(0, 3):
			var to := neediest(ents, squads)
			if to.is_empty():
				break
			Formations.post(man, ents, to)

static func _draw_afar(snap: Dictionary, kind: String) -> bool:
	for key in ["front", "rear"]:
		if int(snap[key].get(kind, 0)) > 0:
			snap[key][kind] = int(snap[key][kind]) - 1
			return true
	return false

static func _build_afar(snap: Dictionary, state: Dictionary, ents: Dictionary, squads: Dictionary, dt: float) -> void:
	var hands := 0
	for squad in squads.values():
		if Formations.branch(squad) == "engineers":
			hands += Formations.men_of(ents, squad["id"]).size()
	var effort := hands * dt * AFAR_HANDS
	for b in state["buildings"].values():
		if effort <= 0.0:
			return
		if bool(b["built"]) and float(b["integrity"]) >= REPAIR_BELOW:
			continue
		while wants(b) > 0 and _draw_afar(snap, "construction"):
			if bool(b["built"]):
				b["patch"] = float(b["patch"]) + REPAIR_PER_CRATE
			else:
				b["crates_in"] = int(b["crates_in"]) + 1
		if workable(b):
			put_labour(b, effort)
			return

## What the bases behind a front still add to it, for as long as we hold the ground they stand on.
static func behind(buildings_list: Array) -> Dictionary:
	var out: Dictionary = {}
	for others in buildings_list:
		for what in REAR_SHARE:
			out[what] = int(out.get(what, 0)) + Buildings.total(others, what)
	return out
