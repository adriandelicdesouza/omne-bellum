class_name PictureDetail
extends RefCounted
## How much work the graphics card gets. The player picks a level, or leaves it to the kind of
## graphics chip in the PC. Only looks change: what blocks sight and fire is the same on every level.
## Views in the group "picture_detail" take their share through set_detail(look).

enum Level { AUTO, LOW, MEDIUM, HIGH }

# assumption: levels are set by eye and by triangle count, to be tuned with more measurements
const LOOKS: Dictionary = {
	Level.LOW: {"msaa": Viewport.MSAA_DISABLED, "fxaa": true, "scale": 0.7, "ssao": false, "grass": 0.25, "plants_m": 150.0, "shadow_map": 2048, "shadow_m": 80.0, "splits": DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS},
	Level.MEDIUM: {"msaa": Viewport.MSAA_2X, "fxaa": false, "scale": 0.85, "ssao": false, "grass": 0.5, "plants_m": 240.0, "shadow_map": 2048, "shadow_m": 110.0, "splits": DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS},
	Level.HIGH: {"msaa": Viewport.MSAA_4X, "fxaa": false, "scale": 1.0, "ssao": true, "grass": 1.0, "plants_m": 420.0, "shadow_map": 4096, "shadow_m": 170.0, "splits": DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS}
}

const BUILT_IN: Array[String] = ["Adreno", "UHD Graphics", "HD Graphics", "Iris", "Radeon(TM) Graphics", "Radeon Graphics", "Vega 8", "Mali"]
const NAMES: Dictionary = {Level.LOW: "low", Level.MEDIUM: "medium", Level.HIGH: "high"}

static func level() -> Level:
	var chosen := int(UserSettings.values["detail"])
	return suggested() if chosen == Level.AUTO else chosen as Level

static func suggested() -> Level:
	return for_adapter(RenderingServer.get_video_adapter_type(), RenderingServer.get_video_adapter_name())

## The driver does not always say that a chip is built in (Direct3D 12 on a Snapdragon X seems not to),
## so names that only built-in graphics carry count too.
static func for_adapter(kind: RenderingDevice.DeviceType, called: String = "") -> Level:
	for part in BUILT_IN:
		if called.containsn(part):
			return Level.MEDIUM
	match kind:
		RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
			return Level.MEDIUM
		RenderingDevice.DEVICE_TYPE_CPU:
			return Level.LOW
	return Level.HIGH

static func look() -> Dictionary:
	return LOOKS[level()]

static func apply(view: Viewport) -> void:
	var now := look()
	view.msaa_3d = now["msaa"]
	view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if now["fxaa"] else Viewport.SCREEN_SPACE_AA_DISABLED
	view.scaling_3d_scale = now["scale"]
	RenderingServer.directional_shadow_atlas_set_size(now["shadow_map"], true)
	view.get_tree().call_group("picture_detail", "set_detail", now)
