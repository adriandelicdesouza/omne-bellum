extends RefCounted
## The three tiers together (D7, D10, D12): made sectors, snapshots, abstract battles, factories and
## convoys, captures, and moving headquarters.

var _sim: Node
var _gs: Node

func run(t: SceneTree) -> void:
	_sim = t.root.get_node("SectorSim")
	_gs = t.root.get_node("GameState")
	_test_made_sectors(t)
	_test_snapshot(t)
	_test_abstract_fire_is_paid_for(t)
	_test_opening(t)
	_test_convoys(t)
	_test_capture(t)
	_test_live_capture(t)
	_test_relocation(t)
	_test_long_war_has_no_ghosts(t)
	_test_exhaustion(t)
	_test_era_without_new_fields(t)
	_sim.theatre = null
	SectorLayout.use(SectorLayout.NORMANDY)
	_sim.reset_vertical_slice_state()

func _open() -> TheatreSim:
	t_seed += 1
	_sim.start_campaign(t_seed)
	return _sim.theatre

var t_seed: int = 40

func _test_made_sectors(t: SceneTree) -> void:
	for biome in SectorGenerator.BIOMES:
		var a := SectorGenerator.make("c1r1", "Test", biome, 77)
		t.check(var_to_str(a) == var_to_str(SectorGenerator.make("c1r1", "Test", biome, 77)), "D10: the same seed gives the same %s sector" % biome)
		var clear := true
		var road: Array[Vector2] = a["main_road"]
		for b in a["buildings"].slice(1):
			for i in range(road.size() - 1):
				clear = clear and (b["c"] as Vector2).distance_to(Geometry2D.get_closest_point_to_segment(b["c"], road[i], road[i + 1])) >= (b["s"] as Vector2).y * 0.5 + 4.0
			for site in ["alpha_start", "bravo_start", "east_1_start", "east_2_start", "forward_depot"]:
				clear = clear and (b["c"] as Vector2).distance_to(a[site]) > 14.0
		t.check(clear, "D9: no %s building stands on the road or on a squad" % biome)
		t.check(SectorGenerator.NAMES[biome].size() >= TheatreSim.COLS * TheatreSim.ROWS, "D9: %s has a name for every sector" % biome)
	t.check(SectorGenerator.make(SectorLayout.NORMANDY["id"], "x", "desert_highway", 5) == SectorLayout.NORMANDY, "D9: the hand-made sector stays as it is")

func _test_snapshot(t: SceneTree) -> void:
	_sim.theatre = null
	SectorLayout.use(SectorLayout.NORMANDY)
	_sim.reset_vertical_slice_state()
	_sim.place_trench_line(Vector2(300.0, 20.0), Vector2(300.0, 44.0))
	_sim.issue_squad_order("alpha", "ADVANCE", SectorLayout.MID_NORTH)
	_sim.order_fire_mission_at(Vector2(560.0, 0.0))
	for _i in range(80):
		_sim.step_simulation(0.5)
	var snap: Dictionary = _sim.capture_state()
	var before := var_to_str(snap)
	_sim.reset_vertical_slice_state()
	_sim.step_simulation(5.0)
	_sim.restore_state(snap)
	t.check(var_to_str(_sim.capture_state()) == before, "D10: a sector comes back exactly as it was put away")
	t.check(_sim.craters.size() > 0 and _sim.terrain.height_at(_sim.craters[0]["pos"].x, _sim.craters[0]["pos"].z) < _sim.terrain.base_height_at(_sim.craters[0]["pos"].x, _sim.craters[0]["pos"].z) - 0.3, "D10: its craters are cut into the ground again")

func _battle(th: TheatreSim, rounds: bool) -> Dictionary:
	var snap := th._blank_contest()
	th._raise_squad(snap, ["a", "A"], "friendly")
	th._raise_squad(snap, ["b", "B"], "enemy")
	snap["reserves"] = {"friendly": 0, "enemy": 0}
	if not rounds:
		for ent in snap["entities"].values():
			ent["rounds"] = 0
		for squad in snap["squads"].values():
			squad["cache_rounds"] = 0
			squad["heavy_rounds"] = 0
		for key in ["rear", "front", "enemy_rear", "enemy_forward"]:
			snap[key] = Stores.empty()
		snap["pit_shells"] = 0
		snap["enemy_mortar_bombs"] = 0
	TacticalSim.order_attack(snap, "friendly")
	return snap

func _held(snap: Dictionary) -> int:
	var n := 0
	for ent in snap["entities"].values():
		n += int(ent["rounds"])
	for squad in snap["squads"].values():
		n += int(squad["cache_rounds"])
	return n + InfantrySim.CACHE_CRATE_ROUNDS * (int(snap["front"]["small_arms"]) + int(snap["enemy_forward"]["small_arms"]))

func _test_abstract_fire_is_paid_for(t: SceneTree) -> void:
	var th := _open()
	var ctx := {"rng": th.rng, "era": t.root.get_node("EraLoader").active_era, "visibility": 1.0, "recruit": th._recruit}
	var dry := _battle(th, false)
	for _i in range(100):
		TacticalSim.tick(dry, 3.0, ctx)
	t.check(int(dry["losses"]["friendly"]) + int(dry["losses"]["enemy"]) == 0 and TacticalSim.fit_men(dry, "enemy").size() == 6, "D11: men with no rounds and no crates hurt nobody in five minutes")
	var wet := _battle(th, true)
	var had := _held(wet)
	for _i in range(60):
		TacticalSim.tick(wet, 3.0, ctx)
	t.check(_held(wet) < had, "D11: an abstract battle uses up real rounds (%d of %d left)" % [_held(wet), had])
	var again := _battle(th, true)
	t.check(int(again["tier2"]["estimate"]["friendly"]) == 12, "D12: before contact a side only has its first estimate of the enemy")

func _test_opening(t: SceneTree) -> void:
	var th := _open()
	t.check(th.sectors.size() == 15 and th.contested_ids() == ["c2r0", "c2r1", "c2r2"], "D10: fifteen sectors, three of them contested")
	t.check(th.active_id == "c2r1" and SectorLayout.ID == SectorLayout.NORMANDY["id"], "D10: the hand-made sector is the live one")
	t.check(th.sectors["c0r1"]["kind"] == "capital" and th.sectors["c4r1"]["kind"] == "capital", "D7: a capital at each end")
	var ids := th.all_entity_ids()
	# Three sectors of four squads of six, plus the commander, his truck and his gun
	t.check(ids.size() == 75, "D10: 72 soldiers and the headquarters group are on the books (%d)" % ids.size())

func _test_convoys(t: SceneTree) -> void:
	var th := _open()
	t.check(th.path_to("friendly", "c2r0") == ["c0r1", "c1r0", "c2r0"], "D11: convoys leave the capital and join the row")
	var yard: Dictionary = th.industry["friendly"]["yard"]
	var before := Stores.total(yard)
	th.sectors["c2r0"]["state"]["rear"] = Stores.empty()
	th._send_convoys("friendly")
	var convoy: Dictionary = {}
	for c in th.convoys:
		if c["to"] == "c2r0":
			convoy = c
	var crates := Stores.total(convoy["cargo"])
	var on_road := 0
	for c in th.convoys:
		on_road += Stores.total(c["cargo"]) + 1 # each took one crate of petrol for itself
	t.check(crates == TheatreSim.CONVOY_CRATES and before - Stores.total(yard) == on_road, "D11: every crate on the road came out of the yard")
	t.root.get_node("EraLoader").active_era["logistics"]["interdiction_risk"] = 0.0
	th.convoys.assign([convoy])
	th._tick_convoys(TheatreSim.CONVOY_LEG_SEC * 2.0 - 1.0)
	th._tick_convoys(TheatreSim.CONVOY_LEG_SEC - 1.0)
	t.check(Stores.total(th.sectors["c2r0"]["state"]["rear"]) == 0 and th.convoys.size() == 1, "D11: two legs have to be driven")
	th._tick_convoys(1.1)
	t.check(Stores.total(th.sectors["c2r0"]["state"]["rear"]) == crates and th.convoys.is_empty(), "D11: the whole load is there on arrival")
	t.root.get_node("EraLoader").active_era["logistics"]["interdiction_risk"] = 0.2
	t.check(absf(th.ambush_risk("friendly", th.active_id) - 0.2) < 0.0001, "D11: the era sets how dangerous the road is")
	th.set_escort("friendly", true)
	t.check(absf(th.ambush_risk("friendly", th.active_id) - 0.07) < 0.0001, "D11: an escort cuts the risk to about a third")
	t.root.get_node("EraLoader").active_era["logistics"].erase("interdiction_risk")
	t.check(th.owns("friendly", "mine") and th.owns("enemy", "refinery"), "D11: each side starts with its mine and refinery")
	th.sectors["c0r0"]["owner"] = "enemy"
	th.industry["friendly"]["ore"] = 0.0
	th.industry["friendly"]["yard"] = Stores.empty()
	th._flow()
	# 1.5 ore of scrap makes one whole crate. Fuel is separate: it comes from oil.
	var made: Dictionary = th.industry["friendly"]["yard"]
	t.check(Stores.total(made) - int(made["fuel"]) == 1, "D11: without the mine the factory makes one crate from scrap, not five")

func _test_capture(t: SceneTree) -> void:
	var th := _open()
	var men := TacticalSim.fit_men(th.sectors["c2r0"]["state"], "friendly").size()
	var pool := float(th.manpower["enemy"])
	th.capture("c2r0", "friendly")
	t.check(th.sectors["c2r0"]["owner"] == "friendly" and th.front_col[0] == 3 and th.sectors["c3r0"]["owner"] == "contested", "D10: the front moves one sector east")
	var next: Dictionary = th.sectors["c3r0"]["state"]
	t.check(TacticalSim.fit_men(next, "friendly").size() == men and next["squads"].has("charlie"), "D10: the same men follow up")
	t.check(TacticalSim.fit_men(next, "enemy").size() == 12 and float(th.manpower["enemy"]) == pool, "D10: a garrison that marched out whole takes nobody new from the pool")
	t.check(not th.sectors["c2r0"]["state"].has("entities"), "D10: nobody is counted twice in the captured sector")
	th.capture("c3r0", "friendly")
	th.capture("c4r0", "friendly")
	t.check(th.front_col[0] == 5 and th.contested_ids().size() == 2 and th.result.is_empty(), "D7: losing a mine does not end the war")
	t.check(th.lost_rows.has(0), "D10: the beaten side will come back for that row")
	th.time += TheatreSim.COUNTER_ATTACK_SEC + 1.0
	th._counter_attacks()
	t.check(th.front_col[0] == 4 and th.sectors["c4r0"]["owner"] == "contested", "D10: it counter-attacks a day later")
	_check_unique(t, th, "after a counter-attack")
	th.capture("c2r1", "friendly")
	th.capture("c3r1", "friendly")
	t.check(th.result.is_empty(), "D7: the war goes on while the capital stands")
	th.capture("c4r1", "friendly")
	t.check(th.result == "victory", "D7: the war ends when the enemy capital falls")

func _test_live_capture(t: SceneTree) -> void:
	var th := _open()
	_sim._decide("victory", "test")
	t.check(th.active_id.is_empty() and th.sectors["c3r1"]["owner"] == "contested", "D10: winning the live sector moves the front on")
	t.check(th.sectors["c3r1"]["state"]["entities"].has("alpha_1_sl") or th.sectors["c3r1"]["state"]["squads"].has("alpha"), "D10: Alpha is at the new front")
	var group: Dictionary = _sim.leave_sector()
	t.check(group.size() == 3, "D10: commander, truck and gun travel together")
	var id: String = _sim.enter_sector("c3r1", group)
	t.check(id == "c3r1" and _sim.squads.has("alpha") and _sim.sector_result.is_empty(), "D10: the next sector is live and undecided")
	_check_unique(t, th, "after following the front")

func _test_relocation(t: SceneTree) -> void:
	var th := _open()
	var base: float = t.root.get_node("EraLoader").get_comms_latency_sec()
	t.check(absf(_sim.comms_latency_sec() - base) < 0.001, "D12: a settled headquarters has ordinary comms")
	_sim.order_relocation("c4r1")
	t.check(_sim.relocation.is_empty(), "D10: headquarters can't move behind enemy lines")
	_sim.order_relocation("c2r2")
	t.check(absf(_sim.comms_latency_sec() - base * 2.5) < 0.001, "D12: packing up slows messages two and a half times")
	_sim.issue_squad_order("alpha", "HOLD", Vector2(300.0, 0.0))
	var off := (_sim.get_pending_order("alpha")["target"] as Vector2).distance_to(Vector2(300.0, 0.0))
	t.check(off > 0.0 and off <= 28.0, "D12: orders sent while packing arrive garbled (%.1f m off)" % off)
	_sim._tick_headquarters(_sim.PACK_UP_SEC - 1.0)
	t.check(not _sim.relocation_ready(), "D10: packing takes its time")
	_sim._tick_headquarters(1.5)
	t.check(_sim.relocation_ready(), "D10: then the lorry is loaded")
	var alpha: Dictionary = _sim.entities[_sim.get_squad_members("alpha")[0]["id"]]
	alpha["kills"] = 7
	var clock: float = _gs.sim_seconds
	var group: Dictionary = _sim.leave_sector()
	t.check(th.sectors["c2r1"]["state"]["entities"][alpha["id"]]["kills"] == 7, "D10: the men left behind are the same men")
	_sim.travel_step(1.0)
	t.check(absf(_gs.sim_seconds - clock - 3600.0) < 0.1, "D10: the war runs on for the hour on the road")
	_sim.enter_sector("c2r2", group)
	t.check(th.active_id == "c2r2" and SectorLayout.ID == "c2r2" and _sim.squad_ids("friendly") == ["echo", "foxtrot"], "D10: the southern front is live, with its own squads")
	t.check(absf(_sim.comms_latency_sec() - base * 1.6) < 0.001, "D12: comms are still slow while headquarters settles in")
	t.check(_sim.entities.has("hq_commander") and _sim.entities.has("logi_truck_1") and th.sectors["c2r2"]["state"].is_empty(), "D10: one copy of everything")
	for ent in _sim.entities.values():
		if ent["kind"] == "infantry" and ent["status"] == "ok" and not (absf(ent["pos"].x) < 1100.0 and ent["pos"].is_finite()):
			t.check(false, "D10: %s has a place to stand" % ent["id"])
	_check_unique(t, th, "after moving headquarters")
	for _i in range(40):
		_sim.step_simulation(0.5)
	t.check(_sim.count_fit("friendly") >= 6, "D10: the new sector runs")

func _check_unique(t: SceneTree, th: TheatreSim, when: String) -> void:
	var seen := {}
	var twice := ""
	for id in th.all_entity_ids():
		if seen.has(id):
			twice = id
		seen[id] = true
	t.check(twice.is_empty(), "D10: nobody exists twice %s %s" % [when, twice])

func _test_long_war_has_no_ghosts(t: SceneTree) -> void:
	var th := _open()
	_sim.resting = true
	var slowest := 0
	for i in range(5760): # one day in 5 s steps, twice over
		for id in th.contested_ids():
			th.orders[id] = "ATTACK"
		_gs.sim_seconds += 75.0
		var t0 := Time.get_ticks_usec()
		th.tick(5.0)
		slowest = maxi(slowest, Time.get_ticks_usec() - t0)
		if not th.result.is_empty():
			break
	_sim.resting = false
	_check_unique(t, th, "after days of war")
	for side in TacticalSim.SIDES:
		t.check(float(th.manpower[side]) >= 0.0, "D11: %s manpower never goes below nothing" % side)
		for kind in th.industry[side]["yard"]:
			t.check(int(th.industry[side]["yard"][kind]) >= 0, "D11: no %s crates conjured up" % kind)
	for id in th.contested_ids():
		if id != th.active_id:
			for key in ["rear", "front", "enemy_rear", "enemy_forward"]:
				for kind in th.sectors[id]["state"][key]:
					t.check(int(th.sectors[id]["state"][key][kind]) >= 0, "D11: %s %s in %s is never negative" % [key, kind, id])
	t.check(slowest < 40000, "D10: no theatre step takes longer than 40 ms (%.1f)" % (slowest / 1000.0))

func _test_exhaustion(t: SceneTree) -> void:
	var th := _open()
	th.manpower["enemy"] = 0.0
	th.morale["enemy"] = 0.3
	th._check_exhaustion()
	t.check(th.result.is_empty(), "D7: an army with men still in the line fights on")
	for id in th.contested_ids():
		var pool: Dictionary = _sim.entities if id == th.active_id else th.sectors[id]["state"]["entities"]
		for ent in pool.values():
			if ent["faction"] == "enemy":
				ent["status"] = "dead"
		th._reserves_of(id)["enemy"] = 0
	th._check_exhaustion()
	t.check(th.result == "victory", "D7: with no men and no will left the enemy gives up")

func _test_era_without_new_fields(t: SceneTree) -> void:
	t.check(absf(float(LauncherSim.spec({})["max_range_m"]) - 180.0) < 0.01, "D20: an era pack without a launcher gets the default one")
	t.check(absf(t.root.get_node("EraLoader").interdiction_risk() - 0.08) < 0.0001, "D20: an era pack without a convoy risk gets the default")
