class_name Firefight
extends RefCounted
## One fight for one place, with everybody in it: the men on both sides, every bullet and grenade in the
## air, and who holds the ground (D10). It runs without a picture. The AI steers its men from outside,
## through the same orders the player's keys give (D21).

signal shot(who: Rifleman, from: Vector3, dir: Vector3)
signal struck(at: Vector3, normal: Vector3, material: String)
signal skipped(at: Vector3, dir: Vector3, speed: float, material: String) ## A bullet glanced off, now going `dir`.
signal pierced(at: Vector3, dir: Vector3, speed: float, material: String) ## It came out of the far side.
signal hit(whom: Rifleman, part: String, by: int)
signal fell(whom: Rifleman)
signal burst(at: Vector3, kind: String)
signal passed(at: Vector3, from: Vector3, speed: float, who: Rifleman) ## A bullet went close by him.
signal did(who: Rifleman, event: Array)
signal ended(result: Dictionary)

const STEP: float = 1.0 / 60.0
const HOLD_SEC: float = 25.0 ## The attackers must have the place to themselves for this long.
const PLACE_R: float = 34.0
const NEAR_M: float = 7.5 ## A bullet that passes further off than this is nothing to him.
const BREAK_OFF: float = 0.3 ## Same as CountryWar.BREAK_OFF_RATIO.
const SPEED_SPREAD: float = 0.007 ## assumption: no two cartridges are quite alike, 6 or 7 m/s for a rifle
const TUMBLING: float = 0.35 ## assumption: how well a bullet flying sideways keeps its speed, against one flying straight
## Sine of the steepest angle at which a bullet still skips off: 8, 14 and 20 degrees. An assumption.
const SKIPS: Dictionary = {"earth": 0.14, "stone": 0.24, "steel": 0.34}
const DUST_M: float = 3.0 ## assumption: the dust a hand grenade throws up hides a man for a few seconds
const DUST_SEC: float = 4.0

var ground: FightGround
var men: Array[Rifleman] = []
var attackers: String = "west"
var defenders: String = "east"
var time: float = 0.0
var held: float = 0.0 ## Seconds the attackers have had the place.
var started: Dictionary = {} ## side -> men at the beginning
var waiting: Dictionary = {} ## side -> [soldier ids] who come up when there is room
var bullets: Array[Dictionary] = []
var grenades: Array[Dictionary] = []
var result: Dictionary = {}
var worked: float = 0.0 ## Seconds of work men have put into what was unfinished.
var crew: Dictionary = {} ## man id -> his place at the unfinished works
var _came_out: int = 0 ## Men who have come out of the dugouts.
var fired: Dictionary = {"west": 0, "east": 0}
var at_once: int = 22 ## Men a side has on the ground together. More of them follow as these fall.

var _next_id: int = 0
var _rng := RandomNumberGenerator.new()
var _due: Dictionary = {}

## setup: {seed, terrain, works, wreck, attackers, west: [soldier ids], east: [...]}
func _init(setup: Dictionary) -> void:
	_rng.seed = int(setup.get("seed", 1))
	ground = FightGround.new(int(setup.get("seed", 1)), setup.get("terrain", "plains"), float(setup.get("works", 0.4)), float(setup.get("wreck", 0.0)), setup.get("lines"), setup.get("hour", ""))
	attackers = setup.get("attackers", "west")
	defenders = "east" if attackers == "west" else "west"
	at_once = int(setup.get("at_once", at_once))
	for side in ["west", "east"]:
		var who: Array = (setup.get(side, []) as Array).duplicate()
		started[side] = who.size()
		waiting[side] = who
		_due[side] = 0.0
		for i in range(mini(at_once, who.size())):
			_bring(side, true)
	_man_the_works()

func _bring(side: String, at_start: bool) -> Rifleman:
	var soldier: String = String((waiting[side] as Array).pop_front())
	var n := men.filter(func(m: Rifleman) -> bool: return m.side == side).size()
	# One in five carries the machine gun, one in nine a scoped rifle, one in eight the dressings.
	var kit := "rifleman"
	if n % 5 == 1:
		kit = "machine_gunner"
	elif n % 9 == 3:
		kit = "marksman"
	elif n % 8 == 4:
		kit = "medic"
	var at: Vector3
	if side == attackers:
		at = _start_spot(n) if at_start else _start_spot(n % 6)
	elif at_start:
		at = _post_for(n)
	else:
		at = _out_of_dugout()
		if at == Vector3.INF:
			at = ground.on(Vector2(_rng.randf_range(-8.0, 8.0), -FightGround.HALF + 6.0))
	var m := Rifleman.new(_next_id, side, kit, at, int(_rng.seed))
	_next_id += 1
	m.soldier_id = soldier
	m.yaw = 0.0 if side == attackers else PI
	m.team = n / 5
	men.append(m)
	return m

func _start_spot(n: int) -> Vector3:
	var p := Vector2((n % 5 - 2) * 4.0 + (n / 5 - 1.5) * 26.0, 150.0 + (n % 2) * 3.0)
	for r in range(12):
		var q := ground.on(p + Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-0.5, 0.5)) * r)
		if ground.fits(q, 1.8):
			return q
	return ground.on(p)

## Riflemen are at work on what is unfinished when the fight finds them, and never more than half the men.
func _man_the_works() -> void:
	var hands := men.filter(func(m: Rifleman) -> bool: return m.side == defenders and m.kit == "rifleman")
	var most := fit_men(defenders).size() / 2
	for s in ground.works_here.spots:
		if hands.is_empty() or crew.size() >= most:
			return
		var m: Rifleman = hands.pop_back()
		m.pos = s["pos"]
		crew[m.id] = s

## Men of the garrison who were not in the line wait in the dugouts, as many as fit, and come out of one no
## enemy stands at. INF when there is none.
func _out_of_dugout() -> Vector3:
	var all := ground.works_here.dugouts
	if _came_out >= all.size() * FightWorks.HOLDS:
		return Vector3.INF
	for i in range(all.size()):
		var d: Dictionary = all[(_came_out + i) % all.size()]
		var at := ground.on(d["at"])
		if not men.any(func(m: Rifleman) -> bool: return m.side == attackers and m.fit() and m.pos.distance_to(at) < 14.0):
			_came_out += 1
			return at
	return Vector3.INF

func _post_for(n: int) -> Vector3:
	if n < ground.posts.size():
		return ground.posts[n]["pos"]
	for _i in range(20):
		var q := ground.on(Vector2(_rng.randf_range(-30.0, 30.0), _rng.randf_range(-70.0, -20.0)))
		if ground.fits(q, 1.8):
			return q
	return ground.middle

# ------------------------------------------------------------------ who is there

func enemy_of(side: String) -> String:
	return "east" if side == "west" else "west"

func fit_men(side: String) -> Array[Rifleman]:
	return men.filter(func(m: Rifleman) -> bool: return m.side == side and m.fit())

## Everybody a side still has: on their feet here, or on the way.
func left(side: String) -> int:
	return fit_men(side).size() + (waiting[side] as Array).size()

func player() -> Rifleman:
	for m in men:
		if m.player:
			return m
	return null

## Puts the player in another man's boots: the fit one of his side nearest to `near`, or the next to come up.
func take_over(side: String, near: Vector3, kit: String = "") -> Rifleman:
	var best: Rifleman = null
	var least := INF
	for m in fit_men(side):
		if m.player:
			continue
		var d := m.pos.distance_to(near) + (0.0 if kit.is_empty() or m.kit == kit else 500.0)
		if d < least:
			least = d
			best = m
	if best == null and not (waiting[side] as Array).is_empty():
		best = _bring(side, false)
	if best != null:
		for m in men:
			m.player = false
		if not kit.is_empty() and best.kit != kit:
			best.equip(kit) # too few men for one of them to have had the job: he takes it
		best.player = true
		best.digging = false
		best.trigger = false
	return best

func in_place(side: String) -> int:
	var n := 0
	for m in men:
		if m.side == side and m.fit() and Vector2(m.pos.x - ground.middle.x, m.pos.z - ground.middle.z).length() < PLACE_R:
			n += 1
	return n

# ------------------------------------------------------------------ time

func step(dt: float) -> void:
	if not result.is_empty():
		return
	time += dt
	ground.step(dt)
	for m in men:
		if m.dead:
			continue
		var was_fit := m.fit()
		m.step(dt, ground)
		if m.digging and was_fit:
			worked += dt
		for e in m.events:
			match e[0]:
				"shot": _loose(m, e[1], e[2])
				"grenade": grenades.append({"kind": e[1], "pos": e[2], "vel": e[3], "left": float(SmallArms.grenade(e[1])["fuse"]), "by": m.id})
			did.emit(m, e)
		if was_fit and not m.fit():
			fell.emit(m)
	_fly(dt)
	_roll(dt)
	_relieve(dt)
	_decide(dt)

func _loose(m: Rifleman, from: Vector3, dir: Vector3) -> void:
	var id: String = m.gun()["id"]
	fired[m.side] = int(fired[m.side]) + 1
	bullets.append({"pos": from, "vel": dir * float(SmallArms.arm(id)["speed"]) * _rng.randfn(1.0, SPEED_SPREAD) + m.vel, "arm": id, "by": m.id, "side": m.side, "g7": float(SmallArms.cartridge(id)["g7"]), "start": from, "gone": 0.0, "near": {}, "through": {}, "n": fired[m.side]})
	shot.emit(m, from, dir)

func _fly(dt: float) -> void:
	var keep: Array[Dictionary] = []
	for b in bullets:
		var time_left := dt
		for _turn in range(5): # it may go through several things in one step
			var next := SmallArms.fly(b["pos"], b["vel"], b["g7"], time_left, ground.air.wind)
			time_left = _advance(b, next[0], next[1], time_left)
			if time_left <= 0.0:
				break
		if (b["vel"] as Vector3).length() > 60.0 and float(b["gone"]) < 1200.0 and (b["pos"] as Vector3).y > -40.0:
			keep.append(b)
	bullets = keep

## Takes a bullet to `to` or to what it meets first. Returns the time it still has to fly in this step.
func _advance(b: Dictionary, to: Vector3, v: Vector3, dt: float) -> float:
	var from: Vector3 = b["pos"]
	var length := from.distance_to(to)
	var meets := ground.trace(from, to) if absf(from.x) < FightGround.HALF and absf(from.z) < FightGround.HALF else {}
	var end := float(meets.get("t", 1.0))
	var whom: Rifleman = null
	var first: Array = []
	for m in men:
		if m.dead or m.id == b["by"] or b["through"].has(m.id):
			continue
		var close := Geometry3D.get_closest_point_to_segment(m.pos + Vector3(0.0, 0.8, 0.0), from, to)
		var miss := close.distance_to(m.pos + Vector3(0.0, 0.8, 0.0))
		if miss < NEAR_M and float(b["gone"]) + from.distance_to(close) > 8.0 and not b["near"].has(m.id):
			b["near"][m.id] = true
			if m.side != b["side"] and from.distance_to(close) <= length * end + 0.5:
				var press: Array = SmallArms.arm(b["arm"])["press"]
				if miss < float(press[1]):
					m.press(float(press[0]) * (1.0 - miss / (float(press[1]) + 1.0)), float(press[2]))
			if from.distance_to(close) <= length * end + 0.5:
				passed.emit(close, b["start"], v.length(), m)
		if miss > HitBody.REACH_M:
			continue
		var found := strike(m, from, to)
		if not found.is_empty() and found[0] < end:
			end = found[0]
			whom = m
			first = found
	b["pos"] = from.lerp(to, end)
	b["vel"] = v
	b["gone"] = float(b["gone"]) + length * end
	if whom != null:
		_wound(b, whom, first)
		return dt * (1.0 - end)
	if meets.is_empty():
		return 0.0
	return _through(b, meets, v, dt * (1.0 - end))

## Which part of a man a segment meets first: [share of its length, part, what he is told], or [].
static func strike(m: Rifleman, from: Vector3, to: Vector3) -> Array:
	if m.fit():
		return HitBody.strike(m.joints(), from, to)
	var p := m.body() # down on the ground
	var best: Array = []
	for limb in [["head", p[0], p[0], 0.135], ["torso", p[1], p[2], 0.19], ["leg", p[2], p[3], 0.13]]:
		var pts := Geometry3D.get_closest_points_between_segments(from, to, limb[1], limb[2] + Vector3(0.0, 0.001, 0.0))
		if pts[0].distance_to(pts[1]) > limb[3]:
			continue
		var t := from.distance_to(pts[0]) / maxf(0.001, from.distance_to(to))
		if best.is_empty() or t < best[0] - 0.0001:
			best = [t, limb[0], {"head": "head", "torso": "body", "leg": "leg"}[limb[0]]]
	return best

## `found` is what `strike` returned. A man on his feet has the bullet followed through him (BodyModel), and it
## goes on from where it comes out with the speed it has left, or stays in him.
func _wound(b: Dictionary, m: Rifleman, found: Array) -> void:
	var speed: float = (b["vel"] as Vector3).length()
	var dir: Vector3 = (b["vel"] as Vector3).normalized()
	var part: String = found[1]
	var entry: Vector3 = b["pos"]
	var load := SmallArms.cartridge(b["arm"])
	b["through"][m.id] = true
	var path: Dictionary = {}
	if m.fit():
		path = BodyModel.through(m.joints(), m.right(), entry, dir, {"speed": speed, "muzzle": SmallArms.arm(b["arm"])["speed"], "mass_kg": float(load["mass_g"]) * 0.001, "gel_m": load["gel_m"], "yaw_m": load["yaw_m"], "tumbling": float(b["g7"]) < float(load["g7"])})
		if path["helmet"]:
			m.press(1.0, 1.0)
			m.shock += 0.3
			struck.emit(entry, -dir, "steel")
			b["vel"] = Vector3.ZERO
			return
		if (path["wounds"] as Array).is_empty(): # it only broke the skin
			path["wounds"] = [{"part": BodyModel.OF_CAPSULE[found[3]], "deposit_j": 0.05 * SmallArms.energy(b["arm"], speed), "depth": 0.0, "bone": false, "cut": false, "organs": [], "exit": true}]
			path["speed"] = speed * 0.95
			path["exit"] = entry
		part = BodyModel.zone(path["wounds"][0]["part"])
	var left: float = path.get("speed", speed * 0.5)
	var hard := clampf((SmallArms.energy(b["arm"], speed) - SmallArms.energy(b["arm"], left)) / 1200.0, 0.12, 1.5)
	m.shoved(entry, dir * clampf(hard, 0.3, 1.5) * 2.4, false) # assumption: more than a bullet's momentum gives, as in every film
	if path.is_empty():
		m.hurt(part, clampf(SmallArms.energy(b["arm"], speed) / 1500.0, 0.12, 1.5), b["by"])
	else:
		var broke: bool = (path["wounds"] as Array).any(func(w: Dictionary) -> bool: return w["bone"])
		m.last_wound = {"bone": broke, "exit": left > 0.0}
		m.shot_through(path["wounds"], b["by"])
	hit.emit(m, part, b["by"])
	struck.emit(entry, -dir, "body")
	if left <= 0.0:
		b["vel"] = Vector3.ZERO
		return
	b["vel"] = dir.rotated(Vector3.UP, _rng.randfn(0.0, 0.10)) * left
	b["pos"] = (path.get("exit", entry) as Vector3) + (b["vel"] as Vector3).normalized() * 0.02
	_tumble(b)

## A bullet that has gone through something or skipped off it flies on sideways, and the air stops it soon.
static func _tumble(b: Dictionary) -> void:
	b["g7"] = minf(float(b["g7"]), float(SmallArms.cartridge(b["arm"])["g7"]) * TUMBLING)

func _through(b: Dictionary, meets: Dictionary, v: Vector3, time_left: float) -> float:
	var dir := v.normalized()
	struck.emit(meets["pos"], meets["normal"], meets["mat"])
	var square := absf(dir.dot(meets["normal"]))
	var speed := v.length()
	# A flat strike skips off, the likelier the flatter it is, and loses the more the steeper it was
	var steepest := float(SKIPS.get(meets["mat"], 0.0))
	if square < steepest and _rng.randf() < 1.0 - square / steepest:
		b["vel"] = (dir.bounce(meets["normal"]) + Vector3(_rng.randfn(0.0, 0.08), _rng.randf_range(0.0, 0.1), _rng.randfn(0.0, 0.08))).normalized() * speed * lerpf(0.8, 0.4, square / steepest)
		_tumble(b)
		b["pos"] = (meets["pos"] as Vector3) + (meets["normal"] as Vector3) * 0.03
		skipped.emit(b["pos"], (b["vel"] as Vector3).normalized(), (b["vel"] as Vector3).length(), meets["mat"])
		return time_left
	var after := SmallArms.after(b["arm"], speed, meets["mat"], meets["thick"], float(b["g7"]) < float(SmallArms.cartridge(b["arm"])["g7"]))
	if after < 60.0:
		b["vel"] = Vector3.ZERO
		return 0.0
	var bent := 0.05 * (1.0 - after / speed)
	b["vel"] = (dir + Vector3(_rng.randfn(0.0, bent), _rng.randfn(0.0, bent), _rng.randfn(0.0, bent))).normalized() * after
	b["pos"] = (meets["pos"] as Vector3) + dir * (float(meets["thick"]) + 0.02)
	b["gone"] = float(b["gone"]) + float(meets["thick"])
	if meets["mat"] != "leaf":
		_tumble(b)
	struck.emit(b["pos"], dir, meets["mat"])
	if meets["mat"] != "leaf":
		pierced.emit(b["pos"], dir, after, meets["mat"])
	return time_left

func _roll(dt: float) -> void:
	for g in grenades:
		g["left"] = float(g["left"]) - dt
		var v: Vector3 = g["vel"]
		v.y -= SmallArms.G * dt
		var to: Vector3 = g["pos"] + v * dt
		var meets := ground.trace(g["pos"], to)
		if meets.is_empty():
			g["pos"] = to
		else:
			var n: Vector3 = meets["normal"]
			g["pos"] = (meets["pos"] as Vector3) + n * 0.04
			v = v.bounce(n) * (0.32 if meets["mat"] == "earth" else 0.45)
			if v.length() < 0.6:
				v = Vector3.ZERO
			elif v.length() > 1.5:
				did.emit(null, ["bounce", g["pos"]])
		g["vel"] = v
		if float(g["left"]) <= 0.0:
			_go_off(g)
	grenades = grenades.filter(func(g: Dictionary) -> bool: return float(g["left"]) > 0.0)

func _go_off(g: Dictionary) -> void:
	var spec := SmallArms.grenade(g["kind"])
	var at: Vector3 = g["pos"] + Vector3(0.0, 0.12, 0.0)
	if g["kind"] == "smoke":
		ground.add_smoke(at, spec["radius"], spec["lasts"])
		burst.emit(at, "smoke")
		return
	burst.emit(at, "frag")
	ground.add_smoke(at, DUST_M, DUST_SEC, 0.4, 2.6)
	for m in men:
		if m.dead:
			continue
		var d := m.pos.distance_to(at)
		if d > float(spec["reach"]) * 1.6:
			continue
		m.press(1.2 * (1.0 - d / (float(spec["reach"]) * 1.6)), 1.6) # his own side's too
		if d > float(spec["reach"]):
			continue
		# Fragments fly straight: count the parts of him the burst can see
		for i in range(4):
			var part: String = ["head", "torso", "arm", "leg"][i]
			var p: Vector3 = [m.body()[0], m.body()[1].lerp(m.body()[2], 0.3), m.body()[1].lerp(m.body()[2], 0.7), m.body()[2].lerp(m.body()[3], 0.5)][i]
			if not ground.trace(at, p).is_empty():
				continue
			var chance := clampf(1.0 - (d - float(spec["lethal"])) / (float(spec["reach"]) - float(spec["lethal"])), 0.0, 1.0)
			if _rng.randf() < chance * chance * lerpf(0.35, 0.8, m.stance):
				m.shoved(p, ((p - at).normalized() + Vector3.UP * 0.35) * lerpf(0.8, 5.0, chance * chance), true)
				m.hurt(part, lerpf(0.35, 1.2, chance) * (1.6 if d < 1.5 else 1.0), g["by"])
				hit.emit(m, part, g["by"])
		if not m.fit():
			fell.emit(m)

## Men who fall are replaced from those still on the road, a few at a time.
func _relieve(dt: float) -> void:
	for side in ["west", "east"]:
		_due[side] = float(_due[side]) - dt
		if float(_due[side]) <= 0.0 and not (waiting[side] as Array).is_empty() and fit_men(side).size() < at_once:
			_bring(side, false)
			_due[side] = 6.0

func _decide(dt: float) -> void:
	if in_place(attackers) > 0 and in_place(defenders) == 0:
		held += dt
	else:
		held = maxf(0.0, held - dt * 0.5)
	if held >= HOLD_SEC or left(defenders) == 0:
		finish(attackers)
	elif left(attackers) == 0 or float(left(attackers)) < float(started[attackers]) * BREAK_OFF:
		finish(defenders)

func finish(winner: String) -> void:
	if not result.is_empty():
		return
	result = {"winner": winner, "attackers": attackers, "seconds": time, "fired": fired.duplicate(), "worked": worked, "started": started.duplicate(), "lost": {"west": [], "east": []}}
	for m in men:
		# A man who has fainted lives if his side has the ground and he is not bleeding away
		if m.dead or (m.out and ((m.side != winner and not winner.is_empty()) or m.bleeding() > 0.008)):
			result["lost"][m.side].append(m.soldier_id)
	ended.emit(result)
