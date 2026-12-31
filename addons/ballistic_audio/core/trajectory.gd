class_name BaTrajectory
extends RefCounted
## A bullet's path: places, the time it is at each, and its speed there. Flown with gravity, the air's drag
## (G7 standard bullet) and the wind, or handed in by a game that has flown it itself.

const G: float = 9.81
const AIR_KG_M3: float = 1.225
const LB_IN2: float = 703.07 ## kg/m2 in one lb/in2, the unit of a ballistic coefficient
## Drag of the G7 standard bullet against Mach number: [Mach, Cd]. Rounded from the standard G7 table.
const G7: Array = [[0.0, 0.120], [0.8, 0.124], [0.9, 0.146], [0.95, 0.205], [1.0, 0.380], [1.05, 0.404], [1.2, 0.388], [1.5, 0.344], [2.0, 0.298], [2.5, 0.270], [3.0, 0.242], [4.0, 0.200]]
const STEP_M: float = 4.0 ## Near the muzzle; the steps grow further out.

var points := PackedVector3Array()
var times := PackedFloat32Array()
var speeds := PackedFloat32Array()
var stopped: bool = false ## It hit something at its last point.

static func drag_coefficient(mach: float) -> float:
	for i in range(1, G7.size()):
		if mach < float(G7[i][0]):
			return remap(mach, G7[i - 1][0], G7[i][0], G7[i - 1][1], G7[i][1])
	return G7[-1][1]

static func drag(speed: float, g7: float, density: float = AIR_KG_M3, sound_mps: float = 343.0) -> float:
	return density * speed * speed * drag_coefficient(speed / sound_mps) * PI / (8.0 * g7 * LB_IN2)

func add(at: Vector3, time: float, speed: float) -> void:
	points.append(at)
	times.append(time)
	speeds.append(speed)

## Flies from the muzzle until `reach` metres, until it is all but still, or until `blocked` (a Callable
## (from, to) returning {} or {pos}) stops it.
static func fly(from: Vector3, dir: Vector3, speed: float, g7: float, wind: Vector3 = Vector3.ZERO, reach: float = 900.0, blocked: Callable = Callable(), air: BaAtmosphere = null) -> BaTrajectory:
	var rho := AIR_KG_M3 if air == null else air.density()
	var sound := 343.0 if air == null else air.speed_of_sound()
	var out := BaTrajectory.new()
	var p := from
	var v := dir.normalized() * speed
	var t := 0.0
	var gone := 0.0
	out.add(p, t, speed)
	while gone < reach and v.length() > 60.0 and t < 8.0:
		var dt := clampf(gone * 0.02, STEP_M, 25.0) / v.length()
		var past := v - wind
		var s := past.length()
		var a := Vector3(0.0, -G, 0.0) - past * (drag(s, g7, rho, sound) / maxf(s, 1.0))
		var next := p + v * dt + a * (0.5 * dt * dt)
		if blocked.is_valid():
			var hit: Dictionary = blocked.call(p, next)
			if not hit.is_empty():
				var at: Vector3 = hit["pos"]
				out.add(at, t + dt * p.distance_to(at) / maxf(0.001, p.distance_to(next)), v.length())
				out.stopped = true
				return out
		gone += p.distance_to(next)
		p = next
		v += a * dt
		t += dt
		out.add(p, t, v.length())
	return out

func length() -> float:
	var out := 0.0
	for i in range(1, points.size()):
		out += points[i - 1].distance_to(points[i])
	return out

## The point of the path nearest `ear`: {pos, miss, speed, time, end}. `end` is true when that is one of the
## two ends, so the bullet never came level with the listener.
func closest(ear: Vector3) -> Dictionary:
	var best := {"miss": INF}
	for i in range(1, points.size()):
		var a := points[i - 1]
		var ab := points[i] - a
		var k := clampf((ear - a).dot(ab) / maxf(0.000001, ab.length_squared()), 0.0, 1.0)
		var p := a + ab * k
		var miss := ear.distance_to(p)
		if miss < float(best["miss"]):
			best = {"pos": p, "miss": miss, "speed": lerpf(speeds[i - 1], speeds[i], k), "time": lerpf(times[i - 1], times[i], k),
				"end": (i == 1 and k <= 0.0) or (i == points.size() - 1 and k >= 1.0)}
	return best if best.has("pos") else {}

## The shock wave that reaches `ear`: of all the places on the path, the one whose sound gets there first,
## counting the bullet's flight to the place and the wave's way on. A first arrival inside the path, made
## while the bullet outran sound, is the Mach cone condition, and it holds for any curve and any slowing.
## Empty when there is none: behind the muzzle's cone, past where it stopped, or too slow.
func shock(ear: Vector3, c: float) -> Dictionary:
	var n := points.size()
	if n < 3:
		return {}
	var best := 0
	var least := INF
	for i in range(n):
		var f := times[i] + points[i].distance_to(ear) / c
		if f < least:
			least = f
			best = i
	# Look between the samples next to the best one
	var i0 := maxi(0, best - 1)
	var i1 := mini(n - 1, best + 1)
	var lo := float(i0)
	var hi := float(i1)
	for _i in range(24):
		var a := lerpf(lo, hi, 1.0 / 3.0)
		var b := lerpf(lo, hi, 2.0 / 3.0)
		if _arrival(a, ear, c) < _arrival(b, ear, c):
			hi = b
		else:
			lo = a
	var at := (lo + hi) * 0.5
	if at < 0.02 or at > n - 1.02: # first heard from an end: that is no cone
		return {}
	var k := int(at)
	var w := at - k
	var speed := lerpf(speeds[k], speeds[k + 1], w)
	var mach := speed / c
	if mach <= 1.02:
		return {}
	var source := points[k].lerp(points[k + 1], w)
	var near := closest(ear)
	return {"source": source, "miss": maxf(0.5, float(near["miss"])), "mach": mach, "delay": _arrival(at, ear, c)}

func _arrival(at: float, ear: Vector3, c: float) -> float:
	var k := mini(int(at), points.size() - 2)
	var w := at - k
	return lerpf(times[k], times[k + 1], w) + points[k].lerp(points[k + 1], w).distance_to(ear) / c
