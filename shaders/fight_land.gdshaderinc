// What grows where on a piece of FightGround, shared by the ground and the grass on it.
uniform sampler2D fields_tex : filter_nearest, repeat_disable; // r crop, g direction of its rows, b tone
uniform sampler2D marks_tex : filter_linear, repeat_disable; // r road, g yard, b dug earth
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
const float LAND_HALF = 180.0;
const float LAND_N = 361.0;

// Past the edge the country goes on as a mirror of itself, so hedges and roads run through.
vec2 folded(vec2 p) {
	return abs(mod(p - LAND_HALF, LAND_HALF * 4.0) - LAND_HALF * 2.0) - LAND_HALF;
}

vec3 field_paint(vec2 p, float broad, float fine, out float grown) {
	vec2 q = folded(p);
	vec3 f = texelFetch(fields_tex, ivec2(q + LAND_HALF + 0.5), 0).rgb;
	int crop = int(f.r * 255.0 + 0.5);
	vec3 col = mix(vec3(0.090, 0.128, 0.042), vec3(0.168, 0.192, 0.072), broad);
	grown = 1.0;
	if (crop == 1) { col = mix(vec3(0.30, 0.245, 0.115), vec3(0.40, 0.325, 0.15), broad); grown = 0.45; } // stubble
	else if (crop == 2) { col = mix(vec3(0.135, 0.100, 0.065), vec3(0.185, 0.140, 0.092), broad); grown = 0.0; } // ploughed
	else if (crop == 3) { col = mix(vec3(0.115, 0.175, 0.050), vec3(0.165, 0.225, 0.075), broad); grown = 0.6; } // young crop
	else if (crop == 4) { col = mix(vec3(0.185, 0.185, 0.080), vec3(0.265, 0.245, 0.110), broad); grown = 1.35; } // dry meadow
	return col * (0.88 + 0.24 * f.b) * (0.80 + 0.40 * fine);
}
