class_name MedicalModel
extends RefCounted
## Wounds at the three realism steps (docs/01). Basic: one bandage puts a man right. Standard: he bleeds
## until he is bandaged. Elaborate: wounds sit in a limb, the body or the head, bleed at their own rate,
## cost him his legs or his aim, and the worst need a tourniquet, a medic and a stretcher.
## Pure functions on a soldier's record; InfantrySim decides when they happen.

enum { BASIC, STANDARD, ELABORATE }

# assumption: limbs take about six in ten of the wounds a man survives
const PARTS: Array = [["leg", 0.35], ["arm", 0.25], ["torso", 0.29], ["head", 0.11]]
const PART_WORDS: Dictionary = {"leg": "leg", "arm": "arm", "torso": "body", "head": "head"}
const STANDARD_BLEED: float = 0.10 # assumption: health points a second for every undressed wound
const ELABORATE_BLEED: Dictionary = {"leg": 0.34, "arm": 0.24, "torso": 0.30, "head": 0.16} # assumption
const STANDARD_BLEED_FLOOR: float = 15.0 # on Standard, loss of blood weakens but doesn't put a man down
const SCRATCH: float = 12.0 # hits smaller than this don't bleed
const TOURNIQUET_LIMIT_SEC: float = 480.0 # two hours on the campaign clock, the usual first-aid limit
const EVAC_SEC: float = 90.0 # assumption: until stretcher bearers reach a stabilised man
const HOSPITAL_DAYS: Vector2 = Vector2(1.5, 4.0) # assumption: on the campaign clock

static func wounds_of(ent: Dictionary) -> Array:
	return ent.get("wounds", [])

## `roll` is a number from 0 to 1 that picks the part of the body.
static func add_wound(ent: Dictionary, amount: float, roll: float, level: int) -> void:
	if level == BASIC or amount < SCRATCH:
		return
	if not ent.has("wounds"):
		ent["wounds"] = []
	var part := "torso"
	var acc := 0.0
	for p in PARTS:
		acc += float(p[1])
		if roll < acc:
			part = p[0]
			break
	var severity := clampf(amount / 40.0, 0.4, 1.6)
	var rate: float = STANDARD_BLEED if level == STANDARD else float(ELABORATE_BLEED[part]) * severity
	ent["wounds"].append({"part": part, "severity": severity, "bleed": rate, "tourniquet_sec": -1.0})

static func bleeding(ent: Dictionary) -> float:
	var sum := 0.0
	for w in wounds_of(ent):
		sum += float(w["bleed"])
	return sum

## Loses blood for dt seconds. Returns true when the man goes down from it.
static func bleed(ent: Dictionary, dt: float, level: int) -> bool:
	var rate := bleeding(ent)
	for w in wounds_of(ent):
		if float(w["tourniquet_sec"]) >= 0.0:
			w["tourniquet_sec"] = float(w["tourniquet_sec"]) + dt
	if rate <= 0.0:
		return false
	var left := float(ent["health"]) - rate * dt
	if level == STANDARD:
		ent["health"] = maxf(left, minf(float(ent["health"]), STANDARD_BLEED_FLOOR))
		return false
	ent["health"] = left
	return left <= 0.0

static func worst(ent: Dictionary, limbs_only: bool = false) -> Dictionary:
	var out: Dictionary = {}
	for w in wounds_of(ent):
		if float(w["bleed"]) > float(out.get("bleed", 0.0)) and (not limbs_only or w["part"] in ["leg", "arm"]):
			out = w
	return out

## One bandage, put on by himself or a comrade.
static func dress(ent: Dictionary, level: int) -> void:
	match level:
		BASIC:
			ent["health"] = 100.0
			ent["wounds"] = []
		STANDARD:
			ent["health"] = maxf(float(ent["health"]), 75.0)
			ent["wounds"] = []
		_:
			var w := worst(ent)
			if not w.is_empty():
				w["bleed"] = 0.0
			ent["health"] = clampf(float(ent["health"]) + 12.0, 0.0, maxf(70.0, float(ent["health"])))

## Stops a bleeding arm or leg at once. The limb is no use until the man has been treated.
static func tourniquet(ent: Dictionary) -> bool:
	var w := worst(ent, true)
	if w.is_empty():
		return false
	w["bleed"] = 0.0
	w["tourniquet_sec"] = 0.0
	return true

## Would die in the field: kept alive by a medic, then carried to the rear.
static func needs_hospital(ent: Dictionary) -> bool:
	var total := 0.0
	for w in wounds_of(ent):
		total += float(w["severity"])
		if float(w["tourniquet_sec"]) > TOURNIQUET_LIMIT_SEC or (w["part"] in ["torso", "head"] and float(w["severity"]) >= 1.0):
			return true
	return total >= 2.2

static func speed_factor(ent: Dictionary) -> float:
	return _limb(ent, "leg", 0.45, 0.80)

static func aim_factor(ent: Dictionary) -> float:
	return 1.0 / _limb(ent, "arm", 0.55, 0.85)

static func _limb(ent: Dictionary, part: String, open: float, dressed: float) -> float:
	var k := 1.0
	for w in wounds_of(ent):
		if w["part"] == part and float(w["severity"]) >= 0.5:
			k = minf(k, open if float(w["bleed"]) > 0.0 or float(w["tourniquet_sec"]) >= 0.0 else dressed)
	return k

## For the pocket check and the bandage prompt, in plain words.
static func describe(ent: Dictionary, level: int) -> String:
	var hp := float(ent["health"])
	var out := "Unhurt" if hp >= 95.0 else ("Bruised and cut" if hp >= 60.0 else "Badly hurt")
	if level < ELABORATE:
		return "Bleeding. [B] Bandage" if bleeding(ent) > 0.0 or hp < 60.0 else out
	var lines: PackedStringArray = []
	for w in wounds_of(ent):
		lines.append("%s wound, %s" % [String(PART_WORDS[w["part"]]).capitalize(), "bleeding" if float(w["bleed"]) > 0.0 else ("tourniquet on" if float(w["tourniquet_sec"]) >= 0.0 else "dressed")])
	if bleeding(ent) > 0.0:
		lines.append("[B] Bandage" + ("   [N] Tourniquet" if not worst(ent, true).is_empty() else ""))
	return "\n".join(lines) if not lines.is_empty() else out
