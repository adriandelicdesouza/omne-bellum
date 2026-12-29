extends RefCounted
## Downloaded models after baking, and the bodies, weapons and machines built from them (D15). Views
## only read the records, so these tests check that every era can be drawn and that hands meet weapons.

const ERAS: Array[String] = ["ww2_western_front", "cold_war_proxy", "afghanistan_modern", "ukraine_modern"]
const MODELS: Dictionary = {"soldier": 1.8, "truck_bonneted": 6.2, "truck_cab_over": 5.6, "pickup": 5.4, "patrol_car": 4.9, "helicopter": 15.4, "quadcopter": 0.78, "light_plane": 9.3, "bolt_rifle": 1.1, "assault_rifle": 0.9, "curved_rifle": 0.88}

var _sim: Node
var _era: Node

func run(t: SceneTree) -> void:
	_sim = t.root.get_node("SectorSim")
	_era = t.root.get_node("EraLoader")
	_sim.theatre = null
	SectorLayout.use(SectorLayout.NORMANDY)
	_test_baked(t)
	_test_weapons(t)
	_test_bodies(t)
	_test_machines(t)
	_era.use(ERAS[0])
	_sim.reset_vertical_slice_state()

func _test_baked(t: SceneTree) -> void:
	for name in MODELS:
		var model := BakedModel.of(name)
		var kit := MeshKit.new()
		for part in model.parts:
			kit.push_at(model.pivot(part))
			model.add_to(kit, part)
			kit.pop()
		kit._bones.clear()
		kit._weights.clear()
		var box := kit.commit().get_aabb()
		var longest := box.size.y if name == "soldier" else box.size.z
		t.check(absf(longest - float(MODELS[name])) < 0.12 * float(MODELS[name]), "D15: %s is life size (%.2f m)" % [name, longest])
	var credits := FileAccess.get_file_as_string("res://THIRD-PARTY-NOTICES.md")
	for file in DirAccess.get_files_at("res://assets/source"):
		if file.ends_with(".glb"):
			t.check(credits.contains("`%s`" % file), "The download %s is credited" % file)

func _test_weapons(t: SceneTree) -> void:
	for model in WeaponMeshes.SIGHT_M:
		for friendly in [true, false]:
			var box := WeaponMeshes.of(model, friendly).get_aabb()
			t.check(box.size.z > 0.8 and box.size.z < 1.35 and box.size.x < 0.30, "D15: %s has the size of a weapon" % model)
			t.check(box.end.y > float(WeaponMeshes.SIGHT_M[model]) and box.end.y < float(WeaponMeshes.SIGHT_M[model]) + 0.02, "D15: the sights of %s are at the player's eye" % model)
		t.check(WeaponMeshes.SUPPORT.has(model), "D15: %s has a place for the left hand" % model)
		t.check(SoldierView.view_arms(model, {}).get_aabb().size.length() > 0.4, "D15: arms are drawn for %s" % model)

func _test_bodies(t: SceneTree) -> void:
	for era in ERAS:
		_era.use(era)
		_sim.reset_vertical_slice_state()
		for side in ["friendly", "enemy"]:
			var id := ""
			for ent in _sim.entities.values():
				if ent.get("kind") == "infantry" and ent["faction"] == side:
					id = ent["id"]
					break
			var ent: Dictionary = _sim.entities[id]
			var before := ent.duplicate(true)
			var body := SoldierView.new()
			t.root.add_child(body)
			body.setup(id)
			for pose in [[0, "ok", 0.0], [1, "ok", 0.0], [2, "ok", 0.0], [0, "ok", 3.0], [0, "dead", 0.0]]:
				ent["stance"] = pose[0]
				ent["status"] = pose[1]
				for i in range(40):
					ent["pos"] += Vector3(0, 0, -float(pose[2]) * 0.05)
					body.update_pose(0.05, true)
				_check_pose(t, body, "%s %s %s" % [era, side, pose])
			_sim.entities[id] = before
			body.free()

func _check_pose(t: SceneTree, body: SoldierView, what: String) -> void:
	var lowest := INF
	var whole := true
	for b in range(body._at.size()):
		var p := body._parents[b]
		whole = whole and body._at[b].is_finite()
		if p >= 0: # no limb may stretch
			whole = whole and absf(body._at[b].distance_to(body._at[p]) - body._rest[b].distance_to(body._rest[p])) < 0.02
		lowest = minf(lowest, body._at[b].y)
	t.check(whole, "D15: limbs keep their length: " + what)
	t.check(lowest > 0.0 and lowest < 0.16, "D15: the body touches the ground (%.2f m): %s" % [lowest, what])

func _test_machines(t: SceneTree) -> void:
	for era in ERAS:
		_era.use(era)
		_sim.reset_vertical_slice_state()
		for id in ["logi_truck_1", "gun_105mm_1"]:
			var view := VehicleView.new()
			view.entity_id = id
			t.root.add_child(view)
			if id == "logi_truck_1":
				t.check(view._wheels.size() == (4 if _era.truck_model() == "pickup" else 6), "D15: the lorry has its wheels in " + era)
				_sim.entities[id]["controller"] = "PLAYER"
				view._process(0.016)
				t.check(view._inside.visible and not view._outside.visible, "The driver looks out of an open cab in " + era)
				_sim.entities[id]["controller"] = "AI"
				view._process(0.016)
				t.check(view._outside.visible and not view._inside.visible, "Everyone else sees the whole lorry in " + era)
			else:
				t.check(view.muzzle().origin.distance_to(view.global_position) > 2.0, "D15: the howitzer has a barrel in " + era)
			view.free()
	for tracked in [true, false]:
		var hull := MachineMeshes.hull(tracked, MeshKit.OLIVE).get_aabb()
		t.check(absf(hull.position.y) < 0.06 and hull.end.y > MachineMeshes.turret_height(tracked) - 0.06, "D15: the turret sits on the hull (tracked: %s)" % tracked)
	t.check(MachineMeshes.quad_rotors().size() == 4, "D15: the small drone has four rotors")
