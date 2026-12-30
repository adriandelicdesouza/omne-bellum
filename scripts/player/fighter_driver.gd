class_name FighterDriver
extends Node3D
## Turns keys and mouse into the orders one Rifleman gets, and carries the player's eyes. Everything he
## can do is a rule of the simulation; this script only asks for it.

signal said(text: String)
signal asked(what: String) ## "orders", "menu"

const LOOK_RAD: float = 0.0021 ## assumption: turn for one count of the mouse at sensitivity 1
const THROW_SEC: float = 1.1 ## Holding [G] this long throws as far as he can.
## Keys that are not in KeyBindings: [action, key]
const OWN: Dictionary = {
	"mode": KEY_V, "third": KEY_P, "rest": KEY_B, "frag": KEY_G, "smoke": KEY_H, "bandage": KEY_5, "tourniquet": KEY_6, "morphine": KEY_7, "saline": KEY_8,
	"first": KEY_1, "second": KEY_2, "further": KEY_PAGEUP, "nearer": KEY_PAGEDOWN, "orders": KEY_T, "compass": KEY_K
}

var fight: Firefight
var man: Rifleman
var camera := Camera3D.new()
var held := HeldWeapon.new()
var third: bool = false
var locked: bool = false ## The keys do something else for now.
var shake: float = 0.0
var _jammed: bool = false
var bearing_shown: float = 0.0
var _pace: float = 1.0
var _stance: float = Rifleman.STANDING
var _lean: float = 0.0
var _r_held: float = -1.0
var _throw: String = ""
var _throw_held: float = 0.0
var _look_off := Vector2.ZERO
var falling := Transform3D.IDENTITY ## His head as he goes down, from his body's view.
var _down: float = 0.0
var _was := Vector3.ZERO
var _behind: float = 2.2

func _ready() -> void:
	camera.near = 0.025
	camera.far = 2600.0
	add_child(camera)
	camera.add_child(held)
	camera.make_current()

func take(p_fight: Firefight, m: Rifleman) -> void:
	fight = p_fight
	man = m
	_stance = m.want_stance if m.want_stance > 0.7 or m.want_stance < 0.3 else Rifleman.CROUCHED
	_pace = 1.0
	_lean = 0.0
	_throw = ""
	_r_held = -1.0
	_look_off = Vector2.ZERO
	_was = m.eye()
	held._id = ""
	held.visible = not third

func fov() -> float:
	return float(UserSettings.values["fov"])

func turn(by: Vector2) -> void:
	if man == null or not man.fit():
		return
	var k := LOOK_RAD * float(UserSettings.values["mouse"]) * tan(deg_to_rad(camera.fov * 0.5)) / tan(deg_to_rad(fov() * 0.5))
	if held.scoped() and man.aim > 0.6:
		k *= 0.45
	var up := by.y * (-1.0 if UserSettings.values["invert"] else 1.0)
	if Input.is_action_pressed("freelook"):
		_look_off = Vector2(clampf(_look_off.x - by.x * k, -1.9, 1.9), clampf(_look_off.y - up * k, -0.9, 0.9))
		return
	var rest := man.pull_in(Vector2(by.x, -up) * k) # pulling down first brings down a weapon that has ridden up
	man.yaw = wrapf(man.yaw - rest.x, -PI, PI)
	man.pitch = clampf(man.pitch + rest.y, -1.35, 1.35)

func _unhandled_input(event: InputEvent) -> void:
	if man == null or locked:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		turn(event.relative)
	elif event is InputEventMouseButton and event.pressed and man.fit():
		var step := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else (-1.0 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else 0.0)
		if step != 0.0:
			if event.ctrl_pressed:
				_stance = clampf(_stance + step * 0.125, 0.0, 1.0)
			else:
				_pace = clampf(_pace + step * 0.2, 0.0, 1.0)
	elif event is InputEventKey and event.pressed and not event.echo and man.fit():
		_key(event)

func _key(event: InputEventKey) -> void:
	if event.is_action("crouch") or event.physical_keycode == KEY_X:
		_stance = Rifleman.CROUCHED if absf(_stance - 0.5) > 0.2 else Rifleman.STANDING
	elif event.is_action("prone"):
		_stance = Rifleman.LYING if _stance > 0.2 else Rifleman.STANDING
	elif event.is_action("reload_or_cargo"):
		_r_held = 0.0
	elif event.is_action("interact"):
		_use()
	match event.physical_keycode:
		KEY_SPACE:
			if _stance < 0.4:
				_stance = Rifleman.STANDING
			elif not man.climb_over(fight.ground):
				man.jump()
		OWN["mode"]:
			var mode := man.change_mode()
			said.emit({"semi": "Single shots", "burst": "Bursts of three", "auto": "Automatic"}[mode] if (man.arm()["modes"] as Array).size() > 1 else "This weapon has only one way to fire.")
		OWN["third"]:
			third = not third
			held.visible = not third
		OWN["rest"]:
			if man.rest_weapon(fight.ground):
				said.emit("Weapon rested")
			elif not man.can_rest(fight.ground):
				said.emit("Nothing here to rest the weapon on.")
		OWN["frag"], OWN["smoke"]:
			_throw = "frag" if event.physical_keycode == OWN["frag"] else "smoke"
			_throw_held = 0.0
			if int(man.stores[_throw]) <= 0:
				said.emit("You have no %s left." % ("grenades" if _throw == "frag" else "smoke"))
				_throw = ""
		OWN["bandage"], OWN["tourniquet"], OWN["morphine"], OWN["saline"]:
			_care(OWN.find_key(event.physical_keycode), comrade())
		OWN["first"]: man.take_in_hand(0)
		OWN["second"]: man.take_in_hand(1)
		OWN["further"], OWN["nearer"]:
			said.emit("Sights at %d m" % int(man.change_zero(1 if event.physical_keycode == OWN["further"] else -1)))
		OWN["orders"]: asked.emit("orders")
		OWN["compass"]: bearing_shown = 6.0

## The wounded man of his own side right in front of him, if there is one.
func comrade() -> Rifleman:
	var best: Rifleman = null
	var least := 2.2
	for m in fight.men:
		if m == man or m.side != man.side or m.dead or m.wounds.is_empty():
			continue
		var to := m.pos + m.ahead() * (0.3 if m.out else 0.0) - man.pos
		var d := Vector2(to.x, to.z).length()
		if d < least and Vector3(to.x, 0.0, to.z).normalized().dot(man.ahead()) > 0.4:
			least = d
			best = m
	return best

## A dead or fainted man close by whose pouches can be searched.
func pouches() -> Rifleman:
	for m in fight.men:
		if m != man and not m.fit() and m.pos.distance_to(man.pos) < 1.9 and m.guns[0]["id"] != "" and (m.pos - man.pos).normalized().dot(man.ahead()) > 0.2:
			if m.guns[0]["id"] == man.guns[0]["id"] and not (m.guns[0]["pouches"] as Array).is_empty() or m.guns[0]["id"] != man.guns[0]["id"]:
				return m
	return null

func _use() -> void:
	var mate := comrade()
	if mate != null:
		_care(best_care(mate), mate)
		return
	var from := pouches()
	if from == null:
		return
	if from.guns[0]["id"] == man.guns[0]["id"]:
		(man.guns[0]["pouches"] as Array).append_array(from.guns[0]["pouches"])
		(from.guns[0]["pouches"] as Array).clear()
		said.emit("You take his magazines.")
	elif not man.busy():
		var mine: Dictionary = man.guns[0]
		man.guns[0] = from.guns[0]
		from.guns[0] = mine
		man.hand = 0
		man.begin("draw", 0.95, {"to": 0})
		said.emit("You take the %s." % String(SmallArms.arm(man.guns[0]["id"])["name"]).to_lower())

func best_care(m: Rifleman) -> String:
	var limb := m.worst(true)
	if not limb.is_empty() and float(limb["bleed"]) > 0.008 and int(man.stores["tourniquet"]) > 0:
		return "tourniquet"
	if m.bleeding() > 0.0 and not m.worst(false).is_empty():
		return "bandage"
	if m.blood < 0.85 and int(man.stores["saline"]) > 0:
		return "saline"
	return "morphine"

func _care(what: String, whom: Rifleman) -> void:
	var why := man.care(what, whom)
	if not why.is_empty():
		said.emit(why)

## What he could do right here, for the line at the bottom of the screen.
func prompt() -> String:
	if man == null or not man.fit() or man.busy():
		return ""
	var mate := comrade()
	if mate != null:
		var what := best_care(mate)
		if int(man.stores[what]) > 0 and (what != "morphine" or mate.pain > 0.1 or mate.out):
			return "[F] " + {"bandage": "Bandage him", "tourniquet": "Tie off his wound", "saline": "Give him saline", "morphine": "Give him morphine"}[what]
	if man.bleeding() > 0.0:
		return "You are bleeding. [5] Bandage" + ("  [6] Tourniquet" if not man.worst(true).is_empty() and int(man.stores["tourniquet"]) > 0 else "")
	var from := pouches()
	if from != null:
		return "[F] Take his magazines" if from.guns[0]["id"] == man.guns[0]["id"] else "[F] Take his %s" % String(SmallArms.arm(from.guns[0]["id"])["name"]).to_lower()
	return ""

## Once for every step of the simulation, before it.
func order(dt: float) -> void:
	if man == null:
		return
	held.remember(man)
	if locked or not man.fit():
		man.go = Vector2.ZERO
		man.trigger = false
		man.want_aim = false
		man.sprint = false
		return
	var keys := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var ahead := man.ahead()
	var side := man.right()
	man.go = Vector2(side.x, side.z) * keys.x - Vector2(ahead.x, ahead.z) * keys.y
	var shift := Input.is_action_pressed("sprint")
	man.want_aim = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and not third or third and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	man.hold_breath = shift and man.want_aim
	man.sprint = shift and not man.want_aim and keys.y < -0.5
	if man.sprint and _stance < 0.9 and keys.y < -0.5:
		_stance = Rifleman.STANDING if _stance < 0.4 else _stance
	man.pace = _pace
	man.want_stance = _stance
	man.want_lean = Input.get_axis("lean_left", "lean_right")
	man.trigger = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and _throw.is_empty()
	if _r_held >= 0.0:
		_r_held += dt
		if not Input.is_action_pressed("reload_or_cargo"):
			_r_held = -1.0
			if not man.reload():
				said.emit(man.magazine_words())
		elif _r_held > 0.45:
			_r_held = -1.0
			said.emit(man.magazine_words())
	if not _throw.is_empty():
		_throw_held += dt
		if not Input.is_physical_key_pressed(OWN[_throw]):
			man.throw(_throw, _throw_held / THROW_SEC)
			_throw = ""

## Once for every step of the simulation, after it.
func after_step() -> void:
	if man == null:
		return
	for e in man.events:
		match e[0]:
			"shot": held.fired(camera.global_basis, man) # felt in the weapon and the hands; his view keeps still
			"mag_drop": said.emit("The magazine slips from your hand.")
			"reseat": said.emit("The magazine did not seat.")
	if man.jammed and not _jammed:
		said.emit("Stoppage. Press R to clear it.")
	_jammed = man.jammed

## Once for every picture. `part` is how far the picture is between two steps.
func look(dt: float, before: Vector3, part: float) -> void:
	if man == null:
		return
	bearing_shown = maxf(0.0, bearing_shown - dt)
	if not Input.is_action_pressed("freelook"):
		_look_off *= exp(-dt * 12.0)
	shake = maxf(0.0, shake - dt * 1.6)
	var eye := before.lerp(man.eye(), part)
	var wobble := Vector3.ZERO
	if UserSettings.values["shake"]:
		var t := Time.get_ticks_msec() * 0.001
		wobble = Vector3(sin(t * 47.0), sin(t * 39.0 + 1.0), sin(t * 53.0 + 2.0)) * shake * shake * 0.035
	var turn_to := Basis.from_euler(Vector3(man.pitch + _look_off.y, man.yaw + _look_off.x, -man.lean * 0.10) + wobble)
	# A man who falls sees it from his own head, a little steadier than the head itself
	if not man.fit() and falling.origin != Vector3.ZERO:
		_down = minf(1.0, _down + dt * 4.0)
		eye = eye.lerp(falling.origin + falling.basis * Vector3(0.0, 0.03, -0.06), _down)
		eye.y = maxf(eye.y, fight.ground.height(eye.x, eye.z) + 0.10)
		turn_to = camera.global_basis.orthonormalized().slerp(falling.basis.orthonormalized(), 1.0 - exp(-dt * 7.0))
	else:
		_down = 0.0
		falling = Transform3D.IDENTITY
	var narrow := 1.0
	if man.aim > 0.0 and not third:
		narrow = lerpf(1.0, 0.92 if held.scoped() else 0.72, smoothstep(0.0, 1.0, man.aim)) * lerpf(1.0, 0.94 if held.scoped() else 0.78, smoothstep(0.0, 1.0, man.focus))
	elif third:
		narrow = lerpf(1.0, 0.75, man.aim)
	camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(fov() * 0.5)) * narrow))
	if third:
		var back := turn_to * Vector3(lerpf(0.55, 0.62, man.aim), 0.22, lerpf(2.3, 1.25, man.aim))
		var meets := fight.ground.trace(eye, eye + back * 1.12)
		var room := 1.0 if meets.is_empty() else maxf(0.12, float(meets["t"]) - 0.08)
		_behind = minf(room, lerpf(_behind, room, 1.0 - exp(-dt * 6.0)))
		eye += back * _behind
		eye.y = maxf(eye.y, fight.ground.height(eye.x, eye.z) + 0.15)
	camera.global_transform = Transform3D(turn_to.orthonormalized(), eye)
	held.visible = not third and man.fit()
	if held.visible:
		held.tick(dt, man, fight.ground, camera, false, part)
