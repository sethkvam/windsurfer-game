class_name Hydrofoil
extends RefCounted

## The hydrofoil board's wing under the water and how high it flies. RiderSim
## steps it every tick on a foil board. The ride height it returns lifts the
## board off the surface, and while flying SailingDynamics swaps the hull's
## drag for the foil's.
##
## Lift is a share of the rider's weight: (speed / TAKEOFF_MPS)² times
## (1 + trim). Trim is the wing's angle of attack in those units: +1 doubles
## the lift, -1 cancels it. The tail wing passively trims the foil toward level
## flight (the trim where lift equals weight at this speed), but only over
## TRIM_SETTLE_SECONDS, so speeding up in a gust makes it climb and slowing in
## a lull makes it sink. The rider's feet change the lift: back foot to lift
## the nose (Q, +1), front foot to press it down (E, -1), at RIDER_LIFT_RATE of
## the rider's weight per second at any speed. Lift above weight climbs, below
## it sinks, and the mast bottoms out on the hull at zero.
##
## Ride height is the skill. Climb past BREACH_HEIGHT_M and the wing breaks the
## surface: it ventilates and keeps only VENTED_LIFT until the board is back
## down to VENT_RECOVER_HEIGHT_M, so it lands hard on its hull and, at speed,
## crashes. Realism assists hold a
## cruising height for the rider, and trim against gusts sooner than the tail
## wing would: fully in Accessible, partly in Balanced, barely in Simulation.

const TAKEOFF_MPS := 4.6
const MAX_TRIM := 0.6
const MIN_TRIM := -0.97
const TRIM_SETTLE_SECONDS := 0.7
## How soon an assisted rider trims a gust out, in place of TRIM_SETTLE_SECONDS.
const ASSISTED_SETTLE_SECONDS := 0.25
## Lift change, in shares of the rider's weight per second, at full foot
## pressure.
const RIDER_LIFT_RATE := 1.4
const HEIGHT_DAMPING := 2.8
## Board bottom above the water: the wing breaks the surface past this.
const BREACH_HEIGHT_M := 0.72
const CRUISE_HEIGHT_M := 0.42
const VENT_RECOVER_HEIGHT_M := 0.08
const VENTED_LIFT := 0.15
## Flying means the hull is clear of the water.
const FLYING_HEIGHT_M := 0.05
## Landing back on the hull faster than this after a breach crashes.
const CRASH_SINK_MPS := 1.0
const CRASH_SPEED_MPS := 6.0

## Current ride height of the hull bottom above the water surface in metres.
var height := 0.0
## Current vertical climb or sink rate of the foil in m/s.
var rate := 0.0
## Wing angle-of-attack trim offset, where 0 is nominal and +1 doubles lift.
var trim := 0.0
## Whether the wing is ventilated after a breach, until it drops back into the water.
var vented := false
## Whether the wing breached and the board has not yet touched down.
var breached := false


## Returns true when the hull is flying clear of the water surface.
func is_flying() -> bool:
	return height > FLYING_HEIGHT_M


## Resets the foil to rest on the water with zero height, rate, and trim.
func reset() -> void:
	height = 0.0
	rate = 0.0
	trim = 0.0
	vented = false
	breached = false


## Advances the foil one tick at board `speed` (m/s forward through the water)
## with the rider's `pitch_input` (+1 lifts the nose) and the realism's
## `stability_assist`. Returns "breached" when the wing breaks the surface,
## "crashed" when the board lands hard after one, otherwise "".
func step(delta: float, speed: float, pitch_input: float, stability_assist: float) -> String:
	var event := ""
	var squared := pow(maxf(speed, 0.0) / TAKEOFF_MPS, 2.0)
	# Trim where lift equals weight, held to what the wing can take.
	var level := clampf(1.0 / maxf(squared, 0.01) - 1.0, MIN_TRIM, MAX_TRIM)
	var assist := smoothstep(0.0, 0.6, stability_assist)
	var auto := clampf(-4.0 * (height - CRUISE_HEIGHT_M) - 2.2 * rate, -1.0, 1.0) * assist
	var settle := lerpf(TRIM_SETTLE_SECONDS, ASSISTED_SETTLE_SECONDS, assist)
	var command := clampf(pitch_input + auto, -1.0, 1.0)
	# Feet change lift at the same rate at any speed: in trim units that is
	# smaller the faster the wing flies.
	trim += ((level - trim) / settle + RIDER_LIFT_RATE * command / maxf(squared, 1.0)) * delta
	trim = clampf(trim, MIN_TRIM, MAX_TRIM)
	var lift_ratio := maxf(squared * (1.0 + trim), 0.0)
	if vented:
		vented = height > VENT_RECOVER_HEIGHT_M
		lift_ratio *= VENTED_LIFT
	rate += (GameConfig.GRAVITY * (lift_ratio - 1.0) - HEIGHT_DAMPING * rate) * delta
	height += rate * delta
	if height >= BREACH_HEIGHT_M and not vented:
		vented = true
		breached = true
		event = "breached"
	height = minf(height, BREACH_HEIGHT_M + 0.05)
	if height <= 0.0:
		if breached and rate < -CRASH_SINK_MPS and speed > CRASH_SPEED_MPS:
			event = "crashed"
		height = 0.0
		rate = maxf(rate, 0.0)
		breached = false
	return event
