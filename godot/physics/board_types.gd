class_name BoardTypes
extends RefCounted

## The board quiver. Each board is a set of hull, fin, and pop numbers that the
## shared sailing model (SailingDynamics) and rider (RiderSim) read in place of
## a single fixed board, so the host, bots, and replays sail a rider's chosen
## board identically. Like the sail size, the choice is part of the rider's kit
## and travels with their input.
##
## - `planing_mps`: board speed at the middle of the planing transition (the
##   drag hump). Lower planes earlier.
## - `planing_drag`: hull drag coefficient once planing. Lower yields a higher
##   top speed.
## - `displacement_wetted`: share of the planform wetted before planing. A
##   low-volume board sits deeper and drags more.
## - `turn`: how hard a pivot turns the board, and its fastest yaw rate.
## - `grip`: fin grip against sideslip. More points higher and holds the line.
## - `pop`: jump impulse.
## - `spin`: how fast spins and flips rotate in the air.
## - `length`, `width`, `fin`: the shown hull and fin, relative to the freeride.
## - `foil`: whether the board flies on a hydrofoil (see Hydrofoil) instead of a
##   fin. Its hull numbers apply only while it sits on the water.

const FREERIDE := 0
const SLALOM := 1
const WAVE := 2
const FREESTYLE := 3
const FOIL := 4
const DEFAULT_BOARD := FREERIDE

const BOARDS: Array[Dictionary] = [
	{
		"id": "freeride", "name": "Freeride",
		"summary": "All-round: planes early, carves and jumps well",
		"planing_mps": 6.2, "planing_drag": 0.018, "displacement_wetted": 0.52,
		"turn": 1.0, "grip": 1.0, "pop": 1.0, "spin": 1.0,
		"length": 1.0, "width": 1.0, "fin": 1.0,
	},
	{
		"id": "slalom", "name": "Slalom",
		"summary": "Fastest flat out and points high; turns wide and jumps low",
		"planing_mps": 5.9, "planing_drag": 0.0135, "displacement_wetted": 0.50,
		"turn": 0.78, "grip": 1.18, "pop": 0.86, "spin": 0.8,
		"length": 0.96, "width": 1.06, "fin": 1.35,
	},
	{
		"id": "wave", "name": "Wave",
		"summary": "Carves tight and pops high; planes late and tops out lower",
		"planing_mps": 6.9, "planing_drag": 0.0205, "displacement_wetted": 0.60,
		"turn": 1.32, "grip": 0.88, "pop": 1.14, "spin": 1.1,
		"length": 0.88, "width": 0.86, "fin": 0.72,
	},
	{
		"id": "freestyle", "name": "Freestyle",
		"summary": "Loose and quick to spin, the best pop; slowest flat out",
		"planing_mps": 6.0, "planing_drag": 0.023, "displacement_wetted": 0.52,
		"turn": 1.22, "grip": 0.8, "pop": 1.18, "spin": 1.32,
		"length": 0.84, "width": 1.0, "fin": 0.55,
	},
	{
		"id": "foil", "name": "Hydrofoil",
		"summary": "Flies on a wing from about 7 m/s of wind; ride height is yours to hold (Q lifts the nose, E presses it down)",
		"planing_mps": 7.6, "planing_drag": 0.022, "displacement_wetted": 0.5,
		"turn": 0.9, "grip": 1.1, "pop": 0.55, "spin": 0.7,
		"length": 0.8, "width": 1.1, "fin": 0.0,
		"foil": true,
	},
]


## Returns the specification dictionary for `board`, clamping out-of-range indices.
static func spec(board: int) -> Dictionary:
	return BOARDS[clampi(board, 0, BOARDS.size() - 1)]


## Returns the display name for `board`, clamping out-of-range indices.
static func board_name(board: int) -> String:
	return str(spec(board).name)
