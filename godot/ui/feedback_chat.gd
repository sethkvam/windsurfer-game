extends CanvasLayer

## In-game chat with the coding agent working in this checkout, toggled with
## F1. Opening it keeps the frame that was on screen, pauses the game and takes
## a short note. Sending writes the note, the screenshot, the game state and the
## recent log to a directory of their own in inbox_dir and returns to play.
## `tools/feedback.sh` hands notes to the agent and brings its replies back;
## docs/feedback-chat.md describes both ends. Main adds the chat only to a game
## run from source, so exported builds never carry it.

const HudPanel := preload("res://ui/hud/hud_panel.gd")
const PauseScript := preload("res://core/pause.gd")
const MODAL_ID := &"feedback"
const TOGGLE_KEY := KEY_F1
const MAX_SCREENSHOT_PX := 1920
const LOG_PATH := "user://logs/godot.log"
const LOG_LINES := 200
const SHOWN_NOTES := 8
const POLL_SECONDS := 1.0
# `feedback.sh listen` touches its heartbeat every second.
const LISTENING_SECONDS := 5.0
const TOAST_SECONDS := 6.0
const INK := Color("#f3fbff")
const MUTED := Color("#b9cbd1")
const ACCENT := Color("#8fe3d6")
# Separates the player's words from the file list below them in note.md.
const NOTE_FOOTER := "\n\n---\n"

## Directory that holds one directory per note.
var inbox_dir := ProjectSettings.globalize_path("res://").path_join("../.feedback").simplify_path()

var _state_source := Callable()
var _state := {}
var _telemetry := {}
var _shot: Image
# Mouse position when the chat opened, as a fraction of the frame.
var _pointer := Vector2.ZERO
# The newest notes, oldest first: {id, text, delivered: bool, reply}.
var _threads: Array[Dictionary] = []
var _poll_seconds := 0.0
var _toast_seconds := 0.0

var _window: Control
var _status: Label
var _scroll: ScrollContainer
var _history: VBoxContainer
var _thumbnail: TextureRect
var _note: TextEdit
var _error: Label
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
	_shot = shot
	_thumbnail.texture = ImageTexture.create_from_image(shot) if shot != null else null
	_pointer = get_viewport().get_mouse_position() / get_viewport().get_visible_rect().size
	_state = _state_source.call() if _state_source.is_valid() else {}
	_state["telemetry"] = _telemetry
	var pause := PauseScript.of(self)
	if pause == null or pause.can_pause_room():
		PauseScript.hold_for(self, PauseScript.FEEDBACK)
	if pause != null:
		pause.open_modal(MODAL_ID, close)
	_error.text = ""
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


## Saves the note for the agent and closes the chat. Returns the note's id, or
## an empty string when there is nothing to send or it could not be saved.
func send() -> String:
	var text := _note.text.strip_edges()
	if text.is_empty():
		return ""
	var id := _new_id()
	var error := _write_note(inbox_dir.path_join(id), text)
	if error != OK:
		_error.text = "Could not save the note: %s" % error_string(error)
		return ""
	_threads.append(_thread(id, text))
	_note.clear()
	close()
	_show_toast("Sent to Claude" if _is_listening() else "Saved. Claude gets it the next time it listens")
	return id


## Reads what the agent has done with the shown notes. A new reply appears in
## the open chat, or as a toast while the player sails on.
func poll() -> void:
	var news := ""
	var changed := false
	for index in _threads.size():
		var before := _threads[index]
		var now := _thread(before.id, before.text)
		if now == before:
			continue
		_threads[index] = now
		changed = true
		if now.reply != before.reply:
			news = now.reply.get_slice("\n", now.reply.get_slice_count("\n") - 1)
	if is_open():
		_refresh_status()
		if changed:
			_refresh_history()
	elif not news.is_empty():
		_show_toast("Claude: %s   (F1)" % news)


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
		send()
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
	if _poll_seconds < POLL_SECONDS or (not is_open() and _in_photo_mode()):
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


func _is_listening() -> bool:
	var heartbeat := inbox_dir.path_join(".listening")
	return FileAccess.file_exists(heartbeat) and Time.get_unix_time_from_system() - FileAccess.get_modified_time(heartbeat) < LISTENING_SECONDS


func _new_id() -> String:
	var stamp := Time.get_datetime_string_from_system().replace("-", "").replace(":", "").replace("T", "-")
	var id := stamp
	var suffix := 2
	while DirAccess.dir_exists_absolute(inbox_dir.path_join(id)):
		id = "%s-%d" % [stamp, suffix]
		suffix += 1
	return id


# note.md goes last, under its final name only once complete: it is what tells
# the listener that a note is ready.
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
	_refresh_status()
	_refresh_history()


# One shown note with what the agent has done with it so far.
func _thread(id: String, text: String) -> Dictionary:
	var dir := inbox_dir.path_join(id)
	return {
		"id": id,
		"text": text,
		"delivered": FileAccess.file_exists(dir.path_join("delivered")),
		"reply": _read(dir.path_join("reply.md")).strip_edges(),
	}


func _refresh_status() -> void:
	var listening := _is_listening()
	_status.text = "Claude is listening" if listening else "Claude is busy or away. Notes wait for it"
	_status.add_theme_color_override("font_color", ACCENT if listening else MUTED)


func _refresh_history() -> void:
	for child in _history.get_children():
		child.queue_free()
	for thread in _threads:
		_history.add_child(_wrapped(thread.text, INK))
		var answer: String = thread.reply
		if answer.is_empty():
			answer = "Claude has this note" if thread.delivered else "Waiting for Claude"
		_history.add_child(_wrapped(answer, MUTED if thread.reply.is_empty() else ACCENT))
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


# Starts the game again through go.sh, which imports changed assets and scripts
# first, so a fix can be tried without leaving the game.
func _restart() -> void:
	var arguments := OS.get_cmdline_user_args()
	if not arguments.is_empty():
		arguments.insert(0, "--")
	var launcher := ProjectSettings.globalize_path("res://").path_join("../go.sh").simplify_path()
	if OS.create_process(launcher, arguments) > 0:
		get_tree().quit()
	else:
		_error.text = "Could not run %s" % launcher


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

	var header := HBoxContainer.new()
	column.add_child(header)
	var title := HudPanel.caption_label("Message Claude", 20, INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_button(header, "Restart game", _restart)
	_status = HudPanel.caption_label("", 13, MUTED)
	column.add_child(_status)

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
	_error = HudPanel.caption_label("", 13, Color("#ff8a80"))
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_error)

	var footer := HBoxContainer.new()
	column.add_child(footer)
	var hint := HudPanel.caption_label("Enter sends · Shift+Enter new line · Esc closes", 13, MUTED)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(hint)
	_button(footer, "Send", send)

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
func _button(parent: Control, caption: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(callback)
	parent.add_child(button)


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
