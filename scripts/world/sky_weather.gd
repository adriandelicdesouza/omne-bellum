class_name SkyWeather
extends Node3D
## Sun, moon, sky, fog, rain and wind for the campaign clock (D13, D15). Reads WeatherModel only, so
## the sky after a sleep is exactly the sky the simulation fought under.

signal weather_changed(wind: float, wetness: float)

@export var environment_path: NodePath
@export var sun_path: NodePath

var wetness: float = 0.6
var wind: float = 0.4
var _env: Environment
var _sun: DirectionalLight3D
var _sky: ShaderMaterial
var _rain: GPUParticles3D
var _snow: GPUParticles3D
var _accum: float = 1.0

func _ready() -> void:
	_env = (get_node(environment_path) as WorldEnvironment).environment
	_sun = get_node(sun_path) as DirectionalLight3D
	_sky = ShaderMaterial.new()
	_sky.shader = load("res://shaders/sky.gdshader")
	_sky.set_shader_parameter("noise_tex", MeshKit.noise())
	var sky := Sky.new()
	sky.sky_material = _sky
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.tonemap_exposure = 1.0
	_env.tonemap_white = 3.5
	_env.ssao_radius = 1.4
	_env.ssao_intensity = 2.2
	_env.glow_enabled = true
	_env.glow_intensity = 0.45
	_env.glow_bloom = 0.03
	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	_env.fog_aerial_perspective = 0.55
	_env.fog_sky_affect = 0.25
	_env.adjustment_enabled = true
	_env.adjustment_saturation = 0.92
	_env.adjustment_contrast = 1.08
	_sun.shadow_enabled = true
	_sun.directional_shadow_blend_splits = true
	_sun.light_angular_distance = 1.2
	add_to_group("picture_detail")
	set_detail(PictureDetail.look())
	_build_rain()
	_build_snow()
	_apply()

func set_detail(look: Dictionary) -> void:
	_env.ssao_enabled = look["ssao"]
	_sun.directional_shadow_max_distance = look["shadow_m"]
	_sun.directional_shadow_mode = look["splits"]

func _build_rain() -> void:
	_rain = GPUParticles3D.new()
	_rain.amount = 5200
	_rain.lifetime = 0.75
	_rain.preprocess = 0.75
	_rain.visibility_aabb = AABB(Vector3(-24, -16, -24), Vector3(48, 32, 48))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(17, 1, 17)
	pm.direction = Vector3(0.12, -1, 0.05)
	pm.spread = 1.5
	pm.initial_velocity_min = 17.0
	pm.initial_velocity_max = 21.0
	pm.gravity = Vector3.ZERO
	_rain.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.005, 0.50)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.70, 0.75, 0.80, 0.19)
	# Drops right at the eye would show as thick bars, so they fade out
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	mat.distance_fade_min_distance = 1.6
	mat.distance_fade_max_distance = 5.5
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	quad.material = mat
	_rain.draw_pass_1 = quad
	add_child(_rain)

func _build_snow() -> void:
	_snow = GPUParticles3D.new()
	_snow.amount = 7000
	_snow.lifetime = 7.0
	_snow.preprocess = 7.0
	_snow.visibility_aabb = AABB(Vector3(-30, -20, -30), Vector3(60, 40, 60))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(19, 1, 19)
	pm.direction = Vector3(0.45, -1, 0.2)
	pm.spread = 12.0
	pm.initial_velocity_min = 1.1 # assumption: snowflakes fall at one to two metres a second
	pm.initial_velocity_max = 2.0
	pm.gravity = Vector3.ZERO
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.35
	pm.turbulence_noise_scale = 3.0
	_snow.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.024, 0.024)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.82, 0.86, 0.92, 0.7)
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	mat.distance_fade_min_distance = 0.6
	mat.distance_fade_max_distance = 2.0
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	quad.material = mat
	_snow.draw_pass_1 = quad
	add_child(_snow)

func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		_rain.global_position = cam.global_position + Vector3(0.0, 9.0, 0.0)
		_snow.global_position = cam.global_position + Vector3(-3.0, 7.0, 0.0)
	_rain.visible = not GameState.is_inside_hq
	_snow.visible = _rain.visible
	_accum += delta
	if _accum >= 0.1:
		_accum = 0.0
		_apply()

func _apply() -> void:
	var t := GameState.sim_seconds
	var hour := WeatherModel.hour_of(t)
	var day := WeatherModel.daylight(t)
	var rain := WeatherModel.rain(t)
	var damp := LandLook.damp()
	var freezing := SeasonModel.temperature_c(t) < 0.5
	wetness = clampf(damp + (0.15 if freezing else 1.0 - damp) * maxf(rain, WeatherModel.rain(t - 2700.0)), 0.0, 1.0)
	wind = 0.35 + 0.65 * rain
	# Sun rises in the east (+X), passes the south (+Z) at noon and sets in the west.
	var arc := (hour - WeatherModel.SUNRISE_HOUR) / (WeatherModel.SUNSET_HOUR - WeatherModel.SUNRISE_HOUR) * PI
	var sun_dir := Vector3(cos(arc), sin(arc) * 0.62, 0.55).normalized()
	var low := 1.0 - smoothstep(0.05, 0.40, sun_dir.y)
	var by_moon := day < 0.03
	var light_dir := Vector3(-0.35, 0.75, 0.40).normalized() if by_moon else Vector3(sun_dir.x, maxf(sun_dir.y, 0.07), sun_dir.z).normalized()
	_sun.look_at_from_position(light_dir * 100.0, Vector3.ZERO, Vector3.UP if absf(light_dir.y) < 0.98 else Vector3.RIGHT)
	_sun.light_energy = 0.42 * (1.0 - 0.6 * rain) if by_moon else lerpf(0.05, 1.75, day) * (1.0 - 0.72 * rain)
	_sun.light_color = Color(0.55, 0.65, 0.85) if by_moon else Color(1.0, 0.95, 0.86).lerp(Color(1.0, 0.70, 0.44), low)

	var horizon := Color(0.62, 0.64, 0.65).lerp(Color(0.72, 0.60, 0.50), low * (1.0 - rain) * 0.8).lerp(Color(0.44, 0.47, 0.50), rain * 0.8)
	var zenith := Color(0.33, 0.39, 0.47).lerp(Color(0.30, 0.33, 0.36), rain)
	var night := Color(0.075, 0.095, 0.135) # a full moon behind thin cloud: dark, but a man can find his way
	_sky.set_shader_parameter("horizon_color", night.lerp(horizon, day))
	_sky.set_shader_parameter("zenith_color", (night * 0.6).lerp(zenith, day))
	_sky.set_shader_parameter("glow_color", Color(1.0, 0.62, 0.34).lerp(Color(1.0, 0.92, 0.80), 1.0 - low) * day)
	_sky.set_shader_parameter("sun_dir", sun_dir)
	_sky.set_shader_parameter("cloud_cover", 0.55 + 0.45 * rain)
	_sky.set_shader_parameter("light", 1.0)
	_env.ambient_light_sky_contribution = 1.0
	_env.ambient_light_energy = lerpf(2.6, 1.0 + 0.55 * low, day)
	_env.fog_light_color = night.lerp(horizon, day) * 0.92
	var dawn_mist := (1.0 - smoothstep(0.0, 2.6, absf(hour - 6.6))) * 0.0022
	# assumption: in a generated country clear air shows the next town, some four kilometres off
	var clear := 0.0007 if SectorLayout.WORLD == null else 0.00032
	_env.fog_density = clear + dawn_mist + 0.0022 * rain
	_env.fog_height = 1.5
	_env.fog_height_density = 0.004 + dawn_mist * 12.0
	_rain.amount_ratio = rain
	_rain.emitting = rain > 0.04 and not freezing
	_snow.amount_ratio = rain
	_snow.emitting = rain > 0.04 and freezing
	weather_changed.emit(wind, wetness)
