class_name WorldBuilder
extends RefCounted

const STATION_SPAWN := Vector3(8.0, 0.2, 8.0)
const STATION_TERMINAL := Vector3(12.0, 0.0, 8.0)
const PLANET_TERMINAL := Vector3(10.0, -138.0, -18.0)
const LANDING_ZONE := Vector3(0.0, -138.0, -24.0)
const PLANET_CENTER := Vector3(0.0, -440.0, 0.0)
const PLANET_RADIUS := 300.0
const ELEVATOR_TOP := 0.0
const ELEVATOR_BOTTOM := -138.0


static func build(parent: Node3D, visuals: bool) -> void:
	_build_station(parent, visuals)
	_build_planet(parent, visuals)
	_build_elevator_shaft(parent, visuals)
	if visuals:
		_build_environment(parent)
		_build_stars(parent)


static func terminal_positions() -> Array[Vector3]:
	return [STATION_TERMINAL, PLANET_TERMINAL]


static func planet_surface_y(x: float, z: float) -> float:
	var horizontal := x * x + z * z
	if horizontal >= PLANET_RADIUS * PLANET_RADIUS:
		return PLANET_CENTER.y + PLANET_RADIUS
	return PLANET_CENTER.y + sqrt(PLANET_RADIUS * PLANET_RADIUS - horizontal)


static func _build_station(parent: Node3D, visuals: bool) -> void:
	# The floor has a real 10 x 10 m opening for the elevator.
	_box(parent, "StationFloorWest", Vector3(45, 1, 80), Vector3(-27.5, -0.5, 0), Color(0.20, 0.24, 0.29), visuals)
	_box(parent, "StationFloorEast", Vector3(45, 1, 80), Vector3(27.5, -0.5, 0), Color(0.20, 0.24, 0.29), visuals)
	_box(parent, "StationFloorNorth", Vector3(10, 1, 35), Vector3(0, -0.5, 22.5), Color(0.20, 0.24, 0.29), visuals)
	_box(parent, "StationFloorSouth", Vector3(10, 1, 35), Vector3(0, -0.5, -22.5), Color(0.20, 0.24, 0.29), visuals)
	_box(parent, "StationWallWest", Vector3(1, 6, 80), Vector3(-50, 3, 0), Color(0.30, 0.34, 0.40), visuals)
	_box(parent, "StationWallEast", Vector3(1, 6, 80), Vector3(50, 3, 0), Color(0.30, 0.34, 0.40), visuals)
	_box(parent, "StationWallNorth", Vector3(100, 6, 1), Vector3(0, 3, 40), Color(0.30, 0.34, 0.40), visuals)
	_box(parent, "StationWallSouth", Vector3(100, 6, 1), Vector3(0, 3, -40), Color(0.30, 0.34, 0.40), visuals)
	_box(parent, "CrateA", Vector3(4, 2, 4), Vector3(-16, 1, -12), Color(0.38, 0.31, 0.20), visuals)
	_box(parent, "CrateB", Vector3(3, 3, 3), Vector3(-20, 1.5, -8), Color(0.28, 0.36, 0.40), visuals)
	_box(parent, "CrateC", Vector3(5, 1.5, 3), Vector3(22, 0.75, -18), Color(0.38, 0.31, 0.20), visuals)
	for x in [-30.0, 30.0]:
		for z in [-25.0, 25.0]:
			_box(parent, "SupportPillar", Vector3(1.2, 8, 1.2), Vector3(x, 4, z), Color(0.42, 0.46, 0.52), visuals)
	_terminal(parent, STATION_TERMINAL, visuals)
	if visuals:
		_label(parent, "ORBITAL STATION // KEPLER-9", Vector3(0, 5.5, 37), Color(0.65, 0.90, 1.0), 54)
		_label(parent, "MISSION TERMINAL  [E]", STATION_TERMINAL + Vector3(0, 2.5, 0), Color(0.40, 1.0, 0.80), 34)
		for pos in [Vector3(-28, 5, 0), Vector3(28, 5, 0), Vector3(0, 5, 28)]:
			var light := OmniLight3D.new()
			light.position = pos
			light.light_color = Color(0.55, 0.75, 1.0)
			light.light_energy = 2.2
			light.omni_range = 35
			parent.add_child(light)


static func _build_planet(parent: Node3D, visuals: bool) -> void:
	var planet := StaticBody3D.new()
	planet.name = "Planet"
	planet.position = PLANET_CENTER
	planet.collision_layer = 1
	planet.collision_mask = 0
	var sphere_shape := SphereShape3D.new()
	sphere_shape.radius = PLANET_RADIUS
	var sphere_collision := CollisionShape3D.new()
	sphere_collision.shape = sphere_shape
	planet.add_child(sphere_collision)
	parent.add_child(planet)
	if visuals:
		var sphere := SphereMesh.new()
		sphere.radius = PLANET_RADIUS
		sphere.height = PLANET_RADIUS * 2.0
		sphere.radial_segments = 64
		sphere.rings = 32
		sphere.material = _material(Color(0.12, 0.32, 0.42), 0.95)
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.mesh = sphere
		planet.add_child(mesh_instance)
		var atmosphere := SphereMesh.new()
		atmosphere.radius = PLANET_RADIUS + 5.0
		atmosphere.height = (PLANET_RADIUS + 5.0) * 2.0
		atmosphere.radial_segments = 64
		atmosphere.rings = 32
		var atmosphere_material := _material(Color(0.20, 0.55, 1.0, 0.10), 1.0)
		atmosphere_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		atmosphere.material = atmosphere_material
		var atmosphere_instance := MeshInstance3D.new()
		atmosphere_instance.mesh = atmosphere
		planet.add_child(atmosphere_instance)
	# A flat landing pad makes the elevator and surface missions navigable.
	_box(parent, "LandingPad", Vector3(44, 1, 44), Vector3(0, -138.5, -14), Color(0.24, 0.29, 0.31), visuals)
	_box(parent, "LandingPadStripe", Vector3(1, 0.05, 28), Vector3(0, -137.96, -14), Color(0.95, 0.65, 0.15), visuals)
	_terminal(parent, PLANET_TERMINAL, visuals)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9137
	for i in range(18):
		var angle := rng.randf_range(0.0, TAU)
		var distance := rng.randf_range(38.0, 115.0)
		var x := cos(angle) * distance
		var z := sin(angle) * distance - 14.0
		var radius := rng.randf_range(1.5, 4.5)
		_rock(parent, Vector3(x, planet_surface_y(x, z) + radius * 0.35, z), radius, visuals)
	if visuals:
		_label(parent, "SURFACE // ROGUE FRONT", Vector3(0, -130, -32), Color(0.65, 0.90, 1.0), 54)
		_label(parent, "MISSION TERMINAL  [E]", PLANET_TERMINAL + Vector3(0, 2.5, 0), Color(0.40, 1.0, 0.80), 34)


static func _build_elevator_shaft(parent: Node3D, visuals: bool) -> void:
	for x in [-4.4, 4.4]:
		for z in [-4.4, 4.4]:
			_box(parent, "ElevatorRail", Vector3(0.18, 138, 0.18), Vector3(x, -69, z), Color(0.50, 0.56, 0.62), visuals)
	if visuals:
		_label(parent, "SPACE ELEVATOR\nPRESS [E] TO CALL", Vector3(0, 3.5, 5.5), Color(0.95, 0.80, 0.35), 38)


static func _terminal(parent: Node3D, pos: Vector3, visuals: bool) -> void:
	var body := StaticBody3D.new()
	body.name = "MissionTerminal"
	body.position = pos
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(2.2, 1.4, 1.2)
	shape.shape = box_shape
	shape.position = Vector3(0, 0.7, 0)
	body.add_child(shape)
	parent.add_child(body)
	if visuals:
		var base := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(2.2, 1.4, 1.2)
		mesh.material = _material(Color(0.16, 0.20, 0.24), 0.8)
		base.mesh = mesh
		base.position = Vector3(0, 0.7, 0)
		body.add_child(base)
		var screen := MeshInstance3D.new()
		var screen_mesh := BoxMesh.new()
		screen_mesh.size = Vector3(1.7, 0.65, 0.08)
		screen_mesh.material = _emissive_material(Color(0.15, 0.95, 0.65))
		screen.mesh = screen_mesh
		screen.position = Vector3(0, 1.05, -0.62)
		body.add_child(screen)


static func _rock(parent: Node3D, pos: Vector3, radius: float, visuals: bool) -> void:
	var body := StaticBody3D.new()
	body.name = "SurfaceRock"
	body.position = pos
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var sphere_shape := SphereShape3D.new()
	sphere_shape.radius = radius
	shape.shape = sphere_shape
	body.add_child(shape)
	parent.add_child(body)
	if visuals:
		var mesh_instance := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = radius
		sphere.height = radius * 2.0
		sphere.radial_segments = 16
		sphere.rings = 8
		sphere.material = _material(Color(0.32, 0.30, 0.27), 1.0)
		mesh_instance.mesh = sphere
		body.add_child(mesh_instance)


static func _box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, color: Color, visuals: bool) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = pos
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	shape.shape = box_shape
	body.add_child(shape)
	parent.add_child(body)
	if visuals:
		var mesh_instance := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = size
		mesh.material = _material(color, 0.9)
		mesh_instance.mesh = mesh
		body.add_child(mesh_instance)
	return body


static func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material


static func _emissive_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 2.5
	return material


static func _label(parent: Node3D, text: String, pos: Vector3, color: Color, font_size: int) -> void:
	var label := Label3D.new()
	label.text = text
	label.position = pos
	label.font_size = font_size
	label.pixel_size = 0.01
	label.modulate = color
	label.outline_size = 8
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = false
	parent.add_child(label)


static func _build_environment(parent: Node3D) -> void:
	var world_environment := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.005, 0.008, 0.025)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.35, 0.45, 0.60)
	environment.ambient_light_energy = 0.35
	world_environment.environment = environment
	parent.add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -30, 0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	parent.add_child(sun)


static func _build_stars(parent: Node3D) -> void:
	var star_mesh := SphereMesh.new()
	star_mesh.radius = 0.45
	star_mesh.height = 0.9
	star_mesh.radial_segments = 4
	star_mesh.rings = 2
	var star_material := _material(Color(0.9, 0.95, 1.0), 1.0)
	star_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_mesh.material = star_material
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = star_mesh
	multimesh.instance_count = 500
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in range(500):
		var direction := Vector3(
			rng.randf_range(-1.0, 1.0),
			rng.randf_range(-1.0, 1.0),
			rng.randf_range(-1.0, 1.0)
		).normalized()
		var transform := Transform3D(Basis(), Vector3(0, -100, 0) + direction * rng.randf_range(650.0, 900.0))
		multimesh.set_instance_transform(i, transform)
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	parent.add_child(instance)
