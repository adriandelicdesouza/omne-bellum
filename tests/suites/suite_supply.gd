extends RefCounted
## Crate kinds, standing limits, fuel, meals and convoys (D11), and the save-file format they end up in.

func run(t: SceneTree) -> void:
	_test_load_planning(t)
	_test_kinds_reach_their_place(t)
	_test_fuel_and_meals(t)
	_test_convoy_truck(t)
	_test_sqlite_round_trip(t)

func _fresh(t: SceneTree) -> Node:
	t.root.get_node("GameState").reset_stocks()
	var sim: Node = t.root.get_node("SectorSim")
	sim.theatre = null
	sim.reset_vertical_slice_state()
	return sim

func _test_load_planning(t: SceneTree) -> void:
	# Forward holds 12 ammunition against a minimum of 15, so 3 go first. After that the emptiest share
	# wins: heavy 2/6 = 0.33, then ammunition from 15/40 up to 20/40 = 0.50 (5 crates), and the tie at
	# 0.50 goes to ammunition, first on the list. Ten crates: 9 ammunition, 1 heavy.
	var have := {"small_arms": 12, "heavy": 2, "shells": 9, "medical": 6, "construction": 14, "fuel": 6, "rations": 10}
	var load := Stores.plan_load(have, SupplySim.DEFAULT_POLICY, Stores.START_REAR, 10)
	t.check(load == {"small_arms": 9, "heavy": 1}, "D11: a mixed load answers the biggest shortage first (%s)" % load)
	t.check(Stores.plan_load(have, SupplySim.DEFAULT_POLICY, {}, 10).is_empty(), "D11: an empty depot loads nothing")
	t.check(Stores.from({"fuel": 3, "unknown": 9}) == {"small_arms": 0, "heavy": 0, "shells": 0, "medical": 0, "construction": 0, "fuel": 3, "rations": 0}, "D20: a partial stock record is completed with zeros")

func _test_kinds_reach_their_place(t: SceneTree) -> void:
	var sim := _fresh(t)
	var gs: Node = t.root.get_node("GameState")
	var truck: Dictionary = sim.entities["logi_truck_1"]
	truck["pos"] = sim.BACKLINE_DEPOT_POS
	sim.transfer_truck_cargo("logi_truck_1", "shells")
	t.check(int(truck["cargo"]["shells"]) == 10 and int(gs.backline["shells"]) == 2, "D11: ten of the twelve shell crates fit on the truck")
	truck["pos"] = sim.FORWARD_DEPOT_POS
	t.check(sim.transfer_truck_cargo("logi_truck_1").contains("gun pit"), "D11: shells are not left at the forward depot")
	truck["pos"] = Vector3(SupplySim.SHELL_DUMP.x, 0.0, SupplySim.SHELL_DUMP.y)
	sim.transfer_truck_cargo("logi_truck_1")
	t.check(gs.artillery_shell_crates == 18 + 10 * 2, "D11: ten crates put twenty more shells beside the gun (%d)" % gs.artillery_shell_crates)
	var bp: Dictionary = sim.place_trench_line(Vector2(100.0, 0.0), Vector2(100.0, 24.0))
	t.check(int(bp["crates_owed"]) == 2, "D17: 24 m of trench needs two crates of building materials")

func _test_fuel_and_meals(t: SceneTree) -> void:
	var sim := _fresh(t)
	var gs: Node = t.root.get_node("GameState")
	var truck: Dictionary = sim.entities["logi_truck_1"]
	sim.supply.burn_fuel(truck, 3500.0)
	t.check(absf(float(truck["fuel"]) - 0.75) < 0.0001, "D11: 3.5 km uses a quarter of a 14 km tank")
	truck["fuel"] = 0.0
	truck["pos"] = Vector3(0.0, 0.0, -20.0)
	var from: Vector3 = truck["pos"]
	sim.supply._drive(truck, SectorLayout.FORWARD_DEPOT, 9.0, 4.0)
	var went := Vector2(truck["pos"].x - from.x, truck["pos"].z - from.z).length()
	t.check(absf(went - 7.5 * 0.25 * 4.0) < 0.2, "D11: a dry truck crawls 7.5 m in four seconds (%.1f)" % went)
	# Twelve meals feed six men twice. The third time each of the two squads opens a ration crate.
	for i in range(3):
		sim.supply._tick_meals(SupplySim.MEAL_SEC)
		if i == 1:
			t.check(int(gs.forward["rations"]) == 10, "D11: two meals come out of the squad's own packs")
	t.check(int(gs.forward["rations"]) == 8 and int(sim.squads["alpha"]["meals"]) == 18, "D11: the third meal opens one crate a squad")
	gs.forward["rations"] = 0
	sim.squads["alpha"]["meals"] = 0
	var man: Dictionary = sim.get_squad_members("alpha")[0]
	var spirits := float(man["morale"])
	sim.supply._tick_meals(SupplySim.MEAL_SEC)
	t.check(absf(spirits - float(man["morale"]) - 0.06) < 0.0001, "D11: a missed meal costs morale")

func _test_convoy_truck(t: SceneTree) -> void:
	var sim := _fresh(t)
	var gs: Node = t.root.get_node("GameState")
	var id: String = sim.supply.bring_in_convoy({"small_arms": 14, "medical": 6})
	var before := int(gs.backline["small_arms"])
	t.check(sim.entities[id]["pos"].x < -650.0, "D11: a convoy drives in at the edge of the map")
	for _i in range(200):
		sim.supply.tick(1.0)
		if int(gs.backline["small_arms"]) > before:
			break
	t.check(int(gs.backline["small_arms"]) == before + 14 and int(gs.backline["medical"]) == 22, "D11: it unloads every crate at the rear depot")
	for _i in range(200):
		sim.supply.tick(1.0)
	t.check(not sim.entities.has(id), "D11: the convoy lorry leaves the map again")

func _test_sqlite_round_trip(t: SceneTree) -> void:
	var rows: Array = []
	for i in range(700):
		rows.append([i, i * 0.25 - 3.0, "row %d, ünïcode ✓" % i, null if i % 7 == 0 else "x".repeat(i * 13 % 9000)])
	var blob := PackedByteArray([0, 1, 2, 253, 254, 255])
	var tables := [
		{"name": "many", "columns": [["n", "INTEGER"], ["r", "REAL"], ["s", "TEXT"], ["long", "TEXT"]], "rows": rows},
		{"name": "order", "columns": [["group", "BLOB"], ["big", "INTEGER"]], "rows": [[blob, 9007199254740993], [null, -9007199254740993]]},
		{"name": "none", "columns": [["a", "TEXT"]], "rows": []}
	]
	var bytes := SqliteFile.encode(tables, 3)
	t.check(bytes.slice(0, 16).get_string_from_ascii() == "SQLite format 3", "D10: a save starts with the SQLite header")
	var back := SqliteFile.decode(bytes)
	t.check(String(back["error"]).is_empty() and int(back["user_version"]) == 3, "D20: the schema version survives (%s)" % back["error"])
	t.check(back["tables"]["many"]["rows"] == rows, "D10: 700 rows with texts longer than a page come back the same")
	t.check(back["tables"]["order"]["rows"] == tables[1]["rows"], "D10: binary data, reserved names and 64-bit numbers come back the same")
	t.check((back["tables"]["none"]["rows"] as Array).is_empty(), "D10: an empty table comes back empty")
	t.check(not String(SqliteFile.decode(bytes.slice(0, 3000))["error"]).is_empty(), "D20: a cut-off file is refused, not half loaded")
	t.check(not String(SqliteFile.decode("not a database at all".to_utf8_buffer())["error"]).is_empty(), "D20: a file of another kind is refused")
