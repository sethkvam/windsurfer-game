extends Node

## Runtime store for art direction, graphics quality, kit, accessibility,
## audio volume, and Rider Lab appearance choices. Visual options never change
## the sailing physics model.

## Emitted with a fresh snapshot whenever any setting changes.
signal settings_changed(snapshot: Dictionary)

## Selectable art direction profiles.
enum ArtStyle {
	COASTAL_INK,
	NATURAL_REALISM,
	STORMGLASS,
}

## Selectable rendering and texture budget tiers.
enum GraphicsQuality {
	PERFORMANCE,
	BALANCED,
	HIGH,
}

const ART_STYLE_NAMES := ["Coastal Ink", "Natural Realism", "Stormglass"]
const GRAPHICS_NAMES := ["Performance", "Balanced", "High"]
const SEA_NAMES := ["Flat Water", "Gentle Chop", "Rolling Swell", "Big Wave Sets"]
const CAMERA_NAMES := ["Chase", "First Person", "Quarter"]
const OUTFIT_NAMES := ["Ocean Pro", "Sunset Heat", "Storm Tech", "Retro Wave"]
const HELMET_NAMES := ["Solar", "Aqua", "Carbon", "No helmet"]
const SKIN_TONE_NAMES := ["Deep", "Warm", "Tan", "Light"]
const BOARD_LIVERY_NAMES := ["Pearl Current", "Coral Flash", "Aqua Circuit", "Night Voltage"]
const SAIL_LIVERY_NAMES := ["Signal Coral", "Pacific Blue", "Solar Gold", "Ultraviolet"]

## How the HUD's control strip behaves: fades once its controls are used,
## stays up, or never shows.
enum ControlStrip {
	FADING,
	ALWAYS_SHOWN,
	HIDDEN,
}
const CONTROL_STRIP_NAMES := ["Fading", "Always shown", "Hidden"]

## Active art direction profile.
var art_style: ArtStyle = ArtStyle.COASTAL_INK
## Active graphics quality tier.
var graphics_quality: GraphicsQuality = GraphicsQuality.BALANCED
## The rider's saved kit. Update it through set_kit().
var kit := Kit.new()
## Active sea state index into SEA_NAMES.
var sea_condition := 2
## Active TimeOfDay preset for free sessions. A Daily Circuit uses its own.
var time_of_day := 0
## Active camera view index into CAMERA_NAMES.
var camera_view := 0
## Reduces water displacement, sail flutter, spray, and camera impulses when true.
var reduced_motion := false
## Enables camera impact impulses when true.
var camera_shake := true
## Enables gamepad haptic rumble when true.
var controller_rumble := true
## Enlarges UI text and strengthens panel contrast when true.
var high_readability := true
## Shows extended sailing telemetry on the HUD when true.
var instrumented_hud := false
## Linear master audio volume in 0.0..1.0.
var master_volume := 0.8
## Selected Rider Lab outfit index into OUTFIT_NAMES.
var outfit_style := 0
## Selected Rider Lab helmet index into HELMET_NAMES.
var helmet_style := 0
## Selected Rider Lab skin tone index into SKIN_TONE_NAMES.
var skin_tone := 1
## Selected Rider Lab board livery index into BOARD_LIVERY_NAMES.
var board_livery := 0
## Selected Rider Lab sail livery index into SAIL_LIVERY_NAMES.
var sail_livery := 0
## Control strip behaviour, an index into CONTROL_STRIP_NAMES.
var control_strip: int = ControlStrip.FADING
## Shows coaching hints (the pumping hint and named-move prompts) when true.
var coaching_hints := true
## Freeride's wind, an index into FreerideWind.NAMES: Changing weather (the
## simulated cycle) or a fixed Light, Steady or Strong wind.
var freeride_wind := FreerideWind.CHANGING

## Returns a detached Dictionary containing all current settings and labels.
func snapshot() -> Dictionary:
	var values := {
		"camera_view": camera_view,
		"camera_view_name": CAMERA_NAMES[camera_view],
		"sea_condition": sea_condition,
		"sea_condition_name": SEA_NAMES[sea_condition],
		"time_of_day": time_of_day,
		"time_of_day_name": TimeOfDay.NAMES[time_of_day],
		"art_style": art_style,
		"art_style_name": ART_STYLE_NAMES[art_style],
		"graphics_quality": graphics_quality,
		"graphics_quality_name": GRAPHICS_NAMES[graphics_quality],
		"reduced_motion": reduced_motion,
		"camera_shake": camera_shake,
		"controller_rumble": controller_rumble,
		"high_readability": high_readability,
		"instrumented_hud": instrumented_hud,
		"master_volume": master_volume,
		"outfit_style": outfit_style,
		"outfit_name": OUTFIT_NAMES[outfit_style],
		"helmet_style": helmet_style,
		"helmet_name": HELMET_NAMES[helmet_style],
		"skin_tone": skin_tone,
		"skin_tone_name": SKIN_TONE_NAMES[skin_tone],
		"board_livery": board_livery,
		"board_livery_name": BOARD_LIVERY_NAMES[board_livery],
		"sail_livery": sail_livery,
		"sail_livery_name": SAIL_LIVERY_NAMES[sail_livery],
		"control_strip": control_strip,
		"control_strip_name": CONTROL_STRIP_NAMES[control_strip],
		"coaching_hints": coaching_hints,
		"freeride_wind": freeride_wind,
		"freeride_wind_name": FreerideWind.NAMES[freeride_wind],
	}
	values.merge(kit.describe())
	return values

## Wraps and sets the active art direction profile.
func set_art_style(value: int) -> void:
	art_style = wrapi(value, 0, ART_STYLE_NAMES.size()) as ArtStyle
	_emit_change()

## Wraps and sets the active graphics quality tier.
func set_graphics_quality(value: int) -> void:
	graphics_quality = wrapi(value, 0, GRAPHICS_NAMES.size()) as GraphicsQuality
	_emit_change()

## Replaces the saved rider kit with a detached copy of value.
func set_kit(value: Kit) -> void:
	kit = value.copy()
	_emit_change()

## Wraps and sets the sea condition preset index.
func set_sea_condition(value: int) -> void:
	sea_condition = wrapi(value, 0, SEA_NAMES.size())
	_emit_change()

## Wraps and sets the time-of-day preset index.
func set_time_of_day(value: int) -> void:
	time_of_day = wrapi(value, 0, TimeOfDay.NAMES.size())
	_emit_change()

## Wraps and sets the camera view index.
func set_camera_view(value: int) -> void:
	camera_view = wrapi(value, 0, CAMERA_NAMES.size())
	_emit_change()

## Sets whether reduced-motion presentation limits are active.
func set_reduced_motion(value: bool) -> void:
	reduced_motion = value
	_emit_change()

## Sets whether camera impact shake is enabled.
func set_camera_shake(value: bool) -> void:
	camera_shake = value
	_emit_change()

## Sets whether controller haptic rumble is enabled.
func set_controller_rumble(value: bool) -> void:
	controller_rumble = value
	_emit_change()

## Sets whether high-readability HUD styling is enabled.
func set_high_readability(value: bool) -> void:
	high_readability = value
	_emit_change()

## Sets whether extended sailing telemetry is shown on the HUD.
func set_instrumented_hud(value: bool) -> void:
	instrumented_hud = value
	_emit_change()

## Clamps and sets the linear master audio volume in 0.0..1.0.
func set_master_volume(value: float) -> void:
	master_volume = clampf(value, 0.0, 1.0)
	_emit_change()

## Wraps and sets the Rider Lab outfit index.
func set_outfit_style(value: int) -> void:
	outfit_style = wrapi(value, 0, OUTFIT_NAMES.size())
	_emit_change()

## Wraps and sets the Rider Lab helmet index.
func set_helmet_style(value: int) -> void:
	helmet_style = wrapi(value, 0, HELMET_NAMES.size())
	_emit_change()

## Wraps and sets the Rider Lab skin tone index.
func set_skin_tone(value: int) -> void:
	skin_tone = wrapi(value, 0, SKIN_TONE_NAMES.size())
	_emit_change()

## Wraps and sets the Rider Lab board livery index.
func set_board_livery(value: int) -> void:
	board_livery = wrapi(value, 0, BOARD_LIVERY_NAMES.size())
	_emit_change()

## Wraps and sets the Rider Lab sail livery index.
func set_sail_livery(value: int) -> void:
	sail_livery = wrapi(value, 0, SAIL_LIVERY_NAMES.size())
	_emit_change()

## Wraps and sets the control strip behaviour index.
func set_control_strip(value: int) -> void:
	control_strip = wrapi(value, 0, CONTROL_STRIP_NAMES.size())
	_emit_change()

## Sets whether coaching hints are shown.
func set_coaching_hints(value: bool) -> void:
	coaching_hints = value
	_emit_change()

## Wraps and sets Freeride's wind choice (FreerideWind.NAMES).
func set_freeride_wind(value: int) -> void:
	freeride_wind = wrapi(value, 0, FreerideWind.NAMES.size())
	_emit_change()

## Applies one detached persisted settings record and emits one update.
## Unknown or malformed values fall back to the current safe value.
func apply_persisted(values: Dictionary) -> void:
	sea_condition = clampi(int(values.get("sea_condition", sea_condition)), 0, SEA_NAMES.size() - 1)
	camera_view = clampi(int(values.get("camera_view", camera_view)), 0, CAMERA_NAMES.size() - 1)
	time_of_day = TimeOfDay.clamp_preset(int(values.get("time_of_day", time_of_day)))
	art_style = clampi(int(values.get("art_style", art_style)), 0, ART_STYLE_NAMES.size() - 1) as ArtStyle
	graphics_quality = clampi(int(values.get("graphics_quality", graphics_quality)), 0, GRAPHICS_NAMES.size() - 1) as GraphicsQuality
	var kit_values := kit.to_dict()
	kit_values.merge(values, true)
	kit = Kit.from_dict(kit_values)
	reduced_motion = bool(values.get("reduced_motion", reduced_motion))
	camera_shake = bool(values.get("camera_shake", camera_shake))
	controller_rumble = bool(values.get("controller_rumble", controller_rumble))
	high_readability = bool(values.get("high_readability", high_readability))
	instrumented_hud = bool(values.get("instrumented_hud", instrumented_hud))
	master_volume = clampf(float(values.get("master_volume", master_volume)), 0.0, 1.0)
	outfit_style = clampi(int(values.get("outfit_style", outfit_style)), 0, OUTFIT_NAMES.size() - 1)
	helmet_style = clampi(int(values.get("helmet_style", helmet_style)), 0, HELMET_NAMES.size() - 1)
	skin_tone = clampi(int(values.get("skin_tone", skin_tone)), 0, SKIN_TONE_NAMES.size() - 1)
	board_livery = clampi(int(values.get("board_livery", board_livery)), 0, BOARD_LIVERY_NAMES.size() - 1)
	sail_livery = clampi(int(values.get("sail_livery", sail_livery)), 0, SAIL_LIVERY_NAMES.size() - 1)
	control_strip = clampi(int(values.get("control_strip", control_strip)), 0, CONTROL_STRIP_NAMES.size() - 1)
	coaching_hints = bool(values.get("coaching_hints", coaching_hints))
	freeride_wind = FreerideWind.clamp_choice(int(values.get("freeride_wind", freeride_wind)))
	_emit_change()

## Returns particle and wind-streak counts for the active graphics quality tier.
func get_graphics_budget() -> Dictionary:
	match graphics_quality:
		GraphicsQuality.PERFORMANCE:
			return {"wind_streaks": 28, "spray_particles": 40}
		GraphicsQuality.HIGH:
			return {"wind_streaks": 110, "spray_particles": 180}
		_:
			return {"wind_streaks": 62, "spray_particles": 96}

func _emit_change() -> void:
	settings_changed.emit(snapshot())
