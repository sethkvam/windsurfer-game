class_name WorldBuilder
extends Node3D

const OceanSurfaceMaterialScript := preload("res://world/ocean_surface_material.gd")
const PropBatcherScript := preload("res://world/prop_batcher.gd")
const GrindRailScript := preload("res://world/grind_rail.gd")
const CourseFeatureMaterialScript := preload("res://world/course_feature_material.gd")
const BEACON_ASSET_PATH := "res://assets/models/windward_beacon.glb"
const GATE_ASSET_PATH := "res://assets/models/course_gate.glb"
const BUOY_ASSET_PATH := "res://assets/models/course_buoy.glb"
const ROCK_ASSET_PATH := "res://assets/models/reef_rock.glb"
const ISLAND_ASSET_PATH := "res://assets/models/islands.glb"
const IslandSurfaceMaterialScript := preload("res://world/island_surface_material.gd")

## Authors Windfall's complete 350 m coastal arena at runtime. Collision and
## fallbacks stay deterministic in code while compact Blender props add detail.
## Every course in CourseCatalog is built from its CourseDefinition, and only
## the active one shows and collides. StyleDirector reskins everything without
## touching physics.

const WATER_SIZE := 350.0
## Shelf depth under an island's beach (below the deepest Rolling Swell
## trough, so shore foam never rings it) and where it meets the lagoon floor.
const SHELF_TOP_DEPTH := -2.2
const SHELF_FLOOR_DEPTH := -5.9
const CourseCatalogScript := preload("res://gameplay/courses/course_catalog.gd")

## The course whose gates and markers are shown; see set_active_course.
var course: CourseDefinition = CourseCatalogScript.WINDWARD_CIRCUIT
var _course_roots := {}
var _wind_field
var _built := false
var _spawn_transform := Transform3D(Basis.from_euler(Vector3(0.0, PI, 0.0)), GameConfig.START_POSITION)
var _wind_visualizer: WindVisualizer

var _island_material: ShaderMaterial
var _sand_material: StandardMaterial3D
var _rock_material: StandardMaterial3D
var _foliage_material: StandardMaterial3D
var _course_material: StandardMaterial3D
var _course_accent_material: StandardMaterial3D
var _water_material_instance: ShaderMaterial
var _asset_cache := {}
var _prop_batcher: Node3D
var _buoy_proxy: CylinderMesh
var _rock_proxy: SphereMesh
var _reef_proxy: BoxMesh
## The ocean grid is the same for every world and costs about 0.1 s of
## GDScript to build, so the scene tree's root keeps one for every world built
## in it (a static would outlive the scripts at exit); each world sets its own
## water material as an override.
const OCEAN_MESH_META := &"windfall_ocean_mesh"


func _ready() -> void:
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null and not settings.settings_changed.is_connected(_on_settings_changed):
		settings.settings_changed.connect(_on_settings_changed)
	if _wind_field != null and not _built:
		_build_world()


func configure(wind_field) -> void:
	_wind_field = wind_field
	if _built:
		if _wind_visualizer != null:
			_wind_visualizer.configure(_wind_field)
		return
	_build_world()


func get_spawn_transform() -> Transform3D:
	return _spawn_transform


## Shows `definition`'s gates and markers and hides the other courses. Hidden
## gates are disabled, so their pillars stop colliding.
func set_active_course(definition: CourseDefinition) -> void:
	course = definition
	if _built:
		_apply_active_course()


func _apply_active_course() -> void:
	for id: String in _course_roots:
		var active := id == course.id
		var root := _course_roots[id] as Node3D
		root.visible = active
		root.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
		_prop_batcher.set_clusters_visible(id, active)


func _build_world() -> void:
	if _built:
		return
	_built = true
	name = "ProceduralCoastalArena"
	_create_materials()
	_prop_batcher = PropBatcherScript.new()
	_prop_batcher.name = "BatchedCourseArt"
	add_child(_prop_batcher)
	_build_atmosphere()
	_build_water()
	_build_islands()
	_build_course_loop()
	_build_boundary_reef()
	_prop_batcher.build_batches()
	_apply_active_course()
	_build_wind_visualization()
	_on_settings_changed({})


func _create_materials() -> void:
	_sand_material = _material(Color("d9bb78"), 0.92, 0.0)
	_rock_material = _material(Color("526d68"), 0.82, 0.0)
	_foliage_material = _material(Color("2f7663"), 0.78, 0.0)
	_course_material = _material(Color("f4df8c"), 0.58, 0.0)
	_course_accent_material = _material(Color("ff754d"), 0.42, 0.0)
	_course_accent_material.emission_enabled = true
	_course_accent_material.emission = Color("a82d27")
	_course_accent_material.emission_energy_multiplier = 0.45


func _build_atmosphere() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.72
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.fog_enabled = true
	environment.fog_light_color = Color("9dc9d0")
	environment.fog_light_energy = 0.55
	environment.fog_density = 0.0035
	environment.fog_height = -1.5
	environment.fog_height_density = 0.055

	var sky_material := preload("res://world/sky_material.gd").create()
	var sky := Sky.new()
	sky.sky_material = sky_material
	environment.sky = sky

	var world_environment := WorldEnvironment.new()
	world_environment.name = "CoastalAtmosphere"
	world_environment.environment = environment
	world_environment.set_meta("style_role", "environment")
	add_child(world_environment)

	var sun := DirectionalLight3D.new()
	sun.name = "WarmSun"
	sun.rotation_degrees = Vector3(-52.0, -38.0, 0.0)
	sun.light_color = Color("ffe9bd")
	sun.light_energy = 1.22
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 230.0
	sun.add_to_group("style_lighting")
	sun.set_meta("style_role", "sun")
	add_child(sun)


func _build_water() -> void:
	var water := MeshInstance3D.new()
	water.name = "AnimatedWater"
	var material := _water_material()
	material.set_shader_parameter("sun_direction", get_node("WarmSun").basis.z.normalized())
	if _wind_field is WindField:
		_wind_field.ocean_material = material
		_wind_field.waves.apply_to(material, _wind_field.simulation_time_seconds)
	water.mesh = _ocean_mesh()
	water.material_override = material
	water.extra_cull_margin = WaveSurface.MAX_DISPLACEMENT
	water.position.y = GameConfig.WATER_LEVEL
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mark_style(water, "style_water", "water")
	add_child(water)

	var seabed := MeshInstance3D.new()
	seabed.name = "LagoonFloor"
	var seabed_mesh := BoxMesh.new()
	seabed_mesh.size = Vector3(WATER_SIZE, 2.0, WATER_SIZE)
	seabed_mesh.material = _material(Color("406f73"), 1.0, 0.0)
	seabed.mesh = seabed_mesh
	seabed.position.y = -7.0
	_mark_style(seabed, "style_seabed", "water")
	add_child(seabed)


func _ocean_mesh() -> ArrayMesh:
	var holder: Node = get_tree().root if is_inside_tree() else null
	if holder != null and holder.has_meta(OCEAN_MESH_META):
		return holder.get_meta(OCEAN_MESH_META) as ArrayMesh
	# Preserve the 0.625 m contact grid across the playable arena. Outside it,
	# gradually larger cells extend to the horizon without a visible tile seam.
	var positive: Array[float] = []
	for i in range(281):
		positive.append(float(i) * 0.625)
	var spacing := 0.625
	while positive.back() < 1600.0:
		spacing *= 1.32
		positive.append(positive.back() + spacing)
	var coordinates: Array[float] = []
	for i in range(positive.size() - 1, 0, -1):
		coordinates.append(-positive[i])
	coordinates.append_array(positive)
	var width := coordinates.size()
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	vertices.resize(width * width)
	normals.resize(width * width)
	indices.resize((width - 1) * (width - 1) * 6)
	for z in width:
		for x in width:
			var index := z * width + x
			vertices[index] = Vector3(coordinates[x], 0.0, coordinates[z])
			normals[index] = Vector3.UP
			if x < width - 1 and z < width - 1:
				var offset := (z * (width - 1) + x) * 6
				indices[offset] = index
				indices[offset + 1] = index + 1
				indices[offset + 2] = index + width
				indices[offset + 3] = index + 1
				indices[offset + 4] = index + width + 1
				indices[offset + 5] = index + width
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if holder != null:
		holder.set_meta(OCEAN_MESH_META, mesh)
	return mesh


func _build_islands() -> void:
	# The home island opens toward the spawn, then smaller islets frame the loop.
	for island in GameConfig.ISLANDS:
		_create_island(island[0], island[1], island[2], island[3])

	# A tall, unmistakable navigation landmark is visible from the entire arena.
	var lighthouse_base := Vector3(-68.0, 6.1, -20.0)
	_create_landmark_tower(lighthouse_base)
	_build_shelves()


## Sandy shelves rise from the lagoon floor under the water where the long
## swells shoal (WaveSurface.shoals), so the calm reads as shallow water: the
## ocean tints and throws caustics by its depth over them. Visual only; they
## never collide and the opaque sea always covers them.
func _build_shelves() -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color("c9b27a")
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	for island in GameConfig.ISLANDS:
		var centre: Vector3 = island[1]
		var radius: float = island[2]
		_add_shelf(island[0] + "Shelf", Vector2(centre.x, centre.z), radius * 0.8, SHELF_TOP_DEPTH,
			radius + WaveSurface.SHORE_CALM_MARGIN + WaveSurface.SHOAL_DISTANCE, SHELF_FLOOR_DEPTH, material)
	# The reef shelf climbs outward from open water to the boundary rocks.
	_add_shelf("ReefShelf", Vector2.ZERO, WaveSurface.REEF_CALM_RADIUS - WaveSurface.SHOAL_DISTANCE, SHELF_FLOOR_DEPTH,
		GameConfig.WORLD_RADIUS + 10.0, SHELF_TOP_DEPTH, material)


func _add_shelf(label: String, centre: Vector2, inner_radius: float, inner_y: float, outer_radius: float, outer_y: float, material: Material) -> void:
	const SEGMENTS := 96
	const RINGS := 10
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for ring in RINGS + 1:
		var u := float(ring) / RINGS
		var radius := lerpf(inner_radius, outer_radius, u)
		var y := lerpf(inner_y, outer_y, u * u * (3.0 - 2.0 * u))
		for segment in SEGMENTS:
			var angle := TAU * segment / SEGMENTS
			vertices.append(Vector3(centre.x + cos(angle) * radius, y, centre.y + sin(angle) * radius))
	for ring in RINGS:
		for segment in SEGMENTS:
			var a := ring * SEGMENTS + segment
			var b := ring * SEGMENTS + (segment + 1) % SEGMENTS
			indices.append_array([a, b, a + SEGMENTS, b, b + SEGMENTS, a + SEGMENTS])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var shelf := MeshInstance3D.new()
	shelf.name = label
	shelf.mesh = mesh
	shelf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shelf.material_override = material
	shelf.add_to_group("sand_shelf")
	# StyleDirector would read "Shelf" names as land; the sea tints them instead.
	shelf.set_meta("presentation_effect", "sand_shelf")
	add_child(shelf)


func _create_island(label: String, position: Vector3, radius: float, height: float) -> void:
	var body := StaticBody3D.new()
	body.name = label
	body.position = position
	body.collision_layer = 1
	body.collision_mask = 2
	body.add_to_group("world_collision")
	add_child(body)

	var collision := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius * 0.88
	shape.height = height
	collision.shape = shape
	body.add_child(collision)
	if _add_authored_island(body, label):
		return

	var beach := MeshInstance3D.new()
	var beach_mesh := CylinderMesh.new()
	beach_mesh.top_radius = radius * 0.72
	beach_mesh.bottom_radius = radius
	beach_mesh.height = height
	beach_mesh.radial_segments = 32
	beach_mesh.rings = 3
	beach_mesh.material = _sand_material
	beach.mesh = beach_mesh
	_mark_style(beach, "style_land", "land")
	body.add_child(beach)

	var crown := MeshInstance3D.new()
	var crown_mesh := CylinderMesh.new()
	crown_mesh.top_radius = radius * 0.48
	crown_mesh.bottom_radius = radius * 0.70
	crown_mesh.height = height * 0.72
	crown_mesh.radial_segments = 24
	crown_mesh.material = _foliage_material
	crown.mesh = crown_mesh
	crown.position.y = height * 0.48
	_mark_style(crown, "style_foliage", "foliage")
	body.add_child(crown)

	# Three rock teeth break up the procedural silhouette without random state.
	for index in 3:
		var angle := float(index) * TAU / 3.0 + radius * 0.07
		var rock_position := Vector3(cos(angle) * radius * 0.73, height * 0.52, sin(angle) * radius * 0.73)
		_create_rock_visual(body, rock_position, Vector3(radius * 0.18, height * 0.42, radius * 0.14))


func _build_course_loop() -> void:
	var course_root := Node3D.new()
	course_root.name = "RideableCourseLoop"
	add_child(course_root)

	for definition in CourseCatalogScript.ALL:
		_build_course(course_root, definition)

	# Two broad launch ramps are placed on long downwind reaches.
	_create_ramp(course_root, "WestLaunchRamp", Vector3(-100.0, 0.55, 45.0), deg_to_rad(28.0))
	_create_ramp(course_root, "SouthLaunchRamp", Vector3(12.0, 0.55, 105.0), deg_to_rad(-82.0))
	_build_trick_lines(course_root)


## One course's gates and markers, under a root that set_active_course shows
## or hides. Their batched art is clustered under the course id.
func _build_course(course_root: Node3D, definition: CourseDefinition) -> void:
	var root := Node3D.new()
	root.name = "%sCourse" % definition.title.replace(" ", "")
	root.set_meta("course_id", definition.id)
	course_root.add_child(root)
	_course_roots[definition.id] = root

	# Alternating coral and gold markers retain contrast in every StyleDirector
	# palette.
	for index in definition.gate_count():
		_create_gate(root, definition.gate_name(index), definition.gate_transform(index), index, definition.id)

	# Shallow buoys guide the eye between gates without fencing the rider in.
	for index in definition.marker_positions.size():
		_create_course_buoy(root, "LoopBuoy%02d" % index, definition.marker_positions[index], index, definition.id)


func _build_trick_lines(course_root: Node3D) -> void:
	var trick_root := Node3D.new()
	trick_root.name = "TrickLines"
	trick_root.add_to_group("course_guidance")
	course_root.add_child(trick_root)

	# A forgiving, low rail sits off the direct spawn lane so first-time riders
	# can approach it from open water without being fenced into a route.
	_create_grind_rail(
		trick_root,
		"Harbor Primer Glide",
		Vector3(-15.0, 0.82, 23.0),
		Vector3(-7.0, 0.82, 23.0),
		"Harbor Primer",
		"beginner",
		1.0,
		Color("4ee6dc")
	)

	# The west ramp resolves into a connected two-rail crest line. Both pieces
	# remain well inside the gate-four/three trigger centerlines.
	_create_grind_rail(
		trick_root,
		"West Launch Follow-Through",
		Vector3(-92.0, 0.86, 58.0),
		Vector3(-80.0, 1.15, 65.0),
		"West Launch Relay",
		"intermediate",
		1.20,
		Color("ffd25a")
	)
	_create_grind_rail(
		trick_root,
		"West Launch Crest",
		Vector3(-80.0, 1.15, 65.0),
		Vector3(-66.0, 1.32, 71.0),
		"West Launch Relay",
		"intermediate",
		1.30,
		Color("ffd25a")
	)

	# A rising kink gives the long southern return two linked transfer choices
	# while staying north of the gate-six to gate-seven race line.
	_create_grind_rail(
		trick_root,
		"Crosswind Kink Entry",
		Vector3(-1.0, 0.95, -73.0),
		Vector3(12.0, 1.40, -67.0),
		"Crosswind Kink",
		"intermediate",
		1.35,
		Color("ff755f")
	)
	_create_grind_rail(
		trick_root,
		"Crosswind Kink Exit",
		Vector3(12.0, 1.40, -67.0),
		Vector3(27.0, 1.05, -72.0),
		"Crosswind Kink",
		"intermediate",
		1.45,
		Color("ff755f")
	)

	# The expert route traces open water around North Islet rather than crossing
	# its collision footprint, climbing to the circuit's highest ride surface.
	_create_grind_rail(
		trick_root,
		"Stormhook Rise",
		Vector3(26.0, 1.40, -100.0),
		Vector3(32.0, 1.75, -111.0),
		"Stormhook Traverse",
		"expert",
		1.65,
		Color("bd75ff")
	)
	_create_grind_rail(
		trick_root,
		"Stormhook Crown",
		Vector3(32.0, 1.75, -111.0),
		Vector3(42.0, 2.08, -119.0),
		"Stormhook Traverse",
		"expert",
		1.85,
		Color("bd75ff")
	)


func _create_grind_rail(
	parent: Node3D,
	label: String,
	start: Vector3,
	end: Vector3,
	line_name: String,
	difficulty: String,
	multiplier: float,
	accent: Color
) -> void:
	var rail := GrindRailScript.new()
	rail.configure(label, start, end, line_name, difficulty, multiplier, accent)
	parent.add_child(rail)


func _create_gate(parent: Node3D, label: String, gate_transform: Transform3D, index: int, course_id: String) -> void:
	var gate := Node3D.new()
	gate.name = label
	gate.transform = gate_transform
	gate.add_to_group("course_gate")
	gate.set_meta("course_id", course_id)
	parent.add_child(gate)

	var material := _course_accent_material if index % 2 == 0 else _course_material
	var authored_art: bool = _prop_batcher.queue_asset_instance(
		GATE_ASSET_PATH,
		_relative_to_world(gate, Transform3D.IDENTITY),
		"landmark",
		"CourseGate",
		course_id
	)
	if authored_art:
		_create_box_collision(gate, "PortPillarCollision", Vector3(-5.8, 2.7, 0.0), Vector3(0.55, 5.4, 0.55))
		_create_box_collision(gate, "StarboardPillarCollision", Vector3(5.8, 2.7, 0.0), Vector3(0.55, 5.4, 0.55))
	else:
		_create_gate_piece(gate, "PortPillar", Vector3(-5.8, 2.7, 0.0), Vector3(0.55, 5.4, 0.55), material, true)
		_create_gate_piece(gate, "StarboardPillar", Vector3(5.8, 2.7, 0.0), Vector3(0.55, 5.4, 0.55), material, true)
		_create_gate_piece(gate, "Header", Vector3(0.0, 5.35, 0.0), Vector3(12.1, 0.38, 0.42), material, false)


func _create_gate_piece(parent: Node3D, label: String, position: Vector3, size: Vector3, material: Material, collidable: bool) -> void:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = label
	var box := BoxMesh.new()
	box.size = size
	box.material = material
	mesh_instance.mesh = box
	mesh_instance.position = position
	_mark_style(mesh_instance, "style_course", "landmark")
	parent.add_child(mesh_instance)
	if collidable:
		var body := StaticBody3D.new()
		body.name = "%sCollision" % label
		body.position = position
		body.collision_layer = 1
		body.add_to_group("world_collision")
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		collision.shape = shape
		body.add_child(collision)
		parent.add_child(body)


func _create_box_collision(parent: Node3D, label: String, position: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = label
	body.position = position
	body.collision_layer = 1
	body.add_to_group("world_collision")
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	parent.add_child(body)


func _create_ramp(parent: Node3D, label: String, position: Vector3, yaw: float) -> void:
	var body := StaticBody3D.new()
	body.name = label
	body.position = position
	body.rotation = Vector3(deg_to_rad(-9.5), yaw, 0.0)
	body.collision_layer = 1
	body.add_to_group("world_collision")
	body.add_to_group("course_ramp")
	parent.add_child(body)

	var size := Vector3(9.5, 0.7, 13.0)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)

	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	mesh_instance.material_override = CourseFeatureMaterialScript.ramp(Color("e94e64"), size)
	_mark_style(mesh_instance, "style_ramp", "landmark")
	# StyleDirector retints the lip and side skirts with the landmark colour.
	mesh_instance.set_meta("authored_palette", "landmark")
	body.add_child(mesh_instance)


func _create_course_buoy(parent: Node3D, label: String, position: Vector3, index: int, course_id: String) -> void:
	var cluster := "%s-%02d" % [course_id, int(index / 5)]
	var placement := _relative_to_world(parent, Transform3D(Basis.IDENTITY, position))
	var authored_art: bool = _prop_batcher.queue_asset_instance(
		BUOY_ASSET_PATH,
		placement,
		"landmark",
		"CourseBuoy",
		cluster,
		125.0
	)
	if authored_art:
		_prop_batcher.queue_mesh_instance(
			"CourseBuoyProxy",
			_buoy_proxy_mesh(),
			_relative_to_world(parent, Transform3D(Basis.IDENTITY, position + Vector3.UP * 0.9)),
			"landmark",
			cluster,
			110.0
		)
		return
	var buoy := MeshInstance3D.new()
	buoy.name = label
	var mesh := SphereMesh.new()
	mesh.radius = 0.42
	mesh.height = 0.84
	mesh.radial_segments = 12
	mesh.rings = 6
	mesh.material = _course_accent_material if index % 2 == 0 else _course_material
	buoy.mesh = mesh
	buoy.position = position
	_mark_style(buoy, "style_course", "landmark")
	parent.add_child(buoy)


func _build_boundary_reef() -> void:
	var reef_root := Node3D.new()
	reef_root.name = "BoundaryReef"
	reef_root.add_to_group("boundary_reef")
	add_child(reef_root)

	# Low overlapping reef shelves form a readable, collidable arena edge while
	# their generous gaps keep the horizon organic rather than wall-like.
	for index in 28:
		var angle := TAU * float(index) / 28.0
		var radius := GameConfig.WORLD_RADIUS - 5.5
		var position := Vector3(cos(angle) * radius, -0.72, sin(angle) * radius)
		var body := StaticBody3D.new()
		body.name = "ReefShelf%02d" % index
		body.position = position
		body.rotation.y = -angle
		body.collision_layer = 1
		body.add_to_group("world_collision")
		reef_root.add_child(body)

		var size := Vector3(15.2, 1.7 + float(index % 3) * 0.22, 5.8)
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		collision.shape = shape
		body.add_child(collision)

		var cluster := "%02d" % int(index / 4)
		var authored_scale := Vector3(size.x / 3.10, size.y / 2.10, size.z / 2.11)
		var authored_art: bool = _prop_batcher.queue_asset_instance(
			ROCK_ASSET_PATH,
			_relative_to_world(body, Transform3D(Basis.IDENTITY.scaled(authored_scale), Vector3.ZERO)),
			"land",
			"BoundaryRock",
			cluster,
			155.0
		)
		if authored_art:
			_prop_batcher.queue_mesh_instance(
				"BoundaryRockProxy",
				_reef_proxy_mesh(),
				_relative_to_world(body, Transform3D(Basis.IDENTITY.scaled(size), Vector3.UP * size.y * 0.5)),
				"land",
				cluster,
				135.0
			)
		else:
			var reef_mesh := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = size
			box.material = _rock_material
			reef_mesh.mesh = box
			_mark_style(reef_mesh, "style_reef", "land")
			body.add_child(reef_mesh)


func _create_landmark_tower(position: Vector3) -> void:
	var landmark := Node3D.new()
	landmark.name = "WindwardBeacon"
	landmark.position = position
	landmark.add_to_group("landmark")
	add_child(landmark)
	var authored_art := _instantiate_authored_asset(BEACON_ASSET_PATH, "WindwardBeaconArt", "landmark")
	if authored_art != null:
		# The red-and-ivory daymark is the beacon's identity in every art
		# style; StyleDirector keeps its authored finishes and adds outlines.
		for geometry in authored_art.find_children("*", "GeometryInstance3D", true, false):
			geometry.set_meta("authored_palette", "fixed")
		landmark.add_child(authored_art)
		_create_box_collision(landmark, "BeaconTowerCollision", Vector3(0.0, 7.35, 0.0), Vector3(3.4, 14.7, 3.4))
	else:
		_create_gate_piece(landmark, "BeaconTower", Vector3.ZERO, Vector3(4.2, 15.0, 4.2), _course_material, true)
	var lamp := OmniLight3D.new()
	lamp.name = "BeaconLamp"
	lamp.position.y = 12.75 if authored_art != null else 8.4
	lamp.omni_range = 34.0
	lamp.light_color = Color("ffb34f")
	lamp.light_energy = 3.0
	lamp.add_to_group("style_lighting")
	landmark.add_child(lamp)


## Sculpted Blender terrain and palms for one island, placed so the authored
## waterline meets the ocean. Collision stays the cylinder built above.
func _add_authored_island(body: Node3D, label: String) -> bool:
	if not ResourceLoader.exists(ISLAND_ASSET_PATH):
		return false
	if not _asset_cache.has(ISLAND_ASSET_PATH):
		_asset_cache[ISLAND_ASSET_PATH] = load(ISLAND_ASSET_PATH) as PackedScene
	var packed: PackedScene = _asset_cache[ISLAND_ASSET_PATH]
	if packed == null:
		return false
	var scene := packed.instantiate()
	var terrain := scene.find_child(label + "Terrain", true, false) as MeshInstance3D
	if terrain == null:
		scene.free()
		return false
	terrain.get_parent().remove_child(terrain)
	scene.free()
	terrain.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, GameConfig.WATER_LEVEL - body.position.y, 0.0))
	body.add_child(terrain)
	if _island_material == null:
		_island_material = IslandSurfaceMaterialScript.create()
	terrain.material_override = _island_material
	terrain.add_to_group("blender_authored_art")
	_mark_style(terrain, "style_island", "island")
	for child in terrain.get_children():
		if not child is MeshInstance3D:
			continue
		if "Fronds" in child.name:
			_mark_style(child, "style_foliage", "foliage")
		else:
			# Trunks and headland boulders keep their authored colour in every
			# art style rather than taking the sand tint.
			child.set_meta("presentation_effect", "island_detail")
	return true


func _create_rock_visual(parent: Node3D, position: Vector3, size: Vector3) -> void:
	var cluster := parent.name
	var authored_scale := Vector3(size.x / 1.55, size.y / 1.05, size.z / 1.055)
	var authored_art: bool = _prop_batcher.queue_asset_instance(
		ROCK_ASSET_PATH,
		_relative_to_world(parent, Transform3D(Basis.IDENTITY.scaled(authored_scale), position)),
		"land",
		"IslandRock",
		cluster,
		155.0
	)
	if authored_art:
		_prop_batcher.queue_mesh_instance(
			"IslandRockProxy",
			_rock_proxy_mesh(),
			_relative_to_world(parent, Transform3D(Basis.IDENTITY.scaled(size), position + Vector3.UP * size.y)),
			"land",
			cluster,
			135.0
		)
		return
	var rock := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 1.0
	mesh.height = 2.0
	mesh.radial_segments = 10
	mesh.rings = 5
	mesh.material = _rock_material
	rock.mesh = mesh
	rock.position = position
	rock.scale = size
	_mark_style(rock, "style_rock", "land")
	parent.add_child(rock)


func _instantiate_authored_asset(path: String, label: String, role: String) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	if not _asset_cache.has(path):
		_asset_cache[path] = load(path) as PackedScene
	var packed: PackedScene = _asset_cache[path]
	if packed == null:
		return null
	var instance := packed.instantiate() as Node3D
	if instance == null:
		return null
	instance.name = label
	instance.add_to_group("blender_authored_art")
	var nodes: Array[Node] = [instance]
	var cursor := 0
	while cursor < nodes.size():
		var current := nodes[cursor]
		for child in current.get_children():
			nodes.append(child)
		if current is GeometryInstance3D:
			current.set_meta("style_role", role)
			current.add_to_group("style_" + role)
		cursor += 1
	return instance


func get_prop_batch_stats() -> Dictionary:
	return _prop_batcher.get_stats() if _prop_batcher != null else {}


func _relative_to_world(parent: Node3D, local_transform: Transform3D) -> Transform3D:
	return global_transform.affine_inverse() * parent.global_transform * local_transform


func _buoy_proxy_mesh() -> CylinderMesh:
	if _buoy_proxy == null:
		_buoy_proxy = CylinderMesh.new()
		_buoy_proxy.top_radius = 0.40
		_buoy_proxy.bottom_radius = 0.52
		_buoy_proxy.height = 1.80
		_buoy_proxy.radial_segments = 6
	return _buoy_proxy


func _rock_proxy_mesh() -> SphereMesh:
	if _rock_proxy == null:
		_rock_proxy = SphereMesh.new()
		_rock_proxy.radius = 1.0
		_rock_proxy.height = 2.0
		_rock_proxy.radial_segments = 6
		_rock_proxy.rings = 3
	return _rock_proxy


func _reef_proxy_mesh() -> BoxMesh:
	if _reef_proxy == null:
		_reef_proxy = BoxMesh.new()
		_reef_proxy.size = Vector3.ONE
	return _reef_proxy


func _build_wind_visualization() -> void:
	_wind_visualizer = WindVisualizer.new()
	_wind_visualizer.name = "SpatialWindStreaks"
	_wind_visualizer.configure(_wind_field)
	add_child(_wind_visualizer)


func _on_settings_changed(_snapshot: Dictionary) -> void:
	var settings := get_node_or_null("/root/GameSettings")
	if _prop_batcher != null:
		_prop_batcher.apply_quality(int(settings.graphics_quality) if settings != null else 1)
	if _water_material_instance != null:
		OceanSurfaceMaterialScript.apply_reduced_motion(
			_water_material_instance,
			bool(settings.reduced_motion) if settings != null else false
		)
	if _wind_visualizer == null:
		return
	var count := 62
	if settings != null:
		var budget: Dictionary = settings.get_graphics_budget()
		count = int(budget.get("wind_streaks", count))
		if bool(settings.reduced_motion):
			count = mini(count, 28)
	_wind_visualizer.set_streak_budget(count)


func _material(color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material


func _water_material() -> ShaderMaterial:
	var settings := get_node_or_null("/root/GameSettings")
	_water_material_instance = OceanSurfaceMaterialScript.create(
		bool(settings.reduced_motion) if settings != null else false
	)
	return _water_material_instance


func _mark_style(node: Node, group: StringName, role: String) -> void:
	node.add_to_group(group)
	node.set_meta("style_role", role)
