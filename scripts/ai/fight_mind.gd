class_name FightMind
extends RefCounted
## The heads of the men in a firefight (D12, D19). Each man knows only what he has seen or heard himself
## and what others have called out to him. He picks the most urgent goal he can plan for with
## GoapPlanner, and steers his Rifleman with the same orders the player's keys give.

const THINK_SEC: float = 0.35
const CALL_SEC: float = 1.8 ## assumption: until a sighting has gone round by voice
const FORGET_SEC: float = 25.0
const SEE_M: float = 150.0 ## assumption: a standing man in the open is noticed in about a second at this range
const HEAD_M: float = 0.25
const TURN_RAD: float = 4.2
const BOUND_SEC: float = 8.0
const ERROR_START: float = 0.030 ## assumption: how far off, in radians, a hurried first aim is,
const ERROR_LEAST: float = 0.0034 ## and how good a frightened man's aim gets.
const DIG_ON_M: float = 80.0 ## assumption: while the enemy is further off than this, the trench matters more
const SETTLE_SEC: float = 1.3
const GUESS_M: float = 1.1 ## assumption: how far beside a man he aims who can hardly make him out,
const GUESS_SEC: float = 1.4 ## and how long he sticks to that before he looks again.
const SEARCH_SEC: float = 12.0 ## assumption: how long a man waits in a village that is not quite taken
const RANGE_OFF: float = 0.12 ## assumption: a trained man's guess of a distance is mostly within an eighth

class Mind:
	var spent: bool = false ## Out of breath: he does not run until he has some again.
	var man: Rifleman
	var facts: Dictionary = {}
	var goal: String = "HoldSector"
	var plan: Array[String] = []
	var blocked: Array[String] = []
	var aware: Dictionary = {} ## foe id -> 0..1
	var seen: Dictionary = {} ## foe id -> {pos, time}: what he saw himself
	var target: Rifleman = null
	var clarity: float = 1.0 ## how well he makes his target out, 0..1
	var guess := Vector2.ZERO ## metres he believes the target to be beside where it is
	var next_guess := Vector2.ZERO
	var guess_left: float = 0.0
	var eye_for_range: float = 0.0 ## his way of judging distances, as a share of them
	var eye_for_wind: float = 1.0 ## the share of the wind he allows for
	var shoot_at := Vector3.INF
	var error := Vector2.ZERO
	var spot := Vector3.INF ## where he is going
	var post := Vector3.INF ## where he belongs
	var post_stance: float = 0.5
	var work: Dictionary = {} ## His place at the unfinished works, until an enemy is about.
	var alarmed: bool = false
	var face := Vector3.ZERO
	var path := PackedVector2Array()
	var path_to := Vector3.INF
	var stuck: float = 0.0
	var next_think: float = 0.0
	var pause: float = 0.0
	var pulls: int = 0
	var pull_left: float = 0.0
	var order: String = "" ## from the player: follow, go, hold, or nothing
	var order_at := Vector3.ZERO
	var arrived: float = 0.0
	var peek: float = 0.0

var fight: Firefight
var minds: Dictionary = {} ## man id -> Mind
var called: Dictionary = {"west": {}, "east": {}} ## side -> foe id -> {pos, time, known}
var _rng := RandomNumberGenerator.new()
var _half: int = 0
var _taken: Dictionary = {} ## cover index -> man id

func _init(p_fight: Firefight, seed_value: int = 1) -> void:
	fight = p_fight
	_rng.seed = seed_value
	fight.passed.connect(_on_passed)
	fight.hit.connect(func(whom: Rifleman, _part: String, by: int) -> void: _heard(whom, by))
	fight.shot.connect(_on_shot)

func mind_of(m: Rifleman) -> Mind:
	if not minds.has(m.id):
		var mind := Mind.new()
		mind.man = m
		mind.next_think = _rng.randf() * THINK_SEC
		mind.eye_for_range = _rng.randfn(0.0, RANGE_OFF)
		mind.eye_for_wind = _rng.randf_range(0.3, 1.1)
		minds[m.id] = mind
		if m.side == fight.defenders:
			_give_post(mind)
			mind.work = fight.crew.get(m.id, {})
	return minds[m.id]

## Half the men each step: nobody notices a thirtieth of a second.
func step(dt: float) -> void:
	_half = 1 - _half
	dt *= 2.0
	for i in range(_half, fight.men.size(), 2):
		var m: Rifleman = fight.men[i]
		if m.player or not m.fit():
			continue
		var mind := mind_of(m)
		mind.next_think -= dt
		if mind.next_think <= 0.0:
			mind.next_think = THINK_SEC * _rng.randf_range(0.85, 1.15)
			_look(mind, THINK_SEC)
			_think(mind)
		_steer(mind, dt)
		_point(mind, dt)

# ------------------------------------------------------------------ what he knows

func _look(mind: Mind, dt: float) -> void:
	var m := mind.man
	var ahead := m.ahead()
	var from := m.eye()
	mind.target = null
	var nearest := INF
	for foe in fight.men:
		if foe.side == m.side or not foe.fit():
			mind.aware.erase(foe.id)
			continue
		var to := foe.head_at() - from
		var d := to.length()
		var was: float = mind.aware.get(foe.id, 0.0)
		var clear := 0.0
		if (to / maxf(d, 0.01)).dot(ahead) > 0.30 or d < 5.0:
			clear = fight.ground.sight(from, foe.head_at())
			if clear < 0.5 and d < 120.0:
				clear = maxf(clear, fight.ground.sight(from, foe.body()[1].lerp(foe.body()[2], 0.4)))
		var stands_out_by := fight.ground.air.contrast(from, foe.head_at(), clear) if clear > 0.0 else 0.0
		if stands_out_by > 0.0:
			var stands_out := SEE_M * lerpf(0.42, 1.0, foe.stance) * stands_out_by * (1.0 if m.suppression < 0.5 else 0.7)
			if Vector2(foe.vel.x, foe.vel.z).length() > 1.0:
				stands_out *= 1.5
			if foe.last_shot < 1.5:
				stands_out *= 2.2
			was += dt * minf(6.0, pow(stands_out / maxf(d, 3.0), 2.0))
		else:
			was -= dt * 0.8
		mind.aware[foe.id] = clampf(was, 0.0, 1.5)
		if was >= 1.0 and stands_out_by > maxf(FightAir.LEAST_CONTRAST, 0.08 * minf(clear, 1.0)):
			mind.seen[foe.id] = {"pos": foe.pos, "time": fight.time}
			_call_out(m.side, foe.id, foe.pos)
			if d < nearest:
				nearest = d
				if mind.target != foe:
					mind.target = foe

func _call_out(side: String, foe: int, at: Vector3) -> void:
	var said: Dictionary = called[side].get(foe, {})
	if said.is_empty() or fight.time - float(said["time"]) > CALL_SEC:
		called[side][foe] = {"pos": at, "time": fight.time, "known": fight.time + CALL_SEC if said.is_empty() else float(said["known"])}

## Shots give a man a rough bearing on whoever fires.
func _heard(m: Rifleman, by: int) -> void:
	if m.player or by < 0 or not minds.has(m.id):
		return
	for foe in fight.men:
		if foe.id == by and foe.side != m.side:
			var off := m.pos.distance_to(foe.pos) * 0.10
			minds[m.id].seen[by] = {"pos": foe.pos + Vector3(_rng.randf_range(-off, off), 0.0, _rng.randf_range(-off, off)), "time": fight.time}

func _on_passed(_at: Vector3, from: Vector3, _speed: float, m: Rifleman) -> void:
	if m.player or not minds.has(m.id):
		return
	var off := m.pos.distance_to(from) * 0.12
	for foe in fight.men:
		if foe.side != m.side and foe.pos.distance_to(from) < 4.0:
			minds[m.id].seen[foe.id] = {"pos": foe.pos + Vector3(_rng.randf_range(-off, off), 0.0, _rng.randf_range(-off, off)), "time": fight.time}
			return

func _on_shot(who: Rifleman, from: Vector3, _dir: Vector3) -> void:
	if _rng.randf() > 0.15:
		return
	for m in fight.men:
		if m.side != who.side and m.fit() and not m.player and m.pos.distance_to(from) < 130.0:
			_heard(m, who.id)

## The latest place he believes a foe to be, nearest first. INF when he knows of none.
func _believed(mind: Mind) -> Vector3:
	var best := Vector3.INF
	var least := INF
	var here := mind.man.pos
	for foe in mind.seen:
		if fight.time - float(mind.seen[foe]["time"]) < FORGET_SEC:
			var d: float = (mind.seen[foe]["pos"] as Vector3).distance_to(here)
			if d < least:
				least = d
				best = mind.seen[foe]["pos"]
	if best != Vector3.INF:
		return best
	for foe in called[mind.man.side]:
		var c: Dictionary = called[mind.man.side][foe]
		if fight.time >= float(c["known"]) and fight.time - float(c["time"]) < FORGET_SEC:
			var d: float = (c["pos"] as Vector3).distance_to(here)
			if d < least:
				least = d
				best = c["pos"]
	return best

# ------------------------------------------------------------------ deciding

func _covered(m: Rifleman, threat: Vector3) -> bool:
	if threat == Vector3.INF:
		return true
	var chest := m.pos + Vector3(0.0, 0.35, 0.0)
	return not fight.ground.trace(threat + Vector3(0.0, 1.4, 0.0), chest).is_empty()

func _think(mind: Mind) -> void:
	var m := mind.man
	var threat := _believed(mind)
	var digs := _keeps_digging(mind, threat)
	if digs:
		threat = Vector3.INF
		mind.target = null
	var contact := threat != Vector3.INF
	var hurt := _casualty(mind, contact)
	var in_cover := _covered(m, threat)
	var goal_at := _where_to(mind, contact)
	var turn := int(fight.time / BOUND_SEC + m.team) % 2 == 0
	mind.facts = {
		"under_fire": m.suppression > 0.62, "in_cover": in_cover, "cover_nearby": in_cover or _near_cover(mind, threat) != Vector3.INF,
		"has_smoke": int(m.stores["smoke"]) > 0 and m.side == fight.attackers and m.id % 3 == 0, "wounded": m.bleeding() > 0.0, "limb_bleeding": not m.worst(true).is_empty(),
		"has_bandage": int(m.stores["bandage"]) > 0, "casualty_waiting": hurt != null, "at_casualty": hurt != null and hurt.pos.distance_to(m.pos) < 1.9,
		"has_rounds": m.rounds_left() > 0 or not (m.gun()["pouches"] as Array).is_empty(), "enemy_visible": mind.target != null, "in_contact": contact,
		"squad_covering": turn or not contact or not mind.order.is_empty(), "at_post": goal_at == Vector3.INF or Vector2(goal_at.x - m.pos.x, goal_at.z - m.pos.z).length() < 1.3
	}
	mind.blocked = []
	for want in _goals(mind):
		var got := GoapPlanner.plan(mind.facts, want[1])
		if (got["plan"] as Array).is_empty() and not GoapPlanner.unmet(mind.facts, want[1]).is_empty():
			for f in got["blocked"]:
				mind.blocked.append("%s: %s" % [want[0], f])
			continue
		mind.goal = want[0]
		mind.plan.assign(got["plan"])
		break
	_carry_out(mind, mind.plan[0] if not mind.plan.is_empty() else "", threat, goal_at, hurt)

func _goals(mind: Mind) -> Array:
	var f := mind.facts
	var out: Array = []
	if f["wounded"] and mind.man.bleeding() > 0.004:
		out.append(["TreatWound", {"wounded": false}])
	if f["under_fire"]:
		out.append(["SurviveSuppression", {"under_fire": false}])
	if f["enemy_visible"]:
		out.append(["EngageEnemy", {"enemy_engaged": true}])
	if f["casualty_waiting"]:
		out.append(["SaveSquadmate", {"casualty_waiting": false}])
	if not f["at_post"] and f["squad_covering"]:
		out.append(["ExecuteOrder", {"at_post": true}])
	if f["wounded"]:
		out.append(["TreatWound", {"wounded": false}])
	out.append(["HoldSector", {"watching": true}])
	return out

func _carry_out(mind: Mind, step_name: String, threat: Vector3, goal_at: Vector3, hurt: Rifleman) -> void:
	var m := mind.man
	mind.shoot_at = Vector3.INF
	var going := Vector3.INF
	m.sprint = false
	m.pace = 1.0
	m.digging = false
	var contact: bool = mind.facts["in_contact"]
	match step_name:
		"SeekCover":
			going = _near_cover(mind, threat)
			m.want_stance = Rifleman.STANDING
			m.sprint = true
		"HugGround", "CrawlClear": m.want_stance = Rifleman.LYING
		"WaitForLull": m.want_stance = 0.25
		"PopSmoke":
			_aim_throw(mind, "smoke", m.pos + (threat - m.pos).normalized() * 16.0 if contact else m.pos + m.ahead() * 14.0)
			m.want_stance = Rifleman.CROUCHED
		"BandageWound", "BandageInOpen":
			m.want_stance = 0.3
			m.care("bandage")
		"TieTourniquet":
			m.want_stance = 0.3
			m.care("tourniquet")
		"ReachCasualty":
			going = hurt.pos
			m.want_stance = Rifleman.STANDING if not contact else Rifleman.CROUCHED
			m.sprint = not contact
		"TreatCasualty":
			m.want_stance = Rifleman.CROUCHED
			_tend(m, hurt)
		"FireFromCover", "FireFromOpen":
			m.want_stance = _firing_stance(mind)
		"MoveToWaypoint", "BoundForward", "CrawlForward", "CoverBound":
			going = goal_at
			var far := m.pos.distance_to(goal_at)
			m.want_stance = Rifleman.LYING if step_name == "CrawlForward" else (Rifleman.STANDING if far > 6.0 or not contact else Rifleman.CROUCHED)
			m.sprint = contact and far > 5.0
			m.pace = 0.8
		_:
			m.want_stance = _firing_stance(mind)
			if not mind.alarmed and mind.order.is_empty() and not mind.work.is_empty() and m.pos.distance_to(mind.work["pos"]) < 1.6:
				m.digging = true
				m.want_stance = Rifleman.STANDING
	# He keeps some breath for the fight, unless he is being shot at
	if m.stamina < 0.25:
		mind.spent = true
	elif m.stamina > 0.6:
		mind.spent = false
	if mind.spent and m.suppression < 0.3:
		m.sprint = false
	if going == Vector3.INF:
		mind.spot = Vector3.INF
		if contact and mind.target == null and not m.busy():
			# Nobody in sight: keep the last place they were under fire, or put a grenade there
			var d := m.pos.distance_to(threat)
			if d > 11.0 and d < 30.0 and int(m.stores["frag"]) > 0 and _rng.randf() < 0.10 and _clear_of_friends(m.side, threat, 9.0):
				_aim_throw(mind, "frag", threat)
			elif (m.kit == "machine_gunner" or _rng.randf() < 0.18) and m.rounds_left() > 6 and d > 25.0 and _clear_of_friends(m.side, threat, 7.0):
				mind.shoot_at = threat + Vector3(0.0, 0.7, 0.0)
	else:
		mind.spot = going
	if m.jammed:
		m.reload()
	if mind.target == null and mind.shoot_at == Vector3.INF and m.rounds_left() < int(m.arm()["magazine"]) * 0.45:
		m.reload()

## Up when there is something to see over his cover, down when there isn't.
func _firing_stance(mind: Mind) -> float:
	var m := mind.man
	if mind.post_stance > 0.0 and mind.post != Vector3.INF and m.pos.distance_to(mind.post) < 1.6:
		# Duck now and then
		return mind.post_stance if m.suppression < 0.45 or mind.peek > 0.0 else 0.3
	if not mind.facts["in_contact"]:
		return Rifleman.CROUCHED
	var look := (mind.target.head_at() if mind.target != null else _believed(mind) + Vector3(0.0, 1.0, 0.0))
	for h in [Rifleman.LYING, Rifleman.CROUCHED, 0.75, Rifleman.STANDING]:
		var from := m.pos + Vector3(0.0, lerpf(Rifleman.EYE_M[0], Rifleman.EYE_M[1], h * 2.0) if h < 0.5 else lerpf(Rifleman.EYE_M[1], Rifleman.EYE_M[2], h * 2.0 - 1.0), 0.0)
		if fight.ground.sight(from, look) > 0.25:
			return h
	return Rifleman.CROUCHED

func _clear_of_friends(side: String, at: Vector3, r: float) -> bool:
	for m in fight.men:
		if m.side == side and not m.dead and m.pos.distance_to(at) < r:
			return false
	return true

func _aim_throw(mind: Mind, what: String, at: Vector3) -> void:
	var m := mind.man
	if m.busy() or int(m.stores[what]) <= 0:
		return
	var to := at - m.pos
	m.yaw = atan2(-to.x, -to.z)
	m.pitch = 0.35
	var d := Vector2(to.x, to.z).length()
	m.throw(what, (sqrt(maxf(1.0, d) * SmallArms.G / sin(2.0 * (0.35 + 0.22))) / lerpf(0.65, 1.0, smoothstep(0.0, 0.5, m.stance)) - 5.0) / 14.0)

func _casualty(mind: Mind, contact: bool) -> Rifleman:
	var m := mind.man
	var reach := 70.0 if m.kit == "medic" else (22.0 if not contact else 6.0)
	var best: Rifleman = null
	if int(m.stores["bandage"]) <= 1 and m.kit != "medic":
		return null
	for mate in fight.men:
		if mate.side != m.side or mate.dead or mate == m or not (mate.out or (mate.player and mate.bleeding() > 0.006 and m.kit == "medic")):
			continue
		if mate.bleeding() <= 0.0 and not (m.kit == "medic" and (int(m.stores["saline"]) > 0 and mate.blood < 0.8 or int(m.stores["morphine"]) > 0 and mate.shock > 0.35)):
			continue
		var d := mate.pos.distance_to(m.pos)
		if d < reach and not _being_helped(mate, m):
			reach = d
			best = mate
	return best

func _being_helped(whom: Rifleman, by: Rifleman) -> bool:
	for m in fight.men:
		if m != by and m.action.get("whom", null) == whom:
			return true
	return false

func _tend(m: Rifleman, whom: Rifleman) -> void:
	if m.busy() or whom == null:
		return
	if whom.bleeding() > 0.0:
		m.care("bandage", whom)
	elif whom.blood < 0.8 and int(m.stores["saline"]) > 0:
		m.care("saline", whom)
	elif int(m.stores["morphine"]) > 0:
		m.care("morphine", whom)

# ------------------------------------------------------------------ where to go

func _give_post(mind: Mind) -> void:
	var used: Array = []
	for other in minds.values():
		if other != mind and other.post != Vector3.INF and other.man.fit():
			used.append(other.post)
	var best := -INF
	for p in fight.ground.posts:
		if used.any(func(u: Vector3) -> bool: return u.distance_to(p["pos"]) < 1.5):
			continue
		var worth: float = float(p["worth"]) * 20.0 - mind.man.pos.distance_to(p["pos"])
		if worth > best:
			best = worth
			mind.post = p["pos"]
			mind.post_stance = p["stance"]
			mind.face = p["face"]
	if mind.post == Vector3.INF:
		mind.post = _hide_near(mind, fight.ground.middle, 30.0)
		mind.post_stance = 0.0

## Whether he goes on digging: until he is shot at, or the enemy he knows of is near. After that not before all is quiet.
func _keeps_digging(mind: Mind, threat: Vector3) -> bool:
	if mind.work.is_empty() or not mind.order.is_empty():
		return false
	if threat == Vector3.INF:
		mind.alarmed = mind.man.suppression > 0.1
	elif mind.man.suppression > 0.1 or mind.man.bleeding() > 0.0 or threat.distance_to(mind.man.pos) < DIG_ON_M:
		mind.alarmed = true
	return not mind.alarmed

## The next place his orders send him to, or INF when he should stay.
func _where_to(mind: Mind, contact: bool) -> Vector3:
	var m := mind.man
	match mind.order:
		"follow":
			var lead := fight.player()
			if lead == null:
				return Vector3.INF
			if lead.pos.distance_to(m.pos) < 9.0:
				return Vector3.INF
			return fight.ground.on(Vector2(lead.pos.x, lead.pos.z) + Vector2.from_angle(m.id * 2.4) * 4.5)
		"go":
			if mind.post == Vector3.INF or mind.post.distance_to(mind.order_at) > 14.0:
				mind.post = _hide_near(mind, mind.order_at, 13.0)
				mind.post_stance = 0.0
			return mind.post
		"hold": return Vector3.INF
	var threatened := fight.held > 6.0 or fight.in_place(fight.attackers) > 2
	if m.side == fight.defenders:
		if threatened and m.id % 3 != 0 and m.pos.distance_to(fight.ground.middle) > 20.0:
			return fight.ground.middle # win it back
		if not contact and not mind.work.is_empty() and not mind.alarmed:
			return mind.work["pos"]
		return mind.post
	var place := fight.ground.middle
	if m.pos.distance_to(place) < 18.0:
		if mind.arrived > SEARCH_SEC and fight.held < 1.0 and m.id % 2 == 0:
			# The place is not theirs yet, so somebody is still in it: go and look
			mind.post = _hide_near(mind, place + Vector3.FORWARD.rotated(Vector3.UP, _rng.randf() * TAU) * 24.0, 12.0)
			mind.arrived = 0.0
			return mind.post
		return mind.post if mind.post != Vector3.INF and mind.post.distance_to(place) < 26.0 else _settle(mind, place)
	# On towards the place from cover to cover
	if mind.post == Vector3.INF or m.pos.distance_to(mind.post) < 1.6 and mind.arrived > (3.0 if contact else 0.4):
		mind.post = _next_bound(mind, place)
		mind.post_stance = 0.0
		mind.arrived = 0.0
	return mind.post

func _settle(mind: Mind, place: Vector3) -> Vector3:
	mind.post = _hide_near(mind, place, 24.0)
	mind.post_stance = 0.0
	return mind.post

func _hide_near(mind: Mind, at: Vector3, r: float) -> Vector3:
	var best := Vector3.INF
	var score := -INF
	for i in range(fight.ground.cover.size()):
		var c: Vector3 = fight.ground.cover[i]
		var d := c.distance_to(at)
		if d < r and _free(i, mind):
			var s := -d + _rng.randf() * r * 0.6
			if s > score:
				score = s
				best = c
	if best == Vector3.INF:
		best = fight.ground.on(Vector2(at.x, at.z) + Vector2.from_angle(_rng.randf() * TAU) * r * 0.5)
	return best

func _free(index: int, mind: Mind) -> bool:
	var by: int = _taken.get(index, -1)
	if by < 0 or by == mind.man.id:
		return true
	var other: Mind = minds.get(by)
	return other == null or not other.man.fit() or (other.man.pos.distance_to(fight.ground.cover[index]) > 3.0 and other.post.distance_to(fight.ground.cover[index]) > 1.0)

func _next_bound(mind: Mind, place: Vector3) -> Vector3:
	var m := mind.man
	var to := place - m.pos
	var far := to.length()
	# Teams come at the place from their own side of the road
	var wing := (m.team % 4 - 1.5) * 26.0 * smoothstep(30.0, 90.0, far)
	var aim_at := place + Vector3(wing, 0.0, 0.0)
	var dir := (aim_at - m.pos).normalized()
	var best := -1
	var score := -INF
	for i in range(fight.ground.cover.size()):
		var c: Vector3 = fight.ground.cover[i]
		var off := c - m.pos
		var along := off.dot(dir)
		if along < 6.0 or along > 34.0 or not _free(i, mind):
			continue
		var across := (off - dir * along).length()
		var s := 14.0 - absf(along - 20.0) * 0.7 - across * 0.9 + _rng.randf() * 5.0
		if s > score:
			score = s
			best = i
	if best < 0:
		return fight.ground.on(Vector2(m.pos.x + dir.x * minf(20.0, far), m.pos.z + dir.z * minf(20.0, far)))
	_taken[best] = m.id
	return fight.ground.cover[best]

func _near_cover(mind: Mind, threat: Vector3) -> Vector3:
	var m := mind.man
	var best := Vector3.INF
	var least := 14.0
	for i in range(fight.ground.cover.size()):
		var c: Vector3 = fight.ground.cover[i]
		var d := c.distance_to(m.pos)
		if d < least and _free(i, mind) and (threat == Vector3.INF or not fight.ground.trace(threat + Vector3(0.0, 1.4, 0.0), c + Vector3(0.0, 0.4, 0.0)).is_empty()):
			least = d
			best = c
	return best

# ------------------------------------------------------------------ every frame

func _steer(mind: Mind, dt: float) -> void:
	var m := mind.man
	mind.peek = mind.peek - dt if mind.peek > -2.5 else _rng.randf_range(1.0, 3.0)
	if mind.post != Vector3.INF and m.pos.distance_to(mind.post) < 1.6:
		mind.arrived += dt
	if mind.spot == Vector3.INF:
		m.go = Vector2.ZERO
		return
	if mind.path_to.distance_to(mind.spot) > 1.0 or mind.stuck > 1.6:
		if mind.stuck > 1.6 and m.climb_over(fight.ground):
			mind.stuck = 0.0
			return
		mind.path = fight.ground.way(m.pos, mind.spot)
		mind.path_to = mind.spot
		mind.stuck = 0.0
		if mind.path.is_empty():
			mind.path = PackedVector2Array([Vector2(mind.spot.x, mind.spot.z)])
	var here := Vector2(m.pos.x, m.pos.z)
	while not mind.path.is_empty() and here.distance_to(mind.path[0]) < (0.9 if mind.path.size() > 1 else 0.5):
		mind.path.remove_at(0)
	if mind.path.is_empty():
		m.go = Vector2.ZERO
		mind.spot = Vector3.INF
		return
	m.go = (mind.path[0] - here).normalized()
	# Keep a little apart
	for other in fight.men:
		if other != m and not other.dead and absf(other.pos.x - m.pos.x) < 1.1 and absf(other.pos.z - m.pos.z) < 1.1:
			m.go += (here - Vector2(other.pos.x, other.pos.z)) * 0.5
	m.go = m.go.limit_length(1.0)
	mind.stuck = mind.stuck + dt if Vector2(m.vel.x, m.vel.z).length() < 0.35 and not m.busy() else 0.0

func _point(mind: Mind, dt: float) -> void:
	var m := mind.man
	m.trigger = false
	var at := Vector3.INF
	if mind.target != null and mind.target.fit():
		at = mind.target.body()[1].lerp(mind.target.body()[2], 0.35)
		var clear := fight.ground.sight(m.eye(), at)
		var shows := FightAir.MAN_M * lerpf(0.25, 1.0, mind.target.stance)
		if clear <= 0.0:
			at = mind.target.head_at()
			clear = fight.ground.sight(m.eye(), at)
			shows = HEAD_M
		mind.clarity = clarity(m, at, clear, shows)
		at = _where_he_thinks(mind, at, dt)
	elif mind.shoot_at != Vector3.INF:
		at = mind.shoot_at
	mind.pause -= dt
	if at == Vector3.INF or m.sprint and m.go.length() > 0.1:
		m.want_aim = false
		mind.error = Vector2(_rng.randfn(0.0, ERROR_START), _rng.randfn(0.0, ERROR_START * 0.6))
		var look := Vector3.ZERO
		if m.go.length() > 0.1:
			look = Vector3(m.go.x, 0.0, m.go.y)
		elif m.digging:
			_turn(m, atan2(-mind.work["face"].x, -mind.work["face"].z), 0.0, dt, 0.6)
			return
		else:
			var threat := _believed(mind)
			look = threat - m.pos if threat != Vector3.INF else (mind.face if mind.face != Vector3.ZERO else (fight.ground.middle - m.pos if m.side == fight.attackers else Vector3(0.0, 0.0, 1.0)))
			look = look.normalized().rotated(Vector3.UP, sin(fight.time * 0.5 + m.id) * 0.5)
		_turn(m, atan2(-look.x, -look.z), 0.0, dt, 0.6)
		return
	m.want_aim = true
	m.take_in_hand(0)
	var to := at - m.eye()
	var far := to.length()
	mind.error *= exp(-dt / (SETTLE_SEC * (1.0 + 0.8 * m.nerves()) * lerpf(2.2, 1.0, mind.clarity)))
	var least := ERROR_LEAST * (1.0 + m.nerves())
	var wander := Vector2(sin(fight.time * 1.7 + m.id), sin(fight.time * 2.3 + m.id * 1.7)) * least
	var g := m.gun()
	var lift := SmallArms.zero_angle(g["id"], snappedf(clampf(far * (1.0 + mind.eye_for_range * lerpf(2.0, 1.0, mind.clarity)), 20.0, 600.0), 10.0)) - SmallArms.zero_angle(g["id"], g["zero"])
	var yaw := atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length()) + lift
	_turn(m, yaw + mind.error.x + wander.x, pitch + mind.error.y + wander.y - m.recoil.y * 0.5, dt, 1.0)
	m.pull_in(-m.ride) # he holds it down, as the player does with the mouse
	if m.rounds_left() == 0 or m.jammed:
		m.reload()
		return
	if m.busy() or m.aim < 0.75:
		return
	if m.kit == "machine_gunner" and not m.rested:
		m.rested = m.can_rest(fight.ground)
	if mind.pull_left > 0.0:
		mind.pull_left -= dt
		m.trigger = true
		return
	if mind.pause > 0.0:
		return
	var line := m.sight_line()
	var width := 0.35 / maxf(far, 1.0) + 0.004 + (0.03 if mind.target == null else 0.0)
	if line.angle_to(to.normalized().rotated(m.right(), lift)) > width or _friend_in_line(m, line, far):
		return
	var modes: Array = m.arm()["modes"]
	var close := far < 45.0
	g["mode"] = modes.size() - 1 if close or m.kit == "machine_gunner" else 0
	var auto: bool = modes[g["mode"]] == "auto"
	mind.pull_left = (_rng.randf_range(0.35, 0.8) if m.kit == "machine_gunner" else _rng.randf_range(0.2, 0.4)) if auto else 0.03
	mind.pause = _rng.randf_range(0.7, 1.5) if auto else _rng.randf_range(0.35, 0.8) + far * 0.004
	mind.pause *= 2.2 if mind.target == null else lerpf(1.8, 1.0, mind.clarity)

## How well this man makes out what he aims at. The enemy is bound by the same leaves, smoke, dust, haze,
## light and distance as the player's own eyes, and keeps his head down under fire (D12).
func clarity(m: Rifleman, at: Vector3, clear: float, shows: float) -> float:
	var air := fight.ground.air
	var zoom: float = m.arm().get("zoom", 1.0) if m.aim > 0.5 else 1.0
	return FightAir.made_out(air.contrast(m.eye(), at, clear), shows, m.eye().distance_to(at), zoom) * (1.0 - 0.5 * m.suppression)

## Where he aims: beside a man he can hardly see, ahead of one who runs, and into the wind.
func _where_he_thinks(mind: Mind, at: Vector3, dt: float) -> Vector3:
	var m := mind.man
	mind.guess_left -= dt
	if mind.guess_left <= 0.0:
		mind.guess_left = GUESS_SEC * _rng.randf_range(0.6, 1.4)
		mind.next_guess = Vector2(_rng.randfn(0.0, 1.0), _rng.randfn(0.0, 0.5)) * GUESS_M
	var dim := 1.0 - mind.clarity
	mind.guess = mind.guess.lerp(mind.next_guess * dim * dim, minf(1.0, dt * 3.0))
	var to := at - m.eye()
	var far := to.length()
	var side := Vector3(-to.z, 0.0, to.x).normalized()
	at += side * mind.guess.x + Vector3.UP * mind.guess.y
	at += mind.target.vel * SmallArms.flight_sec(m.gun()["id"], far) * lerpf(0.5, 1.0, mind.clarity)
	return at - side * fight.ground.air.wind.dot(side) * SmallArms.off_by_wind(m.gun()["id"], far) * mind.eye_for_wind

func _turn(m: Rifleman, yaw: float, pitch: float, dt: float, haste: float) -> void:
	var step_rad := TURN_RAD * haste * dt
	m.yaw = wrapf(m.yaw + clampf(wrapf(yaw - m.yaw, -PI, PI) * minf(1.0, dt * 12.0), -step_rad, step_rad), -PI, PI)
	m.pitch = clampf(m.pitch + clampf((pitch - m.pitch) * minf(1.0, dt * 12.0), -step_rad, step_rad), -1.3, 1.3)

func _friend_in_line(m: Rifleman, line: Vector3, far: float) -> bool:
	for mate in fight.men:
		if mate == m or mate.side != m.side or mate.dead:
			continue
		var to := mate.pos + Vector3(0.0, 0.9, 0.0) - m.eye()
		var along := to.dot(line)
		if along > 0.5 and along < far and (to - line * along).length() < 0.9:
			return true
	return false

# ------------------------------------------------------------------ the player's word (D3)

## "follow", "go" with a place, "hold", or "" to let them get on with it. Returns how many heard it.
func order(lead: Rifleman, what: String, at: Vector3 = Vector3.ZERO) -> int:
	var n := 0
	for m in fight.men:
		if m.side != lead.side or m == lead or not m.fit() or m.pos.distance_to(lead.pos) > 32.0:
			continue
		var mind := mind_of(m)
		if not what.is_empty() and m.team != lead.team and m.pos.distance_to(lead.pos) > 14.0:
			continue
		mind.order = what
		mind.order_at = at
		if what != "hold":
			mind.post = Vector3.INF
			mind.arrived = 99.0
		if what.is_empty() and m.side == fight.defenders:
			_give_post(mind)
		n += 1
	return n

## For the inspector (D19).
func describe(m: Rifleman) -> String:
	if m.player:
		return "%d PLAYER" % m.id
	if not minds.has(m.id):
		return "%d no thoughts yet" % m.id
	var mind: Mind = minds[m.id]
	return "%d %s %s | Goal: %s | Plan: %s | Blocked: %s | makes out %d%% supp %.2f blood %.2f rounds %d" % [m.id, m.side, m.kit, mind.goal, " -> ".join(mind.plan) if not mind.plan.is_empty() else "none", ", ".join(mind.blocked) if not mind.blocked.is_empty() else "none", roundi(mind.clarity * 100.0) if mind.target != null else 0, m.suppression, m.blood, m.rounds_left()]
