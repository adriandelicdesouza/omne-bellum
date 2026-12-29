extends Node
## Data-driven Era Pack loader. Loads JSON definitions from res://schemas/.

var active_era: Dictionary = {}

func _ready() -> void:
	load_era_pack("res://schemas/era_pack_ww2.example.json")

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
