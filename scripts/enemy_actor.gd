class_name EnemyActor
extends CharacterBody3D

## Rogue AI drone. Server nodes chase and attack; client nodes only
## interpolate toward the authoritative snapshot.

const GRAVITY := 25.0
const ATTACK_DAMAGE := 6
const ATTACK_INTERVAL := 2.0

var server_controlled := false
var enemy_id := 0
var zone := "station"
var home := Vector3.ZERO
var max_health := 50
var health := 50
var dead := false
var respawn_timer := 0.0
var speed := 5.0
var attack_cooldown := 0.0
var game: Node = null

var _network_position := Vector3.ZERO
var _network_yaw := 0.0
var _mesh_root: Node3D
var _eye: MeshInstance3D


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1 | 2
	floor_snap_length = 0.3
	safe_margin = 0.04
	_network_position = global_position
	_build()


func _physics_process(delta: float) -> void:
	if server_controlled:
		return
	var weight: float = 1.0 - exp(-10.0 * delta)
	global_position = global_position.lerp(_network_position, weight)
	rotation.y = lerp_angle(rotation.y, _network_yaw, weight)


func apply_network_state(state: Dictionary) -> void:
	_network_position = state.get("position", global_position)
	_network_yaw = float(state.get("yaw", rotation.y))
	zone = str(state.get("zone", zone))
	home = state.get("home", home)
	health = int(state.get("health", health))
	max_health = maxi(1, int(state.get("max_health", max_health)))
	dead = bool(state.get("dead", dead))
	if _mesh_root != null:
		_mesh_root.visible = not dead
	if dead:
		collision_layer = 0
		collision_mask = 0
	else:
		collision_layer = 4
		collision_mask = 1 | 2


func snapshot() -> Dictionary:
	return {
		"id": enemy_id,
		"position": global_position,
		"yaw": rotation.y,
		"health": health,
		"max_health": max_health,
		"dead": dead,
		"zone": zone,
		"home": home,
	}


func take_damage(amount: int, _source_peer_id: int) -> bool:
	if not server_controlled or dead or amount <= 0:
		return false
	health = maxi(0, health - amount)
	if _eye != null:
		_eye.scale = Vector3.ONE * 1.4
	if health <= 0:
		dead = true
		respawn_timer = 12.0
		velocity = Vector3.ZERO
		if _mesh_root != null:
			_mesh_root.visible = false
		collision_layer = 0
		collision_mask = 0
		return true
	return false


func reset_at_home() -> void:
	if not server_controlled:
		return
	global_position = home
	velocity = Vector3.ZERO
	health = max_health
	dead = false
	respawn_timer = 0.0
	attack_cooldown = float(enemy_id % 4) * 0.5
	if _eye != null:
		_eye.scale = Vector3.ONE
	if _mesh_root != null:
		_mesh_root.visible = true
	collision_layer = 4
	collision_mask = 1 | 2


func tick_ai(delta: float, players: Array) -> void:
	if not server_controlled or dead:
		return
	attack_cooldown -= delta
	var target: CharacterBody3D = _nearest_player(players)
	if target != null and target is PlayerActor:
		var player := target as PlayerActor
		var to_player: Vector3 = player.global_position - global_position
		var distance_3d: float = to_player.length()
		to_player.y = 0.0
		var distance: float = to_player.length()
		if distance_3d < 32.0:
			var direction: Vector3 = to_player.normalized() if distance > 0.001 else Vector3.ZERO
			if distance > 5.0:
				velocity = direction * speed
			else:
				velocity = Vector3.ZERO
			if attack_cooldown <= 0.0 and distance_3d < 24.0 and _has_line_of_sight(player):
				attack_cooldown = ATTACK_INTERVAL
				player.take_damage(ATTACK_DAMAGE)
				game.enemy_attack(self, player)
			_apply_gravity(delta)
			move_and_slide()
			if distance > 0.001:
				rotation.y = lerp_angle(rotation.y, atan2(-to_player.x, -to_player.z), 8.0 * delta)
			return
	var to_home: Vector3 = home - global_position
	to_home.y = 0.0
	if to_home.length() > 4.0:
		velocity = to_home.normalized() * speed * 0.45
	else:
		velocity = Vector3.ZERO
	_apply_gravity(delta)
	move_and_slide()


func _nearest_player(players: Array) -> CharacterBody3D:
	var best: CharacterBody3D = null
	var best_distance := INF
	for candidate: Variant in players:
		if not (candidate is PlayerActor):
			continue
		var player := candidate as PlayerActor
		if player.dead:
			continue
		var distance: float = global_position.distance_to(player.global_position)
		if distance < best_distance:
			best_distance = distance
			best = player
	return best


func _has_line_of_sight(player: PlayerActor) -> bool:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
		global_position + Vector3(0, 1.2, 0),
		player.global_position + Vector3(0, 1.2, 0)
	)
	query.collision_mask = 1
	query.exclude = [get_rid()]
	return space.intersect_ray(query).is_empty()


func _apply_gravity(delta: float) -> void:
	if is_on_floor():
		velocity.y = -1.0
	elif global_position.y < -100.0:
		var direction: Vector3 = (WorldBuilder.PLANET_CENTER - global_position).normalized()
		velocity += direction * GRAVITY * delta
	else:
		velocity.y -= GRAVITY * delta


func _build() -> void:
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.45
	capsule.height = 1.1
	shape.shape = capsule
	shape.position = Vector3(0, 0.9, 0)
	add_child(shape)
	_mesh_root = Node3D.new()
	add_child(_mesh_root)
	var hull := MeshInstance3D.new()
	var hull_mesh := BoxMesh.new()
	hull_mesh.size = Vector3(0.95, 0.55, 1.15)
	var hull_material := StandardMaterial3D.new()
	hull_material.albedo_color = Color(0.28, 0.12, 0.14)
	hull_material.metallic = 0.7
	hull_material.roughness = 0.35
	hull_mesh.material = hull_material
	hull.mesh = hull_mesh
	hull.position = Vector3(0, 1.05, 0)
	_mesh_root.add_child(hull)
	_eye = MeshInstance3D.new()
	var eye_mesh := SphereMesh.new()
	eye_mesh.radius = 0.13
	eye_mesh.height = 0.26
	eye_mesh.radial_segments = 12
	eye_mesh.rings = 6
	var eye_material := StandardMaterial3D.new()
	eye_material.albedo_color = Color(1.0, 0.12, 0.12)
	eye_material.emission_enabled = true
	eye_material.emission = Color(1.0, 0.08, 0.08)
	eye_material.emission_energy_multiplier = 3.0
	eye_mesh.material = eye_material
	_eye.mesh = eye_mesh
	_eye.position = Vector3(0, 1.08, -0.60)
	_mesh_root.add_child(_eye)
	var light := OmniLight3D.new()
	light.position = Vector3(0, 1.1, -0.6)
	light.light_color = Color(1.0, 0.15, 0.1)
	light.light_energy = 0.6
	light.omni_range = 5.0
	_mesh_root.add_child(light)
