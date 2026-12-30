class_name TechTree
extends RefCounted
## What each side has learned to make and do. A step is paid for bit by bit at the home town, in the
## materials it is really made of, and opens the steps after it. CountryWar pays and applies them.

const BRANCHES: Array[String] = ["Fieldworks", "Artillery", "Infantry", "Vehicles", "Industry"]
const RATE: Dictionary = {"bmats": 10, "rmats": 3, "emats": 3} ## assumption: the most that goes into a step every ten seconds

# assumption: every cost and every size of effect here is a first tuning value, not a sourced one
const STEPS: Dictionary = {
	"wire": {"branch": 0, "name": "Barbed wire", "needs": [], "cost": {"rmats": 30}, "opens": ["barbed_wire"], "does": "Wire to hold men up under fire."},
	"posts": {"branch": 0, "name": "Machine-gun posts", "needs": ["wire"], "cost": {"rmats": 60}, "opens": ["mg_pillbox"], "does": "Small posts that cover the ground in front."},
	"braced": {"branch": 0, "name": "Braced earthworks", "needs": ["wire"], "cost": {"bmats": 200, "rmats": 40}, "opens": [], "does": "Bases, trenches and bunkers can be raised to tier 2."},
	"obstacles": {"branch": 0, "name": "Mines and tank traps", "needs": ["wire"], "cost": {"bmats": 120, "rmats": 40, "emats": 40}, "opens": ["tank_traps", "minefield"], "does": "Stops tanks, and hurts whatever crosses."},
	"bunkers": {"branch": 0, "name": "Timber bunkers", "needs": ["posts"], "cost": {"bmats": 400, "rmats": 80}, "opens": ["bunker_square", "bunker_corner", "rifle_garrison", "mg_garrison", "observation_bunker"], "does": "Bunkers for rifles and machine guns."},
	"at_guns": {"branch": 0, "name": "Anti-tank guns", "needs": ["posts", "obstacles"], "cost": {"rmats": 120}, "opens": ["at_pillbox", "at_garrison"], "does": "Posts and bunkers that stop tanks."},
	"concrete": {"branch": 0, "name": "Reinforced concrete", "needs": ["bunkers", "obstacles", "braced"], "cost": {"bmats": 800, "rmats": 160}, "opens": [], "does": "Refineries make concrete, for tier 3 defences."},
	"towers": {"branch": 1, "name": "Observation towers", "needs": [], "cost": {"bmats": 120, "rmats": 20}, "opens": ["watchtower"], "does": "Watchtowers, which see one hexagon further."},
	"howitzers": {"branch": 1, "name": "Field howitzers", "needs": [], "cost": {"rmats": 100, "emats": 80}, "opens": ["towed_howitzer", "shell_arty_105"], "does": "Howitzers and the shells for them."},
	"casemates": {"branch": 1, "name": "Gun casemates", "needs": ["howitzers", "bunkers"], "cost": {"bmats": 300, "rmats": 120}, "opens": ["howitzer_garrison"], "does": "Bunkers that hold a howitzer."},
	"ranging": {"branch": 1, "name": "Sound ranging", "needs": ["howitzers", "towers"], "cost": {"rmats": 140}, "opens": [], "does": "Shells do a third more."},
	"fuzes": {"branch": 1, "name": "Delay fuzes", "needs": ["ranging"], "cost": {"rmats": 100, "emats": 180}, "opens": [], "does": "Shells do double damage to defences."},
	"lmg": {"branch": 2, "name": "Light machine guns", "needs": [], "cost": {"rmats": 90}, "opens": ["lmg", "ammo_mg"], "does": "Men with machine-gun ammunition hit a fifth harder."},
	"medics": {"branch": 2, "name": "Field hospitals", "needs": [], "cost": {"bmats": 300, "rmats": 20}, "opens": ["field_hospital", "bandage"], "does": "A hospital with bandages saves two in five wounded."},
	"rockets": {"branch": 2, "name": "Anti-tank rockets", "needs": ["lmg"], "cost": {"rmats": 120, "emats": 80}, "opens": ["rpg_launcher", "rocket_at"], "does": "Enemy tanks count for a third less while rockets last."},
	"storm": {"branch": 2, "name": "Assault troops", "needs": ["lmg", "medics"], "cost": {"rmats": 160, "emats": 80}, "opens": [], "does": "Attackers mind defences a third less."},
	"haul": {"branch": 3, "name": "Heavier trucks", "needs": [], "cost": {"bmats": 400, "rmats": 60}, "opens": [], "does": "Trucks carry two fifths more."},
	"cars": {"branch": 3, "name": "Armoured cars", "needs": [], "cost": {"rmats": 80}, "opens": ["armored_car"], "does": "Armoured cars from the garage."},
	"lifts": {"branch": 3, "name": "Motorised infantry", "needs": ["haul"], "cost": {"bmats": 400, "rmats": 100}, "opens": [], "does": "Soldiers reach other bases twice as fast."},
	"light_tanks": {"branch": 3, "name": "Light tanks", "needs": ["haul", "cars"], "cost": {"bmats": 300, "rmats": 180}, "opens": ["light_tank", "shell_tank_75"], "does": "Light tanks and the shells for them."},
	"medium_tanks": {"branch": 3, "name": "Medium tanks", "needs": ["light_tanks"], "cost": {"bmats": 500, "rmats": 280}, "opens": ["medium_tank"], "does": "Slow to build and hard to stop."},
	"diggers": {"branch": 4, "name": "Steam shovels", "needs": [], "cost": {"bmats": 240, "rmats": 40}, "opens": [], "does": "Mines gather half as much again."},
	"furnaces": {"branch": 4, "name": "Hot-blast furnaces", "needs": ["diggers"], "cost": {"bmats": 400, "rmats": 60}, "opens": [], "does": "Refineries work a third faster."},
	"assembly": {"branch": 4, "name": "Assembly lines", "needs": ["furnaces"], "cost": {"bmats": 600, "rmats": 120}, "opens": [], "does": "Factories and garages work a third faster."},
	"mass": {"branch": 4, "name": "Mass production", "needs": ["assembly"], "cost": {"bmats": 800, "rmats": 160}, "opens": [], "does": "Orders of 3 to 9 crates are made together, up to a third cheaper."},
	"cans": {"branch": 4, "name": "Canned food", "needs": [], "cost": {"rmats": 40}, "opens": [], "does": "Rations last a third longer."},
	"engineers": {"branch": 4, "name": "Engineer companies", "needs": ["diggers"], "cost": {"bmats": 300, "rmats": 60}, "opens": [], "does": "Everything is built and repaired half as fast again."},
}

var known: Array[String] = []
var queue: Array[String] = [] ## The first one is being paid for.
var paid: Dictionary = {} ## step -> {material: amount}


## The step that opens something, or "" for what everyone can make from the start.
static func step_for(id: String) -> String:
	for step in STEPS:
		if (STEPS[step]["opens"] as Array).has(id):
			return step
	return ""


func has(step: String) -> bool:
	return known.has(step)


func can_make(id: String) -> bool:
	var step: String = step_for(id)
	return step.is_empty() or known.has(step)


## Puts a step on the list, with whatever has to come before it.
func want(step: String) -> bool:
	if not STEPS.has(step) or known.has(step) or queue.has(step):
		return false
	for before in STEPS[step]["needs"]:
		want(before)
	queue.append(step)
	return true


## Takes a step off the list, with whatever needed it. What was paid stays paid.
func drop(step: String) -> void:
	queue.erase(step)
	for other in queue.duplicate():
		if (STEPS[other]["needs"] as Array).has(step):
			drop(other)


func left_to_pay(step: String) -> Dictionary:
	var out: Dictionary = {}
	for mat in STEPS[step]["cost"]:
		var left: int = int(STEPS[step]["cost"][mat]) - int((paid.get(step, {}) as Dictionary).get(mat, 0))
		if left > 0:
			out[mat] = left
	return out


func part_paid(step: String) -> float:
	if known.has(step):
		return 1.0
	var all: float = 0.0
	var left: float = 0.0
	for mat in STEPS[step]["cost"]:
		all += float(STEPS[step]["cost"][mat])
	for n in left_to_pay(step).values():
		left += float(n)
	return 1.0 - left / all


## Pays what it can out of `sp`, leaving `reserve` alone. Returns the step this finished, or "".
func pay(sp: Stockpile, reserve: Dictionary) -> String:
	if queue.is_empty():
		return ""
	var step: String = queue[0]
	var bank: Dictionary = paid.get_or_add(step, {})
	var left: Dictionary = left_to_pay(step)
	for mat in left:
		var n: int = mini(mini(int(left[mat]), int(RATE[mat])), sp.get_material(mat) - int(reserve.get(mat, 0)))
		if n > 0:
			bank[mat] = int(bank.get(mat, 0)) + sp.take_material(mat, n)
	if not left_to_pay(step).is_empty():
		return ""
	learn(step)
	return step


func learn(step: String) -> void:
	if not known.has(step):
		known.append(step)
	queue.erase(step)
	paid.erase(step)


func learn_all() -> void:
	for step in STEPS:
		learn(step)


func serialize() -> Dictionary:
	return {"known": known.duplicate(), "queue": queue.duplicate(), "paid": paid.duplicate(true)}


func deserialize(data: Dictionary) -> void:
	known.assign((data.get("known", []) as Array).filter(func(s: Variant) -> bool: return STEPS.has(s)))
	queue.assign((data.get("queue", []) as Array).filter(func(s: Variant) -> bool: return STEPS.has(s)))
	paid.clear()
	var bank: Dictionary = data.get("paid", {})
	for step in bank:
		if STEPS.has(step):
			paid[step] = {}
			for mat in bank[step]:
				paid[step][mat] = int(bank[step][mat])
