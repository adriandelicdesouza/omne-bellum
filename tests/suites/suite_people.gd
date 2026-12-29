extends RefCounted
## The human layer, commander-bound permadeath and the war while the game was closed (D5, D6, docs/06).

const DAY: float = 86400.0

var _sim: Node
var _gs: Node

func run(t: SceneTree) -> void:
	_sim = t.root.get_node("SectorSim")
	_gs = t.root.get_node("GameState")
	var human: bool = _gs.human_layer_enabled
	_test_ship_off(t)
	_gs.human_layer_enabled = true
	_test_profiles(t)
	_test_ledger_and_letters(t)
	_test_mail(t)
	_test_weariness(t)
	_test_layer_off(t)
	_test_permadeath(t)
	_test_hours_away(t)
	_test_catch_up(t)
	_gs.human_layer_enabled = human
	_gs.permadeath_enabled = false
	_sim.theatre = null
	SectorLayout.use(SectorLayout.NORMANDY)
	_sim.start_new_sector()

func _test_ship_off(t: SceneTree) -> void:
	var fresh: Node = load("res://scripts/core/game_state.gd").new()
	t.check(not fresh.offline_persistence and not fresh.permadeath_enabled and not fresh.seasonal_drift_enabled, "D5: offline war, permadeath and seasons ship off")
	fresh.free()

func _test_profiles(t: SceneTree) -> void:
	_sim.start_campaign(5)
	var man: Dictionary = _sim.people.roster()[0]
	var p: Dictionary = _sim.people.profile(man)
	t.check(p == _sim.people.profile(man) and String(p["name"]).ends_with(man["person"]), "docs/06: a man is the same man every time you ask")
	t.check(p["age"] >= 19 and p["age"] <= 34 and not String(p["kin_name"]).is_empty(), "docs/06: he has an age and somebody at home")
	var pack: Dictionary = EraLoader.active_era
	var had: Variant = pack.get("people")
	pack.erase("people")
	t.check(HumanLayer.DEFAULT_PEOPLE["home_towns"].has(_sim.people.profile(man)["home"]), "D20: an era without a people block still has people")
	if had != null:
		pack["people"] = had

func _test_ledger_and_letters(t: SceneTree) -> void:
	_sim.start_campaign(6)
	var people: HumanLayer = _sim.people
	t.check(people.letters.size() == 1 and people.ledger.is_empty(), "docs/06: the desk starts with your predecessor's note")
	var man: Dictionary = _sim.get_squad_members("alpha")[2]
	var mate: Dictionary = _sim.get_squad_members("alpha")[3]
	mate["morale"] = 0.7
	man["cause"] = "killed by shellfire"
	people.on_death(man, "Testville", false)
	t.check(people.ledger.size() == 1 and people.ledger[0]["place"] == "Testville" and people.ledger[0]["letter"] == "due", "docs/06: his name goes in the ledger")
	t.check(is_equal_approx(mate["morale"], 0.67), "docs/06: his squad feels it (%.3f)" % mate["morale"]) # 0.70 - 0.03
	var due: Dictionary = people.letters[0]
	t.check(due["kind"] == "due" and people.replies(due).size() == 3, "docs/06: and a letter is waiting to be written")
	people.archive(due)
	t.check(due["state"] != "archived", "docs/06: which can't just be filed away")
	people.reply(int(due["id"]), 0)
	t.check(people.ledger[0]["letter"] == "sent" and is_equal_approx(mate["morale"], 0.72), "docs/06: writing it helps the squad (%.3f)" % mate["morale"]) # + 0.05
	t.check(people.reply(int(due["id"]), 0).is_empty(), "docs/06: it is written once")
	var other: Dictionary = _sim.get_squad_members("alpha")[4]
	people.on_death(other, "Testville", true)
	t.check(is_equal_approx(mate["morale"], 0.60), "docs/06: losing the man the Commander led hits harder (%.3f)" % mate["morale"]) # - 0.12
	_gs.sim_seconds += 2.1 * DAY
	people._chase_due_letters()
	t.check(people.ledger[1]["letter"] == "form" and is_equal_approx(mate["morale"], 0.58), "docs/06: left too long, the family gets a form and the squad knows")
	var enemy: Dictionary = _sim.get_squad_members("east_1")[0]
	people.on_death(enemy, "Testville", false)
	t.check(people.ledger.size() == 2, "docs/06: the ledger is for our own")

func _test_mail(t: SceneTree) -> void:
	_sim.start_campaign(7)
	var people: HumanLayer = _sim.people
	for _i in range(4 * 5760 / 5):
		_gs.sim_seconds += 75.0
		people.tick(5.0)
	# Four mornings at two letters each, up to four lulls, and the opening note
	var n: int = people.letters.size()
	t.check(n >= 9 and n <= 14, "docs/06: letters come at a pace one can read (%d in four days)" % n)
	for l in people.letters:
		t.check(people.replies(l).size() <= 4 and not String(l["body"]).contains("%"), "D16: letter %d is whole and its answers fit the keys" % l["id"])
	var man: Dictionary = _sim.get_squad_members("alpha")[1]
	man["kills"] = 5
	people._award_medals()
	people._award_medals()
	t.check(man["medals"] == ["Mention in dispatches"], "docs/06: a medal is given once")

func _test_weariness(t: SceneTree) -> void:
	_sim.start_campaign(8)
	var man: Dictionary = _sim.get_squad_members("alpha")[1]
	_sim.people._wear(5760.0) # a day in the line: 0.45 / 3
	t.check(is_equal_approx(man["weary"], 0.15) and float(man["fatigue"]) >= 0.15, "docs/06: a day in the line wears a man down (%.3f)" % man["weary"])
	_sim._apply_order("alpha", "REST", _sim.REST_AREA)
	t.check(_sim.squads["alpha"]["order"] == "FALLBACK" and bool(_sim.squads["alpha"]["off_line"]), "docs/06: a squad can be sent off the line")
	for m in _sim.get_squad_members("alpha"):
		m["pos"] = _sim.infantry.ground_pos(_sim.REST_AREA)
	_sim.people._wear(960.0) # four hours: 0.45 / 2880 * 960 = 0.15
	t.check(float(man["weary"]) < 0.001, "docs/06: and rests there (%.3f)" % man["weary"])
	var chief: Dictionary = _sim.entities["hq_commander"]
	chief["weary"] = 0.0
	_sim.people._wear(5760.0)
	t.check(is_equal_approx(chief["weary"], 0.8), "docs/06: the Commander is spent after a day without sleep")
	t.check(InfantrySim.weariness_factor({"fatigue": 0.1}) == 1.0 and is_equal_approx(InfantrySim.weariness_factor({"fatigue": 0.8}), 1.3), "docs/06: tired men shoot wider")

func _test_layer_off(t: SceneTree) -> void:
	_gs.human_layer_enabled = false
	_sim.start_campaign(9)
	var man: Dictionary = _sim.get_squad_members("alpha")[1]
	var mate: Dictionary = _sim.get_squad_members("alpha")[2]
	mate["morale"] = 0.7
	for _i in range(5760 / 5):
		_gs.sim_seconds += 75.0
		_sim.people.tick(5.0)
	_sim.people.on_death(man, "Testville", false)
	t.check(_sim.people.letters.is_empty() and mate["weary"] == 0.0 and mate["morale"] == 0.7, "D5: with the layer off there is no mail, no tiredness and no grief")
	t.check(_sim.people.ledger.size() == 1, "D5: the ledger still keeps the names")
	_gs.human_layer_enabled = true

func _test_permadeath(t: SceneTree) -> void:
	_gs.permadeath_enabled = false
	_sim.start_campaign(10)
	_sim.infantry.damage(_sim.entities["hq_commander"], 500.0)
	t.check(_sim.theatre.result.is_empty() and _sim.entities["hq_commander"]["status"] == "ok", "D6: without permadeath the Commander is carried back")
	_gs.permadeath_enabled = true
	_sim.start_campaign(10)
	var id := "alpha_1_sl"
	_sim.swap_to_entity(id)
	_sim.infantry.damage(_sim.entities[id], 101.0)
	t.check(_sim.entities[id]["status"] == "dead", "D6: a possessed soldier's death is final")
	t.check(_sim.possessed_entity_id == "hq_commander" and _sim.theatre.result.is_empty(), "D6: the player wakes at headquarters and the war goes on")
	t.check(_sim.people.ledger.size() == 1 and bool(_sim.people.ledger[0]["by_player"]), "docs/06: the ledger says who was with him")
	_sim.infantry.damage(_sim.entities["hq_commander"], 500.0)
	t.check(_sim.theatre.result == "defeat", "D6: the Commander's own death ends the campaign")
	_gs.permadeath_enabled = false

func _test_hours_away(t: SceneTree) -> void:
	t.check(is_equal_approx(OfflineWar.hours_away(1000, 1000 + 5 * 3600), 5.0), "D6: five hours away are five hours of war")
	t.check(OfflineWar.hours_away(1000, 1000 + 400 * 3600) == 48.0, "D6: a long absence is capped")
	t.check(OfflineWar.hours_away(1000, 1000 + 400 * 3600, 500.0) == 72.0 and OfflineWar.hours_away(1000, 1000 + 400 * 3600, 1.0) == 24.0, "D6: the cap stays between 24 and 72 hours")
	t.check(OfflineWar.hours_away(5000, 1000) == 0.0, "D6: a clock set back counts as no time")

func _test_catch_up(t: SceneTree) -> void:
	_gs.permadeath_enabled = true
	for campaign_seed in [21, 22, 23]:
		_sim.start_campaign(campaign_seed)
		_sim.swap_to_entity("alpha_1_sl")
		var clock: float = _gs.sim_seconds
		var t0 := Time.get_ticks_msec()
		var report := OfflineWar.catch_up(_sim, 48.0)
		var took := Time.get_ticks_msec() - t0
		t.check(is_equal_approx(_gs.sim_seconds, clock + 48.0 * 3600.0), "D6: the clock moves on by the time away")
		t.check(_sim.theatre.result.is_empty() and _sim.entities["hq_commander"]["status"] == "ok" and _sim.possessed_entity_id == "hq_commander", "D6: the Commander can't die while you are gone")
		t.check(not _sim.in_transit and not _sim.theatre.cautious and _sim.theatre.sectors[_sim.theatre.active_id]["owner"] == "contested", "D10: the live sector is live again")
		var heads: Array = report["sections"].map(func(s: Array) -> String: return s[0])
		t.check(heads.slice(0, 3) == ["Ground", "Losses", "Supply"] and _sim.sitreps[0] == report, "D6: the sitrep covers ground, losses and supply, and is kept")
		t.check(took < 10000, "D6: two days are caught up in reasonable time (%d ms)" % took)
	_gs.permadeath_enabled = false
