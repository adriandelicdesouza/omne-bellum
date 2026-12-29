extends Node
## Era packs (D8): JSON files from res://schemas/ and, for mods, user://mods/. One pack is active at a
## time, either as written or mixed from several. Every field added since the first packs has a
## fallback here, so older packs keep loading (D20). Code asks this script what the era does; nothing
## anywhere checks which era it is.

const HQ_WORDS: Dictionary = {"hq_wooden_dugout": "Wooden dugout", "hq_canvas_tent": "Canvas tent", "hq_toc": "Operations room", "hq_basement_bunker": "Cellar"}
const FIRST_PACK: String = "res://schemas/era_pack_ww2.example.json"
## Parts of a pack that can be taken from another era in a hybrid campaign (docs/07).
const PARTS: Dictionary = {
	"weapons": {"label": "Weapons", "keys": ["weapon_pool", "weapons", "loadout", "launcher", "artillery"]},
	"radios": {"label": "Radios", "keys": ["comms"]},
	"air": {"label": "Aircraft and drones", "keys": ["air"]},
	"armor": {"label": "Armour", "keys": ["armor"]},
	"supply": {"label": "Supply", "keys": ["logistics"]},
	"tactics": {"label": "Tactics and fieldworks", "keys": ["trench_modifiers", "doctrine_weights"]},
	"look": {"label": "Uniforms and headquarters", "keys": ["look", "hq_scene", "people"]}
}
# The 1944 pack is the one everything was tuned with, so its doctrine counts as one
const BASE_SPREAD: float = 0.45
const BASE_BRACKETING: float = 0.8
const BASE_MASSED: float = 0.65

var mods_folder: String = "user://mods"
var active_era: Dictionary = {}
## Files that were left out, and why, for the campaign menu: [file name, first problem].
var rejected: Array = []
var _packs: Dictionary = {} # era id -> pack
var _from_mods: Dictionary = {} # era id -> file name

func _ready() -> void:
	find_packs()
	load_era_pack(FIRST_PACK)

# ------------------------------------------------------------------ finding and choosing packs

## Lists the packs that ship with the game, then the player's own. A mod with the id of a shipped era
## replaces it.
func find_packs() -> void:
	_packs.clear()
	_from_mods.clear()
	rejected.clear()
	for file in DirAccess.get_files_at("res://schemas"):
		if file.begins_with("era_pack") and file.ends_with(".json") and not file.ends_with(".schema.json"):
			_take("res://schemas/" + file, false)
	if DirAccess.dir_exists_absolute(mods_folder):
		var folders: Array = [mods_folder]
		for sub in DirAccess.get_directories_at(mods_folder):
			folders.append(mods_folder + "/" + sub)
		for folder in folders:
			for file in DirAccess.get_files_at(folder):
				if file.ends_with(".json"):
					_take(folder + "/" + file, true)

func _take(path: String, is_mod: bool) -> void:
	var json := JSON.new() # unlike parse_string, this one leaves the complaining to us
	var readable := json.parse(FileAccess.get_file_as_string(path)) == OK
	var data: Variant = json.data
	var wrong := PackCheck.problems(data) if readable else PackedStringArray(["it is not valid JSON, line %d" % (json.get_error_line() + 1)])
	if not wrong.is_empty():
		rejected.append([path.get_file(), wrong[0]])
		return
	_packs[String(data["era_id"])] = data
	if is_mod:
		_from_mods[String(data["era_id"])] = path.get_file()

func current_id() -> String:
	return String(active_era.get("era_id", ""))

func pack(era_id: String) -> Dictionary:
	return _packs.get(era_id, {})

## Pick-list entries for the campaign menu: [id, name, one line about it].
func choices() -> Array:
	var out: Array = []
	var ids: Array = _packs.keys()
	ids.sort_custom(func(a: String, b: String) -> bool: return [int(_packs[a].get("year", 9999)), a] < [int(_packs[b].get("year", 9999)), b])
	for id in ids:
		var line := String(_packs[id].get("summary", ""))
		out.append([id, String(_packs[id]["display_name"]), line + (" (from %s)" % _from_mods[id] if _from_mods.has(id) else "")])
	return out

## What one era brings for one of PARTS, in a line for the mixing page.
func part_line(era_id: String, part: String) -> String:
	var p := pack(era_id)
	match part:
		"weapons":
			var words: PackedStringArray = []
			for side in ["friendly", "enemy"]:
				var id := String(p.get("loadout", {}).get(side, {}).get("rifle", "bolt_rifle"))
				var name := String(p.get("weapons", {}).get(id, {}).get("display_name", "Bolt-action rifle"))
				if not words.has(name):
					words.append(name)
			return "%s. %s." % [" against ".join(words), String(p.get("artillery", {}).get("display_name", "105 mm howitzer"))]
		"radios":
			var minutes := roundi(float(p["comms"]["base_latency_sec"]) * GameState.CLOCK_SEC_PER_SECTOR_SEC / 60.0)
			return "%s. Reports take %s." % [p["comms"].get("desk_name", "Field telephone"), "about %d minutes on the clock" % minutes if minutes > 1 else "a minute or less"]
		"air":
			var names: PackedStringArray = []
			for kind in ["recon", "strike", "lift"]:
				if p.get("air", {}).has(kind):
					names.append(p["air"][kind]["display_name"])
			return "%s." % ", ".join(names) if not names.is_empty() else "None."
		"armor":
			return "%s." % p["armor"]["display_name"] if p.has("armor") else "None."
		"supply":
			return "%s.%s" % [p.get("logistics", {}).get("truck_name", "Supply lorry"), " Bombs buried in the road." if p.get("logistics", {}).has("road_bombs") else ""]
		"tactics":
			var spread := float(p.get("doctrine_weights", {}).get("fireteam_dispersion", BASE_SPREAD))
			var massed := float(p.get("doctrine_weights", {}).get("massed_assault_preference", BASE_MASSED))
			return "Men keep %s apart. Attacks come %s." % ["far" if spread > 0.65 else ("well" if spread > BASE_SPREAD else "a few paces"), "in mass" if massed >= 0.6 else ("in small groups" if massed < 0.35 else "in turns")]
		"look":
			return "%s." % HQ_WORDS.get(p.get("hq_scene", ""), "Wooden dugout")
	return ""

func use(era_id: String, swaps: Dictionary = {}) -> bool:
	if not _packs.has(era_id):
		return false
	active_era = mix(era_id, swaps)
	return true

## A pack with some parts taken from other eras. `swaps` maps a part from PARTS to an era id. A part the
## other era has none of (aircraft in 1944, say) is taken away.
func mix(era_id: String, swaps: Dictionary) -> Dictionary:
	var out: Dictionary = pack(era_id).duplicate(true)
	var words: PackedStringArray = []
	for part in PARTS:
		var from: String = swaps.get(part, era_id)
		if from == era_id or not _packs.has(from):
			continue
		for key in PARTS[part]["keys"]:
			out.erase(key)
			if _packs[from].has(key):
				var value: Variant = _packs[from][key]
				out[key] = value.duplicate(true) if value is Dictionary or value is Array else value
		words.append("%s from %s" % [String(PARTS[part]["label"]).to_lower(), _packs[from]["display_name"]])
	if not words.is_empty():
		out["display_name"] = "%s, mixed" % out["display_name"]
		out["summary"] = "%s." % "; ".join(words).capitalize() if words.size() == 1 else "%d parts from other eras." % words.size()
	return out

func load_era_pack(path: String) -> bool:
	if not FileAccess.file_exists(path):
		push_warning("EraLoader: Missing era pack at %s" % path)
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		push_error("EraLoader: Invalid JSON in %s" % path)
		return false
	active_era = parsed
	print("EraLoader: Loaded '%s' (%s)" % [active_era.get("display_name", "Unknown"), active_era.get("era_id", "none")])
	return true

# ------------------------------------------------------------------ what the active era does

func _part(key: String) -> Dictionary:
	return active_era.get(key, {})

func get_comms_latency_sec() -> float:
	return float(_part("comms").get("base_latency_sec", 8.0))

func jamming() -> float:
	return float(_part("comms").get("jamming_susceptibility", 0.0))

func has_drone_feed() -> bool:
	return bool(_part("comms").get("supports_live_drone_feed", false)) and not air("recon").is_empty()

## Seconds between a squad's reports of where it is and how many are fit.
func status_report_sec() -> float:
	return 4.0 if bool(_part("comms").get("supports_bft_pings", false)) else InfantrySim.STATUS_REPORT_SEC

func desk_name() -> String:
	return String(_part("comms").get("desk_name", "Field telephone"))

## Chance that a convoy is hit on its last stretch. assumption: 8 % when a pack gives no figure.
func interdiction_risk() -> float:
	return float(_part("logistics").get("interdiction_risk", 0.08))

func truck_name() -> String:
	return String(_part("logistics").get("truck_name", "Supply lorry"))

func truck_model() -> String:
	return String(_part("logistics").get("truck_model", "bonnet"))

func road_bombs() -> Dictionary:
	return _part("logistics").get("road_bombs", {})

## What a soldier carries. Squads were rifles and one light machine gun before packs could say.
func weapon_for(faction: String, role: String) -> String:
	var gunner := role == "Machine Gunner"
	return String(_part("loadout").get(faction, {}).get("machine_gun" if gunner else "rifle", "lmg_bipod" if gunner else "bolt_rifle"))

func gun_name() -> String:
	return String(_part("artillery").get("display_name", "105 mm howitzer"))

func gun_scale() -> float:
	return float(_part("artillery").get("scale", 1.0))

## "recon", "strike" or "lift". Empty when the era has none.
func air(kind: String) -> Dictionary:
	return _part("air").get(kind, {})

func armor() -> Dictionary:
	return _part("armor")

func look(faction: String) -> Dictionary:
	return _part("look").get(faction, {})

func hq_style() -> String:
	return String(active_era.get("hq_scene", "hq_wooden_dugout"))

## How well men see at night: 0 with their own eyes, up to 1 with thermal sights.
func night_sight() -> float:
	return float(_part("trench_modifiers").get("thermal_signature_weight", 0.0))

## Light and weather as this era's soldiers see them. assumption: the best sights give back three
## quarters of what darkness takes; rain and fog blind them as well.
func sight(sim_seconds: float) -> float:
	var seen := WeatherModel.visibility(sim_seconds)
	return maxf(seen, 0.75 * night_sight() * (1.0 - 0.5 * WeatherModel.rain(sim_seconds)))

func allows_work(kind: String) -> bool:
	match kind:
		"bunker": return bool(_part("trench_modifiers").get("allows_timber_bunkers", true))
		"netting": return bool(_part("trench_modifiers").get("allows_overhead_netting", true))
	return true

func _doctrine(key: String, base: float) -> float:
	return float(_part("doctrine_weights").get(key, base)) / base

## Gap between men in a squad, against 1944.
func spread_factor() -> float:
	return lerpf(1.0, _doctrine("fireteam_dispersion", BASE_SPREAD), 0.6)

## How quickly guns follow one round with the next, against 1944.
func bracketing_factor() -> float:
	return _doctrine("artillery_bracketing_speed", BASE_BRACKETING)

## Above 1, the enemy masses for an assault sooner; below, he keeps probing.
func massing_factor() -> float:
	return _doctrine("massed_assault_preference", BASE_MASSED)
