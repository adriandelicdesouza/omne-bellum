extends SceneTree
## Turns the downloaded models in assets/source/ into assets/models/*.res (D15): metres, -Z forward,
## muted paint, named paint slots, flat vertex data for the shared material. Sources and licences are
## in THIRD-PARTY-NOTICES.md. Run after changing a source or an entry below:
## godot --headless --path . --script res://tools/bake_models.gd [-- name ...]

const SRC := "res://assets/source/%s.glb"
const OUT := "res://assets/models/%s.res"
const BONES := {
	"Hips": "Hips", "Spine": "Spine", "Spine1": "Spine", "Spine2": "Chest", "Neck": "Neck", "Head": "Head",
	"LeftShoulder": "LeftShoulder", "LeftArm": "LeftArm", "LeftForeArm": "LeftForeArm", "LeftHand": "LeftHand",
	"RightShoulder": "RightShoulder", "RightArm": "RightArm", "RightForeArm": "RightForeArm", "RightHand": "RightHand",
	"LeftUpLeg": "LeftUpLeg", "LeftLeg": "LeftLeg", "LeftFoot": "LeftFoot", "LeftToeBase": "LeftFoot",
	"RightUpLeg": "RightUpLeg", "RightLeg": "RightLeg", "RightFoot": "RightFoot", "RightToeBase": "RightFoot"
}
const PARENTS := {
	"Hips": "", "Spine": "Hips", "Chest": "Spine", "Neck": "Chest", "Head": "Neck",
	"LeftShoulder": "Chest", "LeftArm": "LeftShoulder", "LeftForeArm": "LeftArm", "LeftHand": "LeftForeArm",
	"RightShoulder": "Chest", "RightArm": "RightShoulder", "RightForeArm": "RightArm", "RightHand": "RightForeArm",
	"LeftUpLeg": "Hips", "LeftLeg": "LeftUpLeg", "LeftFoot": "LeftLeg", "RightUpLeg": "Hips", "RightLeg": "RightUpLeg", "RightFoot": "RightLeg"
}
## yaw in degrees and scale come first, then `move`. `slot` maps source materials to paint slots.
## `drop` leaves out meshes, `drop_mat` materials. `wheels` are cut loose around their hubs, in game
## space; `cut` does the same for whatever lies inside a box. `turning` makes source meshes into
## parts of their own that turn about their middle. `brightest` caps how light unslotted paint may be;
## `collar` gives the lower part of one slot a slot of its own.
const MODELS := {
	"soldier": {"yaw": 180.0, "scale": 0.861, "move": Vector3(0, 0, 0), "body": true, "slot": {
		"Jacket": "cloth", "Shirt": "shirt", "Pants": "legs", "Belt": "belt", "shoe_shade1": "boot", "shoe_shade2": "boot", "laces": "boot",
		"skin": "skin", "balaclava": "mask", "Hair": "hair", "Vest": "vest", "Vest2": "vest"}, "collar": {"slot": "mask", "below": 1.50}, "brightest": 0.10},
	"truck_bonneted": {"yaw": -90.0, "scale": 0.85, "move": Vector3(0.085, 0.0, -0.24), "drop_mat": ["BackCovering"],
		"slot": {"Body": "paint", "Body2": "paint"}, "turning": {"front_left_wheel": "wheel_0", "front_right_wheel": "wheel_1", "middle_left_wheel": "wheel_2", "middle_right_wheel": "wheel_3", "back_left_wheel": "wheel_4", "back_right_wheel": "wheel_5"}},
	"truck_cab_over": {"yaw": 180.0, "scale": 1.0, "move": Vector3(0, 0, 0), "slot": {"Truck": "paint", "TruckDark": "paint", "TruckDark_001": "paint", "TruckTop": "paint"},
		"drop": ["Cube_Cube_001", "Cube_013_Cube", "Cube_014_Cube_003", "Circle_004_Circle_007", "Cube_030_Cube_036", "Cube_031_Cube_037", "Cylinder_001", "Cylinder_002_Cylinder_003", "Cylinder_003_Cylinder_004"],
		"wheels": [Vector3(-0.824, 0.44, -1.686), Vector3(0.824, 0.44, -1.686), Vector3(-0.824, 0.44, 0.986), Vector3(0.824, 0.44, 0.986), Vector3(-0.824, 0.44, 2.03), Vector3(0.824, 0.44, 2.03)], "wheel_radius": 0.43},
	"pickup": {"yaw": 0.0, "scale": 0.0165, "move": Vector3(0.09, -0.2257, 3.05), "slot": {"M_0042_Sienna": "paint", "M_0129_WhiteSmoke": "trim", "FrontColor": "lamp", "M_0135_DarkGray": "cover", "M_0136_Charcoal": "glass"}, "brightest": 0.16,
		"turning": {"Mesh2 Model": "wheel_0", "Mesh3 Model": "wheel_1", "Mesh4 Model": "wheel_2", "Mesh5 Model": "wheel_3"}},
	"patrol_car": {"yaw": -90.0, "scale": 1.05, "move": Vector3(0.0, 0.0, 0.12), "slot": {"Material": "paint"}},
	"helicopter": {"yaw": 180.0, "scale": 0.34, "move": Vector3(0, 1.96, 0), "slot": {"DarkGreen": "paint", "DarkYellow_Aircraft": "paint", "Orange_Airplane": "paint", "Windows_Aircraft": "glass"},
		"cut": {"rotor": AABB(Vector3(-9, 3.74, -9), Vector3(18, 0.13, 18))}},
	"quadcopter": {"yaw": 0.0, "scale": 1.0, "move": Vector3(0, 0, 0), "turning": {"Rotor_FL": "rotor_0", "Rotor_FR": "rotor_1", "Rotor_BL": "rotor_2", "Rotor_BR": "rotor_3"}},
	"light_plane": {"yaw": 0.0, "scale": 1.0, "move": Vector3(0, 1.24, 0), "slot": {"White": "paint", "Red": "paint"}, "turning": {"Propeller_Cone": "propeller"}},
	"bolt_rifle": {"yaw": 90.0, "scale": 0.0939, "move": Vector3(0, -0.029, 0.07), "slot": {"Primary": "wood"}, "brightest": 0.055, "drop": ["Clip", "Bullet1", "Bullet2", "Bullet3", "Bullet4", "Bullet5"]},
	"assault_rifle": {"yaw": 90.0, "scale": 0.120, "move": Vector3(0, -0.046, -0.06), "brightest": 0.034},
	"curved_rifle": {"yaw": -90.0, "scale": 0.130, "move": Vector3(0, -0.072, 0), "brightest": 0.050, "slot": {"Wood": "wood"}}
}

var _spec: Dictionary
var _model: BakedModel
var _to_game: Transform3D
var _first_light: Dictionary = {}

func _initialize() -> void:
	_bake_all.call_deferred()

func _bake_all() -> void:
	var wanted := OS.get_cmdline_user_args()
	for name in MODELS:
		if wanted.is_empty() or wanted.has(name):
			_bake(name)
	quit()

func _bake(name: String) -> void:
	_spec = MODELS[name]
	_model = BakedModel.new()
	_model.slots = ["fixed"]
	_first_light.clear()
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(SRC % name), state) != OK:
		push_error("Can't read " + name)
		return
	var scene := doc.generate_scene(state)
	root.add_child(scene)
	_to_game = Transform3D(Basis(Vector3.UP, deg_to_rad(_spec["yaw"])).scaled(Vector3.ONE * float(_spec["scale"])), _spec["move"])
	if _spec.get("body", false):
		_make_skeleton(scene.find_children("*", "Skeleton3D", true, false)[0])
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		if not (_spec.get("drop", []) as Array).has(String(mi.name)):
			_take(mi)
	scene.queue_free()
	for part in _model.parts:
		_pack(part)
		_centre(part)
	var whole := AABB()
	for part in _model.parts:
		for v in _model.parts[part]["verts"]:
			var at: Vector3 = v + _model.parts[part]["pivot"]
			whole = whole.expand(at) if whole.size != Vector3.ZERO or whole.position != Vector3.ZERO else AABB(at, Vector3.ZERO)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/models"))
	ResourceSaver.save(_model, OUT % name, ResourceSaver.FLAG_COMPRESS)
	print("%s: %s, from %s to %s" % [name, ", ".join(_model.parts.keys().map(func(p: String) -> String: return "%s %d" % [p, _model.parts[p]["verts"].size() / 3])), whole.position, whole.end])

func _make_skeleton(sk: Skeleton3D) -> void:
	for bone in PARENTS:
		_model.bones.append(bone)
		_model.parents.append(_model.bones.find(PARENTS[bone]) if PARENTS[bone] != "" else -1)
		_model.joints.append(_to_game * sk.get_bone_global_rest(sk.find_bone("mixamorig_" + bone.replace("Chest", "Spine2"))).origin)

## Fingers are closed round a grip here, so the game only has to move whole hands.
func _joint_places(sk: Skeleton3D) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for b in range(sk.get_bone_count()):
		var t := sk.get_bone_rest(b)
		var name := sk.get_bone_name(b)
		if _spec.get("body", false) and name.contains("Hand") and name.right(1).is_valid_int():
			t.basis = t.basis * Basis(Vector3.RIGHT, deg_to_rad(22.0 if name.contains("Thumb") else 58.0))
		out.append((out[sk.get_bone_parent(b)] if sk.get_bone_parent(b) >= 0 else Transform3D.IDENTITY) * t)
	return out

func _take(mi: MeshInstance3D) -> void:
	var sk := mi.get_node_or_null(mi.skeleton) as Skeleton3D
	var moves: Array[Transform3D] = []
	var bone_of: PackedInt32Array = []
	if mi.skin != null and sk != null:
		var places := _joint_places(sk)
		for b in range(mi.skin.get_bind_count()):
			var bone := sk.find_bone(mi.skin.get_bind_name(b)) if mi.skin.get_bind_name(b) != "" else mi.skin.get_bind_bone(b)
			moves.append(_to_game * _up_to(sk) * places[bone] * mi.skin.get_bind_pose(b))
			var short := sk.get_bone_name(bone).trim_prefix("mixamorig_")
			if short.contains("Hand"):
				short = short.left(short.find("Hand") + 4)
			bone_of.append(_model.bones.find(BONES.get(short, "Hips")))
	var still := _to_game * _up_to(mi)
	var part: String = _spec.get("turning", {}).get(String(mi.name).replace("_", " ") if String(mi.name).begins_with("Mesh") else String(mi.name), "body")
	for s in range(mi.mesh.get_surface_count()):
		var mat := mi.mesh.surface_get_material(s) as BaseMaterial3D
		var mat_name := mat.resource_name.replace(".", "_") if mat != null else ""
		if (_spec.get("drop_mat", []) as Array).has(mat_name):
			continue
		var a := mi.mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var index: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(verts.size()))
		var per := 0
		if not moves.is_empty():
			per = (a[Mesh.ARRAY_BONES] as PackedInt32Array).size() / verts.size()
		var picture: Image = null
		if mat != null and mat.albedo_texture != null:
			picture = mat.albedo_texture.get_image()
			picture.decompress()
		for t in range(0, index.size(), 3):
			var p: Array[Vector3] = []
			var n: Array[Vector3] = []
			var bones: PackedInt32Array = []
			var weights: PackedFloat32Array = []
			var uv := Vector2.ZERO
			for k in range(3):
				var i := index[t + k]
				if a[Mesh.ARRAY_TEX_UV] != null:
					uv += (a[Mesh.ARRAY_TEX_UV] as PackedVector2Array)[i] / 3.0
				if moves.is_empty():
					p.append(still * verts[i])
					n.append((still.basis * normals[i]).normalized())
					continue
				var at := Vector3.ZERO
				var facing := Vector3.ZERO
				var share := {}
				for j in range(per):
					var w: float = a[Mesh.ARRAY_WEIGHTS][i * per + j]
					var b: int = a[Mesh.ARRAY_BONES][i * per + j]
					at += moves[b] * verts[i] * w
					facing += moves[b].basis * normals[i] * w
					share[bone_of[b]] = float(share.get(bone_of[b], 0.0)) + w
				p.append(at)
				n.append(facing.normalized())
				if _spec.get("body", false):
					var ranked := share.keys()
					ranked.sort_custom(func(x: int, y: int) -> bool: return share[x] > share[y])
					var sum := 0.0
					for j in range(mini(4, ranked.size())):
						sum += share[ranked[j]]
					for j in range(4):
						bones.append(ranked[j] if j < ranked.size() else 0)
						weights.append(share[ranked[j]] / sum if j < ranked.size() else 0.0)
			_put(_part_at(part, p), p, n, _paint(mat, picture, uv), mat_name, bones, weights)

func _up_to(node: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var at := node
	while at is Node3D:
		t = (at as Node3D).transform * t
		at = at.get_parent()
	return t

func _paint(mat: BaseMaterial3D, picture: Image, uv: Vector2) -> Color:
	var c := mat.albedo_color if mat != null else Color.GRAY
	if picture != null:
		c *= picture.get_pixel(int(fposmod(uv.x, 1.0) * (picture.get_width() - 1)), int(fposmod(uv.y, 1.0) * (picture.get_height() - 1)))
	c = c.srgb_to_linear()
	var grey := c.get_luminance()
	return c.lerp(Color(grey, grey, grey), 0.18) # the game's palette is muted (D15)

func _part_at(part: String, p: Array[Vector3]) -> String:
	var middle := (p[0] + p[1] + p[2]) / 3.0
	for piece in _spec.get("cut", {}):
		var room: AABB = _spec["cut"][piece]
		if room.has_point(p[0]) and room.has_point(p[1]) and room.has_point(p[2]):
			return piece
	var wheels: Array = _spec.get("wheels", [])
	for i in range(wheels.size()):
		var hub: Vector3 = wheels[i]
		if absf(middle.x - hub.x) < 0.34 and Vector2(middle.y - hub.y, middle.z - hub.z).length() < float(_spec["wheel_radius"]) and (Vector2(p[0].y - hub.y, p[0].z - hub.z).length() < float(_spec["wheel_radius"]) * 1.08):
			return "wheel_%d" % i
	return part

func _put(part: String, p: Array[Vector3], n: Array[Vector3], c: Color, mat_name: String, bones: PackedInt32Array, weights: PackedFloat32Array) -> void:
	if not _model.parts.has(part):
		_model.parts[part] = {"verts": [], "normals": [], "colors": [], "slots": [], "pivot": Vector3.ZERO} # packed in _pack()
		if not bones.is_empty():
			_model.parts[part]["bones"] = []
			_model.parts[part]["weights"] = []
	var d: Dictionary = _model.parts[part]
	var slot := 0
	var table: Dictionary = _spec.get("slot", {})
	var collar: Dictionary = _spec.get("collar", {})
	if table.has(mat_name):
		if not collar.is_empty() and table[mat_name] == collar["slot"] and (p[0].y + p[1].y + p[2].y) / 3.0 < float(collar["below"]):
			table = {mat_name: "collar"}
		slot = _model.slots.find(table[mat_name])
		if slot < 0:
			slot = _model.slots.size()
			_model.slots.append(table[mat_name])
		if not _first_light.has(slot):
			_first_light[slot] = maxf(c.get_luminance(), 0.001)
		var shade := clampf(sqrt(c.get_luminance() / float(_first_light[slot])), 0.12, 1.25) # against the slot's first paint
		c = Color(shade, shade, shade)
	else:
		var cap: float = _spec.get("brightest", 1.0)
		if c.get_luminance() > cap: # gunmetal and polymer; what was brighter keeps a little of its lead
			c *= cap * pow(c.get_luminance() / cap, 0.15) / c.get_luminance()
		c.a = 0.72
	d["verts"].append_array(p)
	d["normals"].append_array(n)
	d["colors"].append_array([c, c, c])
	d["slots"].append_array([slot, slot, slot])
	if not bones.is_empty():
		d["bones"].append_array(Array(bones))
		d["weights"].append_array(Array(weights))

## Plain arrays while building, because a packed array taken out of a dictionary is a copy.
func _pack(part: String) -> void:
	var d: Dictionary = _model.parts[part]
	d["verts"] = PackedVector3Array(d["verts"])
	d["normals"] = PackedVector3Array(d["normals"])
	d["colors"] = PackedColorArray(d["colors"])
	d["slots"] = PackedByteArray(d["slots"])
	if d.has("bones"):
		d["bones"] = PackedInt32Array(d["bones"])
		d["weights"] = PackedFloat32Array(d["weights"])

func _centre(part: String) -> void:
	if part == "body":
		return
	var d: Dictionary = _model.parts[part]
	var box := AABB(d["verts"][0], Vector3.ZERO)
	for v in d["verts"]:
		box = box.expand(v)
	d["pivot"] = box.get_center()
	var moved := PackedVector3Array()
	for v in d["verts"]:
		moved.append(v - box.get_center())
	d["verts"] = moved
