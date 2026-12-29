shader_type spatial;
// Farmland, steppe or desert. Heights come from the same grid the simulation uses (SectorTerrain).
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/fields.gdshaderinc"
uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform sampler2D surface_tex : filter_nearest, repeat_disable;
uniform sampler2D obstacle_tex : filter_nearest, repeat_disable;
uniform sampler2D tile_mask : filter_nearest, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool displaced = true;
uniform float wetness : hint_range(0.0, 1.0) = 0.5;
uniform vec2 world_min = vec2(-700.0, -1000.0);
uniform float grid_m = 4.0;
uniform float grid_n = 501.0;
uniform vec3 grass_dark = vec3(0.085, 0.108, 0.036); // colours of the country, from LandLook
uniform vec3 grass_light = vec3(0.150, 0.158, 0.058);
uniform vec3 dry_dark = vec3(0.128, 0.120, 0.052);
uniform vec3 dry_light = vec3(0.185, 0.155, 0.076);
uniform float dryness = 0.0;
uniform float growth = 0.0;
uniform float snow = 0.0;
uniform vec3 mud_dark = vec3(0.088, 0.066, 0.044);
uniform vec3 mud_light = vec3(0.150, 0.118, 0.080);

varying vec3 wpos;
varying float earth;

float ground(vec2 p) {
	return textureLod(height_tex, ((p - world_min) / grid_m + 0.5) / grid_n, 0.0).r;
}

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (displaced) {
		w.y = ground(w.xz);
		VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.0)).xyz;
		float e = grid_m;
		NORMAL = normalize(vec3(ground(w.xz - vec2(e, 0.0)) - ground(w.xz + vec2(e, 0.0)), 2.0 * e, ground(w.xz - vec2(0.0, e)) - ground(w.xz + vec2(0.0, e))));
		earth = 0.0;
	} else {
		earth = COLOR.r;
	}
	wpos = w;
}

// Smoothly blended share of the 2 m cells around p that hold a given value.
float cell_share(sampler2D tex, vec2 p, float value) {
	vec2 g = (p - world_min) / 2.0 - 0.5;
	ivec2 c = ivec2(floor(g));
	vec2 f = smoothstep(0.0, 1.0, fract(g));
	float a = abs(texelFetch(tex, c, 0).r * 255.0 - value) < 0.5 ? 1.0 : 0.0;
	float b = abs(texelFetch(tex, c + ivec2(1, 0), 0).r * 255.0 - value) < 0.5 ? 1.0 : 0.0;
	float d = abs(texelFetch(tex, c + ivec2(0, 1), 0).r * 255.0 - value) < 0.5 ? 1.0 : 0.0;
	float e = abs(texelFetch(tex, c + ivec2(1, 1), 0).r * 255.0 - value) < 0.5 ? 1.0 : 0.0;
	return mix(mix(a, b, f.x), mix(d, e, f.x), f.y);
}

void fragment() {
	if (displaced) {
		ivec2 tile = ivec2(floor(wpos.xz / 32.0)) + ivec2(96); // half of TerrainView.MASK_N
		if (texelFetch(tile_mask, tile, 0).r > 0.5) {
			discard;
		}
	}
	vec2 p = wpos.xz;
	float n_big = texture(noise_tex, p * 0.0041).r;
	float n_mid = texture(noise_tex, p * 0.031).r;
	float n_fine = texture(noise_tex, p * 0.23).r;
	float n_grit = texture(noise_tex, p * 1.1).r;

	vec2 wob = p + (vec2(n_mid, n_fine) - 0.5) * 2.4;
	float road = cell_share(surface_tex, wob, 1.0);
	float yard = cell_share(surface_tex, wob, 2.0);
	float bed = cell_share(surface_tex, wob, 3.0); // under water
	float shade = max(cell_share(obstacle_tex, wob, 1.0), cell_share(obstacle_tex, wob, 4.0));

	// Pasture, stubble and worn patches
	vec3 pasture = mix(grass_dark, grass_light, n_fine * 0.7 + n_grit * 0.3) * mix(vec3(1.0), vec3(0.72, 1.28, 0.80), growth);
	vec3 stubble = mix(dry_light, dry_dark, n_fine);
	vec3 grass = mix(pasture, stubble, smoothstep(0.50, 0.66, n_big + (n_mid - 0.5) * 0.25 + dryness * 0.45 - growth * 0.10));
	if (parcelled) {
		vec2 q = to_field(p + (vec2(n_fine, n_grit) - 0.5) * 0.9);
		int v = crop_byte(q);
		int crop = v % 8;
		float shade_of = 0.84 + 0.32 * float(v / 16) / 15.0;
		float along = (v / 8) % 2 == 1 ? q.x : q.y;
		float width = fwidth(along);
		float furrow = sin(along * 7.0) * (1.0 - smoothstep(0.12, 0.40, width));
		float swath = step(0.5, fract(along / 17.0)) * (1.0 - smoothstep(3.0, 8.0, width));
		vec3 soil = mix(mud_dark, mud_light, 0.45 + 0.35 * n_fine);
		if (crop == 1) {
			grass = mix(pasture, stubble, smoothstep(0.62, 0.80, n_mid + dryness * 0.3) * 0.5) * shade_of;
		} else if (crop == 2) {
			grass = mix(dry_light * 1.12, dry_dark, n_fine * 0.55 - furrow * 0.18) * (shade_of + 0.07 * swath);
		} else if (crop == 3) {
			grass = soil * (shade_of * 0.96 + furrow * 0.20 + 0.05 * swath);
		} else if (crop == 4) {
			grass = mix(grass_light * vec3(0.66, 1.16, 0.62), soil, clamp(0.16 - furrow * 0.30, 0.0, 0.6)) * (shade_of + 0.06 * swath);
		} else if (crop == 5) {
			grass = mix(mix(grass_light, dry_light, 0.45), dry_light * 1.1, smoothstep(0.55, 0.9, furrow * 0.5 + n_fine)) * (shade_of + 0.09 * swath);
		} else if (crop == 6) {
			grass = mix(pasture * vec3(0.92, 1.05, 0.86), soil, smoothstep(0.46, 0.62, n_mid + (n_fine - 0.5) * 0.4) * 0.65) * shade_of;
		}
	}
	vec3 litter = mix(vec3(0.075, 0.058, 0.032), vec3(0.135, 0.092, 0.040), n_grit);
	grass = mix(grass, litter, shade * 0.85);
	vec3 mud = mix(mud_dark, mud_light, n_fine * 0.6 + n_grit * 0.4);
	mud *= 0.80 + 0.35 * n_mid;

	float bare = clamp(max(max(max(road, bed), yard * smoothstep(0.30, 0.55, n_fine + yard * 0.25)), earth), 0.0, 1.0);
	bare = max(bare, smoothstep(0.70, 0.80, n_mid + n_fine * 0.12) * 0.7);
	vec3 col = mix(grass, mud, bare);

	// Wheel ruts hold water when it has rained
	float hollow = smoothstep(0.50, 0.33, n_mid * 0.60 + n_fine * 0.40);
	float puddle = clamp(max(road, yard) * hollow * smoothstep(0.15, 0.75, wetness), 0.0, 1.0) * step(earth, 0.1);
	puddle = smoothstep(0.42, 0.62, puddle * mix(1.0, 0.86, yard));

	float h1 = texture(noise_tex, p * 0.23 + vec2(0.004, 0.0)).r - n_fine;
	float h2 = texture(noise_tex, p * 0.23 + vec2(0.0, 0.004)).r - n_fine;
	float g1 = texture(noise_tex, p * 1.1 + vec2(0.006, 0.0)).r - n_grit;
	float g2 = texture(noise_tex, p * 1.1 + vec2(0.0, 0.006)).r - n_grit;
	vec3 bump = vec3(-(h1 * 5.0 + g1 * 3.0), 0.0, -(h2 * 5.0 + g2 * 3.0)) * (1.0 - puddle);
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz + bump);
	NORMAL = normalize((VIEW_MATRIX * vec4(mix(wn, vec3(0.0, 1.0, 0.0), puddle), 0.0)).xyz);

	col *= mix(1.0, 0.70, wetness * (0.4 + 0.6 * bare));
	// Snow lies on open ground, thins under trees and is churned up on roads and diggings
	float lying = snow * (1.0 - 0.55 * shade) * (1.0 - 0.80 * road) * (1.0 - 0.45 * yard) * (1.0 - 0.85 * earth);
	float white = smoothstep(0.52, 0.30, n_mid * 0.45 + n_fine * 0.35 + n_grit * 0.20 + (0.55 - lying) * 0.75) * step(0.01, snow);
	col = mix(col, vec3(0.70, 0.74, 0.80) * (0.86 + 0.20 * n_fine), white * 0.94);
	puddle *= 1.0 - snow;
	ALBEDO = mix(col, vec3(0.030, 0.028, 0.024), puddle);
	ROUGHNESS = mix(mix(0.97, mix(0.95, 0.74, wetness), bare), 0.04, puddle);
	SPECULAR = mix(0.20, 0.5, max(bare * wetness * 0.35, puddle));
	AO = mix(1.0, 0.55, shade);
}
