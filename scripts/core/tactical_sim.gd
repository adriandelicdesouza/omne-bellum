class_name TacticalSim
extends RefCounted
## Tier 2 (D10): a contested sector the player is not in. It works on the sector's own snapshot, so
## the men who fall here are the same records, with the same names and rounds, that the player meets
## when he moves his headquarters in. No positions or bullets in flight, but the same weapons, hit
## maths and finite crates as the live sector.
##
## snapshot["tier2"] holds: front (-1 enemy at our headquarters, 0 opening lines, 1 we are in the
## village), stance per side (HOLD or ATTACK), and each side's own estimate of the other (D12).

const TICK_SEC: float = 3.0 # D10: 1-5 s
# assumption: the numbers below were set so that an abstract attack costs about what a live one does
const CONTACT_QUIET: float = 0.02 # share of men shooting at any moment
const CONTACT_ATTACK: float = 0.22
const CONTACT_MELEE: float = 0.38
const ADVANCE_SEC: float = 420.0 # from the start line to the objective at even odds
const WITHDRAW_SEC: float = 200.0
const REST_AFTER_ATTACK_SEC: float = 600.0
const TREAT_CHANCE_SEC: float = 1.0 / 45.0
const SHELL_EVERY_SEC: float = 26.0
const SUPPLY_SEC: float = 240.0
const REPLACEMENT_SEC: float = 150.0
const SIDES: Array[String] = ["friendly", "enemy"]

static func other(side: String) -> String:
	return "enemy" if side == "friendly" else "friendly"

static func fresh_tier2(now: float) -> Dictionary:
	return {
		"front": 0.0, "stance": {"friendly": "HOLD", "enemy": "HOLD"}, "since": {"friendly": now, "enemy": now}, "start": {"friendly": 12, "enemy": 12},
		"estimate": {"friendly": 12, "enemy": 12}, "shell_accum": 0.0, "supply_accum": 0.0, "replace_accum": 0.0,
		"rest_until": {"friendly": now + 90.0, "enemy": now + 120.0}, "heat": 0.0
	}

static func fit_men(snap: Dictionary, side: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ent in snap["entities"].values():
		if ent["kind"] == "infantry" and ent["faction"] == side and ent["status"] == "ok" and not String(ent["squad"]).is_empty() and Formations.is_line(snap["squads"].get(ent["squad"], {})):
			out.append(ent)
	return out

## fit_men() leaves out camp and the trades: they are behind the line, not in it.
##
## One tick. `ctx` gives {rng, era, visibility, clock, sim_seconds, cautious, recruit: Callable(snapshot, squad) -> void}.
## Returns {"shells": [{side, scale}], "taken": side or "", "lost": {side: n}}.
static func tick(snap: Dictionary, dt: float, ctx: Dictionary) -> Dictionary:
	var rng: RandomNumberGenerator = ctx["rng"]
	var t2: Dictionary = snap["tier2"]
	var result := {"shells": [], "taken": "", "lost": {"friendly": 0, "enemy": 0}, "clock": ctx.get("clock", ""), "sim_seconds": ctx.get("sim_seconds", 0.0)}
	snap["sector_time"] = float(snap["sector_time"]) + dt
	var men := {"friendly": fit_men(snap, "friendly"), "enemy": fit_men(snap, "enemy")}
	var attackers: Array[String] = []
	for side in SIDES:
		if t2["stance"][side] == "ATTACK":
			attackers.append(side)
	var contact: float = [CONTACT_QUIET, CONTACT_ATTACK, CONTACT_MELEE][attackers.size()] * lerpf(0.55, 1.0, float(ctx["visibility"]))
	if ctx.get("cautious", false):
		contact *= 0.5
	if float(snap["sector_time"]) < float(snap.get("quiet_until", 0.0)) or men["friendly"].is_empty() or men["enemy"].is_empty():
		contact = 0.0
	t2["heat"] = lerpf(float(t2["heat"]), contact / CONTACT_MELEE, 0.3)

	_tend_wounded(snap, dt, rng, result)
	for side in SIDES:
		_shoot(snap, side, men[side], men[other(side)], contact, dt, ctx, result)
	if contact > CONTACT_QUIET:
		for side in SIDES: # both sides count what they meet, and nobody counts perfectly
			t2["met"] = true
			t2["estimate"][side] = roundi((men[other(side)] as Array).size() * rng.randf_range(0.8, 1.2))
	_shells(snap, dt, attackers, men, rng, result)
	_supply(snap, dt, ctx.get("policy", SupplySim.DEFAULT_POLICY))
	_replace(snap, dt, ctx)
	_advance(snap, dt, attackers, men, result)
	return result

static func _mean(men: Array, key: String) -> float:
	var sum := 0.0
	for ent in men:
		sum += float(ent[key])
	return sum / maxf(1.0, men.size())

# ------------------------------------------------------------------ fire

static func _shoot(snap: Dictionary, side: String, men: Array, foes: Array, contact: float, dt: float, ctx: Dictionary, result: Dictionary) -> void:
	var rng: RandomNumberGenerator = ctx["rng"]
	var t2: Dictionary = snap["tier2"]
	var foe_attacks: bool = t2["stance"][other(side)] == "ATTACK"
	var any_attack: bool = foe_attacks or t2["stance"][side] == "ATTACK"
	var range_m := 130.0 if any_attack else 230.0
	# A dug-in man shows little, more once he has to fight off an attack; one crossing a field shows most
	var exposed := 0.23 if foe_attacks else (0.20 if any_attack else 0.14)
	for ent in men:
		ent["suppression"] = maxf(0.0, float(ent["suppression"]) - dt * 0.12 * InfantrySim.morale_factor(ent))
		if foes.is_empty() or rng.randf() >= contact or float(ent["suppression"]) > 0.75:
			continue
		var weapon := CombatModel.weapon(ent["weapon"], ctx["era"])
		var squad: Dictionary = snap["squads"][ent["squad"]]
		if float(ent["rounds"]) < 0.2 * float(weapon["carried_rounds"]):
			_rearm(snap, ent, squad, weapon)
		var wanted := dt / float(weapon["ai_interval_sec"]) * float(weapon["burst"]) * InfantrySim.morale_factor(ent)
		var shots := mini(int(wanted + rng.randf()), int(ent["rounds"]))
		if shots <= 0:
			continue
		ent["rounds"] = int(ent["rounds"]) - shots
		var target: Dictionary = foes[rng.randi() % foes.size()]
		target["suppression"] = minf(1.0, float(target["suppression"]) + 0.09 * shots)
		if target["status"] != "ok":
			continue
		var p := CombatModel.hit_probability(range_m, float(weapon["dispersion_mrad"]), exposed, float(ent["suppression"]), t2["stance"][side] == "ATTACK" and rng.randf() < 0.3)
		for _i in range(shots):
			if target["status"] == "ok" and rng.randf() < p:
				if _hurt(snap, target, float(weapon["damage"]) * rng.randf_range(0.6, 1.4), rng, result):
					ent["kills"] = int(ent["kills"]) + 1
	if any_attack and not foes.is_empty() and contact > 0.0:
		_launchers(snap, side, foes, dt, ctx, result)
	if not foes.is_empty():
		_strikes(snap, side, foes, dt, ctx, result)

## Rifle grenades and rockets: about one a squad every forty seconds while an attack is on.
static func _launchers(snap: Dictionary, side: String, foes: Array, dt: float, ctx: Dictionary, result: Dictionary) -> void:
	var rng: RandomNumberGenerator = ctx["rng"]
	var launcher := LauncherSim.spec(ctx["era"])
	for squad in snap["squads"].values():
		if squad["faction"] != side or not Formations.is_line(squad) or rng.randf() > dt / 40.0:
			continue
		if int(squad["heavy_rounds"]) <= 0:
			if _draw(snap, side, "heavy"):
				squad["heavy_rounds"] = int(launcher["rounds_per_crate"])
			continue
		squad["heavy_rounds"] = int(squad["heavy_rounds"]) - 1
		var target: Dictionary = foes[rng.randi() % foes.size()]
		target["suppression"] = 1.0
		if target["status"] == "ok":
			_hurt(snap, target, CombatModel.blast_damage(rng.randf_range(1.0, 9.0), 0.4, float(launcher["scale"])), rng, result)

## Strike drones fly whether or not an attack is on, as far as crates and jamming allow (D8).
static func _strikes(snap: Dictionary, side: String, foes: Array, dt: float, ctx: Dictionary, result: Dictionary) -> void:
	var strike: Dictionary = ctx["era"].get("air", {}).get("strike", {})
	var rng: RandomNumberGenerator = ctx["rng"]
	# assumption: a front nobody is watching closely sees a third of the live sector's strikes
	if strike.is_empty() or rng.randf() > dt / (float(strike["interval_sec"]) * 3.0):
		return
	if rng.randf() < 1.0 / float(strike["per_crate"]) and not _draw(snap, side, "heavy"):
		return
	var jamming := float(ctx["era"].get("comms", {}).get("jamming_susceptibility", 0.0))
	if rng.randf() > float(strike["success"]) * (1.0 - AirSim.JAM_COST * jamming):
		return
	var target: Dictionary = foes[rng.randi() % foes.size()]
	target["suppression"] = 1.0
	if target["status"] == "ok":
		_hurt(snap, target, CombatModel.blast_damage(rng.randf_range(0.5, 5.0), 0.5, float(strike["scale"])), rng, result)

static func _rearm(snap: Dictionary, ent: Dictionary, squad: Dictionary, weapon: Dictionary) -> void:
	if int(squad["cache_rounds"]) < InfantrySim.CACHE_CRATE_ROUNDS and _draw(snap, ent["faction"], "small_arms"):
		squad["cache_rounds"] = int(squad["cache_rounds"]) + InfantrySim.CACHE_CRATE_ROUNDS
	var take := mini(int(weapon["carried_rounds"]) - int(ent["rounds"]), int(squad["cache_rounds"]))
	ent["rounds"] = int(ent["rounds"]) + take
	squad["cache_rounds"] = int(squad["cache_rounds"]) - take

static func _draw(snap: Dictionary, side: String, kind: String) -> bool:
	var stock: Dictionary = snap["front"] if side == "friendly" else snap["enemy_forward"]
	if int(stock.get(kind, 0)) <= 0:
		return false
	stock[kind] = int(stock[kind]) - 1
	return true

## Same odds as a wound in the live sector. Returns true when the man is out of the fight.
static func _hurt(snap: Dictionary, ent: Dictionary, amount: float, rng: RandomNumberGenerator, result: Dictionary) -> bool:
	ent["health"] = float(ent["health"]) - amount
	if float(ent["health"]) > 0.0:
		return false
	if float(ent["health"]) < -35.0 or rng.randf() < 0.4:
		_die(snap, ent, result)
	else:
		ent["status"] = "down"
		ent["bleed_sec"] = InfantrySim.BLEED_OUT_SEC
	for mate in snap["entities"].values():
		if mate["kind"] == "infantry" and mate["squad"] == ent["squad"] and mate["status"] == "ok":
			mate["morale"] = maxf(0.0, float(mate["morale"]) - 0.02)
	return true

static func _die(snap: Dictionary, ent: Dictionary, result: Dictionary) -> void:
	ent["status"] = "dead"
	ent["died_clock"] = result["clock"]
	snap["losses"][ent["faction"]] = int(snap["losses"][ent["faction"]]) + 1
	result["lost"][ent["faction"]] = int(result["lost"][ent["faction"]]) + 1
	result.get_or_add("dead", []).append(ent)

static func _tend_wounded(snap: Dictionary, dt: float, rng: RandomNumberGenerator, result: Dictionary) -> void:
	for ent in snap["entities"].values():
		if ent["kind"] != "infantry" or ent["status"] != "down":
			continue
		ent["bleed_sec"] = float(ent["bleed_sec"]) - dt
		var squad: Dictionary = snap["squads"].get(ent["squad"], {})
		if not squad.is_empty() and rng.randf() < dt * TREAT_CHANCE_SEC:
			if int(squad["dressings"]) <= 2 and _draw(snap, ent["faction"], "medical"):
				squad["dressings"] = int(squad["dressings"]) + 12
			var dressed := int(squad["dressings"]) > 0
			if dressed:
				squad["dressings"] = int(squad["dressings"]) - 1
			ent["status"] = "ok"
			ent["health"] = 45.0 if dressed else 25.0
		elif float(ent["bleed_sec"]) <= 0.0:
			_die(snap, ent, result)

# ------------------------------------------------------------------ guns, crates and new men

static func _shells(snap: Dictionary, dt: float, attackers: Array[String], men: Dictionary, rng: RandomNumberGenerator, result: Dictionary) -> void:
	var t2: Dictionary = snap["tier2"]
	t2["shell_accum"] = float(t2["shell_accum"]) + dt * (1.0 if not attackers.is_empty() else 0.12)
	if float(t2["shell_accum"]) < SHELL_EVERY_SEC:
		return
	t2["shell_accum"] = 0.0
	var side: String = SIDES[rng.randi() % 2]
	var scale := 1.0
	if side == "friendly":
		if int(snap["pit_shells"]) <= 4:
			return
		snap["pit_shells"] = int(snap["pit_shells"]) - 1
	else:
		if int(snap["enemy_mortar_bombs"]) <= 0:
			return
		scale = 0.55
		snap["enemy_mortar_bombs"] = int(snap["enemy_mortar_bombs"]) - 1
		if int(snap["enemy_mortar_bombs"]) < 12 and _draw(snap, "enemy", "shells"):
			snap["enemy_mortar_bombs"] = int(snap["enemy_mortar_bombs"]) + 6
	result["shells"].append({"side": side, "scale": scale})
	var foes: Array = men[other(side)]
	# The hole is real and will be there when the player arrives
	var line_x := lerpf(330.0, 566.0, 0.0 if side == "enemy" else 1.0)
	var at := Vector2(line_x + rng.randfn(0.0, 26.0), rng.randfn(0.0, 62.0))
	snap["craters"].append({"pos": SectorLayout.flat3(at), "radius_m": 2.4 * scale, "sim_time": float(result["sim_seconds"]), "reported": true, "faction": side})
	if snap["craters"].size() > 300:
		snap["craters"].pop_front()
	if foes.is_empty() or rng.randf() > 0.5:
		return
	var target: Dictionary = foes[rng.randi() % foes.size()]
	target["suppression"] = 1.0
	if target["status"] == "ok":
		_hurt(snap, target, CombatModel.blast_damage(rng.randf_range(2.0, 30.0) * scale, 0.3, scale), rng, result)

static func _supply(snap: Dictionary, dt: float, policy: Dictionary) -> void:
	var t2: Dictionary = snap["tier2"]
	t2["supply_accum"] = float(t2["supply_accum"]) + dt
	if float(t2["supply_accum"]) < SUPPLY_SEC:
		return
	t2["supply_accum"] = 0.0
	for side in SIDES:
		var rear: Dictionary = snap["rear"] if side == "friendly" else snap["enemy_rear"]
		var front: Dictionary = snap["front"] if side == "friendly" else snap["enemy_forward"]
		if side == "friendly": # his shells are counted at the gun, as in the live sector
			front["shells"] = int(snap["pit_shells"]) / Stores.SHELLS_PER_CRATE
		var load := Stores.plan_load(front, policy if side == "friendly" else SupplySim.DEFAULT_POLICY, rear, 14)
		for kind in load:
			Stores.move(rear, front, kind, int(load[kind]))
		if side == "friendly":
			snap["pit_shells"] = int(front["shells"]) * Stores.SHELLS_PER_CRATE
			front["shells"] = 0
		# assumption: guards, drivers and the odd patrol use a crate now and then
		front["small_arms"] = maxi(0, int(front["small_arms"]) - 2)

static func _replace(snap: Dictionary, dt: float, ctx: Dictionary) -> void:
	var t2: Dictionary = snap["tier2"]
	t2["replace_accum"] = float(t2["replace_accum"]) + dt
	if float(t2["replace_accum"]) < REPLACEMENT_SEC:
		return
	t2["replace_accum"] = 0.0
	for side in SIDES:
		if int(snap["reserves"][side]) <= 0 or (side == "friendly" and bool(snap.get("base", {}).get("active", false))):
			continue
		for squad in snap["squads"].values():
			if squad["faction"] != side:
				continue
			var n := 0
			for ent in snap["entities"].values():
				if ent["kind"] == "infantry" and ent["squad"] == squad["id"] and ent["status"] == "ok":
					n += 1
			if n < int(squad.get("want", InfantrySim.SQUAD_SIZE)):
				snap["reserves"][side] = int(snap["reserves"][side]) - 1
				(ctx["recruit"] as Callable).call(snap, squad)
				break

# ------------------------------------------------------------------ ground

static func _advance(snap: Dictionary, dt: float, attackers: Array[String], men: Dictionary, result: Dictionary) -> void:
	var t2: Dictionary = snap["tier2"]
	if attackers.is_empty():
		t2["front"] = move_toward(float(t2["front"]), 0.0, dt / WITHDRAW_SEC)
		return
	for side in attackers:
		var dir := 1.0 if side == "friendly" else -1.0
		var ours: Array = men[side]
		var theirs: Array = men[other(side)]
		var strength := ours.size() * (1.0 - _mean(ours, "suppression"))
		var resist := theirs.size() * (1.0 - _mean(theirs, "suppression")) * 1.35 # assumption: worth of holding prepared ground
		# The last houses are only given up by a garrison that is spent or badly outnumbered
		if float(t2["front"]) * dir < 0.75 or theirs.size() <= 5 or ours.size() >= theirs.size() * 1.7:
			t2["front"] = clampf(float(t2["front"]) + dir * dt * clampf(strength / maxf(1.0, resist), 0.0, 2.2) / ADVANCE_SEC, -1.0, 1.0)
		var spent := ours.size() <= maxi(3, int(int(t2["start"][side]) * 0.45))
		if spent or float(snap["sector_time"]) - float(t2["since"][side]) > ADVANCE_SEC * 2.5:
			t2["stance"][side] = "HOLD"
			t2["rest_until"][side] = float(snap["sector_time"]) + REST_AFTER_ATTACK_SEC
		elif float(t2["front"]) * dir >= 1.0:
			result["taken"] = side
			return

static func order_attack(snap: Dictionary, side: String) -> void:
	var t2: Dictionary = snap["tier2"]
	if t2["stance"][side] == "ATTACK":
		return
	t2["stance"][side] = "ATTACK"
	t2["since"][side] = snap["sector_time"]
	t2["start"][side] = fit_men(snap, side).size()

# ------------------------------------------------------------------ to and from the live sector

## Squads stand where the abstract fight has taken them. Run after SectorLayout.use() and before the
## snapshot is made live; the live sector then finds each man his own cover.
static func place_squads(snap: Dictionary) -> void:
	var front := float(snap.get("tier2", {}).get("front", 0.0))
	var goals := {"friendly": SectorLayout.VILLAGE + Vector2(-30.0, 0.0), "enemy": SectorLayout.HQ + Vector2(60.0, 0.0)}
	var seen := {"friendly": 0, "enemy": 0}
	for squad in snap["squads"].values():
		var side: String = squad["faction"]
		squad["facing"] = Vector2.RIGHT if side == "friendly" else Vector2.LEFT
		squad["order"] = "HOLD"
		if not Formations.is_line(squad):
			squad["target"] = SectorLayout.TRUCK_YARD + Vector2(-4.0, 10.0)
			continue
		var i: int = seen[side]
		seen[side] = i + 1
		var at := SectorSim.line_post(side, i)
		var push := clampf(front if side == "friendly" else -front, 0.0, 0.85)
		squad["target"] = at.lerp((goals[side] as Vector2) + Vector2(0.0, (i % 2 * 2 - 1) * (24.0 + 20.0 * (i / 2))), push)

## How far the live fight had moved when the player left, on the same scale.
static func front_from_live(snap: Dictionary) -> float:
	var gain := {"friendly": 0.0, "enemy": 0.0}
	for squad in snap["squads"].values():
		if not Formations.is_line(squad):
			continue
		var side: String = squad["faction"]
		var start := SectorLayout.ALPHA_START.x if side == "friendly" else SectorLayout.EAST_1_START.x
		var goal := SectorLayout.VILLAGE.x if side == "friendly" else 60.0
		gain[side] = maxf(gain[side], clampf(((squad["target"] as Vector2).x - start) / (goal - start), 0.0, 0.85))
	return float(gain["friendly"]) - float(gain["enemy"])
