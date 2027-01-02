class_name BaRender
extends RefCounted
## One event in, one sound out: {samples (mono, BaDsp.RATE), gain_db}. Loudness is compressed: a decibel
## of real difference is COMPRESS of one in playback, because no speaker gives 162 dB.

const REF_DB: float = 152.0 ## The peak at your own ear from your own rifle, which plays at 0 dB.
const COMPRESS: float = 0.25
const KNEE_DB: float = 130.0 ## Below this (~80 m for a rifle), distance drop steepens so far fire recedes.
## A 5.56 mm crack at the muzzle's speed, 3 m from the path, is as loud as CrackSynth's own level: the mix
## the game's cracks were picked in (rc.6, 8 dB up).
const CRACK_M: float = 3.0

## Two-slope loudness mapping: keeps near-to-mid shots punchy while letting distant fire recede.
static func level_db(level: float, compress: float = COMPRESS, trim: float = 0.0) -> float:
	if level >= KNEE_DB:
		return compress * (level - REF_DB) + trim
	var far_slope := minf(0.75, compress * 2.2)
	return compress * (KNEE_DB - REF_DB) + far_slope * (level - KNEE_DB) + trim

## Settings: {compress, trim_db, lod (0 near, 1 mid, 2 far), seed}
static func render(event: Dictionary, settings: Dictionary = {}) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(settings.get("seed", 1))
	var compress: float = settings.get("compress", COMPRESS)
	var trim: float = settings.get("trim_db", 0.0)
	var lod: int = settings.get("lod", 0)
	var gain := level_db(float(event.get("level", REF_DB)), compress, trim)
	match event["kind"]:
		"world": # any other sound of the place: a step, a hit, a case on the ground
			return {"samples": BaDsp.eq(event["samples"], event["bands"]), "gain_db": gain}
		"muzzle":
			return {"samples": _muzzle(event, lod, rng), "gain_db": minf(3.0, gain)}
		"echo":
			return {"samples": _echo(event, lod, rng), "gain_db": gain}
		"tail": # your own rifle's answer off open ground plays as loud as it was recorded
			return {"samples": _tail(event, rng), "gain_db": lerpf(gain + 1.5, trim, float(event["open"])) if event["own"] else gain + 1.5}
		"shock":
			return _shock(event, settings, rng)
		"whiz":
			if event["cracks"]: # under a crack it is part of the crack's own sound
				return {"samples": PackedFloat32Array(), "gain_db": -80.0}
			var made := BaCrack.whiz(event["miss"], event["mach"], float(event["weapon"]["bore_mm"]), rng)
			var loud := 1.0 / (1.0 + 0.25 * float(event["miss"]))
			return {"samples": BaDsp.samples(made), "gain_db": linear_to_db(loud) + trim}
		"mech":
			var x := BaDsp.take(String(event["weapon"]["action"]) + "_action", rng.randi() % 8).duplicate()
			return {"samples": BaDsp.eq(x, event["bands"]), "gain_db": linear_to_db(maxf(0.0001, float(event["gain"]))) - 7.0 + trim}
	return {"samples": PackedFloat32Array(), "gain_db": -80.0}

## The dry bang of this weapon: its recording, with the made blast mixed in by the profile.
static func source(w: Dictionary, own: bool, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var name_of: String = w["recording"]
	var index := rng.randi() % 16
	var dry := PackedFloat32Array()
	if own:
		dry = BaDsp.take(name_of + "_own", index).duplicate()
	else:
		for part in ["low", "mid", "high"]: # together: what was recorded ahead of the muzzle
			dry = BaDsp.add(dry, BaDsp.take(name_of + "_" + part, index), 1.0)
	if dry.is_empty():
		return BaDsp.blast(w["body_hz"], w["body_ms"], w["thump"], rng)
	if own: # your own rifle is the recording as it is: it was chosen by ear
		return dry
	var synth: float = w["synth"]
	var made := BaDsp.blast(w["body_hz"], w["body_ms"], w["thump"], rng)
	var top := BaDsp.peak(dry)
	var out := BaDsp.add(PackedFloat32Array(), dry, 1.0 - 0.3 * synth)
	out = BaDsp.add(out, made, synth * top / BaDsp.peak(made))
	return out

static func _muzzle(event: Dictionary, lod: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var x := source(event["weapon"], event["own"], rng)
	var bands: PackedFloat32Array = (event["bands"] as PackedFloat32Array).duplicate()
	for i in range(8): # the air is rough, so no two shots are alike
		bands[i] += rng.randf_range(-2.0, 2.0) * float(event.get("turbulence", 0.5))
	var ground: Dictionary = event["ground"]
	if not ground.is_empty() and lod < 2 and float(ground["late"]) < 0.05:
		x = BaDsp.add(x, x.duplicate(), float(ground["gain"]) * 0.6, int(maxf(1.0, float(ground["late"]) * BaDsp.RATE)), ground["lp_hz"])
	x = BaDsp.eq(x, bands)
	return BaDsp.smear(x, event["smear"], rng)

static func _echo(event: Dictionary, lod: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var x := source(event["weapon"], false, rng)
	x = BaDsp.eq(x, event["bands"])
	if lod == 0:
		var first := x.duplicate()
		for e: Dictionary in event["also"]:
			x = BaDsp.add(x, first, float(e["gain"]), int(float(e["late"]) * BaDsp.RATE), e["lp_hz"])
	return BaDsp.smear(x, 0.35, rng) # nothing comes back as clean as it left

## Open country: the recorded field's answer, as picked by ear. Closed in: the made one, as long as the
## place takes to fall silent. Between the two, some of each.
static func _tail(event: Dictionary, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var open: float = event["open"]
	var made := BaDsp.roll(event["rt60"], open, rng)
	BaDsp.normalise(made, 0.5)
	var x := BaDsp.add(PackedFloat32Array(), made, lerpf(1.0, 0.4, open))
	if open > 0.05:
		var name_of: String = event["weapon"]["recording"] + ("_own_echo" if event["own"] else "_near_echo")
		var real := BaDsp.take(name_of, rng.randi() % 16).duplicate()
		var fade_n := mini(real.size(), int(0.06 * BaDsp.RATE))
		for i in range(fade_n):
			real[i] *= i / float(fade_n)
		x = BaDsp.add(x, real, open)
	return BaDsp.eq(x, event["bands"])

static func _shock(event: Dictionary, settings: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var w: Dictionary = event["weapon"]
	var type := BaCrack.type_of(w["kind"])
	var made := BaCrack.make(event["miss"], event["seconds"], event["ground_late"], event["backs"], rng,
		type, event["mach"], float(w["bore_mm"]))
	var x := BaDsp.samples(made)
	var bands: PackedFloat32Array = (event["bands"] as PackedFloat32Array)
	# what is in the way, and the air over a long path, dull it; near by it is left exactly as made
	if bands[7] < -3.0 or event["blocked"]:
		x = BaDsp.eq(x, bands)
	var usual := BaSolver.peak(948.0 / 343.0, CRACK_M, 0.0057, 0.023)
	var loud := minf(1.4, sqrt(float(event["pascal"]) / usual)) * float(BaCrack.types[type]["level"])
	if loud <= 0.05:
		return {"samples": PackedFloat32Array(), "gain_db": -80.0}
	return {"samples": x, "gain_db": minf(3.0, linear_to_db(loud) + float(BaCrack.tune["crack_up_db"])) + float(settings.get("trim_db", 0.0))}
