class_name Rifleman
extends RefCounted
## One soldier on the ground: his body, his wounds, his weapon and how steadily he holds it. The player
## and the AI drive the same record through the same orders, so every rule here binds both (D3, D10).

const EYE_M: Array[float] = [0.30, 1.08, 1.62] ## lying, crouched, standing
const TALL_M: Array[float] = [0.45, 1.25, 1.78]
const LYING: float = 0.0
const CROUCHED: float = 0.5
const STANDING: float = 1.0

# Speeds and stamina follow the game Squad: timed runs in the Squad Academy stamina guide, as worked out in
# https://github.com/adriandelicdesouza/squadprob/issues/154, with the changes of its patch 10.4
# (https://patched.gg/games/squad/squad-104-patch-notes: more stamina, 30% less spent on a sprint).
const JOG_MPS: float = 3.0
const SPRINT_MPS: float = 5.0
const TIRED_MPS: float = 3.65 ## A sprint with nothing left. Speed falls gradually once half is gone.
const SPRINT_SEC: float = 43.0 ## From full to empty.
const REFILL_SEC: float = 41.0 ## From empty to full at a walk.
# assumption: the rest of movement and handling is tuned by play, since Squad publishes no numbers for it
const WALK_MPS: float = 1.5
const CROUCH_MPS: float = 2.1
const CROUCH_SPRINT_MPS: float = 3.2
const CRAWL_MPS: float = 0.75
const REFILL_STILL: Array[float] = [2.0, 1.6, 1.25] ## lying, crouched, standing: how much faster than at a walk
const WIND_SEC: float = 0.8 ## Before any of it comes back.
const JUMP_COST: float = 0.08
const CLIMB_COST: float = 0.12
const SWAY_MRAD: Array[float] = [0.8, 2.0, 3.4] ## lying, crouched, standing, rested and settled
const SWAY_MOST: float = 7.0 ## Sway stops growing here, whatever adds up.
const SETTLE_SEC: Array[float] = [0.55, 0.85, 1.25] ## lying, crouched, standing: how fast the weapon calms down
const AIM_SEC: Array[float] = [0.28, 0.33, 0.40] ## lying, crouched, standing, for a rifle without a scope
const FREE_RAD: float = 0.075 ## From the hip the weapon points ahead of his look by up to this.
const FOCUS_SEC: float = 2.0 ## "A couple of seconds": https://www.joinsquad.com/archive/infantry-combat-overhaul-10b70
const BREATH_SEC: float = 8.0
const CALM_SEC: float = 0.6 ## Quiet needed before suppression fades, more the deeper it goes.
const FAINT_BLOOD: float = 0.62 ## Share of his blood at which a man passes out,
const DEAD_BLOOD: float = 0.45 ## and at which he dies.
const BLEED: Dictionary = {"head": 0.007, "torso": 0.011, "arm": 0.005, "leg": 0.008}
# assumption, all of these: how often things go wrong for a fit, rested man with a light load
const JAM_ODDS: Dictionary = {"rifle": 0.0012, "machine_gun": 0.0022, "marksman": 0.0010, "pistol": 0.0016}
const FUMBLE_ODDS: float = 0.02
const LIGHT_KG: float = 20.0 ## Weight carried beyond this tells on him.
const CLEAR_SEC: float = 1.8
const CARE_SEC: Dictionary = {"bandage": 4.0, "tourniquet": 3.0, "morphine": 2.0, "saline": 7.0}
const LEAN_M: float = 0.42
# assumption: by feel. A push is spread over this long, so that nothing in his hands ever starts with a jerk
const KICK_ONSET: float = 0.022
const TWIST_ONSET: float = 0.070
const FRONT_SEC: float = 0.045 ## assumption, all four: how soon the front hand follows a turn,
const REAR_SEC: float = 0.09 ## how long after it the rear sight gets there,
const LEAD_SHARE: float = 0.30 ## how much of a turn shows between the two,
const LEAD_MOST: float = 0.028 ## and the most that does, in radians.
const RIDE_PULL: float = 4.2 ## How firmly his arms bring a weapon that has ridden up back down,
const RIDE_MOST: float = 0.10 ## and how far it can get, in radians.

var id: int = 0
var side: String = "west"
var name: String = ""
var kit: String = "rifleman"
var player: bool = false
var soldier_id: String = "" ## His record in the country war, when he has one.
var team: int = 0

# What he has been told or has decided to do; the AI or the keyboard writes these
var go := Vector2.ZERO ## Across the ground, up to length 1.
var sprint: bool = false
var pace: float = 1.0
var want_stance: float = STANDING
var want_lean: float = 0.0
var want_aim: bool = false
var trigger: bool = false
var digging: bool = false ## At work on the defences, his weapon slung.
var hold_breath: bool = false
var yaw: float = 0.0
var pitch: float = 0.0

# Where that has got him
var pos := Vector3.ZERO ## His feet.
var vel := Vector3.ZERO
var stance: float = STANDING
var lean: float = 0.0
var aim: float = 0.0
var stamina: float = 1.0
var lungs: float = 1.0
var falling: float = 0.0
var rested: bool = false
var suppression: float = 0.0
var action: Dictionary = {} ## {kind, left, total, ...}
var guns: Array[Dictionary] = []
var hand: int = 0
var stores: Dictionary = {} ## Grenades and dressings left.

# His body
var blood: float = 1.0
var wounds: Array[Dictionary] = [] ## {part, at, bleed, dressed, tied, bone, cut, organs, exit}: part is the zone, at one of BodyModel.PARTS
var last_wound: Dictionary = {} ## What the last bullet did: {bone, exit}.
var pain: float = 0.0
var shock: float = 0.0
var dead: bool = false
var out: bool = false ## Unconscious.
var unhurt: bool = false ## Nothing wounds him. Only the dev console sets it.
var last_hit_by: int = -1
var blow := Vector3.ZERO ## What last struck him: which way and how hard it pushes a limp body, in m/s,
var blow_at := Vector3.ZERO ## where it met him,
var blown: bool = false ## whether it was a blast,
var last_part: String = "" ## and what part of him it was,
var last_spot: String = "" ## more exactly.

# How the weapon sits against where he looks, in radians: x to the right, y up
var recoil := Vector2.ZERO
var ride := Vector2.ZERO ## How far a burst has carried it off. His look stays where it is (docs/14).
var lag := Vector2.ZERO
var lead := Vector2.ZERO ## How far the front sight is ahead of the rear one in a turn: his front hand goes first.
var tilt := Vector2.ZERO ## How far the barrel is out of line with the sights. He can wait for it, not pull it down.
var unsettled: float = 0.0 ## 0 with the weapon calm in his shoulder, 1 straight after a run.
var focus: float = 0.0 ## How far holding his breath has steadied him.
var last_shot: float = 99.0
var legless: bool = false ## Shot through the back: he can only drag himself.
var jammed: bool = false ## A stoppage: nothing fires until it is cleared.
var events: Array = []

var _clock: float = 0.0
var _swing := Vector2.ZERO ## Where `lead` is heading,
var _trail := Vector2.ZERO ## and where the rear sight is.
var _posed: bool = false
var _crouched: float = 0.0 ## How the picture has him by now: it takes a moment to get down or up.
var _flat: float = 0.0
var _raised: float = 0.0
var _cycle: float = 0.0
var _burst: int = 0
var _was_down: bool = false
var _jolt := Vector2.ZERO ## Speed of `recoil`,
var _twist := Vector2.ZERO ## of `tilt`,
var _lift := Vector2.ZERO ## and of `ride`.
var _jolt_due := Vector2.ZERO ## What of the last pushes has yet to reach his hands
var _twist_due := Vector2.ZERO
var _lift_due := Vector2.ZERO
var _wander := Vector2.ZERO ## Which way the sights are being thrown; it drifts from shot to shot.
var _winded: float = 0.0
var _no_calm: float = 0.0
var _old_yaw: float = 0.0
var _old_pitch: float = 0.0
var _step: float = 0.0
var _rng := RandomNumberGenerator.new()

func _init(p_id: int, p_side: String, p_kit: String, at: Vector3, seed_value: int = 0) -> void:
	id = p_id
	side = p_side
	pos = at
	_rng.seed = seed_value * 7919 + p_id
	_clock = _rng.randf() * 60.0
	equip(p_kit)

## Gives him the weapons and stores of a job, all full.
func equip(p_kit: String) -> void:
	kit = p_kit
	var k := SmallArms.kit(kit)
	guns = [_issue("%s_%s" % [k["arm"], side]), _issue("pistol_" + side)]
	for what in ["frag", "smoke", "bandage", "tourniquet", "morphine", "saline"]:
		stores[what] = int(k[what])

static func _issue(arm_id: String) -> Dictionary:
	var a := SmallArms.arm(arm_id)
	var full := int(a["magazine"])
	var pouches: Array[int] = []
	for _i in range(int(a["pouches"])):
		pouches.append(full)
	return {"id": arm_id, "mag": full - 1, "chamber": true, "mode": 0, "zero": float(a["zero"]), "pouches": pouches}

# ------------------------------------------------------------------ what others ask of him

func gun() -> Dictionary:
	return guns[hand]

func arm() -> Dictionary:
	return SmallArms.arm(guns[hand]["id"])

func fit() -> bool:
	return not dead and not out

func by_stance(values: Array[float]) -> float:
	return lerpf(values[0], values[1], stance * 2.0) if stance < 0.5 else lerpf(values[1], values[2], stance * 2.0 - 1.0)

func right() -> Vector3:
	return Vector3(cos(yaw), 0.0, -sin(yaw))

func ahead() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))

func eye() -> Vector3:
	return pos + Vector3(0.0, by_stance(EYE_M) - absf(lean) * 0.10, 0.0) + right() * lean * LEAN_M * smoothstep(0.1, 0.5, stance)

func head_at() -> Vector3:
	return body()[0]

## Where every part of him is while he is on his feet, for bullets (HitBody).
func joints() -> PackedVector3Array:
	if not _posed:
		var at := HitBody.posture(self, action.get("kind", "") == "care")
		return HitBody.joints(self, at.x, at.y, _weapon_up(at.y))
	return HitBody.joints(self, _crouched, _flat, _raised)

func _weapon_up(prone: float) -> float:
	var aiming := aim > 0.3 or suppression > 0.2 and go == Vector2.ZERO or last_shot < 3.0
	return 1.0 if aiming else 0.55 * prone

## Follows the picture down and up (SoldierView eases at the same rates).
func _pose(dt: float) -> void:
	var at := HitBody.posture(self, action.get("kind", "") == "care")
	var up := _weapon_up(at.y)
	if not _posed:
		_crouched = at.x
		_flat = at.y
		_raised = up
		_posed = true
	_crouched = lerpf(_crouched, at.x, 1.0 - exp(-7.0 * dt))
	_flat = lerpf(_flat, at.y, 1.0 - exp(-7.0 * dt))
	_raised = lerpf(_raised, up, 1.0 - exp(-9.0 * dt))

## Where his parts are, roughly: [head, neck, hips, feet].
func body() -> Array[Vector3]:
	var f := ahead()
	if not fit():
		return [pos + f * 0.75 + Vector3(0, 0.14, 0), pos + f * 0.5 + Vector3(0, 0.15, 0), pos + Vector3(0, 0.14, 0), pos - f * 0.85 + Vector3(0, 0.1, 0)]
	var at := joints()
	return [at[HitBody.HEAD], at[HitBody.NECK], at[HitBody.HIPS], at[HitBody.L_FOOT].lerp(at[HitBody.R_FOOT], 0.5)]

## Where the barrel points: where he looks, moved by breath, haste and recoil. The round goes there.
func sight_line() -> Vector3:
	var off := off_line() + askew()
	return Basis.from_euler(Vector3(pitch + off.y, yaw - off.x, 0.0)) * Vector3.FORWARD

## Where the rear sight has got to. The front sight is off by `askew` from there.
func askew() -> Vector2:
	return tilt + lead

func off_line() -> Vector2:
	return lag + recoil + ride + sway()

## Slow figure of eight of a weapon held by a breathing man, in radians.
func sway() -> Vector2:
	var size := by_stance(SWAY_MRAD) * 0.001 * unsteadiness()
	return Vector2(sin(_clock * 0.83) + 0.45 * sin(_clock * 1.91 + 1.0), sin(_clock * 1.27 + 0.4) * 0.8 + 0.4 * sin(_clock * 2.6)) * size

func unsteadiness() -> float:
	var tired := 1.0 - stamina
	var k := 1.0 + 3.4 * unsettled + 2.4 * tired * tired + 1.8 * suppression + 1.6 * pain
	k *= lerpf(1.8, 1.0, aim)
	if _limb("arm"):
		k *= 1.6
	if lungs < 0.25 and not holding():
		k *= 1.4
	return minf(k, SWAY_MOST) * (0.22 if rested else 1.0) * lerpf(1.0, 0.35, focus)

## What shakes his hand and his judgement: 0 for a calm man, about 3 at the worst. Whatever else comes
## to weigh on him is added here, and his aim follows.
func nerves() -> float:
	return 2.0 * suppression + pain

func holding() -> bool:
	return hold_breath and lungs > 0.0 and aim > 0.6 and stamina > 0.02

## Running with the weapon held across him: he can neither aim nor fire.
func hasty() -> bool:
	return sprint and Vector2(vel.x, vel.z).length() > 2.4

func busy() -> bool:
	return not action.is_empty()

func load_kg() -> float:
	return float(SmallArms.kit(kit)["load"])

# ------------------------------------------------------------------ orders

func reload() -> bool:
	var g := gun()
	var a := arm()
	if jammed and not busy(): # the same key clears a stoppage
		begin("clear", CLEAR_SEC * (1.35 if _limb("arm") else 1.0) * lerpf(1.3, 1.0, stamina))
		return true
	if busy() or (g["pouches"] as Array).is_empty() or int(g["mag"]) >= int(a["magazine"]):
		return false
	begin("reload", float(a["reload"] if g["chamber"] else a["reload_empty"]) * (1.35 if _limb("arm") else 1.0))
	return true

func change_mode() -> String:
	var g := gun()
	var modes: Array = arm()["modes"]
	g["mode"] = (int(g["mode"]) + 1) % modes.size()
	if modes.size() > 1:
		events.append(["click"])
	return modes[g["mode"]]

func change_zero(steps: int) -> float:
	var g := gun()
	var zeros: Array = arm()["zeros"]
	g["zero"] = float(zeros[clampi(zeros.find(float(g["zero"])) + steps, 0, zeros.size() - 1)])
	return g["zero"]

func take_in_hand(which: int) -> void:
	if which != hand and which < guns.size() and not busy():
		begin("draw", 0.55 if which == 1 else 0.95, {"to": which})

func throw(kind: String, power: float) -> bool:
	if busy() or int(stores[kind]) <= 0:
		return false
	begin("throw", 0.75, {"what": kind, "power": clampf(power, 0.15, 1.0)})
	return true

## Dresses his own wounds, or another man's when `whom` is given. Uses his own stores.
func care(what: String, whom: Rifleman = null) -> String:
	if busy():
		return ""
	var on := whom if whom != null else self
	if int(stores[what]) <= 0:
		return "You have no %s left." % what
	match what:
		"bandage" when on.worst(false).is_empty(): return "Nothing is bleeding."
		"tourniquet" when on.worst(true).is_empty(): return "No arm or leg is bleeding."
		"morphine" when on.pain < 0.1 and not on.out: return "There is no pain to treat."
		"saline" when on.blood > 0.93: return "No need for blood yet."
	begin("care", float(CARE_SEC[what]) * (0.6 if kit == "medic" else 1.0), {"what": what, "whom": on})
	return ""

func climb_over(ground: FightGround) -> bool:
	if busy() or stance < 0.3:
		return false
	var to := ground.climb_from(pos, ahead())
	if to == Vector3.INF:
		return false
	begin("climb", 0.9 + 0.35 * absf(to.y - pos.y), {"from": pos, "to": to})
	_spend(CLIMB_COST)
	return true

## Steadies the weapon on its bipod or on whatever is in front of him.
func rest_weapon(ground: FightGround) -> bool:
	if rested:
		rested = false
		return false
	rested = can_rest(ground)
	return rested

func can_rest(ground: FightGround) -> bool:
	if Vector2(vel.x, vel.z).length() > 0.2 or hand != 0:
		return false
	if stance < 0.1:
		return arm().get("bipod", false) or stance < 0.05
	var low := eye() - Vector3(0.0, 0.30, 0.0)
	return not ground.trace(low, low + ahead() * 0.95).is_empty() and ground.trace(eye(), eye() + ahead() * 0.95).is_empty()

func begin(kind: String, seconds: float, more: Dictionary = {}) -> void:
	action = {"kind": kind, "left": seconds, "total": seconds}
	action.merge(more)
	rested = rested and kind in ["reload", "clear"]
	events.append([kind])

func stop_action() -> void:
	action = {}

# ------------------------------------------------------------------ time

func step(dt: float, ground: FightGround) -> void:
	events.clear()
	_clock += dt * (0.8 + 0.6 * (1.0 - stamina))
	last_shot += dt
	blow *= exp(-dt * 5.0)
	_bleed(dt)
	_no_calm -= dt
	if _no_calm <= 0.0: # the deeper it goes, the longer it takes
		suppression = maxf(0.0, suppression - dt * lerpf(0.34, 0.09, suppression))
	if not fit():
		trigger = false
		aim = 0.0
		vel = Vector3.ZERO
		action = {}
		pos.y = lerpf(pos.y, ground.height(pos.x, pos.z), 1.0 - exp(-8.0 * dt))
		return
	_act(dt, ground)
	_walk(dt, ground)
	_handle(dt)
	_shoot(dt)
	_pose(dt)

func _act(dt: float, ground: FightGround) -> void:
	if action.is_empty():
		return
	action["left"] = float(action["left"]) - dt
	var done := 1.0 - clampf(float(action["left"]) / float(action["total"]), 0.0, 1.0)
	if action["kind"] == "climb":
		var a: Vector3 = action["from"]
		var b: Vector3 = action["to"]
		var lift := maxf(a.y, b.y) + 0.05
		pos = a.lerp(b, smoothstep(0.25, 0.95, done))
		pos.y = lerpf(a.y, lift, smoothstep(0.0, 0.45, done)) if done < 0.6 else lerpf(lift, b.y, smoothstep(0.6, 1.0, done))
	elif action["kind"] == "care" and action["whom"] != self and ((action["whom"] as Rifleman).pos.distance_to(pos) > 2.4 or (action["whom"] as Rifleman).dead):
		action = {}
		return
	if float(action["left"]) > 0.0:
		return
	var a := action
	action = {}
	match a["kind"]:
		"reload": _finish_reload(a)
		"clear": jammed = false
		"draw": hand = a["to"]
		"care": _finish_care(a["what"], a["whom"])
		"throw":
			stores[a["what"]] = int(stores[a["what"]]) - 1
			var dir := Basis.from_euler(Vector3(pitch + 0.22, yaw, 0.0)) * Vector3.FORWARD
			var from := eye() + dir * 0.35 + right() * 0.15
			if not ground.trace(eye(), from).is_empty():
				from = eye()
			events.append(["grenade", a["what"], from, dir * lerpf(5.0, 19.0, a["power"]) * lerpf(0.65, 1.0, smoothstep(0.0, 0.5, stance)) + vel * 0.6])
		"climb": pos = a["to"]

## What wounds, pain, tiredness, weight and fire add to the odds that something goes wrong in his hands.
func clumsiness() -> float:
	return (1.0 if _limb("arm") else 0.0) + 0.4 * pain + 0.35 * (1.0 - stamina) + 0.35 * suppression + maxf(0.0, load_kg() - LIGHT_KG) * 0.02

## A magazine can slip from his fingers, or not seat and have to go in again. Once a reload at most.
func _finish_reload(a: Dictionary) -> void:
	if not a.has("again") and _rng.randf() < minf(0.6, FUMBLE_ODDS + 0.25 * clumsiness()):
		var dropped := _rng.randf() < 0.5
		var share := 0.6 if dropped else 0.35
		var total := float(a["total"])
		action = {"kind": "reload", "left": total * share, "total": total, "again": true} # the picture goes back that far
		events.append(["mag_drop" if dropped else "reseat"])
		return
	_change_magazine()

func stoppage_odds() -> float:
	return float(JAM_ODDS[arm()["kind"]]) * (1.0 + 3.0 * clumsiness())

func _change_magazine() -> void:
	var g := gun()
	var pouches: Array = g["pouches"]
	pouches.sort()
	var fresh: int = pouches.pop_back()
	if int(g["mag"]) > 0: # what is left in it goes back in the pouch
		pouches.append(int(g["mag"]))
	g["mag"] = fresh
	if not g["chamber"] and fresh > 0:
		g["chamber"] = true
		g["mag"] = fresh - 1

func _walk(dt: float, ground: FightGround) -> void:
	if action.get("kind", "") == "climb":
		return
	var slow: bool = action.get("kind", "") in ["care", "reload", "clear"]
	var running := sprint and stance > 0.4 and go.length() > 0.5 and not slow and not _limb("leg")
	# A broken leg will not hold him upright, and with his back shot through he only drags himself
	want_stance = clampf(want_stance, 0.0, LYING if legless else (CROUCHED if broken("leg") else STANDING))
	# Up from the ground takes longer than a crouch
	var rate := 1.0 if minf(stance, want_stance) < 0.4 else 2.2
	var next := move_toward(stance, want_stance, dt * rate * (0.6 if _limb("leg") else 1.0))
	if next < stance or ground.fits(pos, lerpf(0.5, 1.75, next)):
		unsettled = minf(1.0, unsettled + absf(next - stance) * 0.9)
		stance = next
	var fresh := smoothstep(0.0, 0.5, stamina)
	var top := lerpf(WALK_MPS, JOG_MPS, pace)
	if running:
		top = lerpf(TIRED_MPS, SPRINT_MPS, fresh)
		if stance < 0.9:
			top = lerpf(CROUCH_MPS, CROUCH_SPRINT_MPS, fresh)
	elif stance < 0.5:
		top = lerpf(CRAWL_MPS, minf(top, CROUCH_MPS), stance * 2.0)
	else:
		top = lerpf(minf(top, CROUCH_MPS), top, stance * 2.0 - 1.0)
	top *= lerpf(1.0, 0.62, aim) * (0.4 if slow else 1.0) * (0.5 if _limb("leg") else 1.0) * lerpf(1.06, 0.88, clampf((load_kg() - 18.0) / 14.0, 0.0, 1.0)) * (1.0 if running else lerpf(0.85, 1.0, fresh))
	if action.get("kind", "") == "care":
		top = 0.0
	var wish := go.limit_length(1.0) * top
	# Uphill is slower and harder
	var n := ground.normal(pos.x, pos.z)
	var up := -(n.x * wish.x + n.z * wish.y) / maxf(0.3, n.y)
	if wish.length() > 0.1:
		wish *= clampf(1.0 - up / wish.length() * 0.75, 0.35, 1.08)
	var grip := 1.0 - exp(-(9.0 if falling <= 0.0 else 0.6) * dt)
	vel.x = lerpf(vel.x, wish.x, grip)
	vel.z = lerpf(vel.z, wish.y, grip)
	var speed := Vector2(vel.x, vel.z).length()
	if speed > 0.25:
		rested = false
	var weight := load_kg() / 22.0
	_winded -= dt
	if running and speed > 1.0:
		_spend(dt / SPRINT_SEC * weight * (1.0 + maxf(0.0, up / 5.0) * 2.5))
	elif stance < 0.25 and speed > 0.3: # crawling is work too
		_spend(dt / SPRINT_SEC * 0.35 * weight)
	elif _winded <= 0.0:
		stamina += dt / REFILL_SEC * lerpf(by_stance(REFILL_STILL), 1.0, clampf(speed / JOG_MPS, 0.0, 1.0)) * lerpf(0.4, 1.0, blood)
	# Moving shakes the weapon, and it takes a moment to calm down after he stops
	var shaken := 1.0 if running else 0.62 * clampf(speed / JOG_MPS, 0.0, 1.0)
	if shaken > unsettled:
		unsettled = move_toward(unsettled, shaken, dt * 2.5)
	else:
		unsettled = lerpf(shaken, unsettled, exp(-dt / settle_sec()))
	stamina = clampf(stamina, 0.0, lerpf(0.3, 1.0, smoothstep(FAINT_BLOOD, 0.95, blood)) * pow(0.6, holed_lungs()))
	var tall := by_stance(TALL_M)
	var to := ground.push_out(pos + Vector3(vel.x, 0.0, vel.z) * dt, tall)
	var floor_y := ground.floor_at(to)
	var gone := Vector2(to.x - pos.x, to.z - pos.z).length()
	if gone > 0.001 and ground.height(to.x, to.z) - ground.height(pos.x, pos.z) > 2.6 * gone: # too steep to walk
		vel *= 0.3
		to = pos
		floor_y = ground.floor_at(to)
	if pos.y > floor_y + 0.35 or falling > 0.0:
		falling += dt
		vel.y -= SmallArms.G * dt
		to.y = pos.y + vel.y * dt
		if to.y <= floor_y:
			to.y = floor_y
			if vel.y < -7.0: # a drop of two and a half metres and more
				hurt("leg", clampf((-vel.y - 7.0) / 6.0, 0.1, 1.5), -1)
			falling = 0.0
			vel.y = 0.0
			events.append(["land"])
	else:
		to.y = lerpf(pos.y, floor_y, 1.0 - exp(-18.0 * dt))
	pos = to
	_step += speed * dt
	if _step > (1.75 if running else 1.35) and stance > 0.25:
		_step = 0.0
		events.append(["step", speed])

func _spend(share: float) -> void:
	stamina = maxf(0.0, stamina - share)
	_winded = WIND_SEC

## How long the weapon takes to calm down by two thirds: longer when he is spent or it is heavy.
func settle_sec() -> float:
	var heavy := lerpf(0.75, 1.35, clampf(float(arm()["mass"]) / 9.0, 0.0, 1.0))
	return by_stance(SETTLE_SEC) * (0.5 if rested else 1.0) * lerpf(heavy, 1.0, 0.7 if rested else 0.0) * lerpf(2.4, 1.0, smoothstep(0.0, 0.8, stamina)) * (1.0 + 0.6 * suppression)

func jump() -> void:
	if falling <= 0.0 and stance > 0.9 and not busy():
		vel.y = 2.7
		falling = 0.001
		_spend(JUMP_COST)
		unsettled = 1.0
		pos.y += 0.02

func _handle(dt: float) -> void:
	var running := hasty()
	var ready := want_aim and not running and falling <= 0.0 and not busy()
	var a := arm()
	var slow := lerpf(0.75, 1.25, clampf(float(a["mass"]) / 8.0, 0.0, 1.0))
	if a.has("zoom"):
		slow *= 1.3
	if ready and aim <= 0.0: # bringing it up is a movement as well
		unsettled = maxf(unsettled, 0.55 * (0.4 if rested else 1.0))
	aim = move_toward(aim, 1.0 if ready else 0.0, dt / (by_stance(AIM_SEC) * slow * (0.8 if rested else 1.0)))
	lean = move_toward(lean, clampf(want_lean, -1.0, 1.0) if not running else 0.0, dt * 4.5)
	if hold_breath and aim > 0.6:
		lungs = maxf(0.0, lungs - dt / (BREATH_SEC * lerpf(0.4, 1.0, stamina)))
	else:
		lungs = minf(1.0, lungs + dt * 0.28)
	focus = move_toward(focus, 1.0 if holding() else 0.0, dt / (FOCUS_SEC if holding() else 0.5))
	# Aimed, the muzzle trails behind a quick turn and settles after it, more so for long and heavy weapons.
	# From the hip it goes first and his look follows.
	var turned := Vector2(-wrapf(yaw - _old_yaw, -PI, PI), pitch - _old_pitch)
	_old_yaw = yaw
	_old_pitch = pitch
	var heavy := clampf(float(a["mass"]) * float(a["length"]) / 4.0, 0.2, 2.6)
	var shouldered := smoothstep(0.2, 0.8, aim)
	# The look turns first, then his front hand with the muzzle, and the shoulder last, as in the game Bodycam:
	# the front sight runs ahead of the rear one, and the two come back into line when the turn ends.
	_trail = (_trail + turned * lerpf(0.42, -minf(0.45, 0.18 * heavy), shouldered)).limit_length(lerpf(FREE_RAD, 0.05, shouldered))
	_trail *= exp(-dt * lerpf(1.6, 9.0 / sqrt(heavy), shouldered))
	lag = lag.lerp(_trail, 1.0 - exp(-dt / lerpf(0.01, REAR_SEC * sqrt(heavy), shouldered)))
	_swing = (_swing + turned * LEAD_SHARE * sqrt(heavy)).limit_length(LEAD_MOST) * exp(-dt * 7.0)
	lead = lead.lerp(_swing, 1.0 - exp(-dt / FRONT_SEC))
	unsettled = minf(1.0, unsettled + turned.length() * 0.35)
	# Recoil is a spring: the shot sets it moving, his shoulder brings it back without a jerk
	var pull := 15.0 if rested or stance < 0.25 else 12.0
	var now := 1.0 - exp(-dt / KICK_ONSET)
	_jolt += _jolt_due * now + (-recoil * pull * pull - _jolt * 2.0 * pull) * dt
	_jolt_due *= 1.0 - now
	recoil += _jolt * dt
	var back := pull * 0.42
	var slowly := 1.0 - exp(-dt / TWIST_ONSET)
	_twist += _twist_due * slowly + (-tilt * back * back - _twist * 2.0 * back) * dt
	_twist_due *= 1.0 - slowly
	tilt = (tilt + _twist * dt).limit_length(0.05)
	_lift += _lift_due * now + (-ride * RIDE_PULL * RIDE_PULL - _lift * 2.0 * RIDE_PULL) * dt
	_lift_due *= 1.0 - now
	ride = (ride + _lift * dt).limit_length(RIDE_MOST)

## He works against a weapon that has ridden off: `by` is how far he moves it, x to the right, y up.
## Returns what is left over for his look to turn by.
func pull_in(by: Vector2) -> Vector2:
	for axis in range(2):
		if by[axis] * ride[axis] < 0.0:
			var took := minf(absf(by[axis]), absf(ride[axis])) * signf(by[axis])
			ride[axis] += took
			by[axis] -= took
	return by

func _shoot(dt: float) -> void:
	_cycle -= dt
	var pressed := trigger and not _was_down
	_was_down = trigger
	var g := gun()
	if pressed:
		_burst = {"semi": 1, "burst": 3, "auto": 100000}[arm()["modes"][g["mode"]]]
	if not trigger: # letting go breaks off a burst of three as well
		_burst = 0
	if _burst <= 0 or busy() or falling > 0.0 or hasty():
		_cycle = maxf(_cycle, 0.0)
		return
	if jammed:
		if pressed:
			events.append(["click_dead"])
		_burst = 0
		_cycle = maxf(_cycle, 0.0)
		return
	if not g["chamber"]:
		if pressed:
			events.append(["empty"])
		_burst = 0
		_cycle = maxf(_cycle, 0.0)
		return
	while _cycle <= 0.0 and _burst > 0 and g["chamber"] and not jammed:
		_cycle += 60.0 / float(arm()["rpm"])
		_burst -= 1
		_fire()
		if g["chamber"] and _rng.randf() < stoppage_odds():
			jammed = true
			_burst = 0
			events.append(["click_dead"])
	_cycle = maxf(_cycle, 0.0) if _burst <= 0 else _cycle

func _fire() -> void:
	var g := gun()
	var a := arm()
	var line := sight_line()
	var turn := Basis.looking_at(line)
	var loose := float(a["moa"]) * 0.000291 * 0.5 # a group of so many minutes of angle across
	var off := Vector2(_rng.randfn(0.0, loose * 0.6), _rng.randfn(0.0, loose * 0.6))
	var bore := (line + turn.y * (SmallArms.zero_angle(g["id"], g["zero"]) + off.y) + turn.x * off.x).normalized()
	events.append(["shot", eye() - turn.y * SmallArms.SIGHT_OVER_BORE_M, bore])
	last_shot = 0.0
	if int(g["mag"]) > 0:
		g["mag"] = int(g["mag"]) - 1
	else:
		g["chamber"] = false
	# Recoil: the muzzle rises and wanders. A rest or the ground takes most of it.
	var firm: float = by_stance([0.55, 0.80, 1.0]) * (0.30 if rested else 1.0) * lerpf(1.45, 1.0, aim) * lerpf(1.35, 1.0, stamina) * (1.4 if _limb("arm") else 1.0) * (1.0 + 0.35 * unsettled)
	var kick := Vector2(_rng.randfn(0.12, 0.9) * deg_to_rad(float(a["kick"][1])), deg_to_rad(float(a["kick"][0])) * _rng.randf_range(0.8, 1.2)) * firm
	_wander = _wander * 0.6 + Vector2(_rng.randfn(0.0, 0.8), _rng.randfn(0.10, 0.65))
	_push(kick * 0.8, _wander * deg_to_rad(float(a["kick"][0]) * 0.32) * firm)
	_lift_due += kick * 0.75 * RIDE_PULL * 2.718 # the weapon goes up in his hands, and he has to pull it down again
	unsettled = minf(1.0, unsettled + 0.10 * firm)

## Sets the weapon moving. `line` is about how far it gets with the sights in line, `off` how far out of line.
func _push(line: Vector2, off: Vector2) -> void:
	_jolt_due += line * 15.0 * 2.718
	_twist_due += off * 6.3 * 2.718

## A bullet or a burst close by. `hard` 1 pins him down by itself, `lasts` is how many seconds he stays down.
func press(hard: float, lasts: float) -> void:
	suppression = minf(1.0, suppression + hard)
	_no_calm = maxf(_no_calm, CALM_SEC * (1.0 + 2.0 * suppression) * lasts)
	unsettled = minf(1.0, unsettled + hard * 0.8)
	var flinch := minf(0.4, hard) * 0.045 * (0.5 if rested else 1.0) # assumption: 0.3 degrees for a rifle bullet close by
	_push(Vector2(_rng.randfn(0.0, 1.0), _rng.randf_range(-0.4, 1.0)) * flinch, Vector2(_rng.randfn(0.0, 1.0), _rng.randfn(0.0, 1.0)) * flinch * 0.6)

# ------------------------------------------------------------------ wounds

func _limb(part: String) -> bool:
	for w in wounds:
		if w["part"] == part and (not w["dressed"] or w["tied"] or w.get("bone", false)):
			return true
	return false

func worst(limbs: bool) -> Dictionary:
	var found: Dictionary = {}
	for w in wounds:
		if not w["dressed"] and not w["tied"] and float(w["bleed"]) > float(found.get("bleed", 0.0)) and (not limbs or w["part"] in ["arm", "leg"]):
			found = w
	return found

func bleeding() -> float:
	var sum := 0.0
	for w in wounds:
		if not w["dressed"]:
			sum += float(w["bleed"]) * (0.06 if w["tied"] else 1.0)
	return sum

## A wound whose path is not known: a fall, a fragment, the dev console. `hard` is 1 for a rifle bullet at
## close range that stays in the body, and `at` one of BodyModel.PARTS when the caller knows it.
func hurt(part: String, hard: float, by: int, at: String = "") -> void:
	if dead or unhurt:
		return
	if at.is_empty():
		at = BodyModel.somewhere(part, _rng)
	_noted(part, at, by)
	var luck := _rng.randf()
	# assumption: a rifle bullet kills at once in 85 head hits of 100 and 28 chest hits of 100
	if (part == "head" and luck < 0.85 * clampf(hard * 1.4, 0.0, 1.0)) or (part == "torso" and luck < 0.28 * hard) or hard > 2.5:
		_die()
		return
	_add_wound(part, at, hard, {})
	if part == "leg" and at != "foot_l" and at != "foot_r" and hard > 1.0:
		wounds[-1]["bone"] = true # a bad fall
	_taken(hard)

## A bullet that has been followed through him (BodyModel.through): a wound for every part it went through,
## worse the more of its energy stayed there and for what it broke or cut on the way.
func shot_through(path: Array, by: int) -> void:
	if dead or unhurt or path.is_empty():
		return
	var worst_hard := 0.0
	for p in path:
		var part := BodyModel.zone(p["part"])
		# assumption, all of this: 1400 J left in one part is as bad as a wound gets for a rifle at close range
		var hard := clampf(sqrt(float(p["deposit_j"]) / 1400.0), 0.12, 1.6)
		worst_hard = maxf(worst_hard, hard)
		if worst_hard == hard:
			_noted(part, p["part"], by)
		var organs: Array = p["organs"]
		var luck := _rng.randf()
		# assumption: the brain and the spine in the neck kill, the heart nearly always, and any wound of the
		# head or the body may kill by shock alone
		if ("brain" in organs and float(p["deposit_j"]) > 40.0) or ("spine" in organs and p["part"] == "neck") or ("heart" in organs and luck < 0.85) or (part == "head" and luck < 0.35 * hard) or (part == "torso" and luck < 0.08 * hard):
			_noted(part, p["part"], by)
			_die()
			return
		_add_wound(part, p["part"], hard, p)
		if "spine" in organs: # his legs are gone
			legless = true
		_taken(hard)

func _noted(part: String, at: String, by: int) -> void:
	if by >= 0:
		last_hit_by = by
	last_part = part
	last_spot = BodyModel.WORDS[at]

func _add_wound(part: String, at: String, hard: float, path: Dictionary) -> void:
	var organs: Array = path.get("organs", [])
	var bleed := float(BLEED[part]) * float(BodyModel.BLEEDS.get(at, 1.0)) * clampf(hard, 0.15, 2.0) * _rng.randf_range(0.7, 1.3)
	# assumption: what a cut artery and each organ add
	if path.get("cut", false):
		bleed += 0.012
	if "heart" in organs:
		bleed += 0.02
	if "liver" in organs:
		bleed *= 1.8
	if "lung" in organs:
		bleed *= 1.4
	wounds.append({"part": part, "at": at, "bleed": bleed, "dressed": false, "tied": false, "bone": path.get("bone", false), "cut": path.get("cut", false), "organs": organs, "exit": path.get("exit", false)})

func _taken(hard: float) -> void:
	var w: Dictionary = wounds[-1]
	pain = minf(1.0, pain + 0.4 * hard + (0.25 if w["bone"] else 0.0))
	shock += {"head": 0.9, "torso": 0.55, "arm": 0.22, "leg": 0.32}[w["part"]] * hard + (0.2 if w["bone"] else 0.0)
	press(1.0, 1.0)
	_push(Vector2(_rng.randf_range(-0.06, 0.06), _rng.randf_range(-0.05, 0.05)), Vector2.ZERO)
	rested = false
	if shock > 1.0:
		out = true
	stop_action()

## A broken bone in this zone, which no dressing mends.
func broken(zone: String) -> bool:
	return wounds.any(func(w: Dictionary) -> bool: return w["part"] == zone and w.get("bone", false))

## Holes in his lungs, which cost him his wind.
func holed_lungs() -> int:
	return wounds.filter(func(w: Dictionary) -> bool: return "lung" in w.get("organs", [])).size()

## Remembers the push of a bullet or a blast. It has no effect on the fight, only on how he falls.
func shoved(where: Vector3, push: Vector3, by_blast: bool) -> void:
	blow_at = where
	blow = push
	blown = by_blast

func _die() -> void:
	dead = true
	out = false

func _bleed(dt: float) -> void:
	if dead:
		return
	blood -= bleeding() * dt
	if bleeding() <= 0.0:
		blood = minf(1.0, blood + dt * 0.0006)
	shock = maxf(0.0, shock - dt * 0.035)
	pain = maxf(0.12 * minf(3.0, wounds.size()) if bleeding() > 0.0 else 0.0, pain - dt * 0.008)
	if blood < DEAD_BLOOD:
		_die()
	elif blood < FAINT_BLOOD:
		out = true
	elif out and shock < 0.35 and blood > FAINT_BLOOD + 0.04:
		out = false
		want_stance = LYING
		stance = LYING

func _finish_care(what: String, on: Rifleman) -> void:
	stores[what] = int(stores[what]) - 1
	match what:
		"bandage":
			var w := on.worst(false)
			if not w.is_empty():
				w["dressed"] = true
		"tourniquet":
			var w := on.worst(true)
			if not w.is_empty():
				w["tied"] = true
		"morphine":
			on.pain = 0.0
			on.shock *= 0.35
		"saline":
			on.blood = minf(1.0, on.blood + 0.30)
	events.append(["cared", what, on.id])

# ------------------------------------------------------------------ what a man can tell of himself (D16)

func rounds_left() -> int:
	var g := gun()
	return int(g["mag"]) + int(g["chamber"])

func magazine_words() -> String:
	var full := float(gun()["mag"]) / float(arm()["magazine"])
	var words: String = "full" if full > 0.95 else ("nearly full" if full > 0.7 else ("about half" if full > 0.35 else ("nearly empty" if full > 0.0 else "empty")))
	var spare: int = (gun()["pouches"] as Array).size()
	return "Magazine %s. %s" % [words, "No others left." if spare == 0 else ("One more." if spare == 1 else "%d more." % spare)]
