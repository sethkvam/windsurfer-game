class_name SailingDynamics
extends RefCounted

## Complete deterministic horizontal sailing and attitude step. RiderSim owns
## input handling, sail trim, maneuver and recovery policy, vertical motion,
## jumps, and grinding.

const _STALL_ANGLE_RAD := deg_to_rad(19.0)
const _DEEP_STALL_ANGLE_RAD := deg_to_rad(68.0)
const _NO_GO_ANGLE_RAD := deg_to_rad(39.0)
const _MAX_LIFT_COEFFICIENT := 1.28

const _SAIL_CENTER_OF_EFFORT_HEIGHT_M := 2.05
const _SAIL_YAW_ARM_M := 0.18
const _RIDER_RIGHTING_ARM_M := 0.72
const _BOARD_ROLL_STIFFNESS_NM_PER_RAD := 620.0
const _BOARD_ROLL_DAMPING_NMS_PER_RAD := 185.0
const _ROLL_INERTIA_KGM2 := 148.0
const _YAW_INERTIA_KGM2 := 112.0
const _MAX_ROLL_RATE_RPS := 1.45
const _MAX_HEEL_RAD := deg_to_rad(31.0)
const _BOOST_NO_GO_EFFICIENCY := 0.28
## Charge an exhausted boost must refill to before it can fire again, so
## holding boost on an empty charge does not pulse it on every other tick.
const BOOST_RESTART_CHARGE := 0.25
# RMS distance of the reference sail's area aft of the mast. A sail swung about
# the mast (sheeting in or out) moves through the air at its angular rate times
# this radius, scaled with the sail's linear size.
const _SAIL_SWING_RADIUS_M := 0.8

# Rider balance: an inverted pendulum pivoting at the feet. Body weight hangs
# the rider out to windward and the boom pull holds them up, while the rider
# corrects with limited strength. Positive lean is backward, away from the sail.
const RIDER_COM_HEIGHT_M := 1.0
const RIDER_BOOM_HEIGHT_M := 1.35
# Share of the sail force carried through the hands, with the rest going through the mast foot.
const RIDER_BOOM_LOAD_SHARE := 0.55
const RIDER_MAX_HANG_RAD := deg_to_rad(55.0)
const RIDER_FALL_BACK_RAD := deg_to_rad(80.0)
const RIDER_FALL_FORWARD_RAD := deg_to_rad(-30.0)
# Corrective strength as a fraction of the rider's weight moment, by stability assist.
const RIDER_STRENGTH_MIN := 0.45
const RIDER_STRENGTH_MAX := 0.70
const _RIDER_SIDE_SWITCH_RAD := deg_to_rad(8.0)
## Moment of the sail's pull about the mast foot that a rider hooked into the
## harness can hold with the sail fully powered, about what a 6.2 m² sail pulls
## on a beam reach in 13 m/s. On their arms alone they hold
## UNHOOKED_HOLD_FRACTION of it. Past this limit the rider eases the sail
## (RiderSim's spill), giving up drive. A bigger sail carries its centre of
## effort higher, so it reaches this sooner.
const RIDER_HOLDABLE_MOMENT_NM := 1500.0
## Part of the drive an eased sail gives up comes back as drag: the twisted-off
## leech and flogging cloth still catch the wind.
const SPILL_DRAG_FRACTION := 0.3
## A rider easing the sail holds it with an open back hand and less of their
## weight, so they lose this share of their corrective strength per unit of
## spill: a big sail spilling hard in a squall throws them more often.
const SPILL_STRENGTH_LOSS := 0.5
const UNHOOKED_HOLD_FRACTION := 0.75
## Hooked into the harness the rider cannot let go of the boom: once a gust
## tips them this far forward the lines carry them over it (catapult), where
## a rider holding on with their hands lets the rig go until RIDER_FALL_FORWARD_RAD.
const HOOKED_FALL_FORWARD_RAD := deg_to_rad(-18.0)
## A hydrofoil's drag through the water: a fixed part for the mast, fuselage
## and wing, and a part growing with speed squared (profile and induced drag
## at cruise). Past FOIL_CAVITATION_MPS the wing cavitates and drag climbs
## steeply, which tops a foil out below a slalom board in strong wind.
const FOIL_DRAG_N := 12.0
const FOIL_DRAG_PER_SPEED2 := 0.9
const FOIL_CAVITATION_MPS := 15.0
const FOIL_CAVITATION_DRAG := 40.0


## Reusable per-tick input state passed into SailingDynamics.step().
class StepInput:
	extends RefCounted

	## Physics step duration in seconds.
	var delta_seconds := 1.0 / GameConfig.PHYSICS_HZ
	## Current horizontal world velocity of the board in m/s.
	var horizontal_velocity := Vector3.ZERO
	## Local orbital water surface velocity in m/s.
	var water_velocity := Vector3.ZERO
	## Horizontal downhill wave-slope acceleration from BoardContact in m/s^2.
	var surface_acceleration := Vector3.ZERO
	## Unit world-space forward direction of the board hull.
	var board_forward := Vector3.FORWARD
	## Unit world-space chord vector pointing aft along the sail boom.
	var sail_chord := Vector3.FORWARD
	## Board-local yaw angle of the sail rig in radians.
	var sail_rotation_angle_rad := 0.66
	## Current board heel angle in radians.
	var heel_angle_rad := 0.0
	## Current board roll angular velocity in rad/s.
	var roll_rate_rps := 0.0
	## Current board yaw angular velocity in rad/s.
	var yaw_rate_rps := 0.0
	## External roll moment from blocked rig/body contact in newton-metres.
	var rig_contact_moment_nm := 0.0
	## Sampled lateral wave slope angle across the board rails in radians.
	var surface_roll := 0.0
	## Time derivative of the sampled lateral wave slope in rad/s.
	var surface_roll_rate := 0.0
	## Whether the board is supported on the water rather than airborne.
	var on_water := true
	## Steering command in -1..1.
	var steering := 0.0
	## Airborne roll balance command in -1..1.
	var air_balance := 0.0
	## Whether a tack is currently in progress, which gates boost activation.
	var tack_in_progress := false
	## Current rider balance lean angle from vertical in radians (positive backward).
	var rider_lean_rad := 0.0
	## Current rider balance lean angular velocity in rad/s.
	var rider_lean_rate_rps := 0.0
	## Board side the rider stands on in board_right units, or 0 to let the sail decide.
	var rider_side := 0.0
	## 0..1: how much of the boom load the rider's hands carry. The sail only
	## pulls or pushes the rider through a hand on the boom (0 with both off).
	var rider_boom_hold := 1.0
	## The rider is walking round the mast (a route stage past 0), so their feet
	## are moving rather than planted where they hang from the boom.
	var rider_stepping := false
	## Whether the player or bot is requesting boost this tick.
	var boost_requested := false
	## Current boost charge level in 0..1.
	var boost_charge := 1.0
	## Boost ran the charge out and stays off until it refills to
	## BOOST_RESTART_CHARGE. Carry StepOutput.boost_exhausted into the next step.
	var boost_exhausted := false
	## How fast the rider is swinging the sail about the mast, rad/s, in the
	## sense of `sail_rotation_angle_rad` (sheeting in or out, and the sheet-in
	## part of a pumping stroke). The sail meets that motion as extra wind.
	var sail_swing_rate_rps := 0.0
	## How fast the rider is pulling the rig toward themselves (to windward),
	## rad/s of mast tilt about the mast foot. Most of a pumping stroke is this
	## pull: the sail heaves through the air without turning, which tilts its
	## lift forward.
	var rig_pump_rate_rps := 0.0
	## Resolved true wind velocity vector at the sail in m/s.
	var effective_true_wind := Vector3.ZERO
	## Stability assistance factor in 0..1 from the kit's sailing realism.
	var stability_assist := 0.0
	## Upwind no-go zone softening factor in 0..1 from the kit's sailing realism.
	var no_go_softening := 0.0
	## Longitudinal hydrodynamic drag multiplier from the kit's sailing realism.
	var drag_scale := 1.0
	## Rigged sail area in m^2. A bigger sail drives harder and carries its centre
	## of effort higher, so it also heels the rig harder, while a smaller one does
	## the opposite.
	var sail_area_m2 := GameConfig.SAIL_AREA_M2
	## How far the rider has the sail sheeted in, 0..1. A sail nobody sheets
	## swings free and luffs, keeping only its feathered drag. Sheeting in
	## loads it up to the force its rig angle gives.
	var sail_sheeting := 1.0
	## 0..1: how much lift an overpowered rider spills by easing the sail. It
	## gives up that share of lift and keeps SPILL_DRAG_FRACTION of it as drag.
	var sail_spill := 0.0
	## The rider's board (an entry of BoardTypes.BOARDS): its planing speed,
	## hull drag, fin grip, and turning.
	var board: Dictionary = BoardTypes.BOARDS[BoardTypes.DEFAULT_BOARD]
	## 0..1: how much of the rider's hang the harness lines carry (RiderSim).
	var harness_load := 0.0
	## A foil board flying on its wing (see Hydrofoil): the hull is clear of
	## the water, so only the foil drags.
	var foil_flying := false


## Reusable per-tick output state and diagnostics filled by SailingDynamics.step().
class StepOutput:
	extends RefCounted

	# Complete next horizontal and attitude state.
	## Next horizontal world velocity in m/s after forces and speed cap.
	var horizontal_velocity := Vector3.ZERO
	## Next board heel angle in radians.
	var heel_angle_rad := 0.0
	## Next board roll angular velocity in rad/s.
	var roll_rate_rps := 0.0
	## Next board yaw angular velocity in rad/s.
	var yaw_rate_rps := 0.0
	## Yaw angle increment in radians to apply to the board this tick.
	var yaw_delta_rad := 0.0
	## Next boost charge level in 0..1.
	var boost_charge := 1.0
	## Whether boost thrust fired on this tick.
	var boost_active := false
	## Whether boost is currently locked out waiting to refill to BOOST_RESTART_CHARGE.
	var boost_exhausted := false
	## Next rider balance lean angle from vertical in radians.
	var rider_lean_rad := 0.0
	## Next rider balance lean angular velocity in rad/s.
	var rider_lean_rate_rps := 0.0
	## Resolved board side the rider stands on (+1 or -1 in board_right units).
	var rider_side := 1.0
	## Whether the rider lost balance and requested a wipeout on this tick.
	var wipeout_requested := false
	## Unit world-space direction of the wipeout shove impulse.
	var wipeout_push_world := Vector3.ZERO
	## Sail force magnitude in newtons used to scale the wipeout impulse.
	var wipeout_sail_force_n := 0.0
	## Human-readable reason for a requested wipeout, or "" when none.
	var wipeout_reason := ""

	# The retained diagnostics are the facts used by gameplay and telemetry.
	## Effective true wind velocity used for this tick in m/s.
	var effective_true_wind := Vector3.ZERO
	## Apparent wind velocity vector (true wind minus board velocity) in m/s.
	var apparent_wind := Vector3.ZERO
	## Net aerodynamic sail force vector in newtons.
	var sail_force := Vector3.ZERO
	## Magnitude of the aerodynamic sail force in newtons.
	var sail_force_n := 0.0
	## Signed lateral component of sail force along board_right in newtons.
	var lateral_sail_force_n := 0.0
	## Heeling roll moment produced by the sail in newton-metres.
	var sail_heel_moment_nm := 0.0
	## Counterbalancing righting moment produced by the rider in newton-metres.
	var rider_righting_moment_nm := 0.0
	## Hydrostatic roll restoring and damping moment of the board in newton-metres.
	var board_restoring_moment_nm := 0.0
	## Net yaw moment from sail, fin, and steering in newton-metres.
	var yaw_moment_nm := 0.0
	## Magnitude of lateral fin resistance force in newtons.
	var fin_load_n := 0.0
	## Normalized counterbalance lean target in -1..1.
	var rider_lean_ratio := 0.0
	## Signed sail pull carried by the rider's hands along the boom in newtons.
	var rider_boom_pull_n := 0.0
	## How hard the boom pulls the rider forward against what they can hold
	## from planted feet: the passive forward torque over their strength. At 1
	## they are being pulled over the boom, and 0 when the pull is no load.
	var rider_pull_load := 0.0
	## Ratio of sail heeling moment to passive roll capacity.
	var overload_ratio := 0.0
	## The heel moment the sail would make fully powered, over the rider's
	## holdable moment. Past 1 the rider has to spill (see sail_spill).
	var overpower_ratio := 0.0
	## The same fully powered moment over RIDER_HOLDABLE_MOMENT_NM, whatever the
	## harness: how big the sail is for the wind.
	var power_ratio := 0.0
	## Unsigned angle of attack between apparent wind and sail chord in radians.
	var angle_of_attack_rad := 0.0
	## Effective sail lift coefficient after sheeting.
	var lift_coefficient := 0.0
	## Sail drag coefficient at the current angle of attack.
	var drag_coefficient := 0.0
	## Upwind no-go zone efficiency factor in 0..1.
	var no_go_efficiency := 0.0
	## Whether the sail angle of attack exceeds the stall angle.
	var stalled := false
	## Planing transition factor in 0..1 (1.0 when flying on a hydrofoil).
	var planing_factor := 0.0
	## Signed hydrodynamic leeway angle in radians.
	var leeway_angle_rad := 0.0


## Resolves the effective true wind vector from a `WindSample`.
static func resolve_true_wind(sample: WindSample) -> Vector3:
	assert(sample != null, "SailingDynamics requires a WindSample")
	# Difficulty changes rider assistance, never the shared physical wind.
	return sample.velocity


## Runs one deterministic sailing tick from `input`, writing the next velocity,
## attitude, rider balance, boost state, and diagnostics into `output`.
static func step(input: StepInput, output: StepOutput) -> void:
	assert(input != null, "SailingDynamics requires StepInput")
	assert(output != null, "SailingDynamics requires StepOutput")
	assert(input.delta_seconds >= 0.0, "SailingDynamics delta must be non-negative")

	var delta := input.delta_seconds
	var velocity := _horizontal(input.horizontal_velocity)
	var board_forward := _horizontal(input.board_forward).normalized()
	if board_forward.length_squared() < 0.5:
		board_forward = Vector3.FORWARD
	var board_right := board_forward.cross(Vector3.UP).normalized()
	var sail_chord := _horizontal(input.sail_chord).normalized()
	if sail_chord.length_squared() < 0.5:
		sail_chord = board_forward
	var steering := clampf(input.steering, -1.0, 1.0)
	var air_balance := clampf(input.air_balance, -1.0, 1.0)
	var stability_assist := clampf(input.stability_assist, 0.0, 1.0)
	var no_go_softening := clampf(input.no_go_softening, 0.0, 1.0)
	var drag_scale := maxf(input.drag_scale, 0.0)
	var boost_charge := clampf(input.boost_charge, 0.0, 1.0)
	var sail_area_m2 := maxf(input.sail_area_m2, 0.0)
	# The luff, and with it the centre of effort, grows with the sail's linear size.
	var sail_scale := sqrt(sail_area_m2 / GameConfig.SAIL_AREA_M2)

	_reset_output(output)
	output.effective_true_wind = input.effective_true_wind
	output.apparent_wind = input.effective_true_wind - velocity
	# A sail the rider moves (pumping, or sheeting in or out) feels its own
	# motion through the air as wind. Pulled to windward, a drawing sail loads
	# up with its lift tilted forward, while a backwinded one shoves the rider
	# back. Next to a planing board's apparent wind the motion adds little.
	var sail_flow := output.apparent_wind
	if not is_zero_approx(input.sail_swing_rate_rps):
		var swing_point := -sail_chord * _SAIL_SWING_RADIUS_M * sail_scale
		sail_flow -= Vector3.UP.cross(swing_point) * input.sail_swing_rate_rps
	if not is_zero_approx(input.rig_pump_rate_rps):
		var windward := board_right * rider_side_for(input.sail_rotation_angle_rad, input.rider_side)
		sail_flow -= windward * input.rig_pump_rate_rps * _SAIL_CENTER_OF_EFFORT_HEIGHT_M * sail_scale
	_calculate_aerodynamics(
		sail_flow,
		input.effective_true_wind,
		board_forward,
		sail_chord,
		no_go_softening,
		sail_area_m2,
		clampf(input.sail_sheeting, 0.0, 1.0),
		output
	)
	# The rider holds the whole pull through the rig, sideways and forward: off
	# the wind an overpowered sail pitches them over the nose rather than
	# heeling the board.
	var powered_moment := _horizontal(output.sail_force).length() * _SAIL_CENTER_OF_EFFORT_HEIGHT_M * sail_scale
	var harness_load := clampf(input.harness_load, 0.0, 1.0)
	var holdable := RIDER_HOLDABLE_MOMENT_NM * lerpf(UNHOOKED_HOLD_FRACTION, 1.0, harness_load)
	output.overpower_ratio = powered_moment / holdable
	output.power_ratio = powered_moment / RIDER_HOLDABLE_MOMENT_NM
	var spill := clampf(input.sail_spill, 0.0, 1.0)
	if spill > 0.0 and not output.sail_force.is_zero_approx():
		# Easing the sail spills lift along the flow's normal, and what it gives up
		# partly returns as drag along the flow.
		var flow := _horizontal(sail_flow).normalized()
		var drag_part := flow * output.sail_force.dot(flow)
		var lift_part := output.sail_force - drag_part
		output.sail_force = drag_part + lift_part * (1.0 - spill) + flow * lift_part.length() * spill * SPILL_DRAG_FRACTION
	var water_relative_velocity := velocity - _horizontal(input.water_velocity)
	var board := input.board
	var turn_scale := float(board.turn)
	var hydrodynamic_force := _calculate_hydrodynamics(
		water_relative_velocity,
		board_forward,
		input.on_water,
		drag_scale,
		lerpf(1.0, 1.45, stability_assist) * float(board.grip),
		board,
		input.foil_flying,
		output
	)

	var lateral_sail_force_n := output.sail_force.dot(board_right)
	output.sail_force_n = output.sail_force.length()
	output.lateral_sail_force_n = lateral_sail_force_n
	output.sail_heel_moment_nm = -lateral_sail_force_n * _SAIL_CENTER_OF_EFFORT_HEIGHT_M * sail_scale

	var maximum_righting_moment := GameConfig.RIDER_MASS_KG * GameConfig.GRAVITY * _RIDER_RIGHTING_ARM_M
	var counterbalance := output.sail_heel_moment_nm / maxf(maximum_righting_moment, 1.0)
	var response := lerpf(0.72, 0.98, stability_assist)
	output.rider_lean_ratio = clampf(counterbalance * response + steering * 0.10, -1.0, 1.0)
	output.rider_righting_moment_nm = -output.rider_lean_ratio * maximum_righting_moment

	var restoring_stiffness := _BOARD_ROLL_STIFFNESS_NM_PER_RAD * lerpf(0.72, 1.32, output.planing_factor)
	var damping := _BOARD_ROLL_DAMPING_NMS_PER_RAD * lerpf(1.0, 1.45, stability_assist)
	if input.on_water:
		output.board_restoring_moment_nm = -(input.heel_angle_rad - input.surface_roll) * restoring_stiffness - (input.roll_rate_rps - input.surface_roll_rate) * damping
	var roll_moment_nm := (
		output.sail_heel_moment_nm
		+ output.rider_righting_moment_nm
		+ output.board_restoring_moment_nm
		+ clampf(input.rig_contact_moment_nm, -1440.0, 1440.0)
	)
	var roll_acceleration_rps2 := roll_moment_nm / _ROLL_INERTIA_KGM2

	var sail_yaw_moment_nm := lateral_sail_force_n * _SAIL_YAW_ARM_M
	var speed_mps := water_relative_velocity.length()
	output.fin_load_n = absf(hydrodynamic_force.dot(board_right))
	var fin_yaw_damping := 75.0 + speed_mps * 35.0
	var physical_lateral_speed := water_relative_velocity.dot(board_right)
	var leeway_yaw_moment := -physical_lateral_speed * speed_mps * 18.0
	var fin_yaw_moment_nm := 0.0
	if input.on_water:
		fin_yaw_moment_nm = -input.yaw_rate_rps * fin_yaw_damping + leeway_yaw_moment
	var turn_authority := clampf(0.12 + speed_mps / 7.2, 0.12, 1.0) if input.on_water else 0.04
	var steering_yaw_moment_nm := -steering * GameConfig.BOARD_TURN_RATE * turn_scale * turn_authority * fin_yaw_damping
	output.yaw_moment_nm = (
		sail_yaw_moment_nm
		+ fin_yaw_moment_nm
		+ steering_yaw_moment_nm
	)
	var yaw_acceleration_rps2 := output.yaw_moment_nm / _YAW_INERTIA_KGM2

	var passive_capacity := maximum_righting_moment + _BOARD_ROLL_STIFFNESS_NM_PER_RAD * deg_to_rad(18.0)
	output.overload_ratio = absf(output.sail_heel_moment_nm) / maxf(passive_capacity, 1.0)
	_update_rider_balance(input, output, board_right, stability_assist, spill, harness_load)

	var integration_velocity := velocity
	var integration_heel := input.heel_angle_rad
	if output.wipeout_requested:
		if output.wipeout_push_world.length_squared() < 0.1:
			output.wipeout_push_world = _wipeout_direction(output.sail_force, output.apparent_wind, board_right)
		if output.wipeout_sail_force_n <= 0.0:
			output.wipeout_sail_force_n = maxf(output.sail_force_n, 1.0)
		integration_velocity += output.wipeout_push_world * _wipeout_shove_mps(output.wipeout_sail_force_n)
		integration_heel -= clampf(
			output.wipeout_push_world.dot(board_right),
			-1.0,
			1.0
		) * deg_to_rad(13.0)

	var boost_exhausted := input.boost_exhausted and boost_charge < BOOST_RESTART_CHARGE
	output.boost_active = (
		input.boost_requested
		and boost_charge > 0.0
		and not boost_exhausted
		and input.on_water
		and not input.tack_in_progress
		and not output.wipeout_requested
		and output.no_go_efficiency > _BOOST_NO_GO_EFFICIENCY
	)
	var net_force := output.sail_force + hydrodynamic_force
	if input.on_water:
		net_force += _horizontal(input.surface_acceleration).limit_length(4.0) * GameConfig.TOTAL_MASS_KG
	if output.boost_active:
		net_force += board_forward * GameConfig.BOOST_FORCE_NEWTONS
		boost_charge = maxf(0.0, boost_charge - delta * 0.24)
		boost_exhausted = boost_charge <= 0.0
	else:
		boost_charge = minf(1.0, boost_charge + delta * 0.085)
	output.boost_charge = boost_charge
	output.boost_exhausted = boost_exhausted

	var next_velocity := integration_velocity + net_force / GameConfig.TOTAL_MASS_KG * delta
	var horizontal_speed := next_velocity.length()
	if horizontal_speed > GameConfig.MAX_SAFE_SPEED_MPS:
		next_velocity = next_velocity / horizontal_speed * GameConfig.MAX_SAFE_SPEED_MPS
	output.horizontal_velocity = next_velocity

	if input.on_water:
		output.roll_rate_rps = clampf(
			input.roll_rate_rps + roll_acceleration_rps2 * delta,
			-_MAX_ROLL_RATE_RPS,
			_MAX_ROLL_RATE_RPS
		)
		output.heel_angle_rad = clampf(
			integration_heel + output.roll_rate_rps * delta,
			-_MAX_HEEL_RAD,
			_MAX_HEEL_RAD
		)
		if absf(output.heel_angle_rad) >= _MAX_HEEL_RAD and signf(output.roll_rate_rps) == signf(output.heel_angle_rad):
			output.roll_rate_rps = 0.0
		output.yaw_rate_rps = clampf(
			input.yaw_rate_rps + yaw_acceleration_rps2 * delta,
			-GameConfig.BOARD_TURN_RATE * turn_scale * 1.35,
			GameConfig.BOARD_TURN_RATE * turn_scale * 1.35
		)
		output.yaw_delta_rad = output.yaw_rate_rps * delta
		return

	output.roll_rate_rps = input.roll_rate_rps * exp(-2.2 * delta)
	output.yaw_rate_rps = input.yaw_rate_rps * exp(-1.4 * delta)
	var air_target := air_balance * deg_to_rad(9.0)
	output.heel_angle_rad = lerpf(integration_heel, air_target, 1.0 - exp(-3.0 * delta))


## Adds a lifecycle-triggered wipeout impulse after the normal force and boost
## step, preserving landing-bail ordering without exposing force integration.
static func apply_external_wipeout(
	input: StepInput,
	output: StepOutput,
	apparent_wind: Vector3,
	sail_force_n: float,
	reason := "Bailed landing"
) -> void:
	assert(input != null, "SailingDynamics requires StepInput")
	assert(output != null, "SailingDynamics requires StepOutput")
	var board_forward := _horizontal(input.board_forward).normalized()
	if board_forward.length_squared() < 0.5:
		board_forward = Vector3.FORWARD
	var board_right := board_forward.cross(Vector3.UP).normalized()
	var push := _wipeout_direction(output.sail_force, apparent_wind, board_right)
	var bounded_force := maxf(sail_force_n, 1.0)
	output.horizontal_velocity += push * _wipeout_shove_mps(bounded_force)
	var heel_impulse := -clampf(push.dot(board_right), -1.0, 1.0) * deg_to_rad(13.0)
	if input.on_water:
		output.heel_angle_rad = clampf(
			input.heel_angle_rad + heel_impulse + output.roll_rate_rps * input.delta_seconds,
			-_MAX_HEEL_RAD,
			_MAX_HEEL_RAD
		)
	else:
		var air_target := clampf(input.air_balance, -1.0, 1.0) * deg_to_rad(9.0)
		output.heel_angle_rad = lerpf(
			input.heel_angle_rad + heel_impulse,
			air_target,
			1.0 - exp(-3.0 * input.delta_seconds)
		)
	output.wipeout_requested = true
	output.wipeout_push_world = push
	output.wipeout_sail_force_n = bounded_force
	output.wipeout_reason = reason


## The board side (in board_right units) the rider balances on, across the boom
## from the sail. `rider_side` is the current side, or 0 to let the sail decide.
## It only changes once the sail is clearly over on the other side.
static func rider_side_for(sail_rotation_angle_rad: float, rider_side: float) -> float:
	var side := signf(rider_side)
	if absf(sail_rotation_angle_rad) > _RIDER_SIDE_SWITCH_RAD or is_zero_approx(side):
		side = -signf(sail_rotation_angle_rad) if not is_zero_approx(sail_rotation_angle_rad) else 1.0
	return side


static func _update_rider_balance(
	input: StepInput,
	output: StepOutput,
	board_right: Vector3,
	stability_assist: float,
	spill: float,
	harness_load: float
) -> void:
	var delta := input.delta_seconds
	var lean := input.rider_lean_rad
	var rate := input.rider_lean_rate_rps
	var side := rider_side_for(input.sail_rotation_angle_rad, input.rider_side)
	# The rider stands across the boom from the sail. When the sail swings over
	# in a tack or gybe they have stepped around the mast, upright.
	if not is_zero_approx(input.rider_side) and side != signf(input.rider_side):
		lean = 0.0
		rate = 0.0
	output.rider_side = side
	# Pull toward the sail through the hands, negative when backwinded. With
	# both hands off the boom (walking to the mast in a tack) none reaches them.
	var pull_n := output.sail_force.dot(-board_right * side) * RIDER_BOOM_LOAD_SHARE * clampf(input.rider_boom_hold, 0.0, 1.0)
	output.rider_boom_pull_n = pull_n
	if not input.on_water:
		# Airborne, the rider tucks over the board and cannot fall off it.
		lean = lerpf(lean, 0.0, 1.0 - exp(-4.0 * delta))
		output.rider_lean_rad = lean
		output.rider_lean_rate_rps = 0.0
		return

	var weight_moment := GameConfig.RIDER_MASS_KG * GameConfig.GRAVITY * RIDER_COM_HEIGHT_M
	var inertia := GameConfig.RIDER_MASS_KG * RIDER_COM_HEIGHT_M * RIDER_COM_HEIGHT_M
	var passive := weight_moment * sin(lean) - pull_n * RIDER_BOOM_HEIGHT_M * cos(lean)
	# The rider aims for the lean where weight balances pull, and cancels the
	# passive torque as far as their strength allows.
	var target := clampf(atan2(maxf(pull_n, 0.0) * RIDER_BOOM_HEIGHT_M, weight_moment), 0.0, RIDER_MAX_HANG_RAD)
	var strength := weight_moment * lerpf(RIDER_STRENGTH_MIN, RIDER_STRENGTH_MAX, stability_assist)
	strength *= 1.0 - SPILL_STRENGTH_LOSS * spill
	output.rider_pull_load = maxf(-passive, 0.0) / strength
	if input.rider_stepping:
		# Walking round the mast, the rider steps their feet back under their
		# weight (the walk starts with a step out to the windward rail) instead
		# of holding a lean from planted feet, so their hanging strength is not
		# the limit.
		strength = weight_moment
	var stiffness := weight_moment * 4.0
	var damping := 2.0 * sqrt(stiffness * inertia)
	var effort := clampf(-passive + stiffness * (target - lean) - damping * rate, -strength, strength)
	rate += (passive + effort) / inertia * delta
	lean += rate * delta
	output.rider_lean_rad = lean
	output.rider_lean_rate_rps = rate
	if lean >= RIDER_FALL_BACK_RAD:
		output.wipeout_requested = true
		output.wipeout_reason = "Fell backward"
		output.wipeout_push_world = board_right * side
		output.wipeout_sail_force_n = maxf(absf(pull_n), 1.0)
	elif lean <= lerpf(RIDER_FALL_FORWARD_RAD, HOOKED_FALL_FORWARD_RAD, harness_load):
		output.wipeout_requested = true
		output.wipeout_reason = "Catapulted"
		output.wipeout_sail_force_n = maxf(output.sail_force_n, 1.0)


static func _wipeout_shove_mps(force_n: float) -> float:
	return clampf(force_n / GameConfig.RIDER_MASS_KG * 0.22, 1.2, 4.2)


static func _wipeout_direction(sail_force: Vector3, apparent_wind: Vector3, board_right: Vector3) -> Vector3:
	var push := _horizontal(sail_force)
	if push.length_squared() < 0.1:
		push = _horizontal(apparent_wind)
	if push.length_squared() < 0.1:
		push = board_right
	return push.normalized()


static func _calculate_aerodynamics(
	apparent_wind: Vector3,
	true_wind: Vector3,
	board_forward: Vector3,
	sail_chord: Vector3,
	no_go_softening: float,
	sail_area_m2: float,
	sail_sheeting: float,
	output: StepOutput
) -> void:
	var apparent := _horizontal(apparent_wind)
	# The no-go zone depends on true wind and heading alone, so it holds even
	# when the board has caught the wind up and the sail feels none.
	var no_go_efficiency := _no_go_efficiency(true_wind, board_forward, no_go_softening)
	output.no_go_efficiency = no_go_efficiency
	if apparent.length_squared() < 0.01:
		return
	var flow := apparent.normalized()
	var incoming := -flow
	var signed_alpha := sail_chord.signed_angle_to(incoming, Vector3.UP)
	var wrapped_alpha := absf(wrapf(signed_alpha, -PI, PI))
	var alpha := clampf(minf(wrapped_alpha, PI - wrapped_alpha), 0.0, PI * 0.5)
	var lift_coefficient := _lift_coefficient(alpha)
	var drag_coefficient := _drag_coefficient(alpha, lift_coefficient)
	var projected_area := sail_area_m2 * (0.24 + 0.76 * absf(sin(alpha)))
	var dynamic_pressure := 0.5 * GameConfig.AIR_DENSITY * apparent.length_squared()
	var lift_direction := Vector3.UP.cross(flow).normalized()
	# Signed incidence determines the loaded face. A backed sail can brake and
	# must not receive a free favorable lift direction during a hand-over.
	lift_direction *= signf(sin(2.0 * signed_alpha))
	var lift_force := lift_direction * dynamic_pressure * projected_area * lift_coefficient * no_go_efficiency
	var drag_force := flow * dynamic_pressure * projected_area * drag_coefficient
	output.sail_force = lift_force + drag_force
	if sail_sheeting < 1.0:
		# An unsheeted sail weathervanes, its chord along the flow.
		var luffing := flow * dynamic_pressure * sail_area_m2 * 0.24 * _drag_coefficient(0.0, 0.0)
		output.sail_force = luffing.lerp(output.sail_force, sail_sheeting)
		lift_coefficient *= sail_sheeting
	output.angle_of_attack_rad = alpha
	output.lift_coefficient = lift_coefficient
	output.drag_coefficient = drag_coefficient
	output.stalled = alpha > _STALL_ANGLE_RAD


static func _calculate_hydrodynamics(
	velocity: Vector3,
	board_forward: Vector3,
	on_water: bool,
	drag_scale: float,
	lateral_resistance_scale: float,
	board: Dictionary,
	foil_flying: bool,
	output: StepOutput
) -> Vector3:
	if not on_water:
		return Vector3.ZERO
	# Preserve the board/fin convention used by the original force model.
	var hydrodynamic_right := Vector3.UP.cross(board_forward).normalized()
	var forward_speed := velocity.dot(board_forward)
	var lateral_speed := velocity.dot(hydrodynamic_right)
	var speed := velocity.length()
	var planing_mps := float(board.planing_mps)
	var planing := smoothstep(
		planing_mps - 1.1,
		planing_mps + 2.0,
		maxf(forward_speed, 0.0)
	)
	# Sideways drift and stern-first motion cannot lift the planing surface.
	var wetted_area := GameConfig.BOARD_PLANFORM_M2 * lerpf(float(board.displacement_wetted), 0.17, planing)
	var longitudinal_drag_n := (
		0.5
		* GameConfig.WATER_DENSITY
		* wetted_area
		* lerpf(GameConfig.HYDRO_DRAG_COEFFICIENT, float(board.planing_drag), planing)
		* forward_speed
		* absf(forward_speed)
	)
	longitudinal_drag_n += 0.31 * speed * speed * signf(forward_speed)
	var lateral_force_n := (
		lateral_speed
		* GameConfig.TOTAL_MASS_KG
		* GameConfig.LATERAL_RESISTANCE
		* lateral_resistance_scale
	)
	# At planing speed, fin-induced drag pays for lateral grip. Displacement
	# side-slip is hull resistance, not foil lift, and must not add induced drag.
	longitudinal_drag_n += signf(forward_speed) * 0.002 * lateral_force_n * lateral_force_n * planing / (1.0 + forward_speed * forward_speed)
	if bool(board.get("foil", false)):
		if foil_flying:
			# Flying, the hull is out of the water: no hull drag, and the board
			# counts as planing for every planing cue.
			longitudinal_drag_n = 0.0
			planing = 1.0
		var foil_speed := absf(forward_speed)
		var foil_drag_n := FOIL_DRAG_N * minf(foil_speed, 1.0) + FOIL_DRAG_PER_SPEED2 * foil_speed * foil_speed
		if foil_speed > FOIL_CAVITATION_MPS:
			foil_drag_n += FOIL_CAVITATION_DRAG * pow(foil_speed - FOIL_CAVITATION_MPS, 2.0)
		longitudinal_drag_n += foil_drag_n * signf(forward_speed)
	var hydrodynamic_force := (
		-board_forward * longitudinal_drag_n * drag_scale
		- hydrodynamic_right * lateral_force_n
	)
	output.planing_factor = planing
	output.leeway_angle_rad = atan2(lateral_speed, maxf(absf(forward_speed), 0.1))
	return hydrodynamic_force


static func _lift_coefficient(alpha: float) -> float:
	if alpha <= _STALL_ANGLE_RAD:
		return _MAX_LIFT_COEFFICIENT * sin(alpha / _STALL_ANGLE_RAD * PI * 0.5)
	var stall_progress := clampf(
		(alpha - _STALL_ANGLE_RAD) / (_DEEP_STALL_ANGLE_RAD - _STALL_ANGLE_RAD),
		0.0,
		1.0
	)
	var lift := lerpf(_MAX_LIFT_COEFFICIENT, 0.34, smoothstep(0.0, 1.0, stall_progress))
	if alpha > _DEEP_STALL_ANGLE_RAD:
		lift = lerpf(
			0.34,
			0.0,
			(alpha - _DEEP_STALL_ANGLE_RAD) / (PI * 0.5 - _DEEP_STALL_ANGLE_RAD)
		)
	return lift


static func _drag_coefficient(angle_of_attack_rad: float, lift_coefficient: float) -> float:
	var separation := clampf(
		(angle_of_attack_rad - _STALL_ANGLE_RAD) / (PI * 0.5 - _STALL_ANGLE_RAD),
		0.0,
		1.0
	)
	return 0.055 + 0.075 * lift_coefficient * lift_coefficient + 1.05 * pow(separation, 1.45)


static func _no_go_efficiency(true_wind: Vector3, board_forward: Vector3, softening: float) -> float:
	var wind_horizontal := _horizontal(true_wind)
	if wind_horizontal.length_squared() < 0.01:
		return 0.0
	var direction_to_wind := -wind_horizontal.normalized()
	var upwind_angle := acos(clampf(board_forward.dot(direction_to_wind), -1.0, 1.0))
	var physical := smoothstep(_NO_GO_ANGLE_RAD, _NO_GO_ANGLE_RAD + deg_to_rad(17.0), upwind_angle)
	var assisted_floor := softening * 0.34
	return lerpf(assisted_floor, 1.0, physical)


static func _reset_output(output: StepOutput) -> void:
	output.horizontal_velocity = Vector3.ZERO
	output.heel_angle_rad = 0.0
	output.roll_rate_rps = 0.0
	output.yaw_rate_rps = 0.0
	output.yaw_delta_rad = 0.0
	output.boost_charge = 0.0
	output.boost_active = false
	output.boost_exhausted = false
	output.rider_lean_rad = 0.0
	output.rider_lean_rate_rps = 0.0
	output.rider_side = 1.0
	output.wipeout_requested = false
	output.wipeout_push_world = Vector3.ZERO
	output.wipeout_sail_force_n = 0.0
	output.wipeout_reason = ""
	output.effective_true_wind = Vector3.ZERO
	output.apparent_wind = Vector3.ZERO
	output.sail_force = Vector3.ZERO
	output.sail_force_n = 0.0
	output.lateral_sail_force_n = 0.0
	output.sail_heel_moment_nm = 0.0
	output.rider_righting_moment_nm = 0.0
	output.board_restoring_moment_nm = 0.0
	output.yaw_moment_nm = 0.0
	output.fin_load_n = 0.0
	output.rider_lean_ratio = 0.0
	output.rider_boom_pull_n = 0.0
	output.rider_pull_load = 0.0
	output.overload_ratio = 0.0
	output.overpower_ratio = 0.0
	output.power_ratio = 0.0
	output.angle_of_attack_rad = 0.0
	output.lift_coefficient = 0.0
	output.drag_coefficient = 0.0
	output.no_go_efficiency = 0.0
	output.stalled = false
	output.planing_factor = 0.0
	output.leeway_angle_rad = 0.0


static func _horizontal(vector: Vector3) -> Vector3:
	return Vector3(vector.x, 0.0, vector.z)
