class_name SailingPhysics
extends RefCounted

## Force model shared by the player and deterministic headless tests.

const STALL_ANGLE_RAD := deg_to_rad(19.0)
const DEEP_STALL_ANGLE_RAD := deg_to_rad(68.0)
const NO_GO_ANGLE_RAD := deg_to_rad(39.0)
const MAX_LIFT_COEFFICIENT := 1.28

static func aerodynamic_forces(
	apparent_wind: Vector3,
	true_wind: Vector3,
	board_forward: Vector3,
	sail_chord: Vector3,
	sail_area_m2: float = GameConfig.SAIL_AREA_M2,
	no_go_softening: float = 0.0
) -> Dictionary:
	var apparent := Vector3(apparent_wind.x, 0.0, apparent_wind.z)
	var forward := Vector3(board_forward.x, 0.0, board_forward.z).normalized()
	var chord := Vector3(sail_chord.x, 0.0, sail_chord.z).normalized()
	if apparent.length_squared() < 0.01 or forward.length_squared() < 0.5 or chord.length_squared() < 0.5:
		return _empty_aero()

	var flow := apparent.normalized() # Direction in which the air mass travels.
	var incoming := -flow
	var signed_alpha := chord.signed_angle_to(incoming, Vector3.UP)
	# A soft sail is symmetric; trim determines tack, not a privileged foil side.
	var alpha := minf(absf(wrapf(signed_alpha, -PI, PI)), PI - absf(wrapf(signed_alpha, -PI, PI)))
	alpha = clampf(alpha, 0.0, PI * 0.5)
	var coefficients := coefficient_curve(alpha)
	var projected_area := sail_area_m2 * (0.24 + 0.76 * absf(sin(alpha)))
	var dynamic_pressure := 0.5 * GameConfig.AIR_DENSITY * apparent.length_squared()
	var drag_direction := flow
	var lift_direction := Vector3.UP.cross(flow).normalized()
	if lift_direction.dot(chord) < 0.0:
		lift_direction = -lift_direction

	var drive_efficiency := no_go_efficiency(true_wind, forward, no_go_softening)
	var lift_force: Vector3 = lift_direction * dynamic_pressure * projected_area * float(coefficients.lift) * drive_efficiency
	var drag_force: Vector3 = drag_direction * dynamic_pressure * projected_area * float(coefficients.drag)
	return {
		"force": lift_force + drag_force,
		"lift_force": lift_force,
		"drag_force": drag_force,
		"angle_of_attack_rad": alpha,
		"lift_coefficient": coefficients.lift,
		"drag_coefficient": coefficients.drag,
		"projected_area_m2": projected_area,
		"dynamic_pressure_pa": dynamic_pressure,
		"no_go_efficiency": drive_efficiency,
		"stalled": alpha > STALL_ANGLE_RAD,
	}

static func coefficient_curve(angle_of_attack_rad: float) -> Dictionary:
	var alpha := clampf(absf(angle_of_attack_rad), 0.0, PI * 0.5)
	var lift := 0.0
	if alpha <= STALL_ANGLE_RAD:
		var normalized := alpha / STALL_ANGLE_RAD
		# Near-linear attached flow with a rounded maximum at sail stall.
		lift = MAX_LIFT_COEFFICIENT * sin(normalized * PI * 0.5)
	else:
		var stall_progress := clampf((alpha - STALL_ANGLE_RAD) / (DEEP_STALL_ANGLE_RAD - STALL_ANGLE_RAD), 0.0, 1.0)
		lift = lerpf(MAX_LIFT_COEFFICIENT, 0.34, smoothstep(0.0, 1.0, stall_progress))
		if alpha > DEEP_STALL_ANGLE_RAD:
			lift = lerpf(0.34, 0.06, (alpha - DEEP_STALL_ANGLE_RAD) / (PI * 0.5 - DEEP_STALL_ANGLE_RAD))
	var induced_drag := 0.075 * lift * lift
	var separation_drag := 1.05 * pow(clampf((alpha - STALL_ANGLE_RAD) / (PI * 0.5 - STALL_ANGLE_RAD), 0.0, 1.0), 1.45)
	return {"lift": lift, "drag": 0.055 + induced_drag + separation_drag}

static func no_go_efficiency(true_wind: Vector3, board_forward: Vector3, softening: float = 0.0) -> float:
	var wind_horizontal := Vector3(true_wind.x, 0.0, true_wind.z)
	var forward := Vector3(board_forward.x, 0.0, board_forward.z)
	if wind_horizontal.length_squared() < 0.01 or forward.length_squared() < 0.01:
		return 0.0
	var direction_to_wind := -wind_horizontal.normalized()
	var upwind_angle := acos(clampf(forward.normalized().dot(direction_to_wind), -1.0, 1.0))
	var physical := smoothstep(NO_GO_ANGLE_RAD, NO_GO_ANGLE_RAD + deg_to_rad(17.0), upwind_angle)
	# Accessible mode gives limited momentum assistance without erasing the no-go zone.
	var assisted_floor := clampf(softening, 0.0, 1.0) * 0.34
	return lerpf(assisted_floor, 1.0, physical)

static func hydrodynamic_forces(
	velocity: Vector3,
	board_forward: Vector3,
	planing_threshold_mps: float = GameConfig.PLANING_THRESHOLD_MPS,
	drag_scale: float = 1.0,
	lateral_resistance_scale: float = 1.0
) -> Dictionary:
	var horizontal_velocity := Vector3(velocity.x, 0.0, velocity.z)
	var forward := Vector3(board_forward.x, 0.0, board_forward.z).normalized()
	var right := Vector3.UP.cross(forward).normalized()
	var forward_speed := horizontal_velocity.dot(forward)
	var lateral_speed := horizontal_velocity.dot(right)
	var speed := horizontal_velocity.length()
	var planing := smoothstep(planing_threshold_mps - 1.1, planing_threshold_mps + 2.0, speed)
	# Wetted area falls as the board planes; form/spray drag remains at speed.
	var wetted_area := GameConfig.BOARD_PLANFORM_M2 * lerpf(0.52, 0.17, planing)
	var longitudinal_drag_n := 0.5 * GameConfig.WATER_DENSITY * wetted_area * GameConfig.HYDRO_DRAG_COEFFICIENT * forward_speed * absf(forward_speed)
	longitudinal_drag_n += 0.31 * speed * speed * signf(forward_speed)
	var lateral_force_n := lateral_speed * GameConfig.TOTAL_MASS_KG * GameConfig.LATERAL_RESISTANCE * lateral_resistance_scale
	return {
		"force": -forward * longitudinal_drag_n * drag_scale - right * lateral_force_n,
		"planing_factor": planing,
		"forward_speed_mps": forward_speed,
		"lateral_speed_mps": lateral_speed,
		"leeway_angle_rad": atan2(lateral_speed, maxf(absf(forward_speed), 0.1)),
		"wetted_area_m2": wetted_area,
	}

static func _empty_aero() -> Dictionary:
	return {
		"force": Vector3.ZERO,
		"lift_force": Vector3.ZERO,
		"drag_force": Vector3.ZERO,
		"angle_of_attack_rad": 0.0,
		"lift_coefficient": 0.0,
		"drag_coefficient": 0.0,
		"projected_area_m2": 0.0,
		"dynamic_pressure_pa": 0.0,
		"no_go_efficiency": 0.0,
		"stalled": false,
	}
