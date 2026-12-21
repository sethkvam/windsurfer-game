extends Node

## Single owner of the paused SceneTree and the stack of open modal overlays
## (registered as the `Pause` autoload). Each system that wants the game held
## names its reason so the tree remains paused while any reason is active.
## Overlays such as Settings or Controls push onto a modal stack where Esc
## closes only the top overlay, focus returns to the previous control, and the
## rider ignores gameplay input while any overlay is open.
##
## Reasons:
## - ACTIVITY: an activity's selection, countdown, or results screen.
## - SETTINGS, RIDER_LAB, PHOTO, PLAYTEST_NOTE, FEEDBACK: player-initiated pauses that
##   also hold a solo room's clock and local activity countdowns.
##
## Online, the host owns the room clock, so Settings and the Rider Lab open
## over the live game without pausing (see can_pause_room()).

const PATH := "/root/Pause"
const ACTIVITY := &"activity"
const SETTINGS := &"settings"
const RIDER_LAB := &"rider_lab"
const PHOTO := &"photo"
const PLAYTEST_NOTE := &"playtest_note"
const FEEDBACK := &"feedback"
const PLAYER_REASONS: Array[StringName] = [SETTINGS, RIDER_LAB, PHOTO, PLAYTEST_NOTE, FEEDBACK]

var _reasons := {}
# Open overlays, oldest first: {id, close: Callable, focus: Control or null}.
var _modals: Array[Dictionary] = []
# Returns true while an online session runs the room's clock.
var _room_is_remote := Callable()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## Clears every held pause reason, modal entry, and remote-room predicate.
## Called by the test runner between tests.
func reset() -> void:
	_reasons.clear()
	_modals.clear()
	_room_is_remote = Callable()
	_apply()


## Registers a predicate returning true while an online host owns the room clock.
func configure(room_is_remote: Callable) -> void:
	_room_is_remote = room_is_remote


## Adds a named pause reason and pauses the SceneTree.
func hold(reason: StringName) -> void:
	if _reasons.has(reason):
		return
	_reasons[reason] = true
	_apply()


## Removes a named pause reason and unpauses the SceneTree if no reasons remain.
func release(reason: StringName) -> void:
	if not _reasons.has(reason):
		return
	_reasons.erase(reason)
	_apply()


## Returns true if the given pause reason is currently held.
func is_held(reason: StringName) -> bool:
	return _reasons.has(reason)


## Returns true when the player has paused the game via a menu or tool,
## as opposed to an activity screen holding it.
func held_by_player() -> bool:
	for reason in PLAYER_REASONS:
		if _reasons.has(reason):
			return true
	return false


## Returns false while an online session runs the room clock remotely.
func can_pause_room() -> bool:
	return not (_room_is_remote.is_valid() and bool(_room_is_remote.call()))


## Pushes an overlay onto the modal stack. `close` is invoked by close_top()
## when Esc closes the top overlay and must end by calling close_modal(id).
func open_modal(id: StringName, close: Callable) -> void:
	if has_modal(id):
		return
	var focus: Control = null
	if is_inside_tree():
		focus = get_viewport().gui_get_focus_owner()
	_modals.append({"id": id, "close": close, "focus": focus})


## Removes the named overlay from the modal stack and restores focus to the
## control that held it when the overlay opened, if it is still visible.
func close_modal(id: StringName) -> void:
	for index in range(_modals.size() - 1, -1, -1):
		if _modals[index].id != id:
			continue
		var focus: Variant = _modals[index].focus
		_modals.remove_at(index)
		if is_instance_valid(focus) and (focus as Control).is_visible_in_tree():
			(focus as Control).grab_focus.call_deferred()
		return


## Returns the id of the topmost open modal overlay, or empty StringName if none.
func top_modal() -> StringName:
	return _modals[-1].id if not _modals.is_empty() else &""


## Returns true if any modal is open, or if the specific modal id is open.
func has_modal(id: StringName = &"") -> bool:
	if id.is_empty():
		return not _modals.is_empty()
	for modal in _modals:
		if modal.id == id:
			return true
	return false


## Closes the topmost modal overlay via its close callback. Returns false if none is open.
func close_top() -> bool:
	if _modals.is_empty():
		return false
	var close: Callable = _modals[-1].close
	if close.is_valid():
		close.call()
	else:
		close_modal(_modals[-1].id)
	return true


## Returns true while any modal overlay is open and gameplay input must stay neutral.
func blocks_gameplay_input() -> bool:
	return not _modals.is_empty()


func _apply() -> void:
	if is_inside_tree():
		get_tree().paused = not _reasons.is_empty()


# Static lookups for callers that may run without the Pause autoload.

## Returns the Pause autoload node reachable from node, or null if absent.
static func of(node: Node) -> Node:
	if node == null or not node.is_inside_tree():
		return null
	return node.get_node_or_null(PATH)


## Holds reason on the Pause autoload, or pauses node's tree directly if absent.
static func hold_for(node: Node, reason: StringName) -> void:
	var pause := of(node)
	if pause != null:
		pause.hold(reason)
	elif node != null and node.is_inside_tree():
		node.get_tree().paused = true


## Releases reason on the Pause autoload, or unpauses node's tree directly if absent.
static func release_for(node: Node, reason: StringName) -> void:
	var pause := of(node)
	if pause != null:
		pause.release(reason)
	elif node != null and node.is_inside_tree():
		node.get_tree().paused = false


## Returns true if the Pause autoload is present and blocking gameplay input.
static func input_blocked_for(node: Node) -> bool:
	var pause := of(node)
	return pause != null and pause.blocks_gameplay_input()


## Returns true if the Pause autoload is present and held by a player pause reason.
static func held_by_player_for(node: Node) -> bool:
	var pause := of(node)
	return pause != null and pause.held_by_player()
