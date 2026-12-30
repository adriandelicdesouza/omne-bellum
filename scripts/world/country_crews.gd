class_name CountryCrews
extends Node3D
## The people who build, seen on the country map. Each base has the one crew the war gives it, at work on the one
## thing it is building or mending: they walk out from the base, dig or hammer, carry materials up, and wait
## when there are none. Only a picture of CountryWar.worksite(); nothing here changes the war.

const OWN_PEOPLE: int = 6 ## People of the town itself,
const HELPERS_MOST: int = 6 ## and soldiers who lend a hand,
const MEN_A_HELPER: int = 5 ## one for so many in the base.
const MAN: float = 0.46 ## A little larger than the garrison, so that work can be made out from above.
const PACE: float = 2.6 ## How fast they go, in model units a second of the game's clock.
const YARD: float = 4.6 ## Where they come out of the base and fetch things.
const ARRIVED: float = 0.12

enum Pose {WALK_A, WALK_B, DIG_LOW, DIG_HIGH, HAMMER_UP, HAMMER_DOWN, CARRY_A, CARRY_B, WAIT}

var view: ContinentView
var _crews: Dictionary = {} ## coord -> {site, stalled, spots, people: [{at, face, load, rest}]}
var _drawn: Array[MultiMeshInstance3D] = []
var _clock: float = 0.0


func setup(p_view: ContinentView) -> void:
	view = p_view
	for pose in Pose.size():
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = MultiMesh.new()
		mi.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		mi.multimesh.use_custom_data = true
		mi.multimesh.mesh = CountryModels.worker(pose)
		mi.material_override = PaintKit.paint(true)
		add_child(mi)
		_drawn.append(mi)


## Soldiers of a base who are out building instead of standing guard.
func helpers_at(coord: Vector2i) -> int:
	return maxi(0, (_crews[coord]["people"] as Array).size() - OWN_PEOPLE) if _crews.has(coord) and not _crews[coord]["site"].is_empty() else 0


## How many people are out at a base, and how many of them are at work this moment.
func count_at(coord: Vector2i) -> Array[int]:
	if not _crews.has(coord):
		return [0, 0]
	var people: Array = _crews[coord]["people"]
	return [people.size(), people.filter(func(p: Dictionary) -> bool: return p["busy"]).size()]


## Looks again at what every base is building. A few times a second is enough.
func look() -> void:
	var war: CountryWar = view.war
	var ours: Array = war.towns_of(view.viewer, true)
	for coord in _crews.keys():
		if not ours.has(coord):
			_crews.erase(coord)
	for coord in ours:
		var s: Dictionary = war.worksite(coord)
		if s.is_empty() and not _crews.has(coord):
			continue
		var crew: Dictionary = _crews.get_or_add(coord, {"site": "", "stalled": false, "spots": [], "people": []})
		var id: String = s.get("id", "")
		if not id.is_empty():
			crew["stalled"] = war.lacks_materials(coord, s)
			var many: int = OWN_PEOPLE + mini(HELPERS_MOST, war.men_in(coord, view.viewer) / MEN_A_HELPER)
			if id != crew["site"] or many > crew["people"].size():
				_send(coord, crew, s, maxi(many, crew["people"].size()))
		crew["site"] = id


func _send(coord: Vector2i, crew: Dictionary, s: Dictionary, many: int) -> void:
	crew["digging"] = BaseCatalog.is_dug_line(s["def_id"]) or s["def_id"] in ["rifle_pit", "dugout"]
	crew["spots"] = _spots(s, many)
	var c: Vector3 = view.centre_of(coord)
	var mid := Vector2(c.x, c.z)
	var to: Vector2 = crew["spots"][0][0] - mid
	var out: float = to.angle() if to.length() > YARD else 0.9
	crew["yard"] = mid + Vector2.from_angle(out) * YARD
	while crew["people"].size() < many:
		var i: int = crew["people"].size()
		crew["people"].append({"at": crew["yard"] + Vector2.from_angle(i * 2.4) * (0.4 + 0.15 * i), "face": 0.0, "load": i % 4 == 3, "rest": i * 0.35, "busy": false, "pose": Pose.WAIT})


## Where each of them stands to work: [place, the way they look].
func _spots(s: Dictionary, many: int) -> Array:
	var out: Array = []
	var c: Vector2 = HexMath.to_world_2d(s["hex_coord"], ContinentView.HEX_R)
	var a := Vector2(s["pos"].x, s["pos"].z)
	var foot: Vector2 = BaseCatalog.peek(s["def_id"])["footprint_m"]
	var line: bool = BaseCatalog.is_linear(s["def_id"])
	var yaw := Transform2D(-float(s["yaw_rad"]), Vector2.ZERO)
	for i in range(many):
		var p: Vector2
		var toward: Vector2
		if line:
			var b := Vector2(s["end_pos"].x, s["end_pos"].z)
			if s["end_pos"] == Vector3.ZERO:
				b = a + yaw * Vector2(0.0, foot.y * 0.5)
				a = a - yaw * Vector2(0.0, foot.y * 0.5)
			var on: Vector2 = a.lerp(b, (i + 0.5) / many)
			var side: Vector2 = (b - a).orthogonal().normalized() * (1.0 if i % 2 == 0 else -1.0)
			p = on + side * (foot.x * 0.5 + 0.3 + 0.35 * (i % 3))
			toward = on - p + (b - a).normalized() * 0.6
			a = Vector2(s["pos"].x, s["pos"].z)
		else:
			var turn: float = TAU * (i + 0.4 * sin(i * 3.7)) / many
			var way: Vector2 = Vector2.from_angle(turn)
			var half: Vector2 = foot * (0.4 if s["state"] == "blueprint" else 0.62) + Vector2(1.0, 1.0) # a scaffold is smaller than what it becomes
			var edge: float = minf(half.x / maxf(0.01, absf(way.x)), half.y / maxf(0.01, absf(way.y)))
			p = a + yaw * (way * edge)
			toward = a - p
		out.append([c + p * ContinentView.SCALE, atan2(toward.x, toward.y)])
	return out


## Moves everyone on by `delta` seconds of the game's clock.
func step(delta: float) -> void:
	_clock += minf(delta, 0.25)
	var at: Array[Array] = []
	for _pose in Pose.size():
		at.append([])
	for coord in _crews.keys():
		var crew: Dictionary = _crews[coord]
		var people: Array = crew["people"]
		for i in range(people.size() - 1, -1, -1):
			var p: Dictionary = people[i]
			if crew["site"].is_empty():
				if _walk(p, crew["yard"], delta, i):
					people.remove_at(i) # done for now, and back indoors
					continue
			else:
				_do(crew, p, i, delta)
			at[p["pose"]].append(_stand(p, i))
		if people.is_empty():
			_crews.erase(coord)
	var tint: Color = ContinentView.SIDE_COLORS[0]
	for pose in Pose.size():
		var mm: MultiMesh = _drawn[pose].multimesh
		var n: int = at[pose].size()
		if mm.instance_count < n:
			mm.instance_count = n + 16
		mm.visible_instance_count = n
		for k in range(n):
			mm.set_instance_transform(k, at[pose][k])
			mm.set_instance_custom_data(k, Color(tint, 1.0))


func _do(crew: Dictionary, p: Dictionary, i: int, delta: float) -> void:
	var spot: Array = crew["spots"][i]
	p["busy"] = false
	if i % 4 == 3 and not crew["stalled"]: # every fourth fetches and carries
		p["rest"] = float(p["rest"]) - delta
		if p["rest"] > 0.0:
			p["pose"] = Pose.WAIT
		elif _walk(p, spot[0] if p["load"] else crew["yard"], delta, i):
			p["load"] = not p["load"]
			p["rest"] = 1.2
		p["busy"] = true
		return
	p["load"] = false
	if not _walk(p, spot[0], delta, i):
		return
	p["face"] = spot[1]
	if crew["stalled"]:
		p["pose"] = Pose.WAIT
		return
	p["busy"] = true
	if crew["digging"]:
		p["pose"] = Pose.DIG_LOW if fposmod(_clock * 0.62 + i * 0.37, 1.0) < 0.55 else Pose.DIG_HIGH
	else:
		p["pose"] = Pose.HAMMER_UP if fposmod(_clock * 1.25 + i * 0.41, 1.0) < 0.6 else Pose.HAMMER_DOWN


## Takes somebody nearer to a place. Returns whether they are there.
func _walk(p: Dictionary, to: Vector2, delta: float, i: int) -> bool:
	var way: Vector2 = to - p["at"]
	var stride: float = PACE * (0.88 + 0.06 * (i % 5)) * delta
	if way.length() <= maxf(ARRIVED, stride):
		p["at"] = to
		return true
	p["at"] += way.normalized() * stride
	p["face"] = atan2(way.x, way.y)
	var left: bool = fposmod(_clock * 2.4 + i * 0.3, 1.0) < 0.5
	p["pose"] = (Pose.CARRY_A if left else Pose.CARRY_B) if p["load"] else (Pose.WALK_A if left else Pose.WALK_B)
	return false


func _stand(p: Dictionary, i: int) -> Transform3D:
	var x: float = p["at"].x
	var z: float = p["at"].y
	var sway: float = 0.06 * sin(_clock * 5.0 + i * 1.9) if p["busy"] else 0.0
	var turned := Basis(Vector3.UP, p["face"]) * Basis(Vector3.RIGHT, sway)
	return Transform3D(turned.scaled(Vector3.ONE * MAN), Vector3(x, view._footing(x, z), z))
