class_name FightSound
extends SoundBank
## The sound of a firefight. Reports travel at 343 m/s, a near bullet cracks before its rifle is heard
## (D14), and walls, distance and a stunned ear take the edge off. There is no steady background noise.
## A shot is two recordings, the bang and the land's answer: a burst bangs many times, but its echo is
## started afresh with every round and rolls out once.

const NEAR_M: float = 70.0 ## Up to here a shot is all bang, from FAR_M on it is what is left across the fields.
const FAR_M: float = 220.0
const HITS_HEARD_M: float = 70.0
const TURN_SHARE: float = 0.7 ## assumption: how much of the real difference between front and rear is played, since distance is shown shortened too.
const CRACK_M: float = 3.0 ## A crack this far from the path is played as recorded.
const CRACK_LEAST: float = 0.05 ## Fainter ones are left out.
const FADE_DB_SEC: float = 420.0 ## How fast an echo makes way for the next.
const GROUND: Array[String] = ["step_field", "step_road", "step_road", "step_mud"] ## By FightGround.mark.
## What a reload sounds like and when, as a share of its time. HeldWeapon shows the same moments.
const RELOAD: Array = [["out", 0.13], ["pouch", 0.34], ["in", 0.60], ["bolt", 0.76]]
const FOLEY_DB: float = -14.0 ## assumption: clear in a quiet moment, gone under fire
const HERE: Array[String] = ["cloth", "dig", "smoke", "weapon_up", "weapon_down", "weapon_rattle", "weapon_rest", "pouch", "get_down", "brass", "belt", "crack", "grenade_impact", "hit_earth", "hit_stone", "hit_wood", "hit_body", "hit_steel", "step_field", "step_road", "step_mud"]

var fight: Firefight
var ear := Vector3.ZERO
var deafened: float = 0.0 ## Falls back to 0 by itself after a close blast.
var indoors: bool = false ## A roof over the listener.
var _coming: Array[Dictionary] = []
var _echo_of: Dictionary = {} ## id of a man -> the player his last echo is on
var _making_way: Array[Node] = []
var _look_up: float = 0.0
var _was: Dictionary = {} ## What the player's man was doing a moment ago.
var _rattled: float = 0.0

func _open() -> void:
	for kind in HERE:
		fetch(kind)
	for id in SmallArms.book()["arms"]:
		for part in ["own", "own_echo", "near", "side", "rear", "near_echo", "far"]:
			fetch("%s_%s" % [SmallArms.arm(id)["report"], part])
	for set in ["rifle_west", "rifle_east", "pistol_west"]:
		for part in ["out", "in", "bolt", "empty", "action"]:
			fetch("%s_%s" % [set, part])
	for set in ["rifle_west", "rifle_east"]:
		fetch(set + "_switch")

func watch(p_fight: Firefight) -> void:
	fight = p_fight
	fight.shot.connect(_on_shot)
	fight.struck.connect(_on_struck)
	fight.burst.connect(_on_burst)
	fight.did.connect(_on_did)

func _process(delta: float) -> void:
	deafened = maxf(0.0, deafened - delta * 0.28)
	_look_up -= delta
	if _look_up <= 0.0 and fight != null:
		_look_up = 0.25
		indoors = not fight.ground.trace(ear, ear + Vector3.UP * 5.0).is_empty()
	if fight != null:
		_handle(fight.player(), delta)
	for p in _making_way:
		p.volume_db -= FADE_DB_SEC * delta
		if p.volume_db < -60.0:
			p.stop()
	_making_way = _making_way.filter(func(p: Node) -> bool: return p.playing)
	var waiting: Array[Dictionary] = []
	for s in _coming:
		s["wait"] = float(s["wait"]) - delta
		if float(s["wait"]) > 0.0:
			waiting.append(s)
		else:
			_play_at(s)
	_coming = waiting

## Sends a sound off from a place; it is heard when it gets here. `echo_of` is whose shot this is the echo of.
func send(kind: String, at: Vector3, loud: float, pitch: float = 1.0, late: float = -1.0, echo_of: int = -1) -> void:
	if _coming.size() > 140 or loud < 0.004:
		return
	var far := ear.distance_to(at)
	var hz := air_hz(far)
	if far > 6.0 and fight != null and not fight.ground.trace(at, ear).is_empty():
		hz *= 0.5
		loud *= 0.72
	_coming.append({"kind": kind, "at": at, "gain": loud, "hz": hz, "pitch": pitch, "echo_of": echo_of, "wait": far / AudioAcoustics.SPEED_OF_SOUND_MPS if late < 0.0 else late})

static func air_hz(far: float) -> float:
	return clampf(22000.0 / (1.0 + far * 0.006), 1200.0, 22000.0)

func _play_at(s: Dictionary) -> void:
	if s.has("only_while"): # his own hands: nothing is heard of a reload he broke off
		if not is_same((s["who"] as Rifleman).action, s["only_while"]):
			return
		if (s["who"] as Rifleman).player:
			play_local(s["kind"], s["db"], s["pitch"], _here())
			return
	var gain: float = s["gain"] * (1.0 - 0.6 * minf(1.0, deafened))
	if gain < 0.004:
		return
	var v := _play_world(s["kind"], s["at"], gain, float(s["hz"]) * (1.0 - 0.7 * minf(1.0, deafened)), s["pitch"])
	if int(s.get("echo_of", -1)) >= 0 and v != null:
		_new_echo(s["echo_of"], v)

func _new_echo(whose: int, now: Node) -> void:
	var before: Node = _echo_of.get(whose)
	if before != null and before.playing:
		_making_way.append(before)
	_echo_of[whose] = now

func _free_voice() -> AudioStreamPlayer3D:
	var v := super()
	_let_go(v)
	return v

## A voice that was given to something else is nobody's echo any more.
func _let_go(voice: Node) -> void:
	_making_way.erase(voice)
	for id in _echo_of.keys():
		if _echo_of[id] == voice:
			_echo_of.erase(id)

func play_local(kind: String, volume_db: float = -8.0, pitch: float = 1.0, bus: StringName = &"Master") -> AudioStreamPlayer:
	var p := super(kind, volume_db, pitch, bus)
	if p != null:
		_let_go(p)
	return p

func _here() -> StringName:
	return &"Room" if indoors else (&"Air1" if deafened > 0.55 else &"Master")

func _on_shot(who: Rifleman, from: Vector3, dir: Vector3) -> void:
	var set: String = who.arm()["report"]
	var pitch: float = who.arm()["sound"]
	if who.player:
		play_local(set + "_own", 0.0, pitch, _here())
		var echo := play_local(set + "_own_echo", 0.0 if not indoors else -9.0, pitch)
		if echo != null:
			_new_echo(who.id, echo)
		play_local(parts_of(who) + "_action", -7.0, pitch, _here())
		if fight.ground.mark(who.pos.x, who.pos.z) in [1, 2]: # only a hard floor rings
			_coming.append({"kind": "brass", "at": who.pos + Vector3(randf_range(0.4, 1.2), 0.0, 0.0).rotated(Vector3.UP, who.yaw), "gain": 0.09, "hz": 20000.0, "pitch": randf_range(0.92, 1.08), "wait": randf_range(0.45, 0.62)})
		return
	var far := ear.distance_to(from)
	_crack(who, from, dir)
	pitch *= 1.0 + 0.02 * sin(who.id * 2.4) # assumption: no two weapons are quite alike
	var angle := GunshotAcoustics.off_axis(from, dir, ear)
	var land := others_gain(far) # the echo comes from all round, whichever way he shoots
	var loud := land * db_to_linear(GunshotAcoustics.blast_db(who.arm()["kind"], angle) * TURN_SHARE)
	var bang := 1.0 - smoothstep(NEAR_M, FAR_M, far)
	if bang > 0.0:
		send(set + "_" + heard_from(angle), from, loud * sqrt(bang), pitch)
		send(set + "_near_echo", from, land * sqrt(bang), pitch, -1.0, who.id)
	if bang < 1.0:
		send(set + "_far", from, loud * sqrt(1.0 - bang), pitch, -1.0, who.id if bang <= 0.0 else -1)

## Your own rifle is by far the loudest thing in your ears, so everybody else's starts well below it.
## assumption: by ear a real one 30 m off is some 25 dB down; 9 dB keeps far fights audible on speakers.
static func others_gain(far: float) -> float:
	return 0.55 / pow(1.0 + far / 40.0, 0.8)

## Which microphone's recording fits: in front of the muzzle, beside it or behind the shooter.
static func heard_from(angle: float) -> String:
	return "near" if angle < 60.0 else ("side" if angle < 125.0 else "rear")

## The bullet's own crack. Only those ahead of the muzzle get it, whoever it was meant for.
func _crack(who: Rifleman, from: Vector3, dir: Vector3) -> void:
	if dir.dot(ear - from) <= 0.0:
		return
	var stop := fight.ground.trace(from, from + dir * 400.0) # the fields end before that
	var c := GunshotAcoustics.crack(who.gun()["id"], from, dir, ear, from.distance_to(stop["pos"]) if not stop.is_empty() else 400.0)
	if c.is_empty():
		return
	var usual := _usual_crack()
	# assumption: half of the real fall-off in decibels, as with the blast
	var loud := minf(1.1, 0.6 * sqrt(float(c["pascal"]) / float(usual["pascal"])))
	if loud > CRACK_LEAST:
		# It spreads as it goes, so near the path it snaps and far from it it claps
		send("crack", c["source"], loud, clampf(float(usual["seconds"]) / float(c["seconds"]), 0.55, 1.35), float(c["delay"]))

## The one the recordings are taken to be: 5.56 mm at the muzzle's speed, CRACK_M from the path.
static func _usual_crack() -> Dictionary:
	var b: Dictionary = SmallArms.cartridge("rifle_west")
	var mach := float(SmallArms.arm("rifle_west")["speed"]) / GunshotAcoustics.C
	return {"pascal": GunshotAcoustics.peak(mach, CRACK_M, float(b["bore_mm"]) * 0.001, float(b["bullet_mm"]) * 0.001),
		"seconds": GunshotAcoustics.length(mach, CRACK_M, float(b["bore_mm"]) * 0.001, float(b["bullet_mm"]) * 0.001)}

func _on_struck(at: Vector3, _normal: Vector3, material: String) -> void:
	var far := ear.distance_to(at)
	if far < HITS_HEARD_M and material != "leaf":
		send("hit_" + material, at, 0.55 / (1.0 + far * 0.12), randf_range(0.92, 1.1))

func _on_burst(at: Vector3, kind: String) -> void:
	var far := ear.distance_to(at)
	if kind == "smoke":
		send("smoke", at, 0.6 / (1.0 + far * 0.08))
		return
	send("grenade_impact", at, 1.3 / (1.0 + far * 0.010))
	if far < 14.0:
		deafened = maxf(deafened, 1.0 - far / 16.0)

## Which weapon's working parts to use.
static func parts_of(who: Rifleman) -> String:
	var a := who.arm()
	return "pistol_west" if a["kind"] == "pistol" else ("rifle_east" if String(a["report"]).ends_with("east") else "rifle_west")

func _reload(who: Rifleman) -> void:
	var total := float(who.action["total"])
	for step in RELOAD:
		if step[0] == "bolt" and who.gun()["chamber"]:
			continue
		var far := ear.distance_to(who.pos)
		var kind: String = "%s_%s" % [parts_of(who), step[0]]
		if step[0] == "pouch":
			kind = "belt" if who.arm()["kind"] == "machine_gun" else "pouch"
		_coming.append({"kind": kind, "at": who.eye(), "gain": 0.4 / (1.0 + far * 0.25), "db": -5.0, "hz": air_hz(far), "pitch": who.arm()["sound"],
			"wait": total * float(step[1]), "who": who, "only_while": who.action})

## The weapon in the player's own hands: brought up, let down, turned, set on something, carried at a run.
func _handle(m: Rifleman, delta: float) -> void:
	if m == null or not m.fit():
		_was = {}
		return
	var now := {"id": m.id, "up": m.aim > (0.6 if _was.get("up", false) else 0.05), "rested": m.rested, "low": roundi(m.stance * 2.0), "hasty": m.hasty(), "yaw": m.yaw}
	_rattled -= delta
	if _was.get("id", -1) == m.id:
		if now["up"] != _was["up"]:
			play_local("weapon_up" if now["up"] else "weapon_down", FOLEY_DB, 1.0, _here())
		if now["rested"] and not _was["rested"]:
			play_local("weapon_rest", FOLEY_DB + 1.0, 1.0, _here())
		if now["low"] != _was["low"]:
			play_local("get_down", FOLEY_DB + (2.0 if int(now["low"]) == 0 else -2.0), 1.0, _here())
		if now["hasty"] and not _was["hasty"]:
			play_local("weapon_down", FOLEY_DB + 2.0, 1.1, _here())
		# assumption: a turn of 200 degrees a second shakes it
		if _rattled <= 0.0 and delta > 0.0 and absf(wrapf(m.yaw - float(_was["yaw"]), -PI, PI)) / delta > deg_to_rad(200.0):
			_rattled = 0.45
			play_local("weapon_rattle", FOLEY_DB - 5.0, 1.0, _here())
	_was = now

func _step_on(p: Vector3) -> String:
	return GROUND[clampi(fight.ground.mark(p.x, p.z), 0, GROUND.size() - 1)]

func _on_did(who: Rifleman, event: Array) -> void:
	if who == null: # a grenade on its way
		var at: Vector3 = event[1]
		send("hit_steel" if fight.ground.mark(at.x, at.z) in [1, 2] else _step_on(at), at, 0.4 / (1.0 + ear.distance_to(at) * 0.12))
		return
	if who.player:
		match event[0]:
			"step":
				var pace := clampf(float(event[1]) / 5.0, 0.0, 1.0)
				play_local(_step_on(who.pos), lerpf(-27.0, -15.0, pace), 1.0, _here())
				# What he carries shifts about, more so when he runs
				play_local("weapon_rattle", lerpf(-34.0, -20.0, pace), 1.0, _here())
				if pace > 0.75:
					play_local("cloth", -25.0, 1.2, _here())
			"reload": _reload(who)
			"draw":
				play_local("cloth", -15.0, 1.0, _here())
				play_local("weapon_up", FOLEY_DB + 3.0, 0.95, _here())
			"climb", "care": play_local("cloth", -15.0, 1.0, _here())
			"throw": play_local("cloth", -15.0, 1.3, _here())
			"click": play_local(parts_of(who) + "_switch", -16.0, 1.0, _here())
			"empty": play_local(parts_of(who) + "_empty", -9.0, 1.0, _here())
			"land":
				play_local(_step_on(who.pos), -9.0, 0.8, _here())
				play_local("cloth", -14.0, 0.9, _here())
		return
	var far := ear.distance_to(who.pos)
	if event[0] == "step" and far < 25.0:
		send(_step_on(who.pos), who.pos, 0.30 / (1.0 + far * 0.25))
	elif event[0] == "reload" and far < 18.0:
		_reload(who)
