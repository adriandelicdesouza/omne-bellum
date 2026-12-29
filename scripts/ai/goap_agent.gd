class_name GoapAgent
extends Node3D
## GOAP (Goal-Oriented Action Planner) for Omne Bellum AI units (D3, D10, D12, D19).
## Syncs persistent state with SectorSim and exposes Active Goal, Plan Queue,
## World State, and Blocked Preconditions to the F3 GOAP Plan Inspector.

@export var entity_id: String = ""
@export var unit_name: String = "Alpha-1 Rifleman"
@export var faction: String = "friendly"
@export var role: String = "Rifleman"
@export var move_speed: float = 2.6

var world_state: Dictionary = {
	"in_cover": true,
	"under_suppression": false,
	"has_ammo": true,
	"trench_available": true,
	"unexcavated_trench": false,
	"commander_order_active": true,
	"fatigue_high": false
}

var active_order: String = "HOLD"
var order_target: Vector3 = Vector3.ZERO
var active_goal: String = "HoldSector"
var active_plan: Array[String] = ["CrawlToTrench", "ObserveEast"]
var blocked_preconditions: Array[String] = []
var _think_timer: float = 0.0

func _ready() -> void:
	add_to_group("goap_agents")
	var pos := global_position if is_inside_tree() else position
	if not entity_id.is_empty() and SectorSim.entities.has(entity_id):
		var rec: Dictionary = SectorSim.entities[entity_id]
		pos = rec.get("pos", pos)
		if is_inside_tree():
			global_position = pos
		else:
			position = pos
	order_target = pos
	_replan()

func assign_order(new_order: String, target_pos: Vector3) -> void:
	active_order = new_order
	var cur_y := (global_position.y if is_inside_tree() else position.y)
	order_target = Vector3(target_pos.x, cur_y, target_pos.z)
	world_state["commander_order_active"] = true
	if not entity_id.is_empty() and SectorSim.entities.has(entity_id):
		var rec: Dictionary = SectorSim.entities[entity_id]
		rec["order"] = new_order
		rec["order_target"] = order_target
	_replan()

func get_distance_to_order() -> float:
	var pos := global_position if is_inside_tree() else position
	var flat_pos := Vector2(pos.x, pos.z)
	var flat_target := Vector2(order_target.x, order_target.z)
	return flat_pos.distance_to(flat_target)

func _process(delta: float) -> void:
	var has_rec := not entity_id.is_empty() and SectorSim.entities.has(entity_id)
	if has_rec:
		var rec: Dictionary = SectorSim.entities[entity_id]
		var player_owned := String(rec.get("controller", "AI")) == "PLAYER"
		visible = not player_owned
		if player_owned:
			global_position = rec.get("pos", global_position)
			active_goal = "PlayerPossessed"
			active_plan = ["DirectPlayerControl"]
			blocked_preconditions = []
			return

		var grace := float(rec.get("handoff_grace_sec", 0.0))
		if grace > 0.0:
			active_goal = "HandoffGraceHold"
			active_plan = ["HoldPosition5s (%.1fs)" % grace, "ResumeSquadTask"]
			blocked_preconditions = ["handoff_grace_expired"]
			return

		world_state["under_suppression"] = float(rec.get("suppression", 0.0)) >= 0.35

	var scaled_delta := delta * GameState.time_speed
	if scaled_delta <= 0.0:
		return

	# Check for unexcavated trench blueprint if friendly & holding/excavating
	if faction == "friendly":
		var bp := SectorSim.get_active_unexcavated_trench()
		world_state["unexcavated_trench"] = not bp.is_empty()
		if not bp.is_empty() and active_order in ["HOLD", "EXCAVATE"]:
			var c: Vector3 = bp["center"]
			var z_offset := -2.2 if entity_id == "alpha_1_sl" else 2.2
			order_target = Vector3(c.x - 1.0, global_position.y, c.z + z_offset)

	var to_target := order_target - global_position
	to_target.y = 0.0
	var dist := to_target.length()
	if dist > 0.35 and not world_state["under_suppression"]:
		var step := minf(dist, move_speed * scaled_delta)
		var dir := to_target / dist
		global_position += dir * step
		rotation.y = atan2(dir.x, -dir.z)
		world_state["in_cover"] = false
	elif not world_state["in_cover"] and active_order != "ADVANCE":
		world_state["in_cover"] = true

	if has_rec:
		SectorSim.sync_entity_transform(entity_id, global_position, rotation.y)

	_think_timer -= scaled_delta
	if _think_timer <= 0.0:
		_think_timer = 2.5
		if not has_rec:
			world_state["under_suppression"] = false
		world_state["has_ammo"] = GameState.forward_ammo_crates > 0 or faction == "enemy"
		_replan()

func _replan() -> void:
	blocked_preconditions = []
	var dist := get_distance_to_order()
	if world_state["under_suppression"]:
		active_goal = "SurviveSuppression"
		active_plan = ["SeekCover", "PopSmoke", "WaitForLull"]
		blocked_preconditions = ["not_under_suppression"]
	elif not world_state["has_ammo"]:
		active_goal = "ResupplySquad"
		active_plan = ["ConserveFire", "RequestAmmo", "HoldCover"]
		blocked_preconditions = ["forward_depot_has_ammo"]
	elif world_state["fatigue_high"]:
		active_goal = "RotateOffLine"
		active_plan = ["NotifySL", "FallBackToDepot"]
		blocked_preconditions = ["fatigue_nominal"]
	elif faction == "friendly" and world_state.get("unexcavated_trench", false) and active_order in ["HOLD", "EXCAVATE"]:
		active_goal = "ExcavatePosition"
		active_plan = ["MoveToBlueprint", "DigTrenchSpline", "ReinforceTimber"] if dist > 1.5 else ["DigTrenchSpline", "ReinforceTimber"]
	elif dist > 0.35:
		active_goal = "ExecuteOrder:" + active_order
		active_plan = ["MoveToWaypoint", "FormPerimeter", "ReportIn"]
	else:
		active_goal = "HoldSector"
		active_plan = ["DigFoxhole" if not world_state["in_cover"] else "CrawlToTrench", "ObserveEast"]

func get_debug_summary() -> String:
	var ctrl := "AI"
	if not entity_id.is_empty() and SectorSim.entities.has(entity_id):
		var rec: Dictionary = SectorSim.entities[entity_id]
		ctrl = String(rec.get("controller", "AI"))
		var g := float(rec.get("handoff_grace_sec", 0.0))
		if ctrl == "AI" and g > 0.0:
			ctrl = "AI:GRACE %.1fs" % g
	var blocked_str := "none" if blocked_preconditions.is_empty() else ",".join(blocked_preconditions)
	return "[%s | %s | %s] Order: %s (%.1fm) | Goal: %s\n  Plan: %s\n  Blocked: %s | cover=%s supp=%s ammo=%s" % [
		unit_name,
		role,
		ctrl,
		active_order,
		get_distance_to_order(),
		active_goal,
		" -> ".join(active_plan),
		blocked_str,
		world_state["in_cover"],
		world_state["under_suppression"],
		world_state["has_ammo"]
	]
