shader_type spatial;
// Rivers, streams and the sea. Level and shape come from WorldMap, like the ground they lie in.
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float wind = 0.4;
uniform float swell = 0.0; // 1 on the sea
uniform float snow = 0.0;
uniform vec3 deep = vec3(0.030, 0.042, 0.040);
uniform vec3 shallow = vec3(0.075, 0.080, 0.060);

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	vec2 run = vec2(TIME * 0.018, TIME * 0.011) * (0.6 + wind);
	float a = texture(noise_tex, p * 0.045 + run).r;
	float b = texture(noise_tex, p * 0.13 - run * 1.7).r;
	float e = 0.012;
	float ax = texture(noise_tex, p * 0.13 - run * 1.7 + vec2(e, 0.0)).r - b;
	float az = texture(noise_tex, p * 0.13 - run * 1.7 + vec2(0.0, e)).r - b;
	float far = smoothstep(40.0, 900.0, length(VERTEX));
	vec3 n = normalize(vec3(-ax * (1.2 + swell) * (1.0 - far * 0.8), 1.0, -az * (1.2 + swell) * (1.0 - far * 0.8)));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float edge = smoothstep(0.55, 1.0, abs(UV.x * 2.0 - 1.0)) * (1.0 - swell);
	vec3 col = mix(deep, shallow, clamp(edge + (a - 0.5) * 0.5, 0.0, 1.0));
	// Ice grows from the banks when it snows
	float ice = snow * smoothstep(0.35, 0.6, edge + a * 0.5);
	ALBEDO = mix(col, vec3(0.55, 0.60, 0.65), ice);
	ROUGHNESS = mix(0.10 + 0.12 * wind + far * 0.15, 0.5, ice);
	SPECULAR = 0.5;
}
