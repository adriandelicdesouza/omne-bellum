class_name Ballistics
extends RefCounted
## Howitzer shell flight (D17): one point-mass model behind all four artillery difficulty steps.
## Assisted and semi-diegetic crews solve it for the player; manual and full simulation let him fly it.
## Angles on the sights are NATO/US mils, 6400 to the circle.

const MILS_PER_DEG: float = 6400.0 / 360.0
const STEP_SEC: float = 0.05
const TABLE_STEP_M: float = 100.0
const TABLE_ROWS: int = 10
const MAX_FLIGHT_SEC: float = 60.0
const MIN_ELEVATION_MIL: float = 0.0
const MAX_ELEVATION_MIL: float = 1156.0 # 65 degrees, the limit of the M2A1 carriage
const MUZZLE_HEIGHT_M: float = 1.1
## Charges 1 to 7 of the 105 mm M1 high-explosive shell, 14.97 kg.
## Charge 7 is the published 1,550 ft/s maximum of the US 105 mm howitzer.
## assumption: charges 1 to 6 (650, 710, 780, 875, 1020 and 1235 ft/s) still need checking against FT 105-H.
const CHARGE_MPS: Array[float] = [198.0, 216.0, 238.0, 267.0, 311.0, 376.0, 472.0]
## Air resistance per metre: rho * Cd * A / (2 m) = 1.225 * 0.15 * 0.00866 / (2 * 14.97).
## assumption: subsonic Cd of 0.15 at every speed.
const DRAG_PER_M: float = 5.31e-5

static var _tables: Dictionary = {} # charge -> [elevation, flight time] rows

## Flies one shell. `ground` returns the height under a point; pass an invalid Callable for a level
## range. Returns where it comes down, how long it flew and how high it went.
static func fly(from: Vector3, azimuth_deg: float, elevation_mil: float, charge: int, wind: Vector2 = Vector2.ZERO, ground: Callable = Callable(), level_y: float = 0.0) -> Dictionary:
	var speed := CHARGE_MPS[clampi(charge, 1, CHARGE_MPS.size()) - 1]
	var el := deg_to_rad(elevation_mil / MILS_PER_DEG)
	var az := deg_to_rad(azimuth_deg)
	var v := Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el)) * speed
	var air := Vector3(wind.x, 0.0, wind.y)
	var p := from
	var t := 0.0
	var top := from.y
	while t < MAX_FLIGHT_SEC:
		var rel := v - air
		var a := Vector3(0.0, -CombatModel.GRAVITY_MPS2, 0.0) - rel * rel.length() * DRAG_PER_M
		var next := p + v * STEP_SEC + a * (0.5 * STEP_SEC * STEP_SEC)
		var floor_y: float = ground.call(next.x, next.z) if ground.is_valid() else level_y
		if next.y <= floor_y and (v.y < 0.0 or ground.is_valid()):
			var was_y: float = ground.call(p.x, p.z) if ground.is_valid() else level_y
			var k := clampf((p.y - was_y) / maxf(0.0001, (p.y - was_y) + (floor_y - next.y)), 0.0, 1.0)
			return {"pos": p.lerp(next, k), "time": t + STEP_SEC * k, "top": top}
		v += a * STEP_SEC
		p = next
		top = maxf(top, p.y)
		t += STEP_SEC
	return {"pos": p, "time": t, "top": top}

## Low-angle elevation that carries a shell `range_m` over level ground in still air.
static func elevation_for(range_m: float, charge: int) -> float:
	return _lookup(range_m, charge).x

static func flight_time(range_m: float, charge: int) -> float:
	return _lookup(range_m, charge).y

static func level_range(elevation_mil: float, charge: int) -> float:
	return (_level_shot(elevation_mil, charge)["pos"] as Vector3).x

static func _level_shot(elevation_mil: float, charge: int) -> Dictionary:
	return fly(Vector3(0.0, MUZZLE_HEIGHT_M, 0.0), 90.0, elevation_mil, charge)

## Elevation and flight time read off a table flown once per charge every TABLE_STEP_M. The muzzle's
## own height bends the curve sharply at short range, so it is taken out before reading between rows.
static func _lookup(range_m: float, charge: int) -> Vector2:
	if not _tables.has(charge):
		_tables[charge] = _fly_table(charge)
	var table: PackedVector2Array = _tables[charge]
	var x := clampf(range_m / TABLE_STEP_M, 0.0, table.size() - 1.001)
	var row := table[int(x)].lerp(table[int(x) + 1], x - int(x))
	return Vector2(row.x - _drop_mil(range_m), row.y)

static func _drop_mil(range_m: float) -> float:
	return MUZZLE_HEIGHT_M / range_m * 6400.0 / TAU

static func _fly_table(charge: int) -> PackedVector2Array:
	var out := PackedVector2Array([Vector2.ZERO])
	var v := CHARGE_MPS[charge - 1]
	for i in range(1, TABLE_ROWS + 1):
		var range_m := i * TABLE_STEP_M
		# Start from the airless answer, sin(2 el) = g R / v^2, and walk in by the slope of range on angle.
		var el := 0.5 * asin(clampf(CombatModel.GRAVITY_MPS2 * range_m / (v * v), -1.0, 0.98)) * 6400.0 / TAU - _drop_mil(range_m)
		var shot: Dictionary = {}
		for _i in range(4):
			shot = _level_shot(el, charge)
			var miss := range_m - (shot["pos"] as Vector3).x
			if absf(miss) < 0.02:
				break
			el += miss / (2.0 * v * v / CombatModel.GRAVITY_MPS2 * TAU / 6400.0)
		out.append(Vector2(el + _drop_mil(range_m), float(shot["time"])))
	return out

## Firing table for the card at the gun: [range in metres, elevation in mils, seconds of flight].
static func firing_table(charge: int, ranges: Array) -> Array:
	var out: Array = []
	for r in ranges:
		out.append([float(r), elevation_for(float(r), charge), flight_time(float(r), charge)])
	return out

## Angle of site by the mil rule: a height of 1 m at 1,000 m is 1 mil.
static func site_mil(height_m: float, range_m: float) -> float:
	return height_m / maxf(1.0, range_m) * 1000.0 * (6400.0 / (TAU * 1000.0))
