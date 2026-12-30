class_name GunshotAcoustics
extends RefCounted
## What a rifle shot is made of, for somebody standing at a given place. Two sounds: the blast at the
## muzzle, strongest ahead of it and weakest behind, and the shock wave the bullet drags along while it is
## faster than sound, which only reaches those ahead of it, within a cone. Pure functions.
##
## Sources:
## [1] Rear to front 20 dB for an AR-15 and a .308, 15 dB for a 9 mm pistol: Maher and Routh, AES 2025,
##     https://montanapbs.montana.edu/rmaher/publications/maher_aes_1025_380.pdf
## [2] Level against angle, L = D (1 - angle / 180) - C with D = 17.5 dB for small arms; the difference is
##     20 dB at 125 to 500 Hz and 10 dB at high notes: Forum Acusticum 2025,
##     https://dael.euracoustics.org/confs/fa2025/data/articles/000922.pdf
## [3] Cone, asin(1 / M): Maher, IEEE SAFE 2007,
##     https://exponent.montana.edu/rmaher/publications/maher_ieeesafe_0407_109-113.pdf
## [4] Whitham's peak pressure, 0.53 p0 (M^2 - 1)^(1/8) (d / b)^(3/4) (d / l)^(1/4), with b the distance
##     from the path: https://stacks.cdc.gov/view/cdc/217132/cdc_217132_DS1.pdf
## [5] Duration, growing with M b^(1/4) / (M^2 - 1)^(3/8), about 2 x 150 microseconds at 30 m:
##     US patent 7292501. The factor 1.82 is the usual form of Whitham's result.
## [6] SA80 heard from in front: crack near 6.3 kHz, blast at 250 to 315 Hz and 94, 184.5, 350 and 507 ms
##     later at 50, 100, 200 and 300 m: https://generic.wordpress.soton.ac.uk/isvr-new/wp-content/uploads/sites/422/2022/07/SA80-manuscript.pdf

const C: float = 343.0
const STEP_M: float = 10.0
const FAR_M: float = 1200.0
const REAR_DB: Dictionary = {"pistol": 15.0} ## [1], [2]. Everything longer:
const RIFLE_REAR_DB: float = 17.5
const CLOSE_M: float = 0.5 ## Nearer than this the formulas mean nothing.

static var _flights: Dictionary = {}

## Speed and time of flight every STEP_M along the path, for as long as the bullet outruns its sound.
static func flight(arm_id: String) -> Array:
	if _flights.has(arm_id):
		return _flights[arm_id]
	var g7 := float(SmallArms.cartridge(arm_id)["g7"])
	var v := float(SmallArms.arm(arm_id)["speed"])
	var t := 0.0
	var out: Array = [[v, 0.0]]
	while v > C and out.size() * STEP_M < FAR_M:
		t += STEP_M / v
		v -= SmallArms.drag(v, g7) * STEP_M / v
		out.append([v, t])
	_flights[arm_id] = out
	return out

## [speed, time] at this distance from the muzzle, or [0, 0] once it has fallen below the speed of sound.
static func at(arm_id: String, gone: float) -> Array:
	var f := flight(arm_id)
	var k := maxf(gone, 0.0) / STEP_M
	var i := int(k)
	if i + 1 >= f.size():
		return [0.0, 0.0]
	return [lerpf(f[i][0], f[i + 1][0], k - i), lerpf(f[i][1], f[i + 1][1], k - i)]

## The bullet going by `ear`, crack or no crack: its closest point, how far off, its Mach number there and how
## long after the shot it gets there. Empty when it never comes level: behind the muzzle, or stopped first.
static func pass_by(arm_id: String, from: Vector3, dir: Vector3, ear: Vector3, reach: float) -> Dictionary:
	var along := (ear - from).dot(dir)
	if along <= 0.0 or along > reach:
		return {}
	var source := from + dir * along
	var there := at(arm_id, along)
	var speed: float = there[0]
	var time: float = there[1]
	if speed <= 0.0: # flight() ends where the bullet drops below the speed of sound
		var table := flight(arm_id)
		var last: Array = table.back()
		speed = minf(float(last[0]), C * 0.95) # assumption: it slows little from there on
		time = float(last[1]) + maxf(0.0, along - (table.size() - 1) * STEP_M) / speed
	var miss := source.distance_to(ear)
	return {"source": source, "miss": miss, "mach": speed / C, "time": time}

## The bullet's crack as it reaches `ear`: where on the path it was made, how far off, how long after the
## shot it is heard, its strength in Pa and its length in seconds. Empty when `ear` is outside the cone, or
## the bullet had stopped (`reach`) or slowed down before the part that would have been heard there.
static func crack(arm_id: String, from: Vector3, dir: Vector3, ear: Vector3, reach: float) -> Dictionary:
	var along := (ear - from).dot(dir)
	if along <= 0.0:
		return {}
	var miss := maxf(CLOSE_M, ear.distance_to(from + dir * along))
	var s := along
	var mach := 0.0
	for _i in range(8): # the place depends on the speed there, which depends on the place
		mach = float(at(arm_id, s)[0]) / C
		if mach <= 1.02:
			return {}
		s = along - miss / sqrt(mach * mach - 1.0)
		if s < 0.0:
			return {}
	if s > reach:
		return {}
	var source := from + dir * s
	var c := SmallArms.cartridge(arm_id)
	return {"source": source, "miss": miss, "mach": mach, "delay": float(at(arm_id, s)[1]) + source.distance_to(ear) / C,
		"pascal": peak(mach, miss, float(c["bore_mm"]) * 0.001, float(c["bullet_mm"]) * 0.001),
		"seconds": length(mach, miss, float(c["bore_mm"]) * 0.001, float(c["bullet_mm"]) * 0.001)}

static func peak(mach: float, miss: float, wide: float, long: float) -> float:
	return 0.53 * 101325.0 * pow(mach * mach - 1.0, 0.125) * pow(wide / miss, 0.75) * pow(wide / long, 0.25)

static func length(mach: float, miss: float, wide: float, long: float) -> float:
	return 1.82 * mach * wide * pow(miss, 0.25) / (C * pow(mach * mach - 1.0, 0.375) * pow(long, 0.25))

## Degrees between where the weapon points and where the listener stands: 0 looks down the muzzle.
static func off_axis(from: Vector3, dir: Vector3, ear: Vector3) -> float:
	return rad_to_deg(dir.angle_to(ear - from)) if ear.distance_squared_to(from) > 0.01 else 180.0

## How much louder or quieter the blast is that way than to the side.
static func blast_db(kind: String, angle: float) -> float:
	return float(REAR_DB.get(kind, RIFLE_REAR_DB)) * (0.5 - angle / 180.0)
