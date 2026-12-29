extends RefCounted
## Era packs, mixing and mods (D8, D20), and what they put on the field: aircraft, armour, road bombs.

const ERAS: Array[String] = ["ww2_western_front", "cold_war_proxy", "afghanistan_modern", "ukraine_modern"]

var _sim: Node
var _era: Node

func run(t: SceneTree) -> void:
	_sim = t.root.get_node("SectorSim")
	_era = t.root.get_node("EraLoader")
	_sim.theatre = null
	SectorLayout.use(SectorLayout.NORMANDY)
	_test_packs(t)
	_test_mixing(t)
	_test_mods(t)
	_test_doctrine(t)
	_test_watcher(t)
	_test_strikes(t)
	_test_lift(t)
	_test_armor(t)
	_test_bombs(t)
	_test_snapshot(t)
	_era.use(ERAS[0])
	_fresh()

func _fresh(era: String = "") -> void:
	if not era.is_empty():
		_era.use(era)
	_sim.reset_vertical_slice_state()
	GameState.reset_stocks()
	GameState.sim_seconds = 12.0 * 3600.0 # noon

## A dry noon, so that weather never decides a test about something else.
func _dry_noon() -> void:
	for day in range(60):
		GameState.sim_seconds = (day * 24.0 + 12.0) * 3600.0
		if WeatherModel.rain(GameState.sim_seconds) < 0.05 and WeatherModel.rain(GameState.sim_seconds + 3600.0) < 0.05:
			return

func _soldier(faction: String, i: int = 1) -> Dictionary:
	return _sim.get_squad_members("alpha" if faction == "friendly" else "east_1")[i]

# ------------------------------------------------------------------ data

func _test_packs(t: SceneTree) -> void:
	for id in ERAS:
		var pack: Dictionary = _era.pack(id)
		t.check(not pack.is_empty() and PackCheck.problems(pack).is_empty(), "D8: %s ships and passes its own schema" % id)
	t.check(_era.choices().size() + 1 <= 9, "D16: every era fits on the number keys")
	var bad: Dictionary = _era.pack(ERAS[0]).duplicate(true)
	bad["comms"]["base_latency_sec"] = "soon"
	bad["surprise"] = 1
	bad["loadout"] = {"friendly": {"rifle": "laser", "machine_gun": "lmg_bipod"}, "enemy": {"rifle": "bolt_rifle", "machine_gun": "lmg_bipod"}}
	bad.erase("doctrine_weights")
	var said := "\n".join(PackCheck.problems(bad))
	t.check(PackCheck.problems(bad).size() == 4, "D8: four mistakes are reported as four problems")
	for word in ["comms.base_latency_sec", "surprise", "doctrine_weights", "loadout.friendly.rifle"]:
		t.check(said.contains(word), "D8: the report names %s" % word)
	# D20: a pack from before the new blocks still loads and plays as it did
	_era.active_era = {"era_id": "old", "display_name": "Old", "comms": {"base_latency_sec": 5}}
	t.check(_era.weapon_for("friendly", "Machine Gunner") == "lmg_bipod" and _era.weapon_for("enemy", "Rifleman") == "bolt_rifle", "D20: a pack without a loadout gets rifles and a light machine gun")
	t.check(_era.gun_scale() == 1.0 and _era.air("recon").is_empty() and _era.armor().is_empty() and _era.road_bombs().is_empty(), "D20: and no aircraft, armour or road bombs")
	t.check(is_equal_approx(_era.spread_factor(), 1.0) and is_equal_approx(_era.bracketing_factor(), 1.0) and _era.allows_work("bunker"), "D20: and the usual tactics")
	_era.use(ERAS[3])
	t.check(_era.weapon_for("friendly", "Rifleman") == "m4_mod" and _era.weapon_for("enemy", "Rifleman") == "ak74m", "D8: each side carries its own rifle")
	_fresh()
	t.check(_soldier("enemy")["weapon"] in ["ak74m", "pkm"], "D8: soldiers are raised with the era's weapons")

func _test_mixing(t: SceneTree) -> void:
	var before: Dictionary = _era.pack(ERAS[0]).duplicate(true)
	var mixed: Dictionary = _era.mix(ERAS[0], {"air": ERAS[3], "radios": ERAS[2]})
	t.check(mixed["air"]["strike"]["display_name"] == "FPV drone" and int(mixed["comms"]["base_latency_sec"]) == 3, "docs/07: drones and radios move into a 1944 war")
	t.check(mixed["weapons"].has("bolt_rifle") and not mixed.has("armor"), "docs/07: the rest stays as it was")
	t.check(PackCheck.problems(mixed).is_empty(), "docs/07: a mixed pack is still a valid pack")
	var bare: Dictionary = _era.mix(ERAS[3], {"air": ERAS[0]})
	t.check(not bare.has("air") and bare.has("armor"), "docs/07: taking a part from an era without it takes it away")
	mixed["comms"]["base_latency_sec"] = 99
	t.check(_era.pack(ERAS[0]) == before and int(_era.pack(ERAS[2])["comms"]["base_latency_sec"]) == 3, "docs/07: mixing leaves the packs themselves alone")
	var all: Dictionary = {}
	for part in _era.PARTS:
		all[part] = ERAS[1]
	t.check(PackCheck.problems(_era.mix(ERAS[3], all)).is_empty() and _era.PARTS.size() + 1 <= 9, "D16: every part can be swapped and fits the number keys")

func _test_mods(t: SceneTree) -> void:
	var folder := "user://test_mods"
	DirAccess.make_dir_recursive_absolute(folder + "/my_war")
	var mine: Dictionary = _era.pack(ERAS[1]).duplicate(true)
	mine["era_id"] = "my_war"
	mine["display_name"] = "My war"
	_write(folder + "/my_war/pack.json", JSON.stringify(mine))
	_write(folder + "/broken.json", "{ not json")
	mine.erase("comms")
	_write(folder + "/half.json", JSON.stringify(mine))
	_era.mods_folder = folder
	_era.find_packs()
	t.check(not _era.pack("my_war").is_empty() and _era.choices().size() == 5, "D8: a pack in the mods folder joins the list")
	t.check(_era.rejected.size() == 2, "D8: a broken file and a half-finished pack are left out")
	var why := ""
	for row in _era.rejected:
		why += "%s: %s\n" % row
	t.check(why.contains("broken.json") and why.contains("not valid JSON") and why.contains("'comms' is missing"), "D8: and the reason is given")
	for file in ["/my_war/pack.json", "/broken.json", "/half.json", "/my_war", ""]:
		DirAccess.remove_absolute(folder + file)
	_era.mods_folder = "user://mods"
	_era.find_packs()
	t.check(_era.pack("my_war").is_empty() and not DirAccess.dir_exists_absolute(folder), "the test leaves nothing behind")

func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _test_doctrine(t: SceneTree) -> void:
	_era.use(ERAS[2])
	# spread 0.75 / 0.45 = 1.667, sixty per cent of the way there from 1.0 is 1.4
	t.check(is_equal_approx(_era.spread_factor(), 1.4), "D8: mountain patrols walk 40%% further apart than 1944 squads")
	# bracketing 1.2 / 0.8 = 1.5, so nine seconds between rounds become six
	t.check(is_equal_approx(_sim.mission_interval_sec(), 6.0), "D8: their guns follow up in 6 s instead of 9")
	t.check(is_equal_approx(_era.status_report_sec(), 4.0), "D8: position beacons report every 4 s")
	var midnight := 0.0
	for day in range(60): # a dry one
		if WeatherModel.rain(day * 86400.0) < 0.01:
			midnight = day * 86400.0
			break
	t.check(is_equal_approx(_era.sight(midnight), maxf(WeatherModel.visibility(midnight), 0.45)), "D8: thermal sights of weight 0.6 give back 0.45 of daylight at night")
	_era.use(ERAS[0])
	t.check(is_equal_approx(_era.sight(midnight), WeatherModel.visibility(midnight)), "D8: in 1944 night is night")

# ------------------------------------------------------------------ aircraft

func _test_watcher(t: SceneTree) -> void:
	_fresh(ERAS[3])
	_dry_noon()
	var spec: Dictionary = _era.air("recon")
	var enemy := _soldier("enemy")
	var at := Vector2(enemy["pos"].x, enemy["pos"].z)
	_sim.perceived_contacts.clear()
	_sim.air._launch_recon("friendly", spec)
	var f: Dictionary = _sim.air.flight("recon", "friendly")
	t.check(not f.is_empty() and _sim.air.flight("recon", "enemy").is_empty(), "D8: a drone goes up")
	f["center"] = at
	f["pos"] = SectorLayout.flat3(at)
	for i in range(80):
		_sim.air._look_down(f, spec)
	t.check(_sim.perceived_contacts.is_empty() and not _sim._pending_intel.is_empty(), "D12: what it sees is a report on its way, not knowledge")
	# base latency 2 s in this pack
	_sim._tick_pending_intel(1.9)
	t.check(_sim.perceived_contacts.is_empty(), "D12: nothing after 1.9 s")
	_sim._tick_pending_intel(0.2)
	t.check(_sim.perceived_contacts.has(enemy["id"]), "D12: known after 2.1 s")
	_sim._pending_intel.clear()
	_sim.trenches.clear()
	var net: Dictionary = _sim.place_work("netting", at + Vector2(0, -12), at + Vector2(0, 12))
	net["progress"] = 1.0
	net["excavated"] = true
	t.check(_sim.air.hidden_from_above(at) and not _sim.air.hidden_from_above(at + Vector2(9, 0)), "docs/04: netting hides men from the air")
	t.check(_sim.air.send_watcher("friendly", Vector2(300, 0)).contains("on its way") and _sim.air._watch_point("friendly") == Vector2(300, 0), "D16: headquarters points the drone at a place")
	_fresh(ERAS[0])
	for i in range(100):
		_sim.air.tick(5.0)
	t.check(_sim.air.flights.is_empty() and _sim.air.send_watcher("friendly", at).contains("no aircraft"), "D8: nobody flies a drone in 1944")
	_fresh(ERAS[1])
	GameState.sim_seconds = 0.0
	_sim.air._launch_recon("friendly", _era.air("recon"))
	t.check(_sim.air.flights.is_empty(), "D8: a spotter plane stays down at midnight")

func _test_strikes(t: SceneTree) -> void:
	_fresh(ERAS[3])
	_dry_noon()
	var crates := int(GameState.forward["heavy"])
	_sim.air._wait["strike:friendly"] = 0.0
	_sim.perceived_contacts.clear()
	_sim.air._launch_strike("friendly", _era.air("strike"))
	t.check(_sim.air.flight("strike", "friendly").is_empty(), "D12: no strike without a report")
	var enemy := _soldier("enemy")
	enemy["pos"] = _sim.infantry.ground_pos(Vector2(420, 20))
	var said: String = _sim.air.strike_at("friendly", Vector2(425, 20))
	t.check(said.contains("off to") and int(GameState.forward["heavy"]) == crates - 1, "D11: the first drone opens a crate")
	t.check(_sim.air.strike_problem("friendly").contains("ready in"), "D8: the next one takes time")
	_sim.air._wait["strike:friendly"] = 0.0
	_sim.air.strike_at("friendly", Vector2(425, 20))
	t.check(int(GameState.forward["heavy"]) == crates - 1, "D11: a crate holds four")
	var f: Dictionary = _sim.air.flight("strike", "friendly")
	f["fails_at"] = 0.0
	_sim._inflight_shells.clear()
	_sim.air._strike_home(f, _era.air("strike"))
	var hit: Vector3 = _sim._inflight_shells[0]["impact_pos"]
	t.check(Vector2(hit.x, hit.z).distance_to(Vector2(420, 20)) <= 1.21, "D8: the pilot steers onto the man he finds there")
	var net: Dictionary = _sim.place_work("netting", Vector2(420, 10), Vector2(420, 30))
	net["progress"] = 1.0
	net["excavated"] = true
	_sim._inflight_shells.clear()
	_sim.air._strike_home(f, _era.air("strike"))
	hit = _sim._inflight_shells[0]["impact_pos"]
	t.check(Vector2(hit.x, hit.z).distance_to(Vector2(420, 20)) >= 3.8, "docs/04: over netting it goes off metres short")
	# 0.45 of them work, and jamming at 0.6 takes 0.4 * 0.6 = 24% of those: 0.342
	var arrived := 0
	for i in range(2000):
		_sim.air.flights.clear()
		_sim.air._strikes["friendly"] = 2
		_sim.air._send_strike("friendly", Vector2(420, 20), "")
		if float(_sim.air.flights[0]["fails_at"]) == 0.0:
			arrived += 1
	t.check(absf(arrived / 2000.0 - 0.342) < 0.04, "D8: about a third of strike drones arrive (%d of 2000)" % arrived)

func _test_lift(t: SceneTree) -> void:
	_fresh(ERAS[1])
	_dry_noon()
	var all := func() -> int:
		var n := Stores.total(GameState.backline) + Stores.total(GameState.forward)
		for f in _sim.air.flights:
			n += Stores.total(f.get("cargo", {}))
		return n
	var before: int = all.call()
	var front := Stores.total(GameState.forward)
	_sim.air._launch_lift("friendly", _era.air("lift"))
	t.check(all.call() == before and Stores.total(_sim.air.flight("lift", "friendly")["cargo"]) == 6, "D11: six crates leave the rear depot and are on board")
	for soldier in _sim.get_squad_members("east_1") + _sim.get_squad_members("east_2"):
		soldier["pos"] = _sim.infantry.ground_pos(Vector2(900, 0))
	for i in range(60):
		_sim.air._wait["lift:friendly"] = 999.0
		_sim.air.tick(1.0)
	t.check(Stores.total(GameState.forward) == front + 6 and all.call() == before, "D11: and are set down at the forward depot, none made or lost")
	_sim.air.flights.clear()
	before = all.call()
	_sim.air._launch_lift("friendly", _era.air("lift"))
	_sim.air.land_all()
	t.check(all.call() == before and _sim.air.flights.is_empty(), "D10: cargo in the air goes back when headquarters leaves")

# ------------------------------------------------------------------ armour and road bombs

func _test_armor(t: SceneTree) -> void:
	_fresh(ERAS[3])
	_dry_noon()
	_sim.armor.tick(0.1)
	var ours: Dictionary = _sim.armor.vehicle_of("friendly")
	var theirs: Dictionary = _sim.armor.vehicle_of("enemy")
	t.check(not ours.is_empty() and not theirs.is_empty(), "D8: each side has one armoured vehicle")
	t.check(not _sim.entities.has(ours["id"]), "D3: it isn't a body the player can take over")
	var at := Vector2(theirs["pos"].x, theirs["pos"].z)
	_sim.armor.on_blast(at, {"kind": "grenade", "faction": "friendly", "scale": 0.3, "anti_armor": 0.0})
	t.check(theirs["health"] == 100.0, "D8: small bursts don't scratch it")
	_sim.armor.on_blast(at + Vector2(2, 0), {"kind": "grenade", "faction": "friendly", "scale": 0.3, "anti_armor": 55.0})
	t.check(is_equal_approx(theirs["health"], 45.0), "D8: a rocket takes 55 of 100")
	_sim.armor.on_blast(at + Vector2(3.2, 0), {"kind": "grenade", "faction": "friendly", "scale": 0.3, "anti_armor": 55.0})
	t.check(is_equal_approx(theirs["health"], 45.0), "D8: a rocket three metres off takes nothing")
	# near miss of a 1.25 shell: 22 * 1.25 = 27.5
	_sim.armor.on_blast(at + Vector2(8, 0), {"kind": "105mm", "faction": "friendly", "scale": 1.25})
	t.check(is_equal_approx(theirs["health"], 17.5), "D8: a near miss by a howitzer costs it 27.5")
	_sim.armor.on_blast(at + Vector2(1, 0), {"kind": "105mm", "faction": "friendly", "scale": 1.25})
	t.check(_sim.armor.vehicle_of("enemy").is_empty() and _sim.armor.wrecks.size() == 1, "D10: it burns and the wreck stays")
	var fuel := int(_sim.enemy_forward["fuel"])
	_sim.armor.vehicles["enemy"]["replace_in"] = 0.05
	_sim.armor.tick(0.1)
	t.check(not _sim.armor.vehicle_of("enemy").is_empty() and int(_sim.enemy_forward["fuel"]) == fuel - 1, "D11: its replacement costs a crate of fuel")
	# 5.9 m at 300 m is 3.93 m at 200 m. A round counts within 2.8 m, so (2.8 / 5.9)^2 = 22.5 % and
	# (2.8 / 3.93)^2 = 50.7 % of them hit; the published chances are 22 % and 51 %.
	var rocket: Dictionary = LauncherSim.spec(_era.active_era)
	for row in [[300.0, 0.225], [200.0, 0.507]]:
		t.check(absf(pow(ArmorSim.CHARGE_M / LauncherSim.scatter(rocket, row[0]), 2.0) - row[1]) < 0.005, "D8: a rocket's chance at %d m" % int(row[0]))
	var gunner := _soldier("friendly")
	var target := _soldier("enemy")
	target["cover"] = 0.8
	gunner["visible"] = [target["id"]]
	gunner["fire_target"] = target["id"]
	for row in [[190.0, true], [230.0, false]]: # 3.74 m and 4.52 m of scatter
		target["pos"] = gunner["pos"] + Vector3(row[0], 0.0, 0.0)
		t.check(LauncherSim._worth_it(_sim, gunner, rocket) == row[1], "D8: a rocket at one man %d m off: %s" % [int(row[0]), row[1]])
	_fresh(ERAS[0])
	_sim.armor.tick(0.1)
	t.check(_sim.armor.vehicles.is_empty(), "D8: the 1944 squads fight without one")

func _test_bombs(t: SceneTree) -> void:
	_fresh(ERAS[2])
	_sim.bombs.tick(0.1)
	t.check(_sim.bombs.bombs.size() == 4, "D8: four bombs are buried in the road")
	var on_road := true
	for b in _sim.bombs.bombs:
		on_road = on_road and SectorLayout.road_point(SectorLayout.road_project(b["p"])).distance_to(b["p"]) < 0.5
	t.check(on_road, "D8: all of them in the road itself")
	var truck: Dictionary = _sim.entities["logi_truck_1"]
	truck["cargo"] = {"small_arms": 5, "fuel": 2}
	var p: Vector2 = _sim.bombs.bombs[0]["p"]
	# a rest step carries the lorry 37 m at once; the bomb is somewhere under that stretch
	_sim.bombs.driven_over(truck, p + Vector2(-18, 0.5), p + Vector2(19, 0.5))
	t.check(int(truck["cargo"]["small_arms"]) == 2 and int(truck["cargo"]["fuel"]) == 1 and int(truck["cargo_crates"]) == 3, "D11: half of each load is lost, rounded against us (3 of 5, 1 of 2)")
	t.check(_sim.bombs.bombs.size() == 3 and _sim.supply.under_repair(truck, 59.0) and _sim.supply.under_repair(truck, 1.5) and not _sim.supply.under_repair(truck, 1.0), "D8: the lorry stands for a minute")
	_sim.bombs.bombs[0]["found"] = true
	p = _sim.bombs.bombs[0]["p"]
	truck["cargo"] = {"small_arms": 4}
	_sim.bombs.driven_over(truck, p + Vector2(-5, 0), p + Vector2(5, 0))
	t.check(int(truck["cargo"]["small_arms"]) == 4, "D8: a marked bomb is driven around")
	_sim.bombs.order_sweep()
	t.check(_sim.bombs.road_closed() and _sim.bombs.order_sweep().contains("already"), "D16: a sweep closes the road")
	for i in range(61):
		_sim.bombs.tick(2.0)
	t.check(not _sim.bombs.road_closed() and _sim.bombs.bombs.is_empty(), "D8: after two minutes the road is clear and open")

func _test_snapshot(t: SceneTree) -> void:
	_fresh(ERAS[3])
	_dry_noon()
	for i in range(60):
		_sim.step_simulation(1.0)
	var snap: Dictionary = _sim.capture_state()
	var flying: int = _sim.air.flights.size()
	var seen: Vector3 = _sim.armor.vehicles["enemy"]["pos"]
	_sim.reset_vertical_slice_state()
	_sim.restore_state(bytes_to_var(var_to_bytes(snap)))
	t.check(flying > 0 and _sim.air.flights.size() == flying and _sim.armor.vehicles["enemy"]["pos"] == seen, "D10: aircraft and armour come back from a save")
	for key in ["air", "armor", "bombs"]:
		snap.erase(key)
	_sim.restore_state(snap)
	t.check(_sim.air.flights.is_empty() and _sim.armor.vehicles.is_empty(), "D20: a save from before they existed still opens")
