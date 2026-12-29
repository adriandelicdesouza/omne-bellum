class_name Formations
extends RefCounted
## How men are grouped (docs/11). There is no fixed list of squads and no size a squad ought to have: a
## formation is founded from as many trained men as the player picks, takes a branch and a name, and can be
## made larger or smaller, put in a platoon or broken up again. "want" is the strength he set for it. Works on any pool of records, so the live sector and Tier 2 share it.

const CAMP: String = "camp" # the men waiting for a posting
## What a man in the line can carry besides his rifle, and the crate it is issued from.
const KIT: Dictionary = {"Machine Gunner": "heavy", "Medic": "medical", "Engineer": "construction"}
const KIT_WORDS: Dictionary = {"Machine Gunner": ["machine gun", "Machine guns"], "Medic": ["medical bag", "Medical bags"], "Engineer": ["set of tools", "Sets of tools"]}
const BRANCHES: Dictionary = {
	"line": {"label": "Fighting unit", "role": "Rifleman", "about": "Holds and takes ground."},
	"engineers": {"label": "Engineers", "role": "Engineer", "about": "Builds and repairs whatever you mark on the map."},
	"supply": {"label": "Supply", "role": "Carrier", "about": "Carries materials to building sites and drives the lorries."},
	"medical": {"label": "Medics", "role": "Medic", "about": "Fetches wounded men and runs the field hospital."},
	"mechanics": {"label": "Mechanics", "role": "Mechanic", "about": "Runs the workshop and mends lorries."}
}
const ORDER: Array[String] = ["line", "engineers", "supply", "medical", "mechanics"]
const NAMES: Array[String] = [
	"Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf", "Hotel", "India", "Juliett", "Kilo", "Lima", "Mike",
	"November", "Oscar", "Papa", "Quebec", "Romeo", "Sierra", "Tango", "Uniform", "Victor", "Whiskey", "Xray", "Yankee", "Zulu"
]
## Strength and kit of units from before the player set them (D20).
const OLD_FULL: Dictionary = {"line": 6, "engineers": 4, "supply": 4, "medical": 3, "mechanics": 2, "gunners": 3}
const OLD_KIT: Dictionary = {"Machine Gunner": 1, "Medic": 1, "Engineer": 1}

static func branch(squad: Dictionary) -> String:
	return String(squad.get("branch", "line"))

static func is_line(squad: Dictionary) -> bool:
	return branch(squad) == "line"

## Fit men of a formation, longest serving first.
static func men_of(entities: Dictionary, squad_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ent in entities.values():
		if ent["kind"] == "infantry" and ent["squad"] == squad_id and ent["status"] == "ok":
			out.append(ent)
	return out

## Trained men in camp who can be posted anywhere.
static func waiting(entities: Dictionary) -> Array[Dictionary]:
	return men_of(entities, CAMP).filter(func(m: Dictionary) -> bool: return m.get("stage", "ready") == "ready")

## The strength its commander set for a formation.
static func full_strength(squad: Dictionary) -> int:
	return int(squad.get("want", OLD_FULL.get(branch(squad), 0)))

static func kit_of(squad: Dictionary) -> Dictionary:
	return squad.get("kit", OLD_KIT)

static func role_for(entities: Dictionary, squad: Dictionary) -> String:
	if not is_line(squad):
		return BRANCHES.get(branch(squad), {"role": "Rifleman"})["role"]
	var have: Array = men_of(entities, squad["id"]).map(func(m: Dictionary) -> String: return m["role"])
	if not have.has("Squad Leader"):
		return "Squad Leader"
	for role in kit_of(squad):
		if have.count(role) < int(kit_of(squad)[role]):
			return role
	return "Rifleman"

## Moves a man into a formation: a new number, the job it lacks and the weapon that goes with it.
static func post(man: Dictionary, entities: Dictionary, squad: Dictionary) -> void:
	man["squad"] = "" # he must not be counted among the men he is about to join
	var role := role_for(entities, squad)
	man["squad"] = squad["id"]
	squad["next_number"] = int(squad["next_number"]) + 1
	man["role"] = role
	man["display_name"] = "%s-%d %s" % [squad["name"], int(squad["next_number"]), role]
	man["order"] = squad["order"]
	for key in ["job", "stage", "stage_sec"]:
		man.erase(key)
	arm(man, role)

static func arm(man: Dictionary, role: String) -> void:
	var weapon_id := EraLoader.weapon_for(man["faction"], role)
	if weapon_id != man["weapon"]:
		var weapon := CombatModel.weapon(weapon_id, EraLoader.active_era)
		man["weapon"] = weapon_id
		man["mag"] = int(weapon["magazine_rounds"])
		man["rounds"] = int(weapon["carried_rounds"])

const HEAVY_PER_GUN: int = 3 # assumption: launcher rounds that come up with a machine gun

## Sets the books of a unit that is just being formed: the strength and kit it was given, and nothing yet
## that nobody has carried up to it.
static func equip_new(squad: Dictionary, men: int, kit: Dictionary, dressings_per_bag: int) -> void:
	squad["want"] = men
	squad["kit"] = kit.duplicate()
	squad["next_number"] = 0
	squad["cache_rounds"] = 0
	squad["meals"] = 0
	squad["heavy_rounds"] = int(kit.get("Machine Gunner", 0)) * HEAVY_PER_GUN
	squad["dressings"] = int(kit.get("Medic", 0)) * dressings_per_bag

## First name nobody in the war is using. After Zulu they start again as the 2nd Alpha.
static func free_name(used: Array, from_the_end: bool = false) -> String:
	var names := NAMES.duplicate()
	if from_the_end:
		names.reverse()
	for round_no in range(1, 9):
		for name in names:
			var title: String = name if round_no == 1 else "%s %s" % [ordinal(round_no), name]
			if not used.has(title):
				return title
	return "Reserve %d" % used.size()

static func ordinal(n: int) -> String:
	return "%d%s" % [n, {1: "st", 2: "nd", 3: "rd"}.get(n, "th")]

static func id_of(title: String) -> String:
	return title.to_lower().replace(" ", "_")
