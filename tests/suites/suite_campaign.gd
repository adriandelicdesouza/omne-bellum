extends RefCounted
## The campaign from first order to last report: objective, first-day notes, crates by hand, front
## priority, exhaustion, keys, credits and what the folder offers once the war is over (D4, D7, D11, D16).

var _sim: Node
var _era: Node
var _gs: Node

func run(t: SceneTree) -> void:
	_sim = t.root.get_node("SectorSim")
	_era = t.root.get_node("EraLoader")
	_gs = t.root.get_node("GameState")
	_era.use("ww2_western_front")
	_test_objective(t)
	_test_seeds(t)
	_test_settled(t)
	_test_crates(t)
	_test_crate_never_lost(t)
	_test_priority(t)
	_test_exhaustion(t)
	_test_tally_saved(t)
	_test_war_over(t)
	_test_guide(t)
	_test_stations(t)
	_test_keys(t)
	_test_credits(t)
	await _test_held_sound(t)
	_era.use("ww2_western_front")
	_sim.theatre = null
	_sim.reset_vertical_slice_state()

func _start() -> void:
	_sim.start_campaign(7, "europe_farmland")

func _men(squad_id: String) -> Array[Dictionary]:
	return _sim.get_squad_members(squad_id)

func _put(ent: Dictionary, at: Vector2) -> void:
	ent["pos"] = _sim.infantry.ground_pos(at)

func _clear_town() -> void:
	for id in _sim.squad_ids("enemy"):
		for ent in _men(id):
			_put(ent, SectorLayout.VILLAGE + Vector2(200.0, 0.0))

func _said(words: String) -> int:
	return _gs.radio_queue.filter(func(m: Dictionary) -> bool: return String(m["text"]).contains(words)).size()

func _test_objective(t: SceneTree) -> void:
	_start()
	t.check(_sim.objective_phase() == "TAKE", "D7: a sector opens with the town to be taken")
	var men := _men("alpha")
	for i in range(3):
		_put(men[i], SectorLayout.VILLAGE + Vector2(i * 2.0, 0.0))
	_put(_men("east_1")[0], SectorLayout.VILLAGE + Vector2(30.0, 0.0))
	_sim._tick_objective(1.0)
	t.check(_sim.objective_phase() == "CONTESTED" and _sim.village_hold_sec == 0.0, "D7: with an enemy in it the town doesn't count as held")
	_clear_town()
	_sim._tick_objective(1.0)
	_sim._tick_objective(1.0)
	t.check(_sim.objective_phase() == "HOLDING" and _said("it's clear") == 1, "the men in the town say once that it is clear")
	t.check(WarWords.objective().contains("10 more minutes"), "D7: 38 of 40 s are 10 minutes on the clock")
	_sim.village_hold_sec = 36.0
	t.check(WarWords.objective().contains("1 more minute."), "D7: 4 s are 1 minute")
	_put(men[0], SectorLayout.ALPHA_START)
	_sim._tick_objective(1.0)
	t.check(_said("no longer have enough men") == 1, "losing the hold is reported")
	for i in range(3):
		_put(men[i], SectorLayout.VILLAGE)
	_sim._tick_objective(5.0)
	t.check(_sim.sector_result == "victory" and _sim.stands_still(), "D7: forty seconds win the sector, and it stands still")
	t.check(int(_sim.theatre.tally.get("sectors_won", 0)) == 1, "the last report counts the sector")
	_sim.resting = true
	_start()
	_sim.resting = false

func _test_seeds(t: SceneTree) -> void:
	var rolls: Array[int] = []
	for s in [3, 4, 3]:
		_sim.start_campaign(s, "europe_farmland")
		rolls.append(_sim.infantry.rng.randi())
	t.check(rolls[0] != rolls[1], "two wars don't open with the same battle")
	t.check(rolls[0] == rolls[2], "D10: the same seed gives the same battle again")

func _test_settled(t: SceneTree) -> void:
	_start()
	var man: Dictionary = _men("alpha")[0]
	t.check(is_equal_approx(InfantrySim.settled_cover(man, 0.6), 0.7), "a prepared hedge hides a quarter of what still showed: 0.6 + 0.4 x 0.25")
	t.check(is_equal_approx(InfantrySim.settled_cover(man, 0.9), 0.9) and InfantrySim.settled_cover(man, 0.0) == 0.0, "a trench gains nothing, nor does open ground")
	man["moving"] = true
	InfantrySim.settled_cover(man, 0.6)
	man["moving"] = false
	t.check(is_equal_approx(InfantrySim.settled_cover(man, 0.6), 0.6), "a man who has just moved has only the hedge")
	for _i in range(90):
		InfantrySim.settled_cover(man, 0.6)
	t.check(is_equal_approx(InfantrySim.settled_cover(man, 0.6), 0.7), "after 90 s he has settled in")

func _test_crates(t: SceneTree) -> void:
	_start()
	var man: Dictionary = _men("alpha")[0]
	_put(man, SectorLayout.FORWARD_DEPOT)
	var before := int(_gs.forward["small_arms"])
	var cache := int(_sim.squads["alpha"]["cache_rounds"])
	_sim.supply.take_crate(man, "small_arms")
	t.check(man["carrying"] == "small_arms" and int(_gs.forward["small_arms"]) == before - 1, "D11: a crate in his arms is one less in the depot")
	_sim.supply.take_crate(man, "small_arms")
	t.check(int(_gs.forward["small_arms"]) == before - 1, "D11: he can carry only one")
	_put(man, SectorLayout.FORWARD_DEPOT + Vector2(0.0, 60.0))
	t.check(_sim.supply.drop_near(man).is_empty() and man["carrying"] == "small_arms", "D11: nothing to do with it in an empty field")
	_put(man, _sim.cache_position("alpha"))
	_sim.supply.drop_crate(man)
	t.check(int(_sim.squads["alpha"]["cache_rounds"]) == cache + 260 and man["carrying"] == "", "D11: the squad gets the 260 rounds of one crate")
	var bp: Dictionary = _sim.place_work("sandbags", Vector2(300.0, 80.0), Vector2(300.0, 92.0))
	var owed := int(bp["crates_owed"])
	man["carrying"] = "construction"
	_put(man, Vector2(302.0, 86.0))
	_sim.supply.drop_crate(man)
	t.check(owed > 0 and int(bp["crates_owed"]) == owed - 1, "D11: materials carried to a building site are used there")
	man["carrying"] = "shells"
	_put(man, SectorLayout.GUN_PIT + Vector2(3.0, 0.0))
	var shells: int = _gs.artillery_shell_crates
	_sim.supply.drop_crate(man)
	t.check(_gs.artillery_shell_crates == shells + Stores.SHELLS_PER_CRATE, "D11: a crate of shells goes to the gun")
	var truck: Dictionary = _sim.entities["logi_truck_1"]
	truck["cargo"] = {"medical": 2}
	truck["cargo_crates"] = 2
	_put(man, Vector2(truck["pos"].x + 3.0, truck["pos"].z))
	_sim.supply.take_crate(man, "medical")
	t.check(man["carrying"] == "medical" and int(truck["cargo_crates"]) == 1, "D11: crates come off a lorry too")

func _test_crate_never_lost(t: SceneTree) -> void:
	_start()
	var man: Dictionary = _men("alpha")[0]
	_put(man, SectorLayout.FORWARD_DEPOT)
	var all := int(_gs.forward["rations"])
	_sim.swap_to_entity(man["id"])
	_sim.supply.take_crate(man, "rations")
	_sim.return_to_hq()
	t.check(int(_gs.forward["rations"]) == all and man["carrying"] == "", "D3, D11: leaving the man returns his crate to the depot")
	_sim.supply.take_crate(man, "rations")
	_sim.infantry.damage(man, 500.0)
	t.check(int(_gs.forward["rations"]) == all, "D11: so does his death")

func _test_priority(t: SceneTree) -> void:
	_start()
	var th: TheatreSim = _sim.theatre
	th.manpower["friendly"] = 1.0
	for id in th.contested_ids():
		th._reserves_of(id)["friendly"] = 0
	th.set_priority("friendly", "c2r2")
	th._send_men("friendly")
	t.check(int(th._reserves_of("c2r2")["friendly"]) == 1 and int(th._reserves_of("c2r0")["friendly"]) == 0, "D7: the last recruit goes to the front that comes first")
	th.manpower["friendly"] = 100.0
	for _i in range(30):
		th._send_men("friendly")
	t.check(int(th._reserves_of("c2r2")["friendly"]) == 12 and int(th._reserves_of("c2r0")["friendly"]) == 8, "D11: it may hold 4 men more than the 8 of the others")
	th.set_priority("friendly", "c2r2")
	t.check(th.priority["friendly"] == "", "choosing it again spreads them evenly")

func _test_exhaustion(t: SceneTree) -> void:
	_start()
	var th: TheatreSim = _sim.theatre
	t.check(is_equal_approx(th.will_to_fight("enemy"), 0.7), "D7: with 150 recruits waiting an army stays steady")
	th.manpower["enemy"] = 0.0
	t.check(is_equal_approx(th.will_to_fight("enemy"), 0.15), "D7: with none it loses heart")
	th.sectors["c2r0"]["owner"] = "friendly"
	th.sectors["c3r0"]["owner"] = "contested"
	t.check(is_equal_approx(th.will_to_fight("enemy"), 0.10) and is_equal_approx(th.ground_gained("friendly"), 1.0), "D7: one sector lost costs an army 0.05 of its resolve")
	th.time = 72.0 * 240.0
	t.check(is_equal_approx(th.recruiting(), 0.5), "D7: after three days half the usual recruits come")
	th.time = 200.0 * 240.0
	th.manpower["friendly"] = 50.0
	th._flow()
	t.check(float(th.manpower["friendly"]) < 50.0, "D7: and the depots empty, even on a quiet front")
	th.result = ""
	th.manpower = {"friendly": 0.0, "enemy": 0.0}
	th.morale = {"friendly": 0.19, "enemy": 0.18}
	th._check_exhaustion()
	t.check(th.result == "victory", "D7: when both are finished the weaker heart gives up")
	th.result = ""
	th.morale["friendly"] = 0.7
	t.check(th.recruiting() == 0.0, "D7: after four days none do, so no war lasts for ever")
	th.morale["enemy"] = 0.19
	th._check_exhaustion()
	t.check(th.result == "victory" and _sim.stands_still(), "D7: an army with no men to send and no heart gives up the war")
	_start()
	_sim.theatre.manpower["friendly"] = 0.0
	_sim.theatre.morale["friendly"] = 0.19
	_sim.theatre._check_exhaustion()
	t.check(_sim.theatre.result == "defeat", "D12: the same rule holds for ours")

func _test_tally_saved(t: SceneTree) -> void:
	_start()
	_sim.theatre.count("carried", 3)
	_sim.theatre.set_priority("friendly", "c2r0")
	var kept: Dictionary = _sim.theatre.capture_theatre()
	var again := TheatreSim.new(_sim)
	again.restore_theatre(kept)
	t.check(int(again.tally["carried"]) == 3 and again.priority["friendly"] == "c2r0", "D20: totals and front priority are saved")
	kept.erase("tally")
	kept.erase("priority")
	again = TheatreSim.new(_sim)
	again.restore_theatre(kept)
	again.count("carried")
	t.check(int(again.tally["carried"]) == 1 and again.priority["friendly"] == "", "D20: a save from before they existed still loads")

func _texts(node: Node) -> String:
	var out := ""
	for c in node.find_children("*", "", true, false):
		if c is Button or c is Label:
			out += c.text + "\n"
	return out

func _test_war_over(t: SceneTree) -> void:
	_start()
	var menu := CampaignMenu.new()
	t.root.add_child(menu)
	menu._home()
	t.check(_texts(menu).contains("Back to the war") and menu._actions.size() <= 9, "D16: a running war can be gone back to")
	_sim.theatre.end_war("victory", "Test.")
	menu._home()
	var words := _texts(menu)
	t.check(not words.contains("Back to the war") and not words.contains("Save\n"), "D7: a finished war can't be gone back to or saved")
	t.check(words.contains("Read the last report") and words.contains("New campaign"), "D7: its report can be read and a new one begun")
	t.check(WarWords.totals().size() == 3, "the last report has its totals")
	menu._settings_page()
	t.check(menu._actions.size() <= 9, "D16: the settings fit nine keys")
	menu._keys_page()
	t.check(menu._actions.size() <= 9, "D16: so does a sheet of keys")
	t.root.remove_child(menu)
	menu.free()
	t.auto_accept_quit = true
	t.paused = false

func _test_guide(t: SceneTree) -> void:
	_start()
	var path := "user://test_settings.cfg"
	var kept: Dictionary = UserSettings.values.duplicate()
	UserSettings.values["guide"] = true
	var note := Orientation.new()
	t.root.add_child(note)
	note.begin()
	note.tick(false)
	t.check(note.visible and note.step_name() == "map", "a first campaign begins with the map table")
	_gs.set_mode(_gs.Mode.MAP_TABLE)
	note.tick(false)
	t.check(note.step_name() == "order", "walking up to it crosses that off")
	_sim.issue_squad_order("alpha", "HOLD", SectorLayout.ALPHA_START)
	note.tick(true)
	t.check(note.step_name() == "supply" and not note.visible, "an order crosses off the next, and the note hides behind other papers")
	_sim.swap_to_entity("logi_truck_1")
	note.tick(false)
	t.check(note._label.text.contains("rear depot"), "a post taken early is explained, whatever step he is on")
	_sim.return_to_hq()
	note._done.erase("swap")
	_sim.supply.enabled = true
	_gs.set_mode(_gs.Mode.HQ_ON_FOOT)
	note.tick(false)
	t.check(note.step_name() == "swap", "supply runs cross off the third")
	for post in ["alpha_1_sl", "logi_truck_1", "gun_105mm_1"]:
		_sim.swap_to_entity(post)
		note.tick(false)
		t.check(note.visible and note._label.text.contains("[H]"), "every post is told the way back (%s)" % post)
	_sim.return_to_hq()
	note.tick(false)
	t.check(note.step_name() == "guns", "back at headquarters come the guns")
	_sim.order_fire_mission_at(SectorLayout.VILLAGE)
	note.tick(false)
	t.check(note.step_name() == "attack" and note._label.text.contains("about five times"), "then the attack, shells first")
	for id in _sim.squad_ids("friendly"):
		_sim.squad_reports[id] = {"strength": 3, "suppression": 0.0}
	t.check(Orientation.attack_words().contains("Pull both squads back"), "after a failed attack it says how to recover")
	_sim.theatre.count("sectors_won")
	t.check(note._is_done("attack"), "the notes stay until the first town is won")
	t.root.remove_child(note)
	note.free()
	UserSettings.values = kept
	t.check(not FileAccess.file_exists(path), "the test wrote no settings")

func _test_stations(t: SceneTree) -> void:
	var table := InteractableStation.new()
	t.root.add_child(table)
	table.global_position = Vector3(0.0, 0.55, 0.0)
	var level := Vector3(0.0, 0.0, -1.0)
	t.check(InteractableStation.faced_from(Vector3(0.0, 1.65, 2.0), level, [table]) == table, "a man at the table needn't look down to use it")
	t.check(InteractableStation.faced_from(Vector3(0.0, 1.65, 2.0), -level, [table]) == null, "but he has to face it")
	t.check(InteractableStation.faced_from(Vector3(0.0, 1.65, 3.0), level, [table]) == null, "and stand near it")
	t.root.remove_child(table)
	table.free()

func _test_keys(t: SceneTree) -> void:
	PlayerInput.register()
	var chosen := {}
	KeyBindings.apply(chosen)
	for row in KeyBindings.LIST:
		t.check(InputMap.has_action(row[0]) and KeyBindings.key_of(row[0]) != 0, "every listed action has a key (%s)" % row[0])
	t.check(KeyBindings.shown("[F] Use  [A/D] Turn [1-7]") == "[F] Use  [A/D] Turn [1-7]", "standard keys are printed as written")
	t.check(KeyBindings.move(chosen, "interact", KEY_B) == "", "a key can be moved")
	t.check(KeyBindings.key_of("interact") == KEY_B and KeyBindings.key_of("bandage") == KEY_F, "the two actions trade places")
	t.check(KeyBindings.shown("Hold [F] Dig, [B] Bandage, [A/D]") == "Hold [B] Dig, [F] Bandage, [A/D]", "prompts name the keys that work")
	t.check(KeyBindings.move(chosen, "interact", KEY_ESCAPE) != "" and KeyBindings.move(chosen, "interact", KEY_3) != "", "Esc and the number keys can't be taken")
	var path := "user://test_keys.cfg"
	var kept: Dictionary = UserSettings.keys
	UserSettings.keys = chosen
	UserSettings.store(path)
	UserSettings.load_file(path)
	t.check(int(UserSettings.keys.get("interact", 0)) == KEY_B, "moved keys are saved")
	DirAccess.remove_absolute(path)
	UserSettings.load_file(path)
	UserSettings.keys = kept
	KeyBindings.apply({})
	t.check(KeyBindings.key_of("interact") == KEY_F and KeyBindings.key_of("bandage") == KEY_B, "and can all be put back")
	var fire: Array = InputMap.action_get_events("fire_weapon")
	t.check(fire.any(func(e: InputEvent) -> bool: return e is InputEventMouseButton), "the mouse is left alone")

func _test_credits(t: SceneTree) -> void:
	var notices := FileAccess.get_file_as_string("res://THIRD-PARTY-NOTICES.md")
	var rows := 0
	for line in notices.split("\n"):
		if line.begins_with("| `"):
			rows += 1
	t.check(rows == Credits.MODELS.size(), "every model in the notices is on the credits page")
	for m in Credits.MODELS:
		t.check(notices.contains("| `%s` | %s | %s |" % m), "the credits page and the notices agree on %s" % m[0])
	for r in Credits.SOUNDS:
		t.check(notices.contains("| %s | %s | http" % r), "the credits page and the notices agree on %s" % r[0])

func _test_held_sound(t: SceneTree) -> void:
	_start()
	var bank := SoundBank.new()
	t.root.add_child(bank)
	var hum := AudioStreamWAV.new()
	var second := PackedByteArray()
	second.resize(88200)
	hum.data = second
	for p in [bank._voices[0], bank._loops["engine"], bank._loops["rain"]]: # only a sounding voice can be held
		p.stream = hum
		p.play()
	for _i in range(4):
		await t.physics_frame
	bank.hold_still(true)
	t.check(bank._voices[0].stream_paused and bank._loops["engine"].stream_paused and not bank._loops["rain"].stream_paused, "D4: a paused clock holds the battle's sounds, not the weather's")
	bank.hold_still(false)
	t.check(not bank._voices[0].stream_paused, "D4: and they go on with it")
	t.root.remove_child(bank)
	bank.free()
	var ears: Node = t.root.get_node("AudioAcoustics")
	ears.queue_world_sound("rifle", Vector3(3430.0, 0.0, 0.0))
	_start()
	t.check(ears._pending_events.is_empty(), "D14: a sound on its way does not follow headquarters to another sector")
