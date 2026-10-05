extends "res://tests/test_case.gd"

## Plane entry/exit is detected once per transition and routed to spray and
## controller rumble only where the player can feel it.

var _failures := 0
var _transitions: Array[bool] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var settings := root.get_node_or_null("GameSettings")
	if settings == null:
		settings = preload("res://core/game_settings.gd").new()
		settings.name = "GameSettings"
		root.add_child(settings)
	var events := root.get_node_or_null("GameEvents")
	if events == null:
		events = preload("res://core/game_events.gd").new()
		events.name = "GameEvents"
		root.add_child(events)
	var original: Dictionary = settings.snapshot()
	settings.set_controller_rumble(true)
	events.planing_changed.connect(func(is_planing: bool): _transitions.append(is_planing))

	var field := WindField.new()
	root.add_child(field)
	var surfer := WindSurfer.new()
	surfer.configure(field)
	root.add_child(surfer)
	var haptics := HapticsDirector.new()
	root.add_child(haptics)
	await process_frame

	# Hysteresis: hovering between the exit and entry factors never flickers.
	for factor in [0.5, 0.65, 0.5, 0.4, 0.62]:
		surfer._update_planing(factor, false)
	_check(_transitions == [true], "entry fires once and the band between thresholds holds it")
	surfer._update_planing(0.1, true)
	_check(surfer.is_planing and _transitions.size() == 1, "a jump holds the planing state until touchdown")
	surfer._update_planing(0.3, false)
	_check(_transitions == [true, false], "dropping below the exit factor fires one exit")

	var vfx := surfer.find_child("BoardVFX", true, false) as BoardVFX
	surfer._update_planing(0.8, false)
	_check(vfx.plane_burst == 1.0, "plane entry starts a spray burst")
	vfx.update_from_state(8.0, 0.8, false, false, BoardVFX.PLANE_BURST_SECONDS)
	_check(is_zero_approx(vfx.plane_burst), "the spray burst fades out")

	# Rumble only reaches a controller the player is using, and the setting wins.
	haptics.active_device = -1
	haptics.last_request = {}
	events.planing_changed.emit(true)
	_check(haptics.last_request.is_empty(), "keyboard play sends no rumble")
	haptics.active_device = 0
	events.planing_changed.emit(true)
	_check(float(haptics.last_request.get("strong", 0.0)) > 0.0, "plane entry pulses the active controller")
	haptics._process(1.0)
	_check(is_equal_approx(float(haptics.last_request.get("weak", 0.0)), HapticsDirector.PLANING_HOLD_WEAK), "a faint hold follows the entry pulse while planing")
	events.planing_changed.emit(false)
	_check(haptics.last_request.is_empty(), "dropping off the plane stops the hold")
	settings.set_controller_rumble(false)
	events.wipeout_started.emit("test", 900.0)
	_check(haptics.last_request.is_empty(), "the rumble setting suppresses all pulses")

	settings.apply_persisted(original)
	haptics.active_device = -1
	haptics.queue_free()
	surfer.queue_free()
	field.queue_free()
	await process_frame
	if _failures == 0:
		print("PASS planing_feedback_test")
	quit(_failures)

func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL: " + message)
