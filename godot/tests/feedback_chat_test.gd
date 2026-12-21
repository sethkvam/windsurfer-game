extends "res://tests/test_case.gd"

## A note typed in the feedback chat reaches `tools/feedback.sh listen` with its
## screenshot and state, and the agent's reply comes back into the game. While
## the chat is open the game waits and every key belongs to the note, also over
## photo mode, which otherwise owns all input.

const FeedbackChatScript := preload("res://ui/feedback_chat.gd")
const PhotoModeScript := preload("res://ui/photo_mode.gd")
const TestTemp := preload("res://tests/test_temp.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var inbox := TestTemp.path("windfall-feedback-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	OS.set_environment("WINDFALL_FEEDBACK_DIR", inbox)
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
	chat.inbox_dir = inbox
	root.add_child(chat)
	chat.configure(func() -> Dictionary: return {"rider": {"position": Vector3(1.0, 2.0, 3.0)}})
	var note := chat.find_child("Note", true, false) as TextEdit
	var toast := chat.find_child("Toast", true, false) as Label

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
	_expect(not chat.is_open() and not paused, "Enter sends the note and returns to the game")

	var ids := DirAccess.get_directories_at(inbox)
	_expect(ids.size() == 1, "sending writes one note")
	if ids.size() != 1:
		_finish()
		return
	var dir := inbox.path_join(ids[0])
	var screenshot := Image.load_from_file(dir.path_join("screenshot.jpg"))
	_expect(screenshot != null and screenshot.get_size() == Vector2i(8, 4), "the screenshot goes with the note")
	_expect(FileAccess.get_file_as_string(dir.path_join("state.json")).contains("(1.0, 2.0, 3.0)"), "the game state goes with the note")

	var heard := _feedback(["listen"])
	_expect(heard.contains(dir) and heard.contains("boom"), "the listening agent gets the note and where its files are")
	_feedback(["reply", ids[0], "Fixed the boom"])
	chat.poll()
	_expect(toast.is_visible_in_tree() and toast.text.contains("Fixed the boom"), "the agent's reply shows over the running game")

	photo.enter()
	_press(KEY_F1)
	_expect(chat.is_open(), "F1 opens the chat over photo mode")
	_type("h")
	_expect(note.text == "h" and photo.active, "keys go to the note and leave photo mode alone")
	_press(KEY_F1)
	_expect(not chat.is_open() and photo.active and paused, "F1 closes the chat and returns to photo mode")
	photo.exit()

	for node in [chat, photo, camera, rider]:
		node.queue_free()
	await process_frame
	_finish()


func _finish() -> void:
	OS.unset_environment("WINDFALL_FEEDBACK_DIR")
	if _failures.is_empty():
		print("PASS feedback chat")
		quit(0)
		return
	for failure in _failures:
		push_error("FAIL feedback chat: " + failure)
	quit(1)


func _feedback(arguments: Array) -> String:
	var script := ProjectSettings.globalize_path("res://").path_join("../tools/feedback.sh").simplify_path()
	var output := []
	var code := OS.execute("bash", [script] + arguments, output, true)
	_expect(code == 0, "feedback.sh %s succeeds (%s)" % [arguments[0], output])
	return "".join(output)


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
