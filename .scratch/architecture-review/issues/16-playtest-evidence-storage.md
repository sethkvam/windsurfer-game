# 16: Choose storage for playtest evidence (A16)

Legacy ID: A16
State: closed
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

2026-10-06 — Owner choices before the rewrite: delete the remote branches already merged into `main` and keep the 5 unmerged ones, and accept GitHub's LFS quota (1 GB storage, 1 GB/month download). CI's `actions/checkout` doesn't fetch LFS, so validation doesn't count against the download quota.

### 2026-10-06 — rewrite done locally (Claude)

- `git lfs migrate import --include="docs/playtests/**/*.png,docs/playtests/**/*.jpg,docs/playtests/**/*.mp4" --include-ref=refs/heads/main`
  rewrote all 165 commits on `main`. `.gitattributes` now tracks those three
  patterns, alongside the one MP4 already in LFS.
- Blobs under `docs/playtests` reachable from `main` went from 871 (278.4 MB)
  to 867 (2.1 MB of LFS pointers and JSON). There are 788 LFS objects, about
  351 MB, in `.git/lfs`.
- Outside `docs/playtests` and `.gitattributes`, the tree is identical to the
  pre-rewrite `main`, which is kept locally as `backup/pre-lfs-main`
  (`b553b2a`) until the owner has verified the push.
- The 19 remote branches merged into the old `main` are listed for deletion.
  These 5 stay, because they aren't merged:
  `codex/input-prompts-rider-presentation`,
  `codex/water-overhaul-first-person`, `t3code/big-swell-heading`,
  `t3code/fix-recovery-rig-deadlock` and `t3code/review-pr24-continue-build`.

What's left is the owner's: force-push `main` (the LFS pre-push hook uploads
the objects), delete the merged remote branches, and, to shrink GitHub's
server-side storage, ask GitHub Support to garbage-collect. The old PR refs
keep the large blobs until they do. Other clones must be re-cloned.
