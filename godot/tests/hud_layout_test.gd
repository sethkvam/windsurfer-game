extends "res://tests/test_case.gd"

## No two HUD panels that show at the same time may cover each other. Drives
## the real game into each state where several panels share the screen and
## compares the viewport rects of every visible PanelContainer.

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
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
	multiplayer_hud.set_network_status("offline")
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
