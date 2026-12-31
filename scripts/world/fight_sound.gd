class_name FightSound
extends SoundBank
## The sound of a firefight. Gunfire, the bullet's crack and whiz and the land's answer come from the
## ballistic audio engine (addons/ballistic_audio, D14); this hands it each shot and the ground, and plays
## everything else: hits, bursts, ricochets, footsteps and the handling of one's own weapon.

const RICOCHET_M: float = 110.0 ## A glancing round or a fragment is heard this far.
const DEBRIS_M: float = 45.0
const RING_SHOT_M: float = 2.5 ## Another man's muzzle this near leaves the ears ringing.
const RING_FRAG_M: float = 16.0
const RING_LEAST: float = 0.12
const HITS_HEARD_M: float = 70.0
const GROUND: Array[String] = ["step_field", "step_road", "step_road", "step_mud"] ## By FightGround.mark.
## What a reload sounds like and when, as a share of its time. HeldWeapon shows the same moments.
const RELOAD: Array = [["out", 0.13], ["pouch", 0.34], ["in", 0.60], ["bolt", 0.76]]
const RELOAD_DB: float = 0.0 ## assumption: your own magazine and bolt, by your ear, are to be heard over a fight
const CASES_HEARD_M: float = 8.0 ## assumption: another man's cases are heard from this close
const FOLEY_DB: float = -26.0 ## assumption: the pack and the kit are only just heard, set by ear
const HERE: Array[String] = ["cloth", "dig", "smoke", "weapon_up", "weapon_down", "weapon_rattle", "weapon_rest", "pouch", "get_down", "brass", "brass_earth", "brass_mud", "brass_snow", "brass_wood", "belt", "mag_drop", "ringing", "debris_earth", "debris_stone", "debris_wood", "grenade_impact", "hit_earth", "hit_stone", "hit_wood", "hit_body", "hit_steel", "step_field", "step_road", "step_mud"]

var fight: Firefight
var engine: BaEngine
var ear := Vector3.ZERO
var deafened: float = 0.0 ## Falls back to 0 by itself after a close blast.
var indoors: bool = false ## A roof over the listener.
var _coming: Array[Dictionary] = []
var _look_up: float = 0.0
var _was: Dictionary = {} ## What the player's man was doing a moment ago.
var _rattled: float = 0.0
var _built_from := Vector2i(-1, -1) ## Boxes and trees the engine's ground was made of.
var ringing: float = 0.0 ## How loud the ears still ring, 0 to 1; dies with the recording.
var _ring: AudioStreamPlayer
var _rng := RandomNumberGenerator.new()

func _open() -> void:
	for kind in HERE:
		fetch(kind)
	for arm: Dictionary in SmallArms.book()["arms"].values():
		for part in ["out", "in", "bolt", "empty", "action"]:
			fetch("%s_%s" % [arm["parts"], part])
		if arm["kind"] != "pistol":
			fetch(String(arm["parts"]) + "_switch")
	BaDsp.sounds = SoundBank.FOLDER # the game keeps the recordings; the engine reads them from there
	if DisplayServer.get_name() != "headless":
		BaMix.offer()
	for kind in HERE + ["ricochet", "fragment"]:
		if ResourceLoader.exists("%s%s.res" % [SoundBank.FOLDER, kind]):
			BaDsp.takes(kind) # decoded now, not at the first step
	engine = BaEngine.new()
	engine.listener_of = _ear_pose
	add_child(engine)

func _ear_pose() -> Transform3D:
	var cam := get_viewport().get_camera_3d()
	return Transform3D(cam.global_basis if cam != null else Basis.IDENTITY, ear)

func watch(p_fight: Firefight) -> void:
	fight = p_fight
	fight.shot.connect(_on_shot)
	fight.struck.connect(_on_struck)
	fight.skipped.connect(_on_skipped)
	fight.pierced.connect(_on_pierced)
	fight.burst.connect(_on_burst)
	fight.did.connect(_on_did)
	engine.air = BaAtmosphere.make(-5.0 if fight.ground.terrain == "snow" else 15.0, 0.7, fight.ground.air.wind) # assumption: the temperature
	_built_from = Vector2i(-1, -1)
	_stand_up()

## Hands the engine the ground as it now stands: walls, sandbags, trunks, hedges and the lie of the land.
func _stand_up() -> void:
	var now := Vector2i(fight.ground.boxes.size(), fight.ground.trees.size())
	if now == _built_from:
		return
	_built_from = now
	var scene := BaScene.new()
	scene.ground_mat = String({"snow": "snow", "desert": "sand"}.get(fight.ground.terrain, "grass"))
	scene.height_of = fight.ground.height
	for box in fight.ground.boxes:
		scene.boxes.append(box)
	for tree in fight.ground.trees:
		scene.trees.append(tree)
	engine.scene = scene

func _process(delta: float) -> void:
	deafened = maxf(0.0, deafened - delta * 0.28)
	ringing *= exp(-delta / 1.3) # as the recording itself does
	_look_up -= delta
	if _look_up <= 0.0 and fight != null:
		_look_up = 0.25
		indoors = not fight.ground.trace(ear, ear + Vector3.UP * 5.0).is_empty()
		_stand_up()
	if fight != null:
		_handle(fight.player(), delta)
	var stunned := minf(1.0, deafened)
	engine.trim_db = linear_to_db(1.0 - 0.6 * stunned)
	engine.muffle_hz = OPEN_HZ * (1.0 - 0.85 * stunned)
	engine.bus = &"Air1" if deafened > 0.55 else &"Master" # the engine works out rooms by itself
	var waiting: Array[Dictionary] = []
	for s in _coming:
		s["wait"] = float(s["wait"]) - delta
		if float(s["wait"]) > 0.0:
			waiting.append(s)
		else:
			_play_at(s)
	_coming = waiting

## Sends a sound off from a place; it is heard when it gets here, through the engine, which takes from it
## what the air and the walls on the way take. A `made` sound was built for this once.
func send(kind: String, at: Vector3, loud: float, pitch: float = 1.0, late: float = -1.0, made: AudioStream = null) -> void:
	if _coming.size() > 140 or loud < 0.004:
		return
	var far := ear.distance_to(at)
	_coming.append({"kind": kind, "at": at, "gain": loud, "pitch": pitch, "made": made, "wait": far / AudioAcoustics.SPEED_OF_SOUND_MPS if late < 0.0 else late})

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
	var made: AudioStreamWAV = s.get("made")
	var samples := PackedFloat32Array() if made == null else BaDsp.samples(made)
	var pitch: float = s["pitch"] * (made.mix_rate / BaDsp.RATE if made != null else randf_range(0.97, 1.03))
	engine.emit(s["kind"], s["at"], linear_to_db(clampf(gain, 0.003, 1.4)), pitch, samples)

## Your own hands and feet are at your ear, so there is no way for them to travel; the mix still rules them.
func play_local(kind: String, volume_db: float = -8.0, pitch: float = 1.0, bus: StringName = &"Master") -> AudioStreamPlayer:
	return super(kind, volume_db + BaMix.db(BaMix.group(kind)), pitch, bus)

func _here() -> StringName:
	return &"Room" if indoors else (&"Air1" if deafened > 0.55 else &"Master")

func _on_shot(who: Rifleman, from: Vector3, dir: Vector3) -> void:
	var arm := who.arm()
	var round_id: String = who.gun()["id"]
	var over := {"cartridge": arm["cartridge"], "speed": float(SmallArms.arm(round_id)["speed"])}
	if not fight.bullets.is_empty() and fight.bullets.back()["by"] == who.id: # this very round's speed
		over["speed"] = (fight.bullets.back()["vel"] as Vector3).length()
	engine.fire({"weapon": round_id, "from": from, "dir": dir, "own": who.player, "over": over, "shooter": who.id})
	if who.player or ear.distance_to(who.pos) < CASES_HEARD_M:
		_case(who)
	if who.player:
		return
	var far := ear.distance_to(from)
	if far < RING_SHOT_M:
		ring(0.45 * (1.0 - far / RING_SHOT_M) + 0.15)

## The empty case, thrown to the right, lands a moment later and sounds of what it lands on.
func _case(who: Rifleman) -> void:
	var at := who.pos + Vector3(randf_range(0.4, 1.2), 0.0, 0.0).rotated(Vector3.UP, who.yaw)
	var far := ear.distance_to(at)
	_coming.append({"kind": case_on(at), "at": at, "gain": (0.09 if who.player else 0.06 / (1.0 + far * 0.3)), "pitch": randf_range(0.92, 1.08), "wait": randf_range(0.45, 0.62)})

## Which case sound belongs to the ground at a place: boards indoors, snow, the ring of a road or a yard,
## the mud of a trench, else soil.
func case_on(at: Vector3) -> String:
	if not fight.ground.trace(at + Vector3.UP * 0.5, at + Vector3.UP * 5.0).is_empty():
		return "brass_wood"
	if fight.ground.terrain == "snow":
		return "brass_snow"
	match fight.ground.mark(at.x, at.z):
		1, 2: return "brass"
		3: return "brass_mud"
	return "brass_earth"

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
	_ring.volume_db = linear_to_db(0.35 * ringing) + BaMix.db("ringing") # assumption: plain in quiet, under the fight otherwise
	_ring.play()

## Fragments that whirr past, and what the burst threw up coming down again.
func _shrapnel(at: Vector3, far: float) -> void:
	if far < RICOCHET_M:
		for i in range(5):
			var way := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(0.05, 0.7), _rng.randf_range(-1.0, 1.0)).normalized()
			var passes := at + way * _rng.randf_range(3.0, 14.0)
			send("fragment", passes, 0.5 / (1.0 + ear.distance_to(passes) * 0.06), 1.0, far / AudioAcoustics.SPEED_OF_SOUND_MPS + _rng.randf_range(0.02, 0.18), RicochetSynth.make(_rng.randf_range(250.0, 600.0), true, _rng))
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
	send("ricochet", on, loud, 1.0, at.distance_to(ear) / AudioAcoustics.SPEED_OF_SOUND_MPS, RicochetSynth.make(speed, false, _rng))

## What a round knocks out of the far side of a wall or a trunk.
func _on_pierced(at: Vector3, _dir: Vector3, _speed: float, material: String) -> void:
	var far := ear.distance_to(at)
	if far < DEBRIS_M:
		send("debris_" + debris_of(material), at, 0.55 / (1.0 + far * 0.10), 1.0, far / AudioAcoustics.SPEED_OF_SOUND_MPS + 0.04)

static func debris_of(material: String) -> String:
	return "wood" if material == "wood" else ("stone" if material in ["stone", "steel", "brick"] else "earth")

## Which weapon's working parts to use.
static func parts_of(who: Rifleman) -> String:
	return who.arm()["parts"]

func _reload(who: Rifleman) -> void:
	var total := float(who.action["total"])
	for step in RELOAD:
		if step[0] == "bolt" and who.gun()["chamber"]:
			continue
		var far := ear.distance_to(who.pos)
		var kind: String = "%s_%s" % [parts_of(who), step[0]]
		if step[0] == "pouch":
			kind = "belt" if who.arm()["kind"] == "machine_gun" else "pouch"
		var kit: bool = step[0] == "pouch" # webbing, not the weapon: as quiet as the rest of the kit
		_coming.append({"kind": kind, "at": who.eye(), "gain": (0.1 if kit else 0.4) / (1.0 + far * 0.25), "db": RELOAD_DB - (12.0 if kit else 0.0), "hz": air_hz(far), "pitch": who.arm()["sound"],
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
				play_local("weapon_rattle", lerpf(-46.0, -32.0, pace), 1.0, _here())
				if pace > 0.75:
					play_local("cloth", -37.0, 1.2, _here())
			"reload": _reload(who)
			"mag_drop": _own_move(who, "mag_drop", 0.25)
			"reseat":
				_own_move(who, parts_of(who) + "_out", 0.1)
				_own_move(who, parts_of(who) + "_in", 0.55)
			"clear": _own_move(who, parts_of(who) + "_bolt", float(who.action.get("total", 1.0)) * 0.5)
			"click_dead": play_local(parts_of(who) + "_empty", -3.0, 1.0, _here())
			"draw":
				play_local("cloth", -27.0, 1.0, _here())
				play_local("weapon_up", FOLEY_DB + 3.0, 0.95, _here())
			"climb", "care": play_local("cloth", -27.0, 1.0, _here())
			"throw": play_local("cloth", -27.0, 1.3, _here())
			"click": play_local(parts_of(who) + "_switch", -16.0, 1.0, _here())
			"empty": play_local(parts_of(who) + "_empty", -9.0, 1.0, _here())
			"land":
				play_local(_step_on(who.pos), -9.0, 0.8, _here())
				play_local("cloth", -26.0, 0.9, _here())
		return
	var far := ear.distance_to(who.pos)
	if event[0] == "step" and far < 25.0:
		send(_step_on(who.pos), who.pos, 0.30 / (1.0 + far * 0.25))
	elif event[0] == "reload" and far < 18.0:
		_reload(who)
