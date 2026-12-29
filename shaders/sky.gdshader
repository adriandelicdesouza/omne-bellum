shader_type sky;
// Low autumn overcast. Light, rain and sun height are set from the weather model every few frames.
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 horizon_color : source_color = vec3(0.60, 0.62, 0.63);
uniform vec3 zenith_color : source_color = vec3(0.34, 0.38, 0.43);
uniform vec3 glow_color : source_color = vec3(0.90, 0.66, 0.42);
uniform vec3 sun_dir = vec3(0.0, 0.3, 0.0);
uniform float cloud_cover = 0.7;
uniform float light = 1.0;

void sky() {
	vec3 d = EYEDIR;
	float up = max(d.y, 0.0);
	vec3 col = mix(horizon_color, zenith_color, pow(up, 0.55));
	vec2 uv = d.xz / (up + 0.16);
	float drift = TIME * 0.0035;
	float c1 = texture(noise_tex, uv * 0.055 + vec2(drift, drift * 0.4)).r;
	float c2 = texture(noise_tex, uv * 0.16 + vec2(drift * 1.7, 0.2)).r;
	float c3 = texture(noise_tex, uv * 0.41 + vec2(0.4, drift * 2.0)).r;
	float dens = c1 * 0.55 + c2 * 0.30 + c3 * 0.15;
	float cloud = smoothstep(0.62 - cloud_cover * 0.42, 0.80 - cloud_cover * 0.20, dens);
	vec3 lit = mix(horizon_color * 1.10, zenith_color * 0.62, smoothstep(0.35, 0.75, dens));
	col = mix(col, lit, cloud * smoothstep(0.0, 0.12, d.y));
	float toward = max(dot(normalize(d), normalize(sun_dir)), 0.0);
	float low = 1.0 - smoothstep(0.05, 0.45, abs(sun_dir.y));
	col += glow_color * (pow(toward, 6.0) * 0.55 * low + pow(toward, 60.0) * 0.35) * (1.0 - cloud * 0.72);
	COLOR = col * light;
}
