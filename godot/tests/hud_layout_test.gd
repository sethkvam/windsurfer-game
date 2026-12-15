extends "res://tests/test_case.gd"

## No two HUD panels that show at the same time may cover each other. Drives
## the real game into each state where several panels share the screen and
## compares the viewport rects of every visible PanelContainer.

const Contract := preload("res://network/network_contract.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# The smallest supported window, with high readability (the default).
	root.size = Vector2i(1280, 800)
	var game: Node = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	await process_frame
	var director := game.get_node("ActivityDirector")

	# A combat activity: countdown (with its start toast), then play.
	director.call("_on_solo_requested", "gale-run")
	game.get_node("/root/GameEvents").gate_cleared.emit(1, 7, 4.2)
	await _frames(3)
	_expect_apart(game, "Gale Run countdown")
	director.controller.tick(Time.get_ticks_msec() + 4000)
	await _frames(10)
	_expect_apart(game, "Gale Run play")
	# The weapons join the control strip once the room's own 3 s countdown
	# ends and the rider's telemetry says they are live.
	var strip := game.hud.find_child("ControlStrip", true, false) as Control
	var waited_from := Time.get_ticks_msec()
	while strip != null and (strip.call("listed_controls") as Array).size() != 6 and Time.get_ticks_msec() - waited_from < 6000:
		await process_frame
	await _frames(3)
	if strip == null or not strip.is_visible_in_tree() or (strip.call("listed_controls") as Array).size() != 6:
		_failures.append("FAIL hud_layout_test: Gale Run play with live weapons shows no six-control strip")
	_expect_apart(game, "Gale Run play with live weapons")
	director.call("_on_exit_requested")
	await process_frame

	# Plain Freeride: the control strip with its trick controls beside the
	# freestyle card and under the wind and control map.
	var high_readability := bool(game.get_node("/root/GameSettings").high_readability)
	director.call("_on_solo_requested", "freeride")
	director.controller.tick(Time.get_ticks_msec() + 4000)
	await _frames(10)
	if not high_readability or strip == null or not strip.is_visible_in_tree() or (strip.call("listed_controls") as Array).size() < 5:
		_failures.append("FAIL hud_layout_test: Freeride play shows no control strip with its trick controls in high readability")
	_expect_apart(game, "Freeride play")
	director.call("_on_exit_requested")
	await process_frame

	# A first-session playtest: the recording strip beside the tutorial card.
	game.get_node("ActivityHUD").playtest_requested.emit()
	await _frames(3)
	director.controller.tick(Time.get_ticks_msec() + 4000)
	await _frames(10)
	_expect_apart(game, "playtest tutorial")
	# Hosted Freeride adds the combat panel beside the freestyle card.
	var multiplayer_hud := game.get_node("MultiplayerHUD")
	multiplayer_hud.set_network_status("hosting")
	await _frames(3)
	_expect_apart(game, "hosted Freeride")
	# Storm Crown warnings add lines to the combat panel: 0.5 s before 15 s
	# into a round, a gust and a wave both warn.
	var storm := Contract.default_match("storm-crown")
	storm.phase = "active"
	storm.started_at_ms = 0
	multiplayer_hud.apply_snapshot(Contract.make_snapshot(1, 14500, "solo", {}, [], [], storm))
	await _frames(3)
	var warning := multiplayer_hud.find_child("StormWarning", true, false) as Label
	if warning == null or warning.get_line_count() != 2:
		_failures.append("FAIL hud_layout_test: the Storm Crown state shows no two-line warning")
	_expect_apart(game, "Storm Crown gust and wave warning")
	multiplayer_hud.set_network_status("offline")
	# A playtest stays on through the selector (its event milestone starts
	# there), so the recording strip shares it with the activity list.
	director.call("_on_exit_requested")
	# A toast from play may still be fading out beneath the selector.
	var toast := game.hud.find_child("EventToast", true, false) as CanvasItem
	for frame in 600:
		if toast == null or toast.modulate.a <= 0.01:
			break
		await process_frame
	_expect_apart(game, "selector during a playtest")
	game.get_node("ActivityHUD").playtest_finish_requested.emit()

	paused = false
	game.queue_free()
	await process_frame
	if _failures.is_empty():
		print("PASS hud_layout_test: combat, countdown, freestyle and playtest panels never overlap")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _expect_apart(game: Node, state: String) -> void:
	var panels: Array[PanelContainer] = []
	_collect(game, panels)
	for i in panels.size():
		for j in range(i + 1, panels.size()):
			if panels[i].get_global_rect().intersects(panels[j].get_global_rect()):
				_failures.append("FAIL hud_layout_test: in %s, %s %s overlaps %s %s" % [
					state, panels[i].name, panels[i].get_global_rect(), panels[j].name, panels[j].get_global_rect()])


## Visible top-level panels; a panel inside another panel is part of it. A
## faded-out panel (the toast between messages) covers nothing.
func _collect(node: Node, out: Array[PanelContainer]) -> void:
	if node is CanvasItem and (not (node as CanvasItem).is_visible_in_tree() or (node as CanvasItem).modulate.a <= 0.01):
		return
	if node is PanelContainer:
		out.append(node as PanelContainer)
		return
	for child in node.get_children():
		_collect(child, out)
