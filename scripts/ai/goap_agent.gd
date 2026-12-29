class_name GoapAgent
extends Node3D
## Minimal GOAP (Goal-Oriented Action Planner) skeleton for Omne Bellum AI units.
## Exposes live goal, active plan, and world state for the F3 GOAP Plan Inspector.

@export var unit_name: String = "Alpha-1 Rifleman"
@export var faction: String = "friendly"
@export var role: String = "Rifleman"

var world_state: Dictionary = {
	"in_cover": true,
	"under_suppression": false,
	"has_ammo": true,
	"trench_available": true,
	"commander_order_active": true,
	"fatigue_high": false
}

var active_goal: String = "HoldSector"
var active_plan: Array[String] = ["CrawlToTrench", "ObserveEast"]
var _think_timer: float = 0.0

func _ready() -> void:
	add_to_group("goap_agents")
	_replan()

func _process(delta: float) -> void:
	_think_timer -= delta
	if _think_timer <= 0.0:
		_think_timer = randf_range(3.0, 6.0)
		# Periodically toggle mild suppression/ammo conditions for live demo visibility
		world_state["under_suppression"] = randf() < 0.28
		world_state["has_ammo"] = GameState.forward_ammo_crates > 2 or randf() < 0.7
		_replan()

func _replan() -> void:
	if world_state["under_suppression"]:
		active_goal = "SurviveSuppression"
		active_plan = ["SeekCover", "PopSmoke", "WaitForLull"]
	elif not world_state["has_ammo"]:
		active_goal = "ResupplySquad"
		active_plan = ["ConserveFire", "RequestAmmo", "HoldCover"]
	elif world_state["fatigue_high"]:
		active_goal = "RotateOffLine"
		active_plan = ["NotifySL", "FallBackToDepot"]
	else:
		active_goal = "HoldSector"
		active_plan = ["DigFoxhole" if not world_state["in_cover"] else "CrawlToTrench", "ObserveEast"]

func get_debug_summary() -> String:
	return "[%s | %s] Goal: %s\n  Plan: %s\n  State: cover=%s supp=%s ammo=%s" % [
		unit_name,
		role,
		active_goal,
		" -> ".join(active_plan),
		world_state["in_cover"],
		world_state["under_suppression"],
		world_state["has_ammo"]
	]
