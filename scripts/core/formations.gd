class_name Formations
extends RefCounted
## How men are grouped (docs/11). There is no fixed list of squads: a formation is founded from trained
## men waiting in camp, takes a branch and a name, and can be filled up, robbed of men, put in a platoon
## or broken up again. Works on any pool of records, so the live sector and Tier 2 share it.

const CAMP: String = "camp" # the men waiting for a posting
const LINE_ROLES: Array[String] = ["Squad Leader", "Machine Gunner", "Medic", "Engineer", "Rifleman", "Rifleman"]
## men: how many a full one has. least: how few can start it.
const BRANCHES: Dictionary = {
	"line": {"label": "Rifle squad", "role": "Rifleman", "men": 6, "least": 4, "about": "Holds and takes ground. Costs a crate each of ammunition, heavy weapons and medical stores."},
	"engineers": {"label": "Engineer section", "role": "Engineer", "men": 4, "least": 2, "about": "Builds and repairs whatever you mark on the map."},
	"supply": {"label": "Supply section", "role": "Carrier", "men": 4, "least": 2, "about": "Carries materials to building sites and drives the lorries."},
	"medical": {"label": "Medical section", "role": "Medic", "men": 3, "least": 2, "about": "Fetches wounded men and runs the field hospital."},
	"mechanics": {"label": "Mechanics", "role": "Mechanic", "men": 2, "least": 1, "about": "Runs the workshop and mends lorries."}
}
const ORDER: Array[String] = ["line", "engineers", "supply", "medical", "mechanics"]
const NAMES: Array[String] = [
	"Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf", "Hotel", "India", "Juliett", "Kilo", "Lima", "Mike",
	"November", "Oscar", "Papa", "Quebec", "Romeo", "Sierra", "Tango", "Uniform", "Victor", "Whiskey", "Xray", "Yankee", "Zulu"
]
const LINE_KIT: Dictionary = {"small_arms": 1, "heavy": 1, "medical": 1}
const PLATOON_SQUADS: int = 4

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

static func full_strength(squad: Dictionary) -> int:
	return int(squad.get("want", BRANCHES[branch(squad)]["men"] if BRANCHES.has(branch(squad)) else 0))

static func role_for(entities: Dictionary, squad: Dictionary) -> String:
	if not is_line(squad):
		return BRANCHES.get(branch(squad), {"role": "Rifleman"})["role"]
	var have: Array = men_of(entities, squad["id"]).map(func(m: Dictionary) -> String: return m["role"])
	for role in LINE_ROLES:
		if role == "Rifleman" or not have.has(role):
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
	var weapon_id := EraLoader.weapon_for(man["faction"], role)
	if weapon_id != man["weapon"]:
		var weapon := CombatModel.weapon(weapon_id, EraLoader.active_era)
		man["weapon"] = weapon_id
		man["mag"] = int(weapon["magazine_rounds"])
		man["rounds"] = int(weapon["carried_rounds"])

## First name nobody in the war is using. After Zulu they start again as the 2nd Alpha.
static func free_name(used: Array) -> String:
	for round_no in range(1, 9):
		for name in NAMES:
			var title: String = name if round_no == 1 else "%s %s" % [ordinal(round_no), name]
			if not used.has(title):
				return title
	return "Reserve %d" % used.size()

static func ordinal(n: int) -> String:
	return "%d%s" % [n, {1: "st", 2: "nd", 3: "rd"}.get(n, "th")]

static func id_of(title: String) -> String:
	return title.to_lower().replace(" ", "_")
