class_name FightFx
extends BattleFx
## What a firefight throws up: muzzle flashes, tracers that ride on the real bullets, dust and splinters
## where they land, grenades and smoke. Emitters are kept and used again, since hundreds of rounds a
## minute would otherwise make hundreds of them.

const HOLES: int = 240
const TRACERS: int = 48
const TRACER_EVERY: int = 4 ## assumption: a machine gunner's belt holds one tracer in four or five

var fight: Firefight
var views: Dictionary = {} ## man id -> FighterView
var _pools: Dictionary = {} ## kind -> [emitters], used in turn
var _turn: Dictionary = {}
var _holes: MultiMesh
var _hole: int = 0
var _streaks: MultiMesh
var _lamps: Array[OmniLight3D] = []
var _lamp: int = 0
var _thrown: Dictionary = {} ## index -> MeshInstance3D

func _ready() -> void:
	_smoke_material = _puff_material(Color(1, 1, 1, 1), true)
	_dirt_material = _puff_material(Color(1, 1, 1, 1), true)
	_flash_material = _puff_material(Color(3.6, 2.4, 1.1, 1.0), false)
	for m in [_smoke_material, _dirt_material, _flash_material]:
		m.billboard_keep_scale = true # or every puff would be a metre wide, whatever size it is given
	_pool("flash", 14, _flash_material, 3, 0.055, Color(1, 1, 1, 1), Color(1, 0.7, 0.3, 0.7), Vector2(1.0, 6.0), 14.0, Vector2(0.10, 0.30), 1.3, 0.0, 0.0, 0.01)
	_pool("haze", 14, _smoke_material, 4, 0.9, Color(0.62, 0.61, 0.58, 0.16), Color(0.65, 0.64, 0.62, 0.06), Vector2(0.8, 3.0), 16.0, Vector2(0.25, 0.7), 4.0, -0.25, 2.4, 0.03)
	_pool("earth", 22, _dirt_material, 11, 0.7, Color(0.15, 0.115, 0.080, 0.95), Color(0.22, 0.18, 0.13, 0.45), Vector2(1.2, 5.6), 20.0, Vector2(0.08, 0.34), 2.0, 8.0, 1.0, 0.04)
	_pool("dust", 22, _smoke_material, 7, 0.9, Color(0.50, 0.46, 0.39, 0.75), Color(0.56, 0.53, 0.47, 0.22), Vector2(0.5, 2.8), 38.0, Vector2(0.10, 0.45), 2.8, 0.8, 2.6, 0.04)
	_pool("chips", 14, _dirt_material, 7, 0.5, Color(0.27, 0.20, 0.13, 1.0), Color(0.30, 0.23, 0.15, 0.6), Vector2(1.5, 5.0), 40.0, Vector2(0.03, 0.10), 1.1, 9.0, 0.5, 0.02)
	_pool("leaf", 8, _dirt_material, 6, 0.9, Color(0.16, 0.20, 0.07, 0.9), Color(0.20, 0.22, 0.09, 0.5), Vector2(0.4, 1.6), 70.0, Vector2(0.03, 0.09), 1.1, 3.0, 1.0, 0.15)
	_pool("cloth", 8, _dirt_material, 5, 0.35, Color(0.17, 0.10, 0.08, 0.7), Color(0.18, 0.13, 0.10, 0.25), Vector2(0.4, 1.5), 50.0, Vector2(0.06, 0.18), 1.8, 3.0, 1.0, 0.04)
	# Fine red fog that hangs for a moment, drops that fall, and what runs out of a bad wound
	_pool("mist", 12, _smoke_material, 5, 0.34, Color(0.085, 0.006, 0.005, 0.50), Color(0.075, 0.007, 0.006, 0.10), Vector2(0.5, 2.6), 20.0, Vector2(0.14, 0.38), 2.4, 1.2, 5.0, 0.04)
	_pool("drops", 16, _dirt_material, 16, 0.75, Color(0.085, 0.005, 0.004, 1.0), Color(0.075, 0.005, 0.004, 0.9), Vector2(0.8, 4.0), 24.0, Vector2(0.010, 0.040), 1.0, 9.8, 0.6, 0.04)
	_pool("trickle", 8, _dirt_material, 7, 0.55, Color(0.085, 0.005, 0.004, 1.0), Color(0.075, 0.005, 0.004, 0.9), Vector2(0.5, 1.7), 14.0, Vector2(0.012, 0.035), 1.0, 9.8, 0.3, 0.015)
	_holes = _many(_hole_mesh(), HOLES)
	var streak := BoxMesh.new()
	streak.size = Vector3(0.028, 0.028, 1.0)
	_tracer_material = StandardMaterial3D.new()
	_tracer_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tracer_material.albedo_color = Color(3.4, 1.7, 0.6)
	streak.material = _tracer_material
	_streaks = _many(streak, TRACERS)
	for i in range(4):
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.74, 0.44)
		l.omni_range = 8.0
		l.light_energy = 0.0
		add_child(l)
		_lamps.append(l)

func watch(p_fight: Firefight) -> void:
	fight = p_fight
	fight.shot.connect(_on_fired)
	fight.struck.connect(_on_struck)
	fight.burst.connect(_on_burst)

func _many(mesh: Mesh, count: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	for i in range(count):
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -900, 0)))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-400, -100, -400), Vector3(800, 300, 800))
	add_child(node)
	return mm

func _hole_mesh() -> QuadMesh:
	var img := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	for x in range(32):
		for y in range(32):
			var r := Vector2(x - 15.5, y - 15.5).length() / 16.0
			var ragged := sin(atan2(y - 15.5, x - 15.5) * 7.0) * 0.08
			var dark := 1.0 - smoothstep(0.18, 0.34, r)
			img.set_pixel(x, y, Color(lerpf(0.42, 0.03, dark), lerpf(0.39, 0.03, dark), lerpf(0.33, 0.03, dark), (1.0 - smoothstep(0.55 + ragged, 0.92 + ragged, r)) * lerpf(0.55, 1.0, dark)))
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 1.0
	var q := QuadMesh.new()
	q.size = Vector2(0.11, 0.11)
	q.material = m
	return q

func _pool(kind: String, count: int, material: Material, amount: int, life: float, color_a: Color, color_b: Color, velocity: Vector2, spread: float, size: Vector2, grow: float, gravity: float, damping: float, box: float) -> void:
	var first := _burst(Vector3(0, -900, 0), material, amount, life, color_a, color_b, velocity, spread, size, grow, gravity, damping, box)
	var made: Array[GPUParticles3D] = []
	for i in range(count):
		var p := GPUParticles3D.new()
		p.amount = amount
		p.lifetime = life
		p.one_shot = true
		p.explosiveness = 0.95
		p.visibility_aabb = AABB(Vector3(-6, -6, -6), Vector3(12, 12, 12))
		p.process_material = first.process_material
		p.draw_pass_1 = first.draw_pass_1
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.emitting = false
		add_child(p)
		made.append(p)
	_pools[kind] = made
	_turn[kind] = 0

## Sets one emitter off with its spray along `toward`.
func puff(kind: String, at: Vector3, toward: Vector3 = Vector3.UP) -> void:
	var p: GPUParticles3D = _pools[kind][_turn[kind]]
	_turn[kind] = (int(_turn[kind]) + 1) % (_pools[kind] as Array).size()
	var y := toward.normalized()
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	p.global_transform = Transform3D(Basis(x, y, x.cross(y)), at)
	p.restart()

func light_up(at: Vector3, energy: float) -> void:
	var l := _lamps[_lamp]
	_lamp = (_lamp + 1) % _lamps.size()
	l.global_position = at
	l.light_energy = energy

func _on_fired(who: Rifleman, from: Vector3, dir: Vector3) -> void:
	if who.player: # his own weapon makes its own flash
		return
	var view: FighterView = views.get(who.id)
	var at := view.muzzle() if view != null else from + dir * 0.8
	var far := _camera_distance(at)
	if view != null:
		view.kick()
	if far < 320.0:
		puff("flash", at, dir)
	if far < 90.0:
		puff("haze", at, dir)
	if far < 40.0:
		light_up(at, 1.6)

func _on_struck(at: Vector3, normal: Vector3, material: String) -> void:
	var far := _camera_distance(at)
	if far > 260.0:
		return
	match material:
		"earth": puff("earth", at, normal)
		"stone":
			puff("dust", at, normal)
			_mark_hole(at, normal)
		"wood":
			puff("chips", at, normal)
			_mark_hole(at, normal)
		"leaf": puff("leaf", at, normal)
		"body": puff("cloth", at, normal)

func _mark_hole(at: Vector3, normal: Vector3) -> void:
	if normal.length() < 0.5:
		return
	var up := Vector3.UP if absf(normal.y) < 0.95 else Vector3.RIGHT
	var turn := Basis.looking_at(-normal, up) * Basis(Vector3.BACK, randf() * TAU)
	_holes.set_instance_transform(_hole, Transform3D(turn.scaled(Vector3.ONE * randf_range(0.7, 1.2)), at + normal * 0.006))
	_hole = (_hole + 1) % HOLES

func _on_burst(at: Vector3, kind: String) -> void:
	if kind == "smoke":
		var spec := SmallArms.grenade("smoke")
		var p := _burst(at + Vector3(0, 0.5, 0), _smoke_material, 80, 8.0, Color(0.74, 0.75, 0.75, 0.70), Color(0.71, 0.72, 0.73, 0.50), Vector2(0.5, 1.9), 85.0, Vector2(2.6, 5.6), 3.0, -0.10, 0.5, 1.6, Vector3.UP, false)
		_lean(p, 8.0)
		get_tree().create_timer(float(spec["lasts"]) - 8.0).timeout.connect(func() -> void:
			if is_instance_valid(p):
				p.emitting = false)
		return
	var far := _camera_distance(at)
	_flash_light(at + Vector3(0, 0.6, 0), 9.0, 22.0, 0.12)
	_burst(at + Vector3(0, 0.3, 0), _flash_material, 6, 0.10, Color(1, 1, 1, 1), Color(1, 0.5, 0.15, 0.9), Vector2(2, 8), 80.0, Vector2(0.5, 1.5), 1.6, 0.0, 0.0, 0.2)
	_burst(at, _dirt_material, 42, 1.3, Color(0.10, 0.080, 0.058, 1.0), Color(0.17, 0.14, 0.105, 0.6), Vector2(4.0, 14.0), 38.0, Vector2(0.25, 1.1), 2.2, 11.0, 1.5, 0.3)
	_lean(_burst(at + Vector3(0, 0.4, 0), _smoke_material, 20, 3.4, Color(0.24, 0.22, 0.195, 0.8), Color(0.40, 0.385, 0.36, 0.28), Vector2(1.0, 5.5), 75.0, Vector2(1.2, 3.2), 3.2, -0.2, 3.0, 0.5), 3.4)
	ground_shake.emit(clampf(1.0 - far / 32.0, 0.0, 1.0))

## Smoke goes off with the wind, by as much as the cloud does that blocks the view (FightGround.step).
func _lean(p: GPUParticles3D, life: float) -> void:
	var blown: Vector3 = fight.ground.air.wind * FightAir.NEAR_GROUND
	p.process_material.gravity += blown * FightGround.DRIFT_SEC * 6.0 / (life * life) # the mean over its life is the cloud's own drift

func _process(delta: float) -> void:
	for l in _lamps:
		l.light_energy = maxf(0.0, l.light_energy - delta * 40.0)
	if fight == null:
		return
	var n := 0
	for b in fight.bullets:
		if n >= TRACERS:
			break
		var gun: bool = SmallArms.arm(b["arm"])["kind"] == "machine_gun"
		if not gun or int(b["n"]) % TRACER_EVERY != 0 or float(b["gone"]) < 12.0:
			continue
		var v: Vector3 = b["vel"]
		var long := clampf(v.length() * 0.012, 2.0, 9.0)
		var turn := Basis.looking_at(v, Vector3.UP if absf(v.normalized().y) < 0.98 else Vector3.RIGHT)
		var wide := clampf(_camera_distance(b["pos"]) / 60.0, 0.6, 3.0)
		_streaks.set_instance_transform(n, Transform3D(turn * Basis.from_scale(Vector3(wide, wide, long)), b["pos"]))
		n += 1
	_streaks.visible_instance_count = n
	# Grenades on their way
	for i in range(maxi(fight.grenades.size(), _thrown.size())):
		if i < fight.grenades.size():
			if not _thrown.has(i):
				var mi := MeshInstance3D.new()
				add_child(mi)
				_thrown[i] = mi
			_thrown[i].mesh = ArmMeshes.grenade(fight.grenades[i]["kind"])
			_thrown[i].visible = true
			_thrown[i].global_position = fight.grenades[i]["pos"]
			_thrown[i].rotation = Vector3(1.0, 0.4, 0.2) * float(fight.grenades[i]["left"]) * minf(6.0, (fight.grenades[i]["vel"] as Vector3).length())
		else:
			_thrown[i].visible = false
