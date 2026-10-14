extends Node

## Lead-owned runtime contract for art, quality, and physical handling choices.
## Visual options never silently change the sailing model.

signal settings_changed(snapshot: Dictionary)

const RiderSimScript := preload("res://player/rider_sim.gd")
const TimeOfDayScript := preload("res://world/time_of_day.gd")

enum ArtStyle {
	COASTAL_INK,
	NATURAL_REALISM,
	STORMGLASS,
}

enum GraphicsQuality {
	PERFORMANCE,
	BALANCED,
	HIGH,
}

enum SailingRealism {
	ACCESSIBLE,
	BALANCED,
	SIMULATION,
}

const ART_STYLE_NAMES := ["Coastal Ink", "Natural Realism", "Stormglass"]
const GRAPHICS_NAMES := ["Performance", "Balanced", "High"]
const REALISM_NAMES := ["Accessible", "Balanced", "Simulation"]
const OUTFIT_NAMES := ["Ocean Pro", "Sunset Heat", "Storm Tech", "Retro Wave"]
const HELMET_NAMES := ["Solar", "Aqua", "Carbon", "No helmet"]
const SKIN_TONE_NAMES := ["Deep", "Warm", "Tan", "Light"]
const BOARD_LIVERY_NAMES := ["Pearl Current", "Coral Flash", "Aqua Circuit", "Night Voltage"]
const SAIL_LIVERY_NAMES := ["Signal Coral", "Pacific Blue", "Solar Gold", "Ultraviolet"]

var art_style: ArtStyle = ArtStyle.COASTAL_INK
var graphics_quality: GraphicsQuality = GraphicsQuality.BALANCED
var sailing_realism: SailingRealism = SailingRealism.BALANCED
## Index into RiderSim.SAIL_SIZES_M2.
var sail_size := RiderSimScript.DEFAULT_SAIL_SIZE
## Index into BoardTypes.BOARDS.
var board_type := BoardTypes.DEFAULT_BOARD
const SEA_NAMES := ["Flat Water", "Gentle Chop", "Rolling Swell", "Big Wave Sets"]
const CAMERA_NAMES := ["Chase", "First Person"]
var sea_condition := 2
## TimeOfDay.Preset for free sessions; a Daily Circuit brings its own.
var time_of_day := 0
var camera_view := 0
var reduced_motion := false
var camera_shake := true
var controller_rumble := true
var high_readability := true
var instrumented_hud := false
var master_volume := 0.8
var outfit_style := 0
var helmet_style := 0
var skin_tone := 1
var board_livery := 0
var sail_livery := 0

func snapshot() -> Dictionary:
	return {
		"camera_view": camera_view,
		"camera_view_name": CAMERA_NAMES[camera_view],
		"sea_condition": sea_condition,
		"sea_condition_name": SEA_NAMES[sea_condition],
		"time_of_day": time_of_day,
		"time_of_day_name": TimeOfDayScript.NAMES[time_of_day],
		"art_style": art_style,
		"art_style_name": ART_STYLE_NAMES[art_style],
		"graphics_quality": graphics_quality,
		"graphics_quality_name": GRAPHICS_NAMES[graphics_quality],
		"model_texture_tier": "high" if graphics_quality == GraphicsQuality.HIGH else "standard",
		"model_texture_tier_name": "High resolution" if graphics_quality == GraphicsQuality.HIGH else "Standard resolution",
		"sailing_realism": sailing_realism,
		"sailing_realism_name": REALISM_NAMES[sailing_realism],
		"sail_size": sail_size,
		"sail_area_m2": get_sail_area_m2(),
		"sail_size_name": "%.1f m²" % get_sail_area_m2(),
		"board_type": board_type,
		"board_type_name": BoardTypes.board_name(board_type),
		"board_type_summary": str(BoardTypes.spec(board_type).summary),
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
	}

func set_art_style(value: int) -> void:
	art_style = wrapi(value, 0, ART_STYLE_NAMES.size()) as ArtStyle
	_emit_change()

func set_graphics_quality(value: int) -> void:
	graphics_quality = wrapi(value, 0, GRAPHICS_NAMES.size()) as GraphicsQuality
	_emit_change()

func set_sailing_realism(value: int) -> void:
	sailing_realism = wrapi(value, 0, REALISM_NAMES.size()) as SailingRealism
	_emit_change()

func set_sail_size(value: int) -> void:
	sail_size = wrapi(value, 0, RiderSimScript.SAIL_SIZES_M2.size())
	_emit_change()

func set_board_type(value: int) -> void:
	board_type = wrapi(value, 0, BoardTypes.BOARDS.size())
	_emit_change()

func set_sea_condition(value: int) -> void:
	sea_condition = wrapi(value, 0, SEA_NAMES.size())
	_emit_change()

func set_time_of_day(value: int) -> void:
	time_of_day = wrapi(value, 0, TimeOfDayScript.NAMES.size())
	_emit_change()

func set_camera_view(value: int) -> void:
	camera_view = wrapi(value, 0, CAMERA_NAMES.size())
	_emit_change()

func set_reduced_motion(value: bool) -> void:
	reduced_motion = value
	_emit_change()

func set_camera_shake(value: bool) -> void:
	camera_shake = value
	_emit_change()

func set_controller_rumble(value: bool) -> void:
	controller_rumble = value
	_emit_change()

func set_high_readability(value: bool) -> void:
	high_readability = value
	_emit_change()

func set_instrumented_hud(value: bool) -> void:
	instrumented_hud = value
	_emit_change()

func set_master_volume(value: float) -> void:
	master_volume = clampf(value, 0.0, 1.0)
	_emit_change()

func set_outfit_style(value: int) -> void:
	outfit_style = wrapi(value, 0, OUTFIT_NAMES.size())
	_emit_change()

func set_helmet_style(value: int) -> void:
	helmet_style = wrapi(value, 0, HELMET_NAMES.size())
	_emit_change()

func set_skin_tone(value: int) -> void:
	skin_tone = wrapi(value, 0, SKIN_TONE_NAMES.size())
	_emit_change()

func set_board_livery(value: int) -> void:
	board_livery = wrapi(value, 0, BOARD_LIVERY_NAMES.size())
	_emit_change()

func set_sail_livery(value: int) -> void:
	sail_livery = wrapi(value, 0, SAIL_LIVERY_NAMES.size())
	_emit_change()

## Applies one detached persisted settings record and emits exactly one update.
## Unknown or malformed values fall back to the current safe value.
func apply_persisted(values: Dictionary) -> void:
	sea_condition = clampi(int(values.get("sea_condition", sea_condition)), 0, SEA_NAMES.size() - 1)
	camera_view = clampi(int(values.get("camera_view", camera_view)), 0, CAMERA_NAMES.size() - 1)
	time_of_day = clampi(int(values.get("time_of_day", time_of_day)), 0, TimeOfDayScript.NAMES.size() - 1)
	art_style = clampi(int(values.get("art_style", art_style)), 0, ART_STYLE_NAMES.size() - 1) as ArtStyle
	graphics_quality = clampi(int(values.get("graphics_quality", graphics_quality)), 0, GRAPHICS_NAMES.size() - 1) as GraphicsQuality
	sailing_realism = clampi(int(values.get("sailing_realism", sailing_realism)), 0, REALISM_NAMES.size() - 1) as SailingRealism
	sail_size = clampi(int(values.get("sail_size", sail_size)), 0, RiderSimScript.SAIL_SIZES_M2.size() - 1)
	board_type = clampi(int(values.get("board_type", board_type)), 0, BoardTypes.BOARDS.size() - 1)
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
	_emit_change()

func get_sailing_tuning() -> Dictionary:
	return RiderSimScript.tuning_for_realism(sailing_realism)

func get_sail_area_m2() -> float:
	return RiderSimScript.sail_area_for_size(sail_size)

func get_graphics_budget() -> Dictionary:
	match graphics_quality:
		GraphicsQuality.PERFORMANCE:
			return {"wind_streaks": 28, "spray_particles": 40, "wave_rings": 18, "shadow_size": 1024}
		GraphicsQuality.HIGH:
			return {"wind_streaks": 110, "spray_particles": 180, "wave_rings": 56, "shadow_size": 4096}
		_:
			return {"wind_streaks": 62, "spray_particles": 96, "wave_rings": 34, "shadow_size": 2048}

func _emit_change() -> void:
	settings_changed.emit(snapshot())
