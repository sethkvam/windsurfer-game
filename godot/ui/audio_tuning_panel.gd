extends CanvasLayer

## Playtest sound-mapping panel, toggled with F8. One row per game event shows
## an audition button, the readable event, its GameEvents trigger, a sound
## design note, the mapped cue, and volume and pitch multipliers. Below them sit
## the music stem and ambience levels and the live music state. Edits apply at
## once and the game keeps running. Save writes user://audio_tuning.json, which
## the next launch loads. Copy JSON puts the mapping on the clipboard to paste
## into AudioTuning's defaults.

const HudPanel := preload("res://ui/hud/hud_panel.gd")
const TOGGLE_KEY := KEY_F8
const NO_CUE := "(none)"
const COLUMNS := {"play": 34, "index": 34, "sound": 220, "trigger": 220, "cue": 150, "slider": 120, "value": 52}

## Displays how many sound events currently have a mapped cue.
var mapped_label: Label
## OptionButton used to audition individual adaptive music clips.
var clip_option: OptionButton
## Event or mix id mapped to its cue, volume, pitch, or level widgets.
var controls: Dictionary = {}

var _director: AudioDirector
var _panel: PanelContainer
var _status_label: Label
var _message_label: Label
# Entries shaped as {node: Control, text: String, section: Control} for filtering.
var _rows: Array[Dictionary] = []
var _sections: Array[Control] = []

func _ready() -> void:
	layer = 90
	visible = false
	# Menus, countdowns, and results pause the tree, so keep this panel usable.
	process_mode = Node.PROCESS_MODE_ALWAYS

## Binds the panel to audio_director and builds its sound-mapping controls.
func configure(audio_director: AudioDirector) -> void:
	_director = audio_director
	_build()
	_director.tuning.changed.connect(_on_tuning_changed)
	_on_tuning_changed()
	_sync_from_tuning()

## Toggles panel visibility, syncing values on open and clearing music auditions on close.
func toggle() -> void:
	visible = not visible
	if visible:
		_sync_from_tuning()
	elif _director != null and _director.music != null:
		# An audition belongs to the open panel. When closed, the score follows
		# the game again since nothing on screen says the music is held.
		_director.music.forced_clip = &""
		if clip_option != null:
			clip_option.select(0)

func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.physical_keycode == TOGGLE_KEY:
		toggle()
		get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	if not visible or _director == null or _director.music == null:
		return
	var whistle := _director.ambience.whistle_level if _director.ambience != null else 0.0
	_status_label.text = "Music: %s%s · gust swell %d%% · rig whistle %d%%" % [
		_director.music.current_clip,
		" (auditioning)" if not _director.music.forced_clip.is_empty() else "",
		roundi(_director.music.gust_level * 100.0),
		roundi(whistle * 100.0),
	]

func _build() -> void:
	_panel = PanelContainer.new()
	_panel.name = "AudioTuningPanel"
	_panel.theme = HudPanel.make_theme(14)
	_panel.add_theme_stylebox_override("panel", HudPanel.panel_style(Color(0.015, 0.035, 0.06, 0.94), 12))
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.offset_left = 32.0
	_panel.offset_top = 32.0
	_panel.offset_right = -32.0
	_panel.offset_bottom = -32.0
	add_child(_panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	_panel.add_child(body)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	body.add_child(header)
	header.add_child(HudPanel.caption_label("Sound mapping", 20, Color("#f3fbff")))
	mapped_label = HudPanel.caption_label("", 14, Color("#8fe3d6"))
	mapped_label.name = "MappedCount"
	header.add_child(mapped_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var filter_edit := LineEdit.new()
	filter_edit.name = "Filter"
	filter_edit.placeholder_text = "Filter sounds…"
	filter_edit.custom_minimum_size.x = 220.0
	filter_edit.text_changed.connect(apply_filter)
	header.add_child(filter_edit)
	_header_button(header, "Save", _on_save)
	_header_button(header, "Revert to saved", _on_revert)
	_header_button(header, "Copy JSON", _on_copy)
	_header_button(header, "Defaults", _on_defaults)
	_header_button(header, "Close (F8)", toggle)

	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 10)
	body.add_child(status_row)
	_status_label = HudPanel.caption_label("", 14, Color("#f3fbff"))
	_status_label.name = "MusicStatus"
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_row.add_child(_status_label)
	status_row.add_child(HudPanel.caption_label("Music clip", 14, Color("#b9cbd1")))
	clip_option = OptionButton.new()
	clip_option.name = "MusicClip"
	clip_option.add_item("Follow the game")
	for clip_name in AdaptiveMusic.CLIP_NAMES:
		clip_option.add_item("Audition " + String(clip_name))
	clip_option.item_selected.connect(_on_clip_selected)
	status_row.add_child(clip_option)
	_message_label = HudPanel.help_label("Each event plays its cue at the game's own emphasis × Vol and × Pitch; ▶ auditions at mid emphasis. Save writes user://audio_tuning.json, which loads at launch.")
	_message_label.name = "Message"
	body.add_child(_message_label)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)
	list.add_child(_column_header())

	var section: Control = null
	var group := ""
	for index in AudioTuning.EVENTS.size():
		var row_data: Dictionary = AudioTuning.EVENTS[index]
		if row_data.group != group:
			group = row_data.group
			section = _section(list, group)
		_add_row(list, section, _event_row(index + 1, row_data), [row_data.label, row_data.id, row_data.trigger, row_data.note])
	group = ""
	for row_data in AudioTuning.MIX:
		if row_data.group != group:
			group = row_data.group
			section = _section(list, group)
		_add_row(list, section, _mix_row(row_data), [row_data.label, row_data.id, row_data.group])

func _header_button(parent: Control, caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func _cell(text: String, width: int, color := Color("#f3fbff"), expand := false) -> Label:
	var label := HudPanel.caption_label(text, 13, color)
	label.custom_minimum_size.x = width
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.tooltip_text = text
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	if expand:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label

func _column_header() -> HBoxContainer:
	var row := HBoxContainer.new()
	var muted := Color("#8fa7ae")
	row.add_child(_cell("", COLUMNS.play, muted))
	row.add_child(_cell("#", COLUMNS.index, muted))
	row.add_child(_cell("Sound", COLUMNS.sound, muted))
	row.add_child(_cell("Trigger", COLUMNS.trigger, muted))
	row.add_child(_cell("Notes", 120, muted, true))
	row.add_child(_cell("Mapped cue", COLUMNS.cue, muted))
	row.add_child(_cell("Vol", COLUMNS.slider + COLUMNS.value, muted))
	row.add_child(_cell("Pitch", COLUMNS.slider + COLUMNS.value, muted))
	return row

func _section(list: VBoxContainer, title: String) -> Control:
	var label := HudPanel.caption_label(title, 15, Color("#8fe3d6"))
	label.name = "Section" + title.to_pascal_case()
	list.add_child(label)
	_sections.append(label)
	return label

func _add_row(list: VBoxContainer, section: Control, row: Control, search: Array) -> void:
	list.add_child(row)
	_rows.append({"node": row, "text": " ".join(search).to_lower(), "section": section})

func _event_row(number: int, row_data: Dictionary) -> HBoxContainer:
	var id: String = row_data.id
	var row := HBoxContainer.new()
	row.name = "Event_" + id.replace(".", "_")
	var play := Button.new()
	play.text = "▶"
	play.tooltip_text = "Audition"
	play.custom_minimum_size.x = COLUMNS.play
	play.focus_mode = Control.FOCUS_NONE
	play.pressed.connect(func(): _director.audition(id))
	row.add_child(play)
	row.add_child(_cell(str(number), COLUMNS.index, Color("#8fa7ae")))
	var sound := VBoxContainer.new()
	sound.add_theme_constant_override("separation", 0)
	sound.add_child(_cell(row_data.label, COLUMNS.sound))
	sound.add_child(_cell(id, COLUMNS.sound, Color("#8fa7ae")))
	row.add_child(sound)
	row.add_child(_cell(row_data.trigger, COLUMNS.trigger, Color("#b9cbd1")))
	row.add_child(_cell(row_data.note, 120, Color("#b9cbd1"), true))
	var cue := OptionButton.new()
	cue.name = "Cue"
	cue.custom_minimum_size.x = COLUMNS.cue
	cue.focus_mode = Control.FOCUS_NONE
	cue.add_item(NO_CUE)
	for cue_name in _director.cue_names():
		cue.add_item(cue_name)
	cue.item_selected.connect(func(item: int):
		_director.tuning.set_event(id, "cue", "" if item == 0 else cue.get_item_text(item)))
	row.add_child(cue)
	var volume := _slider(row, "Volume", 0.0, 200.0, func(value: float): _director.tuning.set_event(id, "volume", value / 100.0))
	var pitch := _slider(row, "Pitch", 50.0, 200.0, func(value: float): _director.tuning.set_event(id, "pitch", value / 100.0))
	controls[id] = {"cue": cue, "volume": volume, "pitch": pitch}
	return row

func _mix_row(row_data: Dictionary) -> HBoxContainer:
	var id: String = row_data.id
	var row := HBoxContainer.new()
	row.name = "Mix_" + id.replace(".", "_")
	row.add_child(_cell("", COLUMNS.play + COLUMNS.index))
	var label := _cell(row_data.label, COLUMNS.sound + COLUMNS.trigger)
	row.add_child(label)
	row.add_child(_cell(id, 120, Color("#8fa7ae"), true))
	var level := _slider(row, "Level", 0.0, 200.0, func(value: float): _director.tuning.set_level(id, value / 100.0))
	controls[id] = {"level": level}
	return row

func _slider(row: HBoxContainer, slider_name: String, min_percent: float, max_percent: float, on_change: Callable) -> HSlider:
	var slider := HSlider.new()
	slider.name = slider_name
	slider.min_value = min_percent
	slider.max_value = max_percent
	slider.step = 5.0
	slider.custom_minimum_size.x = COLUMNS.slider
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Mouse only, so arrow keys keep steering the board while the panel is open.
	slider.focus_mode = Control.FOCUS_NONE
	var readout := _cell("", COLUMNS.value, Color("#b9cbd1"))
	slider.value_changed.connect(func(value: float):
		readout.text = "%d%%" % roundi(value)
		on_change.call(value))
	slider.set_meta("readout", readout)
	row.add_child(slider)
	row.add_child(readout)
	return slider

## Filters event and mix rows to those matching text, hiding empty sections.
func apply_filter(text: String) -> void:
	var needle := text.strip_edges().to_lower()
	var visible_sections := {}
	for row in _rows:
		var shown := needle.is_empty() or String(row.text).contains(needle)
		(row.node as Control).visible = shown
		if shown:
			visible_sections[row.section] = true
	for section in _sections:
		section.visible = visible_sections.has(section)

func _sync_from_tuning() -> void:
	var tuning := _director.tuning
	for id in tuning.events:
		var row: Dictionary = tuning.events[id]
		var widgets: Dictionary = controls[id]
		var cue: OptionButton = widgets.cue
		cue.select(0)
		for item in cue.item_count:
			if cue.get_item_text(item) == str(row.cue):
				cue.select(item)
		_set_slider(widgets.volume, float(row.volume) * 100.0)
		_set_slider(widgets.pitch, float(row.pitch) * 100.0)
	for id in tuning.mix:
		_set_slider(controls[id].level, tuning.level(id) * 100.0)

func _set_slider(slider: HSlider, percent: float) -> void:
	slider.set_value_no_signal(percent)
	(slider.get_meta("readout") as Label).text = "%d%%" % roundi(slider.value)

func _on_tuning_changed() -> void:
	mapped_label.text = "%d / %d mapped" % [_director.tuning.mapped_count(), AudioTuning.EVENTS.size()]

func _on_clip_selected(item: int) -> void:
	_director.music.forced_clip = &"" if item == 0 else AdaptiveMusic.CLIP_NAMES[item - 1]

func _on_save() -> void:
	var error := _director.tuning.save_file()
	_message_label.text = "Saved to %s." % AudioTuning.SAVE_PATH if error == OK else "Could not save: %s." % error_string(error)

func _on_revert() -> void:
	_director.tuning.reset()
	var loaded := _director.tuning.load_file()
	_sync_from_tuning()
	_message_label.text = "Reverted to the saved tuning." if loaded else "No saved tuning yet; showing the defaults."

func _on_copy() -> void:
	DisplayServer.clipboard_set(_director.tuning.to_json())
	_message_label.text = "Copied the mapping as JSON."

func _on_defaults() -> void:
	_director.tuning.reset()
	_sync_from_tuning()
	_message_label.text = "Defaults restored. Save to keep them."
