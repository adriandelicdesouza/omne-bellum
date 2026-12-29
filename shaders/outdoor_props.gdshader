shader_type spatial;
// Shared material for everything built by MeshKit. Vertex colour carries the paint, vertex alpha the
// roughness, and world-aligned noise breaks up flat faces so stone and timber do not look like plastic.
render_mode diffuse_burley, specular_schlick_ggx;
// props.gdshader for the hundreds of houses and walls of a town. They always stand outdoors, and without a
// value of its own for each one there is no limit to how many can be drawn.
#define ALWAYS_OUTDOORS

#include "res://shaders/props.gdshaderinc"
