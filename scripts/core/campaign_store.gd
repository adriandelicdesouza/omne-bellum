class_name CampaignStore
extends RefCounted
## Campaign saves (D10, D20): the whole war in one ordinary SQLite file that any SQLite tool can open.
## Fields worth reading outside the game are columns. Everything else about a record sits in its
## `extra` column as Godot variant bytes, which keep every number exact; objects are never decoded.

const SCHEMA: int = 1
const AUTOSAVE: String = "autosave"
const SLOTS: Array[String] = ["slot_1", "slot_2", "slot_3", "slot_4", "slot_5"]

const ENTITY_COLUMNS: Array = [
	["id", "TEXT"], ["kind", "TEXT"], ["faction", "TEXT"], ["squad", "TEXT"], ["display_name", "TEXT"], ["person", "TEXT"], ["role", "TEXT"],
	["status", "TEXT"], ["health", "REAL"], ["morale", "REAL"], ["rounds", "INTEGER"], ["kills", "INTEGER"]
]
const SQUAD_COLUMNS: Array = [["id", "TEXT"], ["name", "TEXT"], ["faction", "TEXT"], ["order", "TEXT"], ["cache_rounds", "INTEGER"]]
const TRENCH_COLUMNS: Array = [["id", "TEXT"], ["kind", "TEXT"], ["label", "TEXT"], ["integrity", "REAL"], ["length_m", "REAL"], ["progress", "REAL"]]
const CRATER_COLUMNS: Array = [["faction", "TEXT"], ["radius_m", "REAL"], ["sim_time", "REAL"]]
const SECTOR_COLUMNS: Array = [["id", "TEXT"], ["name", "TEXT"], ["kind", "TEXT"], ["owner", "TEXT"], ["col", "INTEGER"], ["row", "INTEGER"]]
const LETTER_COLUMNS: Array = [["id", "INTEGER"], ["kind", "TEXT"], ["from", "TEXT"], ["subject", "TEXT"], ["body", "TEXT"], ["clock", "TEXT"], ["state", "TEXT"], ["answer", "TEXT"]]
const LEDGER_COLUMNS: Array = [["id", "TEXT"], ["name", "TEXT"], ["role", "TEXT"], ["squad_name", "TEXT"], ["age", "INTEGER"], ["home", "TEXT"], ["clock", "TEXT"], ["place", "TEXT"], ["cause", "TEXT"], ["letter", "TEXT"]]
const RADIO_COLUMNS: Array = [["id", "TEXT"], ["sender", "TEXT"], ["text", "TEXT"], ["priority", "TEXT"], ["grid", "TEXT"]]
const STOCKS: Dictionary = {"rear": "friendly rear depot", "front": "friendly forward depot", "enemy_rear": "enemy rear depot", "enemy_forward": "enemy forward depot"}
const TOGGLES: Array[String] = [
	"offline_persistence", "permadeath_enabled", "human_layer_enabled", "seasonal_drift_enabled", "medical_realism_level", "artillery_difficulty"
]

static var folder: String = "user://saves" # tests point this elsewhere
static var _task: int = -1
static var _last_error: String = ""
static var loaded_utc: int = 0 # LastSimulatedUTC of the save opened last (docs/03)

# ------------------------------------------------------------------ gathering and applying state

## Copies the running campaign into plain data. Quick; the slow part, encode(), can run on a thread.
static func capture(sim: Node) -> Dictionary:
	var toggles := {}
	for key in TOGGLES:
		toggles[key] = GameState.get(key)
	var record := {
		"meta": {
			"title": "Single sector" if sim.theatre == null else String(sim.theatre.sectors.get(sim.theatre.active_id, {}).get("name", "On the road")),
			"clock": GameState.get_formatted_clock(), "saved_utc": int(Time.get_unix_time_from_system()),
			"era": String(EraLoader.active_era.get("display_name", "")), "result": "" if sim.theatre == null else sim.theatre.result
		},
		"toggles": toggles, "era": EraLoader.active_era.duplicate(true), "sim_seconds": GameState.sim_seconds, "radio": GameState.radio_queue.slice(0, 200).duplicate(true),
		"possessed": sim.possessed_entity_id, "relocation": sim.relocation.duplicate(), "settling_sec": sim.settling_sec,
		"live": sim.capture_state(), "theatre": {} if sim.theatre == null else sim.theatre.capture_theatre(),
		"people": sim.people.capture(), "next_man": sim.next_man, "sitreps": sim.sitreps.duplicate(true)
	}
	return record

## Makes a loaded record the running campaign.
static func apply(sim: Node, record: Dictionary) -> void:
	for key in TOGGLES:
		if (record["toggles"] as Dictionary).has(key):
			GameState.set(key, record["toggles"][key])
	if not (record.get("era", {}) as Dictionary).is_empty(): # the pack travels with the save (D20)
		EraLoader.active_era = record["era"]
	GameState.sim_seconds = float(record["sim_seconds"])
	GameState.radio_queue.assign(record["radio"])
	sim.in_transit = false
	var theatre: Dictionary = record["theatre"]
	if theatre.is_empty():
		sim.theatre = null
		SectorLayout.use(SectorLayout.NORMANDY)
	else:
		sim.theatre = TheatreSim.new(sim)
		sim.theatre.restore_theatre(theatre)
		sim.watch_theatre()
		var live_id: String = record["live"].get("layout", SectorLayout.NORMANDY["id"])
		for id in sim.theatre.sectors:
			if sim.theatre.sectors[id]["layout"] == live_id:
				SectorLayout.use(sim.theatre.layout_of(id))
	sim.next_man = int(record.get("next_man", 0))
	sim.restore_state(record["live"])
	sim.people.restore(record.get("people", {}))
	sim.sitreps.assign(record.get("sitreps", []))
	sim.relocation = record.get("relocation", {})
	sim.settling_sec = float(record.get("settling_sec", 0.0))
	var body: String = record.get("possessed", "hq_commander")
	sim.possessed_entity_id = body if sim.entities.has(body) else "hq_commander"
	GameState.set_mode(GameState.Mode.HQ_ON_FOOT if sim.possessed_entity_id == "hq_commander" else GameState.Mode.FIELD_PERSONA)
	sim.sector_changed.emit(SectorLayout.ID)
	sim.possession_changed.emit("", sim.possessed_entity_id)
	if sim.theatre != null:
		sim.campaign_started.emit()

# ------------------------------------------------------------------ record <-> tables

static func to_tables(record: Dictionary) -> Array:
	var rows := {"entities": [], "squads": [], "trenches": [], "craters": [], "stocks": [], "sectors": []}
	var live: Dictionary = record["live"].duplicate()
	_put_sector(rows, "live", live)
	var theatre: Dictionary = record["theatre"].duplicate()
	if not theatre.is_empty():
		for rec in theatre["sectors"].values():
			var row: Dictionary = rec.duplicate()
			var state: Dictionary = row["state"].duplicate()
			_put_sector(rows, row["id"], state)
			row["state"] = state
			rows["sectors"].append(_to_row(row, SECTOR_COLUMNS))
		theatre.erase("sectors")
		for side in theatre["industry"]:
			for kind in theatre["industry"][side]["yard"]:
				rows["stocks"].append(["%s capital" % side, kind, theatre["industry"][side]["yard"][kind]])
	var meta: Array = [["schema", str(SCHEMA)]]
	for key in record["meta"]:
		meta.append([key, str(record["meta"][key])])
	var documents: Array = [["live", var_to_bytes(live)], ["theatre", var_to_bytes(theatre)]]
	var people: Dictionary = (record["people"] as Dictionary).duplicate()
	var lists := {"letters": [], "ledger": []}
	for pair in [["letters", LETTER_COLUMNS], ["ledger", LEDGER_COLUMNS]]:
		for item in people[pair[0]]:
			lists[pair[0]].append(_to_row(item, pair[1]))
		people.erase(pair[0])
	documents.append(["people", var_to_bytes(people)])
	for key in record:
		if not (key in ["meta", "live", "theatre", "radio", "people"]):
			documents.append([key, var_to_bytes(record[key])])
	var radio: Array = []
	for msg in record["radio"]:
		radio.append(_to_row(msg, RADIO_COLUMNS))
	return [
		{"name": "meta", "columns": [["key", "TEXT"], ["value", "TEXT"]], "rows": meta},
		{"name": "documents", "columns": [["key", "TEXT"], ["body", "BLOB"]], "rows": documents},
		{"name": "sectors", "columns": _with_extra(SECTOR_COLUMNS), "rows": rows["sectors"]},
		{"name": "stocks", "columns": [["place", "TEXT"], ["kind", "TEXT"], ["crates", "INTEGER"]], "rows": rows["stocks"]},
		{"name": "squads", "columns": _with_sector(SQUAD_COLUMNS), "rows": rows["squads"]},
		{"name": "entities", "columns": _with_sector(ENTITY_COLUMNS), "rows": rows["entities"]},
		{"name": "trenches", "columns": _with_sector(TRENCH_COLUMNS), "rows": rows["trenches"]},
		{"name": "craters", "columns": _with_sector(CRATER_COLUMNS), "rows": rows["craters"]},
		{"name": "letters", "columns": _with_extra(LETTER_COLUMNS), "rows": lists["letters"]},
		{"name": "ledger", "columns": _with_extra(LEDGER_COLUMNS), "rows": lists["ledger"]},
		{"name": "radio", "columns": _with_extra(RADIO_COLUMNS), "rows": radio}
	]

const _SECTOR_LISTS: Array = [["entities", ENTITY_COLUMNS], ["squads", SQUAD_COLUMNS], ["trenches", TRENCH_COLUMNS], ["craters", CRATER_COLUMNS]]

## Moves the long lists of a sector's state out into table rows and leaves the rest in `state`.
static func _put_sector(rows: Dictionary, id: String, state: Dictionary) -> void:
	for pair in _SECTOR_LISTS:
		if state.has(pair[0]):
			var list: Variant = state[pair[0]]
			for item in (list.values() if list is Dictionary else list):
				var row: Array = [id]
				row.append_array(_to_row(item, pair[1]))
				rows[pair[0]].append(row)
			state.erase(pair[0])
			state["has_" + pair[0]] = true
	for key in STOCKS: # for reading outside the game; the exact stock stays with the sector's state
		for kind in state.get(key, {}):
			rows["stocks"].append(["%s, %s" % [id, STOCKS[key]], kind, state[key][kind]])

static func from_tables(tables: Dictionary) -> Dictionary:
	var documents := {}
	for row in _rows(tables, "documents"):
		documents[row["key"]] = _thaw(row["body"])
	var meta := {}
	for row in _rows(tables, "meta"):
		meta[row["key"]] = row["value"]
	if not (documents.get("live") is Dictionary):
		return {"error": "The save has no sector in it."}
	var by_sector := {}
	for pair in _SECTOR_LISTS:
		for row in _rows(tables, pair[0]):
			var id := String(row.get("sector", "live"))
			row.erase("sector")
			by_sector.get_or_add(id, {}).get_or_add(pair[0], []).append(_from_row(row))
	var record := {"error": "", "meta": meta, "toggles": {}, "sim_seconds": 7.0 * 3600.0, "radio": [], "theatre": {}}
	for key in documents:
		record[key] = documents[key]
	_take_sector(by_sector, "live", record["live"])
	var theatre: Dictionary = record["theatre"]
	if not theatre.is_empty():
		theatre["sectors"] = {}
		for row in _rows(tables, "sectors"):
			var rec := _from_row(row)
			if not (rec.get("state") is Dictionary):
				rec["state"] = {}
			_take_sector(by_sector, rec["id"], rec["state"])
			theatre["sectors"][rec["id"]] = rec
	for row in _rows(tables, "radio"):
		record["radio"].append(_from_row(row))
	if record.has("people"):
		for key in ["letters", "ledger"]:
			record["people"][key] = _rows(tables, key).map(_from_row)
	return record

static func _take_sector(by_sector: Dictionary, id: String, state: Dictionary) -> void:
	for pair in _SECTOR_LISTS:
		if not bool(state.get("has_" + pair[0], false)):
			continue
		state.erase("has_" + pair[0])
		var items: Array = by_sector.get(id, {}).get(pair[0], [])
		if pair[0] == "craters":
			var craters: Array[Dictionary] = []
			craters.assign(items)
			state["craters"] = craters
		else:
			var keyed := {}
			for item in items:
				keyed[item["id"]] = item
			state[pair[0]] = keyed

static func _with_extra(columns: Array) -> Array:
	var out := columns.duplicate()
	out.append(["extra", "BLOB"])
	return out

static func _with_sector(columns: Array) -> Array:
	var out: Array = [["sector", "TEXT"]]
	out.append_array(_with_extra(columns))
	return out

## `extra` also remembers the order of the fields, so a record comes back exactly as it was.
static func _to_row(item: Dictionary, columns: Array) -> Array:
	var row: Array = []
	var rest := {}
	for key in item:
		rest[key] = item[key]
	for c in columns:
		row.append(item.get(c[0]))
		if rest.has(c[0]):
			rest[c[0]] = null
	row.append(var_to_bytes(rest))
	return row

static func _from_row(row: Dictionary) -> Dictionary:
	var rest: Variant = _thaw(row.get("extra"))
	var out: Dictionary = rest if rest is Dictionary else {}
	for key in out.keys():
		if out[key] == null and not row.has(key): # a column this file never had: leave it to the defaults
			out.erase(key)
	for key in row:
		if key != "extra" and row[key] != null:
			out[key] = row[key]
	return out

static func _thaw(body: Variant) -> Variant:
	return bytes_to_var(body) if body is PackedByteArray and not body.is_empty() else null

static func _rows(tables: Dictionary, name: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not tables.has(name):
		return out
	var columns: Array = tables[name]["columns"]
	for row in tables[name]["rows"]:
		var item := {}
		for i in range(mini(columns.size(), row.size())):
			item[columns[i] if columns[i] is String else columns[i][0]] = row[i]
		out.append(item)
	return out

# ------------------------------------------------------------------ files

static func path_of(slot: String) -> String:
	return "%s/%s.sqlite" % [folder, slot]

static func save_now(sim: Node, slot: String) -> String:
	wait()
	_last_error = _write(capture(sim), path_of(slot))
	return _last_error

## Saves without holding up the picture. Poll busy(), or call wait() before quitting.
static func save_in_background(sim: Node, slot: String) -> void:
	wait()
	var record := capture(sim)
	_task = WorkerThreadPool.add_task(func() -> void: _last_error = _write(record, path_of(slot)))

static func busy() -> bool:
	return _task >= 0 and not WorkerThreadPool.is_task_completed(_task)

static func wait() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

static func last_error() -> String:
	return _last_error

static func _write(record: Dictionary, path: String) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return SqliteFile.write(path, to_tables(record), SCHEMA)

## Reads a save. The result's "error" is empty when it can be applied.
static func load_file(path: String) -> Dictionary:
	var file := SqliteFile.read(path)
	if not String(file["error"]).is_empty():
		return {"error": "This save can't be read. %s" % file["error"]}
	if int(file["user_version"]) > SCHEMA:
		return {"error": "This save was made by a newer version of the game."}
	return from_tables(file["tables"])

static func load_slot(sim: Node, slot: String) -> String:
	wait()
	var record := load_file(path_of(slot))
	if String(record["error"]).is_empty():
		loaded_utc = int(record["meta"].get("saved_utc", "0"))
		apply(sim, record)
	return record["error"]

## What the load screen shows, newest first: [{slot, title, clock, era, saved_utc}].
static func list() -> Array[Dictionary]:
	wait()
	var out: Array[Dictionary] = []
	var names: Array[String] = [AUTOSAVE]
	names.append_array(SLOTS)
	for slot in names:
		if not FileAccess.file_exists(path_of(slot)):
			continue
		var file := SqliteFile.read(path_of(slot))
		var meta := {}
		for row in _rows(file.get("tables", {}), "meta"):
			meta[row["key"]] = row["value"]
		out.append({
			"slot": slot, "title": meta.get("title", "Unreadable save"), "clock": meta.get("clock", ""), "era": meta.get("era", ""), "result": meta.get("result", ""),
			"saved_utc": int(meta.get("saved_utc", "0")), "error": file["error"]
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["saved_utc"]) > int(b["saved_utc"]))
	return out
