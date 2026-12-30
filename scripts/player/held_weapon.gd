class_name HeldWeapon
extends Node3D
## The weapon in the player's hands, as his own eyes see it. Where it points is Rifleman.sight_line():
## the sights drift, trail behind a quick turn and ride up with recoil, and the round goes where they are.
## This node only draws that, and what recoil does to his hands and arms. It sits on the camera.

const HIP := Vector3(0.125, -0.165, -0.40)
const LOW := Vector3(0.10, -0.27, -0.30)
# A magazine is changed where he can see it: the weapon comes up before his face and rolls, magazine inward
const RELOAD := Vector3(0.05, -0.03, -0.46)
const RELOAD_TURN := Vector3(0.42, 0.55, -0.85)
const POUCH := Vector3(-0.07, -0.15, 0.06) ## Where a fresh magazine comes into view from, against the weapon.
# assumption: by feel. The butt goes back into the shoulder and comes forward again, without a jerk either way
const SHOVE_PULL: float = 15.0
const SHOVE_ONSET: float = 0.018
const SHOVE_MOST: float = 0.042
const LENS_CODE: String = """
shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform sampler2D view : source_color, filter_linear;
uniform vec2 shift = vec2(0.0);
uniform float lit = 0.0;
uniform int marks = 0;
float line(float d, float w) { return 1.0 - smoothstep(w, w + 0.003, abs(d)); }
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	vec3 col = texture(view, UV).rgb;
	float ink = 0.0;
	if (marks == 0) { // fine cross with thick outer posts and a dot every mil
		ink = max(line(p.x, 0.0035), line(p.y, 0.0035));
		ink = max(ink, max(line(p.x, 0.013) * step(0.55, abs(p.y)), line(p.y, 0.013) * step(0.55, abs(p.x))));
		vec2 near = abs(fract(p / 0.11 + 0.5) - 0.5) * 0.11;
		ink = max(ink, (1.0 - smoothstep(0.008, 0.011, length(vec2(p.x, near.y)))) * step(abs(p.y), 0.5));
		ink = max(ink, (1.0 - smoothstep(0.008, 0.011, length(vec2(p.y, near.x)))) * step(abs(p.x), 0.5));
	} else { // chevrons for range, short lines for lead
		for (int i = 0; i < 4; i++) {
			vec2 q = p - vec2(0.0, float(i) * 0.12);
			float arm = abs(q.y - abs(q.x) * 1.1);
			ink = max(ink, (1.0 - smoothstep(0.007, 0.012, arm)) * step(abs(q.x), 0.04) * step(-0.005, q.y));
		}
		vec2 near = abs(fract(p / 0.08 + 0.5) - 0.5) * 0.08;
		ink = max(ink, (1.0 - smoothstep(0.003, 0.006, near.x)) * step(abs(p.y), 0.028) * step(0.10, abs(p.x)) * step(abs(p.x), 0.66));
	}
	col = mix(col, vec3(0.01), ink * 0.92);
	float rim = length(p);
	if (rim > 1.0) discard;
	float shade = smoothstep(0.86, 0.99, rim);
	shade = max(shade, smoothstep(0.62, 1.05, length(p + shift)));
	ALBEDO = mix(vec3(0.012, 0.016, 0.020), col, lit) * (1.0 - shade * lit);
}
"""

var _model := MeshInstance3D.new()
var _right := MeshInstance3D.new() ## His hands and sleeves, shaped to this weapon.
var _left := MeshInstance3D.new()
var _spare := MeshInstance3D.new()
var _moving: Dictionary = {} ## part name -> MeshInstance3D: what moves on the weapon
var _racking: bool = false
var _fold: float = 1.0 ## 1 while the bipod is folded away
var _lens := MeshInstance3D.new()
var _flash := OmniLight3D.new()
var _glare := MeshInstance3D.new()
var _dressing := MeshInstance3D.new() ## What is in his hands while he treats a wound.
var _dressed_for: float = 0.0 ## Seconds his hands have been at it.
var _brass: Array[Dictionary] = []
var _brass_mesh := MultiMesh.new()
var _scope: SubViewport
var _scope_eye: Camera3D
var _glass: ShaderMaterial
var _id: String = ""
var _form: Dictionary = {}
var _kick: float = 0.0 ## 1 at the shot: drives the bolt.
var _shove := Vector3.ZERO ## Where recoil has pushed weapon and hands,
var _shove_v := Vector3.ZERO
var _shove_due := Vector3.ZERO
var _roll: float = 0.0
var _off_was := Vector2.ZERO ## How it pointed one step of the simulation ago; the picture is between the two.
var _tilt_was := Vector2.ZERO
var _clearing: bool = false
var _walk: float = 0.0
var _at := HIP
var _turn := Vector3.ZERO

func _ready() -> void:
	for mi in [_model, _right, _left, _spare, _lens, _glare, _dressing]:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	for part in ["bolt", "mag", "trigger", "belt", "bipod"]:
		_moving[part] = MeshInstance3D.new()
		_moving[part].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_model.add_child(_moving[part])
	_glass = ShaderMaterial.new()
	_glass.shader = Shader.new()
	_glass.shader.code = LENS_CODE
	_scope = SubViewport.new()
	_scope.size = Vector2i(720, 720)
	_scope.msaa_3d = Viewport.MSAA_2X
	_scope.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_scope)
	_scope_eye = Camera3D.new()
	_scope_eye.far = 1600.0
	_scope_eye.near = 0.8
	_scope.add_child(_scope_eye)
	_glass.set_shader_parameter("view", _scope.get_texture())
	_flash.light_color = Color(1.0, 0.75, 0.45)
	_flash.omni_range = 9.0
	_flash.light_energy = 0.0
	add_child(_flash)
	var q := QuadMesh.new()
	q.size = Vector2(0.20, 0.20)
	var m := BattleFx._puff_material(Color(4.0, 2.6, 1.2, 1.0), false)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	q.material = m
	_glare.mesh = q
	_glare.visible = false
	_brass_mesh.transform_format = MultiMesh.TRANSFORM_3D
	_brass_mesh.mesh = ArmMeshes.brass()
	_brass_mesh.instance_count = 40
	_brass_mesh.visible_instance_count = 0
	var shells := MultiMeshInstance3D.new()
	shells.multimesh = _brass_mesh
	shells.top_level = true
	shells.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shells.custom_aabb = AABB(Vector3(-400, -100, -400), Vector3(800, 300, 800))
	add_child(shells)
	var roll := CylinderMesh.new()
	roll.top_radius = 0.028
	roll.bottom_radius = 0.028
	roll.height = 0.085
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(0.46, 0.42, 0.31)
	cloth.roughness = 1.0
	roll.material = cloth
	_dressing.mesh = roll
	_dressing.visible = false
	for mi in [_model, _right, _left, _spare, _lens, _glare, _dressing] + _moving.values():
		mi.layers = 2 # blood on the ground is thrown on layer 1 and must not land on these

func _equip(m: Rifleman) -> void:
	_id = m.gun()["id"]
	var model: String = m.arm()["model"]
	_form = ArmMeshes.FORM[model]
	var shape := WeaponModel.of(model)
	_model.mesh = shape.mesh("body")
	for part in _moving:
		_moving[part].mesh = shape.mesh(part)
		_moving[part].transform = Transform3D.IDENTITY
		_moving[part].visible = true
	_fold = 1.0
	var hands := WeaponModel.of("arms_" + model)
	var sleeves := WeaponModel.sleeve_paint(SoldierView._paint(EraLoader.look("friendly" if m.side == "west" else "enemy"), "cloth", Color(0.165, 0.155, 0.092)))
	for hand in [_right, _left]:
		hand.mesh = hands.mesh("right" if hand == _right else "left")
		hand.material_override = sleeves
	_spare.mesh = shape.mesh("mag")
	_lens.visible = _form.has("scope")
	if _lens.visible:
		var glass := QuadMesh.new()
		glass.size = Vector2.ONE * float(_form["lens"]) * 2.0
		glass.material = _glass
		_lens.mesh = glass
		_glass.set_shader_parameter("marks", 0 if model == "scoped_wood" else 1)
	_at = LOW
	_turn = Vector3(0.9, 0.25, -0.2) # it comes up muzzle first

func sharpen(eyes: CameraAttributes) -> void:
	_scope_eye.attributes = eyes

func scoped() -> bool:
	return _form.has("scope")

func fired(cam_basis: Basis, m: Rifleman) -> void:
	_kick = 1.0
	var hard := clampf(float(m.arm()["kick"][0]) / 0.5, 0.6, 1.7) * (0.55 if m.rested else 1.0)
	_shove_due += Vector3(randf_range(-0.25, 0.25), randf_range(0.10, 0.24), 1.0) * 0.017 * hard * SHOVE_PULL * 2.718
	_flash.light_energy = 4.5
	_glare.visible = true
	_glare.scale = Vector3.ONE * randf_range(0.7, 1.4)
	var port := global_transform * (_place() * (_form["port"] as Vector3))
	_brass.append({"at": port, "v": cam_basis * Vector3(randf_range(2.2, 3.4), randf_range(1.0, 1.9), randf_range(0.0, 0.25)) + m.vel, "turn": Vector3(randf() * TAU, randf() * TAU, 0.0), "spin": randf_range(8.0, 24.0), "left": 1.6})
	if _brass.size() > 40:
		_brass.pop_front()

func _place() -> Transform3D:
	return _model.transform

func muzzle() -> Vector3:
	return _model.global_transform * (_form["muzzle"] as Vector3)

## Called before each step of the simulation.
func remember(m: Rifleman) -> void:
	_off_was = m.off_line()
	_tilt_was = m.askew()

func _recoil(dt: float) -> void:
	for _i in range(2): # small steps keep the spring the same at any frame rate
		var h := minf(dt, 0.05) * 0.5
		var now := 1.0 - exp(-h / SHOVE_ONSET)
		_shove_v += _shove_due * now + (-_shove * SHOVE_PULL * SHOVE_PULL - _shove_v * 2.0 * SHOVE_PULL) * h
		_shove_due *= 1.0 - now
		_shove = (_shove + _shove_v * h).limit_length(SHOVE_MOST)
	_roll = lerpf(_roll, _shove.x * 9.0, 1.0 - exp(-dt * 14.0))

## An arm gives at the elbow while its hand stays on the weapon at `hand`.
func _flex(hand: Vector3, how: float) -> Transform3D:
	var bend := Basis.from_euler(Vector3(-_shove.z * 1.3 * how, _shove.x * 1.5, 0.0))
	return Transform3D(bend, hand - bend * hand)

## `part` is how far the picture is between two steps of the simulation.
## `cam` is where the player looks; the weapon is turned away from that by what the simulation says.
func tick(dt: float, m: Rifleman, ground: FightGround, cam: Camera3D, lowered: bool, part: float = 1.0) -> void:
	if m.gun()["id"] != _id:
		_equip(m)
	var speed := Vector2(m.vel.x, m.vel.z).length()
	var kind: String = m.action.get("kind", "")
	var done := 1.0 - clampf(float(m.action.get("left", 0.0)) / float(m.action.get("total", 1.0)), 0.0, 1.0)
	var aim := smoothstep(0.0, 1.0, m.aim)
	_kick *= exp(-dt * 15.0)
	_recoil(dt)
	_walk += dt * (2.0 + speed * 2.15)
	var stride := clampf(speed / 3.0, 0.0, 1.35) * (1.0 - 0.6 * aim)

	var want := HIP.lerp(Vector3(0.0, -float(_form["sight"]), -float(_form["eye"])), aim)
	var turn := Vector3(0.0, 0.03, 0.0) * (1.0 - aim)
	var pistol: bool = m.arm()["kind"] == "pistol"
	if pistol:
		want.z = lerpf(-0.46, want.z, aim)
	if lowered or m.hasty() or kind in ["climb", "care", "throw", "draw"]:
		want = LOW + Vector3(0.0, -0.05 if kind != "" else 0.0, 0.0)
		turn = Vector3(-0.35, 0.75, 0.30) if not pistol else Vector3(-0.7, 0.2, 0.0)
		if kind in ["throw", "draw", "climb"]:
			want.y -= 0.30 * sin(PI * clampf(done, 0.0, 1.0)) + 0.06
		elif kind == "care": # put by while both hands are busy
			want.y -= 0.42 * smoothstep(0.0, 0.12, done) * (1.0 - smoothstep(0.90, 1.0, done))
	_spare.visible = false
	# On the way up to the eye and back it cants, as it does in the hands
	turn.z += sin(PI * aim) * 0.32
	if kind == "clear": # tipped in to look and work the action
		var in_hand := smoothstep(0.0, 0.2, done) * (1.0 - smoothstep(0.8, 1.0, done))
		want = want.lerp(Vector3(0.09, -0.135, -0.36), in_hand * 0.8)
		turn = turn.lerp(Vector3(0.20, 0.25, -0.70), in_hand)
	if kind == "reload":
		var in_hand := smoothstep(0.0, 0.14, done) * (1.0 - smoothstep(0.88, 1.0, done))
		want = want.lerp(RELOAD, in_hand)
		turn = turn.lerp(RELOAD_TURN, in_hand)
		want += Vector3(0.0, 0.012, 0.0) * sin(done * 40.0) * in_hand * (1.0 - smoothstep(0.0, 0.05, absf(done - 0.62)))
		if done > 0.32 and done < 0.66: # the fresh magazine comes up from the pouch
			var up := smoothstep(0.32, 0.62, done)
			_spare.visible = true
			_spare.transform = _model.transform * Transform3D(Basis.from_euler(Vector3(0.5 * (1.0 - up), 0.0, 0.3 * (1.0 - up))), POUCH * (1.0 - up))
		if m.gun()["chamber"] == false and done > 0.78 and done < 0.92: # working the action
			want.z += 0.018 * sin((done - 0.78) / 0.14 * PI)
	# A wall in front pushes the weapon up and back
	var ahead := cam.global_position + -cam.global_basis.z * 0.85
	var wall := ground.trace(cam.global_position, ahead) if not pistol else {}
	if not wall.is_empty():
		var press := 1.0 - float(wall["t"])
		want += Vector3(0.02, -0.10, 0.22) * press
		turn += Vector3(0.75, 0.25, 0.0) * press
	want += Vector3(sin(_walk) * 0.011, -absf(cos(_walk)) * 0.013, 0.0) * stride
	# Aimed, a step moves the whole weapon but does not turn it off the line the round will take
	turn += Vector3(cos(_walk * 2.0) * 0.006 * (1.0 - aim), sin(_walk) * 0.012 * (1.0 - aim), sin(_walk) * 0.018) * stride
	var ease := 1.0 - exp(-dt * (22.0 if m.aim > 0.02 else 13.0))
	_at = _at.lerp(want, ease)
	_turn = _turn.lerp(turn, ease)
	var off := _off_was.lerp(m.off_line(), part)
	var tilt := _tilt_was.lerp(m.askew(), part)
	var swing := Basis.from_euler(Vector3(off.y, -off.x, m.lean * -0.06 * (1.0 - aim) + _roll))
	var kicked := _shove * Vector3(1.0 - 0.7 * aim, 1.0 - 0.7 * aim, 1.0) * (0.6 if pistol else 1.0)
	# Out of line: the weapon turns about its rear sight, so the front sight leaves the middle of it
	var rear := _at + Vector3(0.0, float(_form["sight"]), 0.0)
	var cant := Basis.from_euler(Vector3(tilt.y, -tilt.x, tilt.x * -1.6))
	var out := Transform3D(cant, rear - cant * rear)
	_model.transform = Transform3D(swing, Vector3.ZERO) * out * Transform3D(Basis.from_euler(_turn), _at + kicked)
	_right.transform = _model.transform * _flex(WeaponMeshes.GRIP, 1.0)
	_work_parts(dt, m, kind, done)
	_right.visible = kind != "climb"
	_left.visible = _right.visible
	_treat(dt, m, kind, done)
	_flash.light_energy = maxf(0.0, _flash.light_energy - dt * 70.0)
	_flash.position = _model.transform * ((_form["muzzle"] as Vector3) + Vector3(0, 0.03, -0.1))
	_glare.position = _model.transform * ((_form["muzzle"] as Vector3) + Vector3(0, 0, -0.05))
	if _flash.light_energy < 2.8:
		_glare.visible = false
	_look_through(m, aim, cam, off + tilt)
	_drop_brass(dt, ground)

## Both hands before him with a dressing, one winding it round the other. They leave the weapon for this.
func _treat(dt: float, m: Rifleman, kind: String, done: float) -> void:
	_dressing.visible = kind == "care" and done > 0.06 and done < 0.94
	if kind != "care":
		_dressed_for = 0.0
		return
	_dressed_for += dt
	var there := smoothstep(0.0, 0.18, done) * (1.0 - smoothstep(0.84, 1.0, done))
	var wind := Vector3(cos(_dressed_for * 7.0), sin(_dressed_for * 7.0), 0.0) * 0.028
	var right := Vector3(0.085, -0.135, -0.40) + wind * 0.35
	var left := Vector3(-0.060, -0.145, -0.42) + wind
	var low := Vector3(0.0, -0.30, 0.10) * (1.0 - there)
	var turned := Basis.from_euler(Vector3(0.30, 0.55, -0.35))
	_right.transform = Transform3D(turned, right + low - turned * WeaponMeshes.GRIP)
	var over := Basis.from_euler(Vector3(0.20, -0.50, 0.45))
	_left.transform = Transform3D(over, left + low - over * ArmMeshes.support(m.arm()["model"]))
	_dressing.transform = Transform3D(Basis.from_euler(Vector3(0.3, _dressed_for * 3.0, 1.35)), (right + left) * 0.5 + low + Vector3(0.0, 0.035, 0.0))

## Bolt, trigger, magazine and bipod.
func _work_parts(dt: float, m: Rifleman, kind: String, done: float) -> void:
	var empty: bool = not m.gun()["chamber"]
	var back := clampf(_kick * 1.6 - 0.35, 0.0, 1.0)
	if empty and _form["holds"]:
		back = 1.0
	if m.jammed:
		back = maxf(back, 0.55) # caught half open
	if kind == "clear": # pulled right back and let go
		back = 1.0 if done > 0.3 and done < 0.7 else back
	if kind == "reload" and empty: # pulled back and let go once the magazine is in
		back = maxf(back if done < 0.80 else 0.0, sin(clampf((done - 0.74) / 0.18, 0.0, 1.0) * PI))
	_moving["bolt"].position.z = float(_form["travel"]) * back
	_moving["trigger"].position.z = 0.004 if m.trigger else 0.0
	_moving["mag"].visible = kind != "reload" or done < 0.30 or done >= 0.66
	var out := smoothstep(0.12, 0.30, done) if kind == "reload" and done < 0.30 else 0.0
	_moving["mag"].position = Vector3(-0.02, -0.24, 0.03) * out
	# The left hand takes the magazine out, fetches another, and works the bolt if the chamber is empty
	var reach := Vector3.ZERO
	if kind == "reload" and _moving["mag"].mesh != null:
		var box: AABB = _moving["mag"].mesh.get_aabb()
		var to_mag := Vector3(box.get_center().x, box.position.y + 0.035, box.get_center().z) - ArmMeshes.support(m.arm()["model"])
		var pouch := POUCH
		if done < 0.66:
			reach = to_mag * smoothstep(0.0, 0.12, done) + Vector3(-0.02, -0.24, 0.03) * smoothstep(0.12, 0.30, done) * (1.0 - smoothstep(0.30, 0.33, done))
			if done > 0.30:
				reach = to_mag + (pouch * (1.0 - smoothstep(0.32, 0.62, done)) if done > 0.33 else reach - to_mag)
		else:
			reach = to_mag * (1.0 - smoothstep(0.66, 0.76, done))
			if empty or _racking:
				_racking = done < 0.98
				var to_bolt: Vector3 = (_form["port"] as Vector3) + Vector3(-0.02, 0.05, float(_form["travel"]) * back) - ArmMeshes.support(m.arm()["model"])
				reach = reach.lerp(to_bolt, smoothstep(0.68, 0.78, done) * (1.0 - smoothstep(0.90, 1.0, done)))
	else:
		_racking = false
		if kind == "clear" or _clearing:
			_clearing = kind == "clear"
			var to_bolt: Vector3 = (_form["port"] as Vector3) + Vector3(-0.02, 0.05, float(_form["travel"]) * back) - ArmMeshes.support(m.arm()["model"])
			reach = to_bolt * smoothstep(0.0, 0.3, done) * (1.0 - smoothstep(0.75, 1.0, done))
	_left.transform = _model.transform * Transform3D(Basis.IDENTITY, reach - Vector3(0.0, 0.0, _shove.z * 0.15)) * _flex(ArmMeshes.support(m.arm()["model"]), 1.4)
	_moving["belt"].visible = _moving["mag"].visible and m.rounds_left() > 0
	if _moving["bipod"].mesh != null:
		_fold = move_toward(_fold, 0.0 if m.rested else 1.0, dt * 3.0)
		_moving["bipod"].transform = ArmMeshes.bipod(m.arm()["model"], smoothstep(0.0, 1.0, _fold))

func _look_through(m: Rifleman, aim: float, cam: Camera3D, off: Vector2) -> void:
	if not _lens.visible:
		_scope.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	var seat: Vector3 = _form["scope"]
	_lens.transform = _model.transform * Transform3D(Basis.IDENTITY, seat + Vector3(0, 0, -0.004))
	var on := aim > 0.55
	_scope.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	_glass.set_shader_parameter("lit", smoothstep(0.6, 0.95, aim))
	if not on:
		return
	var gap := float(_form["eye"]) - seat.z
	_scope_eye.fov = rad_to_deg(2.0 * atan(float(_form["lens"]) / gap)) / float(m.arm()["zoom"])
	var line := Basis.from_euler(Vector3(m.pitch + off.y, m.yaw - off.x, 0.0)) * Vector3.FORWARD
	_scope_eye.global_transform = Transform3D(Basis.looking_at(line, Vector3.UP), cam.global_position)
	# The dark ring slides in when the eye is not behind the glass
	_glass.set_shader_parameter("shift", (m.lag + m.recoil * 0.5 + m.ride * 0.15 + m.askew() * 1.5) * Vector2(9.0, -9.0) + Vector2(_at.x * 14.0, 0.0))

func _drop_brass(dt: float, ground: FightGround) -> void:
	var n := 0
	for s in _brass:
		s["left"] = float(s["left"]) - dt
		var v: Vector3 = s["v"]
		v.y -= SmallArms.G * dt
		s["at"] = (s["at"] as Vector3) + v * dt
		var low := ground.height(s["at"].x, s["at"].z) + 0.01
		if s["at"].y < low:
			s["at"].y = low
			v = Vector3(v.x * 0.4, absf(v.y) * 0.25, v.z * 0.4)
			s["spin"] = float(s["spin"]) * 0.4
		s["v"] = v
		s["turn"] = (s["turn"] as Vector3) + Vector3(1.0, 0.6, 0.0) * float(s["spin"]) * dt
		_brass_mesh.set_instance_transform(n, Transform3D(Basis.from_euler(s["turn"]), s["at"]))
		n += 1
	_brass_mesh.visible_instance_count = n
	_brass = _brass.filter(func(s: Dictionary) -> bool: return float(s["left"]) > 0.0)

func put_away() -> void:
	visible = false
	_scope.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_id = ""
