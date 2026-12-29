class_name VehicleView
extends Node3D
## The supply truck and the field gun. Both mirror their SectorSim records; forward is -Z.

## Per lorry: wheel radius, where the load bed starts and how high its floor is, the gap between rows of
## crates and the half gap between the two columns, and the bed's half width and end.
const LAYOUT: Dictionary = {
	"bonneted": {"model": "truck_bonneted", "wheel_m": 0.46, "bed": Vector2(0.56, 1.32), "row_m": 0.62, "column_m": 0.50, "half_m": 1.08, "end": 3.24, "side_m": 0.82},
	"cab_over": {"model": "truck_cab_over", "wheel_m": 0.43, "bed": Vector2(-0.42, 1.27), "row_m": 0.66, "column_m": 0.52, "half_m": 1.12, "end": 2.68, "side_m": 0.62},
	"pickup": {"model": "pickup", "wheel_m": 0.434, "bed": Vector2(0.52, 1.35), "row_m": 0.51, "column_m": 0.43, "half_m": 0.94, "end": 2.66, "side_m": 0.34}
}
const INSIDE_BED: Vector2 = Vector2(0.0, 1.14)
const GLASS := Color(0.035, 0.045, 0.050, 0.12)

@export var entity_id: String = "logi_truck_1"
## Solid body the player bumps into and boards; it is carried along with the picture.
@export var body_path: NodePath

var _body: Node3D

var _wheels: Array[Node3D] = []
var _outside: Node3D
var _inside: Node3D # cab built to be looked out of, shown only while the player drives
var _load: MultiMeshInstance3D
var _yaw: float = 0.0
var _cargo: MultiMesh
var _barrel: Node3D
var _recoil: float = 0.0
var _last_pos: Vector3 = Vector3.ZERO
var _is_truck: bool = true

func _ready() -> void:
	add_to_group("vehicle_views")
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
			w.rotation.x -= moved / float(_layout()["wheel_m"])
		var driving: bool = truck.get("controller") == "PLAYER"
		if _inside.visible != driving:
			_inside.visible = driving
			_outside.visible = not driving
			var bed: Vector2 = _layout()["bed"]
			_load.position = Vector3(0.0, INSIDE_BED.y - bed.y, INSIDE_BED.x - bed.x) if driving else Vector3.ZERO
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

# ------------------------------------------------------------------ cargo truck

static func _layout() -> Dictionary:
	return LAYOUT.get(EraLoader.truck_model(), LAYOUT["bonneted"])

## The era's lorry: a bonneted one, a flat-nosed one with a steel cab, or a pickup, with sides fitted
## to its bed. A burnt one has lost its wheels, glass and load.
static func add_truck(kit: MeshKit, burnt: bool) -> void:
	var paint := Color(0.085, 0.060, 0.045, 0.95) if burnt else _truck_paint()
	var l := _layout()
	var dark := MeshKit.shade(paint, 0.6)
	var soot := Color(0.05, 0.04, 0.035, 0.95)
	BakedModel.of(l["model"]).add_to(kit, "body", {"paint": paint, "trim": MeshKit.DARK if not burnt else soot, "glass": GLASS if not burnt else null,
		"lamp": Color(0.55, 0.55, 0.48, 0.15) if not burnt else soot, "cover": MeshKit.shade(MeshKit.DARK, 2.0) if not burnt else soot, "fixed": Color.WHITE if not burnt else Color(0.35, 0.28, 0.24)})
	var bed: Vector2 = l["bed"]
	var half: float = l["half_m"]
	var end: float = l["end"]
	var side_m: float = l["side_m"]
	var middle := (bed.x + end) * 0.5
	var length := end - bed.x
	var kind: String = l["model"]
	var slats := kind == "truck_bonneted"
	if kind != "pickup":
		kit.block(Vector3(0, bed.y - 0.03, middle), Vector3(half * 2.0, 0.06, length), MeshKit.shade(MeshKit.PLANK, 0.7) if not burnt else dark, 0.01)
	for x in [-half, half]:
		if burnt and x > 0.0:
			continue # this side fell off
		if slats:
			for i in range(4):
				kit.block(Vector3(x, bed.y + 0.12 + i * 0.20, middle), Vector3(0.035, 0.12, length), MeshKit.shade(paint, 0.92 + 0.05 * (i % 2)), 0.008)
		elif kind == "truck_cab_over":
			for i in range(3):
				kit.block(Vector3(x, bed.y + side_m * 0.5, bed.x + length * (i + 0.5) / 3.0), Vector3(0.05, side_m, length / 3.0 - 0.05), paint, 0.012)
				kit.block(Vector3(x * 1.022, bed.y + side_m * 0.5, bed.x + length * (i + 0.5) / 3.0), Vector3(0.03, side_m * 0.45, length / 3.0 - 0.35), dark, 0.008)
		else:
			for y in [bed.y + 0.14, bed.y + side_m]:
				kit.tube(Vector3(x * 0.97, y, bed.x), Vector3(x * 0.97, y, end), 0.018, 0.018, MeshKit.DARK, 8)
		var posts := 6 if slats else 4
		for i in range(posts):
			var z := lerpf(bed.x + 0.04, end - 0.04, i / float(posts - 1))
			if kind == "pickup":
				kit.tube(Vector3(x * 0.97, bed.y, z), Vector3(x * 0.97, bed.y + side_m, z), 0.018, 0.018, MeshKit.DARK, 8)
			else:
				kit.block(Vector3(x * 1.02, bed.y + side_m * 0.5 - 0.02, z), Vector3(0.05, side_m + 0.10, 0.07), dark, 0.010)
	if kind != "pickup":
		kit.block(Vector3(0, bed.y + side_m * 0.5, bed.x), Vector3(half * 2.0, side_m, 0.05), paint, 0.010)
		if not burnt:
			kit.block(Vector3(0, bed.y + side_m * 0.30, end), Vector3(half * 2.0, side_m * 0.6, 0.05), paint, 0.010)
			for x in [-half * 0.55, half * 0.55]:
				kit.block(Vector3(x, bed.y + side_m * 0.30, end + 0.03), Vector3(0.07, side_m * 0.62, 0.03), dark, 0.006)

static func _truck_paint() -> Color:
	return Color(0.30, 0.31, 0.29, 0.42) if EraLoader.truck_model() == "pickup" else MachineMeshes.paint("friendly")

# ---- the cab from the driver's seat: all three keep seat, wheel and pillars in the same place

static func _add_cab(kit: MeshKit) -> void:
	match EraLoader.truck_model():
		"cab_over": _cab_over(kit, _truck_paint())
		"pickup": _pickup(kit, _truck_paint())
		_: _bonneted(kit, _truck_paint())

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
static func _steel_cab(kit: MeshKit, paint: Color, front: float, half: float, roof: float) -> void:
	kit.box(Vector3(0, roof, (front - 0.10) * 0.5), Vector3(half * 2.0 + 0.08, 0.09, -front + 0.05), paint)
	kit.box(Vector3(0, 1.35, -0.10), Vector3(half * 2.0, 0.90, 0.06), paint)
	kit.box(Vector3(0, roof - 0.12, -0.10), Vector3(half * 2.0, 0.22, 0.06), paint)
	for x in [-half, half]:
		kit.box(Vector3(x, 1.28, (front - 0.10) * 0.5), Vector3(0.07, 0.72, -front - 0.05), paint)
		for z in [front + 0.04, -0.12]:
			kit.box(Vector3(x, (roof + 1.62) * 0.5, z), Vector3(0.07, roof - 1.62, 0.08), paint)
		kit.tube(Vector3(x * 1.02, 1.72, front + 0.05), Vector3(x * 1.20, 1.78, front - 0.02), 0.012, 0.012, MeshKit.DARK, 5)
		kit.box(Vector3(x * 1.22, 1.86, front - 0.02), Vector3(0.15, 0.27, 0.03), MeshKit.DARK)

static func _cab_over(kit: MeshKit, paint: Color) -> void:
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
	_steel_cab(kit, paint, -2.60, 1.09, 2.62)
	kit.box(Vector3(0, 2.05, -2.58), Vector3(0.05, 1.0, 0.05), paint)
	_dashboard(kit)
	_bed(kit, paint, dark, true)

static func _pickup(kit: MeshKit, paint: Color) -> void:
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
	_steel_cab(kit, paint, -1.36, 0.96, 2.50)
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

static func _bonneted(kit: MeshKit, paint: Color) -> void:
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
	var l := _layout()
	var model := BakedModel.of(l["model"])
	var kit := MeshKit.new()
	add_truck(kit, false)
	_outside = kit.instance(self, "Body")
	var cab := MeshKit.new()
	_add_cab(cab)
	_inside = cab.instance(self, "Cab")
	_inside.visible = false
	for part in model.parts:
		if String(part).begins_with("wheel"):
			var k := MeshKit.new()
			model.add_to(k, part, {"paint": MachineMeshes.paint("friendly"), "cover": MeshKit.STEEL})
			_wheels.append(k.instance(self, "Wheel", model.pivot(part)))
	var crate := MeshKit.new()
	var size := Vector3(0.82, 0.36, 0.46)
	crate.block(Vector3(0, size.y * 0.5, 0), size, Color(0.25, 0.25, 0.15, 0.85), 0.012)
	for y in [0.06, 0.30]:
		crate.block(Vector3(0, y, 0), Vector3(size.x + 0.03, 0.045, size.z + 0.03), Color(0.17, 0.17, 0.10, 0.88), 0.006)
	for x in [-1.0, 1.0]:
		crate.tube(Vector3(x * 0.43, 0.20, -0.07), Vector3(x * 0.43, 0.20, 0.07), 0.010, 0.010, MeshKit.BURLAP, 6)
	crate.block(Vector3(0, 0.18, -0.232), Vector3(0.34, 0.09, 0.006), Color(0.52, 0.49, 0.36, 0.9), 0.002)
	_cargo = MultiMesh.new()
	_cargo.transform_format = MultiMesh.TRANSFORM_3D
	_cargo.mesh = crate.commit()
	_cargo.instance_count = 10
	var bed: Vector2 = l["bed"]
	for i in range(10):
		_cargo.set_instance_transform(i, Transform3D(Basis(Vector3.UP, 0.03 * (i % 3 - 1)), Vector3((-1.0 + (i % 2) * 2.0) * float(l["column_m"]), bed.y + (i / 8) * 0.37, bed.x + 0.34 + ((i / 2) % 4) * float(l["row_m"]))))
	_load = MultiMeshInstance3D.new()
	_load.multimesh = _cargo
	add_child(_load)

# ------------------------------------------------------------------ 105 mm howitzer

func _build_gun() -> void:
	var paint := MeshKit.OLIVE
	var dark := MeshKit.shade(paint, 0.7)
	var steel := MeshKit.STEEL
	var kit := MeshKit.new()
	kit.tube(Vector3(-0.85, 0.62, 0), Vector3(0.85, 0.62, 0), 0.075, 0.075, paint, 14)
	kit.block(Vector3(0, 0.62, 0.05), Vector3(0.62, 0.26, 0.44), paint, 0.04)
	for side in [-1.0, 1.0]:
		var x: float = side * 0.95
		# Tyre with a tread, dished steel wheel and hub bolts
		kit.tube(Vector3(x - 0.085, 0.62, 0), Vector3(x + 0.085, 0.62, 0), 0.60, 0.60, MeshKit.RUBBER, 28)
		for e in [-1.0, 1.0]:
			kit.tube(Vector3(x + e * 0.085, 0.62, 0), Vector3(x + e * 0.115, 0.62, 0), 0.60, 0.52, MeshKit.RUBBER, 28)
			kit.tube(Vector3(x + e * 0.105, 0.62, 0), Vector3(x + e * 0.122, 0.62, 0), 0.37, 0.34, paint, 24)
			kit.tube(Vector3(x + e * 0.120, 0.62, 0), Vector3(x + e * 0.150, 0.62, 0), 0.13, 0.10, dark, 14)
			for i in range(6):
				var a := TAU * i / 6.0
				kit.tube(Vector3(x + e * 0.118, 0.62 + cos(a) * 0.20, sin(a) * 0.20), Vector3(x + e * 0.134, 0.62 + cos(a) * 0.20, sin(a) * 0.20), 0.020, 0.020, steel, 7)
		for i in range(26):
			var a := TAU * i / 26.0
			kit.push_at(Vector3(x, 0.62 + cos(a) * 0.605, sin(a) * 0.605), 0.0, a)
			kit.block(Vector3.ZERO, Vector3(0.15, 0.022, 0.075), MeshKit.shade(MeshKit.RUBBER, 0.8), 0.006)
			kit.pop()
		# Split trail: a tapering box beam with a spade and a lifting handle
		var from := Vector3(side * 0.34, 0.58, 0.22)
		var to := Vector3(side * 1.34, 0.17, 3.52)
		var along := (to - from).normalized()
		var across := along.cross(Vector3.UP).normalized()
		kit.push(Transform3D(Basis(across, across.cross(along), -along), from))
		var far := from.distance_to(to)
		kit.plate([Vector2(0.0, 0.11), Vector2(0.0, -0.11), Vector2(-far, -0.075), Vector2(-far, 0.075)], 0.15, paint, 0.018)
		for i in range(4):
			kit.block(Vector3(0, 0, -far * (0.18 + i * 0.21)), Vector3(0.165, 0.20 - i * 0.012, 0.05), dark, 0.008)
		kit.tube(Vector3(-0.10, 0.13, -far * 0.90), Vector3(0.10, 0.13, -far * 0.90), 0.014, 0.014, steel, 8)
		kit.pop()
		kit.push_at(Vector3(side * 1.37, 0.09, 3.60), side * -0.3, 0.30)
		kit.block(Vector3.ZERO, Vector3(0.52, 0.44, 0.035), dark, 0.012)
		kit.block(Vector3(0, 0.05, -0.07), Vector3(0.05, 0.30, 0.13), paint, 0.008)
		kit.pop()
		# Splinter shield in two bent leaves, with a gap for the barrel
		kit.push_at(Vector3(side * 0.62, 1.16, -0.32), side * -0.10, 0.18)
		kit.block(Vector3.ZERO, Vector3(0.80, 0.98, 0.022), paint, 0.006)
		kit.block(Vector3(0, 0.0, -0.016), Vector3(0.80, 0.035, 0.018), dark, 0.004)
		for bx in [-0.36, 0.36]:
			kit.block(Vector3(bx, 0, 0.018), Vector3(0.03, 0.92, 0.018), dark, 0.004)
		for by in [-0.36, 0.0, 0.36]:
			for bx in [-0.24, 0.0, 0.24]:
				kit.ball(Vector3(bx, by + 0.06, -0.012), Vector3(0.012, 0.012, 0.007), dark, 3, 7)
		kit.push_at(Vector3(0, -0.55, 0.045), 0.0, -0.45)
		kit.block(Vector3.ZERO, Vector3(0.80, 0.20, 0.02), paint, 0.006)
		kit.pop()
		kit.pop()
		# Cheeks that carry the trunnions
		kit.push_at(Vector3(side * 0.245, 0, 0))
		kit.plate([Vector2(-0.22, 0.70), Vector2(-0.12, 1.20), Vector2(0.20, 1.24), Vector2(0.40, 1.02), Vector2(0.36, 0.70)], 0.05, MeshKit.shade(paint, 0.85), 0.010)
		kit.pop()
		kit.tube(Vector3(side * 0.20, 1.12, 0.10), Vector3(side * 0.31, 1.12, 0.10), 0.075, 0.075, steel, 16)
	_handwheel(kit, Vector3(-0.42, 1.10, 0.55), -1.0, 0.16)
	_handwheel(kit, Vector3(0.42, 1.02, 0.42), 1.0, 0.14)
	# Panoramic sight on its bracket
	kit.block(Vector3(-0.38, 1.28, 0.14), Vector3(0.05, 0.34, 0.06), steel, 0.008)
	kit.tube(Vector3(-0.40, 1.42, 0.14), Vector3(-0.40, 1.60, 0.14), 0.032, 0.028, MeshKit.DARK, 12)
	kit.tube(Vector3(-0.40, 1.45, 0.16), Vector3(-0.40, 1.45, 0.29), 0.017, 0.023, MeshKit.DARK, 12)
	kit.block(Vector3(-0.40, 1.62, 0.13), Vector3(0.06, 0.06, 0.08), MeshKit.DARK, 0.012)
	kit.instance(self, "Carriage")
	var pivot := Node3D.new()
	pivot.position = Vector3(0.0, 1.12, 0.1)
	add_child(pivot)
	_barrel = pivot
	var b := MeshKit.new()
	# Cradle and recoil cylinders below and above the tube
	b.plate([Vector2(0.98, -0.07), Vector2(0.98, -0.18), Vector2(-0.80, -0.20), Vector2(-0.92, -0.10), Vector2(-0.90, -0.06)], 0.24, MeshKit.shade(paint, 0.85), 0.025)
	b.tube(Vector3(0, 0.150, 0.72), Vector3(0, 0.150, -0.86), 0.072, 0.072, paint, 16)
	b.tube(Vector3(0, 0.150, -0.86), Vector3(0, 0.150, -0.90), 0.055, 0.045, steel, 14)
	for z in [-0.72, -0.10, 0.50]:
		b.block(Vector3(0, 0.05, z), Vector3(0.235, 0.29, 0.07), dark, 0.030)
	b.tube(Vector3(0, 0, 0.45), Vector3(0, 0, -0.70), 0.128, 0.118, paint, 22)
	b.tube(Vector3(0, 0, -0.70), Vector3(0, 0, -0.76), 0.118, 0.098, paint, 22, false)
	b.tube(Vector3(0, 0, -0.76), Vector3(0, 0, -2.46), 0.098, 0.080, paint, 22, false)
	b.tube(Vector3(0, 0, -2.46), Vector3(0, 0, -2.49), 0.080, 0.096, paint, 22, false)
	b.tube(Vector3(0, 0, -2.49), Vector3(0, 0, -2.62), 0.096, 0.094, paint, 22)
	b.tube(Vector3(0, 0, -2.60), Vector3(0, 0, -2.622), 0.0525, 0.0525, Color(0.004, 0.004, 0.004, 1.0), 18)
	# Breech ring, sliding block and its lever
	b.block(Vector3(0, 0, 0.62), Vector3(0.34, 0.36, 0.40), steel, 0.045)
	b.block(Vector3(0.02, 0, 0.70), Vector3(0.40, 0.19, 0.17), MeshKit.shade(steel, 1.5), 0.015)
	b.tube(Vector3(0.21, 0.02, 0.70), Vector3(0.25, 0.20, 0.76), 0.014, 0.012, steel, 9)
	b.ball(Vector3(0.252, 0.215, 0.765), Vector3(0.024, 0.024, 0.024), MeshKit.DARK, 6, 10)
	b.instance(pivot, "Barrel")

static func _handwheel(kit: MeshKit, at: Vector3, side: float, radius: float) -> void:
	kit.tube(at, at + Vector3(side * 0.17, 0, 0), 0.022, 0.022, MeshKit.STEEL, 9)
	var hub := at + Vector3(side * 0.17, 0, 0)
	for i in range(18):
		var a := TAU * i / 18.0
		var b := TAU * (i + 1.2) / 18.0
		kit.tube(hub + Vector3(0, cos(a), sin(a)) * radius, hub + Vector3(0, cos(b), sin(b)) * radius, 0.011, 0.011, MeshKit.STEEL, 7, false)
	for i in range(3):
		var a := TAU * i / 3.0
		kit.tube(hub, hub + Vector3(0, cos(a), sin(a)) * radius, 0.009, 0.009, MeshKit.STEEL, 6)
	kit.tube(hub + Vector3(0, radius, 0), hub + Vector3(side * 0.09, radius, 0), 0.014, 0.014, MeshKit.PLANK, 8)
