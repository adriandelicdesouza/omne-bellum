shader_type spatial;
// Leaf cards for hedges, trees and bushes. Wind comes from the weather model.
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;

uniform sampler2D leaf_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float wind = 0.4;
uniform float wetness : hint_range(0.0, 1.0) = 0.5;
uniform vec3 leaf_tint = vec3(1.0);
uniform float growth = 0.0;
uniform float leafless = 0.0; // share of leaves on the ground
uniform float snow = 0.0;
uniform float part_m = 5.0; // how near the eye must be for the leaves to part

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
	vec3 col = leaf.rgb * tint * leaf_tint * mix(vec3(1.0), vec3(0.70, 1.25, 0.75), growth) * mix(1.0, 0.78, wetness);
	// Twigs are the dark strokes in the leaf picture: when the leaves fall, mostly those are left
	float twig = 1.0 - smoothstep(0.16, 0.24, leaf.g);
	vec2 cell = floor(UV * 22.0);
	float fallen = step(fract(sin(dot(cell, vec2(12.9898, 78.233)) + floor(above_root.y * 3.0)) * 43758.5453), leafless * 0.88) * (1.0 - twig);
	col = mix(col, vec3(0.075, 0.060, 0.045), leafless * 0.65);
	vec3 up_world = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	col = mix(col, vec3(0.62, 0.65, 0.70), snow * smoothstep(0.25, 0.85, abs(up_world.y)) * 0.55);
	ALBEDO = col;
	// Troops cut firing slits. SectorTerrain lets a man within 6 m see through a hedge, so draw it so.
	float ragged = sin(above_root.x * 9.0 + above_root.z * 7.0) * 0.10 + sin(above_root.x * 23.0 - above_root.z * 19.0) * 0.06;
	float slit = smoothstep(0.70, 0.85, above_root.y + ragged) * (1.0 - smoothstep(1.95, 2.10, above_root.y + ragged)) * (1.0 - smoothstep(part_m, part_m * 1.3, eye_gap));
	ALPHA = leaf.a * (1.0 - slit) * (1.0 - fallen);
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL; // undo the automatic flip: both sides keep the rounded crown normal
	}
	ROUGHNESS = 0.9;
	BACKLIGHT = vec3(0.10, 0.11, 0.04);
}
