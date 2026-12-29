class_name LandLook
extends RefCounted
## What each country looks like (D9, D13): colours of its grass, earth, leaves and stone, and what the
## season does to them. Everything goes to the shaders as uniforms; nothing here affects the simulation.

const LOOKS: Dictionary = {
	"europe_farmland": {
		"grass_dark": Vector3(0.085, 0.108, 0.036), "grass_light": Vector3(0.150, 0.158, 0.058), "dry_dark": Vector3(0.128, 0.120, 0.052), "dry_light": Vector3(0.185, 0.155, 0.076),
		"mud_dark": Vector3(0.088, 0.066, 0.044), "mud_light": Vector3(0.150, 0.118, 0.080), "leaf_tint": Vector3(1.0, 1.0, 1.0), "wall_tint": Vector3(1.0, 1.0, 1.0), "dryness": 0.0, "tufts": 1.0, "damp": 0.45
	},
	"mountain_valley": {
		"grass_dark": Vector3(0.120, 0.112, 0.055), "grass_light": Vector3(0.200, 0.176, 0.098), "dry_dark": Vector3(0.200, 0.165, 0.112), "dry_light": Vector3(0.290, 0.245, 0.175),
		"mud_dark": Vector3(0.165, 0.132, 0.095), "mud_light": Vector3(0.270, 0.222, 0.165), "leaf_tint": Vector3(0.95, 1.02, 0.90), "wall_tint": Vector3(1.05, 0.90, 0.72), "dryness": 0.34, "tufts": 0.55, "damp": 0.12
	},
	"desert_highway": {
		"grass_dark": Vector3(0.200, 0.165, 0.095), "grass_light": Vector3(0.310, 0.255, 0.160), "dry_dark": Vector3(0.315, 0.245, 0.150), "dry_light": Vector3(0.430, 0.345, 0.225),
		"mud_dark": Vector3(0.250, 0.195, 0.125), "mud_light": Vector3(0.370, 0.295, 0.195), "leaf_tint": Vector3(1.10, 1.02, 0.80), "wall_tint": Vector3(1.25, 1.04, 0.78), "dryness": 0.62, "tufts": 0.22, "damp": 0.02
	},
	"urban_ruins": {
		"grass_dark": Vector3(0.082, 0.092, 0.048), "grass_light": Vector3(0.140, 0.140, 0.080), "dry_dark": Vector3(0.120, 0.112, 0.092), "dry_light": Vector3(0.185, 0.172, 0.145),
		"mud_dark": Vector3(0.095, 0.086, 0.074), "mud_light": Vector3(0.175, 0.162, 0.142), "leaf_tint": Vector3(0.90, 0.92, 0.86), "wall_tint": Vector3(0.86, 0.90, 0.94), "dryness": 0.22, "tufts": 0.8, "damp": 0.40
	},
	"winter_steppe": {
		"grass_dark": Vector3(0.120, 0.108, 0.050), "grass_light": Vector3(0.215, 0.185, 0.095), "dry_dark": Vector3(0.180, 0.150, 0.080), "dry_light": Vector3(0.275, 0.225, 0.130),
		"mud_dark": Vector3(0.050, 0.040, 0.032), "mud_light": Vector3(0.098, 0.080, 0.064), "leaf_tint": Vector3(1.0, 0.90, 0.72), "wall_tint": Vector3(0.98, 0.96, 0.92), "dryness": 0.18, "tufts": 1.0, "damp": 0.35
	}
}

static func look() -> Dictionary:
	return LOOKS.get(SectorLayout.BIOME, LOOKS["europe_farmland"])

static func damp() -> float:
	return look()["damp"] * (1.0 - 0.7 * SeasonModel.snow(GameState.sim_seconds))

## Sets every colour the shader knows about. Cheap enough to call when the weather is updated.
static func dress(mat: ShaderMaterial) -> void:
	var l := look()
	for key in l:
		if key != "damp":
			mat.set_shader_parameter(key, l[key])
	season(mat)

static func season(mat: ShaderMaterial) -> void:
	var t := GameState.sim_seconds
	mat.set_shader_parameter("snow", SeasonModel.snow(t))
	mat.set_shader_parameter("leafless", SeasonModel.bare(t))
	# Fresh growth away from winter. The hand-made look is autumn, which counts as none.
	mat.set_shader_parameter("growth", clampf(0.5 - SeasonModel.winter(t), 0.0, 0.5) * 2.0 * (1.0 - float(look()["dryness"])))
