extends RefCounted
## Wounds at the three realism steps (docs/01). Expected values are worked out by hand in the comments.

var _sim: Node
var _gs: Node

func run(t: SceneTree) -> void:
	_sim = t.root.get_node("SectorSim")
	_gs = t.root.get_node("GameState")
	var was: int = _gs.medical_realism_level
	_test_steps(t)
	_test_limbs(t)
	_test_medic(t)
	_test_tourniquet_plan(t)
	_gs.medical_realism_level = was
	_sim.reset_vertical_slice_state()

func _man(health: float = 60.0) -> Dictionary:
	return {"health": health, "wounds": []}

func _test_steps(t: SceneTree) -> void:
	var m := _man()
	MedicalModel.add_wound(m, 40.0, 0.2, MedicalModel.BASIC)
	t.check(MedicalModel.bleeding(m) == 0.0, "docs/01: nobody bleeds on Basic")
	MedicalModel.dress(m, MedicalModel.BASIC)
	t.check(m["health"] == 100.0, "docs/01: one bandage puts a man right on Basic")
	m = _man()
	MedicalModel.add_wound(m, 40.0, 0.2, MedicalModel.STANDARD)
	MedicalModel.bleed(m, 100.0, MedicalModel.STANDARD) # 60 - 0.10 * 100 = 50
	t.check(is_equal_approx(m["health"], 50.0), "docs/01: Standard bleeds a tenth of a point a second (%.2f)" % m["health"])
	t.check(not MedicalModel.bleed(m, 10000.0, MedicalModel.STANDARD) and is_equal_approx(m["health"], 15.0), "docs/01: bleeding alone doesn't kill on Standard")
	MedicalModel.dress(m, MedicalModel.STANDARD)
	t.check(MedicalModel.bleeding(m) == 0.0 and m["health"] == 75.0, "docs/01: a bandage stops it")
	m = _man()
	MedicalModel.add_wound(m, 11.0, 0.2, MedicalModel.ELABORATE)
	t.check((m["wounds"] as Array).is_empty(), "docs/01: a scratch doesn't bleed")

func _test_limbs(t: SceneTree) -> void:
	# Rolls run leg to 0.35, arm to 0.60, body to 0.89, head to 1.0
	for row in [[0.10, "leg"], [0.50, "arm"], [0.70, "torso"], [0.95, "head"]]:
		var x := _man()
		MedicalModel.add_wound(x, 40.0, row[0], MedicalModel.ELABORATE)
		t.check(x["wounds"][0]["part"] == row[1], "docs/01: a roll of %.2f lands in the %s" % row)
	var m := _man(100.0)
	MedicalModel.add_wound(m, 40.0, 0.1, MedicalModel.ELABORATE) # severity 1, 0.34 a second
	MedicalModel.bleed(m, 100.0, MedicalModel.ELABORATE)
	t.check(is_equal_approx(m["health"], 66.0), "docs/01: a leg wound costs 34 points in 100 s (%.2f)" % m["health"])
	t.check(is_equal_approx(MedicalModel.speed_factor(m), 0.45) and MedicalModel.aim_factor(m) == 1.0, "docs/01: a leg wound slows him and leaves his aim alone")
	t.check(MedicalModel.bleed(m, 200.0, MedicalModel.ELABORATE), "docs/01: left alone he goes down") # 66 - 68 < 0
	m = _man(80.0)
	MedicalModel.add_wound(m, 40.0, 0.5, MedicalModel.ELABORATE)
	MedicalModel.add_wound(m, 40.0, 0.7, MedicalModel.ELABORATE) # 0.24 + 0.30
	t.check(is_equal_approx(MedicalModel.bleeding(m), 0.54), "docs/01: wounds add up")
	MedicalModel.dress(m, MedicalModel.ELABORATE)
	t.check(is_equal_approx(MedicalModel.bleeding(m), 0.24), "docs/01: one bandage closes the worst wound only")
	t.check(MedicalModel.tourniquet(m) and MedicalModel.bleeding(m) == 0.0, "docs/01: a tourniquet stops an arm")
	t.check(is_equal_approx(MedicalModel.aim_factor(m), 1.0 / 0.55), "docs/01: and he can hardly aim with it on")
	t.check(MedicalModel.needs_hospital(m), "docs/01: a deep body wound needs the rear") # severity 1.0 in the torso
	m = _man(80.0)
	MedicalModel.add_wound(m, 40.0, 0.7, MedicalModel.ELABORATE)
	t.check(not MedicalModel.tourniquet(m), "docs/01: no tourniquet for a body wound")
	m = _man(80.0)
	MedicalModel.add_wound(m, 20.0, 0.1, MedicalModel.ELABORATE)
	MedicalModel.tourniquet(m)
	MedicalModel.bleed(m, 479.0, MedicalModel.ELABORATE)
	t.check(not MedicalModel.needs_hospital(m), "docs/01: a tourniquet is safe for two hours")
	MedicalModel.bleed(m, 2.0, MedicalModel.ELABORATE)
	t.check(MedicalModel.needs_hospital(m), "docs/01: and not for longer")
	t.check(MedicalModel.describe(_man(100.0), 2) == "Unhurt", "docs/02: the pocket check says so when nothing is wrong")

## A medic steadies a badly hurt man, bearers take him back, and he returns to the same squad.
func _test_medic(t: SceneTree) -> void:
	_sim.reset_vertical_slice_state()
	_gs.medical_realism_level = MedicalModel.ELABORATE
	var medic: Dictionary = _sim.get_squad_members("alpha").filter(func(m: Dictionary) -> bool: return m["role"] == "Medic")[0]
	var man: Dictionary = _sim.get_squad_members("alpha").filter(func(m: Dictionary) -> bool: return m["role"] == "Rifleman")[0]
	var strength: int = _sim.get_squad_members("alpha").size()
	var id: String = man["id"]
	MedicalModel.add_wound(man, 50.0, 0.7, MedicalModel.ELABORATE)
	man["status"] = "down"
	man["health"] = 5.0
	man["bleed_sec"] = 300.0
	medic["pos"] = man["pos"]
	_sim.infantry.start_activity(medic, "treat", id)
	var stable := false
	for _i in range(60):
		_sim.step_simulation(0.5)
		stable = stable or bool(man["stable"])
	t.check(stable and int(medic["saved"]) == 1, "docs/01: the medic stabilises him and it goes on his record")
	for _i in range(200):
		_sim.step_simulation(0.5)
	t.check(not _sim.entities.has(id) and _sim.infantry.aid_station.size() == 1, "docs/01: stretcher bearers take him out of the sector")
	t.check(_sim.get_squad_members("alpha").size() == strength - 1, "docs/01: the squad is one short meanwhile")
	var bed: Dictionary = _sim.infantry.aid_station[0]
	var days: float = (float(bed["back_at"]) - _gs.sim_seconds) / 86400.0
	t.check(days > 1.4 and days <= 4.0, "docs/01: hospital takes days, not minutes (%.1f)" % days)
	var clock: float = _gs.sim_seconds
	_gs.sim_seconds = float(bed["back_at"]) + 1.0
	_sim.infantry._tick_aid_station()
	t.check(_sim.entities.has(id) and _sim.entities[id]["status"] == "ok" and (_sim.entities[id]["wounds"] as Array).is_empty(), "D10: the same man comes back healed")
	_gs.sim_seconds = clock

func _test_tourniquet_plan(t: SceneTree) -> void:
	var state := {"wounded": true, "has_bandage": false, "limb_bleeding": true, "in_cover": true}
	t.check(GoapPlanner.plan(state, {"wounded": false})["plan"] == ["TieTourniquet"], "D19: out of bandages, a man ties off the limb")
	state["has_bandage"] = true
	t.check(GoapPlanner.plan(state, {"wounded": false})["plan"] == ["BandageWound"], "D19: with a bandage he uses that")
