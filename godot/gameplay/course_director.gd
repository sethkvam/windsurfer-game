class_name CourseDirector
extends Node3D

## Deterministic ordered-course timing plus a small, presentation-only marker
## for the gate the rider should cross next. Gates, order and trigger size come
## from the configured CourseDefinition.

## Emitted when personal bests and ghosts switch to a different record id.
signal record_changed(record_id: String)
## Emitted when laps switch to a different course so WorldBuilder updates gates.
signal course_changed(course: CourseDefinition)

const PersonalRecordsScript := preload("res://core/personal_records.gd")

## Active gate course currently being timed.
var course: CourseDefinition
## Record key for this course's personal best and saved ghost: the course's
## own id, or an override set via `set_record_id`, such as a Daily Circuit date.
var course_id: String:
	get:
		if not _record_id.is_empty():
			return _record_id
		return course.id if course != null else ""
## Number of ordered gates on the active course.
var gate_count := 0
## Zero-based index of the gate the rider must cross next.
var next_gate_index := 0
## Current one-based lap counter for the active session.
var lap_number := 1
## True once Gate 1 has been crossed and the lap clock is running.
var lap_active := false
## Elapsed seconds on the active lap.
var elapsed_seconds := 0.0
## Best recorded lap time in seconds for `course_id`, or 0 when unset.
var best_seconds := 0.0
## Whether course gate detection and guidance are active for the current activity.
var activity_enabled := true

var _player: Node3D
var _record_id := ""
var _gates: Array[Transform3D] = []
var _was_inside_next_gate := false
var _active_beacon: Node3D
var _beacon_material: StandardMaterial3D
var _beacon_chevrons: Node3D
var _beacon_light: OmniLight3D
var _pulse_time := 0.0
var _reduced_motion := false
var _graphics_quality := 1


## Binds the tracked rider and initializes gate transforms for `course_definition`.
func configure(player_node: Node3D, course_definition: CourseDefinition) -> void:
	_player = player_node
	course = course_definition
	_gates.clear()
	if course != null:
		for index in course.gate_count():
			_gates.append(course.gate_transform(index))
	gate_count = _gates.size()
	lap_number = 1
	_reset_lap_state()
	_was_inside_next_gate = _player_inside_next_gate()
	_ensure_guidance()
	_sync_active_guidance()
	_connect_runtime_signals()
	_emit_course_update()


## Times laps on another course from its first gate, under that course's own
## record unless a record id is set.
func set_course(course_definition: CourseDefinition) -> void:
	if course_definition == course:
		return
	configure(_player, course_definition)
	course_changed.emit(course)
	record_changed.emit(course_id)


func _ready() -> void:
	_ensure_guidance()
	_connect_runtime_signals()
	_sync_active_guidance()
	_emit_course_update()


func _physics_process(delta: float) -> void:
	if not activity_enabled:
		return
	if lap_active:
		elapsed_seconds += maxf(delta, 0.0)
	_detect_expected_gate_entry()
	_sync_active_guidance()
	_emit_course_update()


func _process(delta: float) -> void:
	if not activity_enabled:
		return
	if _active_beacon == null or not _active_beacon.visible:
		return
	_pulse_time += maxf(delta, 0.0)
	var pulse := 0.0 if _reduced_motion else sin(_pulse_time * TAU * 0.72)
	var scale_amount := 1.0 + pulse * 0.055
	_active_beacon.scale = Vector3.ONE * scale_amount
	if _beacon_material != null:
		var quality_energy: float = [0.76, 0.94, 1.08][_graphics_quality]
		_beacon_material.emission_energy_multiplier = quality_energy + pulse * 0.16


func _detect_expected_gate_entry() -> void:
	var inside := _player_inside_next_gate()
	if inside and not _was_inside_next_gate:
		_clear_expected_gate()
		# The newly expected gate may overlap the one just cleared. Latching its
		# current occupancy forces a genuine exit/re-entry before another clear.
		_was_inside_next_gate = _player_inside_next_gate()
	else:
		_was_inside_next_gate = inside


func _player_inside_next_gate() -> bool:
	if not _has_next_gate():
		return false
	if _player == null or not is_instance_valid(_player):
		return false
	var local_position := _gates[next_gate_index].affine_inverse() * _player.global_position
	var half_extents := course.gate_half_extents
	return (
		absf(local_position.x) <= half_extents.x
		and absf(local_position.y) <= half_extents.y
		and absf(local_position.z) <= half_extents.z
	)


func _clear_expected_gate() -> void:
	if not _has_next_gate():
		return
	var cleared_index := next_gate_index
	if cleared_index == 0 and not lap_active:
		lap_active = true
		elapsed_seconds = 0.0
	var events := _events()
	if events != null:
		events.gate_cleared.emit(cleared_index + 1, gate_count, elapsed_seconds)

	if cleared_index == gate_count - 1:
		_complete_lap()
	else:
		next_gate_index += 1
		_sync_active_guidance()


func _complete_lap() -> void:
	var completed_lap := lap_number
	var lap_seconds := elapsed_seconds
	var is_personal_best := PersonalRecordsScript.is_better(lap_seconds, best_seconds)
	if is_personal_best:
		best_seconds = lap_seconds
	var events := _events()
	if events != null:
		events.lap_completed.emit(completed_lap, lap_seconds, best_seconds, is_personal_best)
	lap_number += 1
	_reset_lap_state()
	_sync_active_guidance()


func _on_run_reset() -> void:
	if not activity_enabled:
		return
	_reset_lap_state()
	_was_inside_next_gate = _player_inside_next_gate()
	_sync_active_guidance()
	_emit_course_update()


func _reset_lap_state() -> void:
	next_gate_index = 0
	lap_active = false
	elapsed_seconds = 0.0


func _has_next_gate() -> bool:
	return next_gate_index >= 0 and next_gate_index < _gates.size()


func _course_snapshot() -> Dictionary:
	var distance_to_next := 0.0
	if _has_next_gate() and _player != null and is_instance_valid(_player):
		distance_to_next = _player.global_position.distance_to(_gates[next_gate_index].origin)
	var progress := 0.0
	if lap_active and gate_count > 0:
		progress = clampf(float(next_gate_index) / float(gate_count), 0.0, 1.0)
	return {
		"gate_count": gate_count,
		"next_gate": next_gate_index + 1 if gate_count > 0 else 0,
		"lap_number": lap_number,
		"lap_active": lap_active,
		"elapsed_seconds": elapsed_seconds,
		"best_seconds": best_seconds,
		"distance_to_next": maxf(distance_to_next, 0.0),
		"objective": _objective_text(),
		"progress": progress,
	}


## Exposes the course's gate order to the host-owned Gale Run authority.
## The returned route is a detached copy of the course data.
func get_checkpoint_route() -> Array[Dictionary]:
	var route: Array[Dictionary] = []
	for index in _gates.size():
		var gate_name := course.gate_name(index)
		route.append({
			"id": gate_name.to_snake_case(),
			"label": gate_name.replace("_", " ").capitalize(),
			"position": _gates[index].origin,
			"radius": course.gate_half_extents.x,
			"order": index,
		})
	return route


## Times the same gates against another record, such as
## `windward-circuit@2026-10-05`. An empty id returns to the course's own. The
## best clears until ProfileDirector supplies the record's best.
func set_record_id(record_id: String) -> void:
	if record_id == _record_id:
		return
	_record_id = record_id
	best_seconds = 0.0
	record_changed.emit(course_id)


## Enables or disables course timing and gate guidance for the active session.
func set_activity_enabled(enabled: bool) -> void:
	if activity_enabled == enabled:
		return
	activity_enabled = enabled
	# The activity is over: the next one numbers its laps from one.
	if not enabled:
		lap_number = 1
		_reset_lap_state()
		_was_inside_next_gate = false
	elif _player != null and is_instance_valid(_player):
		_was_inside_next_gate = _player_inside_next_gate()
	_sync_active_guidance()
	_emit_course_update()


func _objective_text() -> String:
	if gate_count <= 0:
		return "Course unavailable"
	if not lap_active:
		return "Cross Gate 1 to start Lap %d" % lap_number
	return "Cross Gate %d of %d" % [next_gate_index + 1, gate_count]


func _emit_course_update() -> void:
	var events := _events()
	if events != null:
		events.course_updated.emit(_course_snapshot())


func _events() -> Node:
	return get_node_or_null("/root/GameEvents") if is_inside_tree() else null


func _connect_runtime_signals() -> void:
	if not is_inside_tree():
		return
	var events := _events()
	if events != null and not events.run_reset.is_connected(_on_run_reset):
		events.run_reset.connect(_on_run_reset)
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null:
		if not settings.settings_changed.is_connected(_on_settings_changed):
			settings.settings_changed.connect(_on_settings_changed)
		_on_settings_changed(settings.snapshot())


func _on_settings_changed(snapshot: Dictionary) -> void:
	_reduced_motion = bool(snapshot.get("reduced_motion", false))
	_graphics_quality = clampi(int(snapshot.get("graphics_quality", 1)), 0, 2)
	_apply_guidance_budget()


func _ensure_guidance() -> void:
	if _active_beacon != null and is_instance_valid(_active_beacon):
		return
	_active_beacon = Node3D.new()
	_active_beacon.name = "ActiveGateBeacon"
	_active_beacon.add_to_group("course_guidance")
	_active_beacon.set_meta("presentation_only", true)
	add_child(_active_beacon)

	_beacon_material = StandardMaterial3D.new()
	_beacon_material.albedo_color = Color(0.32, 0.95, 1.0, 0.48)
	_beacon_material.emission_enabled = true
	_beacon_material.emission = Color(0.17, 0.78, 1.0)
	_beacon_material.emission_energy_multiplier = 0.94
	_beacon_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beacon_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_beacon_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beacon_material.no_depth_test = true

	var beacon_beam := MeshInstance3D.new()
	beacon_beam.name = "ActiveGateBeam"
	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 0.20
	beam_mesh.bottom_radius = 0.34
	beam_mesh.height = 14.0
	beam_mesh.radial_segments = 12
	beam_mesh.material = _beacon_material
	beacon_beam.mesh = beam_mesh
	beacon_beam.position.y = 7.0
	beacon_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beacon_beam.set_meta("presentation_effect", "course_guidance")
	_active_beacon.add_child(beacon_beam)

	var orb := MeshInstance3D.new()
	orb.name = "ActiveGateOrb"
	var orb_mesh := SphereMesh.new()
	orb_mesh.radius = 0.72
	orb_mesh.height = 1.44
	orb_mesh.radial_segments = 16
	orb_mesh.rings = 8
	orb_mesh.material = _beacon_material
	orb.mesh = orb_mesh
	orb.position.y = 7.1
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	orb.set_meta("presentation_effect", "course_guidance")
	_active_beacon.add_child(orb)

	_beacon_chevrons = Node3D.new()
	_beacon_chevrons.name = "ActiveGateChevrons"
	_beacon_chevrons.position.y = 9.3
	_active_beacon.add_child(_beacon_chevrons)
	for side in [-1.0, 1.0]:
		var chevron := MeshInstance3D.new()
		chevron.name = "ChevronLeft" if side < 0.0 else "ChevronRight"
		var chevron_mesh := BoxMesh.new()
		chevron_mesh.size = Vector3(0.22, 1.45, 0.22)
		chevron_mesh.material = _beacon_material
		chevron.mesh = chevron_mesh
		chevron.position.x = side * 0.45
		chevron.rotation.z = side * 0.66
		chevron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chevron.set_meta("presentation_effect", "course_guidance")
		_beacon_chevrons.add_child(chevron)

	_beacon_light = OmniLight3D.new()
	_beacon_light.name = "ActiveGateGlow"
	_beacon_light.position.y = 7.0
	_beacon_light.light_color = Color(0.26, 0.88, 1.0)
	_beacon_light.light_energy = 0.42
	_beacon_light.omni_range = 11.0
	_beacon_light.shadow_enabled = false
	_active_beacon.add_child(_beacon_light)
	_apply_guidance_budget()


func _apply_guidance_budget() -> void:
	if _active_beacon == null:
		return
	_active_beacon.set_meta("reduced_motion", _reduced_motion)
	_active_beacon.set_meta("graphics_quality", _graphics_quality)
	if _beacon_chevrons != null:
		_beacon_chevrons.visible = _graphics_quality >= 1
	if _beacon_light != null:
		_beacon_light.visible = _graphics_quality >= 1
	if _reduced_motion:
		_active_beacon.scale = Vector3.ONE


func _sync_active_guidance() -> void:
	if _active_beacon == null:
		return
	var has_gate := _has_next_gate()
	_active_beacon.visible = activity_enabled and has_gate
	_active_beacon.set_meta("active_gate_number", next_gate_index + 1 if has_gate else 0)
	if not has_gate:
		return
	if is_inside_tree():
		_active_beacon.global_transform = _gates[next_gate_index]
	else:
		_active_beacon.transform = _gates[next_gate_index]
	if _reduced_motion:
		_active_beacon.scale = Vector3.ONE
