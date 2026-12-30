shader_type spatial;
// Grass round the eye. Each tuft stands on the height map and leaves roads, yards and dug earth bare.
render_mode world_vertex_coords, cull_disabled, diffuse_lambert_wrap, specular_disabled, shadows_disabled;

#include "res://shaders/fight_land.gdshaderinc"
uniform sampler2D height_tex : filter_nearest, repeat_disable;
uniform vec2 focus = vec2(0.0);
uniform float patch_m = 90.0;
uniform float wind = 0.4;
uniform vec2 wind_way = vec2(1.0, 0.5); // the way it blows: a marksman reads it here

varying vec3 tint;

float at_post(ivec2 c) {
	return texelFetch(height_tex, clamp(c, ivec2(0), ivec2(360)), 0).r;
}

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec2 p = root.xz;
	vec2 g = p + LAND_HALF;
	ivec2 c = ivec2(floor(g));
	vec2 k = g - floor(g);
	float h = k.x + k.y < 1.0
		? at_post(c) + (at_post(c + ivec2(1, 0)) - at_post(c)) * k.x + (at_post(c + ivec2(0, 1)) - at_post(c)) * k.y
		: at_post(c + ivec2(1, 1)) + (at_post(c + ivec2(0, 1)) - at_post(c + ivec2(1, 1))) * (1.0 - k.x) + (at_post(c + ivec2(1, 0)) - at_post(c + ivec2(1, 1))) * (1.0 - k.y);
	float mid = textureLod(noise_tex, p * 0.047, 0.0).r;
	float fine = textureLod(noise_tex, p * 0.23, 0.0).r;
	float broad = textureLod(noise_tex, p * 0.0065, 0.0).r;
	float grown;
	vec3 paint = field_paint(p, clamp(broad * 0.7 + mid * 0.4, 0.0, 1.0), fine, grown);
	vec4 m = textureLod(marks_tex, (g + 0.5) / LAND_N, 0.0);
	float keep = (1.0 - smoothstep(0.20, 0.45, m.r)) * (1.0 - smoothstep(0.25, 0.6, m.g)) * (1.0 - smoothstep(0.15, 0.4, m.b));
	keep *= step(max(abs(p.x), abs(p.y)), LAND_HALF - 0.5);
	keep *= 1.0 - smoothstep(patch_m * 0.34, patch_m * 0.5, distance(p, focus));
	float tall = grown * (0.50 + 1.0 * mid) * keep;
	vec3 local = (VERTEX - root) * vec3(1.0, tall, 1.0) * (tall > 0.03 ? 1.0 : 0.0);
	float t = TIME * (1.2 + wind) + p.x * 0.35 + p.y * 0.2;
	local.xz += wind_way * (sin(t) * 0.5 + 0.35) * wind * 0.30 * max(local.y, 0.0);
	VERTEX = vec3(p.x, h - 0.02, p.y) + local;
	NORMAL = vec3(0.0, 1.0, 0.0);
	tint = paint * mix(0.62, 1.42, UV.y);
}

void fragment() {
	ALBEDO = tint;
	ROUGHNESS = 0.95;
	BACKLIGHT = vec3(0.05, 0.06, 0.02);
}
