extends SceneTree
## Packs what tools/weapons/build.py wrote into assets/weapons, with coarser versions for a distance:
## godot --headless --path . --script res://tools/weapons/pack.gd -- FOLDER

func _initialize() -> void:
	var from: String = OS.get_cmdline_user_args()[0]
	for file in DirAccess.get_files_at(from):
		if not file.ends_with(".bin"):
			continue
		var f := FileAccess.open(from.path_join(file), FileAccess.READ)
		var out := WeaponModel.new()
		var all: Array = [PackedFloat32Array(), PackedInt32Array()]
		for i in range(f.get_32()):
			var part := f.get_buffer(f.get_32()).get_string_from_utf8()
			var points := f.get_32()
			var corners := f.get_32()
			var data := f.get_buffer(points * 14 * 4).to_float32_array()
			var index := f.get_buffer(corners * 4).to_int32_array()
			out.parts[part] = _mesh(data, index)
			var first: int = all[0].size() / 14
			all[0].append_array(data)
			for k in index:
				all[1].append(first + k)
		out.whole = _mesh(all[0], all[1])
		var to := "res://assets/weapons/%s.res" % file.get_basename()
		var err := ResourceSaver.save(out, to, ResourceSaver.FLAG_COMPRESS)
		print("%s %s: %d triangles, %d kB, %s" % [to, error_string(err), all[1].size() / 3, FileAccess.get_file_as_bytes(to).size() / 1024, out.whole.get_aabb()])
	quit()

func _mesh(data: PackedFloat32Array, index: PackedInt32Array) -> ArrayMesh:
	var n := data.size() / 14
	var at := PackedVector3Array()
	var facing := PackedVector3Array()
	var paint := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	for a in [at, facing, paint, uv, uv2]:
		a.resize(n)
	for i in range(n):
		var k := i * 14
		at[i] = Vector3(data[k], data[k + 1], data[k + 2])
		facing[i] = Vector3(data[k + 3], data[k + 4], data[k + 5]).normalized()
		paint[i] = Color(data[k + 6], data[k + 7], data[k + 8], data[k + 9])
		uv[i] = Vector2(data[k + 10], data[k + 11])
		uv2[i] = Vector2(data[k + 12], data[k + 13])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = at
	arrays[Mesh.ARRAY_NORMAL] = facing
	arrays[Mesh.ARRAY_COLOR] = paint
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = index
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
	im.generate_lods(25.0, 60.0, [])
	return im.get_mesh()
