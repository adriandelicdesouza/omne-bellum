class_name SuiteSound
extends RefCounted
## The recordings and who plays them. How it sounds is for ears; this checks what can be counted.

func run(t: SceneTree) -> void:
	_test_recordings(t)
	_test_air(t)
	_test_quiet_is_not_dull(t)
	_test_acoustics(t)
	_test_engine_copy(t)
	await _test_fight(t)
	await _test_country(t)

func _samples(kind: String) -> PackedFloat32Array:
	var set: AudioStreamRandomizer = load(SoundBank.FOLDER + kind + ".res")
	var play := set.get_stream(0).instantiate_playback()
	play.start()
	var out := PackedFloat32Array()
	for v in play.mix_audio(1.0, 12000):
		out.append((v.x + v.y) * 0.5)
	return out

func _power(s: PackedFloat32Array, from: int, to: int) -> float:
	var sum := 0.0
	for i in range(from, mini(to, s.size())):
		sum += s[i] * s[i]
	return sum / (to - from)

func _test_recordings(t: SceneTree) -> void:
	for id in SmallArms.book()["arms"]:
		var set: String = SmallArms.arm(id)["report"]
		for part in ["own", "own_echo", "near_echo", "low", "mid", "high"]:
			t.check(ResourceLoader.exists("%s%s_%s.res" % [SoundBank.FOLDER, set, part]), "Sound: %s has its %s recording" % [id, part])
		# A bang is a spike: at least 10 dB, ten times the power, gone 100 ms later
		var bang := _samples(set + "_own")
		var rate := AudioServer.get_mix_rate()
		var head := _power(bang, 0, int(0.02 * rate))
		t.check(head > 0.001 and head > 10.0 * _power(bang, int(0.1 * rate), int(0.12 * rate)), "Sound: the shot of %s falls away sharply" % id)
	for file in DirAccess.get_files_at(SoundBank.FOLDER):
		var set: AudioStreamRandomizer = load(SoundBank.FOLDER + file.trim_suffix(".remap"))
		t.check(set != null and set.streams_count > 0 and set.get_stream(0).get_length() > 0.02, "Sound: %s has something in it" % file)

func _test_air(t: SceneTree) -> void:
	SoundBank.make_buses()
	SoundBank.make_buses()
	t.check(AudioServer.get_bus_effect_count(0) == 1, "Sound: one limiter, however often the buses are made")
	t.check(SoundBank.air_bus(16000.0) == &"Master" and SoundBank.air_bus(650.0) == &"Air4" and SoundBank.air_bus(2300.0) == &"Air2", "D14: a sound goes through the filter nearest to what the air leaves")
	for i in range(SoundBank.AIR_HZ.size()):
		var bus := AudioServer.get_bus_index("Air%d" % i)
		t.check(bus > 0 and (AudioServer.get_bus_effect(bus, 0) as AudioEffectLowPassFilter).cutoff_hz == SoundBank.AIR_HZ[i], "D14: filter %d takes off what is above %d Hz" % [i, SoundBank.AIR_HZ[i]])
	# 1 / sqrt(1 + 180 / 60) = 0.5
	t.check(is_equal_approx(SoundBank.shot_distance_gain(180.0), 0.5) and is_equal_approx(SoundBank.shot_distance_gain(0.0), 1.0), "D14: a rifle 180 m off loses a further half")

func _test_quiet_is_not_dull(t: SceneTree) -> void:
	var bank := FightSound.new()
	t.root.add_child(bank)
	t.check(bank._voices.all(func(v: AudioStreamPlayer3D) -> bool: return v.attenuation_filter_cutoff_hz >= 20500.0), "Sound: a quiet sound keeps its high notes, only distance and walls take them")
	t.root.remove_child(bank)
	bank.free()
	t.check(FightSound.air_hz(30.0) > 14000.0 and FightSound.air_hz(180.0) > 9000.0 and FightSound.air_hz(1000.0) < 4500.0, "D14: air dulls a shot over hundreds of metres, not over a garden")
	for set in ["rifle_west", "rifle_east", "marksman_west", "marksman_east", "pistol_west", "pistol_east"]:
		var bang := _samples(set + "_low")
		for part in ["_mid", "_high"]:
			var more := _samples(set + part)
			for i in range(mini(bang.size(), more.size())):
				bang[i] += more[i]
		var low := 0.0
		var sharp := 0.0
		var middle := 0.0
		var deep := 0.0
		var before := 0.0
		for i in range(4000):
			low += (1.0 - exp(-TAU * 200.0 / AudioServer.get_mix_rate())) * (bang[i] - low)
			var rest := bang[i] - low # what lies above 200 Hz
			deep += low * low
			middle += rest * rest
			sharp += pow(rest - before, 2.0) # the step from one sample to the next grows with the pitch
			before = rest
		t.check(sharp > middle * 0.04, "Sound: the shot of %s is sharp, not muffled (%.3f)" % [set, sharp / middle])
		# A pistol has little down there as recorded, and lifting it until it did made every shot sound muffled
		t.check(deep > middle * (0.08 if set.begins_with("pistol") else 0.25), "Sound: and has weight below 200 Hz (%.2f)" % (deep / middle))

func _test_foley(t: SceneTree, sound: FightSound, me: Rifleman) -> void:
	var heard := func(kind: String) -> bool: return sound._local.any(func(p: AudioStreamPlayer) -> bool: return p.playing and p.stream == sound._streams[kind])
	var quiet := func() -> void:
		for p in sound._local:
			p.stop()
	quiet.call()
	me.aim = 0.0
	sound._handle(me, 0.016)
	await t.process_frame
	t.check(not heard.call("weapon_up") and not heard.call("weapon_rattle"), "Sound: a weapon held still is silent")
	# Raised and lowered over many frames, as in play: one sound each way, not one a frame
	var moves: Array = []
	for step in range(1, 21) + range(19, -1, -1):
		sound._handle(me, 0.016)
		me.aim = step / 20.0
		quiet.call()
		sound._handle(me, 0.016)
		for name in ["weapon_up", "weapon_down"]:
			if heard.call(name):
				moves.append(name)
	t.check(moves == ["weapon_up", "weapon_down"], "Sound: aiming down the sights and back is heard once each way (%d sounds)" % moves.size())
	quiet.call()
	me.aim = 0.5
	sound._handle(me, 0.016)
	await t.process_frame
	t.check(heard.call("weapon_up"), "Sound: bringing the weapon up is heard")
	me.aim = 1.0
	sound._handle(me, 0.016)
	quiet.call()
	me.aim = 0.3
	me.stance = 0.0
	me.rested = true
	sound._handle(me, 0.016)
	await t.process_frame
	t.check(heard.call("weapon_down") and heard.call("get_down") and heard.call("weapon_rest"), "Sound: so are letting it down, lying down and resting it on something")
	quiet.call()
	me.yaw += 0.2
	sound._handle(me, 0.016)
	await t.process_frame
	t.check(heard.call("weapon_rattle"), "Sound: a quick turn rattles it")
	quiet.call()
	sound._on_shot(me, Vector3.ZERO, Vector3.FORWARD)
	await t.process_frame
	t.check(_events(sound, me, Vector3(0, 1.6, 0), Vector3.FORWARD).any(func(e: Dictionary) -> bool: return e["kind"] == "mech" and e["own"]), "Sound: your own shot works the bolt")

func _kinds(sound: FightSound) -> Array:
	return sound._coming.map(func(s: Dictionary) -> String: return s["kind"])

## What the engine works out for a shot, taken as the game hands it over.
func _events(sound: FightSound, who: Rifleman, from: Vector3, dir: Vector3) -> Array:
	var got: Array = []
	var take := func(_shot: Dictionary, events: Array) -> void: got.assign(events)
	sound.engine.solved.connect(take)
	sound._on_shot(who, from, dir)
	sound.engine.solved.disconnect(take)
	return got

func _of(events: Array, kind: String) -> Dictionary:
	for e: Dictionary in events:
		if e["kind"] == kind:
			return e
	return {}

## A shot along -z, heard at `ear`, in the open on a standard day (15 C, the air the bullet's drag assumes).
func _solve(weapon: String, ear: Vector3, from: Vector3 = Vector3.ZERO, scene: BaScene = null) -> Array:
	return BaSolver.solve({"weapon": weapon, "from": from, "dir": Vector3.FORWARD}, ear, scene if scene != null else BaPresets.build("open_field"), BaAtmosphere.make())

## Published measurements: the SA80's crack to blast times and the Mach cone.
func _test_acoustics(t: SceneTree) -> void:
	# SA80, 5.56 mm, from in front: the blast comes 94, 184.5, 350 and 507 ms after the crack
	for m in [[50.0, 0.094], [100.0, 0.1845], [200.0, 0.350], [300.0, 0.507]]:
		var e := _solve("rifle_west", Vector3(0.5, 1.5, -m[0]), Vector3(0, 1.5, 0))
		var gap: float = float(_of(e, "muzzle")["delay"]) - float(_of(e, "shock")["delay"])
		t.check(absf(gap - m[1]) < m[1] * 0.04, "Acoustics: at %d m the blast follows the crack by %d ms, measured %d" % [m[0], roundi(gap * 1000.0), roundi(m[1] * 1000.0)])
	# The cone: the shock leaves the path at 90 degrees less the Mach angle
	var ear := Vector3(30.0, 1.5, -60.0)
	var heard := _of(_solve("rifle_west", ear, Vector3(0, 1.5, 0)), "shock")
	var leaves := rad_to_deg(Vector3.FORWARD.angle_to(ear - (heard["at"] as Vector3)))
	t.check(absf(leaves - (90.0 - rad_to_deg(asin(1.0 / float(heard["mach"]))))) < 1.0, "Acoustics: the crack leaves the path at the Mach angle")
	t.check(_of(_solve("rifle_west", Vector3(60.0, 1.5, -10.0), Vector3(0, 1.5, 0)), "shock").is_empty(), "Acoustics: beside the muzzle there is no crack")
	# About 100 Pa and twice 150 microseconds at 30 m
	var far := _of(_solve("marksman_west", Vector3(30.0, 1.5, -100.0), Vector3(0, 1.5, 0)), "shock")
	t.check(float(far["pascal"]) > 50.0 and float(far["pascal"]) < 200.0 and float(far["seconds"]) > 0.0002 and float(far["seconds"]) < 0.0004, "Acoustics: 30 m off a crack has %d Pa and lasts %d microseconds" % [roundi(far["pascal"]), roundi(float(far["seconds"]) * 1e6)])
	t.check(_of(_solve("pistol_east", Vector3(1.0, 1.5, -30.0), Vector3(0, 1.5, 0)), "shock").is_empty(), "Acoustics: a pistol slower than sound never cracks")
	t.check(_of(_solve("rifle_west", Vector3(1.0, 1.5, -1150.0), Vector3(0, 1.5, 0)), "shock").is_empty(), "Acoustics: nor does a rifle bullet that has slowed down")
	var ahead := _of(_solve("rifle_west", Vector3(0, 1.5, -50), Vector3(0, 1.5, 0)), "muzzle")
	var behind := _of(_solve("rifle_west", Vector3(0, 1.5, 50), Vector3(0, 1.5, 0)), "muzzle")
	t.check(absf(float(ahead["level"]) - float(behind["level"]) - 17.5) < 0.5, "Acoustics: a rifle is 17.5 dB quieter behind than ahead")

## The engine in addons/ is a copy of the ballistic acoustics sandbox's (tools/sync_to_game.sh there): it is
## changed there, not here.
func _test_engine_copy(t: SceneTree) -> void:
	var listed := FileAccess.get_file_as_string("res://addons/ballistic_audio/MANIFEST").strip_edges().split("\n")
	t.check(listed.size() > 8, "Sound: the engine says what it is made of")
	for line in listed:
		var part := line.strip_edges().split(" ", false)
		var now := FileAccess.get_file_as_string("res://addons/ballistic_audio/" + part[1]).replace("\r", "").sha256_text()
		t.check(now == part[0], "Sound: %s is as the sandbox has it" % part[1])
	for id in SmallArms.book()["arms"]:
		var arm := SmallArms.arm(id)
		t.check(BaLibrary.ids().has(id), "Sound: the engine knows %s" % id)
		if BaLibrary.ids().has(id):
			var w := BaLibrary.weapon(id)
			t.check(w["cartridge"] == arm["cartridge"] and w["recording"] == arm["report"] and float(w["speed"]) == float(arm["speed"]), "Sound: and knows %s as the game does" % id)

func _test_levels(t: SceneTree) -> void:
	var at := func(angle: float, far: float) -> Dictionary:
		var way := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(angle)) * far
		return _of(_solve("rifle_west", way + Vector3(0, 1.5, 0), Vector3(0, 1.5, 0)), "muzzle")
	var front: Dictionary = at.call(0.0, 50.0)
	var side: Dictionary = at.call(90.0, 50.0)
	var rear: Dictionary = at.call(180.0, 50.0)
	t.check(front["level"] > side["level"] and side["level"] > rear["level"], "Sound: a shot is loudest ahead of the muzzle")
	var near: Dictionary = at.call(0.0, 30.0)
	var far: Dictionary = at.call(0.0, 600.0)
	t.check(near["bands"][7] - far["bands"][7] > near["bands"][1] - far["bands"][1] + 10.0, "Sound: the air takes the top long before the bottom")
	var smooth := true
	for m in range(20, 800, 5):
		var a: Dictionary = at.call(m * 0.2, float(m))
		var b: Dictionary = at.call((m + 5) * 0.2, m + 5.0)
		smooth = smooth and absf(a["level"] - b["level"]) < 3.0
		for i in range(8):
			smooth = smooth and absf(a["bands"][i] - b["bands"][i]) < 4.0
	t.check(smooth, "Sound: nothing switches over at any distance or angle")

## The crack as built: the wave, the ground's answer when the geometry says, and returns from what is near.
func _test_crack(t: SceneTree) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var bare := _floats(BaCrack.make(3.0, 0.0003, 0.008, [], rng))
	rng.seed = 3
	var woods := _floats(BaCrack.make(3.0, 0.0003, 0.008, [[0.12, 0.6, 5.0]], rng))
	t.check(_energy(bare, 0.0, 0.002) > 20.0 * _energy(bare, 0.004, 0.006), "Acoustics: the wave comes first and is over at once")
	t.check(_energy(bare, 0.008, 0.009) > 4.0 * _energy(bare, 0.006, 0.007), "Acoustics: the ground answers when the geometry says")
	t.check(_energy(woods, 0.12, 0.124) > 2.0 * _energy(bare, 0.12, 0.124), "Sound: a tree sends the crack back")
	# Each type of gun has its own: the bigger, the longer it goes on
	var lasts: Array = []
	for type in ["handgun", "rifle", "sniper", "autocannon", "tank"]:
		rng.seed = 3
		var x := _floats(BaCrack.make(3.0, 0.0003, 0.008, [], rng, type))
		lasts.append(_energy(x, 0.02, 0.2) / _energy(x, 0.0, 0.02))
	t.check(range(4).all(func(i: int) -> bool: return lasts[i + 1] > lasts[i]), "Sound: a bigger gun's crack rolls on longer (%s)" % str(lasts))
	t.check(BaCrack.type_of("pistol") == "handgun" and BaCrack.type_of("machine_gun") == "rifle" and BaCrack.type_of("marksman") == "sniper" and BaCrack.type_of("tank") == "tank", "Sound: every weapon has a type of crack")

func _floats(w: AudioStreamWAV) -> PackedFloat32Array:
	var data := w.data
	var out := PackedFloat32Array()
	out.resize(data.size() / 2)
	for i in range(out.size()):
		out[i] = data.decode_s16(i * 2) / 32768.0
	return out

func _energy(x: PackedFloat32Array, from: float, to: float) -> float:
	var sum := 0.0
	for i in range(int(from * BaCrack.RATE), int(to * BaCrack.RATE)):
		sum += x[i] * x[i]
	return sum

func _test_fight(t: SceneTree) -> void:
	var f := Firefight.new({"seed": 1, "terrain": "plains", "works": 0.0, "attackers": "west", "west": ["a", "b"], "east": ["c"]})
	for list in [f.ground.boxes, f.ground.trees, f.ground.houses]:
		list.clear()
	f.ground._near.clear()
	var cam := Camera3D.new()
	t.root.add_child(cam)
	cam.make_current()
	var sound := FightSound.new()
	t.root.add_child(sound)
	sound.watch(f)
	t.check(sound._streams.values().all(func(one: Variant) -> bool: return one != null), "Sound: every sound the fight asks for is there")
	var me: Rifleman = f.men[0]
	var other: Rifleman = f.men[1]
	me.player = true
	other.player = false
	sound.ear = Vector3(0, 1.6, 0)
	sound.engine.threaded = false
	var c := sound.engine.air.speed_of_sound()
	# one second's flight of sound
	var bang := _of(_events(sound, other, Vector3(c, 1.6, 0), Vector3.FORWARD), "muzzle")
	t.check(not bang.is_empty() and absf(float(bang["delay"]) - 1.0) < 0.02, "D14: a rifle %d m off is heard a second later" % roundi(c))
	# He stands 100 m to the north. A shot past the ear cracks first, one to the side or the other way does not
	var there := Vector3(0.0, 1.6, -100.0)
	var past := (Vector3(2.0, 1.6, 0.0) - there).normalized()
	var events := _events(sound, other, there, past)
	var crack := _of(events, "shock")
	t.check(not crack.is_empty() and float(crack["delay"]) < float(_of(events, "muzzle")["delay"]), "D14: a shot past you cracks before its blast arrives")
	var first := BaRender.render(crack, {"seed": 1})
	t.check(first["gain_db"] > BaRender.render(_of(events, "muzzle"))["gain_db"], "Sound: a near crack stands over the far blast")
	t.check(BaRender.render(crack, {"seed": 2})["samples"] != first["samples"], "Sound: no two cracks are the same")
	t.check(_of(_events(sound, other, there, Vector3.RIGHT), "shock").is_empty() and _of(_events(sound, other, there, Vector3.FORWARD), "shock").is_empty(), "Sound: a shot cracks only ahead of the muzzle")
	_test_levels(t)
	_test_crack(t)
	# A wall 20 m from the muzzle stops the bullet, and with it the crack
	var walled := BaPresets.build("open_field")
	walled.add_box(Vector3(0, 2, -30), Vector3(8, 4, 1), 0.0, "stone")
	t.check(not _of(_solve("rifle_west", Vector3(2, 1.5, -100), Vector3(0, 1.5, 0)), "shock").is_empty() and _of(_solve("rifle_west", Vector3(2, 1.5, -100), Vector3(0, 1.5, 0), walled), "shock").is_empty(), "Sound: a bullet that was stopped does not crack further on")
	# The ground the engine hears is the fight's own, and takes in what is built later
	var walls := sound.engine.scene.boxes.size()
	f.ground.boxes.append({"c": Vector3(40, 1, 40), "half": Vector3(1, 1, 1), "yaw": 0.0, "sin": 0.0, "cos": 1.0, "mat": "earth", "kind": "sandbag"})
	sound._stand_up()
	t.check(sound.engine.scene.boxes.size() == walls + 1, "Sound: a wall built during the fight is heard off")
	f.ground.boxes.pop_back()
	sound._stand_up()
	sound._coming.clear()
	for m in ["leaf", "wood", "earth", "stone", "steel", "body"]:
		sound._on_struck(Vector3(5, 0, 0), Vector3.UP, m)
	t.check(_kinds(sound).size() == 5 and _kinds(sound).all(func(k: String) -> bool: return sound._streams.has(k)), "Sound: every material a bullet hits has its own sound")
	sound._coming.clear()
	sound.engine.stop_all()
	for round in range(6):
		sound._on_shot(me, Vector3.ZERO, Vector3.FORWARD)
		sound.engine._process(0.016)
	t.check(sound.engine._tails.size() == 1 and sound.engine._fading.size() == 5, "Sound: six shots leave one echo, and the five before make way for it")
	me.gun()["chamber"] = false
	me.begin("reload", 3.0)
	sound._on_did(me, ["reload"])
	t.check(_kinds(sound).filter(func(k: String) -> bool: return not k.begins_with("brass")).size() == 4, "Sound: an empty weapon is reloaded in four moves")
	me.action = {}
	for p in sound._local:
		p.stop()
	for s in sound._coming:
		sound._play_at(s)
	t.check(sound._local.all(func(p: AudioStreamPlayer) -> bool: return not p.playing), "Sound: a reload broken off is not heard")
	sound._coming.clear()
	# A stoppage and a fumble: the dead click, racking it clear, a dropped magazine, seating it again
	for p in sound._local:
		p.stop()
	me.begin("clear", 2.0)
	for e in ["click_dead", "clear", "mag_drop", "reseat"]:
		sound._on_did(me, [e])
	var parts := FightSound.parts_of(me)
	t.check(sound._coming.map(func(c: Dictionary) -> String: return c["kind"]) == [parts + "_bolt", "mag_drop", parts + "_out", parts + "_in"] and sound._coming.all(func(c: Dictionary) -> bool: return sound._streams.has(c["kind"])), "Sound: clearing a stoppage and fumbling a magazine are heard")
	me.action = {}
	sound._coming.clear()
	for e in ["step", "draw", "climb", "care", "throw", "click", "empty", "land"]:
		for p in sound._local:
			p.stop()
		sound._on_did(me, [e, 4.0])
		await t.process_frame
		t.check(sound._local.any(func(p: AudioStreamPlayer) -> bool: return p.playing), "Sound: one hears oneself (%s)" % e)
	await _test_foley(t, sound, me)
	sound._coming.clear()
	sound._on_burst(Vector3(3, 0, 0), "frag")
	t.check(sound.deafened > 0.7, "Sound: a grenade at 3 m stuns the ear")
	t.check(sound.ringing > 0.7 and sound._ring.playing and not sound._streams["ringing"].get_stream(0).loop_mode, "Sound: and sets it ringing, with a tone that ends")
	t.check(_kinds(sound).count("fragment") == 5 and _kinds(sound).count("debris_earth") == 2, "Sound: fragments whirr off and earth comes down")
	var was := sound.ringing
	sound.ring(0.3)
	t.check(sound.ringing == was, "Sound: a lesser bang does not restart the ringing")
	for i in range(400):
		sound._process(0.016)
	t.check(sound.ringing < FightSound.RING_LEAST, "Sound: the ringing dies away")
	sound._coming.clear()
	sound._on_skipped(Vector3(10, 0, 0), Vector3(0.0, 0.2, 1.0).normalized(), 500.0, "stone")
	var whine: PackedByteArray = sound._coming[0]["made"].data
	sound._on_skipped(Vector3(10, 0, 0), Vector3(0.0, 0.2, 1.0).normalized(), 500.0, "stone")
	t.check(_kinds(sound) == ["ricochet", "ricochet"] and sound._coming[1]["made"].data != whine, "Sound: a glancing round whines, never twice the same")
	sound._coming.clear()
	sound._on_skipped(Vector3(10, 0, 0), Vector3.BACK, 60.0, "stone")
	sound._on_skipped(Vector3(500, 0, 0), Vector3.BACK, 500.0, "stone")
	t.check(sound._coming.is_empty(), "Sound: a spent or far off one is not heard")
	for m in ["wood", "stone", "steel", "earth", "body"]:
		sound._on_pierced(Vector3(8, 0, 0), Vector3.BACK, 300.0, m)
	t.check(sound._coming.all(func(c: Dictionary) -> bool: return sound._streams.has(c["kind"])) and sound._coming.size() == 5, "Sound: what comes out of a wall has a sound")
	sound._coming.clear()
	var glanced := [0, 0]
	f.skipped.connect(func(_a: Vector3, _d: Vector3, _s: float, _m: String) -> void: glanced[0] += 1)
	f.pierced.connect(func(_a: Vector3, _d: Vector3, _s: float, _m: String) -> void: glanced[1] += 1)
	var rock := {"pos": Vector3(0, 1, 0), "normal": Vector3.UP, "mat": "stone", "thick": 100.0}
	var plank := {"pos": Vector3(0, 1, 0), "normal": Vector3.BACK, "mat": "wood", "thick": 0.03}
	for i in range(40):
		var b := {"arm": "rifle_west", "pos": Vector3.ZERO, "vel": Vector3.ZERO, "g7": 0.15, "gone": 0.0}
		f._through(b, rock, Vector3(800.0, -20.0, 0.0), 0.01)
		f._through(b, plank, Vector3(0.0, 0.0, -800.0), 0.01)
	t.check(glanced[0] > 20 and glanced[1] == 40, "Sound: the fight says when a round glances off and when it comes through (%d, %d)" % glanced)
	t.root.remove_child(sound)
	sound.free()
	cam.free()

func _test_country(t: SceneTree) -> void:
	t.check(CountrySound.gain_at(0.0) == 1.0 and is_equal_approx(CountrySound.gain_at(CountrySound.REACH_M), 0.5) and CountrySound.gain_at(400.0) < 0.15, "Sound: fighting is faint from high above the map")
	var sound := CountrySound.new()
	t.root.add_child(sound)
	await t.process_frame
	for kind in ["rifle_west_near", "rifle_west_far", "rifle_east_near", "rifle_east_far"]:
		t.check(sound._streams.get(kind) != null, "Sound: the country map has its %s" % kind)
	t.check(sound._voices.all(func(v: AudioStreamPlayer3D) -> bool: return not v.playing) and sound._loops.is_empty(), "Sound: a country at peace is silent")
	sound._fire(Vector3(10, 0, 0), Vector3(20, 0, 0))
	t.check(sound._falling.size() == 1 and float(sound._falling[0]["in"]) > 1.0, "Sound: a gun fires first and its shell lands later")
	t.check(sound._streams["distant_battle"].get_stream(0).get_length() > 2.0, "Sound: a far battle lasts a while")
	t.root.remove_child(sound)
	sound.free()
