extends "res://tests/test_case.gd"

## One owner for the paused tree and the open overlays: menus closing cannot
## unpause a game an activity screen still holds, an activity starting cannot
## unpause a game behind an open menu, Esc closes only the top overlay, online
## Settings opens over the live game with the rider's input held, and the
## player's pause holds a local countdown and a solo room's clock.

const PauseScript := preload("res://core/pause.gd")
const ActivityControllerScript := preload("res://ui/activity_controller.gd")
const InputRemapHUDScript := preload("res://ui/input_remap_hud.gd")
const InputBindingsScript := preload("res://core/input_bindings.gd")
const BridgeScript := preload("res://network/network_gameplay_bridge.gd")

var _failures: Array[String] = []
var _online := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var pause: Node = root.get_node("Pause")
	_test_reasons_share_the_pause(pause)
	await _test_esc_closes_the_top_overlay(pause)
	_test_online_settings_overlay(pause)
	_test_countdown_holds()
	_test_solo_room_clock_holds(pause)
	if _failures.is_empty():
		print("PASS pause_test: named pause reasons, overlay stack and Esc, online overlay, held countdown and solo room clock")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_reasons_share_the_pause(pause: Node) -> void:
	pause.reset()
	# Settings closed during a countdown must not unpause it (audit 1b).
	pause.hold(PauseScript.ACTIVITY)
	pause.hold(PauseScript.SETTINGS)
	pause.release(PauseScript.SETTINGS)
	_expect(paused, "closing Settings during a countdown leaves it paused")
	# The countdown reaching play must not unpause a game behind Settings (1a).
	pause.hold(PauseScript.SETTINGS)
	pause.release(PauseScript.ACTIVITY)
	_expect(paused, "an activity starting play leaves the game paused behind Settings")
	_expect(pause.held_by_player() and not pause.is_held(PauseScript.ACTIVITY), "the player's reason is what still holds it")
	pause.release(PauseScript.SETTINGS)
	_expect(not paused, "the game runs once nothing holds it")
	pause.reset()


func _test_esc_closes_the_top_overlay(pause: Node) -> void:
	pause.reset()
	var hud := GameHUD.new()
	root.add_child(hud)
	var controls := InputRemapHUDScript.new()
	root.add_child(controls)
	await process_frame
	_press_esc(hud)
	var settings := hud.find_child("SettingsPanel", true, false) as Control
	_expect(settings != null and settings.visible and paused, "Esc opens Settings and pauses solo play")
	_expect(hud.layer > 40, "Settings is raised above the activity and progress screens")
	controls.apply_snapshot(InputBindingsScript.prompt_snapshot())
	_expect(pause.top_modal() == InputRemapHUDScript.MODAL_ID, "Controls opens on top of Settings")
	_press_esc(hud)
	_expect(not controls.visible and settings.visible and paused, "Esc closes Controls and leaves Settings open (audit 1d)")
	_press_esc(hud)
	_expect(not settings.visible and not paused and not pause.has_modal(), "a second Esc closes Settings and resumes play")
	_expect(hud.layer == GameHUD.HUD_LAYER, "the HUD drops back under the activity screens")
	hud.queue_free()
	controls.queue_free()
	await process_frame
	pause.reset()


func _test_online_settings_overlay(pause: Node) -> void:
	pause.reset()
	_online = true
	pause.configure(func() -> bool: return _online)
	pause.open_modal(PauseScript.SETTINGS, Callable())
	if pause.can_pause_room():
		pause.hold(PauseScript.SETTINGS)
	_expect(not paused, "online Settings opens over the live game")
	_expect(pause.blocks_gameplay_input(), "the rider ignores menu keys while Settings is open")
	pause.close_modal(PauseScript.SETTINGS)
	_expect(not pause.blocks_gameplay_input(), "closing Settings returns the keys to the rider")
	_online = false
	pause.reset()


func _test_countdown_holds() -> void:
	var controller = ActivityControllerScript.new()
	controller.select("freeride")
	_expect(controller.start_selected("solo", 1000), "a solo countdown starts")
	controller.hold_countdown(1500)
	controller.tick(9000)
	_expect(controller.snapshot().phase == "countdown", "a held countdown does not finish behind Settings")
	controller.resume_countdown(9000)
	controller.tick(10000)
	_expect(controller.snapshot().phase == "countdown", "it resumes with the time it had left")
	controller.tick(11600)
	_expect(controller.snapshot().phase == "play", "and finishes once that time has run")


func _test_solo_room_clock_holds(pause: Node) -> void:
	pause.reset()
	var bridge = BridgeScript.new()
	root.add_child(bridge)
	bridge._solo_activity = true
	var before: int = bridge._room_now_ms()
	pause.hold(PauseScript.PHOTO)
	bridge._solo_room_held()
	OS.delay_msec(60)
	_expect(bridge._room_now_ms() - before < 40, "a solo room's clock stops while the player holds the game")
	pause.release(PauseScript.PHOTO)
	bridge._solo_room_held()
	var resumed: int = bridge._room_now_ms()
	OS.delay_msec(30)
	_expect(bridge._room_now_ms() - resumed >= 25, "and runs again once released")
	bridge.queue_free()
	pause.reset()


func _press_esc(hud: Node) -> void:
	var event := InputEventAction.new()
	event.action = &"toggle_settings"
	event.pressed = true
	hud._unhandled_input(event)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL pause_test: " + message)
