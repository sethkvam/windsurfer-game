# Windfall local issue tracker

Issues and specs live in the workstream folders below. Each issue file holds its current state and triage role; comments retain decisions and verification evidence.

| Workstream | Issues |
| --- | --- |
| Architecture review | [A1–A49, migration history and October architecture candidates](architecture-review/README.md) |
| Animation Lab | [Seven follow-ups from the animation handoff](animation-lab/README.md) |
| Courses | [New gate courses and the Daily rotation](courses/README.md) |
| Game feel | [Planing feedback, pumping and skill challenges](game-feel/README.md) |
| Gear and tactics | [Wind shifts and shadow, board quiver, harness lines, hydrofoil, named moves](gear-and-tactics/README.md) |
| Playtests | [Hands-on sessions that close out feel-dependent work](playtests/README.md) |
| Visuals | [Time of day, foam, shelves, weather scatter, rider springs and silhouette](visuals/README.md) |
| Audit 2026-11 | [Fixes and follow-ups from the November whole-project audit](audit-2026-11/README.md) |
| Inspiration 2026-12 | [Trim readability, a quarter camera, a wind map and Freeride polish from a study of another windsurfing game](inspiration-2026-12/README.md) |

[Claude's build prioritization thoughts](build-prioritization/claude-build-prioritization-thoughts.md) suggests an order across these workstreams.

Find open issues from the repository root:

```sh
tools/tracker.sh open            # every open issue
tools/tracker.sh open <slug>     # one workstream
tools/tracker.sh burndown        # closed/total per workstream
```

Read [the tracker conventions](../docs/agents/issue-tracker.md) before creating or updating issues.
