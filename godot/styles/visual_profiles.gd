class_name VisualProfiles
extends RefCounted

## Pure presentation color and material profiles for each art direction.
## Physics code never reads these profiles.

const GameSettingsData := preload("res://core/game_settings.gd")

const COASTAL_INK := {
	"name": "Coastal Ink",
	"sky": Color("#bfe9e3"),
	"ambient": Color("#d9fff2"),
	"sun": Color("#fff2c2"),
	"sun_energy": 1.15,
	"fog": Color("#c9e8df"),
	"fog_density": 0.003,
	"water": Color("#167f91"),
	"land": Color("#d8bd6d"),
	"foliage": Color("#447a50"),
	"sail": Color("#f26b45"),
	"board": Color("#fff5d6"),
	"wind": Color("#f8ffff"),
	"landmark": Color("#e94e64"),
	"roughness": 0.78,
	"metallic": 0.0,
	"outline": true,
	"outline_color": Color("#102f3a"),
	"outline_width": 0.035,
}

const NATURAL_REALISM := {
	"name": "Natural Realism",
	"sky": Color("#7eb3cd"),
	"ambient": Color("#b8ced3"),
	"sun": Color("#fff0cf"),
	"sun_energy": 1.28,
	"fog": Color("#9ebec1"),
	"fog_density": 0.006,
	"water": Color("#175e70"),
	"land": Color("#8d815a"),
	"foliage": Color("#3e6347"),
	"sail": Color("#e4d8bf"),
	"board": Color("#d7d2c5"),
	"wind": Color("#dceff0"),
	"landmark": Color("#b95f3d"),
	"roughness": 0.46,
	"metallic": 0.06,
	"outline": false,
	"outline_color": Color.TRANSPARENT,
	"outline_width": 0.0,
}

const STORMGLASS := {
	"name": "Stormglass",
	"sky": Color("#15142d"),
	"ambient": Color("#56517f"),
	"sun": Color("#c4bcff"),
	"sun_energy": 1.75,
	"fog": Color("#302a51"),
	"fog_density": 0.014,
	"water": Color("#172b49"),
	"land": Color("#39334d"),
	"foliage": Color("#26384a"),
	"sail": Color("#e65cff"),
	"board": Color("#88e7ff"),
	"wind": Color("#b68cff"),
	"landmark": Color("#ff5e91"),
	"roughness": 0.34,
	"metallic": 0.18,
	"outline": false,
	"outline_color": Color.TRANSPARENT,
	"outline_width": 0.0,
}

## Returns the palette and material profile Dictionary for the given ArtStyle index.
static func get_profile(style: int) -> Dictionary:
	match style:
		GameSettingsData.ArtStyle.NATURAL_REALISM:
			return NATURAL_REALISM
		GameSettingsData.ArtStyle.STORMGLASS:
			return STORMGLASS
		_:
			return COASTAL_INK
