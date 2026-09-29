class_name WindSurfer
extends CharacterBody3D

const RiderPresentationScript := preload("res://player/rider_presentation.gd")
const BoardVFXScript := preload("res://player/board_vfx.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")
const RiderSimScript := preload("res://player/rider_sim.gd")
const BoardContactScript := preload("res://physics/board_contact.gd")
const RigBodyContactScript := preload("res://physics/rig_body_contact.gd")

## Scene-tree adapter for one rider. `RiderSim` owns the rider state machine and
## advances this body from one `RiderIntent` per physics tick; this node
## supplies collisions, grind rails and tuning, and turns each step into
## presentation, VFX, camera, telemetry and GameEvents.

const Maneuver := RiderSimScript.Maneuver
const RecoveryPhase := RiderSimScript.RecoveryPhase
const WATER_RIDE_HEIGHT := RiderSimScript.WATER_RIDE_HEIGHT
const MAX_SHEET_RAD := RiderSimScript.MAX_SHEET_RAD
const MIN_SHEET_RAD := RiderSimScript.MIN_SHEET_RAD
const CATAPULT_DURATION_SECONDS := RiderSimScript.CATAPULT_DURATION_SECONDS
const TREADING_DURATION_SECONDS := RiderSimScript.TREADING_DURATION_SECONDS
const CLIMB_DURATION_SECONDS := RiderSimScript.CLIMB_DURATION_SECONDS

var sim: RiderSimScript = RiderSimScript.new()
## Control for the next physics tick. When `reads_local_input` is false the
## owner (bot, replay, network authority) fills it before each tick; one-shot
## presses are cleared once the tick consumes them.
var intent: RiderIntentScript = RiderIntentScript.new()
var reads_local_input := true
var presentation: RiderPresentationScript
var _presentation_frame := RiderPresentationScript.Frame.new()

var _camera_rig: SpringFollowCamera
var _board_vfx: Node3D
var _last_gust_factor := 0.0
var _owns_wind_field := false

# Rider state lives in `sim`; these keep the node's long-standing surface.
var wind_field: WindField:
	get: return sim.wind_field
	set(value): sim.wind_field = value
var contact: BoardContactScript:
	get: return sim.contact
	set(value): sim.contact = value
var rig_contact: RigBodyContactScript:
	get: return sim.rig_contact
	set(value): sim.rig_contact = value
var trick_controller: TrickController:
	get: return sim.trick_controller
	set(value): sim.trick_controller = value
var simulation_time: float:
	get: return sim.simulation_time
	set(value): sim.simulation_time = value
var sail_sheet_angle: float:
	get: return sim.sail_sheet_angle
	set(value): sim.sail_sheet_angle = value
var sail_rotation_angle: float:
	get: return sim.sail_rotation_angle
	set(value): sim.sail_rotation_angle = value
var boost_charge: float:
	get: return sim.boost_charge
	set(value): sim.boost_charge = value
var heel_angle: float:
	get: return sim.heel_angle
	set(value): sim.heel_angle = value
var is_airborne: bool:
	get: return sim.is_airborne
	set(value): sim.is_airborne = value
var is_wiped_out: bool:
	get: return sim.is_wiped_out
	set(value): sim.is_wiped_out = value
var maneuver: int:
	get: return sim.maneuver
	set(value): sim.maneuver = value
var maneuver_progress: float:
	get: return sim.maneuver_progress
	set(value): sim.maneuver_progress = value
var recovery_phase: int:
	get: return sim.recovery_phase
	set(value): sim.recovery_phase = value
var freestyle_enabled: bool:
	get: return sim.freestyle_enabled
	set(value): sim.freestyle_enabled = value

func configure(source_wind_field: WindField) -> void:
	sim.wind_field = source_wind_field

func _ready() -> void:
	sim.spawn_transform = global_transform
	sim.body = self
	sim.presenter = self
	sim.rail_source = _grind_rails
	sim.event_emitted.connect(_emit_event)
	if sim.wind_field == null:
		var fallback := WindField.new()
		fallback.name = "FallbackWindField"
		add_child(fallback)
		sim.wind_field = fallback
		_owns_wind_field = true
	_build_collision()
	presentation = RiderPresentationScript.new()
	presentation.rig_contact = sim.rig_contact
	presentation.name = "VisualRig"
	add_child(presentation)
	_board_vfx = BoardVFXScript.new()
	_board_vfx.name = "BoardVFX"
	add_child(_board_vfx)
	_board_vfx.configure(self)
	_camera_rig = SpringFollowCamera.new()
	_camera_rig.name = "SpringFollowCamera"
	_camera_rig.configure(self)
	add_child(_camera_rig)
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	add_to_group("player")

func _physics_process(delta: float) -> void:
	if reads_local_input:
		intent.sample_local_input()
	sim.tuning = _get_sailing_tuning()
	sim.step(delta, intent)
	intent.clear_edges()

func _grind_rails() -> Array:
	return get_tree().get_nodes_in_group("grind_rail")

# --- RiderSim presenter -------------------------------------------------------

func present_rider(delta: float, apparent: Vector3, true_wind: Vector3, gust_factor: float) -> void:
	var output := sim.sailing_output
	var frame := _presentation_frame
	frame.apparent_wind = apparent
	frame.true_wind = true_wind
	frame.gust_factor = gust_factor
	frame.sail_force_n = output.sail_force_n
	frame.sheet_tension = 1.0 - inverse_lerp(MIN_SHEET_RAD, MAX_SHEET_RAD, sim.sail_sheet_angle)
	frame.sail_rotation_angle = sim.sail_rotation_angle
	frame.heel_angle = sim.heel_angle
	frame.water_pitch = sim.contact.pitch
	frame.water_pitch_rate = sim.contact.pitch_rate
	frame.water_acceleration = sim.contact.acceleration if sim.contact.touching and not sim.is_airborne else 0.0
	frame.landing_compression = sim.water_impact_load
	frame.rider_lean_ratio = output.rider_lean_ratio
	frame.steering = sim.sailing_input.steering
	frame.planing_factor = output.planing_factor
	frame.forward_acceleration = (output.horizontal_velocity - sim.sailing_input.horizontal_velocity).dot(sim.sailing_input.board_forward) / maxf(delta, 0.001)
	frame.sail_force_world = output.sail_force
	frame.maneuver = &"none" if sim.maneuver == Maneuver.NONE else (&"tack" if sim.maneuver == Maneuver.TACK else &"gybe")
	frame.maneuver_progress = sim.maneuver_progress
	frame.maneuver_start_wind_side = sim.maneuver_start_wind_side
	frame.recovery_phase = StringName(sim.recovery_phase_name())
	frame.recovery_elapsed_seconds = sim.wipeout_elapsed
	frame.recovery_progress = sim.recovery_progress()
	frame.wipeout_push_local = sim.wipeout_push_local
	var tricks := sim.trick_controller
	frame.trick_active = tricks != null and (tricks.opportunity_active or tricks.grinding)
	frame.trick_rotation = tricks.get_presentation_rotation() if frame.trick_active else Vector3.ZERO
	frame.grinding = tricks != null and tricks.grinding
	frame.grind_balance = tricks.grind_balance if tricks != null else 0.0
	frame.signature_active = tricks != null and tricks.signature_active
	frame.current_grab = tricks.current_grab if tricks != null else ""
	frame.current_label = tricks.current_label if tricks != null else ""
	presentation.advance(frame, delta)

func supported_feet() -> int:
	return presentation.supported_feet()

func clear_trick_pose(pose_heel_angle: float, preserve_rider_pose := false) -> void:
	presentation.clear_trick_pose(pose_heel_angle, preserve_rider_pose)

func smooth_snap(local_offset: Vector3, yaw_offset: float) -> void:
	presentation.smooth_snap(local_offset, yaw_offset)

func reset_presentation() -> void:
	presentation.reset_pose(sim.heel_angle, sim.sail_rotation_angle)
	presentation.rotation.x = sim.contact.pitch

func publish_rider_step(
	delta: float,
	wind_sample: WindSample,
	apparent: Vector3,
	planing_factor: float,
	boost_active: bool,
	airborne: bool
) -> void:
	if _board_vfx != null:
		_board_vfx.update_from_state(Vector2(velocity.x, velocity.z).length(), planing_factor, boost_active, airborne, delta)
	_emit_wind_events(wind_sample)
	_emit_telemetry(wind_sample, apparent)

# ------------------------------------------------------------------------------

func _emit_wind_events(sample: WindSample) -> void:
	if sample.gust_factor > 0.72 and _last_gust_factor <= 0.72:
		_emit_event("gust_arrived", [sample.gust_factor, sample.direction()])
	_last_gust_factor = sample.gust_factor

func _emit_telemetry(sample: WindSample, apparent: Vector3) -> void:
	var output := sim.sailing_output
	var speed_mps := Vector2(velocity.x, velocity.z).length()
	var trick_state := sim.trick_controller.get_state() if sim.trick_controller != null else {}
	var data := sample.as_telemetry()
	data.merge({
		"speed_mps": speed_mps,
		"apparent_wind_mps": apparent.length(),
		"apparent_wind_vector": apparent,
		"heading_degrees": wrapf(rad_to_deg(rotation.y), 0.0, 360.0),
		"heading_radians": rotation.y,
		"sail_trim": inverse_lerp(MIN_SHEET_RAD, MAX_SHEET_RAD, sim.sail_sheet_angle),
		"sail_trim_degrees": rad_to_deg(sim.sail_sheet_angle),
		"sail_rotation_degrees": rad_to_deg(sim.sail_rotation_angle),
		"drive_force_n": maxf(0.0, output.sail_force.dot(-global_transform.basis.z)),
		"sail_force_n": output.sail_force_n,
		"lateral_sail_force_n": output.lateral_sail_force_n,
		"sail_heel_moment_nm": output.sail_heel_moment_nm,
		"rider_righting_moment_nm": output.rider_righting_moment_nm,
		"board_restoring_moment_nm": output.board_restoring_moment_nm,
		"yaw_moment_nm": output.yaw_moment_nm,
		"fin_load_n": output.fin_load_n,
		"rider_lean_ratio": output.rider_lean_ratio,
		"rig_overload_ratio": output.overload_ratio,
		"roll_rate_rps": sim.roll_rate_rps,
		"yaw_rate_rps": sim.yaw_rate_rps,
		"angle_of_attack_degrees": rad_to_deg(output.angle_of_attack_rad),
		"lift_coefficient": output.lift_coefficient,
		"drag_coefficient": output.drag_coefficient,
		"no_go_efficiency": output.no_go_efficiency,
		"stalled": output.stalled,
		"planing_factor": output.planing_factor,
		"leeway_degrees": rad_to_deg(output.leeway_angle_rad),
		"heel_degrees": rad_to_deg(sim.heel_angle),
		"airborne": sim.is_airborne,
		"boost_charge": sim.boost_charge,
		"tack": sim.tack_name(sim.stable_wind_side),
		"maneuver": sim.maneuver_status(),
		"maneuver_progress": sim.maneuver_progress,
		"wiped_out": sim.is_wiped_out,
		"recovery_phase": sim.recovery_phase_name(),
		"wipeout_sail_force_n": sim.wipeout_sail_force_n,
		"trick_score": int(trick_state.get("total_score", 0)),
		"trick_pending": int(trick_state.get("pending_score", 0)),
		"trick_combo": int(trick_state.get("combo_count", 0)),
		"trick_flow": float(trick_state.get("flow", 0.0)),
		"trick_label": String(trick_state.get("current_label", "")),
		"grinding": bool(trick_state.get("grinding", false)),
		"grind_balance": float(trick_state.get("grind_balance", 0.0)),
	})
	var events := get_node_or_null("/root/GameEvents")
	if events != null:
		events.publish_telemetry(data)

func reset_to_spawn() -> void:
	sim.reset_to_spawn()

func set_spawn_transform(value: Transform3D) -> void:
	sim.spawn_transform = value

func set_freestyle_enabled(enabled: bool) -> void:
	sim.set_freestyle_enabled(enabled)

func uses_authored_visuals() -> bool:
	return presentation.uses_authored_visuals()

func get_sail_surface_material() -> ShaderMaterial:
	return presentation.get_sail_surface_material()

func _get_sailing_tuning() -> Dictionary:
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null and settings.has_method("get_sailing_tuning"):
		return settings.call("get_sailing_tuning")
	return RiderSimScript.DEFAULT_TUNING

func _emit_event(signal_name: StringName, arguments: Array = []) -> void:
	var events := get_node_or_null("/root/GameEvents")
	if events != null and events.has_signal(signal_name):
		var runtime_signal: Signal = events.get(signal_name)
		runtime_signal.emit.callv(arguments)

func _build_collision() -> void:
	var collision := CollisionShape3D.new()
	collision.name = "BoardCollision"
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.05, 0.30, 3.55)
	collision.shape = shape
	collision.position.y = -0.08
	add_child(collision)
