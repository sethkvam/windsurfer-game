# Original architecture review summary — 2026-10-13

Historical assistant response from thread `1c1d7da1-1692-4b16-9b0c-e47bf7853170`,
item `c65eebaa-d0ca-4857-b528-2b22dfe1aed6`. Preserved verbatim below;
the temporary path and candidate 1 recommendation describe that earlier review.
See [the current handoff](../../review-2026-10-13.md) for completion status,
defect qualifications and durable artifact links.

---

I wrote the architecture report, but the sandbox blocked it from opening in your browser. Run this to view it:

```
open /tmp/claude-501/architecture-review-20261013-193100.html
```

I focused on the areas changed most in the last ~150 commits: the rider files and the activity, settings and network chain. Two explorer subagents read the code in parallel, and I checked their main claims against the source myself. I checked the diagram syntax in a preview, but I haven't seen the whole report in a browser.

| # | Candidate | Strength |
|---|---|---|
| 1 | **One Rider gear module.** Board, sail size and realism level are resolved once, travel with the rider's input, and one presentation call shows them on both local and remote riders. | Strong |
| 2 | **Activities declare their conditions.** The Daily Circuit, Skill trials and courses each produce one "session conditions" value, which `ActivityDirector` applies and restores. This replaces activity-name lists kept in about 10 files. | Strong |
| 3 | **The Animation Lab runs the real `RiderSim`** without rendering, instead of copying its formulas. | Strong |
| 4 | **`ManeuverSequence` owns the whole change of sides.** This extends ADR 0001 rather than reopening it; I'd wait for its pending playtest first. | Worth exploring |
| 5 | **`RiderSim` publishes one result per step.** `WindSurfer`'s 13 forwarding properties and the presenter callbacks go, and the water contact point is computed once. | Worth exploring |
| 6 | **One Records module** for personal bests and time formatting. Today three modules decide what a best is, and lap times are formatted four ways. | Worth exploring |
| 7 | **Cut `GameEvents` down to the telemetry schema and rider events.** Remove the unused and one-sender, one-listener signals. | Speculative |

Three findings are real defects, not just friction:
- **The Animation Lab's tacks follow a different rule than the game's.** The lab never sets the sail's target angle, so its tacks follow the rig angle, which ADR 0001 rules out.
- **A Skill trial's board never reaches the network input.** The board an activity requires is applied to the local rider, but `LocalInputSource` sends the board from settings.
- **Two copies of the settings clamp rules have already drifted apart.** `PlayerProfile` hard-codes `0..3` for time of day, while `GameSettings` uses the length of the names list.

**My top pick is #1.** The board quiver and the hydrofoil each touched 22 scripts, it contains the board bug above, and no ADR stands in the way. It also becomes the board override that #2 needs.

"Rider gear" isn't in `CONTEXT.md` yet; I'll add it if we pursue that one.

Which of these would you like to explore?
