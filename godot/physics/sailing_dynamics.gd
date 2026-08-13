class_name SailingDynamics
extends RefCounted

## Pure sail -> board/fin -> rider load model. The caller owns integration;
## this module only evaluates one immutable state snapshot.

const SAIL_CENTER_OF_EFFORT_HEIGHT_M := 2.05
const SAIL_YAW_ARM_M := 0.18
const RIDER_RIGHTING_ARM_M := 0.72
const BOARD_ROLL_STIFFNESS_NM_PER_RAD := 620.0
const BOARD_ROLL_DAMPING_NMS_PER_RAD := 185.0
const ROLL_INERTIA_KGM2 := 148.0
const YAW_INERTIA_KGM2 := 112.0


static func evaluate(state: Dictionary, controls: Dictionary, wind: WindSample, tuning: Dictionary) -> Dictionary:
	var velocity := _horizontal(Vector3(state.get("velocity", Vector3.ZERO)))
	var board_forward := _horizontal(Vector3(state.get("board_forward", Vector3.FORWARD))).normalized()
	if board_forward.length_squared() < 0.5:
		board_forward = Vector3.FORWARD
	var board_right := board_forward.cross(Vector3.UP).normalized()
	var sail_chord := _horizontal(Vector3(state.get("sail_chord", board_forward))).normalized()
	if sail_chord.length_squared() < 0.5:
		sail_chord = board_forward

	var on_water := bool(state.get("on_water", true))
	var heel_angle := float(state.get("heel_angle", state.get("heel_angle_rad", 0.0)))
	var roll_rate_rps := float(state.get("roll_rate_rps", 0.0))
	var yaw_rate_rps := float(state.get("yaw_rate_rps", 0.0))
	var steering := clampf(float(controls.get("steering", 0.0)), -1.0, 1.0)
	var stability_assist := clampf(float(tuning.get("stability_assist", 0.0)), 0.0, 1.0)
	var gust_response := clampf(float(tuning.get("gust_response", 1.0)), 0.0, 1.25)

	var effective_true_wind := wind.base_velocity + (wind.gust_velocity + wind.turbulence_velocity) * gust_response
	var apparent_wind := effective_true_wind - velocity
	var aerodynamic := SailingPhysics.aerodynamic_forces(
		apparent_wind,
		effective_true_wind,
		board_forward,
		sail_chord,
		maxf(float(tuning.get("sail_area_m2", GameConfig.SAIL_AREA_M2)), 0.0),
		clampf(float(tuning.get("no_go_softening", 0.0)), 0.0, 1.0)
	)
	var lateral_resistance_scale := float(tuning.get(
		"lateral_resistance_scale",
		lerpf(1.0, 1.45, stability_assist)
	))
	var hydrodynamic := SailingPhysics.hydrodynamic_forces(
		velocity,
		board_forward,
		GameConfig.PLANING_THRESHOLD_MPS,
		maxf(float(tuning.get("drag_scale", 1.0)), 0.0),
		maxf(lateral_resistance_scale, 0.0)
	) if on_water else _empty_hydrodynamic()

	var sail_force := Vector3(aerodynamic.force)
	var lateral_sail_force_n := sail_force.dot(board_right)
	var forward_drive_n := sail_force.dot(board_forward)
	var sail_force_n := sail_force.length()
	var sail_heel_moment_nm := lateral_sail_force_n * SAIL_CENTER_OF_EFFORT_HEIGHT_M

	var rider_mass_kg := maxf(float(tuning.get("rider_mass_kg", GameConfig.RIDER_MASS_KG)), 0.0)
	var maximum_righting_moment := rider_mass_kg * GameConfig.GRAVITY * RIDER_RIGHTING_ARM_M
	var rider_lean_ratio: float
	if controls.has("rider_lean"):
		rider_lean_ratio = clampf(float(controls.rider_lean), -1.0, 1.0)
	else:
		# The existing steering input represents foot pressure and body placement.
		# Assistance changes how completely the stance follows rig load; it never
		# alters the weather or creates forward force.
		var counterbalance := -sail_heel_moment_nm / maxf(maximum_righting_moment, 1.0)
		var response := lerpf(0.72, 0.98, stability_assist)
		rider_lean_ratio = clampf(counterbalance * response - steering * 0.08, -1.0, 1.0)
	var rider_righting_moment_nm := rider_lean_ratio * maximum_righting_moment

	var planing_factor := float(hydrodynamic.get("planing_factor", 0.0))
	var restoring_stiffness := BOARD_ROLL_STIFFNESS_NM_PER_RAD * lerpf(0.72, 1.32, planing_factor)
	var damping := BOARD_ROLL_DAMPING_NMS_PER_RAD * lerpf(1.0, 1.45, stability_assist)
	var board_restoring_moment_nm := (-heel_angle * restoring_stiffness - roll_rate_rps * damping) if on_water else 0.0
	var roll_moment_nm := sail_heel_moment_nm + rider_righting_moment_nm + board_restoring_moment_nm
	var roll_acceleration_rps2 := roll_moment_nm / ROLL_INERTIA_KGM2

	var sail_yaw_moment_nm := -lateral_sail_force_n * SAIL_YAW_ARM_M
	var speed_mps := velocity.length()
	var fin_load_n := absf(Vector3(hydrodynamic.force).dot(board_right))
	var fin_yaw_damping := 75.0 + speed_mps * 35.0
	var physical_lateral_speed := velocity.dot(board_right)
	var leeway_yaw_moment := -physical_lateral_speed * speed_mps * 18.0
	var fin_yaw_moment_nm := (-yaw_rate_rps * fin_yaw_damping + leeway_yaw_moment) if on_water else 0.0
	var turn_authority := clampf(0.12 + speed_mps / 7.2, 0.12, 1.0) if on_water else 0.04
	var steering_yaw_moment_nm := -steering * GameConfig.BOARD_TURN_RATE * turn_authority * fin_yaw_damping
	var yaw_moment_nm := sail_yaw_moment_nm + fin_yaw_moment_nm + steering_yaw_moment_nm
	var yaw_acceleration_rps2 := yaw_moment_nm / YAW_INERTIA_KGM2

	# Overload compares sail leverage with the combined capacity of the rider
	# and board. It is diagnostic; the controller decides whether sustained bad
	# handling becomes a wipeout.
	var passive_capacity := maximum_righting_moment + BOARD_ROLL_STIFFNESS_NM_PER_RAD * deg_to_rad(18.0)
	var overload_ratio := absf(sail_heel_moment_nm) / maxf(passive_capacity, 1.0)
	return {
		"aerodynamic": aerodynamic,
		"hydrodynamic": hydrodynamic,
		"effective_true_wind": effective_true_wind,
		"apparent_wind": apparent_wind,
		"net_force": sail_force + Vector3(hydrodynamic.force),
		"sail_force_n": sail_force_n,
		"forward_drive_n": forward_drive_n,
		"lateral_sail_force_n": lateral_sail_force_n,
		"sail_heel_moment_nm": sail_heel_moment_nm,
		"rider_righting_moment_nm": rider_righting_moment_nm,
		"board_restoring_moment_nm": board_restoring_moment_nm,
		"roll_moment_nm": roll_moment_nm,
		"roll_acceleration_rps2": roll_acceleration_rps2,
		"sail_yaw_moment_nm": sail_yaw_moment_nm,
		"fin_yaw_moment_nm": fin_yaw_moment_nm,
		"steering_yaw_moment_nm": steering_yaw_moment_nm,
		"yaw_moment_nm": yaw_moment_nm,
		"yaw_acceleration_rps2": yaw_acceleration_rps2,
		"fin_load_n": fin_load_n,
		"rider_lean_ratio": rider_lean_ratio,
		"overload_ratio": overload_ratio,
	}


static func _horizontal(vector: Vector3) -> Vector3:
	return Vector3(vector.x, 0.0, vector.z)


static func _empty_hydrodynamic() -> Dictionary:
	return {
		"force": Vector3.ZERO,
		"planing_factor": 0.0,
		"forward_speed_mps": 0.0,
		"lateral_speed_mps": 0.0,
		"leeway_angle_rad": 0.0,
		"wetted_area_m2": 0.0,
	}
