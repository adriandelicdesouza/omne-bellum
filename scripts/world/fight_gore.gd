class_name FightGore
extends Node3D
## Blood: what a hit throws out, what it leaves on the ground, on walls and on uniforms, the trail of a
## wounded man and the pool under a fallen one. All of it is picture. Who bleeds, and how fast, is
## Rifleman's; every kind has a fixed number of pieces, and the oldest makes way for the newest.

const FRESH := Color(0.17, 0.010, 0.007)
const LANDS_M: float = 3.2 ## How far behind a man his blood still marks what it meets.
const DRIP_M: float = 1.1 ## A bleeding man on the move leaves a mark this often,
const DRIP_SEC: float = 2.2 ## and one who keeps still, this often.
const POOL_SEC: float = 14.0 ## How slowly a pool spreads.
const SPLATS: int = 110
const POOLS: int = 36
const STAINS: int = 60
const LUMPS: int = 48
const BONE_OF: Dictionary = {"head": SoldierView.HEAD, "torso": SoldierView.CHEST, "arm": SoldierView.L_ARM, "leg": SoldierView.L_THIGH}

static var _pictures: Dictionary = {}

var fight: Firefight
var fx: FightFx
var views: Dictionary = {} ## man id -> FighterView
var _splats: Array[Decal] = []
var _pools: Array[Decal] = []
var _stains: Array[Decal] = []
var _turn: Dictionary = {"splat": 0, "pool": 0, "stain": 0}
var _growing: Array[Dictionary] = [] ## {decal, to, age}
var _left: Dictionary = {} ## man id -> {pos, sec, spurt, pooled}
var _lumps := MultiMesh.new()
var _loose: Array[Dictionary] = []
var _lump: int = 0

func _ready() -> void:
	for kind in ["splat", "pool", "stain", "drip"]: # painted now, not in the middle of the first firefight
		for take in range(3):
			picture(kind, take)
	for spec in [[_splats, SPLATS, 0.35], [_pools, POOLS, 0.5], [_stains, STAINS, 0.22]]:
		for i in range(spec[1]):
			var d := Decal.new()
			d.cull_mask = 1 # not on the weapon in the player's hands
			d.size = Vector3(0.1, spec[2], 0.1)
			d.upper_fade = 0.6
			d.lower_fade = 0.6
			d.distance_fade_enabled = true
			d.distance_fade_begin = 55.0
			d.distance_fade_length = 20.0
			d.visible = false
			add_child(d)
			spec[0].append(d)
	_lumps.transform_format = MultiMesh.TRANSFORM_3D
	_lumps.mesh = _lump_mesh()
	_lumps.instance_count = LUMPS
	_lumps.visible_instance_count = 0
	var mm := MultiMeshInstance3D.new()
	mm.multimesh = _lumps
	mm.custom_aabb = AABB(Vector3(-400, -100, -400), Vector3(800, 300, 800))
	mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mm)

func watch(p_fight: Firefight, p_fx: FightFx) -> void:
	fight = p_fight
	fx = p_fx
	fight.hit.connect(_on_hit)

# ------------------------------------------------------------------ pictures

## Blood seen from above. "splat" is thrown on, "pool" has spread, "stain" has soaked into cloth, "drip" fell.
static func picture(kind: String, take: int) -> Array:
	var key := "%s%d" % [kind, take]
	if _pictures.has(key):
		return _pictures[key]
	const N: int = 128
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi() & 0xffff
	noise.frequency = 0.045
	var thick := PackedFloat32Array()
	thick.resize(N * N)
	var core: float = {"splat": 0.26, "pool": 0.74, "stain": 0.50, "drip": 0.34}[kind]
	var rough: float = {"splat": 0.22, "pool": 0.26, "stain": 0.40, "drip": 0.10}[kind]
	for y in range(N):
		for x in range(N):
			var p := Vector2(x + 0.5, y + 0.5) / N * 2.0 - Vector2.ONE
			var edge := core + noise.get_noise_2d(x, y) * rough
			var soft := 0.05 if kind != "stain" else 0.34
			thick[y * N + x] = 1.0 - smoothstep(edge - soft, edge + soft, p.length())
	if kind == "splat" or kind == "drip": # drops thrown clear of the middle, long ones pointing away from it
		for _i in range(70 if kind == "splat" else 7):
			var a := rng.randf() * TAU
			var far := lerpf(core, 0.94, pow(rng.randf(), 1.4))
			var c := Vector2.from_angle(a) * far
			var r := rng.randf_range(0.010, 0.050) * (1.3 - far)
			var long := rng.randf_range(1.0, 3.4)
			var reach := int((r * long + 0.02) * N * 0.5) + 1
			var mid := Vector2i((c + Vector2.ONE) * 0.5 * N)
			for y in range(maxi(0, mid.y - reach), mini(N, mid.y + reach + 1)):
				for x in range(maxi(0, mid.x - reach), mini(N, mid.x + reach + 1)):
					var o := (Vector2(x + 0.5, y + 0.5) / N * 2.0 - Vector2.ONE - c).rotated(-a)
					var d := Vector2(o.x / long, o.y).length()
					thick[y * N + x] = maxf(thick[y * N + x], 1.0 - smoothstep(r * 0.7, r + 0.012, d))
	var paint := Image.create_empty(N, N, true, Image.FORMAT_RGBA8)
	var gloss := Image.create_empty(N, N, true, Image.FORMAT_RGBA8)
	for y in range(N):
		for x in range(N):
			var t := thick[y * N + x]
			var thin := noise.get_noise_2d(x * 2.3 + 300.0, y * 2.3) * 0.5 + 0.5
			var c := FRESH.lerp(FRESH * 0.45, clampf(t * 0.7 + thin * 0.3, 0.0, 1.0)).linear_to_srgb()
			paint.set_pixel(x, y, Color(c.r, c.g, c.b, t * (0.96 if kind != "stain" else lerpf(0.55, 0.92, thin))))
			gloss.set_pixel(x, y, Color(1.0, (0.16 if kind == "pool" else 0.34) if kind != "stain" else 0.72, 0.0, 1.0))
	paint.generate_mipmaps()
	gloss.generate_mipmaps()
	_pictures[key] = [ImageTexture.create_from_image(paint), ImageTexture.create_from_image(gloss)]
	return _pictures[key]

static func _lump_mesh() -> ArrayMesh:
	var ball := SphereMesh.new()
	ball.radius = 0.024
	ball.height = 0.034
	ball.radial_segments = 7
	ball.rings = 4
	var arrays := ball.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in range(verts.size()):
		var v := verts[i]
		verts[i] = v * (1.0 + 0.45 * sin(v.x * 210.0 + 1.0) * sin(v.z * 170.0 + v.y * 240.0))
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.40, 0.055, 0.045)
	m.roughness = 0.35
	mesh.surface_set_material(0, m)
	return mesh

func _next(kind: String, from: Array[Decal]) -> Decal:
	var d := from[_turn[kind]]
	_turn[kind] = (int(_turn[kind]) + 1) % from.size()
	d.visible = true
	d.modulate = Color.WHITE
	return d

func _dress(d: Decal, kind: String, take: int) -> void:
	var p := picture(kind, take)
	d.texture_albedo = p[0]
	d.texture_orm = p[1]

## Puts a mark on a surface. `stretch` draws it out along `way`.
func mark(kind: String, at: Vector3, normal: Vector3, wide: float, way: Vector3 = Vector3.ZERO, stretch: float = 1.0) -> Decal:
	var d := _next("splat", _splats)
	_dress(d, kind, randi() % 3)
	_lay(d, at, normal, way if way.length() > 0.1 else Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5))
	d.size = Vector3(wide, 0.35, wide * stretch)
	return d

static func _lay(d: Decal, at: Vector3, normal: Vector3, way: Vector3) -> void:
	var y := normal.normalized()
	var z := way - y * way.dot(y)
	if z.length_squared() < 0.0001:
		z = y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.FORWARD)
	z = z.normalized()
	d.global_transform = Transform3D(Basis(y.cross(z), y, z), at)

# ------------------------------------------------------------------ hits

func _on_hit(whom: Rifleman, part: String, _by: int) -> void:
	var hard := clampf(whom.blow.length() / 2.4, 0.3, 2.0)
	var way := whom.blow.normalized() if whom.blow.length() > 0.05 else Vector3.DOWN
	var at := whom.blow_at
	var cam := get_viewport().get_camera_3d()
	var far := cam.global_position.distance_to(at) if cam != null else 0.0
	if far < 220.0: # a little where it goes in, most of it where it comes out
		fx.puff("mist", at + way * 0.14, way)
		fx.puff("drops", at + way * 0.12, way + Vector3.UP * 0.25)
		if part in ["head", "torso"]:
			fx.puff("drops", at - way * 0.10, -way + Vector3.UP * 0.2)
	if part == "head" and hard > 0.6 and whom.dead:
		fx.puff("mist", at, Vector3.UP)
		_scatter(at, way * 2.2 + Vector3.UP * 1.4, 4)
	if far < 90.0:
		_behind(at, way, hard, 3 if part in ["head", "torso"] else 1)
		var ground := fight.ground
		mark("splat", ground.on(Vector2(whom.pos.x, whom.pos.z) + Vector2(way.x, way.z) * randf_range(0.2, 0.7)), ground.normal(whom.pos.x, whom.pos.z), randf_range(0.35, 0.65), way, randf_range(1.0, 1.8))
	if views.has(whom.id):
		_soak(views[whom.id], part, at, way, hard)

## Whatever stands behind him catches it.
func _behind(at: Vector3, way: Vector3, hard: float, times: int) -> void:
	for i in range(times):
		var spread := Vector3(randfn(0.0, 0.16), randfn(-0.12, 0.14), randfn(0.0, 0.16)) * (0.4 if i == 0 else 1.0)
		var line := (way + spread).normalized()
		var meets := fight.ground.trace(at, at + line * LANDS_M)
		if meets.is_empty():
			continue
		var near := 1.0 - 0.6 * float(meets["t"])
		mark("splat", meets["pos"], meets["normal"], lerpf(0.25, 0.75, randf()) * near * clampf(hard, 0.6, 1.4), line, randf_range(1.0, 1.6))

## A wound shows on the cloth and goes wherever the limb goes.
func _soak(view: FighterView, part: String, at: Vector3, way: Vector3, hard: float) -> void:
	var bone: int = BONE_OF[part]
	if part in ["arm", "leg"]: # the side it really hit, and the nearer half of the limb
		var least := INF
		for b in ([SoldierView.L_ARM, SoldierView.L_FOREARM, SoldierView.R_ARM, SoldierView.R_FOREARM] if part == "arm" else [SoldierView.L_THIGH, SoldierView.L_SHIN, SoldierView.R_THIGH, SoldierView.R_SHIN]):
			var d := (view.joint_at(b) + view.joint_at(b + 1)).distance_to(at * 2.0)
			if d < least:
				least = d
				bone = b
	for out in ([false, true] if part != "arm" else [true]): # where it went in, and larger where it came out
		var d := _next("stain", _stains)
		_dress(d, "stain", randi() % 3)
		var wide: float = (0.30 if out else 0.20) * clampf(hard, 0.7, 1.3) * {"head": 0.75, "torso": 1.25, "arm": 0.7, "leg": 0.85}[part]
		d.size = Vector3(wide, 0.30 if part == "torso" else 0.20, wide)
		view.pin(d, bone, at, -way if not out else way)

func _scatter(at: Vector3, way: Vector3, many: int) -> void:
	for i in range(many):
		var s := {"at": at, "v": way * randf_range(0.5, 1.3) + Vector3(randfn(0.0, 1.0), randf_range(0.0, 1.8), randfn(0.0, 1.0)), "turn": Vector3(randf(), randf(), randf()) * TAU, "size": randf_range(0.5, 1.5), "moving": true, "wet": true}
		if _loose.size() < LUMPS:
			_loose.append(s)
		else:
			_loose[_lump] = s
			_lump = (_lump + 1) % LUMPS

## A blast has taken a limb off at this joint.
func torn(view: FighterView, bone: int) -> void:
	var at := view.joint_at(bone)
	fx.puff("mist", at, Vector3.UP)
	fx.puff("drops", at, Vector3.UP)
	_scatter(at, view.man.blow * 0.6, 9)
	mark("splat", fight.ground.on(Vector2(at.x, at.z)), fight.ground.normal(at.x, at.z), 1.1, view.man.blow, 1.3)
	var d := _next("stain", _stains)
	_dress(d, "stain", 0)
	d.size = Vector3(0.34, 0.34, 0.34)
	view.pin(d, bone - 1, at, Vector3.UP, true)

# ------------------------------------------------------------------ time

func _process(delta: float) -> void:
	if fight == null:
		return
	for g in _growing:
		g["age"] = float(g["age"]) + delta
		var k := 1.0 - exp(-float(g["age"]) / POOL_SEC * 2.2)
		var wide := lerpf(0.10, g["to"], k)
		(g["decal"] as Decal).size = Vector3(wide, 0.5, wide * 0.86)
	_growing = _growing.filter(func(g: Dictionary) -> bool: return float(g["age"]) < POOL_SEC * 2.5)
	for m in fight.men:
		_bleed(delta, m)
	_fall(delta)

func _bleed(delta: float, m: Rifleman) -> void:
	if m.wounds.is_empty() and not m.dead:
		return
	if not _left.has(m.id):
		_left[m.id] = {"pos": m.pos, "sec": 0.0, "spurt": 0.0, "pooled": false}
	var was: Dictionary = _left[m.id]
	var view: FighterView = views.get(m.id)
	was["sec"] = float(was["sec"]) + delta
	if not m.fit() and view != null and view.limp != null:
		for b in view.newly_torn():
			torn(view, b)
		if not was["pooled"] and view.limp.landed > 0.8:
			was["pooled"] = true
			_pool(view, m)
	elif m.fit():
		was["pooled"] = false
	var flow := m.bleeding() if not m.dead else 0.0
	if flow < 0.002:
		return
	if m.fit() and (m.pos.distance_to(was["pos"]) > DRIP_M or float(was["sec"]) > DRIP_SEC):
		was["pos"] = m.pos
		was["sec"] = 0.0
		var at := fight.ground.on(Vector2(m.pos.x, m.pos.z) + Vector2(randfn(0.0, 0.12), randfn(0.0, 0.12)))
		mark("drip", at, fight.ground.normal(at.x, at.z), randf_range(0.14, 0.26) * clampf(flow / 0.008, 0.6, 1.5), m.vel, 1.3)
	was["spurt"] = float(was["spurt"]) + delta # a bad wound pumps
	if flow > 0.009 and float(was["spurt"]) > 0.85 and view != null and view.visible:
		was["spurt"] = 0.0
		fx.puff("trickle", m.blow_at if view.limp == null and m.blow_at.distance_to(m.pos) < 2.0 else view.joint_at(SoldierView.CHEST), Vector3.UP + m.right() * randf_range(-0.6, 0.6))

func _pool(view: FighterView, m: Rifleman) -> void:
	var bone: int = SoldierView.CHEST
	if not m.dead and not m.wounds.is_empty():
		bone = BONE_OF[m.wounds[-1]["part"]]
	elif m.blow_at != Vector3.ZERO and m.last_part == "head":
		bone = SoldierView.HEAD
	var at := view.joint_at(bone)
	at.y = fight.ground.floor_at(at)
	var n := fight.ground.normal(at.x, at.z)
	var d := _next("pool", _pools)
	_growing = _growing.filter(func(g: Dictionary) -> bool: return g["decal"] != d)
	_dress(d, "pool", randi() % 3)
	_lay(d, at, n, Vector3(randf() - 0.5, 0.0, randf() - 0.5))
	d.size = Vector3(0.1, 0.5, 0.1)
	_growing.append({"decal": d, "to": randf_range(0.8, 1.35) * (1.25 if not view.lost.is_empty() else 1.0) * lerpf(0.45, 1.0, smoothstep(0.80, 0.97, n.y)), "age": 0.0})

func _fall(delta: float) -> void:
	for i in range(_loose.size()):
		var s := _loose[i]
		if not s["moving"]:
			continue
		var v: Vector3 = s["v"]
		v.y -= SmallArms.G * delta
		var to: Vector3 = s["at"] + v * delta
		var floor_y := fight.ground.height(to.x, to.z) + 0.012
		if to.y < floor_y:
			to.y = floor_y
			if s["wet"]:
				s["wet"] = false
				mark("drip", to, fight.ground.normal(to.x, to.z), randf_range(0.12, 0.24), v, 1.6)
			v = Vector3(v.x * 0.35, absf(v.y) * 0.15, v.z * 0.35)
			if v.length() < 0.35:
				s["moving"] = false
		s["v"] = v
		s["at"] = to
		s["turn"] = (s["turn"] as Vector3) + Vector3(v.z, 0.0, -v.x) * delta * 6.0
		_lumps.set_instance_transform(i, Transform3D(Basis.from_euler(s["turn"]).scaled(Vector3.ONE * float(s["size"])), to))
	_lumps.visible_instance_count = _loose.size()
