extends AnimatableBody3D

## The space elevator platform. Its origin is the walkable top surface.
## The server drives the target; clients follow the same speed from
## server snapshots. sync_to_physics lets standing players ride it.

var server_controlled := false
var current_y := WorldBuilder.ELEVATOR_TOP
var target_y := WorldBuilder.ELEVATOR_TOP
var _network_y := WorldBuilder.ELEVATOR_TOP
var speed := 12.0


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	sync_to_physics = true
	global_position = Vector3(0, current_y, 0)

	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(8, 0.5, 8)
	shape.shape = box_shape
	shape.position = Vector3(0, -0.25, 0)
	add_child(shape)

	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(8, 0.5, 8)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.48, 0.54, 0.60)
	material.roughness = 0.7
	material.emission_enabled = true
	material.emission = Color(0.10, 0.55, 0.55)
	material.emission_energy_multiplier = 0.35
	mesh.material = material
	mesh_instance.mesh = mesh
	mesh_instance.position = Vector3(0, -0.25, 0)
	add_child(mesh_instance)


func _physics_process(delta: float) -> void:
	if not server_controlled:
		if not is_equal_approx(current_y, _network_y):
			current_y = move_toward(current_y, _network_y, 24.0 * delta)
			global_position.y = current_y
		return
	if is_equal_approx(current_y, target_y):
		if not is_equal_approx(global_position.y, current_y):
			global_position.y = current_y
		return
	var step: float = speed * delta
	var next_y: float = move_toward(current_y, target_y, step)
	current_y = next_y
	global_position.y = current_y


func apply_network_y(network_y: float, next_target: float) -> void:
	_network_y = clampf(network_y, WorldBuilder.ELEVATOR_BOTTOM, WorldBuilder.ELEVATOR_TOP)
	set_target_y(next_target)


func set_target_y(next_target: float) -> void:
	target_y = clampf(next_target, WorldBuilder.ELEVATOR_BOTTOM, WorldBuilder.ELEVATOR_TOP)


func request_from_position(player_position: Vector3) -> void:
	# Callers can press E at either end. Sending it to the other end is
	# deliberately simple and reliable for a single-shaft prototype.
	if player_position.y > -69.0:
		set_target_y(WorldBuilder.ELEVATOR_BOTTOM)
	else:
		set_target_y(WorldBuilder.ELEVATOR_TOP)


func is_near_endpoint(player_position: Vector3) -> bool:
	var horizontal_distance: float = Vector2(player_position.x, player_position.z).length()
	if horizontal_distance > 8.0:
		return false
	return absf(player_position.y - WorldBuilder.ELEVATOR_TOP) < 5.0 \
		or absf(player_position.y - WorldBuilder.ELEVATOR_BOTTOM) < 5.0
