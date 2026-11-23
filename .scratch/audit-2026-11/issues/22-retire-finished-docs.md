# 22: Retire finished one-off docs

State: closed
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

`docs/HANDOFF.md` and `docs/animation-lab-next-agent-prompt.md` describe finished work, `TASKS.md` lists only completed tasks, and `docs/animation-lab-handoff.md` contradicts itself and the tree in four places.

## Acceptance criteria

- [x] The two docs are deleted and every link to them is fixed.
- [x] `TASKS.md` keeps only the pointer to the tracker.
- [x] `animation-lab-handoff.md` loses its stale worktree section and its three contradictions.
- [x] Every markdown link in the repo resolves.

## Comments

2026-11-23 — Closed. Deleted `docs/HANDOFF.md` and `docs/animation-lab-next-agent-prompt.md` and fixed their three inbound links; trimmed `TASKS.md` to a tracker pointer; removed the handoff's stale worktree section and corrected its capture-import, trick-trial and sandbox statements and its scenario count; dropped the manual import step that `go.sh` now does. New `tools/check_links.py` reports every relative Markdown link: links ok in 143 files (it also caught the untracked `validation.log` link in `docs/rider-animation.md`, now unlinked).
