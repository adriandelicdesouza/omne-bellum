shader_type spatial;
// Land past the border of a generated region (docs/12). The same grass, stubble and noise as
// terrain.gdshader, so the seam does not show. COLOR.r is forest canopy, 0 to 1.

uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float wetness : hint_range(0.0, 1.0) = 0.5;
uniform vec3 grass_dark = vec3(0.085, 0.108, 0.036); // colours of the country, from LandLook
uniform vec3 grass_light = vec3(0.150, 0.158, 0.058);
uniform vec3 dry_dark = vec3(0.128, 0.120, 0.052);
uniform vec3 dry_light = vec3(0.185, 0.155, 0.076);
uniform vec3 mud_dark = vec3(0.088, 0.066, 0.044);
uniform vec3 mud_light = vec3(0.150, 0.118, 0.080);
uniform vec3 leaf_tint = vec3(1.0);
uniform float dryness = 0.0;
uniform float growth = 0.0;
uniform float snow = 0.0;

varying vec3 wpos;
varying float canopy;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	canopy = COLOR.r;
}

void fragment() {
	vec2 p = wpos.xz;
	float n_big = texture(noise_tex, p * 0.0041).r;
	float n_mid = texture(noise_tex, p * 0.031).r;
	float n_fine = texture(noise_tex, p * 0.23).r;
	vec3 pasture = mix(grass_dark, grass_light, n_fine) * mix(vec3(1.0), vec3(0.72, 1.28, 0.80), growth);
	vec3 stubble = mix(dry_light, dry_dark, n_fine);
	vec3 col = mix(pasture, stubble, smoothstep(0.50, 0.66, n_big + (n_mid - 0.5) * 0.25 + dryness * 0.45 - growth * 0.10));
	vec3 mud = mix(mud_dark, mud_light, n_fine) * (0.80 + 0.35 * n_mid);
	col = mix(col, mud, smoothstep(0.70, 0.80, n_mid + n_fine * 0.12) * 0.7);
	col *= mix(1.0, 0.70, wetness * 0.4);
	col = mix(col, vec3(0.70, 0.74, 0.80), snow * smoothstep(0.75, 0.35, n_mid));
	float wood = smoothstep(0.35, 0.65, canopy + (n_mid - 0.5) * 0.5);
	vec3 leaves = vec3(0.055, 0.068, 0.032) * leaf_tint * (0.55 + 0.9 * n_mid);
	ALBEDO = mix(col, mix(leaves, vec3(0.50, 0.53, 0.55), snow * 0.35), wood);
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
}
