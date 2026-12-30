class_name SuiteCountryRules
extends RefCounted
## Foxhole's rules at the country level: upkeep and decay, ruins, garrisons and tiers, artillery that answers,
## storage depots and mass production. suite_country_war.gd holds the rest of the country level.

var _wd: Node


func run(t: SceneTree) -> void:
	_wd = t.root.get_node("WarDirector")
	_wd.set_process(false)
	_test_neglect_ruins_defences(t)
	_test_a_fallen_base_must_be_rebuilt(t)
	_test_bases_and_bunkers_get_stronger(t)
	_test_artillery_garrisons_answer(t)
	_test_depots_and_mass_production(t)
	_wd.campaign_active = false
	_wd.country = null
	_wd.set_process(true)


func _start() -> CountryWar:
	_wd.start_new_campaign({"seed": 1337, "radius": 2})
	return _wd.country


## A finished building, without waiting for the crew.
func _stand(war: CountryWar, coord: Vector2i, def_id: String, at: Vector3, yaw: float = 0.0) -> Dictionary:
	var id: String = war._place(def_id, war.town(coord)["faction"], coord, at, yaw)
	war.builder.work_structure(id, 1.0e6, {"bmats": 9999, "rmats": 999, "emats": 999, "concrete": 999})
	war._on_built(coord, war.builder.structures[id])
	return war.builder.structures[id]


func _base_with(war: CountryWar, coord: Vector2i, faction: String, men: int) -> void:
	if not war.towns.has(coord):
		war._new_town(coord, faction)
		_stand(war, coord, "fob", Vector3.ZERO)
	var sp: Stockpile = war.stock(coord)
	for item in ["rations", "soldier_supplies", "bolt_rifle", "ammo_rifle"]:
		sp.add_crates(item, 60 if men > 0 else 0)
	while war.men_in(coord, faction) < men:
		war._recruit(coord, faction, men - war.men_in(coord, faction))


func _test_neglect_ruins_defences(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	var post: Dictionary = _stand(war, home, "mg_garrison", Vector3(70.0, 0.0, 0.0))
	t.check(war.keep_of(home).get("garrison_supplies", 0) == 1, "Rules: the staff keeps maintenance supplies for what stands")
	t.check(war.upkept_in(home).size() == 1, "Rules: town halls need no upkeep")
	var an_hour: int = int(CountryWar.SEC_PER_HOUR / CountryWar.SWEEP_SEC)
	war.stock(home).add_crates("garrison_supplies", 1)
	post["hp"] = float(post["max_hp"]) * 0.5
	for _i in range(an_hour * 10):
		war._tick_upkeep("west")
	t.check(war.items_in(home, "garrison_supplies") in [90, 91], "Rules: one structure uses one an hour (%d of 100 left)" % war.items_in(home, "garrison_supplies"))
	t.check(absf(float(post["hp"]) / float(post["max_hp"]) - 0.6) < 0.001, "Rules: and is mended by a hundredth an hour")
	war.stock(home).unboxed.erase("garrison_supplies")
	for _i in range(an_hour * 29):
		war._tick_upkeep("west")
	t.check(absf(float(post["hp"]) / float(post["max_hp"]) - 0.6) < 0.02, "Rules: without them nothing happens for 30 hours")
	for _i in range(an_hour * 33):
		war._tick_upkeep("west")
	t.check(war.buildings(home, "mg_garrison", false).is_empty(), "Rules: and then it falls apart")
	t.check(war.buildings(home, "town_hall").size() == 1, "Rules: the town hall does not")


func _test_a_fallen_base_must_be_rebuilt(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	var spot: Vector2i = home
	for n in HexMath.neighbors(home):
		if war.can_claim("west", n)["ok"]:
			spot = n
	_base_with(war, spot, "east", 0)
	_base_with(war, home, "west", 40)
	war.town(spot)["guard"] = 0.0
	var sp: Stockpile = war.stock(spot)
	sp.materials.clear()
	sp.add_material("rmats", 40)
	sp.add_crates("soldier_supplies", 3)
	t.check(war.attack("west", home, spot)["ok"], "Rules: an empty base can be attacked")
	war._tick_battles(5.0)
	t.check(war.town(spot)["faction"] == "west" and war.town(spot)["site"], "Rules: a base that falls is a ruin")
	t.check(war.world.get_region(spot)["owner"] == "neutral", "Rules: nobody holds the ground until it stands again")
	t.check(sp.get_material("rmats") == 10 and sp.get_crates("soldier_supplies") == 0, "Rules: a quarter of the stores is left, and no kits")
	t.check(war.new_sites("west") == 0, "Rules: a ruin is not a new claim")
	sp.add_material("bmats", 400)
	for _i in range(60):
		_wd.step_simulation(5.0)
	t.check(not war.town(spot)["site"] and war.world.get_region(spot)["owner"] == "west", "Rules: materials and work make it a base again")


func _test_bases_and_bunkers_get_stronger(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	var east: Vector2i = HexMath.neighbor(home, 0)
	var gun: String = _stand(war, home, "mg_garrison", Vector3(70.0, 0.0, 0.0))["id"]
	var core: String = war.core_of(home)["id"]
	t.check(not war.can_upgrade("west", home, core)["ok"], "Rules: raising a base takes technology")
	war.tech["west"].learn_all()
	war.town(home)["held_sec"] = 0.0
	t.check(not war.can_upgrade("west", home, core)["ok"], "Rules: and a garrison that has settled in")
	war.town(home)["held_sec"] = CountryWar.SMALL_GARRISON_H * CountryWar.SEC_PER_HOUR
	t.check(not war.can_upgrade("west", home, gun)["ok"], "Rules: a bunker cannot be stronger than its base")
	t.check(not war.can_upgrade("east", home, core)["ok"], "Rules: only its owner can raise it")
	var before: float = war.cover_of(home, east)
	for id in [core, gun]:
		t.check(war.upgrade("west", home, id)["ok"], "Rules: then it can be raised")
		war.builder.work_structure(id, 1.0e6, {"bmats": 9999})
	t.check(war.base_tier(home) == 2 and is_equal_approx(war.guard_most(home), CountryWar.GUARD_MAX * 1.5), "Rules: a stronger base has more townspeople at arms")
	t.check(war.cover_of(home, east) > before, "Rules: a stronger bunker covers better")
	t.check(not war.can_upgrade("west", home, core)["ok"], "Rules: tier 3 waits for a large garrison")
	war.town(home)["held_sec"] = CountryWar.LARGE_GARRISON_H * CountryWar.SEC_PER_HOUR
	t.check(war.upgrade("west", home, core)["ok"] and war.needs_of(home)["materials"].has("concrete"), "Rules: tier 3 takes concrete")
	_stand(war, home, "refinery", Vector3(0.0, 0.0, 40.0))
	war.stock(home).add_raw("components", 400)
	war._tick_refineries("west")
	var ref: String = war.buildings(home, "refinery")[0]["id"]
	t.check(war.economy.refineries[ref]["queues"].any(func(o: Dictionary) -> bool: return o["output_id"] == "concrete"), "Rules: refineries make concrete when it is wanted")


func _test_artillery_garrisons_answer(t: SceneTree) -> void:
	var left: Array[int] = []
	for yaw in [PI / 2.0, -PI / 2.0]: # facing the attack, and facing away
		var war: CountryWar = _start()
		var home: Vector2i = war.home_of("west")
		var from: Vector2i = HexMath.neighbor(home, 0)
		_base_with(war, from, "east", 60)
		for i in range(3):
			_stand(war, home, "howitzer_garrison", Vector3(70.0, 0.0, -30.0 + 30.0 * i), yaw)
		for _i in range(24):
			war._shell_back(home, "west", [{"from": from, "faction": "east"}], 5.0)
		left.append(war.men_in(from, "east"))
	# Three guns, a shell every 15 s for 120 s, a quarter of a man each: 6 men.
	t.check(left[0] == 54, "Rules: artillery garrisons answer an attack (%d of 60 left)" % left[0])
	t.check(left[1] == 60, "Rules: but only in the direction they face")


func _test_depots_and_mass_production(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	war.set_keep("west", home, "ammo_rifle", 200)
	t.check(war.keep_of(home)["ammo_rifle"] == CountryWar.KEEP_NO_DEPOT, "Rules: a base alone keeps 40 crates of a thing")
	_stand(war, home, "storage_depot", Vector3(0.0, 0.0, -40.0))
	war.set_keep("west", home, "ammo_rifle", 200)
	t.check(war.keep_of(home)["ammo_rifle"] == 200, "Rules: a storage depot keeps 200")
	var fac: String = _stand(war, home, "factory", Vector3(0.0, 0.0, 40.0))["id"]
	var sp: Stockpile = war.stock(home)
	sp.materials["bmats"] = 2000
	war.order("west", home, "ammo_rifle", 5)
	war._tick_orders("west")
	t.check(sp.get_material("bmats") == 1920, "Rules: crates are made one by one")
	war.tech["west"].learn("mass")
	war.economy.factories[fac]["queues_by_line"].clear()
	war._tick_orders("west")
	# Four are left, at 80 each and 4/30 off: 277.
	t.check(sp.get_material("bmats") == 1643, "Rules: mass production makes the rest together, and cheaper (%d)" % sp.get_material("bmats"))
	t.check(war.town(home)["orders"].is_empty(), "Rules: the whole batch counts")
