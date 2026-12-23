extends SceneTree
## Headless tests for progression and the safe-station mission flow.

var _failures: int = 0
var _checks: int = 0

const STATION_POS: Vector3 = Vector3(0.0, 0.0, 0.0)
const STATION_OBJECTIVE_POS: Vector3 = Vector3(0.0, 0.0, 4.0)
const PLANET_POS: Vector3 = Vector3(0.0, -138.0, 0.0)
const LANDING_ZONE_POS: Vector3 = Vector3(0.0, -138.0, -24.0)


func _initialize() -> void:
	_test_base_stats_and_upgrades()
	_test_station_inspection()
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


func _complete_station_inspection(manager: RefCounted, progression: RefCounted) -> void:
	manager.start_next_for(progression)
	manager.check_location(progression, STATION_OBJECTIVE_POS)


func _complete_surface_survey(manager: RefCounted, progression: RefCounted) -> void:
	manager.start_next_for(progression)
	manager.check_location(progression, LANDING_ZONE_POS)


func _test_base_stats_and_upgrades() -> void:
	var progression: RefCounted = _new_progression()
	_check_eq(progression.money, 0, "base money is 0")
	_check_eq(progression.vitality_level, 0, "base vitality level is 0")
	_check_eq(progression.weapon_level, 0, "base weapon level is 0")
	_check_eq(progression.max_health(), 100, "base max health is 100")
	_check_eq(progression.weapon_damage(), 25, "base weapon damage is 25")
	_check_eq(progression.upgrade_cost("vitality"), 100, "first vitality cost is 100")
	_check_eq(progression.upgrade_cost("weapon"), 100, "first weapon cost is 100")
	_check_eq(progression.upgrade_cost("armor"), -1, "invalid upgrade costs -1")
	_check_eq(progression.buy_upgrade("vitality"), false, "upgrade without money fails")
	_check_eq(progression.buy_upgrade("armor"), false, "invalid upgrade fails")
	progression.add_money(99)
	_check_eq(progression.buy_upgrade("weapon"), false, "insufficient funds fails")
	progression.add_money(1)
	_check_eq(progression.buy_upgrade("vitality"), true, "exact-cost upgrade succeeds")
	_check_eq(progression.money, 0, "upgrade deducts money")
	_check_eq(progression.vitality_level, 1, "vitality level increases")
	_check_eq(progression.max_health(), 125, "vitality increases max health")
	_check_eq(progression.upgrade_cost("vitality"), 200, "second vitality cost is 200")
	progression.add_money(100)
	_check_eq(progression.buy_upgrade("weapon"), true, "weapon upgrade succeeds")
	_check_eq(progression.weapon_damage(), 35, "weapon upgrade increases damage")
	_check_eq(progression.complete_mission(), 0, "no active mission cannot complete")


func _test_station_inspection() -> void:
	var manager: RefCounted = _new_manager()
	var progression: RefCounted = _new_progression()
	var started: Dictionary = manager.start_next_for(progression)
	_check_eq(started.get("id", ""), "station_inspection", "first mission is station inspection")
	_check_eq(started.get("type", ""), "location", "station inspection is a location mission")
	_check_eq(started.get("target", 0), 1, "station inspection target is 1")
	_check_eq(started.get("reward", 0), 150, "station inspection reward is 150")
	_check_eq(manager.check_location(progression, STATION_POS), 0, "spawn is outside station objective")
	_check_eq(progression.current_mission_id, "station_inspection", "station inspection remains active")
	_check_eq(manager.record_kill(progression, STATION_POS), 0, "kills do not complete location mission")
	_check_eq(progression.money, 20, "kill still grants money")
	_check_eq(manager.check_location(progression, STATION_OBJECTIVE_POS), 150, "reaching objective pays reward")
	_check_eq(progression.money, 170, "kill money and mission reward are both granted")
	_check_eq(progression.completed_missions, 1, "station inspection completes")
	_check(progression.is_mission_completed("station_inspection"), "station inspection ID is recorded")
	_check_eq(progression.current_mission_id, "", "completed mission is cleared")
	_check_eq(manager.check_location(progression, STATION_OBJECTIVE_POS), 0, "objective cannot pay twice")
	_check_eq(progression.money, 170, "duplicate completion does not change money")


func _test_surface_survey() -> void:
	var manager: RefCounted = _new_manager()
	var progression:  RefCounted = _new_progression()
	_complete_station_inspection(manager, progression)
	var started: Dictionary = manager.start_next_for(progression)
	_check_eq(started.get("id", ""), "surface_survey", "second mission is surface survey")
	_check_eq(started.get("type", ""), "location", "surface survey is a location mission")
	_check_eq(started.get("reward", 0), 200, "surface survey reward is 200")
	_check_eq(manager.check_location(progression, STATION_POS), 0, "station does not complete surface survey")
	_check_eq(manager.record_kill(progression, PLANET_POS), 0, "kills do not complete surface survey")
	_check_eq(progression.current_mission_id, "surface_survey", "surface survey remains active")
	_check_eq(manager.check_location(progression, Vector3(0.0, -138.0, -14.0)), 200, "landing zone pays reward")
	_check_eq(progression.completed_missions, 2, "surface survey completes")
	_check_eq(manager.check_location(progression, LANDING_ZONE_POS), 0, "surface survey cannot pay twice")
	_check_eq(progression.completed_missions, 2, "duplicate surface completion is ignored")


func _test_planet_patrol_and_all_complete() -> void:
	var manager: RefCounted = _new_manager()
	var progression: RefCounted = _new_progression()
	_complete_station_inspection(manager, progression)
	_complete_surface_survey(manager, progression)
	var started: Dictionary = manager.start_next_for(progression)
	_check_eq(started.get("id", ""), "planet_patrol", "third mission is planet patrol")
	_check_eq(started.get("target", 0), 8, "planet patrol target is 8")
	_check_eq(started.get("reward", 0), 250, "planet patrol reward is 250")
	_check_eq(started.get("zone", ""), "planet", "planet patrol uses planet zone")
	_check_eq(manager.record_kill(progression, STATION_POS), 0, "station kill does not advance planet mission")
	_check_eq(progression.mission_progress, 0, "wrong-zone kill does not advance progress")
	for i: int in 7:
		_check_eq(manager.record_kill(progression, PLANET_POS), 0, "planet kill %d pays no mission reward" % (i + 1))
	_check_eq(progression.mission_progress, 7, "seven planet kills give progress 7")
	_check_eq(manager.record_kill(progression, PLANET_POS), 250, "eighth planet kill pays reward")
	_check_eq(progression.completed_missions, 3, "all three missions complete")
	_check_eq(manager.start_next_for(progression), {}, "no mission remains after campaign")
	_check(manager.is_all_complete(progression), "campaign reports complete")
	_check_eq(manager.record_kill(progression, PLANET_POS), 0, "kills after campaign pay no mission reward")
	_check_eq(manager.check_location(progression, LANDING_ZONE_POS), 0, "location after campaign pays nothing")


func _test_snapshot_roundtrip() -> void:
	var manager: RefCounted = _new_manager()
	var progression:  RefCounted = _new_progression()
	progression.add_money(300)
	_check_eq(progression.buy_upgrade("vitality"), true, "snapshot setup upgrade succeeds")
	_complete_station_inspection(manager, progression)
	_complete_surface_survey(manager, progression)
	manager.start_next_for(progression)
	manager.record_kill(progression, PLANET_POS)
	var restored: RefCounted = _new_progression()
	restored.apply_snapshot(progression.snapshot())
	_check_eq(restored.money, progression.money, "snapshot restores money")
	_check_eq(restored.vitality_level, 1, "snapshot restores vitality")
	_check_eq(restored.max_health(), 125, "snapshot restores derived health")
	_check_eq(restored.current_mission_id, "planet_patrol", "snapshot restores active mission")
	_check_eq(restored.mission_progress, 1, "snapshot restores mission progress")
	_check_eq(restored.completed_missions, 2, "snapshot restores completed count")
