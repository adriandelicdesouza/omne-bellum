extends RefCounted
## Campaign files (D10, D20): nothing is lost or rounded, older files load with defaults, and broken or
## newer ones are refused.

const PATH: String = "user://test_saves/campaign.sqlite"

func run(t: SceneTree) -> void:
	var sim: Node = t.root.get_node("SectorSim")
	var gs: Node = t.root.get_node("GameState")
	sim.start_campaign(12)
	sim.place_trench_line(Vector2(300.0, 20.0), Vector2(300.0, 44.0))
	sim.order_fire_mission_at(Vector2(560.0, 0.0))
	sim.issue_squad_order("bravo", "ADVANCE", SectorLayout.MID_SOUTH)
	for _i in range(100):
		sim.step_simulation(0.5)
	sim.theatre.tick(200.0)
	gs.artillery_difficulty = 3
	gs.permadeath_enabled = true
	sim.swap_to_entity("alpha_1_sl")
	_test_exact(t, sim, gs)
	_test_old_file(t, sim)
	_test_refusals(t, sim)
	_test_background(t, sim)
	_test_slots(t, sim)
	_test_mixed_era(t, sim)
	_test_settings(t)
	gs.artillery_difficulty = 1
	gs.permadeath_enabled = false
	for f in DirAccess.get_files_at("user://test_saves"):
		DirAccess.remove_absolute("user://test_saves/" + f)
	DirAccess.remove_absolute("user://test_saves")
	sim.theatre = null
	SectorLayout.use(SectorLayout.NORMANDY)
	sim.start_new_sector()

## First difference between two records, "" when there is none. Numbers must match to the last digit
## and in type; only the order of a dictionary's keys is ignored.
func _difference(a: Variant, b: Variant, path: String = "") -> String:
	if typeof(a) != typeof(b):
		return "%s changed type" % path
	if a is Dictionary:
		for key in a:
			if not (path.is_empty() and key == "meta"): # holds the time of saving
				if not b.has(key):
					return "%s/%s is missing" % [path, key]
				var d := _difference(a[key], b[key], "%s/%s" % [path, key])
				if not d.is_empty():
					return d
		for key in b:
			if not a.has(key) and not (path.is_empty() and key == "error"):
				return "%s/%s is new" % [path, key]
		return ""
	if a is Array:
		if a.size() != b.size():
			return "%s has another length" % path
		for i in range(a.size()):
			var d := _difference(a[i], b[i], "%s/%d" % [path, i])
			if not d.is_empty():
				return d
		return ""
	return "" if a == b else "%s: %s became %s" % [path, a, b]

func _test_exact(t: SceneTree, sim: Node, gs: Node) -> void:
	var before := CampaignStore.capture(sim)
	t.check(CampaignStore._write(before, PATH).is_empty(), "D10: the campaign is written")
	var read_back := CampaignStore.load_file(PATH)
	t.check(String(read_back["error"]).is_empty(), "D10: and read back (%s)" % read_back["error"])
	var gap := _difference(before, read_back)
	t.check(gap.is_empty(), "D10: every field of every record is the same (%s)" % gap)
	t.check(read_back["live"]["entities"].keys() == before["live"]["entities"].keys(), "D10: and the men are in the same order")
	sim.start_campaign(99)
	gs.artillery_difficulty = 0
	gs.permadeath_enabled = false
	gs.sim_seconds += 9999.0
	CampaignStore.apply(sim, CampaignStore.load_file(PATH))
	gap = _difference(before, CampaignStore.capture(sim))
	t.check(gap.is_empty(), "D10: loading puts the running war back exactly (%s)" % gap)
	t.check(sim.possessed_entity_id == "alpha_1_sl" and gs.current_mode == gs.Mode.FIELD_PERSONA, "D3: the player is back in the same body")
	t.check(gs.artillery_difficulty == 3 and gs.permadeath_enabled, "D5: the campaign's own settings come back with it")
	# The two wars must also run on alike
	var a := _run_on(sim)
	CampaignStore.apply(sim, CampaignStore.load_file(PATH))
	t.check(a == _run_on(sim), "D10: a loaded war goes on just as the saved one would have")

func _run_on(sim: Node) -> String:
	sim.theatre.tick(120.0)
	return var_to_str(sim.theatre.capture_theatre()["industry"]) + str(sim.theatre.rng.state)

## A file from before a field existed: whole tables and columns are missing.
func _test_old_file(t: SceneTree, sim: Node) -> void:
	var tables := CampaignStore.to_tables(CampaignStore.capture(sim))
	var old: Array = []
	for table in tables:
		if table["name"] == "radio":
			continue
		if table["name"] == "entities":
			var at := -1
			for i in range(table["columns"].size()):
				if table["columns"][i][0] == "morale":
					at = i
			table["columns"].remove_at(at)
			for row in table["rows"]:
				row.remove_at(at)
				var extra: Dictionary = bytes_to_var(row[row.size() - 1])
				extra.erase("morale")
				extra.erase("fatigue")
				row[row.size() - 1] = var_to_bytes(extra)
		if table["name"] == "documents":
			for row in table["rows"]:
				if row[0] == "toggles":
					row[1] = var_to_bytes({"artillery_difficulty": 2})
		old.append(table)
	SqliteFile.write(PATH, old, 1)
	var record := CampaignStore.load_file(PATH)
	t.check(String(record["error"]).is_empty(), "D20: a file without the radio log or morale still loads")
	CampaignStore.apply(sim, record)
	var man: Dictionary = sim.get_squad_members("alpha", false)[0]
	t.check(absf(float(man["morale"]) - 0.75) < 0.0001 and absf(float(man["fatigue"]) - 0.1) < 0.0001, "D20: missing fields get a fresh soldier's values")
	sim.step_simulation(1.0)

func _test_refusals(t: SceneTree, sim: Node) -> void:
	SqliteFile.write(PATH, CampaignStore.to_tables(CampaignStore.capture(sim)), CampaignStore.SCHEMA + 1)
	t.check(String(CampaignStore.load_file(PATH)["error"]).contains("newer"), "D20: a save from a newer version is refused in plain words")
	t.check(not String(CampaignStore.load_file("user://test_saves/none.sqlite")["error"]).is_empty(), "D20: a missing file is an error, not a crash")
	SqliteFile.write(PATH, [{"name": "meta", "columns": [["key", "TEXT"], ["value", "TEXT"]], "rows": []}], 1)
	t.check(not String(CampaignStore.load_file(PATH)["error"]).is_empty(), "D20: a database without a sector is refused")

func _test_slots(t: SceneTree, sim: Node) -> void:
	var usual := CampaignStore.folder
	CampaignStore.folder = "user://test_saves"
	t.check(CampaignStore.save_now(sim, "slot_2").is_empty(), "D20: a slot can be saved")
	CampaignStore.save_in_background(sim, CampaignStore.AUTOSAVE)
	CampaignStore.wait()
	t.check(CampaignStore.last_error().is_empty(), "D20: and so can the autosave, on a worker thread")
	var saves := CampaignStore.list()
	t.check(saves.size() == 2 and saves.all(func(s: Dictionary) -> bool: return String(s["error"]).is_empty()), "D20: both are listed")
	t.check(CampaignStore.load_slot(sim, "slot_2").is_empty(), "D20: a slot loads")
	t.check(not CampaignStore.load_slot(sim, "slot_5").is_empty(), "D20: an empty slot says so")
	CampaignStore.folder = usual

## A war with parts from several eras loads as it was, even after another era was played in between.
func _test_mixed_era(t: SceneTree, sim: Node) -> void:
	var era: Node = t.root.get_node("EraLoader")
	var usual := CampaignStore.folder
	CampaignStore.folder = "user://test_saves"
	era.use("ww2_western_front", {"air": "ukraine_modern", "armor": "cold_war_proxy"})
	sim.start_campaign(9)
	for _i in range(20):
		sim.step_simulation(1.0)
	var pack: Dictionary = era.active_era.duplicate(true)
	var where: Vector3 = sim.armor.vehicle_of("friendly")["pos"]
	t.check(CampaignStore.save_now(sim, "slot_2").is_empty(), "D20: a mixed war saves")
	era.use("afghanistan_modern")
	sim.start_campaign(10)
	t.check(CampaignStore.load_slot(sim, "slot_2").is_empty() and era.active_era == pack, "D20: its mixed pack comes back with it")
	t.check(sim.armor.vehicle_of("friendly")["pos"] == where, "D20: and its vehicle stands where it stood")
	CampaignStore.folder = usual
	era.use("ww2_western_front")
	sim.start_campaign(12)

func _test_settings(t: SceneTree) -> void:
	var path := "user://test_saves/settings.cfg"
	var file := ConfigFile.new()
	file.set_value("settings", "volume", 40.0)
	file.set_value("settings", "mouse", "fast")
	file.save(path)
	UserSettings.load_file(path)
	t.check(float(UserSettings.values["volume"]) == 1.0 and float(UserSettings.values["mouse"]) == 1.0, "Settings out of range are pulled back, wrong types ignored")
	UserSettings.values = UserSettings.DEFAULTS.duplicate()

func _test_background(t: SceneTree, sim: Node) -> void:
	var t0 := Time.get_ticks_usec()
	var record := CampaignStore.capture(sim)
	var took := (Time.get_ticks_usec() - t0) / 1000.0
	t.check(took < 16.0, "D21: gathering a save fits in one frame (%.1f ms)" % took)
	var before := var_to_str(record["live"]["squads"])
	sim.step_simulation(5.0)
	t.check(var_to_str(record["live"]["squads"]) == before, "D10: the war can go on while the file is written")
