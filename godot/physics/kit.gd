class_name Kit
extends RefCounted

## The rider's kit: their chosen board, sail size and sailing realism, which is
## everything besides each tick's input that the host needs to simulate a rider
## identically (see CONTEXT.md). Choices are indices. The sail area, handling
## assists and board numbers derive from them, so local play, the host, bots
## and replays sail the same kit the same way. The same keys name the choices
## in saved settings, network input and snapshots.

## Sailing realism presets controlling trim, stability, and no-go zone assists.
enum Realism {
	ACCESSIBLE,
	BALANCED,
	SIMULATION,
}

const REALISM_NAMES := ["Accessible", "Balanced", "Simulation"]
## Handling assists per sailing-realism level.
const REALISM_TUNING: Array[Dictionary] = [
	{
		"auto_trim": 0.82,
		"stability_assist": 0.74,
		"no_go_softening": 0.50,
		"drag_scale": 0.92,
	},
	{
		"auto_trim": 0.32,
		"stability_assist": 0.32,
		"no_go_softening": 0.12,
		"drag_scale": 1.0,
	},
	{
		"auto_trim": 0.0,
		"stability_assist": 0.08,
		"no_go_softening": 0.0,
		"drag_scale": 1.05,
	},
]
const DEFAULT_REALISM := Realism.BALANCED
## Rigged sail areas (m²), a common three-sail freeride quiver for an 82 kg
## rider: 4.7 for strong wind and squalls (more control, little power in light
## air), the all-round 6.2, and 7.8 to plane early in light wind (overpowered
## and wipeout-prone once it blows).
const SAIL_SIZES_M2: Array[float] = [4.7, 6.2, 7.8]
const DEFAULT_SAIL_SIZE := 1
## The steady wind (m/s) from which each sail in SAIL_SIZES_M2 is the fastest
## on a held beam reach on the freeride board. Past
## SailingDynamics.RIDER_HOLDABLE_MOMENT_NM the rider eases a bigger sail and
## it slows, so the 7.8 leads up to about 11.4 m/s, the 6.2 to about 15.3 m/s
## and the 4.7 beyond. Measured with RiderSim; freeride_wind_test checks them.
const SAIL_FASTEST_FROM_MPS: Array[float] = [15.3, 11.4, 0.0]

## Index into BoardTypes.BOARDS.
var board_type := BoardTypes.DEFAULT_BOARD
## Index into SAIL_SIZES_M2.
var sail_size := DEFAULT_SAIL_SIZE
## Realism level index into REALISM_TUNING.
var sailing_realism: int = DEFAULT_REALISM


# Out-of-range choices are clamped to the nearest one.
func _init(
	board: int = BoardTypes.DEFAULT_BOARD,
	sail: int = DEFAULT_SAIL_SIZE,
	realism: int = DEFAULT_REALISM
) -> void:
	board_type = clampi(board, 0, BoardTypes.BOARDS.size() - 1)
	sail_size = clampi(sail, 0, SAIL_SIZES_M2.size() - 1)
	sailing_realism = clampi(realism, 0, REALISM_TUNING.size() - 1)


## Builds a kit from a saved, sent, or snapshot record. Missing or non-numeric
## keys take the default, and out-of-range values are clamped to the nearest choice.
static func from_dict(values: Dictionary) -> Kit:
	return Kit.new(
		_choice(values, "board_type", BoardTypes.DEFAULT_BOARD),
		_choice(values, "sail_size", DEFAULT_SAIL_SIZE),
		_choice(values, "sailing_realism", DEFAULT_REALISM)
	)


## The index of the sail in SAIL_SIZES_M2 that is fastest in a steady
## `wind_mps` (see SAIL_FASTEST_FROM_MPS).
static func suited_sail_size(wind_mps: float) -> int:
	for index in SAIL_SIZES_M2.size():
		if wind_mps >= SAIL_FASTEST_FROM_MPS[index]:
			return index
	return SAIL_SIZES_M2.size() - 1


## The first key in `values` that names no choice, or "" when every present
## key is known. The network host refuses input that sends an unknown choice
## rather than clamping it.
static func unknown_choice(values: Dictionary) -> String:
	var counts := {
		"board_type": BoardTypes.BOARDS.size(),
		"sail_size": SAIL_SIZES_M2.size(),
		"sailing_realism": REALISM_TUNING.size(),
	}
	for key: String in counts:
		if values.has(key):
			var value := _choice(values, key, -1)
			if value < 0 or value >= int(counts[key]):
				return key
	return ""


# The choice index `values` holds at `key`, or `fallback` when it is absent or
# not a number (saved JSON numbers arrive as floats).
static func _choice(values: Dictionary, key: String, fallback: int) -> int:
	var value: Variant = values.get(key, fallback)
	return int(value) if value is int or value is float else fallback


## Returns the kit choices as a serializable dictionary.
func to_dict() -> Dictionary:
	return {
		"board_type": board_type,
		"sail_size": sail_size,
		"sailing_realism": sailing_realism,
	}


## to_dict() plus each choice's display name, for settings menus.
func describe() -> Dictionary:
	var described := to_dict()
	described.merge({
		"sailing_realism_name": REALISM_NAMES[_realism_index()],
		"sail_area_m2": sail_area_m2(),
		"sail_size_name": "%.1f m²" % sail_area_m2(),
		"board_type_name": BoardTypes.board_name(board_type),
		"board_type_summary": str(board().summary),
	})
	return described


## A detached copy with every choice clamped to a known one.
func copy() -> Kit:
	return Kit.new(board_type, sail_size, sailing_realism)


## Returns true when `other` holds the exact same board, sail, and realism choices.
func equals(other: Kit) -> bool:
	return other != null and other.board_type == board_type and other.sail_size == sail_size and other.sailing_realism == sailing_realism


## Returns the board specification dictionary (see BoardTypes).
func board() -> Dictionary:
	return BoardTypes.spec(board_type)


## Returns the rigged sail area in square metres.
func sail_area_m2() -> float:
	return SAIL_SIZES_M2[clampi(sail_size, 0, SAIL_SIZES_M2.size() - 1)]


## The handling assists for this kit's realism level.
func tuning() -> Dictionary:
	return REALISM_TUNING[_realism_index()]


func _realism_index() -> int:
	return clampi(sailing_realism, 0, REALISM_TUNING.size() - 1)
