extends Node

## Event seam between the simulation, presentation, and HUD. Telemetry publishers
## cross this seam through publish_telemetry(); consumers receive one canonical,
## detached observation whose names, units, defaults, and shared derivations live
## here rather than in each caller. The local rider publishes at
## WindSurfer.TELEMETRY_HZ, not every physics tick; moments that need tick
## accuracy travel as their own signals below.

const TELEMETRY_SCHEMA_VERSION := 1
const KNOTS_PER_MPS := 1.943844

const NUMERIC_TELEMETRY_KEYS: Array[StringName] = [
	&"sail_trim_degrees",
	&"sail_rotation_degrees",
	&"sail_area_m2",
	&"sail_force_n",
	&"lateral_sail_force_n",
	&"sail_heel_moment_nm",
	&"rider_righting_moment_nm",
	&"board_restoring_moment_nm",
	&"yaw_moment_nm",
	&"fin_load_n",
	&"rider_lean_ratio",
	&"rig_overload_ratio",
	&"roll_rate_rps",
	&"yaw_rate_rps",
	&"angle_of_attack_degrees",
	&"lift_coefficient",
	&"drag_coefficient",
	&"no_go_efficiency",
	&"leeway_degrees",
	&"boost_charge",
	&"maneuver_progress",
	&"wipeout_sail_force_n",
	&"trick_flow",
	&"grind_balance",
	&"wind_shift_degrees",
	&"wind_shadow",
	&"sail_spill",
	&"harness_load",
	&"foil_height",
]

const INTEGER_TELEMETRY_KEYS: Array[StringName] = [
	&"trick_score",
	&"trick_pending",
	&"trick_combo",
]

const BOOLEAN_TELEMETRY_KEYS: Array[StringName] = [
	&"stalled",
	&"airborne",
	&"wiped_out",
	&"grinding",
	&"hooked_in",
	&"foil_board",
	&"foiling",
]

const STRING_TELEMETRY_KEYS: Array[StringName] = [
	&"tack",
	&"maneuver",
	## The change of sides round the mast, such as "tack · carry"; empty while sailing.
	&"maneuver_phase",
	&"recovery_phase",
	&"trick_label",
	&"wind_shift_pattern",
	&"board_name",
]

signal telemetry_updated(data: Dictionary)
signal gust_arrived(strength: float, direction: Vector3)
## The local rider got onto (true) or dropped off (false) the plane.
signal planing_changed(is_planing: bool)
## A pumping pull began; strength 0..1 is how far the rig was reached out.
signal sail_pumped(strength: float)
## The local rider hooked into (true) or out of (false) the harness lines.
signal harness_hooked(hooked: bool)
## The local rider's foil wing broke the surface and lost its lift.
signal foil_breached()
signal maneuver_started(kind: String, from_tack: String)
signal maneuver_completed(kind: String, to_tack: String)
## A tack or gybe ended without the board reaching the new tack: it never
## crossed the wind in time, or crossed and fell back.
signal maneuver_cancelled(kind: String, from_tack: String)
signal wipeout_started(reason: String, sail_force_n: float)
signal recovery_phase_changed(phase: String)
## The automatic Recovery finished: the rider climbed back aboard and sails
## on. A reset (R, an activity restart) ends a Recovery without completing it,
## so it never emits this.
signal recovery_completed()
signal jump_started()
signal water_impact(closing_speed_mps: float)
signal landing_scored(label: String, score: int)
signal trick_state_updated(data: Dictionary)
signal trick_landed(label: String, score: int, combo_count: int, total_score: int)
signal trick_bailed(reason: String, lost_score: int)
signal grind_started(label: String)
signal grind_ended(label: String, score: int)
signal signature_trick_started(label: String)
signal course_updated(data: Dictionary)
signal gate_cleared(gate_index: int, gate_count: int, split_seconds: float)
signal lap_completed(lap_number: int, lap_seconds: float, best_seconds: float, is_personal_best: bool)
signal style_applied(snapshot: Dictionary)
signal run_reset()
## The running Skill trial's clock and status (SkillTrialDirector).
signal skill_trial_updated(data: Dictionary)

## The only telemetry publishing interface. Input facts may use legacy names;
## the observation always uses the canonical schema below. It is built fresh
## from value types, so it never shares state with the caller's Dictionary, and
## it is read-only, so every listener and the caller can share this one copy.
func publish_telemetry(facts: Dictionary) -> Dictionary:
	var observation := _canonical_telemetry(facts)
	observation.make_read_only()
	telemetry_updated.emit(observation)
	return observation


func _canonical_telemetry(facts: Dictionary) -> Dictionary:
	var speed_mps := maxf(_number(facts, [&"speed_mps", &"board_speed_mps", &"speed"]), 0.0)
	var true_wind_vector := _vector(facts, [&"true_wind_vector", &"wind_vector", &"wind_velocity"])
	var true_wind_mps := maxf(_number(
		facts,
		[&"true_wind_mps", &"wind_speed_mps", &"wind_speed"],
		true_wind_vector.length()
	), 0.0)
	var base_wind_vector := _vector(facts, [&"base_wind_vector", &"base_wind_velocity"])
	var base_wind_mps := maxf(_number(
		facts,
		[&"base_wind_mps", &"base_wind_speed_mps"],
		base_wind_vector.length()
	), 0.0)
	var heading_radians := _heading_radians(facts)
	var board_forward := Vector3(-sin(heading_radians), 0.0, -cos(heading_radians))
	var apparent_keys: Array[StringName] = [&"apparent_wind_vector", &"apparent_wind_velocity"]
	var apparent_wind_vector := _vector(facts, apparent_keys)
	if not _has_any(facts, apparent_keys):
		apparent_wind_vector = true_wind_vector - board_forward * speed_mps
	var apparent_wind_mps := maxf(_number(
		facts,
		[&"apparent_wind_mps", &"apparent_wind_speed_mps", &"apparent_wind_speed"],
		apparent_wind_vector.length()
	), 0.0)
	var point_of_sail := _string(facts, [&"point_of_sail", &"sailing_point", &"point"])
	if point_of_sail.is_empty():
		point_of_sail = _derive_point_of_sail(board_forward, true_wind_vector)
	var planing_factor := clampf(_number(
		facts,
		[&"planing_factor", &"planing_ratio", &"flow_ratio", &"flow"]
	), 0.0, 1.0)
	var sail_trim := clampf(_number(facts, [&"sail_trim", &"trim", &"trim_ratio"]), 0.0, 1.0)
	var drive_force_n := maxf(_number(facts, [&"drive_force_n", &"sail_drive_n", &"drive"]), 0.0)
	var heel_degrees := _number(facts, [&"heel_degrees", &"heel_deg", &"heel"])
	var gust_factor := clampf(_number(facts, [&"gust_factor", &"gust", &"gust_strength"]), 0.0, 1.0)
	var activity := clampf(speed_mps / 20.0, 0.0, 1.0)
	if _boolean(facts, [&"airborne"]):
		activity = maxf(activity, 0.72)
	if _boolean(facts, [&"grinding"]):
		activity = maxf(activity, 0.82)

	var observation := {
		"schema_version": TELEMETRY_SCHEMA_VERSION,
		"speed_mps": speed_mps,
		"speed_knots": speed_mps * KNOTS_PER_MPS,
		"true_wind_vector": true_wind_vector,
		"true_wind_mps": true_wind_mps,
		"true_wind_knots": true_wind_mps * KNOTS_PER_MPS,
		"base_wind_vector": base_wind_vector,
		"base_wind_mps": base_wind_mps,
		"base_wind_knots": base_wind_mps * KNOTS_PER_MPS,
		"gust_velocity": _vector(facts, [&"gust_velocity"]),
		"turbulence_velocity": _vector(facts, [&"turbulence_velocity"]),
		"gust_factor": gust_factor,
		"dynamic_pressure_pa": maxf(_number(facts, [&"dynamic_pressure_pa"]), 0.0),
		"apparent_wind_vector": apparent_wind_vector,
		"apparent_wind_mps": apparent_wind_mps,
		"apparent_wind_knots": apparent_wind_mps * KNOTS_PER_MPS,
		"heading_radians": heading_radians,
		"heading_degrees": wrapf(rad_to_deg(heading_radians), 0.0, 360.0),
		"sail_trim": sail_trim,
		"drive_force_n": drive_force_n,
		"heel_degrees": heel_degrees,
		"planing_factor": planing_factor,
		"point_of_sail": point_of_sail,
		"weather_activity": activity,
	}
	for key in NUMERIC_TELEMETRY_KEYS:
		observation[String(key)] = _number(facts, [key])
	for key in INTEGER_TELEMETRY_KEYS:
		observation[String(key)] = int(_number(facts, [key]))
	for key in BOOLEAN_TELEMETRY_KEYS:
		observation[String(key)] = _boolean(facts, [key])
	for key in STRING_TELEMETRY_KEYS:
		observation[String(key)] = _string(facts, [key])
	if String(observation.maneuver).is_empty():
		observation.maneuver = String(observation.tack)
	return observation


func _heading_radians(facts: Dictionary) -> float:
	if facts.has(&"heading_radians") or facts.has(&"heading") or facts.has(&"yaw"):
		return wrapf(_number(facts, [&"heading_radians", &"heading", &"yaw"]), -PI, PI)
	return wrapf(deg_to_rad(_number(facts, [&"heading_degrees"])), -PI, PI)


func _derive_point_of_sail(board_forward: Vector3, wind_velocity: Vector3) -> String:
	if wind_velocity.length_squared() < 0.001:
		return "—"
	var incoming := -wind_velocity.normalized()
	var angle := rad_to_deg(absf(board_forward.signed_angle_to(incoming, Vector3.UP)))
	if angle < 35.0:
		return "no-go / luffing"
	if angle < 60.0:
		return "close-hauled"
	if angle < 112.0:
		return "beam reach"
	if angle < 155.0:
		return "broad reach"
	return "running"


func _number(data: Dictionary, keys: Array, fallback := 0.0) -> float:
	for key in keys:
		if not data.has(key):
			continue
		var candidate: Variant = data[key]
		if candidate is float or candidate is int:
			var value := float(candidate)
			if not is_nan(value) and not is_inf(value):
				return value
	return fallback


func _vector(data: Dictionary, keys: Array) -> Vector3:
	for key in keys:
		if data.has(key) and data[key] is Vector3:
			return data[key] as Vector3
	return Vector3.ZERO


func _boolean(data: Dictionary, keys: Array) -> bool:
	for key in keys:
		if data.has(key):
			return bool(data[key])
	return false


func _string(data: Dictionary, keys: Array) -> String:
	for key in keys:
		if data.has(key):
			return str(data[key])
	return ""


func _has_any(data: Dictionary, keys: Array) -> bool:
	for key in keys:
		if data.has(key):
			return true
	return false
