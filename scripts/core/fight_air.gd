class_name FightAir
extends RefCounted
## The air over a fight: the hour, the haze, the light and the wind. Eyes, bullets, smoke and the picture
## all read it here, so what the player can't make out the enemy can't either (D10, D12).

## Hours a fight can have: height of the sun, light, haze per metre and how often it comes up.
## The haze is the very fog the picture is drawn with. Light and shares are an assumption.
const HOURS: Array[Dictionary] = [
	{"name": "early", "sun": 0.24, "light": 0.95, "haze": 0.0011, "share": 0.18},
	{"name": "noon", "sun": 0.62, "light": 1.0, "haze": 0.0006, "share": 0.18},
	{"name": "afternoon", "sun": 0.46, "light": 1.0, "haze": 0.0008, "share": 0.18},
	{"name": "overcast", "sun": 0.40, "light": 0.9, "haze": 0.0016, "share": 0.18},
	{"name": "evening", "sun": 0.19, "light": 0.95, "haze": 0.0009, "share": 0.12},
	{"name": "fog", "sun": 0.35, "light": 0.85, "haze": 0.0110, "share": 0.08},
	{"name": "dusk", "sun": 0.07, "light": 0.5, "haze": 0.0022, "share": 0.08}
]
const MAN_M: float = 1.75
const SHARP_MRAD: float = 4.0 ## assumption: a man this many thousandths of his distance tall is made out by two thirds
const LEAST_CONTRAST: float = 0.05 ## The threshold of the eye that the weather services take for visibility (WMO Guide 8, chapter 9).
const GLARE: float = 0.55 ## assumption: what a low sun right behind a man takes from the picture of him
const NEAR_GROUND: float = 0.5 ## assumption: share of the wind that smoke gets among hedges and houses

var hour: int = 1
var wind := Vector3.ZERO ## Metres a second, the way it blows.
var toward_sun := Vector3.UP

func _init(seed_value: int = 1, name: String = "") -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, "air"])
	var pick := rng.randf()
	for i in range(HOURS.size()):
		hour = i
		pick -= float(HOURS[i]["share"])
		if pick < 0.0:
			break
	for i in range(HOURS.size()):
		if HOURS[i]["name"] == name:
			hour = i
	var high: float = HOURS[hour]["sun"]
	var turn := rng.randf() * TAU
	toward_sun = Vector3(cos(turn), 0.0, sin(turn)) * sqrt(1.0 - high * high) + Vector3(0.0, high, 0.0)
	# assumption: mostly a light breeze of 2 to 4 m/s, now and then a fresh one. Fog needs still air.
	var blows := clampf(absf(rng.randfn(2.6, 1.8)), 0.2, 1.2 if HOURS[hour]["name"] == "fog" else 8.0)
	wind = Vector3(blows, 0.0, 0.0).rotated(Vector3.UP, rng.randf() * TAU)

func haze() -> float:
	return HOURS[hour]["haze"]

## How well something stands out: what leaves and smoke let through, dimmed by the haze (Koschmieder's law,
## contrast falls with exp(-haze * distance)), by poor light and by a low sun behind it.
func contrast(from: Vector3, to: Vector3, clear: float) -> float:
	var line := (to - from).normalized()
	var high: float = HOURS[hour]["sun"]
	var dazzle := smoothstep(0.90, 0.99, line.dot(toward_sun)) * (1.0 - smoothstep(0.2, 0.5, high))
	return clear * exp(-haze() * from.distance_to(to)) * float(HOURS[hour]["light"]) * lerpf(1.0, GLARE, dazzle)

## How well a man is made out, 0 to 1, from how he stands out and how large he looks. `tall` is what
## shows of him in metres, `zoom` what his enemy's sight enlarges.
static func made_out(stands_out: float, tall: float, far: float, zoom: float = 1.0) -> float:
	return clampf(stands_out, 0.0, 1.0) * (1.0 - exp(-tall * zoom * 1000.0 / maxf(far, 1.0) / SHARP_MRAD))
