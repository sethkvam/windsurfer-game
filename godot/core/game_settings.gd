extends Node

## Lead-owned runtime contract for art, quality, and physical handling choices.
## Visual options never silently change the sailing model.

signal settings_changed(snapshot: Dictionary)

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

var art_style: ArtStyle = ArtStyle.COASTAL_INK
var graphics_quality: GraphicsQuality = GraphicsQuality.BALANCED
var sailing_realism: SailingRealism = SailingRealism.BALANCED
var reduced_motion := false
var camera_shake := true
var master_volume := 0.8

func snapshot() -> Dictionary:
	return {
		"art_style": art_style,
		"art_style_name": ART_STYLE_NAMES[art_style],
		"graphics_quality": graphics_quality,
		"graphics_quality_name": GRAPHICS_NAMES[graphics_quality],
		"sailing_realism": sailing_realism,
		"sailing_realism_name": REALISM_NAMES[sailing_realism],
		"reduced_motion": reduced_motion,
		"camera_shake": camera_shake,
		"master_volume": master_volume,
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

func set_reduced_motion(value: bool) -> void:
	reduced_motion = value
	_emit_change()

func set_camera_shake(value: bool) -> void:
	camera_shake = value
	_emit_change()

func set_master_volume(value: float) -> void:
	master_volume = clampf(value, 0.0, 1.0)
	_emit_change()

func get_sailing_tuning() -> Dictionary:
	match sailing_realism:
		SailingRealism.ACCESSIBLE:
			return {
				"auto_trim": 0.82,
				"stability_assist": 0.74,
				"no_go_softening": 0.50,
				"gust_response": 0.72,
				"drag_scale": 0.92,
			}
		SailingRealism.SIMULATION:
			return {
				"auto_trim": 0.0,
				"stability_assist": 0.08,
				"no_go_softening": 0.0,
				"gust_response": 1.0,
				"drag_scale": 1.05,
			}
		_:
			return {
				"auto_trim": 0.32,
				"stability_assist": 0.32,
				"no_go_softening": 0.12,
				"gust_response": 0.92,
				"drag_scale": 1.0,
			}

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
