class_name PlayerProgression
extends RefCounted
## Per-player, server-authoritative progression state.
##
## Pure domain data/logic only: no nodes, no RPC, no scene access, so the
## same state can be replicated, snapshotted for the HUD, or unit-tested
## headlessly. Mission completion is driven by MissionManager; this class
## only tracks the active mission, progress, currency, and upgrade levels.

const KILL_REWARD: int = 20
const BASE_MAX_HEALTH: int = 100
const HEALTH_PER_VITALITY_LEVEL: int = 25
const BASE_WEAPON_DAMAGE: int = 25
const DAMAGE_PER_WEAPON_LEVEL: int = 10
const UPGRADE_BASE_COST: int = 100
## Positions at or above this Y belong to the station zone; below it is the
## planet surface zone. The landing zone sits at Y = -138.
const PLANET_ZONE_MAX_Y: float = -50.0

var money: int = 0
var vitality_level: int = 0
var weapon_level: int = 0
var completed_missions: int = 0
var current_mission_id: String = ""
var mission_progress: int = 0
## Full definition dictionary of the active mission (empty when none).
var active_mission: Dictionary = {}
## Ids of completed missions, in completion order. Used by MissionManager
## to pick the next mission and to prevent duplicate rewards.
var completed_mission_ids: Array[String] = []


func max_health() -> int:
	return BASE_MAX_HEALTH + HEALTH_PER_VITALITY_LEVEL * vitality_level


func weapon_damage() -> int:
	return BASE_WEAPON_DAMAGE + DAMAGE_PER_WEAPON_LEVEL * weapon_level


## Cost of the next upgrade of [param kind] ("vitality" or "weapon"):
## 100 * (current level + 1). Returns -1 for an invalid kind.
func upgrade_cost(kind: String) -> int:
	match kind:
		"vitality":
			return UPGRADE_BASE_COST * (vitality_level + 1)
		"weapon":
			return UPGRADE_BASE_COST * (weapon_level + 1)
	return -1


## Deducts the upgrade cost and raises the level on success. Returns false
## (with no state change) for an invalid kind or insufficient funds.
func buy_upgrade(kind: String) -> bool:
	var cost: int = upgrade_cost(kind)
	if cost < 0 or money < cost:
		return false
	money -= cost
	match kind:
		"vitality":
			vitality_level += 1
		"weapon":
			weapon_level += 1
	return true


func add_money(amount: int) -> void:
	money = maxi(0, money + amount)


func has_active_mission() -> bool:
	return current_mission_id != "" and not active_mission.is_empty()


func active_mission_definition() -> Dictionary:
	return active_mission.duplicate(true)


func is_mission_completed(mission_id: String) -> bool:
	return completed_mission_ids.has(mission_id)


## Zone a position belongs to: "planet" at/below the surface threshold,
## "station" everywhere above it.
static func zone_for_position(position: Vector3) -> String:
	if position.y < PLANET_ZONE_MAX_Y:
		return "planet"
	return "station"


## Starts [param definition] as the active mission with progress reset.
## A mission that is already completed is not restarted. An empty
## definition clears the active mission.
func start_mission(definition: Dictionary) -> void:
	if definition.is_empty():
		_clear_active_mission()
		return
	var mission_id: String = str(definition.get("id", ""))
	if mission_id == "" or is_mission_completed(mission_id):
		return
	active_mission = definition.duplicate(true)
	current_mission_id = mission_id
	mission_progress = 0


## Grants the active mission's reward, counts it as completed, clears the
## active mission, and returns the reward. Returns 0 when no mission is
## active (so a second call can never pay out twice).
func complete_mission() -> int:
	if not has_active_mission():
		return 0
	var reward: int = int(active_mission.get("reward", 0))
	var mission_id: String = current_mission_id
	if not completed_mission_ids.has(mission_id):
		completed_mission_ids.append(mission_id)
	completed_missions += 1
	_clear_active_mission()
	if reward > 0:
		add_money(reward)
	return reward


## Grants the flat kill reward and, for an active kill mission, advances
## progress by one. When [param count_zone] is true, progress only counts
## kills in the mission's zone (as determined by [param position]); the
## money reward is granted for every kill either way.
func record_kill(position: Vector3 = Vector3.ZERO, count_zone: bool = false) -> void:
	add_money(KILL_REWARD)
	if not has_active_mission():
		return
	if str(active_mission.get("type", "")) != "kill":
		return
	if count_zone and zone_for_position(position) != str(active_mission.get("zone", "")):
		return
	mission_progress += 1


func _clear_active_mission() -> void:
	current_mission_id = ""
	mission_progress = 0
	active_mission = {}


## RPC/HUD-friendly snapshot using only primitive values, arrays, and
## dictionaries. [member active_mission] is duplicated so callers cannot
## mutate the stored definition.
func snapshot() -> Dictionary:
	return {
		"money": money,
		"vitality_level": vitality_level,
		"weapon_level": weapon_level,
		"max_health": max_health(),
		"weapon_damage": weapon_damage(),
		"completed_missions": completed_missions,
		"completed_mission_ids": completed_mission_ids.duplicate(),
		"current_mission_id": current_mission_id,
		"mission_progress": mission_progress,
		"active_mission": active_mission.duplicate(true),
	}


## Restores state produced by [method snapshot]. Missing or mistyped
## entries fall back to defaults; unknown keys are ignored.
func apply_snapshot(data: Dictionary) -> void:
	if data.is_empty():
		return
	money = maxi(0, int(data.get("money", money)))
	vitality_level = maxi(0, int(data.get("vitality_level", vitality_level)))
	weapon_level = maxi(0, int(data.get("weapon_level", weapon_level)))
	completed_missions = maxi(0, int(data.get("completed_missions", completed_missions)))
	current_mission_id = str(data.get("current_mission_id", ""))
	mission_progress = maxi(0, int(data.get("mission_progress", mission_progress)))
	completed_mission_ids.clear()
	var ids: Variant = data.get("completed_mission_ids", [])
	if ids is Array:
		for entry: Variant in ids:
			var mission_id: String = str(entry)
			if mission_id != "" and not completed_mission_ids.has(mission_id):
				completed_mission_ids.append(mission_id)
	var stored: Variant = data.get("active_mission", {})
	if stored is Dictionary and not (stored as Dictionary).is_empty():
		active_mission = (stored as Dictionary).duplicate(true)
	elif current_mission_id == "":
		active_mission = {}
	else:
		# Keep id/progress consistent if only the id was replicated.
		active_mission = {"id": current_mission_id}
