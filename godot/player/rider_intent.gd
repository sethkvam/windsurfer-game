class_name RiderIntent
extends RefCounted

## One physics tick of rider control. The player samples local input into it,
## while bots, replays, and network authority fill it directly. The rider
## simulation reads only this record, never Godot `Input`.
##
## Axes describe the rider's physical choices, not a requested velocity.

## Rider actions whose default gamepad button also fires a combat action: pad Y
## resets or cycles weapons, pad X fires the signature or reloads. While combat
## is live, a press of both counts only as the combat action.
const COMBAT_SHARED := {&"reset_board": &"cycle_weapon", &"trick_signature": &"combat_reload"}

## Board pivot underfoot (-1 left, +1 right), plus air spin and grind balance.
var steer := 0.0
## Sail distance (+1 pushes the sail away from the rider, -1 pulls it in) and air flip.
var sail := 0.0
## Whether the boost action is held this tick.
var boost := false
## Whether the left grab or hydrofoil back-foot pitch action is held this tick.
var grab_left := false
## Whether the right grab or hydrofoil front-foot pitch action is held this tick.
var grab_right := false
## Held to reach the rig out for a pump, and released to pull it in.
var pump := false
## One-shot jump or rail-pop request, true only on the tick pressed.
var jump := false
## One-shot signature trick request, true only on the tick pressed.
var signature := false
## One-shot reset-to-spawn request, true only on the tick pressed.
var reset := false

## Reads live Godot input actions into this tick's rider intent. When
## `combat_live` is true, shared gamepad presses resolve to combat actions.
func sample_local_input(combat_live := false) -> void:
	steer = Input.get_axis("steer_left", "steer_right")
	sail = Input.get_axis("sail_in", "sail_out")
	boost = Input.is_action_pressed("boost")
	grab_left = Input.is_action_pressed("trick_grab_left")
	grab_right = Input.is_action_pressed("trick_grab_right")
	pump = Input.is_action_pressed("pump")
	jump = Input.is_action_just_pressed("jump")
	signature = just_pressed(&"trick_signature", combat_live)
	reset = just_pressed(&"reset_board", combat_live)

## Whether `action` was just pressed by a press that counts for it: while
## combat is live, not one that also fired the combat action sharing its button
## (COMBAT_SHARED). A binding of its own, such as keyboard R, still counts.
static func just_pressed(action: StringName, combat_live: bool) -> bool:
	if not Input.is_action_just_pressed(action):
		return false
	return not combat_live or not COMBAT_SHARED.has(action) or not Input.is_action_just_pressed(COMBAT_SHARED[action])

## Clears edge-triggered inputs after a tick consumes them so one-shot presses
## do not repeat.
func clear_edges() -> void:
	jump = false
	signature = false
	reset = false

## Resets all continuous axes, held buttons, and edge-triggered inputs to neutral.
func clear() -> void:
	steer = 0.0
	sail = 0.0
	boost = false
	grab_left = false
	grab_right = false
	pump = false
	clear_edges()

## Copies every control axis and button state from `other` into this intent.
func copy_from(other: RiderIntent) -> void:
	steer = other.steer
	sail = other.sail
	boost = other.boost
	grab_left = other.grab_left
	grab_right = other.grab_right
	pump = other.pump
	jump = other.jump
	signature = other.signature
	reset = other.reset
