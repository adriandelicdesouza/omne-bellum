class_name CombatModel
extends RefCounted
## Small-arms, blast and spotting maths shared by every soldier on both sides (D8, D10, D12).
## Pure functions only, so tests can check them against hand calculations.

const MAN_AREA_M2: float = 0.5 # assumption: frontal area of a standing man, about 1.75 m x 0.3 m
const GRAVITY_MPS2: float = 9.81
const BLAST_LETHAL_M: float = 9.0 # assumption: 105 mm HE is almost always fatal in the open inside this
const BLAST_REACH_M: float = 32.0 # assumption: outer edge of dangerous 105 mm HE fragments in the open

## Fallback when an era pack has no "weapons" block, so older packs keep loading (D20).
## bolt_rifle 760 m/s: Kar98k with 7.92x57 mm sS ball. lmg_bipod 853 m/s: M1919/BAR class .30-06 M2 ball.
## Dispersion is the aiming error of a frightened man, not of the weapon. assumption: 4 and 5.5 mrad.
const DEFAULT_WEAPONS: Dictionary = {
	"bolt_rifle": {
		"display_name": "Bolt rifle", "muzzle_velocity_mps": 760.0, "magazine_rounds": 5, "carried_rounds": 60,
		"cycle_sec": 1.35, "reload_sec": 3.2, "ai_interval_sec": 4.5, "burst": 1, "dispersion_mrad": 4.0, "damage": 78.0, "model": "bolt_rifle"
	},
	"lmg_bipod": {
		"display_name": "Light machine gun", "muzzle_velocity_mps": 853.0, "magazine_rounds": 20, "carried_rounds": 300,
		"cycle_sec": 0.12, "reload_sec": 4.2, "ai_interval_sec": 5.0, "burst": 4, "dispersion_mrad": 5.5, "damage": 70.0, "model": "machine_gun"
	}
}

static func weapon(weapon_id: String, era: Dictionary) -> Dictionary:
	var base: Dictionary = DEFAULT_WEAPONS.get(weapon_id, DEFAULT_WEAPONS["bolt_rifle"]).duplicate()
	var overrides: Dictionary = era.get("weapons", {}).get(weapon_id, {})
	base.merge(overrides, true)
	return base

## Share of a man showing by stance: 0 standing, 1 crouched, 2 prone.
static func stance_exposure(stance: int) -> float:
	return [1.0, 0.6, 0.3][clampi(stance, 0, 2)]

## Chance that one aimed round hits, for round errors that follow a 2D normal distribution:
## p = 1 - e^(-A / (2 pi (sigma R)^2)), with A the visible area and sigma the angular error.
static func hit_probability(range_m: float, dispersion_mrad: float, exposed: float, shooter_suppression: float = 0.0, moving: bool = false) -> float:
	var sigma := dispersion_mrad * 0.001 * (1.0 + 2.0 * shooter_suppression) * (3.0 if moving else 1.0)
	var spread_m := maxf(0.02, sigma * maxf(1.0, range_m))
	return 1.0 - exp(-MAN_AREA_M2 * maxf(0.0, exposed) / (TAU * spread_m * spread_m))

## Upward angle that makes a round cross the line of sight at the zero range (small-angle form of
## the flat-fire equation: theta = g R / (2 v^2)).
static func zero_angle(range_m: float, muzzle_mps: float) -> float:
	return GRAVITY_MPS2 * range_m / (2.0 * muzzle_mps * muzzle_mps)

## Damage from high explosive at a distance, before cover. Full inside the lethal radius, then falling
## to nothing at the outer edge.
static func blast_damage(distance_m: float, exposed: float, scale: float = 1.0) -> float:
	var lethal := BLAST_LETHAL_M * scale
	var reach := BLAST_REACH_M * scale
	if distance_m >= reach:
		return 0.0
	var falloff := 1.0 if distance_m <= lethal else pow(1.0 - (distance_m - lethal) / (reach - lethal), 2.0)
	return 160.0 * falloff * clampf(exposed, 0.06, 1.0)

## Distance at which an alert soldier notices another. assumption: 210 m for a man standing still in
## the open in clear daylight, scaled by what he is doing and by the light.
static func detection_range(stance: int, cover: float, moving: bool, fired_recently: bool, visibility: float) -> float:
	var r: float = 210.0 * [1.0, 0.75, 0.5][clampi(stance, 0, 2)] * (1.0 - 0.55 * cover)
	if moving:
		r *= 1.35
	if fired_recently:
		r = maxf(r * 1.9, 230.0)
	return r * visibility
