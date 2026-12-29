class_name PlayerController
extends CharacterBody3D
## The one body the player wears at a time (D3, D4, D16). On foot he walks the simulation's own
## terrain with a rifle; in the truck he drives it; at the howitzer he lays and fires it.

signal status_feedback(message: String)
signal body_hit(strength: float)
signal crates_wanted(from: Dictionary) # [F] at a depot or lorry with empty hands
signal folder_wanted() # [Esc] on foot: the campaign menu

# assumption: speeds and handling below are feel, close to the AI's own movement speeds
const SPEED_WALK: float = 3.4
const SPEED_SPRINT: float = 5.6
const SPEED_CROUCH: float = 1.9
const SPEED_PRONE: float = 0.8
const CLIMB_MPS: float = 1.5
const STEP_UP_M: float = 0.38
const BODY_RADIUS_M: float = 0.34
const GUN_TRAVERSE_DEG_SEC: float = 9.0
const GUN_RANGE_MPS: float = 40.0
const GUN_DIAL_MIL_SEC: float = 60.0 # sight wheel on the manual steps; [Shift] turns it finely
const GUN_ELEVATE_MIL_SEC: float = 18.0
const FREELOOK_MAX_DEG: float = 95.0
const MOUSE_SENS: float = 0.0022
const EYE_HEIGHT: Array[float] = [0.75, 0.20, -0.52] # above the body centre: standing, crouched, prone
const TRUCK_SEAT: Vector3 = Vector3(-0.45, 2.10, -0.36)
const GUN_SEAT: Vector3 = Vector3(-0.62, 1.98, 1.45)
const HELD: Array[String] = ["interact"]

@export var truck_view_path: NodePath
@export var gun_view_path: NodePath

@onready var head: Node3D = $Head
@onready var fp_camera: Camera3D = $Head/FPCamera
@onready var tp_camera: Camera3D = $Head/TPCamera
@onready var interact_ray: RayCast3D = $Head/FPCamera/InteractRay

## Set by the HUD while a pick list is open, so the number keys and trigger are not shared.
var menu_open: bool = false
var weapon: WeaponView

var _is_third_person: bool = false
var _stance: int = 0
var _lean: float = 0.0
var _pitch: float = 0.0
var _look_yaw: float = 0.0
var _eye: float = EYE_HEIGHT[0]
var _target: Node = null
var _truck_view: Node3D
var _gun_view: Node3D
var _speed: float = 0.0
var _step_phase: float = 0.0
var _shake: float = 0.0
var _dig_sound: float = 0.0
var _reload_pressed: bool = false
var _crate: MeshInstance3D

func _ready() -> void:
	PlayerInput.register()
	_truck_view = get_node_or_null(truck_view_path) as Node3D
	_gun_view = get_node_or_null(gun_view_path) as Node3D
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	fp_camera.current = true
	fp_camera.near = 0.04
	fp_camera.far = 9000.0
	tp_camera.far = 9000.0
	weapon = WeaponView.new()
	weapon.visible = false # until the first frame of play places it; the opening menu shows this view
	fp_camera.add_child(weapon)
	weapon.message.connect(func(text: String) -> void: status_feedback.emit(text))
	weapon.equip(SectorSim.get_entity("hq_commander"))
	GameState.mode_changed.connect(_on_mode_changed)
	SectorSim.possession_changed.connect(_on_possession_changed)
	SectorSim.soldier_hit.connect(_on_soldier_hit)
	for fx in get_tree().get_nodes_in_group("battle_fx"):
		fx.ground_shake.connect(add_shake)
	_enter_body(SectorSim.possessed_entity_id)

func add_shake(strength: float) -> void:
	if UserSettings.values["shake"]:
		_shake = clampf(_shake + strength, 0.0, 1.4)

func _on_soldier_hit(id: String, amount: float) -> void:
	if id == SectorSim.possessed_entity_id:
		add_shake(0.6)
		body_hit.emit(clampf(amount / 60.0, 0.2, 1.0))

func _on_mode_changed(new_mode: GameState.Mode) -> void:
	var on_foot := new_mode == GameState.Mode.HQ_ON_FOOT or new_mode == GameState.Mode.FIELD_PERSONA
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on_foot else Input.MOUSE_MODE_VISIBLE

func _on_possession_changed(previous_id: String, current_id: String) -> void:
	_enter_body(current_id)
	if previous_id.is_empty(): # a campaign was opened, or he woke up at headquarters
		return
	var ent := SectorSim.get_entity(current_id)
	if current_id == "hq_commander":
		status_feedback.emit("Back at headquarters.")
	else:
		status_feedback.emit("You are %s, %s.  [H] Return to HQ" % [ent.get("person", "at"), ent["display_name"]] if ent["kind"] == "infantry" else "%s.  [H] Return to HQ" % ent["display_name"])

func _enter_body(id: String) -> void:
	var ent := SectorSim.get_entity(id)
	if ent.is_empty():
		return
	velocity = Vector3.ZERO
	_lean = 0.0
	_pitch = 0.0
	_look_yaw = 0.0
	_speed = 0.0
	head.rotation = Vector3.ZERO
	head.position = Vector3(0.0, _eye, 0.0)
	var infantry: bool = ent["kind"] == "infantry"
	$Collision.disabled = not infantry
	if infantry:
		_stance = int(ent["stance"])
		global_position = ent["pos"]
		rotation = Vector3(0.0, float(ent["yaw_rad"]), 0.0)
		weapon.equip(ent)
	else:
		_set_third_person(false)

func _set_third_person(on: bool) -> void:
	_is_third_person = on
	fp_camera.current = not on
	tp_camera.current = on
	get_tree().call_group("soldier_views", "set_show_player", on)

func _entity() -> Dictionary:
	return SectorSim.get_entity(SectorSim.possessed_entity_id)

func _kind() -> String:
	return String(_entity().get("kind", "infantry"))

func can_act() -> bool:
	return GameState.current_mode == GameState.Mode.HQ_ON_FOOT or GameState.current_mode == GameState.Mode.FIELD_PERSONA

# ------------------------------------------------------------------ input

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("exit_station"):
		if not can_act():
			GameState.set_mode(GameState.Mode.HQ_ON_FOOT)
		elif not menu_open:
			folder_wanted.emit()
		return
	if not can_act():
		return
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if event.is_action_pressed("return_to_hq") and SectorSim.possessed_entity_id != "hq_commander":
		SectorSim.return_to_hq()
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look(event.relative)
		return
	match _kind():
		"truck":
			if event.is_action_pressed("reload_or_cargo"):
				status_feedback.emit(SectorSim.transfer_truck_cargo(SectorSim.possessed_entity_id))
		"artillery":
			if event.is_action_pressed("reload_or_cargo"):
				get_tree().call_group("sound_bank", "play_local", "breech", -8.0)
				status_feedback.emit(SectorSim.load_gun_shell(SectorSim.possessed_entity_id))
			elif event.is_action_pressed("fire_weapon"):
				status_feedback.emit(SectorSim.fire_gun(SectorSim.possessed_entity_id))
		_:
			_infantry_input(event)

func _infantry_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_third_person"):
		_set_third_person(not _is_third_person)
	elif event.is_action_pressed("crouch"):
		_stance = 0 if _stance == 1 else 1
	elif event.is_action_pressed("prone"):
		_stance = 0 if _stance == 2 else 2
	elif event.is_action_pressed("reload_or_cargo"):
		_reload_pressed = true
	elif event.is_action_pressed("bandage"):
		_bandage()
	elif event.is_action_pressed("tourniquet"):
		_tourniquet()
	elif event.is_action_pressed("throw_smoke"):
		_throw_smoke()
	elif event.is_action_pressed("interact"):
		_interact()

func _look(relative: Vector2) -> void:
	var sens := MOUSE_SENS * float(UserSettings.values["mouse"]) * (lerpf(1.0, 0.55, weapon.aim) if _kind() == "infantry" else 1.0)
	_pitch = clampf(_pitch - relative.y * sens * (-1.0 if UserSettings.values["invert"] else 1.0), deg_to_rad(-82.0), deg_to_rad(82.0))
	if _kind() == "infantry" and Input.is_action_pressed("freelook"):
		_look_yaw = clampf(_look_yaw - relative.x * sens, deg_to_rad(-FREELOOK_MAX_DEG), deg_to_rad(FREELOOK_MAX_DEG))
	elif _kind() == "infantry":
		rotation.y -= relative.x * sens
	else:
		_look_yaw = clampf(_look_yaw - relative.x * sens, deg_to_rad(-120.0), deg_to_rad(120.0))

func _bandage() -> void:
	var ent := _entity()
	if not (ent["activity"] as Dictionary).is_empty():
		return
	if float(ent["health"]) >= 75.0 and MedicalModel.bleeding(ent) <= 0.0:
		status_feedback.emit("You are not wounded.")
	elif int(ent["bandages"]) <= 0:
		status_feedback.emit("No bandages left.")
	else:
		SectorSim.infantry.start_activity(ent, "bandage")
		get_tree().call_group("sound_bank", "play_local", "cloth", -8.0)
		status_feedback.emit("Bandaging. Hold still.")

## Only on the elaborate setting, where a limb can bleed faster than a bandage can be tied.
func _tourniquet() -> void:
	var ent := _entity()
	if GameState.medical_realism_level < MedicalModel.ELABORATE or not (ent["activity"] as Dictionary).is_empty():
		return
	if MedicalModel.worst(ent, true).is_empty():
		status_feedback.emit("No arm or leg is bleeding.")
		return
	SectorSim.infantry.start_activity(ent, "tourniquet")
	get_tree().call_group("sound_bank", "play_local", "cloth", -8.0)
	status_feedback.emit("Tourniquet on. Get to a medic within two hours.")

func _throw_smoke() -> void:
	var ent := _entity()
	var aim_at := look_point(38.0)
	if SectorSim.pop_smoke(ent, aim_at):
		status_feedback.emit("Smoke out.")
	else:
		status_feedback.emit("Your squad has no smoke left." if not String(ent["squad"]).is_empty() else "You carry no smoke.")

## Where the player is looking on the ground, up to max_m away.
func look_point(max_m: float = 600.0) -> Vector2:
	var from := fp_camera.global_position
	var dir := -fp_camera.global_basis.z
	var d := 2.0
	while d < max_m:
		var p := from + dir * d
		if p.y <= SectorSim.terrain.height_at(p.x, p.z):
			return Vector2(p.x, p.z)
		d += maxf(1.0, d * 0.02)
	var far := from + Vector3(dir.x, 0.0, dir.z).normalized() * max_m
	return Vector2(far.x, far.z)

# ------------------------------------------------------------------ context actions on foot

func _nearby_casualty() -> Dictionary:
	for ent in SectorSim.entities.values():
		if ent.get("kind") == "infantry" and ent["faction"] == "friendly" and ent["status"] == "down" and not bool(ent["stable"]) and (ent["pos"] as Vector3).distance_to(global_position) < 2.3:
			return ent
	return {}

func _carrying() -> bool:
	return not String(_entity().get("carrying", "")).is_empty()

func _crates_in_reach() -> Dictionary:
	return {} if GameState.is_inside_hq else SectorSim.supply.source_near(Vector2(global_position.x, global_position.z))

func _cache_in_reach() -> bool:
	var ent := _entity()
	if String(ent["squad"]).is_empty():
		return false
	return SectorSim.cache_position(ent["squad"]).distance_to(Vector2(global_position.x, global_position.z)) < 2.8

func _interact() -> void:
	var ent := _entity()
	if _target != null:
		_target.interact()
		return
	if not (ent["activity"] as Dictionary).is_empty():
		return
	if _carrying():
		status_feedback.emit(SectorSim.supply.drop_crate(ent))
		get_tree().call_group("sound_bank", "play_local", "cloth", -6.0)
		return
	var hurt := _nearby_casualty()
	if not hurt.is_empty():
		SectorSim.infantry.start_activity(ent, "treat", hurt["id"])
		get_tree().call_group("sound_bank", "play_local", "cloth", -8.0)
	elif _cache_in_reach():
		SectorSim.infantry.start_activity(ent, "rearm")
		get_tree().call_group("sound_bank", "play_local", "cloth", -8.0)
	else:
		var from := _crates_in_reach()
		if not from.is_empty():
			crates_wanted.emit(from)

func _update_target() -> void:
	_target = null
	if interact_ray.is_colliding():
		var col := interact_ray.get_collider()
		if col != null and col.has_method("get_prompt") and col.has_method("interact"):
			if col is InteractableStation and SectorSim.possessed_entity_id != "hq_commander":
				return # the desks belong to the Commander
			_target = col
	if _target == null and SectorSim.possessed_entity_id == "hq_commander" and GameState.current_mode == GameState.Mode.HQ_ON_FOOT:
		var eye: Camera3D = $Head/FPCamera
		_target = InteractableStation.faced_from(eye.global_position, -eye.global_basis.z, get_tree().get_nodes_in_group("stations"))

func get_interact_prompt() -> String:
	if not can_act() or menu_open:
		return ""
	var ent := _entity()
	match _kind():
		"truck":
			if SectorSim.depot_distance(SectorSim.BACKLINE_DEPOT_POS, ent["id"]) <= SectorSim.DEPOT_INTERACT_RADIUS_M:
				return "[R] Load ammunition   [Tab] Choose a load"
			if SectorSim.depot_distance(SectorSim.FORWARD_DEPOT_POS, ent["id"]) <= SectorSim.DEPOT_INTERACT_RADIUS_M:
				return "[R] Unload at the Forward Depot"
			if int(ent["cargo"].get("shells", 0)) > 0 and SectorSim.supply.distance(SupplySim.SHELL_DUMP, ent["id"]) <= SectorSim.DEPOT_INTERACT_RADIUS_M:
				return "[R] Unload shells at the gun pit"
			return ""
		"artillery":
			return "" # the keys are written on the firing card
	var act: Dictionary = ent["activity"]
	if not act.is_empty():
		return {"bandage": "Bandaging…", "tourniquet": "Tying it off…", "treat": "Treating the casualty…", "rearm": "Filling your pouches…"}.get(act["kind"], "")
	if _target != null:
		return String(_target.call("get_prompt"))
	if _carrying():
		var to := SectorSim.supply.drop_near(ent)
		return "[F] %s" % to["text"] if not to.is_empty() else ""
	var hurt := _nearby_casualty()
	if not hurt.is_empty():
		return "[F] Treat %s" % hurt["person"]
	if not SectorSim.diggable_trench(ent).is_empty():
		return "Hold [F] Dig"
	if _cache_in_reach():
		return "[F] Take ammunition"
	if (float(ent["health"]) < 60.0 or MedicalModel.bleeding(ent) > 0.0) and int(ent["bandages"]) > 0:
		return "[B] Bandage your wound"
	var from := _crates_in_reach()
	if not from.is_empty():
		return "[F] Take a crate"
	return ""

# ------------------------------------------------------------------ per frame

func _physics_process(delta: float) -> void:
	if _kind() != "infantry":
		return
	_update_target()
	var ent := _entity()
	ent["digging"] = false
	if not can_act():
		velocity = Vector3.ZERO
		_speed = 0.0
		ent["moving"] = false
		return
	var held := Vector2(
		Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
		Input.get_action_strength("move_back") - Input.get_action_strength("move_forward")
	).limit_length(1.0)
	var busy: bool = not (ent["activity"] as Dictionary).is_empty()
	if Input.is_action_pressed("interact") and _target == null and held == Vector2.ZERO and not busy:
		ent["digging"] = not SectorSim.diggable_trench(ent).is_empty()
	var sprinting := _is_sprinting(held)
	var top: float = [SPEED_SPRINT if sprinting else SPEED_WALK, SPEED_CROUCH, SPEED_PRONE][_stance]
	top *= 1.0 - 0.45 * float(ent["fatigue"])
	top *= lerpf(1.0, 0.6, weapon.aim) * (0.0 if busy else 1.0) * (SupplySim.CARRY_SPEED if _carrying() else 1.0)
	var here := Vector2(global_position.x, global_position.z)
	top *= SectorSim.terrain.speed_at(here) * MedicalModel.speed_factor(ent)
	if sprinting:
		SectorSim.infantry.exert(ent, delta * 0.045)
	elif held.length() < 0.1:
		SectorSim.infantry.exert(ent, -delta * 0.020)

	var wish := (global_basis * Vector3(held.x, 0.0, held.y))
	wish.y = 0.0
	velocity = velocity.lerp(wish * top, 1.0 - exp(-11.0 * delta))
	velocity.y = 0.0
	var feet := global_position.y - InfantrySim.BODY_CENTER_M
	# A bank or trench wall higher than a step has to be climbed before walking on.
	var ahead := here + Vector2(velocity.x, velocity.z) * delta * 3.0
	var rise := SectorSim.terrain.height_at(ahead.x, ahead.y) - feet
	if rise > STEP_UP_M:
		velocity = Vector3.ZERO if rise > STEP_UP_M * 1.2 else velocity * 0.4
		feet += CLIMB_MPS * delta * held.length()
	move_and_slide()
	var p := _keep_out_of_buildings(Vector2(global_position.x, global_position.z))
	if SectorSim.terrain.depth_at(p) > maxf(SectorTerrain.WADE_M, SectorSim.terrain.depth_at(here)): # too deep to stand
		p = here
	var ground := SectorSim.terrain.height_at(p.x, p.y)
	if rise <= STEP_UP_M or feet > ground:
		feet = lerpf(feet, ground, 1.0 - exp(-14.0 * delta)) if feet - ground < 0.6 else feet - 5.0 * delta
	global_position = Vector3(p.x, maxf(feet, ground - 0.02) + InfantrySim.BODY_CENTER_M if rise <= STEP_UP_M else feet + InfantrySim.BODY_CENTER_M, p.y)
	_speed = p.distance_to(here) / maxf(delta, 0.0001)
	ent["stance"] = _stance
	ent["moving"] = _speed > 0.4
	SectorSim.sync_entity_transform(ent["id"], global_position, rotation.y)
	_footsteps(delta, ent)

func _is_sprinting(held: Vector2) -> bool:
	return Input.is_action_pressed("sprint") and not _carrying() and held.y < -0.4 and _stance == 0 and float(_entity()["fatigue"]) < 0.9 and MedicalModel.speed_factor(_entity()) >= 0.99 and weapon.aim < 0.2

func _footsteps(delta: float, ent: Dictionary) -> void:
	_step_phase += _speed * delta
	if _step_phase > (1.7 if _stance == 0 else 1.3):
		_step_phase = 0.0
		get_tree().call_group("sound_bank", "play_local", "step", -20.0 + minf(_speed, 6.0) * 1.2, 1.25 if GameState.is_inside_hq else 1.0)
	if ent["digging"]:
		_dig_sound -= delta
		if _dig_sound <= 0.0:
			_dig_sound = 1.45
			get_tree().call_group("sound_bank", "play_local", "dig", -9.0)

static func _push_out(p: Vector2, c: Vector2, size: Vector2, yaw: float) -> Vector2:
	var half := size * 0.5 + Vector2.ONE * (BODY_RADIUS_M + 0.2)
	var local := (p - c).rotated(yaw)
	if absf(local.x) >= half.x or absf(local.y) >= half.y:
		return p
	if half.x - absf(local.x) < half.y - absf(local.y):
		local.x = half.x * signf(local.x)
	else:
		local.y = half.y * signf(local.y)
	return c + local.rotated(-yaw)

## Pushes the player out of standing houses. Badly shelled ones can be entered.
func _keep_out_of_buildings(p: Vector2) -> Vector2:
	for b in SectorLayout.BUILDINGS:
		var c: Vector2 = b["c"]
		if float(b["dmg"]) <= 0.65 and p.distance_squared_to(c) < 400.0:
			p = _push_out(p, c, b["s"], deg_to_rad(float(b["yaw"])))
	for b in SectorSim.base.buildings.values():
		if Buildings.KINDS[b["kind"]].get("solid", false) and float(b["progress"]) > 0.3 and p.distance_squared_to(b["pos"]) < 400.0:
			p = _push_out(p, b["pos"], Buildings.KINDS[b["kind"]]["size"] - Vector2(1.0, 1.0), float(b["yaw"]))
	return p.clamp(Vector2(SectorLayout.MIN_X, SectorLayout.MIN_Z) + Vector2.ONE * 20.0, Vector2(SectorLayout.MIN_X, SectorLayout.MIN_Z) + Vector2.ONE * (SectorLayout.SIZE_M - 20.0))

func _process(delta: float) -> void:
	_shake = lerpf(_shake, 0.0, 1.0 - exp(-4.5 * delta))
	var t := Time.get_ticks_msec() * 0.001
	var jolt := Vector3(sin(t * 61.0), sin(t * 47.0 + 1.0), sin(t * 53.0 + 2.0)) * _shake * 0.022
	match _kind():
		"truck": _process_truck(delta, jolt)
		"artillery": _process_gun(delta, jolt)
		_: _process_infantry(delta, jolt)
	AudioAcoustics.set_listener_position(fp_camera.global_position)
	var p := global_position
	GameState.set_inside_hq(_kind() == "infantry" and absf(p.x) < 5.0 and absf(p.z) < 4.0 and p.y < 3.5)

var _trigger_body: String = ""
var _trigger_free: bool = false # the click that picked this man at the radio mustn't fire his rifle

func _process_infantry(delta: float, jolt: Vector3) -> void:
	if SectorSim.possessed_entity_id != _trigger_body or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_trigger_body = SectorSim.possessed_entity_id
		_trigger_free = false
	elif not Input.is_action_pressed("fire_weapon"):
		_trigger_free = true
	var ent := _entity()
	_lean = lerpf(_lean, Input.get_action_strength("lean_right") - Input.get_action_strength("lean_left") if can_act() else 0.0, 1.0 - exp(-9.0 * delta))
	_eye = lerpf(_eye, EYE_HEIGHT[_stance], 1.0 - exp(-9.0 * delta))
	var bob := sin(_step_phase * PI / 0.85) * 0.018 * clampf(_speed / 3.4, 0.0, 1.4) * (1.0 - 0.7 * weapon.aim)
	head.position = Vector3(_lean * 0.38, _eye + bob, 0.0)
	# Free look turns the head only; the body and the rifle keep facing the way he walks (D16)
	var freelook := Input.is_action_pressed("freelook") and can_act()
	if not freelook:
		_look_yaw = lerpf(_look_yaw, 0.0, 1.0 - exp(-12.0 * delta))
	head.rotation = Vector3(_pitch + weapon.recoil_pitch, _look_yaw, -_lean * deg_to_rad(10.0)) + jolt
	var held := Vector2(0.0, Input.get_action_strength("move_back") - Input.get_action_strength("move_forward"))
	var armed := can_act() and not _is_third_person and not GameState.is_inside_hq and not _carrying()
	weapon.visible = armed
	_show_crate(can_act() and _carrying() and not _is_third_person)
	var ready := can_act() and not GameState.is_inside_hq and not _carrying() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	weapon.tick(delta, ent, {
		"aim": ready and Input.is_action_pressed("aim"),
		"trigger": ready and _trigger_free and Input.is_action_pressed("fire_weapon"),
		"reload": ready and _reload_pressed,
		"sprinting": _is_sprinting(held) and _speed > 3.0,
		"digging": bool(ent.get("digging", false)),
		"menu": freelook or absf(_look_yaw) > 0.12,
		"speed": _speed,
		"camera": fp_camera
	})
	_reload_pressed = false
	fp_camera.fov = lerpf(float(UserSettings.values["fov"]), 46.0, smoothstep(0.0, 1.0, weapon.aim))

## The crate in his arms, low in the view.
func _show_crate(on: bool) -> void:
	if _crate == null:
		if not on:
			return
		_crate = MeshInstance3D.new()
		_crate.mesh = StructuresView.crate_mesh()
		_crate.position = Vector3(0.0, -0.80, -0.86)
		_crate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fp_camera.add_child(_crate)
	_crate.visible = on

func _process_truck(delta: float, jolt: Vector3) -> void:
	weapon.visible = false
	fp_camera.fov = 74.0
	if can_act():
		var throttle := Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
		var steer := Input.get_action_strength("move_left") - Input.get_action_strength("move_right")
		var bump := SectorSim.drive_truck(throttle, steer, delta * GameState.time_speed, SectorSim.possessed_entity_id)
		if bump > 1.0:
			add_shake(minf(0.8, bump * 0.1))
	_ride(_view_of(_truck_view), TRUCK_SEAT, jolt)

func _process_gun(delta: float, jolt: Vector3) -> void:
	weapon.visible = false
	fp_camera.fov = 70.0
	if can_act():
		var az_in := Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
		var rng_in := Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
		if absf(az_in) < 0.01 and absf(rng_in) < 0.01:
			pass
		elif GameState.artillery_difficulty >= 2:
			var fine := 0.12 if Input.is_action_pressed("sprint") else 1.0
			SectorSim.adjust_gun_dials(az_in * GUN_DIAL_MIL_SEC * fine * delta, rng_in * GUN_ELEVATE_MIL_SEC * fine * delta, SectorSim.possessed_entity_id)
		else:
			SectorSim.adjust_gun_aim(az_in * GUN_TRAVERSE_DEG_SEC * delta, rng_in * GUN_RANGE_MPS * delta, SectorSim.possessed_entity_id)
	_ride(_view_of(_gun_view), GUN_SEAT, jolt)

## The picture of whichever lorry or gun he has taken over.
func _view_of(usual: Node3D) -> Node3D:
	for view in get_tree().get_nodes_in_group("vehicle_views"):
		if view.entity_id == SectorSim.possessed_entity_id:
			return view
	return usual

func _ride(view: Node3D, seat: Vector3, jolt: Vector3) -> void:
	if view == null:
		return
	global_transform = Transform3D(view.global_basis.orthonormalized(), view.global_transform * seat)
	head.position = Vector3.ZERO
	head.basis = Basis(Vector3.UP, _look_yaw) * Basis(Vector3.RIGHT, _pitch)
	head.rotation += jolt
