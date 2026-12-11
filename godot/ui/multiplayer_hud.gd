class_name MultiplayerHUD
extends CanvasLayer

## Native multiplayer shell. This node emits intent only, while transport and
## game authority live below it and are wired by the main scene.

## Emitted when the player starts hosting a room with connection options.
signal host_requested(options: Dictionary)
## Emitted when the player joins a remote host with connection options.
signal join_requested(options: Dictionary)
## Emitted when the player disconnects or cancels setup to return offline.
signal offline_requested()
## Emitted when the player sends a gameplay command such as a Warboard move.
signal command_requested(command: Dictionary)

const HudPanelScript := preload("res://ui/hud/hud_panel.gd")
const Contract := preload("res://network/network_contract.gd")
const ActivityCatalogScript := preload("res://gameplay/activity_catalog.gd")

var _lobby_panel: PanelContainer
var _name_edit: LineEdit
var _address_edit: LineEdit
var _port_box: SpinBox
var _room_edit: LineEdit
var _color_button: OptionButton
var _status_label: Label
var _roster_label: Label
var _activity_label: Label
var _combat_panel: PanelContainer
var _crosshair: Label
var _health_label: Label
var _weapon_label: Label
var _mode_label: Label
var _score_label: Label
# The Storm Crown gust or wave about to hit, hidden while the storm is calm.
var _storm_label: Label
var _notice_label: Label
var _warboard_panel: PanelContainer
var _warboard_status: Label
var _warboard_buttons: Array[Button] = []
var _warboard_piece_by_square: Dictionary = {}
var _selected_piece_id := ""
var _local_player_id := ""
var _network_status := "offline"
var _latest_snapshot: Dictionary = {}
var _warboard_was_active := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 24
	_build_interface()
	set_network_status("offline", "Choose an activity to play")


## Identifies the local player in incoming snapshots and refreshes combat readouts.
func set_local_player_id(player_id: String) -> void:
	_local_player_id = player_id
	_apply_snapshot_to_hud()


func _unhandled_input(event: InputEvent) -> void:
	if _warboard_panel != null and _warboard_panel.visible and event.is_action_pressed("ui_cancel") and not _selected_piece_id.is_empty():
		_selected_piece_id = ""
		_apply_snapshot_to_hud()
		get_viewport().set_input_as_handled()


## Updates connection status, combat HUD visibility, and lobby state.
func set_network_status(status: String, message: String = "") -> void:
	# A notice stays until the session itself changes, not on a detail refresh
	# (such as the host's sea changing).
	if _notice_label != null and status != _network_status:
		_notice_label.visible = false
	_network_status = status
	if _status_label == null:
		return
	var suffix := "" if message.is_empty() else " · " + message
	_status_label.text = "%s%s" % [status.capitalize(), suffix]
	_combat_panel.visible = status in ["local", "hosting", "connected"]
	_crosshair.visible = _combat_panel.visible
	if status in ["local", "hosting", "connected"]:
		_lobby_panel.visible = false
	elif status == "offline":
		# The activity selector takes over offline (with any reason on it), so
		# the lobby closes instead of overlapping it.
		_lobby_panel.visible = false
		_local_player_id = ""
		_latest_snapshot.clear()
		_selected_piece_id = ""
		_warboard_panel.visible = false


## Opens the host/join connection setup panel for the selected activity_id.
func open_connection_setup(activity_id: String) -> void:
	_lobby_panel.visible = true
	if _activity_label != null:
		_activity_label.text = "ACTIVITY  •  %s" % _mode_title(activity_id).to_upper()
	_name_edit.grab_focus()


## Applies a validated multiplayer room snapshot to roster, combat, and Warboard UI.
func apply_snapshot(snapshot: Dictionary) -> void:
	if not Contract.snapshot_is_valid(snapshot):
		return
	_latest_snapshot = snapshot.duplicate(true)
	_apply_snapshot_to_hud()


## Surfaces a protocol or validation error in either the active session or the lobby.
func show_protocol_error(code: String, message: String) -> void:
	if _lobby_panel != null and not _lobby_panel.visible and _notice_label != null:
		_notice_label.text = message
		_notice_label.visible = true
		return
	# In the lobby (a name or address refused before connecting), the error
	# goes on its status line because re-sending status would close the lobby.
	if _status_label != null:
		_status_label.text = "%s · %s: %s" % [_network_status.capitalize(), code, message]


func _build_interface() -> void:
	var safe_area := Control.new()
	safe_area.name = "MultiplayerSafeArea"
	safe_area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	safe_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(safe_area)

	_lobby_panel = _make_panel()
	_lobby_panel.name = "MultiplayerLobby"
	_lobby_panel.position = Vector2(22.0, 86.0)
	_lobby_panel.custom_minimum_size = Vector2(390.0, 0.0)
	_lobby_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	safe_area.add_child(_lobby_panel)
	var lobby := VBoxContainer.new()
	lobby.add_theme_constant_override("separation", 8)
	_lobby_panel.add_child(lobby)
	var title := Label.new()
	title.text = "WIND CIRCLE"
	title.add_theme_font_size_override("font_size", 20)
	lobby.add_child(title)
	var help := Label.new()
	help.text = "Connection setup only. Choose an activity first; the host owns movement, combat, scores, and match results."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.modulate = Color(0.76, 0.84, 0.88)
	lobby.add_child(help)
	_activity_label = Label.new()
	_activity_label.name = "ConnectionActivity"
	_activity_label.text = "ACTIVITY  •  FREERIDE"
	_activity_label.add_theme_color_override("font_color", Color(0.55, 0.92, 1.0))
	lobby.add_child(_activity_label)

	_name_edit = _line_edit("Rider", "Rider name")
	lobby.add_child(_labeled_control("Name", _name_edit))
	_address_edit = _line_edit("127.0.0.1", "Host address")
	lobby.add_child(_labeled_control("Address", _address_edit))
	_port_box = SpinBox.new()
	_port_box.min_value = 1024
	_port_box.max_value = 65535
	_port_box.value = 8910
	_port_box.allow_greater = false
	_port_box.allow_lesser = false
	lobby.add_child(_labeled_control("Port", _port_box))
	_room_edit = _line_edit(Contract.DEFAULT_ROOM_ID, "Room")
	lobby.add_child(_labeled_control("Room", _room_edit))
	_color_button = OptionButton.new()
	for color in Contract.COLORS:
		_color_button.add_item(color.capitalize())
	lobby.add_child(_labeled_control("Color", _color_button))

	var connection_row := HBoxContainer.new()
	connection_row.add_theme_constant_override("separation", 8)
	lobby.add_child(connection_row)
	var host_button := Button.new()
	host_button.text = "Host"
	host_button.pressed.connect(_request_host)
	connection_row.add_child(host_button)
	var join_button := Button.new()
	join_button.text = "Join"
	join_button.pressed.connect(_request_join)
	connection_row.add_child(join_button)
	var offline_button := Button.new()
	offline_button.text = "Go offline"
	offline_button.pressed.connect(offline_requested.emit)
	connection_row.add_child(offline_button)

	_status_label = Label.new()
	_status_label.name = "NetworkStatus"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lobby.add_child(_status_label)
	_roster_label = Label.new()
	_roster_label.name = "NetworkRoster"
	_roster_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lobby.add_child(_roster_label)

	_combat_panel = _make_panel()
	_combat_panel.name = "CombatHUD"
	# Right-hand column, clear of the wind compass above, whose height follows
	# its content, and of the freestyle card below (top at 710): the bottom
	# edge stays put and taller content grows upward (tests/hud_layout_test.gd).
	_combat_panel.anchor_left = 1.0
	_combat_panel.anchor_right = 1.0
	_combat_panel.anchor_top = 1.0
	_combat_panel.anchor_bottom = 1.0
	_combat_panel.offset_left = -300.0
	_combat_panel.offset_right = -20.0
	_combat_panel.offset_top = -330.0
	_combat_panel.offset_bottom = -202.0
	_combat_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_combat_panel.custom_minimum_size = Vector2(280.0, 0.0)
	safe_area.add_child(_combat_panel)
	var combat := VBoxContainer.new()
	_combat_panel.add_child(combat)
	_health_label = Label.new()
	_weapon_label = Label.new()
	_mode_label = Label.new()
	_score_label = Label.new()
	for label in [_health_label, _weapon_label, _mode_label, _score_label]:
		combat.add_child(label)
	_storm_label = Label.new()
	_storm_label.name = "StormWarning"
	_storm_label.add_theme_color_override("font_color", Color(1.0, 0.74, 0.28))
	_storm_label.visible = false
	combat.add_child(_storm_label)
	# In a session the lobby (and its status line) is hidden, so the room's
	# refusals (a rejected command, a Warboard move) show here instead.
	_notice_label = Label.new()
	_notice_label.name = "SessionNotice"
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_label.visible = false
	combat.add_child(_notice_label)

	_crosshair = Label.new()
	_crosshair.name = "CombatCrosshair"
	_crosshair.text = "+"
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.position = Vector2(-7.0, -16.0)
	_crosshair.add_theme_font_size_override("font_size", 24)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe_area.add_child(_crosshair)

	_build_warboard(safe_area)
	_lobby_panel.visible = false
	_combat_panel.visible = false
	_crosshair.visible = false


func _build_warboard(parent: Control) -> void:
	_warboard_panel = _make_panel()
	_warboard_panel.name = "WarboardPanel"
	_warboard_panel.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_warboard_panel.position = Vector2(20.0, -190.0)
	_warboard_panel.custom_minimum_size = Vector2(340.0, 380.0)
	_warboard_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(_warboard_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	_warboard_panel.add_child(column)
	var title := Label.new()
	title.text = "WARBOARD · 5×5 TACTICAL DUELS"
	title.add_theme_font_size_override("font_size", 16)
	column.add_child(title)
	_warboard_status = Label.new()
	_warboard_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_warboard_status)
	var warboard_grid := GridContainer.new()
	warboard_grid.columns = 5
	warboard_grid.add_theme_constant_override("h_separation", 3)
	warboard_grid.add_theme_constant_override("v_separation", 3)
	column.add_child(warboard_grid)
	for y in 5:
		for x in 5:
			var button := Button.new()
			button.custom_minimum_size = Vector2(58.0, 48.0)
			button.pressed.connect(_on_warboard_square.bind(Vector2i(x, y)))
			_warboard_buttons.append(button)
			warboard_grid.add_child(button)
	var instructions := Label.new()
	instructions.text = "Select one of your pieces, then a destination. Captures launch a live action duel; steer and fire normally."
	instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	instructions.modulate = Color(0.76, 0.84, 0.88)
	column.add_child(instructions)
	_warboard_panel.visible = false


func _apply_snapshot_to_hud() -> void:
	if _latest_snapshot.is_empty():
		return
	var players := _latest_snapshot.get("players", {}) as Dictionary
	var local_player := players.get(_local_player_id, {}) as Dictionary
	var player_names: Array[String] = []
	for player_value in players.values():
		var player_state := player_value as Dictionary
		var identity := player_state.get("identity", {}) as Dictionary
		player_names.append(str(identity.get("name", "Rider")))
	_roster_label.text = "%d/%d riders · %s" % [players.size(), Contract.MAX_PLAYERS, ", ".join(player_names)]

	var health := local_player.get("health", {}) as Dictionary
	_health_label.text = "HEALTH  %d / %d" % [int(health.get("current", 0)), int(health.get("max", 100))]
	var inventory := local_player.get("inventory", {}) as Dictionary
	var selected := str(inventory.get("selected", Contract.WEAPONS[0]))
	var weapons := inventory.get("weapons", {}) as Dictionary
	var weapon := weapons.get(selected, {}) as Dictionary
	_weapon_label.text = "%s  %d / %d" % [selected.replace("-", " ").to_upper(), int(weapon.get("ammo", 0)), int(weapon.get("reserve", 0))]
	var match_state := _latest_snapshot.get("match", {}) as Dictionary
	_mode_label.text = "%s · %s" % [_mode_title(str(match_state.get("mode", "open-world"))), str(match_state.get("phase", "idle")).capitalize()]
	var scores := match_state.get("scores", {}) as Dictionary
	_score_label.text = "SCORE  %s" % str(scores.get(_local_player_id, local_player.get("score", 0)))
	_storm_label.text = _storm_warning(match_state, int(_latest_snapshot.get("server_time_ms", 0)))
	_storm_label.visible = not _storm_label.text.is_empty()
	_apply_warboard(match_state, _latest_snapshot.get("warboard", {}) as Dictionary)


# Computes Storm Crown gusts and waves inside their warning window, or "".
# Their timing follows from the round's start alone, so every peer reads them
# off the snapshot's host clock without extra snapshot fields.
func _storm_warning(match_state: Dictionary, server_time_ms: int) -> String:
	if str(match_state.get("mode", "")) != "storm-crown" or str(match_state.get("phase", "")) != "active":
		return ""
	var warnings: Array[String] = []
	for hazard: Dictionary in StormCrownAuthority.hazards_at(int(match_state.started_at_ms), server_time_ms):
		var kind := str(hazard.kind).to_upper()
		if str(hazard.phase) == "impact":
			warnings.append("%s HITS" % kind)
		elif str(hazard.phase) == "warning":
			warnings.append("%s IN %.1f s" % [kind, float(int(hazard.impact_at_ms) - server_time_ms) / 1000.0])
	return "\n".join(warnings)


func _apply_warboard(match_state: Dictionary, state: Dictionary) -> void:
	var active := str(match_state.get("mode", "")) == "warboard" and not state.is_empty()
	_warboard_panel.visible = active
	if not active:
		_selected_piece_id = ""
		_warboard_was_active = false
		return
	_warboard_piece_by_square.clear()
	for piece_value in state.get("pieces", []):
		var piece := piece_value as Dictionary
		if not bool(piece.get("alive", true)):
			continue
		var square := _piece_square(piece.get("square", Vector2i(-1, -1)))
		if square.x >= 0:
			_warboard_piece_by_square[square] = piece
	for y in 5:
		for x in 5:
			var square := Vector2i(x, y)
			var button := _warboard_buttons[y * 5 + x]
			var piece := _warboard_piece_by_square.get(square, {}) as Dictionary
			button.text = _piece_label(piece)
			button.disabled = str(state.get("winner", "")).length() > 0
	var duel := state.get("duel", {}) as Dictionary
	var winner := str(state.get("winner", ""))
	if not winner.is_empty():
		_warboard_status.text = "%s wins the Warboard" % winner.capitalize()
	elif not duel.is_empty():
		_warboard_status.text = "Action duel active · dodge and fire; shots aim themselves"
	else:
		_warboard_status.text = "%s turn%s" % [str(state.get("turn", "sun")).capitalize(), " · selected " + _selected_piece_id if not _selected_piece_id.is_empty() else ""]
	if not _warboard_was_active and not _warboard_buttons.is_empty():
		(_warboard_buttons[0] as Button).call_deferred("grab_focus")
	_warboard_was_active = true


func _on_warboard_square(square: Vector2i) -> void:
	var piece := _warboard_piece_by_square.get(square, {}) as Dictionary
	if _selected_piece_id.is_empty():
		if piece.is_empty():
			return
		_selected_piece_id = str(piece.get("id", ""))
		_apply_snapshot_to_hud()
		return
	command_requested.emit({"type": "warboard-move", "piece_id": _selected_piece_id, "to": square})
	_selected_piece_id = ""


func _request_host() -> void:
	host_requested.emit(_connection_options())


func _request_join() -> void:
	var options := _connection_options()
	options["address"] = _address_edit.text.strip_edges()
	join_requested.emit(options)


func _connection_options() -> Dictionary:
	return {
		"name": _name_edit.text,
		"color": Contract.COLORS[_color_button.selected],
		"port": int(_port_box.value),
		"room_id": _room_edit.text,
	}


func _piece_square(value: Variant) -> Vector2i:
	if value is Vector2i:
		return value as Vector2i
	if value is Dictionary:
		var data := value as Dictionary
		return Vector2i(int(data.get("x", -1)), int(data.get("y", -1)))
	return Vector2i(-1, -1)


func _piece_label(piece: Dictionary) -> String:
	if piece.is_empty():
		return "·"
	var team := "S" if str(piece.get("team", "sun")) == "sun" else "T"
	var kind := str(piece.get("kind", "?"))
	var glyph: String = str({"crown": "C", "rider": "R", "gust": "G", "reef": "#"}.get(kind, "?"))
	return team + glyph


# Titles an activity id, or a host match mode such as the open world.
func _mode_title(mode: String) -> String:
	return "Open World" if mode == "open-world" else ActivityCatalogScript.title(mode)


func _line_edit(text: String, placeholder: String) -> LineEdit:
	var edit := LineEdit.new()
	edit.text = text
	edit.placeholder_text = placeholder
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return edit


func _labeled_control(caption: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = caption
	label.custom_minimum_size.x = 76.0
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


func _make_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", HudPanelScript.panel_style(Color(0.035, 0.065, 0.095, 0.94), 8, 14.0, 12.0, 1, Color(0.35, 0.78, 0.82, 0.52)))
	return panel
