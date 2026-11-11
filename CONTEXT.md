# Windfall

Windfall is a wind-powered board-sports game with physically grounded sailing,
freestyle tricks and automatic water recovery.

## Language

**Rider presentation**:
The visible board, sail and rider, including their sailing, trick and recovery
poses, sail response and masthead wind cue.

**Kit**:
The rider's chosen board, sail size and sailing realism: everything besides
each tick's input that the host needs to simulate a rider identically. It
travels with the rider's input; a Skill trial can lend its own board. Looks
such as liveries and outfits are not part of the kit.
_Avoid_: loadout, gear, rider setup

**Water contact**:
The position on the water beside the displaced rider where recovery splashes,
foam and rings appear.

**Recovery**:
The automatic sequence from catapult through treading water and climbing aboard
that returns the rider to sailing at the board's current location.

**Change of sides**:
The rider's walk round the mast to the rig's other side in a tack, a gybe,
or when the sail is taken aback outside a turn. It runs as three phases:
depower, carry and sheet in. Each phase declares what the sail and the
rider's hands carry ([ADR 0001](docs/adr/0001-maneuver-phases.md)).

**Daily Circuit**:
One of the gate courses, taking turns by UTC day, sailed in the day's wind
and sea. The UTC date chooses all three, so every rider gets the same course
and conditions that day, with its own best time and ghost per day.

**Skill trial**:
A short objective, such as a carve gybe on the plane, sailed in fixed wind and
sea from a fixed start and judged pass or fail with a best result. Distinct
from the profile's challenges, which are long-term progress goals with rewards.
