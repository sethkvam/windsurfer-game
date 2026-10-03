# 26: Keep Freeride active until End session is chosen (A26)

Legacy ID: A26
State: closed
Category: bug
Finding: Playtest
Original status: Done (headless reproduction: automatic End session focus made Space/controller A finish the session; removed play-phase autofocus. Regression covers both jump inputs, a 24-hour activity-clock advance, and deliberate session ending; owner replay pending)
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#action-list)

## What to build

Freeride ends too soon with session-complete results; keep it untimed until the rider deliberately chooses End session

## Context

The source marks the regression fix done while retaining the pending owner replay. Closure here preserves that source status and evidence limit.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.
