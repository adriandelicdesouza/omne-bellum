class_name SuiteDevConsole
extends RefCounted
## The dev console: its key, its line, and what each command really does to the war or the fight.

const TEST_DIR: String = "user://test_dev_console"

var _wd: Node
var _c: DevCommands


func run(t: SceneTree) -> void:
	_wd = t.root.get_node("WarDirector")
	_wd.set_process(false)
	var gs: Node = t.root.get_node("GameState")
	var old_dir: String = _wd.save_dir
	_wd.save_dir = TEST_DIR
	var was: Array = [gs.current_mode, gs.sim_seconds]
	var modes: Dictionary = {}
	for name_of in ["SectorSim", "AIDirector", "AudioAcoustics"]:
		modes[name_of] = t.root.get_node(name_of).process_mode
	await _test_console(t)
	_test_country(t)
	_test_battle(t)
	_test_skip(t)
	_test_endings(t)
	_test_fight(t)
	for f in DirAccess.get_files_at(TEST_DIR):
		DirAccess.remove_absolute(TEST_DIR + "/" + f)
	DirAccess.remove_absolute(TEST_DIR)
	for name_of in modes:
		t.root.get_node(name_of).process_mode = modes[name_of]
	_wd.save_dir = old_dir
	_wd.campaign_active = false
	_wd.country = null
	_wd.set_process(true)
	gs.current_mode = was[0]
	gs.sim_seconds = was[1]
	gs.set_time_speed(1.0)
	Engine.time_scale = 1.0


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	return e


func _open_country(t: SceneTree) -> WarWorld:
	_wd.start_new_campaign({"seed": 31, "radius": 3, "campaign_name": "Test war"})
	var screen: WarWorld = load("res://scenes/war_world.tscn").instantiate()
	t.root.add_child(screen)
	_c = DevCommands.new(t)
	_c.scene = screen
	return screen


func _test_console(t: SceneTree) -> void:
	var one := DevConsole.new()
	t.root.add_child(one)
	t.check(not one.is_open and not t.paused, "Console: closed to begin with")
	one._input(_key(KEY_QUOTELEFT))
	t.check(one.is_open and t.paused and one._line.has_focus(), "Console: the key left of 1 opens it, stops the game and takes the keys")
	one.enter("nonsense")
	t.check(one._log.get_parsed_text().contains("There is no command \"nonsense\""), "Console: an unknown command says so")
	one.enter("give all")
	t.check(one._log.get_parsed_text().contains("works in a campaign"), "Console: a command in the wrong place says where it works")
	one._input(_key(KEY_UP))
	one._input(_key(KEY_UP))
	t.check(one._line.text == "nonsense", "Console: the up arrow brings back earlier lines")
	one._line.text = "camp"
	one._input(_key(KEY_TAB))
	t.check(one._line.text == "campaign ", "Console: Tab completes a command")
	for name_of in one.commands.table:
		t.check(one.commands.run("help " + name_of).begins_with(name_of), "Console: help explains " + name_of)
	one._input(_key(KEY_QUOTELEFT))
	t.check(not one.is_open and not t.paused, "Console: the same key closes it and the game goes on")
	await t.process_frame
	await t.process_frame
	one.free()


func _test_country(t: SceneTree) -> void:
	var screen: WarWorld = _open_country(t)
	var war: CountryWar = _wd.country
	var home: Vector2i = war.home_of("west")
	var had: int = war.stock(home).get_material("bmats")
	_c.run("give bmats 250")
	t.check(war.stock(home).get_material("bmats") == had + 250, "Console: give adds materials to the home town")
	_c.run("give bolt_rifle 7 " + _c._called(home))
	t.check(war.stock(home).get_crates("bolt_rifle") == 7, "Console: and crates to a town by name")
	var trucks: int = war.trucks_total("west")
	_c.run("give logi_truck 3")
	t.check(war.trucks_total("west") == trucks + 3, "Console: and vehicles")
	t.check(_c.run("give zeppelin").begins_with("I don't know"), "Console: it does not know what there is not")
	_c.run("men 25")
	t.check(war.men_in(home, "west") == 25, "Console: men adds soldiers")
	_c.run("tech concrete")
	t.check(war.knows("west", "concrete") and war.knows("west", "bunkers") and not war.knows("west", "cans"), "Console: tech learns a step and what it needs")
	t.check(not war.knows("east", "concrete"), "Console: and only for the player")
	war.build("west", home, "refinery")
	war.build("west", home, "factory")
	_c.run("finish")
	t.check(war.buildings(home, "refinery").size() == 1 and war.buildings(home, "factory").size() == 1, "Console: finish completes what is being built")
	t.check(war.order("west", home, "rations", 1)["ok"] and war.economy.factories.size() == 1, "Console: and the factory can be used")
	var next_door: Vector2i = _c._enemy_next_door()
	_c.run("take " + _c._called(next_door))
	t.check(war.town(next_door)["faction"] == "west" and not war.town(next_door)["site"] and war.world.get_region(next_door)["owner"] == "west", "Console: take gives a town with a finished base")
	_c.run("cede " + _c._called(next_door))
	t.check(war.town(next_door)["faction"] == "east" and not war.town(next_door)["site"], "Console: cede gives it to the enemy")
	var enemy_home: Vector2i = war.home_of("east")
	t.check(_c.run("take " + _c._called(enemy_home)).contains("win"), "Console: take does not end the war by accident")
	t.check(not war.world.get_intel_for("west", enemy_home)["spotted"], "Console: the enemy's home is unseen")
	_c.run("reveal")
	t.check(war.world.get_intel_for("west", enemy_home)["spotted"], "Console: reveal shows it")
	_c.run("speed 6")
	t.check(is_equal_approx(t.root.get_node("GameState").time_speed, 6.0), "Console: speed sets the pace of the war")
	_c.run("speed 1")
	t.check(_c.run("save kept") == "Saved." and _c.run("load").contains("kept"), "Console: the campaign can be saved, and is listed")
	t.check(_c.complete("give bol") == (["give bolt_rifle"] as Array[String]), "Console: Tab knows the goods")
	t.check(_c.complete("take " + _c._called(home).left(-1)).has("take " + _c._called(home)), "Console: and the towns")
	t.check(_c.run("status").contains("You:"), "Console: status sums the war up")
	screen.free()


func _test_battle(t: SceneTree) -> void:
	var screen: WarWorld = _open_country(t)
	var war: CountryWar = _wd.country
	t.check(_c.run("join").begins_with("There is no battle"), "Console: nothing to join yet")
	_c.run("battle 12")
	t.check(war.battles.size() == 1, "Console: battle starts one from an empty map")
	var b: Dictionary = war.battles.values()[0]
	t.check(b["faction"] == "west" and war.men_in(b["from"], "west") == 12 and war.men_in(b["to"], "east") == 12, "Console: with the men asked for on each side")
	t.check(not FightHandover.setup_for(war, b["to"], "west").is_empty(), "Console: and it can be fought as a soldier")
	_c.run("battle 5 " + _c._called(war.home_of("west")))
	t.check(war.battles.values().any(func(x: Dictionary) -> bool: return x["faction"] == "east" and x["to"] == war.home_of("west")), "Console: a town of ours is attacked")
	screen.free()


func _test_skip(t: SceneTree) -> void:
	var screen: WarWorld = _open_country(t)
	t.check(_c.run("skip").begins_with("Say how long"), "Console: skip wants to know how long")
	_c.run("staff on")
	_c.run("skip 2d")
	t.check(is_equal_approx(_c.skip_left, 48.0 * _wd.REAL_SEC_PER_GAME_HOUR), "Console: days can be skipped too")
	_c.run("skip 12")
	var from: float = _wd.sim_clock_sec
	var began: int = Time.get_ticks_msec()
	while _c.skip_left > 0.0:
		_c.skip_on(0.05)
	print("  12 hours of war skipped in %d ms" % (Time.get_ticks_msec() - began))
	t.check(is_equal_approx(_wd.sim_clock_sec - from, 12.0 * _wd.REAL_SEC_PER_GAME_HOUR), "Console: skip moves the clock by just that much")
	t.check(not _wd.country.buildings(_wd.country.home_of("east"), "", false).filter(func(s: Dictionary) -> bool: return s["def_id"] == "refinery").is_empty(), "Console: the enemy plays on meanwhile")
	t.check(not _wd.country.buildings(_wd.country.home_of("west"), "refinery", false).is_empty(), "Console: and with staff on, so does our side")
	var next_door: Vector2i = _c._enemy_next_door()
	_c.run("cede " + _c._called(next_door))
	_c.run("men 60")
	_wd.country.set_objective("west", next_door)
	_c.run("skip battle")
	var said: String = ""
	while _c.skip_left > 0.0:
		said = _c.skip_on(0.05)
	t.check(said.contains("Type join") and not _wd.country.battles.is_empty(), "Console: skip battle stops when our next battle begins")
	screen.free()


func _test_endings(t: SceneTree) -> void:
	for won in [true, false]:
		var screen: WarWorld = _open_country(t)
		_c.run("win" if won else "lose")
		var status: Dictionary = _wd._last_victory_status
		t.check(status["decided"] and status["winner"] == ("west" if won else "east") and screen._menu.visible, "Console: %s ends the war with its last page" % ("win" if won else "lose"))
		t.check(_c.run("skip 5") == "This war is over.", "Console: a war that is over stands still")
		screen.free()


func _test_fight(t: SceneTree) -> void:
	FightScreen.next = FightScreen.invent({"seed": 12, "side": "west", "attacking": true, "kit": "rifleman"})
	var screen: FightScreen = load(FightScreen.SCENE).instantiate()
	t.root.add_child(screen)
	_c = DevCommands.new(t)
	_c.scene = screen
	var man: Rifleman = screen.driver.man
	t.check(_c.run("give all").contains("works in a campaign"), "Console: country commands stay out of a fight")
	_c.run("wound arm")
	t.check(man.wounds.size() == 1, "Console: wound wounds")
	_c.run("god")
	t.check(man.wounds.is_empty(), "Console: god heals first")
	for i in range(50):
		man.hurt("head", 2.0, -1)
	t.check(man.fit() and man.wounds.is_empty(), "Console: and then nothing hurts")
	_c.run("god off")
	man.hurt("torso", 3.0, -1)
	t.check(man.dead, "Console: until it is switched off")
	_c.run("heal")
	t.check(man.fit(), "Console: heal brings him back")
	man.gun()["mag"] = 0
	(man.gun()["pouches"] as Array).clear()
	_c.run("ammo")
	t.check(int(man.gun()["mag"]) == int(man.arm()["magazine"]) and (man.gun()["pouches"] as Array).size() == int(man.arm()["pouches"]), "Console: ammo fills magazine and pouches")
	_c.run("ammo on")
	man.gun()["mag"] = 1
	_c.every_frame(0.016)
	t.check(int(man.gun()["mag"]) == int(man.arm()["magazine"]), "Console: and can keep them full")
	_c.run("kit machine_gunner")
	t.check(man.kit == "machine_gunner" and man.gun()["id"] == "%s_west" % SmallArms.kit("machine_gunner")["arm"], "Console: kit changes the weapon")
	screen._process(1.0 / 60.0)
	var there: int = screen.fight.men.size()
	_c.run("spawn 4 them here")
	t.check(screen.fight.men.size() == there + 4 and screen.fight.men.back().side == "east", "Console: spawn brings men up")
	t.check(screen.fight.men.slice(-4).all(func(m: Rifleman) -> bool: return m.pos.distance_to(_c._aimed_at()) < 12.0), "Console: where the player looks")
	_c.run("freeze on")
	var stood: Array = screen.fight.men.map(func(m: Rifleman) -> Vector2: return m.go)
	for i in range(30):
		screen._process(1.0 / 60.0)
	t.check(stood.size() == screen.fight.men.size() and screen.fight.men.all(func(m: Rifleman) -> bool: return m.go == Vector2.ZERO), "Console: freeze stops everybody")
	_c.run("freeze off")
	_c.run("go village")
	t.check(man.pos.distance_to(screen.fight.ground.middle) < 10.0, "Console: go moves you to the village")
	_c.run("speed 0.25")
	t.check(is_equal_approx(Engine.time_scale, 0.25) and t.root.get_node("GameState").time_speed == 1.0, "Console: slow motion leaves the clock of the fight alone (D4)")
	_c.run("speed 1")
	_c.run("kill them")
	t.check(screen.fight.fit_men("east").is_empty() and man.fit(), "Console: kill leaves nobody standing over there")
	_c.run("win")
	t.check(screen.fight.result["winner"] == "west", "Console: win ends the fight")
	screen.free()
	FightScreen.next = {}
