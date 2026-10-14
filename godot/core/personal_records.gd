class_name PersonalRecords
extends RefCounted

## Stateless record policy. PlayerProfile owns persistence and record identities;
## callers keep their existing Course, Daily Circuit and Skill trial keys.


## Persistence accepts only positive finite results. Live course timing and
## SkillTrialDirector.is_better historically compare unchecked results instead;
## keep validation separate so those call sites retain their exact behavior.
static func is_valid_result(result: float) -> bool:
	return is_finite(result) and result > 0.0


## Lower time wins; higher exit speed wins. Exact ties never
## replace a positive best. A nonpositive previous best means no record yet.
## This comparison does not validate: with no record even zero/negative/NaN/Inf
## wins, otherwise ordinary float comparisons apply (NaN never improves).
static func is_better(result: float, previous: float, higher_is_better: bool = false) -> bool:
	if previous <= 0.0:
		return true
	return result > previous if higher_is_better else result < previous


## Activity results and time-based Skill trials show seconds, to two decimals.
static func format_seconds(seconds: float) -> String:
	return "%.2f s" % seconds


## Lap clocks show minutes and hundredths. Preserve the screen's rounding:
## course clocks/toasts and Daily notes round the seconds remainder (which can
## display 00:60.00); ProfileHUD rounds total centiseconds and carries minutes.
## Callers retain their own missing-record labels and decide when zero is shown.
static func format_lap_time(seconds: float, round_total_centiseconds: bool = false) -> String:
	if round_total_centiseconds:
		var total := maxi(0, roundi(seconds * 100.0))
		return "%02d:%02d.%02d" % [total / 6000, (total / 100) % 60, total % 100]
	var safe_seconds := maxf(0.0, seconds)
	return "%02d:%05.2f" % [int(safe_seconds / 60.0), fmod(safe_seconds, 60.0)]
