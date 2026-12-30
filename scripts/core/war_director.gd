extends Node
## Master Simulation Coordinator for Omne Bellum (A3, A4, A5, D3, D4, D5, D7, D10, D11, D12, D14, D20, D21).
## Unites HexWorld, VoxelWorldData, LogisticsEconomy, BaseBuilder, DeploymentManager, VehicleRegistry,
## Stockpiles, SoldierLoadout, AudioAcoustics, and SqliteFile into one authoritative scripts/core/ autoload.
## Strictly obeys D21: depends ONLY on scripts/core/ classes and autoloads (zero ai/hq/world/player/ui refs).

signal campaign_started(config: Dictionary)
signal active_hex_changed(coord: Vector2i)
signal possession_changed(kind: String, entity_id: String, seat_idx: int)
signal radio_message(entry: Dictionary)
signal projectile_fired(event: Dictionary)
signal explosion_occurred(pos: Vector3, radius_m: float, faction: String)
signal campaign_ended(status: Dictionary)

const COUNTRY_TICK_SEC: float = 1.0
const SERIALIZATION_VERSION: int = 1
const SAVE_SCHEMA_VERSION: int = 1
const MAX_RADIO_LOG: int = 120
const REAL_SEC_PER_GAME_HOUR: float = 180.0 # assumption: 1 game hour = 180 simulated seconds at 1.0x
const AUTO_CONVOY_INTERVAL_SEC: float = 30.0 # assumption: standing-order convoy sweep cadence in sim seconds
const PLAYER_ACTOR_ID: String = "player_commander"
const DEFAULT_SAVE_DIR: String = "user://saves_v1"

# assumption: ray/blast interaction radii in meters for core combat resolution
const SOLDIER_HIT_RADIUS_M: float = 0.65
const SOLDIER_CENTER_Y_OFFSET_M: float = 0.95
const VEHICLE_HIT_RADIUS_M: float = 2.60
const VEHICLE_CENTER_Y_OFFSET_M: float = 1.30
const DEFAULT_HARVEST_RANGE_M: float = 35.0
const VOXEL_RAY_STEP_M: float = 1.50

var save_dir: String = DEFAULT_SAVE_DIR ## Overridable for isolated save tests.

var campaign_active: bool = false
var config: Dictionary = {}
var player_faction: String = "west"
var enemy_faction: String = "east"
var hex_world: HexWorld = null
var voxel_world: VoxelWorldData = null
var economy: LogisticsEconomy = null
var base_builder: BaseBuilder = null
var deployment: DeploymentManager = null
var vehicles: VehicleRegistry = null
var country: CountryWar = null ## The country level. Null in the older "front" opening, which starts in mid-war.
var stockpiles: Dictionary = {} ## struct_id: String -> Stockpile
var hex_voxel_edits: Dictionary = {} ## coord_key ("q,r"): String -> serialized VoxelWorldData Dict
var radio_log: Array[Dictionary] = []
var sim_clock_sec: float = 0.0
var day_time_hours: float = 7.5
var weather_rain: float = 0.15
var weather_fog: float = 0.18
var possessed_kind: String = "commander" ## "commander", "soldier", "vehicle"
var possessed_id: String = ""
var possessed_seat_idx: int = -1
var player_loadout: SoldierLoadout = SoldierLoadout.new()

var _radio_seq: int = 1
var _convoy_dispatch_accum: float = 0.0
var _campaign_ended_emitted: bool = false
var _last_victory_status: Dictionary = {}
var _country_accum: float = 0.0
var _commander_pos: Vector3 = Vector3.ZERO


# ==============================================================================
# Campaign Bootstrap (A3: Zero Premade Battles)
# ==============================================================================

func start_new_campaign(world_config: Dictionary = {}) -> Dictionary:
	var cfg: Dictionary = _normalize_campaign_config(world_config)
	config = cfg.duplicate(true)
	player_faction = String(cfg["player_faction"])
	enemy_faction = String(cfg["enemy_faction"])

	_apply_campaign_toggles(cfg)
	_apply_era_pack(String(cfg["era_id"]))

	hex_world = HexWorld.new(cfg)
	var start_hex: Vector2i = _choose_starting_hex(player_faction)
	hex_world.set_active_hex(start_hex)

	stockpiles.clear()
	hex_voxel_edits.clear()
	radio_log.clear()
	sim_clock_sec = 0.0
	day_time_hours = 7.5
	_radio_seq = 1
	_convoy_dispatch_accum = 0.0
	_campaign_ended_emitted = false
	_last_victory_status = {}
	possessed_kind = "commander"
	possessed_id = ""
	possessed_seat_idx = -1

	voxel_world = _build_voxel_world_for_hex(start_hex)
	economy = LogisticsEconomy.new()
	base_builder = BaseBuilder.new()
	base_builder.bind_voxel_world(voxel_world, start_hex)
	deployment = DeploymentManager.new()
	vehicles = VehicleRegistry.new()
	_bind_vehicle_signals()

	_update_weather_for_state()
	country = null
	if String(cfg["opening"]) == "quiet":
		return _open_quietly(start_hex)

	# Bootstrap active hex facilities, stockpiles, resource fields, vehicles & starter guard.
	var player_structs: Array[String] = _bootstrap_player_base(start_hex)
	var enemy_structs: Array[String] = _bootstrap_enemy_base(start_hex)
	_bootstrap_active_hex_fields(start_hex)
	var player_vehicles: Array[String] = _bootstrap_player_vehicles(start_hex)
	_bootstrap_enemy_vehicles(start_hex)
	_bootstrap_backline_economy(start_hex)

	# Equip Commander's field loadout cleanly from the primary Armory stockpile.
	player_loadout = SoldierLoadout.new()
	var armory_sp: Stockpile = get_primary_armory_stockpile(player_faction)
	if armory_sp != null:
		_equip_commander_loadout(armory_sp)

	# Optional small 4-man starter guard squad (zero pre-handed armies).
	var starter_squad_id: String = ""
	if bool(cfg.get("starter_guard", true)) and armory_sp != null:
		var guard_pos := Vector3(18.0, voxel_world.surface_y(18.0, 0.0), 0.0)
		var guard_kits: Array[String] = ["rifleman", "rifleman", "auto_rifleman", "combat_engineer"]
		var dep_res: Dictionary = deployment.deploy_squad(
			player_faction, start_hex, guard_pos, armory_sp, "HQ Guard", "infantry", guard_kits
		)
		if bool(dep_res.get("ok", false)):
			starter_squad_id = String(dep_res["squad_id"])

	# Deploy small enemy outpost picket on the opposite flank of the active hex.
	var enemy_armory_sp: Stockpile = get_primary_armory_stockpile(enemy_faction)
	if enemy_armory_sp != null:
		var enemy_pos := Vector3(318.0, voxel_world.surface_y(318.0, 6.0), 6.0)
		var enemy_kits: Array[String] = ["rifleman", "rifleman", "auto_rifleman", "at_specialist"]
		deployment.deploy_squad(
			enemy_faction, start_hex, enemy_pos, enemy_armory_sp, "Outpost Picket", "infantry", enemy_kits
		)

	_commander_pos = Vector3(-16.0, voxel_world.surface_y(-16.0, 0.0), 0.0)
	hex_voxel_edits[HexMath.coord_key(start_hex)] = voxel_world.serialize()
	campaign_active = true

	possess_commander()
	active_hex_changed.emit(start_hex)
	campaign_started.emit(config.duplicate(true))

	var reg: Dictionary = hex_world.get_region(start_hex)
	var sector_name: String = String(reg.get("name", HexMath.coord_key(start_hex)))
	push_radio(
		"HQ Operations",
		"Morning sitrep: Forward command established at %s (%s). Depot, Armory, Refinery, Factory, and Garage online." % [sector_name, HexMath.coord_key(start_hex)],
		"high",
		start_hex
	)

	return {
		"ok": true,
		"seed": int(cfg["seed"]),
		"active_hex": start_hex,
		"active_hex_name": sector_name,
		"player_faction": player_faction,
		"enemy_faction": enemy_faction,
		"player_structures": player_structs,
		"enemy_structures": enemy_structs,
		"player_vehicles": player_vehicles,
		"starter_squad_id": starter_squad_id,
		"config": config.duplicate(true),
	}


## One home town each, no soldiers and no front. The country level runs everything from here.
func _open_quietly(home: Vector2i) -> Dictionary:
	player_loadout = SoldierLoadout.new()
	_bind_country(CountryWar.new())
	country.begin()
	_commander_pos = Vector3(0.0, voxel_world.surface_y(0.0, 0.0), 0.0)
	hex_voxel_edits[HexMath.coord_key(home)] = voxel_world.serialize()
	campaign_active = true
	possess_commander()
	active_hex_changed.emit(home)
	campaign_started.emit(config.duplicate(true))
	var place: String = hex_world.get_region(home)["name"]
	push_radio("Quartermaster", "%s is ours, and so far nothing else is. We have some materials and %d trucks." % [place, CountryWar.START_TRUCKS], "normal", home)
	return {
		"ok": true, "seed": int(config["seed"]), "active_hex": home, "active_hex_name": place,
		"player_faction": player_faction, "enemy_faction": enemy_faction, "config": config.duplicate(true),
	}


func _bind_country(war: CountryWar) -> void:
	_country_accum = 0.0
	country = war
	country.bind(hex_world, economy, base_builder, deployment, vehicles)
	economy.convoy_delivered.connect(country.on_convoy_delivered)
	country.report.connect(_on_country_report)


## Only the player's own side talks on the player's radio (D12).
func _on_country_report(faction: String, text: String, priority: String, coord: Vector2i) -> void:
	if faction == player_faction:
		push_radio("Headquarters", text, priority, coord)


# ==============================================================================
# Hex Travel & Per-Hex Voxel Persistence
# ==============================================================================

func relocate_active_hex(coord: Vector2i) -> Dictionary:
	if not campaign_active or hex_world == null:
		return {"ok": false, "coord": Vector2i.ZERO, "changed": false, "reason": "No active campaign."}
	if not hex_world.has_hex(coord):
		return {"ok": false, "coord": hex_world.active_hex, "changed": false, "reason": "Unknown hex coordinate."}
	var target_reg: Dictionary = hex_world.get_region(coord)
	if bool(target_reg.get("is_water", true)):
		return {"ok": false, "coord": hex_world.active_hex, "changed": false, "reason": "Cannot relocate HQ into open water."}

	var prev_coord: Vector2i = hex_world.active_hex
	if voxel_world != null:
		hex_voxel_edits[HexMath.coord_key(prev_coord)] = voxel_world.serialize()

	if coord == prev_coord:
		return {
			"ok": true,
			"coord": coord,
			"previous_coord": prev_coord,
			"name": String(target_reg.get("name", "")),
			"biome": voxel_world.biome if voxel_world != null else "temperate",
			"changed": false,
			"reason": "",
		}

	if possessed_kind != "commander":
		possess_commander()

	hex_world.set_active_hex(coord)

	var dest_key: String = HexMath.coord_key(coord)
	var next_voxel: VoxelWorldData
	if hex_voxel_edits.has(dest_key) and hex_voxel_edits[dest_key] is Dictionary:
		next_voxel = VoxelWorldData.new()
		next_voxel.deserialize(hex_voxel_edits[dest_key] as Dictionary)
	else:
		next_voxel = _build_voxel_world_for_hex(coord)
		hex_voxel_edits[dest_key] = next_voxel.serialize()

	voxel_world = next_voxel
	if base_builder != null:
		base_builder.bind_voxel_world(voxel_world, coord)

	_commander_pos = Vector3(0.0, voxel_world.surface_y(0.0, 0.0), 0.0)
	_update_weather_for_state()
	active_hex_changed.emit(coord)

	var dest_name: String = String(target_reg.get("name", dest_key))
	push_radio("HQ Operations", "Relocated active sector command to %s (%s)." % [dest_name, dest_key], "normal", coord)

	return {
		"ok": true,
		"coord": coord,
		"previous_coord": prev_coord,
		"name": dest_name,
		"biome": voxel_world.biome,
		"changed": true,
		"reason": "",
	}


# ==============================================================================
# Simulation Loop (D4 Scaled Time Contract)
# ==============================================================================

func _process(delta: float) -> void:
	if not campaign_active:
		return
	var speed: float = GameState.time_speed if is_instance_valid(GameState) else 1.0
	var dt_sim: float = delta * speed
	if dt_sim <= 0.0:
		return
	step_simulation(dt_sim)


func step_simulation(dt_sim: float) -> void:
	if not campaign_active or not is_finite(dt_sim) or dt_sim <= 0.0:
		return

	sim_clock_sec += dt_sim
	day_time_hours = fposmod(day_time_hours + dt_sim / REAL_SEC_PER_GAME_HOUR, 24.0)
	_update_weather_for_state()

	if country != null:
		# The country moves in whole seconds: the same war at any frame rate or speed.
		_country_accum += dt_sim
		if _country_accum < COUNTRY_TICK_SEC:
			return
		dt_sim = _country_accum
		_country_accum = 0.0

	if hex_world != null:
		hex_world.tick_strategic(dt_sim)

	if economy != null:
		economy.tick(dt_sim)
		_spawn_completed_garage_vehicles()
		_convoy_dispatch_accum += dt_sim
		if _convoy_dispatch_accum >= AUTO_CONVOY_INTERVAL_SEC:
			_convoy_dispatch_accum = fposmod(_convoy_dispatch_accum, AUTO_CONVOY_INTERVAL_SEC)
			economy.auto_dispatch_standing_orders(player_faction)
			economy.auto_dispatch_standing_orders(enemy_faction)

	if base_builder != null:
		base_builder.tick(dt_sim, _provide_garrison_supplies)

	if deployment != null:
		deployment.tick(dt_sim)

	if vehicles != null:
		vehicles.tick(dt_sim)
		if country == null: # at the country level nobody drives over the ground, and measuring it is slow
			_align_active_hex_vehicles_to_terrain()

	if country != null and not _campaign_ended_emitted:
		country.step(dt_sim)

	if hex_world != null and not _campaign_ended_emitted:
		var status: Dictionary = hex_world.victory_status()
		_last_victory_status = status
		if bool(status.get("decided", false)):
			_campaign_ended_emitted = true
			push_radio(
				"High Command",
				"Theater campaign concluded: %s (%s)." % [String(status.get("winner", "")), String(status.get("reason", ""))],
				"critical",
				hex_world.active_hex
			)
			campaign_ended.emit(status)


# ==============================================================================
# Seamless Possession API (D3, D4)
# ==============================================================================

func possess_commander() -> bool:
	_release_current_possession()
	possessed_kind = "commander"
	possessed_id = ""
	possessed_seat_idx = -1
	_enforce_field_or_hq_mode(GameState.Mode.HQ_ON_FOOT)
	possession_changed.emit("commander", "", -1)
	return true


func possess_soldier(soldier_id: String) -> bool:
	if deployment == null or soldier_id.is_empty():
		return false
	var sol: Dictionary = deployment.find_soldier(soldier_id)
	if sol.is_empty():
		return false
	if not bool(sol.get("alive", false)):
		return false
	if String(sol.get("faction", "")) != player_faction:
		return false

	if possessed_kind == "soldier" and possessed_id == soldier_id:
		_enforce_field_or_hq_mode(GameState.Mode.FIELD_PERSONA)
		return true

	_release_current_possession()
	if not deployment.set_controller(soldier_id, "PLAYER"):
		return false

	possessed_kind = "soldier"
	possessed_id = soldier_id
	possessed_seat_idx = -1
	_enforce_field_or_hq_mode(GameState.Mode.FIELD_PERSONA)
	possession_changed.emit("soldier", soldier_id, -1)
	return true


func possess_vehicle(veh_id: String, seat_idx: int = 0) -> bool:
	if vehicles == null or veh_id.is_empty():
		return false
	var veh: Dictionary = vehicles.get_vehicle(veh_id)
	if veh.is_empty() or bool(veh.get("destroyed", true)):
		return false
	if String(veh.get("faction", "")) != player_faction:
		return false

	var seats: Array = veh.get("seats", [])
	if seats.is_empty() or seat_idx < 0 or seat_idx >= seats.size():
		return false

	# Same vehicle seat switch (no D3 exit grace triggered on internal swap).
	if possessed_kind == "vehicle" and possessed_id == veh_id:
		if possessed_seat_idx == seat_idx:
			_enforce_field_or_hq_mode(GameState.Mode.FIELD_PERSONA)
			return true
		var target_seat: Dictionary = seats[seat_idx]
		var occ: String = String(target_seat.get("occupant_id", ""))
		if not occ.is_empty() and occ != PLAYER_ACTOR_ID:
			_unseat_ai_occupant(veh_id, occ)
		if not vehicles.switch_seat(veh_id, PLAYER_ACTOR_ID, seat_idx):
			return false
		possessed_seat_idx = seat_idx
		_enforce_field_or_hq_mode(GameState.Mode.FIELD_PERSONA)
		possession_changed.emit("vehicle", veh_id, seat_idx)
		return true

	_release_current_possession()

	var desired_seat: Dictionary = seats[seat_idx]
	var existing_occ: String = String(desired_seat.get("occupant_id", ""))
	if not existing_occ.is_empty() and existing_occ != PLAYER_ACTOR_ID:
		_unseat_ai_occupant(veh_id, existing_occ)

	var preferred_role: String = String(desired_seat.get("role", ""))
	var entered: int = vehicles.enter_seat(veh_id, PLAYER_ACTOR_ID, preferred_role, true, player_faction)
	if entered < 0:
		return false
	if entered != seat_idx:
		if vehicles.switch_seat(veh_id, PLAYER_ACTOR_ID, seat_idx):
			entered = seat_idx

	possessed_kind = "vehicle"
	possessed_id = veh_id
	possessed_seat_idx = entered
	_enforce_field_or_hq_mode(GameState.Mode.FIELD_PERSONA)
	possession_changed.emit("vehicle", veh_id, entered)
	return true


func get_stockpile(struct_id: String) -> Stockpile:
	if struct_id.is_empty():
		return null
	if stockpiles.has(struct_id):
		return stockpiles[struct_id] as Stockpile
	if struct_id.begins_with("stockpile_"):
		var trimmed: String = struct_id.trim_prefix("stockpile_")
		if stockpiles.has(trimmed):
			return stockpiles[trimmed] as Stockpile
	return null


func get_primary_armory_stockpile(faction: String = "") -> Stockpile:
	var fac: String = faction.strip_edges() if not faction.strip_edges().is_empty() else player_faction
	if base_builder == null:
		return null

	var search_hexes: Array[Vector2i] = []
	if hex_world != null:
		search_hexes.append(hex_world.active_hex)

	for hc in search_hexes:
		var hex_structs: Array[Dictionary] = base_builder.structures_in_hex(hc, fac)
		var fallback_armory: Stockpile = null
		var fallback_depot: Stockpile = null
		for s in hex_structs:
			if String(s.get("state", "")) != "built":
				continue
			var sid: String = String(s["id"])
			var sp: Stockpile = get_stockpile(sid)
			if sp == null:
				continue
			var def_id: String = String(s["def_id"])
			if def_id == "armory":
				return sp
			var def: Dictionary = BaseCatalog.get_def(def_id)
			if fallback_armory == null and bool(def.get("provides_armory", false)):
				fallback_armory = sp
			if fallback_depot == null and def_id == "storage_depot":
				fallback_depot = sp
		if fallback_armory != null:
			return fallback_armory
		if fallback_depot != null:
			return fallback_depot

	# Fallback across all hexes for this faction.
	var sorted_ids: Array[String] = []
	for k in base_builder.structures.keys():
		sorted_ids.append(String(k))
	sorted_ids.sort()
	for sid in sorted_ids:
		var s: Dictionary = base_builder.structures[sid]
		if String(s.get("faction", "")) != fac or String(s.get("state", "")) != "built":
			continue
		var def: Dictionary = BaseCatalog.get_def(String(s["def_id"]))
		if bool(def.get("provides_armory", false)):
			var sp: Stockpile = get_stockpile(sid)
			if sp != null:
				return sp
	return null


func get_active_hex_region() -> Dictionary:
	if hex_world == null:
		return {}
	return hex_world.get_region(hex_world.active_hex)


func get_possessed_record() -> Dictionary:
	if possessed_kind == "soldier" and deployment != null:
		return deployment.find_soldier(possessed_id)
	if possessed_kind == "vehicle" and vehicles != null:
		return vehicles.get_vehicle(possessed_id)
	return {"kind": "commander", "faction": player_faction, "pos": _commander_pos}


## The day of the campaign. It turns at midnight; the war opens at 07:30 on day 1.
func campaign_day() -> int:
	return int((sim_clock_sec / REAL_SEC_PER_GAME_HOUR + 7.5) / 24.0) + 1


func get_formatted_clock() -> String:
	var day: int = campaign_day()
	var hour_i: int = int(floor(day_time_hours)) % 24
	var minute_i: int = int(floor((day_time_hours - floor(day_time_hours)) * 60.0)) % 60
	return "Day %d  %02d:%02d" % [day, hour_i, minute_i]


# ==============================================================================
# Combat, Ballistics, Explosions, Digging, Harvesting & Radio (D14)
# ==============================================================================

func resolve_weapon_fire(
	origin: Vector3,
	dir: Vector3,
	weapon_id: String,
	faction: String,
	range_m: float = 0.0
) -> Dictionary:
	if not origin.is_finite() or not dir.is_finite() or dir.length_squared() < 1e-8:
		return {
			"ok": false,
			"origin": origin,
			"target": "",
			"dir": Vector3.FORWARD,
			"weapon_id": weapon_id,
			"faction": faction,
			"is_explosive": false,
			"hit_pos": origin,
			"damage": 0.0,
			"penetrated": false,
		}

	var ray_dir: Vector3 = dir.normalized()
	var spec: Dictionary = _resolve_weapon_spec(weapon_id)
	var eff_range: float = range_m if (is_finite(range_m) and range_m > 0.0) else float(spec["range_m"])
	if eff_range <= 0.0:
		eff_range = 300.0
	var dmg: float = float(spec["damage"])
	var pen_mm: float = float(spec["penetration_mm"])
	var splash_r: float = float(spec["splash_radius_m"])
	var muzzle_vel: float = float(spec["muzzle_vel_mps"])
	var shell_kind: String = String(spec["shell_kind"])
	var is_explosive: bool = splash_r > 0.0 and dmg > 0.0

	var active_hc: Vector2i = hex_world.active_hex if hex_world != null else Vector2i.ZERO
	var best_t: float = eff_range
	var hit_kind: String = "none"
	var hit_id: String = ""

	# 1. Test opposing living soldiers in active hex.
	if deployment != null:
		for raw_sid in deployment.soldiers.keys():
			var sid: String = String(raw_sid)
			var sol: Dictionary = deployment.soldiers[sid]
			if not bool(sol.get("alive", false)) or String(sol.get("faction", "")) == faction:
				continue
			if not _soldier_in_hex(sol, active_hc):
				continue
			var s_pos: Vector3 = sol["pos"]
			var center: Vector3 = s_pos + Vector3(0.0, SOLDIER_CENTER_Y_OFFSET_M, 0.0)
			var t_hit: float = _ray_sphere_hit_t(origin, ray_dir, center, SOLDIER_HIT_RADIUS_M, best_t)
			if t_hit >= 0.0 and t_hit < best_t:
				best_t = t_hit
				hit_kind = "soldier"
				hit_id = sid

	# 2. Test opposing non-destroyed vehicles in active hex.
	if vehicles != null:
		for raw_vid in vehicles.vehicles.keys():
			var vid: String = String(raw_vid)
			var veh: Dictionary = vehicles.vehicles[vid]
			if bool(veh.get("destroyed", true)) or String(veh.get("faction", "")) == faction:
				continue
			if Vector2i(veh.get("hex_coord", Vector2i.ZERO)) != active_hc:
				continue
			var v_pos: Vector3 = veh["pos"]
			var center: Vector3 = v_pos + Vector3(0.0, VEHICLE_CENTER_Y_OFFSET_M, 0.0)
			var t_hit: float = _ray_sphere_hit_t(origin, ray_dir, center, VEHICLE_HIT_RADIUS_M, best_t)
			if t_hit >= 0.0 and t_hit < best_t:
				best_t = t_hit
				hit_kind = "vehicle"
				hit_id = vid

	# 3. Test opposing standing structures in active hex.
	if base_builder != null:
		for raw_stid in base_builder.structures.keys():
			var stid: String = String(raw_stid)
			var st: Dictionary = base_builder.structures[stid]
			if String(st.get("state", "")) == "ruined" or String(st.get("faction", "")) == faction:
				continue
			if Vector2i(st.get("hex_coord", Vector2i.ZERO)) != active_hc:
				continue
			var def: Dictionary = BaseCatalog.get_def(String(st["def_id"]))
			if def.is_empty():
				continue
			var fp: Vector2 = def["footprint_m"]
			var h_m: float = float(def["height_m"])
			var st_pos: Vector3 = st["pos"]
			var center: Vector3 = st_pos + Vector3(0.0, h_m * 0.5, 0.0)
			var bound_r: float = maxf(maxf(fp.x, fp.y) * 0.5, h_m * 0.5)
			var t_hit: float = _ray_sphere_hit_t(origin, ray_dir, center, bound_r, best_t)
			if t_hit >= 0.0 and t_hit < best_t:
				best_t = t_hit
				hit_kind = "structure"
				hit_id = stid

	# 4. Test 3D volumetric voxel terrain occlusion before best_t.
	if voxel_world != null and best_t > 0.25:
		var terrain_t: float = _ray_voxel_hit_t(origin, ray_dir, best_t)
		if terrain_t >= 0.0 and terrain_t < best_t:
			best_t = terrain_t
			hit_kind = "terrain"
			hit_id = ""

	var hit_pos: Vector3 = origin + ray_dir * best_t
	var applied_dmg: float = 0.0
	var penetrated: bool = false

	match hit_kind:
		"soldier":
			var sol: Dictionary = deployment.find_soldier(hit_id)
			if not sol.is_empty():
				applied_dmg = dmg
				penetrated = dmg > 0.0
				sol["hp"] = maxf(0.0, float(sol["hp"]) - dmg)
				sol["suppression"] = minf(1.0, float(sol["suppression"]) + 0.35)
				if float(sol["hp"]) <= 0.0:
					deployment.record_casualty(hit_id, weapon_id, sim_clock_sec)
					if possessed_kind == "soldier" and possessed_id == hit_id:
						possess_commander()
		"vehicle":
			var vres: Dictionary = vehicles.resolve_hit(hit_id, ray_dir, dmg, pen_mm, shell_kind)
			applied_dmg = float(vres.get("damage_applied", 0.0))
			penetrated = bool(vres.get("penetrated", false))
			if bool(vres.get("destroyed", false)) and possessed_kind == "vehicle" and possessed_id == hit_id:
				possess_commander()
		"structure":
			var exp_mult: float = 1.4 if is_explosive else (0.75 if shell_kind == "ap" else 0.15)
			var sres: Dictionary = base_builder.damage_structure(hit_id, dmg, exp_mult)
			applied_dmg = float(sres.get("damage_applied", 0.0))
			penetrated = applied_dmg > 0.0

	if is_explosive:
		apply_explosion(hit_pos, splash_r, dmg, faction, pen_mm, hit_id)

	# Queue physically delayed 343 m/s muzzle report and supersonic crack (D14).
	if is_instance_valid(AudioAcoustics):
		var snd_kind: String = "cannon" if (is_explosive or pen_mm >= 35.0) else "rifle"
		var snd_gain: float = 1.25 if snd_kind == "cannon" else 0.85
		AudioAcoustics.queue_world_sound(snd_kind, origin, snd_gain)
		if muzzle_vel > AudioAcoustics.SPEED_OF_SOUND_MPS:
			AudioAcoustics.queue_bullet_crack(origin, hit_pos, muzzle_vel, 1)

	var event: Dictionary = {
		"ok": true,
		"origin": origin,
		"target": hit_id,
		"target_kind": hit_kind,
		"dir": ray_dir,
		"weapon_id": weapon_id,
		"faction": faction,
		"is_explosive": is_explosive,
		"hit_pos": hit_pos,
		"damage": applied_dmg,
		"penetrated": penetrated,
	}
	projectile_fired.emit(event)
	return event


func apply_explosion(
	pos: Vector3,
	radius_m: float,
	damage: float,
	faction: String,
	pen_mm: float = 40.0,
	exclude_id: String = ""
) -> Dictionary:
	if not pos.is_finite() or not is_finite(radius_m) or radius_m <= 0.0 or not is_finite(damage) or damage < 0.0:
		return {
			"ok": false,
			"pos": pos,
			"radius_m": 0.0,
			"crater_radius_m": 0.0,
			"soldiers_hit": 0,
			"vehicles_hit": 0,
			"structures_hit": 0,
		}

	var crater_radius: float = maxf(0.5, radius_m * 0.45)
	if voxel_world != null:
		voxel_world.carve_sphere(pos, crater_radius, 0.25)

	var active_hc: Vector2i = hex_world.active_hex if hex_world != null else Vector2i.ZERO
	var soldiers_hit: int = 0
	var vehicles_hit: int = 0
	var structures_hit: int = 0

	# 1. Blast & suppression against nearby soldiers in active hex.
	if deployment != null:
		var sol_ids: Array[String] = []
		for k in deployment.soldiers.keys():
			sol_ids.append(String(k))
		for sid in sol_ids:
			if sid == exclude_id or not deployment.soldiers.has(sid):
				continue
			var sol: Dictionary = deployment.soldiers[sid]
			if not bool(sol.get("alive", false)) or not _soldier_in_hex(sol, active_hc):
				continue
			var dist: float = (sol["pos"] as Vector3).distance_to(pos)
			if dist < radius_m:
				var falloff: float = clampf(1.0 - dist / radius_m, 0.0, 1.0)
				var blast_dmg: float = damage * falloff
				sol["hp"] = maxf(0.0, float(sol["hp"]) - blast_dmg)
				sol["suppression"] = minf(1.0, float(sol["suppression"]) + falloff * 0.85)
				soldiers_hit += 1
				if float(sol["hp"]) <= 0.0:
					deployment.record_casualty(sid, "explosion", sim_clock_sec)
					if possessed_kind == "soldier" and possessed_id == sid:
						possess_commander()

	# 2. HE blast against nearby vehicles in active hex.
	if vehicles != null:
		var veh_ids: Array[String] = []
		for k in vehicles.vehicles.keys():
			veh_ids.append(String(k))
		for vid in veh_ids:
			if vid == exclude_id or not vehicles.vehicles.has(vid):
				continue
			var veh: Dictionary = vehicles.vehicles[vid]
			if bool(veh.get("destroyed", true)) or Vector2i(veh.get("hex_coord", Vector2i.ZERO)) != active_hc:
				continue
			var vpos: Vector3 = veh["pos"]
			var eff_dist: float = maxf(0.0, vpos.distance_to(pos) - 1.5)
			if eff_dist < radius_m:
				var falloff: float = clampf(1.0 - eff_dist / radius_m, 0.0, 1.0)
				var blast_dmg: float = damage * falloff
				var in_dir: Vector3 = vpos - pos
				if in_dir.length_squared() < 1e-4:
					in_dir = Vector3(0.0, -1.0, 0.0)
				var vres: Dictionary = vehicles.resolve_hit(vid, in_dir, blast_dmg, pen_mm, "he")
				if bool(vres.get("ok", false)):
					vehicles_hit += 1
					if bool(vres.get("destroyed", false)) and possessed_kind == "vehicle" and possessed_id == vid:
						possess_commander()

	# 3. HE demolition damage against nearby structures in active hex.
	if base_builder != null:
		var st_ids: Array[String] = []
		for k in base_builder.structures.keys():
			st_ids.append(String(k))
		for stid in st_ids:
			if stid == exclude_id or not base_builder.structures.has(stid):
				continue
			var st: Dictionary = base_builder.structures[stid]
			if String(st.get("state", "")) == "ruined" or Vector2i(st.get("hex_coord", Vector2i.ZERO)) != active_hc:
				continue
			var def: Dictionary = BaseCatalog.get_def(String(st["def_id"]))
			var fp: Vector2 = def.get("footprint_m", Vector2(4.0, 4.0))
			var st_pos: Vector3 = st["pos"]
			var horiz_dist: float = Vector2(st_pos.x - pos.x, st_pos.z - pos.z).length()
			var eff_dist: float = maxf(0.0, horiz_dist - maxf(fp.x, fp.y) * 0.4)
			if eff_dist < radius_m:
				var falloff: float = clampf(1.0 - eff_dist / radius_m, 0.0, 1.0)
				var blast_dmg: float = damage * falloff
				var sres: Dictionary = base_builder.damage_structure(stid, blast_dmg, 1.25)
				if bool(sres.get("ok", false)):
					structures_hit += 1

	# 4. Speed-of-sound acoustic propagation (D14).
	if is_instance_valid(AudioAcoustics):
		var intensity: float = clampf(radius_m / 10.0, 0.5, 2.0)
		AudioAcoustics.queue_world_sound("explosion", pos, intensity)

	explosion_occurred.emit(pos, radius_m, faction)
	return {
		"ok": true,
		"pos": pos,
		"radius_m": radius_m,
		"crater_radius_m": crater_radius,
		"soldiers_hit": soldiers_hit,
		"vehicles_hit": vehicles_hit,
		"structures_hit": structures_hit,
	}


func player_dig_voxel(pos: Vector3, end_pos: Vector3 = Vector3.ZERO, radius: float = 1.2) -> bool:
	if voxel_world == null or not pos.is_finite() or not is_finite(radius) or radius <= 0.0:
		return false
	if end_pos != Vector3.ZERO and end_pos.is_finite() and Vector2(end_pos.x - pos.x, end_pos.z - pos.z).length() >= 0.6:
		voxel_world.carve_trench_capsule(pos, end_pos, maxf(1.2, radius * 1.4), maxf(1.1, radius), 0.40)
	else:
		voxel_world.carve_sphere(pos, maxf(0.4, radius), 0.30)
	return true


func player_harvest_nearest_field(
	pos: Vector3,
	amount: int = 25,
	target_stockpile: Stockpile = null,
	max_range_m: float = DEFAULT_HARVEST_RANGE_M
) -> Dictionary:
	if economy == null or not pos.is_finite() or amount <= 0:
		return {"ok": false, "field_id": "", "resource_id": "", "harvested": 0, "deposited": 0, "remaining": 0, "distance_m": INF, "reason": "Invalid harvest request."}

	var active_hc: Vector2i = hex_world.active_hex if hex_world != null else Vector2i.ZERO
	var best_id: String = ""
	var best_dist: float = INF
	for raw_fid in economy.resource_fields.keys():
		var fid: String = String(raw_fid)
		var field: Dictionary = economy.resource_fields[fid]
		if Vector2i(field.get("hex_coord", Vector2i.ZERO)) != active_hc:
			continue
		var fpos: Vector3 = field["pos"]
		var d: float = Vector2(fpos.x - pos.x, fpos.z - pos.z).length()
		if d < best_dist:
			best_dist = d
			best_id = fid

	if best_id.is_empty():
		return {"ok": false, "field_id": "", "resource_id": "", "harvested": 0, "deposited": 0, "remaining": 0, "distance_m": INF, "reason": "No resource fields in active sector."}
	if max_range_m > 0.0 and best_dist > max_range_m:
		return {
			"ok": false,
			"field_id": best_id,
			"resource_id": String(economy.resource_fields[best_id]["resource_id"]),
			"harvested": 0,
			"deposited": 0,
			"remaining": int(economy.resource_fields[best_id]["remaining"]),
			"distance_m": best_dist,
			"reason": "Too far from resource field (%.1f m > %.1f m)." % [best_dist, max_range_m],
		}

	var field_rec: Dictionary = economy.resource_fields[best_id]
	var res_id: String = String(field_rec["resource_id"])
	var taken: int = economy.harvest(best_id, amount)
	if taken <= 0:
		return {
			"ok": false,
			"field_id": best_id,
			"resource_id": res_id,
			"harvested": 0,
			"deposited": 0,
			"remaining": int(field_rec["remaining"]),
			"distance_m": best_dist,
			"reason": "Resource field is temporarily depleted.",
		}

	var dest_sp: Stockpile = target_stockpile
	if dest_sp == null and possessed_kind == "vehicle" and vehicles != null:
		var veh: Dictionary = vehicles.get_vehicle(possessed_id)
		if veh.get("stockpile") is Stockpile:
			dest_sp = veh["stockpile"] as Stockpile
	if dest_sp == null:
		dest_sp = _find_faction_facility_stockpile(player_faction, active_hc, "refinery")
	if dest_sp == null:
		dest_sp = get_primary_armory_stockpile(player_faction)

	var deposited: int = 0
	if dest_sp != null:
		deposited = dest_sp.add_raw(res_id, taken)
	else:
		player_loadout.backpack[res_id] = int(player_loadout.backpack.get(res_id, 0)) + taken
		deposited = taken

	return {
		"ok": true,
		"field_id": best_id,
		"resource_id": res_id,
		"harvested": taken,
		"deposited": deposited,
		"remaining": int(field_rec["remaining"]),
		"distance_m": best_dist,
		"reason": "",
	}


func push_radio(sender: String, text: String, priority: String = "normal", hex_coord: Vector2i = Vector2i.ZERO) -> void:
	var entry: Dictionary = {
		"id": "rad_%d" % _radio_seq,
		"sender": sender,
		"text": text,
		"priority": priority,
		"hex_coord": hex_coord,
		"sim_clock_sec": sim_clock_sec,
		"day_time_hours": day_time_hours,
	}
	_radio_seq += 1
	radio_log.append(entry)
	while radio_log.size() > MAX_RADIO_LOG:
		radio_log.pop_front()
	radio_message.emit(entry.duplicate(true))


# ==============================================================================
# Campaign Serialization & SQLite Persistence (D10, D20)
# ==============================================================================

func serialize_campaign() -> Dictionary:
	var edits_out: Dictionary = {}
	for k in hex_voxel_edits.keys():
		if hex_voxel_edits[k] is Dictionary:
			edits_out[String(k)] = (hex_voxel_edits[k] as Dictionary).duplicate(true)
	if hex_world != null and voxel_world != null:
		edits_out[HexMath.coord_key(hex_world.active_hex)] = voxel_world.serialize()

	var sp_out: Dictionary = {}
	var sp_keys: Array[String] = []
	for k in stockpiles.keys():
		sp_keys.append(String(k))
	sp_keys.sort()
	for sid in sp_keys:
		var sp: Variant = stockpiles[sid]
		if sp is Stockpile:
			sp_out[sid] = (sp as Stockpile).serialize()

	var radio_out: Array = []
	for msg in radio_log:
		var hc: Vector2i = msg.get("hex_coord", Vector2i.ZERO)
		radio_out.append({
			"id": String(msg.get("id", "")),
			"sender": String(msg.get("sender", "")),
			"text": String(msg.get("text", "")),
			"priority": String(msg.get("priority", "normal")),
			"hex_coord": [hc.x, hc.y],
			"sim_clock_sec": float(msg.get("sim_clock_sec", 0.0)),
			"day_time_hours": float(msg.get("day_time_hours", 7.5)),
		})

	var toggles_out: Dictionary = _capture_game_toggles()

	return {
		"version": SERIALIZATION_VERSION,
		"campaign_active": campaign_active,
		"config": config.duplicate(true),
		"player_faction": player_faction,
		"enemy_faction": enemy_faction,
		"sim_clock_sec": sim_clock_sec,
		"day_time_hours": day_time_hours,
		"weather_rain": weather_rain,
		"weather_fog": weather_fog,
		"possessed_kind": possessed_kind,
		"possessed_id": possessed_id,
		"possessed_seat_idx": possessed_seat_idx,
		"radio_seq": _radio_seq,
		"convoy_dispatch_accum": _convoy_dispatch_accum,
		"campaign_ended_emitted": _campaign_ended_emitted,
		"commander_pos": [_commander_pos.x, _commander_pos.y, _commander_pos.z],
		"toggles": toggles_out,
		"hex_world": hex_world.serialize() if hex_world != null else {},
		"voxel_world": voxel_world.serialize() if voxel_world != null else {},
		"hex_voxel_edits": edits_out,
		"economy": economy.serialize() if economy != null else {},
		"stockpiles": sp_out,
		"base_builder": base_builder.serialize() if base_builder != null else {},
		"deployment": deployment.serialize() if deployment != null else {},
		"vehicles": vehicles.serialize() if vehicles != null else {},
		"player_loadout": player_loadout.serialize() if player_loadout != null else SoldierLoadout.new().serialize(),
		"radio_log": radio_out,
		"country": country.serialize() if country != null else {},
	}


func deserialize_campaign(data: Dictionary) -> bool:
	if data.is_empty():
		return false
	var raw_hw: Variant = data.get("hex_world", null)
	if not (raw_hw is Dictionary) or (raw_hw as Dictionary).is_empty():
		return false

	var hw := HexWorld.new()
	hw.deserialize(raw_hw as Dictionary)
	hex_world = hw

	var raw_cfg: Variant = data.get("config", {})
	config = (raw_cfg as Dictionary).duplicate(true) if raw_cfg is Dictionary else hw.config.duplicate(true)
	player_faction = _safe_str(data.get("player_faction", hw.west_faction), hw.west_faction)
	enemy_faction = _safe_str(data.get("enemy_faction", hw.east_faction), hw.east_faction)
	if player_faction.is_empty():
		player_faction = hw.west_faction
	if enemy_faction.is_empty() or enemy_faction == player_faction:
		enemy_faction = hw.east_faction if player_faction != hw.east_faction else hw.west_faction

	var raw_toggles: Variant = data.get("toggles", {})
	if raw_toggles is Dictionary:
		_apply_campaign_toggles(raw_toggles as Dictionary)
	else:
		_apply_campaign_toggles(config)
	_apply_era_pack(_safe_str(config.get("era_id", hw.era_id), hw.era_id))

	sim_clock_sec = maxf(0.0, _safe_float(data.get("sim_clock_sec", 0.0), 0.0))
	day_time_hours = fposmod(_safe_float(data.get("day_time_hours", 7.5), 7.5), 24.0)
	weather_rain = clampf(_safe_float(data.get("weather_rain", 0.15), 0.15), 0.0, 1.0)
	weather_fog = clampf(_safe_float(data.get("weather_fog", 0.18), 0.18), 0.0, 1.0)
	_radio_seq = maxi(1, _safe_int(data.get("radio_seq", 1), 1))
	_convoy_dispatch_accum = maxf(0.0, _safe_float(data.get("convoy_dispatch_accum", 0.0), 0.0))
	_campaign_ended_emitted = _safe_bool(data.get("campaign_ended_emitted", false), false)
	_commander_pos = _decode_vec3(data.get("commander_pos", [0.0, 0.0, 0.0]))

	# Restore per-hex voxel edit journal and active hex VoxelWorldData.
	hex_voxel_edits.clear()
	var raw_edits: Variant = data.get("hex_voxel_edits", {})
	if raw_edits is Dictionary:
		for k in (raw_edits as Dictionary).keys():
			var val: Variant = (raw_edits as Dictionary)[k]
			if val is Dictionary:
				hex_voxel_edits[String(k)] = (val as Dictionary).duplicate(true)

	var active_key: String = HexMath.coord_key(hex_world.active_hex)
	var vw := VoxelWorldData.new()
	var raw_vw: Variant = data.get("voxel_world", null)
	if raw_vw is Dictionary and not (raw_vw as Dictionary).is_empty():
		vw.deserialize(raw_vw as Dictionary)
	elif hex_voxel_edits.has(active_key):
		vw.deserialize(hex_voxel_edits[active_key] as Dictionary)
	else:
		vw = _build_voxel_world_for_hex(hex_world.active_hex)
	voxel_world = vw
	hex_voxel_edits[active_key] = voxel_world.serialize()

	# Restore BaseBuilder bound to VoxelWorldData.
	var bb := BaseBuilder.new()
	bb.bind_voxel_world(voxel_world, hex_world.active_hex)
	var raw_bb: Variant = data.get("base_builder", {})
	if raw_bb is Dictionary and not (raw_bb as Dictionary).is_empty():
		bb.deserialize(raw_bb as Dictionary)
	base_builder = bb

	# Restore LogisticsEconomy & Stockpiles, re-linking shared Stockpile instances cleanly.
	var econ := LogisticsEconomy.new()
	var raw_econ: Variant = data.get("economy", {})
	if raw_econ is Dictionary and not (raw_econ as Dictionary).is_empty():
		econ.deserialize(raw_econ as Dictionary)
	economy = econ

	stockpiles.clear()
	var raw_sps: Variant = data.get("stockpiles", {})
	if raw_sps is Dictionary:
		for k in (raw_sps as Dictionary).keys():
			var sid: String = String(k)
			var val: Variant = (raw_sps as Dictionary)[k]
			if not sid.is_empty() and val is Dictionary:
				stockpiles[sid] = Stockpile.from_dict(val as Dictionary)
	_relink_economy_stockpiles()

	# Restore DeploymentManager.
	var dep := DeploymentManager.new()
	var raw_dep: Variant = data.get("deployment", {})
	if raw_dep is Dictionary and not (raw_dep as Dictionary).is_empty():
		dep.deserialize(raw_dep as Dictionary)
	deployment = dep

	# Restore VehicleRegistry and reconnect firing signal.
	var vreg := VehicleRegistry.new()
	var raw_veh: Variant = data.get("vehicles", {})
	if raw_veh is Dictionary and not (raw_veh as Dictionary).is_empty():
		vreg.deserialize(raw_veh as Dictionary)
	vehicles = vreg
	_bind_vehicle_signals()

	country = null
	var raw_country: Variant = data.get("country", {})
	if raw_country is Dictionary and not (raw_country as Dictionary).is_empty():
		_bind_country(CountryWar.new())
		country.deserialize(raw_country)

	# Restore Commander's personal loadout.
	var raw_lo: Variant = data.get("player_loadout", {})
	player_loadout = SoldierLoadout.from_dict(raw_lo as Dictionary) if raw_lo is Dictionary else SoldierLoadout.new()

	# Restore radio log (capped at MAX_RADIO_LOG).
	radio_log.clear()
	var raw_radio: Variant = data.get("radio_log", [])
	if raw_radio is Array:
		for item in raw_radio as Array:
			if not (item is Dictionary):
				continue
			var r: Dictionary = item
			radio_log.append({
				"id": _safe_str(r.get("id", "rad_%d" % _radio_seq), "rad_%d" % _radio_seq),
				"sender": _safe_str(r.get("sender", "HQ"), "HQ"),
				"text": _safe_str(r.get("text", ""), ""),
				"priority": _safe_str(r.get("priority", "normal"), "normal"),
				"hex_coord": _decode_vec2i(r.get("hex_coord", [0, 0])),
				"sim_clock_sec": maxf(0.0, _safe_float(r.get("sim_clock_sec", 0.0), 0.0)),
				"day_time_hours": fposmod(_safe_float(r.get("day_time_hours", 7.5), 7.5), 24.0),
			})
	while radio_log.size() > MAX_RADIO_LOG:
		radio_log.pop_front()

	# Restore possession cleanly (fall back to commander if target missing/dead/destroyed).
	var saved_kind: String = _safe_str(data.get("possessed_kind", "commander"), "commander")
	var saved_id: String = _safe_str(data.get("possessed_id", ""), "")
	var saved_seat: int = _safe_int(data.get("possessed_seat_idx", -1), -1)
	if saved_kind == "soldier" and not saved_id.is_empty():
		var sol: Dictionary = deployment.find_soldier(saved_id)
		if not sol.is_empty() and bool(sol.get("alive", false)) and String(sol.get("faction", "")) == player_faction:
			possessed_kind = "soldier"
			possessed_id = saved_id
			possessed_seat_idx = -1
			_enforce_field_or_hq_mode(GameState.Mode.FIELD_PERSONA)
		else:
			possessed_kind = "commander"
			possessed_id = ""
			possessed_seat_idx = -1
			_enforce_field_or_hq_mode(GameState.Mode.HQ_ON_FOOT)
	elif saved_kind == "vehicle" and not saved_id.is_empty():
		var veh: Dictionary = vehicles.get_vehicle(saved_id)
		var seats: Array = veh.get("seats", [])
		if not veh.is_empty() and not bool(veh.get("destroyed", true)) and String(veh.get("faction", "")) == player_faction and saved_seat >= 0 and saved_seat < seats.size():
			possessed_kind = "vehicle"
			possessed_id = saved_id
			possessed_seat_idx = saved_seat
			_enforce_field_or_hq_mode(GameState.Mode.FIELD_PERSONA)
		else:
			possessed_kind = "commander"
			possessed_id = ""
			possessed_seat_idx = -1
			_enforce_field_or_hq_mode(GameState.Mode.HQ_ON_FOOT)
	else:
		possessed_kind = "commander"
		possessed_id = ""
		possessed_seat_idx = -1
		_enforce_field_or_hq_mode(GameState.Mode.HQ_ON_FOOT)

	_last_victory_status = hex_world.victory_status()
	campaign_active = true
	active_hex_changed.emit(hex_world.active_hex)
	possession_changed.emit(possessed_kind, possessed_id, possessed_seat_idx)
	return true


func save_campaign(slot_name: String) -> bool:
	if not campaign_active or hex_world == null:
		return false
	var clean_slot: String = _sanitize_slot_name(slot_name)
	if clean_slot.is_empty():
		return false

	var snapshot: Dictionary = serialize_campaign()
	var reg: Dictionary = hex_world.get_region(hex_world.active_hex)
	var active_name: String = String(reg.get("name", HexMath.coord_key(hex_world.active_hex)))
	var now_utc: int = int(Time.get_unix_time_from_system())

	var meta_rows: Array = [
		["schema_version", str(SAVE_SCHEMA_VERSION)],
		["slot_name", clean_slot],
		["name", String(config.get("campaign_name", ""))],
		["day", str(campaign_day())],
		["hex_count", str(hex_world.ordered_coords.size())],
		["saved_utc", str(now_utc)],
		["seed", str(hex_world.world_seed)],
		["era_id", String(config.get("era_id", hex_world.era_id))],
		["player_faction", player_faction],
		["enemy_faction", enemy_faction],
		["active_hex", HexMath.coord_key(hex_world.active_hex)],
		["active_hex_name", active_name],
		["sim_clock_sec", str(sim_clock_sec)],
		["day_time_hours", str(day_time_hours)],
		["possessed_kind", possessed_kind],
		["squad_count", str(deployment.squads.size() if deployment != null else 0)],
		["vehicle_count", str(vehicles.vehicles.size() if vehicles != null else 0)],
		["structure_count", str(base_builder.structures.size() if base_builder != null else 0)],
	]

	var header_dict: Dictionary = {
		"version": snapshot["version"],
		"campaign_active": snapshot["campaign_active"],
		"config": snapshot["config"],
		"player_faction": snapshot["player_faction"],
		"enemy_faction": snapshot["enemy_faction"],
		"sim_clock_sec": snapshot["sim_clock_sec"],
		"day_time_hours": snapshot["day_time_hours"],
		"weather_rain": snapshot["weather_rain"],
		"weather_fog": snapshot["weather_fog"],
		"possessed_kind": snapshot["possessed_kind"],
		"possessed_id": snapshot["possessed_id"],
		"possessed_seat_idx": snapshot["possessed_seat_idx"],
		"radio_seq": snapshot["radio_seq"],
		"convoy_dispatch_accum": snapshot["convoy_dispatch_accum"],
		"campaign_ended_emitted": snapshot["campaign_ended_emitted"],
		"commander_pos": snapshot["commander_pos"],
		"toggles": snapshot["toggles"],
	}

	var payload_rows: Array = [
		["header", JSON.stringify(header_dict)],
		["hex_world", JSON.stringify(snapshot["hex_world"])],
		["voxel_world", JSON.stringify(snapshot["voxel_world"])],
		["hex_voxel_edits", JSON.stringify(snapshot["hex_voxel_edits"])],
		["economy", JSON.stringify(snapshot["economy"])],
		["stockpiles", JSON.stringify(snapshot["stockpiles"])],
		["base_builder", JSON.stringify(snapshot["base_builder"])],
		["deployment", JSON.stringify(snapshot["deployment"])],
		["vehicles", JSON.stringify(snapshot["vehicles"])],
		["player_loadout", JSON.stringify(snapshot["player_loadout"])],
		["radio_log", JSON.stringify(snapshot["radio_log"])],
		["country", JSON.stringify(snapshot["country"])],
	]

	# Human-readable entity summary table for external SQLite browsers.
	var summary_rows: Array = []
	if base_builder != null:
		for sid in base_builder.structures.keys():
			var s: Dictionary = base_builder.structures[sid]
			summary_rows.append(["structure", String(sid), String(s["faction"]), HexMath.coord_key(Vector2i(s["hex_coord"])), "%s:%s" % [String(s["def_id"]), String(s["state"])]])
	if deployment != null:
		for sqid in deployment.squads.keys():
			var sq: Dictionary = deployment.squads[sqid]
			summary_rows.append(["squad", String(sqid), String(sq["faction"]), HexMath.coord_key(Vector2i(sq["hex_coord"])), String(sq["name"])])
	if vehicles != null:
		for vid in vehicles.vehicles.keys():
			var v: Dictionary = vehicles.vehicles[vid]
			summary_rows.append(["vehicle", String(vid), String(v["faction"]), HexMath.coord_key(Vector2i(v["hex_coord"])), "%s:%s" % [String(v["blueprint_id"]), "destroyed" if bool(v["destroyed"]) else "active"]])

	var tables: Array = [
		{"name": "meta", "columns": [["key", "TEXT"], ["value", "TEXT"]], "rows": meta_rows},
		{"name": "payload", "columns": [["section", "TEXT"], ["json", "TEXT"]], "rows": payload_rows},
		{"name": "summary_entities", "columns": [["kind", "TEXT"], ["id", "TEXT"], ["faction", "TEXT"], ["hex", "TEXT"], ["status", "TEXT"]], "rows": summary_rows},
	]

	DirAccess.make_dir_recursive_absolute(save_dir)
	var path: String = _save_path(clean_slot)
	var err: String = SqliteFile.write(path, tables, SAVE_SCHEMA_VERSION)
	return err.is_empty()


func load_campaign(slot_name: String) -> bool:
	var clean_slot: String = _sanitize_slot_name(slot_name)
	if clean_slot.is_empty():
		return false
	var path: String = _save_path(clean_slot)
	if not FileAccess.file_exists(path):
		return false

	var read_res: Dictionary = SqliteFile.read(path)
	if not String(read_res.get("error", "")).is_empty():
		return false
	if int(read_res.get("user_version", 0)) > SAVE_SCHEMA_VERSION:
		return false

	var tables: Dictionary = read_res.get("tables", {})
	if not tables.has("payload"):
		return false

	var sections: Dictionary = {}
	for row in _table_rows(tables, "payload"):
		var sec_name: String = _safe_str(row.get("section", ""), "")
		var raw_json: String = _safe_str(row.get("json", ""), "")
		if sec_name.is_empty() or raw_json.is_empty():
			continue
		var parsed: Variant = JSON.parse_string(raw_json)
		if parsed != null:
			sections[sec_name] = parsed

	if not (sections.get("header", null) is Dictionary) or not (sections.get("hex_world", null) is Dictionary):
		return false

	var combined: Dictionary = (sections["header"] as Dictionary).duplicate(true)
	for sec_key in ["hex_world", "voxel_world", "hex_voxel_edits", "economy", "stockpiles", "base_builder", "deployment", "vehicles", "player_loadout", "radio_log", "country"]:
		if sections.has(sec_key):
			combined[sec_key] = sections[sec_key]

	return deserialize_campaign(combined)


func list_saves() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(save_dir):
		return out

	for fname in DirAccess.get_files_at(save_dir):
		if not fname.ends_with(".sqlite"):
			continue
		var slot: String = fname.trim_suffix(".sqlite")
		var path: String = "%s/%s" % [save_dir, fname]
		var read_res: Dictionary = SqliteFile.read(path)
		var meta: Dictionary = {}
		if String(read_res.get("error", "")).is_empty():
			for row in _table_rows(read_res.get("tables", {}), "meta"):
				meta[_safe_str(row.get("key", ""), "")] = _safe_str(row.get("value", ""), "")
		out.append({
			"slot": slot,
			"path": path,
			"name": _safe_str(meta.get("name", ""), ""),
			"day": _safe_int(meta.get("day", "1"), 1),
			"hex_count": _safe_int(meta.get("hex_count", "0"), 0),
			"saved_utc": _safe_int(meta.get("saved_utc", "0"), 0),
			"seed": _safe_int(meta.get("seed", "0"), 0),
			"era_id": _safe_str(meta.get("era_id", ""), ""),
			"active_hex": _safe_str(meta.get("active_hex", "0,0"), "0,0"),
			"active_hex_name": _safe_str(meta.get("active_hex_name", slot), slot),
			"sim_clock_sec": _safe_float(meta.get("sim_clock_sec", "0.0"), 0.0),
			"day_time_hours": _safe_float(meta.get("day_time_hours", "7.5"), 7.5),
			"squad_count": _safe_int(meta.get("squad_count", "0"), 0),
			"vehicle_count": _safe_int(meta.get("vehicle_count", "0"), 0),
			"structure_count": _safe_int(meta.get("structure_count", "0"), 0),
			"error": String(read_res.get("error", "")),
		})

	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta: int = int(a["saved_utc"])
		var tb: int = int(b["saved_utc"])
		if ta != tb:
			return ta > tb
		return String(a["slot"]) < String(b["slot"])
	)
	return out


func delete_save(slot_name: String) -> bool:
	var clean_slot: String = _sanitize_slot_name(slot_name)
	if clean_slot.is_empty():
		return false
	var path: String = _save_path(clean_slot)
	if not FileAccess.file_exists(path):
		return false
	return DirAccess.remove_absolute(path) == OK


# ==============================================================================
# Internal Bootstrap & World Construction Helpers
# ==============================================================================

func _normalize_campaign_config(world_config: Dictionary) -> Dictionary:
	var west_fac: String = _safe_str(world_config.get("west_faction", "west"), "west").strip_edges()
	var east_fac: String = _safe_str(world_config.get("east_faction", "east"), "east").strip_edges()
	if west_fac.is_empty():
		west_fac = "west"
	if east_fac.is_empty() or east_fac == west_fac:
		east_fac = "east" if west_fac != "east" else "syndicate"

	var p_fac: String = _safe_str(world_config.get("player_faction", west_fac), west_fac).strip_edges()
	if p_fac != west_fac and p_fac != east_fac:
		p_fac = west_fac
	var e_fac: String = east_fac if p_fac == west_fac else west_fac

	var cfg: Dictionary = {
		"seed": _safe_int(world_config.get("seed", 1944), 1944),
		"biome_mix": _safe_str(world_config.get("biome_mix", "mixed"), "mixed"),
		"resource_density": clampf(_safe_float(world_config.get("resource_density", 1.0), 1.0), 0.25, 2.5),
		"era_id": _safe_str(world_config.get("era_id", "ww2_western_front"), "ww2_western_front"),
		"west_faction": west_fac,
		"east_faction": east_fac,
		"player_faction": p_fac,
		"enemy_faction": e_fac,
		"opening": "front" if _safe_str(world_config.get("opening", "quiet"), "quiet") == "front" else "quiet",
		"campaign_name": _safe_str(world_config.get("campaign_name", ""), "").strip_edges(),
		"enemy_doctrine": _safe_str(world_config.get("enemy_doctrine", "methodical"), "methodical"),
		"starter_guard": _safe_bool(world_config.get("starter_guard", true), true),
		"offline_persistence": _safe_bool(world_config.get("offline_persistence", false), false),
		"permadeath_enabled": _safe_bool(world_config.get("permadeath_enabled", false), false),
		"human_layer_enabled": _safe_bool(world_config.get("human_layer_enabled", true), true),
		"seasonal_drift_enabled": _safe_bool(world_config.get("seasonal_drift_enabled", false), false),
		"medical_realism_level": clampi(_safe_int(world_config.get("medical_realism_level", 1), 1), 0, 2),
		"artillery_difficulty": clampi(_safe_int(world_config.get("artillery_difficulty", 1), 1), 0, 3),
	}
	if world_config.has("radius"):
		cfg["radius"] = clampi(_safe_int(world_config["radius"], 4), 1, 12)
	elif world_config.has("size_preset"):
		cfg["size_preset"] = world_config["size_preset"]
	else:
		cfg["radius"] = 4
	if world_config.has("water_level"):
		cfg["water_level"] = clampf(_safe_float(world_config["water_level"], 0.28), 0.0, 0.70)
	if world_config.has("victory_town_ratio"):
		cfg["victory_town_ratio"] = clampf(_safe_float(world_config["victory_town_ratio"], 0.75), 0.51, 1.0)
	if world_config.has("starting_manpower"):
		cfg["starting_manpower"] = maxf(1.0, _safe_float(world_config["starting_manpower"], 1000.0))
	return cfg


func _apply_campaign_toggles(src: Dictionary) -> void:
	if not is_instance_valid(GameState):
		return
	GameState.offline_persistence = _safe_bool(src.get("offline_persistence", false), false)
	GameState.permadeath_enabled = _safe_bool(src.get("permadeath_enabled", false), false)
	GameState.human_layer_enabled = _safe_bool(src.get("human_layer_enabled", true), true)
	GameState.seasonal_drift_enabled = _safe_bool(src.get("seasonal_drift_enabled", false), false)
	GameState.medical_realism_level = clampi(_safe_int(src.get("medical_realism_level", 1), 1), 0, 2)
	GameState.artillery_difficulty = clampi(_safe_int(src.get("artillery_difficulty", 1), 1), 0, 3)


func _capture_game_toggles() -> Dictionary:
	if not is_instance_valid(GameState):
		return {
			"offline_persistence": false,
			"permadeath_enabled": false,
			"human_layer_enabled": true,
			"seasonal_drift_enabled": false,
			"medical_realism_level": 1,
			"artillery_difficulty": 1,
		}
	return {
		"offline_persistence": bool(GameState.offline_persistence),
		"permadeath_enabled": bool(GameState.permadeath_enabled),
		"human_layer_enabled": bool(GameState.human_layer_enabled),
		"seasonal_drift_enabled": bool(GameState.seasonal_drift_enabled),
		"medical_realism_level": int(GameState.medical_realism_level),
		"artillery_difficulty": int(GameState.artillery_difficulty),
	}


func _apply_era_pack(era_id: String) -> void:
	if not is_instance_valid(EraLoader) or era_id.is_empty():
		return
	if EraLoader.pack(era_id).is_empty():
		EraLoader.find_packs()
	if not EraLoader.pack(era_id).is_empty():
		EraLoader.use(era_id)


func _choose_starting_hex(faction: String) -> Vector2i:
	var fallback_cap: Vector2i = hex_world.west_capital if faction == hex_world.west_faction else hex_world.east_capital
	if String(config.get("opening", "quiet")) == "quiet":
		return fallback_cap
	var best: Vector2i = fallback_cap
	var found: bool = false
	var best_score: float = INF
	for coord in hex_world.ordered_coords:
		var reg: Dictionary = hex_world.get_region(coord)
		if bool(reg.get("is_water", true)) or String(reg.get("owner", "")) != faction:
			continue
		if not bool(reg.get("is_frontline", false)):
			continue
		var score: float = float(HexMath.distance(coord, Vector2i.ZERO)) * 2.0
		if bool(reg.get("is_contested", false)):
			score -= 2.5
		if String(reg.get("terrain", "")) == "mountain":
			score += 4.0
		if bool(reg.get("is_capital", false)):
			score += 1.5
		if not found or score < best_score:
			found = true
			best_score = score
			best = coord
	return best


func _build_voxel_world_for_hex(coord: Vector2i) -> VoxelWorldData:
	var reg: Dictionary = hex_world.get_region(coord)
	var v_seed: int = int(reg.get("voxel_seed", hex_world.world_seed))
	var terrain: String = String(reg.get("terrain", "plains"))
	var reg_biome: String = String(reg.get("biome", "temperate"))
	var v_biome: String = "marsh" if terrain == "marsh" else reg_biome

	var relief_val: float = 0.85
	match terrain:
		"mountain":
			relief_val = 1.30
		"hills":
			relief_val = 1.10
		"pass":
			relief_val = 1.00
		"marsh":
			relief_val = 0.50
		"coast":
			relief_val = 0.65
		"plains":
			relief_val = 0.70
		"forest":
			relief_val = 0.85

	# Build tactical road polyline across active sector (E-W main supply road + gate spurs).
	var road_pts := PackedVector2Array([
		Vector2(-460.0, 0.0),
		Vector2(-120.0, 0.0),
		Vector2(0.0, 0.0),
		Vector2(180.0, 0.0),
		Vector2(460.0, 0.0),
	])

	var river_pts := PackedVector2Array()
	if int(reg.get("river_mask", 0)) != 0:
		# Route tactical river cleanly across mid-no-man's-land clear of both starting bases.
		river_pts = PackedVector2Array([
			Vector2(195.0, -450.0),
			Vector2(170.0, -140.0),
			Vector2(185.0, 120.0),
			Vector2(210.0, 450.0),
		])

	return VoxelWorldData.new(v_seed, v_biome, relief_val, river_pts, road_pts)


func _build_starter_structure(def_id: String, faction: String, hex_coord: Vector2i, x: float, z: float, yaw_rad: float = 0.0) -> String:
	var y: float = voxel_world.surface_y(x, z) if voxel_world != null else 0.0
	var pos := Vector3(x, y, z)
	var place_res: Dictionary = base_builder.place_blueprint(def_id, faction, hex_coord, pos, yaw_rad, Vector3.ZERO, 0.0, 0.0)
	if not bool(place_res.get("ok", false)):
		return ""
	var sid: String = String(place_res["id"])
	var cost: Dictionary = BaseCatalog.upgrade_cost(def_id, 1)
	var work_req: float = BaseCatalog.work_for_tier(def_id, 1)
	var mats: Dictionary = cost.duplicate(true)
	base_builder.work_structure(sid, work_req, mats)

	var def: Dictionary = BaseCatalog.get_def(def_id)
	if bool(def.get("provides_stockpile", false)):
		var cap: int = int(def.get("stockpile_cap", 500))
		stockpiles[sid] = Stockpile.new(sid, cap)
	return sid


func _bootstrap_player_base(hex_coord: Vector2i) -> Array[String]:
	var placed: Array[String] = []
	# Spaced cleanly inside x in [-90..40]; power_generator sits within 25 m of refinery/factory/garage (15 MW exact).
	var layout: Array[Dictionary] = [
		{"def": "town_hall", "x": -20.0, "z": 0.0, "yaw": -PI * 0.5},
		{"def": "armory", "x": 8.0, "z": -18.0, "yaw": -PI * 0.5},
		{"def": "barracks", "x": 8.0, "z": 18.0, "yaw": -PI * 0.5},
		{"def": "storage_depot", "x": -54.0, "z": 4.0, "yaw": 0.0},
		{"def": "power_generator", "x": -54.0, "z": -28.0, "yaw": 0.0},
		{"def": "refinery", "x": -76.0, "z": -28.0, "yaw": 0.0},
		{"def": "factory", "x": -54.0, "z": -49.0, "yaw": 0.0},
		{"def": "vehicle_garage", "x": -33.0, "z": -28.0, "yaw": 0.0},
		{"def": "watchtower", "x": 36.0, "z": 0.0, "yaw": -PI * 0.5},
	]

	var ids_by_def: Dictionary = {}
	for entry in layout:
		var def_id: String = String(entry["def"])
		var sid: String = _build_starter_structure(def_id, player_faction, hex_coord, float(entry["x"]), float(entry["z"]), float(entry["yaw"]))
		if not sid.is_empty():
			placed.append(sid)
			ids_by_def[def_id] = sid

	# Stock primary Armory & Storage Depot with full starter combat + industrial supplies.
	if ids_by_def.has("armory"):
		var arm_id: String = String(ids_by_def["armory"])
		var arm_sp: Stockpile = stockpiles[arm_id]
		_stock_frontline_armory(arm_sp, true)
		economy.register_depot(arm_id, hex_coord, player_faction, arm_sp, true)

	if ids_by_def.has("storage_depot"):
		var dep_id: String = String(ids_by_def["storage_depot"])
		var dep_sp: Stockpile = stockpiles[dep_id]
		_stock_frontline_armory(dep_sp, true)
		economy.register_depot(dep_id, hex_coord, player_faction, dep_sp, true)

	if ids_by_def.has("town_hall"):
		var th_id: String = String(ids_by_def["town_hall"])
		var th_sp: Stockpile = stockpiles[th_id]
		th_sp.add_material("bmats", 400)
		th_sp.add_unboxed("soldier_supplies", 20)
		th_sp.add_unboxed("garrison_supplies", 100)

	if ids_by_def.has("refinery"):
		var ref_id: String = String(ids_by_def["refinery"])
		var ref_sp: Stockpile = stockpiles[ref_id]
		ref_sp.add_raw("salvage", 600)
		ref_sp.add_raw("components", 200)
		ref_sp.add_raw("sulfur", 100)
		ref_sp.add_raw("crude_oil", 90)
		ref_sp.add_raw("coal", 200)
		ref_sp.add_material("bmats", 200)
		ref_sp.add_material("diesel", 150)
		economy.register_refinery(ref_id, hex_coord, ref_sp)

	if ids_by_def.has("factory"):
		var fac_id: String = String(ids_by_def["factory"])
		var fac_sp: Stockpile = stockpiles[fac_id]
		fac_sp.add_material("bmats", 600)
		fac_sp.add_material("rmats", 80)
		fac_sp.add_material("emats", 80)
		fac_sp.add_material("hemats", 20)
		economy.register_factory(fac_id, hex_coord, false, fac_sp)

	if ids_by_def.has("vehicle_garage"):
		var gar_id: String = String(ids_by_def["vehicle_garage"])
		var gar_sp: Stockpile = stockpiles[gar_id]
		gar_sp.add_material("bmats", 400)
		gar_sp.add_material("rmats", 200)
		gar_sp.add_material("diesel", 200)
		gar_sp.add_material("petrol", 100)
		economy.register_garage(gar_id, hex_coord, gar_sp)

	return placed


func _bootstrap_enemy_base(hex_coord: Vector2i) -> Array[String]:
	var placed: Array[String] = []
	# Opposite side of active hex (x in [280..420]), completely fog-of-war gated.
	var layout: Array[Dictionary] = [
		{"def": "fob", "x": 355.0, "z": 0.0, "yaw": PI * 0.5},
		{"def": "armory", "x": 375.0, "z": -16.0, "yaw": PI * 0.5},
		{"def": "barracks", "x": 375.0, "z": 16.0, "yaw": PI * 0.5},
		{"def": "storage_depot", "x": 402.0, "z": 0.0, "yaw": PI * 0.5},
		{"def": "rifle_pillbox", "x": 305.0, "z": -18.0, "yaw": PI * 0.5},
		{"def": "mg_pillbox", "x": 305.0, "z": 18.0, "yaw": PI * 0.5},
		{"def": "watchtower", "x": 320.0, "z": 0.0, "yaw": PI * 0.5},
	]

	var ids_by_def: Dictionary = {}
	for entry in layout:
		var def_id: String = String(entry["def"])
		var sid: String = _build_starter_structure(def_id, enemy_faction, hex_coord, float(entry["x"]), float(entry["z"]), float(entry["yaw"]))
		if not sid.is_empty():
			placed.append(sid)
			ids_by_def[def_id] = sid

	if ids_by_def.has("armory"):
		var arm_id: String = String(ids_by_def["armory"])
		var arm_sp: Stockpile = stockpiles[arm_id]
		_stock_frontline_armory(arm_sp, false)
		economy.register_depot(arm_id, hex_coord, enemy_faction, arm_sp, true)

	if ids_by_def.has("storage_depot"):
		var dep_id: String = String(ids_by_def["storage_depot"])
		var dep_sp: Stockpile = stockpiles[dep_id]
		_stock_frontline_armory(dep_sp, false)
		economy.register_depot(dep_id, hex_coord, enemy_faction, dep_sp, true)

	if ids_by_def.has("fob"):
		var fob_id: String = String(ids_by_def["fob"])
		var fob_sp: Stockpile = stockpiles[fob_id]
		fob_sp.add_material("bmats", 300)
		fob_sp.add_unboxed("soldier_supplies", 20)
		fob_sp.add_unboxed("garrison_supplies", 80)

	return placed


func _stock_frontline_armory(sp: Stockpile, is_player: bool) -> void:
	var scale: float = 1.0 if is_player else 0.70
	sp.add_material("bmats", roundi(1200.0 * scale))
	sp.add_material("rmats", roundi(120.0 * scale))
	sp.add_material("emats", roundi(100.0 * scale))
	sp.add_material("concrete", roundi(80.0 * scale))
	sp.add_material("diesel", roundi(300.0 * scale))
	sp.add_material("petrol", roundi(120.0 * scale))
	sp.add_raw("salvage", roundi(600.0 * scale))
	sp.add_raw("components", roundi(200.0 * scale))
	sp.add_unboxed("soldier_supplies", 40 if is_player else 30)
	sp.add_unboxed("garrison_supplies", 100 if is_player else 80)

	var starter_crates: Dictionary = {
		"bolt_rifle": 4,
		"semi_rifle": 3,
		"assault_rifle": 2,
		"carbine": 3,
		"smg": 4,
		"lmg": 3,
		"sniper_rifle": 2,
		"pistol": 3,
		"rpg_launcher": 3,
		"at_rifle": 2,
		"ammo_rifle": 6,
		"ammo_smg": 5,
		"ammo_mg": 4,
		"ammo_sniper": 2,
		"rocket_at": 3,
		"ammo_at_rifle": 2,
		"hammer": 3,
		"shovel": 3,
		"sledgehammer": 2,
		"wrench": 3,
		"binoculars": 2,
		"radio_backpack": 2,
		"bandage": 4,
		"first_aid_kit": 2,
		"trauma_kit": 2,
		"blood_plasma": 2,
		"frag_grenade": 4,
		"smoke_grenade": 4,
		"at_grenade": 2,
		"mine_at": 2,
		"shell_tank_75": 4,
		"shell_arty_105": 4,
		"shell_mortar_81": 2,
		"uniform_infantry": 3,
		"uniform_medic": 2,
		"uniform_engineer": 2,
		"uniform_recon": 1,
		"uniform_tanker": 2,
		"gas_mask": 2,
		"soldier_supplies": 4,
		"garrison_supplies": 2,
	}
	for item_id in starter_crates.keys():
		var qty: int = maxi(1, roundi(float(starter_crates[item_id]) * scale))
		sp.add_crates(String(item_id), qty)

	# Standing orders so backline convoys automatically replenish frontline stocks (D11).
	sp.set_standing_order("bmats", 400, 1200)
	sp.set_standing_order("rmats", 40, 120)
	sp.set_standing_order("diesel", 100, 300)
	sp.set_standing_order("soldier_supplies", 3, 8)
	sp.set_standing_order("garrison_supplies", 2, 5)
	sp.set_standing_order("bolt_rifle", 2, 5)
	sp.set_standing_order("ammo_rifle", 3, 8)
	sp.set_standing_order("bandage", 2, 5)


func _bootstrap_active_hex_fields(hex_coord: Vector2i) -> void:
	# Guarantee 2 nearby player-side procedural Resource Fields (salvage & components) in the active hex.
	var salv_pos := Vector3(-110.0, voxel_world.surface_y(-110.0, 42.0), 42.0)
	var comp_pos := Vector3(-96.0, voxel_world.surface_y(-96.0, -76.0), -76.0)
	economy.register_field("field_%s_salvage_starter" % HexMath.coord_key(hex_coord), hex_coord, salv_pos, "salvage", 50000, 600.0)
	economy.register_field("field_%s_components_starter" % HexMath.coord_key(hex_coord), hex_coord, comp_pos, "components", 30000, 360.0)

	# Also register procedural HexWorld resource fields present in the active hex.
	var reg: Dictionary = hex_world.get_region(hex_coord)
	for raw_f in reg.get("resource_fields", []):
		if not (raw_f is Dictionary):
			continue
		var f: Dictionary = raw_f
		var fid: String = String(f.get("id", ""))
		var ftype: String = String(f.get("type", "salvage"))
		if fid.is_empty() or economy.resource_fields.has(fid):
			continue
		var lp: Vector2 = f.get("local_pos", Vector2.ZERO)
		var fx: float = clampf(lp.x * 0.45, -360.0, 360.0)
		var fz: float = clampf(lp.y * 0.45, -360.0, 360.0)
		var fpos := Vector3(fx, voxel_world.surface_y(fx, fz), fz)
		economy.register_field(fid, hex_coord, fpos, ftype, int(f.get("max_yield", 30000)), float(f.get("regen_per_sec", 6.0)) * 60.0)


func _bootstrap_player_vehicles(hex_coord: Vector2i) -> Array[String]:
	var ids: Array[String] = []
	var specs: Array[Dictionary] = [
		{"bp": "logi_truck", "x": -24.0, "z": -38.0, "yaw": -PI * 0.5, "fuel": 0.85},
		{"bp": "harvester", "x": -38.0, "z": -38.0, "yaw": PI * 0.5, "fuel": 0.85},
		{"bp": "light_tank", "x": -14.0, "z": -38.0, "yaw": -PI * 0.5, "fuel": 0.85},
		{"bp": "towed_howitzer", "x": -6.0, "z": 28.0, "yaw": -PI * 0.5, "fuel": 0.0},
	]
	for spec in specs:
		var bp_id: String = String(spec["bp"])
		var vx: float = float(spec["x"])
		var vz: float = float(spec["z"])
		var vpos := Vector3(vx, voxel_world.surface_y(vx, vz), vz)
		var vid: String = vehicles.spawn_vehicle(bp_id, player_faction, hex_coord, vpos, float(spec["yaw"]), float(spec["fuel"]))
		if vid.is_empty():
			continue
		ids.append(vid)
		var vsp: Stockpile = vehicles.get_vehicle(vid)["stockpile"]
		match bp_id:
			"logi_truck":
				vsp.add_crates("ammo_rifle", 2)
				vsp.add_crates("soldier_supplies", 1)
			"light_tank":
				vsp.add_unboxed("shell_tank_75", 20)
				vsp.add_unboxed("ammo_mg", 10)
			"towed_howitzer":
				vsp.add_unboxed("shell_arty_105", 16)
	return ids


func _bootstrap_enemy_vehicles(hex_coord: Vector2i) -> void:
	var specs: Array[Dictionary] = [
		{"bp": "armored_car", "x": 335.0, "z": -26.0, "yaw": PI * 0.5, "fuel": 0.85},
		{"bp": "light_tank", "x": 342.0, "z": 26.0, "yaw": PI * 0.5, "fuel": 0.85},
		{"bp": "logi_truck", "x": 392.0, "z": -22.0, "yaw": PI * 0.5, "fuel": 0.80},
	]
	for spec in specs:
		var bp_id: String = String(spec["bp"])
		var vx: float = float(spec["x"])
		var vz: float = float(spec["z"])
		var vpos := Vector3(vx, voxel_world.surface_y(vx, vz), vz)
		var vid: String = vehicles.spawn_vehicle(bp_id, enemy_faction, hex_coord, vpos, float(spec["yaw"]), float(spec["fuel"]))
		if vid.is_empty():
			continue
		var vsp: Stockpile = vehicles.get_vehicle(vid)["stockpile"]
		if bp_id == "light_tank":
			vsp.add_unboxed("shell_tank_75", 18)
			vsp.add_unboxed("ammo_mg", 10)
		elif bp_id == "armored_car":
			vsp.add_unboxed("ammo_mg", 16)


func _bootstrap_backline_economy(active_coord: Vector2i) -> void:
	for coord in hex_world.ordered_coords:
		if coord == active_coord:
			continue
		var reg: Dictionary = hex_world.get_region(coord)
		if bool(reg.get("is_water", true)):
			continue
		var own: String = String(reg.get("owner", "neutral"))
		var ckey: String = HexMath.coord_key(coord)

		for raw_f in reg.get("resource_fields", []):
			if not (raw_f is Dictionary):
				continue
			var f: Dictionary = raw_f
			var fid: String = String(f.get("id", ""))
			if fid.is_empty() or economy.resource_fields.has(fid):
				continue
			var lp: Vector2 = f.get("local_pos", Vector2.ZERO)
			economy.register_field(
				fid,
				coord,
				Vector3(lp.x, 0.0, lp.y),
				String(f.get("type", "salvage")),
				int(f.get("max_yield", 30000)),
				float(f.get("regen_per_sec", 6.0)) * 60.0
			)

		if own != player_faction and own != enemy_faction:
			continue

		var is_cap: bool = bool(reg.get("is_capital", false))
		var is_front: bool = bool(reg.get("is_frontline", false))
		for raw_ind in reg.get("industry", []):
			var ind: String = String(raw_ind)
			var fac_id: String = "hex_%s_%s_%s" % [own, ckey, ind]
			var sp := Stockpile.new(fac_id, 1000 if is_cap else 500)
			stockpiles[fac_id] = sp
			match ind:
				"refinery":
					sp.add_raw("salvage", 2000 if is_cap else 800)
					sp.add_raw("components", 600 if is_cap else 200)
					sp.add_material("bmats", 1500 if is_cap else 500)
					sp.add_material("diesel", 400 if is_cap else 150)
					economy.register_refinery(fac_id, coord, sp)
				"factory":
					sp.add_material("bmats", 1200 if is_cap else 500)
					sp.add_material("rmats", 150 if is_cap else 60)
					sp.add_material("emats", 120 if is_cap else 40)
					economy.register_factory(fac_id, coord, false, sp)
				"mpf":
					sp.add_material("bmats", 2500)
					sp.add_material("rmats", 300)
					sp.add_material("emats", 250)
					economy.register_factory(fac_id, coord, true, sp)
				"vehicle_garage":
					sp.add_material("bmats", 800 if is_cap else 300)
					sp.add_material("rmats", 250 if is_cap else 100)
					economy.register_garage(fac_id, coord, sp)
				"storage_depot", "seaport":
					if is_cap or not is_front:
						sp.add_material("bmats", 4000 if is_cap else 1600)
						sp.add_material("rmats", 400 if is_cap else 160)
						sp.add_material("emats", 300 if is_cap else 120)
						sp.add_material("diesel", 1200 if is_cap else 400)
						sp.add_material("petrol", 500 if is_cap else 200)
						sp.add_crates("bolt_rifle", 12 if is_cap else 5)
						sp.add_crates("ammo_rifle", 20 if is_cap else 8)
						sp.add_crates("soldier_supplies", 15 if is_cap else 6)
						sp.add_crates("garrison_supplies", 10 if is_cap else 4)
						sp.add_crates("bandage", 10 if is_cap else 4)
					economy.register_depot(fac_id, coord, own, sp, is_front)


func _equip_commander_loadout(armory_sp: Stockpile) -> void:
	player_loadout.pull_item(armory_sp, "uniform_infantry", 1)
	player_loadout.pull_item(armory_sp, "carbine", 1)
	player_loadout.pull_item(armory_sp, "pistol", 1)
	player_loadout.pull_item(armory_sp, "binoculars", 1)
	player_loadout.pull_item(armory_sp, "hammer", 1)
	player_loadout.pull_item(armory_sp, "shovel", 1)
	player_loadout.pull_item(armory_sp, "sledgehammer", 1)
	player_loadout.pull_item(armory_sp, "ammo_rifle", 3)
	player_loadout.pull_item(armory_sp, "ammo_smg", 2)
	player_loadout.pull_item(armory_sp, "bandage", 2)
	player_loadout.pull_item(armory_sp, "smoke_grenade", 1)
	player_loadout.set_active_slot("primary")
	player_loadout.reload_active()
	player_loadout.set_active_slot("secondary")
	player_loadout.reload_active()
	player_loadout.set_active_slot("primary")


# ==============================================================================
# Internal Simulation & Combat Helpers
# ==============================================================================

func _bind_vehicle_signals() -> void:
	if vehicles == null:
		return
	if not vehicles.vehicle_fired.is_connected(_on_vehicle_fired):
		vehicles.vehicle_fired.connect(_on_vehicle_fired)


func _on_vehicle_fired(veh_id: String, weapon_id: String, muzzle_pos: Vector3, dir: Vector3, shell_id: String) -> void:
	if vehicles == null:
		return
	var veh: Dictionary = vehicles.get_vehicle(veh_id)
	if veh.is_empty():
		return
	var faction: String = String(veh.get("faction", ""))
	var fire_id: String = shell_id if ItemCatalog.has_item(shell_id) and float(ItemCatalog.get_item(shell_id).get("damage", 0.0)) > 0.0 else weapon_id
	resolve_weapon_fire(muzzle_pos, dir, fire_id, faction)


func _spawn_completed_garage_vehicles() -> void:
	var completed: Array[Dictionary] = economy.pop_completed_vehicles()
	if completed.is_empty() or vehicles == null:
		return
	var active_hc: Vector2i = hex_world.active_hex if hex_world != null else Vector2i.ZERO
	for rec in completed:
		var bp_id: String = String(rec.get("vehicle_id", ""))
		var fac: String = String(rec.get("faction", ""))
		var hc: Vector2i = Vector2i(rec.get("hex_coord", active_hc))
		var gar_id: String = String(rec.get("garage_id", ""))
		var spawn_pos := Vector3.ZERO
		if base_builder != null and base_builder.structures.has(gar_id):
			var g_pos: Vector3 = base_builder.structures[gar_id]["pos"]
			var slot_off: float = float(vehicles.vehicles.size() % 5) * 6.0 - 12.0
			spawn_pos = g_pos + Vector3(slot_off, 0.0, -11.0)
		if hc == active_hc and voxel_world != null:
			spawn_pos.y = voxel_world.surface_y(spawn_pos.x, spawn_pos.z)
		var vid: String = vehicles.spawn_vehicle(bp_id, fac, hc, spawn_pos, 0.0, 0.0)
		if not vid.is_empty() and fac == player_faction:
			var bp_name: String = String(ItemCatalog.get_vehicle(bp_id).get("name", bp_id))
			if country != null:
				push_radio("Vehicle Garage", "A new %s has left the garage at %s." % [bp_name.to_lower(), hex_world.get_region(hc)["name"]], "normal", hc)
			else:
				push_radio("Vehicle Garage", "Completed assembly of %s (%s). Ready for fueling." % [bp_name, vid], "normal", hc)


func _align_active_hex_vehicles_to_terrain() -> void:
	if voxel_world == null or hex_world == null or vehicles == null:
		return
	var active_hc: Vector2i = hex_world.active_hex
	for raw_vid in vehicles.vehicles.keys():
		var veh: Dictionary = vehicles.vehicles[raw_vid]
		if bool(veh.get("destroyed", false)):
			continue
		if Vector2i(veh.get("hex_coord", Vector2i.ZERO)) != active_hc:
			continue
		var p: Vector3 = veh["pos"]
		p.y = voxel_world.surface_y(p.x, p.z)
		veh["pos"] = p


func _provide_garrison_supplies(faction: String, hex_coord: Vector2i, units_due: float) -> bool:
	if country != null:
		return country.town(hex_coord).get("faction", "") == faction # assumption: a held base looks after its buildings
	var need: int = maxi(1, ceili(units_due))
	if base_builder == null:
		return false
	for s in base_builder.structures_in_hex(hex_coord, faction):
		if String(s.get("state", "")) != "built":
			continue
		var sp: Stockpile = get_stockpile(String(s["id"]))
		if sp == null:
			continue
		while sp.get_unboxed("garrison_supplies") < need and sp.get_crates("garrison_supplies") > 0:
			if sp.unbox_crates("garrison_supplies", 1) <= 0:
				break
		if sp.get_unboxed("garrison_supplies") >= need:
			sp.take_unboxed("garrison_supplies", need)
			return true
	return false


func _update_weather_for_state() -> void:
	var biome_str: String = voxel_world.biome if voxel_world != null else "temperate"
	var seed_phase: float = float((hex_world.world_seed if hex_world != null else 1944) % 97) * 0.13
	var t_hr: float = sim_clock_sec / REAL_SEC_PER_GAME_HOUR
	var rain_wave: float = 0.5 + 0.5 * sin(t_hr * 0.42 + seed_phase)
	var fog_wave: float = 0.5 + 0.5 * cos(t_hr * 0.31 + seed_phase * 1.7)
	var dawn_fog_boost: float = 0.12 if (day_time_hours >= 5.0 and day_time_hours <= 8.5) else 0.0

	match biome_str:
		"arid":
			weather_rain = clampf(rain_wave * 0.06, 0.0, 0.12)
			weather_fog = clampf(0.06 + fog_wave * 0.14, 0.04, 0.25)
		"marsh":
			weather_rain = clampf(0.18 + rain_wave * 0.52, 0.05, 0.85)
			weather_fog = clampf(0.24 + fog_wave * 0.36 + dawn_fog_boost, 0.15, 0.72)
		"winter", "alpine":
			weather_rain = clampf(0.12 + rain_wave * 0.45, 0.05, 0.75)
			weather_fog = clampf(0.14 + fog_wave * 0.34 + dawn_fog_boost, 0.08, 0.65)
		_:
			weather_rain = clampf(0.08 + rain_wave * 0.42, 0.0, 0.75)
			weather_fog = clampf(0.10 + fog_wave * 0.28 + dawn_fog_boost, 0.05, 0.60)


func _release_current_possession() -> void:
	if possessed_kind == "soldier" and not possessed_id.is_empty() and deployment != null:
		deployment.set_controller(possessed_id, "AI")
	elif possessed_kind == "vehicle" and not possessed_id.is_empty() and vehicles != null:
		vehicles.exit_seat(possessed_id, PLAYER_ACTOR_ID)


func _unseat_ai_occupant(veh_id: String, actor_id: String) -> void:
	vehicles.exit_seat(veh_id, actor_id)
	if deployment != null and deployment.soldiers.has(actor_id):
		var sol: Dictionary = deployment.soldiers[actor_id]
		sol["vehicle_id"] = ""
		sol["seat_idx"] = -1


func _enforce_field_or_hq_mode(target_mode: int) -> void:
	if not is_instance_valid(GameState):
		return
	GameState.set_mode(target_mode)
	if GameState.time_speed != 1.0:
		GameState.set_time_speed(1.0)


func _relink_economy_stockpiles() -> void:
	if economy == null:
		return
	for facility_map in [economy.refineries, economy.factories, economy.garages, economy.depots]:
		var fmap: Dictionary = facility_map
		for raw_id in fmap.keys():
			var fid: String = String(raw_id)
			var rec: Dictionary = fmap[fid]
			# The economy keeps track of which buildings share a store, so its copy wins.
			if stockpiles.has(fid) and rec.get("stockpile") is Stockpile:
				stockpiles[fid] = rec["stockpile"] as Stockpile


func _find_faction_facility_stockpile(faction: String, hex_coord: Vector2i, def_id: String) -> Stockpile:
	if base_builder == null:
		return null
	for s in base_builder.structures_in_hex(hex_coord, faction):
		if String(s.get("state", "")) == "built" and String(s.get("def_id", "")) == def_id:
			var sp: Stockpile = get_stockpile(String(s["id"]))
			if sp != null:
				return sp
	return null


func _soldier_in_hex(sol: Dictionary, hex_coord: Vector2i) -> bool:
	var sq_id: String = String(sol.get("squad_id", ""))
	if deployment != null and deployment.squads.has(sq_id):
		return Vector2i(deployment.squads[sq_id].get("hex_coord", Vector2i.ZERO)) == hex_coord
	return true


func _resolve_weapon_spec(weapon_id: String) -> Dictionary:
	var item: Dictionary = ItemCatalog.get_item(weapon_id)
	if not item.is_empty():
		var dmg: float = float(item.get("damage", 0.0))
		var pen: float = float(item.get("penetration_mm", 0.0))
		var rng: float = float(item.get("range_m", 300.0))
		var vel: float = float(item.get("muzzle_vel_mps", 760.0))
		var splash: float = float(item.get("splash_radius_m", 0.0))
		var cal: String = String(item.get("caliber", "")).to_lower()
		var skind: String = _classify_shell_kind(pen, splash, cal)
		return {
			"damage": dmg,
			"penetration_mm": pen,
			"range_m": rng if rng > 0.0 else 300.0,
			"muzzle_vel_mps": vel,
			"splash_radius_m": splash,
			"shell_kind": skind,
		}

	# Check vehicle mounted weapons by weapon ID (e.g. "main_cannon_75", "howitzer_105", "turret_hmg").
	for raw_bp in ItemCatalog.VEHICLE_BLUEPRINTS.values():
		var bp: Dictionary = raw_bp
		for raw_w in bp.get("weapons", []):
			var w: Dictionary = raw_w
			if String(w.get("id", "")) == weapon_id:
				var ammo_def: Dictionary = ItemCatalog.get_item(String(w.get("ammo_id", "")))
				var pen: float = float(w.get("penetration_mm", ammo_def.get("penetration_mm", 10.0)))
				var splash: float = float(ammo_def.get("splash_radius_m", 0.0))
				var cal: String = String(ammo_def.get("caliber", "")).to_lower()
				var vel: float = float(ammo_def.get("muzzle_vel_mps", 800.0))
				if vel <= 0.0:
					vel = 800.0
				return {
					"damage": float(w.get("damage", 70.0)),
					"penetration_mm": pen,
					"range_m": float(w.get("range_m", 500.0)),
					"muzzle_vel_mps": vel,
					"splash_radius_m": splash,
					"shell_kind": _classify_shell_kind(pen, splash, cal),
				}

	return {
		"damage": 55.0,
		"penetration_mm": 8.0,
		"range_m": 250.0,
		"muzzle_vel_mps": 760.0,
		"splash_radius_m": 0.0,
		"shell_kind": "ballistic",
	}


static func _classify_shell_kind(pen_mm: float, splash_radius_m: float, caliber: String) -> String:
	if splash_radius_m > 0.0 and (caliber.contains("_he") or caliber == "frag" or caliber == "demolition" or caliber == "napalm"):
		return "he"
	if pen_mm >= 25.0 or caliber.contains("heat") or caliber.contains("ap") or caliber.contains("atgm"):
		return "ap"
	return "ballistic"


static func _ray_sphere_hit_t(origin: Vector3, dir: Vector3, center: Vector3, radius: float, max_t: float) -> float:
	var oc: Vector3 = origin - center
	var b: float = oc.dot(dir)
	var c: float = oc.dot(oc) - radius * radius
	var disc: float = b * b - c
	if disc < 0.0:
		return -1.0
	var sqrt_d: float = sqrt(disc)
	var t0: float = -b - sqrt_d
	if t0 >= 0.0 and t0 <= max_t:
		return t0
	var t1: float = -b + sqrt_d
	if t1 >= 0.0 and t1 <= max_t:
		return t1
	return -1.0


func _ray_voxel_hit_t(origin: Vector3, dir: Vector3, max_t: float) -> float:
	var step_m: float = maxf(VOXEL_RAY_STEP_M, max_t / 160.0)
	var prev_t: float = 0.2
	var t: float = prev_t
	while t <= max_t:
		if voxel_world.density_at(origin + dir * t) <= 0.0:
			var lo: float = prev_t
			var hi: float = t
			for _i in range(6):
				var mid: float = (lo + hi) * 0.5
				if voxel_world.density_at(origin + dir * mid) <= 0.0:
					hi = mid
				else:
					lo = mid
			return hi
		prev_t = t
		t += step_m
	if voxel_world.density_at(origin + dir * max_t) <= 0.0:
		return max_t
	return -1.0


func _save_path(clean_slot: String) -> String:
	return "%s/%s.sqlite" % [save_dir, clean_slot]


static func _sanitize_slot_name(slot_name: String) -> String:
	var trimmed: String = slot_name.strip_edges()
	if trimmed.is_empty():
		return ""
	var out: String = ""
	for i in range(trimmed.length()):
		var ch: String = trimmed.substr(i, 1)
		var code: int = ch.unicode_at(0)
		var is_alnum: bool = (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122)
		if is_alnum or ch == "_" or ch == "-":
			out += ch
	return out


static func _table_rows(tables: Dictionary, table_name: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not tables.has(table_name):
		return out
	var tdict: Dictionary = tables[table_name]
	var cols: Array = tdict.get("columns", [])
	for raw_row in tdict.get("rows", []):
		if not (raw_row is Array):
			continue
		var row: Array = raw_row
		var rec: Dictionary = {}
		for i in range(mini(cols.size(), row.size())):
			var cname: String = String(cols[i][0]) if cols[i] is Array else String(cols[i])
			rec[cname] = row[i]
		out.append(rec)
	return out


static func _safe_str(val: Variant, fallback: String) -> String:
	if val is String or val is StringName:
		return String(val)
	return fallback


static func _safe_int(val: Variant, fallback: int) -> int:
	if val is int:
		return val
	if val is float and is_finite(val):
		return int(val)
	if val is String and (val as String).strip_edges().is_valid_int():
		return (val as String).strip_edges().to_int()
	return fallback


static func _safe_float(val: Variant, fallback: float) -> float:
	if val is float and is_finite(val):
		return val
	if val is int:
		return float(val)
	if val is String and (val as String).strip_edges().is_valid_float():
		var f: float = (val as String).strip_edges().to_float()
		return f if is_finite(f) else fallback
	return fallback


static func _safe_bool(val: Variant, fallback: bool) -> bool:
	if val is bool:
		return val
	if val is int:
		return val != 0
	return fallback


static func _decode_vec2i(raw: Variant) -> Vector2i:
	if raw is Vector2i:
		return raw
	if raw is Array and (raw as Array).size() >= 2:
		var a: Array = raw
		return Vector2i(_safe_int(a[0], 0), _safe_int(a[1], 0))
	return Vector2i.ZERO


static func _decode_vec3(raw: Variant) -> Vector3:
	if raw is Vector3:
		return raw if (raw as Vector3).is_finite() else Vector3.ZERO
	if raw is Array and (raw as Array).size() >= 3:
		var a: Array = raw
		return Vector3(_safe_float(a[0], 0.0), _safe_float(a[1], 0.0), _safe_float(a[2], 0.0))
	return Vector3.ZERO
