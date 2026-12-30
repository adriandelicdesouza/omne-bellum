class_name SuiteSound
extends RefCounted
## The recordings and who plays them. How it sounds is for ears; this checks what can be counted.

func run(t: SceneTree) -> void:
	_test_recordings(t)
	_test_air(t)
	_test_quiet_is_not_dull(t)
	_test_acoustics(t)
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
		t.check(deep > middle * 0.25, "Sound: and has weight below 200 Hz (%.2f)" % (deep / middle))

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
	t.check(heard.call("%s_action" % FightSound.parts_of(me)), "Sound: your own shot works the bolt")

func _kinds(sound: FightSound) -> Array:
	return sound._coming.map(func(s: Dictionary) -> String: return s["kind"])

## The published measurements named in gunshot_acoustics.gd.
func _test_acoustics(t: SceneTree) -> void:
	# SA80, 5.56 mm, from in front: the blast comes 94, 184.5, 350 and 507 ms after the crack
	for m in [[50.0, 0.094], [100.0, 0.1845], [200.0, 0.350], [300.0, 0.507]]:
		var c := GunshotAcoustics.crack("rifle_west", Vector3.ZERO, Vector3.FORWARD, Vector3(0.5, 0.0, -m[0]), 1000.0)
		var gap: float = m[0] / 343.0 - float(c["delay"])
		t.check(absf(gap - m[1]) < m[1] * 0.04, "Acoustics: at %d m the blast follows the crack by %d ms, measured %d" % [m[0], roundi(gap * 1000.0), roundi(m[1] * 1000.0)])
	# The cone: with M = 2.54 the shock leaves the path at 90 - 23.2 degrees
	var heard := GunshotAcoustics.crack("rifle_west", Vector3.ZERO, Vector3.FORWARD, Vector3(30.0, 0.0, -60.0), 1000.0)
	var leaves := rad_to_deg(Vector3.FORWARD.angle_to(Vector3(30.0, 0.0, -60.0) - heard["source"]))
	t.check(absf(leaves - (90.0 - rad_to_deg(asin(1.0 / float(heard["mach"]))))) < 0.5, "Acoustics: the crack leaves the path at the Mach angle")
	t.check(GunshotAcoustics.crack("rifle_west", Vector3.ZERO, Vector3.FORWARD, Vector3(60.0, 0.0, -10.0), 1000.0).is_empty(), "Acoustics: beside the muzzle there is no crack")
	# About 100 Pa and twice 150 microseconds at 30 m
	var far := GunshotAcoustics.crack("marksman_west", Vector3.ZERO, Vector3.FORWARD, Vector3(30.0, 0.0, -100.0), 1000.0)
	t.check(float(far["pascal"]) > 50.0 and float(far["pascal"]) < 200.0 and float(far["seconds"]) > 0.0002 and float(far["seconds"]) < 0.0004, "Acoustics: 30 m off a crack has %d Pa and lasts %d microseconds" % [roundi(far["pascal"]), roundi(float(far["seconds"]) * 1e6)])
	t.check(GunshotAcoustics.crack("pistol_east", Vector3.ZERO, Vector3.FORWARD, Vector3(1.0, 0.0, -30.0), 1000.0).is_empty(), "Acoustics: a pistol slower than sound never cracks")
	t.check(GunshotAcoustics.crack("rifle_west", Vector3.ZERO, Vector3.FORWARD, Vector3(1.0, 0.0, -1150.0), 1200.0).is_empty(), "Acoustics: nor does a rifle bullet that has slowed down")
	t.check(is_equal_approx(GunshotAcoustics.blast_db("rifle", 0.0) - GunshotAcoustics.blast_db("rifle", 180.0), 17.5), "Acoustics: a rifle is 17.5 dB quieter behind than ahead")

func _test_levels(t: SceneTree) -> void:
	var front := FightSound.band_db("rifle", 0.0, 50.0)
	var side := FightSound.band_db("rifle", 90.0, 50.0)
	var rear := FightSound.band_db("rifle", 180.0, 50.0)
	for i in range(3):
		t.check(front[i] > side[i] and side[i] > rear[i], "Sound: the %s part is loudest ahead of the muzzle" % FightSound.BANDS[i])
	var near := FightSound.band_db("rifle", 0.0, 30.0)
	var far := FightSound.band_db("rifle", 0.0, 600.0)
	t.check(near[2] - far[2] > near[0] - far[0] + 10.0, "Sound: the air takes the top long before the bottom")
	var smooth := true
	for m in range(0, 800, 5):
		for i in range(3):
			smooth = smooth and absf(FightSound.band_db("rifle", m * 0.2, float(m))[i] - FightSound.band_db("rifle", (m + 5) * 0.2, m + 5.0)[i]) < 1.0
	t.check(smooth, "Sound: nothing switches over at any distance or angle")

## The sound lab plays what the game would, and what it exports comes back as it was.
func _test_lab(t: SceneTree) -> void:
	var lab: Control = load("res://scripts/ui/sound_lab.gd").new()
	t.root.add_child(lab)
	t.check(lab.sound()["parts"] == ["snap", "crack", "whiz"], "Lab: a near rifle round snaps, cracks and whizzes")
	lab.shot["mach"] = 0.9
	t.check(lab.sound()["parts"] == ["whiz"], "Lab: a slow one only whizzes")
	lab.set_value("wake_hz", 8000.0)
	lab.set_value("tail", 0.1)
	var out: String = lab.export_text()
	lab.reset()
	t.check(CrackSynth.tune == CrackSynth.DEFAULTS and CrackSynth.types == CrackSynth.TYPES, "Lab: reset is what the game ships")
	t.check(lab.import_text(out) and CrackSynth.tune["wake_hz"] == 8000.0 and CrackSynth.types["rifle"]["tail"] == 0.1 and not lab.import_text("nonsense"), "Lab: an export loads back")
	lab.reset()
	# The curves shape the sound, and flat ones change nothing
	var dice := RandomNumberGenerator.new()
	var built := func() -> PackedByteArray:
		dice.seed = 5
		CrackSynth.retune()
		return CrackSynth.make(2.0, 0.0003, 0.004, [], dice, "rifle", 2.7).data
	var plain: PackedByteArray = built.call()
	lab.choose("whiz")
	lab.set_value("part:gain", 0.0)
	var no_whiz: PackedByteArray = built.call()
	lab.reset()
	CrackSynth.layers["whiz"]["pitch"] = [[0.0, 2.0], [1.0, 2.0]]
	var higher: PackedByteArray = built.call()
	lab.reset()
	t.check(plain != no_whiz and plain != higher and built.call() == plain, "Lab: a part's volume and pitch curve change it, and reset puts it back")
	# The designed gunshot: every layer is heard, the limiter holds, and the export carries it
	var shot: Control = lab.gunshot
	var made: GDScript = load("res://scripts/ui/sound_lab_shot.gd")
	# Untouched, it is the game's shot: the recording, its echo and the action 7 dB down, both sides
	for side in [0, 1]:
		var whole: PackedFloat32Array = made.render(shot.design, made.PARTS, null, 0.0, side)
		var bang: PackedFloat32Array = made.take("rifle_west_own", 0, side)
		var echo: PackedFloat32Array = made.take("rifle_west_own_echo", 0, side)
		var bolt: PackedFloat32Array = made.take("rifle_west_action", 0, side)
		var off := 0.0
		for i in range(0, whole.size(), 7):
			var game := (bang[i] if i < bang.size() else 0.0) + (echo[i] if i < echo.size() else 0.0) + db_to_linear(-7.0) * (bolt[i] if i < bolt.size() else 0.0)
			off = maxf(off, absf(whole[i] - clampf(game, -1.0, 1.0)))
		t.check(off < 0.001 and whole.size() == maxi(bang.size(), echo.size()), "Lab: the gunshot editor starts as the game's own shot, side %d" % side)
	t.check(made.peak_of(made.render(shot.designs["far"])) > 0.05, "Lab: and as the game's shot fired at you")
	for p in ["transient", "sub"]:
		shot.design[p]["gain"] = 0.5
	t.check(made.PARTS.all(func(p: String) -> bool: return made.peak_of(made.render(shot.design, [p])) > 0.02), "Lab: each of its layers sounds alone")
	shot.design["master"]["ceiling_db"] = -3.0
	shot.design["body"]["gain"] = 3.0
	t.check(made.peak_of(made.render(shot.design)) <= db_to_linear(-3.0) + 0.001, "Lab: the limiter holds its ceiling")
	var wave: PackedFloat32Array = made.blast(2000, 0.25, 7.2, 0.5)
	var back := int(0.0072 * made.rate())
	t.check(wave[0] == 1.0 and wave[int(0.0005 * made.rate())] < 0.0 and absf(wave[back] - 0.5) < 0.01, "Lab: the blast wave swings below zero and comes back off the ground")
	shot.set_value("master:low_db", 6.0)
	var said: String = lab.export_text()
	lab.reset()
	t.check(lab.import_text(said) and shot.design["master"]["low_db"] == 6.0, "Lab: the gunshot design comes back from an export")
	lab.reset()
	lab.show_tab("range")
	lab.range_scene.set_cover(true, true)
	lab.range_scene.fire()
	t.check(not lab.range_scene.sound._coming.is_empty(), "Lab: a shot on the range is heard")
	lab.range_scene.sound._coming.clear()
	lab.range_scene.away = 600.0
	lab.range_scene.miss = 3.0
	lab.range_scene.fire()
	t.check(lab.range_scene.sound._coming.any(func(c: Dictionary) -> bool: return c["kind"] in ["crack", "whiz"]) and lab.range_scene.sound._coming.any(func(c: Dictionary) -> bool: return (c["kind"] as String).ends_with("_boom") and float(c["wait"]) > 1.6), "Lab: from 600 m the bullet is heard, and the bang much later")
	CrackSynth.retune()
	lab.queue_free()

## The crack as built: the wave, the ground's answer when the geometry says, and returns from what is near.
func _test_crack(t: SceneTree) -> void:
	_test_lab(t)
	var dice := RandomNumberGenerator.new()
	var made := func(miss: float, mach: float) -> PackedFloat32Array:
		dice.seed = 5
		return _floats(CrackSynth.make(miss, 0.0003, 0.004, [], dice, "rifle", mach))
	t.check(_energy(made.call(2.0, 2.7), 0.1, 0.104) > 2.0 * _energy(made.call(2.0, 0.0), 0.1, 0.104), "Sound: a near supersonic bullet whizzes after its crack")
	t.check(made.call(20.0, 2.7) == made.call(20.0, 0.0), "Sound: a wide one only cracks")
	# The whiz falls as the path says: fast for a near pass, slower for a wide one, to the note over 1 + Mach
	var at := func(after: float, miss: float) -> float: return CrackSynth.doppler(after, miss, 2.7, 6600.0)
	t.check(at.call(0.001, 14.0) > at.call(0.05, 14.0) and at.call(0.05, 14.0) > at.call(0.2, 14.0), "Acoustics: a whiz falls in pitch")
	t.check(at.call(0.05, 140.0) > 1.5 * float(at.call(0.05, 14.0)), "Acoustics: a wider pass falls more slowly")
	t.check(absf(float(at.call(30.0, 14.0)) - 6600.0 / 3.7) < 20.0, "Acoustics: and settles at the note over 1 + Mach")
	# Which parts play is the bullet's doing: the same pass sounds at the same pitch and length
	var slow := GunshotAcoustics.pass_by("pistol_east", Vector3.ZERO, Vector3.FORWARD, Vector3(2.0, 0.0, -30.0), 400.0)
	t.check(float(slow["mach"]) < 1.0 and is_equal_approx(float(slow["miss"]), 2.0), "Acoustics: a slow pistol bullet still goes by")
	t.check(CrackSynth.whiz(2.0, slow["mach"], 9.0, dice).data.size() == CrackSynth.whiz(2.0, slow["mach"], 9.0, dice).data.size(), "Sound: and the same pass lasts the same")
	t.check(CrackSynth.doppler(-0.05, 14.0, 0.9, 2000.0) > CrackSynth.doppler(0.05, 14.0, 0.9, 2000.0), "Acoustics: a slow bullet's pitch is higher coming than going")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var bare := _floats(CrackSynth.make(3.0, 0.0003, 0.008, [], rng))
	rng.seed = 3
	var woods := _floats(CrackSynth.make(3.0, 0.0003, 0.008, [[0.12, 0.6, 5.0]], rng))
	t.check(_energy(bare, 0.0, 0.002) > 20.0 * _energy(bare, 0.004, 0.006), "Acoustics: the wave comes first and is over at once")
	t.check(_energy(bare, 0.008, 0.009) > 4.0 * _energy(bare, 0.006, 0.007), "Acoustics: the ground answers when the geometry says")
	t.check(_energy(woods, 0.12, 0.124) > 2.0 * _energy(bare, 0.12, 0.124), "Sound: a tree sends the crack back")
	# Each type of gun has its own: the bigger, the longer it goes on
	var lasts: Array = []
	for type in ["handgun", "rifle", "sniper", "autocannon", "tank"]:
		rng.seed = 3
		var x := _floats(CrackSynth.make(3.0, 0.0003, 0.008, [], rng, type))
		lasts.append(_energy(x, 0.02, 0.2) / _energy(x, 0.0, 0.02))
	t.check(range(4).all(func(i: int) -> bool: return lasts[i + 1] > lasts[i]), "Sound: a bigger gun's crack rolls on longer (%s)" % str(lasts))
	t.check(CrackSynth.type_of("pistol") == "handgun" and CrackSynth.type_of("machine_gun") == "rifle" and CrackSynth.type_of("marksman") == "sniper" and CrackSynth.type_of("tank") == "tank", "Sound: every weapon has a type of crack")

func _floats(w: AudioStreamWAV) -> PackedFloat32Array:
	var data := w.data
	var out := PackedFloat32Array()
	out.resize(data.size() / 2)
	for i in range(out.size()):
		out[i] = data.decode_s16(i * 2) / 32768.0
	return out

func _energy(x: PackedFloat32Array, from: float, to: float) -> float:
	var sum := 0.0
	for i in range(int(from * CrackSynth.RATE), int(to * CrackSynth.RATE)):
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
	var set: String = other.arm()["report"]
	# 343 m at 343 m/s is one second
	sound._on_shot(other, Vector3(343, 1.6, 0), Vector3.FORWARD)
	t.check(_kinds(sound) == [set + "_boom", set + "_near_echo"] and absf(float(sound._coming[0]["wait"]) - 1.0) < 0.001, "D14: a rifle 343 m off is heard a second later")
	t.check(float(sound._coming[0]["pitch"]) == 1.0 and sound._coming[0]["made"] is AudioStreamSynchronized, "Sound: its bang is mixed for the shot, not pitched")
	sound._coming.clear()
	# He stands 100 m to the north. A shot past the ear cracks first, one to the side or the other way does not
	var there := Vector3(0.0, 1.6, -100.0)
	var past := (Vector3(2.0, 1.6, 0.0) - there).normalized()
	sound._on_shot(other, there, past)
	t.check(_kinds(sound)[0] == "crack" and float(sound._coming[0]["wait"]) < float(sound._coming[1]["wait"]), "D14: a shot past you cracks before its blast arrives")
	var first: PackedByteArray = sound._coming[0]["made"].data
	t.check(float(sound._coming[0]["pitch"]) == 1.0, "Sound: a crack is not pitched either")
	var near: Dictionary = sound._coming[0]
	sound._play_at(near)
	var up: float = linear_to_db(clampf(float(near["gain"]), 0.003, 1.4)) + float(CrackSynth.tune["crack_up_db"])
	t.check(sound._voices.any(func(v: AudioStreamPlayer3D) -> bool: return v.stream == near["made"] and absf(v.volume_db - up) < 0.1 and v.max_db > up - 0.1), "Sound: a near crack is played turned up")
	sound._coming.clear()
	sound._on_shot(other, there, past)
	t.check(sound._coming[0]["made"].data != first, "Sound: no two cracks are the same")
	sound._coming.clear()
	sound._whiz("pistol_east", there, past, 400.0)
	t.check(_kinds(sound) == ["whiz"], "Sound: a slow bullet close by is a whiz with no crack")
	sound._coming.clear()
	sound._on_shot(other, there, Vector3.RIGHT)
	var beside := _kinds(sound)
	sound._coming.clear()
	sound._on_shot(other, there, Vector3.FORWARD)
	t.check(not beside.has("crack") and not _kinds(sound).has("crack"), "Sound: a shot cracks only ahead of the muzzle")
	_test_levels(t)
	_test_crack(t)
	# A wall 20 m from the muzzle stops the bullet, and with it the crack
	var free := GunshotAcoustics.crack("rifle_west", there, Vector3(0, 0, 1), Vector3(2, 1.6, 0), 400.0)
	t.check(not free.is_empty() and GunshotAcoustics.crack("rifle_west", there, Vector3(0, 0, 1), Vector3(2, 1.6, 0), 20.0).is_empty(), "Sound: a bullet that was stopped does not crack further on")
	sound._coming.clear()
	for m in ["leaf", "wood", "earth", "stone", "steel", "body"]:
		sound._on_struck(Vector3(5, 0, 0), Vector3.UP, m)
	t.check(_kinds(sound).size() == 5 and _kinds(sound).all(func(k: String) -> bool: return sound._streams.has(k)), "Sound: every material a bullet hits has its own sound")
	sound._coming.clear()
	for round in range(6):
		sound._on_shot(me, Vector3.ZERO, Vector3.FORWARD)
	t.check(sound._echo_of.size() == 1 and sound._making_way.size() == 5, "Sound: six shots leave one echo, and the five before make way for it")
	me.gun()["chamber"] = false
	me.begin("reload", 3.0)
	sound._on_did(me, ["reload"])
	t.check(_kinds(sound).filter(func(k: String) -> bool: return k != "brass").size() == 4, "Sound: an empty weapon is reloaded in four moves")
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
