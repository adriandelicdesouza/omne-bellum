class_name DayNightCycle
extends DirectionalLight3D
## Drives sun angle & muted overcast autumn lighting from GameState clock.

func _ready() -> void:
	GameState.sim_clock_updated.connect(_on_clock_updated)

func _on_clock_updated(_day: int, hour: float) -> void:
	# 06:00 = sunrise, 12:00 = noon, 18:00 = dusk
	var sun_pitch := ((hour - 6.0) / 12.0) * 180.0
	rotation_degrees.x = -clampf(sun_pitch, -15.0, 195.0)
	var day_factor := clampf(sin(deg_to_rad(sun_pitch)), 0.0, 1.0)
	light_energy = lerpf(0.08, 1.15, day_factor)
	light_color = Color(0.68, 0.72, 0.78).lerp(Color(0.95, 0.90, 0.80), day_factor)
