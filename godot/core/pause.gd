extends Node

## The one owner of the paused tree and of the open modal overlays (autoload
## `Pause`). Each system that wants the game held names its reason; the tree is
## paused while any reason is held, so one closing menu can never unpause a
## game another system still holds. Overlays such as Settings or Controls push
## themselves onto a modal stack: Esc closes only the top one, focus returns to
## what had it before, and the rider ignores gameplay input while any is open.
##
## Reasons:
## - ACTIVITY: an activity's selection, countdown or results screen.
## - SETTINGS, RIDER_LAB, PHOTO, PLAYTEST_NOTE: the player stopped to do
##   something else. These hold a solo room's clock too (held_by_player), and
##   the activity countdown waits for them.
##
## Online, the room's clock belongs to the host, so Settings and the Rider Lab
## open over the live game without pausing (can_pause_room).

signal changed()

const PATH := "/root/Pause"
const ACTIVITY := &"activity"
const SETTINGS := &"settings"
const RIDER_LAB := &"rider_lab"
const PHOTO := &"photo"
const PLAYTEST_NOTE := &"playtest_note"
const PLAYER_REASONS: Array[StringName] = [SETTINGS, RIDER_LAB, PHOTO, PLAYTEST_NOTE]

var _reasons := {}
## Open overlays, oldest first: {id, close: Callable, focus: Control or null}.
var _modals: Array[Dictionary] = []
## Returns true while an online session runs the room's clock.
var _room_is_remote := Callable()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## Forgets every reason and overlay; the test runner calls this between tests.
func reset() -> void:
	_reasons.clear()
	_modals.clear()
	_room_is_remote = Callable()
	_apply()


func configure(room_is_remote: Callable) -> void:
	_room_is_remote = room_is_remote


func hold(reason: StringName) -> void:
	if _reasons.has(reason):
		return
	_reasons[reason] = true
	_apply()


func release(reason: StringName) -> void:
	if not _reasons.has(reason):
		return
	_reasons.erase(reason)
	_apply()


func is_held(reason: StringName) -> bool:
	return _reasons.has(reason)


func is_paused() -> bool:
	return not _reasons.is_empty()


func reasons() -> Array[StringName]:
	var held: Array[StringName] = []
	for reason in _reasons.keys():
		held.append(reason)
	return held


## The player has stopped the game themselves, as opposed to an activity
## screen holding it. A solo room's clock and a local countdown wait for this.
func held_by_player() -> bool:
	for reason in PLAYER_REASONS:
		if _reasons.has(reason):
			return true
	return false


## False while an online session runs the clock: nothing local can stop it.
func can_pause_room() -> bool:
	return not (_room_is_remote.is_valid() and bool(_room_is_remote.call()))


## Opens an overlay on top of the others. `close` is what Esc calls when it is
## the top overlay; it must end by calling close_modal(id).
func open_modal(id: StringName, close: Callable) -> void:
	for modal in _modals:
		if modal.id == id:
			return
	var focus: Control = null
	if is_inside_tree():
		focus = get_viewport().gui_get_focus_owner()
	_modals.append({"id": id, "close": close, "focus": focus})
	changed.emit()


## Closes the overlay and gives focus back to what had it when it opened,
## if that is still on screen.
func close_modal(id: StringName) -> void:
	for index in range(_modals.size() - 1, -1, -1):
		if _modals[index].id != id:
			continue
		var focus: Variant = _modals[index].focus
		_modals.remove_at(index)
		if is_instance_valid(focus) and (focus as Control).is_visible_in_tree():
			(focus as Control).grab_focus.call_deferred()
		changed.emit()
		return


func top_modal() -> StringName:
	return _modals[-1].id if not _modals.is_empty() else &""


func has_modal(id: StringName = &"") -> bool:
	if id.is_empty():
		return not _modals.is_empty()
	for modal in _modals:
		if modal.id == id:
			return true
	return false


## Esc: closes the top overlay. Returns false when none is open.
func close_top() -> bool:
	if _modals.is_empty():
		return false
	var close: Callable = _modals[-1].close
	if close.is_valid():
		close.call()
	else:
		close_modal(_modals[-1].id)
	return true


## While any overlay is open, keys and buttons belong to it: the rider sails
## on with no steering, sheeting or presses rather than reacting to menu input.
func blocks_gameplay_input() -> bool:
	return not _modals.is_empty()


func _apply() -> void:
	if is_inside_tree():
		get_tree().paused = not _reasons.is_empty()
	changed.emit()


# --- Lookups for callers that may run without the autoload (standalone probes).

static func of(node: Node) -> Node:
	if node == null or not node.is_inside_tree():
		return null
	return node.get_node_or_null(PATH)


static func hold_for(node: Node, reason: StringName) -> void:
	var pause := of(node)
	if pause != null:
		pause.hold(reason)
	elif node != null and node.is_inside_tree():
		node.get_tree().paused = true


static func release_for(node: Node, reason: StringName) -> void:
	var pause := of(node)
	if pause != null:
		pause.release(reason)
	elif node != null and node.is_inside_tree():
		node.get_tree().paused = false


static func input_blocked_for(node: Node) -> bool:
	var pause := of(node)
	return pause != null and pause.blocks_gameplay_input()


static func held_by_player_for(node: Node) -> bool:
	var pause := of(node)
	return pause != null and pause.held_by_player()
