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
		for part in ["own", "own_echo", "near", "side", "rear", "near_echo", "far"]:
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
		var bang := _samples(set + "_near")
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

## Strength of the blast and all that is heard of one shot in this direction.
func _loud(sound: FightSound, who: Rifleman, from: Vector3, dir: Vector3) -> Array:
	sound._coming.clear()
	sound._on_shot(who, from, dir.normalized())
	var set: String = who.arm()["report"]
	var sum := 0.0
	for s in sound._coming:
		if String(s["kind"]).begins_with(set) and not String(s["kind"]).ends_with("echo"):
			sum += pow(float(s["gain"]), 2.0)
	return [sqrt(sum), _kinds(sound)]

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
	var me: Rifleman = f.men[0]
	var other: Rifleman = f.men[1]
	me.player = true
	other.player = false
	sound.ear = Vector3(0, 1.6, 0)
	# 343 m at 343 m/s is one second
	sound._on_shot(other, Vector3(343, 1.6, 0), Vector3.FORWARD)
	t.check(_kinds(sound) == [other.arm()["report"] + "_far"] and absf(float(sound._coming[0]["wait"]) - 1.0) < 0.001, "D14: a rifle 343 m off is heard a second later, as a far one")
	sound._coming.clear()
	sound._on_shot(other, Vector3(20, 1.6, 0), Vector3.FORWARD)
	t.check(_kinds(sound) == [other.arm()["report"] + "_side", other.arm()["report"] + "_near_echo"], "Sound: a near one is a bang and its echo")
	sound._coming.clear()
	# He stands 100 m to the north. A shot past the ear cracks first, one to the side or the other way does not
	var there := Vector3(0.0, 1.6, -100.0)
	sound._on_shot(other, there, (Vector3(2.0, 1.6, 0.0) - there).normalized())
	t.check(_kinds(sound)[0] == "crack" and float(sound._coming[0]["wait"]) < float(sound._coming[1]["wait"]), "D14: a shot past you cracks before its blast arrives")
	var toward := _loud(sound, other, there, Vector3(0.05, 0.0, 1.0))
	var across := _loud(sound, other, there, Vector3.RIGHT)
	var away := _loud(sound, other, there, Vector3.FORWARD)
	t.check(toward[0] > across[0] and across[0] > away[0] and away[1].filter(func(k: String) -> bool: return k == "crack").is_empty() and not across[1].has("crack"), "Sound: a shot is loudest ahead of the muzzle, faintest behind, and cracks only ahead")
	t.check(FightSound.heard_from(10.0) == "near" and FightSound.heard_from(90.0) == "side" and FightSound.heard_from(170.0) == "rear", "Sound: front, side and rear have recordings of their own")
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
	for e in ["step", "draw", "climb", "care", "throw", "click", "empty", "land"]:
		for p in sound._local:
			p.stop()
		sound._on_did(me, [e, 4.0])
		await t.process_frame
		t.check(sound._local.any(func(p: AudioStreamPlayer) -> bool: return p.playing), "Sound: one hears oneself (%s)" % e)
	await _test_foley(t, sound, me)
	sound._on_burst(Vector3(3, 0, 0), "frag")
	t.check(sound.deafened > 0.7, "Sound: a grenade at 3 m stuns the ear")
	t.root.remove_child(sound)
	sound.free()
	cam.free()

func _test_country(t: SceneTree) -> void:
	t.check(CountrySound.gain_at(0.0) == 1.0 and is_equal_approx(CountrySound.gain_at(CountrySound.REACH_M), 0.5) and CountrySound.gain_at(400.0) < 0.15, "Sound: fighting is faint from high above the map")
	var sound := CountrySound.new()
	t.root.add_child(sound)
	await t.process_frame
	t.check(sound._voices.all(func(v: AudioStreamPlayer3D) -> bool: return not v.playing) and sound._loops.is_empty(), "Sound: a country at peace is silent")
	sound._fire(Vector3(10, 0, 0), Vector3(20, 0, 0))
	t.check(sound._falling.size() == 1 and float(sound._falling[0]["in"]) > 1.0, "Sound: a gun fires first and its shell lands later")
	t.check(sound._streams["distant_battle"].get_stream(0).get_length() > 2.0, "Sound: a far battle lasts a while")
	t.root.remove_child(sound)
	sound.free()
