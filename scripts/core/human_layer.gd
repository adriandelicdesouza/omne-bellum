class_name HumanLayer
extends RefCounted
## The men behind the names (docs/06, D5, D6): who they are, how tired they get, the letters that reach
## the personnel desk, and the casualty ledger. SectorSim owns it as `people`. With the toggle off it
## keeps the ledger and nothing else, and the bunk is only a way to pass the time.

signal letter_arrived(letter: Dictionary)
signal ledger_changed()

const DAY_SEC: float = 86400.0
const MAIL_HOUR: float = 6.0
const LETTERS_PER_DAY: int = 2
const LULL_SEC: float = 360.0 # quiet in the live sector before a letter gets carried forward
const DUE_DAYS: float = 2.0 # a condolence letter not written by then goes out as a printed form
const MAX_LETTERS: int = 60
const TICK_SEC: float = 5.0
# assumption: these set how fast men wear out; a squad is worn after about three days in the line
const LINE_WEAR_PER_SEC: float = 0.45 / (3.0 * 5760.0)
const REST_PER_SEC: float = 0.45 / (0.5 * 5760.0)
const AWAKE_WEAR_PER_SEC: float = 0.8 / 5760.0 # the Commander after a day without sleep
const SLEEP_PER_SEC: float = 0.8 / 1920.0 # eight hours put it right

## Used when an era pack has no "people" block (D20). Invented places, everyday names (D9).
const DEFAULT_PEOPLE: Dictionary = {
	"first_names": ["Arthur", "Walter", "Frank", "Harold", "Stanley", "George", "Leonard", "Ernest", "Albert", "Joseph", "Samuel", "Edwin", "Ralph", "Victor", "Cecil", "Norman"],
	"home_towns": ["Aldermere", "Port Sorrel", "Harrow Bridge", "Kettlewick", "Stannick", "Fell Cross", "Marsham", "Low Easton", "Tarrow", "Saltby", "Crane Hill", "Dunmoor"],
	"trades": ["farm hand", "baker", "bus conductor", "schoolteacher", "coal miner", "clerk", "carpenter", "printer", "fisherman", "mechanic", "postman", "shop assistant"]
}
const KIN: Array = [["wife", "Ellen"], ["mother", "Rose"], ["father", "Thomas"], ["sister", "Joan"], ["younger brother", "Peter"], ["fiancée", "Clara"], ["grandmother", "Edith"], ["aunt", "Mabel"]]

var sim: Node
var rng := RandomNumberGenerator.new()
var letters: Array[Dictionary] = []
var ledger: Array[Dictionary] = []
var _next_id: int = 1
var _mail_day: int = 1
var _lull_day: int = 0
var _quiet_sec: float = 0.0
var _accum: float = 0.0

func _init(owner_sim: Node) -> void:
	sim = owner_sim
	rng.seed = 7

func capture() -> Dictionary:
	return {"rng_state": rng.state, "letters": letters.duplicate(true), "ledger": ledger.duplicate(true), "next_id": _next_id, "mail_day": _mail_day, "lull_day": _lull_day}

func restore(d: Dictionary) -> void:
	rng.state = d.get("rng_state", rng.state)
	letters.assign((d.get("letters", []) as Array).duplicate(true))
	ledger.assign((d.get("ledger", []) as Array).duplicate(true))
	_next_id = int(d.get("next_id", letters.size() + 1))
	_mail_day = int(d.get("mail_day", _today()))
	_lull_day = int(d.get("lull_day", 0))
	_quiet_sec = 0.0

func open(campaign_seed: int) -> void:
	rng.seed = campaign_seed * 17 + 5
	letters.clear()
	ledger.clear()
	_next_id = 1
	_mail_day = 1
	_lull_day = 0
	if GameState.human_layer_enabled:
		_deliver("note", "Your predecessor", {}, "On taking over",
			"The table by the wall is yours now, and the cot, and the draught.\n\nLetters come up with the rations around six. Men write home, families write to you, and when somebody is killed his people will wait for a line in your own hand. Write it. The squad will know whether you did.\n\nPull a squad out of the line every third day or so. Tired men shoot wide and lose heart, and they won't tell you.\n\nGood luck.")

static func _today() -> int:
	return int(GameState.sim_seconds / DAY_SEC) + 1

# ------------------------------------------------------------------ who they are

## Always the same man for the same record, so nothing about him needs saving.
func profile(ent: Dictionary) -> Dictionary:
	var pack: Dictionary = EraLoader.active_era.get("people", {})
	var r := RandomNumberGenerator.new()
	r.seed = (String(ent["id"]) + String(ent.get("person", ""))).hash()
	var firsts: Array = pack.get("first_names", DEFAULT_PEOPLE["first_names"])
	var towns: Array = pack.get("home_towns", DEFAULT_PEOPLE["home_towns"])
	var trades: Array = pack.get("trades", DEFAULT_PEOPLE["trades"])
	var kin: Array = KIN[r.randi() % KIN.size()]
	var started := float(ent.get("joined_sec", 7.0 * 3600.0))
	var before := r.randi_range(30, 260) if started <= 7.0 * 3600.0 else r.randi_range(0, 20)
	return {
		"name": "%s %s" % [firsts[r.randi() % firsts.size()], ent.get("person", "")],
		"age": r.randi_range(19, 34), "home": towns[r.randi() % towns.size()], "trade": trades[r.randi() % trades.size()],
		"kin": kin[0], "kin_name": kin[1], "service_days": before + int((GameState.sim_seconds - started) / DAY_SEC),
		"children": r.randi_range(0, 2) if kin[0] == "wife" else 0
	}

## Every living friendly soldier in the theatre, live sector first.
func roster() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var pools: Array = [sim.entities]
	if sim.theatre != null:
		for rec in sim.theatre.sectors.values():
			pools.append(rec["state"].get("entities", {}))
	for pool in pools:
		for ent in pool.values():
			if ent.get("kind") == "infantry" and ent["faction"] == "friendly" and ent["status"] != "dead" and not String(ent["squad"]).is_empty():
				out.append(ent)
	return out

func find(id: String) -> Dictionary:
	for ent in roster():
		if ent["id"] == id:
			return ent
	return {}

func _lift(ent: Dictionary, amount: float) -> void:
	if not ent.is_empty():
		sim.infantry.shift_morale(ent, amount)

func _lift_squad(squad_id: String, amount: float) -> void:
	for ent in roster():
		if ent["squad"] == squad_id:
			_lift(ent, amount)

static func tiredness_word(ent: Dictionary) -> String:
	var f := float(ent["fatigue"])
	return "rested" if f < 0.25 else ("tired" if f < 0.5 else ("worn out" if f < 0.75 else "exhausted"))

static func mood_word(ent: Dictionary) -> String:
	var m := float(ent["morale"])
	return "in good heart" if m > 0.8 else ("steady" if m > 0.6 else ("low" if m > 0.4 else "close to breaking"))

# ------------------------------------------------------------------ time

func tick(dt: float) -> void:
	_accum += dt
	if _accum < TICK_SEC:
		return
	var step := _accum
	_accum = 0.0
	_chase_due_letters()
	if not GameState.human_layer_enabled:
		return
	_wear(step)
	if _today() > _mail_day and fmod(GameState.sim_seconds, DAY_SEC) >= MAIL_HOUR * 3600.0:
		_mail_day = _today()
		_morning_mail()
	_quiet_sec = _quiet_sec + step if _is_quiet() else 0.0
	if _quiet_sec >= LULL_SEC and _lull_day < _today():
		_lull_day = _today()
		_letter_from_the_line()

func _is_quiet() -> bool:
	for ent in sim.entities.values():
		if ent.get("kind") == "infantry" and ent["status"] == "ok" and (float(ent["suppression"]) > 0.05 or not (ent["visible"] as Array).is_empty()):
			return false
	return true

## Men wear out in the line and recover off it. The floor their tiredness can sink to rises with time.
func _wear(dt: float) -> void:
	for ent in sim.entities.values():
		if ent.get("kind") != "infantry" or ent["status"] != "ok":
			continue
		var change := LINE_WEAR_PER_SEC
		if ent["id"] == "hq_commander":
			change = -SLEEP_PER_SEC if sim.resting and GameState.current_mode == GameState.Mode.BUNK else AWAKE_WEAR_PER_SEC
		elif is_off_line(ent["squad"]):
			change = -REST_PER_SEC
		ent["weary"] = clampf(float(ent["weary"]) + change * dt, 0.0, 0.8)
		if change < 0.0:
			ent["fatigue"] = maxf(float(ent["weary"]), float(ent["fatigue"]) + change * dt * 1.5)
			_lift(ent, 0.00004 * dt if float(ent["morale"]) < 0.75 else 0.0)
		else:
			ent["fatigue"] = maxf(float(ent["fatigue"]), float(ent["weary"]))

## A squad sent to rest, once it has reached the rear and nobody is shooting at it.
func is_off_line(squad_id: String) -> bool:
	var squad: Dictionary = sim.squads.get(squad_id, {})
	if not squad.is_empty() and not Formations.is_line(squad): # they sleep in camp every night
		return true
	return bool(squad.get("off_line", false)) and sim.squad_center(squad_id).distance_to(squad["target"]) < 45.0

# ------------------------------------------------------------------ losses

## Called for every friendly soldier killed, wherever he fell.
func on_death(ent: Dictionary, place: String, by_player: bool) -> void:
	if ent["faction"] != "friendly" or ent["id"] == "hq_commander":
		return
	var p := profile(ent)
	ledger.append({
		"id": ent["id"], "person": ent["person"], "name": p["name"], "role": ent["role"], "squad": ent["squad"], "squad_name": String(ent["display_name"]).get_slice("-", 0),
		"age": p["age"], "home": p["home"], "trade": p["trade"], "kin": p["kin"], "kin_name": p["kin_name"], "service_days": p["service_days"],
		"clock": GameState.get_formatted_clock(), "at": GameState.sim_seconds, "place": place, "cause": String(ent.get("cause", "")),
		"kills": int(ent.get("kills", 0)), "by_player": by_player, "letter": "due" if GameState.human_layer_enabled else ""
	})
	ledger_changed.emit()
	if not GameState.human_layer_enabled:
		return
	# docs/06: the squad feels it, more so when it was the man the Commander had made his own
	_lift_squad(ent["squad"], -0.12 if by_player else -0.03)
	if not by_player and ledger.size() > 40 and rng.randf() < 0.5: # a long war makes more letters than one man can write
		ledger[ledger.size() - 1]["letter"] = "form"
		return
	_deliver("due", "Adjutant", ledger[ledger.size() - 1], "To be written: %s" % p["name"],
		"%s, %s, %d, a %s from %s, %s at %s on %s. He had served %d days.\n\nHis %s, %s, will have the telegram by now. A line from you should follow it." % [
			p["name"], String(ent["role"]).to_lower(), p["age"], p["trade"], p["home"], _cause_words(ent), place, GameState.get_formatted_clock().replace("  ", ", "), p["service_days"], p["kin"], p["kin_name"]])

static func _cause_words(ent: Dictionary) -> String:
	var c := String(ent.get("cause", ""))
	return c if not c.is_empty() else "killed in action"

func ledger_entry(id: String) -> Dictionary:
	for e in ledger:
		if e["id"] == id:
			return e
	return {}

func _chase_due_letters() -> void:
	for l in letters:
		if l["kind"] == "due" and l["state"] != "answered" and GameState.sim_seconds - float(l["at"]) > DUE_DAYS * DAY_SEC:
			l["state"] = "answered"
			l["answer"] = "The adjutant sent the printed form."
			var e := ledger_entry(l["about"])
			if not e.is_empty():
				e["letter"] = "form"
				_lift_squad(e["squad"], -0.02)

# ------------------------------------------------------------------ letters

func _deliver(kind: String, from: String, about: Dictionary, subject: String, body: String) -> void:
	var l := {
		"id": _next_id, "kind": kind, "from": from, "about": about.get("id", ""), "person": about.get("person", ""), "subject": subject, "body": body,
		"clock": GameState.get_formatted_clock(), "at": GameState.sim_seconds, "state": "new", "answer": ""
	}
	_next_id += 1
	letters.push_front(l)
	while letters.size() > MAX_LETTERS:
		letters.pop_back()
	letter_arrived.emit(l)

func unread() -> int:
	return letters.filter(func(l: Dictionary) -> bool: return l["state"] == "new").size()

func _pick(options: Array) -> String:
	return options[rng.randi() % options.size()]

func _morning_mail() -> void:
	_award_medals()
	_answers_from_families()
	var men := roster()
	for _i in range(LETTERS_PER_DAY):
		if men.is_empty():
			return
		var man: Dictionary = men.pop_at(rng.randi() % men.size())
		if rng.randf() < 0.55:
			_letter_from_home(man)
		else:
			_letter_home(man)

func _letter_from_the_line() -> void:
	var men := roster().filter(func(e: Dictionary) -> bool: return sim.entities.has(e["id"]))
	if not men.is_empty():
		_letter_home(men[rng.randi() % men.size()])

## What a man at the front has to write about, taken from what has really happened to him.
func _news_of(man: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	for e in ledger:
		if e["squad"] == man["squad"] and GameState.sim_seconds - float(e["at"]) < 4.0 * DAY_SEC:
			out.append("We lost %s. I had his spoon in my pocket and I don't know who to give it to." % e["person"])
			break
	if int(GameState.forward["rations"]) == 0 and sim.entities.has(man["id"]):
		out.append(_pick(["Nothing hot since the day before yesterday. We share what there is.", "The ration party didn't get through again. You would laugh at what I call breakfast."]))
	if float(man["weary"]) > 0.4:
		out.append(_pick(["I fell asleep standing up and nobody minded.", "We have been in the line so long that quiet wakes me."]))
	var t := SeasonModel.temperature_c(GameState.sim_seconds)
	if SeasonModel.snow(GameState.sim_seconds) > 0.4:
		out.append("The snow is up to the axles. Your scarf goes round twice.")
	elif WeatherModel.rain(GameState.sim_seconds) > 0.4:
		out.append(_pick(["It has rained since we got here. My boots will never be dry again.", "The trench is half water. %s has named the rats." % ["The sergeant", "Our medic", "The new man"][rng.randi() % 3]]))
	elif t > 28.0:
		out.append("The heat sits on us all day. I think about the river at home.")
	else:
		out.append(_pick(["The mornings are clear and you can see a long way.", "There is a blackbird that sings before the guns start."]))
	if int(man.get("saved", 0)) > 0:
		out.append("I got to one of ours in time. He is going to be all right.")
	if float(man["morale"]) < 0.45:
		out.append("I don't know how much longer. Don't show this to anyone.")
	return out

func _letter_home(man: Dictionary) -> void:
	var p := profile(man)
	var lines := _news_of(man)
	var body := "Dear %s,\n\n%s\n\n%s\n\nYour %s" % [
		p["kin_name"], "\n\n".join(lines.slice(0, 3)),
		_pick(["Kiss the little ones for me." if int(p["children"]) > 0 else "Keep the lamp in the window.", "Don't worry about the money. Buy the coal.", "When I'm back I'm never going to walk anywhere again.", "Tell them at work I haven't forgotten how to be a %s." % p["trade"]]),
		String(p["name"]).get_slice(" ", 0)]
	_deliver("home", p["name"], man, "%s writes home" % p["name"], body)

func _letter_from_home(man: Dictionary) -> void:
	var p := profile(man)
	var body := "Sir,\n\nI am the %s of %s, who serves under you. %s\n\n%s\n\nYours,\n%s, %s" % [
		p["kin"], p["name"],
		_pick(["His last letter was short and it wasn't like him.", "We have had nothing from him for two weeks.", "He says he is well, which is what he always says.", "He writes that you walk the line yourself. It helps to know that."]),
		_pick(["Is he eating? He forgets when he is tired.", "The harvest is in, and his place at the table is laid on Sundays.", "The street was hit in the raid but we are all right. Please tell him so before he reads it in the paper.", "His old job as a %s is being kept for him." % p["trade"], "I don't ask for anything. I only wanted someone there to know his name."]),
		p["kin_name"], p["home"]]
	_deliver("kin", "%s, %s" % [p["kin_name"], p["home"]], man, "About %s" % p["name"], body)

func _answers_from_families() -> void:
	for e in ledger:
		if e["letter"] == "sent" and GameState.sim_seconds - float(e["at"]) > 3.0 * DAY_SEC and rng.randf() < 0.5:
			e["letter"] = "acknowledged"
			_deliver("thanks", "%s, %s" % [e["kin_name"], e["home"]], e, "From the family of %s" % e["name"],
				_pick(["Your letter came on the Tuesday. I have read it to his friends. Thank you for not saying it was quick if it was not.", "You wrote that the others spoke of him. That is what we have kept.", "We put your letter with his. I hope someone is looking after you as well."]) + "\n\n%s" % e["kin_name"])

## The replies a letter can get: [text, effect]. At most four, so they fit the number keys.
func replies(l: Dictionary) -> Array:
	if l["state"] in ["answered", "archived"]:
		return []
	match String(l["kind"]):
		"kin":
			return [["He is well and the others look up to him.", "kind"], ["He is tired. I'll see that he gets some rest.", "honest"], ["Thank you for writing. He has your letter.", "short"]]
		"home":
			return [["Send it on with a line of your own.", "kind"], ["Send it on as it is.", "short"], ["Hold it back.", "held"]]
		"due":
			return [["Write about the man: what he was like, who his friends were.", "kind"], ["Write plainly how it happened.", "honest"], ["Write two lines and sign.", "short"]]
	return []

func reply(letter_id: int, choice: int) -> String:
	for l in letters:
		if int(l["id"]) != letter_id:
			continue
		var options := replies(l)
		if choice < 0 or choice >= options.size():
			return ""
		var tone: String = options[choice][1]
		l["state"] = "answered"
		l["answer"] = options[choice][0]
		var man := find(l["about"])
		match String(l["kind"]):
			"due":
				var e := ledger_entry(l["about"])
				if not e.is_empty():
					e["letter"] = "sent"
					_lift_squad(e["squad"], {"kind": 0.05, "honest": 0.04}.get(tone, 0.01))
				return "The letter goes out with the next lorry."
			"home":
				_lift(man, {"kind": 0.09, "short": 0.04}.get(tone, -0.08))
				return "He won't be told why." if tone == "held" else "Sealed and sent."
		_lift(man, {"kind": 0.07, "honest": 0.09}.get(tone, 0.03))
		return "Sent. He hears about it by evening."
	return ""

func mark_read(l: Dictionary) -> void:
	if l["state"] == "new":
		l["state"] = "read"

func archive(l: Dictionary) -> void:
	if l["kind"] != "due" or l["state"] == "answered":
		l["state"] = "archived"

# ------------------------------------------------------------------ commendations

func _award_medals() -> void:
	for man in roster():
		var medals: Array = man.get("medals", [])
		if int(man.get("saved", 0)) >= 2 and not medals.has("Life-saving medal"):
			_give(man, "Life-saving medal", "for going out to the wounded under fire")
		elif int(man.get("kills", 0)) >= 5 and not medals.has("Mention in dispatches"):
			_give(man, "Mention in dispatches", "for steadiness in the line")

func _give(man: Dictionary, medal: String, why: String) -> void:
	if not man.has("medals"):
		man["medals"] = []
	man["medals"].append(medal)
	_lift(man, 0.10)
	_deliver("medal", "Army staff", man, "%s: %s" % [medal, profile(man)["name"]], "%s, %s, is awarded the %s %s." % [profile(man)["name"], String(man["display_name"]), medal.to_lower(), why])
