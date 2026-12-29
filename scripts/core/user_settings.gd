class_name UserSettings
extends RefCounted
## The player's own comfort settings. They belong to the machine, not to a campaign, and stay on disk
## in user://settings.cfg. Anything missing or out of range falls back to the default.

const PATH: String = "user://settings.cfg"
const DEFAULTS: Dictionary = {"volume": 0.8, "mouse": 1.0, "fullscreen": false, "shake": true}
const STEPS: Dictionary = {"volume": [0.0, 0.2, 0.4, 0.6, 0.8, 1.0], "mouse": [0.4, 0.7, 1.0, 1.4, 2.0]}

static var values: Dictionary = DEFAULTS.duplicate()

static func load_file(path: String = PATH) -> void:
	values = DEFAULTS.duplicate()
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return
	for key in DEFAULTS:
		var v: Variant = file.get_value("settings", key, DEFAULTS[key])
		if DEFAULTS[key] is bool:
			if v is bool:
				values[key] = v
		elif v is float or v is int:
			var steps: Array = STEPS[key]
			values[key] = clampf(float(v), steps[0], steps[steps.size() - 1])

static func put(key: String, value: Variant, path: String = PATH) -> void:
	values[key] = value
	var file := ConfigFile.new()
	for k in values:
		file.set_value("settings", k, values[k])
	file.save(path)

static func apply() -> void:
	var volume := float(values["volume"])
	AudioServer.set_bus_mute(0, volume <= 0.0)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.001)))
	if DisplayServer.get_name() != "headless":
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if values["fullscreen"] else DisplayServer.WINDOW_MODE_WINDOWED
		var now := DisplayServer.window_get_mode()
		if values["fullscreen"] != (now == DisplayServer.WINDOW_MODE_FULLSCREEN or now == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN):
			DisplayServer.window_set_mode(want)
