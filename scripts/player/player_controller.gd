class_name PlayerController
extends CharacterBody3D
## Tactical-light persona rig supporting seamless handoff (D3, D4, D16):
## - HQ Commander & Field Infantry (WASD, Q/E lean, C crouch, Z prone, F interact, V 1st/3rd person)
## - Logistics Truck 2.5t (W/S drive, A/D steer, R load/unload depot crates, H return to HQ)
## - 105mm Howitzer (A/D traverse crank, W/S elevation range crank, R load shell, Space fire, H return to HQ)

signal status_feedback(message: String)

const SPEED_WALK: float = 4.2
const SPEED_CROUCH: float = 2.4
const SPEED_PRONE: float = 1.2
const TRUCK_DRIVE_SPEED: float = 8.5
const TRUCK_REVERSE_SPEED: float = 4.2
const TRUCK_STEER_RAD_SEC: float = 1.35
const GUN_TRAVERSE_DEG_SEC: float = 22.0
const GUN_RANGE_MPS: float = 48.0
const MOUSE_SENS: float = 0.0024
const GRAVITY: float = 9.8

@export var logi_truck_path: NodePath
@export var field_gun_path: NodePath

@onready var head: Node3D = $Head
@onready var fp_camera: Camera3D = $Head/FPCamera
@onready var tp_camera: Camera3D = $Head/TPCamera
@onready var interact_ray: RayCast3D = $Head/FPCamera/InteractRay

var _is_third_person: bool = false
var _stance: int = 0 # 0=stand, 1=crouch, 2=prone
var _lean_amount: float = 0.0
var _active_target: Node = null
var _truck_node: Node3D
var _gun_node: Node3D

func _ready() -> void:
	_truck_node = get_node_or_null(logi_truck_path) as Node3D
	_gun_node = get_node_or_null(field_gun_path) as Node3D
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	fp_camera.current = true
	tp_camera.current = false
	GameState.mode_changed.connect(_on_mode_changed)
	SectorSim.possession_changed.connect(_on_possession_changed)

func _on_mode_changed(new_mode: GameState.Mode) -> void:
	if new_mode == GameState.Mode.HQ_ON_FOOT or new_mode == GameState.Mode.FIELD_PERSONA:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _on_possession_changed(previous_id: String, current_id: String) -> void:
	# Flush outgoing infantry position before jumping bodies
	if previous_id in ["hq_commander", "alpha_1_sl", "alpha_2_mg"]:
		SectorSim.sync_entity_transform(previous_id, global_position, rotation.y)

	var ent := SectorSim.get_entity(current_id)
	if ent.is_empty():
		return
	var kind := String(ent.get("kind", "infantry"))
	_stance = 0
	_lean_amount = 0.0
	velocity = Vector3.ZERO
	head.rotation = Vector3.ZERO

	if kind == "infantry":
		global_position = ent.get("pos", global_position)
		rotation.y = float(ent.get("yaw_rad", 0.0))
	elif kind == "truck" and _truck_node != null:
		global_position = _truck_node.global_position + Vector3(0.0, 0.9, -0.8)
		rotation.y = _truck_node.rotation.y
	elif kind == "artillery" and _gun_node != null:
		global_position = _gun_node.global_position + Vector3(-1.4, 0.25, 0.0)
		rotation.y = _gun_node.rotation.y - PI * 0.5

	status_feedback.emit("Controlling: %s (%s)%s" % [
		String(ent.get("display_name", current_id)),
		String(ent.get("role", "")),
		"" if current_id == "hq_commander" else "  —  [H] Return to HQ"
	])

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("exit_station"):
		if GameState.current_mode in [GameState.Mode.MAP_TABLE, GameState.Mode.RADIO_DESK, GameState.Mode.BUNK]:
			GameState.set_mode(GameState.Mode.HQ_ON_FOOT)
			return
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
		return

	if not _can_move():
		return

	if event.is_action_pressed("return_to_hq") and SectorSim.possessed_entity_id != "hq_commander":
		SectorSim.return_to_hq()
		return

	if event.is_action_pressed("toggle_third_person"):
		_is_third_person = not _is_third_person
		fp_camera.current = not _is_third_person
		tp_camera.current = _is_third_person

	var kind := _get_possessed_kind()
	if kind == "truck":
		if event.is_action_pressed("reload_or_cargo"):
			status_feedback.emit(SectorSim.transfer_truck_cargo("logi_truck_1"))
		if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			head.rotate_y(-event.relative.x * MOUSE_SENS)
			head.rotation.y = clampf(head.rotation.y, deg_to_rad(-85.0), deg_to_rad(85.0))
			head.rotate_x(-event.relative.y * MOUSE_SENS)
			head.rotation.x = clampf(head.rotation.x, deg_to_rad(-45.0), deg_to_rad(45.0))
		return

	if kind == "artillery":
		if event.is_action_pressed("reload_or_cargo"):
			status_feedback.emit(SectorSim.load_gun_shell("gun_105mm_1"))
		elif event.is_action_pressed("fire_weapon"):
			status_feedback.emit(SectorSim.fire_gun("gun_105mm_1"))
		return

	# Infantry / HQ Commander controls
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * MOUSE_SENS)
		head.rotate_x(-event.relative.y * MOUSE_SENS)
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-80.0), deg_to_rad(80.0))

	if event.is_action_pressed("crouch"):
		_stance = 0 if _stance == 1 else 1
	if event.is_action_pressed("prone"):
		_stance = 0 if _stance == 2 else 2

	if event.is_action_pressed("interact") and _active_target != null:
		if _active_target.has_method("interact"):
			_active_target.interact()

func _physics_process(delta: float) -> void:
	AudioAcoustics.set_listener_position(global_position)
	var inside := SectorSim.possessed_entity_id == "hq_commander" and absf(global_position.x) < 5.0 and absf(global_position.z) < 4.0 and global_position.y < 3.5
	GameState.set_inside_hq(inside)

	var kind := _get_possessed_kind()
	if kind == "truck":
		_active_target = null
		_process_truck_driving(delta)
		return
	if kind == "artillery":
		_active_target = null
		_process_artillery_gunnery(delta)
		return

	_update_interact_ray()

	if not _can_move():
		velocity = Vector3.ZERO
		return

	var target_eye_y := 1.65
	var move_speed := SPEED_WALK
	if _stance == 1:
		target_eye_y = 1.08
		move_speed = SPEED_CROUCH
	elif _stance == 2:
		target_eye_y = 0.52
		move_speed = SPEED_PRONE

	var lean_input := Input.get_action_strength("lean_right") - Input.get_action_strength("lean_left")
	_lean_amount = lerpf(_lean_amount, lean_input, delta * 9.0)
	head.position.y = lerpf(head.position.y, target_eye_y, delta * 10.0)
	head.position.x = _lean_amount * 0.35
	head.rotation.z = -_lean_amount * deg_to_rad(11.0)

	if not is_on_floor():
		velocity.y -= GRAVITY * delta

	var input_vec := Vector2(
		Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
		Input.get_action_strength("move_back") - Input.get_action_strength("move_forward")
	)
	var direction := (transform.basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()
	if direction != Vector3.ZERO:
		velocity.x = direction.x * move_speed
		velocity.z = direction.z * move_speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, move_speed * delta * 8.0)
		velocity.z = move_toward(velocity.z, 0.0, move_speed * delta * 8.0)

	move_and_slide()
	SectorSim.sync_entity_transform(SectorSim.possessed_entity_id, global_position, rotation.y)

func _process_truck_driving(delta: float) -> void:
	if _truck_node == null or not _can_move():
		return
	var throttle := Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
	var steer := Input.get_action_strength("move_left") - Input.get_action_strength("move_right")

	if absf(throttle) > 0.01:
		var turn_sign := 1.0 if throttle >= 0.0 else -1.0
		_truck_node.rotation.y += steer * TRUCK_STEER_RAD_SEC * delta * turn_sign
		var forward := -_truck_node.global_transform.basis.z
		forward.y = 0.0
		forward = forward.normalized()
		var spd := TRUCK_DRIVE_SPEED if throttle >= 0.0 else TRUCK_REVERSE_SPEED
		_truck_node.global_position += forward * (throttle * spd * delta)
		_truck_node.global_position.x = clampf(_truck_node.global_position.x, -110.0, 110.0)
		_truck_node.global_position.z = clampf(_truck_node.global_position.z, -110.0, 110.0)

	SectorSim.sync_entity_transform("logi_truck_1", _truck_node.global_position, _truck_node.rotation.y)
	global_position = _truck_node.global_position + _truck_node.global_transform.basis * Vector3(-0.45, 0.65, -0.9)
	rotation.y = _truck_node.rotation.y
	head.position = Vector3(0.0, 1.0, 0.0)

func _process_artillery_gunnery(delta: float) -> void:
	if not _can_move():
		return
	var az_in := Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
	var rng_in := Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
	if absf(az_in) > 0.01 or absf(rng_in) > 0.01:
		SectorSim.adjust_gun_aim(az_in * GUN_TRAVERSE_DEG_SEC * delta, rng_in * GUN_RANGE_MPS * delta, "gun_105mm_1")

	if _gun_node != null:
		var ent := SectorSim.get_entity("gun_105mm_1")
		var az_rad := deg_to_rad(float(ent.get("azimuth_deg", 85.0)))
		var aim_dir := Vector3(sin(az_rad), 0.0, -cos(az_rad))
		global_position = _gun_node.global_position - aim_dir * 1.8 + Vector3(0.0, 0.15, 0.0)
		rotation.y = atan2(-aim_dir.x, -aim_dir.z)
		head.position = Vector3(0.0, 1.35, 0.0)
		head.rotation = Vector3(deg_to_rad(-4.0), 0.0, 0.0)

func _get_possessed_kind() -> String:
	var ent := SectorSim.get_entity(SectorSim.possessed_entity_id)
	return String(ent.get("kind", "infantry"))

func _can_move() -> bool:
	return GameState.current_mode == GameState.Mode.HQ_ON_FOOT or GameState.current_mode == GameState.Mode.FIELD_PERSONA

func _update_interact_ray() -> void:
	_active_target = null
	if interact_ray.is_colliding():
		var col := interact_ray.get_collider()
		if col != null and col.has_method("get_prompt") and col.has_method("interact"):
			# HQ stations are only usable by HQ Commander persona
			if col is InteractableStation and SectorSim.possessed_entity_id != "hq_commander":
				return
			_active_target = col

func get_interact_prompt() -> String:
	if not _can_move():
		return ""
	var kind := _get_possessed_kind()
	if kind == "truck":
		var pos: Vector3 = SectorSim.get_entity("logi_truck_1").get("pos", Vector3.ZERO)
		if pos.distance_to(SectorSim.BACKLINE_DEPOT_POS) <= SectorSim.DEPOT_INTERACT_RADIUS_M:
			return "[R] Load Ammo Crates from Backline Depot  |  [T] Manifest  |  [H] Return to HQ"
		if pos.distance_to(SectorSim.FORWARD_DEPOT_POS) <= SectorSim.DEPOT_INTERACT_RADIUS_M:
			return "[R] Unload Ammo Crates at Forward Depot  |  [T] Manifest  |  [H] Return to HQ"
		return ""
	if kind == "artillery":
		return "[A/D] Traverse  [W/S] Range  [R] Load Shell  [Space] Fire  [T] Firing Card  [H] HQ"
	if _active_target != null:
		return String(_active_target.call("get_prompt"))
	return ""
