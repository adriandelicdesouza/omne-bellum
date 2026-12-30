class_name DevCommands
extends RefCounted
## What can be typed into the dev console. Commands change the same records the game itself keeps, through
## its own functions wherever there is one, so what is tested afterwards is the real game (D10).
##
## A command is a row in `table`: how it is written, what it does, where it works, the function, and the
## words Tab offers for it. The function gets the words after the command and returns what to print.

const ANYWHERE: String = "anywhere"
const COUNTRY: String = "country"
const FIGHT: String = "fight"
const SKIP_STEP_SEC: float = 1.0 ## The pace the war is stepped at in normal play too.
const SKIP_MOST_H: float = 24.0 * 60.0
const CRATES_FOR_ALL: int = 30
const MATERIALS_FOR_ALL: int = 2000
const MEN_EACH: int = 20 ## Soldiers a made-up battle puts on each side when no number is given.
const WORK_ENOUGH: float = 1.0e9
const AIM_M: float = 25.0 ## Where men appear when the player looks at nothing.

var tree: SceneTree
var scene: Node = null ## Tests put the screen here. In the game it is the current scene.
var table: Dictionary = {}

# What stays on until it is switched off, from one fight or country to the next
var god: bool = false
var endless_ammo: bool = false
var endless_stamina: bool = false
var frozen: bool = false
var staff: bool = false
var reveal: bool = false
var fps: bool = false

var skip_left: float = 0.0 ## Seconds of war still to be stepped through.
var _skip_total: float = 0.0
var _to_battle: bool = false ## Stop as soon as a battle of ours begins that was not there before.
var _known_battles: Array = []
var _hands_off: CountryCommander = null ## Plays the player's side while `staff` is on.
var _made: int = 0
var _spared: Rifleman = null
var _look_left: float = 0.0


func _init(p_tree: SceneTree) -> void:
	tree = p_tree
	_add("help", "help [command]", "Lists the commands, or explains one.", ANYWHERE, _help, func() -> Array: return table.keys())
	_add("fps", "fps [on|off]", "Shows frame rate, draw calls and memory in the corner.", ANYWHERE, func(a: Array) -> String: return _toggle("fps", a), _on_off)
	_add("fight", "fight [attack|hold] [west|east] [kit] [terrain] [seed]", "Starts a fight as a soldier straight away.", ANYWHERE, _fight, func() -> Array: return ["attack", "hold", "west", "east"] + _kits() + _terrains())
	_add("campaign", "campaign [size 1-12] [seed]", "Starts a new campaign straight away.", ANYWHERE, _campaign)
	_add("load", "load [save]", "Opens a save, or lists them.", ANYWHERE, _load, func() -> Array: return _wd().list_saves().map(func(s: Dictionary) -> String: return s["slot"]))
	_add("menu", "menu", "Goes to the main menu.", ANYWHERE, func(_a: Array) -> String: return _go(FightScreen.MENU))
	_add("quit", "quit", "Closes the game.", ANYWHERE, _quit)
	_add("speed", "speed <number>", "In the country: 0 to 8 times. In a fight: 0.1 to 4, for slow motion.", ANYWHERE, _speed)
	_add("win", "win", "Wins the war, or the fight you are in.", ANYWHERE, func(_a: Array) -> String: return _decide(true))
	_add("lose", "lose", "Loses the war, or the fight you are in.", ANYWHERE, func(_a: Array) -> String: return _decide(false))

	_add("status", "status", "The day, both sides' bases, men, trucks and morale, and the battles.", COUNTRY, _status)
	_add("skip", "skip <hours>, skip <days>d or skip battle", "Runs the war ahead with the enemy playing on, or until your next battle begins. Esc stops it.", COUNTRY, _skip, func() -> Array: return ["battle"])
	_add("give", "give <what> [amount] [town]", "Puts goods, crates or vehicles in a town. \"give all\" fills it with everything.", COUNTRY, _give, func() -> Array: return ["all"] + _goods() + _towns())
	_add("men", "men <number> [town]", "Adds soldiers, with food and ammunition for a day.", COUNTRY, _men, _towns)
	_add("finish", "finish [town|all]", "Completes everything being built there, for nothing.", COUNTRY, _finish, func() -> Array: return ["all"] + _towns())
	_add("tech", "tech <step|all>", "Learns a technology and what it needs.", COUNTRY, _tech, func() -> Array: return ["all"] + TechTree.STEPS.keys())
	_add("take", "take <town>", "Gives you a town with a finished base.", COUNTRY, func(a: Array) -> String: return _take(a, _me()), _towns)
	_add("cede", "cede <town>", "Gives the enemy a town with a finished base.", COUNTRY, func(a: Array) -> String: return _take(a, _them()), _towns)
	_add("battle", "battle [men] [town]", "Starts a battle with that many men on each side. Your own town is attacked, any other you attack.", COUNTRY, _battle, _towns)
	_add("join", "join", "Goes into a battle of yours as a soldier.", COUNTRY, _join)
	_add("reveal", "reveal [on|off]", "Shows you every enemy base and its men.", COUNTRY, func(a: Array) -> String: return _toggle("reveal", a), _on_off)
	_add("staff", "staff [on|off]", "Lets the computer play your side as well.", COUNTRY, func(a: Array) -> String: return _toggle("staff", a), _on_off)
	_add("save", "save <name>", "Saves the campaign under a name.", COUNTRY, _save)

	_add("god", "god [on|off]", "Nothing can hurt you.", FIGHT, func(a: Array) -> String: return _toggle("god", a), _on_off)
	_add("ammo", "ammo [on|off]", "Fills your magazines, grenades and dressings. \"on\" keeps them full.", FIGHT, _ammo, _on_off)
	_add("stamina", "stamina [on|off]", "You never tire.", FIGHT, func(a: Array) -> String: return _toggle("endless_stamina", a), _on_off)
	_add("heal", "heal", "Makes you well again, even from the dead.", FIGHT, _heal)
	_add("kit", "kit <kit>", "Gives you another kit.", FIGHT, _kit, _kits)
	_add("wound", "wound <head|torso|arm|leg> [strength]", "Wounds you, to try the dressings. 1 is a rifle bullet close by.", FIGHT, _wound, func() -> Array: return Rifleman.BLEED.keys())
	_add("spawn", "spawn [number] [us|them] [here]", "Brings up more men. \"here\" puts them where you look.", FIGHT, _spawn, func() -> Array: return ["us", "them", "here"])
	_add("kill", "kill <them|us>", "Everybody on that side who is on the ground falls, except you.", FIGHT, _kill, func() -> Array: return ["them", "us"])
	_add("freeze", "freeze [on|off]", "Everybody but you stands still.", FIGHT, func(a: Array) -> String: return _toggle("frozen", a), _on_off)
	_add("go", "go [village|back]", "Moves you to where you look, to the village, or back to where the attack starts.", FIGHT, _go_to, func() -> Array: return ["village", "back"])
	_add("again", "again", "Starts this fight over, on the same ground.", FIGHT, _again)


func _add(name: String, use: String, does: String, where: String, call_it: Callable, words: Callable = func() -> Array: return []) -> void:
	table[name] = {"use": use, "does": does, "where": where, "call": call_it, "words": words}


# ------------------------------------------------------------------ running them

func run(line: String) -> String:
	var words: Array = Array(line.strip_edges().to_lower().split(" ", false))
	if words.is_empty():
		return ""
	var name: String = words.pop_front()
	if not table.has(name):
		var near: Array = _starting(table.keys(), name)
		if near.size() != 1:
			return "There is no command \"%s\". Type help for the list." % name if near.is_empty() else "Which one: %s?" % ", ".join(near)
		name = near[0]
	var why: String = _not_here(name)
	return why if not why.is_empty() else String((table[name]["call"] as Callable).call(words))


func _not_here(name: String) -> String:
	match table[name]["where"]:
		COUNTRY when _world() == null: return "\"%s\" works in a campaign. Type campaign to start one." % name
		FIGHT when _screen() == null: return "\"%s\" works in a fight. Type fight to start one." % name
	return ""


## What Tab can make of a line that is being typed: whole lines.
func complete(line: String) -> Array[String]:
	var out: Array[String] = []
	var at: int = line.find(" ")
	if at < 0:
		out.assign(_starting(table.keys().filter(func(n: String) -> bool: return _not_here(n).is_empty()), line.to_lower()))
		return out
	var name: String = line.left(at).to_lower()
	if not table.has(name) or not _not_here(name).is_empty():
		return out
	# Names of towns have spaces in them, so the longest ending that fits something counts
	var words: Array = table[name]["words"].call()
	var from: int = at + 1
	while from > 0:
		var last: String = line.substr(from)
		var fits: Array = _starting(words, last)
		if not fits.is_empty():
			for f in fits:
				out.append(line.left(from) + f)
			return out
		from = line.find(" ", from) + 1
	return out


static func _starting(words: Array, with: String) -> Array:
	return words.filter(func(w: String) -> bool: return w.to_lower().begins_with(with.to_lower()))


# ------------------------------------------------------------------ what lasts

## Once for every picture while the game runs.
func every_frame(delta: float) -> void:
	var s: FightScreen = _screen()
	if s == null:
		Engine.time_scale = 1.0 # slow motion belongs to a fight
	var man: Rifleman = s.driver.man if s != null and s.driver != null else null
	if _spared != null and (_spared != man or not god):
		_spared.unhurt = false
		_spared = null
	if s != null:
		s.frozen = frozen
	if man != null:
		if god:
			man.unhurt = true
			_spared = man
		if endless_ammo:
			_fill(man)
		if endless_stamina:
			man.stamina = 1.0
	var w: WarWorld = _world()
	if w == null:
		return
	if staff and GameState.time_speed > 0.0 and skip_left <= 0.0:
		_play_our_side(delta * GameState.time_speed)
	_look_left -= delta
	if reveal and _look_left <= 0.0:
		_look_left = 2.0
		_see_all()


## Steps the war ahead for `budget_sec` of real time. Returns what to say when it is done or was cut short.
func skip_on(budget_sec: float) -> String:
	var w: WarWorld = _world()
	if skip_left <= 0.0:
		return ""
	if w == null:
		skip_left = 0.0
		return ""
	var until: int = Time.get_ticks_usec() + int(budget_sec * 1.0e6)
	while skip_left > 0.0 and Time.get_ticks_usec() < until:
		var dt: float = minf(SKIP_STEP_SEC, skip_left)
		w.enemy.step(dt, _war())
		if staff:
			_play_our_side(dt)
		_wd().step_simulation(dt)
		skip_left -= dt
		if _wd()._campaign_ended_emitted:
			skip_left = 0.0
			return "The war ended on day %d." % _wd().campaign_day()
		var new_one: Variant = _new_battle() if _to_battle else null
		if new_one != null:
			skip_left = 0.0
			_look_at(new_one)
			return "It is now %s, and there is fighting at %s. Type join to be there." % [_wd().get_formatted_clock(), _called(new_one)]
	if skip_left > 0.0:
		return ""
	return "It is now %s." % _wd().get_formatted_clock()


func _new_battle() -> Variant:
	for key in _war().battles:
		var b: Dictionary = _war().battles[key]
		if not _known_battles.has(key) and (b["faction"] == _me() or _war().town(b["to"]).get("faction", "") == _me()):
			return b["to"]
	return null


func _look_at(at: Vector2i) -> void:
	_world()._focus = _world().view.centre_of(at)


func skip_done() -> float:
	return 1.0 - skip_left / maxf(1.0, _skip_total)


func stop_skip() -> String:
	skip_left = 0.0
	return "Stopped. It is now %s." % _wd().get_formatted_clock()


func _play_our_side(dt: float) -> void:
	if _hands_off == null or _hands_off.faction != _me():
		_hands_off = CountryCommander.new(_me())
	_hands_off.step(dt, _war())


func _see_all() -> void:
	for coord in _war().towns_of(_them(), true):
		_war().world.report_intel(_me(), coord, _them(), float(_war().men_in(coord, _them())), 0.0, "dev console")


## The switches that are on, for the corner of the screen.
func on_now() -> Array[String]:
	var out: Array[String] = []
	for pair in [["god", god, FIGHT], ["ammo", endless_ammo, FIGHT], ["stamina", endless_stamina, FIGHT], ["freeze", frozen, FIGHT], ["staff", staff, COUNTRY], ["reveal", reveal, COUNTRY]]:
		if pair[1] and (_screen() != null if pair[2] == FIGHT else _world() != null):
			out.append(pair[0])
	if not is_equal_approx(Engine.time_scale, 1.0):
		out.append("speed %.1f" % Engine.time_scale)
	return out


func _toggle(what: String, a: Array) -> String:
	if not a.is_empty() and not a[0] in ["on", "off"]:
		return "Say on or off."
	set(what, not get(what) if a.is_empty() else a[0] == "on")
	var words: Array = {
		"god": ["Nothing can hurt you now.", "You can be hurt again."], "endless_ammo": ["Your magazines stay full.", "Magazines run empty again."],
		"endless_stamina": ["You never tire now.", "You tire again."], "frozen": ["Everybody stands still.", "Everybody moves again."],
		"staff": ["The computer plays your side now.", "Your side is yours again."], "reveal": ["You see every enemy base.", "New reports come from your own scouts again. What you have seen stays on the map."],
		"fps": ["Figures are on.", "Figures are off."],
	}[what]
	if what == "god" and god:
		_heal([])
	if what == "frozen" and frozen:
		for m in _screen().fight.men:
			if not m.player:
				m.go = Vector2.ZERO
				m.trigger = false
	if what == "reveal" and reveal:
		_see_all()
	every_frame(0.0)
	return words[0 if get(what) else 1]


# ------------------------------------------------------------------ anywhere

func _help(a: Array) -> String:
	if not a.is_empty() and table.has(a[0]):
		return "%s\n%s" % [table[a[0]]["use"], table[a[0]]["does"]]
	var out: Array[String] = []
	for where in [ANYWHERE, COUNTRY, FIGHT]:
		if where == COUNTRY and _world() == null or where == FIGHT and _screen() == null:
			out.append("In a %s there are also: %s" % ["campaign" if where == COUNTRY else "fight", ", ".join(table.keys().filter(func(n: String) -> bool: return table[n]["where"] == where))])
			continue
		for name in table:
			if table[name]["where"] == where:
				out.append("%s   %s" % [table[name]["use"], table[name]["does"]])
	out.append("Tab completes a word, the up arrow brings back earlier lines. A command that needs a town uses the one whose window is open, or else your home town.")
	return "\n".join(out)


func _fight(a: Array) -> String:
	var wish: Dictionary = {"attacking": true, "side": "west", "kit": "rifleman"}
	for w in a:
		if w in ["attack", "hold"]:
			wish["attacking"] = w == "attack"
		elif w in ["west", "east"]:
			wish["side"] = w
		elif _kits().has(w):
			wish["kit"] = w
		elif _terrains().has(w):
			wish["terrain"] = w
		elif w.is_valid_int():
			wish["seed"] = int(w)
		else:
			return "I don't know \"%s\". %s" % [w, table["fight"]["use"]]
	_leave_country()
	var setup: Dictionary = FightScreen.invent(wish)
	if wish.has("terrain"):
		setup["terrain"] = wish["terrain"]
	return _open_fight(setup)


func _campaign(a: Array) -> String:
	for w in a:
		if not w.is_valid_int():
			return "Say it with numbers: %s" % table["campaign"]["use"]
	_leave_country()
	var size: int = clampi(int(a[0]), 1, 12) if a.size() > 0 else 4
	var seed_value: int = int(a[1]) if a.size() > 1 else randi() & 0xffffff
	_wd().start_new_campaign({"seed": seed_value, "radius": size, "campaign_name": "Test %d" % seed_value})
	_go(FightScreen.COUNTRY)
	return "A new campaign of size %d on seed %d." % [size, seed_value]


func _load(a: Array) -> String:
	if a.is_empty():
		var saves: Array = _wd().list_saves()
		return "There are no saves." if saves.is_empty() else "\n".join(saves.map(func(s: Dictionary) -> String: return "%s   day %s" % [s["slot"], s["day"]]))
	var slot: String = " ".join(a)
	for s in _wd().list_saves():
		if String(s["slot"]).to_lower() == slot:
			if not _wd().load_campaign(s["slot"]) or _wd().country == null:
				_wd().campaign_active = false
				_go(FightScreen.MENU)
				return "That save could not be opened."
			_go(FightScreen.COUNTRY)
			return "Opened %s." % s["slot"]
	return "There is no save called \"%s\"." % slot


func _quit(_a: Array) -> String:
	_leave_country()
	tree.quit()
	return "Goodbye."


func _speed(a: Array) -> String:
	if a.is_empty() or not a[0].is_valid_float():
		return "Say how fast: %s" % table["speed"]["use"]
	var x: float = float(a[0])
	if _screen() != null:
		Engine.time_scale = clampf(x, 0.1, 4.0) # the fight's own clock stays at 1 (D4); this slows the whole game down
		return "The fight runs at %.1f times its speed." % Engine.time_scale
	if _world() == null:
		return "There is nothing running here."
	_world()._set_speed(clampf(x, 0.0, 8.0))
	return "The war runs at %.1f times its speed. Use skip to go faster." % GameState.time_speed


func _decide(won: bool) -> String:
	var s: FightScreen = _screen()
	if s != null:
		if not s.fight.result.is_empty():
			return "This fight is over already."
		s.fight.finish(s.side if won else s.fight.enemy_of(s.side))
		return "The fight is %s. Close the console to see the result." % ("won" if won else "lost")
	if _world() == null:
		return "There is nothing to win or lose here."
	if _wd()._campaign_ended_emitted:
		return "This war is over already."
	var winner: String = _me() if won else _them()
	_fall(_war().home_of(_war().enemy_of(winner)), winner)
	_wd().step_simulation(SKIP_STEP_SEC)
	return "The war is %s. Close the console to see the result." % ("won" if won else "lost")


# ------------------------------------------------------------------ the country

func _status(_a: Array) -> String:
	var war: CountryWar = _war()
	var out: Array[String] = ["%s, seed %d" % [_wd().get_formatted_clock(), war.world.world_seed]]
	for f in [_me(), _them()]:
		out.append("%s: %d bases, %d men, %d trucks (%d free), morale %d%%, %d technologies" % ["You" if f == _me() else "Enemy", war.towns_of(f).size(), war.deployment.living_count(f), war.trucks_total(f), war.trucks_free(f), roundi(float(war.world.morale.get(f, 1.0)) * 100.0), war.tech[f].known.size()])
	for b in war.battles.values():
		out.append("%s attacks %s from %s: %d men against %d" % ["You" if b["faction"] == _me() else "The enemy", _called(b["to"]), _called(b["from"]), war.men_in(b["from"], b["faction"]), war.men_in(b["to"], war.town(b["to"])["faction"])])
	return "\n".join(out)


func _skip(a: Array) -> String:
	_to_battle = a == ["battle"]
	if _to_battle:
		if _wd()._campaign_ended_emitted:
			return "This war is over."
		_known_battles = _war().battles.keys()
		_skip_total = SKIP_MOST_H * _wd().REAL_SEC_PER_GAME_HOUR
		skip_left = _skip_total
		return "Skipping to your next battle. Esc stops it."
	var words: String = "".join(a).replace("days", "d").replace("day", "d").trim_suffix("hours").trim_suffix("hour").trim_suffix("h")
	var hours: float = words.trim_suffix("d").to_float() * (24.0 if words.ends_with("d") else 1.0)
	if not words.trim_suffix("d").is_valid_float() or hours <= 0.0:
		return "Say how long: %s" % table["skip"]["use"]
	if _wd()._campaign_ended_emitted:
		return "This war is over."
	_skip_total = minf(hours, SKIP_MOST_H) * _wd().REAL_SEC_PER_GAME_HOUR
	skip_left = _skip_total
	return "Skipping %s hours. Esc stops it." % String.num(minf(hours, SKIP_MOST_H), 1)


func _give(a: Array) -> String:
	var amount: int = -1
	for w in a.duplicate():
		if w.is_valid_int():
			amount = int(w)
			a.erase(w)
	if a.is_empty() or amount == 0 or amount < -1:
		return "Say what: %s" % table["give"]["use"]
	var what: String = a.pop_front()
	var at: Variant = _town_in(a)
	if at is String:
		return at
	var war: CountryWar = _war()
	if war.town(at).is_empty() or war.town(at)["site"]:
		return "There is no finished base at %s." % _called(at)
	var sp: Stockpile = war.stock(at)
	var owner: String = war.town(at)["faction"]
	if what == "all":
		for mat in ItemCatalog.MATERIAL_IDS:
			sp.add_material(mat, MATERIALS_FOR_ALL if amount < 0 else amount)
		for item in CountryWar.FACTORY_ITEMS:
			sp.add_crates(item, CRATES_FOR_ALL if amount < 0 else amount)
		war.country_changed.emit()
		return "%s has everything now." % _called(at)
	var good: Variant = _good(what)
	if good is Array:
		return "I don't know \"%s\". There are: %s" % [what, ", ".join(_goods())] if good.is_empty() else "Which one: %s?" % ", ".join(good)
	var got: int = 0
	var unit: String = ""
	if ItemCatalog.has_vehicle(good):
		for i in range(mini(1 if amount < 0 else amount, 100)):
			got += 1 if not war.vehicles.spawn_vehicle(good, owner, at, Vector3(24.0, 0.0, 24.0)).is_empty() else 0
	elif ItemCatalog.has_raw(good):
		got = sp.add_raw(good, 500 if amount < 0 else amount)
	elif ItemCatalog.has_material(good):
		got = sp.add_material(good, 500 if amount < 0 else amount)
	else:
		got = sp.add_crates(good, 10 if amount < 0 else amount)
		unit = "crates of "
	war.country_changed.emit()
	return "%s got %d %s%s." % [_called(at), got, unit, _title(good).to_lower()]


func _men(a: Array) -> String:
	if a.is_empty() or not a[0].is_valid_int() or int(a[0]) <= 0:
		return "Say how many: %s" % table["men"]["use"]
	var n: int = mini(int(a.pop_front()), 1000)
	var at: Variant = _town_in(a)
	if at is String:
		return at
	if _war().town(at).is_empty() or _war().town(at)["site"]:
		return "There is no finished base at %s." % _called(at)
	_raise(at, n)
	_war().country_changed.emit()
	return "%d men joined at %s." % [n, _called(at)]


## Soldiers with kits of their own, so nothing is taken from the town, and a day's food and ammunition for it.
func _raise(at: Vector2i, n: int) -> void:
	var war: CountryWar = _war()
	var f: String = war.town(at)["faction"]
	var kits_for := Stockpile.new("dev", 1 << 20)
	for item in ["soldier_supplies", "bolt_rifle", "ammo_rifle", "bandage"]:
		kits_for.add_crates(item, n)
	var left: int = n
	while left > 0:
		var kits: Array[String] = []
		for i in range(mini(left, CountryWar.RECRUIT_BATCH)):
			kits.append("rifleman")
		left -= kits.size()
		war.deployment.deploy_squad(f, at, Vector3(0.0, 0.0, 30.0), kits_for, "%s, %d" % [_called(at), war.deployment.squads.size() + 1], "infantry", kits)
	war.world.manpower[f] = float(war.world.manpower[f]) + float(n)
	war.stock(at).add_crates("rations", ceili(float(n) * war.meals_a_day(f) / ItemCatalog.crate_size("rations")))
	war.stock(at).add_crates("ammo_rifle", ceili(float(n) * CountryWar.AMMO_A_MAN * 2.0 / ItemCatalog.crate_size("ammo_rifle")))
	war._men_dirty = true


func _finish(a: Array) -> String:
	var war: CountryWar = _war()
	var where: Array[Vector2i] = []
	if a == ["all"]:
		where = war.towns_of(_me(), true)
	else:
		var at: Variant = _town_in(a)
		if at is String:
			return at
		if war.town(at).is_empty():
			return "Nobody is building at %s." % _called(at)
		where.append(at)
	var n: int = 0
	for at in where:
		n += _complete(at)
	return "Nothing was being built." if n == 0 else "%d finished." % n


func _complete(at: Vector2i) -> int:
	var war: CountryWar = _war()
	var due: Array = war._structures(at, war.town(at)["faction"]).filter(func(s: Dictionary) -> bool: return s["state"] in ["blueprint", "upgrading"])
	due.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x["def_id"] == "fob" and y["def_id"] != "fob") # the base stands first
	var plenty: Dictionary = {}
	for mat in ItemCatalog.MATERIAL_IDS:
		plenty[mat] = 1 << 30
	var n: int = 0
	for s in due:
		if war.builder.work_structure(s["id"], WORK_ENOUGH, plenty)["completed"]:
			war._on_built(at, s)
			s["dry_sec"] = 0.0
			n += 1
	war._indexed = -1
	return n


func _tech(a: Array) -> String:
	var mine: TechTree = _war().tech[_me()]
	if a == ["all"]:
		mine.learn_all()
		_war().country_changed.emit()
		return "You know everything now."
	var said: String = " ".join(a)
	var fits: Array = TechTree.STEPS.keys().filter(func(k: String) -> bool: return k == said)
	if fits.is_empty() and not said.is_empty():
		fits = TechTree.STEPS.keys().filter(func(k: String) -> bool: return k.contains(said) or String(TechTree.STEPS[k]["name"]).to_lower().contains(said))
	if fits.size() != 1:
		return "Which one: %s?" % ", ".join(TechTree.STEPS.keys() if fits.is_empty() else fits)
	var learned: Array[String] = []
	_learn(mine, fits[0], learned)
	_war().country_changed.emit()
	return "You knew that already." if learned.is_empty() else "You learned %s." % ", ".join(learned)


func _learn(mine: TechTree, step: String, learned: Array[String]) -> void:
	if mine.has(step):
		return
	for before in TechTree.STEPS[step]["needs"]:
		_learn(mine, before, learned)
	mine.learn(step)
	learned.append(String(TechTree.STEPS[step]["name"]).to_lower())


func _take(a: Array, f: String) -> String:
	if a.is_empty():
		return "Say which town."
	var at: Variant = _town_in(a)
	if at is String:
		return at
	var war: CountryWar = _war()
	if war.world.get_region(at)["is_water"]:
		return "That is open water."
	if at == war.home_of(war.enemy_of(f)):
		return "That would end the war. Type %s for that." % ("win" if f == _me() else "lose")
	if war.town(at).get("faction", "") == f and not war.town(at)["site"]:
		return "%s is %s already." % [_called(at), "yours" if f == _me() else "theirs"]
	_own(at, f)
	return "%s is %s." % [_called(at), "yours" if f == _me() else "theirs"]


func _own(at: Vector2i, f: String) -> void:
	var war: CountryWar = _war()
	if war.town(at).is_empty():
		war._new_town(at, f)
		war._place("fob", f, at, Vector3.ZERO, 0.0)
	elif war.town(at)["faction"] != f:
		_fall(at, f)
	_complete(at)
	war._refresh_intel(true)
	war.country_changed.emit()


## The town falls as it would after a battle, only that nobody marches in from anywhere.
func _fall(at: Vector2i, to_whom: String) -> void:
	var war: CountryWar = _war()
	FightHandover._flee(war, at, war.town(at)["faction"])
	war._capture(at, [{"from": at, "to": at, "faction": to_whom}])
	for key in war.battles.keys():
		if war.battles[key]["to"] == at or war.battles[key]["from"] == at:
			war.battles.erase(key)


func _battle(a: Array) -> String:
	var war: CountryWar = _war()
	var n: int = MEN_EACH
	for w in a.duplicate():
		if w.is_valid_int():
			n = clampi(int(w), 1, 500)
			a.erase(w)
	var to: Variant = _enemy_next_door() if a.is_empty() else _town_in(a)
	if to is String:
		return to
	if war.world.get_region(to)["is_water"]:
		return "That is open water."
	var attacker: String = _them() if war.town(to).get("faction", "") == _me() else _me()
	var from: Variant = null
	for c in HexMath.neighbors(to):
		if war.town(c).get("faction", "") == attacker and not war.town(c)["site"]:
			from = c
			break
	if from == null: # nobody is near enough, so the attacker gets a base next to it
		for c in HexMath.neighbors(to):
			if war.world.has_hex(c) and not war.world.get_region(c)["is_water"] and war.town(c).is_empty():
				from = c
				break
	if from == null:
		return "There is no ground next to %s to attack from." % _called(to)
	_own(from, attacker)
	_own(to, war.enemy_of(attacker))
	for at in [from, to]:
		var short: int = n - war.men_in(at, war.town(at)["faction"])
		if short > 0:
			_raise(at, short)
	var res: Dictionary = war.attack(attacker, from, to)
	if not res["ok"]:
		return res["reason"]
	war._refresh_intel(true)
	_look_at(to)
	return "%s attacks %s from %s. Type join to be there." % ["Your army" if attacker == _me() else "The enemy", _called(to), _called(from)]


## An enemy base that touches one of ours, or free ground beside our home to put one on.
func _enemy_next_door() -> Variant:
	var war: CountryWar = _war()
	for own in war.towns_of(_me()):
		for c in HexMath.neighbors(own):
			if war.town(c).get("faction", "") == _them():
				return c
	for own in [war.home_of(_me())] + war.towns_of(_me()):
		for c in HexMath.neighbors(own):
			if war.world.has_hex(c) and not war.world.get_region(c)["is_water"] and war.town(c).is_empty():
				return c
	return "There is no room for a battle. Name a town."


func _join(_a: Array) -> String:
	var war: CountryWar = _war()
	for b in war.battles.values():
		var setup: Dictionary = FightHandover.setup_for(war, b["to"], _me())
		if not setup.is_empty():
			_open_fight(setup)
			return "You are at %s." % _called(b["to"])
	return "There is no battle to join. Type battle to start one."


func _save(a: Array) -> String:
	if a.is_empty():
		return "Say a name."
	return "Saved." if _wd().save_campaign(" ".join(a)) else "It could not be saved."


# ------------------------------------------------------------------ the fight

func _ammo(a: Array) -> String:
	if not a.is_empty():
		return _toggle("endless_ammo", a)
	_fill(_screen().driver.man)
	return "Everything is full."


func _fill(m: Rifleman) -> void:
	for g in m.guns:
		var a: Dictionary = SmallArms.arm(g["id"])
		g["mag"] = int(a["magazine"])
		g["chamber"] = true
		var pouches: Array = g["pouches"]
		while pouches.size() < int(a["pouches"]):
			pouches.append(int(a["magazine"]))
		pouches.fill(int(a["magazine"]))
	for what in m.stores:
		m.stores[what] = maxi(int(m.stores[what]), maxi(1, int(SmallArms.kit(m.kit)[what])))


func _heal(_a: Array) -> String:
	var s: FightScreen = _screen()
	var m: Rifleman = s.driver.man
	m.dead = false
	m.out = false
	m.blood = 1.0
	m.wounds.clear()
	m.pain = 0.0
	m.shock = 0.0
	m.suppression = 0.0
	m.stamina = 1.0
	s._gone = 0.0
	return "You are well."


func _kit(a: Array) -> String:
	if a.is_empty() or not _kits().has(a[0]):
		return "There are: %s" % ", ".join(_kits())
	var m: Rifleman = _screen().driver.man
	var fresh := Rifleman.new(m.id, m.side, a[0], m.pos)
	m.kit = fresh.kit
	m.guns = fresh.guns
	m.stores = fresh.stores
	m.hand = 0
	m.stop_action()
	_fill(m)
	return "You are a %s now." % String(a[0]).replace("_", " ")


func _wound(a: Array) -> String:
	if a.is_empty() or not Rifleman.BLEED.has(a[0]):
		return "Say where: %s" % table["wound"]["use"]
	if god:
		return "Nothing can hurt you. Type god off first."
	var m: Rifleman = _screen().driver.man
	m.hurt(a[0], clampf(float(a[1]), 0.05, 3.0) if a.size() > 1 and a[1].is_valid_float() else 0.5, -1)
	return "That killed you." if m.dead else "You are hit in the %s." % a[0]


func _spawn(a: Array) -> String:
	var s: FightScreen = _screen()
	var n: int = 1
	var side: String = s.fight.enemy_of(s.side)
	var here: bool = false
	for w in a:
		if w.is_valid_int():
			n = clampi(int(w), 1, 60)
		elif w in ["us", "them"]:
			side = s.side if w == "us" else s.fight.enemy_of(s.side)
		elif w == "here":
			here = true
		else:
			return "I don't know \"%s\". %s" % [w, table["spawn"]["use"]]
	if not s.fight.result.is_empty():
		return "This fight is over."
	var middle: Vector3 = _aimed_at()
	for i in range(n):
		_made += 1
		(s.fight.waiting[side] as Array).push_front("dev_%d" % _made)
		s.fight.started[side] = int(s.fight.started[side]) + 1
		var m: Rifleman = s.fight._bring(side, false)
		if here:
			m.pos = _room_near(middle, i)
			m.yaw = s.driver.man.yaw + (0.0 if side == s.side else PI)
	return "%d more of %s." % [n, "ours" if side == s.side else "theirs"]


## Free ground near a point, further out for each man already put there.
func _room_near(at: Vector3, i: int) -> Vector3:
	var ground: FightGround = _screen().fight.ground
	for k in range(24):
		var r: float = 1.6 * sqrt(float(i + k))
		var angle: float = 2.4 * float(i + k) # the golden angle spreads them evenly
		var p: Vector3 = ground.on(Vector2(at.x + cos(angle) * r, at.z + sin(angle) * r))
		if ground.fits(p, 1.8):
			return p
	return at


func _aimed_at() -> Vector3:
	var s: FightScreen = _screen()
	var man: Rifleman = s.driver.man
	var line: Vector3 = Basis.from_euler(Vector3(man.pitch, man.yaw, 0.0)) * Vector3.FORWARD
	var meets: Dictionary = s.fight.ground.trace(man.eye(), man.eye() + line * 220.0)
	var p: Vector3 = meets["pos"] - line * 0.6 if not meets.is_empty() else man.pos + man.ahead() * AIM_M
	return s.fight.ground.on(Vector2(p.x, p.z))


func _kill(a: Array) -> String:
	if a.is_empty() or not a[0] in ["them", "us"]:
		return "Say who: %s" % table["kill"]["use"]
	var s: FightScreen = _screen()
	var n: int = 0
	for m in s.fight.fit_men(s.side if a[0] == "us" else s.fight.enemy_of(s.side)):
		if m == s.driver.man:
			continue
		m.last_hit_by = -1
		m._die()
		s.fight.fell.emit(m)
		n += 1
	return "%d fell." % n


func _go_to(a: Array) -> String:
	var s: FightScreen = _screen()
	var to: Vector3
	match String(a[0]) if not a.is_empty() else "":
		"": to = _aimed_at()
		"village": to = s.fight.ground.middle
		"back": to = s.fight._start_spot(0)
		_: return "I don't know \"%s\". %s" % [a[0], table["go"]["use"]]
	s.driver.man.stop_action()
	s.driver.man.vel = Vector3.ZERO
	s.driver.man.pos = _room_near(to, 0)
	s._eye_before = s.driver.man.eye()
	return "You are there."


func _again(_a: Array) -> String:
	if FightScreen.next.has("handover"):
		return "This battle belongs to a campaign and can't be started over."
	return _open_fight(FightScreen.next)


# ------------------------------------------------------------------ small helpers

func _here() -> Node:
	return scene if scene != null else tree.current_scene


func _world() -> WarWorld:
	return _here() as WarWorld if WarDirector.country != null else null


func _screen() -> FightScreen:
	var s := _here() as FightScreen
	return s if s != null and s.fight != null else null


func _wd() -> Node:
	return WarDirector


func _war() -> CountryWar:
	return WarDirector.country


func _me() -> String:
	return WarDirector.player_faction


func _them() -> String:
	return _war().enemy_of(_me())


func _called(at: Vector2i) -> String:
	return _war().world.get_region(at)["name"]


func _go(path: String) -> String:
	_leave_country()
	tree.change_scene_to_file(path)
	return ""


func _open_fight(setup: Dictionary) -> String:
	FightScreen.next = setup
	tree.change_scene_to_file(FightScreen.SCENE)
	return "Here we go."


## A campaign that is being left is saved first, as its own menu does.
func _leave_country() -> void:
	if _world() != null:
		_world()._leave()


static func _on_off() -> Array:
	return ["on", "off"]


static func _kits() -> Array:
	return SmallArms.book()["kits"].keys()


static func _terrains() -> Array:
	return ["plains", "coast", "forest", "hills", "marsh", "pass", "mountain"]


func _towns() -> Array:
	var world: HexWorld = _war().world
	return world.ordered_coords.filter(func(c: Vector2i) -> bool: return not world.get_region(c)["is_water"]).map(func(c: Vector2i) -> String: return world.get_region(c)["name"])


static func _goods() -> Array:
	return ItemCatalog.RAW_RESOURCE_IDS + ItemCatalog.MATERIAL_IDS + CountryWar.FACTORY_ITEMS + CountryWar.GARAGE_ITEMS


static func _title(good: String) -> String:
	if ItemCatalog.has_vehicle(good):
		return ItemCatalog.get_vehicle(good)["name"]
	if ItemCatalog.has_raw(good):
		return ItemCatalog.get_raw(good)["name"]
	return ItemCatalog.get_material(good)["name"] if ItemCatalog.has_material(good) else ItemCatalog.get_item(good)["name"]


## The one thing meant by a word, or the list of what it could be.
static func _good(word: String) -> Variant:
	var all: Array = _goods()
	if all.has(word):
		return word
	var fits: Array = _starting(all, word)
	if fits.is_empty():
		fits = all.filter(func(g: String) -> bool: return g.contains(word) or _title(g).to_lower().contains(word))
	return fits[0] if fits.size() == 1 else fits


## The town a list of words names. Without words: the one whose window is open, or else home. Words that
## name none, or more than one, give back what to say about it.
func _town_in(a: Array) -> Variant:
	if a.is_empty():
		return _world().window.coord if _world().window.visible else _war().home_of(_me())
	var word: String = " ".join(a)
	if word == "home":
		return _war().home_of(_me())
	var world: HexWorld = _war().world
	var fits: Array[Vector2i] = []
	for c in world.ordered_coords:
		var called: String = String(world.get_region(c)["name"]).to_lower()
		if world.get_region(c)["is_water"]:
			continue
		if called == word:
			return c
		if called.begins_with(word):
			fits.append(c)
	if fits.size() == 1:
		return fits[0]
	return "There is no town called \"%s\"." % word if fits.is_empty() else "Which one: %s?" % ", ".join(fits.map(_called))
