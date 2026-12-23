extends SceneTree
## Headless domain tests for PlayerProgression and MissionManager.
##
## Run from the project root:
##   godot --headless --script tests/test_runner.gd
## Scripts are loaded by path so the class_name cache is not required.
## Prints one PASS/FAIL line per check and quits with exit code 1 on any
## failure, 0 when all checks pass.

var _failures: int = 0
var _checks: int = 0

const STATION_POS: Vector3 = Vector3(0.0, 0.0, 0.0)
const PLANET_POS: Vector3 = Vector3(0.0, -138.0, 0.0)
const LANDING_ZONE_POS: Vector3 = Vector3(0.0, -138.0, -24.0)


func _initialize() -> void:
	_test_base_stats_and_upgrades()
	_test_station_sweep()
	_test_wrong_zone_kills()
	_test_surface_survey()
	_test_planet_patrol_and_all_complete()
	_test_snapshot_roundtrip()

	if _failures == 0:
		print("ALL TESTS PASSED (%d checks)" % _checks)
		quit(0)
	else:
		printerr("TESTS FAILED: %d of %d checks failed" % [_failures, _checks])
		quit(1)


func _new_progression() -> RefCounted:
	return load("res://scripts/game/progression.gd").new()


func _new_manager() -> RefCounted:
	return load("res://scripts/game/mission_manager.gd").new()


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("PASS: %s" % label)
	else:
		_failures += 1
		printerr("FAIL: %s" % label)


func _check_eq(actual: Variant, expected: Variant, label: String) -> void:
	_checks += 1
	if actual == expected:
		print("PASS: %s" % label)
	else:
		_failures += 1
		printerr("FAIL: %s (expected %s, got %s)" % [label, str(expected), str(actual)])


func _complete_station_sweep(manager: RefCounted, progression: RefCounted) -> void:
	manager.start_next_for(progression)
	for _i: int in 6:
		manager.record_kill(progression, STATION_POS)


func _test_base_stats_and_upgrades() -> void:
	var progression: RefCounted = _new_progression()
	_check_eq(progression.money, 0, "base money is 0")
	_check_eq(progression.vitality_level, 0, "base vitality level is 0")
	_check_eq(progression.weapon_level, 0, "base weapon level is 0")
	_check_eq(progression.max_health(), 100, "base max_health is 100")
	_check_eq(progression.weapon_damage(), 25, "base weapon_damage is 25")
	_check_eq(progression.upgrade_cost("vitality"), 100, "first vitality cost is 100")
	_check_eq(progression.upgrade_cost("weapon"), 100, "first weapon cost is 100")
	_check_eq(progression.upgrade_cost("armor"), -1, "invalid upgrade kind costs -1")

	_check_eq(progression.buy_upgrade("vitality"), false, "buy with no money fails")
	_check_eq(progression.vitality_level, 0, "failed buy leaves level unchanged")
	_check_eq(progression.buy_upgrade("armor"), false, "buy of invalid kind fails")

	progression.add_money(99)
	_check_eq(progression.buy_upgrade("weapon"), false, "buy with insufficient funds fails")
	progression.add_money(1)
	_check_eq(progression.buy_upgrade("vitality"), true, "buy vitality at exact cost succeeds")
	_check_eq(progression.money, 0, "buy deducts the cost")
	_check_eq(progression.vitality_level, 1, "buy raises vitality level")
	_check_eq(progression.max_health(), 125, "vitality level 1 raises max_health to 125")
	_check_eq(progression.upgrade_cost("vitality"), 200, "second vitality cost is 200")

	progression.add_money(100)
	_check_eq(progression.buy_upgrade("weapon"), true, "buy weapon succeeds")
	_check_eq(progression.weapon_damage(), 35, "weapon level 1 raises damage to 35")
	_check_eq(progression.complete_mission(), 0, "complete_mission with no active mission returns 0")


func _test_station_sweep() -> void:
	var manager: RefCounted = _new_manager()
	var progression: RefCounted = _new_progression()
	var started: Dictionary = manager.start_next_for(progression)
	_check_eq(started.get("id", ""), "station_sweep", "first mission is station_sweep")
	_check_eq(started.get("target", 0), 6, "station_sweep target is 6")
	_check_eq(started.get("reward", 0), 150, "station_sweep reward is 150")
	_check_eq(progression.current_mission_id, "station_sweep", "station_sweep is active")

	for i: int in 5:
		_check_eq(manager.record_kill(progression, STATION_POS), 0, "station kill %d pays no reward yet" % (i + 1))
	_check_eq(progression.mission_progress, 5, "5 station kills give progress 5")
	_check_eq(progression.money, 100, "5 kills grant 100 money (20 each)")

	_check_eq(manager.record_kill(progression, STATION_POS), 150, "6th station kill pays 150 reward")
	_check_eq(progression.money, 270, "kill money plus reward totals 270 (6*20 + 150)")
	_check_eq(progression.completed_missions, 1, "one mission completed")
	_check(progression.is_mission_completed("station_sweep"), "station_sweep recorded as completed")
	_check_eq(progression.current_mission_id, "", "active mission cleared on completion")
	_check_eq(progression.mission_progress, 0, "progress cleared on completion")
	_check_eq(manager.record_kill(progression, STATION_POS), 0, "kill after completion pays no mission reward")


func _test_wrong_zone_kills() -> void:
	var manager: RefCounted = _new_manager()
	var progression: RefCounted = _new_progression()
	manager.start_next_for(progression)
	_check_eq(manager.record_kill(progression, PLANET_POS), 0, "planet kill during station mission pays no reward")
	_check_eq(manager.record_kill(progression, PLANET_POS), 0, "second wrong-zone kill pays no reward")
	_check_eq(progression.mission_progress, 0, "wrong-zone kills do not advance station progress")
	_check_eq(progression.money, 40, "wrong-zone kills still grant kill money")
	_check_eq(progression.current_mission_id, "station_sweep", "wrong-zone kills do not complete the mission")


func _test_surface_survey() -> void:
	var manager: RefCounted = _new_manager()
	var progression: RefCounted = _new_progression()
	_complete_station_sweep(manager, progression)
	var started: Dictionary = manager.start_next_for(progression)
	_check_eq(started.get("id", ""), "surface_survey", "second mission is surface_survey")
	_check_eq(started.get("type", ""), "location", "surface_survey is a location mission")
	_check_eq(started.get("reward", 0), 200, "surface_survey reward is 200")

	_check_eq(manager.check_location(progression, STATION_POS), 0, "station position does not complete surface_survey")
	_check_eq(progression.current_mission_id, "surface_survey", "surface_survey still active after wrong position")
	_check_eq(manager.record_kill(progression, PLANET_POS), 0, "kills do not complete a location mission")
	_check_eq(progression.current_mission_id, "surface_survey", "location mission survives kills")

	# 10 units from the objective, within the radius of 14.
	_check_eq(manager.check_location(progression, Vector3(0.0, -138.0, -14.0)), 200, "entering radius pays 200 reward")
	_check_eq(progression.completed_missions, 2, "two missions completed after surface_survey")
	_check_eq(manager.check_location(progression, LANDING_ZONE_POS), 0, "re-entering landing zone pays no duplicate reward")
	_check_eq(progression.completed_missions, 2, "no duplicate completion counted")


func _test_planet_patrol_and_all_complete() -> void:
	var manager: RefCounted = _new_manager()
	var progression: RefCounted = _new_progression()
	_complete_station_sweep(manager, progression)
	manager.start_next_for(progression)
	_check_eq(manager.check_location(progression, LANDING_ZONE_POS), 200, "surface_survey completes at landing zone")

	var started: Dictionary = manager.start_next_for(progression)
	_check_eq(started.get("id", ""), "planet_patrol", "third mission is planet_patrol")
	_check_eq(started.get("target", 0), 8, "planet_patrol target is 8")
	_check_eq(started.get("reward", 0), 250, "planet_patrol reward is 250")
	_check_eq(started.get("zone", ""), "planet", "planet_patrol zone is planet")

	_check_eq(manager.record_kill(progression, STATION_POS), 0, "station kill during planet mission pays no reward")
	_check_eq(progression.mission_progress, 0, "wrong-zone kill does not advance planet progress")

	for i: int in 7:
		_check_eq(manager.record_kill(progression, PLANET_POS), 0, "planet kill %d pays no reward yet" % (i + 1))
	_check_eq(progression.mission_progress, 7, "7 planet kills give progress 7")
	_check_eq(manager.record_kill(progression, PLANET_POS), 250, "8th planet kill pays 250 reward")
	_check_eq(progression.completed_missions, 3, "all three missions completed")

	_check_eq(manager.start_next_for(progression), {}, "start_next_for returns {} when all complete")
	_check_eq(manager.is_all_complete(progression), true, "is_all_complete is true after planet_patrol")
	_check_eq(manager.record_kill(progression, PLANET_POS), 0, "kill with no active mission pays no reward")
	_check_eq(manager.check_location(progression, LANDING_ZONE_POS), 0, "location check with no active mission returns 0")


func _test_snapshot_roundtrip() -> void:
	var manager: RefCounted = _new_manager()
	var progression: RefCounted = _new_progression()
	progression.add_money(300)
	_check_eq(progression.buy_upgrade("vitality"), true, "snapshot setup: vitality purchase succeeds")
	manager.start_next_for(progression)
	manager.record_kill(progression, STATION_POS)

	var restored: RefCounted = _new_progression()
	restored.apply_snapshot(progression.snapshot())
	_check_eq(restored.money, progression.money, "snapshot restores money")
	_check_eq(restored.vitality_level, 1, "snapshot restores vitality level")
	_check_eq(restored.max_health(), 125, "snapshot restores derived max_health")
	_check_eq(restored.current_mission_id, "station_sweep", "snapshot restores active mission id")
	_check_eq(restored.mission_progress, 1, "snapshot restores mission progress")
	_check_eq(restored.completed_missions, 0, "snapshot restores completed count")
