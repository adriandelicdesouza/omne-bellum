class_name CountrySound
extends SoundBank
## What reaches your ears over the map: far fighting where there is a battle, guns where there are guns with
## shells, and your own hands on the paper. Quiet from high up, single shots close to the ground, and
## nothing at all where nothing happens.

const REACH_M: float = 80.0 ## Map metres at which a sound has lost half. assumption
const SHOTS_FROM_M: float = 110.0 ## Closer than this the flashes on the ground are heard one by one.
const BATTLE_GAP_SEC := Vector2(5.0, 13.0) ## The silence between two bursts of far fighting.
const GUN_GAP_SEC := Vector2(7.0, 20.0)
const EAR_LENS: float = 0.3839 ## tan(21°): the lens the distances above were set by ear with.
const SHELL_FLIES_SEC: float = 3.5

var view: ContinentView
var _battle_in: Dictionary = {} ## battle key -> seconds to its next sound
var _guns_in: Dictionary = {}
var _falling: Array[Dictionary] = []
var _shot_in: float = 0.0

func _open() -> void:
	for kind in ["distant_battle", "distant_artillery", "105mm_muzzle", "105mm_impact", "grenade_impact", "rifle_west_near", "rifle_west_far", "rifle_east_near", "rifle_east_far", "paper", "dig", "hammer"]:
		fetch(kind)

func watch(p_view: ContinentView) -> void:
	view = p_view
	view.flashed.connect(_on_flashed)
	view.finished.connect(func(at: Vector3) -> void: _say("hammer", at, 0.7))

static func gain_at(far: float) -> float:
	return 1.0 / (1.0 + pow(far / REACH_M, 1.2))

func _process(delta: float) -> void:
	var still := GameState.time_speed <= 0.0
	hold_still(still)
	if still or view == null or view.war == null:
		return
	_shot_in -= delta
	var war := view.war
	var places := view.battle_places()
	for key in _battle_in.keys():
		if not places.has(key):
			_battle_in.erase(key)
			_guns_in.erase(key)
	for key in places:
		if not _battle_in.has(key):
			_battle_in[key] = randf_range(0.0, 1.5)
			_guns_in[key] = randf_range(2.0, GUN_GAP_SEC.y)
		_battle_in[key] -= delta
		if _battle_in[key] <= 0.0:
			_battle_in[key] = _streams["distant_battle"].get_stream(0).get_length() + randf_range(BATTLE_GAP_SEC.x, BATTLE_GAP_SEC.y)
			_say("distant_battle", places[key], 0.8)
		_guns_in[key] -= delta
		if _guns_in[key] <= 0.0:
			_guns_in[key] = randf_range(GUN_GAP_SEC.x, GUN_GAP_SEC.y)
			var b: Dictionary = war.battles[key]
			if has_guns(war, b["from"], b["faction"]):
				_fire(view.centre_of(b["from"]), places[key])
			elif has_guns(war, b["to"], war.enemy_of(b["faction"])):
				_fire(view.centre_of(b["to"]), places[key])
	for f in _falling:
		f["in"] = float(f["in"]) - delta
		if float(f["in"]) <= 0.0:
			_say("105mm_impact", f["at"], 0.9)
	_falling = _falling.filter(func(f: Dictionary) -> bool: return float(f["in"]) > 0.0)

static func has_guns(war: CountryWar, coord: Vector2i, faction: String) -> bool:
	return war.items_in(coord, "shell_arty_105") > 0 and not war.vehicles_in(coord, faction, "towed_howitzer").is_empty()

func _fire(from: Vector3, to: Vector3) -> void:
	_say("105mm_muzzle" if _ear().distance_to(from) < SHOTS_FROM_M else "distant_artillery", from, 0.8)
	_falling.append({"in": SHELL_FLIES_SEC, "at": to})

func _on_flashed(at: Vector3) -> void:
	var far := _ear().distance_to(at)
	if _shot_in > 0.0 or far > SHOTS_FROM_M:
		return
	_shot_in = randf_range(0.08, 0.5)
	if randf() < 0.05:
		_say("grenade_impact", at, 0.8)
		return
	_say(("rifle_west_" if randf() < 0.5 else "rifle_east_") + ("near" if far < 35.0 else "far"), at, 0.6 * (1.0 - smoothstep(SHOTS_FROM_M * 0.7, SHOTS_FROM_M, far)))

func _ear() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector3.ZERO
	# The map is seen through a long lens from far off. Listen from where an ordinary lens would stand.
	var ahead := -cam.global_basis.z
	var far := cam.global_position.y / maxf(-ahead.y, 0.2)
	return cam.global_position + ahead * maxf(far, 0.0) * (1.0 - minf(tan(deg_to_rad(cam.fov) * 0.5) / EAR_LENS, 1.0))

func _say(kind: String, at: Vector3, loud: float) -> void:
	var far := _ear().distance_to(at)
	var gain := loud * gain_at(far)
	if gain > 0.01:
		_play_world(kind, at, gain, 18000.0 / (1.0 + far * 0.010))
