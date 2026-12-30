extends Node3D
## The range: flat ground, riflemen who shoot past you, a wall and a tree line. It plays through the game's own
## FightSound, so direction, distance, travel time and echoes are what a battle would give.

const GUNS: Array = ["rifle_west", "rifle_east", "marksman_east", "gun_west", "pistol_east"]

var fight: Firefight
var sound: FightSound
var camera := Camera3D.new()
var arm_id: String = "rifle_west"
var away: float = 60.0 ## how far off the shooter stands
var miss: float = 1.5 ## how far from your head the bullet passes
var side: int = 0 ## left, over, right, or any
var rate: float = 0.0 ## shots a second without being asked; 0 is none
var designed: Control ## the gunshot designer, when its shot is to be heard in place of the game's
var _yaw: float = 0.0
var _pitch: float = 0.0
var _due: float = 0.0
var _shooter := MeshInstance3D.new()
var _cover: Array[Node] = []
var _tracers: Array = [] ## [node, velocity, seconds left]
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	fight = Firefight.new({"seed": 1, "terrain": "plains", "works": 0.0, "attackers": "west", "west": ["a"], "east": ["c"]})
	_clear_ground()
	fight.men[0].player = true
	fight.men[0].pos = Vector3.ZERO
	fight.men[1].player = false
	camera.position = Vector3(0, 1.6, 0)
	add_child(camera)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, 30, 0)
	add_child(light)
	var sky := WorldEnvironment.new()
	sky.environment = Environment.new()
	sky.environment.background_mode = Environment.BG_COLOR
	sky.environment.background_color = Color(0.55, 0.66, 0.78)
	sky.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky.environment.ambient_light_color = Color(0.6, 0.6, 0.6)
	add_child(sky)
	_box(Vector3(0, -0.5, -300), Vector3(400, 1, 800), Color(0.33, 0.37, 0.22))
	for m in range(10, 610, 10): # lines every ten metres
		_box(Vector3(0, 0.02, -m), Vector3(24, 0.02, 0.15), Color(0.8, 0.8, 0.7) if m % 50 == 0 else Color(0.45, 0.48, 0.34))
	var body := CapsuleMesh.new()
	body.radius = 0.3
	body.height = 1.8
	_shooter.mesh = body
	_shooter.material_override = _paint(Color(0.6, 0.2, 0.15))
	add_child(_shooter)
	sound = FightSound.new()
	add_child(sound)
	sound.watch(fight)
	place()

func _clear_ground() -> void:
	for list in [fight.ground.boxes, fight.ground.trees, fight.ground.houses]:
		list.clear()
	fight.ground._near.clear()
	fight.ground.heights.fill(0.0)

static func _paint(colour: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	return m

func _box(at: Vector3, size: Vector3, colour: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = _paint(colour)
	mesh.position = at
	add_child(mesh)
	return mesh

## A stone wall to your left and a line of trees to your right, or open ground.
func set_cover(walls: bool, trees: bool) -> void:
	for node in _cover:
		node.queue_free()
	_cover.clear()
	_clear_ground()
	sound._around_at = Vector3(9999, 0, 9999) # look again
	if walls:
		fight.ground.add_box(Vector3(-6, 0, -8), Vector3(0.5, 2.6, 16), 0.0, "stone", "wall")
		_cover.append(_box(Vector3(-6, 1.3, -8), Vector3(0.5, 2.6, 16), Color(0.55, 0.53, 0.5)))
	if trees:
		for i in range(12):
			var at := Vector3(14.0 + fmod(i * 3.7, 5.0), 0.0, -4.0 - i * 5.0)
			fight.ground.trees.append({"pos": at, "size": 1.2, "conifer": true})
			_cover.append(_box(at + Vector3(0, 2.5, 0), Vector3(0.4, 5, 0.4), Color(0.3, 0.22, 0.15)))
			_cover.append(_box(at + Vector3(0, 5.5, 0), Vector3(2.4, 3, 2.4), Color(0.15, 0.3, 0.15)))

func place() -> void:
	_stand(0.0)

## He is drawn bigger the further off he is, or nothing of him could be seen.
func _stand(x: float) -> void:
	var big := maxf(1.0, away / 60.0)
	_shooter.scale = Vector3.ONE * big
	_shooter.position = Vector3(x, 0.9 * big, camera.position.z - away)

## One shot from the shooter that passes `miss` metres from your head.
func fire() -> void:
	var head := camera.position
	var from := Vector3(_rng.randf_range(-1.0, 1.0), 1.5, head.z - away)
	var to := (head - from).normalized()
	var across := to.cross(Vector3.UP).normalized()
	var which := side if side < 3 else _rng.randi_range(0, 2)
	var off: Vector3 = [-across, Vector3.UP, across][which]
	var dir := (head + off * miss - from).normalized()
	var who: Rifleman = fight.men[1]
	who.guns[who.hand] = Rifleman._issue(arm_id)
	who.pos = from - Vector3(0, 1.5, 0)
	sound.ear = head
	sound._on_shot(who, from, dir)
	if designed != null: # keep the bullet, swap the bang: the same times and levels, your design in place of the game's
		var made: AudioStreamWAV = designed.far_take(from.distance_to(head))
		sound._coming = sound._coming.filter(func(c: Dictionary) -> bool: return not (c["kind"] as String).ends_with("_near_echo")) # in the design's tail
		for c in sound._coming:
			var kind: String = c["kind"]
			if kind.ends_with("_boom") or kind.ends_with("_bounce"):
				c["made"] = made
	_stand(from.x)
	var tracer := _box(from, Vector3(0.05, 0.05, 2.5), Color(1.0, 0.85, 0.4))
	tracer.material_override.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tracer.look_at_from_position(from, from + dir)
	_tracers.append([tracer, dir * float(who.arm()["speed"]), (away + 60.0) / float(who.arm()["speed"])])

## Your own rifle, to hear the others against.
func fire_own() -> void:
	sound.ear = camera.position
	if designed != null:
		designed.play_own()
		return
	sound._on_shot(fight.men[0], camera.position, -camera.global_basis.z)

func burst(count: int) -> void:
	for i in range(count):
		fire()
		await get_tree().create_timer(60.0 / float(SmallArms.arm(arm_id)["rpm"])).timeout

func _process(delta: float) -> void:
	var walk := Vector3(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)), 0.0,
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	if walk != Vector3.ZERO and visible:
		camera.position += walk.rotated(Vector3.UP, _yaw).normalized() * delta * 5.0
	sound.ear = camera.position
	fight.men[0].pos = camera.position - Vector3(0, 1.6, 0)
	if rate > 0.0 and visible:
		_due -= delta
		if _due <= 0.0:
			_due = _rng.randf_range(0.4, 1.6) / rate
			fire()
	for t in _tracers:
		(t[0] as Node3D).position += t[1] * delta
		t[2] -= delta
		if t[2] <= 0.0:
			(t[0] as Node).queue_free()
	_tracers = _tracers.filter(func(t: Array) -> bool: return t[2] > 0.0)

func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_yaw -= event.relative.x * 0.004
		_pitch = clampf(_pitch - event.relative.y * 0.004, -1.4, 1.4)
		camera.rotation = Vector3(_pitch, _yaw, 0)
