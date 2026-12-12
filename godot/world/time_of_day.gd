class_name TimeOfDay
extends RefCounted

## Session lighting presets controlling sun position and sky, sea, and fog
## tinting. Presentation only, so the wind and sea never read it. Each preset
## tints the art style's profile rather than replacing it, so Coastal Ink at
## dusk still reads as Coastal Ink.

## Available time-of-day lighting presets.
enum Preset { MIDDAY, DAWN, GOLDEN_HOUR, DUSK }

const NAMES := ["Midday", "Dawn", "Golden hour", "Dusk"]

## How far a preset pulls the style's sky, sun, fog and ambient toward its own.
const TINT_WEIGHT := 0.68

## Sun elevation and azimuth in degrees for each preset. Colour fields set the
## target tint, and numeric multipliers scale the active art style.
const PRESETS := {
	Preset.MIDDAY: {
		"elevation": 52.0, "azimuth": -38.0,
	},
	# Cool lavender overhead, a peach band low in the east and a little mist.
	Preset.DAWN: {
		"elevation": 7.0, "azimuth": 34.0,
		"sky_zenith": Color("6c80b4"), "sky_horizon": Color("f4c4ae"),
		"sun": Color("ffc8a2"), "sun_energy": 1.05,
		"fog": Color("d8c6cf"), "fog_density": 1.7,
		"ambient": Color("b4b6d8"), "ambient_energy": 1.0, "sky_fill": 0.42,
		"glow": Color("ffb08a"), "glow_strength": 0.55,
		"water": Color("2b6f8a"), "lamp": 1.6,
	},
	# Low, warm light that lengthens shadows and turns the sea to brass.
	Preset.GOLDEN_HOUR: {
		"elevation": 14.0, "azimuth": -24.0,
		"sky_zenith": Color("4b88bc"), "sky_horizon": Color("ffd497"),
		"sun": Color("ffb35c"), "sun_energy": 1.2,
		"fog": Color("efd2a0"), "fog_density": 1.15,
		"ambient": Color("ffe0b6"), "ambient_energy": 1.0, "sky_fill": 0.28,
		"glow": Color("ffad55"), "glow_strength": 0.5,
		"water": Color("1f7488"), "lamp": 1.2,
	},
	# The sun sits on the western horizon under an indigo sky as the beacon
	# lamp starts to matter.
	Preset.DUSK: {
		"elevation": 3.5, "azimuth": -36.0,
		"sky_zenith": Color("2a2c5e"), "sky_horizon": Color("ff9a68"),
		"sun": Color("ff7b48"), "sun_energy": 0.95,
		"fog": Color("8a6d88"), "fog_density": 1.45,
		"ambient": Color("7c78a8"), "ambient_energy": 0.85, "sky_fill": 0.38,
		"glow": Color("ff6e4a"), "glow_strength": 0.8,
		"water": Color("1c4a6a"), "lamp": 2.4,
	},
}


## Clamps a preset `index` into the valid `Preset` range.
static func clamp_preset(index: int) -> int:
	return clampi(index, 0, NAMES.size() - 1)


## Returns the lighting parameter table for preset `index`.
static func preset(index: int) -> Dictionary:
	return PRESETS[clamp_preset(index)]


## The sun light's rotation in degrees for a preset.
static func sun_rotation_degrees(index: int) -> Vector3:
	var values := preset(index)
	return Vector3(-float(values.elevation), float(values.azimuth), 0.0)


## The art style's profile tinted toward a preset. Midday returns it as is.
## Tinted profiles gain `sky_zenith`, `sky_horizon`, `sky_glow`,
## `glow_strength`, `ambient_energy`, `lamp_energy` and `sky_fill` (how much
## the sea mirrors the sky when a low sun barely lights it).
static func tint_profile(profile: Dictionary, index: int) -> Dictionary:
	var values := preset(index)
	if not values.has("sun"):
		return profile
	var tinted := profile.duplicate()
	var weight := TINT_WEIGHT
	var sky: Color = profile.sky
	tinted.sky_zenith = sky.darkened(0.22).lerp(values.sky_zenith, weight)
	tinted.sky_horizon = sky.lightened(0.30).lerp(values.sky_horizon, weight)
	tinted.sky = tinted.sky_zenith.lerp(tinted.sky_horizon, 0.5)
	tinted.sun = (profile.sun as Color).lerp(values.sun, weight)
	tinted.sun_energy = float(profile.sun_energy) * float(values.sun_energy)
	tinted.fog = (profile.fog as Color).lerp(values.fog, weight)
	tinted.fog_density = float(profile.fog_density) * float(values.fog_density)
	tinted.ambient = (profile.ambient as Color).lerp(values.ambient, weight)
	tinted.ambient_energy = float(values.ambient_energy)
	tinted.water = (profile.water as Color).lerp(values.water, weight * 0.6)
	tinted.sky_glow = values.glow
	tinted.glow_strength = float(values.glow_strength)
	tinted.lamp_energy = float(values.lamp)
	tinted.sky_fill = float(values.sky_fill)
	return tinted
