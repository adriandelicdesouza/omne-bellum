class_name SuiteCountryWar
extends RefCounted
## The country level: a quiet start, the same rules for both sides, fog, supply, fighting, winning, saving.
## Both sides are played by the computer where a whole war is needed.

const TEST_DIR: String = "user://test_country_saves"

var _wd: Node


func run(t: SceneTree) -> void:
	_wd = t.root.get_node("WarDirector")
	_wd.set_process(false)
	var old_dir: String = _wd.save_dir
	_wd.save_dir = TEST_DIR
	_test_quiet_start(t)
	_test_first_base_needs_trucks_and_materials(t)
	_test_orders_are_checked(t)
	_test_enemy_is_known_only_by_report(t)
	_test_supplied_men_beat_unsupplied(t)
	_test_defences_count_where_they_stand(t)
	_test_men_follow_the_mark(t)
	_test_soldiers_live_on_supply(t)
	_test_kept_rations_set_the_men(t)
	_test_technology(t)
	_test_victory_towns_need_a_garrison(t)
	_test_speed_does_not_change_the_war(t)
	_test_war_grows_and_survives_saving(t)
	for f in DirAccess.get_files_at(TEST_DIR):
		DirAccess.remove_absolute(TEST_DIR + "/" + f)
	DirAccess.remove_absolute(TEST_DIR)
	_wd.save_dir = old_dir
	_wd.campaign_active = false
	_wd.country = null
	_wd.set_process(true)


func _start(seed_value: int = 1337) -> CountryWar:
	_wd.start_new_campaign({"seed": seed_value, "radius": 2})
	return _wd.country


func _free_next_to(war: CountryWar, faction: String) -> Vector2i:
	for n in HexMath.neighbors(war.home_of(faction)):
		if war.can_claim(faction, n)["ok"]:
			return n
	return war.home_of(faction)


func _test_quiet_start(t: SceneTree) -> void:
	var war: CountryWar = _start()
	t.check(war != null, "CountryWar: a new campaign opens at the country level")
	for f in ["west", "east"]:
		t.check(war.towns_of(f, true).size() == 1, "CountryWar: %s starts with one town" % f)
		t.check(war.buildings(war.home_of(f)).size() == 1, "CountryWar: %s starts with only a town hall" % f)
		t.check(war.trucks_total(f) == CountryWar.START_TRUCKS, "CountryWar: %s starts with its trucks" % f)
	t.check(_wd.deployment.soldiers.is_empty(), "CountryWar: nobody starts with soldiers")
	var owned: int = 0
	for coord in war.world.ordered_coords:
		if war.world.get_region(coord)["owner"] in ["west", "east"]:
			owned += 1
	t.check(owned == 2, "CountryWar: only the two home hexagons belong to anyone")


func _test_first_base_needs_trucks_and_materials(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var spot: Vector2i = _free_next_to(war, "west")
	t.check(war.claim("west", spot)["ok"], "CountryWar: ground next to home can be claimed")
	t.check(not war.claim("east", spot)["ok"], "CountryWar: the other side cannot claim the same ground")
	t.check(war.towns_of("west").size() == 1, "CountryWar: a claim is not a base yet")
	var before: int = war.stock(war.home_of("west")).get_material("bmats")
	_wd.step_simulation(20.0)
	t.check(war.trucks_free("west") < CountryWar.START_TRUCKS, "CountryWar: a truck leaves with building materials")
	t.check(war.stock(war.home_of("west")).get_material("bmats") < before, "CountryWar: what the truck carries leaves the home stores")
	for _i in range(200):
		_wd.step_simulation(5.0)
	t.check(war.towns_of("west").has(spot), "CountryWar: the delivered materials become a base")
	t.check(war.world.get_region(spot)["owner"] == "west", "CountryWar: the finished base owns its hexagon")


func _test_orders_are_checked(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	t.check(not war.order("west", home, "bolt_rifle", 1)["ok"], "CountryWar: no factory, no rifles")
	t.check(not war.claim("west", war.home_of("east"))["ok"], "CountryWar: the enemy's town cannot be claimed")
	t.check(not war.build("west", war.home_of("east"), "factory")["ok"], "CountryWar: nothing can be built in the enemy's town")
	t.check(not war.attack("west", home, war.home_of("east"))["ok"], "CountryWar: a far away base cannot be attacked")
	t.check(war.build("west", home, "factory")["ok"] and not war.build("west", home, "factory")["ok"], "CountryWar: one factory to a base")
	var made: int = 0
	for n in HexMath.neighbors(home):
		if war.claim("west", n)["ok"]:
			made += 1
	t.check(made <= CountryWar.MAX_SITES, "CountryWar: no more than %d bases under construction" % CountryWar.MAX_SITES)


func _test_enemy_is_known_only_by_report(t: SceneTree) -> void:
	var war: CountryWar = _start()
	_wd.step_simulation(60.0)
	t.check(not war.world.get_intel_for("west", war.home_of("east"))["spotted"], "CountryWar: the far enemy town is unknown (D12)")
	var beside: Vector2i = _free_next_to(war, "west")
	_hand_over(war, beside, "east", 23)
	war._refresh_intel(false)
	t.check(war.world.get_intel_for("west", beside)["owner"] != "east", "CountryWar: a sighting is not known before the message arrives (D12)")
	war.world.tick_strategic(EraLoader.get_comms_latency_sec() + 1.0)
	var known: Dictionary = war.world.get_intel_for("west", beside)
	t.check(known["spotted"] and known["owner"] == "east", "CountryWar: scouts report an enemy base next door")
	t.check(is_equal_approx(float(known["force_estimate"]), 25.0), "CountryWar: 23 men are reported as about 25")


## Gives a side a finished base with men and ammunition, for the tests about fighting.
func _hand_over(war: CountryWar, coord: Vector2i, faction: String, men: int, ammo_crates: int = 20) -> void:
	if not war.towns.has(coord):
		war._new_town(coord, faction)
		var sid: String = war._place("fob", faction, coord, Vector3.ZERO, 0.0)
		war.builder.work_structure(sid, BaseCatalog.work_for_tier("fob", 1), BaseCatalog.upgrade_cost("fob", 1))
		war.towns[coord]["site"] = false
		war.world.set_hex_owner(coord, faction)
	var sp: Stockpile = war.stock(coord)
	sp.add_crates("rations", 60)
	sp.add_crates("soldier_supplies", 20)
	sp.add_crates("bolt_rifle", 20)
	sp.add_crates("ammo_rifle", ammo_crates)
	while war.men_in(coord, faction) < men:
		war._recruit(coord, faction, men - war.men_in(coord, faction))


func _test_supplied_men_beat_unsupplied(t: SceneTree) -> void:
	var taken: Array[bool] = []
	for ammo in [40, 0]:
		var war: CountryWar = _start()
		var spot: Vector2i = _free_next_to(war, "west")
		_hand_over(war, spot, "east", 10)
		_hand_over(war, war.home_of("west"), "west", 60, ammo)
		if ammo == 0: # what the recruits were issued with is not in the stores
			war.stock(war.home_of("west")).crates.erase("ammo_rifle")
			war.stock(war.home_of("west")).unboxed.erase("ammo_rifle")
		t.check(war.attack("west", war.home_of("west"), spot)["ok"], "CountryWar: 60 men can attack next door")
		for _i in range(400):
			war.step(5.0)
		taken.append(war.town(spot)["faction"] == "west")
	t.check(taken[0], "CountryWar: 60 supplied men take a base from 10")
	t.check(not taken[1], "CountryWar: the same 60 without ammunition do not")


func _test_defences_count_where_they_stand(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	var east_of: Vector2i = HexMath.neighbor(home, 0) # +X
	var west_of: Vector2i = HexMath.neighbor(home, 3) # -X
	var bare: float = war.cover_of(home, east_of)
	t.check(not war.place("west", home, "mg_garrison", Vector3(60.0, 0.0, 0.0), 0.0)["ok"], "CountryWar: a bunker nobody has learned to build cannot be placed")
	war.tech["west"].learn("bunkers")
	t.check(war.place("west", home, "trench", Vector3(70.0, 0.0, -12.0), 0.0, Vector3(70.0, 0.0, 12.0))["ok"], "CountryWar: a trench can be drawn from one point to another")
	t.check(not war.place("west", home, "mg_garrison", Vector3(70.0, 0.0, 0.0), 0.0)["ok"], "CountryWar: nothing can stand on top of it")
	t.check(war.place("west", home, "mg_garrison", Vector3(60.0, 0.0, 0.0), 0.0)["ok"], "CountryWar: a gun can stand behind it")
	t.check(not war.place("west", home, "mg_garrison", Vector3(900.0, 0.0, 0.0), 0.0)["ok"], "CountryWar: nothing can be built out of reach")
	t.check(is_equal_approx(war.cover_of(home, east_of), bare), "CountryWar: a plan protects nobody")
	for _i in range(100):
		_wd.step_simulation(5.0)
	# Worth: a 24 m trench 3 x 0.5 and a machine gun 1.5, all of it to the east, so 3 from there and 0.75 from behind.
	t.check(is_equal_approx(war.cover_of(home, east_of) / bare, 1.0 + 1.4 * (1.0 - exp(-3.0 / 5.0))), "CountryWar: finished defences cover the side they stand on")
	t.check(is_equal_approx(war.cover_of(home, west_of) / bare, 1.0 + 1.4 * (1.0 - exp(-0.75 / 5.0))), "CountryWar: and count for a quarter from behind")


func _test_men_follow_the_mark(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var spot: Vector2i = _free_next_to(war, "west")
	t.check(not war.set_objective("west", spot)["ok"], "CountryWar: empty ground cannot be marked to take")
	_hand_over(war, spot, "east", 10)
	_hand_over(war, war.home_of("west"), "west", 10, 60)
	war._refresh_intel(true)
	t.check(war.set_objective("west", spot)["ok"], "CountryWar: a sighted enemy base can")
	_wd.step_simulation(5.0)
	t.check(war.attack_from(war.home_of("west")).is_empty(), "CountryWar: ten men do not go in against ten and the townspeople")
	for _i in range(500):
		_wd.step_simulation(5.0)
	t.check(war.town(spot)["faction"] == "west", "CountryWar: recruits gather for the mark, go in and take it")
	t.check(war.objective_at("west", spot).is_empty(), "CountryWar: the mark goes once it is ours")


func _test_soldiers_live_on_supply(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	_hand_over(war, home, "west", 100)
	var sp: Stockpile = war.stock(home)
	var before: int = war.items_in(home, "rations")
	for _i in range(432):
		war._tick_rations("west")
	t.check(absi(before - war.items_in(home, "rations") - 300) <= 1, "CountryWar: a hundred men eat 300 rations a day")
	sp.crates.erase("rations")
	sp.unboxed.erase("rations")
	for _i in range(20):
		war._tick_rations("west")
	t.check(war.town(home)["hungry"] and war.men_in(home, "west") < 100, "CountryWar: men without supply go home")


func _test_kept_rations_set_the_men(t: SceneTree) -> void:
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	_hand_over(war, home, "west", 10)
	t.check(war.set_keep("west", home, "rations", 6)["ok"] and not war.set_keep("east", home, "rations", 6)["ok"], "CountryWar: only its owner decides what a base keeps")
	for _i in range(60):
		_wd.step_simulation(5.0)
	t.check(war.men_in(home, "west") == 40, "CountryWar: six crates of rations feed 40 men for a day, so 40 come (%d)" % war.men_in(home, "west"))
	t.check(war.set_keep("west", home, "bmats", 500)["ok"] and int(war.needs_of(home)["materials"]["bmats"]) >= 500, "CountryWar: trucks go by what a base is told to keep")
	war.set_keep("west", home, "rations", -1)
	t.check(not war.town(home)["keep"].has("rations"), "CountryWar: the staff can have it back")


func _test_technology(t: SceneTree) -> void:
	for step in TechTree.STEPS:
		for before in TechTree.STEPS[step]["needs"]:
			t.check(TechTree.STEPS.has(before), "Technology: %s builds on something that exists" % step)
		for id in TechTree.STEPS[step]["opens"]:
			t.check(CountryWar.BUILDABLE.has(id) or CountryWar.DEFENCE_WORTH.has(id) or CountryWar.FACTORY_ITEMS.has(id) or CountryWar.GARAGE_ITEMS.has(id), "Technology: %s opens something the game has (%s)" % [step, id])
	var war: CountryWar = _start()
	var home: Vector2i = war.home_of("west")
	t.check(war.place("west", home, "trench", Vector3(70.0, 0.0, -12.0), 0.0, Vector3(70.0, 0.0, 12.0))["ok"], "Technology: everyone can dig a trench")
	var tree: TechTree = war.tech["west"]
	tree.want("posts")
	t.check(tree.queue == (["wire", "posts"] as Array[String]), "Technology: what comes before is put on the list as well")
	var sp: Stockpile = war.stock(home)
	sp.materials["rmats"] = 90
	war._tick_tech("west")
	t.check(sp.get_material("rmats") == 87 and is_equal_approx(tree.part_paid("wire"), 0.1), "Technology: it is paid for bit by bit at the home town")
	var copy := TechTree.new()
	copy.deserialize(JSON.parse_string(JSON.stringify(tree.serialize())))
	t.check(copy.serialize() == tree.serialize(), "Technology: it survives saving")
	for _i in range(29):
		war._tick_tech("west")
	t.check(tree.has("posts") and sp.get_material("rmats") == 0, "Technology: paid steps are learned")
	t.check(war.can_build("west", home, "mg_pillbox")["ok"] and not war.can_build("east", war.home_of("east"), "mg_pillbox")["ok"], "Technology: each side learns for itself")
	tree.want("concrete")
	tree.drop("bunkers")
	t.check(not tree.queue.has("concrete") and tree.queue.has("obstacles"), "Technology: dropping a step drops what needed it")


func _test_victory_towns_need_a_garrison(t: SceneTree) -> void:
	var war: CountryWar = _start()
	for vt in war.world.victory_towns:
		war.world.set_hex_owner(vt, "west")
	war.world.set_hex_owner(war.home_of("east"), "east")
	war._publish_strengths()
	t.check(not war.world.victory_status()["decided"], "CountryWar: empty victory towns win nothing")
	for vt in war.world.victory_towns:
		war.world.get_region(vt)["garrison_strength"] = float(CountryWar.VICTORY_GARRISON)
	t.check(war.world.victory_status()["winner"] == "west", "CountryWar: garrisoned ones do")


func _play(sec: float, step: float, sides: Array) -> void:
	var left: float = sec
	while left > 0.001:
		for s in sides:
			s.step(step, _wd.country)
		_wd.step_simulation(step)
		left -= step


func _shape() -> String:
	var war: CountryWar = _wd.country
	var out: Array = [int(war.clock_sec)]
	for f in ["west", "east"]:
		out.append([war.towns_of(f, true), _wd.deployment.living_count(f), war.trucks_total(f), int(war.world.manpower[f])])
		for coord in war.towns_of(f):
			out.append([war.stock(coord).crates, war.stock(coord).materials])
	return JSON.stringify(out) # sorts the names, so the order goods arrived in does not matter


func _test_speed_does_not_change_the_war(t: SceneTree) -> void:
	var war: CountryWar = _start(7)
	for f in ["west", "east"]:
		war.build(f, war.home_of(f), "refinery")
		war.claim(f, _free_next_to(war, f))
	_play(900.0, 0.25, [])
	var slow: String = _shape()
	war = _start(7)
	for f in ["west", "east"]:
		war.build(f, war.home_of(f), "refinery")
		war.claim(f, _free_next_to(war, f))
	_play(900.0, 1.0, [])
	t.check(slow == _shape(), "CountryWar: fast-forward gives the same war as normal speed (D4)")


func _test_war_grows_and_survives_saving(t: SceneTree) -> void:
	var war: CountryWar = _start(31)
	_play(4000.0, 5.0, [CountryCommander.new("west"), CountryCommander.new("east")])
	for f in ["west", "east"]:
		t.check(war.towns_of(f).size() >= 3, "CountryWar: the computer settles more bases (%s)" % f)
		t.check(_wd.deployment.living_count(f) >= 20, "CountryWar: the computer raises an army (%s)" % f)
	t.check(_wd.save_campaign("war"), "CountryWar: a running war can be saved")
	var saved: String = _shape()
	_play(300.0, 5.0, [])
	var later: String = _shape()
	t.check(_wd.load_campaign("war"), "CountryWar: and loaded")
	t.check(_wd.country != null and _wd.country != war, "CountryWar: loading makes a new war object")
	t.check(_shape() == saved, "CountryWar: the loaded war is the saved one")
	_play(300.0, 5.0, [])
	t.check(_shape() == later, "CountryWar: it goes on exactly as it would have")
	var listed: Array = _wd.list_saves()
	t.check(listed.size() == 1 and listed[0]["day"] == 2 and listed[0]["hex_count"] == 19, "CountryWar: the save list says what is in it")
