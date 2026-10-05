# 12: Cache grind rails and sailing tuning (A12)

Legacy ID: A12
State: closed
Status: wontfix
Category: enhancement
Finding: F4
Original status: Open
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f4-avoidable-per-tick-work)

## What to build

Cache the grind-rail list; cache sailing tuning until settings change

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Acceptance criteria

- [ ] Cache the grind-rail list.
- [ ] Cache sailing tuning until settings change.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-05 — Triage: small and self-contained; bundled with A27's measurement so the effect is measured.

### 2026-10-05 — closed, no change needed (Claude)

- **Sailing tuning is no longer rebuilt.** Since A6/A7,
  `GameSettings.get_sailing_tuning()` and the host both return
  `RiderSim.tuning_for_realism(level)`, which indexes the constant
  `REALISM_TUNING` table. The per-tick cost is one node lookup and a constant
  read; the dictionary F4 described is gone.
- **The rail lookup only runs on eligible airborne ticks.**
  `RiderSim._try_attach_to_grind_rail` calls `rail_source` only while the rider
  is airborne, freestyle is enabled and not already grinding, and the group
  holds seven rails. A27 profiled the host tick: the stance accounts for 1.86
  of about 2.3 ms with eight riders, and everything else, rails included, fits
  in the remainder.

Caching either would add invalidation (settings changes, a rebuilt world) for
no measurable gain. Reopen if a profile shows either one.
