class_name SeasonModel
extends RefCounted
## The time of year (D5, docs/01). With seasonal drift off, a campaign stays in its country's own
## season. With it on, autumn turns to winter, spring and summer over a long war. Pure functions of the
## campaign clock, so sleep, saves and time away always agree on the weather.

const DAYS_PER_SEASON: float = 14.0 # assumption: two weeks on the campaign clock stand for a season
## Where each country starts: 0 autumn, 1 winter, 2 spring, 3 summer.
const HOME: Dictionary = {"europe_farmland": 0.0, "mountain_valley": 2.6, "desert_highway": 3.0, "urban_ruins": 0.35, "winter_steppe": 1.0}
const NAMES: Array[String] = ["autumn", "winter", "spring", "summer"]
## Coldest and warmest daily mean in degrees C. assumption: rounded from the climate each stands for.
const TEMPERATURE: Dictionary = {
	"europe_farmland": Vector2(1.0, 18.0), "mountain_valley": Vector2(-6.0, 24.0), "desert_highway": Vector2(12.0, 36.0),
	"urban_ruins": Vector2(-6.0, 22.0), "winter_steppe": Vector2(-12.0, 21.0)
}
## Set by whoever lays out a sector, so views and simulation ask about the same country.
static var biome: String = "europe_farmland"

## Position in the year from 0 to 4, wrapping round.
static func phase(sim_seconds: float) -> float:
	var start: float = HOME.get(biome, 0.0)
	if not GameState.seasonal_drift_enabled:
		return start
	return fposmod(start + sim_seconds / 86400.0 / DAYS_PER_SEASON, 4.0)

static func season_name(sim_seconds: float) -> String:
	return NAMES[int(fposmod(phase(sim_seconds) + 0.5, 4.0))]

## 0 at midsummer, 1 at midwinter.
static func winter(sim_seconds: float) -> float:
	return 0.5 + 0.5 * cos((phase(sim_seconds) - 1.0) * PI * 0.5)

## Daily mean, colder at night and in rain.
static func temperature_c(sim_seconds: float) -> float:
	var span: Vector2 = TEMPERATURE.get(biome, TEMPERATURE["europe_farmland"])
	return lerpf(span.y, span.x, winter(sim_seconds)) - 5.0 * (1.0 - WeatherModel.daylight(sim_seconds)) - 2.0 * WeatherModel.rain(sim_seconds)

## How much of the ground is white.
static func snow(sim_seconds: float) -> float:
	var span: Vector2 = TEMPERATURE.get(biome, TEMPERATURE["europe_farmland"])
	return smoothstep(2.0, -7.0, lerpf(span.y, span.x, winter(sim_seconds)))

## Share of leaves gone from hedges and trees.
static func bare(sim_seconds: float) -> float:
	return smoothstep(0.55, 0.95, winter(sim_seconds))

## How dry the country is: scales showers. The desert hardly sees any.
static func rainfall() -> float:
	return {"desert_highway": 0.12, "mountain_valley": 0.45, "winter_steppe": 0.7}.get(biome, 1.0)

## Mud and snow slow men and lorries off the road.
static func going(sim_seconds: float) -> float:
	return 1.0 - 0.18 * snow(sim_seconds)
