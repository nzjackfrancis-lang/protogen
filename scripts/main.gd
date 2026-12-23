extends Node

## Protogen: Rogue Orbit
##
## Godot 4.3, one authoritative server and any number of FPS clients.
## The server owns movement, hitscan, drones, the elevator, missions,
## money, and upgrades. Clients send 30 Hz input and interpolate 20 Hz
## snapshots. Run a server with:
##   godot --headless --path . -- --server --port 9000
## Run a client with:
##   godot --path . -- --join 127.0.0.1 --port 9000

const PlayerActorScript := preload("res://scripts/player_actor.gd")
const EnemyActorScript := preload("res://scripts/enemy_actor.gd")
const ElevatorScript := preload("res://scripts/elevator.gd")
const HUDScript := preload("res://scripts/hud.gd")
const PlayerProgressionScript := preload("res://scripts/game/progression.gd")
const MissionManagerScript := preload("res://scripts/game/mission_manager.gd")

const SNAPSHOT_INTERVAL := 0.05
const MISSION_CHECK_INTERVAL := 0.25
const ENEMY_BATCH_MAX_BYTES := 700

var server_mode := false
var server_port := 9000
var join_address := "127.0.0.1"
var player_name := "Human"

var _world_root: Node3D
var _elevator: AnimatableBody3D
var _hud: CanvasLayer
var _players: Dictionary = {}
var _pending_progression: Dictionary = {}
var _enemies: Dictionary = {}
var _progressions: Dictionary = {}
var _mission_manager: RefCounted
var _next_enemy_id := 1
var _progression_versions: Dictionary = {}
var _snapshot_timer := 0.0
var _mission_check_timer := 0.0
var _was_dead: Dictionary = {}
var _tracer_timers: Dictionary = {}


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	server_mode = args.has("--server")
	server_port = _arg_int(args, "--port", 9000)
	join_address = _arg_string(args, "--join", "127.0.0.1")
	player_name = _arg_string(args, "--name", "Human")
	if player_name.strip_edges() == "":
		player_name = "Human"

	_world_root = Node3D.new()
	_world_root.name = "World"
	add_child(_world_root)
	WorldBuilder.build(_world_root, not server_mode)

	_elevator = ElevatorScript.new()
	_elevator.name = "SpaceElevator"
	_elevator.server_controlled = server_mode
	add_child(_elevator)

	if server_mode:
		_mission_manager = MissionManagerScript.new()
		_spawn_enemies()
		_start_server()
	else:
		_hud = HUDScript.new()
		_hud.name = "HUD"
		add_child(_hud)
		_start_client()


func _process(delta: float) -> void:
	var finished: Array[Node] = []
	for tracer: Variant in _tracer_timers.keys():
		var remaining: float = float(_tracer_timers[tracer]) - delta
		if remaining <= 0.0:
			finished.append(tracer)
		else:
			_tracer_timers[tracer] = remaining
	for tracer: Node in finished:
		_tracer_timers.erase(tracer)
		if is_instance_valid(tracer):
			tracer.queue_free()


func _physics_process(delta: float) -> void:
	if not server_mode or not multiplayer.is_server():
		return
	_snapshot_timer -= delta
	if _snapshot_timer <= 0.0:
		_snapshot_timer = SNAPSHOT_INTERVAL
		_send_snapshot()
	_mission_check_timer -= delta
	if _mission_check_timer <= 0.0:
		_mission_check_timer = MISSION_CHECK_INTERVAL
		_check_location_missions()
	for player_id: Variant in _players.keys():
		var player := _players[player_id] as PlayerActor
		if player == null:
			continue
		player.update_respawn(delta)
		if bool(_was_dead.get(player_id, false)) and not player.dead:
			player.respawn_at(_respawn_position(int(player_id)))
			_notify_player(player_id, "Back on your feet, human.")
		elif not player.dead and player.global_position.y < -200.0:
			player.respawn_at(_respawn_position(int(player_id)))
			_notify_player(player_id, "Recovered from a long fall.")
		_was_dead[player_id] = player.dead
	for enemy: Variant in _enemies.values().duplicate():
		var drone := enemy as EnemyActor
		if drone == null:
			continue
		if drone.dead:
			drone.respawn_timer -= delta
			if drone.respawn_timer <= 0.0:
				drone.reset_at_home()
		else:
			drone.tick_ai(delta, _players.values())


func _start_server() -> void:
	var peer := ENetMultiplayerPeer.new()
	var error: Error = peer.create_server(server_port)
	if error != OK:
		push_error("Failed to create ENet server on port %d (error %d)" % [server_port, error])
		return
	multiplayer.multiplayer_peer = peer
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	print("Protogen server listening on 0.0.0.0:%d" % server_port)


func _start_client() -> void:
	var peer := ENetMultiplayerPeer.new()
	var error: Error = peer.create_client(join_address, server_port)
	if error != OK:
		push_error("Failed to create ENet client for %s:%d (error %d)" % [join_address, server_port, error])
		if _hud != null:
			_hud.set_status("Client creation failed: %d" % error)
		return
	multiplayer.multiplayer_peer = peer
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	if _hud != null:
		_hud.set_status("Connecting to %s:%d..." % [join_address, server_port])


func _on_connected_to_server() -> void:
	var unique_id: int = multiplayer.get_unique_id()
	if _hud != null:
		_hud.set_status("Connected. Joining the station...")
	_create_player(unique_id, player_name, true)
	rpc_id(1, "join_game", player_name)


func _on_connection_failed() -> void:
	if _hud != null:
		_hud.set_status("Connection failed. Is the server running?")
		_hud.show_message("Connection failed. Start the server first.", 5.0)


func _on_server_disconnected() -> void:
	_clear_client_actors()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _hud != null:
		_hud.set_status("Disconnected from server")
		_hud.show_message("Disconnected from server", 5.0)


func _on_peer_disconnected(peer_id: int) -> void:
	if _players.has(peer_id):
		var player := _players[peer_id] as Node
		if is_instance_valid(player):
			player.queue_free()
		_players.erase(peer_id)
	_was_dead.erase(peer_id)
	_progressions.erase(peer_id)
	_progression_versions.erase(peer_id)


func _create_player(peer_id: int, display_name: String, local: bool) -> PlayerActor:
	if _players.has(peer_id):
		var existing := _players[peer_id] as PlayerActor
		if existing != null and existing.is_local != local:
			existing.set_local_control(local)
		return existing
	var player: PlayerActor = PlayerActorScript.new()
	player.peer_id = peer_id
	player.display_name = display_name if display_name.strip_edges() != "" else "Human"
	player.server_controlled = server_mode
	player.is_local = local
	player.game = self
	add_child(player)
	player.global_position = _respawn_position(peer_id)
	_players[peer_id] = player
	_was_dead[peer_id] = false
	if _pending_progression.has(peer_id):
		var pending: Dictionary = _pending_progression[peer_id]
		_pending_progression.erase(peer_id)
		player.apply_progression(pending)
	return player


func send_player_input(player: PlayerActor, state: Dictionary) -> void:
	if player != null and _is_connected_to_server():
		rpc_id(1, "send_input", state)


func send_jump_request() -> void:
	if _is_connected_to_server():
		rpc_id(1, "request_jump")


func send_interact_request(position: Vector3) -> void:
	if _is_connected_to_server():
		rpc_id(1, "request_interact", position)


func request_upgrade_for_peer(peer_id: int, kind: String, position: Vector3) -> void:
	if _is_connected_to_server():
		rpc_id(1, "request_upgrade", kind, position)


@rpc("any_peer", "reliable")
func join_game(display_name: String) -> void:
	if not multiplayer.is_server():
		return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if _players.has(peer_id):
		return
	var progression: RefCounted = PlayerProgressionScript.new()
	_progressions[peer_id] = progression
	var player: PlayerActor = _create_player(peer_id, display_name, false)
	player.max_health = progression.max_health()
	player.health = player.max_health
	_bump_progression(peer_id)
	_notify_player(peer_id, "Welcome aboard, %s. Use a mission terminal [E]." % player.display_name)
	_send_snapshot()


@rpc("any_peer", "unreliable_ordered")
func send_input(state: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if _players.has(peer_id):
		(_players[peer_id] as PlayerActor).receive_input(state)


@rpc("any_peer", "reliable")
func request_jump() -> void:
	if not multiplayer.is_server():
		return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if _players.has(peer_id):
		(_players[peer_id] as PlayerActor).jump_queued = true


@rpc("any_peer", "reliable")
func request_interact(position: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if _players.has(peer_id):
		server_interact(_players[peer_id] as PlayerActor, position)


@rpc("any_peer", "reliable")
func request_upgrade(kind: String, position: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not _players.has(peer_id) or not _progressions.has(peer_id):
		return
	var player := _players[peer_id] as PlayerActor
	var progression: RefCounted = _progressions[peer_id]
	if not _near_terminal(position):
		_notify_player(peer_id, "Upgrades are bought at a mission terminal.")
		return
	if progression.buy_upgrade(kind):
		player.max_health = progression.max_health()
		if kind == "vitality":
			player.health = player.max_health
		_notify_player(peer_id, "%s upgraded to level %d." % [kind.capitalize(), int(progression.get(kind + "_level"))])
		_bump_progression(peer_id)
	else:
		_notify_player(peer_id, "Not enough money for %s (cost %d)." % [kind, progression.upgrade_cost(kind)])
	_send_snapshot()


@rpc("authority", "reliable")
func apply_progression(peer_id: int, state: Dictionary) -> void:
	if server_mode:
		return
	var player := _players.get(peer_id, null) as PlayerActor
	if player == null:
		_pending_progression[peer_id] = state.duplicate(true)
		return
	player.apply_progression(state)
	if peer_id == multiplayer.get_unique_id() and _hud != null:
		_hud.update_from_player(player)


@rpc("authority", "unreliable_ordered")
func apply_snapshot(snapshot: Dictionary) -> void:
	if server_mode:
		return
	var local_id: int = multiplayer.get_unique_id()
	var seen_players: Dictionary = {}
	for key: Variant in snapshot.get("players", {}).keys():
		var peer_id: int = int(key)
		var state: Dictionary = snapshot["players"][key]
		seen_players[peer_id] = true
		var player: PlayerActor
		if peer_id == local_id:
			player = _create_player(peer_id, str(state.get("name", player_name)), true)
		else:
			player = _players.get(peer_id, null)
			if player == null:
				player = _create_player(peer_id, str(state.get("name", "Player")), false)
		if player != null:
			player.apply_network_state(state)
	for peer_id: Variant in _players.keys().duplicate():
		if not seen_players.has(int(peer_id)) and int(peer_id) != local_id:
			var stale := _players[peer_id] as Node
			if is_instance_valid(stale):
				stale.queue_free()
			_players.erase(peer_id)
	if _elevator != null:
		_elevator.apply_network_y(
			float(snapshot.get("elevator_y", WorldBuilder.ELEVATOR_TOP)),
			float(snapshot.get("elevator_target", WorldBuilder.ELEVATOR_TOP))
		)
	if _hud != null:
		_hud.set_status("Connected")
		var local_player := _players.get(local_id, null) as PlayerActor
		if local_player != null:
			_hud.update_from_player(local_player)


@rpc("authority", "unreliable_ordered")
func apply_enemy_snapshot(enemy_states: Array, all_enemy_ids: Array) -> void:
	if server_mode:
		return
	var allowed_ids: Dictionary = {}
	for enemy_id: Variant in all_enemy_ids:
		allowed_ids[int(enemy_id)] = true
	for existing_id: Variant in _enemies.keys().duplicate():
		if not allowed_ids.has(int(existing_id)):
			var stale := _enemies[existing_id] as Node
			if is_instance_valid(stale):
				stale.queue_free()
			_enemies.erase(existing_id)
	for enemy_state: Variant in enemy_states:
		var state: Dictionary = enemy_state
		var enemy_id: int = int(state.get("id", 0))
		var enemy: EnemyActor = _enemies.get(enemy_id, null)
		if enemy == null:
			enemy = EnemyActorScript.new()
			enemy.enemy_id = enemy_id
			enemy.zone = str(state.get("zone", "station"))
			enemy.home = state.get("home", Vector3.ZERO)
			enemy.max_health = maxi(1, int(state.get("max_health", 50)))
			enemy.health = enemy.max_health
			enemy.game = self
			add_child(enemy)
			enemy.global_position = state.get("position", enemy.home)
			_enemies[enemy_id] = enemy
		enemy.apply_network_state(state)


@rpc("authority", "unreliable")
func show_tracer(from_position: Vector3, to_position: Vector3, color: Color) -> void:
	if not server_mode:
		_spawn_tracer(from_position, to_position, color)


@rpc("authority", "reliable")
func notify_player(message: String) -> void:
	if _hud != null:
		_hud.show_message(message)


@rpc("authority", "reliable")
func show_hitmarker(kill: bool) -> void:
	if not server_mode and _hud != null:
		_hud.show_hitmarker(kill)


@rpc("authority", "reliable")
func show_damage(amount: int) -> void:
	if not server_mode and _hud != null:
		_hud.show_damage(amount)


@rpc("authority", "unreliable")
func show_enemy_death(position: Vector3) -> void:
	if not server_mode:
		_spawn_death_sparks(position)


func server_interact(player: PlayerActor, interaction_position: Vector3) -> void:
	if not server_mode or player == null or player.dead:
		return
	if _elevator != null and _elevator.is_near_endpoint(interaction_position):
		_elevator.request_from_position(interaction_position)
		var destination: String = "planet surface" if _elevator.target_y < -69.0 else "orbital station"
		_notify_player(player.peer_id, "Elevator called: %s." % destination)
		return
	for terminal: Vector3 in WorldBuilder.terminal_positions():
		if interaction_position.distance_to(terminal) <= 4.0:
			var progression: RefCounted = _progressions.get(player.peer_id, null)
			if progression == null:
				return
			if progression.has_active_mission():
				var definition: Dictionary = progression.active_mission_definition()
				_notify_player(player.peer_id, "Active mission: %s" % str(definition.get("title", "")))
				return
			var started: Dictionary = _mission_manager.start_next_for(progression)
			if started.is_empty():
				_notify_player(player.peer_id, "All prototype missions complete.")
			else:
				_notify_player(player.peer_id, "Mission accepted: %s" % str(started.get("title", "")))
				_bump_progression(player.peer_id)
			_send_snapshot()
			return


func server_player_fire(player: PlayerActor) -> void:
	if not server_mode or player == null or player.dead:
		return
	var camera: Camera3D = player.get("_camera") as Camera3D
	if camera == null:
		return
	var origin: Vector3 = camera.global_position
	var direction: Vector3 = camera.global_transform.basis * Vector3.FORWARD
	var space: PhysicsDirectSpaceState3D = _world_root.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 120.0)
	query.collision_mask = 1 | 4
	query.exclude = [player.get_rid()]
	var result: Dictionary = space.intersect_ray(query)
	var endpoint: Vector3 = result.get("position", origin + direction * 120.0)
	rpc("show_tracer", origin, endpoint, Color(1.0, 0.80, 0.25))
	var collider: Object = result.get("collider", null)
	if collider is EnemyActor:
		var progression: RefCounted = _progressions.get(player.peer_id, null)
		var damage: int = progression.weapon_damage() if progression != null else 25
		var enemy := collider as EnemyActor
		var killed: bool = enemy.take_damage(damage, player.peer_id)
		rpc_id(player.peer_id, "show_hitmarker", killed)
		if killed:
			_on_enemy_killed(enemy, player.peer_id)


func player_damaged(player: PlayerActor, amount: int) -> void:
	if not server_mode or player == null or amount <= 0:
		return
	rpc_id(player.peer_id, "show_damage", amount)


func enemy_attack(enemy: EnemyActor, player: PlayerActor) -> void:
	if not server_mode or enemy == null or player == null:
		return
	rpc("show_tracer", enemy.global_position + Vector3(0, 1.2, 0), player.global_position + Vector3(0, 1.2, 0), Color(1.0, 0.25, 0.20))


func _on_enemy_killed(enemy: EnemyActor, killer_id: int) -> void:
	rpc("show_enemy_death", enemy.global_position)
	var progression: RefCounted = _progressions.get(killer_id, null)
	if progression == null:
		return
	var reward: int = _mission_manager.record_kill(progression, enemy.global_position)
	_bump_progression(killer_id)
	_notify_player(killer_id, "Rogue drone neutralized. +20")
	if reward > 0:
		_notify_player(killer_id, "Mission complete! +%d" % reward)
	_send_snapshot()


func _check_location_missions() -> void:
	for peer_id: Variant in _progressions.keys():
		var player := _players.get(int(peer_id), null) as PlayerActor
		var progression: RefCounted = _progressions[peer_id]
		if player == null or progression == null or player.dead:
			continue
		var reward: int = _mission_manager.check_location(progression, player.global_position)
		if reward > 0:
			_bump_progression(int(peer_id))
			_notify_player(int(peer_id), "Mission complete! +%d" % reward)
			_send_snapshot()


func _spawn_enemies() -> void:
	# The station is a safe hub; rogue AI drones are confined to the planet.

	for i in range(16):
		var angle: float = float(i) * TAU / 16.0
		var radius: float = 12.0 + float(i % 3) * 7.0
		var position := Vector3(cos(angle) * radius, -137.8, -14.0 + sin(angle) * radius)
		_spawn_enemy(position, "planet", 50, 4.5)


func _spawn_enemy(position: Vector3, zone: String, max_health: int, speed: float) -> void:
	var enemy: EnemyActor = EnemyActorScript.new()
	enemy.enemy_id = _next_enemy_id
	_next_enemy_id += 1
	enemy.server_controlled = true
	enemy.zone = zone
	enemy.home = position
	enemy.max_health = max_health
	enemy.health = max_health
	enemy.speed = speed
	enemy.attack_cooldown = float(enemy.enemy_id % 4) * 0.5
	enemy.game = self
	add_child(enemy)
	enemy.global_position = position
	_enemies[enemy.enemy_id] = enemy


func _send_snapshot() -> void:
	if not server_mode or not multiplayer.is_server():
		return
	var player_states: Dictionary = {}
	for peer_id: Variant in _players.keys():
		var player := _players[peer_id] as PlayerActor
		if player == null:
			continue
		player_states[str(peer_id)] = player.snapshot()
	var enemy_states: Array = []
	var enemy_ids: Array = []
	for enemy: Variant in _enemies.values():
		var drone := enemy as EnemyActor
		enemy_states.append(drone.snapshot())
		enemy_ids.append(drone.enemy_id)
	rpc("apply_snapshot", {
		"players": player_states,
		"elevator_y": _elevator.current_y if _elevator != null else WorldBuilder.ELEVATOR_TOP,
		"elevator_target": _elevator.target_y if _elevator != null else WorldBuilder.ELEVATOR_TOP,
	})
	if enemy_states.is_empty():
		rpc("apply_enemy_snapshot", [], enemy_ids)
		return
	var batch: Array = []
	for state: Variant in enemy_states:
		var candidate: Array = batch.duplicate()
		candidate.append(state)
		if not batch.is_empty() and var_to_bytes(candidate).size() > ENEMY_BATCH_MAX_BYTES:
			rpc("apply_enemy_snapshot", batch, enemy_ids)
			batch = [state]
		else:
			batch = candidate
	if not batch.is_empty():
		rpc("apply_enemy_snapshot", batch, enemy_ids)


func _spawn_death_sparks(position: Vector3) -> void:
	for i in range(10):
		var angle := float(i) * TAU / 10.0
		var direction := Vector3(cos(angle), 0.35 + float(i % 3) * 0.2, sin(angle)).normalized()
		var length := 1.5 + float(i % 3) * 0.5
		_spawn_tracer(position, position + direction * length, Color(1.0, 0.35, 0.12))


func _spawn_tracer(from_position: Vector3, to_position: Vector3, color: Color) -> void:
	var direction: Vector3 = to_position - from_position
	var length: float = direction.length()
	if length < 0.05:
		return
	var axis: Vector3 = Vector3.RIGHT if absf(direction.normalized().dot(Vector3.UP)) > 0.999 else Vector3.UP
	var basis := Basis(Quaternion(axis, direction.normalized()))
	var mesh_instance := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.025
	cylinder.bottom_radius = 0.025
	cylinder.height = length
	cylinder.radial_segments = 6
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 3.0
	cylinder.material = material
	mesh_instance.mesh = cylinder
	mesh_instance.transform = Transform3D(basis, (from_position + to_position) * 0.5)
	_world_root.add_child(mesh_instance)
	_tracer_timers[mesh_instance] = 0.08


func _bump_progression(peer_id: int) -> void:
	_progression_versions[peer_id] = int(_progression_versions.get(peer_id, 0)) + 1
	_sync_progression(peer_id)


func _sync_progression(peer_id: int) -> void:
	if not server_mode or not _progressions.has(peer_id):
		return
	var state: Dictionary = (_progressions[peer_id] as RefCounted).snapshot()
	state["version"] = int(_progression_versions.get(peer_id, 0))
	rpc_id(peer_id, "apply_progression", peer_id, state)


func _is_connected_to_server() -> bool:
	var peer: MultiplayerPeer = multiplayer.multiplayer_peer
	return peer != null and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func _clear_client_actors() -> void:
	for actor: Variant in _players.values():
		if is_instance_valid(actor):
			(actor as Node).queue_free()
	for actor: Variant in _enemies.values():
		if is_instance_valid(actor):
			(actor as Node).queue_free()
	_players.clear()
	_pending_progression.clear()
	_enemies.clear()
	_was_dead.clear()


func _notify_player(peer_id: int, message: String) -> void:
	if multiplayer.is_server():
		rpc_id(peer_id, "notify_player", message)


func _near_terminal(position: Vector3) -> bool:
	for terminal: Vector3 in WorldBuilder.terminal_positions():
		if position.distance_to(terminal) <= 4.0:
			return true
	return false


func _respawn_position(peer_id: int) -> Vector3:
	return WorldBuilder.STATION_SPAWN + Vector3(
		float(peer_id % 5) * 2.0 - 4.0,
		0.0,
		float((peer_id / 5) % 3) * 2.0 - 2.0
	)


func _arg_string(args: PackedStringArray, key: String, default_value: String) -> String:
	for i in range(args.size()):
		if args[i] == key and i + 1 < args.size():
			return args[i + 1]
		if args[i].begins_with(key + "="):
			return args[i].trim_prefix(key + "=")
	return default_value


func _arg_int(args: PackedStringArray, key: String, default_value: int) -> int:
	var value: String = _arg_string(args, key, "")
	return int(value) if value != "" else default_value
