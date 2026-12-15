class_name SailTrim
extends RefCounted

## How well the sheet suits the apparent wind. Trim assistance aims the sail
## `ATTACHED_ANGLE_RAD` off the apparent wind (`RiderSim.trim_target_rad`), and
## the sheet angles within `BAND_HALF_WIDTH_RAD` of that target keep the flow
## attached. `classify()` is the one judgement the HUD's trim bar and the
## sail's telltales both show, so they always agree.

## What the sail is doing with the wind.
enum State {
	## Trim cannot be judged: calm air, off the water, a change of sides or Recovery.
	NEUTRAL,
	## The sheet is in the band and the flow is attached.
	IN_TRIM,
	## Eased past the band: the sail luffs. Sheeting in corrects it.
	LUFFING,
	## Sheeted in past the band: the flow has separated. Easing out corrects it.
	STALLED,
}

## Telemetry names for each state. NEUTRAL publishes as the empty string, which
## is also what an observation without a trim state reads as.
const STATE_NAMES: Array[String] = ["", "in trim", "luffing", "stalled"]

## Angle of attack trim assistance holds: attached flow near full lift.
const ATTACHED_ANGLE_RAD := deg_to_rad(15.0)
## Sheet angles this far either side of the target keep the flow attached. On
## the sheeted-in side the band ends where the sail stalls
## (SailingDynamics stalls past 19 degrees of attack).
const BAND_HALF_WIDTH_RAD := deg_to_rad(4.0)
## Below this angle of attack an eased sail has lost its drive and luffs.
const LUFF_ANGLE_RAD := ATTACHED_ANGLE_RAD - BAND_HALF_WIDTH_RAD
## Apparent wind slower than this is calm: nothing to trim to. It matches the
## masthead windsock, which hangs below the same speed.
const CALM_APPARENT_MPS := 1.5


## Judges the sheet against its target. `readable` is false whenever trim
## cannot be judged. Leaving the band names a fault only once the simulated
## flow agrees (`stalled`, or `angle_of_attack_rad` below the luff angle), so
## the state follows the sail's real flow while the sail swings to a new sheet
## angle, and the correction it implies always points back toward the band.
static func classify(readable: bool, sheet_rad: float, target_rad: float, angle_of_attack_rad: float, stalled: bool) -> State:
	if not readable:
		return State.NEUTRAL
	var eased := sheet_rad - target_rad
	if eased < -BAND_HALF_WIDTH_RAD and stalled:
		return State.STALLED
	if eased > BAND_HALF_WIDTH_RAD and angle_of_attack_rad < LUFF_ANGLE_RAD:
		return State.LUFFING
	return State.IN_TRIM


## Returns the State published as `state_name` (NEUTRAL when unknown).
static func state_from_name(state_name: String) -> State:
	return maxi(STATE_NAMES.find(state_name), 0) as State
