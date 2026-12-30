shader_type spatial;
// Smooth world-space triplanar PBR shader for volumetric 3D voxel terrain
// (Zylann VoxelMesherTransvoxel and pure-GDScript Surface Nets fallback).
// Zero pixelation, zero dithering — continuous procedural micro-detail, rock strata,
// wetness sheen, elevation/biome blending, cavity AO, and road/concrete/crater splats.
render_mode diffuse_burley, specular_schlick_ggx;

// Biome selector matching VoxelWorldData.VALID_BIOMES:
// 0 = temperate, 1 = alpine, 2 = arid, 3 = marsh, 4 = winter
uniform int biome_id = 0;
uniform float wetness : hint_range(0.0, 1.0) = 0.25;
uniform float snow_amount : hint_range(0.0, 1.0) = 0.0;
uniform float sand_amount : hint_range(0.0, 1.0) = 0.0;
uniform float snow_line_y = 26.0;
uniform float relief_scale = 1.0;

// Fallback mesher encodes (road, concrete, scorch, cavity_ao) in vertex COLOR.
uniform bool use_vertex_material_weights = false;

// Native Transvoxel mesher supplies world-space material splat texture:
// R = road, G = concrete/bunker, B = crater scorch / dug mud, A = riverbed/sand.
uniform bool use_splat_tex = false;
uniform sampler2D splat_tex : hint_default_black, filter_linear, repeat_disable;
uniform vec2 splat_origin = vec2(-256.0, -256.0);
uniform float splat_world_size = 512.0;

// Grounded military palette (Squad / Arma Reforger muted natural PBR albedo values)
uniform vec3 grass_dark : source_color = vec3(0.092, 0.122, 0.052);
uniform vec3 grass_light : source_color = vec3(0.168, 0.194, 0.084);
uniform vec3 mud_dark : source_color = vec3(0.084, 0.064, 0.044);
uniform vec3 mud_light : source_color = vec3(0.156, 0.122, 0.084);
uniform vec3 rock_dark : source_color = vec3(0.135, 0.132, 0.126);
uniform vec3 rock_light : source_color = vec3(0.245, 0.236, 0.218);
uniform vec3 road_color : source_color = vec3(0.165, 0.158, 0.146);
uniform vec3 concrete_color : source_color = vec3(0.320, 0.314, 0.296);
uniform vec3 sand_dark : source_color = vec3(0.340, 0.285, 0.198);
uniform vec3 sand_light : source_color = vec3(0.475, 0.412, 0.295);
uniform vec3 snow_color : source_color = vec3(0.760, 0.792, 0.835);
uniform vec3 scorch_color : source_color = vec3(0.046, 0.042, 0.038);

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec4 v_mat_weights;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	// Quintic C2 smoothstep prevents grid artifacts in analytical normal derivatives
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
	float sum = 0.0;
	float amp = 0.52;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		sum += amp * value_noise2(p);
		p = rot * p * 2.07 + vec2(17.3, 9.1);
		amp *= 0.48;
	}
	return sum;
}

// Smooth triplanar sampling using world position and triplanar blend weights
float tri_fbm(vec3 p, vec3 w, float freq) {
	float nx = fbm2(p.zy * freq);
	float ny = fbm2(p.xz * freq);
	float nz = fbm2(p.xy * freq);
	return nx * w.x + ny * w.y + nz * w.z;
}

float tri_detail(vec3 p, vec3 w, float freq) {
	float nx = value_noise2(p.zy * freq);
	float ny = value_noise2(p.xz * freq);
	float nz = value_noise2(p.xy * freq);
	return nx * w.x + ny * w.y + nz * w.z;
}

void vertex() {
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_world_pos = wp.xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_mat_weights = COLOR;
}

void fragment() {
	vec3 wn = normalize(v_world_normal);
	vec3 abs_n = abs(wn);
	vec3 tri_w = pow(abs_n, vec3(4.0));
	tri_w /= max(tri_w.x + tri_w.y + tri_w.z, 0.0001);

	// Multi-scale world-space procedural fields (macro patch -> micro grit)
	float n_macro = tri_fbm(v_world_pos, tri_w, 0.045);
	float n_mid = tri_fbm(v_world_pos, tri_w, 0.24);
	float n_fine = tri_detail(v_world_pos, tri_w, 1.45);
	float n_micro = tri_detail(v_world_pos, tri_w, 5.20);

	// Rock strata pattern for vertical cliff faces, trench cuts, and bunker overhangs
	float strata_coord = v_world_pos.y * 2.6 + n_macro * 3.8 + n_mid * 0.85;
	float strata_band = 0.5 + 0.5 * sin(strata_coord * 3.14159);
	float strata_crisp = smoothstep(0.18, 0.82, strata_band);

	// Read material splat channels from vertex weights and/or world splat texture
	float w_road = 0.0;
	float w_concrete = 0.0;
	float w_scorch = 0.0;
	float w_river_sand = 0.0;
	float cavity_ao = 1.0;

	if (use_vertex_material_weights) {
		w_road = clamp(v_mat_weights.r, 0.0, 1.0);
		w_concrete = clamp(v_mat_weights.g, 0.0, 1.0);
		w_scorch = clamp(v_mat_weights.b, 0.0, 1.0);
		cavity_ao = clamp(v_mat_weights.a, 0.35, 1.0);
	}

	if (use_splat_tex && splat_world_size > 1.0) {
		vec2 suv = (v_world_pos.xz - splat_origin) / splat_world_size;
		if (suv.x >= 0.0 && suv.x <= 1.0 && suv.y >= 0.0 && suv.y <= 1.0) {
			vec4 sp = texture(splat_tex, suv);
			w_road = max(w_road, sp.r);
			w_concrete = max(w_concrete, sp.g);
			w_scorch = max(w_scorch, sp.b);
			w_river_sand = max(w_river_sand, sp.a);
		}
	}

	// Base material colors with organic multi-octave variation
	vec3 col_grass = mix(grass_dark, grass_light, clamp(n_mid * 0.65 + n_fine * 0.35, 0.0, 1.0));
	// Subtle dry straw modulation on temperate/marsh open slopes
	vec3 col_dry = mix(vec3(0.158, 0.145, 0.072), vec3(0.215, 0.190, 0.095), n_fine);
	col_grass = mix(col_grass, col_dry, smoothstep(0.55, 0.80, n_macro) * 0.45);

	vec3 col_mud = mix(mud_dark, mud_light, clamp(n_mid * 0.55 + n_fine * 0.30 + n_micro * 0.15, 0.0, 1.0));
	vec3 col_rock = mix(rock_dark, rock_light, clamp(strata_crisp * 0.58 + n_mid * 0.27 + n_fine * 0.15, 0.0, 1.0));
	vec3 col_sand = mix(sand_dark, sand_light, clamp(n_macro * 0.5 + n_fine * 0.35 + n_micro * 0.15, 0.0, 1.0));
	vec3 col_snow = snow_color * (0.90 + 0.12 * n_fine + 0.04 * n_micro);

	// Poured bunker concrete with subtle formwork seam bands and aggregate variation
	float form_seam = smoothstep(0.92, 0.99, abs(sin(v_world_pos.y * 3.14159)));
	vec3 col_concrete = concrete_color * (0.88 + 0.18 * n_mid + 0.08 * n_micro) * (1.0 - 0.14 * form_seam);

	// Compacted macadam/gravel roadbed
	vec3 col_road = road_color * (0.82 + 0.26 * n_fine + 0.14 * n_micro);

	// Crater blast scorch fading into pulverized earth
	vec3 col_scorch = mix(col_mud * 0.65, scorch_color * (0.85 + 0.30 * n_micro), smoothstep(0.15, 0.75, w_scorch));

	// Start with biome base ground
	vec3 albedo = col_grass;
	float rough = mix(0.90, 0.96, n_fine);

	// Marsh biome adds wet peat/mud on low ground
	if (biome_id == 3) {
		float marsh_mud = smoothstep(2.4, -0.4, v_world_pos.y + (n_macro - 0.5) * 1.8);
		albedo = mix(albedo, col_mud, marsh_mud * 0.85);
		rough = mix(rough, 0.80, marsh_mud);
	}

	// Arid biome and riverbed sand blending
	float effective_sand = max(sand_amount, biome_id == 2 ? 0.92 : 0.0);
	float sand_mask = clamp(max(effective_sand * smoothstep(0.35, 0.72, wn.y), w_river_sand * smoothstep(0.25, 0.65, wn.y)), 0.0, 1.0);
	albedo = mix(albedo, col_sand, sand_mask);
	rough = mix(rough, 0.88 + 0.06 * n_micro, sand_mask);

	// Slope-based mud transition on moderate banks & stratified rock on steep walls / ceilings
	float slope_mud = smoothstep(0.86, 0.66, wn.y) * smoothstep(0.42, 0.68, wn.y);
	albedo = mix(albedo, col_mud, slope_mud * 0.68 * (1.0 - effective_sand * 0.6));
	rough = mix(rough, 0.88, slope_mud * 0.5);

	float rock_slope = smoothstep(0.74, 0.48, wn.y);
	if (biome_id == 1) {
		// Alpine exposes rock strata slightly earlier on ridge faces
		rock_slope = max(rock_slope, smoothstep(0.82, 0.56, wn.y));
	}
	// Underground ceilings/overhangs (wn.y < 0.0) show stratified rock unless lined with concrete
	float ceiling_mask = smoothstep(0.15, -0.25, wn.y);
	float rock_weight = clamp(max(rock_slope, ceiling_mask), 0.0, 1.0);
	albedo = mix(albedo, col_rock, rock_weight);
	rough = mix(rough, 0.78 + 0.12 * (1.0 - strata_crisp), rock_weight);

	// Elevation & winter snow accumulation (upward-facing only, never under overhangs!)
	float biome_snow = biome_id == 4 ? 0.95 : 0.0;
	float elev_snow = smoothstep(snow_line_y - 4.0, snow_line_y + 8.0, v_world_pos.y + (n_macro - 0.5) * 6.0);
	float snow_cov = max(max(snow_amount, biome_snow), elev_snow * clamp(relief_scale, 0.0, 1.0));
	float snow_mask = clamp(snow_cov * smoothstep(0.48, 0.76, wn.y) * (1.0 - w_road * 0.78) * (1.0 - w_scorch * 0.85) * (1.0 - w_concrete * 0.65), 0.0, 1.0);
	snow_mask = smoothstep(0.22, 0.65, snow_mask + (n_mid - 0.5) * 0.22);
	albedo = mix(albedo, col_snow, snow_mask);
	rough = mix(rough, 0.64 + 0.12 * n_fine, snow_mask);

	// Overlay explicit military surface splats: road, crater scorch/mud, bunker concrete
	albedo = mix(albedo, col_road, w_road * smoothstep(0.35, 0.70, wn.y));
	rough = mix(rough, 0.74 + 0.12 * n_fine, w_road * smoothstep(0.35, 0.70, wn.y));

	float scorch_blend = smoothstep(0.05, 0.65, w_scorch);
	albedo = mix(albedo, col_scorch, scorch_blend * 0.92);
	rough = mix(rough, 0.94, scorch_blend);

	float concrete_blend = smoothstep(0.15, 0.70, w_concrete);
	albedo = mix(albedo, col_concrete, concrete_blend);
	rough = mix(rough, 0.78 + 0.08 * n_micro, concrete_blend);

	// Physical wetness sheen: darkens porous soil/rock/road/concrete & forms subtle puddles
	float wet_porous = clamp(0.38 + 0.45 * max(max(w_road, slope_mud), w_scorch) + 0.25 * rock_weight, 0.0, 1.0);
	float active_wet = wetness * (1.0 - snow_mask * 0.85);
	albedo *= mix(1.0, 0.68, active_wet * wet_porous);
	rough = mix(rough, max(rough * 0.58, 0.24), active_wet * wet_porous);

	float hollow = smoothstep(0.46, 0.28, n_mid * 0.65 + n_fine * 0.35);
	float puddle = clamp(hollow * smoothstep(0.88, 0.97, wn.y) * smoothstep(0.28, 0.85, active_wet) * max(w_road, max(w_scorch, biome_id == 3 ? 0.65 : 0.15)), 0.0, 1.0);
	albedo = mix(albedo, albedo * 0.52, puddle * 0.65);
	rough = mix(rough, 0.06, puddle);

	// Analytical smooth triplanar normal perturbation (no texture required, zero pixelation)
	float eps = 0.09;
	float h0 = tri_detail(v_world_pos, tri_w, 1.35) * 0.62 + tri_detail(v_world_pos, tri_w, 4.40) * 0.24 + strata_band * 0.28 * rock_weight;
	float hx = tri_detail(v_world_pos + vec3(eps, 0.0, 0.0), tri_w, 1.35) * 0.62 + tri_detail(v_world_pos + vec3(eps, 0.0, 0.0), tri_w, 4.40) * 0.24 + strata_band * 0.28 * rock_weight;
	float hy = tri_detail(v_world_pos + vec3(0.0, eps, 0.0), tri_w, 1.35) * 0.62 + tri_detail(v_world_pos + vec3(0.0, eps, 0.0), tri_w, 4.40) * 0.24 + (0.5 + 0.5 * sin((strata_coord + eps * 2.6) * 3.14159)) * 0.28 * rock_weight;
	float hz = tri_detail(v_world_pos + vec3(0.0, 0.0, eps), tri_w, 1.35) * 0.62 + tri_detail(v_world_pos + vec3(0.0, 0.0, eps), tri_w, 4.40) * 0.24 + strata_band * 0.28 * rock_weight;

	vec3 grad = vec3(hx - h0, hy - h0, hz - h0) / eps;
	// Project gradient onto surface tangent plane so perturbation stays orthogonal to geometric normal
	vec3 tangent_grad = grad - wn * dot(grad, wn);
	float bump_strength = mix(0.24, 0.42, max(rock_weight, w_scorch)) * (1.0 - 0.35 * concrete_blend) * (1.0 - 0.45 * snow_mask) * (1.0 - puddle);
	vec3 perturbed_wn = normalize(wn - tangent_grad * bump_strength);
	vec3 final_wn = normalize(mix(perturbed_wn, vec3(0.0, 1.0, 0.0), puddle * 0.85));

	// Subtle cavity, trench wall, and underground overhang AO darkening
	float overhang_ao = mix(1.0, 0.62, smoothstep(0.20, -0.55, wn.y));
	float micro_ao = mix(0.84, 1.0, clamp(n_mid * 0.65 + n_fine * 0.35, 0.0, 1.0));
	float trench_ao = mix(1.0, 0.82, smoothstep(0.80, 0.25, abs(wn.y)) * (1.0 - concrete_blend * 0.3));

	ALBEDO = albedo;
	ROUGHNESS = clamp(rough, 0.05, 0.98);
	METALLIC = 0.0;
	SPECULAR = mix(0.26, 0.56, max(active_wet * 0.45, puddle));
	AO = clamp(cavity_ao * overhang_ao * micro_ao * trench_ao, 0.32, 1.0);
	NORMAL = normalize((VIEW_MATRIX * vec4(final_wn, 0.0)).xyz);
}
