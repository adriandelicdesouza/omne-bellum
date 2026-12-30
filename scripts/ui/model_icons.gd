class_name ModelIcons
extends Node
## Small pictures of buildings, vehicles and goods for the windows of the country screen. Each is
## photographed once from the game's own models, one a frame, and kept.

const SIZE: int = 128
const PLAIN: Dictionary = { ## Goods without a model of their own: [shape, colour].
	"bmats": ["planks", Color(0.46, 0.35, 0.21)], "rmats": ["bars", Color(0.42, 0.46, 0.5)], "emats": ["drum", Color(0.52, 0.22, 0.12)],
	"hemats": ["drum", Color(0.6, 0.12, 0.1)], "salvage": ["heap", Color(0.38, 0.28, 0.2)], "components": ["heap", Color(0.36, 0.4, 0.44)],
	"sulfur": ["heap", Color(0.72, 0.62, 0.16)], "coal": ["heap", Color(0.09, 0.09, 0.1)], "crude_oil": ["drum", Color(0.12, 0.12, 0.13)],
	"petrol": ["drum", Color(0.35, 0.36, 0.2)], "ammo_rifle": ["rounds", Color(0.68, 0.5, 0.2)], "ammo_mg": ["rounds", Color(0.5, 0.42, 0.2)],
	"rations": ["tins", Color(0.5, 0.42, 0.26)], "bandage": ["rolls", Color(0.5, 0.48, 0.42)],
	"rocket_at": ["shells", Color(0.3, 0.33, 0.2)], "shell_tank_75": ["shells", Color(0.66, 0.5, 0.22)], "shell_arty_105": ["shells", Color(0.36, 0.38, 0.27)],
}

var _done: Dictionary = {}
var _waiting: Array[String] = []
var _port: SubViewport
var _stage: Node3D
var _camera: Camera3D
var _posing: String = ""
var _frames: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_port = SubViewport.new()
	_port.size = Vector2i(SIZE, SIZE)
	_port.own_world_3d = true
	_port.transparent_bg = true
	_port.msaa_3d = Viewport.MSAA_4X
	_port.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_port)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.8, 0.9)
	env.environment.ambient_light_energy = 0.8
	_port.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45.0, 35.0, 0.0)
	sun.light_energy = 1.8
	_port.add_child(sun)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_port.add_child(_camera)


## The picture of one thing. It is empty for the first moments, and fills in by itself.
func of(id: String) -> ImageTexture:
	if not _done.has(id):
		_done[id] = ImageTexture.create_from_image(Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8))
		_waiting.append(id)
	return _done[id]


func _process(_delta: float) -> void:
	if _posing.is_empty():
		if _waiting.is_empty():
			return
		_posing = _waiting.pop_front()
		_frames = 0
		_stage = _model(_posing)
		_port.add_child(_stage)
		_frame_it()
		_port.render_target_update_mode = SubViewport.UPDATE_ONCE
		return
	_frames += 1
	if _frames < 2:
		return
	var img: Image = _port.get_texture().get_image()
	if img != null and not img.is_empty():
		img.convert(Image.FORMAT_RGBA8)
		(_done[_posing] as ImageTexture).update(img)
	_stage.queue_free()
	_port.remove_child(_stage)
	_posing = ""


func _frame_it() -> void:
	var box := AABB()
	var first: bool = true
	for mi in _stage.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = _within(mi) * (mi as MeshInstance3D).get_aabb()
		box = b if first else box.merge(b)
		first = false
	var dir := Vector3(0.75, 0.62, 1.0).normalized()
	_camera.size = maxf(0.05, box.size.length() * 0.8)
	_camera.look_at_from_position(box.get_center() + dir * (box.size.length() + 1.0), box.get_center())
	_camera.near = 0.01
	_camera.far = box.size.length() * 3.0 + 4.0


func _within(node: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var at: Node = node
	while at != _stage and at is Node3D:
		t = (at as Node3D).transform * t
		at = at.get_parent()
	return t


func _model(id: String) -> Node3D:
	if BaseCatalog.has_def(id):
		return _posed(CountryModels.building(id))
	if ItemCatalog.has_vehicle(id):
		return _posed(CountryModels.vehicle(id))
	var root := Node3D.new()
	match id:
		"bolt_rifle", "lmg":
			var gun: MeshInstance3D = _add(root, WeaponMeshes.of("bolt_rifle" if id == "bolt_rifle" else "belt_gun", true), Vector3.ZERO)
			gun.rotation_degrees = Vector3(0.0, 127.0, 0.0)
		"rpg_launcher":
			_tube(root, Vector3.ZERO, 0.05, 1.1, Color(0.24, 0.26, 0.17), true)
			_tube(root, Vector3(0.6, 0.0, 0.0), 0.09, 0.3, Color(0.3, 0.33, 0.2), true)
		"soldier_supplies":
			_lump(root, Vector3(0.0, 0.62, 0.0), Vector3(0.2, 0.17, 0.24), Color(0.25, 0.28, 0.18))
			_block(root, Vector3(0.0, 0.24, 0.0), Vector3(0.52, 0.42, 0.3), Color(0.36, 0.35, 0.24))
			_block(root, Vector3(0.0, 0.5, 0.0), Vector3(0.6, 0.1, 0.18), Color(0.27, 0.24, 0.17))
		"soldier":
			_lump(root, Vector3(0.0, 0.0, 0.0), Vector3(0.2, 0.17, 0.24), Color(0.25, 0.28, 0.18))
		_:
			_pile(root, PLAIN.get(id, ["crate", Color(0.4, 0.35, 0.24)]))
	return root


func _posed(shape: Mesh) -> Node3D:
	var root := Node3D.new()
	root.add_child(PaintKit.stand(shape, ContinentView.SIDE_COLORS[0]))
	return root


func _pile(root: Node3D, spec: Array) -> void:
	var color: Color = spec[1]
	match String(spec[0]):
		"planks":
			for i in range(9):
				_block(root, Vector3(0.21 * (i % 3), 0.09 * (i / 3), 0.0), Vector3(0.19, 0.07, 1.0), color * (0.85 + 0.1 * (i % 4)))
		"bars":
			for i in range(6):
				_tube(root, Vector3(0.0, 0.12 * (i / 3), 0.13 * (i % 3) + 0.06 * (i / 3)), 0.055, 1.0, color * (0.85 + 0.1 * (i % 3)), true)
		"drum":
			for x in [0.0, 0.5]:
				_tube(root, Vector3(x, 0.0, x * 0.5), 0.23, 0.7, color, false)
		"heap":
			for i in range(14):
				var a: float = i * 2.4
				_lump(root, Vector3(cos(a) * 0.035 * i, 0.28 - 0.018 * i, sin(a) * 0.035 * i), Vector3(0.17, 0.12, 0.15), color * (0.75 + 0.05 * (i % 7)))
		"rounds":
			for i in range(8):
				_tube(root, Vector3(0.12 * (i % 4), 0.0, 0.13 * (i / 4)), 0.045, 0.34, color, false)
				_lump(root, Vector3(0.12 * (i % 4), 0.2, 0.13 * (i / 4)), Vector3(0.035, 0.11, 0.035), Color(0.5, 0.3, 0.18))
		"shells":
			for i in range(3):
				_tube(root, Vector3(0.3 * i, 0.0, 0.0), 0.12, 0.6, color, false)
				_lump(root, Vector3(0.3 * i, 0.32, 0.0), Vector3(0.11, 0.32, 0.11), Color(0.25, 0.27, 0.2))
		"tins":
			for i in range(5):
				_tube(root, Vector3(0.34 * (i % 3) + 0.17 * (i / 3), 0.36 * (i / 3), 0.0), 0.16, 0.32, color * (0.9 + 0.08 * (i % 3)), false)
				_tube(root, Vector3(0.34 * (i % 3) + 0.17 * (i / 3), 0.36 * (i / 3) + 0.165, 0.0), 0.15, 0.02, Color(0.6, 0.6, 0.58), false)
		"rolls":
			for i in range(3):
				_tube(root, Vector3(0.0, 0.26 * (i / 2), 0.34 * (i % 2) + 0.17 * (i / 2)), 0.16, 0.5, color, true)
		_:
			_block(root, Vector3.ZERO, Vector3(0.9, 0.55, 0.6), color)


func _add(root: Node3D, mesh: Mesh, at: Vector3, color: Variant = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	var mat := StandardMaterial3D.new()
	mat.roughness = 0.75
	if color == null:
		mat.vertex_color_use_as_albedo = true
	else:
		mat.albedo_color = Color(color, 1.0)
	mi.material_override = mat
	root.add_child(mi)
	return mi


func _block(root: Node3D, at: Vector3, s: Vector3, color: Color) -> void:
	var m := BoxMesh.new()
	m.size = s
	_add(root, m, at, color)


func _tube(root: Node3D, at: Vector3, r: float, tall: float, color: Color, lying: bool) -> void:
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = tall
	var mi: MeshInstance3D = _add(root, m, at, color)
	if lying:
		mi.rotation.z = PI / 2.0


func _lump(root: Node3D, at: Vector3, r: Vector3, color: Color) -> void:
	var m := SphereMesh.new()
	m.radius = 1.0
	m.height = 2.0
	m.radial_segments = 14
	m.rings = 8
	_add(root, m, at, color).scale = r
