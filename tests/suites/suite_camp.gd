extends RefCounted
## Building up an army from a small camp (docs/11): construction by crews, recruits, formations, stores,
## buildings that do something, other fronts, saves, and the limits that hold it all back.

const PATH: String = "user://test_base/campaign.sqlite"

const KIT: Dictionary = {"Machine Gunner": 1, "Medic": 1} # what these tests hand out

var _sim: Node
var _gs: Node

func run(t: SceneTree) -> void:
	_sim = t.root.get_node("SectorSim")
	_gs = t.root.get_node("GameState")
	var brains: Node = t.root.get_node("AIDirector")
	brains.enabled = false # these are rules of the camp, not of the battle
	_test_opening(t)
	_test_sites(t)
	_test_construction(t)
	_test_lorry_brings_materials(t)
	_test_recruits(t)
	_test_no_recruits(t)
	_test_formations(t)
	_test_platoons(t)
	_test_functions(t)
	_test_vehicles(t)
	_test_damage(t)
	_test_saves(t)
	_test_other_fronts(t)
	_test_fronts_hold(t)
	_test_moving_on(t)
	_test_enemy_grows(t)
	_test_marches(t)
	brains.enabled = true
	_test_unknown_enemy(t)
	_test_first_hands(t)
	_test_first_trip(t)
	_test_any_size(t)
	_test_strain(t)
	_test_asking(t)
	_test_quiet_hours(t)
	_test_enemy_plan(t)
	_test_old_opening(t)
	_sim.theatre = null
	SectorLayout.use(SectorLayout.NORMANDY)
	_sim.start_new_sector()

func _open(quiet: float = 48.0) -> BaseSim:
	_sim.start_campaign(5, "europe_farmland", {"opening": "outpost", "quiet_hours": quiet})
	_gs.set_mode(_gs.Mode.MAP_TABLE)
	for branch in ["line", "engineers", "supply"]: # what a player might make of his first thirteen men
		_sim.base.found(branch, {"line": 6, "engineers": 4, "supply": 3}[branch], KIT if branch == "line" else {})
	for man in Formations.waiting(_sim.entities): # and nobody left over
		_sim.entities.erase(man["id"])
	var alpha: Dictionary = _sim.squads["alpha"]
	alpha["target"] = _sim.line_post("friendly", 0)
	_sim.assign_slots(alpha)
	for man in _sim.get_squad_members("alpha"):
		man["pos"] = man["order_target"]
	_sim.theatre.tally.erase("formations")
	_gs.forward["small_arms"] += 1
	_gs.forward["heavy"] += 1
	_gs.forward["medical"] += 1
	return _sim.base

func _step(seconds: float, dt: float = 0.5) -> void:
	for _i in range(int(seconds / dt)):
		_gs.sim_seconds += dt * _gs.CLOCK_SEC_PER_SECTOR_SEC
		_sim.step_simulation(dt)

func _stand(kind: String, near: Vector2 = Vector2(-45, 15)) -> Dictionary:
	var b: Dictionary = _sim.base.place(kind, _sim.base.free_spot(kind, near))
	b["crates_in"] = b["crates_need"]
	b["built"] = true
	b["progress"] = 1.0
	if Buildings.KINDS[kind].has("store"):
		b["stock"] = Stores.empty()
	return b

func _men(n: int) -> void:
	for i in range(n):
		var man: Dictionary = _sim.base.new_man(SectorLayout.HQ + Vector2(-14.0 - i, 12.0))
		_sim.entities[man["id"]] = man

func _test_opening(t: SceneTree) -> void:
	var base := _open()
	t.check(_sim.squad_ids("friendly").size() == 1 and _sim.count_fit("friendly") == 13, "docs/11: only the units the player formed are there")
	t.check(base.trade("engineers").size() == 4 and base.trade("supply").size() == 3, "docs/11: four engineers and three carriers are there to start with")
	t.check(Buildings.count(base.buildings, "depot") == 1 and base.buildings.size() == 1, "docs/11: one small dump, and nothing else is built")
	t.check(_sim.supply.enabled and int(_sim.reserves["friendly"]) == 0, "docs/11: no reserve of ready men is handed out")
	for id in _sim.theatre.contested_ids():
		if id != _sim.theatre.active_id:
			var snap: Dictionary = _sim.theatre.sectors[id]["state"]
			t.check(BaseSim.men_on_strength(snap["entities"]) in range(8, 33) and bool(snap["base"]["active"]), "docs/11: the front at %s starts as small" % id)
	for kind in Buildings.KINDS:
		t.check(not String(Buildings.KINDS[kind]["about"]).is_empty() and Buildings.crates_for(kind, 40.0) > 0 and Buildings.labour_for(kind, 40.0) > 0.0, "docs/11: %s costs materials and labour" % kind)
	for group in Buildings.GROUPS:
		t.check(Buildings.of_group(group[0]).size() <= 7, "D16: buildings for %s fit on the number keys" % group[0])

func _test_sites(t: SceneTree) -> void:
	var base := _open()
	t.check(not base.site_problem("tent", SectorLayout.HQ).is_empty(), "docs/11: nothing goes up on top of headquarters")
	t.check(base.site_problem("tent", SectorLayout.road_point(300.0)) == "Keep the road clear.", "docs/11: the road stays clear")
	t.check(not base.site_problem("tent", Vector2(5000, 0)).is_empty(), "docs/11: nothing off the map")
	var spot := base.free_spot("barracks", Vector2(-45, 15))
	var b := base.place("barracks", spot)
	t.check(not b.is_empty() and not bool(b["built"]) and float(b["progress"]) == 0.0, "docs/11: marking a building only marks it")
	t.check(base.site_problem("tent", spot).contains("Too close"), "docs/11: two buildings can't share ground")
	t.check(base.beds() == Buildings.HQ_BEDS, "docs/11: an unfinished barracks has no beds")
	_sim.perceived_contacts["x"] = {"reported_pos": Vector3(-200, 0, 100), "observed_sim_sec": _gs.sim_seconds}
	t.check(base.site_problem("tent", Vector2(-200, 100)) != "", "D12: not next to a reported enemy")
	_sim.perceived_contacts.clear()
	t.check(not base.site_problem("road", Vector2(-50, 60), Vector2(-48, 60)).is_empty(), "docs/11: a road needs some length")
	var said := base.remove(b["id"])
	t.check(said.contains("taken down") and not base.buildings.has(b["id"]), "docs/11: a project can be called off")

func _test_construction(t: SceneTree) -> void:
	var base := _open()
	var before := base.materials()
	var b := base.place("tent", base.free_spot("tent", Vector2(-40, 10)))
	var carried := false
	var building := 0
	var walked := 0.0
	var last: Array = base.trade("engineers").map(BaseCrews.at)
	var ticks := 0
	while not bool(b["built"]) and ticks < 1200:
		ticks += 1
		_step(0.5)
		var now: Array = base.trade("engineers").map(BaseCrews.at)
		for i in range(now.size()):
			walked += (now[i] as Vector2).distance_to(last[i])
		last = now
		var at_work := 0
		for m in _sim.entities.values():
			carried = carried or (m["kind"] == "infantry" and m.get("carrying", "") == "construction")
			at_work += int(m.get("digging", false))
		building = maxi(building, at_work)
	t.check(bool(b["built"]), "criterion 3: the crew finishes tents by itself (%.0f s)" % (ticks * 0.5))
	t.check(ticks * 0.5 > 30.0, "criterion 3: building takes time")
	t.check(carried and walked > 20.0, "criterion 3: men walk to the dump and carry the materials (%.0f m)" % walked)
	t.check(building >= 2, "criterion 8: several men are seen working at once")
	t.check(base.materials() <= before - 2 + 8, "criterion 7: the crates come out of the stores")
	t.check(base.beds() == Buildings.HQ_BEDS + 6, "criterion 6: finished tents have beds")
	# No materials anywhere: the site waits and says why
	for d in base.dumps():
		d["stock"]["construction"] = 0
	_sim.theatre.convoys.clear()
	var second := base.place("barracks", base.free_spot("barracks", Vector2(-40, 10)))
	_step(60.0)
	t.check(not bool(second["built"]) and second["held"] == "waiting for materials", "criterion 10: without materials nothing is built")
	for m in base.trade("engineers") + base.trade("supply"):
		m["status"] = "dead"
	_step(5.0)
	t.check(second["held"] == "nobody to build it", "criterion 10: without men nothing is built")

func _test_lorry_brings_materials(t: SceneTree) -> void:
	var base := _open()
	for b in base.buildings.values():
		b["stock"]["construction"] = 0
	_gs.forward["construction"] = 0
	_gs.backline["construction"] = 12
	_gs.forward["small_arms"] = 0 # the front is short too, and must not have the lorry to itself
	var site := base.place("command", base.free_spot("command", Vector2(-40, 10)))
	var errand := false
	for _i in range(400):
		_step(1.0)
		errand = errand or _sim.entities["logi_truck_1"].has("errand")
		if int(site["crates_in"]) >= 2:
			break
	t.check(errand and int(site["crates_in"]) >= 2, "criterion 7: the lorry brings materials from the rear when none are near")

func _test_recruits(t: SceneTree) -> void:
	var base := _open()
	var pool: float = _sim.theatre.manpower["friendly"]
	_stand("tent")
	_stand("tent")
	_stand("training", Vector2(-60, 40))
	var men := BaseSim.men_on_strength(_sim.entities)
	var lorry := false
	var stages: Dictionary = {}
	for _i in range(700):
		_step(1.0)
		for ent in _sim.entities.values():
			lorry = lorry or ent.has("draft")
			if ent.has("stage"):
				stages[ent["stage"]] = true
		if stages.has("ready"):
			break
	t.check(lorry, "criterion 4: recruits come in on a lorry")
	t.check(stages.has("arriving") and stages.has("training") and stages.has("ready"), "criterion 4: they sign on, train and are then ready")
	t.check(BaseSim.men_on_strength(_sim.entities) > men and float(_sim.theatre.manpower["friendly"]) < pool + 12.0, "criterion 4: the army has grown, and the country has fewer men left")
	_step(900.0, 1.0)
	t.check(base.free_beds() >= 0, "criterion 10: never more recruits than beds")
	var ids: Dictionary = {}
	for ent in _sim.entities.values():
		ids[ent["id"]] = true
	t.check(ids.size() == _sim.entities.size(), "D10: every man has his own id")

func _test_no_recruits(t: SceneTree) -> void:
	var base := _open()
	t.check(base.recruit_problem().is_empty(), "docs/11: at the start there is room for a few")
	_men(8)
	t.check(base.recruit_problem().contains("bed"), "criterion 10: no beds, no recruits")
	_stand("barracks")
	t.check(base.recruit_problem().is_empty(), "criterion 6: a barracks makes room")
	base.st["ask"] = 0
	t.check(base.recruit_problem().contains("nobody"), "docs/11: the player can close the camp")
	base.st["ask"] = BaseSim.ASK_ALL
	_sim.theatre.manpower["friendly"] = 0.0
	t.check(base.recruit_problem().contains("no more men"), "criterion 10: the country can run out of men")
	_sim.theatre.manpower["friendly"] = 50.0
	for d in base.dumps():
		d["stock"]["rations"] = 0
	t.check(base.recruit_problem().contains("food"), "criterion 10: nobody comes where there is no food")

func _test_formations(t: SceneTree) -> void:
	var base := _open()
	base.st["auto_post"] = false
	t.check(not base.found_problem(6, KIT).is_empty(), "criterion 5: no squad without men")
	_men(40)
	_gs.forward["heavy"] += 6
	_gs.forward["medical"] += 6
	var guns := base.store_total("heavy")
	var first := base.found("line", 6, KIT)
	t.check(not first.is_empty() and _sim.get_squad_members(first).size() == 6 and base.store_total("heavy") == guns - 1, "criterion 5: six waiting men and their kit make a squad")
	t.check(_sim.get_squad_members(first).any(func(m: Dictionary) -> bool: return m["role"] == "Squad Leader") and _sim.get_squad_members(first).any(func(m: Dictionary) -> bool: return m["role"] == "Machine Gunner"), "criterion 5: a new squad has a leader and a machine gunner")
	_stand("command")
	for _i in range(3):
		t.check(not base.found("line", 6, KIT).is_empty(), "criterion 1 and 12: more squads can be founded")
	t.check(_sim.squad_ids("friendly").size() == 5, "criterion 1: the army is past the size it began with")
	var names: Dictionary = {}
	var all: Array = base.squad_names().filter(func(n: String) -> bool: return n != "Camp")
	for n in all:
		names[n] = true
	t.check(names.size() == all.size(), "docs/11: no two squads in the war share a name")
	_sim.issue_squad_order(first, "ADVANCE", SectorLayout.MID_NORTH)
	_step(40.0)
	t.check(_sim.squads[first]["order"] == "ADVANCE", "criterion 5: a founded squad takes orders like any other")
	var medics := base.found("medical", 3)
	t.check(base.trade("medical").size() >= 2 and not _sim.squad_ids("friendly").has(medics), "criterion 5: a specialised team is founded, outside the line")
	var man: Dictionary = _sim.get_squad_members(first)[3]
	base.transfer(man["id"], "alpha")
	t.check(man["squad"] == "alpha", "criterion 5: a man can be moved to another squad")
	base.appoint(man["id"])
	t.check(_sim.get_squad_leader("alpha")["id"] == man["id"] and _sim.get_squad_members("alpha").filter(func(m: Dictionary) -> bool: return m["role"] == "Squad Leader").size() == 1, "criterion 5: he can be given the squad")
	var fit := BaseSim.men_on_strength(_sim.entities)
	base.disband(first)
	t.check(not _sim.squads.has(first) and BaseSim.men_on_strength(_sim.entities) == fit, "criterion 5: breaking up a squad loses nobody")
	_step(30.0)
	base.st["auto_post"] = true
	_sim.get_squad_members("alpha")[1]["status"] = "dead"
	_men(1)
	var had: int = _sim.get_squad_members("alpha").size()
	for m in _sim.get_squad_members("alpha").slice(0, 2):
		m["status"] = "dead"
	_step(40.0)
	t.check(_sim.get_squad_members("alpha").size() > had - 2, "criterion 4: waiting men are sent where they are missed")

func _test_platoons(t: SceneTree) -> void:
	var base := _open()
	_men(14)
	t.check(base.set_platoon("alpha", 1).contains("command post"), "docs/11: a platoon needs a command post")
	_stand("command")
	var second := base.found("line", 6, KIT)
	base.set_platoon("alpha", 1)
	base.set_platoon(second, 1)
	t.check(base.platoon(1).size() == 2, "criterion 5: squads form a platoon")
	base.set_platoon(second, 0)
	t.check(base.platoon(1).size() == 1, "criterion 5: and leave it again")

func _test_functions(t: SceneTree) -> void:
	var base := _open()
	base.st["auto_post"] = false
	_men(12)
	t.check(not base.admit(), "criterion 6: without a hospital the wounded go to the rear")
	_stand("hospital")
	t.check(not base.admit(), "criterion 6: a hospital without medics treats nobody")
	base.found("medical", 3)
	t.check(base.admit(), "criterion 6: with medics it takes a man in")
	var usual: float = _sim.comms_latency_sec()
	_stand("signals")
	t.check(_sim.comms_latency_sec() < usual, "criterion 6: a signals post shortens the way of an order")
	_stand("workshop")
	base.found("mechanics", 2)
	_gs.forward["heavy"] = 0
	var made := false
	for _i in range(600):
		_step(1.0)
		made = made or int(_sim.theatre.tally.get("made", 0)) > 0
	t.check(made, "criterion 6: a workshop turns materials into heavy weapon crates")
	var room := base.shell_room()
	_stand("ammo_store", Vector2(60, 60))
	t.check(base.shell_room() == room + 24, "criterion 6: an ammunition store has room for shells")
	_sim.supply.set_limits("shells", 60, 80)
	t.check((_sim.supply.limits_now()["shells"] as Vector2i).y == base.shell_room() / 2, "criterion 10: the lorry brings no more shells than there is room for")
	var rear := base.rear_room()
	_stand("warehouse", Vector2(-100, 60))
	t.check(base.rear_room() == rear + 90, "criterion 6: a warehouse has room for crates")
	# A dump close to a squad shortens the runner's way
	var alpha: Dictionary = _sim.squads["alpha"]
	alpha["target"] = Vector2(330, 60)
	var far := base.runner_sec(alpha)
	var dump := _stand("depot", Vector2(300, 60))
	dump["stock"]["small_arms"] = 5
	t.check(base.runner_sec(alpha) < far, "criterion 11: a depot near the line shortens the way to it")
	var tower := _stand("watchtower", Vector2(280, 100))
	_step(400.0, 1.0)
	t.check(not base.guard_of(tower).is_empty(), "criterion 6: a man climbs the watchtower")
	var a := Vector2(-60, 90)
	var road := base.place("road", a, a + Vector2(-40, 0))
	if not road.is_empty():
		road["crates_in"] = road["crates_need"]
		base.work_on(road, 9999.0)
		t.check(_sim.terrain.on_track(a + Vector2(-20, 0)), "criterion 6: a finished road is a road to drive on")

func _test_vehicles(t: SceneTree) -> void:
	var base := _open()
	base.st["auto_post"] = false
	_men(8)
	_gs.backline["construction"] = 40
	t.check(base.order_lorry().contains("garage") and base.lorries().size() == 1, "criterion 10: a second lorry needs a garage")
	_stand("garage")
	base.order_lorry()
	t.check(base.lorries().size() == 2, "docs/11: with a garage it comes")
	t.check(base.order_gun().contains("gun position"), "criterion 10: a second gun needs a position")
	_stand("gun_position", Vector2(10, 90))
	base.order_gun()
	t.check(base.guns().size() == 2 and base.gun_is_crewed("gun_105mm_2"), "docs/11: with a position and three men it is manned")
	_step(200.0, 1.0)
	t.check(_sim.entities.has("logi_truck_2") and base.lorries().size() == 2, "docs/11: the new lorry stays")

func _test_damage(t: SceneTree) -> void:
	var base := _open()
	var b := _stand("tent")
	base.on_blast(b["pos"], 1.0)
	t.check(float(b["integrity"]) < 1.0 and base.sites().has(b), "docs/11: a shell damages a building, and it goes on the list of repairs")
	for _i in range(6):
		base.on_blast(b["pos"], 1.0)
	t.check(not bool(b["built"]) and base.beds() == Buildings.HQ_BEDS, "criterion 6: a wrecked building stops working")
	_step(300.0)
	t.check(bool(b["built"]), "criterion 3: the crew puts it up again")

func _plain(state: Dictionary) -> String:
	return var_to_str(state)

func _test_saves(t: SceneTree) -> void:
	var base := _open()
	_men(12)
	_stand("command")
	base.found("line", 6, KIT)
	base.found("medical", 3)
	base.place("barracks", base.free_spot("barracks", Vector2(-40, 10)))
	_step(60.0)
	var state := _plain(base.st)
	var men := BaseSim.men_on_strength(_sim.entities)
	var next: int = _sim.next_man
	var ids: Array = _sim.squads.keys()
	ids.sort()
	DirAccess.make_dir_recursive_absolute("user://test_base")
	var problem: String = CampaignStore._write(CampaignStore.capture(_sim), PATH)
	_open()
	var record: Dictionary = CampaignStore.load_file(PATH)
	var opened := String(record.get("error", ""))
	if opened.is_empty():
		CampaignStore.apply(_sim, record)
	t.check(problem.is_empty() and opened.is_empty(), "D20: a grown camp saves and loads (%s%s)" % [problem, opened])
	var again: Array = _sim.squads.keys()
	again.sort()
	t.check(_plain(_sim.base.st) == state, "criterion 9: every building and project is as it was")
	t.check(BaseSim.men_on_strength(_sim.entities) == men and again == ids and _sim.next_man == next, "criterion 9: so are the men and formations")
	t.check(_sim.theatre.opening == "outpost", "criterion 9: and the rules of the opening")
	for f in DirAccess.get_files_at("user://test_base"):
		DirAccess.remove_absolute("user://test_base/" + f)
	DirAccess.remove_absolute("user://test_base")

func _test_other_fronts(t: SceneTree) -> void:
	_open(400.0)
	var th: TheatreSim = _sim.theatre
	var snap: Dictionary = th.sectors["c2r0"]["state"]
	var before := BaseSim.men_on_strength(snap["entities"])
	for _i in range(5000):
		th.tick(1.0)
	t.check(Buildings.count(snap["base"]["buildings"], "tent") >= 2, "criterion 9: a front you are not at goes on building")
	t.check(BaseSim.men_on_strength(snap["entities"]) > before + 4, "criterion 4: and taking recruits in")
	t.check(BaseSim.men_on_strength(snap["entities"]) <= BaseSim.beds_of(snap["base"]), "criterion 10: within its beds")
	var lines := 0
	for s in snap["squads"].values():
		lines += int(s["faction"] == "friendly" and Formations.is_line(s))
	t.check(lines >= 2, "criterion 1: and founding squads")
	_sim.enter_sector("c2r0", _sim.leave_sector())
	t.check(th.active_id == "c2r0" and _sim.base.active and Buildings.count(_sim.base.buildings, "tent") >= 2, "D10: headquarters arrives in the same camp")
	var apart := true
	for a in _sim.base.buildings.values():
		for b in _sim.base.buildings.values():
			apart = apart and (a["id"] == b["id"] or (a["pos"] as Vector2).distance_to(b["pos"]) > 6.0)
	t.check(apart, "docs/11: its buildings stand on ground of their own")
	_step(20.0)

## Nobody helps the other fronts for a day and a half: they may give ground, but don't fall apart, and
## they leave men at home for the player.
func _test_fronts_hold(t: SceneTree) -> void:
	for war in [1, 12]:
		_sim.start_campaign(war, "europe_farmland", {"opening": "outpost", "tension": 3.0})
		var th: TheatreSim = _sim.theatre
		for _i in range(36 * 80):
			th.tick(3.0)
		t.check(th.result.is_empty() and mini(th.front_col[0], th.front_col[2]) >= 1, "docs/11: in war %d the other fronts hold by themselves (%s %s)" % [war, th.front_col, th.result])
		t.check(float(th.manpower["friendly"]) >= 20.0, "docs/11: and don't empty the depots (%d men left)" % int(th.manpower["friendly"]))

func _test_moving_on(t: SceneTree) -> void:
	var base := _open()
	_men(8)
	_stand("barracks")
	_stand("warehouse", Vector2(-100, 60))
	base.found("line", 6, KIT)
	var th: TheatreSim = _sim.theatre
	th.capture("c2r1", "friendly")
	_sim.enter_sector("c3r1", _sim.leave_sector())
	base = _sim.base
	t.check(th.active_id == "c3r1" and base.active, "docs/11: the army sets up again further on")
	t.check(base.trade("engineers").size() >= 3 and _sim.squads.has(Formations.CAMP), "criterion 9: engineers and camp come along")
	t.check(_sim.squad_ids("friendly").size() == 2, "criterion 9: so does every squad")
	t.check(th.sectors["c2r1"]["state"]["base"]["buildings"].size() >= 3, "criterion 9: what was built stands where it was built")
	_step(100.0, 1.0)
	t.check(base.rear_room() > Buildings.REAR_ROOM and base.beds() > Buildings.HQ_BEDS, "criterion 11: a base behind the front still serves it")
	t.check(_sim.squad_ids("enemy").size() >= 3, "docs/11: deeper in, the enemy has a garrison waiting")
	th.capture("c3r1", "enemy")
	_sim.enter_sector("c2r1", _sim.leave_sector())
	t.check(Buildings.count(_sim.base.buildings, "barracks") == 1, "criterion 9: falling back, we find our own camp again")

func _test_enemy_grows(t: SceneTree) -> void:
	_open(400.0)
	var th: TheatreSim = _sim.theatre
	var first: int = _sim.count_fit("enemy") + int(_sim.reserves["enemy"])
	var pool: float = th.manpower["enemy"]
	for _i in range(4000):
		th.tick(1.0)
	t.check(_sim.count_fit("enemy") + int(_sim.reserves["enemy"]) > first, "docs/11: the enemy builds up as well")
	t.check(th._enemy_men(th.active_id) <= int(th.enemy_camps[th.active_id]["beds"]), "docs/11: within his own beds (%d men)" % th._enemy_men(th.active_id))
	t.check(float(th.manpower["enemy"]) < pool + 80.0, "docs/11: and out of his own country's men")

func _test_marches(t: SceneTree) -> void:
	var base := _open()
	_men(6)
	var id := base.found("line", 6, KIT)
	var th: TheatreSim = _sim.theatre
	t.check(not th.send_squad(id, "c0r0").contains("two hours"), "docs/11: squads are sent to the front only")
	t.check(th.send_squad(id, "c2r0").contains("two hours") and not _sim.squads.has(id), "docs/11: a squad can be sent to another front")
	for _i in range(500):
		th.tick(1.0)
	t.check(th.marches.is_empty() and th.sectors["c2r0"]["state"]["squads"].has(id), "docs/11: and gets there after a march")
	t.check(not th.send_squad("alpha", "c2r0").contains("two hours"), "docs/11: the last squad can't be sent away")

## With every brain running, as in the real game.
func _test_quiet_hours(t: SceneTree) -> void:
	_open(2.0)
	var shots := [0]
	var count := func(_shot: Dictionary) -> void: shots[0] += 1
	_sim.shot_fired.connect(count)
	_step(470.0, 0.25)
	_sim.shot_fired.disconnect(count)
	t.check(shots[0] == 0 and _sim.squad_ids("enemy").all(func(id: String) -> bool: return _sim.squads[id]["order"] == "HOLD"), "docs/11: nobody starts anything during the quiet hours (%d shots)" % shots[0])
	_step(260.0, 0.25)
	t.check(_sim.squads.values().any(func(q: Dictionary) -> bool: return q["faction"] == "enemy" and q["order"] != "HOLD"), "docs/11: and the enemy comes once they are over")

## The enemy commander leads as many squads as he has.
func _test_enemy_plan(t: SceneTree) -> void:
	_open(0.0)
	for i in range(3):
		_sim.reinforce_enemy(["east_%d" % (20 + i), "East-%d" % (20 + i)])
	_sim.enemy_plan = {"next_move": 0.0, "probes": 9, "next_mortar": 9999.0, "since": 0.0}
	var boss := EnemyCommander.new()
	boss.tick(4.0)
	t.check(boss.phase == EnemyCommander.Phase.ASSAULT, "docs/11: with five squads he goes over to the attack")
	var spots: Dictionary = {}
	for id in _sim.squad_ids("enemy"):
		var to: Vector2 = _sim.get_pending_order(id).get("target", _sim.squads[id]["target"])
		spots[to.snappedf(1.0)] = true
	t.check(spots.size() == _sim.squad_ids("enemy").size(), "docs/11: and every squad has its own way in")

## The player is given men, not units, and an enemy nobody can describe to him.
func _test_unknown_enemy(t: SceneTree) -> void:
	var makeup: Dictionary = {}
	var where: Dictionary = {}
	var tempers: Dictionary = {}
	var starts: Array[float] = []
	var empty_town := 0
	for war in range(24):
		_sim.start_campaign(100 + war, "europe_farmland", {"opening": "outpost", "tension": 3.0})
		var sizes: Array[int] = []
		for id in _sim.squad_ids("enemy"):
			sizes.append(_sim.get_squad_members(id).size())
			where[(_sim.squads[id]["home"] as Vector2).snappedf(40.0)] = true
		empty_town += int(EnemyForce.homes_of(_sim.squads).all(func(p: Vector2) -> bool: return p.distance_to(SectorLayout.VILLAGE) > 60.0))
		t.check(_sim.count_fit("enemy") > 0 and _sim.count_fit("enemy") <= 2 * Deployment.SEATS, "docs/11: in war %d he has no more men than his lorries carried (%s)" % [war, sizes])
		makeup[str(sizes)] = true
		tempers[_sim.enemy_plan["temper"]] = true
		starts.append(_sim.quiet_until)
	t.check(makeup.size() >= 12 and where.size() >= 15, "docs/11: no fixed enemy: %d different forces in 24 wars, in %d places" % [makeup.size(), where.size()])
	t.check(empty_town >= 1 and empty_town <= 23, "docs/11: he may or may not hold the town (%d of 24 left it empty)" % empty_town)
	t.check(tempers.size() == EnemyForce.TEMPERS.size() and starts.max() > starts.min() * 4.0, "docs/11: his temper and his first move differ from war to war")
	t.check(_sim.base.formations().is_empty() and Formations.waiting(_sim.entities).size() == Deployment.men(Deployment.USUAL), "docs/11: nobody has sorted our own men")
	t.check(_sim.perceived_contacts.is_empty(), "D12: and nothing of the enemy is on the map")
	for id in _sim.theatre.contested_ids():
		if id != _sim.theatre.active_id:
			t.check(WarWords.front(id).contains("nobody knows"), "D12: the other fronts can't say either until they have met him")
	_sim.start_campaign(100, "europe_farmland", {"opening": "outpost", "tension": 3.0})
	var again := str(EnemyForce.homes_of(_sim.squads))
	_sim.start_campaign(100, "europe_farmland", {"opening": "outpost", "tension": 3.0})
	t.check(str(EnemyForce.homes_of(_sim.squads)) == again, "the same seed gives the same war")

## Men without a unit put up their first tents themselves, more slowly than engineers would.
func _test_first_hands(t: SceneTree) -> void:
	_sim.start_campaign(5, "europe_farmland", {"opening": "outpost", "quiet_hours": 48.0})
	_gs.set_mode(_gs.Mode.MAP_TABLE)
	var tent: Dictionary = _sim.base.place("tent", _sim.base.free_spot("tent", Vector2(-45, 15)))
	_step(420.0)
	t.check(bool(tent["built"]), "docs/11: men in camp build before there are engineers (%d%%)" % int(float(tent["progress"]) * 100.0))

func _war(lift: Dictionary) -> BaseSim:
	_sim.start_campaign(5, "europe_farmland", {"opening": "outpost", "quiet_hours": 48.0, "lift": lift})
	_gs.set_mode(_gs.Mode.MAP_TABLE)
	_sim.base.st["auto_post"] = false
	return _sim.base

## What the player loads is what he has, down to nobody at all.
func _test_first_trip(t: SceneTree) -> void:
	for lift in [{"men": 3, "arms": 1}, {"materials": 4, "food": 2}, {}]:
		var base := _war(lift)
		var came := Deployment.stores(lift)
		t.check(Formations.waiting(_sim.entities).size() == int(lift.get("men", 0)) * Deployment.SEATS and base.formations().is_empty(), "docs/11: the men who came are those on the lorries (%s)" % [lift])
		t.check(base.materials() == came["construction"] and base.store_total("small_arms") == came["small_arms"] and base.store_total("rations") == came["rations"], "docs/11: so are the stores")
		_step(30.0)
		t.check(_sim.sector_result.is_empty(), "docs/11: arriving with few men, or none, is not a defeat (%s)" % [lift])
	var base := _war({"arms": 2, "food": 2})
	_step(700.0)
	t.check(_sim.sector_result.is_empty() and _sim.count_fit("friendly") > 0, "docs/11: recruits come to a camp nobody was brought to (%d)" % _sim.count_fit("friendly"))
	base.st["ask"] = 0
	for ent in _sim.entities.values():
		ent.erase("draft")
	for ent in _sim.entities.values().filter(func(e: Dictionary) -> bool: return e["kind"] == "infantry" and e["faction"] == "friendly" and e["id"] != "hq_commander"):
		_sim.infantry._go_down(ent, true)
	_sim._tick_objective(0.5)
	t.check(_sim.sector_result == "defeat", "D7: the sector is lost when the last man falls and nobody is on the way")
	var th: TheatreSim = _sim.theatre
	t.check(th.left_row == th.capital_row and int(th.sectors[th.fronts_near(th.left_row)[0]]["row"]) == th.left_row, "D7: the nearest place to fall back to is on the same road")
	var lift := {"men": 1, "materials": 5, "arms": 2, "food": 1}
	Deployment.fit(lift, 4)
	t.check(Deployment.lorries(lift) == 4 and int(lift["men"]) == 1, "docs/11: a shorter column leaves stores behind before the only men (%s)" % [lift])

## A unit is as large as the player says, from one man to everybody, and nothing calls it too small or too big.
func _test_any_size(t: SceneTree) -> void:
	var base := _war({"men": 3, "arms": 3, "food": 3})
	var made: Array[String] = []
	for men in [1, 2, 11, 25]:
		made.append(base.found("line", men))
		t.check(not made[-1].is_empty() and _sim.get_squad_members(made[-1]).size() == men and Formations.full_strength(_sim.squads[made[-1]]) == men, "docs/11: a unit of %d can be formed" % men)
	t.check(base.found_problem(10).contains("Only 9"), "docs/11: only the men who are there set the limit")
	var guns := func(id: String) -> int: return _sim.get_squad_members(id).filter(func(m: Dictionary) -> bool: return m["role"] == "Machine Gunner").size()
	t.check(guns.call(made[2]) == 0, "docs/11: nobody has a machine gun that was not issued")
	var heavy := base.store_total("heavy")
	for _i in range(3):
		t.check(base.issue_kit(made[2], "Machine Gunner", 1).is_empty(), "docs/11: the player issues them")
	t.check(guns.call(made[2]) == 3 and base.store_total("heavy") == heavy - 3, "docs/11: a crate each")
	base.issue_kit(made[2], "Machine Gunner", -1)
	t.check(guns.call(made[2]) == 2 and base.store_total("heavy") == heavy - 2, "docs/11: and takes them back")
	t.check(not base.issue_kit(made[0], "Medic", 1).is_empty(), "docs/11: a man alone has no hands free for more")
	base.transfer(Formations.waiting(_sim.entities)[0]["id"], made[0])
	t.check(_sim.get_squad_members(made[0]).size() == 2 and Formations.full_strength(_sim.squads[made[0]]) == 2, "docs/11: posting a man to a unit makes it larger")
	base.transfer(_sim.get_squad_members(made[3])[5]["id"], made[1])
	t.check(Formations.full_strength(_sim.squads[made[3]]) == 24 and Formations.full_strength(_sim.squads[made[1]]) == 3, "docs/11: moving him changes both")
	base.set_strength(made[1], 6)
	base.st["auto_post"] = true
	_step(80.0)
	t.check(_sim.get_squad_members(made[1]).size() == 6, "docs/11: camp fills a unit to the strength that was set")
	for id in made:
		_sim.issue_squad_order(id, "HOLD", SectorLayout.MID_NORTH + Vector2(-60.0, 0.0))
	_step(60.0)
	t.check(made.all(func(id: String) -> bool: return _sim.squads[id]["order"] == "HOLD" and int(_sim.squad_reports[id]["strength"]) == _sim.get_squad_members(id).size()), "docs/11: units of every size take orders and report")

## More units than the posts can direct are allowed, and everybody waits longer for his orders.
func _test_strain(t: SceneTree) -> void:
	var base := _war({"men": 2, "food": 1})
	for _i in range(base.command_reach()):
		base.found("line", 2)
	var usual: float = _sim.comms_latency_sec()
	for _i in range(4):
		t.check(not base.found("line", 2).is_empty(), "docs/11: nothing forbids another unit")
	var strained: float = _sim.comms_latency_sec()
	t.check(strained > usual * 1.5, "docs/11: but orders pile up (%.0f s, then %.0f s)" % [usual, strained])
	_stand("command")
	t.check(_sim.comms_latency_sec() < strained, "criterion 6: a command post takes some of it")
	var posted := base.command_load()
	for id in base.line_squads():
		base.set_platoon(id, 1)
	t.check(base.command_load() == 1 and posted == 6 and is_equal_approx(_sim.comms_latency_sec(), usual), "docs/11: so does putting them under one platoon, however many they are")

## The player says how many he wants. Beds, food, rifles and the country say how many he gets.
func _test_asking(t: SceneTree) -> void:
	var base := _war({"men": 1, "food": 1, "arms": 1})
	_stand("barracks")
	base.st["ask"] = 20
	_step(300.0, 1.0)
	t.check(BaseSim.men_on_strength(_sim.entities) + base.on_the_road() == 20 and base.recruit_problem().contains("20"), "docs/11: he gets the men he asked for and no more (%d)" % (BaseSim.men_on_strength(_sim.entities) + base.on_the_road()))
	t.check(BaseSim.keepable(1, 9, 0, 20) == 4 and BaseSim.keepable(9, 0, 3, 20) == 3 and BaseSim.keepable(0, 9, 0, 20) == 0, "criterion 10: food and rifles limit how many can be kept")
	base.restore({"active": true, "policy": "closed"})
	t.check(int(base.st["ask"]) == 0 and not base.st.has("policy"), "D20: a camp closed in an older save stays closed")

func _test_old_opening(t: SceneTree) -> void:
	_sim.start_campaign(5)
	t.check(not _sim.base.active and _sim.squad_ids("friendly").size() == 2, "D20: campaigns begun under the old rules keep them")
	t.check(not _sim.base.site_problem("tent", Vector2(-40, 10)).is_empty(), "D20: and say so when somebody wants to build")
