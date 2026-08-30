class_name CourseDirector
extends Node3D

## Deterministic ordered-course timing plus a small, presentation-only marker
## for the gate the rider should cross next.

const GATE_HALF_WIDTH := 7.0
const GATE_HALF_DEPTH := 3.5
const GATE_HALF_HEIGHT := 6.5

var gate_count := 0
var next_gate_index := 0
var lap_number := 1
var lap_active := false
var elapsed_seconds := 0.0
var best_seconds := 0.0
var activity_enabled := true

var _player: Node3D
var _world: Node3D
var _gates: Array[Node3D] = []
var _was_inside_next_gate := false
var _active_beacon: Node3D
var _beacon_material: StandardMaterial3D
var _beacon_beam: MeshInstance3D
var _beacon_chevrons: Node3D
var _beacon_light: OmniLight3D
var _pulse_time := 0.0
var _reduced_motion := false
var _graphics_quality := 1


func configure(player_node: Node3D, world_node: Node3D) -> void:
	_player = player_node
	_world = world_node
	_discover_gates()
	next_gate_index = 0
	lap_active = false
	elapsed_seconds = 0.0
	_was_inside_next_gate = _player_inside_gate(_next_gate())
	_ensure_guidance()
	_sync_active_guidance()
	_connect_runtime_signals()
	_emit_course_update()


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


func _discover_gates() -> void:
	_gates.clear()
	if _world == null or not is_instance_valid(_world):
		gate_count = 0
		return
	_collect_course_gates(_world)
	_gates.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		var a_order := int(a.get_meta("course_order", 0))
		var b_order := int(b.get_meta("course_order", 0))
		if a_order == b_order:
			return String(a.get_path()) < String(b.get_path())
		return a_order < b_order
	)
	gate_count = _gates.size()


func _collect_course_gates(parent: Node) -> void:
	for child in parent.get_children():
		if child is Node3D and child.is_in_group("course_gate"):
			_gates.append(child as Node3D)
		_collect_course_gates(child)


func _detect_expected_gate_entry() -> void:
	var gate := _next_gate()
	var inside := _player_inside_gate(gate)
	if inside and not _was_inside_next_gate:
		_clear_expected_gate()
		# The newly expected gate may overlap the one just cleared. Latching its
		# current occupancy forces a genuine exit/re-entry before another clear.
		_was_inside_next_gate = _player_inside_gate(_next_gate())
	else:
		_was_inside_next_gate = inside


func _player_inside_gate(gate: Node3D) -> bool:
	if gate == null or not is_instance_valid(gate):
		return false
	if _player == null or not is_instance_valid(_player):
		return false
	var local_position := gate.to_local(_player.global_position)
	return (
		absf(local_position.x) <= GATE_HALF_WIDTH
		and absf(local_position.y) <= GATE_HALF_HEIGHT
		and absf(local_position.z) <= GATE_HALF_DEPTH
	)


func _clear_expected_gate() -> void:
	if gate_count <= 0 or next_gate_index < 0 or next_gate_index >= gate_count:
		return
	var cleared_index := next_gate_index
	if cleared_index == 0 and not lap_active:
		lap_active = true
		elapsed_seconds = 0.0
	_emit_event("gate_cleared", [cleared_index + 1, gate_count, elapsed_seconds])

	if cleared_index == gate_count - 1:
		_complete_lap()
	else:
		next_gate_index += 1
		_sync_active_guidance()


func _complete_lap() -> void:
	var completed_lap := lap_number
	var lap_seconds := elapsed_seconds
	var is_personal_best := best_seconds <= 0.0 or lap_seconds < best_seconds
	if is_personal_best:
		best_seconds = lap_seconds
	_emit_event("lap_completed", [completed_lap, lap_seconds, best_seconds, is_personal_best])
	lap_number += 1
	next_gate_index = 0
	lap_active = false
	elapsed_seconds = 0.0
	_sync_active_guidance()


func _on_run_reset() -> void:
	if not activity_enabled:
		return
	next_gate_index = 0
	lap_active = false
	elapsed_seconds = 0.0
	_was_inside_next_gate = _player_inside_gate(_next_gate())
	_sync_active_guidance()
	_emit_course_update()


func _next_gate() -> Node3D:
	if next_gate_index < 0 or next_gate_index >= _gates.size():
		return null
	var gate := _gates[next_gate_index]
	return gate if is_instance_valid(gate) else null


func _course_snapshot() -> Dictionary:
	var gate := _next_gate()
	var distance_to_next := 0.0
	if gate != null and _player != null and is_instance_valid(_player):
		distance_to_next = _player.global_position.distance_to(gate.global_position)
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


## Exposes the authored native gate order to the host-owned Gale Run authority.
## The returned route is detached and contains no mutable Node references.
func get_checkpoint_route() -> Array[Dictionary]:
	var route: Array[Dictionary] = []
	for index in _gates.size():
		var gate := _gates[index]
		if gate == null or not is_instance_valid(gate):
			continue
		route.append({
			"id": str(gate.name).to_snake_case(),
			"label": str(gate.name).replace("_", " ").capitalize(),
			"position": gate.global_position,
			"radius": GATE_HALF_WIDTH,
			"order": index,
		})
	return route


func set_activity_enabled(enabled: bool) -> void:
	if activity_enabled == enabled:
		return
	activity_enabled = enabled
	if not enabled:
		next_gate_index = 0
		lap_active = false
		elapsed_seconds = 0.0
		_was_inside_next_gate = false
	elif _player != null and is_instance_valid(_player):
		_was_inside_next_gate = _player_inside_gate(_next_gate())
	_sync_active_guidance()
	_emit_course_update()


func _objective_text() -> String:
	if gate_count <= 0:
		return "Course unavailable"
	if not lap_active:
		return "Cross Gate 1 to start Lap %d" % lap_number
	return "Cross Gate %d of %d" % [next_gate_index + 1, gate_count]


func _emit_course_update() -> void:
	_emit_event("course_updated", [_course_snapshot()])


func _emit_event(signal_name: StringName, arguments: Array = []) -> void:
	if not is_inside_tree():
		return
	var events := get_node_or_null("/root/GameEvents")
	if events != null and events.has_signal(signal_name):
		events.callv("emit_signal", [signal_name] + arguments)


func _connect_runtime_signals() -> void:
	if not is_inside_tree():
		return
	var events := get_node_or_null("/root/GameEvents")
	var reset_callback := Callable(self, "_on_run_reset")
	if events != null and events.has_signal("run_reset") and not events.is_connected("run_reset", reset_callback):
		events.connect("run_reset", reset_callback)
	var settings := get_node_or_null("/root/GameSettings")
	var settings_callback := Callable(self, "_on_settings_changed")
	if settings != null and settings.has_signal("settings_changed"):
		if not settings.is_connected("settings_changed", settings_callback):
			settings.connect("settings_changed", settings_callback)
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

	_beacon_beam = MeshInstance3D.new()
	_beacon_beam.name = "ActiveGateBeam"
	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 0.20
	beam_mesh.bottom_radius = 0.34
	beam_mesh.height = 14.0
	beam_mesh.radial_segments = 12
	beam_mesh.material = _beacon_material
	_beacon_beam.mesh = beam_mesh
	_beacon_beam.position.y = 7.0
	_beacon_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon_beam.set_meta("presentation_effect", "course_guidance")
	_active_beacon.add_child(_beacon_beam)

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
	if _beacon_beam != null:
		_beacon_beam.visible = true
	if _beacon_chevrons != null:
		_beacon_chevrons.visible = _graphics_quality >= 1
	if _beacon_light != null:
		_beacon_light.visible = _graphics_quality >= 1
	if _reduced_motion:
		_active_beacon.scale = Vector3.ONE


func _sync_active_guidance() -> void:
	if _active_beacon == null:
		return
	var gate := _next_gate()
	_active_beacon.visible = activity_enabled and gate != null
	_active_beacon.set_meta("active_gate_index", next_gate_index if gate != null else -1)
	_active_beacon.set_meta("active_gate_number", next_gate_index + 1 if gate != null else 0)
	if gate == null:
		return
	if is_inside_tree() and gate.is_inside_tree():
		_active_beacon.global_transform = gate.global_transform
	else:
		_active_beacon.transform = gate.global_transform
	if _reduced_motion:
		_active_beacon.scale = Vector3.ONE
