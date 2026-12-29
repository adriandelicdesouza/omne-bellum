class_name SectorWorld
extends Node3D
## Root of everything visible in the sector (D10). It only draws SectorSim records and SectorTerrain;
## deleting this node would not change the war.

@export var sky_path: NodePath

var terrain_view: TerrainView
var vegetation: VegetationView
var structures: StructuresView
var country: CountryView
var soldiers: SoldiersView
var fx: BattleFx
var works: WorksView
var camp: BaseView
var machines: MachinesView
var convoy: Dictionary = {} # entity id -> VehicleView of a lorry passing through

var _built: String = ""
var _weather: Vector2 = Vector2(0.3, 0.0)

func _ready() -> void:
	_build_ground()
	works = WorksView.new()
	works.name = "Works"
	add_child(works)
	camp = BaseView.new()
	camp.name = "Camp"
	add_child(camp)
	soldiers = SoldiersView.new()
	soldiers.name = "Soldiers"
	add_child(soldiers)
	fx = BattleFx.new()
	fx.name = "BattleFx"
	fx.add_to_group("battle_fx")
	add_child(fx)
	machines = MachinesView.new()
	machines.name = "Machines"
	machines.fx = fx
	add_child(machines)
	var sky := get_node_or_null(sky_path) as SkyWeather
	if sky != null:
		sky.weather_changed.connect(_on_weather_changed)
		_on_weather_changed(sky.wind, sky.wetness)
	SectorSim.sector_changed.connect(func(_id: String) -> void: rebuild())
	SectorSim.vehicle_joined.connect(_on_vehicle_joined)
	SectorSim.vehicle_left.connect(_on_vehicle_left)
	SectorSim.sector_reset.connect(_sync_vehicles)
	_sync_vehicles()

## Lorries and guns beyond the two that stand in the yard from the start.
func _sync_vehicles() -> void:
	for id in convoy.keys():
		if not SectorSim.entities.has(id):
			_on_vehicle_left(id)
	for ent in SectorSim.entities.values():
		if ent["kind"] in ["truck", "artillery"] and not (ent["id"] in ["logi_truck_1", "gun_105mm_1"]):
			_on_vehicle_joined(ent["id"])

func _build_ground() -> void:
	_built = SectorLayout.ID
	terrain_view = TerrainView.new()
	terrain_view.name = "Terrain"
	add_child(terrain_view)
	vegetation = VegetationView.new()
	vegetation.name = "Vegetation"
	add_child(vegetation)
	vegetation.build(terrain_view)
	structures = StructuresView.new()
	structures.name = "Structures"
	add_child(structures)
	structures.build()
	country = CountryView.new()
	country.name = "Country"
	add_child(country)
	country.build()
	LandLook.dress(MeshKit.material())
	LandLook.dress(MeshKit.outdoor_material())
	_let_snow_settle(structures)
	_let_snow_settle(country)

## Headquarters has moved: another sector's ground, fields and buildings. Takes a second, or about
## three in a generated country, so the HUD does it behind a black screen.
func rebuild() -> void:
	fx.clear()
	for id in convoy.keys():
		_on_vehicle_left(id)
	_sync_vehicles()
	if _built == SectorLayout.ID:
		return
	MapSheet.prepare() # painted on a worker thread while the ground is built here
	for old in [terrain_view, vegetation, structures, country]:
		remove_child(old)
		old.queue_free()
	_build_ground()
	_on_weather_changed(_weather.x, _weather.y)

func _on_vehicle_joined(id: String) -> void:
	if convoy.has(id):
		return
	var view := VehicleView.new()
	view.entity_id = id
	view.name = id
	var ent := SectorSim.get_entity(id)
	if ent.has("home"): # ours to keep, so it can be boarded like the first ones
		var truck: bool = ent["kind"] == "truck"
		var body: Node3D = load("res://scenes/vehicle_body.tscn").instantiate()
		body.entity_id = id
		body.prompt_verb = "Board" if truck else "Man"
		body.display_label = ent["display_name"]
		if not truck:
			body.get_node("Collision").shape.size = Vector3(2.0, 1.6, 3.4) # as the first gun's in main.tscn
		view.add_child(body)
		view.body_path = NodePath("Body")
	add_child(view)
	_let_snow_settle(view)
	convoy[id] = view

func _on_vehicle_left(id: String) -> void:
	if convoy.has(id):
		convoy[id].queue_free()
		convoy.erase(id)

func _on_weather_changed(wind: float, wetness: float) -> void:
	_weather = Vector2(wind, wetness)
	terrain_view.set_wetness(wetness)
	vegetation.set_weather(wind, wetness)
	country.set_weather(wind, wetness)
	for mat in [MeshKit.material(), MeshKit.outdoor_material()]:
		mat.set_shader_parameter("wetness", wetness)
		LandLook.season(mat)

static func _let_snow_settle(root: Node) -> void:
	for node in root.find_children("*", "GeometryInstance3D", true, false):
		(node as GeometryInstance3D).set_instance_shader_parameter("outdoors", 1.0)
