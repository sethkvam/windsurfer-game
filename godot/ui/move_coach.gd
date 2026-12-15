class_name MoveCoach
extends RefCounted

## Coaching prompts for the named freestyle moves. While the rider sails on the
## water and meets a move's entry, judged by TrickController.entry_met (the
## rule a landing is scored by), advance() names that move once the entry has
## held briefly. Each move prompts at most once per coach, which lives for the
## session, and never once the profile records it landed. The caller decides
## when a prompt may show and displays prompt_text().

const InputBindingsScript := preload("res://core/input_bindings.gd")

## Seconds a move's entry must hold before its prompt, so a passing gust or
## wave does not flash one.
const ENTRY_HOLD_SECONDS := 0.4
## Seconds after one prompt before the next, so prompts never stack up.
const PROMPT_GAP_SECONDS := 15.0
## How long a prompt stays up.
const PROMPT_SECONDS := 4.0
## Seconds of travel within which a ramp or rising face counts as ahead: far
## enough to read the prompt, near enough to act on it.
const LOOKAHEAD_SECONDS: Array[float] = [0.8, 1.4, 2.0, 2.6]
## Water slope along the heading that makes a rising face. RiderSim counts a
## pop as off a kicker from the same bow-up pitch (`_takeoff_facts`).
const RISING_FACE_SLOPE := 0.05
## How square to a ramp's slope the heading must be to ride up it.
const RAMP_ALIGNMENT := 0.7
## Moves that leave from a ramp or rising face ahead rather than flat water.
const KICKER_MOVES: Array[String] = ["Double Forward Loop", "Forward Loop", "Table Top"]
## Moves prompted only once the simpler move they build on is landed.
const PREREQUISITES := {"Double Forward Loop": "Forward Loop", "Spock": "Vulcan"}

# Moves prompted this session.
var _shown: Dictionary = {}
# Seconds each move's entry has held without a break.
var _held: Dictionary = {}
var _since_prompt := PROMPT_GAP_SECONDS

## Advances by `delta` with this frame's rider facts (see rider_facts) and the
## profile's landed move labels. Returns the move to prompt now, or "" when no
## entry has held long enough or `can_show` says the moment is not clear.
func advance(facts: Dictionary, delta: float, landed: Array, can_show: bool) -> String:
	_since_prompt += delta
	for move: Dictionary in TrickController.NAMED_MOVES:
		var label := str(move.label)
		if _eligible(label, landed) and bool(facts.get("on_water", false)) and entry_met(label, facts):
			_held[label] = float(_held.get(label, 0.0)) + delta
		else:
			_held.erase(label)
	if not can_show or _since_prompt < PROMPT_GAP_SECONDS:
		return ""
	for move: Dictionary in TrickController.NAMED_MOVES:
		var label := str(move.label)
		if float(_held.get(label, 0.0)) >= ENTRY_HOLD_SECONDS:
			_shown[label] = true
			_held.clear()
			_since_prompt = 0.0
			return label
	return ""

## Forgets entries in progress, for when the rider leaves a clear stretch of
## play (a menu, another activity).
func interrupt() -> void:
	_held.clear()

## Whether the rider's facts meet `label`'s entry, by TrickController's rule.
## A pop judges the water underfoot, while the loops and the Table Top take
## off from the ramp or rising face ahead (`kicker_ahead`).
static func entry_met(label: String, facts: Dictionary) -> bool:
	var takeoff := facts.duplicate()
	takeoff["source"] = "pop"
	if label in KICKER_MOVES:
		if str(facts.get("kicker_ahead", "")).is_empty():
			return false
		takeoff["kicker"] = true
	return TrickController.entry_met(label, takeoff, TrickController.TABLE_TOP_AIR_SECONDS)

## The facts a prompt is judged on for `rider` (a WindSurfer): its pop's
## takeoff facts, whether it is sailing on the water, and what kicker lies
## ahead ("ramp", "wave" or "").
static func rider_facts(rider: Node) -> Dictionary:
	var facts: Dictionary = rider.sim.takeoff_facts("pop")
	var trick_controller: TrickController = rider.trick_controller
	facts["on_water"] = (
		not rider.is_airborne
		and not rider.is_wiped_out
		and int(rider.maneuver) == WindSurfer.Maneuver.NONE
		and not (trick_controller != null and trick_controller.grinding)
	)
	var ramps: Array = rider.get_tree().get_nodes_in_group("course_ramp") if rider.is_inside_tree() else []
	var waves: WaveSurface = rider.wind_field.waves if rider.wind_field != null else null
	facts["kicker_ahead"] = kicker_ahead(rider.global_position, rider.velocity, ramps, waves, rider.simulation_time)
	return facts

## What the rider at `origin` moving at `velocity` meets within
## LOOKAHEAD_SECONDS: "ramp" when it will ride up one of `ramps` (StaticBody3D
## nodes whose box rises toward local +Z), "wave" when the water from `waves`
## will rise along its heading, or "".
static func kicker_ahead(origin: Vector3, velocity: Vector3, ramps: Array, waves: WaveSurface, time: float) -> String:
	var flat := Vector3(velocity.x, 0.0, velocity.z)
	var speed := flat.length()
	if speed < 0.5:
		return ""
	var heading := flat / speed
	var near := speed * LOOKAHEAD_SECONDS[0]
	var far := speed * LOOKAHEAD_SECONDS[-1]
	for ramp_variant in ramps:
		var ramp := ramp_variant as Node3D
		if ramp == null or not is_instance_valid(ramp):
			continue
		var size := _ramp_size(ramp)
		if size == Vector3.ZERO:
			continue
		var basis := ramp.global_transform.basis
		var uphill := Vector3(basis.z.x, 0.0, basis.z.z).normalized()
		if heading.dot(uphill) < RAMP_ALIGNMENT:
			continue
		var foot := ramp.global_transform * Vector3(0.0, 0.0, -size.z * 0.5)
		var offset := Vector3(foot.x - origin.x, 0.0, foot.z - origin.z)
		var along := offset.dot(heading)
		var across := (offset - heading * along).length()
		if along >= near and along <= far and across <= size.x * 0.5:
			return "ramp"
	if waves != null:
		for seconds in LOOKAHEAD_SECONDS:
			var water := waves.sample_at(origin + flat * seconds, time + seconds)
			var gradient: Vector2 = water.gradient
			if gradient.dot(Vector2(heading.x, heading.z)) >= RISING_FACE_SLOPE:
				return "wave"
	return ""

## The prompt for `label` on `device`, naming the move and its inputs from
## the active bindings. `facts` say which way is downwind and what kicker lies
## ahead.
static func prompt_text(label: String, device: String, facts: Dictionary) -> String:
	var keyboard := device == "keyboard_mouse"
	var jump := InputBindingsScript.primary_prompt(&"jump", device, "SPACE" if keyboard else "A")
	# Pulling the sail in flips the board forward, pushing it out flips it back.
	var roll_forward := InputBindingsScript.primary_prompt(&"sail_in", device, "S" if keyboard else "RIGHT STICK ↓")
	var roll_back := InputBindingsScript.primary_prompt(&"sail_out", device, "W" if keyboard else "RIGHT STICK ↑")
	# A positive spin comes from steering right (RiderIntent.steer).
	var spin_right := float(facts.get("downwind_spin", 1.0)) >= 0.0
	var downwind := InputBindingsScript.primary_prompt(
		&"steer_right" if spin_right else &"steer_left",
		device,
		("D" if spin_right else "A") if keyboard else ("LEFT STICK →" if spin_right else "LEFT STICK ←")
	)
	var grab := InputBindingsScript.primary_prompt(&"trick_grab_right", device, "E" if keyboard else "RB")
	var takeoff := "RAMP AHEAD" if str(facts.get("kicker_ahead", "")) == "ramp" else "PRESS %s ON THE WAVE FACE" % jump
	var action := ""
	match label:
		"Double Forward Loop":
			action = "%s, HOLD %s FOR TWO FORWARD ROLLS" % [takeoff, roll_forward]
		"Forward Loop":
			action = "%s, HOLD %s TO ROLL FORWARD" % [takeoff, roll_forward]
		"Backloop":
			action = "PRESS %s, HOLD %s TO ROLL BACK" % [jump, roll_back]
		"Spock":
			action = "PRESS %s, HOLD %s FOR A FULL SPIN DOWNWIND" % [jump, downwind]
		"Vulcan", "Air Jibe":
			action = "PRESS %s, HOLD %s FOR A HALF SPIN DOWNWIND" % [jump, downwind]
		"Table Top":
			action = "%s, HOLD %s IN THE AIR" % [takeoff, grab]
	return "%s   •   %s" % [label.to_upper(), action]

func _eligible(label: String, landed: Array) -> bool:
	if _shown.has(label) or label in landed:
		return false
	return not PREREQUISITES.has(label) or PREREQUISITES[label] in landed

# A ramp's box size from its collision shape, or zero without one.
static func _ramp_size(ramp: Node3D) -> Vector3:
	for child in ramp.get_children():
		if child is CollisionShape3D and (child as CollisionShape3D).shape is BoxShape3D:
			return ((child as CollisionShape3D).shape as BoxShape3D).size
	return Vector3.ZERO
