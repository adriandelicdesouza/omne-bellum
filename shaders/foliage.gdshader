shader_type spatial;
// Leaf cards for hedges, trees and bushes. Wind comes from the weather model.
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;

uniform sampler2D leaf_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float wind = 0.4;
uniform float wetness : hint_range(0.0, 1.0) = 0.5;

varying vec3 tint;
varying vec3 above_root; // metres from the plant's foot, world axes
varying float eye_gap; // horizontal metres from the camera to this leaf

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float t = TIME * (0.9 + wind) + root.x * 0.17 + root.z * 0.23;
	float sway = (sin(t) * 0.6 + sin(t * 2.7 + VERTEX.y) * 0.25) * wind * 0.05 * max(VERTEX.y, 0.0) * 0.5;
	VERTEX.xz += vec2(sway, sway * 0.6);
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	above_root = world - root;
	eye_gap = distance(world.xz, (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xz);
	tint = COLOR.rgb * INSTANCE_CUSTOM.rgb * 2.0;
}

void fragment() {
	vec4 leaf = texture(leaf_tex, UV);
	ALBEDO = leaf.rgb * tint * mix(1.0, 0.78, wetness);
	// Troops cut firing slits. SectorTerrain lets a man within 6 m see through a hedge, so draw it so.
	float ragged = sin(above_root.x * 9.0 + above_root.z * 7.0) * 0.10 + sin(above_root.x * 23.0 - above_root.z * 19.0) * 0.06;
	float slit = smoothstep(0.70, 0.85, above_root.y + ragged) * (1.0 - smoothstep(1.95, 2.10, above_root.y + ragged)) * (1.0 - smoothstep(5.0, 6.5, eye_gap));
	ALPHA = leaf.a * (1.0 - slit);
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL; // undo the automatic flip: both sides keep the rounded crown normal
	}
	ROUGHNESS = 0.9;
	BACKLIGHT = vec3(0.10, 0.11, 0.04);
}
