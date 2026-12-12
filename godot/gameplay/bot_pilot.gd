class_name BotPilot
extends RefCounted

## Sails one host bot through the same `RiderIntent` axes a player sends. It
## never moves the rider itself except for `unstick`'s last-resort restart.
##
## Every decision interval it picks a heading toward its destination: straight
## there on a reach or a run, close-hauled with tacks when the destination is
## upwind, bent around islands and kept inside the boundary reef. Inside an
## area to hold it reaches back and forth across the wind. Between decisions
## it steers toward that heading, turning through the wind (a tack) only at
## speed and between upwind headings, otherwise bearing away through downwind
## (a gybe). A bot stopped head to wind backs its sail out and steers the bow
## off, as a rider gets out of irons.
##
## Racing, most bots play the wind: on a beat they tack when a wind shift
## heads them or another sail's wind shadow slows them, and off the wind they
## head up out of a shadow. One bot in three ignores both.
##
## Bots are deliberately imperfect: they decide only every few tenths of a
## second, sail a little wide of the best close-hauled angle and wander a few
## degrees off their heading. All of it derives from the bot's index, the room
## clock and the rider's state, so a room replays identically.

const SailingDynamicsScript := preload("res://physics/sailing_dynamics.gd")

## Kit sent by bots. Accessible assists trim the sail and keep the board upright
## while the pilot handles steering.
const BOT_KIT := {"sailing_realism": Kit.Realism.ACCESSIBLE}

## Base seconds between heading decisions. Each bot adds an index-based offset.
const DECISION_SECONDS := 0.35
## Close-hauled angle off the true wind. Each bot adds 0-6 degrees. Accessible
## riders make peak upwind progress around 70-85 degrees off the wind and stall
## into irons below roughly 55 degrees, while downwind angles from 130 degrees
## to a dead run make similar progress, so bots sail straight at downwind goals.
const CLOSE_HAULED_RAD := deg_to_rad(72.0)
## A beating bot tacks once its destination is this far onto the other side.
const TACK_HYSTERESIS_RAD := deg_to_rad(20.0)
## Minimum time a bot holds a chosen tack before its destination may call it
## back to the other side, so it carries the tack through and builds speed
## instead of turning back mid-turn. Land or reef ahead still turns it at once.
const MIN_TACK_LEG_SECONDS := 6.0
## Minimum speed required to tack. Slower boards stall in irons and gybe instead.
const TACK_MIN_SPEED_MPS := 4.0
## Proportional yaw-error steering gain.
const STEER_GAIN := 1.0
## Default steering clamp during gentle heading corrections.
const MAX_STEER := 0.5
## A turn wider than this swings away from land or reef within TURN_HAZARD_M
## (boundary reef shelves begin roughly 13 m inside WORLD_RADIUS).
const WIDE_TURN_RAD := deg_to_rad(100.0)
## Distance to land or reef within which wide turns bias away from the hazard.
const TURN_HAZARD_M := 45.0
## Approximate inner radius of the boundary reef shelves.
const REEF_INNER_RADIUS_M := GameConfig.WORLD_RADIUS - 13.0
## Heading error beyond which a turn steers harder. Moderate extra lock carries
## tacks across the wind reliably without stalling or wiping out.
const HARD_TURN_RAD := deg_to_rad(60.0)
## Steering clamp used when yaw error exceeds HARD_TURN_RAD.
const HARD_TURN_STEER := 0.7
## Maximum yaw error allowed while firing boost.
const BOOST_YAW_ERROR_RAD := 0.25
## In a hold area, legs end this fraction of its radius either side of centre.
const HOLD_LEG_FRACTION := 0.6
## Lookahead horizon in seconds for island and reef clearance checks.
const LOOKAHEAD_SECONDS := 3.0
## Minimum island and reef lookahead distance in metres.
const MIN_LOOKAHEAD_M := 24.0
## Maximum island and reef lookahead distance in metres.
const MAX_LOOKAHEAD_M := 60.0
## Lookahead horizon in seconds when deciding whether to tack clear of hazards.
const TACK_LOOKAHEAD_SECONDS := 4.0
## Preferred clearance kept from an island's collision edge in metres.
const ISLAND_CLEARANCE_M := 7.0
## Minimum clearance from an island's collision edge when already close inshore.
const ISLAND_HARD_CLEARANCE_M := 2.5
## Maximum radius from arena centre bots aim toward, well inside the reef.
const BOUNDARY_RADIUS_M := GameConfig.WORLD_RADIUS - 30.0
## Sweep horizon in seconds when testing a collision body against nearby props.
const NEAR_SWEEP_SECONDS := 1.5
## Maximum sweep distance in metres when testing against nearby props.
const NEAR_SWEEP_MAX_M := 28.0
## Angular step in radians between candidate swept headings.
const NEAR_SWEEP_STEP_RAD := deg_to_rad(20.0)
## Angle off the wind inside which a slow board counts as in irons.
const IRONS_RAD := deg_to_rad(50.0)
## Speed below which a board pointing within IRONS_RAD counts as in irons.
const IRONS_SPEED_MPS := 2.0
## Angle off the wind required before ending irons recovery.
const IRONS_CLEAR_RAD := deg_to_rad(70.0)
## Duration without headway before unstick restarts the bot on a beam reach.
const STALL_SECONDS := 6.0
## Minimum forward speed in metres per second that counts as making headway.
const STALL_SPEED_MPS := 0.5
## Wind-shift header angle in degrees that prompts a beating bot to tack.
const HEADER_TACK_DEGREES := 5.0
## Wind-shadow speed deficit above which a bot tacks or heads up for clean air.
const DIRTY_AIR_DEFICIT := 0.12
## Upwind angle adjustment in radians when reaching out of a wind shadow.
const DIRTY_AIR_HEAD_UP_RAD := deg_to_rad(12.0)

var _index := 0
var _heading := NAN
var _next_decision_s := -INF
var _tack_side := 0.0
# Room clock time before which only land or reef may change `_tack_side`.
var _tack_held_until_s := -INF
# The island (index into GameConfig.ISLANDS) the bearing last bent round, or
# -1, and the side it passes it on (+1 left, -1 right). Kept while that
# island stays in the way, so a bot beating up the line through its centre
# does not swap sides and tack each time it crosses that line.
var _pass_island := -1
var _pass_side := 0.0
# Which way across the wind the current hold-area leg runs (0 outside one).
var _hold_leg := 0.0
# The yaw direction (+1/-1) a wide turn should take to stay clear of the
# nearest land or reef, or 0 with none near.
var _turn_away := 0.0
var _escaping_irons := false
# Set while a turn bears away round downwind because the board was too slow
# to tack. It holds until the rest of the turn no longer passes the wind
# either way, so speed picked up on the way does not flip the bot back into
# the tack it just failed.
var _bearing_away := false
var _stalled_seconds := 0.0
var _last_position := Vector3.INF


func _init(bot_index: int = 0) -> void:
	_index = bot_index


## Returns this tick's input command toward `destination`. A positive
## `hold_radius` marks an area to stay in (the Storm Crown zone, the water
## round the spawn): inside it the bot reaches back and forth across the wind.
## `clock_s` is the room clock.
func input_for(rider: RiderSim, destination: Vector3, hold_radius: float, clock_s: float) -> Dictionary:
	var body_transform: Transform3D = rider.body.global_transform
	var position := body_transform.origin
	var yaw := body_transform.basis.get_euler().y
	var velocity: Vector3 = rider.body.velocity
	var speed := Vector2(velocity.x, velocity.z).length()
	var upwind := upwind_yaw(rider.wind_field, position)
	if clock_s >= _next_decision_s:
		_next_decision_s = clock_s + DECISION_SECONDS + 0.05 * float(_index % 4)
		var field := rider.wind_field
		var swing := field.shift_degrees_at(field.simulation_time_seconds).y
		var shadow := field.shadow_deficit_at(position, field.simulation_time_seconds, rider.get_instance_id())
		_decide(position, yaw, speed, upwind, destination, hold_radius, clock_s, rider.is_wiped_out, swing, shadow)
		_heading = _swept_heading(rider.body, position, _heading, upwind, speed)
	if _escaping_irons:
		# Back the sail out and pivot the bow further off the side it already
		# points to so it clears irons faster than steering alone.
		var side := signf(wrapf(yaw - upwind, -PI, PI))
		_bearing_away = false
		return {"steer": -side if side != 0.0 else 1.0, "sail": 1.0, "boost": false, "kit": BOT_KIT}
	var yaw_error := turn_toward(yaw, _heading, upwind, 0.0 if _bearing_away else speed)
	# More than half a turn means it goes the long way round, avoiding the wind.
	_bearing_away = absf(yaw_error) > PI
	if absf(yaw_error) > WIDE_TURN_RAD and _turn_away != 0.0 and signf(yaw_error) != _turn_away and not _crosses_wind(yaw, yaw_error, upwind):
		# Bearing away round a wide turn sweeps a big arc. Swing it away from
		# nearby land or reef instead, unless that way is a tack too slow to
		# carry through the wind.
		var away := yaw_error - signf(yaw_error) * TAU
		if speed >= TACK_MIN_SPEED_MPS or not _crosses_wind(yaw, away, upwind):
			yaw_error = away
	var max_steer := HARD_TURN_STEER if absf(yaw_error) > HARD_TURN_RAD else MAX_STEER
	return {
		# Positive steer pivots the board right, which lowers yaw.
		"steer": clampf(-yaw_error * STEER_GAIN, -max_steer, max_steer),
		"sail": 0.0,
		"boost": sin(clock_s * 0.43 + float(_index)) > 0.75 and absf(yaw_error) < BOOST_YAW_ERROR_RAD,
		"kit": BOT_KIT,
	}


## Returns whether this bot plays wind shifts and shadows. One in three does not.
func plays_the_wind() -> bool:
	return _index % 3 != 2


## Restarts a riding bot on a beam reach where it is after STALL_SECONDS with
## no headway. Returns true when it did.
func unstick(rider: RiderSim, delta: float) -> bool:
	var body_transform: Transform3D = rider.body.global_transform
	# Headway is measured from how far the board actually moved, so a bot
	# pinned against a pillar while its sail still drives counts as stalled.
	var moved := body_transform.origin - _last_position if _last_position.is_finite() else (rider.body.velocity as Vector3) * delta
	_last_position = body_transform.origin
	var headway := moved.dot(-body_transform.basis.z) / maxf(delta, 0.001)
	_stalled_seconds = 0.0 if rider.is_wiped_out or headway >= STALL_SPEED_MPS else _stalled_seconds + delta
	if _stalled_seconds < STALL_SECONDS:
		return false
	_stalled_seconds = 0.0
	_escaping_irons = false
	var yaw := body_transform.basis.get_euler().y
	var upwind := upwind_yaw(rider.wind_field, body_transform.origin)
	if not is_nan(upwind):
		var side := signf(wrapf(yaw - upwind, -PI, PI))
		yaw = upwind + (side if side != 0.0 else 1.0) * PI * 0.5
	rider.spawn_transform = Transform3D(Basis(Vector3.UP, yaw), body_transform.origin)
	rider.reset_to_spawn()
	return true


## The heading that points straight into the true wind, or NAN in a calm.
static func upwind_yaw(wind_field: WindField, position: Vector3) -> float:
	var true_wind := SailingDynamicsScript.resolve_true_wind(wind_field.sample_at(position, wind_field.simulation_time_seconds))
	if Vector2(true_wind.x, true_wind.z).length_squared() <= 0.01:
		return NAN
	# Heading into the wind faces opposite to where it blows.
	return atan2(true_wind.x, true_wind.z)


## The signed yaw change to steer from `yaw` to `heading`. The shorter way
## round passes through the wind only for a tack: between two upwind headings
## and at speed. Otherwise the bot goes the long way, bearing away (a gybe).
static func turn_toward(yaw: float, heading: float, upwind: float, speed: float) -> float:
	var error := wrapf(heading - yaw, -PI, PI)
	if is_nan(upwind) or is_nan(heading):
		return 0.0 if is_nan(heading) else error
	var from := wrapf(yaw - upwind, -PI, PI)
	var to := wrapf(heading - upwind, -PI, PI)
	var is_tack := absf(from) < PI * 0.5 + 0.2 and absf(to) < PI * 0.5 + 0.2 and speed >= TACK_MIN_SPEED_MPS
	if _crosses_wind(yaw, error, upwind) and not is_tack:
		error -= signf(error) * TAU
	return error


# Whether turning by `turn` radians from `yaw` passes head to wind.
static func _crosses_wind(yaw: float, turn: float, upwind: float) -> bool:
	var from := wrapf(yaw - upwind, -PI, PI)
	# How far the turn must go, in its own direction, to face the wind.
	var to_wind := (-from if from < 0.0 else TAU - from) if turn > 0.0 else (from if from > 0.0 else TAU + from)
	return absf(turn) >= to_wind


# `swing_degrees` is the wind shift off its mean (positive veered) and
# `shadow` how much slower other sails' wind shadows make the bot's air.
func _decide(position: Vector3, yaw: float, speed: float, upwind: float, destination: Vector3, hold_radius: float, clock_s: float, wiped_out: bool, swing_degrees := 0.0, shadow := 0.0) -> void:
	var off_wind := absf(wrapf(yaw - upwind, -PI, PI)) if not is_nan(upwind) else PI
	if wiped_out:
		_escaping_irons = false
	elif _escaping_irons:
		_escaping_irons = off_wind < IRONS_CLEAR_RAD
	else:
		_escaping_irons = off_wind < IRONS_RAD and speed < IRONS_SPEED_MPS
	var aim := _aim_point(position, destination, hold_radius, upwind)
	var flat := Vector2(aim.x - position.x, aim.z - position.z)
	var bearing := atan2(-flat.x, -flat.y) if flat.length_squared() > 0.01 else yaw
	var lookahead := clampf(speed * LOOKAHEAD_SECONDS, MIN_LOOKAHEAD_M, MAX_LOOKAHEAD_M)
	bearing = _clear_bearing(position, bearing, minf(flat.length(), lookahead), aim)
	var heading := bearing
	if not is_nan(upwind):
		var close_hauled := CLOSE_HAULED_RAD + deg_to_rad(3.0) * float(_index % 3)
		var bearing_off := wrapf(bearing - upwind, -PI, PI)
		if absf(bearing_off) < close_hauled:
			var current_side := signf(wrapf(yaw - upwind, -PI, PI))
			if _tack_side == 0.0:
				_tack_side = current_side if current_side != 0.0 else 1.0
			if signf(bearing_off) != _tack_side and absf(bearing_off) > TACK_HYSTERESIS_RAD and clock_s >= _tack_held_until_s:
				_tack_side = -_tack_side
				_tack_held_until_s = clock_s + MIN_TACK_LEG_SECONDS
			elif plays_the_wind() and clock_s >= _tack_held_until_s and speed >= TACK_MIN_SPEED_MPS:
				# Starboard tack (+1) sails left of the wind, so a veer lifts it
				# by about the veer and heads port tack as much.
				var headed := _tack_side * swing_degrees < -HEADER_TACK_DEGREES
				if headed or shadow > DIRTY_AIR_DEFICIT:
					_tack_side = -_tack_side
					_tack_held_until_s = clock_s + MIN_TACK_LEG_SECONDS
			# Take the other tack early when this one sails into land or reef,
			# leaving room for the tack itself: the board carries on ~15-20 m
			# while it swings through the wind.
			var tack_reach := clampf(speed * TACK_LOOKAHEAD_SECONDS + 20.0, MIN_LOOKAHEAD_M, 90.0)
			var blocked := _blocked_distance(position, upwind + _tack_side * close_hauled, tack_reach)
			if blocked < tack_reach and _blocked_distance(position, upwind - _tack_side * close_hauled, tack_reach) > blocked:
				_tack_side = -_tack_side
				_tack_held_until_s = clock_s + MIN_TACK_LEG_SECONDS
			heading = upwind + _tack_side * close_hauled
		else:
			_tack_side = 0.0
			var off := wrapf(heading - upwind, -PI, PI)
			if plays_the_wind() and shadow > DIRTY_AIR_DEFICIT and absf(off) > close_hauled + DIRTY_AIR_HEAD_UP_RAD:
				# Heading up puts the bot to windward of the sail shading it.
				heading -= signf(off) * DIRTY_AIR_HEAD_UP_RAD
	_turn_away = _turn_away_side(position, yaw)
	# Wander a few degrees, as a rider never holds a heading exactly.
	_heading = wrapf(heading + deg_to_rad(4.0) * sin(clock_s * 0.7 + float(_index) * 1.9), -PI, PI)


# Sweeps the rider's collision body along `heading` with the engine's
# `test_move` and, if that hits anything (a gate pillar, a ramp), returns the
# nearest clear heading up to 60 degrees either side that is not into the wind.
# Without a collision body there is nothing to hit, so `heading` stands.
func _swept_heading(body: Object, position: Vector3, heading: float, upwind: float, speed: float) -> float:
	if not body is PhysicsBody3D or is_nan(heading):
		return heading
	var physics_body := body as PhysicsBody3D
	var reach := clampf(speed * NEAR_SWEEP_SECONDS, 4.0, NEAR_SWEEP_MAX_M)
	for step in 7:
		# 0, +20 deg, -20 deg, +40 deg, ... preferring the side this bot leans to.
		var offset := float((step + 1) / 2) * NEAR_SWEEP_STEP_RAD * (1.0 if (step + _index) % 2 == 0 else -1.0)
		var candidate := wrapf(heading + offset, -PI, PI)
		if step > 0 and not is_nan(upwind) and absf(wrapf(candidate - upwind, -PI, PI)) < IRONS_RAD:
			continue
		var from := Transform3D(Basis(Vector3.UP, candidate), position)
		if not physics_body.test_move(from, Vector3(-sin(candidate), 0.0, -cos(candidate)) * reach):
			return candidate
	return heading


# The destination, kept inside the reef. Inside a hold area the bot reaches
# back and forth across the wind through the centre, as a freerider does,
# turning at each end of a leg rather than circling (which would need a tack
# and a gybe every lap).
func _aim_point(position: Vector3, destination: Vector3, hold_radius: float, upwind: float) -> Vector3:
	var leg := hold_radius * HOLD_LEG_FRACTION
	var centre := Vector2(destination.x, destination.z)
	if centre.length() > BOUNDARY_RADIUS_M - leg:
		centre = centre.normalized() * (BOUNDARY_RADIUS_M - leg)
	var from_centre := Vector2(position.x, position.z) - centre
	if hold_radius <= 0.0 or is_nan(upwind) or from_centre.length() > hold_radius * 0.8:
		return Vector3(centre.x, destination.y, centre.y)
	# Across the wind: perpendicular to the upwind heading's direction.
	var across := Vector2(-cos(upwind), sin(upwind))
	if _hold_leg == 0.0:
		_hold_leg = 1.0 if from_centre.dot(across) <= 0.0 else -1.0
	elif from_centre.dot(across) * _hold_leg > leg * 0.8:
		_hold_leg = -_hold_leg
	var end := centre + across * leg * _hold_leg
	# A leg never ends close inshore (a drifting zone can reach an islet).
	# The bot crosses the centre instead and takes the other leg.
	return Vector3(end.x, destination.y, end.y) if float(_nearest_hazard(end).gap) > ISLAND_CLEARANCE_M * 2.0 else Vector3(centre.x, destination.y, centre.y)


# Bends `bearing` around the first island it would sail into within `reach`
# metres, onto the tangent on the side it already passes (or, for the island
# it last bent round, the side it chose then). Closer than the island's hard
# clearance it heads straight away from the island.
func _clear_bearing(position: Vector3, bearing: float, reach: float, aim: Vector3) -> float:
	var origin := Vector2(position.x, position.z)
	var direction := Vector2(-sin(bearing), -cos(bearing))
	var nearest := INF
	var result := bearing
	var passing := -1
	var kept_side := _pass_side
	for index in GameConfig.ISLANDS.size():
		var island: Array = GameConfig.ISLANDS[index]
		var centre := Vector2((island[1] as Vector3).x, (island[1] as Vector3).z)
		var to_centre := centre - origin
		var distance := to_centre.length()
		var radius := _island_radius(island, distance, centre.distance_to(Vector2(aim.x, aim.z)))
		if distance <= radius:
			return atan2(to_centre.x, to_centre.y)
		var along := to_centre.dot(direction)
		if along <= 0.0 or along - sqrt(maxf(radius * radius - (distance * distance - along * along), 0.0)) > reach:
			continue
		if absf(direction.cross(to_centre)) >= radius or distance >= nearest:
			continue
		nearest = distance
		var centre_bearing := atan2(-to_centre.x, -to_centre.y)
		# cross > 0: the island lies to the right, so pass it on the left
		# (higher yaw), and the reverse.
		var side := 1.0 if direction.cross(to_centre) > 0.0 else -1.0
		if index == _pass_island:
			side = kept_side
		passing = index
		_pass_side = side
		result = centre_bearing + side * asin(radius / distance)
	_pass_island = passing
	return result


# +1 to turn left (raising yaw) or -1 to turn right, away from the nearest
# island edge or reef shelf within TURN_HAZARD_M, or 0 when none is that near.
static func _turn_away_side(position: Vector3, yaw: float) -> float:
	var origin := Vector2(position.x, position.z)
	var hazard := _nearest_hazard(origin)
	var toward := hazard.toward as Vector2
	if float(hazard.gap) > TURN_HAZARD_M or toward.length_squared() < 0.01:
		return 0.0
	# cross > 0: the hazard lies to the right, so turn left.
	return 1.0 if Vector2(-sin(yaw), -cos(yaw)).cross(toward) > 0.0 else -1.0


# The nearest island edge or the reef shelves: {"gap": metres of water,
# "toward": XZ direction from `origin` to it}.
static func _nearest_hazard(origin: Vector2) -> Dictionary:
	var nearest := REEF_INNER_RADIUS_M - origin.length()
	var toward := origin
	for island in GameConfig.ISLANDS:
		var centre := Vector2((island[1] as Vector3).x, (island[1] as Vector3).z)
		var gap := origin.distance_to(centre) - float(island[2]) * 0.88
		if gap < nearest:
			nearest = gap
			toward = centre - origin
	return {"gap": nearest, "toward": toward}


# Metres along `heading` to the first island clearance or the reef boundary,
# or INF when the next `reach` metres are clear.
static func _blocked_distance(position: Vector3, heading: float, reach: float) -> float:
	var origin := Vector2(position.x, position.z)
	var direction := Vector2(-sin(heading), -cos(heading))
	var blocked := INF
	if (origin + direction * reach).length() > BOUNDARY_RADIUS_M and direction.dot(origin) > 0.0:
		blocked = maxf(BOUNDARY_RADIUS_M - origin.length(), 0.0)
	for island in GameConfig.ISLANDS:
		var centre := Vector2((island[1] as Vector3).x, (island[1] as Vector3).z)
		var to_centre := centre - origin
		var radius := _island_radius(island, to_centre.length(), INF)
		var along := to_centre.dot(direction)
		var miss_squared := to_centre.length_squared() - along * along
		if along <= 0.0 or miss_squared >= radius * radius:
			continue
		var entry := along - sqrt(radius * radius - miss_squared)
		if entry <= reach:
			blocked = minf(blocked, maxf(entry, 0.0))
	return blocked


# How wide a bot passes an island: its collision radius (WorldBuilder: 0.88
# of its waterline radius) plus ISLAND_CLEARANCE_M, narrowed to just inside
# the bot's own distance (`from_bot`, so it skirts rather than flees when it
# is already closer) and the aim point's (`from_aim`, so a gate set close
# inshore stays reachable), but never below ISLAND_HARD_CLEARANCE_M.
static func _island_radius(island: Array, from_bot: float, from_aim: float) -> float:
	var collision := float(island[2]) * 0.88
	return maxf(minf(collision + ISLAND_CLEARANCE_M, minf(from_bot - 0.5, from_aim - 1.0)), collision + ISLAND_HARD_CLEARANCE_M)
