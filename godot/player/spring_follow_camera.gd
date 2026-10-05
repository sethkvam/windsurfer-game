class_name SpringFollowCamera
extends Node3D

## Presentation-only chase / rider-eye camera. Public diagnostics make accessibility and
## event response observable without coupling gameplay to camera state.

const REST_FOV := 67.0
const MAX_FOV := 79.0
const REDUCED_MOTION_MAX_FOV := 68.5
const MAX_BANK_DEGREES := 5.5
const FIRST_PERSON_FOV := 82.0
## While planing the chase camera eases back and widens slightly so the
## speed-up reads as a release rather than a snap.
const PLANING_PULLBACK := 1.2
const PLANING_FOV_BONUS := 3.5
const PLANING_RESPONSE := 1.4
# A small, fixed comfort offset keeps the boom below the horizon during the
# supported transfer crouch, without adding a side-switch or a moving zoom.
const FIRST_PERSON_EYE_LIFT := 0.30
var first_person := false
var first_person_active := false

var target: Node3D
var follow_distance := 10.5
var follow_height := 4.6
var look_ahead := 5.5
var position_response := 7.0
var look_response := 9.0

## Readable presentation diagnostics for focused tests and tuning.
var target_fov := REST_FOV
var current_impulse_magnitude := 0.0
var velocity_look_blend := 0.0
var lateral_framing := 0.0
var bank_degrees := 0.0
var planing_blend := 0.0

var _look_point := Vector3.ZERO
var _camera: Camera3D
var _settings: Node
var _events: Node
var _reduced_motion := false
var _camera_shake_enabled := true
var _bank_degrees := 0.0
var _impulse_time := 0.0
var _planing := false

func configure(target_node: Node3D) -> void:
	target = target_node

func _ready() -> void:
	top_level = true
	_camera = get_node_or_null("ChaseCamera") as Camera3D
	if _camera == null:
		_camera = Camera3D.new()
		_camera.name = "ChaseCamera"
		add_child(_camera)
	_camera.fov = REST_FOV
	_camera.near = 0.06
	_camera.current = true
	_connect_runtime_services()
	if is_instance_valid(target):
		_snap_to_target()

func _exit_tree() -> void:
	if is_instance_valid(_settings) and _settings.is_connected("settings_changed", _on_settings_changed):
		_settings.disconnect("settings_changed", _on_settings_changed)
	if is_instance_valid(_events):
		_disconnect_event_signals()

func _process(delta: float) -> void:
	if not is_instance_valid(target):
		target = null
		return
	_connect_runtime_services()
	var use_first_person: bool = first_person and not (target is WindSurfer and target.is_wiped_out)
	if use_first_person != first_person_active:
		first_person_active = use_first_person
		_snap_to_target()
	if first_person_active:
		_process_first_person(delta)
		return
	var forward := -target.global_transform.basis.z.normalized()
	var right := target.global_transform.basis.x.normalized()
	var horizontal_velocity := _horizontal_velocity()
	var speed := horizontal_velocity.length()
	var speed_ratio := clampf(speed / GameConfig.MAX_SAFE_SPEED_MPS, 0.0, 1.0)
	var velocity_direction := horizontal_velocity.normalized() if speed > 1.2 else forward
	# Cap the blend below one half: a slow drift or skid can never flip the view.
	velocity_look_blend = clampf(speed / 12.0, 0.0, 0.48)
	var travel_forward := forward.lerp(velocity_direction, velocity_look_blend).normalized()
	var lateral_speed := horizontal_velocity.dot(right)
	var lateral_ratio := clampf(lateral_speed / 11.0, -1.0, 1.0)
	lateral_framing = lateral_ratio * (0.45 if _reduced_motion else 1.0)
	var desired_bank := -lateral_framing * MAX_BANK_DEGREES
	_bank_degrees = lerpf(_bank_degrees, desired_bank, _response_weight(8.0, delta))
	bank_degrees = _bank_degrees

	planing_blend = lerpf(planing_blend, 1.0 if _planing else 0.0, _response_weight(PLANING_RESPONSE, delta))
	var speed_pullback := clampf(speed * 0.055, 0.0, 1.8)
	var planing_pullback := planing_blend * PLANING_PULLBACK * (0.4 if _reduced_motion else 1.0)
	var desired_position := target.global_position - travel_forward * (follow_distance + speed_pullback + planing_pullback) + Vector3.UP * follow_height
	var desired_look := target.global_position + travel_forward * (look_ahead + speed * 0.12) + right * lateral_framing * 1.15 + Vector3.UP * 0.8
	var shake_offset := _update_impulse(delta)
	desired_position += shake_offset
	desired_look += shake_offset * 0.32

	global_position = global_position.lerp(desired_position, _response_weight(position_response, delta))
	_keep_above_water()
	_look_point = _look_point.lerp(desired_look, _response_weight(look_response, delta))
	look_at(_look_point, Vector3.UP)
	rotate_object_local(Vector3.FORWARD, deg_to_rad(_bank_degrees))

	var max_fov := REDUCED_MOTION_MAX_FOV if _reduced_motion else MAX_FOV
	target_fov = minf(lerpf(REST_FOV, max_fov, speed_ratio * speed_ratio) + planing_blend * PLANING_FOV_BONUS, max_fov)
	_camera.fov = lerpf(_camera.fov, target_fov, _response_weight(6.0, delta))

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_camera") and not event.is_echo():
		if is_instance_valid(_settings):
			_settings.set_camera_view(0 if first_person else 1)
		get_viewport().set_input_as_handled()

func _eye_position() -> Vector3:
	if target is WindSurfer and is_instance_valid(target.presentation):
		return target.presentation.eye_position()
	return target.global_position + Vector3.UP * 1.85

func _process_first_person(delta: float) -> void:
	var forward := -target.global_basis.z.normalized()
	var desired := _eye_position() + forward * 0.10 + Vector3.UP * FIRST_PERSON_EYE_LIFT
	# Horizontal attachment is exact so turning never drags the eye through the
	# sail. Vertical damping softens chop while retaining the actual wave scale.
	global_position.x = desired.x
	global_position.z = desired.z
	global_position.y = lerpf(global_position.y, desired.y, _response_weight(7.0 if _reduced_motion else 16.0, delta))
	if target is WindSurfer:
		var sea: Dictionary = target.wind_field.waves.sample_at(global_position, target.simulation_time)
		global_position.y = maxf(global_position.y, float(sea.height) + 0.40)
	var pitch: float = target.contact.pitch * 0.22 if target is WindSurfer and not _reduced_motion else 0.0
	_look_point = global_position + forward * 24.0 + Vector3.UP * (pitch * 24.0 - 1.0)
	look_at(_look_point, Vector3.UP)
	# A stable horizon is deliberate. Board/rider roll remains visible below it.
	bank_degrees = 0.0
	_bank_degrees = 0.0
	velocity_look_blend = 0.0
	lateral_framing = 0.0
	_camera.position = _update_impulse(delta) * 0.25
	target_fov = FIRST_PERSON_FOV
	_camera.fov = lerpf(_camera.fov, target_fov, _response_weight(8.0, delta))

func _horizontal_velocity() -> Vector3:
	if target is CharacterBody3D:
		var body := target as CharacterBody3D
		return Vector3(body.velocity.x, 0.0, body.velocity.z)
	return Vector3.ZERO

func _keep_above_water() -> void:
	if target is WindSurfer and is_instance_valid(target.wind_field):
		var sea: Dictionary = target.wind_field.waves.sample_at(global_position, target.simulation_time)
		global_position.y = maxf(global_position.y, float(sea.height) + 0.8)

func _response_weight(response: float, delta: float) -> float:
	return 1.0 - exp(-response * maxf(delta, 0.0))

func _update_impulse(delta: float) -> Vector3:
	if not _motion_feedback_enabled():
		current_impulse_magnitude = 0.0
		return Vector3.ZERO
	current_impulse_magnitude *= exp(-9.5 * maxf(delta, 0.0))
	_impulse_time += delta
	var oscillation := Vector3(
		sin(_impulse_time * 36.0),
		sin(_impulse_time * 25.0 + 1.1) * 0.55,
		cos(_impulse_time * 31.0) * 0.45
	)
	return oscillation * current_impulse_magnitude * 0.24

func _motion_feedback_enabled() -> bool:
	return _camera_shake_enabled and not _reduced_motion

func _trigger_impulse(magnitude: float) -> void:
	if not _motion_feedback_enabled():
		current_impulse_magnitude = 0.0
		return
	current_impulse_magnitude = minf(1.0, current_impulse_magnitude + clampf(magnitude, 0.0, 1.0))
	_impulse_time = 0.0

func _connect_runtime_services() -> void:
	var root := get_tree().root
	var settings := root.get_node_or_null("GameSettings")
	if settings != _settings:
		if is_instance_valid(_settings) and _settings.is_connected("settings_changed", _on_settings_changed):
			_settings.disconnect("settings_changed", _on_settings_changed)
		_settings = settings
		if is_instance_valid(_settings):
			_settings.connect("settings_changed", _on_settings_changed)
			_on_settings_changed(_settings.call("snapshot") as Dictionary)
	var events := root.get_node_or_null("GameEvents")
	if events != _events:
		if is_instance_valid(_events):
			_disconnect_event_signals()
		_events = events
		if is_instance_valid(_events):
			_connect_event_signals()

func _connect_event_signals() -> void:
	_connect_event("planing_changed", _on_planing_changed)
	_connect_event("wipeout_started", _on_wipeout_started)
	_connect_event("water_impact", _on_water_impact)
	_connect_event("trick_landed", _on_trick_landed)
	_connect_event("trick_bailed", _on_trick_bailed)
	_connect_event("grind_started", _on_grind_started)
	_connect_event("grind_ended", _on_grind_ended)
	_connect_event("signature_trick_started", _on_signature_trick_started)
	_connect_event("gate_cleared", _on_gate_cleared)
	_connect_event("lap_completed", _on_lap_completed)
	_connect_event("run_reset", _on_run_reset)

func _disconnect_event_signals() -> void:
	_disconnect_event("planing_changed", _on_planing_changed)
	_disconnect_event("wipeout_started", _on_wipeout_started)
	_disconnect_event("water_impact", _on_water_impact)
	_disconnect_event("trick_landed", _on_trick_landed)
	_disconnect_event("trick_bailed", _on_trick_bailed)
	_disconnect_event("grind_started", _on_grind_started)
	_disconnect_event("grind_ended", _on_grind_ended)
	_disconnect_event("signature_trick_started", _on_signature_trick_started)
	_disconnect_event("gate_cleared", _on_gate_cleared)
	_disconnect_event("lap_completed", _on_lap_completed)
	_disconnect_event("run_reset", _on_run_reset)

func _connect_event(signal_name: StringName, callback: Callable) -> void:
	if _events.has_signal(signal_name) and not _events.is_connected(signal_name, callback):
		_events.connect(signal_name, callback)

func _disconnect_event(signal_name: StringName, callback: Callable) -> void:
	if _events.has_signal(signal_name) and _events.is_connected(signal_name, callback):
		_events.disconnect(signal_name, callback)

func _on_settings_changed(snapshot: Dictionary) -> void:
	first_person = int(snapshot.get("camera_view", 0)) == 1
	_reduced_motion = bool(snapshot.get("reduced_motion", false))
	_camera_shake_enabled = bool(snapshot.get("camera_shake", true))
	if not _motion_feedback_enabled():
		current_impulse_magnitude = 0.0
		_impulse_time = 0.0

func _on_planing_changed(is_planing: bool) -> void:
	_planing = is_planing
	if is_planing:
		_trigger_impulse(0.10)

func _on_wipeout_started(_reason: String, _sail_force_n: float) -> void:
	_trigger_impulse(0.9)

func _on_landing_scored(_label: String, score: int) -> void:
	_trigger_impulse(clampf(0.14 + float(score) / 1600.0, 0.16, 0.42))

func _on_trick_landed(_label: String, score: int, combo_count: int, _total_score: int) -> void:
	_trigger_impulse(clampf(0.16 + float(score) / 4800.0 + float(combo_count - 1) * 0.035, 0.18, 0.48))

func _on_trick_bailed(_reason: String, lost_score: int) -> void:
	_trigger_impulse(clampf(0.38 + float(lost_score) / 4200.0, 0.38, 0.76))

func _on_grind_started(_label: String) -> void:
	_trigger_impulse(0.12)

func _on_grind_ended(_label: String, score: int) -> void:
	if score <= 0:
		return
	_trigger_impulse(clampf(0.10 + float(score) / 4800.0, 0.10, 0.28))

func _on_signature_trick_started(_label: String) -> void:
	_trigger_impulse(0.30)

func _on_gate_cleared(_gate_index: int, _gate_count: int, _split_seconds: float) -> void:
	_trigger_impulse(0.16)

func _on_lap_completed(_lap_number: int, _lap_seconds: float, _best_seconds: float, _is_personal_best: bool) -> void:
	_trigger_impulse(0.34)

func _on_run_reset() -> void:
	_snap_to_target()

func _snap_to_target() -> void:
	if not is_instance_valid(target):
		target = null
		return
	var forward := -target.global_transform.basis.z.normalized()
	first_person_active = first_person and not (target is WindSurfer and target.is_wiped_out)
	if _camera != null:
		_camera.position = Vector3.ZERO
		_camera.set_cull_mask_value(20, not first_person_active)
	if first_person_active:
		global_position = _eye_position() + forward * 0.10 + Vector3.UP * FIRST_PERSON_EYE_LIFT
		current_impulse_magnitude = 0.0
		_impulse_time = 0.0
		_process_first_person(0.0)
		_camera.fov = FIRST_PERSON_FOV
		return
	global_position = target.global_position - forward * follow_distance + Vector3.UP * follow_height
	_keep_above_water()
	_look_point = target.global_position + forward * look_ahead + Vector3.UP * 0.8
	_bank_degrees = 0.0
	bank_degrees = 0.0
	planing_blend = 0.0
	current_impulse_magnitude = 0.0
	_impulse_time = 0.0
	look_at(_look_point, Vector3.UP)
	if _camera != null:
		_camera.fov = REST_FOV
		target_fov = REST_FOV

func _on_water_impact(speed: float) -> void:
	_trigger_impulse(clampf(speed / 20.0, 0.0, 0.42))
