shader_type spatial;
// Grass that follows the camera: each tuft wraps around it, sits on the simulation's height grid and
// disappears on roads, yards, trenches and craters.
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled, shadows_disabled;

#include "res://shaders/fields.gdshaderinc"
uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform sampler2D surface_tex : filter_nearest, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec2 world_min = vec2(-700.0, -1000.0);
uniform float grid_m = 4.0;
uniform float grid_n = 501.0;
uniform float patch_m = 90.0;
uniform vec2 focus = vec2(0.0);
uniform float wind = 0.4;
uniform float tufts = 1.0; // share of tufts this country grows
uniform vec3 grass_dark = vec3(0.085, 0.108, 0.036); // colours of the country, from LandLook
uniform vec3 grass_light = vec3(0.150, 0.158, 0.058);
uniform vec3 dry_dark = vec3(0.128, 0.120, 0.052);
uniform vec3 dry_light = vec3(0.185, 0.155, 0.076);
uniform float dryness = 0.0;
uniform float growth = 0.0;
uniform float snow = 0.0;
uniform vec4 works[24]; // two ends of each nearby trench, or a crater centre twice
uniform float work_radius[24];
uniform int work_count = 0;

varying vec3 tint;

void vertex() {
	vec2 base = MODEL_MATRIX[3].xz;
	vec2 p = focus + mod(base - focus + patch_m * 0.5, patch_m) - patch_m * 0.5;
	float h = textureLod(height_tex, ((p - world_min) / grid_m + 0.5) / grid_n, 0.0).r;
	float s = texelFetch(surface_tex, ivec2((p - world_min) / 2.0), 0).r * 255.0;
	float n_big = textureLod(noise_tex, p * 0.0041, 0.0).r;
	float n_mid = textureLod(noise_tex, p * 0.031, 0.0).r;
	float n_fine = textureLod(noise_tex, p * 0.23, 0.0).r;
	float keep = s > 0.5 ? 0.0 : 1.0;
	keep *= 1.0 - smoothstep(0.62, 0.74, n_mid + n_fine * 0.12);
	keep *= 1.0 - smoothstep(patch_m * 0.34, patch_m * 0.5, distance(p, focus));
	for (int i = 0; i < work_count; i++) {
		vec2 a = works[i].xy;
		vec2 ab = works[i].zw - a;
		float k = clamp(dot(p - a, ab) / max(dot(ab, ab), 0.0001), 0.0, 1.0);
		keep *= smoothstep(work_radius[i], work_radius[i] + 0.5, distance(p, a + ab * k));
	}
	int crop = crop_byte(to_field(p)) % 8;
	keep *= crop == 3 ? 0.0 : (crop == 2 ? 0.55 : 1.0);
	keep *= step(fract(n_fine * 7.3 + n_mid * 3.1), tufts);
	float tall = (0.55 + 0.9 * n_mid) * keep * (1.0 + 0.5 * growth) * (1.0 - 0.45 * snow);
	vec3 local = mat3(MODEL_MATRIX) * VERTEX * vec3(1.0, tall, 1.0) * (keep > 0.02 ? 1.0 : 0.0);
	float t = TIME * (1.2 + wind) + p.x * 0.35 + p.y * 0.2;
	local.xz += vec2(1.0, 0.5) * (sin(t) * 0.5 + 0.35) * wind * 0.32 * max(local.y, 0.0);
	vec3 world = vec3(p.x, h - 0.02, p.y) + local;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	NORMAL = normalize(inverse(mat3(MODEL_MATRIX)) * vec3(0.0, 1.0, 0.0));
	vec3 green = mix(grass_dark, grass_light * 1.13, n_fine) * mix(vec3(1.0), vec3(0.72, 1.28, 0.80), growth);
	vec3 straw = dry_light * 1.29;
	tint = mix(green, straw, smoothstep(0.50, 0.66, n_big + (n_mid - 0.5) * 0.25 + dryness * 0.45 - growth * 0.10)) * mix(0.42, 1.05, UV.y);
	tint = mix(tint, vec3(0.62, 0.64, 0.66), snow * 0.45 * (1.0 - UV.y * 0.6));
}

void fragment() {
	ALBEDO = tint;
	ROUGHNESS = 0.95;
	BACKLIGHT = vec3(0.06, 0.07, 0.02);
}
