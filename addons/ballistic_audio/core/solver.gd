class_name BaSolver
extends RefCounted
## Turns one discharge, one listener, the surroundings and the air into the acoustic events that reach that
## listener. Pure: no sound is made here, so the same list can be heard, drawn and tested.
##
## Sources:
## [1] Rear to front 20 dB for a .308 and an AR-15, 15 dB for a 9 mm: Maher and Routh, AES 2025,
##     https://montanapbs.montana.edu/rmaher/publications/maher_aes_1025_380.pdf
## [2] Level against angle, L = D (1 - angle / 180) - C, D = 17.5 dB for small arms; wider at 125-500 Hz
##     than at high notes: https://dael.euracoustics.org/confs/fa2025/data/articles/000922.pdf
## [3] Whitham's peak pressure, 0.53 p0 (M^2 - 1)^(1/8) (d / b)^(3/4) (d / l)^(1/4):
##     https://stacks.cdc.gov/view/cdc/217132/cdc_217132_DS1.pdf
## [4] N-wave length, 1.82 M d b^(1/4) / (c (M^2 - 1)^(3/8) l^(1/4)): US patent 7292501.
##
## An event is a Dictionary. Every one has:
##   kind      muzzle, mech, echo, tail, shock or whiz
##   delay     seconds from the discharge until it reaches the ear
##   source    where it was made (the muzzle, a point on the bullet's path, the face that sent it back)
##   at        where it seems to come from: the source, or the edge it bent round
##   toward    unit vector from the ear to `at`, in world axes (BaSolver.bearing turns it to the listener's)
##   dist      metres from source to ear in a straight line
##   level     dB peak at the ear, before the per-band losses
##   bands     dB per BaAtmosphere.BANDS, on top of the level
##   weapon    the profile it was made with
##   lod       0 near, 1 mid, 2 far
## `loss` (muzzle, shock) says where the loss came from, and the rest is what the kind needs.

const OWN_M: float = 1.0 ## Your own muzzle, from behind.
const MID_M: float = 120.0 ## Beyond: fewer reflections.
const FAR_M: float = 450.0 ## Beyond: only what still carries, and renders are shared.
const WHIZ_M: float = 8.0
const DIRECTIVITY_BANDS: Array[float] = [0.65, 0.72, 0.80, 0.92, 1.05, 1.15, 1.22, 1.25] ## [2]
## What soft ground takes near its surface, mostly of the middle notes. assumption, after ISO 9613-2.
const GROUND_BANDS: Array[float] = [0.0, 0.0, 2.0, 7.0, 6.0, 2.0, 0.0, 0.0]

## The direction of an event as the listener hears it: degrees to the right of ahead, and above.
static func bearing(event: Dictionary, listener: Transform3D) -> Vector2:
	var v: Vector3 = listener.basis.inverse() * ((event["at"] as Vector3) - listener.origin)
	return Vector2(rad_to_deg(atan2(v.x, -v.z)), rad_to_deg(atan2(v.y, Vector2(v.x, v.z).length())))

## `shot`: {weapon, from, dir, own (bool), over (profile changes), path (BaTrajectory, else flown here),
## lod (to force a level of detail)}.
static func solve(shot: Dictionary, ear: Vector3, scene: BaScene, air: BaAtmosphere) -> Array:
	var w := BaLibrary.weapon(shot["weapon"], shot.get("over", {}))
	var from: Vector3 = shot["from"]
	var dir: Vector3 = (shot["dir"] as Vector3).normalized()
	var own: bool = shot.get("own", false)
	var out: Array = []
	var dist := OWN_M if own else from.distance_to(ear)
	var c := air.speed_towards(ear - from) if not own else air.speed_of_sound()
	var lod: int = shot.get("lod", 0 if own or dist < MID_M else (1 if dist < FAR_M else 2))

	var angle := 180.0 if own else rad_to_deg(dir.angle_to(ear - from))
	var turn: float = float(w["rear_db"]) * (0.5 - angle / 180.0)
	var bands := _travel_bands(from, ear, dist, scene, air)
	var blocked: Dictionary = {"db": PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0]), "blocked": false, "delta": 0.0, "leaves_m": 0.0}
	if not own:
		blocked = scene.obstruction(from, ear, c)
		var soft: bool = BaScene.surface(scene.ground_mat)["soft"]
		var high := maxf(0.0, from.y - scene.height(from.x, from.z)) + maxf(0.0, ear.y - scene.height(ear.x, ear.z))
		var grazing := clampf(1.0 - high / maxf(1.0, dist * 0.15), 0.0, 1.0)
		for i in range(8):
			var ground: float = GROUND_BANDS[i] * grazing * smoothstep(15.0, 200.0, dist) if soft else 0.0
			# the angle turns some notes more than others [2]
			bands[i] += turn * (DIRECTIVITY_BANDS[i] - 1.0) - ground - blocked["db"][i]
	var foliage := PackedFloat32Array()
	var barrier := PackedFloat32Array()
	for i in range(8):
		foliage.append(BaScene.FOLIAGE_DB_M[i] * minf(float(blocked["leaves_m"]), 200.0))
		barrier.append(float(blocked["db"][i]) - foliage[i])
	bands[7] += float(w.get("top_db", 0.0))
	bands[6] += float(w.get("top_db", 0.0)) * 0.6
	var level: float = float(w["spl_db"]) + turn - 20.0 * _log10(maxf(1.0, dist)) - (0.0 if own else air.shadow_db(from, ear))
	var seems := from
	var way := dist
	if blocked["blocked"]: # it comes over or round the edge: from there, and the longer way
		way = dist + float(blocked["delta"])
		seems = ear + ((blocked["edge"] as Vector3) - ear).normalized() * dist
	var muzzle := {"kind": "muzzle", "delay": 0.0 if own else way / c, "source": from, "at": seems, "level": level, "bands": bands, "dist": dist,
		"way_m": way, "edge": blocked.get("edge", from), "turbulence": air.turbulence,
		"loss": {"spreading": -20.0 * _log10(maxf(1.0, dist)), "directivity": turn, "wind": 0.0 if own else -air.shadow_db(from, ear),
			"air": _travel_bands(from, ear, dist, scene, air), "barrier": barrier, "foliage": foliage},
		"angle": angle, "own": own, "weapon": w, "ground": _bounce(from, ear, scene, c) if not own else {},
		"smear": clampf(smoothstep(150.0, 900.0, dist) * 2.0 * air.turbulence, 0.0, 1.0), "blocked": blocked["blocked"], "leaves_m": blocked["leaves_m"]}
	out.append(muzzle)

	_add_echoes(out, muzzle, from, ear, scene, c, lod)
	out.append(_tail(muzzle, ear, scene, c))

	if dist < float(w["action_reach_m"]):
		out.append({"kind": "mech", "delay": muzzle["delay"], "source": from, "at": seems, "dist": dist, "weapon": w, "own": own,
			"gain": float(w["action_gain"]) / (1.0 + maxf(0.0, dist - 1.0) * 0.25), "bands": bands})

	if not own:
		_add_passing(out, shot, w, from, dir, ear, scene, air, lod)
	for event: Dictionary in out:
		event["lod"] = lod
		event["toward"] = ((event["at"] as Vector3) - ear).normalized()
	return out

## For a sound that is not a shot: what the way to the ear takes of it, and where it seems to come from.
static func path(from: Vector3, ear: Vector3, scene: BaScene, air: BaAtmosphere) -> Dictionary:
	var dist := from.distance_to(ear)
	var bands := _travel_bands(from, ear, dist, scene, air)
	var at := from
	if dist > 2.0:
		var blocked := scene.obstruction(from, ear, air.speed_of_sound())
		for i in range(8):
			bands[i] -= blocked["db"][i]
		if blocked["blocked"]:
			at = ear + ((blocked["edge"] as Vector3) - ear).normalized() * dist
	return {"dist": dist, "bands": bands, "at": at}

## What air takes on the way, per band.
static func _travel_bands(from: Vector3, ear: Vector3, dist: float, _scene: BaScene, air: BaAtmosphere) -> PackedFloat32Array:
	var alpha := air.band_absorption()
	var out := PackedFloat32Array()
	out.resize(8)
	for i in range(8):
		out[i] = -minf(90.0, alpha[i] * dist)
	return out

## The sound off the ground arrives a little after the sound itself, and combs it.
static func _bounce(from: Vector3, ear: Vector3, scene: BaScene, c: float) -> Dictionary:
	var h1 := maxf(0.1, from.y - scene.height(from.x, from.z))
	var h2 := maxf(0.1, ear.y - scene.height(ear.x, ear.z))
	var flat := Vector2(from.x - ear.x, from.z - ear.z).length()
	var direct := Vector2(flat, h1 - h2).length()
	var way := Vector2(flat, h1 + h2).length()
	var surf := BaScene.surface(scene.ground_mat)
	return {"late": (way - direct) / c, "gain": float(surf["reflect"]) * direct / maxf(0.1, way), "lp_hz": float(surf["lp_hz"])}

## The two clearest separate echoes are events of their own, so that they come from their own side; the
## rest ride with the first of them.
static func _add_echoes(out: Array, muzzle: Dictionary, from: Vector3, ear: Vector3, scene: BaScene, c: float, lod: int) -> void:
	var all := scene.echoes(from, ear, c, 14 if lod == 0 else 6, lod)
	if all.is_empty():
		return
	var distinct: Array = all.filter(func(e: Dictionary) -> bool: return e["late"] > 0.05).slice(0, 2)
	var rest: Array = all.filter(func(e: Dictionary) -> bool: return not distinct.has(e))
	if distinct.is_empty():
		distinct = [rest.pop_front()]
	for i in range(distinct.size()):
		var e: Dictionary = distinct[i]
		var bands: PackedFloat32Array = (muzzle["bands"] as PackedFloat32Array).duplicate()
		for k in range(8):
			if BaAtmosphere.BANDS[k] > float(e["lp_hz"]):
				bands[k] -= 6.0 * (BaAtmosphere.BANDS[k] / float(e["lp_hz"]))
		out.append({"kind": "echo", "delay": float(muzzle["dist"]) / c + float(e["late"]), "source": e["at"], "at": e["at"], "bands": bands, "dist": muzzle["dist"],
			"level": float(muzzle["level"]) + 20.0 * _log10(float(e["gain"])), "weapon": muzzle["weapon"],
			"also": rest.map(func(r: Dictionary) -> Dictionary: return {"late": maxf(0.0, r["late"] - e["late"]), "gain": r["gain"] / e["gain"], "lp_hz": r["lp_hz"]}) if i == 0 else []})

## The late, unbroken answer of the place. Short and dense among walls and under a roof; in the open a long
## faint roll that comes after a silence. Its share of the sound grows with distance.
static func _tail(muzzle: Dictionary, ear: Vector3, scene: BaScene, c: float) -> Dictionary:
	var around := scene.surroundings(ear)
	var closed: float = around["closed"]
	var leafy := clampf(float(around["trees"]) / 25.0, 0.0, 1.0)
	var sends := clampf(float(around["reflect"]) * closed, 0.01, 0.97)
	var rt60 := clampf(-13.8 * float(around["path"]) / (c * log(sends)), 0.12, 4.0)
	rt60 = maxf(rt60, lerpf(0.5, 1.6, leafy))
	# assumption: how far under the direct sound the answer lies close by
	var under := lerpf(-16.0, -7.0, closed) + 4.0 * leafy + (3.0 if around["roof"] else 0.0)
	under = minf(-3.0, under + 6.0 * _log10(maxf(1.0, float(muzzle["dist"]) / 30.0))) + scene.tail_db
	var bands: PackedFloat32Array = (muzzle["bands"] as PackedFloat32Array).duplicate()
	for i in range(8): # what comes back has been dulled by what it met
		bands[i] = bands[i] * 0.6 - maxf(0.0, i - 3.0) * lerpf(4.0, 1.5, closed)
	return {"kind": "tail", "delay": muzzle["delay"], "source": muzzle["source"], "at": muzzle["at"], "level": float(muzzle["level"]) + under, "bands": bands,
		"dist": muzzle["dist"], "rt60": rt60, "open": clampf(1.0 - closed * 1.6, 0.0, 1.0), "weapon": muzzle["weapon"], "own": muzzle["own"]}

## The bullet's own sounds: its shock wave, and its pass.
static func _add_passing(out: Array, shot: Dictionary, w: Dictionary, from: Vector3, dir: Vector3, ear: Vector3, scene: BaScene, air: BaAtmosphere, lod: int) -> void:
	var path: BaTrajectory = shot.get("path")
	if path == null:
		path = BaTrajectory.fly(from, dir, float(w["speed"]), float(w["g7"]), air.wind, 900.0, scene.trace, air)
	var near := path.closest(ear)
	if near.is_empty():
		return
	var c := air.speed_towards(ear - (near["pos"] as Vector3))
	var wide := float(w["bore_mm"]) * 0.001
	var long := float(w["bullet_mm"]) * 0.001
	var wave := path.shock(ear, c)
	if not wave.is_empty():
		var source: Vector3 = wave["source"]
		var miss: float = wave["miss"]
		var mach: float = wave["mach"]
		var cover := scene.obstruction(source, ear, c)
		var bands := _travel_bands(source, ear, source.distance_to(ear), scene, air)
		for i in range(8):
			bands[i] -= cover["db"][i]
		var pascal := peak(mach, miss, wide, long)
		var seems := source
		var extra := 0.0
		if cover["blocked"]:
			extra = float(cover["delta"]) / c
			seems = ear + ((cover["edge"] as Vector3) - ear).normalized() * source.distance_to(ear)
		out.append({"kind": "shock", "delay": float(wave["delay"]) + extra, "source": source, "at": seems, "edge": cover.get("edge", source),
			"loss": {"air": _travel_bands(source, ear, source.distance_to(ear), scene, air), "barrier": cover["db"]}, "bands": bands, "dist": source.distance_to(ear),
			"level": 20.0 * _log10(pascal / 0.00002), "pascal": pascal, "mach": mach, "miss": miss, "seconds": length(mach, miss, wide, long, c),
			"weapon": w, "blocked": cover["blocked"], "reach": path.length(),
			"ground_late": _bounce(source, ear, scene, c)["late"], "backs": _backs(path, wave, pascal, ear, scene, wide, long, c) if lod == 0 else []})
	if near["end"] or float(near["miss"]) >= WHIZ_M:
		return
	var mach_by: float = float(near["speed"]) / c
	out.append({"kind": "whiz", "delay": float(near["time"]) + float(near["miss"]) / c, "source": near["pos"], "at": near["pos"], "dist": near["miss"],
		"miss": near["miss"], "mach": mach_by, "cracks": not wave.is_empty(), "weapon": w,
		"bands": _travel_bands(near["pos"], ear, float(near["miss"]), scene, air),
		"level": 110.0 - 10.0 * _log10(maxf(0.5, float(near["miss"])))})

## The same shock off the trees and walls about: [s later than the wave itself, strength against it, miss].
static func _backs(path: BaTrajectory, wave: Dictionary, pascal: float, ear: Vector3, scene: BaScene, wide: float, long: float, c: float) -> Array:
	var things: Array = []
	for tree in scene.trees_about(ear, 60.0):
		var at: Vector3 = tree["pos"] + Vector3.UP * float(tree["size"]) * 0.5
		if at.distance_squared_to(ear) < 3600.0:
			things.append([at, float(tree["size"]) * 0.3])
	for box in scene.boxes_about(ear, 60.0):
		var half: Vector3 = box["half"]
		if box["mat"] != "leaf" and (box["c"] as Vector3).distance_squared_to(ear) < 3600.0 and half.y > 0.3:
			things.append([box["c"], maxf(half.x, half.z) * minf(half.y, 2.0)])
	things.sort_custom(func(a: Array, b: Array) -> bool: return (a[0] as Vector3).distance_squared_to(ear) < (b[0] as Vector3).distance_squared_to(ear))
	var out: Array = []
	for thing in things.slice(0, 40):
		var there := path.shock(thing[0], c)
		if there.is_empty():
			continue
		var on: float = (thing[0] as Vector3).distance_to(ear)
		var late: float = float(there["delay"]) + on / c - float(wave["delay"])
		var much: float = peak(there["mach"], there["miss"], wide, long) / pascal * float(thing[1]) / (float(thing[1]) + on)
		if late > 0.001 and late < BaCrack.SECONDS - 0.02 and much > 0.02:
			out.append([late, minf(much, 0.8), there["miss"]])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	return out.slice(0, 14)

static func peak(mach: float, miss: float, wide: float, long: float) -> float:
	return 0.53 * 101325.0 * pow(mach * mach - 1.0, 0.125) * pow(wide / maxf(0.5, miss), 0.75) * pow(wide / long, 0.25) ## [3]

static func length(mach: float, miss: float, wide: float, long: float, c: float = 343.0) -> float:
	return 1.82 * mach * wide * pow(maxf(0.5, miss), 0.25) / (c * pow(mach * mach - 1.0, 0.375) * pow(long, 0.25)) ## [4]

static func _log10(x: float) -> float:
	return log(maxf(x, 0.000000001)) / log(10.0)
