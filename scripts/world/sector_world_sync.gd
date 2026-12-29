class_name SectorWorldSync
extends Node3D
## Materializes and synchronizes Tier 1 3D nodes from SectorSim records (D10, D15, D17):
## Backline & Forward Depots, Logi Truck + visible cargo crates, 105mm Howitzer traverse,
## blueprint/excavated trenches, and persistent artillery shell craters.

@export var logi_truck_path: NodePath
@export var field_gun_path: NodePath

var _truck_node: Node3D
var _gun_node: Node3D
var _cargo_box: CSGBox3D
var _trench_nodes: Dictionary = {}
var _mat_earth: StandardMaterial3D
var _mat_timber: StandardMaterial3D
var _mat_crate: StandardMaterial3D
var _mat_blueprint: StandardMaterial3D
var _mat_crater: StandardMaterial3D

func _ready() -> void:
	_truck_node = get_node_or_null(logi_truck_path) as Node3D
	_gun_node = get_node_or_null(field_gun_path) as Node3D
	_init_materials()
	_spawn_depots()
	_attach_truck_cargo_visual()

	SectorSim.trench_updated.connect(_on_trench_updated)
	SectorSim.crater_added.connect(_on_crater_added)

	for tid in SectorSim.trenches.keys():
		_on_trench_updated(tid, SectorSim.trenches[tid])
	for cr in SectorSim.craters:
		_on_crater_added(cr)

func _init_materials() -> void:
	_mat_earth = StandardMaterial3D.new()
	_mat_earth.albedo_color = Color(0.19, 0.17, 0.13, 1.0)
	_mat_earth.roughness = 0.96

	_mat_timber = StandardMaterial3D.new()
	_mat_timber.albedo_color = Color(0.28, 0.21, 0.14, 1.0)
	_mat_timber.roughness = 0.92

	_mat_crate = StandardMaterial3D.new()
	_mat_crate.albedo_color = Color(0.32, 0.35, 0.22, 1.0)
	_mat_crate.roughness = 0.86

	_mat_blueprint = StandardMaterial3D.new()
	_mat_blueprint.albedo_color = Color(0.72, 0.68, 0.50, 1.0)
	_mat_blueprint.roughness = 0.9

	_mat_crater = StandardMaterial3D.new()
	_mat_crater.albedo_color = Color(0.13, 0.12, 0.10, 1.0)
	_mat_crater.roughness = 0.98

func _spawn_depots() -> void:
	_build_depot_pad("BacklineDepot", SectorSim.BACKLINE_DEPOT_POS, Color(0.29, 0.33, 0.22, 1.0))
	_build_depot_pad("ForwardDepot", SectorSim.FORWARD_DEPOT_POS, Color(0.34, 0.31, 0.21, 1.0))

func _build_depot_pad(depot_name: String, world_pos: Vector3, tint: Color) -> void:
	var root_node := Node3D.new()
	root_node.name = depot_name
	root_node.position = Vector3(world_pos.x, 0.0, world_pos.z)

	var pallet := CSGBox3D.new()
	pallet.size = Vector3(4.2, 0.2, 3.2)
	pallet.position = Vector3(0.0, 0.1, 0.0)
	pallet.material = _mat_timber
	root_node.add_child(pallet)

	var crate_mat := StandardMaterial3D.new()
	crate_mat.albedo_color = tint
	crate_mat.roughness = 0.88

	var stack := CSGBox3D.new()
	stack.size = Vector3(2.8, 1.1, 1.8)
	stack.position = Vector3(0.0, 0.75, 0.0)
	stack.material = crate_mat
	root_node.add_child(stack)

	add_child(root_node)

func _attach_truck_cargo_visual() -> void:
	if _truck_node == null:
		return
	_cargo_box = CSGBox3D.new()
	_cargo_box.name = "CargoCrates"
	_cargo_box.size = Vector3(1.8, 0.75, 2.4)
	_cargo_box.position = Vector3(0.0, 0.85, 0.9)
	_cargo_box.material = _mat_crate
	_cargo_box.visible = false
	_truck_node.add_child(_cargo_box)

func _process(_delta: float) -> void:
	if _truck_node != null and SectorSim.entities.has("logi_truck_1"):
		var tr: Dictionary = SectorSim.entities["logi_truck_1"]
		if not SectorSim.is_player_controlling("logi_truck_1"):
			_truck_node.global_position = tr.get("pos", _truck_node.global_position)
			_truck_node.rotation.y = float(tr.get("yaw_rad", _truck_node.rotation.y))
		if _cargo_box != null:
			_cargo_box.visible = int(tr.get("cargo_crates", 0)) > 0

	if _gun_node != null and SectorSim.entities.has("gun_105mm_1"):
		var gn: Dictionary = SectorSim.entities["gun_105mm_1"]
		# Rotate gun carriage to face compass bearing (0 deg = -Z North, 90 deg = +X East)
		var az_deg := float(gn.get("azimuth_deg", 85.0))
		_gun_node.rotation.y = -deg_to_rad(az_deg)

func _on_trench_updated(trench_id: String, bp: Dictionary) -> void:
	var holder: Node3D
	if _trench_nodes.has(trench_id):
		holder = _trench_nodes[trench_id]
	else:
		holder = Node3D.new()
		holder.name = "Trench_" + trench_id
		holder.position = bp.get("center", Vector3.ZERO)
		add_child(holder)
		_trench_nodes[trench_id] = holder

	for child in holder.get_children():
		child.queue_free()

	var length_m := float(bp.get("length_m", 10.0))
	var done := bool(bp.get("excavated", false))

	if not done:
		# Staked grease-pencil blueprint strip before excavation finishes
		var tape := CSGBox3D.new()
		tape.size = Vector3(1.4, 0.12, length_m)
		tape.position = Vector3(0.0, 0.06, 0.0)
		tape.material = _mat_blueprint
		holder.add_child(tape)
		return

	# Excavated trench parapet, recessed duckboard floor, and timber revetment
	var floor_board := CSGBox3D.new()
	floor_board.size = Vector3(1.5, 0.12, length_m)
	floor_board.position = Vector3(0.0, 0.06, 0.0)
	floor_board.material = _mat_timber
	holder.add_child(floor_board)

	var east_parapet := CSGBox3D.new()
	east_parapet.size = Vector3(0.85, 1.05, length_m)
	east_parapet.position = Vector3(1.15, 0.52, 0.0)
	east_parapet.material = _mat_earth
	holder.add_child(east_parapet)

	var west_revetment := CSGBox3D.new()
	west_revetment.size = Vector3(0.55, 0.78, length_m)
	west_revetment.position = Vector3(-0.95, 0.39, 0.0)
	west_revetment.material = _mat_timber
	holder.add_child(west_revetment)

func _on_crater_added(crater: Dictionary) -> void:
	var pos: Vector3 = crater.get("pos", Vector3.ZERO)
	var rad := float(crater.get("radius_m", 2.4))
	var rim := CSGCylinder3D.new()
	rim.radius = rad
	rim.height = 0.28
	rim.sides = 14
	rim.position = Vector3(pos.x, 0.12, pos.z)
	rim.material = _mat_crater
	add_child(rim)
