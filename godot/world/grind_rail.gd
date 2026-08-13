class_name GrindRail
extends Node3D

## One deterministic, independently grindable rail segment. Callers provide
## parent-local endpoints; this module owns the metadata contract, bounded art,
## semantic style hooks, and quality-aware direction markers.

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
	_pulse_time = fmod(_pulse_time + maxf(delta, 0.0), 20.0)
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
	var rail_material := _surface_material(accent_color.darkened(0.18), 0.32, 0.42)
	var support_material := _surface_material(Color("213c48"), 0.74, 0.16)
	var accent_material := _surface_material(accent_color.lightened(0.16), 0.24, 0.18, true)

	var tube := MeshInstance3D.new()
	tube.name = "RideSurface"
	var tube_mesh := CylinderMesh.new()
	tube_mesh.top_radius = radius
	tube_mesh.bottom_radius = radius
	tube_mesh.height = length
	tube_mesh.radial_segments = 12
	tube_mesh.rings = 1
	tube_mesh.material = rail_material
	tube.mesh = tube_mesh
	tube.transform = Transform3D(Basis(Quaternion(Vector3.UP, direction.normalized())), (start + end) * 0.5)
	_mark_landmark(tube)
	add_child(tube)

	# A narrow emissive stripe makes the intended path legible in every profile.
	var stripe := MeshInstance3D.new()
	stripe.name = "AlignmentLens"
	var stripe_mesh := BoxMesh.new()
	stripe_mesh.size = Vector3(maxf(radius * 0.52, 0.05), maxf(radius * 0.16, 0.025), maxf(length - 0.48, 0.5))
	stripe_mesh.material = accent_material
	stripe.mesh = stripe_mesh
	stripe.transform = Transform3D(
		Basis.looking_at(direction.normalized(), Vector3.UP),
		(start + end) * 0.5 + Vector3.UP * radius * 0.88
	)
	_mark_landmark(stripe)
	add_child(stripe)

	_add_end_cap("EntryCap", start, radius * 1.10, rail_material)
	_add_end_cap("ExitCap", end, radius * 1.10, rail_material)
	_add_support(start.lerp(end, 0.24), radius, support_material)
	_add_support(start.lerp(end, 0.76), radius, support_material)
	_add_direction_marker("Primary", start.lerp(end, 0.34), direction, radius, accent_material, false)
	_add_direction_marker("Secondary", start.lerp(end, 0.70), direction, radius, accent_material, true)


func _add_end_cap(label: String, local_position: Vector3, radius: float, material: Material) -> void:
	var cap := MeshInstance3D.new()
	cap.name = label
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 10
	mesh.rings = 5
	mesh.material = material
	cap.mesh = mesh
	cap.position = local_position
	_mark_landmark(cap)
	add_child(cap)


func _add_support(rail_point: Vector3, rail_radius: float, material: Material) -> void:
	var water_local_y := GameConfig.WATER_LEVEL - position.y
	var support_height := maxf(rail_point.y - water_local_y - rail_radius * 0.72, 0.22)

	var pylon := MeshInstance3D.new()
	pylon.name = "ContrastPylon"
	var pylon_mesh := CylinderMesh.new()
	pylon_mesh.top_radius = rail_radius * 0.55
	pylon_mesh.bottom_radius = rail_radius * 0.78
	pylon_mesh.height = support_height
	pylon_mesh.radial_segments = 8
	pylon_mesh.rings = 1
	pylon_mesh.material = material
	pylon.mesh = pylon_mesh
	pylon.position = Vector3(rail_point.x, water_local_y + support_height * 0.5, rail_point.z)
	_mark_landmark(pylon, "rail_support")
	add_child(pylon)

	var foot := MeshInstance3D.new()
	foot.name = "ContrastFoot"
	var foot_mesh := CylinderMesh.new()
	foot_mesh.top_radius = rail_radius * 1.75
	foot_mesh.bottom_radius = rail_radius * 2.15
	foot_mesh.height = 0.12
	foot_mesh.radial_segments = 8
	foot_mesh.rings = 1
	foot_mesh.material = material
	foot.mesh = foot_mesh
	foot.position = Vector3(rail_point.x, water_local_y + 0.06, rail_point.z)
	_mark_landmark(foot, "rail_support")
	add_child(foot)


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
	marker_root.position = local_position + Vector3.UP * rail_radius * 3.2
	marker_root.add_to_group("grind_direction_marker")
	if is_secondary:
		marker_root.add_to_group("grind_direction_secondary")
	add_child(marker_root)
	_marker_roots.append(marker_root)
	if is_secondary:
		_secondary_markers.append(marker_root)

	var arrow := MeshInstance3D.new()
	arrow.name = "%sDirectionLens" % label
	var arrow_mesh := CylinderMesh.new()
	arrow_mesh.top_radius = 0.0
	arrow_mesh.bottom_radius = rail_radius * 1.40
	arrow_mesh.height = rail_radius * 3.2
	arrow_mesh.radial_segments = 6
	arrow_mesh.rings = 1
	arrow_mesh.material = material
	arrow.mesh = arrow_mesh
	arrow.basis = Basis(Quaternion(Vector3.UP, direction.normalized()))
	_mark_landmark(arrow)
	marker_root.add_child(arrow)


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
		material.emission_energy_multiplier = 1.35
	return material


func _mark_landmark(geometry: GeometryInstance3D, presentation_effect := "") -> void:
	geometry.add_to_group("style_landmark")
	geometry.set_meta("style_role", "landmark")
	if not presentation_effect.is_empty():
		# Neutral pylons remain dark against every palette while still exposing
		# their semantic role for tooling and diagnostics.
		geometry.set_meta("presentation_effect", presentation_effect)
