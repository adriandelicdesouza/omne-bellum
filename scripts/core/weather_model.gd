class_name WeatherModel
extends RefCounted
## Wet autumn weather and daylight as pure functions of the campaign clock (D13, D15), so sleep,
## fast-forward and saves always agree on the sky.

const SUNRISE_HOUR: float = 6.0
const SUNSET_HOUR: float = 18.6

static func hour_of(sim_seconds: float) -> float:
	return fmod(sim_seconds / 3600.0, 24.0)

## 0 at night, 1 in full day, with about an hour of twilight at each end.
static func daylight(sim_seconds: float) -> float:
	var h := hour_of(sim_seconds)
	return smoothstep(SUNRISE_HOUR - 0.7, SUNRISE_HOUR + 1.0, h) * (1.0 - smoothstep(SUNSET_HOUR - 0.9, SUNSET_HOUR + 0.7, h))

## 0 dry, 1 heavy rain. Two slow waves give showers that last one to three hours.
static func rain(sim_seconds: float) -> float:
	var h := sim_seconds / 3600.0
	var wave := sin(h * 0.83 - 0.9) * 0.6 + sin(h * 0.31 - 0.9) * 0.5 # assumption: rhythm of the showers
	return smoothstep(0.25, 0.85, wave) * SeasonModel.rainfall()

## Wind near the ground as the way it blows, in m/s on the XZ plane. Mostly out of the south-west,
## stronger in rain. assumption: 2.5 to 9 m/s and a slow swing of about 35 degrees either way.
static func wind(sim_seconds: float) -> Vector2:
	var h := sim_seconds / 3600.0
	var heading := -PI * 0.25 + sin(h * 0.21 + 0.4) * 0.6
	return Vector2.from_angle(heading) * lerpf(2.5, 9.0, rain(sim_seconds))

## Multiplier on how far soldiers can see. Night leaves a quarter, heavy rain takes a third.
static func visibility(sim_seconds: float) -> float:
	return lerpf(0.25, 1.0, daylight(sim_seconds)) * (1.0 - 0.33 * rain(sim_seconds))
