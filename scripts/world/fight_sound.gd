class_name FightSound
extends SoundBank
## The sound of a firefight. Reports travel at 343 m/s, a near bullet cracks before its rifle is heard
## (D14), and walls, distance and a stunned ear take the edge off. There is no steady background noise.
## A shot is two sounds, the bang and the land's answer: a burst bangs many times, but its echo is
## started afresh with every round and rolls out once. Neither is pitched. Somebody else's bang is mixed for
## each shot from its low, middle and high part by distance and aim; the crack is built by CrackSynth.

const RICOCHET_M: float = 110.0 ## A glancing round or a fragment is heard this far.
const DEBRIS_M: float = 45.0
const RING_SHOT_M: float = 2.5 ## Another man's muzzle this near leaves the ears ringing.
const RING_FRAG_M: float = 16.0
const RING_LEAST: float = 0.12
const BANDS: Array[String] = ["low", "mid", "high"] ## Below 160 Hz, up to 1800 Hz, and above.
const REAR_DB: Array[float] = [14.0, 20.0, 10.0] ## Front to rear for a rifle, band by band: GunshotAcoustics [2], the lowest a guess.
const AIR_DB_M: Array[float] = [0.0004, 0.005, 0.029] ## What the air takes a metre at about 100, 1000 and 4000 Hz, 20 C.
const GROUND_DB: float = 6.0 ## assumption: soft ground swallows this much of the middle band by GROUND_M.
const GROUND_M: float = 200.0
const SPREAD_DB: float = 6.0 ## assumption: how much the bang loses against the land's answer by SPREAD_M.
const SPREAD_M: float = 220.0
const AROUND_M: float = 60.0 ## Trees and walls this near the listener send sounds back.
const BACKS: int = 14 ## The strongest of them, for a crack.
const HITS_HEARD_M: float = 70.0
const TURN_SHARE: float = 0.7 ## assumption: how much of the real difference between front and rear is played, since distance is shown shortened too.
const CRACK_M: float = 3.0 ## The distance from the path at which a 5.56 mm crack is as loud as LOUD_CRACK.
const LOUD_CRACK: float = 1.0 ## assumption: it should cut through everything but your own rifle
const WHIZ_ALONE: float = 1.0 ## assumption: a near one without a crack, about as loud as the whiz under one
const CRACK_UP_DB: float = 8.0 ## assumption: at 1 m a rifle's crack then peaks about as high as your own shot.
const BOOM: float = 1.25 ## assumption: set by measurement against your own rifle
const CRACKS_A_FRAME: int = 2 ## Building one takes a few milliseconds; past this the last one is heard again.
const CRACK_LEAST: float = 0.05 ## Fainter ones are left out.
const FADE_DB_SEC: float = 420.0 ## How fast an echo makes way for the next.
const GROUND: Array[String] = ["step_field", "step_road", "step_road", "step_mud"] ## By FightGround.mark.
## What a reload sounds like and when, as a share of its time. HeldWeapon shows the same moments.
const RELOAD: Array = [["out", 0.13], ["pouch", 0.34], ["in", 0.60], ["bolt", 0.76]]
const RELOAD_DB: float = 0.0 ## assumption: your own magazine and bolt, by your ear, are to be heard over a fight
const FOLEY_DB: float = -14.0 ## assumption: clear in a quiet moment, gone under fire
const HERE: Array[String] = ["cloth", "dig", "smoke", "weapon_up", "weapon_down", "weapon_rattle", "weapon_rest", "pouch", "get_down", "brass", "belt", "mag_drop", "ringing", "debris_earth", "debris_stone", "debris_wood", "grenade_impact", "hit_earth", "hit_stone", "hit_wood", "hit_body", "hit_steel", "step_field", "step_road", "step_mud"]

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
var _around: Array = [] ## [place, size] of what stands near the listener
var _around_at := Vector3.INF
var ringing: float = 0.0 ## How loud the ears still ring, 0 to 1; dies with the recording.
var _ring: AudioStreamPlayer
var _rng := RandomNumberGenerator.new()
var _built_in: int = -1
var _built: int = 0
var _last_crack: Dictionary = {} ## By which parts it has, for when too many come in one frame.
var _bounced: Dictionary = {} ## id of a man -> when his bang last came back off something

func _open() -> void:
	for kind in HERE:
		fetch(kind)
	for id in SmallArms.book()["arms"]:
		for part in ["own", "own_echo", "near_echo", "low", "mid", "high"]:
			fetch("%s_%s" % [SmallArms.arm(id)["report"], part])
	for set in ["rifle_west", "rifle_east", "pistol_west"]:
		for part in ["out", "in", "bolt", "empty", "action"]:
			fetch("%s_%s" % [set, part])
	for set in ["rifle_west", "rifle_east"]:
		fetch(set + "_switch")

func watch(p_fight: Firefight) -> void:
	CrackSynth.warm() # not on the first shot
	fight = p_fight
	fight.shot.connect(_on_shot)
	fight.struck.connect(_on_struck)
	fight.skipped.connect(_on_skipped)
	fight.pierced.connect(_on_pierced)
	fight.burst.connect(_on_burst)
	fight.did.connect(_on_did)

func _process(delta: float) -> void:
	deafened = maxf(0.0, deafened - delta * 0.28)
	ringing *= exp(-delta / 1.3) # as the recording itself does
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
## A `made` sound was built for this one shot; what the air takes of it is in it already.
func send(kind: String, at: Vector3, loud: float, pitch: float = 1.0, late: float = -1.0, echo_of: int = -1, made: AudioStream = null) -> void:
	if _coming.size() > 140 or loud < 0.004:
		return
	var far := ear.distance_to(at)
	var hz := air_hz(far) if made == null else OPEN_HZ
	if far > 6.0 and fight != null and not fight.ground.trace(at, ear).is_empty():
		hz = minf(hz, air_hz(far)) * 0.5
		loud *= 0.72
	_coming.append({"kind": kind, "at": at, "gain": loud, "hz": hz, "pitch": pitch, "echo_of": echo_of, "made": made, "wait": far / AudioAcoustics.SPEED_OF_SOUND_MPS if late < 0.0 else late})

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
	var v := _play_world(s["kind"], s["at"], gain, float(s["hz"]) * (1.0 - 0.7 * minf(1.0, deafened)), s["pitch"], s.get("made"))
	if s["kind"] == "crack" and v != null: # the same sound, only turned up
		v.max_db = 12.0
		v.volume_db += CRACK_UP_DB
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
	var tilt: float = (1.0 - float(who.arm()["sound"])) * 30.0 # a heavier gun on the same cartridge booms more
	if who.player:
		var bang := play_local(set + "_own", 0.0, 1.0, _here())
		if bang != null:
			bang.pitch_scale = 1.0
		var echo := play_local(set + "_own_echo", 0.0 if not indoors else -9.0)
		if echo != null:
			echo.pitch_scale = 1.0
			_new_echo(who.id, echo)
		play_local(parts_of(who) + "_action", -7.0, 1.0, _here())
		if fight.ground.mark(who.pos.x, who.pos.z) in [1, 2]: # only a hard floor rings
			_coming.append({"kind": "brass", "at": who.pos + Vector3(randf_range(0.4, 1.2), 0.0, 0.0).rotated(Vector3.UP, who.yaw), "gain": 0.09, "hz": 20000.0, "pitch": randf_range(0.92, 1.08), "wait": randf_range(0.45, 0.62)})
		return
	var far := ear.distance_to(from)
	if far < RING_SHOT_M:
		ring(0.45 * (1.0 - far / RING_SHOT_M) + 0.15)
	_crack(who, from, dir)
	var angle := GunshotAcoustics.off_axis(from, dir, ear)
	var levels := band_db(who.arm()["kind"], angle, far)
	levels[0] += tilt
	levels[2] -= tilt
	var land := others_gain(far) # the echo comes from all round, whichever way he shoots
	var made := _mix(set, levels)
	send(set + "_boom", from, land * BOOM, 1.0, -1.0, -1, made)
	send(set + "_near_echo", from, land, 1.0, -1.0, who.id)
	_bounce(who.id, set, from, land, made)

## How loud the low, middle and high part of a bang are, in dB against what was recorded ahead of the muzzle:
## the aim turns the middle most, the air takes the top, soft ground the middle, and distance the front of it.
static func band_db(kind: String, angle: float, far: float) -> Array:
	var out: Array = []
	var turned := 1.0 if kind != "pistol" else 15.0 / 17.5 # GunshotAcoustics [1]
	for i in range(BANDS.size()):
		var db: float = REAR_DB[i] * turned * (0.5 - angle / 180.0) * TURN_SHARE
		db -= AIR_DB_M[i] * far + SPREAD_DB * smoothstep(0.0, SPREAD_M, far)
		if i == 1:
			db -= GROUND_DB * smoothstep(15.0, GROUND_M, far)
		out.append(db)
	return out

## One bang: a take's three parts, played together at these levels. The air is rough, so no two are alike.
func _mix(set: String, levels: Array) -> AudioStream:
	var parts: Array = BANDS.map(func(b: String) -> AudioStream: return _streams.get("%s_%s" % [set, b]))
	if parts.has(null):
		return null
	var takes: int = (parts[0] as AudioStreamRandomizer).streams_count
	var take := _rng.randi_range(0, takes - 1)
	var out := AudioStreamSynchronized.new()
	out.stream_count = BANDS.size()
	for i in range(BANDS.size()):
		out.set_sync_stream(i, (parts[i] as AudioStreamRandomizer).get_stream(take))
		out.set_sync_stream_volume(i, float(levels[i]) + _rng.randf_range(-1.5, 1.5))
	return out

## The nearest trees and walls to the listener. Looked up again once he has moved.
func _stands_around() -> Array:
	if _around_at.distance_squared_to(ear) > 25.0:
		_around_at = ear
		_around = []
		for tree in fight.ground.trees:
			var at: Vector3 = tree["pos"] + Vector3.UP * float(tree["size"]) * 0.5
			if at.distance_squared_to(ear) < AROUND_M * AROUND_M:
				_around.append([at, float(tree["size"]) * 0.3])
		for box in fight.ground.boxes:
			var half: Vector3 = box["half"]
			if box["mat"] != "leaf" and box["c"].distance_squared_to(ear) < AROUND_M * AROUND_M and half.y > 0.3:
				_around.append([box["c"], maxf(half.x, half.z) * minf(half.y, 2.0)])
	return _around

## A bang thrown back by the biggest thing about: later by the longer way, from its direction, and weaker.
## Once for a burst. assumption: the strength, size against the way from it to the ear.
func _bounce(who: int, set: String, from: Vector3, loud: float, made: AudioStream) -> void:
	if made == null or fight == null or float(_bounced.get(who, -10.0)) > Time.get_ticks_msec() * 0.001 - 0.4:
		return
	var best: Array = []
	var most := 0.05
	for thing in _stands_around():
		var back: float = float(thing[1]) / (float(thing[1]) + (thing[0] as Vector3).distance_to(ear))
		if back > most and (thing[0] as Vector3).distance_to(from) + (thing[0] as Vector3).distance_to(ear) - ear.distance_to(from) > 12.0:
			most = back
			best = thing
	if best.is_empty():
		return
	_bounced[who] = Time.get_ticks_msec() * 0.001
	var way: float = from.distance_to(best[0]) + (best[0] as Vector3).distance_to(ear)
	send(set + "_bounce", best[0], loud * most * 1.5, 1.0, way / AudioAcoustics.SPEED_OF_SOUND_MPS, -1, made)

## Your own rifle is by far the loudest thing in your ears, so everybody else's starts well below it.
## assumption: by ear a real one 30 m off is some 25 dB down; 9 dB keeps far fights audible on speakers.
static func others_gain(far: float) -> float:
	return 0.55 / pow(1.0 + far / 40.0, 0.8)

## The bullet's own crack. Only those ahead of the muzzle get it, whoever it was meant for.
func _crack(who: Rifleman, from: Vector3, dir: Vector3) -> void:
	if dir.dot(ear - from) <= 0.0:
		return
	var stop := fight.ground.trace(from, from + dir * 400.0) # the fields end before that
	var reach := from.distance_to(stop["pos"]) if not stop.is_empty() else 400.0
	var id: String = who.gun()["id"]
	var c := GunshotAcoustics.crack(id, from, dir, ear, reach)
	var loud := 0.0
	if not c.is_empty():
		# assumption: half of the real fall-off in decibels, as with the blast
		loud = minf(1.4, LOUD_CRACK * sqrt(float(c["pascal"]) / _usual_crack()))
		loud *= float(CrackSynth.TYPES[CrackSynth.type_of(who.arm()["kind"])]["level"])
	if loud <= CRACK_LEAST:
		_whiz(id, from, dir, reach)
		return
	if _built_in != Engine.get_process_frames():
		_built_in = Engine.get_process_frames()
		_built = 0
	var parts := int(c["miss"] < CrackSynth.SNAP_M) + int(c["miss"] < CrackSynth.WHIZ_M)
	if _built < CRACKS_A_FRAME or not _last_crack.has(parts):
		_built += 1
		_last_crack[parts] = _build_crack(id, from, dir, c, stop)
	send("crack", c["source"], loud, 1.0, float(c["delay"]), -1, _last_crack[parts])

## A near bullet that does not crack still whizzes.
func _whiz(id: String, from: Vector3, dir: Vector3, reach: float) -> void:
	var by := GunshotAcoustics.pass_by(id, from, dir, ear, reach)
	if by.is_empty() or by["miss"] >= CrackSynth.WHIZ_M:
		return
	var made := CrackSynth.whiz(by["miss"], by["mach"], float(SmallArms.cartridge(id)["bore_mm"]), _rng)
	var late: float = float(by["time"]) + float(by["miss"]) / GunshotAcoustics.C
	send("whiz", by["source"], WHIZ_ALONE / (1.0 + 0.25 * float(by["miss"])), 1.0, late, -1, made)

## The crack of this bullet where the listener stands: the wave, the ground's answer to it, and what the
## trees and walls about send back, each by the way the shock really takes to it and on to the ear.
func _build_crack(arm_id: String, from: Vector3, dir: Vector3, c: Dictionary, stop: Dictionary) -> AudioStream:
	var source: Vector3 = c["source"]
	var high := maxf(0.2, source.y - fight.ground.height(source.x, source.z))
	var mine := maxf(0.2, ear.y - fight.ground.height(ear.x, ear.z))
	var flat := Vector2(source.x - ear.x, source.z - ear.z).length()
	var ground_late := (Vector2(flat, high + mine).length() - Vector2(flat, high - mine).length()) / GunshotAcoustics.C
	var reach := from.distance_to(stop["pos"]) if not stop.is_empty() else 400.0
	var backs: Array = []
	for thing in _stands_around():
		var there := GunshotAcoustics.crack(arm_id, from, dir, thing[0], reach)
		if there.is_empty():
			continue
		var on: float = (thing[0] as Vector3).distance_to(ear)
		var late: float = float(there["delay"]) + on / GunshotAcoustics.C - float(c["delay"])
		var much: float = float(there["pascal"]) / float(c["pascal"]) * float(thing[1]) / (float(thing[1]) + on)
		if late > 0.001 and late < CrackSynth.SECONDS - 0.02 and much > 0.02:
			backs.append([late, minf(much, 0.8), there["miss"]])
	backs.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	return CrackSynth.make(c["miss"], c["seconds"], ground_late, backs.slice(0, BACKS), _rng, CrackSynth.type_of(SmallArms.arm(arm_id)["kind"]),
		c["mach"], float(SmallArms.cartridge(arm_id)["bore_mm"]))

## The pressure of a 5.56 mm crack at the muzzle's speed, CRACK_M from the path.
static func _usual_crack() -> float:
	var b: Dictionary = SmallArms.cartridge("rifle_west")
	var mach := float(SmallArms.arm("rifle_west")["speed"]) / GunshotAcoustics.C
	return GunshotAcoustics.peak(mach, CRACK_M, float(b["bore_mm"]) * 0.001, float(b["bullet_mm"]) * 0.001)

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
	if far < RING_FRAG_M:
		ring(1.0 - far / RING_FRAG_M)
	_shrapnel(at, far)

## Sets the ears ringing: a short recording that dies away, never a tone that stays. A weaker bang while
## they still ring harder changes nothing.
func ring(much: float) -> void:
	if much < RING_LEAST or much <= ringing:
		return
	ringing = minf(1.0, much)
	if _ring == null:
		_ring = AudioStreamPlayer.new()
		add_child(_ring)
	_ring.stream = _streams["ringing"]
	_ring.volume_db = linear_to_db(0.35 * ringing) # assumption: plain in quiet, under the fight otherwise
	_ring.play()

## Fragments that whirr past, and what the burst threw up coming down again.
func _shrapnel(at: Vector3, far: float) -> void:
	if far < RICOCHET_M:
		for i in range(5):
			var way := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(0.05, 0.7), _rng.randf_range(-1.0, 1.0)).normalized()
			var passes := at + way * _rng.randf_range(3.0, 14.0)
			send("fragment", passes, 0.5 / (1.0 + ear.distance_to(passes) * 0.06), 1.0, far / AudioAcoustics.SPEED_OF_SOUND_MPS + _rng.randf_range(0.02, 0.18), -1, RicochetSynth.make(_rng.randf_range(250.0, 600.0), true, _rng))
	if far < DEBRIS_M:
		for i in range(2):
			var lands := at + Vector3(_rng.randf_range(-4.0, 4.0), 0.0, _rng.randf_range(-4.0, 4.0))
			send("debris_earth", lands, 0.6 / (1.0 + ear.distance_to(lands) * 0.08), 1.0, far / AudioAcoustics.SPEED_OF_SOUND_MPS + _rng.randf_range(0.35, 0.8))

## A glancing round whines away along its new path, from a little way down it.
func _on_skipped(at: Vector3, dir: Vector3, speed: float, _material: String) -> void:
	if speed < 120.0 or ear.distance_to(at) > RICOCHET_M:
		return
	var on := at + dir * minf(6.0, ear.distance_to(at) * 0.5)
	var loud := 0.7 * clampf(speed / 500.0, 0.3, 1.0) / (1.0 + ear.distance_to(on) * 0.05)
	send("ricochet", on, loud, 1.0, at.distance_to(ear) / AudioAcoustics.SPEED_OF_SOUND_MPS, -1, RicochetSynth.make(speed, false, _rng))

## What a round knocks out of the far side of a wall or a trunk.
func _on_pierced(at: Vector3, _dir: Vector3, _speed: float, material: String) -> void:
	var far := ear.distance_to(at)
	if far < DEBRIS_M:
		send("debris_" + debris_of(material), at, 0.55 / (1.0 + far * 0.10), 1.0, far / AudioAcoustics.SPEED_OF_SOUND_MPS + 0.04)

static func debris_of(material: String) -> String:
	return "wood" if material == "wood" else ("stone" if material in ["stone", "steel", "brick"] else "earth")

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
		_coming.append({"kind": kind, "at": who.eye(), "gain": 0.4 / (1.0 + far * 0.25), "db": RELOAD_DB, "hz": air_hz(far), "pitch": who.arm()["sound"],
			"wait": total * float(step[1]), "who": who, "only_while": who.action})

## One sound of the player's own hands, `after` seconds from now.
func _own_move(who: Rifleman, kind: String, after: float) -> void:
	_coming.append({"kind": kind, "at": who.eye(), "gain": 0.4, "hz": OPEN_HZ, "pitch": 1.0, "wait": after, "who": who, "only_while": who.action, "db": RELOAD_DB})

## The weapon in the player's own hands: brought up, let down, turned, set on something, carried at a run.
func _handle(m: Rifleman, delta: float) -> void:
	if m == null or not m.fit():
		_was = {}
		return
	# Up while the sights are on their way in, down from the moment they leave. Judged by which way they go: two
	# levels to cross had every frame between them count as both, a crackle of dozens of sounds for one raise
	var up: bool = _was.get("up", m.aim > 0.05)
	var was_aim: float = _was.get("aim", m.aim)
	if m.aim > maxf(was_aim, 0.05):
		up = true
	elif m.aim < was_aim or m.aim <= 0.0:
		up = false
	var now := {"id": m.id, "aim": m.aim, "up": up, "rested": m.rested, "low": roundi(m.stance * 2.0), "hasty": m.hasty(), "yaw": m.yaw}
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
			"mag_drop": _own_move(who, "mag_drop", 0.25)
			"reseat":
				_own_move(who, parts_of(who) + "_out", 0.1)
				_own_move(who, parts_of(who) + "_in", 0.55)
			"clear": _own_move(who, parts_of(who) + "_bolt", float(who.action.get("total", 1.0)) * 0.5)
			"click_dead": play_local(parts_of(who) + "_empty", -3.0, 1.0, _here())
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
