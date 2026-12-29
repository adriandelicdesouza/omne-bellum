class_name Orientation
extends PanelContainer
## The adjutant's note for a first campaign (D16): one thing to do at a time, crossed off by doing it.
## It only watches; nothing waits for it, and the settings page puts it away for good.

const STEPS: Array = [
	["map", "Walk to the map table and press [F]. [WASD] moves, the mouse looks round."],
	["form", "Your men belong to no unit yet. At the personnel desk, open \"The army\", then \"Form a new unit\". You decide who fights, who builds, and how many of each."],
	["camp", "Beds come first. At the map table pick \"Build\", \"Quarters and care\", \"Tents\", and click near headquarters. Engineers do the rest. Without any, whoever is in camp helps, slowly."],
	["order", "Nobody knows where the enemy is. Pick a squad, pick \"Hold here\", and click a hill or a hedge to the east to have a look. Orders take a moment to get through."],
	["grow", "Recruits come by lorry while you can house, feed and arm them. At the personnel desk, put them into units or form new ones. A training ground makes them ready sooner."],
	["supply", "Step away with [Esc]. On the logistics board, start the supply runs, or the line runs dry within the day."],
	["swap", "At the radio desk you can take over a squad leader, the lorry or the howitzer. Try one."],
	["back", ""], # worded for the post he took
	["guns", "Red marks on the map are sightings, with the time of each. Pick \"Artillery\" and click on the newest."],
	["attack", ""] # worded for how the attack stands
]
const FIELD_WORDS: Dictionary = {
	"infantry": "[Tab] gives your squad orders and [T] checks your watch and kit. At the Forward Depot, [F] picks up a crate you can carry to the men. [H] takes you back to headquarters.",
	"truck": "Drive west to the rear depot, load with [R], then bring it to the Forward Depot. [H] takes you back; the driver carries on.",
	"artillery": "Lay the gun with [WASD], load with [R] and fire with [Space]. The card shows the targets. [H] takes you back."
}

const ENOUGH_MEN: int = 9 # assumption: of twelve, from simulated attacks
const TOO_FEW: int = 6

var _label: Label
var _step: int = 0
var _done: Dictionary = {}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", PaperKit.sheet(PaperKit.PAPER, 10))
	_label = PaperKit.label("", 14, PaperKit.BLUE)
	add_child(_label)
	visible = false

## A new war begins at the first step.
func begin() -> void:
	_step = 0
	_done.clear()

func step_name() -> String:
	return STEPS[_step][0] if _step < STEPS.size() else ""

func _is_done(step: String) -> bool:
	var post := SectorSim.possessed_entity_id
	match step:
		"map": return GameState.current_mode == GameState.Mode.MAP_TABLE
		"order": return SectorSim.theatre != null and int(SectorSim.theatre.tally.get("orders", 0)) > 0
		"supply": return SectorSim.supply.enabled
		"form": return not SectorSim.base.active or not SectorSim.base.formations().is_empty()
		"camp": return not SectorSim.base.active or SectorSim.base.buildings.size() > 1 or SectorSim.theatre.active_id != SectorSim.theatre.start_id()
		"grow": return not SectorSim.base.active or int(SectorSim.base.st["drafted"]) > 0
		"swap": return post != "hq_commander"
		"back": return post == "hq_commander"
		"guns": return SectorSim.fire_missions_ordered > 0
		"attack": return int(SectorSim.theatre.tally.get("sectors_won", 0)) > 0
	return false

## Advice on taking the town, from delivered reports only (D12).
static func attack_words() -> String:
	if SectorSim.objective_phase() == "HOLDING":
		return "The town is yours. Keep three men in it until the time on the map sheet is up."
	var men := 0
	var going := false
	for id in SectorSim.squad_ids("friendly"):
		men += int(SectorSim.squad_reports.get(id, {}).get("strength", Formations.full_strength(SectorSim.squads[id])))
		var q: Dictionary = SectorSim.squads[id]
		going = going or (q["order"] == "ADVANCE" and (q["target"] as Vector2).distance_to(SectorLayout.VILLAGE) < 90.0)
	if men == 0:
		return "You have no squad to send. Form one at the personnel desk."
	if SectorSim.base.active and not going:
		return "You have %d in the line, and %s. Send somebody to look before you send everybody, and shell what they find. Taking the town means holding it with three men while no enemy is in it." % [men, "nobody knows how many of theirs there are" if SectorSim.perceived_contacts.is_empty() else "%d of the enemy have been reported" % SectorSim.perceived_contacts.size()]
	if men <= TOO_FEW and not SectorSim.base.active:
		return "You have %d men left. %s" % [men, "Pull them back to the ridge and fill them up from camp." if SectorSim.base.active else "Pull both squads back to the ridge. Replacements walk up every few minutes; attack again with ten."]
	if going:
		return "They are going in. Keep the guns on the newest red marks. Three men alone in the town for ten minutes win the sector."
	if men < ENOUGH_MEN:
		return "Hold the ridge until you have at least ten men in the line, and keep shelling what they report. You have %d." % men
	return "Shell the newest red marks about five times, then order every squad to attack the town together. It often takes a second attack. Time runs faster at the map table and in the bunk."

## Called every frame by the HUD, which says whether anything more important covers the view.
func tick(covered: bool) -> void:
	if SectorSim.theatre == null or _step >= STEPS.size():
		visible = false
		return
	for row in STEPS: # things may be done in any order; only coming back needs a trip first
		if not _done.has(row[0]) and (row[0] != "back" or _done.has("swap")) and _is_done(row[0]):
			_done[row[0]] = true
	while _step < STEPS.size() and _done.has(step_name()):
		_step += 1
	if _step == STEPS.size():
		UserSettings.put("guide", false) # he knows his way about now
	visible = bool(UserSettings.values["guide"]) and not covered and _step < STEPS.size()
	if not visible:
		return
	var words: String = STEPS[_step][1]
	if step_name() == "attack":
		words = attack_words()
	if SectorSim.possessed_entity_id != "hq_commander":
		words = FIELD_WORDS[SectorSim.get_entity(SectorSim.possessed_entity_id)["kind"]]
	_label.text = KeyBindings.shown("%d of %d. %s" % [_step + 1, STEPS.size(), words])
	# Along the foot of the desks' papers, or top right where nothing else is on foot
	var at_desk := not (GameState.current_mode in [GameState.Mode.HQ_ON_FOOT, GameState.Mode.FIELD_PERSONA])
	anchor_left = 0.012 if at_desk else 0.62
	anchor_right = 0.752 if at_desk else 0.985
	anchor_top = 0.985 if at_desk else 0.03
	anchor_bottom = anchor_top
	_label.custom_minimum_size.x = get_viewport_rect().size.x * (anchor_right - anchor_left) - 20.0 # or the lines wrap at one letter
	offset_left = 0.0
	offset_right = 0.0
	offset_top = 0.0
	offset_bottom = 0.0
	grow_vertical = Control.GROW_DIRECTION_BEGIN if at_desk else Control.GROW_DIRECTION_END
	reset_size()
