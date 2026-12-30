class_name FightWorks
extends RefCounted
## The works of a base as a soldier meets them, beyond open trenches: dugouts he can go into, and what is
## still being built, with places for the men who build it (D10). FightGround digs with it, FightHandover fills it.

const DEEP: float = 2.0 ## assumption: floor of a dugout below the field; a man of 1.8 m can stand
const ROOM := Vector2(1.5, 1.7) ## Half the inside, across and along the way out.
const WALL: float = 1.0 ## Earth at the sides and the back.
const ROOF: float = 0.8 ## assumption: logs and earth over it
const ROOF_SIZE := Vector2(7.0, 5.65) ## Over the walls and the edge of the pit.
const ROOF_Y: float = -0.875
const DOOR: float = 0.8 ## Half the doorway.
const LEVEL_R: float = 4.6
const HOLDS: int = 10 ## CountryTrenches.DUGOUT_MEN
const BUSY_MOST: int = 5 ## Men who work at once; the others keep watch.
const APART_M: float = 2.6

var ground: FightGround
var dugouts: Array[Dictionary] = [] ## {at: Vector2, way: Vector2 to its door, yaw, floor}
var plans: Array[Dictionary] = [] ## Unfinished: {kind, a, b, done}
var spots: Array[Dictionary] = [] ## Where men can work now: {pos, face}

func _init(p_ground: FightGround) -> void:
	ground = p_ground

## A dugout near `at` whose door looks along `way`, joined to the nearest trench. Set back or aside when a
## bend of the trench or a house is in the way. False when there is no room for it.
func dig(at: Vector2, way: Vector2) -> bool:
	var aside := way.orthogonal()
	for side: float in [0.0, 2.0, -2.0, 4.0, -4.0, 6.0, -6.0]:
		for back: float in [0.0, 1.0, 2.0, 3.0]:
			var p := at + aside * side - way * back
			var door := p + way * ROOM.y
			var to := _trench_near(door)
			if _open(p) and (to == Vector2.INF or (to - door).dot(way) > 1.4):
				_put(p, way, to if to != Vector2.INF and to.distance_to(door) < 9.0 else door + way * 3.0)
				return true
	return false

func _open(p: Vector2) -> bool:
	if maxf(absf(p.x), absf(p.y)) > FightGround.HALF - 12.0 or absf(p.x) < 6.5: # the road
		return false
	for h in ground.houses:
		if Vector2(h["pos"].x, h["pos"].z).distance_to(p) < 3.5 + Vector2(h["size"].x, h["size"].z).length() * 0.5:
			return false
	for d in dugouts:
		if p.distance_to(d["at"]) < 7.5:
			return false
	for leg in ground.trenches: # no trench may run through it
		if Geometry2D.get_closest_point_to_segment(p, leg[0], leg[1]).distance_to(p) < ROOM.x + WALL + 0.4:
			return false
	return true

func _trench_near(p: Vector2) -> Vector2:
	var best := Vector2.INF
	for leg in ground.trenches:
		var q := Geometry2D.get_closest_point_to_segment(p, leg[0], leg[1])
		if q.distance_to(p) < best.distance_to(p):
			best = q
	return best

func _put(p: Vector2, way: Vector2, to: Vector2) -> void:
	var y := ground.height(p.x, p.y)
	for iz in range(maxi(0, int(p.y - 9.0 + FightGround.HALF)), mini(FightGround.N, int(p.y + 10.0 + FightGround.HALF))):
		for ix in range(maxi(0, int(p.x - 9.0 + FightGround.HALF)), mini(FightGround.N, int(p.x + 10.0 + FightGround.HALF))):
			var i := iz * FightGround.N + ix
			var off := Vector2(ix - FightGround.HALF, iz - FightGround.HALF).distance_to(p)
			ground.heights[i] = lerpf(y, ground.heights[i], smoothstep(LEVEL_R, LEVEL_R + 3.5, off))
	dugouts.append({"at": p, "way": way, "yaw": atan2(way.x, way.y), "floor": y - DEEP})
	ground.trenches.append([p + way * ROOM.y, to, FightGround.TRENCH_DEPTH + 0.15])

## Where a point of a dugout lies on the ground: x across, y towards the door.
static func place(d: Dictionary, x: float, y: float) -> Vector2:
	var way: Vector2 = d["way"]
	return d["at"] + way * y + Vector2(way.y, -way.x) * x

static func _inside_of(d: Dictionary, p: Vector2) -> Vector2:
	var way: Vector2 = d["way"]
	var o: Vector2 = p - d["at"]
	return Vector2(o.dot(Vector2(way.y, -way.x)), o.dot(way))

## The dugout a man is in, or {}.
func dugout_at(p: Vector3) -> Dictionary:
	for d in dugouts:
		var o := _inside_of(d, Vector2(p.x, p.z))
		if absf(o.x) < ROOM.x and absf(o.y) < ROOM.y and p.y < float(d["floor"]) + 1.0:
			return d
	return {}

## After the trenches have been cut: the room itself, its walls and the roof.
func hollow() -> void:
	for d in dugouts:
		var p: Vector2 = d["at"]
		for iz in range(int(p.y - 5.0 + FightGround.HALF), int(p.y + 6.0 + FightGround.HALF)):
			for ix in range(int(p.x - 5.0 + FightGround.HALF), int(p.x + 6.0 + FightGround.HALF)):
				var o := _inside_of(d, Vector2(ix - FightGround.HALF, iz - FightGround.HALF))
				var at := iz * FightGround.N + ix
				if absf(o.x) <= ROOM.x + 1.05 and o.y >= -ROOM.y - 1.05 and o.y <= ROOM.y + (1.4 if absf(o.x) < DOOR + 0.6 else 1.05):
					ground.heights[at] = d["floor"]
					ground.marks[at] = 3
		var tall := DEEP - 0.02
		for side in [-1.0, 1.0]:
			_box(d, side * (ROOM.x + WALL * 0.5), -WALL * 0.5 + 0.15, 0.0, Vector3(WALL, tall, ROOM.y * 2.0 + WALL + 0.3))
			var wide := ROOM.x - DOOR
			_box(d, side * (DOOR + wide * 0.5), ROOM.y + 0.15, 0.0, Vector3(wide, tall, 0.3))
		_box(d, 0.0, -ROOM.y - WALL * 0.5, 0.0, Vector3(ROOM.x * 2.0, tall, WALL))
		_box(d, 0.0, ROOF_Y, DEEP - 0.04, Vector3(ROOF_SIZE.x, ROOF * 0.45, ROOF_SIZE.y)) # to the door and no further, or it would catch a man's head on the way down
		_box(d, 0.0, ROOF_Y + 0.4, DEEP - 0.04 + ROOF * 0.45, Vector3(ROOF_SIZE.x - 1.8, ROOF * 0.55, ROOF_SIZE.y - 0.8))
		_box(d, 0.0, -ROOM.y + 0.4, 0.0, Vector3(2.0, 0.42, 0.8)) # a bunk

func _box(d: Dictionary, x: float, y: float, up: float, size: Vector3) -> void:
	var p := place(d, x, y)
	ground.add_box(Vector3(p.x, float(d["floor"]) + up, p.y), size, d["yaw"], "earth", "dugout")

## Places to stop at inside, and ways that lead through the door and not through the roof.
func open_ways(nav: AStarGrid2D) -> void:
	for d in dugouts:
		var p: Vector2 = d["at"]
		for iz in range(int(p.y - 5.0 + FightGround.HALF), int(p.y + 6.0 + FightGround.HALF)):
			for ix in range(int(p.x - 5.0 + FightGround.HALF), int(p.x + 6.0 + FightGround.HALF)):
				var o := _inside_of(d, Vector2(ix - FightGround.HALF, iz - FightGround.HALF))
				var under := absf(o.x) < ROOF_SIZE.x * 0.5 + 0.34 and absf(o.y - ROOF_Y) < ROOF_SIZE.y * 0.5 + 0.34
				var room := absf(o.x) < ROOM.x - 0.3 and absf(o.y) < ROOM.y - 0.3
				var door := absf(o.x) < 0.75 and o.y > 0.0
				if room or door:
					nav.set_point_solid(Vector2i(ix, iz), false)
				elif under:
					nav.set_point_solid(Vector2i(ix, iz), true)

func shelters() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for d in dugouts:
		for q in [Vector2(-0.8, 0.3), Vector2(0.8, 0.3), Vector2(0.0, -0.5)]:
			out.append(ground.on(place(d, q.x, q.y)))
	return out

# ------------------------------------------------------------------ what is not finished

## One piece still being built, as far as it has got. Men work on it when `at_work`.
func begin(kind: String, a: Vector2, b: Vector2, done: float, at_work: bool) -> void:
	plans.append({"kind": kind, "a": a, "b": b, "done": done, "at_work": at_work})
	var way := (b - a).normalized()
	match kind:
		"trench":
			ground.trenches.append([a, b, _dug(done)])
		"dugout": # a pit, until the roof goes on
			ground.trenches.append([a - way * 1.4, a + way * 1.4, _dug(done)])

static func _dug(done: float) -> float:
	return FightGround.TRENCH_DEPTH * (0.15 + 0.7 * clampf(done, 0.0, 1.0))

## Once the ground is as it will be.
func set_out() -> void:
	for plan in plans:
		if not plan["at_work"]:
			continue
		var a: Vector2 = plan["a"]
		var b: Vector2 = plan["b"]
		var way := (b - a).normalized()
		if plan["kind"] in ["dugout", "nest"]:
			a -= way * 1.3
			b = a + way * 2.6
		var n := clampi(int(a.distance_to(b) / APART_M) + 1, 2, BUSY_MOST)
		for i in range(n):
			var side := way.orthogonal() * (0.75 if i % 2 == 0 else -0.75)
			var p := ground.on(a.lerp(b, (i + 0.5) / n) + side)
			if ground.fits(p, 1.8):
				spots.append({"pos": p, "face": Vector3(-side.x, 0.0, -side.y).normalized()})
