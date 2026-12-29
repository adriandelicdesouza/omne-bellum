class_name VehicleView
extends Node3D
## The supply truck and the field gun. Both mirror their SectorSim records; forward is -Z.

@export var entity_id: String = "logi_truck_1"
## Solid body the player bumps into and boards; it is carried along with the picture.
@export var body_path: NodePath

var _body: Node3D

var _wheels: Array[Node3D] = []
var _yaw: float = 0.0
var _cargo: MultiMesh
var _barrel: Node3D
var _recoil: float = 0.0
var _last_pos: Vector3 = Vector3.ZERO
var _is_truck: bool = true

func _ready() -> void:
	_body = get_node_or_null(body_path) as Node3D
	_build()
	SectorSim.campaign_started.connect(_build) # another era has another lorry

func _build() -> void:
	for c in get_children():
		if c != _body:
			remove_child(c)
			c.queue_free()
	_wheels.clear()
	_is_truck = SectorSim.get_entity(entity_id).get("kind", "truck") == "truck"
	if _is_truck:
		_build_truck()
	else:
		add_to_group("field_gun")
		_build_gun()
	_yaw = float(SectorSim.get_entity(entity_id).get("yaw_rad", 0.0))
	_follow()
	_last_pos = global_position

func _process(delta: float) -> void:
	var truck := SectorSim.get_entity(entity_id)
	if not SectorSim.entities.has(entity_id): # between sectors
		return
	# The AI's record turns on the spot at a junction; ease the drawn turn so it reads as steering
	var ease_turn := 1.0 - exp(-3.0 * delta) if truck.get("controller") == "AI" else 1.0
	_yaw = lerp_angle(_yaw, float(truck.get("yaw_rad", 0.0)), ease_turn)
	_follow()
	if _body != null:
		_body.global_transform = global_transform.translated_local(Vector3(0.0, 1.0, 0.0))
	if _is_truck:
		var moved := (global_position - _last_pos).dot(-global_basis.z)
		_last_pos = global_position
		for w in _wheels:
			w.rotation.x -= moved / 0.46
		_cargo.visible_instance_count = clampi(int(SectorSim.entities[entity_id]["cargo_crates"]), 0, 10)
	else:
		_recoil = move_toward(_recoil, 0.0, delta * 0.7)
		_barrel.position.z = _recoil

func _follow() -> void:
	var ent := SectorSim.get_entity(entity_id)
	if ent.is_empty():
		return
	var p: Vector3 = ent["pos"]
	var yaw := _yaw
	if not _is_truck:
		yaw = -deg_to_rad(float(ent["azimuth_deg"]))
		_barrel.rotation.x = deg_to_rad(float(ent["elevation_mil"]) / Ballistics.MILS_PER_DEG)
		global_transform = Transform3D(Basis(Vector3.UP, yaw), p)
		return
	var n := SectorSim.terrain.normal_at(p.x, p.z, 1.6)
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	fwd = (fwd - n * fwd.dot(n)).normalized()
	global_transform = Transform3D(Basis(fwd.cross(n).normalized(), n, -fwd), p)

func kick() -> void:
	_recoil = 0.75

func muzzle() -> Transform3D:
	return _barrel.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -2.75))

# ------------------------------------------------------------------ 2.5-ton cargo truck

## The era's lorry: a bonneted one, a flat-nosed one with a steel cab, or a pickup. All three keep the
## driver's seat, wheel and bed in the same place, so the player drives any of them.
static func add_truck(kit: MeshKit, burnt: bool) -> void:
	var paint := Color(0.085, 0.060, 0.045, 0.95) if burnt else MachineMeshes.paint("friendly")
	match EraLoader.truck_model():
		"cab_over": _cab_over(kit, burnt, paint)
		"pickup": _pickup(kit, burnt, paint if burnt else Color(0.30, 0.31, 0.29, 0.55))
		_: _bonneted(kit, burnt, paint)

static func _wheel_places() -> Array[Vector3]:
	var out: Array[Vector3] = [Vector3(-0.88, 0.46, -2.05), Vector3(0.88, 0.46, -2.05), Vector3(-0.86, 0.46, 2.15), Vector3(0.86, 0.46, 2.15)]
	if EraLoader.truck_model() != "pickup":
		out.append_array([Vector3(-0.86, 0.46, 1.05), Vector3(0.86, 0.46, 1.05)])
	return out

static func _dashboard(kit: MeshKit) -> void:
	kit.box(Vector3(-0.45, 1.20, -0.45), Vector3(0.62, 0.22, 0.55), MeshKit.shade(MeshKit.CANVAS, 0.6))
	kit.box(Vector3(0.45, 1.20, -0.45), Vector3(0.62, 0.22, 0.55), MeshKit.shade(MeshKit.CANVAS, 0.6))
	var c := Vector3(-0.45, 1.66, -0.92)
	kit.tube(c, Vector3(-0.45, 1.35, -1.28), 0.022, 0.022, MeshKit.DARK, 8)
	for i in range(4):
		var s := TAU * i / 4.0
		kit.tube(c, c + Vector3(cos(s) * 0.21, sin(s) * 0.19, sin(s) * 0.10), 0.008, 0.008, MeshKit.DARK, 5)
	for x in [-0.72, -0.45, -0.18]:
		kit.tube(Vector3(x, 1.68, -1.285), Vector3(x, 1.68, -1.27), 0.055, 0.055, Color(0.62, 0.60, 0.50, 0.4), 14)
		kit.tube(Vector3(x, 1.68, -1.288), Vector3(x, 1.68, -1.275), 0.066, 0.066, MeshKit.DARK, 14)
	for i in range(24):
		var a := TAU * i / 24.0
		var b := TAU * (i + 1.25) / 24.0
		kit.tube(c + Vector3(cos(a) * 0.21, sin(a) * 0.19, sin(a) * 0.10), c + Vector3(cos(b) * 0.21, sin(b) * 0.19, sin(b) * 0.10), 0.013, 0.013, MeshKit.DARK, 7, false)

## Roof, window pillars, doors and back wall of a steel cab, from `front` to just behind the seats.
static func _steel_cab(kit: MeshKit, paint: Color, front: float, half: float, roof: float, burnt: bool) -> void:
	kit.box(Vector3(0, roof, (front - 0.10) * 0.5), Vector3(half * 2.0 + 0.08, 0.09, -front + 0.05), paint)
	kit.box(Vector3(0, 1.35, -0.10), Vector3(half * 2.0, 0.90, 0.06), paint)
	kit.box(Vector3(0, roof - 0.12, -0.10), Vector3(half * 2.0, 0.22, 0.06), paint)
	for x in [-half, half]:
		kit.box(Vector3(x, 1.28, (front - 0.10) * 0.5), Vector3(0.07, 0.72, -front - 0.05), paint)
		for z in [front + 0.04, -0.12]:
			kit.box(Vector3(x, (roof + 1.62) * 0.5, z), Vector3(0.07, roof - 1.62, 0.08), paint)
		if not burnt:
			kit.tube(Vector3(x * 1.02, 1.72, front + 0.05), Vector3(x * 1.20, 1.78, front - 0.02), 0.012, 0.012, MeshKit.DARK, 5)
			kit.box(Vector3(x * 1.22, 1.86, front - 0.02), Vector3(0.15, 0.27, 0.03), MeshKit.DARK)

static func _cab_over(kit: MeshKit, burnt: bool, paint: Color) -> void:
	var dark := MeshKit.shade(paint, 0.6)
	kit.box(Vector3(0, 0.72, 0.3), Vector3(0.8, 0.18, 5.9), dark)
	kit.box(Vector3(0, 0.96, -1.40), Vector3(2.16, 0.10, 2.5), dark)
	kit.box(Vector3(0, 1.28, -2.62), Vector3(2.20, 0.74, 0.09), paint)
	for i in range(5):
		kit.box(Vector3(0, 1.10 + i * 0.09, -2.675), Vector3(1.15, 0.04, 0.03), dark)
	for x in [-0.86, 0.86]:
		kit.tube(Vector3(x, 1.14, -2.66), Vector3(x, 1.14, -2.70), 0.12, 0.12, Color(0.55, 0.55, 0.48, 0.15), 12)
	kit.box(Vector3(0, 0.74, -2.80), Vector3(2.3, 0.28, 0.16), dark)
	kit.box(Vector3(0, 1.58, -1.95), Vector3(2.10, 0.10, 1.35), MeshKit.shade(MeshKit.DARK, 1.4)) # top of the dashboard
	kit.box(Vector3(0, 1.45, -1.32), Vector3(2.10, 0.50, 0.06), MeshKit.shade(MeshKit.DARK, 1.6))
	_steel_cab(kit, paint, -2.60, 1.09, 2.62, burnt)
	kit.box(Vector3(0, 2.05, -2.58), Vector3(0.05, 1.0, 0.05), paint)
	if not burnt:
		_dashboard(kit)
	_bed(kit, paint, dark, true)

static func _pickup(kit: MeshKit, burnt: bool, paint: Color) -> void:
	var dark := MeshKit.shade(paint, 0.45)
	kit.box(Vector3(0, 0.66, 0.2), Vector3(0.9, 0.16, 5.4), MeshKit.DARK)
	kit.box(Vector3(0, 1.12, -2.10), Vector3(1.80, 0.50, 1.50), paint, 0.0, 0.05)
	kit.box(Vector3(0, 1.02, -2.88), Vector3(1.45, 0.26, 0.05), MeshKit.DARK)
	for x in [-0.78, 0.78]:
		kit.box(Vector3(x, 1.10, -2.875), Vector3(0.26, 0.16, 0.05), Color(0.60, 0.60, 0.55, 0.12))
		kit.box(Vector3(x * 1.17, 0.96, -2.05), Vector3(0.09, 0.14, 1.25), dark)
	kit.box(Vector3(0, 0.70, -2.93), Vector3(1.85, 0.22, 0.12), dark)
	kit.box(Vector3(0, 0.98, -0.75), Vector3(1.90, 0.10, 1.3), MeshKit.DARK)
	kit.box(Vector3(0, 1.45, -1.32), Vector3(1.90, 0.50, 0.10), MeshKit.shade(MeshKit.DARK, 1.6))
	_steel_cab(kit, paint, -1.36, 0.96, 2.50, burnt)
	if not burnt:
		_dashboard(kit)
	_bed(kit, paint, dark, false)

## Steel cargo bed; the lorry's has high sides, the pickup's low ones.
static func _bed(kit: MeshKit, paint: Color, dark: Color, high: bool) -> void:
	var h := 0.70 if high else 0.42
	kit.box(Vector3(0, 1.06, 1.45), Vector3(2.15, 0.12, 3.05), dark)
	for x in [-1.06, 1.06]:
		kit.box(Vector3(x, 1.10 + h * 0.5, 1.45), Vector3(0.06, h, 3.05), paint)
		for z in [0.0, 1.0, 1.95, 2.9]:
			kit.box(Vector3(x * 1.03, 1.10 + h * 0.5, z), Vector3(0.05, h, 0.08), dark)
	kit.box(Vector3(0, 1.10 + h * 0.5, -0.03), Vector3(2.15, h, 0.05), paint)
	kit.box(Vector3(0, 1.10 + h * 0.5, 2.98), Vector3(2.15, h, 0.05), paint)

static func _bonneted(kit: MeshKit, burnt: bool, paint: Color) -> void:
	var dark := MeshKit.shade(paint, 0.6)
	kit.box(Vector3(0, 0.72, 0.3), Vector3(0.8, 0.18, 5.6), dark)
	# Bonnet, radiator, wings
	kit.box(Vector3(0, 1.22, -2.05), Vector3(0.95, 0.72, 1.5), paint, 0.0, 0.08)
	kit.box(Vector3(0, 1.12, -2.86), Vector3(0.98, 0.78, 0.10), dark)
	for i in range(7):
		kit.box(Vector3(-0.36 + i * 0.12, 1.12, -2.93), Vector3(0.03, 0.70, 0.04), MeshKit.shade(paint, 0.9))
	for x in [-0.82, 0.82]:
		kit.box(Vector3(x, 1.0, -2.10), Vector3(0.55, 0.08, 1.35), paint)
		kit.box(Vector3(x, 0.80, -1.30), Vector3(0.50, 0.08, 0.75), dark)
		kit.tube(Vector3(x, 1.20, -2.62), Vector3(x, 1.20, -2.78), 0.13, 0.15, MeshKit.shade(paint, 0.8), 10)
		kit.tube(Vector3(x, 1.20, -2.78), Vector3(x, 1.20, -2.79), 0.13, 0.13, Color(0.55, 0.55, 0.48, 0.15), 10)
	kit.box(Vector3(0, 0.72, -3.02), Vector3(2.1, 0.20, 0.10), dark)
	# Open cab with canvas top
	kit.box(Vector3(0, 0.98, -0.75), Vector3(1.95, 0.10, 1.2), dark)
	for x in [-0.97, 0.97]:
		kit.box(Vector3(x, 1.25, -0.72), Vector3(0.06, 0.55, 1.1), paint)
	kit.box(Vector3(0, 1.45, -1.32), Vector3(1.95, 0.80, 0.06), paint)
	kit.box(Vector3(0, 1.35, -0.14), Vector3(1.95, 1.1, 0.06), paint)
	if not burnt:
		for x in [-0.95, 0.0, 0.95]:
			kit.box(Vector3(x, 2.10, -1.30), Vector3(0.05, 0.60, 0.05), paint)
		kit.box(Vector3(0, 2.44, -0.70), Vector3(2.0, 0.07, 1.35), MeshKit.CANVAS)
		_dashboard(kit)
	# Cargo bed with slatted sides
	kit.box(Vector3(0, 1.08, 1.45), Vector3(2.15, 0.12, 3.05), MeshKit.shade(MeshKit.PLANK, 0.7))
	for x in [-1.06, 1.06]:
		for y in [1.32, 1.58, 1.84]:
			kit.box(Vector3(x, y, 1.45), Vector3(0.05, 0.16, 3.05), paint)
		for z in [0.0, 1.0, 1.95, 2.9]:
			kit.box(Vector3(x, 1.55, z), Vector3(0.08, 0.95, 0.08), dark)
	kit.box(Vector3(0, 1.52, -0.05), Vector3(2.15, 0.85, 0.05), paint)
	kit.box(Vector3(0, 1.32, 2.98), Vector3(2.15, 0.42, 0.05), paint)

func _build_truck() -> void:
	var kit := MeshKit.new()
	add_truck(kit, false)
	kit.instance(self, "Body")
	for w in _wheel_places():
		var k := MeshKit.new()
		var width := 0.13 if w.z < 0.0 else 0.22
		k.tube(Vector3(-width, 0, 0), Vector3(width, 0, 0), 0.46, 0.46, MeshKit.RUBBER, 16)
		k.tube(Vector3(-width - 0.01, 0, 0), Vector3(width + 0.01, 0, 0), 0.24, 0.24, MeshKit.OLIVE, 12)
		for i in range(6):
			var a := TAU * i / 6.0
			k.tube(Vector3(-width - 0.03, cos(a) * 0.12, sin(a) * 0.12), Vector3(width + 0.03, cos(a) * 0.12, sin(a) * 0.12), 0.02, 0.02, MeshKit.STEEL, 5)
		_wheels.append(k.instance(self, "Wheel", w))
	var crate := MeshKit.new()
	crate.crate(Vector3.ZERO, Vector3(0.82, 0.36, 0.46), 0.0, Color(0.25, 0.25, 0.15, 0.85))
	_cargo = MultiMesh.new()
	_cargo.transform_format = MultiMesh.TRANSFORM_3D
	_cargo.mesh = crate.commit()
	_cargo.instance_count = 10
	for i in range(10):
		_cargo.set_instance_transform(i, Transform3D(Basis(Vector3.UP, 0.03 * (i % 3 - 1)), Vector3(-0.5 + (i % 2) * 1.0, 1.14 + (i / 8) * 0.37, 0.35 + ((i / 2) % 4) * 0.62)))
	var node := MultiMeshInstance3D.new()
	node.multimesh = _cargo
	add_child(node)

# ------------------------------------------------------------------ 105 mm howitzer

func _build_gun() -> void:
	var paint := MeshKit.OLIVE
	var kit := MeshKit.new()
	kit.tube(Vector3(-0.85, 0.62, 0), Vector3(0.85, 0.62, 0), 0.09, 0.09, paint, 8)
	for x in [-0.95, 0.95]:
		kit.tube(Vector3(x - 0.11, 0.62, 0), Vector3(x + 0.11, 0.62, 0), 0.62, 0.62, MeshKit.RUBBER, 20)
		kit.tube(Vector3(x - 0.125, 0.62, 0), Vector3(x + 0.125, 0.62, 0), 0.36, 0.36, paint, 14)
	for side in [-1.0, 1.0]:
		kit.tube(Vector3(side * 0.35, 0.60, 0.25), Vector3(side * 1.35, 0.16, 3.5), 0.11, 0.09, paint, 8)
		kit.box(Vector3(side * 1.38, 0.10, 3.6), Vector3(0.45, 0.40, 0.10), MeshKit.shade(paint, 0.7), side * -0.3)
		# Splinter shield, sloped back, with a gap for the barrel
		kit.push_at(Vector3(side * 0.62, 1.16, -0.32), 0.0, 0.18)
		kit.box(Vector3.ZERO, Vector3(0.80, 1.05, 0.05), paint)
		kit.box(Vector3(0, -0.5, -0.03), Vector3(0.80, 0.06, 0.05), MeshKit.shade(paint, 0.7))
		kit.pop()
		kit.box(Vector3(side * 0.24, 0.98, 0.05), Vector3(0.09, 0.62, 0.62), MeshKit.shade(paint, 0.85))
	kit.tube(Vector3(-0.42, 1.10, 0.55), Vector3(-0.62, 1.10, 0.55), 0.16, 0.16, MeshKit.STEEL, 12)
	kit.tube(Vector3(0.42, 1.02, 0.42), Vector3(0.62, 1.02, 0.42), 0.14, 0.14, MeshKit.STEEL, 12)
	kit.box(Vector3(-0.40, 1.52, 0.10), Vector3(0.09, 0.26, 0.14), MeshKit.DARK)
	kit.instance(self, "Carriage")
	var pivot := Node3D.new()
	pivot.position = Vector3(0.0, 1.12, 0.1)
	add_child(pivot)
	_barrel = pivot
	var b := MeshKit.new()
	b.box(Vector3(0, -0.13, 0.05), Vector3(0.28, 0.16, 1.9), MeshKit.shade(paint, 0.85))
	b.tube(Vector3(0, 0.13, 0.75), Vector3(0, 0.13, -0.8), 0.085, 0.085, paint, 10)
	b.tube(Vector3(0, 0, 0.45), Vector3(0, 0, -0.7), 0.135, 0.125, paint, 14)
	b.tube(Vector3(0, 0, -0.7), Vector3(0, 0, -2.45), 0.105, 0.085, paint, 14)
	b.tube(Vector3(0, 0, -2.45), Vector3(0, 0, -2.62), 0.10, 0.10, paint, 14)
	b.tube(Vector3(0, 0, -2.62), Vector3(0, 0, -2.625), 0.055, 0.055, MeshKit.DARK, 12)
	b.box(Vector3(0, 0, 0.62), Vector3(0.34, 0.36, 0.38), MeshKit.STEEL)
	b.box(Vector3(0.24, 0.05, 0.66), Vector3(0.16, 0.05, 0.05), MeshKit.STEEL)
	b.instance(pivot, "Barrel")
