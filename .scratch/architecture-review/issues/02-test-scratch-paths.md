# 02: Use sandbox-compatible test scratch paths (A2)

Legacy ID: A2
State: closed
Category: bug
Finding: F5
Original status: Done (`tests/test_temp.gd`)
Migrated: 2026-10-02
Source commit: 0a34a5c8e9aa7cd92a86347b826d868462b3976f
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f5-test-and-tooling-gaps)

## What to build

Replace hard-coded `/tmp` test paths with `OS.get_environment("TMPDIR")` / `user://`

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.
