class_name Credits
extends RefCounted
## Whose work is in the game, for the credits page. The licence of the models asks for it on screen.
## THIRD-PARTY-NOTICES.md has the full record with a link to each; a test keeps the two in step.

## [file in assets/source, title, author]
const MODELS: Array = [
	["soldier.glb", "Soldier", "J-Toastie"], ["truck_bonneted.glb", "M939 Truck", "J-Toastie"],
	["truck_cab_over.glb", "Military Truck - 2D/3D Collab", "Alex Safayan"], ["pickup.glb", "Toyota Hilux 97", "Muhammad Reyhan"],
	["patrol_car.glb", "Humvee", "madtrollstudio"], ["helicopter.glb", "Helicopter", "Zsky"], ["quadcopter.glb", "Drone", "NateGazzard"],
	["light_plane.glb", "Small Airplane", "Vojtěch Balák"]
]

## [what was recorded, by whom], all given to the public domain (CC0)
const SOUNDS: Array = [
	["Free Firearm Sound Library", "Ben Jaszczak, Brian Nelson, Kevin Heras and Matthew Nanney"],
	["Fantozzi's Footsteps", "qubodup"], ["25 CC0 mud SFX", "rubberduck"], ["Footsteps Leather, Cloth, Armor", "HaelDB"],
	["Impact", "qubodup"], ["35 wooden cracks/hits/destructions", "qubodup"], ["Metal impact sounds", "BMacZero"],
	["Breaking Rock", "themightyglider"], ["Shovel Sound", "themightyglider"], ["Various Paper Sound Effects", "Luckius"],
	["Rain (loopable)", "Ylmir"], ["Radio Noise", "Kresiek The Furry"], ["Helicopter Sounds", "aquinn"], ["Engine sounds(2)", "pauliuw"]
]

static func fill(box: VBoxContainer) -> void:
	box.add_child(PaperKit.label("3D models from poly.pizza, licensed under Creative Commons Attribution 3.0 (creativecommons.org/licenses/by/3.0). All were changed for this game: rescaled, repainted and partly rebuilt.", 13))
	box.add_child(PaperKit.rule())
	for m in MODELS:
		box.add_child(PaperKit.label("%s, by %s" % [m[1], m[2]], 14))
	box.add_child(PaperKit.rule())
	box.add_child(PaperKit.label("Ground, wall and roof pictures from Poly Haven (polyhaven.com), given to the public domain under CC0.", 13))
	box.add_child(PaperKit.rule())
	box.add_child(PaperKit.label("Sound recordings, given to the public domain (CC0) and cut for this game:", 13))
	for r in SOUNDS:
		box.add_child(PaperKit.label("%s, by %s" % [r[0], r[1]], 14))
	box.add_child(PaperKit.rule())
	box.add_child(PaperKit.label("Made with the Godot Engine (godotengine.org), under the MIT licence. Everything else is made by the game's own code.", 13))
