shader_type spatial;
// The ground of a firefight: fields, lanes, trodden yards and dug earth in the paint of the country map.
render_mode diffuse_burley, specular_disabled;

#include "res://shaders/fight_land.gdshaderinc"

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float far = length(VERTEX);
	float broad = texture(noise_tex, at.xz * 0.0065).r;
	float mid = texture(noise_tex, at.xz * 0.047).r;
	float fine = texture(noise_tex, at.xz * 0.41).r;
	float grit = texture(noise_tex, at.xz * 2.3).r;
	float close = 1.0 - smoothstep(20.0, 90.0, far);
	float grown;
	vec3 col = field_paint(at.xz + (vec2(mid, fine) - 0.5) * 0.8, clamp(broad * 0.7 + mid * 0.4, 0.0, 1.0), mix(0.5, fine, 0.4 + 0.6 * close), grown);
	vec2 q = folded(at.xz);
	vec3 f = texelFetch(fields_tex, ivec2(q + LAND_HALF + 0.5), 0).rgb;
	int crop = int(f.r * 255.0 + 0.5);
	if (crop >= 1 && crop <= 3) {
		float turn = f.g * 3.1416;
		float rows = sin(dot(at.xz, vec2(cos(turn), sin(turn))) * (crop == 2 ? 9.0 : 14.0));
		col *= 1.0 + rows * (crop == 2 ? 0.22 : 0.13) * (1.0 - smoothstep(35.0, 130.0, far));
	}
	vec3 dirt = mix(vec3(0.130, 0.098, 0.066), vec3(0.215, 0.172, 0.122), clamp(fine * 0.6 + grit * 0.5, 0.0, 1.0));
	col = mix(col, dirt, smoothstep(0.70, 0.85, mid + fine * 0.18) * 0.55);
	vec4 m = texture(marks_tex, (q + LAND_HALF + 0.5) / LAND_N);
	vec2 past = abs(at.xz) - LAND_HALF;
	m.gb *= step(max(past.x, past.y), 0.0);
	float ragged = (fine - 0.5) * 0.55 + (grit - 0.5) * 0.2;
	float road = smoothstep(0.30, 0.62, m.r + ragged * 0.6);
	float across = abs(at.x - sin((at.z + 180.0) * 0.02) * 0.6);
	float ruts = smoothstep(0.32, 0.0, abs(across - 0.95)) * step(max(past.x, 0.0), 0.0);
	vec3 lane = mix(vec3(0.285, 0.238, 0.168), vec3(0.385, 0.330, 0.245), fine) * (0.82 + 0.36 * grit);
	lane = mix(lane, lane * 0.66, ruts);
	lane = mix(lane, col, smoothstep(0.35, 0.05, across) * smoothstep(0.4, 0.62, mid) * 0.7);
	col = mix(col, lane, road);
	col = mix(col, mix(dirt * 1.25, col, smoothstep(0.45, 0.70, mid)), smoothstep(0.25, 0.75, m.g + ragged));
	col = mix(col, dirt * 0.92, smoothstep(0.30, 0.65, m.b + ragged));
	float steep = 1.0 - (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y;
	col = mix(col, dirt, smoothstep(0.12, 0.30, steep + ragged * 0.1) * 0.85);
	ALBEDO = col * (0.86 + 0.28 * mix(0.5, grit, close));
	ROUGHNESS = 0.97;
	vec3 bump = vec3(texture(noise_tex, at.xz * 1.3 + vec2(0.004, 0.0)).r - texture(noise_tex, at.xz * 1.3 - vec2(0.004, 0.0)).r, 0.0, texture(noise_tex, at.xz * 1.3 + vec2(0.0, 0.004)).r - texture(noise_tex, at.xz * 1.3 - vec2(0.0, 0.004)).r);
	NORMAL = normalize(NORMAL - (VIEW_MATRIX * vec4(bump, 0.0)).xyz * 1.4 * close);
}
