class_name BattleFx
extends Node3D
## Short-lived battle effects: tracers, muzzle flashes, dirt, shell bursts and smoke screens.
## Everything is pooled or frees itself; nothing here feeds back into the simulation.

signal ground_shake(strength: float)

const MAX_LIVE: int = 90

var _dirt_material: StandardMaterial3D
var _smoke_material: StandardMaterial3D
var _flash_material: StandardMaterial3D
var _tracer_material: StandardMaterial3D
var _live: int = 0

func _ready() -> void:
	_smoke_material = _puff_material(Color(1, 1, 1, 1), true)
	_dirt_material = _puff_material(Color(1, 1, 1, 1), true)
	_flash_material = _puff_material(Color(3.4, 2.2, 1.0, 1.0), false)
	_tracer_material = StandardMaterial3D.new()
	_tracer_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tracer_material.albedo_color = Color(3.0, 1.6, 0.6)
	SectorSim.shot_fired.connect(_on_shot)
	SectorSim.bullet_impact.connect(_on_bullet_impact)
	SectorSim.explosion.connect(_on_explosion)
	SectorSim.smoke_added.connect(_on_smoke)
	SectorSim.shell_fired.connect(_on_shell_fired)

## Drops smoke and dust left over from another sector.
func clear() -> void:
	for c in get_children():
		if c is GPUParticles3D:
			c.emitting = false
			c.visible = false

static func _puff_material(color: Color, lit: bool) -> StandardMaterial3D:
	var n := 96
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.045
	noise.fractal_octaves = 4
	for x in range(n):
		for y in range(n):
			var r := Vector2(x - n * 0.5, y - n * 0.5).length() / (n * 0.5)
			var a := clampf((1.0 - r) * 1.7 + noise.get_noise_2d(x, y) * 0.9 - 0.25, 0.0, 1.0) * smoothstep(1.0, 0.75, r)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX if lit else BaseMaterial3D.SHADING_MODE_UNSHADED
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	m.disable_receive_shadows = true
	return m

func _camera_distance(p: Vector3) -> float:
	var cam := get_viewport().get_camera_3d()
	return cam.global_position.distance_to(p) if cam != null else 0.0

func _burst(at: Vector3, material: Material, amount: int, life: float, color_a: Color, color_b: Color, velocity: Vector2, spread: float, size: Vector2, grow: float, gravity: float, damping: float, box: float = 0.1, direction: Vector3 = Vector3.UP, one_shot: bool = true) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = one_shot
	p.explosiveness = 0.95 if one_shot else 0.0
	p.visibility_aabb = AABB(Vector3(-40, -10, -40), Vector3(80, 60, 80))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = box
	pm.direction = direction
	pm.spread = spread
	pm.initial_velocity_min = velocity.x
	pm.initial_velocity_max = velocity.y
	pm.gravity = Vector3(0.25, -gravity, 0.1)
	pm.damping_min = damping * 0.7
	pm.damping_max = damping
	pm.scale_min = size.x
	pm.scale_max = size.y
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.angular_velocity_min = -20.0
	pm.angular_velocity_max = 20.0
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 1.0 / grow))
	curve.add_point(Vector2(0.25, 0.75))
	curve.add_point(Vector2(1.0, 1.0))
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	var g := Gradient.new()
	g.set_color(0, color_a)
	g.set_color(1, Color(color_b.r, color_b.g, color_b.b, 0.0))
	g.add_point(0.55, Color(color_b.r, color_b.g, color_b.b, color_b.a * 0.75))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.material = material
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.position = at
	add_child(p)
	p.emitting = true
	_expire(p, life + 0.3 if one_shot else SectorSim.SMOKE_SEC + life)
	return p

func _expire(node: Node, seconds: float) -> void:
	_live += 1
	get_tree().create_timer(seconds).timeout.connect(func() -> void:
		_live -= 1
		if is_instance_valid(node):
			node.queue_free())

func _flash_light(at: Vector3, energy: float, reach: float, seconds: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.72, 0.42)
	l.light_energy = energy
	l.omni_range = reach
	l.position = at
	add_child(l)
	create_tween().tween_property(l, "light_energy", 0.0, seconds)
	_expire(l, seconds)

func _on_shot(shot: Dictionary) -> void:
	var from: Vector3 = shot["from"]
	var to: Vector3 = shot["to"]
	var dir := (to - from).normalized()
	var is_player: bool = SectorSim.is_player_controlling(shot["shooter"])
	var muzzle := from + dir * 1.0
	var far := _camera_distance(muzzle)
	if not is_player and _live < MAX_LIVE and far < 450.0:
		_burst(muzzle, _flash_material, 2, 0.07, Color(1, 1, 1, 1), Color(1, 0.7, 0.3, 0.8), Vector2(0.5, 3.0), 25.0, Vector2(0.18, 0.5), 1.4, 0.0, 0.0, 0.02, dir)
		if far < 160.0:
			_burst(muzzle, _smoke_material, 3, 0.9, Color(0.55, 0.55, 0.55, 0.22), Color(0.6, 0.6, 0.6, 0.10), Vector2(0.6, 2.2), 20.0, Vector2(0.4, 0.9), 4.0, -0.3, 2.0, 0.03, dir)
	if far < 60.0 or WeatherModel.daylight(GameState.sim_seconds) < 0.4:
		_flash_light(muzzle, 1.6, 9.0, 0.06)
	if not is_player:
		var burst := int(shot["rounds"])
		for i in range(1 if burst == 1 else 2):
			var miss := Vector3(randf_range(-1, 1), randf_range(-0.6, 0.6), randf_range(-1, 1)) * (0.5 if i == 0 else 1.6)
			_tracer(muzzle, to + miss, i * 0.09, burst > 1)
		if _camera_distance(to) < 130.0 and _live < MAX_LIVE and not bool(shot["hit"]):
			var p := to + Vector3(randf_range(-1.6, 1.6), 0.0, randf_range(-1.6, 1.6))
			_on_bullet_impact(Vector3(p.x, SectorSim.terrain.height_at(p.x, p.z), p.z), "dirt")

func _tracer(from: Vector3, to: Vector3, delay: float, bright: bool) -> void:
	var dist := from.distance_to(to)
	if dist < 8.0:
		return
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = Vector3(0.022, 0.022, 4.5) if bright else Vector3(0.012, 0.012, 2.6)
	m.material = _tracer_material
	mi.mesh = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	add_child(mi)
	mi.look_at_from_position(from, to, Vector3.UP if absf((to - from).normalized().y) < 0.98 else Vector3.RIGHT)
	var tw := create_tween()
	tw.tween_interval(delay)
	tw.tween_callback(func() -> void: mi.visible = true)
	tw.tween_property(mi, "position", to, dist / 700.0)
	tw.tween_callback(mi.queue_free)

func _on_bullet_impact(pos: Vector3, kind: String) -> void:
	if _camera_distance(pos) > 260.0 or _live > MAX_LIVE:
		return
	match kind:
		"dirt":
			_burst(pos, _dirt_material, 7, 0.55, Color(0.17, 0.13, 0.09, 0.95), Color(0.22, 0.18, 0.13, 0.5), Vector2(1.2, 4.2), 24.0, Vector2(0.10, 0.34), 1.6, 7.0, 1.0)
		"stone":
			_burst(pos, _smoke_material, 6, 0.7, Color(0.50, 0.46, 0.39, 0.9), Color(0.55, 0.52, 0.46, 0.3), Vector2(0.6, 2.6), 60.0, Vector2(0.12, 0.42), 2.2, 2.0, 2.0)
		"body":
			_burst(pos, _dirt_material, 5, 0.35, Color(0.16, 0.12, 0.09, 0.7), Color(0.18, 0.13, 0.10, 0.3), Vector2(0.4, 1.4), 60.0, Vector2(0.08, 0.20), 1.8, 4.0, 1.0)

func _on_shell_fired(shell: Dictionary) -> void:
	if shell["kind"] != "105mm":
		return
	var gun := get_tree().get_first_node_in_group("field_gun") as VehicleView
	if gun == null:
		return
	gun.kick()
	var m := gun.muzzle()
	var dir := -m.basis.z
	_burst(m.origin, _flash_material, 5, 0.10, Color(1, 1, 1, 1), Color(1, 0.6, 0.2, 0.8), Vector2(3.0, 12.0), 18.0, Vector2(0.8, 2.0), 1.5, 0.0, 0.0, 0.1, dir)
	_burst(m.origin, _smoke_material, 26, 3.2, Color(0.62, 0.60, 0.56, 0.75), Color(0.55, 0.55, 0.55, 0.25), Vector2(2.0, 14.0), 22.0, Vector2(1.2, 3.4), 3.5, -0.4, 7.0, 0.2, dir)
	var under := Vector3(m.origin.x, SectorSim.terrain.height_at(m.origin.x, m.origin.z) + 0.2, m.origin.z)
	_burst(under, _dirt_material, 16, 1.6, Color(0.24, 0.20, 0.15, 0.6), Color(0.30, 0.26, 0.21, 0.2), Vector2(1.0, 4.0), 85.0, Vector2(0.6, 1.8), 3.0, 0.2, 3.0, 1.2)
	_flash_light(m.origin, 9.0, 30.0, 0.12)
	ground_shake.emit(clampf(1.0 - _camera_distance(m.origin) / 40.0, 0.0, 1.0) * 0.8)

func _on_explosion(blast: Dictionary) -> void:
	var at: Vector3 = blast["pos"]
	var k: float = blast["scale"]
	var far := _camera_distance(at)
	if far > 1500.0:
		return
	_flash_light(at + Vector3(0, 1.0, 0), 14.0 * k, 55.0 * k, 0.16)
	_burst(at + Vector3(0, 0.6, 0), _flash_material, 9, 0.16, Color(1, 1, 1, 1), Color(1, 0.5, 0.15, 0.9), Vector2(3, 11) * k, 80.0, Vector2(1.4, 3.6) * k, 1.6, 0.0, 0.0, 0.5)
	# Fountain of earth, then the hanging pall
	_burst(at, _dirt_material, 70, 1.9, Color(0.085, 0.068, 0.050, 1.0), Color(0.15, 0.125, 0.095, 0.7), Vector2(7.0, 24.0) * sqrt(k), 24.0, Vector2(0.7, 2.6) * k, 2.2, 13.0, 1.5, 0.7 * k)
	_burst(at, _dirt_material, 34, 2.6, Color(0.13, 0.11, 0.085, 0.95), Color(0.24, 0.215, 0.18, 0.4), Vector2(2.0, 10.0) * k, 82.0, Vector2(1.8, 4.4) * k, 3.2, 0.6, 6.0, 0.8 * k)
	_burst(at + Vector3(0, 1.5, 0), _smoke_material, 24, 6.5, Color(0.17, 0.155, 0.135, 0.85), Color(0.36, 0.345, 0.32, 0.35), Vector2(1.0, 5.0) * k, 55.0, Vector2(3.0, 7.0) * k, 3.5, -0.35, 1.6, 1.2 * k)
	_clods(at, k)
	ground_shake.emit(clampf(1.0 - far / (110.0 * k), 0.0, 1.0))

## Solid lumps of earth thrown clear of the crater.
func _clods(at: Vector3, k: float) -> void:
	var p := GPUParticles3D.new()
	p.amount = 46
	p.lifetime = 2.4
	p.one_shot = true
	p.explosiveness = 1.0
	p.visibility_aabb = AABB(Vector3(-40, -10, -40), Vector3(80, 60, 80))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 42.0
	pm.initial_velocity_min = 7.0 * sqrt(k)
	pm.initial_velocity_max = 23.0 * sqrt(k)
	pm.gravity = Vector3(0, -CombatModel.GRAVITY_MPS2, 0)
	pm.scale_min = 0.3
	pm.scale_max = 1.5
	pm.angular_velocity_min = -400.0
	pm.angular_velocity_max = 400.0
	p.process_material = pm
	var lump := MeshKit.new()
	lump.box(Vector3.ZERO, Vector3(0.16, 0.12, 0.14), MeshKit.shade(MeshKit.EARTH, 0.6), 0.0, 0.3)
	p.draw_pass_1 = lump.commit()
	p.position = at
	add_child(p)
	p.emitting = true
	_expire(p, 2.6)

## Black smoke from a burning vehicle, for as long as a smoke screen lasts.
func burn(at: Vector3) -> void:
	_burst(at, _smoke_material, 60, 8.0, Color(0.035, 0.032, 0.030, 0.9), Color(0.11, 0.105, 0.10, 0.5), Vector2(1.4, 3.6), 16.0, Vector2(1.6, 4.2), 3.2, -0.5, 0.3, 0.7, Vector3.UP, false)
	_burst(at + Vector3(0, -0.5, 0), _flash_material, 14, 0.7, Color(1, 0.8, 0.4, 0.9), Color(1, 0.35, 0.08, 0.5), Vector2(0.8, 2.6), 26.0, Vector2(0.5, 1.3), 1.4, -0.6, 0.4, 0.6, Vector3.UP, false)

func _on_smoke(smoke: Dictionary) -> void:
	var c: Vector2 = smoke["c"]
	var at := Vector3(c.x, SectorSim.terrain.height_at(c.x, c.y) + 0.8, c.y)
	var p := _burst(at, _smoke_material, 90, 9.0, Color(0.72, 0.73, 0.73, 0.75), Color(0.70, 0.71, 0.72, 0.55), Vector2(0.6, 2.2), 85.0, Vector2(4.0, 8.0), 3.0, -0.12, 0.5, 2.5, Vector3.UP, false)
	get_tree().create_timer(SectorSim.SMOKE_SEC - 6.0).timeout.connect(func() -> void:
		if is_instance_valid(p):
			p.emitting = false)
