class_name FightWorksView
extends Node3D
## Draws what FightWorks has on the ground: dugouts from outside and inside, and the tape and stakes round
## what is still to be built.

const TAPE := Color(0.78, 0.76, 0.68, 0.9)
const LAMP_FAR: float = 45.0

func build(works: FightWorks, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for d in works.dugouts:
		_dugout(d, rng)
	var k := MeshKit.new()
	for plan in works.plans:
		_plan(k, works.ground, plan, rng)
	_show(k, Transform3D.IDENTITY)

func _show(k: MeshKit, at: Transform3D) -> void:
	if k.is_empty():
		return
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit(true)
	mi.transform = at
	add_child(mi)

## Local z runs to the door, y up from the floor.
func _dugout(d: Dictionary, rng: RandomNumberGenerator) -> void:
	var room := FightWorks.ROOM
	var deep := FightWorks.DEEP
	var out := FightWorks.WALL
	var k := MeshKit.new()
	var wood := MeshKit.shade(MeshKit.PLANK, 0.6)
	var log_of := MeshKit.shade(MeshKit.TIMBER, 0.8)
	# Earth over it, with turned sods, and bags along the lip over the door
	var half := FightWorks.ROOF_SIZE * 0.5
	var lip := FightWorks.ROOF_Y + half.y - 0.45
	k.pattern = MeshKit.Pattern.GRASSY
	_mound(k, half)
	k.pattern = MeshKit.Pattern.PLAIN
	k.sandbags(Vector3(-half.x + 1.6, deep + FightWorks.ROOF - 0.06, lip), Vector3(half.x - 1.6, deep + FightWorks.ROOF - 0.06, lip), 2, rng)
	# Earth walls, planked inside
	for side in [-1.0, 1.0]:
		k.box(Vector3(side * (room.x + out * 0.5), deep * 0.5, -out * 0.5 + 0.15), Vector3(out, deep, room.y * 2.0 + out + 0.3), MeshKit.EARTH)
		var wide := room.x - FightWorks.DOOR
		k.box(Vector3(side * (FightWorks.DOOR + wide * 0.5), deep * 0.5, room.y + 0.15), Vector3(wide, deep, 0.3), wood)
		k.box(Vector3(side * (FightWorks.DOOR + 0.03), deep * 0.5, room.y + 0.15), Vector3(0.14, deep, 0.38), log_of)
		for i in range(8):
			k.box(Vector3(side * (room.x - 0.015), 0.13 + i * 0.25, 0.0), Vector3(0.03, 0.235, room.y * 2.0), MeshKit.shade(wood, rng.randf_range(0.75, 1.1)))
		for z in [-1.55, 0.0, 1.55]:
			k.tube(Vector3(side * (room.x - 0.10), 0.0, z), Vector3(side * (room.x - 0.10), deep - 0.1, z), 0.075, 0.07, log_of, 8)
	k.box(Vector3(0.0, deep * 0.5, -room.y - out * 0.5), Vector3(room.x * 2.0, deep, out), MeshKit.EARTH)
	for i in range(8):
		k.box(Vector3(0.0, 0.13 + i * 0.25, -room.y + 0.015), Vector3(room.x * 2.0, 0.235, 0.03), MeshKit.shade(wood, rng.randf_range(0.75, 1.1)))
	k.box(Vector3(0.0, deep - 0.07, room.y + 0.15), Vector3(FightWorks.DOOR * 2.0 + 0.5, 0.18, 0.42), log_of)
	for i in range(13): # the roof logs
		k.tube(Vector3(-room.x, deep + 0.03, -1.62 + i * 0.27), Vector3(room.x, deep + 0.03, -1.62 + i * 0.27), 0.125, 0.115, MeshKit.shade(log_of, rng.randf_range(0.7, 1.0)), 8)
	for i in range(12): # boards underfoot
		k.box(Vector3(-1.38 + i * 0.25, 0.03, 0.0), Vector3(0.23, 0.05, room.y * 2.0), MeshKit.shade(wood, rng.randf_range(0.7, 1.0)))
	# A bunk with a blanket, and a crate with a lamp on it
	k.box(Vector3(0.0, 0.30, -room.y + 0.4), Vector3(2.0, 0.07, 0.8), MeshKit.shade(MeshKit.PLANK, 0.8))
	for x in [-0.95, 0.95]:
		k.box(Vector3(x, 0.16, -room.y + 0.4), Vector3(0.08, 0.32, 0.76), log_of)
	k.block(Vector3(0.08, 0.38, -room.y + 0.4), Vector3(1.8, 0.09, 0.7), Color(0.16, 0.17, 0.12, 0.98), 0.03)
	k.block(Vector3(-0.8, 0.45, -room.y + 0.4), Vector3(0.32, 0.10, 0.5), Color(0.34, 0.32, 0.26, 0.98), 0.04)
	k.box(Vector3(room.x - 0.24, 1.10, 1.0), Vector3(0.36, 0.04, 0.5), MeshKit.shade(MeshKit.PLANK, 0.8)) # a shelf
	k.tube(Vector3(room.x - 0.24, 1.12, 1.0), Vector3(room.x - 0.24, 1.20, 1.0), 0.06, 0.05, MeshKit.shade(MeshKit.STEEL, 0.7), 10)
	k.tube(Vector3(room.x - 0.24, 1.20, 1.0), Vector3(room.x - 0.24, 1.34, 1.0), 0.035, 0.03, Color(1.0, 0.72, 0.35, 0.3), 10)
	var at: Vector2 = d["at"]
	var home := Transform3D(Basis(Vector3.UP, d["yaw"]), Vector3(at.x, d["floor"], at.y))
	_show(k, home)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.66, 0.34)
	lamp.light_energy = 0.7
	lamp.omni_range = 4.2
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = LAMP_FAR - 10.0
	lamp.distance_fade_length = 10.0
	lamp.position = home * Vector3(room.x - 0.45, 1.45, 0.9)
	add_child(lamp)

## The heap over the roof: steep and shored with logs over the door, running out into the field on the other sides.
func _mound(k: MeshKit, half: Vector2) -> void:
	const N: int = 14
	var low := FightWorks.DEEP - 0.12
	var top := func(i: int, j: int) -> Vector3:
		var x := lerpf(-half.x - 0.7, half.x + 0.7, float(i) / N)
		var z := lerpf(FightWorks.ROOF_Y - half.y - 0.7, FightWorks.ROOF_Y + half.y, float(j) / N)
		var in_from := minf(half.x + 0.7 - absf(x), z - (FightWorks.ROOF_Y - half.y - 0.7))
		return Vector3(x, low + (FightWorks.ROOF + 0.12) * smoothstep(0.0, 1.9, in_from) + 0.05 * sin(x * 2.3 + z * 1.7) * smoothstep(0.3, 1.5, in_from), z)
	for i in range(N):
		for j in range(N):
			k.quad(top.call(i, j), top.call(i + 1, j), top.call(i + 1, j + 1), top.call(i, j + 1), MeshKit.EARTH)
	k.pattern = MeshKit.Pattern.PLAIN
	var front := FightWorks.ROOF_Y + half.y
	for i in range(N): # the end of the heap, behind the logs
		var a: Vector3 = top.call(i, N)
		var b: Vector3 = top.call(i + 1, N)
		k._facing(Vector3(a.x, low, front), Vector3(b.x, low, front), b, Vector3(0, 0, 1), MeshKit.EARTH)
		k._facing(Vector3(a.x, low, front), b, a, Vector3(0, 0, 1), MeshKit.EARTH)
	for i in range(4):
		var out := half.x - 0.25 - i * 0.42
		k.tube(Vector3(-out, low + 0.13 + i * 0.21, front - 0.02), Vector3(out, low + 0.13 + i * 0.21, front - 0.02), 0.11, 0.105, MeshKit.shade(MeshKit.TIMBER, 0.75 + 0.06 * i), 8)

## White tape between stakes round a piece, and a few tools and bags where men are at it.
func _plan(k: MeshKit, ground: FightGround, plan: Dictionary, rng: RandomNumberGenerator) -> void:
	var a: Vector2 = plan["a"]
	var b: Vector2 = plan["b"]
	var way := (b - a).normalized()
	var wide := 1.7
	if plan["kind"] in ["nest", "dugout"]:
		a -= way * 2.0
		b = a + way * 4.0
		wide = 2.0
	var side := way.orthogonal() * wide
	var corners: Array[Vector2] = [a + side, b + side, b - side, a - side]
	for i in range(4):
		var from := corners[i]
		var to := corners[(i + 1) % 4]
		var n := maxi(1, roundi(from.distance_to(to) / 3.0))
		for j in range(n):
			var p := ground.on(from.lerp(to, float(j) / n))
			var q := ground.on(from.lerp(to, float(j + 1) / n))
			k.tube(p - Vector3(0.0, 0.2, 0.0), p + Vector3(0.0, 0.62, 0.0), 0.022, 0.018, MeshKit.shade(MeshKit.TIMBER, 1.1), 6)
			var sag := (p + q) * 0.5 + Vector3(0.0, 0.50, 0.0)
			k.tube(p + Vector3(0.0, 0.58, 0.0), sag, 0.013, 0.013, TAPE, 5, false)
			k.tube(sag, q + Vector3(0.0, 0.58, 0.0), 0.013, 0.013, TAPE, 5, false)
	if plan["kind"] in ["sandbags", "nest"] and float(plan["done"]) > 0.15:
		var rows := clampi(int(float(plan["done"]) * 4.0), 1, 3)
		k.sandbags(ground.on(a + way * 0.4), ground.on(b - way * 0.4), rows, rng)
	elif plan["at_work"]:
		var heap := ground.on((a + b) * 0.5 + side * 1.35)
		k.sandbags(heap, heap + Vector3(way.x, 0.0, way.y) * 1.2, 2, rng)
