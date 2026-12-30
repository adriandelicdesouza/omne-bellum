class_name FightSound
extends SoundBank
## The sound of a firefight. Reports travel at 343 m/s, a near bullet cracks before its rifle is heard
## (D14), and walls, distance and a stunned ear take the edge off. There is no steady background noise.

var fight: Firefight
var ear := Vector3.ZERO
var deafened: float = 0.0 ## Falls back to 0 by itself after a close blast.
var _coming: Array[Dictionary] = []

func _ready() -> void:
	super()
	for p in _loops.values(): # rain, engines and aircraft belong to the other levels
		p.queue_free()
	_loops.clear()

func watch(p_fight: Firefight) -> void:
	fight = p_fight
	fight.shot.connect(_on_shot)
	fight.passed.connect(_on_passed)
	fight.struck.connect(_on_struck)
	fight.burst.connect(_on_burst)
	fight.did.connect(_on_did)

func _process(delta: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_streams = _ready_streams
	deafened = maxf(0.0, deafened - delta * 0.18)
	var waiting: Array[Dictionary] = []
	for s in _coming:
		s["wait"] = float(s["wait"]) - delta
		if float(s["wait"]) > 0.0:
			waiting.append(s)
		elif not _streams.is_empty():
			_play_at(s["kind"], s["at"], s["gain"], s["hz"], s["pitch"])
	_coming = waiting

## Sends a sound off from a place; it is heard when it gets here.
func send(kind: String, at: Vector3, loud: float, pitch: float = 1.0, late: float = -1.0) -> void:
	var far := ear.distance_to(at)
	if _coming.size() > 90:
		return
	var hz := clampf(16000.0 / (1.0 + far * 0.012), 700.0, 16000.0)
	if far > 6.0 and fight != null and not fight.ground.trace(at, ear).is_empty():
		hz *= 0.38
		loud *= 0.72
	_coming.append({"kind": kind, "at": at, "gain": loud, "hz": hz, "pitch": pitch, "wait": far / AudioAcoustics.SPEED_OF_SOUND_MPS if late < 0.0 else late})

func _play_at(kind: String, at: Vector3, gain: float, hz: float, pitch: float) -> void:
	hz *= 1.0 - 0.85 * minf(1.0, deafened)
	gain *= 1.0 - 0.6 * minf(1.0, deafened)
	if gain < 0.012:
		return
	var v := _voices[_next_voice]
	_play_world(kind, at, gain, hz)
	v.pitch_scale *= pitch

func _on_shot(who: Rifleman, from: Vector3, _dir: Vector3) -> void:
	var pitch: float = who.arm()["sound"]
	if who.arm()["kind"] == "pistol":
		pitch = 1.28
	elif who.arm()["kind"] == "marksman":
		pitch = 0.90
	if who.player:
		play_local("rifle", -5.0, pitch)
		return
	send("rifle", from, shot_distance_gain(ear.distance_to(from)), pitch)

func _on_passed(at: Vector3, from: Vector3, speed: float, who: Rifleman) -> void:
	if not who.player:
		return
	var off := at.distance_to(ear)
	if speed > AudioAcoustics.SPEED_OF_SOUND_MPS:
		send("crack", at, 1.0 / (1.0 + off * 0.22), 1.0, off / AudioAcoustics.SPEED_OF_SOUND_MPS)
	elif from.distance_to(at) > 10.0:
		send("whistle", at, 0.12, 2.4, 0.0)

func _on_struck(at: Vector3, _normal: Vector3, material: String) -> void:
	if ear.distance_to(at) > 28.0:
		return
	match material:
		"stone": send("empty", at, 0.5 / (1.0 + ear.distance_to(at) * 0.12), 0.8)
		"earth", "wood": send("dig", at, 0.45 / (1.0 + ear.distance_to(at) * 0.12), 1.5)

func _on_burst(at: Vector3, kind: String) -> void:
	var far := ear.distance_to(at)
	if kind == "smoke":
		send("cloth", at, 0.5 / (1.0 + far * 0.05), 0.6)
		return
	send("grenade_impact", at, 1.0 / (1.0 + far * 0.010))
	if far < 14.0:
		deafened = maxf(deafened, 1.0 - far / 16.0)

func _on_did(who: Rifleman, event: Array) -> void:
	if who == null:
		send("empty", event[1], 0.25 / (1.0 + ear.distance_to(event[1]) * 0.1), 0.7)
		return
	if who.player:
		match event[0]:
			"step": play_local("step", lerpf(-26.0, -17.0, clampf(float(event[1]) / 5.0, 0.0, 1.0)))
			"reload": play_local("reload", -13.0, 3.1 / float(who.action["total"]))
			"draw", "climb", "care": play_local("cloth", -15.0)
			"throw": play_local("cloth", -15.0, 1.3)
			"click": play_local("empty", -18.0, 1.3)
			"empty": play_local("empty", -11.0)
			"land": play_local("step", -12.0, 0.8)
		return
	if event[0] == "step" and ear.distance_to(who.pos) < 22.0:
		send("step", who.pos, 0.30 / (1.0 + ear.distance_to(who.pos) * 0.25))
	elif event[0] == "reload" and ear.distance_to(who.pos) < 16.0:
		send("reload", who.pos, 0.30 / (1.0 + ear.distance_to(who.pos) * 0.25))
