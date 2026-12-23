class_name PlayerActor
extends CharacterBody3D

## One FPS body. The same node runs three ways:
## - local client: mouse/keyboard, optimistic movement, sends 30 Hz input.
## - server: applies the latest input, gravity, and hitscan firing.
## - remote client: interpolates toward the latest authoritative snapshot.

const WALK_SPEED := 7.0
const SPRINT_SPEED := 11.0
const JUMP_SPEED := 8.5
const GRAVITY := 25.0
const MOUSE_SENSITIVITY := 0.0022
const FIRE_INTERVAL := 0.16
const INPUT_INTERVAL := 1.0 / 30.0
const RECOIL_PITCH := 0.012
const RECOIL_YAW := 0.002
const RECOIL_RECOVERY := 8.0
const BASE_FOV := 75.0
const SPRINT_FOV := 82.0

var server_controlled := false
var is_local := false
var peer_id: int = 0
var display_name := "Player"
var game: Node = null

var health := 100
var max_health := 100
var dead := false
var respawn_timer := 0.0

var yaw := 0.0
var pitch := 0.0
var move_input := Vector2.ZERO
var sprint_held := false
var fire_held := false
var jump_queued := false

var network_position := Vector3.ZERO
var network_yaw := 0.0
var network_pitch := 0.0
var network_dead := false
var progression_snapshot: Dictionary = {}
var progression_version: int = -1

var _fire_cooldown := 0.0
var _local_fire_cooldown := 0.0
var _input_send_timer := 0.0
var _muzzle_flash_timer := 0.0
var _recoil_pitch := 0.0
var _recoil_yaw := 0.0
var _weapon_kick := 0.0

var _camera: Camera3D
var _avatar: Node3D
var _view_model: Node3D
var _muzzle_flash: MeshInstance3D
var _name_label: Label3D


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1 | 4
	floor_snap_length = 0.3
	safe_margin = 0.04
	_build_body()
	_build_camera()
	_build_avatar()
	_build_view_model()
	if is_local:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func set_local_control(value: bool) -> void:
	is_local = value
	if _camera != null:
		_camera.current = value
	if _avatar != null:
		_avatar.visible = not value
	if _view_model != null:
		_view_model.visible = value
	if value and not server_controlled:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _apply_view_rotation() -> void:
	rotation.y = yaw + _recoil_yaw
	if _camera != null:
		_camera.rotation.x = clampf(pitch + _recoil_pitch, -1.45, 1.45)


func _update_camera_fov(delta: float, sprinting: bool) -> void:
	if _camera == null:
		return
	var target_fov := SPRINT_FOV if sprinting else BASE_FOV
	_camera.fov = lerpf(_camera.fov, target_fov, 1.0 - exp(-8.0 * delta))


func _input(event: InputEvent) -> void:
	if not is_local or server_controlled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		yaw -= motion.relative.x * MOUSE_SENSITIVITY
		pitch = clampf(pitch - motion.relative.y * MOUSE_SENSITIVITY, -1.45, 1.45)
		_apply_view_rotation()
	elif event is InputEventMouseButton:
		var mouse_button := event as InputEventMouseButton
		if mouse_button.button_index == MOUSE_BUTTON_LEFT and mouse_button.pressed \
				and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not network_dead:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey:
		var key_event := event as InputEventKey
		if not key_event.pressed or key_event.echo:
			return
		if key_event.physical_keycode == KEY_E:
			game.send_interact_request(global_position)
		elif key_event.physical_keycode == KEY_SPACE:
			jump_queued = true
			game.send_jump_request()
		elif key_event.physical_keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif key_event.physical_keycode == KEY_1:
			game.request_upgrade_for_peer(peer_id, "vitality", global_position)
		elif key_event.physical_keycode == KEY_2:
			game.request_upgrade_for_peer(peer_id, "weapon", global_position)


func _physics_process(delta: float) -> void:
	if _muzzle_flash_timer > 0.0:
		_muzzle_flash_timer -= delta
		if _muzzle_flash != null and _muzzle_flash_timer <= 0.0:
			_muzzle_flash.visible = false
	if is_local and not server_controlled:
		_local_physics(delta)
	elif server_controlled:
		_server_physics(delta)
	else:
		_remote_physics(delta)


func receive_input(state: Dictionary) -> void:
	if not server_controlled:
		return
	move_input = state.get("move", Vector2.ZERO)
	sprint_held = bool(state.get("sprint", false))
	fire_held = bool(state.get("fire", false))
	yaw = float(state.get("yaw", yaw))
	pitch = clampf(float(state.get("pitch", pitch)), -1.45, 1.45)


func apply_network_state(state: Dictionary) -> void:
	health = int(state.get("health", health))
	max_health = maxi(1, int(state.get("max_health", max_health)))
	dead = bool(state.get("dead", dead))
	var progression: Variant = state.get("progression", {})
	if progression is Dictionary:
		apply_progression(progression)
	if is_local:
		network_position = state.get("position", global_position)
		network_dead = dead
		if dead:
			velocity = Vector3.ZERO
		else:
			var correction: Vector3 = network_position - global_position
			if correction.length() > 2.5:
				global_position = network_position
			elif correction.length() > 0.1:
				global_position += correction * 0.12
	else:
		network_position = state.get("position", global_position)
		network_yaw = float(state.get("yaw", yaw))
		network_pitch = float(state.get("pitch", pitch))
		if _avatar != null:
			_avatar.visible = not dead


func apply_progression(state: Dictionary) -> void:
	var version := int(state.get("version", -1))
	if version <= progression_version:
		return
	progression_snapshot = state.duplicate(true)
	progression_version = version


func snapshot() -> Dictionary:
	return {
		"id": peer_id,
		"name": display_name,
		"position": global_position,
		"yaw": yaw,
		"pitch": pitch,
		"health": health,
		"max_health": max_health,
		"dead": dead,
	}


func take_damage(amount: int) -> void:
	if not server_controlled or dead or amount <= 0:
		return
	var previous_health := health
	health = maxi(0, health - amount)
	if health <= 0:
		dead = true
		respawn_timer = 3.0
		velocity = Vector3.ZERO
	if game != null and health < previous_health:
		game.player_damaged(self, previous_health - health)


func update_respawn(delta: float) -> void:
	if not server_controlled or not dead:
		return
	respawn_timer -= delta
	if respawn_timer <= 0.0:
		dead = false
		health = max_health
		respawn_timer = 0.0


func respawn_at(position: Vector3) -> void:
	if not server_controlled:
		return
	global_position = position
	velocity = Vector3.ZERO
	yaw = 0.0
	pitch = 0.0
	_recoil_pitch = 0.0
	_recoil_yaw = 0.0
	_weapon_kick = 0.0
	rotation.y = 0.0
	if _view_model != null:
		_view_model.position = Vector3(0.32, -0.28, -0.65)
	if _camera != null:
		_camera.rotation.x = 0.0
		_camera.fov = BASE_FOV


func _local_physics(delta: float) -> void:
	_recoil_pitch = move_toward(_recoil_pitch, 0.0, RECOIL_RECOVERY * delta)
	_recoil_yaw = move_toward(_recoil_yaw, 0.0, RECOIL_RECOVERY * delta)
	_weapon_kick = move_toward(_weapon_kick, 0.0, 0.8 * delta)
	_apply_view_rotation()
	if _view_model != null:
		_view_model.position = Vector3(0.32, -0.28, -0.65 + _weapon_kick)
	if network_dead:
		velocity = Vector3.ZERO
		move_and_slide()
		return
	var input := _local_input_vector()
	var sprint: bool = Input.is_physical_key_pressed(KEY_SHIFT)
	_update_camera_fov(delta, sprint and input.length_squared() > 0.0)
	var jump: bool = jump_queued
	jump_queued = false
	_move(delta, input, sprint, jump)
	_local_fire_cooldown -= delta
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if _local_fire_cooldown <= 0.0:
			_local_fire_cooldown = FIRE_INTERVAL
			_muzzle_flash_timer = 0.05
			if _muzzle_flash != null:
				_muzzle_flash.visible = true
		_recoil_pitch = minf(_recoil_pitch + RECOIL_PITCH, 0.08)
		_recoil_yaw += randf_range(-RECOIL_YAW, RECOIL_YAW)
		_weapon_kick = minf(_weapon_kick + 0.055, 0.12)
		_apply_view_rotation()
		if _view_model != null:
			_view_model.position = Vector3(0.32, -0.28, -0.65 + _weapon_kick)
	_input_send_timer -= delta
	if _input_send_timer <= 0.0:
		_input_send_timer = INPUT_INTERVAL
		var state := {
			"move": input,
			"sprint": sprint,
			"fire": Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED,
			"yaw": yaw + _recoil_yaw,
			"pitch": clampf(pitch + _recoil_pitch, -1.45, 1.45),
		}
		game.send_player_input(self, state)


func _server_physics(delta: float) -> void:
	rotation.y = yaw
	if _camera != null:
		_camera.rotation.x = pitch
	_fire_cooldown -= delta
	if fire_held and not dead and _fire_cooldown <= 0.0:
		_fire_cooldown = FIRE_INTERVAL
		game.server_player_fire(self)
	var jump: bool = jump_queued
	jump_queued = false
	_move(delta, move_input, sprint_held, jump)


func _remote_physics(delta: float) -> void:
	var weight: float = 1.0 - exp(-12.0 * delta)
	global_position = global_position.lerp(network_position, weight)
	rotation.y = lerp_angle(rotation.y, network_yaw, weight)
	if _camera != null:
		_camera.rotation.x = network_pitch


func _move(delta: float, input: Vector2, sprint: bool, jump: bool) -> void:
	if dead:
		velocity = Vector3.ZERO
		move_and_slide()
		return
	var gravity_direction := _gravity_direction()
	var up: Vector3 = -gravity_direction
	var desired: Vector3 = global_transform.basis * Vector3(input.x, 0.0, input.y)
	desired -= up * desired.dot(up)
	if desired.length_squared() > 0.000001:
		desired = desired.normalized() * (SPRINT_SPEED if sprint else WALK_SPEED)
	else:
		desired = Vector3.ZERO
	var vertical_speed := velocity.dot(gravity_direction)
	var planar_velocity := velocity - gravity_direction * vertical_speed
	var acceleration := 55.0 if is_on_floor() else 20.0
	planar_velocity = planar_velocity.move_toward(desired, acceleration * delta)
	if is_on_floor():
		if jump:
			velocity = planar_velocity - gravity_direction * JUMP_SPEED
		else:
			velocity = planar_velocity + gravity_direction * 1.0
	else:
		vertical_speed += GRAVITY * delta
		velocity = planar_velocity + gravity_direction * vertical_speed
	move_and_slide()


func _gravity_direction() -> Vector3:
	if global_position.y < -100.0:
		return (WorldBuilder.PLANET_CENTER - global_position).normalized()
	return Vector3.DOWN


func _local_input_vector() -> Vector2:
	var x := 0.0
	if Input.is_physical_key_pressed(KEY_D):
		x += 1.0
	if Input.is_physical_key_pressed(KEY_A):
		x -= 1.0
	var z := 0.0
	if Input.is_physical_key_pressed(KEY_S):
		z += 1.0
	if Input.is_physical_key_pressed(KEY_W):
		z -= 1.0
	return Vector2(x, z).normalized()


func _build_body() -> void:
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	shape.shape = capsule
	shape.position = Vector3(0, 0.9, 0)
	add_child(shape)


func _build_camera() -> void:
	_camera = Camera3D.new()
	_camera.position = Vector3(0, 1.65, 0)
	_camera.current = is_local
	_camera.near = 0.05
	_camera.far = 3000.0
	add_child(_camera)


func _build_avatar() -> void:
	_avatar = Node3D.new()
	_avatar.visible = not is_local
	add_child(_avatar)
	var palette: Array[Color] = [
		Color(0.75, 0.35, 0.25), Color(0.25, 0.55, 0.80), Color(0.35, 0.70, 0.35),
		Color(0.75, 0.60, 0.25), Color(0.60, 0.35, 0.75), Color(0.85, 0.50, 0.60),
	]
	var color: Color = palette[absi(peer_id) % palette.size()]
	var body_mesh := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	var body_material := StandardMaterial3D.new()
	body_material.albedo_color = color
	body_material.roughness = 0.7
	capsule.material = body_material
	body_mesh.mesh = capsule
	body_mesh.position = Vector3(0, 0.9, 0)
	_avatar.add_child(body_mesh)
	var visor := MeshInstance3D.new()
	var visor_mesh := BoxMesh.new()
	visor_mesh.size = Vector3(0.38, 0.12, 0.10)
	var visor_material := StandardMaterial3D.new()
	visor_material.albedo_color = Color(0.3, 0.95, 1.0)
	visor_material.emission_enabled = true
	visor_material.emission = Color(0.3, 0.95, 1.0)
	visor_material.emission_energy_multiplier = 2.0
	visor_mesh.material = visor_material
	visor.mesh = visor_mesh
	visor.position = Vector3(0, 1.55, -0.30)
	_avatar.add_child(visor)
	var gun := MeshInstance3D.new()
	var gun_mesh := BoxMesh.new()
	gun_mesh.size = Vector3(0.12, 0.14, 0.70)
	gun_mesh.material = _gun_material()
	gun.mesh = gun_mesh
	gun.position = Vector3(0.32, 1.08, -0.48)
	_avatar.add_child(gun)
	_name_label = Label3D.new()
	_name_label.text = display_name
	_name_label.position = Vector3(0, 2.25, 0)
	_name_label.font_size = 42
	_name_label.pixel_size = 0.008
	_name_label.modulate = Color(1, 1, 1, 0.9)
	_name_label.outline_size = 6
	_name_label.outline_modulate = Color(0, 0, 0, 0.8)
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_avatar.add_child(_name_label)


func _build_view_model() -> void:
	_view_model = Node3D.new()
	_view_model.position = Vector3(0.32, -0.28, -0.65)
	_view_model.visible = is_local
	_camera.add_child(_view_model)
	var body := MeshInstance3D.new()
	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(0.12, 0.12, 0.65)
	body_mesh.material = _gun_material()
	body.mesh = body_mesh
	_view_model.add_child(body)
	var barrel := MeshInstance3D.new()
	var barrel_mesh := CylinderMesh.new()
	barrel_mesh.top_radius = 0.035
	barrel_mesh.bottom_radius = 0.035
	barrel_mesh.height = 0.35
	barrel_mesh.material = _gun_material()
	barrel.mesh = barrel_mesh
	barrel.rotation_degrees.x = 90.0
	barrel.position = Vector3(0, 0.01, -0.45)
	_view_model.add_child(barrel)
	_muzzle_flash = MeshInstance3D.new()
	var flash_mesh := SphereMesh.new()
	flash_mesh.radius = 0.08
	flash_mesh.height = 0.16
	flash_mesh.radial_segments = 8
	flash_mesh.rings = 4
	var flash_material := StandardMaterial3D.new()
	flash_material.albedo_color = Color(1.0, 0.85, 0.25)
	flash_material.emission_enabled = true
	flash_material.emission = Color(1.0, 0.75, 0.15)
	flash_material.emission_energy_multiplier = 4.0
	flash_mesh.material = flash_material
	_muzzle_flash.mesh = flash_mesh
	_muzzle_flash.position = Vector3(0, 0.01, -0.65)
	_muzzle_flash.visible = false
	_view_model.add_child(_muzzle_flash)


func _gun_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.12, 0.14, 0.16)
	material.roughness = 0.45
	material.metallic = 0.7
	return material
