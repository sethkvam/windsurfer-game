# 16: Choose storage for playtest evidence (A16)

Legacy ID: A16
State: open
Status: ready-for-agent
Category: enhancement
Finding: F6
Original status: Open (needs decision)
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f6-repository-size)

## What to build

Move playtest evidence to Git LFS or release attachments; keep representative frames

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Context

Choose Git LFS or release attachments for the playtest evidence and keep representative frames in the repository. The review's media counts and sizes are historical measurements; refresh them when making the storage decision.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-05 — Decision (owner): Git LFS, and rewrite history with `git lfs migrate` so the repository shrinks. Measured today: `docs/playtests` is 335 MB (764 PNG, 4 MP4, 65 JSON); `.git` is 466 MB. The rewrite runs last, once no other branches are open, and the owner force-pushes `main`.
