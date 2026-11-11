class_name GrindRail
extends Node3D

## One deterministic, independently grindable rail segment. Callers provide
## parent-local endpoints; this module owns the metadata contract, bounded art,
## semantic style hooks, and quality-aware direction markers.

const CourseFeatureMaterialScript := preload("res://world/course_feature_material.gd")

const DEFAULT_SNAP_RADIUS := 1.25
const DEFAULT_RIDE_HEIGHT := 0.56
const DEFAULT_TUBE_RADIUS := 0.14

var _configured := false
var _reduced_motion := false
var _pulse_time := 0.0
var _marker_roots: Array[Node3D] = []
var _secondary_markers: Array[Node3D] = []


func configure(
	label: String,
	parent_start: Vector3,
	parent_end: Vector3,
	line_name: String,
	difficulty: String,
	score_multiplier: float,
	accent_color: Color,
	snap_radius: float = DEFAULT_SNAP_RADIUS,
	ride_height: float = DEFAULT_RIDE_HEIGHT,
	tube_radius: float = DEFAULT_TUBE_RADIUS
) -> GrindRail:
	if _configured:
		push_warning("GrindRail.configure() may only be called once per segment")
		return self
	_configured = true

	var local_end := parent_end - parent_start
	if local_end.length() < 0.01:
		push_error("Grind rail '%s' requires distinct endpoints" % label)
		return self

	name = label.to_pascal_case()
	position = parent_start
	add_to_group("grind_rail")
	add_to_group("course_guidance")
	set_meta("rail_label", label)
	set_meta("rail_start", Vector3.ZERO)
	set_meta("rail_end", local_end)
	set_meta("snap_radius", float(snap_radius))
	set_meta("ride_height", float(ride_height))
	set_meta("score_multiplier", float(score_multiplier))
	set_meta("difficulty", difficulty)
	set_meta("line_name", line_name)

	_build_geometry(Vector3.ZERO, local_end, maxf(tube_radius, 0.06), accent_color)
	return self


func _ready() -> void:
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null:
		var callback := Callable(self, "_on_settings_changed")
		if not settings.settings_changed.is_connected(callback):
			settings.settings_changed.connect(callback)
		apply_visual_settings(settings.snapshot())


func _process(delta: float) -> void:
	if _reduced_motion:
		return
	# 25 s holds 17 whole pulses, so the wrap lands where the cycle began.
	_pulse_time = fmod(_pulse_time + maxf(delta, 0.0), 25.0)
	var pulse_scale := 1.0 + sin(_pulse_time * TAU * 0.68) * 0.045
	for marker in _marker_roots:
		if is_instance_valid(marker) and marker.visible:
			marker.scale = Vector3.ONE * pulse_scale


func apply_visual_settings(snapshot: Dictionary) -> void:
	var performance_mode := int(snapshot.get("graphics_quality", 1)) == 0
	for marker in _secondary_markers:
		if is_instance_valid(marker):
			marker.visible = not performance_mode
	_reduced_motion = bool(snapshot.get("reduced_motion", false))
	if _reduced_motion:
		for marker in _marker_roots:
			if is_instance_valid(marker):
				marker.scale = Vector3.ONE
	set_process(not _reduced_motion)


func _on_settings_changed(snapshot: Dictionary) -> void:
	apply_visual_settings(snapshot)


func _build_geometry(start: Vector3, end: Vector3, radius: float, accent_color: Color) -> void:
	var direction := end - start
	var length := direction.length()
	var ink_material := _surface_material(CourseFeatureMaterialScript.INK, 0.5, 0.0)
	var float_material := _surface_material(CourseFeatureMaterialScript.TRIM, 0.46, 0.0)
	var lens_material := _surface_material(CourseFeatureMaterialScript.TRIM, 0.24, 0.0, true)
	var chevron_material := _surface_material(accent_color, 0.3, 0.0, true)
	chevron_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	var tube := MeshInstance3D.new()
	tube.name = "RideSurface"
	var tube_mesh := CylinderMesh.new()
	tube_mesh.top_radius = radius
	tube_mesh.bottom_radius = radius
	tube_mesh.height = length
	tube_mesh.radial_segments = 16
	tube_mesh.rings = 1
	tube.mesh = tube_mesh
	tube.material_override = CourseFeatureMaterialScript.rail(accent_color, length)
	tube.transform = Transform3D(Basis(Quaternion(Vector3.UP, direction.normalized())), (start + end) * 0.5)
	_mark_landmark(tube)
	add_child(tube)

	# A narrow emissive stripe makes the intended path legible in every profile.
	var stripe := MeshInstance3D.new()
	stripe.name = "AlignmentLens"
	var stripe_mesh := BoxMesh.new()
	stripe_mesh.size = Vector3(maxf(radius * 0.2, 0.025), maxf(radius * 0.1, 0.015), maxf(length - 0.7, 0.5))
	stripe_mesh.material = lens_material
	stripe.mesh = stripe_mesh
	stripe.transform = Transform3D(
		Basis.looking_at(direction.normalized(), Vector3.UP),
		(start + end) * 0.5 + Vector3.UP * radius * 0.99
	)
	_mark_landmark(stripe)
	add_child(stripe)

	_add_end_cap("EntryCap", start, radius * 1.12, ink_material)
	_add_end_cap("ExitCap", end, radius * 1.12, ink_material)
	_add_support(start.lerp(end, 0.24), direction, radius, ink_material, float_material)
	_add_support(start.lerp(end, 0.76), direction, radius, ink_material, float_material)
	_add_direction_marker("Primary", start.lerp(end, 0.34), direction, radius, chevron_material, false)
	_add_direction_marker("Secondary", start.lerp(end, 0.70), direction, radius, chevron_material, true)


func _add_end_cap(label: String, local_position: Vector3, radius: float, material: Material) -> void:
	var cap := MeshInstance3D.new()
	cap.name = label
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	mesh.material = material
	cap.mesh = mesh
	cap.position = local_position
	_mark_landmark(cap)
	add_child(cap)


## Each support is a slim navy post standing on a pontoon float that rides the
## waterline, so rails read as moored race kit rather than piers.
func _add_support(
	rail_point: Vector3,
	direction: Vector3,
	rail_radius: float,
	post_material: Material,
	float_material: Material
) -> void:
	var water_local_y := GameConfig.WATER_LEVEL - position.y
	var float_radius := rail_radius * 1.7
	var float_top := water_local_y + float_radius * 0.55
	var post_height := maxf(rail_point.y - float_top - rail_radius * 0.6, 0.18)

	var post := MeshInstance3D.new()
	post.name = "SupportPost"
	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = rail_radius * 0.42
	post_mesh.bottom_radius = rail_radius * 0.52
	post_mesh.height = post_height
	post_mesh.radial_segments = 10
	post_mesh.rings = 1
	post_mesh.material = post_material
	post.mesh = post_mesh
	post.position = Vector3(rail_point.x, float_top + post_height * 0.5, rail_point.z)
	_mark_landmark(post)
	add_child(post)

	var pontoon := MeshInstance3D.new()
	pontoon.name = "SupportPontoon"
	var pontoon_mesh := CapsuleMesh.new()
	pontoon_mesh.radius = float_radius
	pontoon_mesh.height = rail_radius * 9.0
	pontoon_mesh.radial_segments = 14
	pontoon_mesh.rings = 4
	pontoon_mesh.material = float_material
	pontoon.mesh = pontoon_mesh
	var flat_direction := Vector3(direction.x, 0.0, direction.z).normalized()
	pontoon.transform = Transform3D(
		Basis(Quaternion(Vector3.UP, flat_direction)),
		Vector3(rail_point.x, water_local_y + float_radius * 0.15, rail_point.z)
	)
	_mark_landmark(pontoon)
	add_child(pontoon)


func _add_direction_marker(
	label: String,
	local_position: Vector3,
	direction: Vector3,
	rail_radius: float,
	material: Material,
	is_secondary: bool
) -> void:
	var marker_root := Node3D.new()
	marker_root.name = "%sDirectionMarker" % label
	marker_root.position = local_position + Vector3.UP * rail_radius * 4.2
	marker_root.basis = Basis.looking_at(direction.normalized(), Vector3.UP, true)
	marker_root.add_to_group("grind_direction_marker")
	if is_secondary:
		marker_root.add_to_group("grind_direction_secondary")
	add_child(marker_root)
	_marker_roots.append(marker_root)
	if is_secondary:
		_secondary_markers.append(marker_root)

	var arrow := MeshInstance3D.new()
	arrow.name = "%sDirectionLens" % label
	arrow.mesh = _chevron_mesh(rail_radius / DEFAULT_TUBE_RADIUS * 0.62, material)
	# Lean the chevron back toward approaching riders so it reads from the chase camera.
	arrow.basis = Basis(Vector3.RIGHT, deg_to_rad(-48.0))
	_mark_landmark(arrow)
	marker_root.add_child(arrow)


## A flat extruded chevron pointing along +Z.
static func _chevron_mesh(scale: float, material: Material) -> ArrayMesh:
	var outline := PackedVector2Array([
		Vector2(0.0, 0.30), Vector2(0.40, -0.10), Vector2(0.40, -0.28),
		Vector2(0.0, 0.12), Vector2(-0.40, -0.28), Vector2(-0.40, -0.10),
	])
	for index in outline.size():
		outline[index] *= scale
	var half_thickness := 0.035 * scale
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	var triangles := Geometry2D.triangulate_polygon(outline)
	for face_y in [half_thickness, -half_thickness]:
		for index in triangles.size():
			var order := index if face_y > 0.0 else triangles.size() - 1 - index
			var point := outline[triangles[order]]
			tool.add_vertex(Vector3(point.x, face_y, point.y))
	for index in outline.size():
		var a := outline[index]
		var b := outline[(index + 1) % outline.size()]
		var top_a := Vector3(a.x, half_thickness, a.y)
		var top_b := Vector3(b.x, half_thickness, b.y)
		var bottom_a := Vector3(a.x, -half_thickness, a.y)
		var bottom_b := Vector3(b.x, -half_thickness, b.y)
		for vertex in [top_a, bottom_a, bottom_b, top_a, bottom_b, top_b]:
			tool.add_vertex(vertex)
	tool.generate_normals()
	tool.set_material(material)
	return tool.commit()


func _surface_material(
	color: Color,
	roughness: float,
	metallic: float,
	emissive := false
) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	if emissive:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 0.4
	return material


func _mark_landmark(geometry: GeometryInstance3D) -> void:
	geometry.add_to_group("style_landmark")
	geometry.set_meta("style_role", "landmark")
	# The difficulty colour coding is gameplay information, so StyleDirector
	# keeps these finishes and only layers style outlines on top.
	geometry.set_meta("authored_palette", "fixed")
