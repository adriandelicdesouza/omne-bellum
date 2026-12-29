class_name FieldInteractable
extends StaticBody3D
## Physical yard/field vehicle or artillery piece that the player can board/man directly with [F] (D3).

@export var entity_id: String = "logi_truck_1"
@export var prompt_verb: String = "Board"
@export var display_label: String = "Logi Truck 2.5t"

func get_prompt() -> String:
	return "[F] %s %s" % [prompt_verb, display_label]

func interact() -> void:
	SectorSim.swap_to_entity(entity_id)
