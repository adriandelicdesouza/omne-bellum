class_name MachinesView
extends Node3D
## Draws what AirSim, ArmorSim and RoadBombs hold: aircraft in flight, armoured vehicles, their wrecks
## and marked bombs. It only follows the records; removing it changes nothing in the war (D10).

const EASE: float = 9.0

var fx: BattleFx
var _flights: Dictionary = {} # "kind:side" -> Node3D
var _armor: Dictionary = {} # side -> Node3D
var _wrecks: Node3D
var _wrecks_shown: int = -1
var _markers: Dictionary = {} # place -> node

func _ready() -> void:
	add_to_group("machines")
	_wrecks = Node3D.new()
	add_child(_wrecks)
	SectorSim.sector_reset.connect(clear)

func clear() -> void:
	for group in [_flights, _armor, _markers]:
		for node in group.values():
			node.queue_free()
		group.clear()
	_wrecks_shown = -1

func _part(parent: Node3D, mesh: Mesh, at: Vector3 = Vector3.ZERO, spins: String = "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	parent.add_child(mi)
	if not spins.is_empty():
		mi.set_meta("spins", spins)
	return mi

## Rain and snow settle on what stands on the ground, not on aircraft.
func _weathered(node: Node3D) -> void:
	for c in node.get_children():
		(c as MeshInstance3D).set_instance_shader_parameter("outdoors", 1.0)

func _process(delta: float) -> void:
	_show_flights(delta)
	_show_armor(delta)
	_show_bombs()

# ------------------------------------------------------------------ aircraft

func _show_flights(delta: float) -> void:
	var live: Dictionary = {}
	for f in SectorSim.air.flights:
		var key := "%s:%s" % [f["kind"], f["side"]]
		live[key] = true
		if not _flights.has(key):
			_flights[key] = _make_flight(f)
			add_child(_flights[key])
			_flights[key].global_position = f["pos"]
		var node: Node3D = _flights[key]
		var k := 1.0 - exp(-EASE * delta)
		var to: Vector3 = f["pos"]
		var moved := to - node.global_position
		node.global_position = to if moved.length() > 90.0 else node.global_position.lerp(to, k)
		var turn := angle_difference(node.rotation.y, float(f["yaw_rad"]))
		node.rotation.y += turn * (1.0 - exp(-2.5 * delta))
		node.rotation.z = lerpf(node.rotation.z, clampf(turn * 0.8, -0.5, 0.5), 1.0 - exp(-2.0 * delta))
		var speed := Vector2(moved.x, moved.z).length() * EASE
		node.rotation.x = lerpf(node.rotation.x, -clampf(speed * 0.012, 0.0, 0.28) if f["kind"] != "recon" or EraLoader.air("recon").get("kind", "") == "quad" else 0.0, 1.0 - exp(-2.0 * delta))
		for c in node.get_children():
			match String(c.get_meta("spins", "")):
				"up": c.rotate_object_local(Vector3.UP, delta * 41.0)
				"side": c.rotate_object_local(Vector3.UP, delta * 57.0)
				"nose": c.rotate_object_local(Vector3.BACK, delta * 57.0)
	for key in _flights.keys():
		if not live.has(key):
			_flights[key].queue_free()
			_flights.erase(key)

func _make_flight(f: Dictionary) -> Node3D:
	var node := Node3D.new()
	node.name = "%s_%s" % [f["kind"], f["side"]]
	if f["kind"] == "lift":
		_part(node, MachineMeshes.helicopter())
		_part(node, MachineMeshes.baked_part("helicopter", "rotor"), BakedModel.of("helicopter").pivot("rotor"), "up")
		_part(node, MachineMeshes.rotor(1.05, 0.16, 4), Vector3(0.24, 3.05, 7.30), "side").rotation.z = PI * 0.5
	elif f["kind"] == "strike" or EraLoader.air("recon").get("kind", "") == "quad":
		_part(node, MachineMeshes.quad(f["kind"] == "strike"))
		for at in MachineMeshes.quad_rotors():
			_part(node, MachineMeshes.rotor(0.130, 0.018), at, "up")
	else:
		var slim := bool(EraLoader.air("recon").get("sees_at_night", false))
		_part(node, MachineMeshes.plane(slim))
		if slim:
			_part(node, MachineMeshes.rotor(0.85, 0.11, 3), Vector3(0, 0.52, 2.50), "side").rotation.x = PI * 0.5
		else:
			_part(node, MachineMeshes.baked_part("light_plane", "propeller"), BakedModel.of("light_plane").pivot("propeller"), "nose")
	return node

# ------------------------------------------------------------------ armour

func _show_armor(delta: float) -> void:
	for side in ArmorSim.SIDES:
		var v := SectorSim.armor.vehicle_of(side)
		if v.is_empty():
			if _armor.has(side):
				_armor[side].queue_free()
				_armor.erase(side)
			continue
		if not _armor.has(side):
			_armor[side] = _make_armor(side)
			add_child(_armor[side])
			_armor[side].global_position = v["pos"]
			_armor[side].set_meta("yaw", float(v["yaw_rad"]))
		var node: Node3D = _armor[side]
		var yaw := lerp_angle(float(node.get_meta("yaw")), float(v["yaw_rad"]), 1.0 - exp(-2.2 * delta))
		node.set_meta("yaw", yaw)
		var p: Vector3 = v["pos"] if node.global_position.distance_to(v["pos"]) > 25.0 else node.global_position.lerp(v["pos"], 1.0 - exp(-6.0 * delta))
		p.y = SectorSim.terrain.height_at(p.x, p.z)
		node.global_transform = _lying(p, yaw)
		var turret: Node3D = node.get_node("Turret")
		var idle: bool = SectorSim.sector_time - float(v.get("fired_at", -999.0)) > 14.0
		turret.rotation.y = lerp_angle(turret.rotation.y, (float(v["yaw_rad"]) if idle else float(v["aim_rad"])) - yaw, 1.0 - exp(-3.0 * delta))
	if _wrecks_shown != SectorSim.armor.wrecks.size():
		_build_wrecks()

func _lying(p: Vector3, yaw: float) -> Transform3D:
	var n := SectorSim.terrain.normal_at(p.x, p.z, 2.0)
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	fwd = (fwd - n * fwd.dot(n)).normalized()
	return Transform3D(Basis(fwd.cross(n).normalized(), n, -fwd), p)

func _make_armor(side: String) -> Node3D:
	var node := Node3D.new()
	node.name = "Armor_" + side
	var tracked := bool(EraLoader.armor().get("tracked", true))
	var paint := MachineMeshes.paint(side)
	_part(node, MachineMeshes.hull(tracked, paint))
	var turret := _part(node, MachineMeshes.turret(tracked, paint), Vector3(0, MachineMeshes.turret_height(tracked), 0.15 if tracked else 0.35))
	turret.name = "Turret"
	_weathered(node)
	return node

func _build_wrecks() -> void:
	var fresh := _wrecks_shown >= 0 and SectorSim.armor.wrecks.size() > _wrecks_shown
	_wrecks_shown = SectorSim.armor.wrecks.size()
	for c in _wrecks.get_children():
		c.queue_free()
	var burnt := Color(0.060, 0.045, 0.036, 0.95)
	for w in SectorSim.armor.wrecks:
		var node := Node3D.new()
		_wrecks.add_child(node)
		var tracked := bool(w["tracked"])
		_part(node, MachineMeshes.hull(tracked, burnt))
		var turret := _part(node, MachineMeshes.turret(tracked, burnt), Vector3(0.18, MachineMeshes.turret_height(tracked) - 0.05, 0.3))
		turret.rotation = Vector3(0.10, 1.9, 0.07)
		_weathered(node)
		var p: Vector3 = w["pos"]
		p.y = SectorSim.terrain.height_at(p.x, p.z) - 0.12
		node.global_transform = _lying(p, float(w["yaw_rad"]))
	if fresh and fx != null:
		fx.burn((SectorSim.armor.wrecks.back()["pos"] as Vector3) + Vector3(0, 1.6, 0))

# ------------------------------------------------------------------ bombs the engineers have marked

func _show_bombs() -> void:
	var live: Dictionary = {}
	for b in SectorSim.bombs.bombs:
		if not b["found"]:
			continue
		live[b["p"]] = true
		if not _markers.has(b["p"]):
			var p: Vector2 = b["p"]
			_markers[b["p"]] = _part(self, MachineMeshes.bomb_marker(), Vector3(p.x, SectorSim.terrain.height_at(p.x, p.y), p.y))
	for p in _markers.keys():
		if not live.has(p):
			_markers[p].queue_free()
			_markers.erase(p)

# ------------------------------------------------------------------ for the sounds

## Distance from a point to the nearest flight of these kinds, or INF.
static func nearest_flight(from: Vector3, kinds: Array) -> float:
	var best := INF
	for f in SectorSim.air.flights:
		if kinds.has(f["kind"]):
			best = minf(best, from.distance_to(f["pos"]))
	return best
