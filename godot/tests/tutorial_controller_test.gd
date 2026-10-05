extends "res://tests/test_case.gd"

const TutorialControllerScript := preload("res://ui/tutorial_controller.gd")

var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_thresholds_and_ordered_progression()
	_test_early_achievement_caching_and_recovery_order()
	_test_presentation_configuration_and_detached_snapshots()
	_test_reset_skip_completion_and_changed_signal()
	if _failures == 0:
		print("PASS tutorial_controller_test: observed ordered tutorial progression, cached facts, prompts, and detached state")
	quit(_failures)


func _test_thresholds_and_ordered_progression() -> void:
	var tutorial := TutorialControllerScript.new()
	_check(tutorial.snapshot().step_id == "accelerate", "tutorial starts at acceleration")
	tutorial.observe_telemetry({"speed_mps": 2.49, "sail_trim": 0.30, "heading_degrees": 355.0})
	_check(tutorial.snapshot().step_id == "accelerate", "speed below the threshold does not advance")
	tutorial.observe_telemetry({"speed_mps": 2.5, "sail_trim": 0.30, "heading_degrees": 355.0})
	_check(tutorial.snapshot().step_id == "trim", "observed 2.5 m/s advances acceleration")
	tutorial.observe_telemetry({"speed_mps": 2.5, "sail_trim": 0.41, "heading_degrees": 355.0})
	_check(tutorial.snapshot().step_id == "trim", "trim below the 0.12 delta does not advance")
	tutorial.observe_telemetry({"speed_mps": 2.5, "sail_trim": 0.42, "heading_degrees": 355.0})
	_check(tutorial.snapshot().step_id == "turn", "meaningful trim delta advances trim")
	tutorial.observe_telemetry({"speed_mps": 2.5, "sail_trim": 0.42, "heading_degrees": 9.0})
	_check(tutorial.snapshot().step_id == "turn", "heading change below 15 degrees does not advance")
	tutorial.observe_telemetry({"speed_mps": 2.5, "sail_trim": 0.42, "heading_degrees": 10.0})
	_check(tutorial.snapshot().step_id == "tack", "wrap-safe 355 to 10 degree turn advances")
	tutorial.observe_maneuver_completed("gybe")
	_check(tutorial.snapshot().step_id == "tack", "only completed tacks satisfy the tack step")
	tutorial.observe_maneuver_completed("tack")
	_check(tutorial.snapshot().step_id == "recover", "completed tack advances ordered progression")


func _test_early_achievement_caching_and_recovery_order() -> void:
	var tutorial := TutorialControllerScript.new()
	tutorial.observe_maneuver_completed("tack")
	tutorial.observe_recovery_phase("riding")
	tutorial.observe_gate_cleared()
	tutorial.observe_trick_landed()
	tutorial.observe_wipeout_started()
	tutorial.observe_recovery_phase("treading")
	tutorial.observe_recovery_phase("riding")
	_check(tutorial.snapshot().step_id == "accelerate", "early achievements are cached without bypassing order")
	tutorial.observe_telemetry({"speed_mps": 2.5, "sail_trim": 0.0, "heading_degrees": 350.0})
	tutorial.observe_telemetry({"speed_mps": 2.5, "sail_trim": 0.12, "heading_degrees": 350.0})
	tutorial.observe_telemetry({"speed_mps": 2.5, "sail_trim": 0.12, "heading_degrees": 10.0})
	var complete := tutorial.snapshot()
	_check(complete.complete and complete.step_id == "complete" and is_equal_approx(float(complete.progress_ratio), 1.0), "cached legitimate actions complete every later ordered step")

	var recovery := TutorialControllerScript.new()
	_complete_through_tack(recovery)
	recovery.observe_recovery_phase("riding")
	_check(recovery.snapshot().step_id == "recover", "riding without a wipeout cannot satisfy recovery")
	recovery.observe_wipeout_started()
	recovery.observe_recovery_phase("climbing")
	_check(recovery.snapshot().step_id == "recover", "intermediate recovery phases do not satisfy recovery")
	recovery.observe_recovery_phase("riding")
	_check(recovery.snapshot().step_id == "gate", "a wipeout followed by riding advances recovery")


func _test_presentation_configuration_and_detached_snapshots() -> void:
	var tutorial := TutorialControllerScript.new()
	var keyboard_instruction := String(tutorial.snapshot().instruction)
	tutorial.set_device("controller")
	var controller_snapshot := tutorial.snapshot()
	_check(controller_snapshot.device == "controller" and String(controller_snapshot.instruction).contains("right stick"), "controller prompt uses controller labels")
	tutorial.set_control_labels("controller", {"trim": "CUSTOM BUTTON"})
	_check(String(tutorial.snapshot().instruction).contains("CUSTOM BUTTON"), "controller prompt reflects remapped bindings")
	tutorial.set_device("keyboard")
	_check(tutorial.snapshot().device == "keyboard_mouse" and String(tutorial.snapshot().instruction) == keyboard_instruction, "keyboard prompt restores keyboard labels")
	_advance_to_tack(tutorial)
	tutorial.set_realism("accessible")
	_check(String(tutorial.snapshot().detail).contains("assist"), "Accessible tack detail explains assistance")
	tutorial.set_realism("simulation")
	_check(String(tutorial.snapshot().detail).contains("eye of the wind"), "Simulation tack detail explains the manual sequence")
	tutorial.set_realism("balanced")
	_check(String(tutorial.snapshot().detail).contains("Build speed"), "Balanced tack detail remains the default guidance")
	var default_snapshot := tutorial.snapshot()
	_check(not default_snapshot.advanced and not default_snapshot.show_advanced_detail and not String(default_snapshot.advanced_detail).is_empty(), "advanced guidance is available but hidden by default")
	tutorial.set_advanced(true)
	_check(tutorial.snapshot().advanced and tutorial.snapshot().show_advanced_detail, "advanced guidance can be explicitly enabled")
	default_snapshot.title = "MUTATED"
	_check(tutorial.snapshot().title != "MUTATED", "returned snapshots are detached from controller state")


func _test_reset_skip_completion_and_changed_signal() -> void:
	var tutorial := TutorialControllerScript.new()
	var emissions: Array[Dictionary] = []
	tutorial.changed.connect(func(snapshot: Dictionary) -> void: emissions.append(snapshot))
	tutorial.set_device("controller")
	_check(emissions.size() == 1, "observable configuration changes emit changed once")
	emissions[0].device = "mutated"
	_check(tutorial.snapshot().device == "controller", "changed snapshots are detached")
	tutorial.set_device("controller")
	_check(emissions.size() == 1, "unchanged state does not emit duplicate changed signals")
	tutorial.skip()
	_check(not tutorial.snapshot().visible and not tutorial.snapshot().complete, "skip hides an incomplete tutorial without completing it")
	tutorial.reset()
	_check(tutorial.snapshot().visible and tutorial.snapshot().step_id == "accelerate" and not tutorial.snapshot().complete, "reset restores a visible fresh tutorial")
	_complete_through_tack(tutorial)
	tutorial.observe_wipeout_started()
	tutorial.observe_recovery_phase("riding")
	tutorial.observe_gate_cleared()
	tutorial.observe_trick_landed()
	_check(tutorial.snapshot().complete and tutorial.snapshot().visible, "completion stays visible until the UI dismisses it")
	tutorial.skip()
	_check(tutorial.snapshot().complete and not tutorial.snapshot().visible, "dismissal hides the completion snapshot without undoing completion")
	tutorial.reset()
	tutorial.observe_telemetry({"speed_mps": 2.5})
	_check(tutorial.snapshot().step_id == "trim", "reset clears cached achievements before replay")


func _complete_through_tack(tutorial: RefCounted) -> void:
	_advance_to_tack(tutorial)
	tutorial.observe_maneuver_completed("tack")


func _advance_to_tack(tutorial: RefCounted) -> void:
	tutorial.observe_telemetry({"speed_mps": 2.5, "sail_trim": 0.0, "heading_degrees": 0.0})
	tutorial.observe_telemetry({"speed_mps": 2.5, "sail_trim": 0.12, "heading_degrees": 0.0})
	tutorial.observe_telemetry({"speed_mps": 2.5, "sail_trim": 0.12, "heading_degrees": 15.0})


func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL tutorial_controller_test: " + message)
