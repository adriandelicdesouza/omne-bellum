extends Node
## Data-driven Era Pack loader. Loads JSON definitions from res://schemas/.

const FIRST_PACK: String = "res://schemas/era_pack_ww2.example.json"

var active_era: Dictionary = {}
var _packs: Dictionary = {} # era id -> path

func _ready() -> void:
	find_packs()
	load_era_pack(FIRST_PACK)

## Lists the packs that ship with the game.
func find_packs() -> void:
	_packs.clear()
	for file in DirAccess.get_files_at("res://schemas"):
		if file.begins_with("era_pack") and file.ends_with(".json"):
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://schemas/" + file))
			if data is Dictionary and data.has("era_id"):
				_packs[String(data["era_id"])] = "res://schemas/" + file

func current_id() -> String:
	return String(active_era.get("era_id", ""))

## Pick-list entries for the campaign menu: [id, name, one line about it].
func choices() -> Array:
	var out: Array = []
	for id in _packs:
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_packs[id]))
		out.append([id, String(data.get("display_name", id)), String(data.get("summary", ""))])
	return out

func use(era_id: String) -> bool:
	return _packs.has(era_id) and load_era_pack(_packs[era_id])

func load_era_pack(path: String) -> bool:
	if not FileAccess.file_exists(path):
		push_warning("EraLoader: Missing era pack at %s" % path)
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("EraLoader: Invalid JSON in %s" % path)
		return false
	active_era = parsed
	print("EraLoader: Loaded '%s' (%s)" % [
		active_era.get("display_name", "Unknown"),
		active_era.get("era_id", "none")
	])
	return true

func get_comms_latency_sec() -> float:
	var comms: Dictionary = active_era.get("comms", {})
	return float(comms.get("base_latency_sec", 8.0))

## Chance that a convoy is hit on its last stretch. assumption: 8 % when a pack gives no figure.
func interdiction_risk() -> float:
	return float(active_era.get("logistics", {}).get("interdiction_risk", 0.08))
