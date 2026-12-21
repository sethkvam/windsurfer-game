extends CanvasLayer

## In-game notes to a coding agent, toggled with F1. Opening the chat keeps the
## frame that was on screen, pauses the game and takes a short note. Sending
## writes the note, the screenshot, the game state and the recent log to a
## directory of their own in inbox_dir, and has `t3-feedback`, a program outside
## this repository, start an agent on it. That program keeps what became of the
## note in `<agent>.json` beside it. docs/feedback-chat.md describes both ends.
## Main adds the chat only to a game run from source, so exported builds never
## carry it.

const HudPanel := preload("res://ui/hud/hud_panel.gd")
const PauseScript := preload("res://core/pause.gd")
const MODAL_ID := &"feedback"
const TOGGLE_KEY := KEY_F1
const MAX_SCREENSHOT_PX := 1920
const LOG_PATH := "user://logs/godot.log"
const LOG_LINES := 200
const SHOWN_NOTES := 8
const POLL_SECONDS := 1.0
const SENDING_POLL_SECONDS := 0.25
## Who a note can go to, by the names t3-feedback has for them. Enter sends to
## the first.
const AGENTS: Array[String] = ["Claude", "Codex"]
## What t3-feedback passes on to the agent.
const INSTRUCTIONS := "Follow 'For the agent' in docs/feedback-chat.md."
const TOAST_SECONDS := 6.0
const INK := Color("#f3fbff")
const MUTED := Color("#b9cbd1")
const ACCENT := Color("#8fe3d6")
const ALERT := Color("#ff8a80")
# Separates the player's words from the file list below them in note.md.
const NOTE_FOOTER := "\n\n---\n"

## Directory that holds one directory per note.
var inbox_dir := ProjectSettings.globalize_path("res://").path_join("../.feedback").simplify_path()
## The program that starts the agents, by its full path, because a game opened
## from the Finder has no shell PATH. A test puts its own here, after the shell
## that runs it.
var feedback := [OS.get_environment("HOME").path_join(".local/bin/t3-feedback")]

var _state_source := Callable()
var _state := {}
var _telemetry := {}
var _shot: Image
# Mouse position when the chat opened, as a fraction of the frame.
var _pointer := Vector2.ZERO
# The newest notes, oldest first: {id, text, records: {agent: its record}}.
var _threads: Array[Dictionary] = []
# The open note's directory, once written. Sending it again uses the same one.
var _id := ""
# {id, to, pid} while t3-feedback starts an agent.
var _sending := {}
var _poll_seconds := 0.0
var _toast_seconds := 0.0

var _window: Control
var _scroll: ScrollContainer
var _history: VBoxContainer
var _thumbnail: TextureRect
var _note: TextEdit
var _status: Label
var _send_buttons: Array[Button] = []
var _toast: Label


func _ready() -> void:
	# Above photo mode, which can be reported on too.
	layer = 130
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	var events := get_node_or_null("/root/GameEvents")
	if events != null:
		events.telemetry_updated.connect(func(data: Dictionary): _telemetry = data)


## Sets the callable that returns the game state dictionary saved with a note.
func configure(state_source: Callable) -> void:
	_state_source = state_source


## Returns true while the chat window is open.
func is_open() -> bool:
	return _window.visible


## Opens the chat with shot attached and pauses the game. An online room plays
## on, because its host owns the clock. An unsent note from last time is kept.
func open(shot: Image) -> void:
	if is_open():
		return
	if _sending.is_empty():
		_shot = shot
		_thumbnail.texture = ImageTexture.create_from_image(shot) if shot != null else null
		_pointer = get_viewport().get_mouse_position() / get_viewport().get_visible_rect().size
		_state = _state_source.call() if _state_source.is_valid() else {}
		_state["telemetry"] = _telemetry
		_id = ""
		_show_status("The agent starts in a T3 thread and a worktree of its own.")
	var pause := PauseScript.of(self)
	if pause == null or pause.can_pause_room():
		PauseScript.hold_for(self, PauseScript.FEEDBACK)
	if pause != null:
		pause.open_modal(MODAL_ID, close)
	_toast.visible = false
	_window.visible = true
	visible = true
	_load_threads()
	_note.grab_focus()


## Closes the chat and returns the game to what it was doing.
func close() -> void:
	if not is_open():
		return
	_window.visible = false
	visible = false
	PauseScript.release_for(self, PauseScript.FEEDBACK)
	var pause := PauseScript.of(self)
	if pause != null:
		pause.close_modal(MODAL_ID)


## Saves the note and has t3-feedback start an agent, one of AGENTS, on it. The
## chat closes once the agent has the note; until then it keeps the note, to send
## again. Does nothing without any text.
func send(agent: String) -> void:
	var text := _note.text.strip_edges()
	if text.is_empty() or not _sending.is_empty():
		return
	if _id.is_empty():
		_id = _new_id()
	var dir := inbox_dir.path_join(_id)
	var error := _write_note(dir, text)
	if error != OK:
		_show_status("Could not save the note: %s" % error_string(error), ALERT)
		return
	if not FileAccess.file_exists(feedback[-1]):
		_show_status("This computer has no %s. docs/feedback-chat.md sets it up. The note is kept." % feedback[-1], ALERT)
		return
	var arguments := feedback.slice(1) + [
		"send", "--project", "windsurfer-game", "--agent", agent, "--note", dir, "--base", _commit(),
		"--title", "Game note", "--instructions", INSTRUCTIONS, "--wait",
	]
	_sending = {"id": _id, "to": agent, "pid": OS.create_process(feedback[0], arguments)}
	_show_status("Sending to %s…" % agent)
	_hold_note(true)


## Reads what became of the note being sent and of the shown notes. News appears
## in the open chat, or as a toast while the player sails on.
func poll() -> void:
	if not _sending.is_empty():
		_check_sending()
	var news := PackedStringArray()
	var changed := false
	for index in _threads.size():
		var before := _threads[index]
		var now := _thread(before.id, before.text)
		if now == before:
			continue
		_threads[index] = now
		changed = true
		for agent: String in now.records:
			var record: Dictionary = now.records[agent]
			if record.state != "started" and record.state != before.records.get(agent, {}).get("state"):
				news.append(_answer(agent, record))
	if is_open():
		if changed:
			_refresh_history()
	elif not news.is_empty():
		_show_toast("%s   (F1)" % "\n".join(news))


# t3-feedback runs until the agent has finished, or ends at once when it can't
# start one. A refusal counts only once it has ended, because the record may
# still hold the refusal of an earlier try.
func _check_sending() -> void:
	# Asked first, so that the record read next is its last.
	var ended := not OS.is_process_running(_sending.pid)
	var id: String = _sending.id
	var agent: String = _sending.to
	var record := _record(id, agent)
	if not _taken(record) and not ended:
		return
	_sending = {}
	_hold_note(false)
	if not _taken(record):
		var why: String = record.message if record.get("state") == "refused" else "t3-feedback stopped without saying why."
		_show_status("The note didn't reach %s. %s The note is kept, so send it again." % [agent, why], ALERT)
		if not is_open():
			_show_toast("%s   (F1)" % _status.text)
		return
	_threads = _threads.filter(func(thread: Dictionary) -> bool: return thread.id != id)
	var sent := _thread(id, _note.text.strip_edges())
	sent.records[agent] = {"state": "started", "message": "%s is working on it." % agent}
	_threads.append(sent)
	_id = ""
	_note.clear()
	close()
	_show_toast("Sent to %s. Its thread opens in T3" % agent)


# While an agent is being started, the note stays as it was sent.
func _hold_note(on: bool) -> void:
	_note.editable = not on
	for button in _send_buttons:
		button.disabled = on


# The chat reads keys before anything else does, so a note never steers the
# rider or presses a menu, and F1 works over every screen.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.physical_keycode == TOGGLE_KEY:
		if is_open():
			close()
		else:
			open(_last_frame())
	elif not is_open():
		return
	elif key.keycode == KEY_ESCAPE:
		close()
	elif key.keycode in [KEY_ENTER, KEY_KP_ENTER] and not key.shift_pressed:
		send(AGENTS[0])
	else:
		return
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if is_open() and not event is InputEventMouseMotion:
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _toast.visible:
		_toast_seconds -= delta
		if _toast_seconds <= 0.0:
			_toast.visible = false
			visible = is_open()
	_poll_seconds += delta
	# A toast during photo mode would end up in the photo.
	var wait := POLL_SECONDS if _sending.is_empty() else SENDING_POLL_SECONDS
	if _poll_seconds < wait or (not is_open() and _in_photo_mode()):
		return
	_poll_seconds = 0.0
	poll()


# The frame the player was looking at when they pressed the key. Waiting for the
# next one would show the game already paused, without its control strip.
func _last_frame() -> Image:
	if DisplayServer.get_name() == "headless":
		return null
	var image := get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		return null
	var longest := maxi(image.get_width(), image.get_height())
	if longest > MAX_SCREENSHOT_PX:
		var ratio := float(MAX_SCREENSHOT_PX) / longest
		image.resize(roundi(image.get_width() * ratio), roundi(image.get_height() * ratio), Image.INTERPOLATE_LANCZOS)
	return image


func _in_photo_mode() -> bool:
	var pause := PauseScript.of(self)
	return pause != null and pause.is_held(PauseScript.PHOTO)


# The commit the checkout is on, which the agent's worktree starts from.
func _commit() -> String:
	var output := []
	OS.execute("git", ["-C", ProjectSettings.globalize_path("res://"), "rev-parse", "HEAD"], output)
	return "".join(output).strip_edges()


# What t3-feedback last wrote about a note sent to an agent: its state, and a
# message for the player. Empty before that.
func _record(id: String, agent: String) -> Dictionary:
	var text := _read(inbox_dir.path_join(id).path_join(agent + ".json"))
	var record = JSON.parse_string(text) if not text.is_empty() else null
	return record if record is Dictionary else {}


# A record's message, with the agent's name in front unless it has it.
func _answer(agent: String, record: Dictionary) -> String:
	return record.message if record.message.begins_with(agent) else "%s: %s" % [agent, record.message]


# True once the agent has the note.
func _taken(record: Dictionary) -> bool:
	return record.get("state", "starting") not in ["starting", "refused"]


func _new_id() -> String:
	var stamp := Time.get_datetime_string_from_system().replace("-", "").replace(":", "").replace("T", "-")
	var id := stamp
	var suffix := 2
	while DirAccess.dir_exists_absolute(inbox_dir.path_join(id)):
		id = "%s-%d" % [stamp, suffix]
		suffix += 1
	return id


# note.md goes last, under its final name only once complete, so a directory
# that has one is a finished note.
func _write_note(dir: String, text: String) -> Error:
	var error := DirAccess.make_dir_recursive_absolute(dir)
	if error != OK:
		return error
	var footer := "Sent from the running game at %s. This run started at %s, so later code changes are not in it.\n" % [
		Time.get_datetime_string_from_system(false, true),
		_local_time(Time.get_unix_time_from_system() - Time.get_ticks_msec() / 1000.0),
	]
	if _shot != null:
		# A PNG of this size takes a third of a second to encode, and the game waits.
		error = _shot.save_jpg(dir.path_join("screenshot.jpg"), 0.92)
		if error != OK:
			return error
		footer += "- screenshot.jpg: the frame on screen when the player pressed F1."
		if Rect2(Vector2.ZERO, Vector2.ONE).has_point(_pointer):
			var pixel := Vector2i(_pointer * Vector2(_shot.get_size()))
			footer += " The mouse was at (%d, %d) of %d×%d, which may be what they point at." % [pixel.x, pixel.y, _shot.get_width(), _shot.get_height()]
		footer += "\n"
	error = _store(dir.path_join("state.json"), JSON.stringify(_state, "  "))
	if error != OK:
		return error
	footer += "- state.json: activity, rider, wind, camera and settings at that moment.\n"
	var lines := _read(LOG_PATH).split("\n")
	error = _store(dir.path_join("log.txt"), "\n".join(lines.slice(maxi(0, lines.size() - LOG_LINES))))
	if error != OK:
		return error
	footer += "- log.txt: the end of the game's log, with any script errors.\n"
	error = _store(dir.path_join("note.md.part"), text + NOTE_FOOTER + footer)
	if error != OK:
		return error
	return DirAccess.rename_absolute(dir.path_join("note.md.part"), dir.path_join("note.md"))


func _load_threads() -> void:
	var ids := Array(DirAccess.get_directories_at(inbox_dir)) if DirAccess.dir_exists_absolute(inbox_dir) else []
	ids = ids.filter(func(id: String): return FileAccess.file_exists(inbox_dir.path_join(id).path_join("note.md")))
	ids.sort()
	_threads.clear()
	for id: String in ids.slice(maxi(0, ids.size() - SHOWN_NOTES)):
		var note := _read(inbox_dir.path_join(id).path_join("note.md"))
		_threads.append(_thread(id, note.left(note.rfind(NOTE_FOOTER))))
	_refresh_history()


# One shown note, with the record of each agent that has it.
func _thread(id: String, text: String) -> Dictionary:
	var records := {}
	for agent in AGENTS:
		var record := _record(id, agent)
		if _taken(record):
			records[agent] = record
	return {"id": id, "text": text, "records": records}


func _refresh_history() -> void:
	for child in _history.get_children():
		child.queue_free()
	for thread in _threads:
		_history.add_child(_wrapped(thread.text, INK))
		for agent: String in thread.records:
			var record: Dictionary = thread.records[agent]
			_history.add_child(_wrapped(_answer(agent, record), MUTED if record.state == "started" else ACCENT))
		if thread.records.is_empty():
			_history.add_child(_wrapped("Sending…" if thread.id == _sending.get("id") else "Not sent", MUTED))
		_history.add_child(HSeparator.new())
	# The scroll range is known once the new rows are laid out.
	await get_tree().process_frame
	await get_tree().process_frame
	_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)


func _show_toast(text: String) -> void:
	_toast.text = text
	_toast_seconds = TOAST_SECONDS
	_toast.visible = true
	visible = true


func _show_status(text: String, color := MUTED) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", color)


func _build() -> void:
	_window = Control.new()
	_window.name = "Window"
	_window.theme = HudPanel.make_theme(15)
	_window.visible = false
	# Clicks beside the panel stay out of the menus and the game behind it.
	_window.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_window)
	_window.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", HudPanel.panel_style(Color(0.015, 0.035, 0.06), 14))
	_window.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -444.0
	panel.offset_top = 24.0
	panel.offset_right = -24.0
	panel.offset_bottom = -24.0
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)

	column.add_child(HudPanel.caption_label("Note to an agent", 20, INK))

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(_scroll)
	_history = VBoxContainer.new()
	_history.name = "History"
	_history.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_history.add_theme_constant_override("separation", 6)
	_scroll.add_child(_history)

	_thumbnail = TextureRect.new()
	_thumbnail.custom_minimum_size.y = 150.0
	_thumbnail.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_thumbnail.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	column.add_child(_thumbnail)
	_note = TextEdit.new()
	_note.name = "Note"
	_note.custom_minimum_size.y = 96.0
	_note.placeholder_text = "What looks wrong? This frame goes with your note."
	_note.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	column.add_child(_note)
	_status = HudPanel.caption_label("", 13, MUTED)
	_status.name = "Status"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status)

	var footer := HBoxContainer.new()
	column.add_child(footer)
	for agent in AGENTS:
		_send_buttons.append(_button(footer, "Send to %s" % agent, send.bind(agent)))
	column.add_child(HudPanel.caption_label("Enter sends to %s · Shift+Enter new line · Esc closes" % AGENTS[0], 13, MUTED))

	_toast = HudPanel.caption_label("", 16, INK)
	_toast.name = "Toast"
	_toast.visible = false
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_stylebox_override("normal", HudPanel.panel_style(Color(0.015, 0.035, 0.06, 0.94), 12))
	add_child(_toast)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_toast.offset_left = -300.0
	_toast.offset_right = 300.0
	_toast.offset_top = 16.0


# Buttons never take focus, so typing always reaches the note.
func _button(parent: Control, caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _wrapped(text: String, color: Color) -> Label:
	var label := HudPanel.caption_label(text, 15, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


static func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


static func _store(path: String, text: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(text)
	return file.get_error()


static func _local_time(unix_seconds: float) -> String:
	var bias_minutes := int(Time.get_time_zone_from_system().bias)
	return Time.get_datetime_string_from_unix_time(int(unix_seconds) + bias_minutes * 60, true)
