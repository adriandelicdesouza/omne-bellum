shader_type canvas_item;
// Tunnel vision under fire and a dark red edge when hurt. Invisible when calm and unhurt.
uniform float suppression = 0.0;
uniform float pain = 0.0;

void fragment() {
	vec2 d = (UV - 0.5) * vec2(1.15, 1.0);
	float r = length(d) * 1.55;
	float dark = smoothstep(1.0 - suppression * 0.62, 1.25, r) * suppression * 0.92;
	float red = smoothstep(1.0 - pain * 0.55, 1.35, r) * pain * 0.75;
	COLOR = vec4(mix(vec3(0.02, 0.018, 0.016), vec3(0.20, 0.012, 0.008), red / max(red + dark, 0.001)), max(dark, red));
}
