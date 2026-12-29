class_name KeyBindings
extends RefCounted
## Which key does what. The player can move any of them; the choice lives in user://settings.cfg with
## the other comfort settings. Mouse buttons, [Esc] and the number keys stay where they are.
## Every prompt in the game is written with the standard keys and passed through shown() on its way to
## the screen, so it always names the key that really works.

## [action, what it does, the standard key's name in prompts]
const LIST: Array = [
	["move_forward", "Forward", "W"], ["move_back", "Back", "S"], ["move_left", "Left", "A"], ["move_right", "Right", "D"],
	["sprint", "Sprint", "Shift"], ["crouch", "Crouch", "C"], ["prone", "Lie down", "Z"], ["lean_left", "Lean left", "Q"], ["lean_right", "Lean right", "E"],
	["interact", "Use, dig, treat, carry", "F"], ["reload_or_cargo", "Reload, load", "R"], ["bandage", "Bandage", "B"], ["tourniquet", "Tourniquet", "N"],
	["throw_smoke", "Smoke", "G"], ["squad_orders", "Squad orders, load list", "Tab"], ["check_watch", "Watch and kit", "T"], ["read_orders", "Operation order", "O"],
	["return_to_hq", "Return to headquarters", "H"], ["toggle_third_person", "Third person", "V"], ["freelook", "Look around", "Alt"], ["show_help", "Controls", "F1"]
]

static var _standard: Dictionary = {} # action -> key code before the player changed anything
static var _names: Dictionary = {} # standard key name -> what to print instead, only where it differs

static func key_of(action: String) -> int:
	if InputMap.has_action(action):
		for e in InputMap.action_get_events(action):
			if e is InputEventKey:
				return e.physical_keycode if e.physical_keycode != 0 else e.keycode
	return 0

static func name_of(action: String) -> String:
	var code := key_of(action)
	return OS.get_keycode_string(code) if code != 0 else "none"

static func _set_key(action: String, code: int) -> void:
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			InputMap.action_erase_event(action, e)
			break
	var key := InputEventKey.new()
	key.physical_keycode = code as Key
	InputMap.action_add_event(action, key)

## Puts the saved keys in place: {action: physical key code}. Anything not named keeps its standard key.
static func apply(chosen: Dictionary) -> void:
	_names.clear()
	for row in LIST:
		var action: String = row[0]
		if not InputMap.has_action(action):
			continue
		if not _standard.has(action):
			_standard[action] = key_of(action)
		var code := int(chosen.get(action, _standard[action]))
		if code != key_of(action):
			_set_key(action, code)
		if code != int(_standard[action]):
			_names[row[2]] = OS.get_keycode_string(code)

## Moves an action to a key. If another action had it, the two trade places, so nothing is ever lost.
## Returns why it can't be done, or "".
static func move(chosen: Dictionary, action: String, code: int) -> String:
	if code == KEY_ESCAPE or code == KEY_F3 or (code >= KEY_0 and code <= KEY_9) or code == 0:
		return "That key is taken by the game."
	var old := key_of(action)
	for row in LIST:
		if row[0] != action and InputMap.has_action(row[0]) and key_of(row[0]) == code:
			chosen[row[0]] = old
	chosen[action] = code
	apply(chosen)
	return ""

## Rewrites "[F] Use" for a player who has moved that key. "[A/D]" and "[W/S]" are read as pairs.
static func shown(text: String) -> String:
	if _names.is_empty() or not text.contains("["):
		return text
	var out := ""
	var at := 0
	while at < text.length():
		var from := text.find("[", at)
		var to := text.find("]", from) if from >= 0 else -1
		if to < 0:
			break
		var parts := text.substr(from + 1, to - from - 1).split("/")
		for i in range(parts.size()):
			parts[i] = _names.get(parts[i], parts[i])
		out += text.substr(at, from - at) + "[" + "/".join(parts) + "]"
		at = to + 1
	return out + text.substr(at)
