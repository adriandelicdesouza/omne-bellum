extends SceneTree
## Packs what tools/sounds/build.py wrote into assets/sounds, one file for all takes of a sound:
## godot --headless --path . --script res://tools/sounds/pack.gd -- FOLDER

const LOOPS: Array[String] = ["rain", "rotor", "engine"]

func _initialize() -> void:
	var from: String = OS.get_cmdline_user_args()[0]
	var takes: Dictionary = {}
	var files := DirAccess.get_files_at(from)
	files.sort()
	for file in files:
		if file.ends_with(".wav"):
			var kind := file.get_basename()
			kind = kind.left(kind.rfind("_"))
			takes[kind] = takes.get(kind, []) + [file]
	DirAccess.make_dir_recursive_absolute("res://assets/sounds")
	var total := 0
	for kind in takes:
		var out := AudioStreamRandomizer.new() # never the same take twice in a row
		for file in takes[kind]:
			var one := AudioStreamWAV.load_from_file(from.path_join(file), {"compress/mode": 2}) # QOA: a fifth of the size
			if LOOPS.has(kind):
				one.loop_mode = AudioStreamWAV.LOOP_FORWARD
				one.loop_end = roundi(one.get_length() * one.mix_rate)
			out.add_stream(-1, one)
		var to := "res://assets/sounds/%s.res" % kind
		var err := ResourceSaver.save(out, to)
		if err != OK:
			printerr("%s: %s" % [to, error_string(err)])
		total += FileAccess.get_file_as_bytes(to).size()
	print("%d sounds, %d kB" % [takes.size(), total / 1024])
	quit()
