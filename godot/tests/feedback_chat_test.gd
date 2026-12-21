extends "res://tests/test_case.gd"

## A note typed in the feedback chat goes to `t3-feedback` with its screenshot and
## state, stays to send again until an agent has it, and the agent's reply comes
## back into the game. While the chat is open the game waits and every key belongs
## to the note, also over photo mode, which otherwise owns all input. A stand-in
## takes the place of `t3-feedback`, so no agent starts.

const FeedbackChatScript := preload("res://ui/feedback_chat.gd")
const PhotoModeScript := preload("res://ui/photo_mode.gd")
const TestTemp := preload("res://tests/test_temp.gd")
## Keeps what it was asked, and records the test's answer as t3-feedback would,
## after the chat has had time to look at the record.
const STAND_IN := """here=$(dirname "$0")
printf '%s\\n' "$@" > "$here/asked"
sleep 0.3
cp "$here/answer.json" "$7/$5.json"
"""

var _failures: Array[String] = []
var _chat: CanvasLayer
var _beside := ""  # the stand-in's directory


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var inbox := TestTemp.path("windfall-feedback-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	_beside = inbox + "-stand-in"
	DirAccess.make_dir_recursive_absolute(_beside)
	var rider := Node3D.new()
	root.add_child(rider)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(0.0, 3.0, 8.0)
	camera.make_current()
	var photo := PhotoModeScript.new()
	root.add_child(photo)
	photo.configure(rider)
	var chat := FeedbackChatScript.new()
	_chat = chat
	chat.inbox_dir = inbox
	chat.feedback = ["sh", _beside.path_join("t3-feedback")]
	root.add_child(chat)
	chat.configure(func() -> Dictionary: return {"rider": {"position": Vector3(1.0, 2.0, 3.0)}})
	var note := chat.find_child("Note", true, false) as TextEdit
	var toast := chat.find_child("Toast", true, false) as Label
	var status := chat.find_child("Status", true, false) as Label

	chat.open(Image.create(8, 4, false, Image.FORMAT_RGB8))
	_expect(chat.is_open() and paused, "opening the chat pauses the game")
	_press(KEY_ENTER)
	_expect(chat.is_open() and not DirAccess.dir_exists_absolute(inbox), "an empty note is not sent")
	_type("boom")
	_press(KEY_ESCAPE)
	_expect(not chat.is_open() and not paused, "Esc returns to the game")
	chat.open(Image.create(8, 4, false, Image.FORMAT_RGB8))
	_expect(note.text == "boom", "an unsent note is still there the next time")
	_press(KEY_ENTER)
	_expect(chat.is_open() and note.text == "boom" and status.text.contains("docs/feedback-chat.md"), "without t3-feedback the note is kept and the chat says what to do")
	_store(_beside.path_join("t3-feedback"), STAND_IN)
	_answer("refused", "T3 has no such model.")
	_press(KEY_ENTER)
	_expect(not note.editable, "a note can't change while it is sent")
	await _sent()
	_expect(chat.is_open() and note.text == "boom" and note.editable and status.text.contains("no such model"), "a refused note stays to send again")
	_answer("started", "Claude is working on it.")
	_press(KEY_ENTER)
	var asked := await _sent()
	_expect(not chat.is_open() and not paused and note.text.is_empty(), "Enter sends the note and returns to the game")

	var ids := DirAccess.get_directories_at(inbox)
	_expect(ids.size() == 1, "sending twice writes one note")
	if ids.size() != 1:
		_finish()
		return
	var dir := inbox.path_join(ids[0])
	var screenshot := Image.load_from_file(dir.path_join("screenshot.jpg"))
	_expect(screenshot != null and screenshot.get_size() == Vector2i(8, 4), "the screenshot goes with the note")
	_expect(FileAccess.get_file_as_string(dir.path_join("state.json")).contains("(1.0, 2.0, 3.0)"), "the game state goes with the note")

	var output := []
	OS.execute("git", ["-C", ProjectSettings.globalize_path("res://"), "rev-parse", "HEAD"], output)
	_expect(asked == PackedStringArray([
		"send", "--project", "windsurfer-game", "--agent", "Claude", "--note", dir, "--base", "".join(output).strip_edges(),
		"--title", "Game note", "--instructions", "Follow 'For the agent' in docs/feedback-chat.md.", "--wait",
	]), "t3-feedback gets the note, the commit and what to tell the agent (%s)" % asked)
	_answer("replied", "Fixed the boom", dir.path_join("Claude.json"))
	chat.poll()
	_expect(toast.is_visible_in_tree() and toast.text.contains("Claude: Fixed the boom"), "the agent's reply shows over the running game")

	photo.enter()
	_press(KEY_F1)
	_expect(chat.is_open(), "F1 opens the chat over photo mode")
	_type("h")
	_expect(note.text == "h" and photo.active, "keys go to the note and leave photo mode alone")
	_press(KEY_F1)
	_expect(not chat.is_open() and photo.active and paused, "F1 closes the chat and returns to photo mode")
	photo.exit()

	chat.open(null)
	_answer("started", "Codex is working on it.")
	chat.find_children("*", "Button", true, false)[1].pressed.emit()
	_press(KEY_ESCAPE)
	asked = await _sent()
	_expect(asked[4] == "Codex" and note.text.is_empty() and toast.text.contains("Sent to Codex"), "the other button sends to Codex, also with the chat closed")

	for node in [chat, photo, camera, rider]:
		node.queue_free()
	await process_frame
	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("PASS feedback chat")
		quit(0)
		return
	for failure in _failures:
		push_error("FAIL feedback chat: " + failure)
	quit(1)


# Writes a record as t3-feedback does: the one the stand-in gives next, or a
# note's own.
func _answer(state: String, message: String, path := _beside.path_join("answer.json")) -> void:
	_store(path, JSON.stringify({"state": state, "message": message}))


func _store(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)


# Waits for the chat to have the answer, and returns what it asked t3-feedback.
func _sent() -> PackedStringArray:
	var until := Time.get_ticks_msec() + 10000
	while not _chat._sending.is_empty() and Time.get_ticks_msec() < until:
		await process_frame
	return FileAccess.get_file_as_string(_beside.path_join("asked")).split("\n", false)


func _type(text: String) -> void:
	for character in text:
		_press(OS.find_keycode_from_string(character.to_upper()), character.unicode_at(0))


func _press(keycode: Key, unicode := 0) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.unicode = unicode
	event.pressed = true
	root.push_input(event)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
