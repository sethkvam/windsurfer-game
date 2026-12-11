class_name PersonalRecords
extends RefCounted

## Stateless record comparison and formatting policy. PlayerProfile owns
## persistence and record identities while callers keep their Course, Daily
## Circuit, and Skill trial keys.


## Returns true if result is a positive finite number suitable for persistence.
## Validation stays separate from is_better() so live timing call sites retain
## their exact unchecked comparison behavior.
static func is_valid_result(result: float) -> bool:
	return is_finite(result) and result > 0.0


## Returns true when result beats previous. Lower time wins by default and
## higher exit speed wins when higher_is_better is true. Exact ties never
## replace a positive best, and a nonpositive previous best means no record yet.
static func is_better(result: float, previous: float, higher_is_better: bool = false) -> bool:
	if previous <= 0.0:
		return true
	return result > previous if higher_is_better else result < previous


## Formats a duration in seconds to two decimal places for activity results
## and time-based Skill trials.
static func format_seconds(seconds: float) -> String:
	return "%.2f s" % seconds


## Formats a lap clock as MM:SS.CC, rounding total centiseconds with minute carry
## (59.999 s becomes 01:00.00) and clamping negative times to zero.
static func format_lap_time(seconds: float) -> String:
	var total := maxi(0, roundi(seconds * 100.0))
	return "%02d:%02d.%02d" % [total / 6000, (total / 100) % 60, total % 100]
