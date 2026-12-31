class_name BaMix
extends RefCounted
## How loud each sort of sound is and how a passing bullet sounds: data/mix.json, and on top of it the
## player's own file, so that either can be turned without touching code. Levels add, other values replace.

const SHIPPED: String = "res://addons/ballistic_audio/data/mix.json"
const OWN: String = "user://audio_mix.json"

static var levels: Dictionary = {}
static var _read := -1

static func db(group: String) -> float:
	return float(levels.get(group, 0.0))

## Which sort a sound of this name is.
static func group(sound: String) -> String:
	for start in ["step", "brass", "hit", "debris", "ringing", "ricochet", "fragment"]:
		if sound.begins_with(start):
			return "casing" if start == "brass" else start
	if sound in ["cloth", "weapon_up", "weapon_down", "weapon_rattle", "weapon_rest", "pouch", "get_down", "belt"]:
		return "kit"
	if sound == "grenade_impact":
		return "blast"
	for end in ["_out", "_in", "_bolt", "_empty", "_switch", "_action", "mag_drop"]:
		if sound.ends_with(end):
			return "weapon"
	return "other"

## Reads both files again if the player's has changed since the last time. True if it did.
static func refresh() -> bool:
	var stamp := int(FileAccess.get_modified_time(OWN)) if FileAccess.file_exists(OWN) else 0
	if stamp == _read:
		return false
	_read = stamp
	levels = {}
	var tune := BaCrack.DEFAULTS.duplicate()
	for path in [SHIPPED, OWN]:
		if not FileAccess.file_exists(path):
			continue
		var read: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not read is Dictionary:
			push_warning("%s is not valid JSON and was left out" % path)
			continue
		var turned: Dictionary = read.get("levels_db", {})
		for key in turned:
			levels[key] = float(levels.get(key, 0.0)) + float(turned[key])
		var whizz: Dictionary = read.get("whizz", {})
		for key in whizz:
			if tune.has(key):
				tune[key] = float(whizz[key])
	for key in ["whiz_peak", "whine_peak"]:
		tune[key] = float(tune[key]) * db_to_linear(db("whiz"))
	BaCrack.tune = tune
	BaCrack.retune()
	return true

## Writes the player a file to turn, if he has none: every level at no change.
static func offer() -> void:
	if FileAccess.file_exists(OWN):
		return
	var shipped: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SHIPPED))
	var flat: Dictionary = {}
	for key in shipped["levels_db"]:
		flat[key] = 0
	var file := FileAccess.open(OWN, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"_how": "Your changes on top of the game's mix; saved changes are heard within a second. " + String(shipped["_how"]), "levels_db": flat, "whizz": {}}, "\t", false))
