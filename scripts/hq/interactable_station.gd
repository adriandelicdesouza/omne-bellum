class_name InteractableStation
extends StaticBody3D
## Physical station inside the interactive HQ base (Map Table, Radio Desk, Bunk).

@export var station_label: String = "Station"
@export var target_mode: GameState.Mode = GameState.Mode.MAP_TABLE

const REACH_M: float = 2.3
const FACING: float = 0.8 # cosine: about 37 degrees either side

## The station a man at `eye` is standing at and turned towards, so he needn't look down at the table to
## use it. Null when there is none.
static func faced_from(eye: Vector3, forward: Vector3, stations: Array) -> InteractableStation:
	var ahead := Vector2(forward.x, forward.z).normalized()
	var best: InteractableStation = null
	var closest := REACH_M
	for st: InteractableStation in stations:
		var off := Vector2(st.global_position.x - eye.x, st.global_position.z - eye.z)
		if off.length() < closest and off.normalized().dot(ahead) > FACING:
			closest = off.length()
			best = st
	return best

func _ready() -> void:
	add_to_group("stations")

func get_prompt() -> String:
	return "[F] Use %s" % (EraLoader.desk_name().to_lower() if target_mode == GameState.Mode.RADIO_DESK else station_label)

func interact() -> void:
	GameState.set_mode(target_mode)
