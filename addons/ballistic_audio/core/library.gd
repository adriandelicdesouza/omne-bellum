class_name BaLibrary
extends RefCounted
## Weapon and ammunition profiles. A new weapon or load is a new entry in data/weapons.json (or a file
## given to load_file); nothing in the engine names a weapon.

const PATH: String = "res://addons/ballistic_audio/data/weapons.json"

static var _book: Dictionary = {}

static func book() -> Dictionary:
	if _book.is_empty():
		load_file(PATH)
	return _book

## Adds or replaces the entries of a file of the same shape.
static func load_file(path: String) -> void:
	var read: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	for part in read:
		if not _book.has(part):
			_book[part] = read[part]
		else:
			(_book[part] as Dictionary).merge(read[part], true)

static func ids() -> Array:
	return book()["weapons"].keys()

static func cartridge_ids() -> Array:
	return book()["cartridges"].keys()

## The full profile: the weapon, what it extends, its cartridge, then `over` (anything: speed, barrel_mm,
## cartridge, suppressed). What follows from barrel and suppressor is worked in.
static func weapon(id: String, over: Dictionary = {}) -> Dictionary:
	var weapons: Dictionary = book()["weapons"]
	var w: Dictionary = (weapons[id] as Dictionary).duplicate()
	while w.has("extends"):
		var base: Dictionary = (weapons[w["extends"]] as Dictionary).duplicate()
		w.erase("extends")
		base.merge(w, true)
		w = base
	var round_id: String = over.get("cartridge", w["cartridge"])
	var load: Dictionary = book()["cartridges"][round_id]
	for key in load:
		w[key] = load[key]
	if load.has("speed") and not over.has("speed"):
		w["speed"] = load["speed"]
	w["cartridge"] = round_id
	w.merge(over, true)
	# assumption: a decibel louder for every 50 mm of barrel short of the usual, and deeper with it
	var short: float = (float(w["ref_barrel_mm"]) - float(w["barrel_mm"])) / 50.0
	w["spl_db"] = float(w["spl_db"]) + clampf(short, -4.0, 6.0)
	w["body_hz"] = float(w["body_hz"]) * pow(clampf(float(w["barrel_mm"]) / float(w["ref_barrel_mm"]), 0.4, 2.0), 0.25)
	if w.get("suppressed", false):
		var s: Dictionary = book()["suppressor"]
		w["spl_db"] = float(w["spl_db"]) + float(s["spl_db"])
		w["body_hz"] = float(w["body_hz"]) * float(s["body_hz_times"])
		w["synth"] = s["synth"]
		w["top_db"] = s["top_db"]
		w["speed"] = float(w["speed"]) * float(s["speed_times"])
	return w
