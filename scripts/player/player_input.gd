class_name PlayerInput
extends RefCounted
## Actions added after the project's first input map. Registering them here keeps project.godot, which
## several branches touch at once, out of the change.

const EXTRA_KEYS: Dictionary = {
	"freelook": KEY_ALT,
	"tourniquet": KEY_N,
	"read_orders": KEY_O,
}

static func register() -> void:
	for action in EXTRA_KEYS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var key := InputEventKey.new()
		key.physical_keycode = EXTRA_KEYS[action]
		InputMap.action_add_event(action, key)
