class_name PlayerController
extends CharacterBody3D
## Tactical-light first-person default with optional 3rd-person toggle (V),
## lean (Q/E), crouch (C), prone (Z), station interact (F), watch check (T).

const SPEED_WALK: float = 4.2
const SPEED_CROUCH: float = 2.4
const SPEED_PRONE: float = 1.2
const MOUSE_SENS: float = 0.0024
const GRAVITY: float = 9.8

@onready var head: Node3D = $Head
@onready var fp_camera: Camera3D = $Head/FPCamera
@onready var tp_camera: Camera3D = $Head/TPCamera
@onready var interact_ray: RayCast3D = $Head/FPCamera/InteractRay

var _is_third_person: bool = false
var _stance: int = 0 # 0=stand, 1=crouch, 2=prone
var _lean_amount: float = 0.0
var _active_station: InteractableStation = null
var _watch_callback: Callable

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	fp_camera.current = true
	tp_camera.current = false
	GameState.mode_changed.connect(_on_mode_changed)

func _on_mode_changed(new_mode: GameState.Mode) -> void:
	if new_mode == GameState.Mode.HQ_ON_FOOT or new_mode == GameState.Mode.FIELD_PERSONA:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("exit_station"):
		if GameState.current_mode in [GameState.Mode.MAP_TABLE, GameState.Mode.RADIO_DESK, GameState.Mode.BUNK]:
			GameState.set_mode(GameState.Mode.HQ_ON_FOOT)
			return
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
		return

	if not _can_move():
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * MOUSE_SENS)
		head.rotate_x(-event.relative.y * MOUSE_SENS)
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-80.0), deg_to_rad(80.0))

	if event.is_action_pressed("toggle_third_person"):
		_is_third_person = not _is_third_person
		fp_camera.current = not _is_third_person
		tp_camera.current = _is_third_person

	if event.is_action_pressed("crouch"):
		_stance = 0 if _stance == 1 else 1
	if event.is_action_pressed("prone"):
		_stance = 0 if _stance == 2 else 2

	if event.is_action_pressed("interact") and _active_station != null:
		_active_station.interact()

func _physics_process(delta: float) -> void:
	AudioAcoustics.set_listener_position(global_position)
	# Simple HQ dugout interior detection (dugout centered at origin, 10m x 8m)
	var inside := absf(global_position.x) < 5.0 and absf(global_position.z) < 4.0 and global_position.y < 3.5
	GameState.set_inside_hq(inside)

	_update_interact_ray()

	if not _can_move():
		velocity = Vector3.ZERO
		return

	# Stance & lean smoothly interpolated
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

func _can_move() -> bool:
	return GameState.current_mode == GameState.Mode.HQ_ON_FOOT or GameState.current_mode == GameState.Mode.FIELD_PERSONA

func _update_interact_ray() -> void:
	_active_station = null
	if interact_ray.is_colliding():
		var col := interact_ray.get_collider()
		if col is InteractableStation:
			_active_station = col

func get_interact_prompt() -> String:
	if _active_station != null and _can_move():
		return _active_station.get_prompt()
	return ""
