class_name DugoutView
extends Node3D
## Inside of headquarters: lamp light, walls, map table, wireless set and bunk (D2). The era pack's
## `hq_scene` picks the walls, lamps and sets; the stations stand in the same places in all of them.

const CONCRETE := Color(0.27, 0.265, 0.25, 0.95)
const PANEL := Color(0.40, 0.37, 0.31, 0.85)
const LAPTOP := Color(0.035, 0.037, 0.040, 0.6)
## walls, lamp colour, how much the lamps flicker, and whether there are computers on the desks
const STYLES: Dictionary = {
	"hq_wooden_dugout": {"lamp": StructuresView.LAMP, "flicker": 1.0, "electric": false, "screens": false},
	"hq_canvas_tent": {"lamp": Color(1.0, 0.80, 0.56), "flicker": 0.25, "electric": true, "screens": false},
	"hq_toc": {"lamp": Color(0.84, 0.92, 1.0), "flicker": 0.0, "electric": true, "screens": true},
	"hq_basement_bunker": {"lamp": Color(1.0, 0.90, 0.74), "flicker": 0.12, "electric": true, "screens": true}
}

var _lamps: Array[OmniLight3D] = []
var _time: float = 0.0
var _map_material: StandardMaterial3D
var _style: Dictionary = {}
var _built: String = ""

func _ready() -> void:
	_build()
	SectorSim.sector_changed.connect(func(_id: String) -> void: _map_material.albedo_texture = MapSheet.texture())
	SectorSim.campaign_started.connect(_build)

static func style_name() -> String:
	return EraLoader.hq_style() if STYLES.has(EraLoader.hq_style()) else "hq_wooden_dugout"

func _build() -> void:
	var wanted := "%s %s" % [style_name(), EraLoader.has_drone_feed()]
	if wanted == _built:
		return
	_built = wanted
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_lamps.clear()
	_style = STYLES[style_name()]
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var kit := MeshKit.new()
	match style_name():
		"hq_canvas_tent": _tent(kit, rng)
		"hq_toc": _operations_room(kit, rng)
		"hq_basement_bunker": _cellar(kit, rng)
		_: _planks(kit, rng)
	_map_table(kit)
	_radio_desk(kit, rng)
	_bunk(kit)
	_clutter(kit, rng)
	if _style["screens"]:
		_laptop(kit, Vector3(-3.05, 0.83, -1.02), 0.25)
		_laptop(kit, Vector3(1.95, 0.785, -3.30), -0.2)
	kit.instance(self, "Interior")
	_map_sheet()
	if EraLoader.has_drone_feed():
		var feed := DroneFeed.new()
		feed.name = "DroneFeed"
		feed.position = Vector3(-4.60, 1.72, -1.2)
		feed.rotation.y = PI * 0.5
		add_child(feed)
	_lamp(Vector3(0.0, 2.32, -1.1), 2.6, 7.0)
	_lamp(Vector3(-3.2, 1.32, -1.60), 0.9, 4.2)
	_lamp(Vector3(-3.7, 1.28, 3.25), 0.7, 4.0)

func _planks(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	_boards(kit, rng)
	for i in range(9):
		var y := 0.24 + i * 0.37
		for side in [-1.0, 1.0]:
			kit.box(Vector3(0.0, y, side * 3.83), Vector3(10.1, 0.35, 0.07), MeshKit.shade(MeshKit.PLANK, rng.randf_range(0.6, 0.95)))
		kit.box(Vector3(-4.83, y, 0.0), Vector3(0.07, 0.35, 7.7), MeshKit.shade(MeshKit.PLANK, rng.randf_range(0.6, 0.95)))
	for x in [-4.6, -2.3, 0.0, 2.3, 4.6]:
		for side in [-1.0, 1.0]:
			kit.tube(Vector3(x, 0, side * 3.68), Vector3(x, 3.1, side * 3.68), 0.12, 0.11, MeshKit.TIMBER, 8)
		kit.tube(Vector3(x, 2.98, -3.8), Vector3(x, 2.98, 3.8), 0.13, 0.13, MeshKit.TIMBER, 8)
	kit.box(Vector3(0, 3.09, 0), Vector3(10.1, 0.06, 7.8), MeshKit.shade(MeshKit.PLANK, 0.45))

func _boards(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	for i in range(34):
		kit.box(Vector3(-4.95 + i * 0.30, 0.03, 0.0), Vector3(0.285, 0.05, 7.7), MeshKit.shade(MeshKit.PLANK, rng.randf_range(0.50, 0.78)))

## Canvas over poles, sunk behind a sandbag wall, with duckboards on the ground.
func _tent(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	_boards(kit, rng)
	var cloth := Color(0.235, 0.225, 0.145, 0.97)
	for i in range(21): # hanging folds
		var x := -5.0 + i * 0.5
		for side in [-1.0, 1.0]:
			kit.box(Vector3(x, 1.95, side * (3.82 + 0.03 * (i % 2))), Vector3(0.52, 2.3, 0.04), MeshKit.shade(cloth, rng.randf_range(0.82, 1.05)), 0.05 * (1 if i % 2 else -1))
		kit.box(Vector3(x, 3.06, 0.0), Vector3(0.52, 0.04, 7.8), MeshKit.shade(cloth, rng.randf_range(0.70, 0.85)))
	for i in range(16):
		kit.box(Vector3(-4.82, 1.95, -3.75 + i * 0.5), Vector3(0.04, 2.3, 0.52), MeshKit.shade(cloth, rng.randf_range(0.82, 1.05)), 0.05 * (1 if i % 2 else -1))
	for side in [-1.0, 1.0]:
		kit.sandbags(Vector3(-4.7, 0.05, side * 3.72), Vector3(5.0, 0.05, side * 3.72), 5, rng)
	kit.sandbags(Vector3(-4.68, 0.05, -3.5), Vector3(-4.68, 0.05, 3.5), 5, rng)
	for x in [-4.55, -1.55, 1.55, 4.55]:
		for side in [-1.0, 1.0]:
			kit.tube(Vector3(x, 0, side * 3.52), Vector3(x, 3.0, side * 3.52), 0.032, 0.032, MeshKit.shade(MeshKit.STEEL, 1.8), 8)
		kit.tube(Vector3(x, 2.98, -3.6), Vector3(x, 2.98, 3.6), 0.030, 0.030, MeshKit.shade(MeshKit.STEEL, 1.8), 8)

## A plywood operations room: painted panels on a steel frame, cable trays, tube lights.
func _operations_room(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	kit.box(Vector3(0, 0.03, 0), Vector3(10.1, 0.05, 7.7), Color(0.115, 0.115, 0.12, 0.8))
	for i in range(9):
		var x := -4.45 + i * 1.22
		for side in [-1.0, 1.0]:
			kit.box(Vector3(x, 1.55, side * 3.82), Vector3(1.205, 3.0, 0.05), MeshKit.shade(PANEL, rng.randf_range(0.93, 1.0)))
	for i in range(7):
		kit.box(Vector3(-4.82, 1.55, -3.45 + i * 1.15), Vector3(0.05, 3.0, 1.135), MeshKit.shade(PANEL, rng.randf_range(0.93, 1.0)))
	kit.box(Vector3(0, 3.08, 0), Vector3(10.1, 0.05, 7.8), MeshKit.shade(PANEL, 0.75))
	for x in [-4.7, -2.4, 0.0, 2.4, 4.7]:
		kit.box(Vector3(x, 2.98, 0), Vector3(0.09, 0.13, 7.7), MeshKit.shade(MeshKit.STEEL, 2.2))
	kit.box(Vector3(0, 2.78, -3.60), Vector3(9.8, 0.05, 0.28), MeshKit.shade(MeshKit.STEEL, 2.0))
	for i in range(5):
		kit.tube(Vector3(-4.8, 2.83, -3.70 + i * 0.045), Vector3(4.9, 2.83 + rng.randf_range(-0.01, 0.02), -3.70 + i * 0.045), 0.014, 0.014, [MeshKit.DARK, Color(0.08, 0.14, 0.30, 0.6), Color(0.32, 0.30, 0.27, 0.6)][i % 3], 5)

## The cellar of a block of flats: cast concrete, pipes under the ceiling, a patched wall.
func _cellar(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	kit.box(Vector3(0, 0.03, 0), Vector3(10.1, 0.05, 7.7), MeshKit.shade(CONCRETE, 0.55))
	for i in range(5):
		var x := -4.05 + i * 2.05
		for row in range(3):
			for side in [-1.0, 1.0]:
				kit.box(Vector3(x, 0.52 + row * 1.03, side * 3.83), Vector3(2.03, 1.015, 0.06), MeshKit.shade(CONCRETE, rng.randf_range(0.74, 1.0)))
	for i in range(4):
		for row in range(3):
			kit.box(Vector3(-4.83, 0.52 + row * 1.03, -2.9 + i * 1.95), Vector3(0.06, 1.015, 1.93), MeshKit.shade(CONCRETE, rng.randf_range(0.74, 1.0)))
	kit.box(Vector3(0, 3.09, 0), Vector3(10.1, 0.06, 7.8), MeshKit.shade(CONCRETE, 0.62))
	for x in [-2.6, 2.6]:
		kit.box(Vector3(x, 2.90, 0), Vector3(0.36, 0.34, 7.7), MeshKit.shade(CONCRETE, 0.78))
	for z in [-3.45, -3.22]:
		kit.tube(Vector3(-4.8, 2.70, z), Vector3(4.9, 2.70, z), 0.055, 0.055, Color(0.20, 0.145, 0.105, 0.7), 10)
	kit.tube(Vector3(4.2, 2.70, -3.45), Vector3(4.2, 0.05, -3.45), 0.055, 0.055, Color(0.20, 0.145, 0.105, 0.7), 10)
	for i in range(6): # props under the beams
		kit.tube(Vector3(-2.6 if i < 3 else 2.6, 0.05, [-3.4, 0.9, 3.4][i % 3]), Vector3(-2.6 if i < 3 else 2.6, 2.74, [-3.4, 0.9, 3.4][i % 3]), 0.045, 0.045, Color(0.36, 0.13, 0.05, 0.7), 9)

func _laptop(kit: MeshKit, at: Vector3, yaw: float) -> void:
	kit.push_at(at, yaw)
	kit.box(Vector3(0, 0.012, 0), Vector3(0.36, 0.022, 0.25), LAPTOP)
	kit.box(Vector3(0, 0.024, -0.02), Vector3(0.30, 0.003, 0.11), MeshKit.shade(LAPTOP, 2.2))
	kit.push_at(Vector3(0, 0.125, -0.155), 0.0, -0.28)
	kit.box(Vector3.ZERO, Vector3(0.36, 0.235, 0.014), LAPTOP)
	kit.pop()
	kit.pop()
	var screen := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.325, 0.20)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = MapSheet.texture()
	mat.albedo_color = Color(0.55, 0.75, 0.72)
	quad.material = mat
	screen.mesh = quad
	screen.transform = Transform3D(Basis(Vector3.UP, yaw), at) * Transform3D(Basis(Vector3.RIGHT, -0.28), Vector3(0, 0.127, -0.145))
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(screen)

func _map_table(kit: MeshKit) -> void:
	kit.box(Vector3(0, 0.94, -1.2), Vector3(1.95, 0.07, 1.25), MeshKit.shade(MeshKit.PLANK, 0.85))
	for x in [-0.85, 0.85]:
		for z in [-1.70, -0.70]:
			kit.box(Vector3(x, 0.47, z), Vector3(0.09, 0.92, 0.09), MeshKit.TIMBER)
	kit.box(Vector3(0, 0.80, -1.2), Vector3(1.8, 0.10, 1.1), MeshKit.shade(MeshKit.TIMBER, 0.9))
	# Mug, pencils, dividers
	kit.tube(Vector3(0.80, 0.98, -0.75), Vector3(0.80, 1.08, -0.75), 0.045, 0.045, Color(0.35, 0.37, 0.35, 0.5), 10)
	kit.tube(Vector3(0.55, 0.99, -0.68), Vector3(0.70, 0.99, -0.72), 0.006, 0.006, Color(0.5, 0.12, 0.08, 0.6), 5)
	kit.tube(Vector3(0.52, 0.99, -0.72), Vector3(0.66, 0.99, -0.78), 0.006, 0.006, Color(0.10, 0.18, 0.42, 0.6), 5)

func _radio_desk(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	kit.box(Vector3(-3.4, 0.80, -1.2), Vector3(1.7, 0.06, 1.0), MeshKit.shade(MeshKit.PLANK, 0.8))
	for x in [-4.15, -2.65]:
		kit.box(Vector3(x, 0.39, -1.2), Vector3(0.07, 0.78, 0.9), MeshKit.shade(MeshKit.PLANK, 0.6))
	# Wireless set with dials and glowing panel
	kit.box(Vector3(-3.75, 1.09, -1.45), Vector3(0.78, 0.52, 0.40), MeshKit.OLIVE)
	kit.box(Vector3(-3.75, 1.09, -1.245), Vector3(0.70, 0.44, 0.02), MeshKit.shade(MeshKit.STEEL, 1.4))
	for i in range(8):
		var p := Vector3(-4.02 + (i % 4) * 0.18, 1.00 + (i / 4) * 0.18, -1.23)
		kit.tube(p, p + Vector3(0, 0, 0.03), 0.034 if i % 3 else 0.055, 0.03, MeshKit.DARK, 10)
	kit.box(Vector3(-3.56, 1.20, -1.232), Vector3(0.20, 0.10, 0.012), Color(0.62, 0.50, 0.25, 0.3))
	# Field telephone, message pads, headset
	kit.box(Vector3(-2.98, 0.94, -1.30), Vector3(0.30, 0.22, 0.20), MeshKit.shade(MeshKit.CANVAS, 0.65))
	kit.tube(Vector3(-3.11, 1.09, -1.30), Vector3(-2.85, 1.09, -1.30), 0.028, 0.028, MeshKit.DARK, 8)
	for i in range(4):
		kit.box(Vector3(-3.25 + i * 0.13, 0.836 + i * 0.003, -0.88 + rng.randf_range(-0.04, 0.04)), Vector3(0.18, 0.004, 0.25), MeshKit.PAPER, rng.randf_range(-0.5, 0.5))
	kit.crate(Vector3(-3.0, 0.03, -0.35), Vector3(0.42, 0.44, 0.42), 0.2)

func _bunk(kit: MeshKit) -> void:
	kit.box(Vector3(-3.4, 0.42, 2.9), Vector3(2.2, 0.08, 0.95), MeshKit.shade(MeshKit.PLANK, 0.7))
	for x in [-4.4, -2.4]:
		for z in [2.48, 3.32]:
			kit.box(Vector3(x, 0.40 if x > -4.0 else 0.55, z), Vector3(0.09, 0.80 if x > -4.0 else 1.1, 0.09), MeshKit.TIMBER)
	kit.box(Vector3(-3.4, 0.54, 2.9), Vector3(2.05, 0.18, 0.86), MeshKit.shade(MeshKit.CANVAS, 0.8))
	kit.box(Vector3(-3.05, 0.64, 2.9), Vector3(1.45, 0.07, 0.93), Color(0.24, 0.20, 0.145, 0.98))
	kit.box(Vector3(-2.72, 0.69, 2.9), Vector3(0.30, 0.06, 0.94), Color(0.33, 0.29, 0.22, 0.98))
	kit.ball(Vector3(-4.12, 0.68, 2.9), Vector3(0.24, 0.09, 0.33), Color(0.46, 0.44, 0.37, 0.98), 5, 10)
	kit.crate(Vector3(-2.0, 0.05, 3.2), Vector3(0.75, 0.42, 0.42), 0.0, MeshKit.OLIVE)

## Personnel desk under the shelf: in-tray, letters, roll book and a candle stub.
func _desk(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	kit.box(Vector3(1.4, 0.76, -3.36), Vector3(1.55, 0.05, 0.72), MeshKit.shade(MeshKit.PLANK, 0.85))
	for x in [0.70, 2.10]:
		for z in [-3.64, -3.08]:
			kit.box(Vector3(x, 0.38, z), Vector3(0.07, 0.76, 0.07), MeshKit.TIMBER)
	kit.box(Vector3(1.4, 0.64, -3.05), Vector3(1.30, 0.16, 0.03), MeshKit.shade(MeshKit.PLANK, 0.65))
	kit.box(Vector3(0.90, 0.81, -3.42), Vector3(0.34, 0.05, 0.26), MeshKit.shade(MeshKit.TIMBER, 1.3))
	for i in range(5):
		kit.box(Vector3(0.90 + rng.randf_range(-0.03, 0.03), 0.838 + i * 0.006, -3.42), Vector3(0.22, 0.004, 0.15), MeshKit.shade(MeshKit.PAPER, rng.randf_range(0.8, 1.05)), rng.randf_range(-0.25, 0.25))
	kit.box(Vector3(1.62, 0.80, -3.36), Vector3(0.40, 0.035, 0.28), Color(0.16, 0.085, 0.06, 0.8), 0.12)
	kit.box(Vector3(1.24, 0.788, -3.22), Vector3(0.21, 0.003, 0.29), MeshKit.PAPER, 0.2)
	kit.tube(Vector3(1.36, 0.795, -3.14), Vector3(1.44, 0.795, -3.28), 0.006, 0.006, MeshKit.DARK, 6)
	kit.tube(Vector3(1.96, 0.785, -3.48), Vector3(1.96, 0.86, -3.48), 0.02, 0.018, Color(0.74, 0.70, 0.58, 0.8), 8)
	kit.crate(Vector3(1.4, 0.05, -2.62), Vector3(0.42, 0.40, 0.42), 0.15)

func _clutter(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	_desk(kit, rng)
	# Shelf, rifle rack, stove, ammunition boxes
	for y in [1.35, 1.95]:
		kit.box(Vector3(1.4, y, -3.62), Vector3(1.9, 0.05, 0.30), MeshKit.shade(MeshKit.PLANK, 0.7))
	for i in range(9):
		kit.box(Vector3(0.62 + i * 0.19, 1.50 + (i % 2) * 0.60, -3.64), Vector3(0.12, rng.randf_range(0.18, 0.28), 0.20), [MeshKit.OLIVE, MeshKit.PAPER, MeshKit.CANVAS][i % 3], rng.randf_range(-0.1, 0.1))
	for i in range(3):
		kit.push_at(Vector3(3.0 + i * 0.24, 0.05, -3.50), 0.0, 0.16)
		kit.tube(Vector3(0, 0.72, 0), Vector3(0, 1.22, 0), 0.013, 0.011, MeshKit.STEEL, 6)
		kit.box(Vector3(0, 0.38, 0), Vector3(0.045, 0.74, 0.07), Color(0.23, 0.13, 0.07, 0.6))
		kit.pop()
	kit.tube(Vector3(3.6, 0.1, 3.0), Vector3(3.6, 0.85, 3.0), 0.27, 0.25, MeshKit.STEEL, 14)
	kit.tube(Vector3(3.6, 0.85, 3.0), Vector3(3.6, 3.1, 3.0), 0.07, 0.07, MeshKit.STEEL, 10)
	kit.box(Vector3(3.6, 0.38, 2.75), Vector3(0.20, 0.16, 0.02), Color(0.9, 0.35, 0.08, 0.5))
	for i in range(4):
		kit.crate(Vector3(1.2 + (i % 2) * 0.8, 0.05 + (i / 2) * 0.36, 3.35), Vector3(0.72, 0.36, 0.42), rng.randf_range(-0.05, 0.05), Color(0.23, 0.24, 0.14, 0.85))
	# Logistics board: a plank frame with pinned tally sheets
	kit.box(Vector3(1.15, 1.72, 3.75), Vector3(1.85, 1.12, 0.04), MeshKit.shade(MeshKit.PLANK, 0.55))
	for y in [1.15, 2.29]:
		kit.box(Vector3(1.15, y, 3.72), Vector3(1.95, 0.06, 0.05), MeshKit.shade(MeshKit.TIMBER, 0.9))
	for i in range(8):
		var at := Vector3(0.47 + (i % 4) * 0.45, 1.45 + (i / 4) * 0.52, 3.722)
		kit.box(at, Vector3(0.36, 0.44, 0.006), MeshKit.shade(MeshKit.PAPER, rng.randf_range(0.8, 1.0)))
		for k in range(6):
			kit.box(at + Vector3(0.0, 0.15 - k * 0.055, -0.005), Vector3(rng.randf_range(0.16, 0.28), 0.008, 0.002), MeshKit.shade(MeshKit.DARK, 1.6))
	# Coat and helmet on pegs, notices on the wall
	kit.box(Vector3(-0.8, 1.55, 3.70), Vector3(0.46, 1.0, 0.13), Color(0.19, 0.18, 0.12, 0.97), 0.0, 0.25)
	kit.ball(Vector3(-0.8, 2.12, 3.66), Vector3(0.15, 0.13, 0.17), MeshKit.OLIVE, 5, 10, 0.0, 95.0)
	for i in range(5):
		kit.box(Vector3(-1.9 + i * 0.36, 1.66 + (i % 2) * 0.12, -3.775), Vector3(0.24, 0.32, 0.005), MeshKit.shade(MeshKit.PAPER, rng.randf_range(0.8, 1.0)))

## The sheet on the table is the same map the player opens, drawn from the real terrain.
func _map_sheet() -> void:
	var sheet := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1.70, 1.05)
	_map_material = StandardMaterial3D.new()
	_map_material.albedo_texture = MapSheet.texture()
	_map_material.roughness = 0.95
	plane.material = _map_material
	sheet.mesh = plane
	sheet.position = Vector3(-0.02, 0.982, -1.2)
	sheet.rotation.y = 0.02
	add_child(sheet)

func _lamp(at: Vector3, energy: float, reach: float) -> void:
	if _style["electric"]:
		_bulb(at, energy, reach)
		return
	var kit := MeshKit.new()
	kit.tube(Vector3(0, 0.10, 0), Vector3(0, 0.17, 0), 0.045, 0.02, MeshKit.STEEL, 10)
	kit.tube(Vector3(0, -0.13, 0), Vector3(0, -0.08, 0), 0.06, 0.055, MeshKit.STEEL, 10)
	for i in range(4):
		var a := TAU * i / 4.0
		kit.tube(Vector3(cos(a) * 0.052, -0.09, sin(a) * 0.052), Vector3(cos(a) * 0.042, 0.11, sin(a) * 0.042), 0.004, 0.004, MeshKit.STEEL, 4, false)
	if at.y > 2.0:
		kit.tube(Vector3(0, 0.17, 0), Vector3(0, 2.95 - at.y, 0), 0.005, 0.005, MeshKit.STEEL, 4, false)
	kit.instance(self, "Lamp", at).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var flame := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = 0.028
	ball.height = 0.10
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(3.2, 1.9, 0.75)
	ball.material = mat
	flame.mesh = ball
	flame.position = at + Vector3(0, 0.01, 0)
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(flame)
	_light(at, energy, reach)

## A bare bulb on a flex, or a tube light in the operations room.
func _bulb(at: Vector3, energy: float, reach: float) -> void:
	var color: Color = _style["lamp"]
	var kit := MeshKit.new()
	var tube := style_name() == "hq_toc" and at.y > 2.0
	if at.y > 2.0:
		kit.tube(Vector3(0, 0.05, 0), Vector3(0, 3.0 - at.y, 0), 0.006, 0.006, MeshKit.DARK, 5, false)
	else:
		kit.tube(Vector3(0, -0.48, 0), Vector3(0, -0.46, 0), 0.075, 0.07, MeshKit.DARK, 12)
		kit.tube(Vector3(0, -0.46, 0), Vector3(0, 0.03, 0), 0.010, 0.010, MeshKit.DARK, 6)
	if tube:
		kit.box(Vector3(0, 0.05, 0), Vector3(1.30, 0.05, 0.20), Color(0.55, 0.55, 0.55, 0.6))
	else:
		kit.tube(Vector3(0, 0.08, 0), Vector3(0, 0.005, 0), 0.025, 0.13, MeshKit.shade(MeshKit.OLIVE, 0.8), 14, false)
	kit.instance(self, "Lamp", at).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var glow := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(color.r * 2.6, color.g * 2.6, color.b * 2.6)
	if tube:
		var bar := BoxMesh.new()
		bar.size = Vector3(1.22, 0.025, 0.11)
		bar.material = mat
		glow.mesh = bar
	else:
		var ball := SphereMesh.new()
		ball.radius = 0.032
		ball.height = 0.075
		ball.material = mat
		glow.mesh = ball
	glow.position = at + Vector3(0, 0.012, 0)
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glow)
	_light(at + Vector3(0, -0.05, 0), energy, reach)

func _light(at: Vector3, energy: float, reach: float) -> void:
	var light := OmniLight3D.new()
	light.light_color = _style["lamp"]
	light.light_energy = energy
	light.omni_range = reach
	light.omni_attenuation = 1.1
	light.shadow_enabled = at.y > 2.0
	light.position = at + Vector3(0, 0.02, 0)
	light.set_meta("energy", energy)
	add_child(light)
	_lamps.append(light)

func _process(delta: float) -> void:
	_time += delta
	var flicker := float(_style["flicker"])
	for i in range(_lamps.size()):
		var l := _lamps[i]
		l.light_energy = float(l.get_meta("energy")) * (1.0 + flicker * (0.05 * sin(_time * 7.0 + i * 2.0) + 0.035 * sin(_time * 17.3 + i)))
