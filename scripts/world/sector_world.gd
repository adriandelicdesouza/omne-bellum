class_name SectorWorld
extends Node3D
## Root of everything visible in the sector (D10). It only draws SectorSim records and SectorTerrain;
## deleting this node would not change the war.

@export var sky_path: NodePath

var terrain_view: TerrainView
var vegetation: VegetationView
var structures: StructuresView
var soldiers: SoldiersView
var fx: BattleFx
var works: WorksView

func _ready() -> void:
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
	works = WorksView.new()
	works.name = "Works"
	add_child(works)
	soldiers = SoldiersView.new()
	soldiers.name = "Soldiers"
	add_child(soldiers)
	fx = BattleFx.new()
	fx.name = "BattleFx"
	fx.add_to_group("battle_fx")
	add_child(fx)
	var sky := get_node_or_null(sky_path) as SkyWeather
	if sky != null:
		sky.weather_changed.connect(_on_weather_changed)
		_on_weather_changed(sky.wind, sky.wetness)

func _on_weather_changed(wind: float, wetness: float) -> void:
	terrain_view.set_wetness(wetness)
	vegetation.set_weather(wind, wetness)
	MeshKit.material().set_shader_parameter("wetness", wetness)
