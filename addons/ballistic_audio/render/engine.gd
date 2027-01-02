class_name BaEngine
extends Node
## Plays the battle: solves each shot, renders each event (far ones off the main thread and cached) and
## sounds it when it gets to the listener. Voices are pooled; what cannot be heard is culled and counted.

signal solved(shot: Dictionary, events: Array) ## For anything that wants to draw what was worked out.
signal sounded(event: Dictionary)

const VOICES: int = 64
const MID_M: float = BaSolver.MID_M
const FAR_M: float = BaSolver.FAR_M ## Beyond: renders are shared by weapon, distance and angle.
const MERGE_M: float = 600.0 ## Beyond: fire from one quarter at one moment is one sound.
const MERGE_SEC: float = 0.35
const SECTOR_DEG: float = 30.0
const AUDIBLE_DB: float = -52.0
const VARIANTS: int = 4
const LATE_MAX: float = 0.3 ## A sound this overdue is left out: heard late, it would be a shot that never was.
const CACHE_DB: float = 1.5 ## Renders are shared only between events whose losses agree this closely in every band.

var scene: BaScene = BaScene.new()
var air: BaAtmosphere = BaAtmosphere.make()
var listener_of: Callable = Callable() ## () -> Transform3D; the camera without one.
var compress: float = BaRender.COMPRESS
var trim_db: float = 0.0
var muffle_hz: float = 20500.0 ## A game turns this down for a stunned ear.
var bus: StringName = &"Master"
var shock_bus: StringName = &"BaCrack"
var gun_bus: StringName = &"BaGun"
var paused: bool = false: set = set_paused
var threaded: bool = true
var muted: Array = [] ## Kinds of event left unplayed, to hear the rest alone.
var quality: int = -1 ## Forces a level of detail (0 near, 1 mid, 2 far) on every shot; -1 goes by distance.

var stats := {"shots": 0, "events": 0, "culled": 0, "dropped": 0, "stale": 0, "reused": 0, "shed": 0, "merged": 0, "clusters": 0, "cache_hits": 0, "solve_ms": 0.0, "render_ms": 0.0, "late_ms": 0.0, "near": 0, "mid": 0, "far": 0}

var _clock: float = 0.0
var _mix_in: float = 1.0
var _waiting: Array[Dictionary] = []
var _voices: Array[AudioStreamPlayer3D] = []
var _cache: Dictionary = {}
var _tails: Dictionary = {} ## shooter -> voice with its last tail
var _fading: Array[AudioStreamPlayer3D] = []
var _rng := RandomNumberGenerator.new()
var _clusters: Dictionary = {}
var _mutex := Mutex.new()
var _making: Dictionary = {} ## key -> renders of it under way
var _like: Dictionary = {} ## "kind weapon lod" -> the latest render of that sort, to fall back on when busy
var _under_way: Array[int] = [] ## Tasks handed to the pool and not yet seen finished.
## Renders allowed under way at once before the engine starts to save work.
var budget: int = maxi(4, OS.get_processor_count() - 2)

func _ready() -> void:
	_ensure_bus(shock_bus)
	_ensure_bus(gun_bus)
	for i in range(VOICES):
		var v := AudioStreamPlayer3D.new()
		v.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		v.panning_strength = 0.8
		v.attenuation_filter_cutoff_hz = 20500.0 # or Godot dulls whatever plays quietly
		v.max_db = 12.0
		add_child(v)
		_voices.append(v)
	BaMix.refresh()
	BaCrack.warm()
	preload_sources()

func _ensure_bus(name_of: StringName) -> void:
	if name_of == &"" or AudioServer.get_bus_index(name_of) >= 0:
		return
	var idx := AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, name_of)
	AudioServer.set_bus_send(idx, bus)

## Every recording any weapon asks for, loaded before the first shot (and before any thread reads them).
static func preload_sources() -> void:
	for id in BaLibrary.ids():
		var w := BaLibrary.weapon(id)
		for part in ["own", "low", "mid", "high", "own_echo", "near_echo"]:
			BaDsp.takes(String(w["recording"]) + "_" + part)
		BaDsp.takes(String(w["action"]) + "_action")

func listener() -> Transform3D:
	if listener_of.is_valid():
		return listener_of.call()
	var cam := get_viewport().get_camera_3d()
	return cam.global_transform if cam != null else Transform3D.IDENTITY

func active_voices() -> int:
	return _voices.filter(func(v: AudioStreamPlayer3D) -> bool: return v.playing).size()

func pending() -> int:
	return _waiting.size()

func projectiles() -> int:
	var shots: Dictionary = {}
	for job in _waiting:
		if job["event"]["kind"] in ["shock", "whiz"]:
			shots[job["shot"]] = true
	return shots.size()

func stop_all() -> void:
	_waiting.clear()
	_clusters.clear()
	for task in _under_way:
		WorkerThreadPool.wait_for_task_completion(task)
	_under_way.clear()
	for v in _voices:
		v.stop()

## Forgets the shared renders, after anything they depend on has changed.
func flush() -> void:
	_mutex.lock()
	_cache.clear()
	_like.clear()
	_mutex.unlock()
	stats["late_ms"] = 0.0

func set_paused(value: bool) -> void:
	paused = value
	for v in _voices:
		v.stream_paused = value

## `shot` as BaSolver.solve takes it, with `shooter` (any id) so that one man's burst shares one tail.
## Returns the events worked out.
func fire(shot: Dictionary) -> Array:
	var ear := listener()
	var began := Time.get_ticks_usec()
	if quality >= 0:
		shot = shot.merged({"lod": quality}, true)
	var events := BaSolver.solve(shot, ear.origin, scene, air)
	stats["solve_ms"] = lerpf(stats["solve_ms"], (Time.get_ticks_usec() - began) / 1000.0, 0.2)
	stats["shots"] += 1
	var number: int = stats["shots"]
	solved.emit(shot, events)
	for event: Dictionary in events:
		if not muted.has(event["kind"]):
			_take(event, shot, number)
	return events

## Any other sound of the place (a step, a hit, a case on the ground, a blast), heard from `at` as the way
## there leaves it: what air and walls take, the direction it comes from, the listener's stunned ear and the
## mix. `gain_db` is how loud the game wants it, spreading included; the delay is the caller's. `made` is
## used instead of the recording of that name.
func emit(sound: String, at: Vector3, gain_db: float, pitch: float = 1.0, made: PackedFloat32Array = PackedFloat32Array()) -> void:
	var group := BaMix.group(sound)
	if gain_db + BaMix.db(group) + trim_db < AUDIBLE_DB:
		stats["culled"] += 1
		return
	if _under_way.size() >= budget * 3:
		stats["shed"] += 1
		return
	var x := made if not made.is_empty() else BaDsp.take(sound, _rng.randi()).duplicate()
	if x.is_empty():
		return
	var way := BaSolver.path(at, listener().origin, scene, air)
	var event := {"kind": "world", "group": group, "sound": sound, "samples": x, "bands": way["bands"], "dist": way["dist"], "at": way["at"], "level": BaRender.REF_DB + gain_db / compress, "pitch": pitch}
	var settings := {"compress": compress, "trim_db": trim_db, "lod": 0, "seed": _rng.randi()}
	var job := {"event": event, "due": _clock, "shot": 0, "shooter": -1, "made": {}, "task": -1, "lod": 0, "extra": [], "key": "", "settings": settings}
	stats["events"] += 1
	if threaded:
		job["task"] = WorkerThreadPool.add_task(_work.bind(job, settings, ""))
		_under_way.append(job["task"])
	else:
		_work(job, settings, "")
	_waiting.append(job)

func _take(event: Dictionary, shot: Dictionary, number: int) -> void:
	var dist: float = event.get("dist", 0.0)
	var level: float = event.get("level", BaRender.REF_DB)
	if event["kind"] in ["muzzle", "echo", "tail"] and BaRender.level_db(level, compress, trim_db) < AUDIBLE_DB:
		stats["culled"] += 1
		return
	var lod: int = event.get("lod", 0)
	if event["kind"] == "muzzle":
		stats[["near", "mid", "far"][lod]] += 1
	if event["kind"] == "muzzle" and dist > MERGE_M and _merge(event, level):
		return
	stats["events"] += 1
	var job := {"event": event, "due": _clock + float(event["delay"]), "shot": number, "shooter": shot.get("shooter", number), "made": {}, "task": -1, "lod": lod, "extra": []}
	if event["kind"] == "muzzle" and dist > MERGE_M:
		stats["clusters"] += 1
		_clusters[_cluster_of(event)] = job
	var key := _key(event, lod, shot)
	job["key"] = key
	var settings := {"compress": compress, "trim_db": trim_db, "lod": lod, "seed": _rng.randi()}
	if lod == 0 and event["kind"] in ["muzzle", "shock"] and not bool(event.get("own", false)):
		var ear := listener()
		var off: Vector3 = (event["at"] as Vector3) - ear.origin
		if off.length() > 1.5:
			var local: Vector3 = ear.basis.inverse() * off
			settings["az"] = atan2(local.x, -local.z)
	job["settings"] = settings
	if key != "":
		_mutex.lock()
		var ready: int = (_cache.get(key, []) as Array).size()
		var coming: int = _making.get(key, 0)
		if ready + coming >= VARIANTS: # enough of this one exist or are on their way: wait for one of those
			_mutex.unlock()
			stats["cache_hits"] += 1
			_waiting.append(job)
			return
		_making[key] = coming + 1
		_mutex.unlock()
	# your own shot cannot wait for a thread; nothing else is due so soon
	if not threaded or (event.get("own", false) and event["kind"] in ["muzzle", "mech"]):
		_work(job, settings, key)
		_waiting.append(job)
		return
	if _under_way.size() >= budget: # busy: a like sound will do, or for the lesser parts none
		var like := _borrow(job, _family(event, lod))
		if like.is_empty() and (not (event["kind"] in ["muzzle", "shock"]) or _under_way.size() >= budget * 3):
			stats["shed"] += 1
			_give_up(key)
			return
		if not like.is_empty():
			stats["reused"] += 1
			_give_up(key)
			job["key"] = ""
			job["made"] = like
			_waiting.append(job)
			return
	job["task"] = WorkerThreadPool.add_task(_work.bind(job, settings, key), dist < MID_M)
	_under_way.append(job["task"])
	_waiting.append(job)

func _family(event: Dictionary, lod: int) -> String:
	return "%s %s %d %d" % [event["kind"], (event.get("weapon", {}) as Dictionary).get("name", ""), lod, int(event.get("blocked", false))]

## The render of this key will not be made after all.
func _give_up(key: String) -> void:
	if key == "":
		return
	_mutex.lock()
	_making[key] = maxi(0, int(_making.get(key, 0)) - 1)
	_mutex.unlock()

## A finished render at this event's own loudness.
func _borrow(job: Dictionary, family: String) -> Dictionary:
	_mutex.lock()
	var like: Dictionary = _like.get(family, {})
	var out := {} if like.is_empty() else like.duplicate()
	_mutex.unlock()
	if not out.is_empty():
		_fit(out, job["event"])
	return out

func _fit(made: Dictionary, event: Dictionary) -> void:
	if (made["samples"] as PackedFloat32Array).is_empty():
		made["gain_db"] = -80.0
		return
	if event["kind"] == "shock":
		var type := BaCrack.type_of(event["weapon"]["kind"])
		var usual := BaSolver.peak(948.0 / 343.0, BaRender.CRACK_M, 0.0057, 0.023)
		var loud := minf(1.4, sqrt(float(event["pascal"]) / usual)) * float(BaCrack.types[type]["level"])
		made["gain_db"] = -80.0 if loud <= 0.05 else minf(3.0, linear_to_db(loud) + float(BaCrack.tune["crack_up_db"])) + trim_db
		return
	var level: float = event.get("level", BaRender.REF_DB)
	made["gain_db"] = BaRender.level_db(level, compress, trim_db) + float(made["off_db"])

## One of the renders kept under this key, at this event's own loudness. Empty if there is none yet.
func _shared(job: Dictionary) -> Dictionary:
	_mutex.lock()
	var shared: Array = _cache.get(job["key"], [])
	var out: Dictionary = {} if shared.is_empty() else (shared[_rng.randi() % shared.size()] as Dictionary).duplicate()
	var none_coming: bool = out.is_empty() and int(_making.get(job["key"], 0)) == 0
	_mutex.unlock()
	if none_coming: # it was forgotten: make it now
		_work(job, job["settings"], job["key"])
		return job["made"]
	if not out.is_empty():
		_fit(out, job["event"])
	return out

func _work(job: Dictionary, settings: Dictionary, key: String) -> void:
	var began := Time.get_ticks_usec()
	var made := BaRender.render(job["event"], settings)
	made["off_db"] = float(made["gain_db"]) - BaRender.level_db(float(job["event"].get("level", BaRender.REF_DB)), settings["compress"], settings["trim_db"])
	if settings.has("az") and not (made["samples"] as PackedFloat32Array).is_empty():
		var lr := BaDsp.binaural(made["samples"] as PackedFloat32Array, float(settings["az"]))
		made["stream"] = BaDsp.wav_stereo(lr[0], lr[1])
		made["binaural"] = true
	else:
		made["stream"] = BaDsp.wav(made["samples"])
		made["binaural"] = false
	job["made"] = made
	made["ms"] = (Time.get_ticks_usec() - began) / 1000.0 # the main thread keeps the statistics
	_mutex.lock()
	_like[_family(job["event"], int(settings["lod"]))] = made
	if key != "":
		var shared: Array = _cache.get(key, [])
		if shared.size() < VARIANTS:
			shared.append(made)
			_cache[key] = shared
		_making[key] = maxi(0, int(_making.get(key, 0)) - 1)
		if _cache.size() > 400:
			_cache.erase(_cache.keys()[0])
	_mutex.unlock()

## The same weapon heard the same way sounds the same, so a few renders of it are enough: far off by weapon,
## distance and angle; near by the places of both to a metre or so, which covers a burst.
func _key(event: Dictionary, lod: int, shot: Dictionary) -> String:
	var kind: String = event["kind"]
	if kind == "mech":
		return ""
	var w: Dictionary = event["weapon"]
	var out := "%s %s %d %d %d %d" % [kind, w["name"], roundi(float(w["speed"]) / 10.0), int(w.get("suppressed", false)), int(event.get("own", false)), int(event.get("blocked", false))]
	# what air, walls, leaves and ground take, to the nearest CACHE_DB
	for db: float in event.get("bands", PackedFloat32Array()):
		out += " %d" % roundi(maxf(-90.0, db) / CACHE_DB)
	var ground: Dictionary = event.get("ground", {})
	if not ground.is_empty():
		out += " g%d %d" % [roundi(float(ground["late"]) * 2000.0), int(ground["lp_hz"])]
	out += " t%d s%d" % [roundi(float(event.get("turbulence", 0.0)) * 4.0), roundi(float(event.get("smear", 0.0)) * 5.0)]
	if kind in ["shock", "whiz"]:
		var az_key := ""
		if lod == 0 and kind == "shock":
			var ear := listener()
			var local: Vector3 = ear.basis.inverse() * ((event["at"] as Vector3) - ear.origin)
			az_key = " a%d" % roundi(rad_to_deg(atan2(local.x, -local.z)) / 15.0)
		return out + " %d %d %d %s%s" % [roundi(log(maxf(0.5, event["miss"])) * 3.0), roundi(float(event["mach"]) * 5.0), int(event.get("cracks", false)), (listener().origin / 4.0).round(), az_key]
	out += " %d %d %d %d" % [roundi(log(maxf(1.0, event["dist"])) * 6.0), roundi(float(event.get("angle", 0.0)) / 30.0),
		roundi(float(event.get("rt60", 0.0)) * 4.0), roundi(float(event.get("open", 0.0)) * 4.0)]
	if kind == "echo":
		out += " %s" % (event["at"] as Vector3).round()
	if lod == 0 and not event.get("own", false):
		var az_key := ""
		if kind == "muzzle":
			var ear := listener()
			var local: Vector3 = ear.basis.inverse() * ((event["at"] as Vector3) - ear.origin)
			az_key = " a%d" % roundi(rad_to_deg(atan2(local.x, -local.z)) / 15.0)
		out += " %s %s%s" % [((shot["from"] as Vector3) / 2.0).round(), (listener().origin / 2.0).round(), az_key]
	return out

func _cluster_of(event: Dictionary) -> String:
	var off: Vector3 = (event["at"] as Vector3) - listener().origin
	var sector := roundi(rad_to_deg(atan2(off.x, off.z)) / SECTOR_DEG)
	return "%d %d %s" % [sector, int((_clock + float(event["delay"])) / MERGE_SEC), event["weapon"]["name"]]

## Joins a far shot to one already on its way from that quarter at that moment.
func _merge(event: Dictionary, level: float) -> bool:
	var job: Dictionary = _clusters.get(_cluster_of(event), {})
	if job.is_empty():
		return false
	if (job["extra"] as Array).size() >= 12: # a dozen of one weapon from one quarter already: one more changes nothing
		stats["culled"] += 1
		return true
	var late := _clock + float(event["delay"]) - float(job["due"])
	(job["extra"] as Array).append([maxf(0.0, late), db_to_linear(compress * (level - float(job["event"]["level"])))])
	stats["merged"] += 1
	return true

func _process(delta: float) -> void:
	for v in _fading:
		v.volume_db -= 420.0 * delta
		if v.volume_db < -60.0:
			v.stop()
	_fading = _fading.filter(func(v: AudioStreamPlayer3D) -> bool: return v.playing)
	for i in range(_under_way.size() - 1, -1, -1):
		if WorkerThreadPool.is_task_completed(_under_way[i]):
			WorkerThreadPool.wait_for_task_completion(_under_way[i])
			_under_way.remove_at(i)
	_mix_in -= delta
	if _mix_in <= 0.0: # the player may have saved a change to the mix
		_mix_in = 1.0
		if BaMix.refresh():
			_mutex.lock()
			_cache.clear()
			_like.clear()
			_mutex.unlock()
	if paused:
		return
	_clock += delta
	var still: Array[Dictionary] = []
	for job in _waiting:
		var due: float = job["due"]
		# a far cluster waits a moment longer to gather what else comes
		var working: bool = job["task"] >= 0 and _under_way.has(job["task"])
		if due > _clock or (working and _clock - due <= LATE_MAX):
			still.append(job)
			continue
		if working: # too late to be of use; the render still goes into the cache
			stats["stale"] += 1
			continue
		if (job["made"] as Dictionary).is_empty():
			job["made"] = _shared(job)
			if (job["made"] as Dictionary).is_empty():
				if _clock - due > LATE_MAX:
					stats["stale"] += 1
				else:
					still.append(job)
				continue
		stats["late_ms"] = maxf(stats["late_ms"], (_clock - due) * 1000.0)
		_sound(job)
	_waiting = still
	for key in _clusters.keys():
		if float(_clusters[key]["due"]) <= _clock:
			_clusters.erase(key)

func _sound(job: Dictionary) -> void:
	var event: Dictionary = job["event"]
	var made: Dictionary = job["made"]
	if (made["samples"] as PackedFloat32Array).is_empty():
		return
	stats["render_ms"] = lerpf(stats["render_ms"], float(made.get("ms", stats["render_ms"])), 0.1)
	var stream: AudioStreamWAV = made["stream"]
	var gain: float = float(made["gain_db"]) + BaMix.db(String(event.get("group", event["kind"])))
	if not (job["extra"] as Array).is_empty():
		var x: PackedFloat32Array = (made["samples"] as PackedFloat32Array).duplicate()
		var one := x.duplicate()
		for more: Array in job["extra"]:
			x = BaDsp.add(x, one, minf(1.0, more[1]), int(float(more[0]) * BaDsp.RATE))
		stream = BaDsp.wav(x)
	var voice := _voice(gain)
	if voice == null:
		stats["dropped"] += 1
		return
	var ear := listener()
	var off: Vector3 = (event["at"] as Vector3) - ear.origin
	if bool(made.get("binaural", false)) and (job["extra"] as Array).is_empty():
		voice.panning_strength = 0.0
		voice.global_position = ear.origin - ear.basis.z * 0.5
	else:
		voice.panning_strength = 0.8
		# near the ear, for direction only: distance is in the sound already
		voice.global_position = ear.origin + (off.normalized() * 5.0 if off.length() > 1.5 and not event.get("own", false) else -ear.basis.z * 0.3)
	voice.stream = stream
	voice.pitch_scale = event.get("pitch", 1.0)
	var target_bus := shock_bus if event["kind"] in ["shock", "whiz"] else gun_bus
	voice.bus = target_bus if AudioServer.get_bus_index(target_bus) >= 0 else bus
	voice.volume_db = gain
	voice.attenuation_filter_cutoff_hz = muffle_hz
	voice.play()
	voice.stream_paused = paused
	if event["kind"] == "tail":
		var before: AudioStreamPlayer3D = _tails.get(job["shooter"])
		if before != null and before != voice and before.playing:
			_fading.append(before)
		_tails[job["shooter"]] = voice
	sounded.emit(event)

## A silent voice, or else the quietest one if it is quieter than the newcomer.
func _voice(gain: float) -> AudioStreamPlayer3D:
	var quietest: AudioStreamPlayer3D = null
	for v in _voices:
		if not v.playing:
			return _reuse(v)
		if quietest == null or v.volume_db < quietest.volume_db:
			quietest = v
	return _reuse(quietest) if quietest.volume_db < gain else null

func _reuse(v: AudioStreamPlayer3D) -> AudioStreamPlayer3D:
	_fading.erase(v)
	for id in _tails.keys():
		if _tails[id] == v:
			_tails.erase(id)
	return v

func _exit_tree() -> void:
	stop_all()
