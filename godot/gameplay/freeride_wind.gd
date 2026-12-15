class_name FreerideWind
extends RefCounted

## Freeride's wind: the simulated weather cycle (Changing weather, the
## default) or one fixed strength. A fixed strength is pinned through
## WeatherDirector.start_fixed_weather, over sky and light that stay with it,
## so a light-wind pumping session stays light and a strong-wind session
## stays strong. Each strength's mean wind sits inside the range where one
## sail size is the fastest (Kit.SAIL_FASTEST_FROM_MPS), so the sail choice
## has a clear answer in each.

const SimulatedWeatherProviderScript := preload("res://world/simulated_weather_provider.gd")

const CHANGING := 0
const LIGHT := 1
const STEADY := 2
const STRONG := 3
## Display names in choice order. The saved setting is an index into this.
const NAMES: Array[String] = ["Changing weather", "Light", "Steady", "Strong"]
const MPS_TO_KNOTS := 1.943844
## Seeds the fixed provider under a pinned strength. Every field the
## strength pins comes from STRENGTHS, so the seed only fixes the rest.
const WEATHER_SEED := 2712
## The fixed strengths by choice (CHANGING has none): the sky phase they keep
## (SimulatedWeatherProvider.PHASE_NAMES) and the wind regime they pin. The
## gust band adds half `gust_delta_mps` on average, so the mean wind is
## `wind_mps + gust_delta_mps / 2`: 9.5, 13.3 and 19 m/s, one in each sail's
## range, with the gust peaks still short of the next range.
const STRENGTHS := {
	LIGHT: {"sky": "clear", "wind_mps": 8.5, "gust_delta_mps": 2.0, "gust_period_seconds": 12.0, "direction_variation_degrees": 3.0, "turbulence_mps": 0.5},
	STEADY: {"sky": "clear", "wind_mps": 12.5, "gust_delta_mps": 1.6, "gust_period_seconds": 10.0, "direction_variation_degrees": 4.0, "turbulence_mps": 0.8},
	STRONG: {"sky": "overcast", "wind_mps": 17.5, "gust_delta_mps": 3.0, "gust_period_seconds": 8.0, "direction_variation_degrees": 6.0, "turbulence_mps": 1.4},
}
## Every strength blows from the same bearing, so changing strength mid-session
## changes only how hard it blows.
const WIND_FROM_DEGREES := 300.0


## `choice` clamped to a known one.
static func clamp_choice(choice: int) -> int:
	return clampi(choice, 0, NAMES.size() - 1)


## Whether `choice` pins a fixed strength rather than following the weather.
static func is_fixed(choice: int) -> bool:
	return STRENGTHS.has(clamp_choice(choice))


## The weather fields a fixed `choice` pins over WeatherDirector's fixed
## provider: its sky's presentation and the whole wind regime. Empty for
## Changing weather.
static func overrides(choice: int) -> Dictionary:
	if not is_fixed(choice):
		return {}
	var strength: Dictionary = STRENGTHS[clamp_choice(choice)]
	var pinned := SimulatedWeatherProviderScript.phase_values(str(strength.sky))
	pinned.merge(strength, true)
	pinned.erase("sky")
	pinned.condition_name = str(strength.sky)
	pinned.wind_from_degrees = WIND_FROM_DEGREES
	return pinned


## The average wind (m/s) a fixed `choice` blows at, gusts included.
static func mean_wind_mps(choice: int) -> float:
	if not is_fixed(choice):
		return 0.0
	var strength: Dictionary = STRENGTHS[clamp_choice(choice)]
	return float(strength.wind_mps) + float(strength.gust_delta_mps) * 0.5


## The index into Kit.SAIL_SIZES_M2 of the sail that suits a fixed `choice`,
## or -1 for Changing weather.
static func suited_sail_size(choice: int) -> int:
	return Kit.suited_sail_size(mean_wind_mps(choice)) if is_fixed(choice) else -1


## The wind a `choice` brings, in whole knots: base to gust peak for a fixed
## strength, the cycle's lightest to strongest phase for Changing weather.
static func knots_label(choice: int) -> String:
	var low := 0.0
	var high := 0.0
	if is_fixed(choice):
		var strength: Dictionary = STRENGTHS[clamp_choice(choice)]
		low = float(strength.wind_mps)
		high = low + float(strength.gust_delta_mps)
	else:
		var cycle := SimulatedWeatherProviderScript.wind_range_mps()
		low = cycle.x
		high = cycle.y
	return "%d–%d kn" % [roundi(low * MPS_TO_KNOTS), roundi(high * MPS_TO_KNOTS)]


## What a `choice` suits: its sail size, or a reminder that the weather changes.
static func sail_label(choice: int) -> String:
	var sail := suited_sail_size(choice)
	if sail < 0:
		return "clear to squall"
	return "%.1f m² sail" % Kit.SAIL_SIZES_M2[sail]


## One line naming a `choice`, its wind and the sail that suits it, such as
## "Light · 17–21 kn · 7.8 m² sail".
static func describe(choice: int) -> String:
	return "%s · %s · %s" % [NAMES[clamp_choice(choice)], knots_label(choice), sail_label(choice)]
