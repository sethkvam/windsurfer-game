class_name ManeuverSequence
extends RefCounted

## A change of sides round the mast as one declared sequence (ADR 0001,
## docs/adr/0001-maneuver-phases.md). It decides when the rider walks round
## the mast and to which side, and what the sail and the rider's hands carry in
## each phase. `RigBodyContact` only executes the walk (its route stages) and
## reports how far it got. Nothing the route holds feeds back into the
## decision or the force model.
##
## `RiderSim` owns one per rider and hands it to the stance. A standalone
## stance (presentation tests, the Animation Lab) keeps its own, so posed
## frames walk by the same rule.
##
## Every change of sides runs the same phases:
## - DEPOWER (route stages 1-2): the rider lets go of the boom and steps
##   forward to the mast, which holds the rig on its old side.
## - CARRY (route stages 3-4): in front of the mast, the rig swings across.
## - SHEET_IN (route stages 5-6, then until the sail is sheeted): back aft on
##   the new side, the rider takes the new boom with the sail eased and sheets
##   in from there.
## SCHEDULES says what the sail and the rider's hands carry in each phase of
## each kind.

## Active type of change of sides round the mast.
enum Kind { NONE, TACK, GYBE, WALK }
## Current phase of the change of sides sequence.
enum Phase { SAILING, DEPOWER, CARRY, SHEET_IN }
## What the rider does with the sail in a phase.
enum Sheet {
	## Sheet toward full drive at the rig's angle.
	DRAW,
	## Let the sail flag once the wind is on its other face. The route holds
	## the rig on its old side for clearance, not to sail it. Held backed, it
	## would push the board and rider backward.
	FLAG_IF_BACKED,
	## Nobody sheets the sail: walking in front of the mast the rider holds
	## the mast, and the rig swings across flagging.
	FLAG,
	## With a hand on the new boom the rider sheets in, but only as far as
	## they can hold: past SHEET_IN_HOLD_LIMIT of their strength they ease
	## again. Taking the full pull at once from upright would throw them over
	## the boom.
	SHEET_TO_HOLD,
}
## Where the sail's pull on the rider goes in a phase.
enum Hands {
	## Through whichever hands the stance has on the boom.
	BOOM,
	## Through the mast foot: walking round, the rider holds the mast, so no
	## boom load reaches them even if a hand still rests on the old boom.
	MAST,
}

## Outside a tack or gybe the sail only changes sides once it fills there. A
## luffing rig flaps across the centreline, so a smaller angle would walk the
## rider round the mast and back indefinitely.
const ROUTE_DEADBAND_RAD := 0.14
const ROUTE_COMMIT_RAD := 0.30
## Seconds to let the sail go, or to sheet it back in, around the mast.
const SHEET_IN_SECONDS := 0.6
## Share of the rider's strength the boom pull may take while they sheet in.
const SHEET_IN_HOLD_LIMIT := 0.85
## Sheeting in is done once the sheet has gained less than SHEET_IN_SETTLE_GAIN
## over SHEET_IN_SETTLE_SECONDS with a hand on the boom: the rider holds
## steady at what they can hold.
const SHEET_IN_SETTLE_SECONDS := 0.5
const SHEET_IN_SETTLE_GAIN := 0.05

## [Sheet, Hands] per kind and walking phase. SAILING draws through the hands.
## In a tack or gybe the board carries its speed through the turn, so the rig
## flags across until the rider takes the new boom: a fast exit then loads
## them only as they sheet in. A walk round outside a turn (the sail taken
## aback, often from a standstill) lets the rig fill on its new side as soon as
## it swings across, held by the mast, so the board gets going before the
## rider reaches the boom.
const SCHEDULES := {
	Kind.TACK: {
		Phase.DEPOWER: [Sheet.FLAG_IF_BACKED, Hands.BOOM],
		Phase.CARRY: [Sheet.FLAG, Hands.MAST],
		Phase.SHEET_IN: [Sheet.SHEET_TO_HOLD, Hands.BOOM],
	},
	Kind.GYBE: {
		Phase.DEPOWER: [Sheet.FLAG_IF_BACKED, Hands.BOOM],
		Phase.CARRY: [Sheet.FLAG, Hands.MAST],
		Phase.SHEET_IN: [Sheet.SHEET_TO_HOLD, Hands.BOOM],
	},
	Kind.WALK: {
		Phase.DEPOWER: [Sheet.FLAG_IF_BACKED, Hands.BOOM],
		Phase.CARRY: [Sheet.DRAW, Hands.MAST],
		Phase.SHEET_IN: [Sheet.SHEET_TO_HOLD, Hands.BOOM],
	},
}
const KIND_NAMES := {Kind.NONE: "", Kind.TACK: "tack", Kind.GYBE: "gybe", Kind.WALK: "walk round"}
const PHASE_NAMES := {Phase.SAILING: "sailing", Phase.DEPOWER: "depower", Phase.CARRY: "carry", Phase.SHEET_IN: "sheet in"}

## Current change-of-sides kind (a Kind enum value).
var kind: int = Kind.NONE
## Current change-of-sides phase (a Phase enum value).
var phase: int = Phase.SAILING
## 0..1: how far the rider has the sail sheeted in (SailingDynamics input).
var sheeting := 1.0
## 0..1: how much of the boom load the rider's hands carry.
var boom_hold := 1.0
var _last_maneuver: StringName = &"none"
var _settle_seconds := 0.0
var _settle_sheeting := 0.0


## Resets the sequence to normal sailing with full sheeting and boom hold.
func reset() -> void:
	kind = Kind.NONE
	phase = Phase.SAILING
	sheeting = 1.0
	boom_hold = 1.0
	_last_maneuver = &"none"
	_settle_seconds = 0.0
	_settle_sheeting = 0.0


## Called when the board's tack or gybe is cancelled (it never reached, or fell
## back from, the new tack). A walk already under way finishes as a walk round
## the mast, with that kind's schedule: outside a turn the rig fills on its new
## side as it swings across, rather than flagging as a tack's does.
func turn_cancelled() -> void:
	if phase != Phase.SAILING and kind in [Kind.TACK, Kind.GYBE]:
		kind = Kind.WALK


## Ends the sequence after a wipeout. The stance walks back from wherever
## recovery leaves the rider.
func interrupt() -> void:
	kind = Kind.NONE
	phase = Phase.SAILING
	_last_maneuver = &"none"
	_settle_seconds = 0.0


## Decides this tick whether the rider starts, keeps, or turns back a walk round
## the mast, and to which side. `route` (a RigBodyContact) then walks it.
## `maneuver` is the board's turn (&"none", &"tack", &"gybe"). Sides follow
## `target_yaw`, where the wind and sheet put the sail, not `rig_yaw`, the rig
## the route holds or the rider's body stops. NAN falls back to `rig_yaw`.
func command(route: RefCounted, maneuver: StringName, target_yaw: float, rig_yaw: float) -> void:
	# Between walks a rig already swung further onto the target's side (a
	# recovery lays it over) still counts.
	var wanted := rig_yaw
	if not is_nan(target_yaw) and not (route.stage == 0 and signf(rig_yaw) == signf(target_yaw) and absf(rig_yaw) > absf(target_yaw)):
		wanted = target_yaw
	var deadband := ROUTE_DEADBAND_RAD if maneuver != &"none" else ROUTE_COMMIT_RAD
	var side: float = signf(wanted) if absf(wanted) >= deadband else route.exit_side
	var began := maneuver != &"none" and _last_maneuver == &"none"
	_last_maneuver = maneuver
	var maneuver_kind := Kind.WALK if maneuver == &"none" else (Kind.TACK if maneuver == &"tack" else Kind.GYBE)
	if route.stage == 0 and (began or side != route.exit_side):
		route.begin_walk()
		kind = maneuver_kind
	if route.stage == 0:
		return
	if kind == Kind.WALK and maneuver_kind != Kind.WALK:
		kind = maneuver_kind
	# A cancelled turn returns along the same clear route. During a turn the
	# rider keeps walking to the new side until the sail target confirms it.
	if maneuver == &"none" or side != route.entry_side:
		route.walk_to(side)


## Advances the phase from how far the stance got and sets the sheeting and
## boom hold the sail gets this tick. `backed` is whether the sail, where the
## rig is, has the wind on its other face. `crossed` is true when the sail has
## just swung onto the rider's new side. `gripping` is true when a hand is on
## the boom. `pull_load` is last tick's SailingDynamics `rider_pull_load`.
func step(delta: float, route_stage: int, backed: bool, crossed: bool, gripping: bool, pull_load: float) -> void:
	if route_stage in [1, 2]:
		phase = Phase.DEPOWER
	elif route_stage in [3, 4]:
		phase = Phase.CARRY
	elif route_stage in [5, 6]:
		phase = Phase.SHEET_IN
		_settle_seconds = 0.0
		_settle_sheeting = sheeting
	elif phase != Phase.SAILING and sheeting < 1.0 and _settle_seconds < SHEET_IN_SETTLE_SECONDS:
		phase = Phase.SHEET_IN
	else:
		phase = Phase.SAILING
		kind = Kind.NONE
	var rules: Array = (SCHEDULES.get(kind, {}) as Dictionary).get(phase, [Sheet.DRAW, Hands.BOOM])
	# When the sail swings onto the rider's new side they take it eased and
	# sheet in from there.
	if crossed:
		sheeting = 0.0
	var rate := delta / SHEET_IN_SECONDS
	match rules[0]:
		Sheet.FLAG:
			sheeting = move_toward(sheeting, 0.0, rate)
		Sheet.FLAG_IF_BACKED:
			sheeting = move_toward(sheeting, 0.0 if backed else 1.0, rate)
		Sheet.SHEET_TO_HOLD:
			if pull_load > SHEET_IN_HOLD_LIMIT:
				sheeting = move_toward(sheeting, 0.0, rate)
			elif gripping:
				sheeting = move_toward(sheeting, 1.0, rate)
		_:
			sheeting = move_toward(sheeting, 1.0, rate)
	# Back aft on the new side, sheeting in ends once the rider holds what they
	# can: a hand on the boom and the sheet no longer gaining. In a strong wind
	# the hold limit can keep the sheet hunting short of full for as long as
	# the rider sails, which would leave them depowered indefinitely.
	if route_stage == 0 and phase == Phase.SHEET_IN:
		if not gripping:
			_settle_seconds = 0.0
			_settle_sheeting = sheeting
		elif sheeting > _settle_sheeting + SHEET_IN_SETTLE_GAIN:
			_settle_seconds = 0.0
			_settle_sheeting = sheeting
		else:
			_settle_seconds += delta
	# The load moves into or out of the hands over the sheet-in time: a sudden
	# full pull would throw an upright rider over the boom, and a grip the
	# stance drops for a moment while a hand settles should not drop a hanging
	# rider in backward.
	var held: bool = gripping and rules[1] == Hands.BOOM
	boom_hold = move_toward(boom_hold, 1.0 if held else 0.0, delta / SHEET_IN_SECONDS)


## Returns a short human-readable label for the active kind and phase, or "" while sailing.
func status() -> String:
	if phase == Phase.SAILING:
		return ""
	return "%s · %s" % [KIND_NAMES[kind], PHASE_NAMES[phase]]
