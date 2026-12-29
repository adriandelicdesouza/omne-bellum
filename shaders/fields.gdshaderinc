// The parcels of scripts/core/fields.gd, looked up where a shader needs them.
uniform bool parcelled = false;
uniform sampler2D crop_tex : filter_nearest, repeat_disable;
uniform vec2 crop_middle;
uniform float crop_yaw = 0.0;
const float CROP_HALF = 3520.0;

vec2 to_field(vec2 p) {
	vec2 d = p - crop_middle;
	float c = cos(crop_yaw);
	float s = sin(crop_yaw);
	vec2 r = vec2(c * d.x + s * d.y, c * d.y - s * d.x);
	return r + vec2(sin(r.y / 420.0), sin(r.x / 510.0)) * 60.0;
}

int crop_byte(vec2 q) {
	return parcelled ? int(texelFetch(crop_tex, ivec2((q + CROP_HALF) / 4.0), 0).r * 255.0 + 0.5) : 0;
}
