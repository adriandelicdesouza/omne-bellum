class_name Credits
extends RefCounted
## Whose work is in the game, for the credits page. The licence of the models asks for it on screen.
## THIRD-PARTY-NOTICES.md has the full record with a link to each; a test keeps the two in step.

## [file in assets/source, title, author]
const MODELS: Array = [
	["soldier.glb", "Soldier", "J-Toastie"], ["truck_bonneted.glb", "M939 Truck", "J-Toastie"],
	["truck_cab_over.glb", "Military Truck - 2D/3D Collab", "Alex Safayan"], ["pickup.glb", "Toyota Hilux 97", "Muhammad Reyhan"],
	["patrol_car.glb", "Humvee", "madtrollstudio"], ["helicopter.glb", "Helicopter", "Zsky"], ["quadcopter.glb", "Drone", "NateGazzard"],
	["light_plane.glb", "Small Airplane", "Vojtěch Balák"], ["bolt_rifle.glb", "Kar98k", "AdamKokrito"],
	["assault_rifle.glb", "M4 Carbine", "AdamKokrito"], ["curved_rifle.glb", "AKM", "J-Toastie"]
]

static func fill(box: VBoxContainer) -> void:
	box.add_child(PaperKit.label("3D models from poly.pizza, licensed under Creative Commons Attribution 3.0 (creativecommons.org/licenses/by/3.0). All were changed for this game: rescaled, repainted and partly rebuilt.", 13))
	box.add_child(PaperKit.rule())
	for m in MODELS:
		box.add_child(PaperKit.label("%s, by %s" % [m[1], m[2]], 14))
	box.add_child(PaperKit.rule())
	box.add_child(PaperKit.label("Made with the Godot Engine (godotengine.org), under the MIT licence. Everything else, sounds included, is made by the game's own code.", 13))
