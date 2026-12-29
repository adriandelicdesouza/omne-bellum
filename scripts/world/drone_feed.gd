class_name DroneFeed
extends Node3D
## Screen in headquarters that shows what our own drone is looking at (D2, D8). It draws the world a
## second time, so it does so a few times a second, small, and only while somebody can see the screen.

const EVERY_SEC: float = 0.2
const PIXELS: Vector2i = Vector2i(400, 240)

var _view: SubViewport
var _cam: Camera3D
var _material: StandardMaterial3D
var _wait: float = 0.0
var _label: Label3D

func _ready() -> void:
	_view = SubViewport.new()
	_view.size = PIXELS
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.positional_shadow_atlas_size = 0
	add_child(_view)
	_cam = Camera3D.new()
	_cam.fov = 38.0
	_cam.far = 900.0
	_view.add_child(_cam)
	var frame := MeshKit.new()
	frame.box(Vector3(0, 0, -0.03), Vector3(1.06, 0.68, 0.05), Color(0.018, 0.018, 0.020, 0.5))
	frame.box(Vector3(0, -0.42, -0.03), Vector3(0.10, 0.20, 0.03), Color(0.018, 0.018, 0.020, 0.5))
	frame.instance(self, "Frame")
	var quad := QuadMesh.new()
	quad.size = Vector2(0.98, 0.59)
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.albedo_texture = _view.get_texture()
	quad.material = _material
	var screen := MeshInstance3D.new()
	screen.mesh = quad
	add_child(screen)
	_label = Label3D.new()
	_label.font_size = 48
	_label.pixel_size = 0.0012
	_label.position = Vector3(0, -0.24, 0.004)
	_label.modulate = Color(0.85, 0.95, 0.85)
	_label.outline_size = 6
	add_child(_label)
	_dark("No picture")

func _dark(text: String) -> void:
	_label.text = text
	_material.albedo_color = Color(0.05, 0.06, 0.07)

func _process(delta: float) -> void:
	if not GameState.is_inside_hq or not is_visible_in_tree():
		return
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = EVERY_SEC
	var f := SectorSim.air.flight("recon", "friendly")
	if f.is_empty():
		_dark("Too wet to fly" if AirSim.grounded() else "Drone on the ground")
		return
	var from: Vector3 = f["pos"]
	var c: Vector2 = f["center"]
	var at := Vector3(c.x, SectorSim.terrain.height_at(c.x, c.y), c.y)
	_cam.global_position = from
	if from.distance_to(at) > 1.0:
		_cam.look_at(at, Vector3.UP if absf((at - from).normalized().y) < 0.98 else Vector3.RIGHT)
	_material.albedo_color = Color.WHITE
	_label.text = "%s   %s" % [SectorLayout.grid_ref(c), GameState.get_formatted_clock().get_slice("  ", 1)]
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
