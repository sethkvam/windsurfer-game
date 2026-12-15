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
## Indices into GameSettings.CAMERA_NAMES.
const VIEW_CHASE := 0
const VIEW_FIRST_PERSON := 1
const VIEW_QUARTER := 2
## Quarter view sits lower and closer than Chase, off the aft quarter the rider
## stands on, so the rider and the face of the sail fill the frame.
const QUARTER_DISTANCE := 6.4
const QUARTER_HEIGHT := 2.3
const QUARTER_LOOK_AHEAD := 1.4
const QUARTER_LOOK_HEIGHT := 1.5
const QUARTER_ANGLE_DEGREES := 38.0
## Sides per second the Quarter camera crosses astern after a change of sides
## (one side to the other is two).
const QUARTER_SIDE_RATE := 1.5
const VIEW_BLEND_RESPONSE := 4.0
const ORBIT_STICK_RATE_RPS := 1.8
const ORBIT_MOUSE_RAD_PER_PX := 0.006
const ORBIT_RECENTRE_RESPONSE := 5.0
## Selected view, an index into GameSettings.CAMERA_NAMES.
var view := VIEW_CHASE
## Whether the player has selected first-person rider-eye view.
var first_person := false
## Whether first-person view is currently active (temporarily false during recovery).
var first_person_active := false

## Scene node tracked by the camera rig.
var target: Node3D
## Nominal chase distance behind the target in metres.
var follow_distance := 10.5
## Nominal chase height above the target in metres.
var follow_height := 4.6
## Forward look-ahead distance past the target in metres.
var look_ahead := 5.5
## Exponential follow rate for chase camera position.
var position_response := 7.0
## Exponential follow rate for chase camera look point.
var look_response := 9.0

## Target field of view in degrees before smoothing.
var target_fov := REST_FOV
## Active camera impact shake amplitude in the 0 to 1 range.
var current_impulse_magnitude := 0.0
## Blend factor in 0..0.48 aligning chase framing with horizontal travel velocity.
var velocity_look_blend := 0.0
## Normalized lateral framing offset driven by sideways drift speed.
var lateral_framing := 0.0
## Smoothed chase roll bank angle in degrees.
var bank_degrees := 0.0
## Smoothed 0..1 blend representing chase pullback and FOV bonus while planing.
var planing_blend := 0.0
## Angle in radians the player has swung the chase or Quarter camera round the
## rider, positive toward the board's right. It holds until the player
## recentres or changes view.
var orbit_yaw := 0.0
## Smoothed 0..1 blend from Chase framing to Quarter framing.
var quarter_blend := 0.0
## Smoothed -1..1 side of the board the Quarter camera sits on, positive to the
## board's right. It follows the side the rider stands on.
var quarter_side := 1.0

var _rider_side_sign := 1.0
var _orbit_recentring := false
var _look_point := Vector3.ZERO
var _camera: Camera3D
var _settings: Node
var _events: Node
var _reduced_motion := false
var _camera_shake_enabled := true
var _impulse_time := 0.0
var _planing := false

## Assigns the target node that this camera rig follows.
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
		_set_event_connections(false)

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
	bank_degrees = lerpf(bank_degrees, desired_bank, _response_weight(8.0, delta))

	planing_blend = lerpf(planing_blend, 1.0 if _planing else 0.0, _response_weight(PLANING_RESPONSE, delta))
	var speed_pullback := clampf(speed * 0.055, 0.0, 1.8)
	var planing_pullback := planing_blend * PLANING_PULLBACK * (0.4 if _reduced_motion else 1.0)
	quarter_blend = lerpf(quarter_blend, 1.0 if view == VIEW_QUARTER else 0.0, _response_weight(VIEW_BLEND_RESPONSE, delta))
	# The side moves at a steady rate, so the camera passes dead astern, clear
	# of the sail, on its way to the rider's new side.
	quarter_side = move_toward(quarter_side, _rider_side(), QUARTER_SIDE_RATE * maxf(delta, 0.0))
	_update_orbit(delta)
	var swing := _swing_angle()
	var behind := (-travel_forward).rotated(Vector3.UP, swing)
	# Swung round to the side or the front, the camera looks at the rider
	# instead of at the water ahead of them.
	var ahead := maxf(cos(swing), 0.0)
	var desired_position := target.global_position + behind * (_framing(follow_distance, QUARTER_DISTANCE) + speed_pullback + planing_pullback) + Vector3.UP * _framing(follow_height, QUARTER_HEIGHT)
	var desired_look := target.global_position + travel_forward * (_framing(look_ahead, QUARTER_LOOK_AHEAD) + speed * 0.12) * ahead + right * lateral_framing * 1.15 + Vector3.UP * _framing(0.8, QUARTER_LOOK_HEIGHT)
	var shake_offset := _update_impulse(delta)
	desired_position += shake_offset
	desired_look += shake_offset * 0.32

	global_position = global_position.lerp(desired_position, _response_weight(position_response, delta))
	_keep_above_water()
	_look_point = _look_point.lerp(desired_look, _response_weight(look_response, delta))
	look_at(_look_point, Vector3.UP)
	rotate_object_local(Vector3.FORWARD, deg_to_rad(bank_degrees))

	var max_fov := REDUCED_MOTION_MAX_FOV if _reduced_motion else MAX_FOV
	target_fov = minf(lerpf(REST_FOV, max_fov, speed_ratio * speed_ratio) + planing_blend * PLANING_FOV_BONUS, max_fov)
	_camera.fov = lerpf(_camera.fov, target_fov, _response_weight(6.0, delta))

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_camera") and not event.is_echo():
		if is_instance_valid(_settings):
			_settings.set_camera_view(view + 1)
		get_viewport().set_input_as_handled()
	elif first_person:
		return
	elif event is InputEventMouseMotion:
		if Input.is_action_pressed(&"camera_orbit_drag"):
			# Dragging pulls the scene with the pointer, as in photo mode.
			orbit_by(-(event as InputEventMouseMotion).relative.x * ORBIT_MOUSE_RAD_PER_PX)
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"camera_orbit_drag"):
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"camera_recentre") and not event.is_echo():
		# D-pad left is also `ui_left`: with a control focused, the press was
		# menu navigation.
		if event is InputEventJoypadButton and get_viewport().gui_get_focus_owner() != null:
			return
		recentre_orbit()
		get_viewport().set_input_as_handled()

## Swings the chase or Quarter camera round the rider by `radians`, positive
## toward the board's right. The camera stays there until recentred.
func orbit_by(radians: float) -> void:
	if first_person:
		return
	_orbit_recentring = false
	orbit_yaw = wrapf(orbit_yaw + radians, -PI, PI)

## Eases the orbit angle back to the view's own framing.
func recentre_orbit() -> void:
	_orbit_recentring = true

func _update_orbit(delta: float) -> void:
	var stick := Input.get_axis(&"camera_orbit_left", &"camera_orbit_right")
	if not is_zero_approx(stick):
		orbit_by(stick * ORBIT_STICK_RATE_RPS * maxf(delta, 0.0))
	elif _orbit_recentring:
		orbit_yaw = lerpf(orbit_yaw, 0.0, _response_weight(ORBIT_RECENTRE_RESPONSE, delta))
		if absf(orbit_yaw) < 0.002:
			orbit_yaw = 0.0
			_orbit_recentring = false

# Angle from dead astern to the camera, positive toward the board's right:
# the Quarter offset to the rider's side plus the player's orbit.
func _swing_angle() -> float:
	return quarter_blend * deg_to_rad(QUARTER_ANGLE_DEGREES) * sin(quarter_side * PI * 0.5) + orbit_yaw

func _framing(chase_value: float, quarter_value: float) -> float:
	return lerpf(chase_value, quarter_value, quarter_blend)

# The side of the board the rider stands on, positive to the board's right.
# It keeps its last value while the rider has no side, as in the water.
func _rider_side() -> float:
	var side: Variant = target.sim.rider_side if target is WindSurfer else target.get(&"rider_side")
	if (side is float or side is int) and not is_zero_approx(side):
		_rider_side_sign = signf(side)
	return _rider_side_sign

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
	if target is WindSurfer and is_instance_valid(target.wind_field):
		var sea: Dictionary = target.wind_field.waves.sample_at(global_position, target.simulation_time)
		global_position.y = maxf(global_position.y, float(sea.height) + 0.40)
	var pitch: float = target.contact.pitch * 0.22 if target is WindSurfer and not _reduced_motion else 0.0
	_look_point = global_position + forward * 24.0 + Vector3.UP * (pitch * 24.0 - 1.0)
	look_at(_look_point, Vector3.UP)
	# A stable horizon is deliberate. Board/rider roll remains visible below it.
	bank_degrees = 0.0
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
			_set_event_connections(false)
		_events = events
		if is_instance_valid(_events):
			_set_event_connections(true)

func _set_event_connections(connect_signals: bool) -> void:
	for pair in [
		[&"planing_changed", _on_planing_changed],
		[&"wipeout_started", _on_wipeout_started],
		[&"water_impact", _on_water_impact],
		[&"trick_landed", _on_trick_landed],
		[&"trick_bailed", _on_trick_bailed],
		[&"grind_started", _on_grind_started],
		[&"grind_ended", _on_grind_ended],
		[&"signature_trick_started", _on_signature_trick_started],
		[&"gate_cleared", _on_gate_cleared],
		[&"lap_completed", _on_lap_completed],
		[&"run_reset", _on_run_reset],
	]:
		var signal_name: StringName = pair[0]
		var callback: Callable = pair[1]
		if not _events.has_signal(signal_name):
			continue
		if connect_signals and not _events.is_connected(signal_name, callback):
			_events.connect(signal_name, callback)
		elif not connect_signals and _events.is_connected(signal_name, callback):
			_events.disconnect(signal_name, callback)

func _on_settings_changed(snapshot: Dictionary) -> void:
	var chosen_view := int(snapshot.get("camera_view", VIEW_CHASE))
	if chosen_view != view:
		# A new view starts from its own framing. Between Chase and Quarter the
		# orbit eases home; first person and its recovery chase drop it at once.
		view = chosen_view
		_orbit_recentring = true
		if view == VIEW_FIRST_PERSON:
			orbit_yaw = 0.0
	first_person = view == VIEW_FIRST_PERSON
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
	quarter_blend = 1.0 if view == VIEW_QUARTER else 0.0
	quarter_side = _rider_side()
	var swing := _swing_angle()
	global_position = target.global_position + (-forward).rotated(Vector3.UP, swing) * _framing(follow_distance, QUARTER_DISTANCE) + Vector3.UP * _framing(follow_height, QUARTER_HEIGHT)
	_keep_above_water()
	_look_point = target.global_position + forward * _framing(look_ahead, QUARTER_LOOK_AHEAD) * maxf(cos(swing), 0.0) + Vector3.UP * _framing(0.8, QUARTER_LOOK_HEIGHT)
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
