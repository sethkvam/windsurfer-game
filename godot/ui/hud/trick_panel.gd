extends "res://ui/hud/hud_panel.gd"

## Freeride trick card: current trick and pending score, total, combo, Flow
## meter with its signature prompt, and rail balance while grinding.

const InputBindingsScript := preload("res://core/input_bindings.gd")
const ActivityCatalogScript := preload("res://gameplay/activity_catalog.gd")

var _device := "keyboard_mouse"
var _trick_label: Label
# What a named move the last air resembled needed (TrickController).
var _entry_note: Label
var _score: Label
var _combo: Label
var _flow_label: Label
var _flow_meter: ProgressBar
var _grind_balance: ProgressBar

func _init() -> void:
	super()
	name = "TrickPanel"
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	position = Vector2(-360.0, -190.0)
	custom_minimum_size = Vector2(340.0, 170.0)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	add_child(column)
	column.add_child(caption_label("FLOW  /  FREESTYLE", 12, Color("#88ecff")))
	_trick_label = Label.new()
	_trick_label.name = "TrickLabel"
	_trick_label.text = "READY"
	_trick_label.add_theme_font_size_override("font_size", 20)
	column.add_child(_trick_label)
	_entry_note = caption_label("", 11, Color("#ffd48a"))
	_entry_note.name = "TrickEntryNote"
	_entry_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_entry_note.visible = false
	column.add_child(_entry_note)
	var score_row := HBoxContainer.new()
	column.add_child(score_row)
	_score = Label.new()
	_score.name = "TrickScore"
	_score.text = "SCORE  000000"
	_score.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	score_row.add_child(_score)
	_combo = Label.new()
	_combo.name = "TrickCombo"
	_combo.text = "COMBO  x0"
	_combo.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	score_row.add_child(_combo)
	_flow_label = caption_label("FLOW  0 %", 12, Color("#a8bdc7"))
	_flow_label.name = "FlowStatus"
	column.add_child(_flow_label)
	_flow_meter = meter("FlowMeter", 0.0, 10.0)
	column.add_child(_flow_meter)
	_grind_balance = meter("GrindBalance", -100.0, 8.0)
	_grind_balance.visible = false
	column.add_child(_grind_balance)

func _ready() -> void:
	_listen(&"trick_state_updated", _on_trick_state_updated)

## Stores the active input device so the signature prompt uses the right key.
func refresh_prompts(device: String) -> void:
	_device = device

## Shows the trick card during countdown and play for freestyle activities.
func set_activity_context(activity_id: String, phase: String, _tutorial_course_active: bool) -> void:
	visible = phase in ["countdown", "play"] and bool(ActivityCatalogScript.find(activity_id).get("freestyle", false))

func _on_trick_state_updated(data: Dictionary) -> void:
	var total := maxi(0, int(data.get("total_score", data.get("score", 0))))
	var pending := maxi(0, int(data.get("pending_score", data.get("pending", 0))))
	var combo := maxi(0, int(data.get("combo_count", data.get("combo", 0))))
	var flow := clampf(float(data.get("flow", 0.0)), 0.0, 1.0)
	var label := str(data.get("current_label", data.get("label", "READY"))).to_upper()
	if label.strip_edges().is_empty():
		label = "READY"
	_trick_label.text = label if pending <= 0 else "%s  +%d" % [label, pending]
	var note := str(data.get("entry_note", ""))
	_entry_note.visible = not note.is_empty()
	_entry_note.text = note.to_upper()
	_score.text = "SCORE  %06d" % total
	_combo.text = "COMBO  x%d" % combo
	var signature_label := InputBindingsScript.primary_prompt("trick_signature", _device, "F" if _device == "keyboard_mouse" else "X")
	_flow_label.text = "FULL FLOW  •  %s SIGNATURE" % signature_label if flow >= 0.999 else "FLOW  %d %%" % roundi(flow * 100.0)
	_flow_label.add_theme_color_override("font_color", Color("#ff9bef") if flow >= 0.999 else Color("#a8bdc7"))
	_flow_meter.value = flow * 100.0
	_grind_balance.visible = bool(data.get("grinding", false))
	_grind_balance.value = clampf(float(data.get("grind_balance", 0.0)), -1.0, 1.0) * 100.0
