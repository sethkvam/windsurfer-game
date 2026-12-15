class_name WindSurfer
extends CharacterBody3D

## Scene-tree adapter for one rider. `RiderSim` owns the rider state machine and
## advances this body from one `RiderIntent` per physics tick. This node
## supplies collisions, grind rails, and tuning, and turns each step into rider
## presentation, VFX, camera, telemetry, and GameEvents.

const RiderPresentationScript := preload("res://player/rider_presentation.gd")
const BoardVFXScript := preload("res://player/board_vfx.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")
const RiderSimScript := preload("res://player/rider_sim.gd")
const BoardContactScript := preload("res://physics/board_contact.gd")
const RigBodyContactScript := preload("res://physics/rig_body_contact.gd")
const PauseScript := preload("res://core/pause.gd")

const Maneuver := RiderSimScript.Maneuver
const RecoveryPhase := RiderSimScript.RecoveryPhase
const WATER_RIDE_HEIGHT := RiderSimScript.WATER_RIDE_HEIGHT
const MAX_SHEET_RAD := RiderSimScript.MAX_SHEET_RAD
const MIN_SHEET_RAD := RiderSimScript.MIN_SHEET_RAD
const CATAPULT_DURATION_SECONDS := RiderSimScript.CATAPULT_DURATION_SECONDS
const TREADING_DURATION_SECONDS := RiderSimScript.TREADING_DURATION_SECONDS
const CLIMB_DURATION_SECONDS := RiderSimScript.CLIMB_DURATION_SECONDS

## Headless rider simulation stepped each physics tick.
var sim: RiderSimScript = RiderSimScript.new()
## Control for the next physics tick. When `reads_local_input` is false the
## owner (bot, replay, or network authority) fills it before each tick, and
## one-shot presses are cleared once the tick consumes them.
var intent: RiderIntentScript = RiderIntentScript.new()
## Whether this node samples Godot Input each physics tick.
var reads_local_input := true
## Combat is live for this player (LocalInputSource sets it from the room's
## phase), so a gamepad button shared with a combat action neither resets the
## board nor fires the signature (see RiderIntent.COMBAT_SHARED).
var combat_live := false
## Visual rider presentation child displaying the board, sail, and rider rig.
var presentation: RiderPresentationScript

var _camera_rig: SpringFollowCamera
var _board_vfx: Node3D
var _last_gust_factor := 0.0
## Rider presentation's on-the-plane state. Hysteresis keeps a rider hovering at
## the threshold from flickering cues, and a jump holds the state until touchdown.
var is_planing := false
const PLANING_ENTER_FACTOR := 0.6
const PLANING_EXIT_FACTOR := 0.35
## Telemetry feeds the HUD, audio, and tutorial, which read fine at 30 Hz, so
## the observation is built every other physics tick. A recovery phase change
## publishes at once so the reported phase never trails the rider, while gusts,
## planing, pumps, and landings are their own per-tick GameEvents signals.
const TELEMETRY_HZ := 30.0
const TELEMETRY_STRIDE_TICKS := int(GameConfig.PHYSICS_HZ / TELEMETRY_HZ)
var _ticks_since_telemetry := TELEMETRY_STRIDE_TICKS
var _published_recovery_phase := ""
# This tick's SailTrim.State, shown by the telltales and published in telemetry.
var _trim_state: int = SailTrim.State.NEUTRAL

# Rider state lives in sim, and these properties keep the node's typed surface.
## Active spatial wind field sampled by the rider simulation.
var wind_field: WindField:
	get: return sim.wind_field
	set(value): sim.wind_field = value
## Water contact solver tracking wave height, pitch, and buoyancy.
var contact: BoardContactScript:
	get: return sim.contact
	set(value): sim.contact = value
## Swept rig/body contact solver limiting sail swing against the rider.
var rig_contact: RigBodyContactScript:
	get: return sim.rig_contact
	set(value): sim.rig_contact = value
## Freestyle trick and rail grind controller owned by the simulation.
var trick_controller: TrickController:
	get: return sim.trick_controller
	set(value): sim.trick_controller = value
## Authoritative simulation clock in seconds from the active wind field.
var simulation_time: float:
	get: return sim.simulation_time
	set(value): sim.simulation_time = value
## Current unsigned sail sheet angle in radians.
var sail_sheet_angle: float:
	get: return sim.sail_sheet_angle
	set(value): sim.sail_sheet_angle = value
## Current signed sail rig rotation angle in radians.
var sail_rotation_angle: float:
	get: return sim.sail_rotation_angle
	set(value): sim.sail_rotation_angle = value
## Remaining boost energy in the 0 to 1 range.
var boost_charge: float:
	get: return sim.boost_charge
	set(value): sim.boost_charge = value
## Current board roll heel angle in radians.
var heel_angle: float:
	get: return sim.heel_angle
	set(value): sim.heel_angle = value
## Whether the board is currently clear of the water surface.
var is_airborne: bool:
	get: return sim.is_airborne
	set(value): sim.is_airborne = value
## Whether the rider is currently in the automatic recovery sequence.
var is_wiped_out: bool:
	get: return sim.is_wiped_out
	set(value): sim.is_wiped_out = value
## Active turn maneuver enum value (NONE, TACK, or GYBE).
var maneuver: int:
	get: return sim.maneuver
	set(value): sim.maneuver = value
## Active recovery phase enum value (NONE, CATAPULT, TREADING, or CLIMBING).
var recovery_phase: int:
	get: return sim.recovery_phase
	set(value): sim.recovery_phase = value
## Whether freestyle tricks and rail grinds are enabled for this rider.
var freestyle_enabled: bool:
	get: return sim.freestyle_enabled
	set(value): sim.freestyle_enabled = value

## Assigns the shared WindField used by the rider simulation.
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
	add_child(make_board_collision())
	presentation = RiderPresentationScript.new()
	presentation.bind_stance(sim.stance)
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
		# Online, Settings can be open over a live game: menu keys (Space,
		# arrows) must not steer, sheet or pop the rider underneath.
		if PauseScript.input_blocked_for(self):
			intent.clear()
		else:
			intent.sample_local_input(combat_live)
	_wear_kit()
	sim.step(delta, intent)
	intent.clear_edges()

func _grind_rails() -> Array:
	return get_tree().get_nodes_in_group("grind_rail")

# --- RiderSim presenter -------------------------------------------------------

## Updates the rider presentation and silhouette from this tick's stance frame.
func present_rider(frame: RiderPresentationScript.Frame, delta: float) -> void:
	presentation.advance(frame, delta)
	# Only the rider you sail keeps an outline through waves and the sail.
	presentation.update_silhouette(reads_local_input, wind_field.waves if wind_field != null else null, simulation_time)

## Clears trick presentation offsets on landing, activity exit, or recovery.
func clear_trick_pose(pose_heel_angle: float, preserve_rider_pose := false) -> void:
	presentation.clear_trick_pose(pose_heel_angle, preserve_rider_pose)

## Preserves visual continuity when the physical board snaps onto a grind rail.
func smooth_snap(local_offset: Vector3, yaw_offset: float) -> void:
	presentation.smooth_snap(local_offset, yaw_offset)

## Resets the rider presentation pose and lifts the board wake after a teleport.
func reset_presentation() -> void:
	presentation.reset_pose(sim.heel_angle, sim.sail_rotation_angle)
	presentation.rotation.x = sim.contact.pitch
	if _board_vfx != null:
		_board_vfx.teleported()

## Publishes board VFX, gust and planing cues, and throttled telemetry for the step.
func publish_rider_step(
	delta: float,
	wind_sample: WindSample,
	apparent: Vector3,
	planing_factor: float,
	boost_active: bool,
	off_water: bool
) -> void:
	if _board_vfx != null:
		_board_vfx.update_from_state(Vector2(velocity.x, velocity.z).length(), planing_factor, boost_active, off_water, delta, sim.foil.is_flying())
	_emit_wind_events(wind_sample)
	_update_planing(planing_factor, off_water)
	# One trim judgement per tick feeds the telltales here and the HUD's trim
	# bar through telemetry. Only the rider you sail carries telltales, and a
	# sail lying in the water has no airflow over it.
	_trim_state = sim.trim_state(apparent)
	presentation.update_telltales(reads_local_input, _trim_state, 0.0 if sim.is_wiped_out else Vector2(apparent.x, apparent.z).length(), delta)
	_ticks_since_telemetry += 1
	var recovery_phase_name := sim.recovery_phase_name()
	if _ticks_since_telemetry >= TELEMETRY_STRIDE_TICKS or recovery_phase_name != _published_recovery_phase:
		_ticks_since_telemetry = 0
		_published_recovery_phase = recovery_phase_name
		_emit_telemetry(wind_sample, apparent)

# ------------------------------------------------------------------------------

func _emit_wind_events(sample: WindSample) -> void:
	if sample.gust_factor > 0.72 and _last_gust_factor <= 0.72:
		_emit_event("gust_arrived", [sample.gust_factor, sample.direction()])
	_last_gust_factor = sample.gust_factor

func _update_planing(planing_factor: float, off_water: bool) -> void:
	var next := is_planing
	if sim.is_wiped_out:
		next = false
	elif not off_water:
		if planing_factor >= PLANING_ENTER_FACTOR:
			next = true
		elif planing_factor <= PLANING_EXIT_FACTOR:
			next = false
	if next == is_planing:
		return
	is_planing = next
	if _board_vfx != null:
		_board_vfx.set_planing(is_planing)
	_emit_event("planing_changed", [is_planing])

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
		"sail_trim_target_degrees": rad_to_deg(RiderSimScript.trim_target_rad(apparent, -global_transform.basis.z.normalized())),
		"sail_trim_state": SailTrim.STATE_NAMES[_trim_state],
		"sail_rotation_degrees": rad_to_deg(sim.sail_rotation_angle),
		"sail_area_m2": sim.sail_area_m2,
		"sail_spill": sim.sail_spill,
		"hooked_in": sim.hooked_in,
		"foil_board": bool(sim.board.get("foil", false)),
		"foiling": sim.foil.is_flying(),
		"foil_height": sim.foil.height,
		"harness_load": sim.harness_load,
		"board_name": BoardTypes.board_name(sim.kit.board_type),
		"wind_shift_pattern": "" if wind_field.shift_pattern == WindField.SHIFT_NONE else WindField.shift_pattern_title(wind_field.shift_pattern),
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
		"maneuver_phase": sim.sequence.status(),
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
		"combat_live": combat_live,
	})
	var events := get_node_or_null("/root/GameEvents")
	if events != null:
		events.publish_telemetry(data)

## Resets the rider simulation and presentation immediately to the spawn transform.
func reset_to_spawn() -> void:
	sim.reset_to_spawn()

## Sets the spawn transform used by future calls to `reset_to_spawn()`.
func set_spawn_transform(value: Transform3D) -> void:
	sim.spawn_transform = value

## Enables or disables freestyle trick and grind handling on the simulation.
func set_freestyle_enabled(enabled: bool) -> void:
	sim.set_freestyle_enabled(enabled)

## Returns whether the rider presentation loaded the authored GLB hero rig.
func uses_authored_visuals() -> bool:
	return presentation.uses_authored_visuals()

## Returns the sail canopy's reactive ShaderMaterial.
func get_sail_surface_material() -> ShaderMaterial:
	return presentation.get_sail_surface_material()

## The kit this rider sails: the one saved in GameSettings, on the board an
## activity lends while it does. Network input sends this kit to the host.
var kit: Kit:
	get:
		var settings := get_node_or_null("/root/GameSettings")
		var chosen: Kit = (settings.kit if settings != null else sim.kit).copy()
		if _lent_board >= 0:
			chosen.board_type = _lent_board
		return chosen
var _lent_board := -1

## Sails `board` in place of the rider's own until `return_board()`, as a Skill
## trial requires.
func lend_board(board: int) -> void:
	_lent_board = board
	_wear_kit()

## Ends a lent-board override and restores the rider's saved kit board.
func return_board() -> void:
	_lent_board = -1
	_wear_kit()

# Simulates and shows the kit whenever it changes.
func _wear_kit() -> void:
	var next := kit
	if next.equals(sim.kit) and next.equals(presentation.kit):
		return
	sim.kit = next
	presentation.show_kit(next)

func _emit_event(signal_name: StringName, arguments: Array = []) -> void:
	var events := get_node_or_null("/root/GameEvents")
	if events == null:
		return
	if not events.has_signal(signal_name):
		assert(false, "Unknown rider event '%s'; declare it in GameEvents or fix the producer." % signal_name)
		return
	var runtime_signal: Signal = events.get(signal_name)
	runtime_signal.emit.callv(arguments)

## Creates the board's collider, shared with host bodies for remote riders so
## they meet islands and ramps identically to the local rider.
static func make_board_collision() -> CollisionShape3D:
	var collision := CollisionShape3D.new()
	collision.name = "BoardCollision"
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.05, 0.30, 3.55)
	collision.shape = shape
	collision.position.y = -0.08
	return collision
