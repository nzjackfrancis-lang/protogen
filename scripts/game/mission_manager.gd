class_name MissionManager
extends RefCounted
## Ordered mission definitions and completion rules for a progression.
##
## Definitions are plain Dictionaries (id/title/description/type/target/
## reward/zone/position/radius) so they stay RPC-friendly. Missions run
## strictly in definition order: station_inspection, surface_survey, then
## planet_patrol. Once all three are complete, [method start_next_for]
## returns an empty Dictionary and [method is_all_complete] reports true;
## there is no cycling — the caller decides whether to reset or stop.
## Completion is guarded by PlayerProgression (completed ids plus clearing
## the active mission), so a reward can never be paid twice.

const STATION_INSPECTION_POSITION: Vector3 = Vector3(0.0, 0.0, 4.0)
const STATION_INSPECTION_RADIUS: float = 3.0
const PLANET_POSITION: Vector3 = Vector3(0.0, -138.0, 0.0)
const LANDING_ZONE_POSITION: Vector3 = Vector3(0.0, -138.0, -24.0)
const LANDING_ZONE_RADIUS: float = 14.0


## Fresh duplicates of the ordered mission definitions, in play order.
func definitions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for definition: Dictionary in _build_definitions():
		result.append(definition.duplicate(true))
	return result


## First definition not yet completed by [param progression], or {} when
## every mission is complete.
func next_definition_for(progression: RefCounted) -> Dictionary:
	for definition: Dictionary in definitions():
		if not progression.is_mission_completed(str(definition.get("id", ""))):
			return definition
	return {}


func is_all_complete(progression: RefCounted) -> bool:
	return next_definition_for(progression).is_empty()


## Starts the first not-completed mission on [param progression] and
## returns its definition. If a mission is already active, that mission is
## left untouched and its definition is returned. Returns {} when all
## missions are complete (see class doc: no cycling).
func start_next_for(progression: RefCounted) -> Dictionary:
	if progression.has_active_mission():
		return progression.active_mission_definition()
	var next: Dictionary = next_definition_for(progression)
	if next.is_empty():
		return {}
	progression.start_mission(next)
	return progression.active_mission_definition()


## Records a kill at [param position]. Always grants the kill money via
## the progression, but only advances an active kill mission when the
## position's zone matches the mission zone. Returns the mission reward
## when this kill reaches the target and completes the mission, else 0.
func record_kill(progression: RefCounted, position: Vector3) -> int:
	progression.record_kill(position, true)
	if not progression.has_active_mission():
		return 0
	var definition: Dictionary = progression.active_mission_definition()
	if str(definition.get("type", "")) != "kill":
		return 0
	if progression.mission_progress < int(definition.get("target", 0)):
		return 0
	return progression.complete_mission()


## Completes an active location mission when [param position] is within
## its radius (3D distance) of its objective position. Returns the reward
## on completion, else 0. Non-location missions and positions outside the
## radius are ignored, and a completed mission pays only once.
func check_location(progression: RefCounted, position: Vector3) -> int:
	if not progression.has_active_mission():
		return 0
	var definition: Dictionary = progression.active_mission_definition()
	if str(definition.get("type", "")) != "location":
		return 0
	var objective: Vector3 = definition.get("position", Vector3.ZERO)
	if position.distance_to(objective) > float(definition.get("radius", 0.0)):
		return 0
	return progression.complete_mission()


func _build_definitions() -> Array[Dictionary]:
	return [
		{
			"id": "station_inspection",
			"title": "Station Inspection",
			"description": "Reach the elevator control point on the station.",
			"type": "location",
			"target": 1,
			"reward": 150,
			"zone": "station",
			"position": STATION_INSPECTION_POSITION,
			"radius": STATION_INSPECTION_RADIUS,
		},
		{
			"id": "surface_survey",
			"title": "Surface Survey",
			"description": "Reach the landing zone on the planet surface.",
			"type": "location",
			"target": 1,
			"reward": 200,
			"zone": "planet",
			"position": LANDING_ZONE_POSITION,
			"radius": LANDING_ZONE_RADIUS,
		},
		{
			"id": "planet_patrol",
			"title": "Planet Patrol",
			"description": "Destroy 8 planet drones.",
			"type": "kill",
			"target": 8,
			"reward": 250,
			"zone": "planet",
			"position": PLANET_POSITION,
			"radius": 0.0,
		},
	]
