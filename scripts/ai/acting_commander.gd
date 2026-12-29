class_name ActingCommander
extends RefCounted
## Minds headquarters while the player is out in the field (D3). It keeps supply and fire support
## going within the player's standing policy (in SectorSim), and it may ask a squad leader the player
## is wearing to do something. Those are requests: nothing happens if they are ignored, and it never
## touches trenches the player has drawn.

const FIRST_WORD_SEC: float = 45.0
const BETWEEN_SEC: float = 150.0
const HELP_RANGE_M: float = 260.0

var _next_at: float = -1.0
var _body: String = ""

func tick() -> void:
	var ent := SectorSim.get_entity(SectorSim.possessed_entity_id)
	if ent["id"] != _body:
		_body = ent["id"]
		_next_at = SectorSim.sector_time + FIRST_WORD_SEC
	if ent.get("role", "") != "Squad Leader" or SectorSim.sector_time < _next_at:
		return
	_next_at = SectorSim.sector_time + BETWEEN_SEC
	var words := suggestion(ent)
	if not words.is_empty():
		GameState.post_radio("Command", words, "ORDER", SectorLayout.grid_ref(Vector2(ent["pos"].x, ent["pos"].z)))

## What headquarters would like from this squad, judged only from what has been reported (D12).
func suggestion(ent: Dictionary) -> String:
	var mine: Dictionary = SectorSim.squads[ent["squad"]]
	for id in SectorSim.squad_ids("friendly"):
		var rep: Dictionary = SectorSim.squad_reports.get(id, {})
		if id == ent["squad"] or rep.is_empty():
			continue
		var gap: float = (rep["pos"] as Vector2).distance_to(Vector2(ent["pos"].x, ent["pos"].z))
		if float(rep["suppression"]) > SectorSim.SUPPRESSED_THRESHOLD and gap < HELP_RANGE_M:
			return "%s, %s is pinned at %s. Get some fire down for them if you can." % [mine["name"], SectorSim.squads[id]["name"], SectorLayout.grid_ref(rep["pos"])]
	var newest := newest_contact()
	if not newest.is_empty():
		return "%s, enemy last seen at %s. Keep them from getting closer." % [mine["name"], newest["grid"]]
	if (SectorSim.base.active or SectorSim.count_fit("friendly") >= 10) and SectorSim.base.near_ammo() >= 10:
		return "%s, it's quiet in front of you. Push a few men out toward %s when you're ready." % [mine["name"], SectorLayout.grid_ref(SectorLayout.MID_NORTH)]
	return ""

func newest_contact() -> Dictionary:
	var newest: Dictionary = {}
	for rep in SectorSim.perceived_contacts.values():
		if newest.is_empty() or float(rep["observed_sim_sec"]) > float(newest["observed_sim_sec"]):
			newest = rep
	if newest.is_empty():
		return {}
	return {"grid": SectorLayout.grid_ref(Vector2(newest["reported_pos"].x, newest["reported_pos"].z))}
