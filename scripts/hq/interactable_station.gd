class_name InteractableStation
extends StaticBody3D
## Physical station inside the interactive HQ base (Map Table, Radio Desk, Bunk).

@export var station_label: String = "Station"
@export var target_mode: GameState.Mode = GameState.Mode.MAP_TABLE

func get_prompt() -> String:
	return "[F] Use %s" % station_label

func interact() -> void:
	GameState.set_mode(target_mode)
