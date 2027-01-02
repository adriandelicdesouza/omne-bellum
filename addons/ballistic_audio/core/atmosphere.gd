class_name BaAtmosphere
extends RefCounted
## The air sound travels through. Uniform: one temperature, humidity, pressure and wind everywhere. Every
## travel time in the engine goes through travel_time(), so that layered air can be put behind it later.
##
## Sources:
## ISO 9613-1:1993, attenuation of sound by atmospheric absorption (the formulas below, as given in
## https://en.wikibooks.org/wiki/Engineering_Acoustics/Outdoor_Sound_Propagation).
## Speed of sound in dry air, 331.3 sqrt(1 + t / 273.15): 343.2 m/s at 20 C.

## Centres of the octave bands every loss is worked out in, Hz.
const BANDS: Array[float] = [63.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0]

var temperature_c: float = 15.0
var humidity: float = 0.7 ## Relative, 0 to 1.
var pressure_kpa: float = 101.325
var wind := Vector3.ZERO ## m/s, the way the air is going.
var wind_shear := Vector3.ZERO ## m/s added per 100 m of height above ground.
var lapse_c_per_km: float = 0.0 ## Temperature change per km of height (0 uniform; > 0 inversion).
## How unsteady the air is, 0 (still, early morning) to 1 (hot and gusty): how much a far sound is roughened
## and wavers from shot to shot. assumption: a single number, not a turbulence spectrum.
var turbulence: float = 0.5

var _alpha := PackedFloat32Array()
var _alpha_for := Vector3.INF

static func make(p_temperature_c: float = 15.0, p_humidity: float = 0.7, p_wind: Vector3 = Vector3.ZERO, p_pressure_kpa: float = 101.325) -> BaAtmosphere:
	var a := BaAtmosphere.new()
	a.temperature_c = p_temperature_c
	a.humidity = p_humidity
	a.wind = p_wind
	a.pressure_kpa = p_pressure_kpa
	return a

func speed_of_sound() -> float:
	return 331.3 * sqrt(1.0 + temperature_c / 273.15)

## The speed a sound gets on with in this direction at height `y`: the air carries it.
func speed_towards(direction: Vector3, y: float = 0.0) -> float:
	var t_here := temperature_c + lapse_c_per_km * (y * 0.001)
	var c := 331.3 * sqrt(maxf(0.1, 1.0 + t_here / 273.15))
	if direction.length_squared() < 0.000001:
		return c
	var w_here := wind + wind_shear * maxf(0.0, y) * 0.01
	return c + w_here.dot(direction.normalized())

## Seconds a sound takes from one place to another, carried or held back by the wind and temperature layers.
func travel_time(from: Vector3, to: Vector3, way_m: float = -1.0) -> float:
	var far := from.distance_to(to) if way_m < 0.0 else way_m
	if wind_shear == Vector3.ZERO and lapse_c_per_km == 0.0:
		return far / maxf(1.0, speed_towards(to - from))
	var dir := to - from
	var total := 0.0
	for i in range(4):
		var y := lerpf(from.y, to.y, (i + 0.5) / 4.0)
		total += (far * 0.25) / maxf(1.0, speed_towards(dir, y))
	return total

## kg/m3 of dry air (ideal gas). 1.225 at 15 C and sea-level pressure.
func density() -> float:
	return pressure_kpa * 1000.0 / (287.05 * (temperature_c + 273.15))

## Decibels lost a metre at one frequency (ISO 9613-1).
func absorption(hz: float) -> float:
	var t := temperature_c + 273.15
	var rel := t / 293.15
	var pr := pressure_kpa / 101.325
	var psat := pow(10.0, -6.8346 * pow(273.16 / t, 1.261) + 4.6151)
	var h := humidity * 100.0 * psat / pr
	var oxygen := pr * (24.0 + 4.04e4 * h * (0.02 + h) / (0.391 + h))
	var nitrogen := pr * pow(rel, -0.5) * (9.0 + 280.0 * h * exp(-4.17 * (pow(rel, -1.0 / 3.0) - 1.0)))
	var f2 := hz * hz
	return 8.686 * f2 * (1.84e-11 / pr * sqrt(rel) + pow(rel, -2.5) * (
		0.01275 * exp(-2239.1 / t) / (oxygen + f2 / oxygen) + 0.1068 * exp(-3352.0 / t) / (nitrogen + f2 / nitrogen)))

## Decibels a metre in each of BANDS.
func band_absorption() -> PackedFloat32Array:
	var key := Vector3(temperature_c, humidity, pressure_kpa)
	if key != _alpha_for:
		_alpha_for = key
		_alpha.resize(BANDS.size())
		for i in range(BANDS.size()):
			_alpha[i] = absorption(BANDS[i])
	return _alpha

## Extra loss against the wind, far off: sound is bent up and passes over the listener.
## assumption: up to 10 dB at 5 m/s upwind, coming in between 60 and 400 m. Downwind changes nothing.
func shadow_db(from: Vector3, to: Vector3) -> float:
	var way := to - from
	var far := way.length()
	if far < 1.0:
		return 0.0
	var against := clampf(-wind.dot(way / far) / 5.0, 0.0, 1.0)
	var inversion := clampf(1.0 - maxf(0.0, lapse_c_per_km) / 20.0, 0.2, 1.0)
	return 10.0 * against * inversion * smoothstep(60.0, 400.0, far)
