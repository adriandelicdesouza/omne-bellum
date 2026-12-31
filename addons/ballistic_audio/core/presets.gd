class_name BaPresets
extends RefCounted
## Places to listen in, built of the same boxes, trees and ground as any game would hand over. Each is laid
## out about the origin with the line of fire along -z. Heights in metres.

const NAMES: Array[String] = ["open_field", "forest", "urban_street", "interior", "village", "mountain_valley", "trenches"]

static func build(name_of: String) -> BaScene:
	var s := BaScene.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name_of)
	match name_of:
		"open_field":
			s.ground_mat = "grass"
		"forest":
			s.ground_mat = "earth"
			for i in range(900):
				var p := Vector3(rng.randf_range(-150.0, 150.0), 0.0, rng.randf_range(-300.0, 80.0))
				if Vector2(p.x, p.z).length() > 4.0 and absf(p.x) > 1.5:
					s.add_tree(p, rng.randf_range(9.0, 18.0))
		"urban_street":
			s.ground_mat = "stone"
			for i in range(14):
				var z := 60.0 - i * 24.0
				for side: float in [-1.0, 1.0]:
					var tall := rng.randf_range(8.0, 16.0)
					s.add_box(Vector3(side * 13.0, tall / 2.0, z - rng.randf_range(0.0, 3.0)), Vector3(10.0, tall, 19.0), 0.0, "brick" if rng.randf() < 0.6 else "stone")
		"interior":
			s.ground_mat = "stone"
			# a room 10 by 14 m and 4 high, with a doorway in the far wall
			s.add_box(Vector3(-5.2, 2.0, -3.0), Vector3(0.4, 4.0, 14.0), 0.0, "brick")
			s.add_box(Vector3(5.2, 2.0, -3.0), Vector3(0.4, 4.0, 14.0), 0.0, "brick")
			s.add_box(Vector3(0.0, 2.0, 4.2), Vector3(10.8, 4.0, 0.4), 0.0, "brick")
			s.add_box(Vector3(-3.0, 2.0, -10.2), Vector3(4.8, 4.0, 0.4), 0.0, "brick")
			s.add_box(Vector3(3.0, 2.0, -10.2), Vector3(4.8, 4.0, 0.4), 0.0, "brick")
			s.add_box(Vector3(0.0, 4.2, -3.0), Vector3(10.8, 0.4, 14.8), 0.0, "wood")
		"village":
			s.ground_mat = "earth"
			for i in range(16):
				var p := Vector3(rng.randf_range(-70.0, 70.0), 0.0, rng.randf_range(-180.0, 40.0))
				if absf(p.x) < 9.0:
					p.x += 16.0 * signf(p.x + 0.1)
				s.add_box(p + Vector3.UP * 2.5, Vector3(rng.randf_range(6.0, 11.0), 5.0, rng.randf_range(5.0, 9.0)), rng.randf_range(-0.4, 0.4), "brick" if rng.randf() < 0.5 else "wood")
			for i in range(60):
				s.add_tree(Vector3(rng.randf_range(-90.0, 90.0), 0.0, rng.randf_range(-200.0, 60.0)), rng.randf_range(5.0, 9.0))
		"mountain_valley":
			s.ground_mat = "earth"
			# a valley floor 240 m wide between slopes of stone, open along the line of fire
			s.height_of = func(x: float, z: float) -> float: return maxf(0.0, absf(x) - 120.0) * 0.7 + maxf(0.0, -z - 900.0) * 0.6
		"trenches":
			s.ground_mat = "earth"
			# two cuts 1.8 m deep across the line of fire, at the listener and 120 m on, with a parapet each
			s.height_of = func(x: float, z: float) -> float:
				if absf(z) < 1.2 or absf(z + 120.0) < 1.2:
					return -1.8
				if (z < -1.2 and z > -2.6) or (z > -118.8 and z < -117.4):
					return 0.35
				return 0.0
	return s
