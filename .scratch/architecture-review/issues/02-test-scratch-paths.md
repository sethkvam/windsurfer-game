# 02: Use sandbox-compatible test scratch paths (A2)

Legacy ID: A2
State: closed
Category: bug
Finding: F5
Original status: Done (`tests/test_temp.gd`)
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f5-test-and-tooling-gaps)

## What to build

Replace hard-coded `/tmp` test paths with `OS.get_environment("TMPDIR")` / `user://`

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.
