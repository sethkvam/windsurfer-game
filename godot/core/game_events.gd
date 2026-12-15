extends Node

## Event bus between simulation, presentation, audio, and UI. Telemetry
## publishers emit through publish_telemetry() so consumers receive one
## canonical, read-only observation whose names, units, defaults, and shared
## derivations live here. The local rider publishes at WindSurfer.TELEMETRY_HZ,
## while moments that need tick accuracy emit their own signals below.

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
	# The sheet angle trim assistance steers to (RiderSim.trim_target_rad).
	&"sail_trim_target_degrees",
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
	# Weapons are live for the local rider (LocalInputSource, from the room's phase).
	&"combat_live",
]

const STRING_TELEMETRY_KEYS: Array[StringName] = [
	&"tack",
	&"maneuver",
	# Active change of sides round the mast, such as "tack · carry", or empty while sailing.
	&"maneuver_phase",
	&"recovery_phase",
	&"trick_label",
	&"wind_shift_pattern",
	&"board_name",
	# A SailTrim.STATE_NAMES entry: "in trim", "luffing", "stalled", or empty
	# when trim cannot be judged.
	&"sail_trim_state",
]

## Emitted with a canonical, read-only telemetry observation snapshot.
signal telemetry_updated(data: Dictionary)
## Emitted when a notable wind gust reaches the local rider.
signal gust_arrived(strength: float, direction: Vector3)
## Emitted when the local rider gets onto (true) or drops off (false) the plane.
signal planing_changed(is_planing: bool)
## Emitted when a sail pump pull begins. Strength in 0..1 reflects reach depth.
signal sail_pumped(strength: float)
## Emitted when the local rider hooks into (true) or out of (false) the harness lines.
signal harness_hooked(hooked: bool)
## Emitted when the local rider's hydrofoil wing breaks the water surface and loses lift.
signal foil_breached()
## Emitted when a tack or gybe begins from the given tack.
signal maneuver_started(kind: String, from_tack: String)
## Emitted when a tack or gybe finishes on the target tack.
signal maneuver_completed(kind: String, to_tack: String)
## Emitted when a tack or gybe ends without reaching the new tack.
signal maneuver_cancelled(kind: String, from_tack: String)
## Emitted when the local rider wipes out with the cause and peak sail force.
signal wipeout_started(reason: String, sail_force_n: float)
## Emitted when automatic Recovery transitions to a new phase.
signal recovery_phase_changed(phase: String)
## Emitted when automatic Recovery finishes and the rider climbs back aboard.
## Manual resets and activity restarts end Recovery without emitting this signal.
signal recovery_completed()
## Emitted when the local rider launches into a jump or pops off a rail.
signal jump_started()
## Emitted when the board touches down on water with its closing speed in m/s.
signal water_impact(closing_speed_mps: float)
## Emitted when a landing scores points with its display label.
signal landing_scored(label: String, score: int)
## Emitted when live freestyle state changes (pending score, combo, or rail balance).
signal trick_state_updated(data: Dictionary)
## Emitted when a trick or combo banks cleanly on water landing.
signal trick_landed(label: String, score: int, combo_count: int, total_score: int)
## Emitted when a freestyle bail discards unbanked points.
signal trick_bailed(reason: String, lost_score: int)
## Emitted when the board locks onto a grind rail.
signal grind_started(label: String)
## Emitted when the board leaves a grind rail with its pending rail score.
signal grind_ended(label: String, score: int)
## Emitted when the full-flow signature trick begins.
signal signature_trick_started(label: String)
## Emitted when active course progress, timer, or next gate data updates.
signal course_updated(data: Dictionary)
## Emitted when the local rider clears an ordered course gate.
signal gate_cleared(gate_index: int, gate_count: int, split_seconds: float)
## Emitted when the local rider finishes a full course lap.
signal lap_completed(lap_number: int, lap_seconds: float, best_seconds: float, is_personal_best: bool)
## Emitted after StyleDirector finishes applying a settings snapshot to the scene.
signal style_applied(snapshot: Dictionary)
## Emitted when the board resets to the launch point or restarts a run.
signal run_reset()
## Emitted with the running Skill trial's clock and status.
signal skill_trial_updated(data: Dictionary)
## Emitted when the running Freeride session's distance or session time moves
## on, with its FreerideSession summary and `active` (false once it ends).
signal freeride_session_updated(data: Dictionary)

## Normalizes raw simulation facts into the canonical telemetry schema, marks the
## resulting Dictionary read-only, emits telemetry_updated, and returns it.
## Input facts may use legacy keys, and the returned copy never shares state with facts.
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
		[&"true_wind_mps", &"wind_speed"],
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
	if not apparent_keys.any(func(key: StringName) -> bool: return facts.has(key)):
		apparent_wind_vector = true_wind_vector - board_forward * speed_mps
	var apparent_wind_mps := maxf(_number(
		facts,
		[&"apparent_wind_mps", &"apparent_wind_speed"],
		apparent_wind_vector.length()
	), 0.0)
	var point_of_sail := _string(facts, [&"point_of_sail", &"point"])
	if point_of_sail.is_empty():
		point_of_sail = _derive_point_of_sail(board_forward, true_wind_vector)
	var planing_factor := clampf(_number(
		facts,
		[&"planing_factor", &"planing_ratio", &"flow"]
	), 0.0, 1.0)
	var sail_trim := clampf(_number(facts, [&"sail_trim", &"trim", &"trim_ratio"]), 0.0, 1.0)
	var drive_force_n := maxf(_number(facts, [&"drive_force_n", &"sail_drive_n", &"drive"]), 0.0)
	var heel_degrees := _number(facts, [&"heel_degrees", &"heel_deg", &"heel"])
	var gust_factor := clampf(_number(facts, [&"gust_factor", &"gust", &"gust_strength"]), 0.0, 1.0)
	var activity := clampf(speed_mps / 20.0, 0.0, 1.0)
	if bool(facts.get(&"airborne", false)):
		activity = maxf(activity, 0.72)
	if bool(facts.get(&"grinding", false)):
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
		"gust_velocity": _vector_at(facts, &"gust_velocity"),
		"turbulence_velocity": _vector_at(facts, &"turbulence_velocity"),
		"gust_factor": gust_factor,
		"dynamic_pressure_pa": maxf(_number_at(facts, &"dynamic_pressure_pa"), 0.0),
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
		observation[String(key)] = _number_at(facts, key)
	for key in INTEGER_TELEMETRY_KEYS:
		observation[String(key)] = int(_number_at(facts, key))
	for key in BOOLEAN_TELEMETRY_KEYS:
		observation[String(key)] = bool(facts.get(key, false))
	for key in STRING_TELEMETRY_KEYS:
		observation[String(key)] = str(facts.get(key, ""))
	if String(observation.maneuver).is_empty():
		observation.maneuver = String(observation.tack)
	return observation


func _heading_radians(facts: Dictionary) -> float:
	if facts.has(&"heading_radians") or facts.has(&"heading") or facts.has(&"yaw"):
		return wrapf(_number(facts, [&"heading_radians", &"heading", &"yaw"]), -PI, PI)
	return wrapf(deg_to_rad(_number_at(facts, &"heading_degrees")), -PI, PI)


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


func _number_at(data: Dictionary, key: StringName, fallback := 0.0) -> float:
	if data.has(key):
		var candidate: Variant = data[key]
		if candidate is float or candidate is int:
			var value := float(candidate)
			if is_finite(value):
				return value
	return fallback


func _number(data: Dictionary, keys: Array, fallback := 0.0) -> float:
	for key in keys:
		if not data.has(key):
			continue
		var candidate: Variant = data[key]
		if candidate is float or candidate is int:
			var value := float(candidate)
			if is_finite(value):
				return value
	return fallback


func _vector_at(data: Dictionary, key: StringName) -> Vector3:
	if data.has(key) and data[key] is Vector3:
		return data[key] as Vector3
	return Vector3.ZERO


func _vector(data: Dictionary, keys: Array) -> Vector3:
	for key in keys:
		if data.has(key) and data[key] is Vector3:
			return data[key] as Vector3
	return Vector3.ZERO


func _string(data: Dictionary, keys: Array) -> String:
	for key in keys:
		if data.has(key):
			return str(data[key])
	return ""
