class_name Surfaces
extends RefCounted
## Photographed ground, walls and roofs (Poly Haven, CC0), stacked so one shader can pick from all of them.
## Also the map of climates: which parts of the country are snow and which are desert.

const NAMES: Array[String] = [
	"withered_grass", "leafy_grass", "farm_soil", "dirt_aerial_02", "snow_02", "snow_03", "aerial_sand", "rock_face_03", "forest_leaves_03",
	"cracked_concrete_wall", "brick_wall_001", "sandstone_blocks_05", "clay_roof_tiles_02", "corrugated_iron_03", "roof_planks",
	"concrete_wall_008", "tarred_gravel", "worn_plaster_wall"]
const FOLDER: String = "res://assets/surfaces/"

static var _pictures: Texture2DArray
static var _bumps: Texture2DArray
static var _means := PackedVector3Array()
static var _climate: ImageTexture
static var _extent: float = 1.0


## Gives a material the pictures and the climates. It is safe to call again once the climates are known.
static func dress(mat: ShaderMaterial) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _pictures == null:
		_pictures = _stack("_d", true)
		_bumps = _stack("_n", false)
	mat.set_shader_parameter("pictures", _pictures)
	mat.set_shader_parameter("bumps", _bumps)
	mat.set_shader_parameter("means", _means)
	mat.set_shader_parameter("climate", _climate)
	mat.set_shader_parameter("climate_extent", _extent if _climate != null else 0.0)


static func _stack(suffix: String, measure: bool) -> Texture2DArray:
	var all: Array[Image] = []
	for called in NAMES:
		var img: Image = (load(FOLDER + called + suffix + ".jpg") as Texture2D).get_image()
		all.append(img)
		if measure: # its average colour, so a picture can be tinted without going dark
			var c: Color = _average(img)
			_means.append(Vector3(c.r, c.g, c.b))
	var out := Texture2DArray.new()
	out.create_from_images(all)
	return out


static func _average(img: Image) -> Color:
	var small: Image = img.duplicate()
	if small.is_compressed():
		small.decompress()
	small.convert(Image.FORMAT_RGB8)
	small.resize(64, 64, Image.INTERPOLATE_BILINEAR)
	var sum := Vector3.ZERO
	for y in range(64):
		for x in range(64):
			var c: Color = small.get_pixel(x, y).srgb_to_linear()
			sum += Vector3(c.r, c.g, c.b)
	sum /= 4096.0
	return Color(sum.x, sum.y, sum.z)


## Red is snow, green is desert. `asks` gives both at a point of the land.
static func chart(extent: float, asks: Callable) -> void:
	var n: int = 128
	var img := Image.create(n, n, false, Image.FORMAT_RG8)
	for y in range(n):
		for x in range(n):
			var v: Vector2 = asks.call((x + 0.5) / n * 2.0 * extent - extent, (y + 0.5) / n * 2.0 * extent - extent)
			img.set_pixel(x, y, Color(v.x, v.y, 0.0))
	_climate = ImageTexture.create_from_image(img)
	_extent = extent


## Shaders put this in front. pic() is a picture as a tint round 1, bump() its slope along u and v.
const SHADER: String = """
uniform sampler2DArray pictures : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray bumps : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 means[18];
uniform sampler2D climate : filter_linear, repeat_disable, hint_default_black;
uniform float climate_extent = 0.0;
vec3 pic(vec2 uv, int n) { return texture(pictures, vec3(uv, float(n))).rgb / max(means[n], vec3(0.01)); }
vec2 bump(vec2 uv, int n) { return texture(bumps, vec3(uv, float(n))).rg * 2.0 - 1.0; }
vec2 weather_at(vec2 p) {
	if (climate_extent <= 0.0 || max(abs(p.x), abs(p.y)) > climate_extent) return vec2(0.0);
	return texture(climate, p / (2.0 * climate_extent) + 0.5).rg;
}
"""
