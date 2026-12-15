extends "res://ui/hud/hud_panel.gd"

## Centre callout that fades in for gates, laps, tricks, grinds and one-time
## coaching hints, then fades out on its own. The Coaching hints setting turns
## every hint off: the pumping hint and the named-move prompts (MoveCoach).

const PersonalRecordsScript := preload("res://core/personal_records.gd")
const InputBindingsScript := preload("res://core/input_bindings.gd")
const MoveCoachScript := preload("res://ui/move_coach.gd")
const HINT_COLOR := Color("#d9f6ff")

## Light-wind pumping hint: shown once per session after a sustained stall
## below planing.
const PUMP_HINT_DELAY_SECONDS := 8.0
const PUMP_HINT_MAX_PLANING := 0.35
const PUMP_HINT_MIN_SPEED_MPS := 2.0
const PUMP_HINT_MAX_WIND_MPS := 9.0

var _label: Label
var _remaining := 0.0
var _device := "keyboard_mouse"
var _pump_marginal := false
var _pump_hint_seconds := 0.0
var _pump_hint_shown := false
var _coaching_hints := true
var _activity_id := ""
var _phase := ""
var _first_ride := false
var _move_coach := MoveCoachScript.new()
# Returns the local rider's MoveCoach.rider_facts, or {} without a rider.
var _move_facts := Callable()
# Returns the named moves the profile records as landed.
var _landed_moves := Callable()

func _init() -> void:
	super()
	name = "EventToast"
	set_anchors_preset(Control.PRESET_CENTER)
	# Clear of the countdown card centred below it.
	position = Vector2(-280.0, -132.0)
	custom_minimum_size = Vector2(560.0, 56.0)
	modulate.a = 0.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label = Label.new()
	_label.name = "EventToastLabel"
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 20)
	add_child(_label)

func _ready() -> void:
	_listen(&"gate_cleared", _on_gate_cleared)
	_listen(&"lap_completed", _on_lap_completed)
	_listen(&"trick_landed", _on_trick_landed)
	_listen(&"trick_bailed", _on_trick_bailed)
	_listen(&"grind_started", _on_grind_started)
	_listen(&"grind_ended", _on_grind_ended)
	_listen(&"signature_trick_started", _on_signature_trick_started)

func _process(delta: float) -> void:
	if _remaining > 0.0:
		_remaining = maxf(0.0, _remaining - delta)
		modulate.a = move_toward(modulate.a, 1.0, delta * 8.0)
	else:
		modulate.a = move_toward(modulate.a, 0.0, delta * 2.8)
	# Telemetry arrives below the frame rate, so the stall is timed here in
	# frame time. A paused tree freezes it just as it freezes the rider.
	if not _coaching_hints or get_tree().paused:
		_move_coach.interrupt()
		return
	if not _pump_hint_shown:
		_advance_pump_hint(delta)
	_advance_move_prompts(delta)

## Displays message in color for duration seconds, replacing any active toast.
func show_message(message: String, duration: float, color: Color) -> void:
	_label.text = message
	_label.add_theme_color_override("font_color", color)
	_remaining = maxf(duration, 0.1)
	modulate.a = 1.0

## Tracks marginal light-wind speed to trigger the one-time pumping hint.
func show_telemetry(data: Dictionary) -> void:
	_pump_marginal = (
		float(data.get("planing_factor", 0.0)) < PUMP_HINT_MAX_PLANING
		and float(data.get("speed_mps", 0.0)) > PUMP_HINT_MIN_SPEED_MPS
		and float(data.get("true_wind_mps", 0.0)) <= PUMP_HINT_MAX_WIND_MPS
		and not bool(data.get("airborne", false))
		and not bool(data.get("wiped_out", false))
	)

## Stores the active input device for formatting the coaching hint prompts.
func refresh_prompts(device: String) -> void:
	_device = device

## Reads the Coaching hints setting.
func apply_settings(snapshot: Dictionary) -> void:
	_coaching_hints = bool(snapshot.get("coaching_hints", true))

## Named-move prompts run in Freeride's play phase after the first ride.
func set_activity_context(activity_id: String, phase: String, tutorial_course_active: bool) -> void:
	_activity_id = activity_id
	_phase = phase
	_first_ride = tutorial_course_active

## Sets the sources the named-move prompts read: `facts` returns the local
## rider's MoveCoach.rider_facts ({} without one) and `landed_moves` the named
## moves the profile records as landed.
func set_move_prompt_sources(facts: Callable, landed_moves: Callable) -> void:
	_move_facts = facts
	_landed_moves = landed_moves

# Prompts a named move when the rider meets its entry at a clear moment: in
# Freeride's play phase after the first ride, on the water (MoveCoach), and
# with no other toast showing.
func _advance_move_prompts(delta: float) -> void:
	if _activity_id != "freeride" or _phase != "play" or _first_ride or not _move_facts.is_valid():
		_move_coach.interrupt()
		return
	var facts: Dictionary = _move_facts.call()
	if facts.is_empty():
		_move_coach.interrupt()
		return
	var landed: Array = _landed_moves.call() if _landed_moves.is_valid() else []
	var clear := _remaining <= 0.0 and modulate.a <= 0.01
	var label := _move_coach.advance(facts, delta, landed, clear)
	if not label.is_empty():
		show_message(MoveCoachScript.prompt_text(label, _device, facts), MoveCoachScript.PROMPT_SECONDS, HINT_COLOR)

# Shows one session hint when the rider is stuck just short of planing in light
# wind, where pumping is the skill that gets them going.
func _advance_pump_hint(delta: float) -> void:
	_pump_hint_seconds = _pump_hint_seconds + delta if _pump_marginal else 0.0
	if _pump_hint_seconds < PUMP_HINT_DELAY_SECONDS:
		return
	_pump_hint_shown = true
	var pump_label := InputBindingsScript.primary_prompt(&"pump", _device, "P" if _device == "keyboard_mouse" else "LS")
	show_message("LIGHT WIND   •   HOLD %s TO REACH THE RIG OUT, RELEASE TO PUMP" % pump_label, 5.0, HINT_COLOR)

func _on_gate_cleared(gate_index: int, gate_count: int, split_seconds: float) -> void:
	show_message("GATE %d / %d   •   %s" % [gate_index, gate_count, PersonalRecordsScript.format_lap_time(split_seconds)], 1.25, Color("#a7f4ff"))

func _on_lap_completed(_lap_number: int, lap_seconds: float, _best_seconds: float, is_personal_best: bool) -> void:
	show_message(
		("NEW PERSONAL BEST" if is_personal_best else "LAP COMPLETE") + "   •   " + PersonalRecordsScript.format_lap_time(lap_seconds),
		3.0,
		Color("#ffe985") if is_personal_best else Color("#d9f6ff")
	)

func _on_trick_landed(label: String, score: int, combo_count: int, _total_score: int) -> void:
	show_message("%s   •   +%d   •   COMBO x%d" % [label.to_upper(), score, combo_count], 2.0, Color("#a7f4ff"))

func _on_trick_bailed(reason: String, lost_score: int) -> void:
	show_message("BAIL   •   %s   •   -%d" % [reason.to_upper(), lost_score], 1.8, Color("#ff9c8f"))

func _on_grind_started(label: String) -> void:
	show_message("RAIL LOCK   •   %s" % label.to_upper(), 1.0, Color("#b8f7ff"))

func _on_grind_ended(label: String, score: int) -> void:
	# The grind banks with the next clean water landing (a rail is part of
	# the air), so the toast says what is at stake, not what was earned.
	if score > 0:
		show_message("%s   •   +%d   •   LAND IT" % [label.to_upper(), score], 1.4, Color("#ffe985"))

func _on_signature_trick_started(label: String) -> void:
	show_message("FULL FLOW   •   %s" % label.to_upper(), 2.2, Color("#ff8df2"))
